import 'package:ceo_os/features/control_center_setup/control_center_setup_models.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_store.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Covers the two ways a user can arrive at the Control Center setup.
///
/// Setup used to write to the store exactly once, at the very end, so quitting
/// anywhere before the last screen discarded every choice. The user then rebuilt
/// the configuration from memory — usually with fewer modules — and because the
/// first-run checklist derives its steps from those same slots, a thinner
/// configuration produced a thinner checklist. One module left one line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ControlCenterSetupViewModel> booted() async {
    final vm = ControlCenterSetupViewModel(
      store: await ControlCenterSetupStore.create(),
    );
    await vm.initialize();
    return vm;
  }

  group('first run', () {
    test('starts at the beginning when nothing has ever been chosen', () async {
      final vm = await booted();
      // The beginning is the opening conversation now, not the empty centre.
      expect(vm.uiState.currentStep, SetupStep.intro);
      expect(vm.uiState.selectedModules, isEmpty);
    });

    test('quitting before choosing anything is still a first run', () async {
      final first = await booted();
      first.goNext(); // heard the intro, saw the empty centre, picked nothing
      await Future<void>.delayed(Duration.zero);

      final second = await booted();
      expect(second.uiState.currentStep, SetupStep.intro);
    });
  });

  group('resuming', () {
    test('keeps the modules chosen before quitting', () async {
      final first = await booted();
      first.addModule(MainModule.screenTime);
      first.addModule(MainModule.habits);
      await Future<void>.delayed(Duration.zero);

      // The app is killed here: no completeSetup, no save at the end.
      final second = await booted();

      final ids = second.uiState.selectedModules.map((m) => m.id).toList();
      expect(ids, contains(ControlCenterModuleItem(MainModule.screenTime).id));
      expect(ids, contains(ControlCenterModuleItem(MainModule.habits).id));
    });

    test('picks up at the app choice, not back at the intro', () async {
      final first = await booted();
      first.addModule(MainModule.screenTime);
      await Future<void>.delayed(Duration.zero);

      final second = await booted();
      expect(second.uiState.currentStep, ControlCenterSetupViewModel.resumeStep);
      expect(second.uiState.currentStep, SetupStep.modulePicker);
    });

    test('a removed module does not come back', () async {
      final first = await booted();
      first.addModule(MainModule.screenTime);
      first.addModule(MainModule.habits);
      first.removeItem(ControlCenterModuleItem(MainModule.habits).id);
      await Future<void>.delayed(Duration.zero);

      final second = await booted();
      final ids = second.uiState.selectedModules.map((m) => m.id).toList();
      expect(ids, isNot(contains(ControlCenterModuleItem(MainModule.habits).id)));
    });

    test('picks up where the user was, not back at the app choice', () async {
      // The defect this covers: the checkpoint recorded the choices but not
      // the step, so someone interrupted on the theme screen came back to the
      // module picker — and had to sit through the whole home walkthrough
      // again to reach the screen they had already got to.
      final first = await booted();
      first.addModule(MainModule.screenTime);
      first.goNext(); // -> empty centre
      first.goNext(); // -> module picker
      first.goNext(); // -> module confirmation
      first.goNext(); // -> dashboard intro
      first.goNext(); // -> theme picker
      await Future<void>.delayed(Duration.zero);
      expect(first.uiState.currentStep, SetupStep.dashboardWidgets);

      final second = await booted();
      expect(second.uiState.currentStep, SetupStep.dashboardWidgets);
    });

    test('going back is a decision the checkpoint keeps', () async {
      final first = await booted();
      first.addModule(MainModule.screenTime);
      first.goNext(); // -> empty centre
      first.goNext(); // -> module picker
      first.goNext(); // -> module confirmation
      first.goBack(); // ...and back out of it
      await Future<void>.delayed(Duration.zero);
      final wentBackTo = first.uiState.currentStep;

      final second = await booted();
      expect(
        second.uiState.currentStep,
        wentBackTo,
        reason: 'resuming a step ahead of the one they chose undoes the move',
      );
    });

    test('a checkpoint from a build that never stored the step still '
        'resumes', () async {
      // Devices updating into this build carry a configuration with choices
      // and no step. They must not land on the empty-center intro.
      final store = await ControlCenterSetupStore.create();
      await store.save(
        ControlCenterConfiguration(
          slotItems: [ControlCenterModuleItem(MainModule.habits).id],
          enabledWidgets: const {},
          setupCompleted: false,
        ),
      );

      final vm = await booted();
      expect(vm.uiState.currentStep, ControlCenterSetupViewModel.resumeStep);
    });

    test('the checkpoint never marks setup as finished', () async {
      final first = await booted();
      first.addModule(MainModule.screenTime);
      await Future<void>.delayed(Duration.zero);

      final config = await (await ControlCenterSetupStore.create()).load();
      expect(
        config.setupCompleted,
        isFalse,
        reason: 'a checkpoint that completes setup would skip the rest of it',
      );
    });
  });

  group('finished setup', () {
    test('a completed configuration does not reopen at the picker', () async {
      final first = await booted();
      first.addModule(MainModule.screenTime);
      await first.completeSetup();

      final second = await booted();
      expect(second.uiState.currentStep, SetupStep.modulePicker);
      expect(second.uiState.hasCompletedSetup, isTrue);
    });

    test('the slots a finished setup stores feed the checklist', () async {
      final vm = await booted();
      vm.addModule(MainModule.screenTime);
      vm.addModule(MainModule.habits);
      await vm.completeSetup();

      final config = await (await ControlCenterSetupStore.create()).load();
      final ids = config.slotItems.where((id) => id.trim().isNotEmpty);
      expect(ids.length, 2, reason: 'both modules must survive to the checklist');
    });
  });
}
