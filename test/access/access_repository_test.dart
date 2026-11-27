import 'package:ceo_os/core/access/access_repository.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AccessSnapshot.fromJson', () {
    test('reads what get_my_access returns', () {
      final snapshot = AccessSnapshot.fromJson({
        'tier': 'god',
        'source': 'subscription',
        'expires_at': '2026-11-10T12:00:00+00:00',
      });

      expect(snapshot.tier, AccessTier.god);
      expect(snapshot.source, 'subscription');
      expect(snapshot.expiresAt, DateTime.utc(2026, 11, 10, 12));
    });

    test('free with nothing behind it', () {
      final snapshot = AccessSnapshot.fromJson({
        'tier': 'free',
        'source': 'none',
        'expires_at': null,
      });

      expect(snapshot.tier, AccessTier.free);
      expect(snapshot.expiresAt, isNull);
    });

    test('a tier this build has never heard of is free', () {
      expect(
        AccessSnapshot.fromJson({'tier': 'platinum'}).tier,
        AccessTier.free,
      );
      expect(
        AccessSnapshot.fromJson(<String, dynamic>{}).tier,
        AccessTier.free,
      );
    });

    test('an answer that is not an object is an error, not a plan', () {
      expect(() => AccessSnapshot.fromJson(null), throwsFormatException);
      expect(() => AccessSnapshot.fromJson('god'), throwsFormatException);
    });
  });

  group('what the device remembers', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('the remembered plan is kept per account', () async {
      final repository = AccessRepository();

      await repository.cacheTier('user-a', AccessTier.god);
      await repository.cacheTier('user-b', AccessTier.pro);

      expect(await repository.readCachedTier('user-a'), AccessTier.god);
      expect(await repository.readCachedTier('user-b'), AccessTier.pro);
      expect(await repository.readCachedTier('user-c'), isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_tier_v1::user-a'), 'god');
      expect(prefs.getString('access_tier_v1::user-b'), 'pro');
    });

    test('the grace is kept per account and survives a restart', () async {
      final repository = AccessRepository();
      final until = DateTime.utc(2026, 10, 11, 12);

      await repository.writeGrace(
        'user-a',
        GraceWindow(tier: AccessTier.god, until: until),
      );

      final read = await AccessRepository().readGrace('user-a');
      expect(read?.tier, AccessTier.god);
      expect(read?.until, until);
      expect(await repository.readGrace('user-b'), isNull);
    });

    test('a grace can be cleared', () async {
      final repository = AccessRepository();
      await repository.writeGrace(
        'user-a',
        GraceWindow(tier: AccessTier.pro, until: DateTime.utc(2026, 10, 11)),
      );

      await repository.writeGrace('user-a', null);

      expect(await repository.readGrace('user-a'), isNull);
    });

    test('a grace is active only until its end', () {
      final grace = GraceWindow(
        tier: AccessTier.god,
        until: DateTime.utc(2026, 10, 11, 12),
      );

      expect(grace.isActiveAt(DateTime.utc(2026, 10, 11, 11, 59)), isTrue);
      expect(grace.isActiveAt(DateTime.utc(2026, 10, 11, 12)), isFalse);
      expect(grace.isActiveAt(DateTime.utc(2026, 10, 12)), isFalse);
    });

    test('garbage in the store is no plan, not a crash', () async {
      SharedPreferences.setMockInitialValues({
        'access_grace_v1::user-a': 'not-a-grace',
        'access_grace_v1::user-b': 'free|2026-10-11T12:00:00.000Z',
      });
      final repository = AccessRepository();

      expect(await repository.readGrace('user-a'), isNull);
      expect(
        await repository.readGrace('user-b'),
        isNull,
        reason: 'a grace for the free plan grants nothing',
      );
    });
  });
}
