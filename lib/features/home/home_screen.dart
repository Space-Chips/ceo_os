import 'dart:math' as math;
import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../components/components.dart';
import '../../core/access/access_tier.dart';
import '../../core/app_events.dart';
import '../../core/config/apple_review_compliance.dart';
import '../../core/models/habit_models.dart';
import '../../core/models/insights_models.dart';
import '../../core/models/settings_models.dart';
import '../../core/providers/habit_provider.dart';
import '../../core/providers/task_provider.dart';
import '../../core/repositories/feature_repository.dart';
import '../../core/repositories/insights_repository.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/services/stats_engine.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/app_logger.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/rank_art.dart';
import '../screen_time_setup/screen_time_setup_controller.dart';
import '../control_center_setup/control_center_setup_models.dart';
import '../control_center_setup/control_center_setup_store.dart';
import '../ceo_mode/widgets/blackout_hero_card.dart';
import 'home_landing_duties.dart';
import 'home_menu_configuration.dart';
import 'widgets/home_top_bar_parts.dart';
import 'widgets/side_menu.dart';
import '../first_run/first_run_models.dart';
import '../first_run/widgets/first_run_beacon.dart';
import '../calendar/add_event_sheet.dart';
import '../habits/add_habit_sheet.dart';
import '../tasks/add_task_sheet.dart';
import '../../components/ambient_backdrop.dart';
import '../../components/glass_card.dart';
import '../../components/offline_banner.dart';
import '../../components/skeleton.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final InsightsRepository _insightsRepository = InsightsRepository();
  final UserRepository _userRepository = UserRepository();
  final FeatureRepository _featureRepository = FeatureRepository();
  final StatsEngine _statsEngine = StatsEngine();

  static const Set<String> _defaultEnabledShortcuts = {
    'rank',
    'notes',
    'streak',
  };
  static const List<String> _shortcutOrder = [
    'rank',
    'leaderboard',
    'family_time',
    'block_apps',
    'streak',
    'notes',
  ];
  static const Set<String> _socialShortcutIds = {'leaderboard', 'family_time'};

  Future<DashboardSnapshot>? _snapshotFuture;
  HabitProvider? _habitProvider;
  TaskProvider? _taskProvider;
  Timer? _refreshDebounce;
  Timer? _menuDebounce;

  /// Numbers each read of the menu. A read answers only if no later one has
  /// started since: a slow read begun before the God setup finished must not
  /// land after the read of what it saved and put the empty menu back.
  int _menuReads = 0;
  String? _settingsId;

  // Starts unresolved on purpose: an optimistic seed of the starter menu is
  // how the home screen used to show four apps to someone who picked one, and
  // then take three of them away a moment later. Showing nothing and filling
  // it in is the compromise that goes the right way.
  HomeMenuConfiguration _menu = HomeMenuConfiguration.unknown;
  Set<String> _enabledShortcuts = {..._defaultEnabledShortcuts};
  ControlCenterConfiguration _controlCenterConfiguration =
      ControlCenterConfiguration.empty();
  Set<DashboardWidget> _enabledDashboardWidgets =
      ControlCenterCatalog.defaultWidgets;
  Future<bool>? _pendingYesterdayValidationFuture;
  bool _isBootstrapping = false;

  /// Null until the first read: the pill shows a bone, not a zero.
  int? _winStreak;

  /// False until tasks, events and habits have been read once: until then
  /// the counts of the main card are bones.
  bool _baseDataRead = false;

  /// False until the menu configuration has been read once, whatever came of
  /// it: until then the apps grid is bones. A menu that stays unresolved after
  /// the read (no slots on this device, no mirror) shows nothing, as before.
  bool _menuRead = false;
  String? _lastDataSignature;

  Set<String> get _activeApps => _menu.activeApps;

  bool get _showSocialScreenTimeSurfaces =>
      AppleReviewCompliance.allowSocialScreenTimeSurfaces;

  /// The snapshot the device holds, shown while the fresh one is read.
  DashboardSnapshot? _heldSnapshot;

  @override
  void initState() {
    super.initState();
    _takeDeviceCopy();
    _snapshotFuture = _insightsRepository.getDashboardSnapshot();
    unawaited(_statsEngine.recordDashboardOpened());
    centreConfigurationChanged.addListener(_handleCentreChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _bootstrap();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final habitProvider = context.read<HabitProvider>();
    final taskProvider = context.read<TaskProvider>();

    if (!identical(_habitProvider, habitProvider)) {
      _habitProvider?.removeListener(_handleSourceDataChanged);
      _habitProvider = habitProvider;
      _habitProvider?.addListener(_handleSourceDataChanged);
    }

    if (!identical(_taskProvider, taskProvider)) {
      _taskProvider?.removeListener(_handleSourceDataChanged);
      _taskProvider = taskProvider;
      _taskProvider?.addListener(_handleSourceDataChanged);
    }
  }

  /// Puts what the device holds on the Control Center's first frame (L39): the
  /// centre chosen on this device, the last snapshot, the streak, and the
  /// tasks, events and habits the providers carry. The reads started by
  /// [_bootstrap] only bring them up to date.
  void _takeDeviceCopy() {
    _heldSnapshot = _insightsRepository.peekDashboardSnapshot();
    final streak = _userRepository.peekWinStreak();
    if (streak != null) _winStreak = streak.streak?.currentStreak ?? 0;
    final tasks = context.read<TaskProvider>();
    _baseDataRead =
        tasks.hasLoaded &&
        tasks.hasLoadedEvents &&
        context.read<HabitProvider>().hasLoaded;
    final config = ControlCenterSetupStore.peek()?.loadNow();
    if (config == null) return;
    final menu = _resolveMenu(config, _featureRepository.peekAppSettings());
    if (!menu.isResolved) return;
    _applyMenu(config, menu);
  }

  HomeMenuConfiguration _resolveMenu(
    ControlCenterConfiguration config,
    AppSettings? settings,
  ) => HomeMenuResolver.resolve(
    setup: config,
    mirroredActiveApps: settings?.activeApps,
    serverSetupCompleted: context.read<AuthProvider>().hasCompletedSetup,
  );

  void _applyMenu(
    ControlCenterConfiguration config,
    HomeMenuConfiguration menu,
  ) {
    _controlCenterConfiguration = config;
    _enabledDashboardWidgets = config.toState().enabledDashboardWidgets;
    _menu = menu;
    _enabledShortcuts = _normalizeEnabledShortcuts(
      _shortcutsFor(menu),
      menu.activeApps,
    );
    _menuRead = true;
  }

  /// Re-reads the menu whenever the centre's configuration is written.
  ///
  /// The menu is a view of the setup slots, and what writes them runs over this
  /// screen (the God setup, opened by the first-run guide) or beside it (the
  /// Screen time repair). Waiting to be returned to does not work: closing a
  /// pushed route notifies no route listener, so after the God setup the home
  /// kept the empty menu it had read before it. A walk saves on every pick, so
  /// the reads are gathered into one.
  void _handleCentreChanged() {
    _menuDebounce?.cancel();
    _menuDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) unawaited(_applyMenuConfiguration());
    });
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    _menuDebounce?.cancel();
    centreConfigurationChanged.removeListener(_handleCentreChanged);
    _habitProvider?.removeListener(_handleSourceDataChanged);
    _taskProvider?.removeListener(_handleSourceDataChanged);
    super.dispose();
  }

  Future<void> _loadWinStreak() async {
    try {
      final streak = await _userRepository.getWinStreak();
      if (!mounted) return;
      setState(() {
        _winStreak = streak?.currentStreak ?? 0;
      });
    } catch (error) {
      debugPrint('🏠 win streak read failed: $error');
      if (mounted && _winStreak == null) setState(() => _winStreak = 0);
    }
  }

  void _handleSourceDataChanged() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      _reloadSnapshot();
    });
  }

  /// Reads the whole menu configuration and applies it in one pass.
  ///
  /// It used to take three: an optimistic starter menu, a Supabase read that
  /// narrowed it, and a reconcile that re-derived the truth from the setup
  /// slots and overwrote both. Every one of them could be the last to run, so
  /// what the user saw depended on which read won the race. Now the setup
  /// configuration is loaded first, [HomeMenuResolver] names the one source
  /// entitled to answer, and the mirrors are repaired behind the result.
  Future<void> _applyMenuConfiguration() async {
    final read = ++_menuReads;
    try {
      final store = await ControlCenterSetupStore.create();
      final config = await store.load();
      if (!mounted || read != _menuReads) return;

      final settings = await _featureRepository.getAppSettings();
      if (!mounted || read != _menuReads) return;

      final menu = _resolveMenu(config, settings);

      debugPrint(
        '🔧CFG menu source=${menu.source.name} apps=${menu.activeApps} '
        'setupSlots=${config.slotItems} '
        'mirror=${settings?.activeApps}',
      );

      setState(() {
        _settingsId = settings?.id;
        _applyMenu(config, menu);
      });

      if (!menu.isResolved) return;
      // Only a choice the user actually made is worth writing back over the
      // mirror. Echoing the mirror at itself, or a starter menu nobody picked,
      // would turn a guess into a stored fact.
      if (menu.isAuthoritative) {
        unawaited(_syncMirroredActiveApps(menu.activeApps));
      }
    } catch (error) {
      AppLogger.error('Could not read the home menu.', error);
      // A failed read still ends the wait: the grid leaves its bones for
      // whatever the menu holds, as an unresolved menu always has.
      if (mounted && read == _menuReads && !_menuRead) {
        setState(() => _menuRead = true);
      }
    }
  }

  /// Where the shortcut selection comes from, given who answered for the apps.
  ///
  /// Setup keeps shortcuts in the same slots as the modules, so when it
  /// answers it answers for both. Any other source has no record of them: the
  /// starter menu gets the default set, every other source none.
  Set<String> _shortcutsFor(HomeMenuConfiguration menu) {
    if (menu.isAuthoritative) return menu.shortcuts;
    if (menu.source == HomeMenuSource.starter) return _defaultEnabledShortcuts;
    return const <String>{};
  }

  /// Repairs the Supabase mirror when it has drifted from the setup choice.
  /// Best effort by design: the menu is already right without it, and this
  /// only saves the next device from reading a stale list — which is exactly
  /// why a failure here has to be audible. A mirror that never lands leaves
  /// the next install with nothing to fall back on, and nobody the wiser.
  Future<void> _syncMirroredActiveApps(Set<String> activeApps) async {
    try {
      await FeatureRepository().saveActiveApps(activeApps.toList());
    } catch (error) {
      AppLogger.error('Could not repair the app_settings mirror.', error);
    }
  }

  // Rewrites the setup slot config (control_center.slot_items.v1) — the source
  // [HomeMenuResolver] treats as authoritative — from the current runtime menu
  // selection. Without this, modules/shortcuts added or removed from the home
  // menu are reverted to the original onboarding choice on the next load
  // (return-to-home or relaunch).
  Future<void> _persistSelectionToSetupConfig() async {
    final slotItems = <String>[
      for (final app in _activeApps)
        ?ControlCenterCatalog.homeAppToModuleId[app],
      for (final shortcut in _enabledShortcuts)
        ?ControlCenterCatalog.homeShortcutToShortcutId[shortcut],
    ];
    final updated = ControlCenterConfiguration(
      slotItems: slotItems,
      enabledWidgets: _controlCenterConfiguration.enabledWidgets,
      setupCompleted: true,
    );
    if (mounted) {
      setState(() => _controlCenterConfiguration = updated);
    } else {
      _controlCenterConfiguration = updated;
    }
    try {
      final store = await ControlCenterSetupStore.create();
      await store.save(updated);
    } catch (_) {}
  }

  /// Always the manager. Screen Time access is not asked for here: it is asked
  /// the first time the user blocks, from the same block card as on the base
  /// home.
  void _openScreenTimeEntry() {
    context.push('/screen-time-manager');
  }

  Set<String> _normalizeEnabledShortcuts(
    Set<String> shortcuts,
    Set<String> activeApps,
  ) {
    final ordered = _shortcutOrder
        .where(
          (shortcutId) =>
              shortcuts.contains(shortcutId) &&
              (_showSocialScreenTimeSurfaces ||
                  !_socialShortcutIds.contains(shortcutId)),
        )
        .toList();
    final remainingSlots = (_maxVisibleHomeItems - activeApps.length).clamp(
      0,
      ordered.length,
    );
    return ordered.take(remainingSlots).toSet();
  }

  Future<void> _bootstrap() async {
    if (!mounted || _isBootstrapping) return;
    _isBootstrapping = true;
    try {
      // The redirect-based auth flow can build a fresh Home before Supabase has
      // finished restoring the session. Every per-user read below (app_settings
      // and the user-scoped setup slot config) keys off the current user, so
      // loading while it is momentarily null silently yields "no data" — and
      // the menu falls back to the 4-app default. Wait briefly for a stable
      // authenticated user before touching any of them.
      await awaitSignedInUser(isMounted: () => mounted);
      if (!mounted) return;

      // The menu first, and on its own. It reads the setup slots, the Supabase
      // mirror and the auth flag — none of which the calls below produce. It
      // used to sit behind them, which put it one throw away from never
      // running at all: start-up happens once, from initState, so a menu left
      // unresolved here stayed unresolved for the life of the screen while the
      // checklist — which reads the same slots on its own — showed the right
      // modules beside it.
      await _applyMenuConfiguration();
      if (!mounted) return;

      try {
        await _loadBaseData();
      } catch (_) {}

      if (!mounted) return;

      unawaited(context.read<ScreenTimeSetupController>().initialize());

      await _loadWinStreak();
      if (!mounted) return;

      // The menu no longer sends anyone into onboarding.
      //
      // This was the safety gate of the old order, where the account came
      // first and setup came after: an account with no configuration meant
      // someone who had not been through it yet. That is no longer what it
      // means. Onboarding now happens *before* the account, so reaching the
      // menu at all proves it is done — and a missing local configuration
      // just means a device that has not seen this account before. Pushing
      // setup there walked returning users through a flow they finished long
      // ago, which is exactly what signing in exists to skip.
      //
      // They get the default menu, and can rebuild it from their profile.

      setState(() {
        _pendingYesterdayValidationFuture = _hasPendingYesterdayHabits();
      });
    } finally {
      _isBootstrapping = false;
    }
  }

  Future<void> _loadBaseData() async {
    final taskProvider = context.read<TaskProvider>();
    final habitProvider = context.read<HabitProvider>();
    try {
      await Future.wait<void>([
        taskProvider.loadTasks(),
        taskProvider.loadEvents(),
        habitProvider.loadData(),
      ]);
    } finally {
      if (mounted && !_baseDataRead) setState(() => _baseDataRead = true);
    }
  }

  void _reloadSnapshot() {
    setState(() {
      _snapshotFuture = _insightsRepository.getDashboardSnapshot();
    });
  }

  Future<bool> _hasPendingYesterdayHabits() async {
    final habitProvider = context.read<HabitProvider>();
    final yesterday = _dateOnly(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    final habits = habitProvider.habits;
    if (habits.isEmpty) return false;

    final completions = await habitProvider.getCompletionsForRange(
      yesterday,
      yesterday,
    );
    final completionMap = {for (final item in completions) item.habitId: item};

    return habits.any((habit) {
      final created = _dateOnly(habit.createdAt);
      if (created.isAfter(yesterday)) return false;
      if (!_isHabitScheduled(habit, yesterday)) return false;
      return completionMap[habit.id] == null;
    });
  }

  DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  int _habitWeekday(DateTime value) =>
      value.weekday == DateTime.sunday ? 7 : value.weekday;

  bool _isHabitScheduled(Habit habit, DateTime day) {
    if (habit.isDaily) return true;
    final specificDays = habit.specificDays;
    if (specificDays == null || specificDays.isEmpty) return true;
    return specificDays.contains(_habitWeekday(day));
  }

  Future<void> _pushAndRefresh(String route) async {
    await context.push(route);
    if (!mounted) return;
    _reloadSnapshot();
  }

  Future<bool> _togglePrimaryModule(String moduleId, bool enabled) async {
    if (enabled &&
        !_activeApps.contains(moduleId) &&
        _activeApps.length >= _maxVisibleHomeItems) {
      return false;
    }
    final previous = _menu;
    final previousShortcuts = Set<String>.from(_enabledShortcuts);
    final next = Set<String>.from(_activeApps);

    if (enabled) {
      next.add(moduleId);
    } else {
      next.remove(moduleId);
    }
    final normalizedShortcuts = _normalizeEnabledShortcuts(
      _enabledShortcuts,
      next,
    );

    setState(() {
      _menu = HomeMenuConfiguration.chosen(
        activeApps: next,
        shortcuts: normalizedShortcuts,
      );
      _enabledShortcuts = normalizedShortcuts;
    });

    try {
      final id = await _featureRepository.saveActiveAppsFast(
        next.toList(),
        settingsId: _settingsId,
      );
      _settingsId = id;
      await _persistSelectionToSetupConfig();
      return true;
    } catch (_) {
      if (mounted) {
        setState(() {
          _menu = previous;
          _enabledShortcuts = previousShortcuts;
        });
      }
      return false;
    }
  }

  void _openQuickAddTask() {
    showCupertinoModalPopup(
      context: context,
      builder: (_) => const AddTaskSheet(),
    );
  }

  void _openQuickAddHabit() {
    showCupertinoModalPopup(
      context: context,
      builder: (_) => const AddHabitSheet(),
    );
  }

  void _openQuickAddEvent() {
    showCupertinoModalPopup(
      context: context,
      builder: (_) => const AddEventSheet(),
    );
  }

  /// The System Modules the Control Center's menu switches on and off.
  static const List<SideMenuModule> _systemModules = [
    SideMenuModule(
      moduleId: 'Pareto',
      titleKey: 'tasks',
      icon: CupertinoIcons.check_mark_circled,
    ),
    SideMenuModule(
      moduleId: 'Habits',
      titleKey: 'habits',
      icon: CupertinoIcons.checkmark_circle,
    ),
    SideMenuModule(
      moduleId: 'Calendar',
      titleKey: 'calendar',
      icon: CupertinoIcons.calendar,
    ),
    SideMenuModule(
      moduleId: 'ScreenTimeManager',
      titleKey: 'screen_time',
      icon: CupertinoIcons.shield,
    ),
  ];

  /// The Control Center's menu: the God entries, and the System Modules.
  void _openSecondaryMenu() {
    unawaited(
      showSideMenu(
        context,
        entries: sideMenuEntriesFor(AccessTier.god),
        onOpen: (route) => unawaited(_pushAndRefresh(route)),
        modules: SideMenuModules(
          options: _systemModules,
          maxActive: _maxVisibleHomeItems,
          initialActiveApps: _activeApps,
          onToggle: _togglePrimaryModule,
        ),
      ),
    );
  }

  String _localizedRankDisplay(LanguageProvider language, String rawRankName) {
    switch (RankArt.canonicalKey(rawRankName)) {
      case 'awakened':
        return language.t('rank_awakened');
      case 'immortal':
        return language.t('rank_immortal');
      case 'diamond':
        return language.t('rank_diamond');
      case 'platinum':
        return language.t('rank_platinum');
      case 'gold':
        return language.t('rank_gold');
      case 'silver':
        return language.t('rank_silver');
      case 'bronze':
        return language.t('rank_bronze');
      case 'sleeping':
      default:
        return language.t('rank_asleep');
    }
  }

  List<_PrimaryAppCardData> _primaryCards({
    required LanguageProvider language,
    required int pendingTasks,
    required int habitsCount,
  }) {
    final cards = [
      _PrimaryAppCardData(
        moduleId: 'Pareto',
        title: language.t('tasks'),
        icon: CupertinoIcons.check_mark_circled,
        active: _activeApps.contains('Pareto'),
        onTap: () => unawaited(_pushAndRefresh('/tasks')),
        onQuickAdd: _openQuickAddTask,
      ),
      _PrimaryAppCardData(
        moduleId: 'Habits',
        title: language.t('habits'),
        icon: CupertinoIcons.flame_fill,
        active: _activeApps.contains('Habits'),
        onTap: () => unawaited(_pushAndRefresh('/habits')),
        onQuickAdd: _openQuickAddHabit,
      ),
      _PrimaryAppCardData(
        moduleId: 'Calendar',
        title: language.t('calendar'),
        icon: CupertinoIcons.calendar,
        active: _activeApps.contains('Calendar'),
        onTap: () => unawaited(_pushAndRefresh('/calendar')),
        onQuickAdd: _openQuickAddEvent,
      ),
      _PrimaryAppCardData(
        moduleId: 'ScreenTimeManager',
        title: language.t('screen_time'),
        icon: CupertinoIcons.shield,
        active: _activeApps.contains('ScreenTimeManager'),
        onTap: _openScreenTimeEntry,
      ),
    ];
    return cards.where((card) => card.active).toList(growable: false);
  }

  List<Object> _homeGridCards(
    LanguageProvider language, {
    required int pendingTasks,
    required int habitsCount,
  }) {
    final apps = _primaryCards(
      language: language,
      pendingTasks: pendingTasks,
      habitsCount: habitsCount,
    );
    return <Object>[...apps].take(_maxVisibleHomeItems).toList(growable: false);
  }

  static const int _maxVisibleHomeItems = 4;

  // ── One screen (L40, L44) ─────────────────────────────────────────────────
  //
  // The Control Center is one screen, as the base home is: nothing scrolls.
  // Blackout always keeps at least its compact face, ruler included. When the
  // full dashboard and square apps leave it less, the dashboard and the rows
  // of apps give up the same share of their height, each never below what its
  // content needs (L44: the dashboard used to give up everything alone, a thin
  // band above near-square apps). The choice is made on the height there is,
  // not on the number of apps.

  /// Under the top bar, before the dashboard (as on the base home).
  static const double _top = 77;

  /// Between the blocks of the screen, and between two rows of apps.
  static const double _gap = 12;

  /// Under the Blackout card, as on the base home.
  static const double _bottomGap = 12;

  /// The Blackout card's compact face whole, ruler and figure (see
  /// [BlackoutHeroCard]): what the rest of the screen always leaves it.
  static const double _blackoutCompact = 236;

  /// Below this the Blackout card cannot be drawn whole (very large text): the
  /// page then scrolls to a card of [_blackoutCompact].
  static const double _blackoutMin = 150;

  /// A row of apps is never shorter than its card's content: the icon, the
  /// add button and the name.
  static const double _minTileHeight = 100;

  /// The full dashboard's height, to decide whether it fits: the layout itself
  /// uses the card's real height.
  static const double _fullDashboardHeight = 192;

  /// The dashboard at its smallest: the title and the figures on one line
  /// each, beside a small ring.
  static const double _bandDashboardMin = 86;

  /// How the screen's height goes to the dashboard and to a row of apps when
  /// Blackout keeps its compact face. [band] is the dashboard's height when the
  /// full card does not fit (null: the full card); [tile] the tallest a row of
  /// two apps may be. Both give up the same share of their natural height (the
  /// full card, a square), and neither goes below its floor. An app alone on
  /// its row is a band of [_minTileHeight] and takes no share ([bandRows]).
  static ({double? band, double tile}) _share({
    required double height,
    required double width,
    required int pairRows,
    required int bandRows,
    required bool showBlackout,
  }) {
    final square = (width - 40 - _gap) / 2;
    final rows = pairRows + bandRows;
    if (!showBlackout || rows == 0) return (band: null, tile: square);
    final budget =
        height -
        _top -
        _gap -
        (rows - 1) * _gap -
        _gap -
        bandRows * _minTileHeight -
        _blackoutCompact -
        _bottomGap;
    final natural = _fullDashboardHeight + pairRows * square;
    if (budget >= natural) return (band: null, tile: square);
    final share = budget / natural;
    var band = _fullDashboardHeight * share;
    var tile = square * share;
    if (pairRows > 0 && tile < _minTileHeight) {
      tile = _minTileHeight;
      band = budget - pairRows * tile;
    }
    if (band < _bandDashboardMin) {
      band = _bandDashboardMin;
      if (pairRows > 0) {
        tile = ((budget - band) / pairRows).clamp(_minTileHeight, square);
      }
    }
    return (band: band, tile: tile);
  }

  /// The height of a row of two apps when the rows and Blackout share
  /// [region]: [cap] (see [_share]), unless that leaves Blackout less than its
  /// compact face, as a dashboard taller than planned does (very large text).
  static double _tileHeight({
    required double region,
    required double cap,
    required int pairRows,
    required int bandRows,
    required bool showBlackout,
  }) {
    final rows = pairRows + bandRows;
    if (!showBlackout || pairRows == 0) return cap;
    final fit =
        (region -
            (rows - 1) * _gap -
            bandRows * _minTileHeight -
            _gap -
            _blackoutCompact) /
        pairRows;
    return fit.clamp(_minTileHeight, math.max(_minTileHeight, cap));
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    final taskProvider = context.watch<TaskProvider>();
    final habitProvider = context.watch<HabitProvider>();
    final language = context.watch<LanguageProvider>();

    final pendingTasks = taskProvider.tasks.where((t) => !t.completed).length;

    // The height the screen has inside the safe area, read here: under the
    // SafeArea below, the device's insets read as zero, and the split believed
    // it had some 90 points more than the phone (L44).
    final screen = MediaQuery.sizeOf(context);
    final insets = MediaQuery.paddingOf(context);
    final safeHeight = screen.height - insets.top - insets.bottom;

    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: AmbientBackdrop(
        child: SafeArea(
          child: FutureBuilder<DashboardSnapshot>(
            future: _snapshotFuture,
            initialData: _heldSnapshot,
            builder: (context, snapshot) {
              final data = snapshot.data;
              final habitsCount =
                  data?.totalHabits ?? habitProvider.habits.length;
              // A reload swaps the future but keeps the last data: only the
              // very first read shows a bone.
              final scoreRead =
                  snapshot.hasData ||
                  snapshot.connectionState == ConnectionState.done;
              final today = _dateOnly(DateTime.now());
              final eventsToday = taskProvider.events.where((event) {
                final raw = event.eventDate;
                if (raw == null || raw.isEmpty) return false;
                final parsed = DateTime.tryParse(raw);
                if (parsed == null) return false;
                return _dateOnly(parsed) == today;
              }).length;
              final visibleCards = _homeGridCards(
                language,
                pendingTasks: pendingTasks,
                habitsCount: habitsCount,
              );
              final showBlackout = _enabledDashboardWidgets.contains(
                DashboardWidget.blackoutButton,
              );
              // The base home's card, with its gestures: a tap opens Blackout,
              // a hold of a second on the key starts the session. Both guide
              // steps sit on it: opening Blackout and running a session start
              // from the same card.
              // The rows of apps the screen holds: the four bones before the
              // menu is read, nothing when there is no app.
              // A row of two apps shares the height with the dashboard; an app
              // alone on its row (one app, or the third of three) is a band.
              final appCount = !_menuRead
                  ? 4
                  : (!_menu.isResolved ? 0 : visibleCards.length);
              final pairRows = appCount ~/ 2;
              final bandRows = appCount.isOdd ? 1 : 0;
              final rows = pairRows + bandRows;
              final share = _share(
                height: safeHeight,
                width: screen.width,
                pairRows: pairRows,
                bandRows: bandRows,
                showBlackout: showBlackout,
              );
              final blackout = FirstRunBeacon(
                steps: const {
                  FirstRunStep.openBlackout,
                  FirstRunStep.blackoutSession,
                },
                radius: blackoutHeroRadius,
                child: const BlackoutHeroCard(),
              );

              // One light for the whole Control Center, while anything on it
              // is still unread.
              return Skeleton(
                active:
                    !scoreRead ||
                    !_baseDataRead ||
                    !_menuRead ||
                    _winStreak == null,
                child: Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        20,
                        _top,
                        20,
                        _bottomGap,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FutureBuilder<bool>(
                            future: _pendingYesterdayValidationFuture,
                            builder: (context, pendingSnapshot) {
                              return FirstRunBeacon(
                                step: FirstRunStep.dashboard,
                                radius: share.band == null ? 28 : 24,
                                child: _DashboardMainCard(
                                  band: share.band,
                                  wakeScore: scoreRead
                                      ? data?.productivityScore ?? 0
                                      : null,
                                  tasksCount: _baseDataRead
                                      ? pendingTasks
                                      : null,
                                  habitsCount: _baseDataRead || data != null
                                      ? habitsCount
                                      : null,
                                  eventsCount: _baseDataRead
                                      ? eventsToday
                                      : null,
                                  hasPendingYesterdayHabits:
                                      pendingSnapshot.data ?? false,
                                  onOpenDashboard: () async {
                                    await context.push('/dashboard');
                                    if (!mounted) return;
                                    // User may have validated yesterday's habits or
                                    // updated stats while on /dashboard. Recompute
                                    // both the snapshot and the yesterday-pending
                                    // flag so the home card reflects the new state.
                                    setState(() {
                                      _snapshotFuture = _insightsRepository
                                          .getDashboardSnapshot();
                                      _pendingYesterdayValidationFuture =
                                          _hasPendingYesterdayHabits();
                                    });
                                  },
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: _gap),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, box) {
                                // Until the configuration is read, the menu
                                // names no app and no prompt to enable one: both
                                // would be a claim about a choice we have not
                                // read yet. Bones stand where the apps go during
                                // the read; a menu still unresolved after it
                                // shows nothing.
                                final tile = _tileHeight(
                                  region: box.maxHeight,
                                  cap: share.tile,
                                  pairRows: pairRows,
                                  bandRows: bandRows,
                                  showBlackout: showBlackout,
                                );
                                final Widget apps;
                                if (!_menuRead) {
                                  apps = _AppsGridBone(tileHeight: tile);
                                } else if (!_menu.isResolved) {
                                  apps = const SizedBox.shrink();
                                } else if (visibleCards.isEmpty) {
                                  apps = _AddMiniAppRow(
                                    onTap: _openSecondaryMenu,
                                  );
                                } else {
                                  apps = _PrimaryAppsGrid(
                                    cards: visibleCards,
                                    tileHeight: tile,
                                  );
                                }
                                final error = snapshot.hasError
                                    ? GestureDetector(
                                        onTap: _reloadSnapshot,
                                        child: GlassCard(
                                          padding: const EdgeInsets.all(12),
                                          borderRadius: 12,
                                          border: Border.all(
                                            color: AppColors.primaryOrange
                                                .withValues(alpha: 0.28),
                                            width: 0.6,
                                          ),
                                          child: Text(
                                            '${language.t('home_dashboard_load_failed')}. ${language.t('home_dashboard_retry_hint')}',
                                            style: AppTypography.caption1
                                                .copyWith(
                                                  fontSize: 11,
                                                  color:
                                                      AppColors.secondaryLabel,
                                                ),
                                          ),
                                        ),
                                      )
                                    : null;
                                final appsHeight = rows == 0
                                    ? 0.0
                                    : pairRows * tile +
                                          bandRows * _minTileHeight +
                                          (rows - 1) * _gap;
                                final rest = box.maxHeight - appsHeight - _gap;
                                // Very large text: a whole card below the fold
                                // rather than a squeezed one.
                                if (showBlackout && rest < _blackoutMin) {
                                  return SingleChildScrollView(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        apps,
                                        if (error != null) ...[
                                          const SizedBox(height: _gap),
                                          error,
                                        ],
                                        const SizedBox(height: _gap),
                                        SizedBox(
                                          height: _blackoutCompact,
                                          child: blackout,
                                        ),
                                      ],
                                    ),
                                  );
                                }
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    apps,
                                    if (error != null) ...[
                                      const SizedBox(height: _gap),
                                      error,
                                    ],
                                    if (showBlackout) ...[
                                      const SizedBox(height: _gap),
                                      Expanded(child: blackout),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  18,
                                  20,
                                  14,
                                ),
                                child: _TopShortcutsBar(
                                  winStreak: _winStreak,
                                  onOpenMenu: _openSecondaryMenu,
                                  onOpenRank: () => context.push('/upgrade'),
                                  onOpenNotes: () => context.push('/notes'),
                                  onOpenStreak: () =>
                                      context.push('/win-streak'),
                                ),
                              ),
                              const OfflineBanner(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TopShortcutsBar extends StatelessWidget {
  /// Null until read.
  final int? winStreak;
  final VoidCallback onOpenMenu;
  final VoidCallback onOpenRank;
  final VoidCallback onOpenNotes;
  final VoidCallback onOpenStreak;

  const _TopShortcutsBar({
    required this.winStreak,
    required this.onOpenMenu,
    required this.onOpenRank,
    required this.onOpenNotes,
    required this.onOpenStreak,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // The only first-run step with no card of its own: picking an app
        // happens through this menu, so the profile circle is its target.
        // Radius 22 on a 44pt circle makes the halo land as a ring, not a box.
        FirstRunBeacon(
          step: FirstRunStep.addApp,
          radius: 22,
          child: InteractiveLift(
            onTap: onOpenMenu,
            borderRadius: 24,
            glowColor: AppColors.edgeGlowSoft,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.backgroundLight.withValues(alpha: 0.30),
                    AppColors.surface.withValues(alpha: 0.20),
                  ],
                ),
                border: Border.all(
                  color: AppColors.glassBorder.withValues(alpha: 0.22),
                  width: 0.5,
                ),
              ),
              child: Icon(
                CupertinoIcons.person_fill,
                color: AppColors.secondaryLabel,
                size: 18,
              ),
            ),
          ),
        ),
        const SizedBox(width: 9),
        Flexible(
          // The Control Center is God's home: whoever sees this bar is on it.
          child: ShortcutPill(
            label: context.watch<LanguageProvider>().t('base_home_plan_god'),
            icon: CupertinoIcons.checkmark_seal_fill,
            iconColor: AppColors.success,
            labelColor: AppColors.secondaryLabel,
            labelFontSize: 15,
            labelFontWeight: FontWeight.w700,
            iconSize: 15,
            onTap: onOpenRank,
          ),
        ),
        const SizedBox(width: 7),
        _ShortcutCircle(
          icon: CupertinoIcons.doc_text_fill,
          iconColor: AppColors.secondaryLabel,
          onTap: onOpenNotes,
        ),
        const SizedBox(width: 7),
        StreakPill(streak: winStreak, onTap: onOpenStreak),
      ],
    );
  }
}

class _ShortcutCircle extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final VoidCallback onTap;

  const _ShortcutCircle({
    required this.icon,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InteractiveLift(
      onTap: onTap,
      borderRadius: 16,
      glowColor: AppColors.edgeGlowSoft.withValues(alpha: 0.62),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.backgroundLight.withValues(alpha: 0.30),
              AppColors.surface.withValues(alpha: 0.20),
            ],
          ),
          border: Border.all(
            color: AppColors.glassBorder.withValues(alpha: 0.22),
            width: 0.5,
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: 1,
              left: 7,
              right: 7,
              child: Container(
                height: 1,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(100),
                  color: AppColors.glassHighlight.withValues(alpha: 0.24),
                ),
              ),
            ),
            Center(child: Icon(icon, color: iconColor, size: 19)),
          ],
        ),
      ),
    );
  }
}

class _DashboardMainCard extends StatelessWidget {
  /// Each figure is null until read, and drawn as a bone until then.
  final int? wakeScore;
  final int? tasksCount;
  final int? habitsCount;
  final int? eventsCount;
  final bool hasPendingYesterdayHabits;
  final VoidCallback onOpenDashboard;

  /// When the full card does not fit the screen, the height it is given: one
  /// band, the title and the figures on one line each beside the ring, all of
  /// them larger as the band is taller (L40, L44). Null: the full card.
  final double? band;

  const _DashboardMainCard({
    required this.band,
    required this.wakeScore,
    required this.tasksCount,
    required this.habitsCount,
    required this.eventsCount,
    required this.hasPendingYesterdayHabits,
    required this.onOpenDashboard,
  });

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final figures = [
      (tasksCount, language.t('l16_tasks')),
      (habitsCount, language.t('paywall_god_inc_habits')),
      (eventsCount, language.t('events')),
    ];
    // Its line is kept when hidden, so the card does not grow when the check
    // answers.
    final yesterday = Visibility(
      visible: hasPendingYesterdayHabits,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Text(
        language.t('l16_habits_yesterday_not_validated'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.caption1.copyWith(
          fontSize: 11,
          color: AppColors.primaryOrange,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final bandHeight = band;
    if (bandHeight != null) {
      // The title keeps one size whatever the phone; the ring follows the
      // band's height, and from 120 points the figures stand in columns, each
      // number over its label, so the height is filled by what the card says
      // rather than by larger type.
      final ring = (bandHeight - 40).clamp(62.0, 100.0);
      final columns = bandHeight >= 120;
      return InteractiveLift(
        onTap: onOpenDashboard,
        borderRadius: 26,
        hoverScale: 1.018,
        pressedScale: 1.028,
        glowColor: AppColors.edgeGlow,
        child: GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          borderRadius: 24,
          level: GlassCardLevel.standard,
          showEdgeGlow: false,
          gradientColors: [
            AppColors.cardBackgroundStrong.withValues(alpha: 0.72),
            AppColors.cardBase.withValues(alpha: 0.68),
          ],
          border: Border.all(
            color: AppColors.border.withValues(alpha: 0.32),
            width: 0.4,
          ),
          // At least the band's height, the content centred in it; taller only
          // if very large text needs it, and the apps below make room.
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: bandHeight - 24),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        language.t('paywall_god_inc_dashboard'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.largeTitle.copyWith(
                          fontSize: 22,
                          height: 1.0,
                          fontWeight: FontWeight.w800,
                          color: AppColors.label,
                        ),
                      ),
                      SizedBox(height: columns ? 14 : 8),
                      _DashboardFigures(
                        figures: figures,
                        inline: !columns,
                        columns: columns,
                      ),
                      // The ring sets the card's height, so the warning can
                      // come and go without the card moving: the text stays
                      // centred beside it.
                      if (hasPendingYesterdayHabits) ...[
                        const SizedBox(height: 6),
                        yesterday,
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _ScoreRing(wakeScore: wakeScore, size: ring),
              ],
            ),
          ),
        ),
      );
    }
    return InteractiveLift(
      onTap: onOpenDashboard,
      borderRadius: 30,
      hoverScale: 1.018,
      pressedScale: 1.028,
      glowColor: AppColors.edgeGlow,
      child: GlassCard(
        // 16 in, as the cards under it (L42).
        padding: const EdgeInsets.fromLTRB(16, 22, 20, 18),
        borderRadius: 28,
        level: GlassCardLevel.standard,
        showEdgeGlow: false,
        gradientColors: [
          AppColors.cardBackgroundStrong.withValues(alpha: 0.72),
          AppColors.cardBase.withValues(alpha: 0.68),
        ],
        border: Border.all(
          color: AppColors.border.withValues(alpha: 0.32),
          width: 0.4,
        ),
        // The title takes the card's width and the figures stack beside the
        // score ring: side by side next to it, both were cut short on every
        // phone ("Tableau de ...", "Habitu...").
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              language.t('paywall_god_inc_dashboard'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.largeTitle.copyWith(
                fontSize: 30,
                height: 0.95,
                fontWeight: FontWeight.w800,
                color: AppColors.label,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DashboardFigures(figures: figures),
                      const SizedBox(height: 8),
                      yesterday,
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _ScoreRing(wakeScore: wakeScore),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The wake score in its double ring; a bone until read.
class _ScoreRing extends StatelessWidget {
  final int? wakeScore;

  /// The outer ring's diameter; the inner ring and the figure follow it.
  final double size;

  const _ScoreRing({required this.wakeScore, this.size = 104});

  @override
  Widget build(BuildContext context) {
    final scale = size / 104;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.label.withValues(alpha: 0.16),
          width: 1.0,
        ),
      ),
      child: Center(
        child: Container(
          width: 92 * scale,
          height: 92 * scale,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.label.withValues(alpha: 0.07),
              width: 0.8,
            ),
          ),
          child: Center(
            child: BoneSwap(
              pending: wakeScore == null,
              bone: Bone.circle(size: 56 * scale),
              child: Text(
                '${wakeScore ?? ''}',
                style: AppTypography.timer.copyWith(
                  fontSize: 60 * scale,
                  height: 0.95,
                  color: AppColors.label,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The card's figures, one per line: each number set to the right of a
/// column as wide as the widest of them, then its label. A single digit lines
/// up with the title, and the labels line up with each other.
class _DashboardFigures extends StatelessWidget {
  /// Each value is null until read: a bone.
  final List<(int?, String)> figures;

  /// On one line, for the band. Shrinks rather than cuts a label.
  final bool inline;

  /// Side by side, each number over its label, for a band of some height.
  /// Shrinks rather than cuts a label.
  final bool columns;

  const _DashboardFigures({
    required this.figures,
    this.inline = false,
    this.columns = false,
  });

  @override
  Widget build(BuildContext context) {
    final valueStyle = AppTypography.mono.copyWith(
      fontSize: 24,
      height: 0.95,
      color: AppColors.label,
      fontWeight: FontWeight.w800,
    );
    final labelStyle = AppTypography.caption1.copyWith(
      fontSize: 12,
      letterSpacing: 0.7,
      color: AppColors.secondaryLabel,
      fontWeight: FontWeight.w700,
    );
    // A bone is one digit wide, the usual figure: the labels stay put when
    // it loads.
    final digit = TextPainter(
      text: TextSpan(
        text: '0',
        style: DefaultTextStyle.of(context).style.merge(valueStyle),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final digitWidth = digit.width;
    digit.dispose();
    if (columns) {
      final value = valueStyle.copyWith(fontSize: 22);
      final label = labelStyle.copyWith(letterSpacing: 0);
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, (number, name)) in figures.indexed) ...[
              if (index > 0) const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  BoneSwap(
                    pending: number == null,
                    alignment: AlignmentDirectional.centerStart,
                    bone: Bone.text(value, width: digitWidth),
                    child: Text('${number ?? ''}', maxLines: 1, style: value),
                  ),
                  const SizedBox(height: 4),
                  Text(name, maxLines: 1, style: label),
                ],
              ),
            ],
          ],
        ),
      );
    }
    if (inline) {
      final smallValue = valueStyle.copyWith(fontSize: 16);
      final smallLabel = labelStyle.copyWith(fontSize: 11, letterSpacing: 0);
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, (value, label)) in figures.indexed) ...[
              if (index > 0) const SizedBox(width: 12),
              BoneSwap(
                pending: value == null,
                alignment: AlignmentDirectional.centerEnd,
                bone: Bone.text(smallValue, width: digitWidth * 0.75),
                child: Text('${value ?? ''}', maxLines: 1, style: smallValue),
              ),
              const SizedBox(width: 5),
              Text(label, maxLines: 1, style: smallLabel),
            ],
          ],
        ),
      );
    }
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final (index, (value, label)) in figures.indexed)
          TableRow(
            children: [
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
                child: BoneSwap(
                  pending: value == null,
                  alignment: AlignmentDirectional.centerEnd,
                  bone: Bone.text(valueStyle, width: digitWidth),
                  child: Text('${value ?? ''}', maxLines: 1, style: valueStyle),
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 10,
                  top: index == 0 ? 0 : 8,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _PrimaryAppCardData {
  final String moduleId;
  final String title;
  final IconData icon;
  final bool active;
  final bool isPlaceholder;
  final int? badgeValue;
  final VoidCallback onTap;
  final VoidCallback? onQuickAdd;

  const _PrimaryAppCardData({
    required this.moduleId,
    required this.title,
    required this.icon,
    required this.active,
    required this.onTap,
    this.isPlaceholder = false,
    this.badgeValue,
    this.onQuickAdd,
  });
}

/// The apps grid before the menu configuration is read: the four squares
/// most menus have, in the cards' own glass, with the icon and the name as
/// bones. It says that apps go here, not which ones.
class _AppsGridBone extends StatelessWidget {
  const _AppsGridBone({required this.tileHeight});

  /// The rows' height, as the apps will have it.
  final double tileHeight;

  static const _nameWidths = [0.5, 0.62, 0.7, 0.58];

  @override
  Widget build(BuildContext context) {
    Widget card(double nameWidth) => SizedBox(
      height: tileHeight,
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
        borderRadius: 24,
        level: GlassCardLevel.subtle,
        showEdgeGlow: false,
        gradientColors: [AppColors.cardRaised, AppColors.cardBase],
        border: Border.all(
          color: AppColors.border.withValues(alpha: 0.28),
          width: 0.4,
        ),
        child: SizedBox.expand(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Bone(width: 54, height: 54, radius: 18),
              const Spacer(),
              FractionallySizedBox(
                widthFactor: nameWidth,
                child: Bone.text(AppTypography.mono.copyWith(fontSize: 18)),
              ),
            ],
          ),
        ),
      ),
    );
    Widget row(int first) => Row(
      children: [
        Expanded(child: card(_nameWidths[first])),
        const SizedBox(width: 14),
        Expanded(child: card(_nameWidths[first + 1])),
      ],
    );
    return Column(children: [row(0), const SizedBox(height: 14), row(2)]);
  }
}

/// An empty centre says where its apps come from: a row made like the app
/// cards, which opens the menu where they are switched on (L42). It used to be
/// a line of small grey text with nothing to touch.
class _AddMiniAppRow extends StatelessWidget {
  final VoidCallback onTap;

  const _AddMiniAppRow({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isFr = context
        .watch<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    return Semantics(
      button: true,
      child: InteractiveLift(
        onTap: onTap,
        borderRadius: 24,
        hoverScale: 1.012,
        pressedScale: 1.02,
        glowColor: AppColors.edgeGlowSoft,
        child: GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
          borderRadius: 24,
          level: GlassCardLevel.subtle,
          showEdgeGlow: false,
          gradientColors: [AppColors.cardRaised, AppColors.cardBase],
          border: Border.all(
            color: AppColors.border.withValues(alpha: 0.28),
            width: 0.4,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: AppColors.background.withValues(alpha: 0.46),
                  border: Border.all(
                    color: AppColors.label.withValues(alpha: 0.08),
                    width: 0.8,
                  ),
                ),
                child: Icon(
                  CupertinoIcons.plus,
                  size: 20,
                  color: AppColors.label,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isFr ? 'Ajouter une mini-app' : 'Add a mini-app',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.headline.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.label,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isFr ? 'Choisis jusqu\'à 4 apps' : 'Pick up to 4 apps',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(
                        fontSize: 13,
                        color: AppColors.secondaryLabel,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                CupertinoIcons.chevron_right,
                size: 16,
                color: AppColors.tertiaryLabel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrimaryAppsGrid extends StatelessWidget {
  final List<Object> cards;

  /// The height of each row: square, or shorter so the screen holds (see
  /// `_HomeScreenState._tileHeight`).
  final double tileHeight;

  const _PrimaryAppsGrid({required this.cards, required this.tileHeight});

  Widget _cardWidget(Object data, {required bool compact}) {
    if (data is _PrimaryAppCardData) {
      // While the first-run guide is asking for this app, the card itself
      // blinks. The guide points; the user does the tapping.
      return FirstRunBeacon(
        group: _firstRunGroupForModule(data.moduleId),
        child: _PrimaryAppCard(data: data, compact: compact),
      );
    }
    return const SizedBox.shrink();
  }

  /// Which first-run steps this app card can satisfy.
  ///
  /// A card answers for **every** step of its group — the guide walks several
  /// steps inside one app (a goal, then a habit, then the week grid), and the
  /// card must keep blinking through all of them.
  static FirstRunGroup? _firstRunGroupForModule(String moduleId) =>
      switch (moduleId) {
        'Pareto' => FirstRunGroup.todo,
        'Habits' => FirstRunGroup.habits,
        'Calendar' => FirstRunGroup.schedule,
        'ScreenTimeManager' => FirstRunGroup.screenTime,
        _ => null,
      };

  Widget _squareCard(Object data) {
    return SizedBox(
      height: tileHeight,
      child: _cardWidget(data, compact: true),
    );
  }

  /// A card alone on its row: the full width, as a band of the floor's
  /// height, like a single app (L44: at the height of a row it was a slab,
  /// two thirds empty, that took as much room as two apps).
  ///
  /// The width is forced because a centring parent would otherwise shrink the
  /// card to its content and float it in the middle.
  Widget _loneCard(Object data) {
    return SizedBox(
      width: double.infinity,
      height: _HomeScreenState._minTileHeight,
      child: _cardWidget(data, compact: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    // One app alone is a band, not a slab: the height it would have left
    // empty goes to Blackout.
    if (cards.length == 1) return _loneCard(cards.first);

    if (cards.length == 2) {
      return Row(
        children: [
          Expanded(child: _squareCard(cards[0])),
          const SizedBox(width: 14),
          Expanded(child: _squareCard(cards[1])),
        ],
      );
    }

    final rowA = cards.take(2).toList(growable: false);
    final rowB = cards.skip(2).take(2).toList(growable: false);

    Widget buildRow(List<Object> row) {
      if (row.isEmpty) return const SizedBox.shrink();
      if (row.length == 1) return _loneCard(row.first);
      return Row(
        children: [
          Expanded(child: _squareCard(row[0])),
          const SizedBox(width: 14),
          Expanded(child: _squareCard(row[1])),
        ],
      );
    }

    return Column(
      children: [
        buildRow(rowA),
        if (rowA.isNotEmpty && rowB.isNotEmpty) const SizedBox(height: 14),
        buildRow(rowB),
      ],
    );
  }
}

class _PrimaryAppCard extends StatelessWidget {
  final _PrimaryAppCardData data;
  final bool compact;

  const _PrimaryAppCard({required this.data, required this.compact});

  Color _moduleGlow(String moduleId) {
    switch (moduleId) {
      case 'module_todo':
      case 'Pareto':
        return AppColors.chartA.withValues(alpha: 0.22);
      case 'module_habits':
      case 'Habits':
        return AppColors.chartB.withValues(alpha: 0.2);
      case 'module_schedule':
      case 'Calendar':
        return AppColors.chartC.withValues(alpha: 0.2);
      case 'module_screen_time':
      case 'ScreenTimeManager':
        return AppColors.chartD.withValues(alpha: 0.22);
      case 'shortcut_blackout':
        return AppColors.edgeGlowSoft.withValues(alpha: 0.22);
      case 'shortcut_controlled_pause':
        return AppColors.edgeGlowSoft.withValues(alpha: 0.16);
      case 'shortcut_block_now':
        return AppColors.chartD.withValues(alpha: 0.18);
      case 'shortcut_add_rule':
        return AppColors.chartC.withValues(alpha: 0.16);
      case 'shortcut_stats':
        return AppColors.warning.withValues(alpha: 0.14);
      case 'rank':
        return AppColors.warning.withValues(alpha: 0.18);
      case 'leaderboard':
        return AppColors.chartC.withValues(alpha: 0.18);
      case 'family_time':
        return AppColors.chartB.withValues(alpha: 0.18);
      case 'block_apps':
        return AppColors.chartD.withValues(alpha: 0.18);
      case 'streak':
        return AppColors.warning.withValues(alpha: 0.18);
      case 'notes':
        return AppColors.accent.withValues(alpha: 0.18);
      default:
        return AppColors.edgeGlowSoft;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFr = context
        .watch<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    final glowColor = _moduleGlow(data.moduleId);
    if (data.isPlaceholder) {
      final placeholder = GlassCard(
        padding: EdgeInsets.fromLTRB(
          16,
          compact ? 8 : 10,
          10,
          compact ? 8 : 10,
        ),
        borderRadius: 24,
        level: GlassCardLevel.subtle,
        showEdgeGlow: false,
        glowColor: glowColor,
        gradientColors: [AppColors.cardBackgroundStrong, AppColors.cardBase],
        border: Border.all(
          color: AppColors.border.withValues(alpha: 0.32),
          width: 0.4,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: AppColors.white.withValues(alpha: 0.05),
                  border: Border.all(
                    color: AppColors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Icon(
                  CupertinoIcons.plus,
                  color: AppColors.secondaryLabel.withValues(alpha: 0.8),
                  size: 22,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isFr ? 'Ajouter' : 'Add',
                style: AppTypography.footnote.copyWith(
                  color: AppColors.tertiaryLabel.withValues(alpha: 0.75),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );

      return InteractiveLift(
        onTap: data.onTap,
        borderRadius: 24,
        hoverScale: 1.017,
        pressedScale: 1.028,
        glowColor: glowColor,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: glowColor.withValues(alpha: 0.16),
                        blurRadius: 18,
                        spreadRadius: -12,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            placeholder,
          ],
        ),
      );
    }

    final base = GlassCard(
      // The name starts 16 in, as the text of the other cards does (L42).
      padding: EdgeInsets.fromLTRB(
        16,
        compact ? 10 : 12,
        10,
        compact ? 10 : 12,
      ),
      borderRadius: 24,
      level: data.active ? GlassCardLevel.elevated : GlassCardLevel.subtle,
      showEdgeGlow: false,
      glowColor: glowColor,
      gradientColors: [AppColors.cardRaised, AppColors.cardBase],
      border: Border.all(
        color: (data.active ? AppColors.borderStrong : AppColors.border)
            .withValues(alpha: 0.28),
        width: 0.4,
      ),
      child: SizedBox.expand(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: compact ? 54 : 62,
                  height: compact ? 54 : 62,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: AppColors.background.withValues(alpha: 0.46),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.black.withValues(alpha: 0.16),
                        blurRadius: 14,
                        offset: const Offset(0, 8),
                        spreadRadius: -12,
                      ),
                    ],
                    border: Border.all(
                      color: AppColors.white.withValues(alpha: 0.04),
                      width: 0.8,
                    ),
                  ),
                  child: Icon(
                    data.icon,
                    color: AppColors.accentSecondary,
                    size: 30,
                  ),
                ),
                const Spacer(),
                if (data.onQuickAdd != null)
                  GestureDetector(
                    onTap: data.active ? data.onQuickAdd : null,
                    child: Opacity(
                      opacity: data.active ? 1 : 0.35,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: AppColors.background.withValues(alpha: 0.38),
                          border: Border.all(
                            color: AppColors.glassBorder.withValues(
                              alpha: 0.28,
                            ),
                            width: 0.4,
                          ),
                        ),
                        child: Icon(
                          CupertinoIcons.add,
                          size: 17,
                          color: AppColors.secondaryLabel,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const Spacer(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  // On the narrowest tiles a long name ("Temps d'écran" on an
                  // SE) shrinks a little rather than losing its end, and keeps
                  // 16 pt from the right edge as from the left.
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        data.title,
                        maxLines: 1,
                        style: AppTypography.mono.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: data.active
                              ? AppColors.label
                              : AppColors.tertiaryLabel,
                        ),
                      ),
                    ),
                  ),
                ),
                if (data.badgeValue != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: AppColors.accentSecondary.withValues(alpha: 0.12),
                      border: Border.all(
                        color: AppColors.accentSecondary.withValues(
                          alpha: 0.35,
                        ),
                        width: 0.5,
                      ),
                    ),
                    child: Text(
                      '${data.badgeValue}',
                      style: AppTypography.mono.copyWith(
                        fontSize: 10,
                        color: AppColors.accentSecondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    if (!data.active) {
      return GestureDetector(
        onTap: () {},
        child: Opacity(opacity: 0.58, child: base),
      );
    }

    return GestureDetector(onTap: data.onTap, child: base);
  }
}
