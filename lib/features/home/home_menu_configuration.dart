import '../control_center_setup/control_center_setup_models.dart';

/// Which of the places a menu configuration can live actually answered.
enum HomeMenuSource {
  /// The Control Center setup choice, read from local user-scoped storage.
  /// It is written the instant a pick is made, so it is the authority.
  setup,

  /// The `app_settings.active_apps` row in Supabase — a mirror of [setup]
  /// written straight after it by a best-effort call, and the only thing a
  /// reinstall or a second device has to go on.
  mirror,

  /// Nothing is configured anywhere: a genuine first run, on its way into
  /// setup.
  starter,

  /// The account is set up, but neither source could be read right now.
  unknown,
}

/// What the home menu shows, and who said so.
class HomeMenuConfiguration {
  final HomeMenuSource source;
  final Set<String> activeApps;

  /// The shortcuts picked during setup. Only carries an answer when [source]
  /// is [HomeMenuSource.setup]; no other source keeps a record of them, and
  /// the caller falls back to its own stored preferences.
  final Set<String> shortcuts;

  const HomeMenuConfiguration._({
    required this.source,
    required this.activeApps,
    required this.shortcuts,
  });

  /// Nothing has been read yet, so nothing is claimed. Distinct from a
  /// resolved-but-empty selection: one renders a blank menu, the other renders
  /// the "enable at least one" prompt.
  static const HomeMenuConfiguration unknown = HomeMenuConfiguration._(
    source: HomeMenuSource.unknown,
    activeApps: <String>{},
    shortcuts: <String>{},
  );

  /// A selection the user just made from the running menu — the same standing
  /// as one read back from setup, because it is written straight to it.
  const HomeMenuConfiguration.chosen({
    required Set<String> activeApps,
    required Set<String> shortcuts,
  }) : this._(
         source: HomeMenuSource.setup,
         activeApps: activeApps,
         shortcuts: shortcuts,
       );

  bool get isResolved => source != HomeMenuSource.unknown;

  /// Whether this came from the user's own setup choice, which is what makes
  /// it safe to write back over the mirror.
  bool get isAuthoritative => source == HomeMenuSource.setup;
}

/// Turns the two places a menu configuration can live into the one answer the
/// home menu renders.
///
/// The choice made in Control Center setup goes to local, user-scoped
/// preferences synchronously; the Supabase mirror is written right after by a
/// call whose failure is swallowed. So when the two disagree the local one is
/// right, and it answers first — the mirror only speaks for a device that has
/// no local record at all.
///
/// The rule the whole thing exists for: the menu never shows an app the user
/// did not pick. An account that is set up but momentarily unreadable resolves
/// to [HomeMenuSource.unknown] — show nothing, fill it in when a read lands —
/// never to the starter menu.
abstract final class HomeMenuResolver {
  static const Set<String> primaryApps = {
    'Pareto',
    'Habits',
    'Calendar',
    'ScreenTimeManager',
  };

  /// What a device with nothing configured anywhere starts on.
  static const Set<String> starterApps = primaryApps;

  static HomeMenuConfiguration resolve({
    required ControlCenterConfiguration setup,
    required List<String>? mirroredActiveApps,
    required bool serverSetupCompleted,
  }) {
    final chosen = setup.toState();
    final chosenApps = chosen.selectedModules
        .map((item) => ControlCenterCatalog.moduleIdToHomeApp[item.id])
        .whereType<String>()
        .where(primaryApps.contains)
        .toSet();

    // Whether this device holds a slot record of its own. The slots are always
    // saved as a full set — the empty ones included — so an empty list is the
    // absence of the key, never a user who picked nothing.
    final hasLocalRecord = setup.slotItems.isNotEmpty;

    // Finished setup answers even when it names nothing: picking no app is a
    // choice, and a menu that answers it with four is the bug this guards
    // against. Unfinished setup answers too as long as it names something —
    // the slots are written on every pick, so the choices outlive a completion
    // flag that never landed.
    //
    // The completion flag alone is not that choice. It is copied down from
    // `profiles.setup_completed` onto every device the account signs into, so
    // a reinstall or a second phone carries it with no slots behind it. Read
    // on its own it turns "this device has no record" into "the user chose
    // nothing" — an answer, and an authoritative one, which then goes and
    // overwrites the mirror that was holding the real choice all along.
    if (chosenApps.isNotEmpty || (setup.setupCompleted && hasLocalRecord)) {
      return HomeMenuConfiguration.chosen(
        activeApps: chosenApps,
        shortcuts: chosen.selectedShortcuts
            .map(
              (item) => ControlCenterCatalog.shortcutIdToHomeShortcut[item.id],
            )
            .whereType<String>()
            .toSet(),
      );
    }

    final mirrored =
        mirroredActiveApps?.where(primaryApps.contains).toSet() ??
        const <String>{};
    if (mirrored.isNotEmpty) {
      return HomeMenuConfiguration._(
        source: HomeMenuSource.mirror,
        activeApps: mirrored,
        shortcuts: const <String>{},
      );
    }

    // Set up somewhere, readable nowhere — a transient failure, not a fresh
    // account. Wait for a read that works instead of inventing a menu.
    if (serverSetupCompleted) return HomeMenuConfiguration.unknown;

    return const HomeMenuConfiguration._(
      source: HomeMenuSource.starter,
      activeApps: starterApps,
      shortcuts: <String>{},
    );
  }
}
