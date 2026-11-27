import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../components/components.dart';
import '../../components/skeleton.dart';
import '../../core/services/offline_cache.dart';
import '../../core/models/habit_models.dart';
import '../../core/models/task_models.dart';
import '../../core/providers/habit_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/task_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/repositories/habit_repository.dart';
import '../../core/repositories/insights_repository.dart';
import '../../core/repositories/task_repository.dart';
import '../../core/services/performance_score_service.dart';
import '../../core/services/stats_engine.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../tasks/task_importance_theme.dart';
import '../../components/ambient_backdrop.dart';
import '../../components/glass_card.dart';
import '../../components/liquid_button.dart';

/// What the Control Center reads for the day. A null [wakeScore] could not be
/// computed; the last one known stays on screen.
typedef DashboardReads = ({
  int? wakeScore,
  List<ParetoTask> tasks,
  List<CalendarEvent> events,
  List<Habit> habits,
  List<HabitCompletion> yesterdayCompletions,
});

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.read});

  /// Reads the day's tasks, events and habits at `now`. The repositories
  /// unless a test says otherwise.
  final Future<DashboardReads> Function(DateTime now)? read;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _PressScale({required this.child, this.onTap});

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 1.01 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onTap,
          child: widget.child,
        ),
      ),
    );
  }
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TaskRepository _taskRepository = TaskRepository();
  final HabitRepository _habitRepository = HabitRepository();
  final InsightsRepository _insightsRepository = InsightsRepository();
  final StatsEngine _statsEngine = StatsEngine.instance;
  HabitProvider? _habitProvider;
  TaskProvider? _taskProvider;
  Timer? _refreshDebounce;

  /// Whether the first read is done. Until then the page is its skeleton; a
  /// later read keeps the last content on screen.
  bool _hasLoaded = false;
  String? _error;
  int _wakeScore = 0;

  List<ParetoTask> _topTasks = const [];
  List<CalendarEvent> _todayEvents = const [];
  List<Habit> _todayHabits = const [];
  List<Habit> _yesterdayHabits = const [];
  final Map<String, bool> _yesterdayStates = {};
  final Set<String> _todayHabitMarks = <String>{};

  bool _isConfirmingYesterday = false;

  /// Yesterday's completions have come from the server. Until then the list is
  /// this device's copy, which may miss a habit done elsewhere: confirming it
  /// could write "not done" over "done", so the button waits.
  bool _yesterdayRead = false;

  String _t(String key) => context.read<LanguageProvider>().t(key);

  @override
  void initState() {
    super.initState();
    // What the device holds is on screen from the first frame (L39); the read
    // below only brings it up to date.
    final held = _readDeviceCopy(DateTime.now());
    if (held != null) {
      _apply(
        held,
        DateTime.now(),
        OfflineCache.peekRawList(
              _todayMarksStorageKey(_dateOnly(DateTime.now())),
            ) ??
            const [],
      );
    }
    _load();
  }

  static const String _wakeScoreKey = 'dashboard_wake_score_v1';

  /// The page as the device holds it, or null when it is missing any part.
  DashboardReads? _readDeviceCopy(DateTime now) {
    final yesterday = _dateOnly(now).subtract(const Duration(days: 1));
    final tasks = _taskRepository.peekTasks();
    final events = _taskRepository.peekEvents();
    final habits = _habitRepository.peekHabits();
    final yesterdayCompletions = _habitRepository.peekCompletionsForDate(
      yesterday,
    );
    if (tasks == null ||
        events == null ||
        habits == null ||
        yesterdayCompletions == null) {
      return null;
    }
    return (
      wakeScore: (OfflineCache.peekMap(_wakeScoreKey)?['score'] as num?)
          ?.toInt(),
      tasks: tasks,
      events: events,
      habits: habits,
      yesterdayCompletions: yesterdayCompletions,
    );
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

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    _habitProvider?.removeListener(_handleSourceDataChanged);
    _taskProvider?.removeListener(_handleSourceDataChanged);
    super.dispose();
  }

  void _handleSourceDataChanged() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      unawaited(_load());
    });
  }

  DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  int _habitWeekday(DateTime value) =>
      value.weekday == DateTime.sunday ? 7 : value.weekday;

  String _dateKey(DateTime value) => DateFormat('yyyy-MM-dd').format(value);

  String _todayMarksStorageKey(DateTime today) =>
      'dashboard_today_habit_marks_${_dateKey(today)}';

  bool _isScheduled(Habit habit, DateTime day) {
    if (habit.isDaily) return true;
    final specificDays = habit.specificDays;
    if (specificDays == null || specificDays.isEmpty) return true;
    return specificDays.contains(_habitWeekday(day));
  }

  int _importanceWeight(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'crucial':
      case 'critical':
        return 4;
      case 'essential':
      case 'high':
        return 3;
      case 'average':
      case 'medium':
        return 2;
      case 'low':
        return 1;
      default:
        return 0;
    }
  }

  int _timeWeight(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'less_than_30min':
      case '15m':
      case '30m':
        return 6;
      case '1_hour':
      case '1h':
        return 5;
      case '2_hours':
      case '2h':
        return 4;
      case 'half_day':
        return 3;
      case '1_day':
        return 2;
      case 'several_days':
      case '4h+':
        return 1;
      default:
        return 0;
    }
  }

  int _taskScore(ParetoTask task) =>
      (_importanceWeight(task.importanceLevel) * 10) +
      _timeWeight(task.timeDuration);

  String _importanceLabel(String? raw) {
    return TaskImportanceTheme.dashboardLabel(
      raw,
      isFr: context.read<LanguageProvider>().languageCode == 'fr',
    );
  }

  Color _importanceColor(String? raw) {
    return TaskImportanceTheme.badge(raw).text;
  }

  String _durationLabel(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'less_than_30min':
      case '15m':
      case '30m':
        return _t('dashboard_duration_30m');
      case '1_hour':
      case '1h':
        return _t('dashboard_duration_1h');
      case '2_hours':
      case '2h':
        return _t('dashboard_duration_2h');
      case 'half_day':
        return _t('dashboard_duration_half_day');
      case '1_day':
        return _t('dashboard_duration_1_day');
      case 'several_days':
      case '4h+':
        return _t('dashboard_duration_several_days');
      default:
        return _t('dashboard_duration_1h');
    }
  }

  DateTime? _parseEventDate(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return _dateOnly(parsed);

    final parts = raw.split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;
    return DateTime(year, month, day);
  }

  int _eventTimeSortKey(String? raw) {
    if (raw == null || raw.isEmpty) return 24 * 60;
    final parts = raw.split(':');
    if (parts.length < 2) return 24 * 60;
    final hour = int.tryParse(parts[0]) ?? 24;
    final minute = int.tryParse(parts[1]) ?? 0;
    return hour * 60 + minute;
  }

  String _eventTimeLabel(String? raw) {
    if (raw == null || raw.isEmpty) return '--:--';
    final parts = raw.split(':');
    if (parts.length < 2) return raw;
    final hour = (int.tryParse(parts[0]) ?? 0).toString().padLeft(2, '0');
    final minute = (int.tryParse(parts[1]) ?? 0).toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Future<void> _persistTodayMarks(DateTime today) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _todayMarksStorageKey(today),
      _todayHabitMarks.toList(),
    );
  }

  Future<void> _toggleTodayHabitMark(String habitId) async {
    final today = _dateOnly(DateTime.now());
    setState(() {
      if (_todayHabitMarks.contains(habitId)) {
        _todayHabitMarks.remove(habitId);
      } else {
        _todayHabitMarks.add(habitId);
      }
    });
    await _persistTodayMarks(today);
  }

  Future<DashboardReads> _readRepositories(DateTime now) async {
    final owner = OfflineCache.owner;
    final yesterday = _dateOnly(now).subtract(const Duration(days: 1));

    int? wakeScore;
    try {
      final statsSnapshot = await _statsEngine.buildSnapshot(now: now);
      final dashboardSnapshot = await _insightsRepository
          .getDashboardSnapshot();
      final bundle = PerformanceScoreService.build(
        dashboard: dashboardSnapshot,
        daily: statsSnapshot.daily,
        weekly: statsSnapshot.weekly,
        lifetime: statsSnapshot.lifetime,
      );
      wakeScore = bundle.wake.score;
      await OfflineCache.writeMap(_wakeScoreKey, {
        'score': wakeScore,
      }, owner: owner);
    } catch (_) {}

    final results = await Future.wait([
      _taskRepository.getTasks(includeCompleted: true),
      _taskRepository.getAllEvents(),
      _habitRepository.getHabits(),
      _habitRepository.getCompletionsForDate(yesterday),
    ]);

    return (
      wakeScore: wakeScore,
      tasks: results[0] as List<ParetoTask>,
      events: results[1] as List<CalendarEvent>,
      habits: results[2] as List<Habit>,
      yesterdayCompletions: results[3] as List<HabitCompletion>,
    );
  }

  Future<void> _load() async {
    try {
      final now = DateTime.now();
      final reads = await (widget.read ?? _readRepositories)(now);
      _yesterdayRead = true;
      final prefs = await SharedPreferences.getInstance();
      final stored =
          prefs.getStringList(_todayMarksStorageKey(_dateOnly(now))) ?? [];
      if (!mounted) return;
      setState(() => _apply(reads, now, stored));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _hasLoaded = true;
      });
    }
  }

  /// Puts [reads] on the page. [storedMarks] are the habits ticked here today.
  void _apply(DashboardReads reads, DateTime now, List<String> storedMarks) {
    final today = _dateOnly(now);
    final yesterday = today.subtract(const Duration(days: 1));
    final allTasks = reads.tasks;
    final allEvents = reads.events;
    final allHabits = reads.habits;
    final yesterdayCompletions = reads.yesterdayCompletions;

    final openTasks = allTasks.where((t) => !t.completed).toList()
      ..sort((a, b) => _taskScore(b).compareTo(_taskScore(a)));

    final todayEvents =
        allEvents.where((event) {
          final eventDay = _parseEventDate(event.eventDate);
          if (eventDay == null) return false;
          return eventDay == today;
        }).toList()..sort((a, b) {
          final byTime = _eventTimeSortKey(
            a.eventTime,
          ).compareTo(_eventTimeSortKey(b.eventTime));
          if (byTime != 0) return byTime;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });

    final yesterdayCompletionMap = {
      for (final item in yesterdayCompletions) item.habitId: item,
    };

    final todayHabits = allHabits.where((habit) {
      final created = _dateOnly(habit.createdAt);
      if (created.isAfter(today)) return false;
      return _isScheduled(habit, today);
    }).toList();

    final unresolvedYesterday = allHabits.where((habit) {
      final created = _dateOnly(habit.createdAt);
      if (created.isAfter(yesterday)) return false;
      if (!_isScheduled(habit, yesterday)) return false;
      return yesterdayCompletionMap[habit.id] == null;
    }).toList();

    final restoredMarks = storedMarks.toSet()
      ..retainWhere((id) => todayHabits.any((habit) => habit.id == id));

    _topTasks = openTasks.take(3).toList();
    _todayEvents = todayEvents;
    _todayHabits = todayHabits;
    _yesterdayHabits = unresolvedYesterday;
    // A habit the user has already ticked keeps its tick through a refresh.
    final ticked = Map<String, bool>.of(_yesterdayStates);
    _yesterdayStates
      ..clear()
      ..addEntries(
        unresolvedYesterday.map(
          (habit) => MapEntry(habit.id, ticked[habit.id] ?? false),
        ),
      );
    _todayHabitMarks
      ..clear()
      ..addAll(restoredMarks);
    _wakeScore = reads.wakeScore ?? _wakeScore;
    _error = null;
    _hasLoaded = true;
  }

  Future<void> _confirmYesterday() async {
    if (_isConfirmingYesterday || !_yesterdayRead || _yesterdayHabits.isEmpty) {
      return;
    }
    final provider = context.read<HabitProvider>();
    final yesterday = _dateOnly(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    setState(() => _isConfirmingYesterday = true);

    try {
      for (final habit in _yesterdayHabits) {
        await provider.setHabitCompletionForDate(
          habitId: habit.id,
          date: yesterday,
          completed: _yesterdayStates[habit.id] ?? false,
          state: 'validated',
        );
      }
      await _load();
    } finally {
      if (mounted) {
        setState(() => _isConfirmingYesterday = false);
      }
    }
  }

  Future<void> _completeTask(ParetoTask task) async {
    await context.read<TaskProvider>().completeTask(task.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    context.watch<LanguageProvider>().languageCode;
    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: AmbientBackdrop(
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.92, -0.96),
                      radius: 0.44,
                      colors: [
                        const Color(0xFF5078FF).withValues(alpha: 0.12),
                        CupertinoColors.transparent,
                      ],
                      stops: const [0, 1],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                    child: _buildScrollableContent(),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                          child: _topBar(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return Row(
      children: [
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          minimumSize: const Size(44, 44),
          onPressed: () => context.go('/home'),
          child: Row(
            children: [
              Icon(
                CupertinoIcons.arrow_left,
                size: 21,
                color: AppColors.secondaryLabel,
              ),
              const SizedBox(width: 6),
              Text(
                _t('home'),
                style: AppTypography.subhead.copyWith(
                  fontSize: 14,
                  color: AppColors.secondaryLabel.withValues(alpha: 0.72),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          onPressed: _load,
          child: Icon(
            CupertinoIcons.refresh,
            size: 18,
            color: AppColors.tertiaryLabel,
          ),
        ),
      ],
    );
  }

  Widget _titleText() {
    return Text(
      _t('dashboard_control_center'),
      style: AppTypography.largeTitle.copyWith(
        fontSize: 42,
        height: 0.95,
        letterSpacing: -1.4,
        color: AppColors.label,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  /// The page under the top bar: its skeleton until the first read is done,
  /// then the day's cards. The skeleton is the usual day: three priorities,
  /// a few habits and a couple of events, with bones where their text goes.
  Widget _buildScrollableContent() {
    return SkeletonSwap(
      loading: !_hasLoaded,
      skeleton: (_) => _page(
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _prioritiesCard(showHeader: false, tasks: const [null, null, null]),
          const SizedBox(height: 18),
          _todayHabitsCard(habits: const [null, null, null]),
          const SizedBox(height: 18),
          _todayScheduleCard(events: const [null, null]),
        ],
      ),
      child: (_) => _page(children: _dayCards()),
    );
  }

  Widget _page({required List<Widget> children, ScrollPhysics? physics}) {
    return ListView(
      physics: physics,
      padding: const EdgeInsets.fromLTRB(0, 88, 0, 120),
      children: [_titleText(), const SizedBox(height: 28), ...children],
    );
  }

  List<Widget> _dayCards() {
    if (_error != null &&
        _topTasks.isEmpty &&
        _todayHabits.isEmpty &&
        _todayEvents.isEmpty &&
        _yesterdayHabits.isEmpty) {
      return [
        Center(
          child: _PressScale(
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: _panelDecoration(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _t('dashboard_unavailable'),
                    style: AppTypography.headline.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.label,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: AppTypography.caption1.copyWith(
                      fontSize: 11,
                      color: AppColors.tertiaryLabel,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LiquidButton(
                    label: _t('retry'),
                    onPressed: _load,
                    fullWidth: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    final needsYesterdayValidation = _yesterdayHabits.isNotEmpty;
    return [
      if (needsYesterdayValidation) ...[
        _wakeScoreCard(),
        const SizedBox(height: 18),
        _yesterdayValidationCard(),
        const SizedBox(height: 18),
      ],
      _prioritiesCard(showHeader: needsYesterdayValidation, tasks: _topTasks),
      const SizedBox(height: 18),
      _todayHabitsCard(habits: _todayHabits),
      const SizedBox(height: 18),
      _todayScheduleCard(events: _todayEvents),
    ];
  }

  Widget _attentionScoreCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            '$_attentionScore',
            style: AppTypography.heroNumber.copyWith(
              fontSize: 64,
              fontWeight: FontWeight.w700,
              color: AppColors.label,
              height: 1.0,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _t('dashboard_wake_score'),
            style: AppTypography.title3.copyWith(
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  int get _attentionScore => _wakeScore;

  Widget _wakeScoreCard() => _attentionScoreCard();

  Widget _yesterdayValidationCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('dashboard_habits_from_yesterday').toUpperCase(),
            style: AppTypography.overline.copyWith(
              fontSize: 15,
              letterSpacing: 1.8,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _t('dashboard_complete_validation_to_continue'),
            style: AppTypography.callout.copyWith(
              fontSize: 14,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 22),
          for (var i = 0; i < _yesterdayHabits.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: GestureDetector(
                onTap: _isConfirmingYesterday
                    ? null
                    : () => setState(() {
                        _yesterdayStates[_yesterdayHabits[i].id] =
                            !(_yesterdayStates[_yesterdayHabits[i].id] ??
                                false);
                      }),
                child: Row(
                  children: [
                    Icon(
                      (_yesterdayStates[_yesterdayHabits[i].id] ?? false)
                          ? CupertinoIcons.check_mark_circled_solid
                          : CupertinoIcons.circle,
                      size: 24,
                      color: (_yesterdayStates[_yesterdayHabits[i].id] ?? false)
                          ? const Color(0xFF3B82F6)
                          : AppColors.tertiaryLabel,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        _yesterdayHabits[i].title,
                        style: AppTypography.headline.copyWith(
                          fontSize: 17,
                          color: AppColors.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (i < _yesterdayHabits.length - 1)
              Container(
                height: 0.5,
                color: AppColors.border.withValues(alpha: 0.22),
              ),
          ],
          const SizedBox(height: 14),
          LiquidButton(
            label: _isConfirmingYesterday
                ? _t('dashboard_confirming')
                : _t('dashboard_confirm'),
            fullWidth: true,
            isLoading: _isConfirmingYesterday,
            icon: CupertinoIcons.check_mark,
            gradient: const [Color(0xFF3C82FF), Color(0xFF3262E3)],
            onPressed: _yesterdayRead ? _confirmYesterday : null,
          ),
        ],
      ),
    );
  }

  /// The day's top tasks; a null task is a row whose text is not read yet.
  Widget _prioritiesCard({
    required bool showHeader,
    required List<ParetoTask?> tasks,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showHeader) ...[
            _sectionHeader(
              title: _t('dashboard_priorities'),
              onViewAll: () => context.push('/tasks'),
            ),
            const SizedBox(height: 16),
          ],
          if (tasks.isEmpty)
            Text(
              _t('dashboard_no_priorities'),
              style: AppTypography.subhead.copyWith(
                fontSize: 14,
                color: AppColors.tertiaryLabel,
              ),
            )
          else
            for (var i = 0; i < tasks.length; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: GestureDetector(
                  onTap: switch (tasks[i]) {
                    final task? => () => _completeTask(task),
                    null => null,
                  },
                  child: _priorityRow(task: tasks[i], rank: i + 1),
                ),
              ),
              if (i < tasks.length - 1)
                Container(
                  height: 0.5,
                  color: AppColors.border.withValues(alpha: 0.22),
                ),
            ],
        ],
      ),
    );
  }

  /// One priority. Its rank is drawn for real; without a [task] its title,
  /// importance and duration are bones, of lengths that vary with the rank.
  Widget _priorityRow({required ParetoTask? task, required int rank}) {
    final titleStyle = AppTypography.title3.copyWith(
      fontSize: 19,
      color: AppColors.label,
      fontWeight: FontWeight.w700,
    );
    final durationStyle = AppTypography.subhead.copyWith(
      fontSize: 14,
      color: AppColors.tertiaryLabel,
      fontWeight: FontWeight.w600,
    );
    final bone = (rank - 1) % 3;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surfaceMuted.withValues(alpha: 0.7),
            border: Border.all(
              color: AppColors.white.withValues(alpha: 0.06),
              width: 0.8,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            '$rank',
            style: AppTypography.mono.copyWith(
              fontSize: 16,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (task == null)
                FractionallySizedBox(
                  widthFactor: const [0.74, 0.52, 0.64][bone],
                  child: Bone.text(titleStyle),
                )
              else
                Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
              const SizedBox(height: 8),
              if (task == null)
                Row(
                  children: [
                    Bone(
                      width: const [86.0, 72.0, 64.0][bone],
                      height: _importanceBadgeHeight(),
                      radius: _badgeRadius,
                    ),
                    const SizedBox(width: 12),
                    Bone.text(
                      durationStyle,
                      width: const [44.0, 30.0, 52.0][bone],
                    ),
                  ],
                )
              else
                _priorityTags(task, durationStyle),
            ],
          ),
        ),
      ],
    );
  }

  static const _badgePadding = EdgeInsets.symmetric(
    horizontal: 10,
    vertical: 4,
  );
  static const _badgeBorderWidth = 0.8;
  static const _badgeRadius = 10.0;

  TextStyle get _badgeLabelStyle => AppTypography.caption1.copyWith(
    fontSize: 11,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.8,
  );

  /// Height of the importance badge: one line of its label, laid out as the
  /// label's [Text] is (same style, same text scale), inside its padding and
  /// border. Its bone takes this height so the card keeps its size on load.
  double _importanceBadgeHeight() {
    final label = TextPainter(
      text: TextSpan(text: ' ', style: _badgeLabelStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final lineHeight = label.height;
    label.dispose();
    return lineHeight + _badgePadding.vertical + 2 * _badgeBorderWidth;
  }

  Widget _priorityTags(ParetoTask task, TextStyle durationStyle) {
    final levelColor = _importanceColor(task.importanceLevel);
    return Row(
      children: [
        Container(
          padding: _badgePadding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_badgeRadius),
            color: levelColor.withValues(alpha: 0.16),
            border: Border.all(
              color: levelColor.withValues(alpha: 0.65),
              width: _badgeBorderWidth,
            ),
          ),
          child: Text(
            _importanceLabel(task.importanceLevel).toUpperCase(),
            style: _badgeLabelStyle.copyWith(color: levelColor),
          ),
        ),
        const SizedBox(width: 12),
        Text(_durationLabel(task.timeDuration), style: durationStyle),
      ],
    );
  }

  /// Today's habits; a null habit is a row whose title is not read yet.
  Widget _todayHabitsCard({required List<Habit?> habits}) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      borderRadius: 24,
      level: GlassCardLevel.standard,
      showEdgeGlow: false,
      border: Border.all(
        color: AppColors.border.withValues(alpha: 0.30),
        width: 0.5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            title: _t('dashboard_habits_for_today'),
            trailingIcon: CupertinoIcons.add,
            onTrailingTap: () => context.push('/habits'),
          ),
          const SizedBox(height: 18),
          if (habits.isEmpty)
            Text(
              _t('dashboard_no_habits_today'),
              style: AppTypography.subhead.copyWith(
                fontSize: 14,
                color: AppColors.tertiaryLabel,
              ),
            )
          else
            for (var i = 0; i < habits.length; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: GestureDetector(
                  onTap: switch (habits[i]) {
                    final habit? => () => _toggleTodayHabitMark(habit.id),
                    null => null,
                  },
                  child: _todayHabitRow(habits[i], i),
                ),
              ),
              if (i < habits.length - 1)
                Container(
                  height: 0.5,
                  color: AppColors.border.withValues(alpha: 0.22),
                ),
            ],
        ],
      ),
    );
  }

  /// One habit of the day and its number. Without a [habit] the number is
  /// there and the title is a bone.
  Widget _todayHabitRow(Habit? habit, int index) {
    final marked = habit != null && _todayHabitMarks.contains(habit.id);
    final titleStyle = AppTypography.headline.copyWith(
      fontSize: 17,
      color: marked ? AppColors.tertiaryLabel : AppColors.label,
      fontWeight: FontWeight.w600,
    );
    return Row(
      children: [
        Expanded(
          child: habit == null
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: const [0.58, 0.76, 0.46][index % 3],
                    child: Bone.text(titleStyle),
                  ),
                )
              : Text(
                  habit.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
        ),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surfaceMuted.withValues(alpha: 0.7),
            border: Border.all(
              color: AppColors.white.withValues(alpha: 0.06),
              width: 0.8,
            ),
          ),
          child: Center(
            child: Text(
              '${index + 1}',
              style: AppTypography.footnote.copyWith(
                fontSize: 15,
                color: marked
                    ? AppColors.tertiaryLabel
                    : AppColors.secondaryLabel,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Today's events; a null event is a tile whose time and title are not
  /// read yet.
  Widget _todayScheduleCard({required List<CalendarEvent?> events}) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      borderRadius: 24,
      level: GlassCardLevel.standard,
      showEdgeGlow: false,
      border: Border.all(
        color: AppColors.border.withValues(alpha: 0.30),
        width: 0.5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            title: _t('dashboard_schedule'),
            onViewAll: () => context.push('/calendar'),
          ),
          const SizedBox(height: 18),
          if (events.isEmpty)
            Text(
              _t('dashboard_no_events_today'),
              style: AppTypography.subhead.copyWith(
                fontSize: 14,
                color: AppColors.tertiaryLabel,
              ),
            )
          else
            for (var i = 0; i < events.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _eventTile(events[i], i),
              ),
        ],
      ),
    );
  }

  /// One event of the day. Without an [event] the tile and its time chip are
  /// drawn, the time and the title are bones.
  Widget _eventTile(CalendarEvent? event, int index) {
    final timeStyle = AppTypography.callout.copyWith(
      fontSize: 14,
      // On the light themes' inked chip the grey falls under 4.5:1; the ink
      // at three quarters keeps it readable and still below the title.
      color: AppColors.isDark
          ? AppColors.secondaryLabel
          : AppColors.label.withValues(alpha: 0.75),
      fontWeight: FontWeight.w600,
    );
    final titleStyle = AppTypography.headline.copyWith(
      fontSize: 16,
      color: AppColors.label,
      fontWeight: FontWeight.w600,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        // From the theme: deep in the dark ones, a soft inset grey in the
        // light ones.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.cardRaised, AppColors.sectionBackground],
        ),
        border: Border.all(color: AppColors.border, width: 1),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.32),
            blurRadius: 16,
            offset: const Offset(0, 8),
            spreadRadius: -12,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              // Set into the tile: the page colour in the dark themes, where it
              // is darker than the tile; a touch of ink in the light ones,
              // where it would match the tile.
              color: AppColors.isDark
                  ? AppColors.background.withValues(alpha: 0.56)
                  : AppColors.label.withValues(alpha: 0.06),
            ),
            child: event == null
                ? Bone.text(timeStyle, width: 40)
                : Text(_eventTimeLabel(event.eventTime), style: timeStyle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: event == null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: const [0.62, 0.8][index % 2],
                      child: Bone.text(titleStyle),
                    ),
                  )
                : Text(
                    event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader({
    required String title,
    VoidCallback? onViewAll,
    IconData? trailingIcon,
    VoidCallback? onTrailingTap,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title.toUpperCase(),
            style: AppTypography.overline.copyWith(
              fontSize: 15,
              letterSpacing: 1.9,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (onViewAll != null)
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            onPressed: onViewAll,
            child: Text(
              '${_t('dashboard_view_all')} →',
              style: AppTypography.callout.copyWith(
                fontSize: 15,
                color: AppColors.secondaryLabel.withValues(alpha: 0.6),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (trailingIcon != null)
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            onPressed: onTrailingTap,
            child: Icon(trailingIcon, size: 24, color: AppColors.tertiaryLabel),
          ),
      ],
    );
  }

  BoxDecoration _panelDecoration({Color? accentColor}) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppColors.cardBackgroundStrong.withValues(alpha: 0.74),
          AppColors.cardBase.withValues(alpha: 0.66),
        ],
      ),
      border: Border.all(
        color: AppColors.border.withValues(alpha: 0.30),
        width: 0.5,
      ),
      boxShadow: [
        BoxShadow(
          color: AppColors.glassShadow.withValues(alpha: 0.18),
          blurRadius: 18,
          offset: const Offset(0, 8),
          spreadRadius: -14,
        ),
        if (accentColor != null)
          BoxShadow(
            color: accentColor,
            blurRadius: 24,
            offset: const Offset(0, 6),
            spreadRadius: -20,
          ),
      ],
    );
  }
}

class _PriorityBadgeStyle {
  final Color background;
  final Color border;
  final Color text;
  final Color glow;

  const _PriorityBadgeStyle({
    required this.background,
    required this.border,
    required this.text,
    required this.glow,
  });
}

class _PriorityBadge extends StatelessWidget {
  final String label;
  final _PriorityBadgeStyle style;

  const _PriorityBadge({required this.label, required this.style});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: style.background,
        border: Border.all(color: style.border, width: 1),
        boxShadow: [
          BoxShadow(
            color: style.glow,
            blurRadius: 10,
            offset: const Offset(0, 0),
            spreadRadius: -7,
          ),
        ],
      ),
      child: Text(
        label,
        style: AppTypography.overline.copyWith(
          fontSize: 11,
          color: style.text,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}

_PriorityBadgeStyle _priorityBadgeStyle(String? raw) {
  final style = TaskImportanceTheme.badge(raw);
  return _PriorityBadgeStyle(
    background: style.background,
    border: style.border,
    text: style.text,
    glow: style.glow,
  );
}
