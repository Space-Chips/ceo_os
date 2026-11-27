import 'package:ceo_os/core/access/access_config.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/blackout_policy.dart';
import 'package:ceo_os/features/ceo_mode/ceo_mode_screen.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

/// The duration wheel of Blackout shows the limit of the plan before the user
/// tries: a lock on every duration the plan does not cover, and the upgrade
/// offer when the wheel comes to rest on one.
void main() {
  final policy = BlackoutPolicy(clock: () => DateTime(2026, 10, 10, 12));

  BlackoutAllowance allowanceOf(AccessTier tier) => policy.evaluate(
    tier: tier,
    sessionsStartedToday: 0,
    config: const AccessConfig(),
  );

  // Tall enough for the wheel to build every duration at once.
  Future<void> pumpPicker(
    WidgetTester tester, {
    required AccessTier tier,
    required int selected,
    ValueChanged<int>? onSelected,
    VoidCallback? onLockedSelected,
  }) {
    return tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 320,
            height: 600,
            child: BlackoutDurationPicker(
              selectedMinutes: selected,
              allowance: allowanceOf(tier),
              labelFor: (minutes) => '${minutes}m',
              lockedLabel: 'Locked',
              onSelected: onSelected ?? (_) {},
              onLockedSelected: onLockedSelected ?? () {},
            ),
          ),
        ),
      ),
    );
  }

  int wheelItem(WidgetTester tester) =>
      (tester
                  .widget<ListWheelScrollView>(find.byType(ListWheelScrollView))
                  .controller!
              as FixedExtentScrollController)
          .selectedItem;

  Finder lockOf(int minutes) =>
      find.byKey(BlackoutDurationPicker.lockKey(minutes));

  testWidgets('free: 45 minutes and longer carry a lock, 15 and 30 do not', (
    tester,
  ) async {
    await pumpPicker(tester, tier: AccessTier.free, selected: 30);

    for (final minutes in BlackoutDurationPicker.options) {
      expect(
        lockOf(minutes),
        minutes >= 45 ? findsOneWidget : findsNothing,
        reason: '$minutes min',
      );
    }
  });

  testWidgets('pro: no duration is locked', (tester) async {
    await pumpPicker(tester, tier: AccessTier.pro, selected: 120);

    // The wheel did build the durations, so an empty result means "unlocked".
    expect(find.text('240m'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.lock_fill), findsNothing);
  });

  testWidgets('god: no duration is locked', (tester) async {
    await pumpPicker(tester, tier: AccessTier.god, selected: 240);

    expect(find.text('15m'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.lock_fill), findsNothing);
  });

  testWidgets('every lock is labelled for screen readers', (tester) async {
    await pumpPicker(tester, tier: AccessTier.free, selected: 30);

    for (final minutes in [45, 90, 240]) {
      expect(tester.widget<Icon>(lockOf(minutes)).semanticLabel, 'Locked');
    }
  });

  testWidgets(
    'resting on a locked duration offers the upgrade once and goes back',
    (tester) async {
      final selected = <int>[];
      var offers = 0;
      await pumpPicker(
        tester,
        tier: AccessTier.free,
        selected: 30,
        onSelected: selected.add,
        onLockedSelected: () => offers++,
      );
      expect(wheelItem(tester), 1);

      // Four durations further: 75, 90 or 120 whatever the drag slop does.
      await tester.drag(find.byType(CupertinoPicker), const Offset(0, -34 * 4));
      await tester.pumpAndSettle();

      expect(offers, 1);
      expect(selected, isEmpty, reason: 'a locked duration is never selected');
      expect(wheelItem(tester), 1, reason: 'back on 30 minutes');
    },
  );

  testWidgets('resting on a free duration selects it and offers nothing', (
    tester,
  ) async {
    final selected = <int>[];
    var offers = 0;
    await pumpPicker(
      tester,
      tier: AccessTier.free,
      selected: 30,
      onSelected: selected.add,
      onLockedSelected: () => offers++,
    );

    await tester.drag(find.byType(CupertinoPicker), const Offset(0, 34 * 3));
    await tester.pumpAndSettle();

    expect(selected, [15]);
    expect(offers, 0);
  });

  testWidgets('pro: any duration can be selected', (tester) async {
    final selected = <int>[];
    var offers = 0;
    await pumpPicker(
      tester,
      tier: AccessTier.pro,
      selected: 30,
      onSelected: selected.add,
      onLockedSelected: () => offers++,
    );

    await tester.drag(find.byType(CupertinoPicker), const Offset(0, -34 * 4));
    await tester.pumpAndSettle();

    expect(offers, 0);
    expect(selected, hasLength(1));
    expect(selected.single, greaterThan(60));
  });

  testWidgets('a duration changed from outside moves the wheel to it', (
    tester,
  ) async {
    // The widget's link carries 120 minutes and the plan brings it back to 30.
    await pumpPicker(tester, tier: AccessTier.pro, selected: 120);
    expect(wheelItem(tester), 6);

    await pumpPicker(tester, tier: AccessTier.pro, selected: 30);
    await tester.pumpAndSettle();

    expect(wheelItem(tester), 1);
  });

  testWidgets('a plan that drops to free locks the longer durations live', (
    tester,
  ) async {
    await pumpPicker(tester, tier: AccessTier.pro, selected: 30);
    expect(find.byIcon(CupertinoIcons.lock_fill), findsNothing);

    await pumpPicker(tester, tier: AccessTier.free, selected: 30);
    await tester.pump();

    expect(lockOf(45), findsOneWidget);
    expect(lockOf(240), findsOneWidget);
  });
}
