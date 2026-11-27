import 'package:flutter/cupertino.dart';

import '../../../components/glass_card.dart';
import '../../../components/liquid_button.dart';
import '../../../components/typing_narrator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../tasks/task_importance_theme.dart';
import 'module_demos.dart';

/// The dashboard, walked through card by card.
///
/// This is the screen they will open every morning, so it is drawn the same way
/// as the per-app demos: the real `features/dashboard/dashboard_screen.dart`,
/// copied metric for metric onto a phone-width canvas. Nothing here is an
/// approximation — it *is* the dashboard, playing.
///
/// The full dashboard is taller than a phone, so the canvas scrolls itself to
/// the card being talked about, exactly like a thumb would.
class DashboardWidgetsScreen extends StatelessWidget {
  final VoidCallback onContinue;

  /// Narrates a phase into the host's conversation.
  ///
  /// Takes the line unsaid — a [NarratedLine] — rather than a sentence: the
  /// host keeps the whole conversation so it can re-read it in the other
  /// language, and a phase handed over as finished text would be the one line
  /// stuck in the language it was first said in.
  final void Function(String key, NarratedLine line) onNarrate;
  final bool isFr;

  const DashboardWidgetsScreen({
    super.key,
    required this.onContinue,
    required this.onNarrate,
    required this.isFr,
  });

  /// The goal of this walkthrough: the user leaves knowing what to do with this
  /// screen every morning.
  ///
  /// One idea per line, no commentary, no selling. Each line names the next
  /// thing that happens on screen — nothing else.
  List<String> _linesFor(bool isFr) => isFr
      ? const [
          'Ton dashboard. C\'est ce que tu ouvres le matin.',
          'Les habitudes d\'hier.',
          'Celles du jour se cochent ici.',
          'Et ton agenda.',
        ]
      : const [
          'Your dashboard. This is what you open in the morning.',
          'Yesterday\'s habits.',
          'Today\'s get ticked here.',
          'And your calendar.',
        ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Expanded(
            child: DemoPlayback(
              phaseCount: 4,
              // Sized per phase: the last one says four words and scrolls a
              // little, so it has no business lasting as long as the first.
              phaseWeights: demoPhaseWeights(
                lines: _linesFor(isFr),
                gestureEnds: const [1, 1, 1, 1],
              ),
              replayLabel: isFr ? 'Revoir' : 'Watch again',
              onPhaseChanged: (i) =>
                  onNarrate('dash-widgets:$i', (isFr) => _linesFor(isFr)[i]),
              builder: (context, clock) => DemoFrame(
                canvasHeight: _DashboardCanvas.viewportHeight,
                pulse: clock.blink,
                child: _DashboardCanvas(clock: clock, isFr: isFr),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LiquidButton(
            label: isFr ? 'Entrer dans mon centre' : 'Enter my center',
            onPressed: onContinue,
          ),
        ],
      ),
    );
  }
}

/// A faithful replay of `features/dashboard/dashboard_screen.dart`, in the state
/// a returning user sees it: yesterday's habits still to validate, so the Wake
/// Score card and the priorities header are both present.
class _DashboardCanvas extends StatelessWidget {
  static const double viewportHeight = 820;

  /// Scroll offset held during each phase, so the card being talked about sits
  /// just under the floating top bar. Confirming yesterday removes that card,
  /// which pulls everything below it up — hence the offsets stop moving after
  /// phase 2.
  static const List<double> _scrollByPhase = [0, 219, 219, 241];

  final DemoClock clock;
  final bool isFr;

  const _DashboardCanvas({required this.clock, required this.isFr});

  List<_Task> get _tasks => isFr
      ? const [
          _Task('Finir le pitch deck', 'crucial', '1 heure'),
          _Task('Rappeler le client', 'average', '30m'),
        ]
      : const [
          _Task('Finish the pitch deck', 'crucial', '1 hour'),
          _Task('Call the client back', 'average', '30m'),
        ];

  List<String> get _yesterdayHabits => isFr
      ? const ['30 min de sport', 'Lecture 20 min']
      : const ['30 min workout', 'Read 20 min'];

  List<String> get _todayHabits => _yesterdayHabits;

  /// Moves between the held offsets over the first third of each phase, so the
  /// scroll reads as a deliberate thumb rather than a jump cut.
  double get _scrollOffset {
    final phase = clock.phase;
    if (phase == 0) return _scrollByPhase.first;
    final from = _scrollByPhase[phase - 1];
    final to = _scrollByPhase[phase];
    final t = Curves.easeInOutCubic.transform(clock.slice(phase, 0, 0.35));
    return from + (to - from) * t;
  }

  @override
  Widget build(BuildContext context) {
    // Yesterday's two habits get ticked one after the other, then confirmed —
    // and confirming makes the card leave, like it does in the app.
    final tickFirst = clock.slice(1, 0.24, 0.36) > 0.5;
    final tickSecond = clock.slice(1, 0.44, 0.56) > 0.5;
    final confirmed = clock.slice(1, 0.76, 1);
    final habitMarked = clock.slice(2, 0.45, 1) > 0.5;

    return ClipRect(
      child: Stack(
        children: [
          // The real screen paints a cool radial wash in the top-right corner.
          Positioned.fill(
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
          Transform.translate(
            offset: Offset(0, -_scrollOffset),
            // The full dashboard is taller than the phone — let the column run
            // past the viewport and let the ClipRect above crop it, which is
            // what a real scroll view does.
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: double.infinity,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 88, 20, 120),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Control Center',
                      style: AppTypography.largeTitle.copyWith(
                        fontSize: 42,
                        height: 0.95,
                        letterSpacing: -1.4,
                        color: AppColors.label,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 28),
                    _wakeScoreCard(confirmed),
                    const SizedBox(height: 18),
                    // Confirming clears the card away and everything below
                    // rises into its place — the payoff of the tap.
                    ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: 1 - confirmed,
                        child: Opacity(
                          opacity: 1 - confirmed,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: DemoSpotlight(
                              strength: clock.hold(1, 0.1, 1, 0.76),
                              radius: 22,
                              // The card is revealed through a height clip, so
                              // there is no room above it for a ring to inflate
                              // into — it would come out with its top cut off.
                              inflate: const EdgeInsets.fromLTRB(5, 0, 5, 5),
                              child: _yesterdayValidationCard(
                                tickFirst,
                                tickSecond,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _prioritiesCard(),
                    const SizedBox(height: 18),
                    DemoSpotlight(
                      strength: clock.hold(2, 0.1, 3, 0),
                      radius: 24,
                      child: _todayHabitsCard(habitMarked),
                    ),
                    const SizedBox(height: 18),
                    DemoSpotlight(
                      strength: clock.hold(3, 0.15, 3, 1),
                      radius: 24,
                      child: _todayScheduleCard(),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // The top bar floats over the scroll on the real screen.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: _topBar(),
            ),
          ),
        ],
      ),
    );
  }

  // --- chrome --------------------------------------------------------------

  Widget _topBar() {
    return Row(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            children: [
              Icon(
                CupertinoIcons.arrow_left,
                size: 21,
                color: AppColors.secondaryLabel,
              ),
              const SizedBox(width: 6),
              Text(
                isFr ? 'Accueil' : 'Home',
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
        Icon(CupertinoIcons.refresh, size: 18, color: AppColors.tertiaryLabel),
      ],
    );
  }

  BoxDecoration _panelDecoration() {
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
      ],
    );
  }

  Widget _sectionHeader({
    required String title,
    String? viewAll,
    IconData? trailingIcon,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.overline.copyWith(
              fontSize: 15,
              letterSpacing: 1.9,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (viewAll != null)
          Text(
            '$viewAll →',
            style: AppTypography.callout.copyWith(
              fontSize: 15,
              color: AppColors.secondaryLabel.withValues(alpha: 0.6),
              fontWeight: FontWeight.w600,
            ),
          ),
        if (trailingIcon != null)
          Icon(trailingIcon, size: 24, color: AppColors.tertiaryLabel),
      ],
    );
  }

  Widget _divider() =>
      Container(height: 0.5, color: AppColors.border.withValues(alpha: 0.22));

  // --- wake score ----------------------------------------------------------

  Widget _wakeScoreCard(double confirmed) {
    // Counts up on arrival, then moves again when yesterday is confirmed —
    // that's the point of confirming.
    final score =
        (82 * Curves.easeOutCubic.transform(clock.at(0)) +
                5 * Curves.easeOutCubic.transform(confirmed))
            .round();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: _panelDecoration(),
      child: Column(
        children: [
          Text(
            '$score',
            style: AppTypography.heroNumber.copyWith(
              fontSize: 64,
              fontWeight: FontWeight.w700,
              color: AppColors.label,
              height: 1.0,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Wake Score',
            style: AppTypography.title3.copyWith(
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // --- yesterday validation ------------------------------------------------

  Widget _yesterdayValidationCard(bool tickFirst, bool tickSecond) {
    final ticked = [tickFirst, tickSecond];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isFr ? 'HABITUDES D\'HIER' : 'HABITS FROM YESTERDAY',
            style: AppTypography.overline.copyWith(
              fontSize: 15,
              letterSpacing: 1.8,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            isFr
                ? 'Coche-les pour continuer'
                : 'Complete validation to continue',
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
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Row(
                    children: [
                      Icon(
                        ticked[i]
                            ? CupertinoIcons.check_mark_circled_solid
                            : CupertinoIcons.circle,
                        size: 24,
                        color: ticked[i]
                            ? const Color(0xFF3B82F6)
                            : AppColors.tertiaryLabel,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          _yesterdayHabits[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.headline.copyWith(
                            fontSize: 17,
                            color: AppColors.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  DemoPointer(
                    progress: i == 0
                        ? clock.slice(2, 0.22, 0.34)
                        : clock.slice(2, 0.42, 0.54),
                    size: 72,
                  ),
                  Positioned.fill(
                    child: DemoSpotlight(
                      // Circled a beat ahead of its own tick, released once
                      // ticked — so the eye is already on the row when the
                      // check lands.
                      strength: i == 0
                          ? (clock.slice(2, 0.06, 0.16) -
                                    clock.slice(2, 0.34, 0.44))
                                .clamp(0.0, 1.0)
                          : (clock.slice(2, 0.30, 0.40) -
                                    clock.slice(2, 0.54, 0.64))
                                .clamp(0.0, 1.0),
                      radius: 12,
                      inflate: const EdgeInsets.all(4),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
            if (i < _yesterdayHabits.length - 1) _divider(),
          ],
          const SizedBox(height: 14),
          Stack(
            alignment: Alignment.center,
            children: [
              DemoSpotlight(
                strength:
                    (clock.slice(2, 0.50, 0.60) - clock.slice(2, 0.78, 0.90))
                        .clamp(0.0, 1.0),
                radius: 16,
                inflate: const EdgeInsets.all(4),
                child: LiquidButton(
                  label: isFr ? 'Confirmer' : 'Confirm',
                  fullWidth: true,
                  icon: CupertinoIcons.check_mark,
                  gradient: const [Color(0xFF3C82FF), Color(0xFF3262E3)],
                  onPressed: () {},
                ),
              ),
              DemoPointer(progress: clock.slice(2, 0.62, 0.76), size: 90),
            ],
          ),
        ],
      ),
    );
  }

  // --- priorities ----------------------------------------------------------

  /// Shown, not demonstrated: the priorities are part of the dashboard, but the
  /// To-Do demo already taught what a tap on a row does. Narrating it twice is
  /// what made this walkthrough drag.
  Widget _prioritiesCard() {
    final remaining = _tasks;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            title: isFr ? 'Tes priorités' : 'Your Priorities',
            viewAll: isFr ? 'Tout voir' : 'View all',
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < remaining.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: _priorityRow(remaining[i], i + 1),
            ),
            if (i < remaining.length - 1) _divider(),
          ],
        ],
      ),
    );
  }

  Widget _priorityRow(_Task task, int rank) {
    final levelColor = TaskImportanceTheme.badge(task.importance).text;
    return Row(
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
              Text(
                task.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.title3.copyWith(
                  fontSize: 19,
                  color: AppColors.label,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: levelColor.withValues(alpha: 0.16),
                      border: Border.all(
                        color: levelColor.withValues(alpha: 0.65),
                        width: 0.8,
                      ),
                    ),
                    child: Text(
                      TaskImportanceTheme.detailLabel(
                        task.importance,
                        isFr: isFr,
                      ).toUpperCase(),
                      style: AppTypography.caption1.copyWith(
                        fontSize: 11,
                        color: levelColor,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      task.duration,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.subhead.copyWith(
                        fontSize: 14,
                        color: AppColors.tertiaryLabel,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- habits --------------------------------------------------------------

  Widget _todayHabitsCard(bool marked) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      borderRadius: 24,
      showEdgeGlow: false,
      border: Border.all(
        color: AppColors.border.withValues(alpha: 0.30),
        width: 0.5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            title: isFr ? 'Habitudes du jour' : 'Habits for today',
            trailingIcon: CupertinoIcons.add,
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < _todayHabits.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _habitRow(_todayHabits[i], i + 1, i == 0 && marked),
                  if (i == 0) ...[
                    // Phase 2 — the one whose line is "today's get ticked
                    // here". Both of these used to be written against a phase
                    // 5 this four-phase walkthrough never reaches, so they
                    // never drew: the checkbox flipped on its own, with
                    // nothing pointing at it and no finger to explain it.
                    Positioned.fill(
                      child: DemoSpotlight(
                        strength: clock.hold(2, 0.30, 2, 0.62),
                        radius: 12,
                        inflate: const EdgeInsets.all(4),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    DemoPointer(progress: clock.slice(2, 0.38, 0.56)),
                  ],
                ],
              ),
            ),
            if (i < _todayHabits.length - 1) _divider(),
          ],
        ],
      ),
    );
  }

  Widget _habitRow(String title, int index, bool done) {
    final tone = done ? AppColors.tertiaryLabel : AppColors.label;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.headline.copyWith(
              fontSize: 17,
              color: tone,
              fontWeight: FontWeight.w600,
            ),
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
              '$index',
              style: AppTypography.footnote.copyWith(
                fontSize: 15,
                color: done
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

  // --- schedule ------------------------------------------------------------

  Widget _todayScheduleCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      borderRadius: 24,
      showEdgeGlow: false,
      border: Border.all(
        color: AppColors.border.withValues(alpha: 0.30),
        width: 0.5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            title: isFr ? 'Planning' : 'Schedule',
            viewAll: isFr ? 'Tout voir' : 'View all',
          ),
          const SizedBox(height: 18),
          _eventRow('09:00', isFr ? 'Point équipe' : 'Team sync'),
        ],
      ),
    );
  }

  Widget _eventRow(String time, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1A1A1A), Color(0xFF111111)],
          ),
          border: Border.all(
            color: AppColors.white.withValues(alpha: 0.06),
            width: 1,
          ),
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
                color: AppColors.background.withValues(alpha: 0.56),
              ),
              child: Text(
                time,
                style: AppTypography.callout.copyWith(
                  fontSize: 14,
                  color: AppColors.secondaryLabel,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.headline.copyWith(
                  fontSize: 16,
                  color: AppColors.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Task {
  final String title;
  final String importance;
  final String duration;

  const _Task(this.title, this.importance, this.duration);
}
