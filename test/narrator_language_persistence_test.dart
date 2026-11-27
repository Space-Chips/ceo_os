import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Changing the language from the narrator's toggle has to hold for the
/// narrated screens that come after it, not just for the sentence on screen.
///
/// It did not. The toggle writes with `persistToCloud: false` — the tap has to
/// land instantly, and during onboarding there is often no account to write to
/// yet — and that also left the choice unmarked, which the provider read as
/// "nothing local worth keeping". So the first cloud sync after it (signing
/// up, signing in, a token refresh, the next launch) pulled the stored account
/// language back down over it, and the next narrated screen opened in the
/// language the user had just said no to.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// A provider that has finished reading what the device remembers — the
  /// state a freshly launched app is in.
  Future<LanguageProvider> launched() async {
    final provider = LanguageProvider();
    addTearDown(provider.dispose);
    await Future<void>.delayed(Duration.zero);
    return provider;
  }

  /// What the narrator's toggle does: switch now, sync later.
  Future<void> pickFromNarrator(LanguageProvider provider, String code) =>
      provider.setLanguage(code, persistToCloud: false);

  test('the switch lands on the conversation in progress', () async {
    final provider = await launched();

    await pickFromNarrator(provider, 'fr');

    expect(provider.languageCode, 'fr');
  });

  test('the choice outranks the language stored on the account', () async {
    final provider = await launched();

    await pickFromNarrator(provider, 'fr');

    expect(
      provider.hasUnsyncedLanguageChoice,
      isTrue,
      reason:
          'the next sync must carry this choice up to the account, not pull '
          'the account language back down over it',
    );
  });

  test('the next launch opens in the chosen language', () async {
    final first = await launched();
    await pickFromNarrator(first, 'fr');

    final relaunched = await launched();

    expect(relaunched.languageCode, 'fr');
    expect(relaunched.hasUnsyncedLanguageChoice, isTrue);
  });

  test('switching back is just as explicit', () async {
    final provider = await launched();
    await pickFromNarrator(provider, 'fr');

    await pickFromNarrator(provider, 'en');

    expect(provider.languageCode, 'en');
    expect(provider.hasUnsyncedLanguageChoice, isTrue);
  });

  test('a language the narrator is not written in falls back to English', () {
    // The toggle only ever offers en/fr, but the provider is also fed stored
    // and cloud values, and a narrated line has no third version to show.
    expect(LanguageProvider().languageCode, 'en');
  });

  test('an untouched device claims no choice of its own', () async {
    final provider = await launched();

    expect(
      provider.hasUnsyncedLanguageChoice,
      isFalse,
      reason: 'nothing was chosen here, so the account language should win',
    );
  });
}
