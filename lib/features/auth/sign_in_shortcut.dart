import 'package:shared_preferences/shared_preferences.dart';

/// Which door the user came through.
///
/// An account can be reached two ways, and they mean opposite things. Signing
/// *up* is the last step of onboarding: the control centre is built, the guide
/// is armed, and both are waiting to be handed to the account about to exist.
/// Signing *in* is the shortcut out of onboarding: the account already has
/// whatever it has, and the point of the door is to skip all of it.
///
/// Nothing else can tell them apart. "This account has no configuration on the
/// server" is also true of a brand-new one, of one whose first write has not
/// landed, and of one signing in on a second device — which is why deciding
/// from that flag kept putting the checklist in front of people who were only
/// logging in. So the intent is recorded by the one action that carries it,
/// and read once on the other side.
///
/// Device-scoped and deliberately outside [UserScopedPrefs]: it is written
/// before anyone knows which account is about to appear.
class SignInShortcut {
  static const _key = 'auth.entered_by_sign_in.v1';

  /// The user chose "already have an account".
  static Future<void> mark() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, true);
    } catch (_) {
      // Best effort. Failing here costs a checklist shown once, not an account.
    }
  }

  /// Reads the mark and clears it, so it answers for exactly one sign-in.
  static Future<bool> consume() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final marked = prefs.getBool(_key) ?? false;
      if (marked) await prefs.remove(_key);
      return marked;
    } catch (_) {
      return false;
    }
  }

  /// Dropped without being acted on — the user backed out of the login screen
  /// and is carrying on with onboarding after all.
  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}
