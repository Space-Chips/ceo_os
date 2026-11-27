import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../core/access/screen_time_home.dart';
import 'package:provider/provider.dart';

import '../../components/components.dart';
import '../../core/models/user_models.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/rank_art.dart';
import '../../components/ambient_backdrop.dart';
import '../../components/skeleton.dart';

enum _BoardTab { global, friends }

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key, this.users});

  /// Where the board, the friends and the names are read. The repository
  /// unless a test says otherwise.
  final UserRepository? users;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  late final UserRepository _repository = widget.users ?? UserRepository();

  _BoardTab _tab = _BoardTab.friends;

  /// Set once the first read is done. Until then the page stands as its
  /// skeleton; it never goes back to it.
  bool _hasLoaded = false;

  /// Whether the global board has been read once, here or on an earlier visit.
  bool _globalRead = false;
  List<LeaderboardEntry> _global = const [];
  List<FriendConnection> _friends = const [];
  Map<String, String> _identityLabels = const {};
  String? _myUserId;

  @override
  void initState() {
    super.initState();
    // The board and the friends the device holds are on the first frame (L39);
    // the reads below only bring them up to date.
    // The page opens on the friends, which the device knows; the global board
    // is other people's, and a device that never read it keeps its bones until
    // it does.
    final global = _repository.peekLeaderboard();
    final friends = _repository.peekFriendConnections();
    if (friends != null) {
      _apply(
        global ?? const [],
        friends,
        _repository.peekIdentityLabels(),
        globalRead: global != null,
      );
    }
    _load();
  }

  String _t(String key) => context.read<LanguageProvider>().t(key);

  String _localizedRankName(String rankName) {
    final canonical = RankArt.displayName(rankName).toLowerCase();
    switch (canonical) {
      case 'awakened':
        return _t('rank_awakened');
      case 'immortal':
        return _t('rank_immortal');
      case 'diamond':
        return _t('rank_diamond');
      case 'platinum':
        return _t('rank_platinum');
      case 'gold':
        return _t('rank_gold');
      case 'silver':
        return _t('rank_silver');
      case 'bronze':
        return _t('rank_bronze');
      case 'asleep':
      default:
        return _t('rank_asleep');
    }
  }

  Future<void> _load() async {
    await _repository.refreshLeaderboardForMe();
    final (globalRaw, friends) = await (
      _repository.getLeaderboard(),
      _repository.getFriendConnections(),
    ).wait;
    final labels = await _repository.getPublicIdentityLabelsByUserIds(
      _ranked(globalRaw).map((e) => e.createdBy),
    );
    if (!mounted) return;
    setState(() => _apply(globalRaw, friends, labels, globalRead: true));
  }

  static List<LeaderboardEntry> _ranked(List<LeaderboardEntry> entries) =>
      entries.where((e) => e.optedIn).toList()..sort((a, b) {
        final byLevel = (b.rankLevel ?? 0).compareTo(a.rankLevel ?? 0);
        if (byLevel != 0) return byLevel;
        final byStreak = (b.winStreak ?? 0).compareTo(a.winStreak ?? 0);
        if (byStreak != 0) return byStreak;
        return a.createdBy.compareTo(b.createdBy);
      });

  void _apply(
    List<LeaderboardEntry> global,
    List<FriendConnection> friends,
    Map<String, String> labels, {
    required bool globalRead,
  }) {
    _globalRead = globalRead;
    // Your own id is the session's: no read needed to know who you are.
    _myUserId = _repository.currentUserIdOrNull;
    _global = _ranked(global);
    _friends = friends;
    _identityLabels = labels;
    _hasLoaded = true;
  }

  String _identity(LeaderboardEntry entry) {
    if (_myUserId != null && entry.createdBy == _myUserId) {
      return context
          .read<LanguageProvider>()
          .t('leaderboard_you')
          .toUpperCase();
    }
    final resolved = _identityLabels[entry.createdBy];
    if (resolved != null && resolved.trim().isNotEmpty) {
      return resolved.trim().toUpperCase();
    }
    return entry.createdBy.substring(0, 8).toUpperCase();
  }

  String _friendLabel(FriendConnection friend) {
    final name = (friend.friendName ?? '').trim();
    if (name.isNotEmpty) return name.toUpperCase();
    final email = (friend.friendEmail ?? '').trim();
    if (email.isNotEmpty) return email.split('@').first.toUpperCase();
    return context
        .read<LanguageProvider>()
        .t('leaderboard_friend')
        .toUpperCase();
  }

  int? _myGlobalPosition() {
    if (_myUserId == null) return null;
    final index = _global.indexWhere((entry) => entry.createdBy == _myUserId);
    if (index < 0) return null;
    return index + 1;
  }

  LeaderboardEntry? _myGlobalEntry() {
    if (_myUserId == null) return null;
    for (final entry in _global) {
      if (entry.createdBy == _myUserId) return entry;
    }
    return null;
  }

  Future<void> _inviteFriends() async {
    final inviter = _myUserId ?? 'invite';
    final appStoreUrl = 'https://apps.apple.com/app/id6760942950?ref=$inviter';
    await Clipboard.setData(
      ClipboardData(text: '${_t('l16_invite_share_text')} $appStoreUrl'),
    );
    if (!mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(_t('l16_invite_ready')),
        content: Text(_t('l16_invite_link_copied')),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: Text(_t('ok')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    context.watch<LanguageProvider>().languageCode;
    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: AmbientBackdrop(
        child: SafeArea(
          child: SkeletonSwap(
            loading: !_hasLoaded,
            // The position bar is drawn below the board, never over it: the
            // last row and the invitation stay clear of it on every phone.
            skeleton: (_) => Column(
              children: [
                Expanded(child: _board(loaded: false)),
                _yourPositionBar(),
              ],
            ),
            child: (_) {
              final myPosition = _myGlobalPosition();
              final myEntry = _myGlobalEntry();
              return Column(
                children: [
                  Expanded(child: _board(loaded: true)),
                  if (myPosition != null && myEntry != null)
                    _yourPositionBar(position: myPosition, entry: myEntry),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// The board, or before the first read its skeleton: the bar, the title, the
  /// tabs and the frame of each row are real; who stands in each row is a
  /// bone, for a typical number of rows.
  Widget _board({required bool loaded}) {
    return ListView(
      physics: loaded ? null : const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      children: [
        _topBar(),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(
              CupertinoIcons.rosette,
              size: 32,
              color: AppColors.rankAccent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _t('leaderboard_title'),
                style: AppTypography.largeTitle.copyWith(
                  fontSize: 32,
                  color: AppColors.label,
                  fontWeight: FontWeight.w700,
                  height: 0.95,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _tabs(),
        const SizedBox(height: 16),
        if (_tab == _BoardTab.global)
          ..._globalBody(loaded: loaded && _globalRead),
        if (_tab == _BoardTab.friends) ..._friendsBody(loaded: loaded),
      ],
    );
  }

  Widget _topBar() {
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            minimumSize: Size.zero,
            onPressed: () => goToScreenTimeHome(context),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.back,
                  size: 20,
                  color: AppColors.secondaryLabel,
                ),
                const SizedBox(width: 4),
                Text(
                  _t('screen_time'),
                  style: AppTypography.mono.copyWith(
                    fontSize: 16,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            minimumSize: const Size(44, 44),
            onPressed: () => context.go('/home'),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.house,
                  size: 20,
                  color: AppColors.secondaryLabel,
                ),
                const SizedBox(width: 4),
                Text(
                  _t('home'),
                  style: AppTypography.mono.copyWith(
                    fontSize: 16,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabs() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: _LeaderboardPressScale(
              onTap: () => setState(() => _tab = _BoardTab.global),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: _tab == _BoardTab.global
                      ? AppColors.accentSurfaceSoft
                      : AppColors.topBarControlBackground.withValues(alpha: 0),
                ),
                child: Center(
                  child: Text(
                    _t('leaderboard_global_tab'),
                    style: AppTypography.callout.copyWith(
                      fontSize: 14,
                      color: AppColors.label.withValues(
                        alpha: _tab == _BoardTab.global ? 1 : 0.7,
                      ),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _LeaderboardPressScale(
              onTap: () => setState(() => _tab = _BoardTab.friends),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: _tab == _BoardTab.friends
                      ? AppColors.accentSurfaceSoft
                      : AppColors.topBarControlBackground.withValues(alpha: 0),
                ),
                child: Center(
                  child: Text(
                    _t('leaderboard_friends_tab'),
                    style: AppTypography.callout.copyWith(
                      fontSize: 14,
                      color: AppColors.label.withValues(
                        alpha: _tab == _BoardTab.friends ? 1 : 0.7,
                      ),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Lengths of the placeholder names and rank lines, as a share of their
  /// column: uneven, like real names.
  static const List<(double, double)> _rowBoneWidths = [
    (0.46, 0.7),
    (0.62, 0.6),
    (0.38, 0.74),
    (0.54, 0.58),
    (0.42, 0.66),
    (0.58, 0.62),
  ];

  List<Widget> _globalBody({required bool loaded}) {
    return [
      Text(
        _t('leaderboard_top_performers'),
        style: AppTypography.overline.copyWith(
          fontSize: 14,
          color: AppColors.label,
          fontWeight: FontWeight.w600,
          letterSpacing: 2,
        ),
      ),
      const SizedBox(height: 10),
      if (!loaded)
        Skeleton(
          child: Column(
            children: [
              for (final (i, widths) in _rowBoneWidths.indexed)
                _boardRow(index: i + 1, boneWidths: widths),
            ],
          ),
        )
      else if (_global.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 90),
          child: Center(
            child: Text(
              _t('leaderboard_empty'),
              style: AppTypography.callout.copyWith(
                fontSize: 16,
                color: AppColors.secondaryLabel.withValues(alpha: 0.8),
              ),
            ),
          ),
        )
      else
        ..._global.take(20).toList().asMap().entries.map(
          (entry) => _boardRow(
            index: entry.key + 1,
            name: _identity(entry.value),
            rankName: entry.value.rankName ?? _t('rank_asleep'),
            streak: entry.value.winStreak ?? 0,
            level: entry.value.rankLevel ?? 1,
          ),
        ),
    ];
  }

  /// One row of the board. Without a [name] (not read yet) its frame and
  /// position are drawn and who stands there is bones of [boneWidths].
  Widget _boardRow({
    required int index,
    String? name,
    String? rankName,
    int streak = 0,
    int? level,
    (double, double) boneWidths = (0.5, 0.65),
  }) {
    final nameStyle = AppTypography.callout.copyWith(
      fontSize: 14,
      color: AppColors.label,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _LeaderboardPressScale(
        onTap: () {},
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: _leaderboardRowDecoration(
            borderColor: _positionBorderColor(index),
          ),
          child: Row(
            children: [
              _positionBadge(index),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (name == null)
                      FractionallySizedBox(
                        widthFactor: boneWidths.$1,
                        child: Bone.text(nameStyle),
                      )
                    else
                      Text(name, style: nameStyle),
                    const SizedBox(height: 3),
                    _rankSummary(
                      name == null ? null : rankName,
                      streak,
                      boneWidth: boneWidths.$2,
                    ),
                  ],
                ),
              ),
              _levelBadge(name == null ? null : level ?? 1),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _friendsBody({required bool loaded}) {
    final countStyle = AppTypography.callout.copyWith(
      fontSize: 20,
      color: AppColors.label,
      fontWeight: FontWeight.w600,
    );
    return [
      Row(
        children: [
          Icon(CupertinoIcons.person_2, size: 24, color: AppColors.accentIcon),
          const SizedBox(width: 8),
          if (loaded)
            Text(
              _t(
                'leaderboard_your_friends_count',
              ).replaceAll('{count}', '${_friends.length}'),
              style: countStyle,
            )
          else
            _friendsCountBone(countStyle),
        ],
      ),
      const SizedBox(height: 12),
      if (!loaded)
        for (final (i, widths) in _rowBoneWidths.take(3).indexed)
          _boardRow(index: i + 1, boneWidths: widths)
      else if (_friends.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 70),
          child: Column(
            children: [
              Icon(
                CupertinoIcons.person_2,
                size: 56,
                color: AppColors.secondaryLabel.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),
              Text(
                _t('leaderboard_no_friends'),
                style: AppTypography.callout.copyWith(
                  fontSize: 16,
                  color: AppColors.secondaryLabel.withValues(alpha: 0.8),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _t('leaderboard_add_friends_hint'),
                style: AppTypography.footnote.copyWith(
                  fontSize: 13,
                  color: AppColors.tertiaryLabel.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        )
      else
        ..._friends.asMap().entries.map(
          (entry) => _boardRow(
            index: entry.key + 1,
            name: _friendLabel(entry.value),
            rankName: entry.value.friendRankName ?? _t('rank_asleep'),
            streak: entry.value.friendWinStreak ?? 0,
            level: entry.value.friendRankLevel ?? 1,
          ),
        ),
      const SizedBox(height: 14),
      // The invitation carries the account's id, which the first read brings:
      // the button is shown at once but answers only then.
      IgnorePointer(
        ignoring: !loaded,
        child: _LeaderboardActionButton(
          label: _t('l16_invite_friends'),
          onTap: _inviteFriends,
        ),
      ),
    ];
  }

  /// The friends title before they are read: its words are real; the count
  /// and its parentheses are one bone, so nothing reads as an empty count.
  Widget _friendsCountBone(TextStyle style) {
    final template = _t('leaderboard_your_friends_count');
    final at = template.indexOf('{count}');
    if (at < 0) return Text(template, style: style);
    final open = template.lastIndexOf('(', at);
    final close = template.indexOf(')', at);
    final hasParens = open >= 0 && close > at;
    final before = template.substring(0, hasParens ? open : at).trimRight();
    final after = template.substring(
      hasParens ? close + 1 : at + '{count}'.length,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(before, style: style),
        const SizedBox(width: 6),
        Bone.text(style, width: 26),
        if (after.trim().isNotEmpty) Text(after, style: style),
      ],
    );
  }

  /// A position in its disc; a bone inside the disc while [index] is not read.
  Widget _positionBadge(int? index) {
    final style = AppTypography.caption1.copyWith(
      fontSize: 14,
      color: AppColors.label,
      fontWeight: FontWeight.w700,
    );
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.topBarControlBackground,
        border: Border.all(
          color:
              (index == null ? null : _positionBorderColor(index)) ??
              AppColors.topBarControlBackground.withValues(alpha: 0),
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: index == null
          ? Bone.text(style, width: 10)
          : Text('$index', style: style),
    );
  }

  Color? _positionBorderColor(int index) {
    if (index == 1) {
      return Color.lerp(
        AppColors.warning,
        AppColors.rankAccent,
        0.3,
      )!.withValues(alpha: 0.35);
    }
    if (index == 2) {
      return Color.lerp(
        AppColors.label,
        AppColors.secondaryLabel,
        0.55,
      )!.withValues(alpha: 0.28);
    }
    if (index == 3) {
      return Color.lerp(
        AppColors.rankAccent,
        AppColors.warning,
        0.62,
      )!.withValues(alpha: 0.35);
    }
    return null;
  }

  /// The level, in its pill; a bone inside the pill while [level] is not read.
  Widget _levelBadge(int? level) {
    final style = AppTypography.caption2.copyWith(
      fontSize: 12,
      color: AppColors.label,
      fontWeight: FontWeight.w600,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.topBarControlBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: level == null
          ? Bone.text(style, width: 15)
          : Text('L$level', style: style),
    );
  }

  BoxDecoration _leaderboardRowDecoration({Color? borderColor}) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.cardBackgroundAlt, AppColors.cardBase],
      ),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: borderColor ?? AppColors.border, width: 1),
      boxShadow: [
        BoxShadow(
          color: AppColors.black.withValues(alpha: 0.45),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  /// The account's own row, under the board. Before the first read its
  /// label and frame are real and where it stands is bones.
  Widget _yourPositionBar({int? position, LeaderboardEntry? entry}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.cardBackgroundAlt, AppColors.cardBase],
        ),
        border: Border(
          top: BorderSide(color: AppColors.borderStrong, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: _leaderboardRowDecoration(
            borderColor: AppColors.selectionOutline,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t('leaderboard_your_position'),
                style: AppTypography.caption1.copyWith(
                  fontSize: 12,
                  color: AppColors.secondaryLabel.withValues(alpha: 0.7),
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _positionBadge(entry == null ? null : position),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _t('leaderboard_you').toUpperCase(),
                      style: AppTypography.callout.copyWith(
                        fontSize: 14,
                        color: AppColors.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _levelBadge(entry == null ? null : entry.rankLevel ?? 1),
                ],
              ),
              const SizedBox(height: 4),
              _rankSummary(
                entry == null ? null : entry.rankName ?? _t('rank_asleep'),
                entry?.winStreak ?? 0,
                boneWidth: 0.6,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The rank and the streak on one line; bones of [boneWidth] (a share of
  /// the line) while [rankName] is not read.
  Widget _rankSummary(String? rankName, int streak, {double boneWidth = 0.65}) {
    final style = AppTypography.footnote.copyWith(
      fontSize: 13,
      color: AppColors.secondaryLabel.withValues(alpha: 0.72),
    );
    return Row(
      children: [
        if (rankName == null)
          const SizedBox.square(
            dimension: 16,
            child: Center(child: Bone.circle(size: 14)),
          )
        else
          RankArt(rankName: rankName, size: RankArtSize.xs, dimension: 16),
        const SizedBox(width: 6),
        Expanded(
          child: rankName == null
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: boneWidth,
                    child: Bone.text(style),
                  ),
                )
              : Text(
                  _t('l16_rank_streak_line')
                      .replaceAll('{rank}', rankName)
                      .replaceAll('{streak}', '$streak'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
        ),
      ],
    );
  }
}

class _LeaderboardPressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _LeaderboardPressScale({required this.child, required this.onTap});

  @override
  State<_LeaderboardPressScale> createState() => _LeaderboardPressScaleState();
}

class _LeaderboardPressScaleState extends State<_LeaderboardPressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 1.01 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onTap,
          child: widget.child,
        ),
      ),
    );
  }
}

class _LeaderboardActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _LeaderboardActionButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final inviteGradient = AppColors.isCarbonSystem
        ? [
            Color.alphaBlend(
              AppColors.focusControlAccent.withValues(alpha: 0.74),
              AppColors.cardBackgroundStrong,
            ),
            Color.alphaBlend(
              AppColors.familyCreateAccent.withValues(alpha: 0.54),
              AppColors.cardBackgroundStrong,
            ),
          ]
        : AppColors.buttonGradient;
    return _LeaderboardPressScale(
      onTap: onTap,
      child: AnimatedScale(
        scale: 1,
        duration: const Duration(milliseconds: 120),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Color(0xFF4C7DFF), Color(0xFF9B4DFF)],
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(CupertinoIcons.share, color: AppColors.onAccent, size: 18),
              const SizedBox(width: 8),
              Text(
                label,
                style: AppTypography.callout.copyWith(
                  fontSize: 16,
                  color: AppColors.onAccent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
