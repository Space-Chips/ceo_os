import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'offline_cache.dart';

/// SharedPreferences read and written under one account's namespace.
///
/// Anything the app remembers *about a user* — what they configured, what they
/// have already been walked through — has to be keyed by that user. Unscoped,
/// it says the wrong thing twice: a second account on the same device inherits
/// the first one's history, and the same account on a second device starts from
/// nothing.
///
/// The convention (`<base>::<userId>`) lives here because it was already spelt
/// out in three places, and one of them had been left out of it entirely.
class UserScopedPrefs {
  /// Namespace used when nobody is signed in.
  ///
  /// Two very different things end up here, and they are handled by two
  /// different methods. Values written *before accounts were scoped at all* are
  /// unattributed and are picked up by [adoptLegacy], which deliberately skips
  /// guests. Values written *deliberately by a guest* — the control centre
  /// somebody builds during onboarding, before they are asked to sign up — are
  /// picked up by [adoptGuest], because there the guest and the account that
  /// appears a moment later are provably the same person.
  static const String guestId = 'guest';

  final SharedPreferences _prefs;

  /// The account these keys belong to — [guestId] when there is none.
  final String userId;

  const UserScopedPrefs._(this._prefs, this.userId);

  static Future<UserScopedPrefs> open({
    SharedPreferences? prefs,
    String? userId,
  }) async {
    return UserScopedPrefs._(
      prefs ?? await SharedPreferences.getInstance(),
      userId ?? currentUserId(),
    );
  }

  /// The same, without waiting, from the preferences already in memory (see
  /// [OfflineCache.warmUp]): for a page's first frame (L39). Null before the
  /// preferences are loaded.
  static UserScopedPrefs? peek() {
    final prefs = OfflineCache.memory;
    return prefs == null ? null : UserScopedPrefs._(prefs, currentUserId());
  }

  /// `Supabase.instance` *throws* when the client has not been initialised,
  /// rather than handing back a null user, so the fallback covers both that and
  /// a signed-out session. Reading a preference is never worth taking a caller
  /// down with it.
  static String currentUserId() {
    try {
      return Supabase.instance.client.auth.currentUser?.id ?? guestId;
    } catch (_) {
      return guestId;
    }
  }

  bool get isGuest => userId == guestId;

  String key(String base) => '$base::$userId';

  bool? getBool(String base) => _prefs.getBool(key(base));

  List<String>? getStringList(String base) => _prefs.getStringList(key(base));

  String? getString(String base) => _prefs.getString(key(base));

  Future<void> setBool(String base, bool value) =>
      _prefs.setBool(key(base), value);

  Future<void> setString(String base, String value) =>
      _prefs.setString(key(base), value);

  Future<void> setStringList(String base, List<String> value) =>
      _prefs.setStringList(key(base), value);

  Future<void> remove(String base) => _prefs.remove(key(base));

  /// Hands this user the values written before these keys were scoped, then
  /// deletes the originals.
  ///
  /// Whoever is signed in the first time the scoped code runs is the person
  /// those values are about — nothing else on the device can say otherwise. So
  /// they are adopted, and that is what stops an update from replaying a guide
  /// the user already walked. Deleting the originals in the same breath is the
  /// other half: the next account to sign in on this device finds nothing left
  /// to inherit, and is asked properly.
  ///
  /// Skipped entirely for a guest. Spending an unattributed value on the
  /// `guest` scope would burn it — the real user signing in a moment later
  /// would find the legacy keys already gone.
  ///
  /// A value already present under the scoped key wins: the legacy one is
  /// older by construction, and re-adopting it would undo real progress.
  Future<void> adoptLegacy(Iterable<String> bases) async {
    if (isGuest) return;
    for (final base in bases) {
      final legacy = _prefs.get(base);
      if (legacy != null && _prefs.get(key(base)) == null) {
        await _write(key(base), legacy);
      }
      await _prefs.remove(base);
    }
  }

  /// Hands this account everything the guest built just before signing up.
  ///
  /// Onboarding now designs the control centre *first* and asks for an account
  /// last, so the whole configuration is written under [guestId] by someone who
  /// does not exist yet. The moment they sign up, that work is theirs — nobody
  /// else has touched this device since — and without this it would vanish at
  /// exactly the point they committed to the product.
  ///
  /// Unlike [adoptLegacy] this is called explicitly, at account creation, and
  /// never on a plain sign-in: someone signing into an existing account keeps
  /// that account's configuration, which is authoritative and follows them
  /// across devices. Guest values are cleared either way, so the next person to
  /// sign up on this device does not inherit a stranger's choices.
  ///
  /// A value already under the account's scope wins — an account that has
  /// configured itself elsewhere is not overwritten by a guest draft.
  Future<void> adoptGuest(Iterable<String> bases) async {
    if (isGuest) return;
    for (final base in bases) {
      final guestKey = '$base::$guestId';
      final guestValue = _prefs.get(guestKey);
      if (guestValue != null && _prefs.get(key(base)) == null) {
        await _write(key(base), guestValue);
      }
      await _prefs.remove(guestKey);
    }
  }

  /// Throws away what a guest built, without handing it to anyone.
  ///
  /// The other half of [adoptGuest], for the user who interrupts onboarding to
  /// sign into an account they already have: their account already knows how it
  /// is configured, and the half-built draft on this device must not outlive
  /// the decision to abandon it.
  static Future<void> discardGuest(
    Iterable<String> bases, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    for (final base in bases) {
      await store.remove('$base::$guestId');
    }
  }

  Future<void> _write(String key, Object value) async {
    switch (value) {
      case final bool v:
        await _prefs.setBool(key, v);
      case final int v:
        await _prefs.setInt(key, v);
      case final double v:
        await _prefs.setDouble(key, v);
      case final String v:
        await _prefs.setString(key, v);
      case final List<Object?> v:
        await _prefs.setStringList(key, v.whereType<String>().toList());
    }
  }
}
