import 'package:ceo_os/features/control_center_setup/control_center_setup_models.dart';
import 'package:ceo_os/features/home/home_menu_configuration.dart';
import 'package:flutter_test/flutter_test.dart';

/// The home menu must never show an app the user did not pick.
///
/// It used to. The screen started on the four-app starter menu and corrected
/// itself once the real configuration had been read, so a user who chose one
/// app landed on all four — and stayed there whenever the correction had
/// nothing better to say: an unreadable mirror, an empty choice, a read that
/// failed. Every case below is one of those.
void main() {
  ControlCenterConfiguration setupWith(
    List<String> slotItems, {
    bool completed = true,
  }) {
    return ControlCenterConfiguration(
      slotItems: slotItems,
      enabledWidgets: const {},
      setupCompleted: completed,
    );
  }

  HomeMenuConfiguration resolve({
    required ControlCenterConfiguration setup,
    List<String>? mirror,
    bool serverSetupCompleted = true,
  }) {
    return HomeMenuResolver.resolve(
      setup: setup,
      mirroredActiveApps: mirror,
      serverSetupCompleted: serverSetupCompleted,
    );
  }

  group('one app chosen', () {
    test('shows that app and nothing else', () {
      final menu = resolve(setup: setupWith(['module_habits', '', '', '']));

      expect(menu.activeApps, {'Habits'});
    });

    test('outranks a mirror that still lists everything', () {
      // The Supabase mirror is written by a best-effort call that a network
      // hiccup can lose, so it can hold an older, wider list. The local setup
      // choice is written synchronously and wins.
      final menu = resolve(
        setup: setupWith(['module_habits', '', '', '']),
        mirror: const ['Pareto', 'Habits', 'Calendar', 'ScreenTimeManager'],
      );

      expect(menu.activeApps, {'Habits'});
      expect(menu.isAuthoritative, isTrue);
    });

    test('keeps the choice when the completion flag never landed', () {
      final menu = resolve(
        setup: setupWith(['module_todo', '', '', ''], completed: false),
      );

      expect(menu.activeApps, {'Pareto'});
    });
  });

  group('empty configuration', () {
    test('finishing setup without picking an app shows no app', () {
      final menu = resolve(setup: setupWith(const ['', '', '', '']));

      expect(menu.activeApps, isEmpty);
      expect(menu.isResolved, isTrue, reason: 'an empty choice is an answer');
    });

    test('does not fall back to the mirror', () {
      final menu = resolve(
        setup: setupWith(const ['', '', '', '']),
        mirror: const ['Pareto', 'Habits', 'Calendar', 'ScreenTimeManager'],
      );

      expect(menu.activeApps, isEmpty);
    });
  });

  group('a read that fails', () {
    test('an account known to be set up resolves to nothing, not defaults', () {
      final menu = resolve(
        setup: ControlCenterConfiguration.empty(),
        mirror: null,
        serverSetupCompleted: true,
      );

      expect(menu.isResolved, isFalse);
      expect(menu.activeApps, isEmpty);
      expect(menu.source, HomeMenuSource.unknown);
    });

    test('an unresolved menu is never written back over the mirror', () {
      final menu = resolve(
        setup: ControlCenterConfiguration.empty(),
        serverSetupCompleted: true,
      );

      expect(menu.isAuthoritative, isFalse);
    });

    test('a mirror that still answers carries the menu on its own', () {
      // Reinstall or second device: no local configuration to read, so the
      // mirror is all there is — and it is a real answer, not a guess.
      final menu = resolve(
        setup: ControlCenterConfiguration.empty(),
        mirror: const ['Habits', 'Calendar'],
      );

      expect(menu.activeApps, {'Habits', 'Calendar'});
      expect(menu.source, HomeMenuSource.mirror);
      expect(
        menu.isAuthoritative,
        isFalse,
        reason: 'a mirror must not be echoed back at itself as a choice',
      );
    });

    test('drops app names the menu cannot render', () {
      final menu = resolve(
        setup: ControlCenterConfiguration.empty(),
        mirror: const ['Habits', 'Insights', 'Focus'],
      );

      expect(menu.activeApps, {'Habits'});
    });
  });

  group('a device that never held the choice', () {
    // `profiles.setup_completed` is copied into local preferences by
    // AuthProvider on every device the account signs into, so the completion
    // flag arrives on a reinstall or a second phone with no slots behind it.
    // Read as a choice, it answers "you picked nothing" for a user whose two
    // apps are sitting in the mirror, unread.
    ControlCenterConfiguration flagOnly() => const ControlCenterConfiguration(
      slotItems: [],
      enabledWidgets: {},
      setupCompleted: true,
    );

    test('reads the mirror instead of answering for the user', () {
      final menu = resolve(
        setup: flagOnly(),
        mirror: const ['Habits', 'Calendar'],
      );

      expect(menu.activeApps, {'Habits', 'Calendar'});
      expect(menu.source, HomeMenuSource.mirror);
    });

    test('never claims authority it does not have', () {
      // Authority is what sends the answer back over the mirror. An empty
      // answer written back would erase the only copy of the choice.
      final menu = resolve(setup: flagOnly(), mirror: null);

      expect(menu.isAuthoritative, isFalse);
      expect(menu.source, HomeMenuSource.unknown);
    });

    test('is told apart from a choice that really was empty', () {
      // Slots are always saved as a full set, empty ones included — so four
      // blanks is a user who picked nothing, and no list at all is a device
      // that was never asked.
      final emptyChoice = resolve(
        setup: setupWith(const ['', '', '', '']),
        mirror: const ['Habits'],
      );

      expect(emptyChoice.activeApps, isEmpty);
      expect(emptyChoice.source, HomeMenuSource.setup);
    });
  });

  group('never configured anywhere', () {
    test('a genuine first run gets the starter menu', () {
      final menu = resolve(
        setup: ControlCenterConfiguration.empty(),
        serverSetupCompleted: false,
      );

      expect(menu.activeApps, HomeMenuResolver.starterApps);
      expect(menu.source, HomeMenuSource.starter);
    });
  });

  group('a change made from the menu', () {
    test('survives the next read', () {
      // Enabling a module from the home menu writes it back into the same
      // setup slots the resolver reads, through the catalog's inverse maps.
      // While those were typed out by hand alongside the forward ones, the two
      // directions could disagree — and a menu change would be reverted to the
      // original onboarding choice on the next load.
      const chosen = {'Habits', 'Calendar'};
      final slotItems = [
        for (final app in chosen) ControlCenterCatalog.homeAppToModuleId[app]!,
      ];

      final menu = resolve(setup: setupWith(slotItems));

      expect(menu.activeApps, chosen);
    });
  });

  group('shortcuts', () {
    test('come from the setup slots when setup answered', () {
      final menu = resolve(
        setup: setupWith(['module_habits', 'shortcut_notes', '', '']),
      );

      expect(menu.activeApps, {'Habits'});
      expect(menu.shortcuts, {'notes'});
    });

    test('are left to the caller when another source answered', () {
      final menu = resolve(
        setup: ControlCenterConfiguration.empty(),
        mirror: const ['Habits'],
      );

      expect(menu.shortcuts, isEmpty);
      expect(menu.isAuthoritative, isFalse);
    });
  });
}
