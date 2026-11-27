import 'package:ceo_os/features/auth/sign_in_shortcut.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which door the user came through, recorded by the door itself.
///
/// Signing up and signing in are opposite intentions, and every attempt to
/// infer them afterwards has failed the same way: "this account has no
/// configuration on the server" is true of a brand-new account, of one whose
/// first write has not landed, and of one signing in on a second device. Each
/// time, the checklist ended up in front of somebody who was only logging in.
/// The intent is now stated, once, by the action that carries it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('nothing is marked by default', () async {
    expect(await SignInShortcut.consume(), isFalse);
  });

  test('the shortcut is remembered until it is read', () async {
    await SignInShortcut.mark();
    expect(await SignInShortcut.consume(), isTrue);
  });

  test('it answers for exactly one sign-in', () async {
    // Otherwise a mark left behind would silently disarm the guide for the
    // next account to appear on this device — including one that just signed
    // up and is owed its checklist.
    await SignInShortcut.mark();
    await SignInShortcut.consume();

    expect(await SignInShortcut.consume(), isFalse);
  });

  test('a mark left over from a killed session is not spent later', () async {
    // Tap the link, land on the login screen, kill the app. Coming back lands
    // in onboarding, which clears it — otherwise the mark would be consumed by
    // the sign-*up* at the end and disarm the checklist that sign-up is owed.
    await SignInShortcut.mark();

    // What the setup screen does on entry.
    await SignInShortcut.clear();

    expect(await SignInShortcut.consume(), isFalse);
  });

  test('backing out of the login screen drops it', () async {
    // The user tapped the link, thought better of it, and is carrying on with
    // onboarding. Their sign-up must not be mistaken for a sign-in.
    await SignInShortcut.mark();
    await SignInShortcut.clear();

    expect(await SignInShortcut.consume(), isFalse);
  });
}
