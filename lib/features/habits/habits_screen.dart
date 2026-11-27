import 'dart:ui';

import 'package:flutter/cupertino.dart';
import '../first_run/first_run_models.dart';
import '../first_run/widgets/first_run_beacon.dart';
import 'package:flutter/material.dart' show LinearProgressIndicator;
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../components/components.dart';
import '../../components/skeleton.dart';
import '../../core/models/habit_models.dart';
import '../../core/providers/habit_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/repositories/feature_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';
import '../../components/ambient_backdrop.dart';
import '../../core/models/task_models.dart' show Objective;
import 'add_habit_sheet.dart';
import 'create_goal_sheet.dart';

class HabitsScreen extends StatefulWidget {
  const HabitsScreen({super.key});
  @override
  State<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends State<HabitsScreen> {
  String _t(String key) => context.watch<LanguageProvider>().t(key);

  int _activeTab = 0; // 0 = grid, 1 = goals
  final PageController _pageController = PageController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<HabitProvider>().loadData();
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  final GlobalKey<_GoalsTabState> _goalsTabKey = GlobalKey<_GoalsTabState>();

  void _showAddHabit() {
    showCupertinoModalPopup(
      context: context,
      builder: (_) => const AddHabitSheet(),
    );
  }

  Future<void> _showAddGoal() async {
    final created = await showCreateGoalSheet(context);
    if (created != null && mounted) {
      await _goalsTabKey.currentState?.reload();
    }
  }

  void _openCompletionPage(Habit habit) {
    // Tapping a habit row toggles today's completion.
    context.read<HabitProvider>().toggleHabit(habit.id);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: AmbientBackdrop(
        child: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      onPageChanged: (i) => setState(() => _activeTab = i),
                      children: [
                        _GridTab(onOpenHabit: _openCompletionPage),
                        _GoalsTab(key: _goalsTabKey),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                    // The next thing to do is sometimes a swipe, not a tap:
                    // the goal lives on the other tab, so the hint that gets
                    // you there is what has to blink.
                    child: FirstRunBeacon(
                      // From the grid, the goal is one swipe right. From the
                      // goals tab, both the habit and the week grid are one
                      // swipe left — so the hint answers for both, otherwise
                      // nothing points anywhere once the goal exists.
                      steps: _activeTab == 0
                          ? const {FirstRunStep.habitGoal}
                          : const {
                              FirstRunStep.habitCreate,
                              FirstRunStep.habitGrid,
                            },
                      radius: 10,
                      onEdge: false,
                      child: Text(
                        _activeTab == 0
                            ? _t('l16b_habits_swipe_to_goals')
                            : _t('l16b_habits_swipe_to_grid'),
                        textAlign: TextAlign.center,
                        style: AppTypography.mono.copyWith(
                          fontSize: 10,
                          color: AppColors.tertiaryLabel,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                      child: Row(
                        children: [
                          CupertinoButton(
                            // Generous horizontal + vertical padding so the
                            // hit area covers the chevron AND the label as
                            // one continuous tappable region. Apple HIG
                            // calls for a 44pt minimum tap target — we
                            // enforce that explicitly via minimumSize so the
                            // arrow alone (only 21×21 visually) is still
                            // comfortable to hit.
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 8,
                            ),
                            minimumSize: const Size(44, 44),
                            onPressed: () => context.go('/home'),
                            child: Row(
                              children: [
                                Icon(
                                  CupertinoIcons.back,
                                  size: 21,
                                  color: AppColors.secondaryLabel,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _t('home'),
                                  style: AppTypography.callout.copyWith(
                                    fontSize: 16,
                                    color: AppColors.secondaryLabel,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          // Same button, two meanings: on the grid it adds a
                          // habit, on the goals tab it adds a goal. It blinks
                          // for whichever one the guide is asking for.
                          FirstRunBeacon(
                            step: _activeTab == 0
                                ? FirstRunStep.habitCreate
                                : FirstRunStep.habitGoal,
                            radius: AppSpacing.radiusLg,
                            child: CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              onPressed: _activeTab == 0
                                  ? _showAddHabit
                                  : _showAddGoal,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusLg,
                                  ),
                                  color: AppColors.cardBackgroundStrong
                                      .withValues(alpha: 0.54),
                                  border: Border.all(
                                    color: AppColors.glassBorder.withValues(
                                      alpha: 0.30,
                                    ),
                                    width: 0.5,
                                  ),
                                ),
                                child: Text(
                                  _activeTab == 0
                                      ? _t('l16b_add_habit_short')
                                      : _t('l16b_add_goal_short'),
                                  style: AppTypography.callout.copyWith(
                                    fontSize: 16,
                                    color: AppColors.label,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThresholdSlider extends StatelessWidget {
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int>? onChanged;

  const _ThresholdSlider({
    required this.value,
    required this.min,
    required this.max,
    this.step = 5,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const thumbSize = 26.0;
    const trackHeight = 3.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final usableWidth = width - thumbSize;
        final progress = ((value - min) / (max - min)).clamp(0.0, 1.0);
        final thumbX = progress * usableWidth;
        final trackVerticalCenter = (thumbSize + 4 - trackHeight) / 2;

        void handlePos(double dx) {
          if (onChanged == null) return;
          final pos = (dx - thumbSize / 2).clamp(0.0, usableWidth);
          final newProgress = pos / usableWidth;
          final rawValue = min + newProgress * (max - min);
          final snapped = ((rawValue / step).round()) * step;
          onChanged!(snapped.clamp(min, max));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (details) =>
              handlePos(details.localPosition.dx),
          onTapDown: (details) => handlePos(details.localPosition.dx),
          child: SizedBox(
            height: thumbSize + 4,
            width: width,
            child: Stack(
              children: [
                // Inactive track (full background)
                Positioned(
                  top: trackVerticalCenter,
                  left: thumbSize / 2,
                  right: thumbSize / 2,
                  height: trackHeight,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.border.withValues(alpha: 0.30),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Active track (theme-aware label, left of thumb)
                Positioned(
                  top: trackVerticalCenter,
                  left: thumbSize / 2,
                  width: thumbX,
                  height: trackHeight,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.label.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Thumb (label-colored circle, theme-aware)
                Positioned(
                  left: thumbX,
                  top: 2,
                  width: thumbSize,
                  height: thumbSize,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.label,
                      border: Border.all(
                        color: AppColors.border.withValues(alpha: 0.40),
                        width: 0.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.glassShadow.withValues(alpha: 0.32),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                          spreadRadius: -2,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HabitsTitle extends StatelessWidget {
  const _HabitsTitle();

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Bottom padding sets the gap between the screen title and the first
      // GlassCard. Bumped from 14 → 24 for a more breathing layout.
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          context
                  .watch<LanguageProvider>()
                  .languageCode
                  .toLowerCase()
                  .startsWith('fr')
              ? 'Habitudes'
              : 'Habits',
          style: AppTypography.largeTitle.copyWith(
            fontSize: 52,
            height: 1,
            color: AppColors.label,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// TAB 1: GRID — Weekly habit grid + score (V1-style)
// ══════════════════════════════════════════════════════════════════

class _GridTab extends StatefulWidget {
  final Function(Habit) onOpenHabit;
  const _GridTab({required this.onOpenHabit});

  @override
  State<_GridTab> createState() => _GridTabState();
}

class _GridTabState extends State<_GridTab> {
  String _t(String key) => context.watch<LanguageProvider>().t(key);

  Map<String, Map<String, HabitCompletion>> _weeklyCompletions = {};
  HabitProvider? _prov;
  bool _reloading = false;
  // True once the week's completions have been read once. The habits may
  // already be in the provider, but without this read the grid would show
  // 0 % and empty cells; a later reload keeps the grid on screen.
  bool _weekRead = false;

  @override
  void initState() {
    super.initState();
    // The week the device holds is on the grid from the first frame (L39); the
    // read below only brings it up to date.
    final (start, end) = _currentWeek();
    final held = context.read<HabitProvider>().peekCompletionsForRange(
      start,
      end,
    );
    if (held != null) {
      _weeklyCompletions = _byHabitAndDay(held);
      _weekRead = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadWeeklyData());
  }

  static (DateTime, DateTime) _currentWeek() {
    final now = DateTime.now();
    final weekStart = now.subtract(Duration(days: now.weekday - 1));
    return (weekStart, weekStart.add(const Duration(days: 6)));
  }

  static Map<String, Map<String, HabitCompletion>> _byHabitAndDay(
    List<HabitCompletion> completions,
  ) {
    final mapped = <String, Map<String, HabitCompletion>>{};
    for (final c in completions) {
      mapped.putIfAbsent(c.habitId, () => {})[c.date] = c;
    }
    return mapped;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reload the week grid whenever habits or completions change (a toggle in
    // the detail page or the Goals tab would otherwise leave the grid stale).
    final prov = context.read<HabitProvider>();
    if (!identical(prov, _prov)) {
      _prov?.removeListener(_onProviderChanged);
      _prov = prov;
      _prov!.addListener(_onProviderChanged);
    }
  }

  @override
  void dispose() {
    _prov?.removeListener(_onProviderChanged);
    super.dispose();
  }

  void _onProviderChanged() => _loadWeeklyData();

  Future<void> _loadWeeklyData() async {
    if (_reloading) return; // coalesce overlapping reloads
    _reloading = true;
    try {
      final prov = context.read<HabitProvider>();
      final (weekStart, weekEnd) = _currentWeek();
      final completions = await prov.getCompletionsForRange(weekStart, weekEnd);
      if (mounted) {
        setState(() => _weeklyCompletions = _byHabitAndDay(completions));
      }
    } finally {
      _reloading = false;
      if (mounted && !_weekRead) setState(() => _weekRead = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFr = context
        .watch<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    return Consumer<HabitProvider>(
      builder: (context, prov, _) => SkeletonSwap(
        loading: !prov.hasLoaded || !_weekRead,
        skeleton: (_) => _GridSkeleton(isFr: isFr),
        child: (context) => _content(context, prov, isFr),
      ),
    );
  }

  Widget _content(BuildContext context, HabitProvider prov, bool isFr) {
        if (prov.habits.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showCupertinoModalPopup(
                  context: context,
                  builder: (_) => const AddHabitSheet(),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 22,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.cardBackgroundStrong.withValues(
                      alpha: 0.55,
                    ),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: AppColors.glassBorder.withValues(alpha: 0.30),
                      width: 0.5,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.plus,
                        size: 18,
                        color: AppColors.secondaryLabel,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        isFr
                            ? 'Crée ta première habitude'
                            : 'Create your first habit',
                        style: AppTypography.callout.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppColors.label,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final now = DateTime.now();
        final weekStart = now.subtract(Duration(days: now.weekday - 1));

        // Calculate weekly score
        int totalExpected = 0;
        int totalCompleted = 0;
        for (final habit in prov.habits) {
          for (int d = 0; d < 7; d++) {
            final day = weekStart.add(Duration(days: d));
            final dayNum = day.weekday % 7; // 0=Sun, 1=Mon...
            final isScheduled =
                habit.isDaily ||
                (habit.specificDays != null &&
                    habit.specificDays!.contains(dayNum));
            if (!isScheduled) continue;

            // Don't penalize days before the habit existed: a habit created
            // mid-week must not count the earlier days as missed.
            final createdDay = DateTime(
              habit.createdAt.year,
              habit.createdAt.month,
              habit.createdAt.day,
            );
            if (day.isBefore(createdDay)) continue;

            final dayStr = DateFormat('yyyy-MM-dd').format(day);
            final isPast = day.isBefore(DateTime(now.year, now.month, now.day));
            final isToday =
                day.day == now.day &&
                day.month == now.month &&
                day.year == now.year;

            if (isPast || isToday) {
              totalExpected++;
              final comp = _weeklyCompletions[habit.id]?[dayStr];
              if (comp != null && comp.completed) totalCompleted++;
            }
          }
        }
        final scorePercent = totalExpected > 0
            ? ((totalCompleted / totalExpected) * 100).round()
            : 0;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 70, 20, 100),
          children: [
            const _HabitsTitle(),
            // ── Weekly Grid ──
            GlassCard(
              padding: const EdgeInsets.all(12),
              borderRadius: 18,
              child: Column(
                children: [
                  _GridHeader(isFr: isFr),
                  const SizedBox(height: 8),
                  // Grid rows
                  ...prov.habitsWithCompletedBottom.map(
                    (habit) => _HabitGridRow(
                      habit: habit,
                      weekStart: weekStart,
                      weeklyCompletions: _weeklyCompletions[habit.id] ?? {},
                      onTap: () => widget.onOpenHabit(habit),
                    ),
                  ),
                ],
              ),
            ),

            // Spacing between Weekly Grid and Weekly Score cards
            // (bumped 20 → 28 for a more breathing layout).
            const SizedBox(height: 28),

            // ── Weekly Score Card ──
            _WeekScoreCard(
              weekStart: weekStart,
              isFr: isFr,
              score: (
                percent: scorePercent,
                completed: totalCompleted,
                expected: totalExpected,
              ),
            ),

            const SizedBox(height: 20),
          ],
        );
  }
}

/// Monday of the current week, at midnight.
DateTime _weekStartOf(DateTime now) {
  final monday = now.subtract(Duration(days: now.weekday - 1));
  return DateTime(monday.year, monday.month, monday.day);
}

/// Column titles of the week grid: known before any habit is read, so the
/// skeleton draws them for real.
class _GridHeader extends StatelessWidget {
  const _GridHeader({required this.isFr});

  final bool isFr;

  @override
  Widget build(BuildContext context) {
    final dayLabels = isFr
        ? const ['L', 'M', 'M', 'J', 'V', 'S', 'D']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: Text(
            isFr ? 'Habitude' : 'Habit',
            style: AppTypography.mono.copyWith(
              fontSize: 8,
              color: AppColors.tertiaryLabel,
              letterSpacing: 1.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        ...dayLabels.map(
          (l) => SizedBox(
            width: 32,
            child: Center(
              child: Text(
                l,
                style: AppTypography.mono.copyWith(
                  fontSize: 9,
                  color: AppColors.tertiaryLabel,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

typedef _WeekScore = ({int percent, int completed, int expected});

/// The week's score. Without a [score] (habits not read yet) its figures are
/// bones and everything else — dates, title, target — is already there.
class _WeekScoreCard extends StatelessWidget {
  const _WeekScoreCard({
    required this.weekStart,
    required this.isFr,
    required this.score,
  });

  final DateTime weekStart;
  final bool isFr;
  final _WeekScore? score;

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final score = this.score;
    final locale = isFr ? 'fr' : 'en';
    final percentStyle = AppTypography.mono.copyWith(
      fontSize: 32,
      fontWeight: FontWeight.w700,
      color: AppColors.success.withValues(alpha: 0.86),
    );
    final smallStyle = AppTypography.mono.copyWith(
      fontSize: 9,
      color: AppColors.tertiaryLabel,
    );
    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 18,
      border: Border.all(
        color: AppColors.glassBorder.withValues(alpha: 0.5),
        width: 0.9,
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${DateFormat('MMM d', locale).format(weekStart)} — ${DateFormat('MMM d', locale).format(weekStart.add(const Duration(days: 6)))}',
                    style: AppTypography.mono.copyWith(
                      fontSize: 8,
                      color: AppColors.tertiaryLabel,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    language.t('l16b_habits_week_score'),
                    style: AppTypography.mono.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.9,
                      color: AppColors.secondaryLabel,
                    ),
                  ),
                ],
              ),
              if (score == null)
                Bone.text(percentStyle, width: 72)
              else
                Text('${score.percent}%', style: percentStyle),
            ],
          ),
          const SizedBox(height: 12),
          if (score == null)
            const Bone(height: 5, radius: 3)
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 5,
                child: LinearProgressIndicator(
                  value: score.percent / 100,
                  backgroundColor: AppColors.surface,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    AppColors.success.withValues(alpha: 0.86),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (score == null)
                Bone.text(smallStyle, width: 34)
              else
                Text(
                  '${score.completed} / ${score.expected}',
                  style: smallStyle,
                ),
              Text(
                language
                    .t('l16b_habits_target')
                    .replaceAll('{percent}', '90')
                    .toUpperCase(),
                style: smallStyle,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The grid tab before the habits are read: the title, the column heads and
/// the score card's labels are real; the habit rows and the figures are bones.
class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton({required this.isFr});

  final bool isFr;

  /// Lengths of the placeholder habit names, as a share of their column:
  /// uneven, like real names.
  static const _titleWidths = [0.78, 0.56, 0.9, 0.64];

  @override
  Widget build(BuildContext context) {
    final titleStyle = AppTypography.mono.copyWith(fontSize: 11);
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 70, 20, 100),
      children: [
        const _HabitsTitle(),
        GlassCard(
          padding: const EdgeInsets.all(12),
          borderRadius: 18,
          child: Column(
            children: [
              _GridHeader(isFr: isFr),
              const SizedBox(height: 8),
              for (final width in _titleWidths)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: width,
                            child: Bone.text(titleStyle),
                          ),
                        ),
                      ),
                      for (var d = 0; d < 7; d++)
                        const SizedBox(
                          width: 32,
                          child: Center(child: Bone.circle(size: 20)),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        _WeekScoreCard(
          weekStart: _weekStartOf(DateTime.now()),
          isFr: isFr,
          score: null,
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}

// ── Habit Grid Row ──

class _HabitGridRow extends StatelessWidget {
  final Habit habit;
  final DateTime weekStart;
  final Map<String, HabitCompletion> weeklyCompletions;
  final VoidCallback onTap;

  const _HabitGridRow({
    required this.habit,
    required this.weekStart,
    required this.weeklyCompletions,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Text(
                habit.title,
                style: AppTypography.mono.copyWith(
                  fontSize: 11,
                  color: AppColors.secondaryLabel,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ...List.generate(7, (d) {
              final day = weekStart.add(Duration(days: d));
              final dayStr = DateFormat('yyyy-MM-dd').format(day);
              final dayNum = day.weekday % 7;

              final isScheduled =
                  habit.isDaily ||
                  (habit.specificDays != null &&
                      habit.specificDays!.contains(dayNum));
              final isPast = day.isBefore(today);
              final isToday = day.isAtSameMomentAs(today);

              if (!isScheduled) {
                return SizedBox(
                  width: 32,
                  child: Center(
                    child: Text(
                      '·',
                      style: AppTypography.mono.copyWith(
                        fontSize: 10,
                        color: AppColors.quaternaryLabel,
                      ),
                    ),
                  ),
                );
              }

              final comp = weeklyCompletions[dayStr];
              final isCompleted = comp != null && comp.completed;

              return SizedBox(
                width: 32,
                child: Center(
                  child: _DayCell(
                    isCompleted: isCompleted,
                    isMissed: isPast && !isCompleted && !isToday,
                    isToday: isToday,
                    isFuture: !isPast && !isToday,
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

// ── Day Cell ──

class _DayCell extends StatelessWidget {
  final bool isCompleted;
  final bool isMissed;
  final bool isToday;
  final bool isFuture;

  const _DayCell({
    required this.isCompleted,
    required this.isMissed,
    required this.isToday,
    required this.isFuture,
  });

  @override
  Widget build(BuildContext context) {
    if (isCompleted) {
      return Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.success.withValues(alpha: 0.2),
        ),
        child: const Icon(
          CupertinoIcons.checkmark,
          size: 12,
          color: AppColors.success,
        ),
      );
    }

    if (isMissed) {
      return Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.error.withValues(alpha: 0.78),
            width: 1.1,
          ),
        ),
      );
    }

    if (isToday) {
      return Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.primaryOrange.withValues(alpha: 0.6),
            width: 1.5,
          ),
        ),
      );
    }

    // Future
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.glassBorder, width: 1),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// TAB 2: GOALS (objectives + weekly contract)
// ══════════════════════════════════════════════════════════════════

class _GoalsTab extends StatefulWidget {
  const _GoalsTab({super.key});

  @override
  State<_GoalsTab> createState() => _GoalsTabState();
}

class _GoalsTabState extends State<_GoalsTab> {
  String _t(String key) => context.watch<LanguageProvider>().t(key);

  final FeatureRepository _repo = FeatureRepository();
  final TextEditingController _rewardController = TextEditingController();
  final TextEditingController _sanctionController = TextEditingController();
  WeeklyContract? _contract;
  WeeklyHabitScore? _weeklyScore;
  List<Objective> _objectives = const [];
  bool _loading = true;
  bool _saving = false;
  int _threshold = 90;
  final Set<String> _collapsedGoals = <String>{};

  Future<void> reload() => _load();

  void _toggleGoalCollapsed(String goalKey) {
    setState(() {
      if (_collapsedGoals.contains(goalKey)) {
        _collapsedGoals.remove(goalKey);
      } else {
        _collapsedGoals.add(goalKey);
      }
    });
  }

  Future<void> _confirmDeleteHabit(
    BuildContext context,
    HabitProvider prov,
    Habit habit,
  ) async {
    final isFr = context
        .read<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogCtx) => CupertinoAlertDialog(
        title: Text(isFr ? 'Supprimer l\'habitude ?' : 'Delete habit?'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            isFr
                ? '"${habit.title}" sera supprimée définitivement.'
                : '"${habit.title}" will be permanently removed.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(isFr ? 'Annuler' : 'Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(isFr ? 'Supprimer' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await prov.deleteHabit(habit.id);
    }
  }

  Future<void> _confirmDeleteGoal(
    BuildContext context,
    HabitProvider prov,
    String goalName,
    List<Habit> habits,
  ) async {
    final count = habits.length;
    final isFr = context
        .read<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogCtx) => CupertinoAlertDialog(
        title: Text(isFr ? 'Supprimer l\'objectif ?' : 'Delete goal?'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            isFr
                ? (count == 0
                      ? '"$goalName" sera supprimé définitivement.'
                      : '"$goalName" et ${count > 1 ? "ses" : "son"} $count habitude${count > 1 ? "s" : ""} '
                            'seront supprimés définitivement.')
                : (count == 0
                      ? '"$goalName" will be permanently removed.'
                      : '"$goalName" and its $count habit${count > 1 ? "s" : ""} '
                            'will be permanently removed.'),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(isFr ? 'Annuler' : 'Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(isFr ? 'Supprimer' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      for (final habit in habits) {
        await prov.deleteHabit(habit.id);
      }
      for (final objective in _objectives) {
        if (parseGoalName(objective.title) == goalName) {
          await _repo.archiveObjective(objective.id);
        }
      }
      await _load();
    }
  }

  @override
  void initState() {
    super.initState();
    _takeDeviceCopy();
    _load();
  }

  /// The goals the device holds are on screen from the first frame (L39); the
  /// read below only brings them up to date.
  void _takeDeviceCopy() {
    final contract = _repo.peekCurrentWeeklyContract();
    final scores = _repo.peekWeeklyHabitScores(limit: 1);
    final objectives = _repo.peekObjectives();
    if (contract == null || scores == null || objectives == null) return;
    _applyContract(contract.contract);
    _weeklyScore = scores.isNotEmpty ? scores.first : null;
    _objectives = objectives;
    _loading = false;
  }

  /// Puts [contract] in the form. A field the user has started editing, the
  /// threshold included, keeps what they set: a refresh landing a moment after
  /// the page opened must not take it from under them.
  void _applyContract(WeeklyContract? contract) {
    if (_rewardController.text == (_contract?.rewardText ?? '')) {
      _rewardController.text = contract?.rewardText ?? '';
    }
    if (_sanctionController.text == (_contract?.sanctionText ?? '')) {
      _sanctionController.text = contract?.sanctionText ?? '';
    }
    if (_threshold == (_contract?.successThresholdPercentage ?? 90)) {
      _threshold = contract?.successThresholdPercentage ?? 90;
    }
    _contract = contract;
  }

  Future<void> _load() async {
    try {
      // Side by side: the three reads do not depend on one another.
      final (contract, scores, objectives) = await (
        _repo.getCurrentWeeklyContract(),
        _repo.getWeeklyHabitScores(limit: 1),
        _repo.getObjectives(),
      ).wait;
      final score = scores.isNotEmpty ? scores.first : null;
      if (!mounted) return;
      setState(() {
        _applyContract(contract);
        _weeklyScore = score;
        _objectives = objectives;
        _loading = false;
      });
    } catch (_) {
      // Offline or transient Supabase failure — never hang on the spinner.
      // Fall back to the (empty) contract form so the tab stays usable; it
      // refreshes on the next successful load.
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _commitContract() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _repo.upsertCurrentWeeklyContract(
        reward: _rewardController.text.trim(),
        sanction: _sanctionController.text.trim(),
        threshold: _threshold,
        committed: true,
      );
      await _load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _rewardController.dispose();
    _sanctionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isFr = context
        .watch<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    return Consumer<HabitProvider>(
      // Until the goals and the habits are both read, an empty list means "not
      // read yet": the tab shows its skeleton, never the invitation to create
      // a first goal. `_loading` turns false once; a reload keeps the goals on
      // screen.
      builder: (context, prov, _) => SkeletonSwap(
        loading: _loading || !prov.hasLoaded,
        skeleton: (_) => _goalsSkeleton(isFr),
        child: (context) => _goalsContent(context, prov, isFr),
      ),
    );
  }

  Widget _goalsContent(BuildContext context, HabitProvider prov, bool isFr) {
        final categories = <String, List<Habit>>{};
        // Goals exist as objectives even before any habit is attached —
        // surface them so a freshly created goal is visible immediately.
        for (final objective in _objectives) {
          final name = parseGoalName(objective.title);
          if (name.isNotEmpty) categories.putIfAbsent(name, () => []);
        }
        for (final habit in prov.habitsWithCompletedBottom) {
          final cat = habit.category ?? _t('l16b_habits_general');
          categories.putIfAbsent(cat, () => []).add(habit);
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 70, 20, 100),
          children: [
            const _HabitsTitle(),
            if (categories.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 24, 8, 24),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    final created = await showCreateGoalSheet(context);
                    if (created != null && mounted) await _load();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 22,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardBackgroundStrong.withValues(
                        alpha: 0.55,
                      ),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: AppColors.glassBorder.withValues(alpha: 0.30),
                        width: 0.5,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.plus,
                          size: 18,
                          color: AppColors.secondaryLabel,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          isFr
                              ? 'Crée ton premier objectif'
                              : 'Create your first goal',
                          style: AppTypography.callout.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.label,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              ...categories.entries.map((entry) {
                final isCollapsed = _collapsedGoals.contains(entry.key);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _GoalCardFrame(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const _GoalIconTile(),
                            const SizedBox(width: 14),
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _toggleGoalCollapsed(entry.key),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            entry.key,
                                            style: AppTypography.headline
                                                .copyWith(
                                                  fontSize: 19,
                                                  fontWeight: FontWeight.w800,
                                                  color: AppColors.label,
                                                  letterSpacing: -0.2,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _t(
                                              entry.value.length > 1
                                                  ? 'l16b_habits_count_many'
                                                  : 'l16b_habits_count_one',
                                            ).replaceAll(
                                              '{count}',
                                              '${entry.value.length}',
                                            ),
                                            style: AppTypography.footnote
                                                .copyWith(
                                                  fontSize: 12,
                                                  color: AppColors
                                                      .secondaryLabel
                                                      .withValues(alpha: 0.62),
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    AnimatedRotation(
                                      turns: isCollapsed ? -0.25 : 0,
                                      duration: const Duration(
                                        milliseconds: 180,
                                      ),
                                      child: Icon(
                                        CupertinoIcons.chevron_down,
                                        size: 18,
                                        color: AppColors.tertiaryLabel
                                            .withValues(alpha: 0.85),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _confirmDeleteGoal(
                                context,
                                prov,
                                entry.key,
                                entry.value,
                              ),
                              child: const _TrashGlyph.goal(),
                            ),
                          ],
                        ),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: isCollapsed
                              ? const SizedBox.shrink()
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 16),
                                    const _GoalDivider(),
                                    const SizedBox(height: 8),
                                    ...entry.value.map(
                                      (habit) => Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          children: [
                                            GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () =>
                                                  prov.toggleHabit(habit.id),
                                              child: Padding(
                                                padding: const EdgeInsets.all(
                                                  4,
                                                ),
                                                child: Icon(
                                                  prov.isHabitCompletedToday(
                                                        habit.id,
                                                      )
                                                      ? CupertinoIcons
                                                            .checkmark_circle_fill
                                                      : CupertinoIcons.circle,
                                                  size: 20,
                                                  color:
                                                      prov.isHabitCompletedToday(
                                                        habit.id,
                                                      )
                                                      ? AppColors.success
                                                      : AppColors.tertiaryLabel
                                                            .withValues(
                                                              alpha: 0.7,
                                                            ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                habit.title,
                                                style: AppTypography.callout
                                                    .copyWith(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: AppColors
                                                          .tertiaryLabel
                                                          .withValues(
                                                            alpha: 0.92,
                                                          ),
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () => _confirmDeleteHabit(
                                                context,
                                                prov,
                                                habit,
                                              ),
                                              child:
                                                  const _TrashGlyph.habit(),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    _AddHabitRow(
                                      isFr: isFr,
                                      onTap: () => showCupertinoModalPopup(
                                        context: context,
                                        builder: (_) => AddHabitSheet(
                                          initialGoal: entry.key,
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
              }),
            const SizedBox(height: 20),
            _weekContractCard(),
          ],
        );
  }

  /// Placeholder goals: the length of each name (as a share of its line) and
  /// of each of its habits. Two goals, like a page in use.
  static const _skeletonGoals = [
    (0.62, [0.72, 0.5]),
    (0.44, [0.64]),
  ];

  /// The goals tab before its data is read: the title, the frames and icons
  /// of the goal cards, their "add a habit" rows and the contract card's
  /// labels are real; the goal names, habits and contract terms are bones.
  Widget _goalsSkeleton(bool isFr) {
    final nameStyle = AppTypography.headline.copyWith(
      fontSize: 19,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.2,
    );
    final countStyle = AppTypography.footnote.copyWith(fontSize: 12);
    final habitStyle = AppTypography.callout.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w500,
    );
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 70, 20, 100),
      children: [
        const _HabitsTitle(),
        for (final (nameWidth, habitWidths) in _skeletonGoals)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _GoalCardFrame(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const _GoalIconTile(),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FractionallySizedBox(
                              widthFactor: nameWidth,
                              child: Bone.text(nameStyle),
                            ),
                            const SizedBox(height: 2),
                            Bone.text(countStyle, width: 64),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        CupertinoIcons.chevron_down,
                        size: 18,
                        color: AppColors.tertiaryLabel.withValues(alpha: 0.85),
                      ),
                      // The delete controls are drawn, inert: there is no
                      // goal yet to delete.
                      const SizedBox(width: 10),
                      const _TrashGlyph.goal(),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const _GoalDivider(),
                  const SizedBox(height: 8),
                  for (final habitWidth in habitWidths)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          const Padding(
                            padding: EdgeInsets.all(4),
                            child: Bone.circle(size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: habitWidth,
                                child: Bone.text(habitStyle),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const _TrashGlyph.habit(),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  _AddHabitRow(isFr: isFr, onTap: null),
                ],
              ),
            ),
          ),
        const SizedBox(height: 20),
        _weekContractCard(loading: true),
      ],
    );
  }

  String _contractLockLabel() {
    final isFr = context
        .read<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    final end = _contract?.weekEndDate;
    final endDate = end != null ? DateTime.tryParse(end) : null;
    if (endDate == null) {
      return isFr
          ? 'Verrouillé jusqu\'à la fin de ce contrat.'
          : 'Locked until this contract ends.';
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final endOnly = DateTime(endDate.year, endDate.month, endDate.day);
    final daysLeft = endOnly.difference(today).inDays + 1; // end day inclusive
    if (daysLeft <= 0) {
      return isFr
          ? 'Contrat terminé — engage-toi sur un nouveau.'
          : 'Contract ended — commit a new one.';
    }
    if (daysLeft == 1) {
      return isFr
          ? 'Verrouillé · 1 jour restant dans ce contrat.'
          : 'Locked · 1 day left in this contract.';
    }
    return isFr
        ? 'Verrouillé · $daysLeft jours restants dans ce contrat.'
        : 'Locked · $daysLeft days left in this contract.';
  }

  /// The week contract. While [loading] (contract not read yet) the card, its
  /// title and its field frames are real; the terms, the threshold, the
  /// slider's position and the commit button are bones.
  Widget _weekContractCard({bool loading = false}) {
    final committed = _contract?.committed ?? false;
    final isFr = context
        .read<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      borderRadius: 22,
      showEdgeGlow: false,
      border: Border.all(
        color: AppColors.glassBorder.withValues(alpha: 0.30),
        width: 0.5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.star_fill,
                size: 18,
                color: AppColors.secondaryLabel,
              ),
              const SizedBox(width: 8),
              Text(
                isFr ? 'Contrat de la semaine' : 'Week Contract',
                style: AppTypography.headline.copyWith(
                  fontSize: 17,
                  color: AppColors.label,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              if (committed)
                Text(
                  '${_weeklyScore?.successPercentage ?? 0}%',
                  style: AppTypography.mono.copyWith(
                    fontSize: 18,
                    color: AppColors.success,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (loading)
            ..._contractBones(isFr)
          else ...[
            const SizedBox(height: 2),
            _contractInput(
              controller: _rewardController,
              placeholder: isFr
                  ? 'Récompense si réussi'
                  : 'Reward if successful',
            ),
            const SizedBox(height: 10),
            _contractInput(
              controller: _sanctionController,
              placeholder: isFr ? 'Sanction si échoué' : 'Sanction if failed',
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Text(
                  isFr ? 'Seuil $_threshold%' : 'Threshold $_threshold%',
                  style: _contractThresholdStyle,
                ),
                const Spacer(),
                if (!committed)
                  Text(
                    isFr
                        ? 'Actuel ${_weeklyScore?.successPercentage ?? 0}%'
                        : 'Current ${_weeklyScore?.successPercentage ?? 0}%',
                    style: _contractCurrentStyle,
                  ),
              ],
            ),
            _ThresholdSlider(
              value: _threshold,
              min: 60,
              max: 100,
              step: 5,
              onChanged: committed
                  ? null
                  : (v) => setState(() => _threshold = v),
            ),
            if (committed) ...[
              const SizedBox(height: 10),
              Text(
                _contractLockLabel(),
                style: AppTypography.subhead.copyWith(
                  fontSize: 12,
                  color: AppColors.tertiaryLabel,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 14),
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: committed || _saving ? null : _commitContract,
              child: Container(
                width: double.infinity,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: committed
                        ? [
                            AppColors.surface.withValues(alpha: 0.72),
                            AppColors.surfaceMuted.withValues(alpha: 0.72),
                          ]
                        : [
                            AppColors.label.withValues(alpha: 0.92),
                            AppColors.secondaryLabel.withValues(alpha: 0.84),
                          ],
                  ),
                  border: Border.all(
                    color: AppColors.border.withValues(
                      alpha: committed ? 0.30 : 0.40,
                    ),
                    width: 0.5,
                  ),
                  boxShadow: committed
                      ? null
                      : [
                          BoxShadow(
                            color: AppColors.glassShadow.withValues(
                              alpha: 0.28,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                            spreadRadius: -8,
                          ),
                        ],
                ),
                child: _saving
                    ? CupertinoActivityIndicator(color: AppColors.background)
                    : Text(
                        committed
                            ? (isFr ? 'Contrat engagé' : 'Contract committed')
                            : (isFr ? 'Engager le contrat' : 'Commit Contract'),
                        style: AppTypography.callout.copyWith(
                          fontSize: 17,
                          color: committed
                              ? AppColors.secondaryLabel
                              : AppColors.background,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The contract's body before it is read, in the loaded layout's rhythm.
  List<Widget> _contractBones(bool isFr) {
    final inputStyle = _contractInputStyle;
    final thresholdStyle = _contractThresholdStyle;
    final currentStyle = _contractCurrentStyle;
    // Sized like the text field: its padding and its line, plus its border
    // (a Container adds the decoration's border to the padding, as the field
    // does).
    Widget field(double width) => Container(
      padding: _contractInputPadding,
      decoration: _contractInputDecoration,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: width,
          child: Bone.text(inputStyle),
        ),
      ),
    );
    return [
      const SizedBox(height: 2),
      field(0.52),
      const SizedBox(height: 10),
      field(0.66),
      const SizedBox(height: 18),
      // The labels are real; the threshold and the week's score are data.
      Row(
        children: [
          Text(isFr ? 'Seuil ' : 'Threshold ', style: thresholdStyle),
          Bone.text(thresholdStyle, width: 30),
          const Spacer(),
          Text(isFr ? 'Actuel ' : 'Current ', style: currentStyle),
          Bone.text(currentStyle, width: 22),
        ],
      ),
      // The slider's track, between the thumb's half-widths; where the
      // thumb sits is data.
      const SizedBox(
        height: 30,
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 13),
            child: Bone(height: 3, radius: 2),
          ),
        ),
      ),
      const SizedBox(height: 14),
      const Bone(height: 50, radius: 16),
    ];
  }

  TextStyle get _contractThresholdStyle => AppTypography.callout.copyWith(
    fontSize: 14,
    color: AppColors.secondaryLabel,
    fontWeight: FontWeight.w800,
  );

  TextStyle get _contractCurrentStyle =>
      AppTypography.mono.copyWith(fontSize: 12, color: AppColors.tertiaryLabel);

  TextStyle get _contractInputStyle => AppTypography.callout.copyWith(
    fontSize: 15,
    color: AppColors.label,
    fontWeight: FontWeight.w600,
  );

  static const _contractInputPadding = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 13,
  );

  BoxDecoration get _contractInputDecoration => BoxDecoration(
    borderRadius: BorderRadius.circular(18),
    color: AppColors.cardBackgroundStrong.withValues(alpha: 0.64),
    border: Border.all(
      color: AppColors.glassBorder.withValues(alpha: 0.30),
      width: 0.5,
    ),
  );

  Widget _contractInput({
    required TextEditingController controller,
    required String placeholder,
  }) {
    return CupertinoTextField(
      controller: controller,
      placeholder: placeholder,
      padding: _contractInputPadding,
      style: _contractInputStyle,
      placeholderStyle: AppTypography.callout.copyWith(
        fontSize: 15,
        color: AppColors.secondaryLabel.withValues(alpha: 0.68),
        fontWeight: FontWeight.w600,
      ),
      decoration: _contractInputDecoration,
    );
  }

  Widget _contractPill({
    required String label,
    required String value,
    required bool positive,
  }) {
    final color = positive ? AppColors.success : AppColors.error;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.2), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: AppTypography.mono.copyWith(
              fontSize: 8,
              color: color,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.mono.copyWith(
              fontSize: 10,
              color: AppColors.secondaryLabel,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Goal card pieces (shared by the goals and their skeleton) ──

class _GoalCardFrame extends StatelessWidget {
  const _GoalCardFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      borderRadius: 24,
      showEdgeGlow: false,
      border: Border.all(
        color: AppColors.glassBorder.withValues(alpha: 0.30),
        width: 0.5,
      ),
      child: child,
    );
  }
}

class _GoalIconTile extends StatelessWidget {
  const _GoalIconTile();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: AppColors.secondaryLabel.withValues(alpha: 0.18),
      ),
      child: Icon(CupertinoIcons.scope, size: 20, color: AppColors.label),
    );
  }
}

class _GoalDivider extends StatelessWidget {
  const _GoalDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 0.55,
      color: AppColors.glassBorder.withValues(alpha: 0.38),
    );
  }
}

/// The delete icon of a goal or of one of its habits, with its touch
/// padding. The loaded card wraps it in its tap handler; the skeleton draws it
/// inert.
class _TrashGlyph extends StatelessWidget {
  const _TrashGlyph.goal() : size = 20, inset = 6, alpha = 1;
  const _TrashGlyph.habit() : size = 15, inset = 4, alpha = 0.85;

  final double size;
  final double inset;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(inset),
      child: Icon(
        CupertinoIcons.trash,
        size: size,
        color: const Color(0xFFF7626B).withValues(alpha: alpha),
      ),
    );
  }
}

/// The last row of a goal card; inert ([onTap] null) in the skeleton, where
/// the goal it would add to is not known yet.
class _AddHabitRow extends StatelessWidget {
  const _AddHabitRow({required this.isFr, required this.onTap});

  final bool isFr;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              CupertinoIcons.plus_circle,
              size: 17,
              color: AppColors.accentIcon,
            ),
            const SizedBox(width: 14),
            Text(
              isFr ? 'Ajouter une habitude' : 'Add habit',
              style: AppTypography.callout.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.accentIcon,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Habit Tile ──

class _HabitTile extends StatelessWidget {
  final Habit habit;
  final VoidCallback onToggle;
  const _HabitTile({required this.habit, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<HabitProvider>();
    final isComplete = prov.isHabitCompletedToday(habit.id);

    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      borderRadius: 16,
      child: Row(
        children: [
          GestureDetector(
            onTap: onToggle,
            child: Icon(
              isComplete
                  ? CupertinoIcons.checkmark_circle_fill
                  : CupertinoIcons.circle,
              size: 22,
              color: isComplete ? AppColors.success : AppColors.tertiaryLabel,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              habit.title.toUpperCase(),
              style: AppTypography.mono.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isComplete ? AppColors.tertiaryLabel : AppColors.label,
                decoration: isComplete ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          Text(
            context
                    .watch<LanguageProvider>()
                    .languageCode
                    .toLowerCase()
                    .startsWith('fr')
                ? (habit.isDaily ? 'QUOTIDIEN' : 'HEBDO')
                : (habit.isDaily ? 'DAILY' : 'WEEKLY'),
            style: AppTypography.mono.copyWith(
              fontSize: 8,
              color: AppColors.tertiaryLabel,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}
