import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/user_models.dart';
import 'win_streak_repository.dart';
import '../services/offline_cache.dart';
import '../services/supabase_service.dart';
import '../services/write_queue.dart';
import '../utils/app_logger.dart';

class UserRepository {
  final SupabaseService _supabaseService;
  late final WinStreakRepository _winStreakRepository = WinStreakRepository(
    supabaseService: _supabaseService,
  );

  UserRepository({SupabaseService? supabaseService})
    : _supabaseService = supabaseService ?? SupabaseService();

  SupabaseClient get _client => _supabaseService.client;
  String get _currentUserId => _client.auth.currentUser!.id;

  /// The signed-in account's id, from the session on the device.
  String? get currentUserIdOrNull => _client.auth.currentUser?.id;

  /// When this account was created.
  ///
  /// Read from the auth user rather than from `profiles`: Supabase stamps it at
  /// signup, so it is available before any row of ours exists and cannot be
  /// missing for a user who has just arrived — which is precisely the user the
  /// activation sequence is counting days for. Null while the session is still
  /// restoring; callers treat that as "not yet known", never as day zero.
  DateTime? accountCreatedAt() {
    final raw = _client.auth.currentUser?.createdAt;
    if (raw == null) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  /// Columns of `profiles` we read for the current user. `email` is
  /// deliberately excluded: it is not publicly readable (privacy), so we never
  /// `select *` here — the user's own email is read from `auth.currentUser`.
  static const String _profileColumns =
      'id, full_name, avatar_url, setup_completed, first_run_completed, '
      'deletion_scheduled_at, created_at';

  // ── The device's copy (L39) ───────────────────────────────────────────────

  static List<Map<String, dynamic>> _rows(dynamic response) =>
      (response as List)
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(growable: false);

  /// The board the device holds. Null when it holds none.
  List<LeaderboardEntry>? peekLeaderboard() =>
      OfflineCache.peekTypedList('leaderboard_v1', LeaderboardEntry.fromJson);

  /// The friends the device holds. Null when it holds none.
  List<FriendConnection>? peekFriendConnections() =>
      OfflineCache.peekTypedList('friends_v1', FriendConnection.fromJson);

  /// The public names the device holds, by account id.
  Map<String, String> peekIdentityLabels() => {
    for (final entry
        in (OfflineCache.peekMap('identity_labels_v1') ?? const {}).entries)
      if (entry.value is String) entry.key: entry.value as String,
  };

  /// What a new account starts with (see [OfflineCache]).
  static const List<String> deviceCopyKeys = [
    'profile_v1',
    'user_rank_v1',
    'friends_v1',
  ];

  /// The profile the device holds: a record whose profile is null when the
  /// account has no row yet. Null when the device holds nothing.
  ({Profile? profile})? peekProfile() {
    final rows = OfflineCache.peekList('profile_v1');
    if (rows == null) return null;
    if (rows.isEmpty) return (profile: null);
    try {
      return (profile: Profile.fromJson(rows.first));
    } catch (_) {
      return null;
    }
  }

  /// The rank the device holds: a record whose rank is null when the account
  /// has none yet. Null when the device holds nothing.
  ({UserRank? rank})? peekUserRank() {
    final rows = OfflineCache.peekList('user_rank_v1');
    if (rows == null) return null;
    if (rows.isEmpty) return (rank: null);
    try {
      return (rank: UserRank.fromJson(rows.first));
    } catch (_) {
      return null;
    }
  }

  Future<Profile?> getProfile() async {
    final owner = OfflineCache.owner;
    try {
      final response = await _client
          .from('profiles')
          .select(_profileColumns)
          .eq('id', _currentUserId)
          .maybeSingle();

      if (response == null) {
        await OfflineCache.writeList('profile_v1', const [], owner: owner);
        return null;
      }
      // Email lives behind a private column; source it from the session.
      response['email'] = _client.auth.currentUser?.email;
      await OfflineCache.writeList('profile_v1', [
        response.cast<String, dynamic>(),
      ], owner: owner);
      return Profile.fromJson(response);
    } catch (e) {
      AppLogger.error('Error getting profile.', e);
      final cached = await OfflineCache.readList('profile_v1');
      if (cached == null || cached.isEmpty) return null;
      try {
        return Profile.fromJson(cached.first);
      } catch (_) {
        return null;
      }
    }
  }

  /// The profile as the server has it right now, with a failure told apart
  /// from an absence.
  ///
  /// Deliberately no offline-cache fallback and no swallowed error, unlike
  /// [getProfile]: callers of this one are deciding whether to walk the user
  /// through setup, and a cached or guessed "not done" sends someone who has
  /// been using the app for months back through a configuration that then
  /// overwrites the control center they built.
  Future<ProfileLookup> lookupProfile() async {
    try {
      final response = await _client
          .from('profiles')
          .select(_profileColumns)
          .eq('id', _currentUserId)
          .maybeSingle();
      // A null response here is an answer: the query worked and the account has
      // no row yet, which only happens for one that was just created.
      if (response == null) return const ProfileLookup.found(null);
      response['email'] = _client.auth.currentUser?.email;
      return ProfileLookup.found(Profile.fromJson(response));
    } catch (e) {
      AppLogger.error('Error looking up profile.', e);
      return const ProfileLookup.unreachable();
    }
  }

  /// Persist the "guided first run" flag server-side, so the guide follows the
  /// user across devices the way [markSetupCompletedRemote] makes the setup do.
  ///
  /// Takes a value rather than only ever raising the flag: replaying the guide
  /// from the profile screen has to clear it too, or the next launch would read
  /// the server and put the guide straight back away.
  Future<void> setFirstRunCompletedRemote(bool completed) async {
    try {
      // Upsert for the same reason as the setup flag: a brand-new account may
      // not have a `profiles` row yet, and an UPDATE would touch nothing.
      final user = _client.auth.currentUser;
      await _client.from('profiles').upsert({
        'id': _currentUserId,
        if (user?.email != null) 'email': user!.email,
        'first_run_completed': completed,
      });
    } catch (e) {
      AppLogger.error('Error marking the first run remotely.', e);
    }
  }

  /// Persist the "control center setup completed" flag server-side so a
  /// returning user reinstalling on a new device is not routed through setup
  /// again. Resilient: a network error is logged but never thrown, so local
  /// completion is not blocked.
  Future<void> markSetupCompletedRemote() async {
    try {
      // Upsert (not a plain update): a brand-new account may not have a
      // `profiles` row yet when setup finishes, in which case an UPDATE would
      // touch 0 rows and the flag would never stick — sending the user back
      // through setup on the next launch. Upserting creates the row with the
      // flag already set.
      final user = _client.auth.currentUser;
      await _client.from('profiles').upsert({
        'id': _currentUserId,
        if (user?.email != null) 'email': user!.email,
        'setup_completed': true,
      });
    } catch (e) {
      AppLogger.error('Error marking setup completed remotely.', e);
    }
  }

  /// Soft-delete request: flag the user's own profile for deletion in 3 days
  /// instead of hard-deleting immediately. A daily server-side cron purges
  /// accounts whose `deletion_scheduled_at` is in the past. The user can cancel
  /// during the grace period simply by signing back in.
  Future<void> requestAccountDeletion({String? reason}) async {
    try {
      final scheduledAt = DateTime.now()
          .toUtc()
          .add(const Duration(days: 3))
          .toIso8601String();
      await _client
          .from('profiles')
          .update({
            'deletion_scheduled_at': scheduledAt,
            'deletion_reason': reason,
          })
          .eq('id', _currentUserId);
    } catch (e) {
      AppLogger.error('Error requesting account deletion.', e);
      rethrow;
    }
  }

  /// Cancel a pending soft-deletion by clearing both schedule columns.
  Future<void> cancelScheduledDeletion() async {
    try {
      await _client
          .from('profiles')
          .update({'deletion_scheduled_at': null, 'deletion_reason': null})
          .eq('id', _currentUserId);
    } catch (e) {
      AppLogger.error('Error cancelling scheduled deletion.', e);
      rethrow;
    }
  }

  Future<UserRank?> getUserRank() async {
    final owner = OfflineCache.owner;
    try {
      final response = await _client
          .from('user_ranks')
          .select()
          .eq('created_by', _currentUserId)
          .maybeSingle();

      if (response == null) {
        await OfflineCache.writeList('user_rank_v1', const [], owner: owner);
      } else {
        await OfflineCache.writeList('user_rank_v1', [
          response.cast<String, dynamic>(),
        ], owner: owner);
      }
      final rank = response == null ? null : UserRank.fromJson(response);
      return await _resolveBronzeFallback(rank);
    } catch (e) {
      AppLogger.error('Error getting rank.', e);
      final cached = await OfflineCache.readList('user_rank_v1');
      if (cached == null || cached.isEmpty) return null;
      try {
        return UserRank.fromJson(cached.first);
      } catch (_) {
        return null;
      }
    }
  }

  Future<UserRank?> _resolveBronzeFallback(UserRank? current) async {
    final currentLevel = current?.rankLevel ?? 0;
    final currentName = (current?.rankName ?? '').trim().toLowerCase();
    final alreadyUnlockedBronze =
        currentLevel >= 1 ||
        {
          'bronze',
          'silver',
          'gold',
          'platinum',
          'diamond',
          'immortal',
          'awakened',
        }.contains(currentName);

    if (alreadyUnlockedBronze) return current;

    try {
      // No waiting period. Bronze is earned by *doing the thing* — one
      // completed session — not by having had the app installed for a week.
      // The seven-day gate meant the reward animation celebrated a rank the
      // profile did not actually hold for another six days.
      // Blackout is what earns Bronze now. The frozen Focus history still
      // counts: a user who earned their first session before Focus was removed
      // must not have Bronze taken back from them.
      final completedSessions = await _winStreakRepository
          .completedSessionCount();
      if (completedSessions < 1) return current;

      final streakRow = await _client
          .from('win_streaks')
          .select('current_streak')
          .eq('created_by', _currentUserId)
          .maybeSingle();
      final streak = (streakRow?['current_streak'] as num?)?.toInt() ?? 0;
      final today = DateTime.now().toIso8601String().split('T').first;

      await _client.from('user_ranks').upsert({
        'created_by': _currentUserId,
        'rank_name': 'Bronze',
        'rank_level': 1,
        'total_rank_points': current?.totalRankPoints ?? 0,
        'win_streak_bonus': current?.winStreakBonus ?? streak,
        'previous_rank_name': current?.rankName,
        'last_rank_change_date': today,
      });

      await _client.from('leaderboard_entries').upsert({
        'created_by': _currentUserId,
        'rank_level': 1,
        'rank_name': 'Bronze',
        'win_streak': streak,
        'last_sync_date': DateTime.now().toIso8601String(),
      });

      final freshResponse = await _client
          .from('user_ranks')
          .select()
          .eq('created_by', _currentUserId)
          .maybeSingle();
      if (freshResponse != null) return UserRank.fromJson(freshResponse);

      return UserRank(
        id: current?.id ?? _currentUserId,
        createdBy: _currentUserId,
        rankName: 'Bronze',
        rankLevel: 1,
        screenTimeAvgMinutes: current?.screenTimeAvgMinutes,
        winStreakBonus: current?.winStreakBonus ?? streak,
        totalRankPoints: current?.totalRankPoints ?? 0,
        daysAtCurrentRank: current?.daysAtCurrentRank,
        previousRankName: current?.rankName,
        lastRankChangeDate: today,
        createdAt: current?.createdAt ?? DateTime.now(),
      );
    } catch (e) {
      AppLogger.error('Error resolving local Bronze fallback.', e);
      return current;
    }
  }

  Future<WinStreak?> getWinStreak() async {
    return _winStreakRepository.getOrRepair();
  }

  /// The streak the device holds, for a page's first frame (L39): a record
  /// whose streak is null when the account has none. Null: the device holds
  /// nothing.
  ({WinStreak? streak})? peekWinStreak() =>
      _winStreakRepository.peekWinStreak();

  Future<List<LeaderboardEntry>> getLeaderboard() async {
    final owner = OfflineCache.owner;
    try {
      final response = await _client
          .from('leaderboard_entries')
          .select()
          .order('rank_level', ascending: false)
          .limit(100);
      final raw = _rows(response);
      await OfflineCache.writeList('leaderboard_v1', raw, owner: owner);
      return raw.map(LeaderboardEntry.fromJson).toList();
    } catch (e) {
      AppLogger.error('Error getting leaderboard.', e);
      return peekLeaderboard() ?? [];
    }
  }

  Future<void> refreshLeaderboardForMe() async {
    try {
      // Repair/persist the win streak FIRST so the server rank computation
      // reads the current streak. Otherwise refresh_user_gamification runs on a
      // stale win_streaks row and any streak-driven promotion lags by one
      // refresh.
      await _winStreakRepository.getOrRepair();
      await _client.rpc(
        'refresh_user_gamification',
        params: {'p_user': _currentUserId},
      );
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' ||
          e.message.contains('refresh_user_gamification')) {
        return;
      }
      AppLogger.error('Error refreshing leaderboard metrics.', e);
    } catch (e) {
      AppLogger.error('Error refreshing leaderboard metrics.', e);
    }
  }

  Future<Profile> upsertProfile({String? fullName, String? avatarUrl}) async {
    final user = _client.auth.currentUser!;
    final payload = {
      'id': _currentUserId,
      'email': user.email,
      'full_name': fullName ?? user.userMetadata?['full_name'],
      'avatar_url': avatarUrl,
    };

    final response = await _client
        .from('profiles')
        .upsert(payload)
        .select(_profileColumns)
        .single();

    // Email is a private column, not returned by the select above.
    response['email'] = user.email;
    return Profile.fromJson(response);
  }

  Future<void> updateProfile({String? fullName, String? avatarUrl}) async {
    final payload = <String, dynamic>{};
    if (fullName != null) payload['full_name'] = fullName;
    if (avatarUrl != null) payload['avatar_url'] = avatarUrl;
    if (payload.isEmpty) return;

    final match = {'id': _currentUserId};
    try {
      await _client.from('profiles').update(payload).eq('id', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'profiles',
        type: WriteOpType.update,
        payload: payload,
        match: match,
      );
    }
  }

  Future<List<FriendConnection>> getFriendConnections() async {
    final owner = OfflineCache.owner;
    try {
      final response = await _client
          .from('friend_connections')
          .select()
          .eq('created_by', _currentUserId)
          .order('friend_rank_level', ascending: false)
          .order('friend_win_streak', ascending: false)
          .order('last_updated', ascending: false);
      final raw = _rows(response);
      await OfflineCache.writeList('friends_v1', raw, owner: owner);
      return raw.map(FriendConnection.fromJson).toList();
    } catch (e) {
      AppLogger.error('Error getting friend connections.', e);
      return peekFriendConnections() ?? [];
    }
  }

  Future<void> upsertFriendConnection({
    required String friendEmail,
    String? friendName,
  }) async {
    final normalizedEmail = friendEmail.trim().toLowerCase();
    if (normalizedEmail.isEmpty) {
      throw ArgumentError('Friend email is required.');
    }

    final myEmail = _client.auth.currentUser?.email?.trim().toLowerCase();
    if (myEmail != null && normalizedEmail == myEmail) {
      throw ArgumentError('You cannot add your own account as a friend.');
    }

    String? friendUserId;
    var resolvedName = friendName?.trim() ?? '';
    int? resolvedRankLevel;
    String? resolvedRankName;
    int? resolvedWinStreak;
    var resolvedUpdatedAt = DateTime.now();

    try {
      // Exact-match lookup via a SECURITY DEFINER RPC so the profiles.email
      // column never needs to be client-readable (no email enumeration).
      final matches =
          await _client.rpc(
                'find_friend_by_email',
                params: {'p_email': normalizedEmail},
              )
              as List<dynamic>;
      final profile = matches.isNotEmpty
          ? matches.first as Map<String, dynamic>
          : null;

      if (profile != null) {
        friendUserId = profile['id'] as String?;
        final profileName = (profile['full_name'] as String?)?.trim();
        if (resolvedName.isEmpty &&
            profileName != null &&
            profileName.isNotEmpty) {
          resolvedName = profileName;
        }
      }
    } catch (e) {
      AppLogger.error(
        'Unable to resolve friend profile for $normalizedEmail.',
        e,
      );
    }

    if (friendUserId != null && friendUserId == _currentUserId) {
      throw ArgumentError('You cannot add your own account as a friend.');
    }

    if (friendUserId != null) {
      try {
        final leaderboard = await _client
            .from('leaderboard_entries')
            .select('rank_level, rank_name, win_streak, last_sync_date')
            .eq('created_by', friendUserId)
            .eq('opted_in', true)
            .limit(1)
            .maybeSingle();

        if (leaderboard != null) {
          resolvedRankLevel = (leaderboard['rank_level'] as num?)?.toInt();
          resolvedRankName = leaderboard['rank_name'] as String?;
          resolvedWinStreak = (leaderboard['win_streak'] as num?)?.toInt();
          final lastSyncRaw = leaderboard['last_sync_date'] as String?;
          final parsedLastSync = lastSyncRaw != null
              ? DateTime.tryParse(lastSyncRaw)
              : null;
          if (parsedLastSync != null) {
            resolvedUpdatedAt = parsedLastSync;
          }
        }
      } catch (e) {
        AppLogger.error(
          'Unable to resolve friend leaderboard for $normalizedEmail.',
          e,
        );
      }
    }

    if (resolvedName.isEmpty) {
      resolvedName = normalizedEmail.split('@').first;
    }

    final existing = await _client
        .from('friend_connections')
        .select('id')
        .eq('created_by', _currentUserId)
        .eq('friend_email', normalizedEmail)
        .limit(1)
        .maybeSingle();

    final payload = <String, dynamic>{
      'friend_email': normalizedEmail,
      'friend_name': resolvedName,
      'last_updated': resolvedUpdatedAt.toIso8601String(),
    };
    if (resolvedRankLevel != null) {
      payload['friend_rank_level'] = resolvedRankLevel;
    }
    if (resolvedRankName != null && resolvedRankName.trim().isNotEmpty) {
      payload['friend_rank_name'] = resolvedRankName.trim();
    }
    if (resolvedWinStreak != null) {
      payload['friend_win_streak'] = resolvedWinStreak;
    }

    if (existing == null) {
      await _client.from('friend_connections').insert({
        'created_by': _currentUserId,
        ...payload,
      });
      return;
    }

    await _client
        .from('friend_connections')
        .update(payload)
        .eq('id', existing['id'])
        .eq('created_by', _currentUserId);
  }

  Future<void> deleteFriendConnection(String id) async {
    await _client
        .from('friend_connections')
        .delete()
        .eq('created_by', _currentUserId)
        .eq('id', id);
  }

  Future<Map<String, String>> getPublicIdentityLabelsByUserIds(
    Iterable<String> userIds,
  ) async {
    final owner = OfflineCache.owner;
    final ids = userIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (ids.isEmpty) return {};

    try {
      final response = await _client
          .from('profiles')
          .select('id, full_name')
          .inFilter('id', ids);

      final map = <String, String>{};
      for (final row in (response as List)) {
        final id = (row['id'] as String?)?.trim();
        if (id == null || id.isEmpty) continue;

        final fullName = (row['full_name'] as String?)?.trim();
        if (fullName != null && fullName.isNotEmpty) {
          map[id] = fullName;
        }
      }
      // Added to the names the device already holds: another read asks for
      // other people.
      await OfflineCache.writeMap('identity_labels_v1', {
        ...?OfflineCache.peekMap('identity_labels_v1'),
        ...map,
      }, owner: owner);
      return map;
    } catch (e) {
      AppLogger.error('Error getting public profile labels.', e);
      final held = peekIdentityLabels();
      return {
        for (final id in ids)
          if (held[id] != null) id: held[id]!,
      };
    }
  }

  Future<void> syncFriendConnections() async {
    try {
      final current = await getFriendConnections();
      for (final friend in current) {
        final email = (friend.friendEmail ?? '').trim();
        if (email.isEmpty) continue;
        await upsertFriendConnection(
          friendEmail: email,
          friendName: friend.friendName,
        );
      }
    } catch (e) {
      AppLogger.error('Error syncing friend connections.', e);
    }
  }
}
