import 'package:ceo_os/core/providers/auth_provider.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/features/auth/auth_support.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Signing up with an address that already has an account must be refused.
///
/// Supabase will not say so. With email confirmation on, it answers a known
/// address with a *success* carrying a decoy user — deliberately, so nobody can
/// probe the service for registered addresses. Taken at face value, the app
/// walked the user to the code screen to wait for an email that never comes.
///
/// The decoy has no identities, and a genuine new account always has one. That
/// is the whole signal, so it is worth pinning: nothing in the response says
/// "taken", and a future SDK that changes this shape would break the check
/// silently.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  test('the refusal is a type, not a message to be parsed', () {
    // Every other auth error is recognised by matching the server's wording.
    // This one has no wording — the server reports success — so the app raises
    // its own error, and the humaniser must know it by type.
    final language = LanguageProvider();
    addTearDown(language.dispose);

    final message = humanizeAuthError(
      const EmailAlreadyRegistered(),
      language: language,
    );

    expect(message, isNot(contains('EmailAlreadyRegistered')));
    expect(message, isNot(contains('auth_error_email_taken')));
    // Either language: the harness picks one, the guarantee is the same.
    expect(
      RegExp('account|compte').hasMatch(message.toLowerCase()),
      isTrue,
      reason: 'the refusal has to name what already exists',
    );
  });

  test('it points at the way in, not just at the wall', () {
    // A refusal that does not say what to do instead leaves the user stuck on
    // the last screen of onboarding with an address they cannot use.
    final language = LanguageProvider();
    addTearDown(language.dispose);

    final message = humanizeAuthError(
      const EmailAlreadyRegistered(),
      language: language,
    ).toLowerCase();

    expect(
      RegExp('sign in|connexion').hasMatch(message),
      isTrue,
      reason: 'the refusal has to name the door that does work',
    );
  });
}
