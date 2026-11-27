import 'package:ceo_os/components/guide_halo.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/task_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/features/first_run/first_run_models.dart';
import 'package:ceo_os/features/first_run/widgets/first_run_beacon.dart';
import 'package:ceo_os/features/tasks/tasks_screen.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The matrix step asks for a swipe, and a swipe has no button.
///
/// Every other first-run step points at a control the beacon can blink. This
/// one used to point at nothing at all: the user was told to swipe and left to
/// work out where. The hint line at the bottom is the only thing on screen that
/// names the gesture, so it is what the guide now lights up.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  tearDown(() => firstRunTarget.value = null);

  Future<void> pumpTasks(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Deliberately not disposed here: a tearDown that disposes a provider runs
    // while the widget tree is still mounted, and the rebuild that follows
    // reads a disposed notifier. The test framework tears the tree down on its
    // own straight afterwards.
    final language = LanguageProvider();
    final theme = ThemeProvider();
    final tasks = TaskProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LanguageProvider>.value(value: language),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
          ChangeNotifierProvider<TaskProvider>.value(value: tasks),
        ],
        child: const CupertinoApp(home: TasksScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('the swipe hint carries a beacon for the matrix step', (
    tester,
  ) async {
    await pumpTasks(tester);

    final beacon = tester.widgetList<FirstRunBeacon>(
      find.byType(FirstRunBeacon),
    );
    expect(
      beacon.where((b) => b.step == FirstRunStep.taskMatrix),
      hasLength(1),
      reason: 'the hint that names the gesture must be the guide\'s pointer',
    );
  });

  testWidgets('the hint stays quiet until the guide asks for it', (
    tester,
  ) async {
    await pumpTasks(tester);

    // Nothing is being asked for: no halo anywhere. The hint repeats on every
    // visit, so at rest it must not compete with the tasks.
    expect(find.byType(GuideHalo), findsNothing);

    firstRunTarget.value = FirstRunStep.taskMatrix;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(
      find.byType(GuideHalo),
      findsOneWidget,
      reason: 'the matrix step must light the swipe hint',
    );
  });

  testWidgets('another step does not light the swipe hint', (tester) async {
    await pumpTasks(tester);

    // taskCreate points at the add button, which lives on the list tab and has
    // its own beacon — but it must not also light the swipe line, or the guide
    // would be asking for two things at once.
    firstRunTarget.value = FirstRunStep.taskCreate;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    final halos = tester.widgetList<GuideHalo>(find.byType(GuideHalo));
    expect(halos, hasLength(1));
  });
}
