import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../../core/providers/language_provider.dart';

/// The day the onboarding counts in: sixteen waking hours, not twenty-four,
/// because sleep is time the phone could never have taken. The intro's sums and
/// the goal step's reaction both read it from here, so they agree.
const double kWakingHoursPerDay = 16;

/// Whole days a year that [hoursPerDay] of waking time adds up to.
int wakingDaysPerYear(double hoursPerDay) =>
    (hoursPerDay * 365 / kWakingHoursPerDay).round();

enum ControlCenterItemType { module, shortcut }

enum MainModule { screenTime, schedule, habits, todo }

enum ControlShortcut { rank, blockAppsAndSites, streak, notes }

enum DashboardWidget { notes, winStreak, rank, blackoutButton }

enum SetupStep {
  /// The opening conversation. First step rather than a screen before the
  /// flow: the narrator is the same one throughout, so there is nothing to
  /// hand over between them.
  intro,

  /// Base path: how much of the declared time the user wants back.
  goal,

  /// Base path, Android only: the apps that take the time, picked into the
  /// block card (see [trapsPickedInApp]).
  traps,

  /// Base path: the access the blocks need (D16). On Android it follows a trap
  /// pick; on iPhone it is where the apps are picked, in Apple's own list.
  access,

  /// Base path: the look, picked once and kept when setup ends (D14).
  themePicker,

  /// Base path: the finished app, kept to end the walk (D15).
  reveal,

  /// God path, from its first step on: the centre's modules.
  modulePicker,
  moduleConfirmation,
  dashboardIntro,
  dashboardWidgets,
}

/// Which walk the setup is running.
///
/// The base walk is what every new user goes through. The God walk is the
/// centre's first build, run once when God is activated (D4), and it never
/// touches the base walk's steps.
enum ControlCenterPath { base, god }

extension ControlCenterPathSteps on ControlCenterPath {
  /// Every step this walk can show, in order. Android's permissions are not one
  /// of them: they are asked on the access step, or on the first block.
  List<SetupStep> get steps => switch (this) {
    ControlCenterPath.base => const [
      SetupStep.intro,
      SetupStep.goal,
      SetupStep.traps,
      SetupStep.access,
      SetupStep.themePicker,
      SetupStep.reveal,
    ],
    ControlCenterPath.god => const [
      SetupStep.modulePicker,
      SetupStep.moduleConfirmation,
      SetupStep.dashboardIntro,
      SetupStep.dashboardWidgets,
    ],
  };

  /// The steps this walk shows for the choices on record, on this platform.
  ///
  /// On iPhone the apps are picked once, in Apple's list on the access step,
  /// and the grid is not shown. On Android the grid is the pick, and the access
  /// step only follows it: with nothing picked there is nothing to ask for.
  List<SetupStep> stepsFor(OnboardingChoices choices) => [
    for (final step in steps)
      if (switch (step) {
        SetupStep.traps => trapsPickedInApp,
        SetupStep.access => !trapsPickedInApp || choices.trapIds.isNotEmpty,
        _ => true,
      })
        step,
  ];

  SetupStep get firstStep => steps.first;
}

/// Whether the apps to block are picked in WakeApp's own grid (L30).
///
/// On iPhone they cannot be: only Apple's picker can hand over an app to block,
/// and Apple lets no app pre-tick it. A grid of ours in front of it made the
/// user pick the same apps twice, so on iPhone the access step opens Apple's
/// picker straight away and the grid is not shown. On Android the grid is the
/// pick: its apps are blocked as they are, with nothing to tick a second time.
bool get trapsPickedInApp => defaultTargetPlatform != TargetPlatform.iOS;

/// The daily allowance each picked app gets once the account exists (D16). A
/// limit rather than a full block: the app opens, for 15 minutes a day.
const int kTrapDailyLimitMinutes = 15;

enum BlockPlatform { ios, android }

/// A block the onboarding decided on, waiting for the account to exist.
///
/// Held on the device under the guest scope until sign-up hands it over, then
/// turned into a real blocked app on the home. The iOS selection is kept as its
/// token ([nativePayload]); Android keeps the package ([nativeIdentifier]).
class PendingBlock {
  final BlockPlatform platform;
  final String name;
  final String? nativeIdentifier;
  final String? nativePayload;

  const PendingBlock({
    required this.platform,
    required this.name,
    this.nativeIdentifier,
    this.nativePayload,
  });

  Map<String, dynamic> toJson() => {
    'platform': platform.name,
    'name': name,
    if (nativeIdentifier != null) 'native_identifier': nativeIdentifier,
    if (nativePayload != null) 'native_payload': nativePayload,
  };

  /// Null for an entry this build does not understand, so one bad entry cannot
  /// take the others with it.
  static PendingBlock? fromJson(Map<String, dynamic> json) {
    final platformName = json['platform'];
    final platform = BlockPlatform.values.where((p) => p.name == platformName);
    final name = json['name'];
    if (platform.isEmpty || name is! String || name.trim().isEmpty) return null;
    return PendingBlock(
      platform: platform.first,
      name: name.trim(),
      nativeIdentifier: json['native_identifier'] as String?,
      nativePayload: json['native_payload'] as String?,
    );
  }
}

sealed class ControlCenterItem {
  final String id;

  /// Translation key for the item's name.
  ///
  /// The name is not stored as copy here: these same modules and shortcuts are
  /// named again on the home menu, in the home widget and in the first-run
  /// checklist, and those already resolve their labels through
  /// [LanguageProvider.t]. Holding a key rather than a string is what keeps the
  /// five surfaces on one word instead of five hand-typed copies of it — the
  /// subtitles below can stay literal because they are narrator prose that
  /// exists nowhere else.
  final String titleKey;
  final String subtitle;
  final String subtitleEn;
  final IconData icon;
  final ControlCenterItemType type;

  const ControlCenterItem({
    required this.id,
    required this.titleKey,
    required this.subtitle,
    required this.subtitleEn,
    required this.icon,
    required this.type,
  });

  /// Returns the subtitle for the current language.
  String localizedSubtitle(bool isFr) => isFr ? subtitle : subtitleEn;

  /// Returns the name for the current language.
  String localizedTitle(LanguageProvider language) => language.t(titleKey);
}

class ControlCenterModuleItem extends ControlCenterItem {
  final MainModule module;

  const ControlCenterModuleItem._({
    required this.module,
    required super.id,
    required super.titleKey,
    required super.subtitle,
    required super.subtitleEn,
    required super.icon,
  }) : super(type: ControlCenterItemType.module);

  factory ControlCenterModuleItem(MainModule module) {
    switch (module) {
      case MainModule.screenTime:
        return const ControlCenterModuleItem._(
          module: MainModule.screenTime,
          id: 'module_screen_time',
          titleKey: 'screen_time',
          subtitle: 'Contrôle les apps qui te prennent du temps.',
          subtitleEn: 'Control the apps that eat your time.',
          icon: CupertinoIcons.shield_lefthalf_fill,
        );
      case MainModule.schedule:
        return const ControlCenterModuleItem._(
          module: MainModule.schedule,
          id: 'module_schedule',
          titleKey: 'calendar',
          subtitle: 'Planifie tes règles selon ton emploi du temps.',
          subtitleEn: 'Schedule your rules around your day.',
          icon: CupertinoIcons.calendar,
        );
      case MainModule.habits:
        return const ControlCenterModuleItem._(
          module: MainModule.habits,
          id: 'module_habits',
          titleKey: 'habits',
          subtitle: 'Construis des routines et garde ton élan.',
          subtitleEn: 'Build routines and keep your momentum.',
          icon: CupertinoIcons.flame_fill,
        );
      case MainModule.todo:
        return const ControlCenterModuleItem._(
          module: MainModule.todo,
          id: 'module_todo',
          titleKey: 'tasks',
          subtitle: 'Transforme tes tâches en actions concrètes.',
          subtitleEn: 'Turn your tasks into concrete action.',
          icon: CupertinoIcons.check_mark_circled,
        );
    }
  }
}

class ControlCenterShortcutItem extends ControlCenterItem {
  final ControlShortcut shortcut;

  const ControlCenterShortcutItem._({
    required this.shortcut,
    required super.id,
    required super.titleKey,
    required super.subtitle,
    required super.subtitleEn,
    required super.icon,
  }) : super(type: ControlCenterItemType.shortcut);

  factory ControlCenterShortcutItem(ControlShortcut shortcut) {
    switch (shortcut) {
      case ControlShortcut.rank:
        return const ControlCenterShortcutItem._(
          shortcut: ControlShortcut.rank,
          id: 'shortcut_rank',
          titleKey: 'rank',
          subtitle: 'Ton classement et ton niveau de performance.',
          subtitleEn: 'Your ranking and performance level.',
          icon: CupertinoIcons.star_fill,
        );
      case ControlShortcut.blockAppsAndSites:
        return const ControlCenterShortcutItem._(
          shortcut: ControlShortcut.blockAppsAndSites,
          id: 'shortcut_block_apps_and_sites',
          titleKey: 'block_apps_sites',
          subtitle: 'Bloque les apps et sites distrayants.',
          subtitleEn: 'Block distracting apps and sites.',
          icon: CupertinoIcons.shield_fill,
        );
      case ControlShortcut.streak:
        return const ControlCenterShortcutItem._(
          shortcut: ControlShortcut.streak,
          id: 'shortcut_streak',
          titleKey: 'streak',
          subtitle: 'Ta série et tes habitudes de régularité.',
          subtitleEn: 'Your streak and consistency habits.',
          icon: CupertinoIcons.flame_fill,
        );
      case ControlShortcut.notes:
        return const ControlCenterShortcutItem._(
          shortcut: ControlShortcut.notes,
          id: 'shortcut_notes',
          titleKey: 'notes',
          subtitle: 'Tes notes et pensées du moment.',
          subtitleEn: 'Your notes and passing thoughts.',
          icon: CupertinoIcons.doc_text_fill,
        );
    }
  }
}

class ControlCenterCatalog {
  static const List<MainModule> mainModules = [
    MainModule.screenTime,
    MainModule.schedule,
    MainModule.habits,
    MainModule.todo,
  ];

  static const List<ControlShortcut> shortcuts = [
    ControlShortcut.rank,
    ControlShortcut.blockAppsAndSites,
    ControlShortcut.streak,
    ControlShortcut.notes,
  ];

  static const Set<DashboardWidget> defaultWidgets = {
    DashboardWidget.notes,
    DashboardWidget.winStreak,
    DashboardWidget.blackoutButton,
  };

  /// The one app the God centre always keeps (D12). The God setup places it
  /// first and nothing takes it off, the way the Blackout card never leaves.
  static const MainModule alwaysOnModule = MainModule.screenTime;

  /// The slot item ids that cannot be removed from the centre.
  static final Set<String> alwaysOnItemIds = {
    ControlCenterModuleItem(alwaysOnModule).id,
  };

  static ControlCenterItem? itemFromId(String id) {
    for (final module in mainModules) {
      final item = ControlCenterModuleItem(module);
      if (item.id == id) return item;
    }
    for (final shortcut in shortcuts) {
      final item = ControlCenterShortcutItem(shortcut);
      if (item.id == id) return item;
    }
    return null;
  }

  // Home-screen mini-app / shortcut display keys, keyed by this catalog's
  // item ids. This is the single source of truth for translating a setup
  // slot pick into what home_screen.dart renders: it used to be duplicated
  // separately in the setup screen, and the two copies could drift apart.
  static const Map<String, String> moduleIdToHomeApp = {
    'module_screen_time': 'ScreenTimeManager',
    'module_schedule': 'Calendar',
    'module_habits': 'Habits',
    'module_todo': 'Pareto',
  };

  static const Map<String, String> shortcutIdToHomeShortcut = {
    'shortcut_rank': 'rank',
    'shortcut_block_apps_and_sites': 'block_apps',
    'shortcut_streak': 'streak',
    'shortcut_notes': 'notes',
  };

  // Home writes back too — a module toggled from the menu has to land in the
  // same slots setup wrote. Derived rather than typed out a second time: the
  // hand-written inverse is how the two directions drifted apart before.
  static final Map<String, String> homeAppToModuleId = {
    for (final entry in moduleIdToHomeApp.entries) entry.value: entry.key,
  };

  static final Map<String, String> homeShortcutToShortcutId = {
    for (final entry in shortcutIdToHomeShortcut.entries)
      entry.value: entry.key,
  };
}

/// What the onboarding asked and the user decided, kept apart from the centre's
/// own configuration. Home rewrites that configuration on every menu change, so
/// these choices cannot ride along with it.
class OnboardingChoices {
  /// Minutes a day the user aims for, or null until they have picked a goal.
  final int? dailyTargetMinutes;

  /// Ids from [OnboardingTraps], in the order they were picked.
  final List<String> trapIds;

  /// The first name typed in the intro, trimmed. Empty until it is typed.
  final String name;

  /// The hours a day the user said they spend on their phone, or null until the
  /// intro asks. Every step after the intro is built on them, so an interrupted
  /// walk resumes past the intro only when they are known.
  final double? declaredHoursPerDay;

  /// The blocks the access step settled on. Null until the access step has been
  /// answered, so a walk interrupted there asks again; empty when the user said
  /// "Plus tard" or nothing could be picked.
  final List<PendingBlock>? pendingBlocks;

  const OnboardingChoices({
    this.dailyTargetMinutes,
    this.trapIds = const [],
    this.name = '',
    this.declaredHoursPerDay,
    this.pendingBlocks,
  });

  static const OnboardingChoices empty = OnboardingChoices();

  /// [clearPendingBlocks] is the only way to set [pendingBlocks] back to null:
  /// a null argument means "keep what is there", as for every other field.
  OnboardingChoices copyWith({
    int? dailyTargetMinutes,
    List<String>? trapIds,
    String? name,
    double? declaredHoursPerDay,
    List<PendingBlock>? pendingBlocks,
    bool clearPendingBlocks = false,
  }) {
    return OnboardingChoices(
      dailyTargetMinutes: dailyTargetMinutes ?? this.dailyTargetMinutes,
      trapIds: trapIds ?? this.trapIds,
      name: name ?? this.name,
      declaredHoursPerDay: declaredHoursPerDay ?? this.declaredHoursPerDay,
      pendingBlocks: clearPendingBlocks
          ? null
          : (pendingBlocks ?? this.pendingBlocks),
    );
  }
}

class ControlCenterSetupState {
  final List<ControlCenterItem> selectedModules;
  final List<ControlCenterItem> selectedShortcuts;
  final Set<DashboardWidget> enabledDashboardWidgets;
  final SetupStep currentStep;
  final bool hasCompletedSetup;

  final OnboardingChoices choices;

  const ControlCenterSetupState({
    required this.selectedModules,
    required this.selectedShortcuts,
    required this.enabledDashboardWidgets,
    required this.currentStep,
    required this.hasCompletedSetup,
    this.choices = OnboardingChoices.empty,
  });

  factory ControlCenterSetupState.initial() {
    return ControlCenterSetupState(
      selectedModules: const [],
      selectedShortcuts: const [],
      enabledDashboardWidgets: ControlCenterCatalog.defaultWidgets,
      currentStep: SetupStep.intro,
      hasCompletedSetup: false,
    );
  }

  int get maxSlots => 4;

  List<ControlCenterItem?> get slots {
    final items = <ControlCenterItem>[...selectedModules, ...selectedShortcuts];
    final trimmed = items.take(maxSlots).toList(growable: false);
    final padded = <ControlCenterItem?>[...trimmed];
    while (padded.length < maxSlots) {
      padded.add(null);
    }
    return padded;
  }

  int get filledSlots => slots.whereType<ControlCenterItem>().length;
  int get remainingSlots => (maxSlots - filledSlots).clamp(0, maxSlots);

  bool containsItemId(String itemId) {
    for (final item in selectedModules) {
      if (item.id == itemId) return true;
    }
    for (final item in selectedShortcuts) {
      if (item.id == itemId) return true;
    }
    return false;
  }

  ControlCenterSetupState copyWith({
    List<ControlCenterItem>? selectedModules,
    List<ControlCenterItem>? selectedShortcuts,
    Set<DashboardWidget>? enabledDashboardWidgets,
    SetupStep? currentStep,
    bool? hasCompletedSetup,
    OnboardingChoices? choices,
  }) {
    return ControlCenterSetupState(
      selectedModules: selectedModules ?? this.selectedModules,
      selectedShortcuts: selectedShortcuts ?? this.selectedShortcuts,
      enabledDashboardWidgets:
          enabledDashboardWidgets ?? this.enabledDashboardWidgets,
      currentStep: currentStep ?? this.currentStep,
      hasCompletedSetup: hasCompletedSetup ?? this.hasCompletedSetup,
      choices: choices ?? this.choices,
    );
  }
}

class ControlCenterConfiguration {
  final List<String> slotItems;
  final Set<String> enabledWidgets;
  final bool setupCompleted;

  /// The furthest step the user had reached when setup was last written.
  ///
  /// Null for a configuration written by a build that did not record it, and
  /// for one that never got started. Without it a checkpoint could say what
  /// the user had chosen but not where they were, so every interrupted setup
  /// resumed at the module picker — and someone stopped on the theme screen
  /// sat through the whole home walkthrough again to get back to it.
  final SetupStep? reachedStep;

  const ControlCenterConfiguration({
    required this.slotItems,
    required this.enabledWidgets,
    required this.setupCompleted,
    this.reachedStep,
  });

  factory ControlCenterConfiguration.empty() =>
      const ControlCenterConfiguration(
        slotItems: [],
        enabledWidgets: {},
        setupCompleted: false,
      );

  static ControlCenterConfiguration fromState(ControlCenterSetupState state) {
    final slots = <String>[
      for (final item in state.slots)
        if (item == null) '' else item.id,
    ];
    final widgets = state.enabledDashboardWidgets.map((w) => w.name).toSet();
    return ControlCenterConfiguration(
      slotItems: slots,
      enabledWidgets: widgets,
      setupCompleted: state.hasCompletedSetup,
      reachedStep: state.currentStep,
    );
  }

  ControlCenterSetupState toState({SetupStep startStep = SetupStep.intro}) {
    final modules = <ControlCenterItem>[];
    final shortcuts = <ControlCenterItem>[];
    for (final id in slotItems) {
      if (id.trim().isEmpty) continue;
      final item = ControlCenterCatalog.itemFromId(id.trim());
      if (item == null) continue;
      if (item.type == ControlCenterItemType.module) {
        modules.add(item);
      } else {
        shortcuts.add(item);
      }
    }
    final widgetSet = <DashboardWidget>{};
    for (final raw in enabledWidgets) {
      for (final widget in DashboardWidget.values) {
        if (widget.name == raw) widgetSet.add(widget);
      }
    }
    return ControlCenterSetupState(
      selectedModules: modules.take(4).toList(growable: false),
      selectedShortcuts: shortcuts.take(4).toList(growable: false),
      enabledDashboardWidgets: widgetSet.isEmpty
          ? ControlCenterCatalog.defaultWidgets
          : widgetSet,
      currentStep: startStep,
      hasCompletedSetup: setupCompleted,
    );
  }
}
