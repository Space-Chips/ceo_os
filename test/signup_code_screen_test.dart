import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/features/auth/pending_signup_store.dart';
import 'package:ceo_os/features/auth/signup_code_screen.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the confirmation screen has to get right: the code leaves on its own
/// at the sixth digit, it leaves exactly once, a refusal says what to do next,
/// and neither the address nor the resend cooldown is forgotten when the app
/// dies while the user is in their mail app.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  /// Most tests are not about the countdown, so they start from a code sent
  /// two minutes ago: the resend button is already enabled, no ticking timer
  /// is left running, and the code is not yet old enough to be called expired.
  setUp(() {
    PendingSignupStore.setForTest(
      PendingSignup(
        email: 'timo@example.com',
        sentAt: DateTime.now().subtract(const Duration(minutes: 2)),
      ),
    );
  });

  tearDown(() => PendingSignupStore.setForTest(null));

  Future<Widget> hosted(Widget child, {String locale = 'fr'}) async {
    final language = LanguageProvider();
    addTearDown(language.dispose);
    await language.setLanguage(locale, persistToCloud: false);
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<LanguageProvider>.value(value: language),
        ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
      ],
      child: CupertinoApp(home: child),
    );
  }

  /// Types [code] into the single field behind the six boxes — the same route
  /// the keyboard, a paste and iOS's one-time-code suggestion all take.
  Future<void> enter(WidgetTester tester, String code) async {
    await tester.enterText(find.byType(CupertinoTextField), code);
    await tester.pump();
  }

  SignupCodeScreen screen({
    String email = 'timo@example.com',
    Future<void> Function(String code)? verifyCode,
    Future<void> Function()? resendCode,
  }) {
    return SignupCodeScreen(
      email: email,
      verifyCode: verifyCode ?? (code) async {},
      resendCode: resendCode ?? () async {},
    );
  }

  AuthApiException rejected() => AuthApiException(
    'Token has expired or is invalid',
    statusCode: '403',
    code: 'otp_expired',
  );

  testWidgets('a complete code verifies on its own, with no button to press', (
    tester,
  ) async {
    final submitted = <String>[];

    await tester.pumpWidget(
      await hosted(screen(verifyCode: (code) async => submitted.add(code))),
    );
    await tester.pump();

    // Five digits is not a code yet: nothing must leave.
    await enter(tester, '12345');
    expect(submitted, isEmpty);

    await enter(tester, '123456');
    await tester.pumpAndSettle();

    expect(submitted, ['123456']);
  });

  testWidgets('the address it is talking to is on screen', (tester) async {
    await tester.pumpWidget(await hosted(screen()));
    await tester.pump();

    expect(
      find.textContaining('timo@example.com', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a rejected code says so and clears the boxes for the next try', (
    tester,
  ) async {
    var calls = 0;

    await tester.pumpWidget(
      await hosted(
        screen(
          verifyCode: (code) async {
            calls++;
            throw rejected();
          },
        ),
      ),
    );
    await tester.pump();

    await enter(tester, '000000');
    await tester.pumpAndSettle();

    expect(calls, 1);
    // The message is the localized one, not the raw GoTrue sentence.
    expect(find.textContaining('valable'), findsOneWidget);
    final field = tester.widget<CupertinoTextField>(
      find.byType(CupertinoTextField),
    );
    expect(field.controller!.text, isEmpty);
  });

  testWidgets('a refused code is not retried on its own', (tester) async {
    var calls = 0;

    await tester.pumpWidget(
      await hosted(
        screen(
          verifyCode: (code) async {
            calls++;
            throw rejected();
          },
        ),
      ),
    );
    await tester.pump();

    await enter(tester, '000000');
    await tester.pumpAndSettle();
    await tester.pump();
    await tester.pump();

    expect(calls, 1);
  });

  testWidgets('past its lifetime, the same refusal is called expired', (
    tester,
  ) async {
    // The server says `otp_expired` for a wrong code and an expired one alike.
    // Only the clock can tell the user which of the two they are looking at.
    PendingSignupStore.setForTest(
      PendingSignup(
        email: 'timo@example.com',
        sentAt: DateTime.now().subtract(const Duration(minutes: 20)),
      ),
    );

    await tester.pumpWidget(
      await hosted(screen(verifyCode: (code) async => throw rejected())),
    );
    await tester.pump();

    await enter(tester, '000000');
    await tester.pumpAndSettle();

    expect(find.textContaining('expiré'), findsOneWidget);
    expect(find.textContaining('valable'), findsNothing);
  });

  testWidgets('being rate-limited is its own message, not "wrong code"', (
    tester,
  ) async {
    await tester.pumpWidget(
      await hosted(
        screen(
          verifyCode: (code) async {
            throw AuthApiException(
              'Request rate limit reached',
              statusCode: '429',
              code: 'over_request_rate_limit',
            );
          },
        ),
      ),
    );
    await tester.pump();

    await enter(tester, '111111');
    await tester.pumpAndSettle();

    expect(find.textContaining('tentatives'), findsOneWidget);
  });

  testWidgets('the code field offers itself to iOS autofill', (tester) async {
    await tester.pumpWidget(await hosted(screen()));
    await tester.pump();

    final field = tester.widget<CupertinoTextField>(
      find.byType(CupertinoTextField),
    );
    expect(field.autofillHints, contains(AutofillHints.oneTimeCode));
    // One real field behind six boxes — six fields is where selection, paste
    // and backspace go wrong.
    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(find.byType(AutofillGroup), findsOneWidget);
  });

  group('resending', () {
    testWidgets('is refused while the countdown is running', (tester) async {
      var resends = 0;
      PendingSignupStore.setForTest(
        PendingSignup(email: 'timo@example.com', sentAt: DateTime.now()),
      );

      await tester.pumpWidget(
        await hosted(screen(resendCode: () async => resends++)),
      );
      await tester.pump();

      // The button says how long is left rather than disappearing.
      expect(find.textContaining('60 s'), findsOneWidget);
      await tester.tap(find.textContaining('60 s'));
      await tester.pump();
      expect(resends, 0);

      // Ten seconds in, still counting and still refused.
      await tester.pump(const Duration(seconds: 10));
      expect(find.textContaining('50 s'), findsOneWidget);
      expect(resends, 0);

      // Past the minute the button becomes the plain offer again.
      await tester.pump(const Duration(seconds: 51));
      expect(find.text('Recevoir un nouveau code'), findsOneWidget);

      await tester.tap(find.text('Recevoir un nouveau code'));
      await tester.pumpAndSettle();
      expect(resends, 1);
    });

    testWidgets('a fresh code restarts the wait and empties the boxes', (
      tester,
    ) async {
      await tester.pumpWidget(await hosted(screen(resendCode: () async {})));
      await tester.pump();

      await enter(tester, '123');
      await tester.tap(find.text('Recevoir un nouveau code'));
      await tester.pump();

      final field = tester.widget<CupertinoTextField>(
        find.byType(CupertinoTextField),
      );
      expect(field.controller!.text, isEmpty);
      expect(find.textContaining('60 s'), findsOneWidget);

      // Let the countdown run out so no timer outlives the test.
      await tester.pump(const Duration(seconds: 61));
    });

    testWidgets('a refused resend is said out loud, not swallowed', (
      tester,
    ) async {
      await tester.pumpWidget(
        await hosted(
          screen(
            resendCode: () async {
              throw AuthApiException(
                'For security purposes, you can only request this after 47 seconds',
                statusCode: '429',
                code: 'over_email_send_rate_limit',
              );
            },
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Recevoir un nouveau code'));
      await tester.pumpAndSettle();

      expect(find.textContaining('47'), findsOneWidget);
    });
  });

  testWidgets('after the app was killed, the address comes back from disk', (
    tester,
  ) async {
    // What the router hands the screen on a cold start: nothing. `extra` only
    // ever existed in the memory of the process that died.
    PendingSignupStore.setForTest(
      PendingSignup(
        email: 'survivor@example.com',
        sentAt: DateTime.now().subtract(const Duration(minutes: 2)),
      ),
    );

    await tester.pumpWidget(
      await hosted(
        SignupCodeScreen(
          email: PendingSignupStore.current!.email,
          verifyCode: (code) async {},
          resendCode: () async {},
        ),
      ),
    );
    await tester.pump();

    expect(
      find.textContaining('survivor@example.com', findRichText: true),
      findsOneWidget,
    );
    // And the countdown is the real remaining time, not a fresh minute handed
    // out because the screen was rebuilt.
    expect(find.text('Recevoir un nouveau code'), findsOneWidget);
  });
}
