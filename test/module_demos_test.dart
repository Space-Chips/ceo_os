import 'dart:math' as math;

import 'package:ceo_os/components/guide_halo.dart';
import 'package:ceo_os/features/control_center_setup/widgets/module_demos.dart';
import 'package:ceo_os/components/typing_narrator.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

/// The setup demos loop forever and re-layout on every frame, so the failure
/// they are prone to is a layout overflow that only appears in one phase. This
/// walks a full loop frame by frame; any overflow or build error in any phase
/// fails the test.
void main() {
  Future<void> playFullLoop(
    WidgetTester tester,
    Widget demo, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: Padding(padding: const EdgeInsets.all(18), child: demo),
          ),
        ),
      ),
    );

    // 6 phases x 5.4s = 32.4s, sampled every 100ms, plus a margin so the
    // finished/replay state is covered too. Every sub-window gets a frame.
    for (var i = 0; i < 350; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    }
  }

  testWidgets('Tasks demo plays a full loop without layout errors (fr)', (
    tester,
  ) async {
    await playFullLoop(tester, const TasksDemo(isFr: true));
  });

  testWidgets('Tasks demo plays a full loop without layout errors (en)', (
    tester,
  ) async {
    await playFullLoop(tester, const TasksDemo(isFr: false));
  });

  testWidgets('Tasks demo fits a short viewport by scaling down', (
    tester,
  ) async {
    await playFullLoop(
      tester,
      const TasksDemo(isFr: true),
      size: const Size(320, 560),
    );
  });

  testWidgets('Habits demo plays a full loop without layout errors (fr)', (
    tester,
  ) async {
    await playFullLoop(tester, const HabitsDemo(isFr: true));
  });

  testWidgets('Habits demo plays a full loop without layout errors (en)', (
    tester,
  ) async {
    await playFullLoop(tester, const HabitsDemo(isFr: false));
  });

  testWidgets('Habits demo fits a short viewport by scaling down', (
    tester,
  ) async {
    await playFullLoop(
      tester,
      const HabitsDemo(isFr: true),
      size: const Size(320, 560),
    );
  });

  testWidgets('Schedule demo plays a full loop without layout errors (fr)', (
    tester,
  ) async {
    await playFullLoop(tester, const ScheduleDemo(isFr: true));
  });

  testWidgets('Schedule demo plays a full loop without layout errors (en)', (
    tester,
  ) async {
    await playFullLoop(tester, const ScheduleDemo(isFr: false));
  });

  testWidgets('Schedule demo fits a short viewport by scaling down', (
    tester,
  ) async {
    await playFullLoop(
      tester,
      const ScheduleDemo(isFr: true),
      size: const Size(320, 560),
    );
  });

  testWidgets('Screen time demo plays a full loop without layout errors (fr)', (
    tester,
  ) async {
    await playFullLoop(tester, const ScreenTimeDemo(isFr: true));
  });

  testWidgets('Screen time demo plays a full loop without layout errors (en)', (
    tester,
  ) async {
    await playFullLoop(tester, const ScreenTimeDemo(isFr: false));
  });

  testWidgets('Screen time demo fits a short viewport by scaling down', (
    tester,
  ) async {
    await playFullLoop(
      tester,
      const ScreenTimeDemo(isFr: true),
      size: const Size(320, 560),
    );
  });

  group('pacing', () {
    // The complaint that produced this: "Un objectif." … then a long wait
    // before anything moved. Every phase held the same 3s whether it had a
    // gesture in it or not.
    test('a phase that moves nothing lasts exactly its sentence', () {
      final weights = demoPhaseWeights(
        lines: const ['Un objectif.', null],
        gestureEnds: const [0, 1],
      );
      final spoken = TypingNarrator.speechDuration(
        'Un objectif.',
      ).inMilliseconds;
      final phaseMs = weights.first * 3000;
      // Long enough to hear it and land, and not one beat longer.
      expect(phaseMs, lessThan(spoken + 600));
      expect(phaseMs, greaterThanOrEqualTo(spoken.toDouble()));
    });

    test('a phase never outlives its gesture either', () {
      // No line at all, gesture over at 70%: nothing is scheduled past it,
      // beyond the floor that keeps a phase from reading as a jump cut.
      final weights = demoPhaseWeights(
        lines: const [null],
        gestureEnds: const [0.7],
      );
      expect(weights.first * 3000, lessThanOrEqualTo(0.7 * 2900 + 320 + 1));
    });

    test('the narrator writes without a caret', () {
      // The blinking block read as a terminal, and its 480ms timer also kept
      // every narrator screen from ever settling.
      const narrator = TypingNarrator(text: 'Un objectif.');
      expect(narrator.showCaret, isFalse);
    });

    test('nothing drops below a beat', () {
      final weights = demoPhaseWeights(
        lines: const [null, ''],
        gestureEnds: const [0, 0.02],
      );
      for (final w in weights) {
        expect(w * 3000, greaterThanOrEqualTo(1100));
      }
    });

    testWidgets('no demo drags, in either language', (tester) async {
      // Measured off the real widget, not off a copy of its configuration.
      // The copy this replaces was maintained by hand: it listed three runs,
      // only one of which was a demo, and it drifted the moment a line was
      // reworded. Reading `DemoPlayback` covers all four demos, in both
      // languages, and cannot fall out of step with them.
      const demos = <String, (Widget, Widget)>{
        'todo': (TasksDemo(isFr: true), TasksDemo(isFr: false)),
        'habits': (HabitsDemo(isFr: true), HabitsDemo(isFr: false)),
        'schedule': (ScheduleDemo(isFr: true), ScheduleDemo(isFr: false)),
        'screen time': (
          ScreenTimeDemo(isFr: true),
          ScreenTimeDemo(isFr: false),
        ),
      };

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final entry in demos.entries) {
        for (final demo in [entry.value.$1, entry.value.$2]) {
          await tester.pumpWidget(
            CupertinoApp(
              home: CupertinoPageScaffold(
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: demo,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          final playback = tester.widget<DemoPlayback>(
            find.byType(DemoPlayback),
          );
          final label =
              '${entry.key} (${(demo as dynamic).isFr ? 'fr' : 'en'})';
          final phases = [
            for (final w in playback.weightsOrEven)
              w * playback.phaseDuration.inMilliseconds,
          ];

          expect(
            playback.totalDuration.inMilliseconds / 1000,
            lessThan(19),
            reason: '$label still drags',
          );
          // Nothing below a beat: under this a phase reads as a jump cut.
          expect(
            phases.reduce(math.min),
            greaterThanOrEqualTo(1100.0),
            reason: '$label has a phase too short to register',
          );
          // …and the gestures themselves are not hurried: a phase that plays a
          // gesture end to end keeps its three seconds. Shortening a run must
          // come from deleting silence, never from speeding the animation up.
          expect(
            phases.reduce(math.max),
            greaterThan(3000.0),
            reason: '$label has no full-speed beat left',
          );
        }
      }
    });
  });

  group('screen time', () {
    testWidgets('blocking leads, and the two dead sections say so', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const CupertinoApp(
          home: CupertinoPageScaffold(
            child: SizedBox(
              width: 390,
              height: 860,
              child: ScreenTimeDemo(isFr: false),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // The hero sits above the stats cluster — the top slot the Focus card
      // used to hold.
      final hero = tester.getRect(find.text('Block Apps\nAnd Sites'));
      final locked = tester.getRect(find.text('Offline Together'));
      expect(hero.top, lessThan(locked.top));

      // …and it is the only card at hero size: 84pt icon circle, so the card
      // measures the 168pt the Focus one did.
      expect(
        tester.getSize(
          find
              .ancestor(
                of: find.byIcon(CupertinoIcons.nosign),
                matching: find.byType(Container),
              )
              .first,
        ),
        const Size(84, 84),
      );

      // Both unbuilt sections announce themselves before being tapped.
      expect(find.text('SOON'), findsNWidgets(2));
      expect(find.byIcon(CupertinoIcons.lock), findsNothing);
    });
  });

  group('pointer', () {
    testWidgets(
      'the cursor travels to the control instead of blinking onto it',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          const CupertinoApp(
            home: CupertinoPageScaffold(
              child: SafeArea(
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: TasksDemo(isFr: true),
                ),
              ),
            ),
          ),
        );

        // The cursor glyph, by its exact painted size — nothing else in the tree
        // is a CustomPaint of that shape.
        final cursor = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.size == const Size(15, 23),
        );

        // One contiguous gesture: from the first frame a pointer exists to the
        // last, without mixing in the next tap further down the demo.
        final distances = <double>[];
        var started = false;
        for (var i = 0; i < 350 && !(started && distances.isEmpty); i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (cursor.evaluate().isEmpty) {
            if (started) break;
            continue;
          }
          started = true;
          final target = tester.getRect(find.byType(DemoPointer).first).center;
          distances.add((tester.getTopLeft(cursor.first) - target).distance);
        }

        expect(started, isTrue, reason: 'no cursor was ever drawn');
        // It comes from somewhere…
        expect(
          distances.first,
          greaterThan(30),
          reason: 'the cursor appeared already on the control',
        );
        // …and it gets there.
        expect(
          distances.reduce((a, b) => a < b ? a : b),
          lessThan(12),
          reason: 'the cursor never reached what it was pressing',
        );
      },
    );
  });

  group('halo', () {
    test('blinks at a constant rate, whatever the phase is doing', () {
      // The whole point of deriving the blink from elapsed time rather than
      // from the clock's phase progress: unequal phases must not stretch it.
      expect(
        GuideHalo.pulseAt(Duration.zero),
        moreOrLessEquals(0, epsilon: 1e-6),
      );
      expect(
        GuideHalo.pulseAt(kGuideHaloPeriod ~/ 2),
        moreOrLessEquals(1, epsilon: 1e-6),
      );
      expect(
        GuideHalo.pulseAt(kGuideHaloPeriod),
        moreOrLessEquals(0, epsilon: 1e-6),
      );
      // Second cycle lands exactly where the first did.
      expect(
        GuideHalo.pulseAt(kGuideHaloPeriod + kGuideHaloPeriod ~/ 4),
        moreOrLessEquals(
          GuideHalo.pulseAt(kGuideHaloPeriod ~/ 4),
          epsilon: 1e-6,
        ),
      );
    });

    test('two clocks at the same instant blink together', () {
      // Every halo under one frame reads the same ambient value, so this is
      // what stops two circled controls breathing out of step.
      //
      // The instant is the peak rather than a round number of milliseconds: the
      // blink now rests dark for most of its cycle, so a hard-coded instant
      // would happily satisfy the check with two zeros and prove nothing.
      final at = kGuideHaloPeriod ~/ 2;
      final a = DemoClock(
        phase: 0,
        t: 0.2,
        linear: 0.2,
        loop: 0.1,
        elapsed: at,
      );
      final b = DemoClock(
        phase: 4,
        t: 0.9,
        linear: 0.9,
        loop: 0.8,
        elapsed: at,
      );
      expect(a.blink, moreOrLessEquals(b.blink, epsilon: 1e-9));
      expect(a.blink, greaterThan(0));
    });

    test('rests dark for a good part of every cycle', () {
      // What separates a blink from a breath: the old shape was on its way
      // somewhere on every single frame, so the ring only ever looked brighter
      // or dimmer. This is the check that it actually goes *out*.
      const steps = 200;
      var dark = 0;
      var lit = 0;
      for (var i = 0; i < steps; i++) {
        final v = GuideHalo.pulseAt(kGuideHaloPeriod * (i / steps));
        if (v < 0.02) dark++;
        if (v > 0.98) lit++;
      }
      expect(
        dark / steps,
        greaterThan(0.3),
        reason: 'the ring never spends real time off',
      );
      expect(
        lit / steps,
        greaterThan(0.2),
        reason: 'the bright half is a spike, too short to be caught',
      );
    });

    testWidgets('holds still when the user asked for less motion', (
      tester,
    ) async {
      // The interaction survives, the movement goes: whoever is driving the
      // blink keeps driving it, and the ring simply stops listening. Asserted
      // on the halo itself rather than on a driver, because it is the halo that
      // answers for this everywhere it is used.
      Future<BoxDecoration> decorationAt(
        double pulse, {
        required bool stillness,
      }) async {
        await tester.pumpWidget(
          CupertinoApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: stillness),
              child: Center(
                child: GuideHalo(
                  pulse: pulse,
                  child: const SizedBox(width: 80, height: 40),
                ),
              ),
            ),
          ),
        );
        final box = tester.widget<Container>(
          find.descendant(
            of: find.byType(GuideHalo),
            matching: find.byType(Container),
          ),
        );
        return box.decoration! as BoxDecoration;
      }

      final movingLow = await decorationAt(0, stillness: false);
      final movingHigh = await decorationAt(1, stillness: false);
      expect(
        movingLow.border!.top.color.a,
        lessThan(movingHigh.border!.top.color.a),
        reason: 'the ring is not blinking at all',
      );

      final stillLow = await decorationAt(0, stillness: true);
      final stillHigh = await decorationAt(1, stillness: true);
      expect(
        stillLow.border!.top.color.a,
        moreOrLessEquals(stillHigh.border!.top.color.a, epsilon: 1e-9),
        reason: 'the ring still flashes under reduced motion',
      );
      // …and it is still plainly a ring, not an invisible one.
      expect(stillLow.border!.top.color.a, greaterThan(0.5));
    });
  });

  group('guidance', () {
    /// The promise these demos make: **nothing is ever touched off-ring**.
    ///
    /// A [DemoPointer] says "the finger is landing here" and a [GuideHalo] says "look
    /// here" — a tap drawn while nothing on screen is circled is a gesture the
    /// user has to catch unaided, which is exactly what they kept missing. The
    /// two are checked together rather than per-control on purpose: a
    /// per-control assertion would have to name every button in every demo and
    /// would go stale the day one is added.
    Future<void> expectNothingTouchedOffRing(
      WidgetTester tester,
      Widget demo,
      String name,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        CupertinoApp(
          home: CupertinoPageScaffold(
            child: SafeArea(
              child: Padding(padding: const EdgeInsets.all(18), child: demo),
            ),
          ),
        ),
      );

      /// Screen rect of every element of type [T] its widget passes [lit].
      ///
      /// Geometry, not just "is a halo on screen somewhere": the first version
      /// of this test only counted lit halos, and three of the four demos
      /// passed it while tapping controls on the other side of the screen from
      /// the one that was circled.
      List<Rect> rectsOf<T extends Widget>(bool Function(T) lit) {
        return [
          for (final element in find.byType(T).evaluate())
            if (lit(element.widget as T))
              if (element.renderObject case final RenderBox box
                  when box.hasSize)
                box.localToGlobal(Offset.zero) & box.size,
        ];
      }

      var gestures = 0;
      for (var i = 0; i < 350; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final taps = rectsOf<DemoPointer>(
          (p) =>
              p.progress > DemoPointer.pressAt &&
              p.progress < DemoPointer.leaveAt,
        );
        if (taps.isEmpty) continue;
        gestures++;
        // 0.25 rather than "visible at all": a ring still fading in or out is
        // not doing the pointing yet.
        final circled = rectsOf<GuideHalo>((halo) => halo.presence > 0.25);
        for (final tap in taps) {
          expect(
            // The halo is drawn around its control and the tap ring inside it,
            // so the tap's centre falling in a lit halo is what "this control
            // is the circled one" means.
            circled.any((halo) => halo.contains(tap.center)),
            isTrue,
            reason:
                '$name: a tap lands at ${i * 100}ms on a control no ring is '
                'pointing at',
          );
        }
      }
      expect(
        gestures,
        greaterThan(0),
        reason: '$name: no gesture found at all',
      );
    }

    testWidgets('To-do demo never taps something it has not circled', (
      tester,
    ) async {
      await expectNothingTouchedOffRing(
        tester,
        const TasksDemo(isFr: true),
        'to-do',
      );
    });

    testWidgets('Habits demo never taps something it has not circled', (
      tester,
    ) async {
      await expectNothingTouchedOffRing(
        tester,
        const HabitsDemo(isFr: true),
        'habits',
      );
    });

    testWidgets('Schedule demo never taps something it has not circled', (
      tester,
    ) async {
      await expectNothingTouchedOffRing(
        tester,
        const ScheduleDemo(isFr: true),
        'schedule',
      );
    });

    testWidgets('Screen time demo never taps something it has not circled', (
      tester,
    ) async {
      await expectNothingTouchedOffRing(
        tester,
        const ScreenTimeDemo(isFr: true),
        'screen time',
      );
    });
  });
}

Widget _noop(BuildContext context, DemoClock clock) => const SizedBox.shrink();
