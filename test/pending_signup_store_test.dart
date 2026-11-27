import 'package:ceo_os/features/auth/pending_signup_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The address a code was sent to has to outlive the process that sent it —
/// this flow deliberately pushes the user into their mail app, which is
/// exactly where iOS reclaims memory from the app they just left.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PendingSignupStore.setForTest(null);
  });

  test('an address written at sign-up is found again after the app is killed', () async {
    await PendingSignupStore.remember('timo@example.com');

    // What a relaunch looks like: nothing in memory, everything on disk.
    PendingSignupStore.setForTest(null);
    expect(PendingSignupStore.current, isNull);

    await PendingSignupStore.hydrate();

    expect(PendingSignupStore.current?.email, 'timo@example.com');
  });

  test('the moment the code was sent survives too, so the wait is not restarted', () async {
    final sentAt = DateTime.now().subtract(const Duration(seconds: 40));
    await PendingSignupStore.remember('timo@example.com', sentAt: sentAt);

    PendingSignupStore.setForTest(null);
    await PendingSignupStore.hydrate();

    final recovered = PendingSignupStore.current!.sentAt;
    // Round-tripped through ISO-8601, so compare to the second.
    expect(recovered.difference(sentAt).abs().inSeconds, 0);
  });

  test('a resend refreshes the moment without changing the address', () async {
    final first = DateTime.now().subtract(const Duration(minutes: 5));
    await PendingSignupStore.remember('timo@example.com', sentAt: first);

    await PendingSignupStore.remember('timo@example.com');

    expect(PendingSignupStore.current!.email, 'timo@example.com');
    expect(PendingSignupStore.current!.sentAt.isAfter(first), isTrue);
  });

  test('an address is trimmed on the way in, so it matches what was signed up', () async {
    await PendingSignupStore.remember('  timo@example.com ');
    PendingSignupStore.setForTest(null);
    await PendingSignupStore.hydrate();

    expect(PendingSignupStore.current!.email, 'timo@example.com');
  });

  test('confirming clears it, so a later launch does not come back here', () async {
    await PendingSignupStore.remember('timo@example.com');
    await PendingSignupStore.clear();

    expect(PendingSignupStore.current, isNull);

    await PendingSignupStore.hydrate();
    expect(PendingSignupStore.current, isNull);
  });

  test('a stored address with no timestamp still counts as pending', () async {
    // Written by an older build, or a half-failed write: losing the address
    // over a missing date would strand the user with no way to resend.
    SharedPreferences.setMockInitialValues({
      'auth.pending_signup.email.v1': 'timo@example.com',
    });

    await PendingSignupStore.hydrate();

    expect(PendingSignupStore.current?.email, 'timo@example.com');
    // And it reads as sent long ago: the resend button is immediately offered.
    expect(
      DateTime.now().difference(PendingSignupStore.current!.sentAt),
      greaterThan(const Duration(days: 1)),
    );
  });
}
