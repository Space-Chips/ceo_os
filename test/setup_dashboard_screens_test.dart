import 'package:ceo_os/components/guide_halo.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_models.dart';
import 'package:ceo_os/features/control_center_setup/widgets/dashboard_intro_screen.dart';
import 'package:ceo_os/features/control_center_setup/widgets/dashboard_widgets_screen.dart';
import 'package:ceo_os/features/control_center_setup/widgets/module_demos.dart';
import 'package:ceo_os/components/typing_narrator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The two dashboard steps play a phased walkthrough and narrate each phase
/// into the setup conversation. This walks a full playback frame by frame: any
/// overflow, build error, or narration callback firing during build fails here.
ThemeProvider? _sharedTheme;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  Future<List<String>> playFullWalkthrough(
    WidgetTester tester,
    Widget Function(void Function(String key, NarratedLine line) narrate)
    build, {
    // The walkthroughs hand their lines over unsaid, so the host can re-read
    // the whole conversation when the language toggle is used. A test that
    // wants to read them has to say which language to read them in — the same
    // one it built the screen with.
    bool isFr = true,
    Size size = const Size(390, 844),
    // Run on every sampled frame — how the guidance group inspects the
    // walkthrough mid-playback without a second driver to keep in sync.
    void Function(WidgetTester tester)? onFrame,
    // How far to play it. The default runs the whole thing; a caller that only
    // needs the walkthrough built — to measure it rather than watch it — asks
    // for one frame instead of sitting through thirty seconds of pumping.
    int frames = 300,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final spoken = <String>[];
    final language = LanguageProvider();
    addTearDown(language.dispose);
    // ThemeProvider keeps process-wide theme state, so it is created once and
    // never disposed here — disposing it would poison the next test.
    final theme = _sharedTheme ??= ThemeProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LanguageProvider>.value(value: language),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SafeArea(child: build((key, line) => spoken.add(line(isFr)))),
          ),
        ),
      ),
    );

    // Longest walkthrough is 6 x 3.6s; sample every 100ms with a margin.
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      onFrame?.call(tester);
    }
    return spoken;
  }

  // The setup can end with 1, 2, 3 or 4 apps. The menu walkthrough has to make
  // sense in every one of them — with a single app, switching it off would empty
  // the home, so the demo switches one on instead.
  for (final count in [1, 2, 3, 4]) {
    testWidgets('Home walkthrough holds up with $count app(s)', (tester) async {
      final modules = MainModule.values.take(count).toList();
      final spoken = await playFullWalkthrough(
        tester,
        (narrate) => DashboardIntroScreen(
          state: ControlCenterSetupState.initial().copyWith(
            selectedModules: [
              for (final module in modules) ControlCenterModuleItem(module),
            ],
          ),
          onContinue: () {},
          onNarrate: narrate,
          isFr: true,
        ),
      );
      expect(spoken.length, 6);
      if (count == 1) {
        expect(spoken[3], contains('allumes'));
        expect(spoken[4], contains('arrive'));
      } else {
        expect(spoken[3], contains('coupes'));
        expect(spoken[4], contains('quitte'));
      }
    });
  }

  testWidgets('Home walkthrough narrates all six phases', (tester) async {
    final spoken = await playFullWalkthrough(
      tester,
      (narrate) => DashboardIntroScreen(
        state: ControlCenterSetupState.initial(),
        onContinue: () {},
        onNarrate: narrate,
        isFr: true,
      ),
    );
    expect(spoken.length, 6);
    expect(spoken.toSet().length, 6, reason: 'no line repeats');
  });

  testWidgets('Dashboard walkthrough narrates all four phases', (tester) async {
    final spoken = await playFullWalkthrough(
      tester,
      (narrate) => DashboardWidgetsScreen(
        onContinue: () {},
        onNarrate: narrate,
        isFr: true,
      ),
    );
    expect(spoken.length, 4);
    expect(spoken.toSet().length, 4, reason: 'no line repeats');
  });

  testWidgets('Neither walkthrough drags, in either language', (tester) async {
    // The demos are guarded the same way in `module_demos_test.dart`. These
    // two are the only narrated runs that are not demos, and they were the
    // ones the old hard-coded pacing check actually covered — so the guard
    // moves here rather than disappearing with it.
    for (final isFr in [true, false]) {
      for (final screen in [
        DashboardIntroScreen(
          state: ControlCenterSetupState.initial(),
          onContinue: () {},
          onNarrate: (_, _) {},
          isFr: isFr,
        ),
        DashboardWidgetsScreen(
          onContinue: () {},
          onNarrate: (_, _) {},
          isFr: isFr,
        ),
      ]) {
        await playFullWalkthrough(tester, (_) => screen, isFr: isFr, frames: 1);
        final playback = tester.widget<DemoPlayback>(find.byType(DemoPlayback));
        expect(
          playback.totalDuration.inMilliseconds / 1000,
          lessThan(19),
          reason: '${screen.runtimeType} (${isFr ? 'fr' : 'en'}) drags',
        );
      }
    }
  });

  testWidgets('Walkthrough lines stay short enough to be read', (tester) async {
    // The narration is the explanation, so it has to stay one-idea-per-line.
    // Anything much past this is a paragraph the user will skip.
    for (final isFr in [true, false]) {
      final lines = <String>[];
      await playFullWalkthrough(
        tester,
        (narrate) => DashboardWidgetsScreen(
          onContinue: () {},
          onNarrate: (key, line) {
            narrate(key, line);
            lines.add(line(isFr));
          },
          isFr: isFr,
        ),
        isFr: isFr,
      );
      for (final line in lines) {
        expect(
          line.length,
          lessThanOrEqualTo(60),
          reason: 'too long to read in one beat: "$line"',
        );
      }
    }
  });

  testWidgets('Dashboard cards walkthrough fits a short viewport', (
    tester,
  ) async {
    await playFullWalkthrough(
      tester,
      (narrate) => DashboardWidgetsScreen(
        onContinue: () {},
        onNarrate: narrate,
        isFr: false,
      ),
      isFr: false,
      size: const Size(320, 620),
    );
  });

  group('guidance', () {
    /// Same promise the mini-app demos are held to in `module_demos_test.dart`:
    /// nothing is ever touched off-ring. These two walkthroughs are the first
    /// screens where the user watches the app use itself, so a tap they cannot
    /// follow here costs more than anywhere else.
    Future<void> expectNothingTouchedOffRing(
      WidgetTester tester,
      Widget Function(void Function(String, NarratedLine)) build,
      String name,
    ) async {
      var gestures = 0;

      List<Rect> rectsOf<T extends Widget>(
        WidgetTester tester,
        bool Function(T) lit,
      ) {
        return [
          for (final element in find.byType(T).evaluate())
            if (lit(element.widget as T))
              if (element.renderObject case final RenderBox box
                  when box.hasSize)
                box.localToGlobal(Offset.zero) & box.size,
        ];
      }

      await playFullWalkthrough(
        tester,
        build,
        onFrame: (tester) {
          final taps = rectsOf<DemoPointer>(
            tester,
            (p) =>
                p.progress > DemoPointer.pressAt &&
                p.progress < DemoPointer.leaveAt,
          );
          if (taps.isEmpty) return;
          gestures++;
          final circled = rectsOf<GuideHalo>(tester, (h) => h.presence > 0.25);
          for (final tap in taps) {
            expect(
              circled.any((halo) => halo.contains(tap.center)),
              isTrue,
              reason: '$name: a tap lands on a control no ring is pointing at',
            );
          }
        },
      );
      expect(
        gestures,
        greaterThan(0),
        reason: '$name: no gesture found at all',
      );
    }

    testWidgets('Home walkthrough never taps something it has not circled', (
      tester,
    ) async {
      await expectNothingTouchedOffRing(
        tester,
        (narrate) => DashboardIntroScreen(
          state: ControlCenterSetupState.initial(),
          onContinue: () {},
          onNarrate: narrate,
          isFr: true,
        ),
        'home walkthrough',
      );
    });

    testWidgets(
      'Dashboard walkthrough never taps something it has not circled',
      (tester) async {
        await expectNothingTouchedOffRing(
          tester,
          (narrate) => DashboardWidgetsScreen(
            onContinue: () {},
            onNarrate: narrate,
            isFr: true,
          ),
          'dashboard walkthrough',
        );
      },
    );
  });
}
