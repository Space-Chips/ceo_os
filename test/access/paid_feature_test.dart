import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/paid_feature.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// The table of PLAN §1, one cell at a time. If a feature changes plan, this is
/// the file that must say so on purpose.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // feature -> the plans that get it: (free, pro, god)
  const matrix = <PaidFeature, (bool, bool, bool)>{
    PaidFeature.blackoutUnlimited: (false, true, true),
    PaidFeature.advancedStats: (false, true, true),
    PaidFeature.advancedThemes: (false, true, true),
    PaidFeature.notes: (false, false, true),
    PaidFeature.tasks: (false, false, true),
    PaidFeature.habits: (false, false, true),
    PaidFeature.schedule: (false, false, true),
    PaidFeature.dashboard: (false, false, true),
    PaidFeature.godHomeWidgets: (false, false, true),
  };

  test('the matrix covers every feature, none is forgotten', () {
    expect(matrix.keys.toSet(), PaidFeature.values.toSet());
  });

  for (final entry in matrix.entries) {
    final feature = entry.key;
    final (free, pro, god) = entry.value;
    for (final (tier, expected) in [
      (AccessTier.free, free),
      (AccessTier.pro, pro),
      (AccessTier.god, god),
    ]) {
      test(
        '${feature.name} is ${expected ? "open" : "closed"} on ${tier.name}',
        () async {
          final harness = AccessHarness();
          addTearDown(harness.dispose);
          harness.repository.serverTierOf['user-a'] = tier;
          await harness.controller.ready;

          expect(harness.controller.tier, tier);
          expect(harness.controller.can(feature), expected);
        },
      );
    }
  }

  test('each feature asks for the plan the table says', () {
    expect(PaidFeature.blackoutUnlimited.requiredTier, AccessTier.pro);
    expect(PaidFeature.advancedStats.requiredTier, AccessTier.pro);
    expect(PaidFeature.advancedThemes.requiredTier, AccessTier.pro);
    for (final feature in [
      PaidFeature.notes,
      PaidFeature.tasks,
      PaidFeature.habits,
      PaidFeature.schedule,
      PaidFeature.dashboard,
      PaidFeature.godHomeWidgets,
    ]) {
      expect(feature.requiredTier, AccessTier.god, reason: feature.name);
    }
  });

  group('AccessTier', () {
    test('is ordered free < pro < god', () {
      expect(AccessTier.values, [
        AccessTier.free,
        AccessTier.pro,
        AccessTier.god,
      ]);
      expect(AccessTier.god.atLeast(AccessTier.pro), isTrue);
      expect(AccessTier.pro.atLeast(AccessTier.god), isFalse);
      expect(AccessTier.free.atLeast(AccessTier.free), isTrue);
    });

    test('reads the server words, and anything unknown is free', () {
      expect(AccessTier.fromServer('god'), AccessTier.god);
      expect(AccessTier.fromServer(' Pro '), AccessTier.pro);
      expect(AccessTier.fromServer('free'), AccessTier.free);
      expect(AccessTier.fromServer('platinum'), AccessTier.free);
      expect(AccessTier.fromServer(null), AccessTier.free);
      expect(AccessTier.fromServer(3), AccessTier.free);
    });
  });
}
