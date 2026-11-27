import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../../components/glass_card.dart';
import '../../../components/guide_halo.dart';
import '../../../components/soon_tag.dart';
import '../../../components/liquid_button.dart';
import '../../../components/typing_narrator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../habits/create_goal_sheet.dart' show goalIconData;
import '../../tasks/task_importance_theme.dart';

/// Self-narrated demos, played inside the setup. A module's info sheet plays that
/// module's demo (`module_info_sheet.dart`).
///
/// A demo is not an illustration: it is the real screen, drawn with the real
/// metrics, playing the real flow. Each one is laid out on a fixed
/// [_kCanvasWidth]-wide canvas — the same logical width as a phone — so every
/// padding, radius and font size is copied verbatim from the feature screen it
/// mirrors. [DemoStage] then scales that canvas down to whatever room the sheet
/// has. Nothing is restyled for the demo; only the size changes.

const double _kCanvasWidth = 390;

/// How long a phase needs, given the sentence it carries and how far into it
/// the last gesture runs.
///
/// This is the rule that replaced hand-picked constants. A phase is over when
/// two things are over: the line has been said, and the gesture has finished.
/// Anything after that is the dead air the demos kept being accused of — so it
/// is simply not scheduled.
///
/// [gestureEnd] is the largest `to` of any `slice`/`beat` window in the phase
/// (0 when nothing moves). [gestureTime] is what a phase whose gesture runs
/// end-to-end deserves; a gesture ending at 0.4 gets 40% of it.
List<double> demoPhaseWeights({
  required List<String?> lines,
  required List<double> gestureEnds,
  // What a phase whose gesture runs end-to-end is worth. Close to the original
  // 3s per phase on purpose: the gestures were never the problem — they are
  // what the user is here to watch. Rushing them is how "no dead air" turned
  // into "too fast".
  double gestureTime = 2900,
  // The breath left after whichever of the two finishes last. Enough that a
  // phase lands rather than jump-cuts; nowhere near a pause.
  double settle = 320,
  double unit = 3000,
}) {
  assert(lines.length == gestureEnds.length);
  return [
    for (var i = 0; i < lines.length; i++)
      (() {
        final line = lines[i];
        final speech = line == null || line.isEmpty
            ? 0.0
            : TypingNarrator.speechDuration(line).inMilliseconds.toDouble();
        final gesture = gestureEnds[i] * gestureTime;
        // 1100ms floor: below that a phase reads as a jump cut, not a beat.
        return (math.max(speech, gesture) + settle).clamp(1100.0, 6000.0) /
            unit;
      })(),
  ];
}

/// Where a looping demo currently is: which phase, and how far into it.
class DemoClock {
  /// Index of the phase being played.
  final int phase;

  /// Eased 0 → 1 progress inside [phase].
  final double t;

  /// Un-eased 0 → 1 progress inside [phase] — for things that must move at a
  /// constant rate (typing, pulses).
  final double linear;

  /// 0 → 1 across the whole loop.
  final double loop;

  /// How long the demo has been playing.
  ///
  /// Phases have deliberately unequal lengths, so nothing derived from [t] or
  /// [loop] can run at a constant rate. The halo blink has to — otherwise two
  /// circled controls breathe out of step and read as noise. It is the one
  /// thing in a demo that is wall-clock, not phase-relative.
  final Duration elapsed;

  const DemoClock({
    required this.phase,
    required this.t,
    required this.linear,
    required this.loop,
    this.elapsed = Duration.zero,
  });

  /// Where the halo blink is right now, 0 dimmest → 1 brightest.
  double get blink => GuideHalo.pulseAt(elapsed);

  /// 0 before [target], eased 0 → 1 during it, 1 after.
  double at(int target) => phase < target ? 0.0 : (phase > target ? 1.0 : t);

  /// Progress of the [from] → [to] sub-window of [target]'s own 0 → 1.
  double slice(int target, double from, double to) =>
      ((at(target) - from) / (to - from)).clamp(0.0, 1.0);

  /// The dip a control makes while a [DemoPointer] over the same window is
  /// actually pressing it.
  ///
  /// Derived from the pointer's own timings rather than guessed: the dip used
  /// to run over the whole gesture, so the card sank while the cursor was still
  /// on its way to it.
  double pressed(int phase, double from, double to) => beat(
    phase,
    from + (to - from) * DemoPointer.pressAt,
    from + (to - from) * DemoPointer.leaveAt,
  );

  /// A 0 → 1 → 0 bump over the [from] → [to] window of [target] — a tap, a
  /// flash, a press.
  double beat(int target, double from, double to) {
    final p = slice(target, from, to);
    return p <= 0 || p >= 1
        ? 0
        : Curves.easeOut.transform(1 - (p * 2 - 1).abs());
  }

  /// Where the demo is on one continuous line: phase 3 at its halfway point is
  /// `3.5`. Phases have unequal durations, so this is not wall-clock — but
  /// every window in these demos is written in phase-and-progress already, and
  /// a halo that has to open in one phase and close in another needs the two
  /// ends expressed in the same unit.
  double get _position => phase + t;

  /// How far past ([phase], [at]) the demo is, ramped over [fade].
  double _past(int phase, double at, double fade) =>
      ((_position - (phase + at)) / fade).clamp(0.0, 1.0);

  /// Presence of a halo circled onto a control at ([openPhase], [openAt]) and
  /// released at ([closePhase], [closeAt]).
  ///
  /// Every circled control in every demo goes through this one call. It exists
  /// because the alternative — spelling each window out as
  /// `(slice(a, b, c) - slice(d, e, f)).clamp(0, 1)` — was written by hand at
  /// every call site, which is how halos ended up on some controls and not
  /// others: the expression was long enough to be worth skipping. Circling a
  /// control now costs one line, so there is no excuse left for a gesture the
  /// user cannot see coming.
  ///
  /// The rule the demos hold to: **open the ring a beat before the gesture,
  /// release it a beat after**. Never during — a ring that vanishes at the
  /// moment of the tap takes the eye away exactly when it should be watching.
  double hold(
    int openPhase,
    double openAt,
    int closePhase,
    double closeAt, {
    // Fast enough to be there before the finger, slow enough not to flash.
    double fade = 0.12,
  }) => (_past(openPhase, openAt, fade) - _past(closePhase, closeAt, fade))
      .clamp(0.0, 1.0);
}

/// The frame a demo plays in: a scaled-down phone canvas, plus the narrator's
/// line for the phase currently on screen.
class DemoStage extends StatefulWidget {
  final int phaseCount;
  final Duration phaseDuration;

  /// Relative length of each phase — see [DemoPlayback.phaseWeights]. Set on
  /// every demo: establishing beats are cut short, typing beats get their time.
  final List<double>? phaseWeights;

  /// Canvas height in logical phone pixels (width is always [_kCanvasWidth]).
  final double canvasHeight;

  /// The few lines the demo needs, keyed by the phase they land on. The line
  /// stays until the next key is reached.
  ///
  /// Capped at three on purpose: the animation is the explanation. A line is
  /// only there for what watching cannot tell you — never to narrate what is
  /// already visible on screen.
  final Map<int, String> lines;

  /// Label of the "watch it again" control shown once the demo has played.
  final String replayLabel;

  final Widget Function(DemoClock clock) builder;

  const DemoStage({
    super.key,
    required this.phaseCount,
    required this.lines,
    required this.builder,
    required this.replayLabel,
    this.phaseWeights,
    // Brisk. A line only changes on two or three phases, so each phase carries
    // one gesture and moves on — a demo that lingers on a finished state reads
    // as a stall, not as care.
    this.phaseDuration = const Duration(milliseconds: 3000),
    this.canvasHeight = 690,
  }) : assert(lines.length <= 3, 'the animation has to carry the demo'),
       assert(lines.length > 0);

  /// The line in force at [phase] — the last one keyed at or before it.
  String lineFor(int phase) {
    final keys = lines.keys.where((k) => k <= phase).toList()..sort();
    return keys.isEmpty ? '' : lines[keys.last]!;
  }

  @override
  State<DemoStage> createState() => _DemoStageState();
}

/// The phone the demo is drawn on: a [kDemoCanvasWidth]-wide canvas, kept to
/// its aspect ratio whatever room it is given, so it never stretches and never
/// overflows.
class DemoFrame extends StatelessWidget {
  final double canvasHeight;

  /// Where the halo blink is, from [DemoClock.blink]. Published to the whole
  /// canvas rather than passed to each [DemoSpotlight]: every ring on screen
  /// has to pulse on the same beat, and threading it through a dozen call
  /// sites is exactly how one of them ends up out of step.
  ///
  /// Required, not defaulted, so a new demo cannot silently draw frozen halos.
  final double pulse;
  final Widget child;

  const DemoFrame({
    super.key,
    required this.canvasHeight,
    required this.pulse,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AspectRatio(
        aspectRatio: _kCanvasWidth / canvasHeight,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(
                color: CupertinoColors.black.withValues(alpha: 0.3),
                blurRadius: 26,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(27),
            child: ColoredBox(
              color: AppColors.background,
              // FittedBox — not Transform.scale — so the canvas is laid out at
              // its true phone width and only *drawn* smaller. Scaling a
              // constrained child would shrink the layout box instead, and
              // every metric copied from the real screen would be wrong.
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: _kCanvasWidth,
                  height: canvasHeight,
                  child: DemoPulse(pulse: pulse, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoStageState extends State<DemoStage> {
  Widget _frame(DemoClock clock) => DemoFrame(
    canvasHeight: widget.canvasHeight,
    pulse: clock.blink,
    child: widget.builder(clock),
  );

  @override
  Widget build(BuildContext context) {
    return DemoPlayback(
      phaseCount: widget.phaseCount,
      phaseDuration: widget.phaseDuration,
      phaseWeights: widget.phaseWeights,
      replayLabel: widget.replayLabel,
      builder: (context, clock) => LayoutBuilder(
        builder: (context, constraints) {
          // The narrator's line is laid out first and takes exactly the height
          // it needs; the frame gets whatever is left. No reserved constant to
          // keep in sync with how long a line happens to be.
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (constraints.hasBoundedHeight)
                Flexible(child: _frame(clock))
              else
                SizedBox(
                  width: constraints.maxWidth,
                  height:
                      constraints.maxWidth /
                      _kCanvasWidth *
                      widget.canvasHeight,
                  child: _frame(clock),
                ),
              const SizedBox(height: 14),
              _NarratedLine(
                phase: clock.phase,
                text: widget.lineFor(clock.phase),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Plays a phased animation **once**, then offers to play it again.
///
/// Looping meant the user could never sit with the end state, and a demo
/// restarting under them read as a glitch. [onPhaseChanged] lets a host screen
/// narrate each phase as it starts, instead of guessing the timing.
class DemoPlayback extends StatefulWidget {
  final int phaseCount;
  final Duration phaseDuration;

  /// How long each phase lasts relative to the others, 1 being [phaseDuration].
  ///
  /// Equal-length phases were the reason the demos dragged: a phase that only
  /// has to establish a screen got the same three seconds as one that types a
  /// title, so the short ones ended in a second and then sat there. Weighting
  /// them means the eye moves on as soon as the gesture is finished.
  final List<double>? phaseWeights;

  final String replayLabel;
  final ValueChanged<int>? onPhaseChanged;
  final Widget Function(BuildContext context, DemoClock clock) builder;

  const DemoPlayback({
    super.key,
    required this.phaseCount,
    required this.replayLabel,
    required this.builder,
    this.onPhaseChanged,
    this.phaseWeights,
    this.phaseDuration = const Duration(milliseconds: 3000),
  }) : assert(
         phaseWeights == null || phaseWeights.length == phaseCount,
         'one weight per phase, or none at all',
       );

  List<double> get weightsOrEven =>
      phaseWeights ?? List<double>.filled(phaseCount, 1);

  /// Total run time: the weights are relative, so a demo whose weights average
  /// below 1 is genuinely shorter, not just redistributed.
  Duration get totalDuration =>
      phaseDuration * weightsOrEven.reduce((a, b) => a + b);

  @override
  State<DemoPlayback> createState() => _DemoPlaybackState();
}

class _DemoPlaybackState extends State<DemoPlayback>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.totalDuration,
  );

  int _phase = 0;
  bool _finished = false;

  @override
  void didUpdateWidget(covariant DemoPlayback oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The user switched language while the demo was playing.
    //
    // Every phase is exactly as long as the sentence it carries — see
    // [demoPhaseWeights] — so the other language is a different tempo, not the
    // same one relabelled. Rebuilding the playback would restart the demo from
    // phase 0, and leaving the old timing would let a French line run past the
    // gesture it belongs to.
    //
    // So the run is re-timed *in place*: the only thing carried across is
    // where the demo is in its own story — phase, and progress inside it —
    // which is the one coordinate that means the same thing at either tempo.
    if (widget.phaseCount != oldWidget.phaseCount) return;
    if (widget.phaseDuration == oldWidget.phaseDuration &&
        listEquals(widget.weightsOrEven, oldWidget.weightsOrEven)) {
      return;
    }

    final here = _clock();
    _starts = _startsFor(widget.weightsOrEven);
    _controller.duration = widget.totalDuration;
    final span = _starts[here.phase + 1] - _starts[here.phase];
    final resumeAt = (_starts[here.phase] + span * here.linear).clamp(0.0, 1.0);
    if (_finished) {
      // Nothing left to play: hold the end state rather than replaying the
      // last phase because its sentence got longer.
      _controller.value = 1;
    } else {
      _controller.forward(from: resumeAt);
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTick);
    _controller.addStatusListener(_onStatus);
    _controller.forward();
    // The host can't be told about phase 0 during its own build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onPhaseChanged?.call(0);
    });
  }

  void _onTick() {
    final next = (_controller.value * widget.phaseCount).floor().clamp(
      0,
      widget.phaseCount - 1,
    );
    if (next != _phase && mounted) {
      setState(() => _phase = next);
      widget.onPhaseChanged?.call(next);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _finished = true);
    }
  }

  void _replay() {
    setState(() => _finished = false);
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTick);
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  /// Where each phase starts, as a fraction of the whole run. Cumulative sum of
  /// the weights, so looking a phase up is a walk rather than a division.
  ///
  /// Recomputed rather than cached for good: a language switch re-weights every
  /// phase, and a `late final` here is what used to make the switch either
  /// restart the demo or leave it playing to the wrong clock.
  static List<double> _startsFor(List<double> weights) {
    final total = weights.reduce((a, b) => a + b);
    final starts = <double>[];
    var acc = 0.0;
    for (final w in weights) {
      starts.add(acc / total);
      acc += w;
    }
    starts.add(1.0); // sentinel, so every phase has an end
    return starts;
  }

  late List<double> _starts = _startsFor(widget.weightsOrEven);

  DemoClock _clock() {
    final value = _controller.value;
    final elapsed = widget.totalDuration * value;
    if (value >= 1) {
      return DemoClock(
        phase: widget.phaseCount - 1,
        t: 1,
        linear: 1,
        loop: 1,
        elapsed: elapsed,
      );
    }
    var phase = 0;
    while (phase + 1 < widget.phaseCount && value >= _starts[phase + 1]) {
      phase++;
    }
    final span = _starts[phase + 1] - _starts[phase];
    final linear = span <= 0
        ? 1.0
        : ((value - _starts[phase]) / span).clamp(0.0, 1.0);
    return DemoClock(
      phase: phase,
      t: Curves.easeInOut.transform(linear),
      linear: linear,
      loop: value,
      elapsed: elapsed,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => widget.builder(context, _clock()),
          ),
        ),
        // The replay control keeps its space from the start so nothing resizes
        // when the demo ends.
        SizedBox(
          height: 44,
          child: Center(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 320),
              opacity: _finished ? 1 : 0,
              child: IgnorePointer(
                ignoring: !_finished,
                child: GestureDetector(
                  onTap: _replay,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: AppColors.white.withValues(alpha: 0.06),
                      border: Border.all(
                        color: AppColors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.arrow_counterclockwise,
                          size: 15,
                          color: AppColors.secondaryLabel,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.replayLabel,
                          style: AppTypography.footnote.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// TASKS — the real To-Do screen, playing the real add-then-complete flow.
//
//   0  the list at rest, the "+" asking to be pressed
//   1  the Add Task sheet comes up, the title types itself
//   2  the two pickers land on Crucial / 1 hour
//   3  "Create task" — the sheet goes down, the task files itself at rank 1
//   4  a tap on the card completes it; it leaves the list
//   5  what's left: the vital few
// ---------------------------------------------------------------------------

class TasksDemo extends StatelessWidget {
  final bool isFr;
  const TasksDemo({super.key, required this.isFr});

  @override
  Widget build(BuildContext context) {
    return DemoStage(
      phaseCount: 6,
      // Gesture ends read straight off the clock windows below: phase 0 and 5
      // move nothing, phase 1 types until 0.94, and so on.
      phaseWeights: demoPhaseWeights(
        lines: [
          isFr ? 'Ta liste du jour.' : 'Your list for today.',
          null,
          isFr ? 'Impact, puis durée.' : 'Impact, then length.',
          null,
          null,
          null,
        ],
        gestureEnds: const [0, 1, 1, 1, 1, 0],
      ),
      lines: isFr
          // Two labels, not three sentences: the rings do the pointing, the
          // words only name what is already circled.
          ? const {0: 'Ta liste du jour.', 2: 'Impact, puis durée.'}
          : const {0: 'Your list for today.', 2: 'Impact, then length.'},
      replayLabel: isFr ? 'Revoir' : 'Watch again',
      builder: (clock) => _TodoScreen(clock: clock, isFr: isFr),
    );
  }
}

/// A pixel-faithful replay of `features/tasks/tasks_screen.dart` (list tab)
/// with `features/tasks/add_task_sheet.dart` sliding over it.
class _TodoScreen extends StatelessWidget {
  final DemoClock clock;
  final bool isFr;

  const _TodoScreen({required this.clock, required this.isFr});

  /// Height the hero card reserves in the list once it has landed.
  static const double _heroSlot = 98;

  String get _heroTitle =>
      isFr ? 'Finir le pitch deck' : 'Finish the pitch deck';

  @override
  Widget build(BuildContext context) {
    final landed = clock.slice(3, 0.4, 1);
    final exit = clock.slice(4, 0.32, 1);
    final heroPresent = landed > 0.5 && exit < 0.5;
    final rankShift = heroPresent ? 1 : 0;

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _topRow(),
              const SizedBox(height: AppSpacing.sm),
              _titleBlock(),
              const SizedBox(height: AppSpacing.md),
              _sectionRow(),
              const SizedBox(height: 12),
              _heroSlotWidget(landed, exit),
              _PriorityCard(
                rank: 1 + rankShift,
                title: isFr ? 'Rappeler le client' : 'Call the client back',
                importance: 'average',
                duration: isFr ? '1 heure' : '1 hour',
                isFr: isFr,
              ),
              const SizedBox(height: 12),
              _PriorityCard(
                rank: 2 + rankShift,
                title: isFr ? 'Répondre aux mails' : 'Reply to emails',
                importance: 'low',
                duration: '30m',
                isFr: isFr,
              ),
              const Spacer(),
              Center(child: _bottomAddPill()),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  isFr
                      ? 'Balaie pour terminer ou rouvrir'
                      : 'Swipe to complete or reopen',
                  style: AppTypography.caption1.copyWith(
                    fontSize: 12,
                    color: AppColors.tertiaryLabel.withValues(alpha: 0.5),
                  ),
                ),
              ),
            ],
          ),
        ),
        _addTaskSheet(),
      ],
    );
  }

  // --- screen chrome -------------------------------------------------------

  Widget _topRow() {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.arrow_left,
                  size: 20,
                  color: AppColors.secondaryLabel,
                ),
                const SizedBox(width: 6),
                Text(
                  isFr ? 'Accueil' : 'Home',
                  style: AppTypography.subhead.copyWith(
                    fontSize: 15,
                    color: AppColors.secondaryLabel.withValues(alpha: 0.72),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _titleBlock() {
    return SizedBox(
      width: double.infinity,
      child: Text(
        isFr ? 'Tâches' : 'To-Do',
        style: AppTypography.largeTitle.copyWith(
          fontSize: 44,
          color: AppColors.label,
          fontWeight: FontWeight.w700,
          height: 1,
          letterSpacing: -1.1,
        ),
      ),
    );
  }

  Widget _sectionRow() {
    // Phase 0 asks for the "+": circled, then taking the tap that opens the
    // sheet at the start of phase 1. Released after the tap, never before it.
    final pointed = clock.hold(0, 0, 1, 0.24);
    return Row(
      children: [
        Container(
          width: 2,
          height: 28,
          color: AppColors.glassHighlight.withValues(alpha: 0.7),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            isFr ? 'Tes priorités' : 'Your Priorities',
            style: AppTypography.title2.copyWith(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: AppColors.label,
            ),
          ),
        ),
        DemoSpotlight(
          strength: pointed,
          radius: 14,
          child: Container(
            width: 54,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.topBarControlBackground,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.topBarControlBorder,
                width: 1,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(CupertinoIcons.add, color: AppColors.label, size: 20),
                DemoPointer(progress: clock.slice(1, 0, 0.22)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _bottomAddPill() {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: BoxDecoration(
        color: AppColors.topBarControlBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.topBarControlBorder, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(CupertinoIcons.add, size: 20, color: AppColors.label),
          const SizedBox(width: 8),
          Text(
            isFr ? 'Nouvelle tâche' : 'Add Task',
            style: AppTypography.mono.copyWith(
              fontSize: 15,
              color: AppColors.label,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // --- the task that gets created -----------------------------------------

  Widget _heroSlotWidget(double landed, double exit) {
    final visible = (landed - exit).clamp(0.0, 1.0);
    if (visible <= 0.001) return const SizedBox.shrink();
    // The slot opens as the card drops in and closes again when it is
    // completed — clipped, never squeezed, so the card keeps its real height.
    return ClipRect(
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: visible,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Opacity(
            opacity: visible,
            child: Transform.translate(
              offset: Offset(0, -14 * (1 - landed)),
              child: Transform.scale(
                scale: 1 - 0.04 * clock.pressed(4, 0, 0.28),
                // Framed as it arrives, and kept framed while it is swiped
                // away: the ring used to be released at the top of phase 4,
                // which is the exact frame the swipe starts on — the one
                // gesture in this demo the user had to spot unaided.
                child: DemoSpotlight(
                  strength: clock.hold(3, 0.55, 4, 0.30),
                  radius: 20,
                  // The reveal clip below leaves no room above the card, so a
                  // ring inflated upwards comes out with its top edge cut. It
                  // hugs the card's top instead of floating over it.
                  inflate: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                  child: _PriorityCard(
                    rank: 1,
                    title: _heroTitle,
                    importance: 'crucial',
                    duration: isFr ? '1 heure' : '1 hour',
                    isFr: isFr,
                    tap: clock.slice(4, 0, 0.28),
                    landing: landed,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- add_task_sheet.dart, sliding over the screen ------------------------

  Widget _addTaskSheet() {
    final shown = (clock.at(1) - clock.slice(3, 0, 0.4)).clamp(0.0, 1.0);
    if (shown <= 0.001) return const SizedBox.shrink();

    final title = _heroTitle;
    final typed = clock.slice(1, 0.34, 0.94);
    final shownTitle = title.substring(
      0,
      (title.length * typed).round().clamp(0, title.length),
    );

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: FractionalTranslation(
        translation: Offset(0, 1 - Curves.easeOutCubic.transform(shown)),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.96),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            border: Border(
              top: BorderSide(
                color: AppColors.glassBorder.withValues(alpha: 0.30),
                width: 0.5,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: CupertinoColors.black.withValues(alpha: 0.45),
                blurRadius: 30,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.tertiaryLabel.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                isFr ? 'Nouvelle tâche' : 'New Task',
                style: AppTypography.largeTitle.copyWith(
                  fontSize: 38,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.9,
                  color: AppColors.label,
                ),
              ),
              const SizedBox(height: 26),
              // The ring leaves the "+" and lands here as the sheet settles,
              // then holds for the whole time the title is being typed. A field
              // filling itself with no ring around it was the demo's blindest
              // spot: the eye had nothing telling it where the text came from.
              DemoSpotlight(
                strength: clock.hold(1, 0.26, 1, 0.94),
                radius: 16,
                child: Container(
                  height: 64,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: _fieldDecoration(primary: true),
                  child: _titleField(shownTitle, typed),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: _fieldDecoration(),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.calendar,
                      size: 19,
                      color: AppColors.tertiaryLabel,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      isFr ? 'Définir une échéance' : 'Set deadline',
                      style: AppTypography.callout.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                        color: AppColors.tertiaryLabel,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: _fieldDecoration(),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        isFr
                            ? 'Ajouter l\'échéance au calendrier'
                            : 'Sync deadline to calendar',
                        style: AppTypography.callout.copyWith(
                          fontSize: 17,
                          color: AppColors.label,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Transform.scale(
                      scale: 0.92,
                      child: IgnorePointer(
                        child: CupertinoSwitch(
                          value: true,
                          activeTrackColor: const Color(0xFF34C759),
                          inactiveTrackColor: AppColors.glassBorder.withValues(
                            alpha: 0.40,
                          ),
                          thumbColor: AppColors.label,
                          onChanged: (_) {},
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    // Ranking by impact is what this app is *for* — frame the
                    // wheel while it sweeps, the way you'd point at it.
                    child: DemoSpotlight(
                      // Handed off to the duration wheel mid-phase: the ring
                      // moves the way a finger would, one zone at a time.
                      strength: clock.hold(2, 0, 2, 0.5),
                      radius: 18,
                      child: _PickerWheel(
                        items: isFr
                            ? const ['Crucial', 'Essentiel', 'Moyen', 'Optionnel']
                            : const ['Crucial', 'Essential', 'Average', 'Optional'],
                        // Starts on Average, settles on Crucial.
                        selected: 2 - 2 * clock.slice(2, 0, 0.58),
                        colorFor: _importanceColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: DemoSpotlight(
                      strength: clock.hold(2, 0.5, 2, 1),
                      radius: 18,
                      child: _PickerWheel(
                        items: isFr
                            ? const [
                                'Moins de 30 min',
                                '1 heure',
                                '2 heures',
                                'Demi-journée',
                              ]
                            : const [
                                'Under 30 min',
                                '1 hour',
                                '2 hours',
                                'Half day',
                              ],
                        selected: clock.slice(2, 0.42, 1),
                        colorFor: null,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              // Framed the moment the two pickers are set, released once it is
              // pressed: the eye is sent to the button before the finger.
              DemoSpotlight(
                strength: clock.hold(2, 0.86, 3, 0.24),
                radius: 28,
                child: Transform.scale(
                  scale: 1 - 0.02 * clock.pressed(3, 0, 0.22),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      LiquidButton(
                        label: isFr ? 'Créer la tâche' : 'Create task',
                        fullWidth: true,
                        height: 56,
                        borderRadius: 28,
                        gradient: [
                          AppColors.label.withValues(alpha: 0.96),
                          AppColors.label.withValues(alpha: 0.74),
                        ],
                        labelStyle: AppTypography.callout.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppColors.background,
                          letterSpacing: -0.2,
                        ),
                      ),
                      DemoPointer(progress: clock.slice(3, 0, 0.22), size: 90),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _titleField(String shownTitle, double typed) {
    final placeholder = shownTitle.isEmpty && typed <= 0;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: placeholder ? (isFr ? 'Titre de la tâche' : 'Task title') : shownTitle),
          if (!placeholder && typed < 1)
            TextSpan(
              text: '|',
              style: TextStyle(color: AppColors.primaryOrange),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTypography.callout.copyWith(
        fontSize: 17,
        color: placeholder ? AppColors.tertiaryLabel : AppColors.label,
        fontWeight: placeholder ? FontWeight.w400 : FontWeight.w500,
      ),
    );
  }

  static BoxDecoration _fieldDecoration({bool primary = false}) =>
      BoxDecoration(
        color: AppColors.cardBackgroundStrong.withValues(
          alpha: primary ? 0.55 : 0.32,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: primary ? 0.38 : 0.18),
          width: primary ? 0.8 : 0.5,
        ),
      );

  static Color _importanceColor(String value) {
    switch (value) {
      case 'Crucial':
        return const Color(0xFFA02E2E);
      case 'Essential':
      case 'Essentiel':
        return const Color(0xFFA6562B);
      case 'Average':
      case 'Moyen':
        return const Color(0xFF9C7B28);
      case 'Optional':
      case 'Optionnel':
        return const Color(0xFF7A6E5E);
      default:
        return AppColors.secondaryLabel;
    }
  }
}

/// `_priorityCard` from tasks_screen.dart, same metrics, plus the two beats a
/// static screen can't show: [landing] (it just arrived) and [tap] (it is
/// being completed).
class _PriorityCard extends StatelessWidget {
  final int rank;
  final String title;
  final String importance;
  final String duration;
  final bool isFr;
  final double tap;
  final double landing;

  const _PriorityCard({
    required this.rank,
    required this.title,
    required this.importance,
    required this.duration,
    required this.isFr,
    this.tap = 0,
    this.landing = 0,
  });

  @override
  Widget build(BuildContext context) {
    final style = TaskImportanceTheme.card(importance);
    final badge = style.badge;
    final cascadeInset = ((rank - 1).clamp(0, 6)) * 7.0;
    // A freshly landed card keeps its accent ring lit for a moment.
    final glow = (1 - landing).clamp(0.0, 1.0);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: cascadeInset),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.cardBackgroundAlt, AppColors.cardBase],
        ),
        border: Border.all(
          color: Color.lerp(
            style.border.withValues(alpha: 0.32),
            style.border,
            glow.clamp(0.0, 1.0),
          )!,
          width: _borderWidth(importance),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.glassShadow.withValues(
              alpha: AppColors.isDark ? 0.10 : 0.05,
            ),
            blurRadius: 14,
            offset: const Offset(0, 4),
            spreadRadius: -10,
          ),
          // Softened: the halo is there to say "this one just landed", not to
          // light up the row. At the old strength it read as a highlight on
          // every visible task rather than a fading cue on the newest one.
          if (glow > 0.01)
            BoxShadow(
              color: badge.glow.withValues(alpha: 0.22 * glow),
              blurRadius: 18 * glow,
              spreadRadius: 0,
            ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.topBarControlBackground,
                ),
                child: Center(
                  child: Text(
                    '$rank',
                    style: AppTypography.footnote.copyWith(
                      fontSize: 17,
                      color: AppColors.label.withValues(alpha: 0.9),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.mono.copyWith(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: AppColors.label,
                        height: 1.15,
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
                            borderRadius: BorderRadius.circular(8),
                            color: badge.background,
                            border: Border.all(
                              color: badge.border,
                              width: _badgeBorderWidth(importance),
                            ),
                          ),
                          child: Text(
                            TaskImportanceTheme.detailLabel(
                              importance,
                              isFr: isFr,
                            ),
                            style: AppTypography.overline.copyWith(
                              fontSize: 12,
                              color: badge.text,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          duration,
                          style: AppTypography.mono.copyWith(
                            fontSize: 14,
                            color: AppColors.secondaryLabel,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          DemoPointer(progress: tap, size: 120),
        ],
      ),
    );
  }

  static double _borderWidth(String importance) {
    switch (importance) {
      case 'essential':
        return AppColors.isDark ? 0.42 : 0.5;
      case 'average':
        return AppColors.isDark ? 0.4 : 0.48;
      default:
        return AppColors.isDark ? 1 : 1.1;
    }
  }

  static double _badgeBorderWidth(String importance) {
    switch (importance) {
      case 'essential':
        return AppColors.isDark ? 0.82 : 0.88;
      case 'average':
        return AppColors.isDark ? 0.8 : 0.86;
      default:
        return AppColors.isDark ? 1 : 1.05;
    }
  }
}

/// The `CupertinoPicker` column from add_task_sheet.dart, driven by a
/// [selected] index that can sit between two items while it settles.
class _PickerWheel extends StatelessWidget {
  static const double _itemExtent = 38;
  static const double _height = 160;

  final List<String> items;
  final double selected;
  final Color Function(String)? colorFor;

  const _PickerWheel({
    required this.items,
    required this.selected,
    required this.colorFor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: _height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.cardBackgroundStrong.withValues(alpha: 0.40),
            AppColors.cardBase.withValues(alpha: 0.28),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.32),
          width: 0.7,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          children: [
            for (var i = 0; i < items.length; i++) _item(i),
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 22),
                height: _itemExtent,
                decoration: BoxDecoration(
                  color: AppColors.label.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.label.withValues(alpha: 0.85),
                    width: 1.0,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(int index) {
    final distance = index - selected;
    // Mirrors CupertinoPicker's diameterRatio falloff closely enough to read as
    // the same control.
    final fade = (1 - distance.abs() * 0.34).clamp(0.12, 1.0);
    final squeeze = (1 - distance.abs() * 0.05).clamp(0.8, 1.0);
    final isSelected = distance.abs() < 0.5;
    return Positioned(
      left: 0,
      right: 0,
      top: _height / 2 - _itemExtent / 2 + distance * _itemExtent,
      height: _itemExtent,
      child: Opacity(
        opacity: fade,
        child: Transform.scale(
          scale: squeeze,
          child: Center(
            child: Text(
              items[index],
              maxLines: 1,
              style: AppTypography.callout.copyWith(
                fontSize: 15,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400,
                color: colorFor?.call(items[index]) ?? AppColors.label,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// HABITS — a goal first, then a habit hanging off it.
//
// Nothing is ticked here on purpose: habits are validated from the dashboard,
// so this demo stops at "it exists and it's filed under its goal".
//
//   0  the Goals tab, empty
//   1  the create-goal sheet comes up
//   2  a name, an icon
//   3  the goal exists — and it's still empty
//   4  the create-habit sheet: pick the goal, name it, daily
//   5  the habit files itself under its goal
//   6  a swipe left, and the week grid — where you actually tick it
// ---------------------------------------------------------------------------

class HabitsDemo extends StatelessWidget {
  final bool isFr;
  const HabitsDemo({super.key, required this.isFr});

  @override
  Widget build(BuildContext context) {
    return DemoStage(
      phaseCount: 7,
      // "Un objectif." was followed by three seconds of an untouched screen —
      // phase 0 moves nothing, so it now lasts exactly the sentence.
      phaseWeights: demoPhaseWeights(
        lines: [
          isFr ? 'Un objectif.' : 'A goal.',
          null,
          null,
          null,
          isFr ? 'Des habitudes en dessous.' : 'Habits underneath.',
          null,
          isFr ? 'Quelques semaines plus tard.' : 'A few weeks in.',
        ],
        gestureEnds: const [0, 1, 1, 0.5, 1, 1, 0.62],
      ),
      lines: isFr
          ? const {
              0: 'Un objectif.',
              4: 'Des habitudes en dessous.',
              6: 'Quelques semaines plus tard.',
            }
          : const {0: 'A goal.', 4: 'Habits underneath.', 6: 'A few weeks in.'},
      replayLabel: isFr ? 'Revoir' : 'Watch again',
      builder: (clock) => _HabitsScreens(clock: clock, isFr: isFr),
    );
  }
}

/// A faithful replay of `features/habits/habits_screen.dart` (Goals tab), with
/// `create_goal_sheet.dart` and then `add_habit_sheet.dart` over it.
class _HabitsScreens extends StatelessWidget {
  final DemoClock clock;
  final bool isFr;

  const _HabitsScreens({required this.clock, required this.isFr});

  String get _goalName => isFr ? 'Reprendre le sport' : 'Get back in shape';
  String get _habitName => isFr ? '30 min de sport' : '30 min workout';

  /// Goal exists from here on.
  double get _goalCreated => clock.slice(3, 0, 0.5);

  /// Habit exists from here on.
  double get _habitCreated => clock.slice(5, 0.42, 1);

  /// The swipe onto the grid — phase 6's only gesture.
  ///
  /// The grid is `PageView` index 0 and the goals tab index 1, so the goals
  /// tab leaves to the right and the grid arrives from the left. Same
  /// direction the hint at the bottom points at.
  double get _toGrid =>
      Curves.easeInOutCubic.transform(clock.slice(6, 0.18, 0.62));

  @override
  Widget build(BuildContext context) {
    final slide = _toGrid;
    return Stack(
      children: [
        Column(
          children: [
            Expanded(
              child: ClipRect(
                child: Stack(
                  children: [
                    Transform.translate(
                      offset: Offset(_kCanvasWidth * slide, 0),
                      child: _goalsTab(),
                    ),
                    if (slide > 0.001)
                      Transform.translate(
                        offset: Offset(-_kCanvasWidth * (1 - slide), 0),
                        child: _gridTab(),
                      ),
                  ],
                ),
              ),
            ),
            _swipeHint(),
          ],
        ),
        _createGoalSheet(),
        _addHabitSheet(),
      ],
    );
  }

  /// The real screen's bottom hint — and the control the first-run guide blinks
  /// for the "go see your week" step. Circled here for the same reason: the
  /// next thing to do is a swipe, and a swipe has nothing else to point at.
  Widget _swipeHint() {
    return DemoSpotlight(
      strength: clock.hold(5, 0.86, 6, 0.34),
      radius: 8,
      inflate: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
        child: Text(
          // Flips with the tab, like the real one: it always names the tab you
          // are *not* on. Hardcoded English on the real screen too — copied,
          // not localised.
          _toGrid > 0.5
              ? (isFr ? 'Balaie à droite : objectifs et contrat \u2192' : 'Swipe right for Goals & Contract \u2192')
              : (isFr ? '\u2190 Balaie à gauche : habitudes' : '\u2190 Swipe left for Habits Grid'),
          textAlign: TextAlign.center,
          style: AppTypography.mono.copyWith(
            fontSize: 10,
            color: AppColors.tertiaryLabel,
          ),
        ),
      ),
    );
  }

  // --- Goals tab -----------------------------------------------------------

  Widget _goalsTab() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 70, 20, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
            child: Text(
              isFr ? 'Habitudes' : 'Habits',
              style: AppTypography.largeTitle.copyWith(
                fontSize: 52,
                height: 1,
                color: AppColors.label,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
          ),
          if (_goalCreated < 0.5) _firstGoalCta() else _goalCard(),
        ],
      ),
    );
  }

  Widget _firstGoalCta() {
    final pointed = clock.hold(0, 0, 1, 0.24);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 24, 8, 24),
      child: Stack(
        alignment: Alignment.center,
        children: [
          DemoSpotlight(
            strength: pointed,
            radius: 28,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
              decoration: BoxDecoration(
                color: AppColors.cardBackgroundStrong.withValues(alpha: 0.55),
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
                  // Flexible only as a guard against an extreme font metric; the
                  // real face never comes close to wrapping here.
                  Flexible(
                    child: Text(
                      isFr
                          ? 'Crée ton premier objectif'
                          : 'Create your first goal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.label,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          DemoPointer(progress: clock.slice(1, 0, 0.22), size: 140),
        ],
      ),
    );
  }

  Widget _goalCard() {
    final hasHabit = _habitCreated > 0.5;
    final arrive = Curves.easeOutCubic.transform(_goalCreated);
    return Opacity(
      opacity: arrive,
      child: Transform.translate(
        offset: Offset(0, 16 * (1 - arrive)),
        child: GlassCard(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          borderRadius: 24,
          border: Border.all(
            color: AppColors.glassBorder.withValues(alpha: 0.30),
            width: 0.5,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: AppColors.secondaryLabel.withValues(alpha: 0.18),
                    ),
                    child: Icon(
                      goalIconData('dumbbell'),
                      size: 20,
                      color: AppColors.label,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _goalName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.headline.copyWith(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: AppColors.label,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isFr ? (hasHabit ? '1 habitude' : '0 habitude') : (hasHabit ? '1 habit' : '0 habit'),
                          style: AppTypography.caption1.copyWith(
                            fontSize: 12,
                            color: AppColors.tertiaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              // The habit slides in under its goal once created.
              ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: _habitCreated,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Opacity(
                      opacity: _habitCreated,
                      // Frame it where it lands: the lesson is that the habit
                      // files itself *under* its goal.
                      child: DemoSpotlight(
                        strength: clock.slice(5, 0.55, 0.8),
                        radius: 16,
                        child: _habitTile(),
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

  Widget _habitTile() {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      borderRadius: 16,
      child: Row(
        children: [
          Icon(CupertinoIcons.circle, size: 22, color: AppColors.tertiaryLabel),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              _habitName.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.mono.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.label,
              ),
            ),
          ),
          Text(
            isFr ? 'QUOTIDIEN' : 'DAILY',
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

  // --- create_goal_sheet.dart ----------------------------------------------

  // --- Grid tab (habits_screen.dart `_GridTab`) ----------------------------

  /// What one cell of the week says. Mirrors `_DayCell`'s four states, plus
  /// the "·" the row draws for a day the habit isn't scheduled on.
  static const int _done = 2;
  static const int _missed = 1;
  static const int _today = 0;
  static const int _later = -1;
  static const int _off = -2;

  /// Four habits and a scored week — the grid as it looks once it is actually
  /// being used.
  ///
  /// A single row would have shown the layout and taught nothing: the whole
  /// point of this screen is reading several habits against each other across
  /// the week. That is also why phase 6 says "a few weeks in" instead of
  /// pretending the account created two phases ago already looks like this.
  ///
  /// Monday–Wednesday are past, Thursday is today, the rest is still to come.
  /// The last row is scheduled Mon/Wed/Fri only, so the "·" state shows too.
  static const List<List<int>> _week = [
    [_done, _done, _done, _today, _later, _later, _later],
    [_done, _missed, _done, _today, _later, _later, _later],
    [_done, _done, _missed, _today, _later, _later, _later],
    [_done, _off, _done, _off, _later, _off, _off],
  ];

  List<String> get _gridHabits => isFr
      ? [_habitName, 'Lecture 20 min', 'Méditation', 'Pas de sucre']
      : [_habitName, 'Read 20 min', 'Meditate', 'No sugar'];

  Widget _gridTab() {
    final dayLabels = isFr
        ? const ['L', 'M', 'M', 'J', 'V', 'S', 'D']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return SizedBox(
      width: _kCanvasWidth,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 70, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
              child: Text(
                isFr ? 'Habitudes' : 'Habits',
                style: AppTypography.largeTitle.copyWith(
                  fontSize: 52,
                  height: 1,
                  color: AppColors.label,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                ),
              ),
            ),
            GlassCard(
              padding: const EdgeInsets.all(12),
              borderRadius: 18,
              child: Column(
                children: [
                  Row(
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
                      for (final label in dayLabels)
                        SizedBox(
                          width: 32,
                          child: Center(
                            child: Text(
                              label,
                              style: AppTypography.mono.copyWith(
                                fontSize: 9,
                                color: AppColors.tertiaryLabel,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (var row = 0; row < _week.length; row++)
                    _gridRow(_gridHabits[row], _week[row]),
                ],
              ),
            ),
            const SizedBox(height: 28),
            _weekScoreCard(),
          ],
        ),
      ),
    );
  }

  Widget _gridRow(String title, List<int> days) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.mono.copyWith(
                fontSize: 11,
                color: AppColors.secondaryLabel,
              ),
            ),
          ),
          for (final state in days)
            SizedBox(width: 32, child: Center(child: _dayCell(state))),
        ],
      ),
    );
  }

  Widget _dayCell(int state) {
    switch (state) {
      case _done:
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
      case _missed:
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
      case _today:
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
      case _off:
        return Text(
          '\u00b7',
          style: AppTypography.mono.copyWith(
            fontSize: 10,
            color: AppColors.quaternaryLabel,
          ),
        );
      default:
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

  /// 9 of the 14 days that had come due — the count the rows above actually
  /// draw, not a decorative number.
  Widget _weekScoreCard() {
    const score = 64;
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
                    isFr ? '3 mars \u2014 9 mars' : 'Mar 3 \u2014 Mar 9',
                    style: AppTypography.mono.copyWith(
                      fontSize: 8,
                      color: AppColors.tertiaryLabel,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isFr ? 'Score de la semaine' : 'Week Score',
                    style: AppTypography.mono.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.9,
                      color: AppColors.secondaryLabel,
                    ),
                  ),
                ],
              ),
              Text(
                '$score%',
                style: AppTypography.mono.copyWith(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  color: AppColors.success.withValues(alpha: 0.86),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Two boxes rather than the real screen's LinearProgressIndicator:
          // that one is a Material widget, and this file is Cupertino-only.
          // Same 5pt bar, same 3pt radius, same colours.
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 5,
              child: Row(
                children: [
                  Expanded(
                    flex: score,
                    child: ColoredBox(
                      color: AppColors.success.withValues(alpha: 0.86),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Expanded(
                    flex: 100 - score,
                    child: ColoredBox(
                      color: AppColors.surface,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '9 / 14',
                style: AppTypography.mono.copyWith(
                  fontSize: 9,
                  color: AppColors.tertiaryLabel,
                ),
              ),
              Text(
                isFr ? 'OBJECTIF 90 %' : 'TARGET 90%',
                style: AppTypography.mono.copyWith(
                  fontSize: 9,
                  color: AppColors.tertiaryLabel,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _createGoalSheet() {
    final shown = (clock.at(1) - clock.slice(3, 0, 0.4)).clamp(0.0, 1.0);
    if (shown <= 0.001) return const SizedBox.shrink();

    final typed = clock.slice(2, 0.08, 0.56);
    final shownName = _goalName.substring(
      0,
      (_goalName.length * typed).round().clamp(0, _goalName.length),
    );
    final iconPicked = clock.slice(2, 0.66, 1) > 0.5;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: FractionalTranslation(
        translation: Offset(0, 1 - Curves.easeOutCubic.transform(shown)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.background.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: AppColors.border.withValues(alpha: 0.30),
                width: 0.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: CupertinoColors.black.withValues(alpha: 0.45),
                  blurRadius: 30,
                  offset: const Offset(0, -8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isFr ? 'Créer un objectif' : 'Create Goal',
                  style: AppTypography.title2.copyWith(
                    fontSize: 18,
                    color: AppColors.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                // The ring hands off from the CTA to the field it opened, and
                // stays for the whole time the name is being typed.
                DemoSpotlight(
                  strength: clock.hold(1, 0.28, 2, 0.58),
                  radius: 14,
                  child: _inputField(
                    shownName.isEmpty ? (isFr ? 'Nom de l\'objectif (requis)' : 'Goal name (required)') : shownName,
                    placeholder: shownName.isEmpty,
                    caret: typed > 0 && typed < 1,
                  ),
                ),
                const SizedBox(height: 12),
                _inputField(
                  isFr ? 'Précision (optionnelle)' : 'Small precision (optional)',
                  placeholder: true,
                  lines: 2,
                ),
                const SizedBox(height: 16),
                Text(
                  isFr ? 'Icône (optionnelle)' : 'Icon (optional)',
                  style: AppTypography.overline.copyWith(
                    fontSize: 12,
                    letterSpacing: 2,
                    color: AppColors.secondaryLabel.withValues(alpha: 0.6),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final name in const [
                      'target',
                      'briefcase',
                      'bolt',
                      'book',
                      'heart',
                      'dumbbell',
                      'chart',
                      'star',
                    ])
                      _goalIconTile(
                        name,
                        selected: iconPicked
                            ? name == 'dumbbell'
                            : name == 'target',
                        tap: name == 'dumbbell'
                            ? clock.slice(2, 0.66, 0.86)
                            : 0,
                        // Circled a beat before it is picked: out of eight
                        // identical tiles, the ring is the only thing that
                        // says which one the finger is going to.
                        pointed: name == 'dumbbell'
                            ? clock.hold(2, 0.60, 2, 0.90)
                            : 0,
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(child: _sheetAction(isFr ? 'Annuler' : 'Cancel', dark: true)),
                    const SizedBox(width: 10),
                    Expanded(
                      // Circled once the goal has a name and an icon, released
                      // once it is pressed — the same order the To-do sheet
                      // uses, so the two feel like one app.
                      child: DemoSpotlight(
                        strength: clock.hold(2, 0.90, 3, 0.24),
                        radius: 16,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            _sheetAction(isFr ? 'Créer' : 'Create'),
                            DemoPointer(
                              progress: clock.slice(3, 0, 0.22),
                              size: 80,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _goalIconTile(
    String name, {
    required bool selected,
    required double tap,
    double pointed = 0,
  }) {
    return DemoSpotlight(
      strength: pointed,
      radius: 14,
      inflate: const EdgeInsets.all(4),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: selected
                  ? AppColors.white.withValues(alpha: 0.1)
                  : AppColors.white.withValues(alpha: 0.04),
              border: Border.all(
                color: selected
                    ? AppColors.selectionOutline
                    : AppColors.white.withValues(alpha: 0.08),
                width: 1,
              ),
            ),
            child: Icon(
              goalIconData(name),
              size: 30,
              color: selected ? AppColors.accentIcon : AppColors.secondaryLabel,
            ),
          ),
          DemoPointer(progress: tap, size: 62),
        ],
      ),
    );
  }

  // --- add_habit_sheet.dart ------------------------------------------------

  Widget _addHabitSheet() {
    final shown = (clock.at(4) - clock.slice(5, 0, 0.4)).clamp(0.0, 1.0);
    if (shown <= 0.001) return const SizedBox.shrink();

    final typed = clock.slice(4, 0.34, 0.82);
    final shownName = _habitName.substring(
      0,
      (_habitName.length * typed).round().clamp(0, _habitName.length),
    );
    final days = isFr
        ? const ['L', 'M', 'M', 'J', 'V', 'S', 'D']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: FractionalTranslation(
        translation: Offset(0, 1 - Curves.easeOutCubic.transform(shown)),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.96),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            border: Border(
              top: BorderSide(
                color: AppColors.border.withValues(alpha: 0.30),
                width: 0.5,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: CupertinoColors.black.withValues(alpha: 0.45),
                blurRadius: 30,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                isFr ? 'Créer une habitude' : 'Create Habit',
                style: AppTypography.mono.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppColors.label,
                ),
              ),
              const SizedBox(height: 16),
              _habitSectionLabel(isFr ? 'Objectif' : 'Goal'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentSurfaceSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.selectionOutline),
                    ),
                    child: Text(
                      _goalName,
                      style: AppTypography.caption1.copyWith(
                        fontSize: 12,
                        color: AppColors.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              DemoSpotlight(
                strength: clock.hold(4, 0.26, 4, 0.84),
                radius: 14,
                child: _inputField(
                  shownName.isEmpty
                      ? (isFr
                            ? 'Nom de l\'habitude (requis)'
                            : 'Habit name (required)')
                      : shownName,
                  placeholder: shownName.isEmpty,
                  caret: typed > 0 && typed < 1,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                isFr ? 'Fréquence' : 'Schedule',
                style: AppTypography.overline.copyWith(
                  fontSize: 12,
                  letterSpacing: 2,
                  color: AppColors.secondaryLabel.withValues(alpha: 0.6),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              // How often the habit runs is the one decision this sheet asks
              // for — so it is circled while the days are picked.
              DemoSpotlight(
                strength: clock.hold(4, 0.84, 4, 0.96),
                radius: 16,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.inputBackground,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.inputBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              color: AppColors.accentSurfaceStrong,
                              border: Border.all(
                                color: AppColors.selectionOutline,
                                width: 1,
                              ),
                            ),
                            child: Icon(
                              CupertinoIcons.checkmark,
                              size: 13,
                              color: AppColors.onAccent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            isFr ? 'Quotidien' : 'Daily',
                            style: AppTypography.body.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.label,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final d in days)
                            Opacity(
                              opacity: 0.45,
                              child: Container(
                                width: 34,
                                height: 34,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: AppColors.cardBackgroundStrong,
                                  border: Border.all(
                                    color: AppColors.inputBorder,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  d,
                                  style: AppTypography.caption1.copyWith(
                                    fontSize: 12,
                                    color: AppColors.secondaryLabel,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _sheetAction(
                      isFr ? 'Annuler' : 'Cancel',
                      dark: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DemoSpotlight(
                      strength: clock.hold(4, 0.96, 5, 0.24),
                      radius: 16,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          _sheetAction(isFr ? 'Créer' : 'Create'),
                          DemoPointer(
                            progress: clock.slice(5, 0, 0.22),
                            size: 80,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _habitSectionLabel(String label) => Text(
    label,
    style: AppTypography.body.copyWith(
      fontSize: 12,
      color: AppColors.secondaryLabel.withValues(alpha: 0.7),
      letterSpacing: 2,
      fontWeight: FontWeight.w700,
    ),
  );

  // --- shared bits ---------------------------------------------------------

  Widget _inputField(
    String text, {
    required bool placeholder,
    bool caret = false,
    int lines = 1,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.inputBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.inputBorder),
      ),
      child: SizedBox(
        height: lines == 1 ? 20 : 42,
        child: Align(
          alignment: Alignment.topLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: text),
                if (caret)
                  TextSpan(
                    text: '|',
                    style: TextStyle(color: AppColors.primaryOrange),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.body.copyWith(
              fontSize: 15,
              color: placeholder ? AppColors.tertiaryLabel : AppColors.label,
            ),
          ),
        ),
      ),
    );
  }

  Widget _sheetAction(String label, {bool dark = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dark
            ? AppColors.backgroundLight.withValues(alpha: 0.6)
            : AppColors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        style: AppTypography.mono.copyWith(
          fontSize: 14,
          color: dark ? AppColors.label : AppColors.black,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SCHEDULE — the real daily calendar, and the real add-event sheet.
//
//   0  the day, hour by hour, with what is already booked
//   1  the "+" opens the create sheet
//   2  the title types itself, an event type is picked
//   3  the duration steps up in 15-minute increments
//   4  "Create" — the sheet drops, the block lands on its hour
//   5  the day is written
// ---------------------------------------------------------------------------

class ScheduleDemo extends StatelessWidget {
  final bool isFr;
  const ScheduleDemo({super.key, required this.isFr});

  @override
  Widget build(BuildContext context) {
    return DemoStage(
      phaseCount: 6,
      phaseWeights: demoPhaseWeights(
        lines: [
          isFr ? 'Ta journée, heure par heure.' : 'Your day, hour by hour.',
          null,
          isFr ? 'Tes types, tes couleurs.' : 'Your types, your colours.',
          null,
          null,
          null,
        ],
        gestureEnds: const [0, 1, 1, 1, 1, 0.95],
      ),
      lines: isFr
          ? const {
              0: 'Ta journée, heure par heure.',
              2: 'Tes types, tes couleurs.',
            }
          : const {
              0: 'Your day, hour by hour.',
              2: 'Your types, your colours.',
            },
      replayLabel: isFr ? 'Revoir' : 'Watch again',
      builder: (clock) => _ScheduleScreen(clock: clock, isFr: isFr),
    );
  }
}

/// A faithful replay of `features/calendar/calendar_screen.dart` (daily view)
/// with `features/calendar/add_event_sheet.dart` sliding over it.
class _ScheduleScreen extends StatelessWidget {
  final DemoClock clock;
  final bool isFr;

  const _ScheduleScreen({required this.clock, required this.isFr});

  static const Color _deepWork = Color(0xFF4C7DFF);
  static const Color _meeting = Color(0xFFE0764A);

  /// Hours drawn in the visible scroll window.
  static const List<int> _hours = [8, 9, 10, 11, 12, 13, 14];

  String get _dayLabel => isFr ? 'Jeudi, 5 mars' : 'Thursday, Mar 5';
  String get _newTitle => isFr ? 'Deep work — refonte' : 'Deep work — redesign';

  /// The event-types screen is pushed on phase 1 and leaves on phase 4.
  double get _typesPush =>
      (clock.at(1) - clock.slice(4, 0, 0.45)).clamp(0.0, 1.0);

  /// The type created in the demo exists from phase 3 on — the add-event sheet
  /// then offers it like any other.
  bool get _hasNewType => clock.slice(3, 0.35, 1) > 0.5;

  @override
  Widget build(BuildContext context) {
    final push = Curves.easeOutCubic.transform(_typesPush);

    return ClipRect(
      child: Stack(
        children: [
          Transform.translate(
            offset: Offset(-_kCanvasWidth / 3 * push, 0),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: Column(
                children: [
                  _topHeader(),
                  const SizedBox(height: AppSpacing.md),
                  _controlsRow(),
                  const SizedBox(height: AppSpacing.md),
                  Expanded(child: _dailyView()),
                  const SizedBox(height: 8),
                  Text(
                    isFr
                        ? 'Balaie à droite : stats et analyses →'
                        : 'Swipe right for stats & insights →',
                    style: AppTypography.mono.copyWith(
                      fontSize: 10,
                      color: AppColors.tertiaryLabel,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (push > 0.001)
            Transform.translate(
              offset: Offset(_kCanvasWidth * (1 - push), 0),
              child: ColoredBox(
                color: AppColors.background,
                child: _eventTypesScreen(),
              ),
            ),
          _addEventSheet(),
        ],
      ),
    );
  }

  // --- event_types_screen.dart ---------------------------------------------

  /// A faithful replay of `features/legacy/event_types_screen.dart`: the white
  /// "Add Event Type" pill, the form with its 4×2 colour grid, and the list.
  Widget _eventTypesScreen() {
    final formShown = (clock.at(2) - clock.slice(3, 0, 0.35)).clamp(0.0, 1.0);
    final typed = clock.slice(2, 0.2, 0.62);
    final name = isFr ? 'Deep work' : 'Deep work';
    final shownName = name.substring(
      0,
      (name.length * typed).round().clamp(0, name.length),
    );
    final colourPicked = clock.slice(2, 0.72, 1) > 0.5;

    return SizedBox(
      width: _kCanvasWidth,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          maxHeight: double.infinity,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _typesHeader(),
                const SizedBox(height: 12),
                DemoSpotlight(
                  strength: clock.hold(1, 0.5, 2, 0.24),
                  radius: 30,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      _addTypeButton(),
                      DemoPointer(progress: clock.slice(2, 0, 0.22), size: 120),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: formShown,
                    child: Opacity(
                      opacity: formShown,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _typeFormCard(shownName, typed, colourPicked),
                      ),
                    ),
                  ),
                ),
                if (_hasNewType)
                  _typeRow(name, _deepWork, clock.slice(3, 0.35, 1)),
                _typeRow(isFr ? 'Réunion' : 'Meeting', _meeting, 1),
                _typeRow('Sport', AppColors.success, 1),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _typesHeader() {
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          Icon(
            CupertinoIcons.arrow_left,
            color: AppColors.secondaryLabel,
            size: 18,
          ),
          const SizedBox(width: 6),
          Text(
            isFr ? 'Retour' : 'Back',
            style: AppTypography.mono.copyWith(
              fontSize: 15,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _addTypeButton() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        color: CupertinoColors.white.withValues(alpha: 0.92),
        border: Border.all(
          color: CupertinoColors.white.withValues(alpha: 0.95),
          width: 1.1,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            CupertinoIcons.add,
            size: 28,
            color: CupertinoColors.black,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              isFr ? 'Nouveau type' : 'Add Event Type',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.mono.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: CupertinoColors.black,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The eight colours of the real screen, in the real order.
  static const List<Color> _typeColours = [
    Color(0xFF93C5FD),
    Color(0xFF86EFAC),
    Color(0xFFC4B5FD),
    Color(0xFFF9A8D4),
    Color(0xFFFCD34D),
    Color(0xFFFCA5A5),
    Color(0xFFFDE68A),
    Color(0xFF99F6E4),
  ];

  /// Index 2 (purple) is the one the demo picks.
  static const int _pickedColourIndex = 2;

  Widget _typeFormCard(String shownName, double typed, bool colourPicked) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 22,
      border: Border.all(color: AppColors.glassBorder, width: 0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isFr ? 'Nom du type' : 'Type Name',
            style: AppTypography.mono.copyWith(
              fontSize: 13,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          DemoSpotlight(
            strength: clock.hold(2, 0.14, 2, 0.64),
            radius: 14,
            child: _glassField(
              shownName.isEmpty ? (isFr ? 'ex. : Travail, Sport, Perso' : 'e.g., Work, Sport, Personal') : shownName,
              placeholder: shownName.isEmpty,
              caret: typed > 0 && typed < 1,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            isFr ? 'Couleur' : 'Color',
            style: AppTypography.mono.copyWith(
              fontSize: 13,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          DemoSpotlight(
            strength: clock.hold(2, 0.66, 2, 0.90),
            radius: 16,
            child: _colourGrid(colourPicked),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _sheetButton(isFr ? 'Annuler' : 'Cancel', primary: false)),
              const SizedBox(width: 10),
              Expanded(
                child: DemoSpotlight(
                  strength: clock.hold(2, 0.90, 3, 0.24),
                  radius: 16,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      _sheetButton(isFr ? 'Ajouter' : 'Add', primary: true),
                      DemoPointer(progress: clock.slice(3, 0, 0.22), size: 80),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _colourGrid(bool picked) {
    // The real grid is 4 across with square cells and 8pt gaps.
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = (constraints.maxWidth - 24) / 4;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _typeColours.length; i++)
              SizedBox(
                width: cell,
                height: cell,
                child: _colourCell(
                  _typeColours[i],
                  picked ? i == _pickedColourIndex : i == 0,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _colourCell(Color colour, bool selected) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: AppColors.backgroundLight.withValues(alpha: 0.68),
        border: Border.all(
          color: selected
              ? colour.withValues(alpha: 0.95)
              : AppColors.glassBorder.withValues(alpha: 0.45),
          width: selected ? 1.4 : 0.7,
        ),
      ),
      child: Center(
        child: Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: colour.withValues(alpha: selected ? 0.95 : 0.62),
          ),
        ),
      ),
    );
  }

  Widget _typeRow(String name, Color colour, double appear) {
    if (appear <= 0.01) return const SizedBox.shrink();
    return Opacity(
      opacity: appear,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          decoration: BoxDecoration(
            color: AppColors.cardBackgroundStrong.withValues(alpha: 0.40),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.border.withValues(alpha: 0.30),
              width: 0.5,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colour,
                  boxShadow: [
                    BoxShadow(
                      color: colour.withValues(alpha: 0.45),
                      blurRadius: 8,
                      spreadRadius: -2,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.label,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- screen chrome -------------------------------------------------------

  Widget _topHeader() {
    return SizedBox(
      height: 44,
      child: Stack(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: 8),
                Icon(
                  CupertinoIcons.arrow_left,
                  color: AppColors.secondaryLabel,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  isFr ? 'Accueil' : 'Home',
                  style: AppTypography.callout.copyWith(
                    fontSize: 15,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.center,
            child: Text(
              isFr ? 'Planning' : 'Schedule',
              style: AppTypography.callout.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.secondaryLabel.withValues(alpha: 0.72),
                letterSpacing: 1,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: AppColors.backgroundLight.withValues(alpha: 0.72),
                border: Border.all(color: AppColors.glassBorder, width: 0.8),
              ),
              child: Text(
                'Types',
                style: AppTypography.mono.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.label,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controlsRow() {
    return Row(
      children: [
        _squareControl(CupertinoIcons.chevron_left, 50),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            _dayLabel,
            textAlign: TextAlign.center,
            style: AppTypography.title3.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
              color: AppColors.label,
            ),
          ),
        ),
        const SizedBox(width: 10),
        _squareControl(CupertinoIcons.chevron_right, 50),
        const SizedBox(width: 10),
        _squareControl(
          CupertinoIcons.add,
          56,
          tap: clock.slice(4, 0.5, 0.7),
          // Circled for the whole of phase 4, released once the tap lands.
          pointed: (clock.at(4) - clock.slice(4, 0.72, 0.92)).clamp(0.0, 1.0),
        ),
      ],
    );
  }

  Widget _squareControl(
    IconData icon,
    double size, {
    double tap = 0,
    double pointed = 0,
  }) {
    return DemoSpotlight(
      strength: pointed,
      radius: 14,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppColors.topBarControlBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.topBarControlBorder, width: 1),
          boxShadow: [
            BoxShadow(
              color: AppColors.glassShadow.withValues(
                alpha: AppColors.isDark ? 0.12 : 0.08,
              ),
              blurRadius: AppColors.isDark ? 12 : 10,
              offset: Offset(0, AppColors.isDark ? 5 : 4),
              spreadRadius: -8,
            ),
          ],
        ),
        alignment: Alignment.center,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              icon,
              color: AppColors.label.withValues(alpha: 0.8),
              size: size <= 40 ? 20 : 24,
            ),
            DemoPointer(progress: tap, size: 72),
          ],
        ),
      ),
    );
  }

  // --- daily view ----------------------------------------------------------

  Widget _dailyView() {
    final landed = clock.slice(5, 0.55, 1);

    return GlassCard(
      padding: EdgeInsets.zero,
      borderRadius: 22,
      border: Border.all(
        color: AppColors.glassBorder.withValues(alpha: 0.68),
        width: 0.9,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _dayLabel,
                style: AppTypography.mono.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: AppColors.label,
                ),
              ),
            ),
          ),
          Container(
            height: 0.6,
            color: AppColors.glassBorder.withValues(alpha: 0.5),
          ),
          // The real view is a 24-hour scroller; this is the window a user is
          // actually looking at, clipped the same way.
          Expanded(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [for (final h in _hours) _hourRow(h, landed)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hourRow(int hour, double landed) {
    final isMeeting = hour == 9;
    final isNew = hour == 11;
    final newVisible = isNew ? landed : 0.0;
    final hasEvents = isMeeting || newVisible > 0.02;

    return Container(
      constraints: const BoxConstraints(minHeight: 74),
      decoration: BoxDecoration(
        color: hasEvents
            ? AppColors.backgroundLight.withValues(
                alpha: 0.26 * (isMeeting ? 1 : newVisible),
              )
            : null,
        border: Border(
          bottom: BorderSide(
            color: AppColors.glassBorder.withValues(alpha: 0.32),
            width: 0.5,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 74,
            child: Padding(
              padding: const EdgeInsets.only(top: 12, right: 10),
              child: Text(
                "${hour.toString().padLeft(2, '0')}:00",
                textAlign: TextAlign.right,
                style: AppTypography.mono.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.tertiaryLabel,
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isMeeting)
                    _eventBlock(
                      isFr ? 'Point équipe' : 'Team sync',
                      '09:00 • 30min',
                      _meeting,
                      1,
                    )
                  else if (newVisible > 0.02)
                    DemoSpotlight(
                      strength: clock.slice(5, 0.7, 0.95),
                      radius: 10,
                      inflate: const EdgeInsets.all(4),
                      child: _eventBlock(
                        _newTitle,
                        '11:00 • 90min',
                        _deepWork,
                        newVisible,
                      ),
                    )
                  else
                    const SizedBox(height: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _eventBlock(String title, String meta, Color color, double appear) {
    return Opacity(
      opacity: appear,
      child: Transform.translate(
        offset: Offset(0, 10 * (1 - appear)),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: color.withValues(alpha: 0.16),
              border: Border.all(
                color: color.withValues(alpha: 0.65),
                width: 0.7,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.mono.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.label,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  style: AppTypography.mono.copyWith(
                    fontSize: 10,
                    color: AppColors.secondaryLabel,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- add_event_sheet.dart ------------------------------------------------

  Widget _addEventSheet() {
    final shown = (clock.slice(4, 0.55, 1) - clock.slice(5, 0.25, 0.55)).clamp(
      0.0,
      1.0,
    );
    if (shown <= 0.001) return const SizedBox.shrink();

    final typed = clock.slice(4, 0.72, 1);
    final title = _newTitle;
    final shownTitle = title.substring(
      0,
      (title.length * typed).round().clamp(0, title.length),
    );
    final typeChosen = clock.slice(5, 0, 0.18) > 0.5;
    final bumps = clock.slice(5, 0.12, 0.2) > 0.5 ? 1 : 0;
    final plusTap = clock.slice(5, 0.12, 0.2);

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: FractionalTranslation(
        translation: Offset(0, 1 - Curves.easeOutCubic.transform(shown)),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.96),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            border: Border(
              top: BorderSide(
                color: AppColors.glassBorder.withValues(alpha: 0.30),
                width: 0.5,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: CupertinoColors.black.withValues(alpha: 0.45),
                blurRadius: 30,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.tertiaryLabel.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                isFr ? 'Créer un nouvel événement' : 'Create New Event',
                style: AppTypography.largeTitle.copyWith(
                  fontSize: 38,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.9,
                  color: AppColors.label,
                ),
              ),
              const SizedBox(height: 26),
              DemoSpotlight(
                strength: clock.hold(4, 0.66, 5, 0.02, fade: 0.08),
                radius: 14,
                child: _glassField(
                  shownTitle.isEmpty ? (isFr ? 'Titre' : 'Title') : shownTitle,
                  placeholder: shownTitle.isEmpty,
                  caret: typed > 0 && typed < 1,
                ),
              ),
              const SizedBox(height: 10),
              _glassField(isFr ? 'Description (facultatif)' : 'Description (Optional)', placeholder: true),
              const SizedBox(height: 14),
              _sectionLabel(isFr ? 'Type d\'événement' : 'Event Type'),
              const SizedBox(height: 8),
              // Wrap, like the real sheet — chip widths depend on the type
              // names, so they must be allowed to fall to a second line.
              DemoSpotlight(
                strength: clock.hold(4, 0.94, 5, 0.12, fade: 0.06),
                radius: 14,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _typeChip(isFr ? 'Travail profond' : 'Deep Work', _deepWork, typeChosen),
                    _typeChip(isFr ? 'Réunion' : 'Meeting', _meeting, false),
                    _typeChip('Sport', AppColors.success, false),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // No ring here on purpose: the date and time are never touched in
              // this demo. They used to carry one anyway — right through the
              // two taps that land elsewhere — which is how the sheet ended up
              // pointing at one control while the finger pressed another.
              Row(
                children: [
                  Expanded(
                    child: _labelledPicker(
                      'Date',
                      isFr ? '5 mars 2026' : 'Mar 5, 2026',
                      CupertinoIcons.calendar,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _labelledPicker(
                      isFr ? 'Heure' : 'Time',
                      '11:00',
                      CupertinoIcons.clock,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _sectionLabel(isFr ? 'Durée (minutes)' : 'Duration (minutes)'),
              const SizedBox(height: 8),
              DemoSpotlight(
                strength: clock.hold(5, 0.06, 5, 0.24, fade: 0.06),
                radius: 16,
                child: _durationCard(60 + 15 * bumps, plusTap),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(child: _sheetButton(isFr ? 'Annuler' : 'Cancel', primary: false)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DemoSpotlight(
                      strength: clock.hold(5, 0.24, 5, 0.46, fade: 0.06),
                      radius: 16,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          _sheetButton(isFr ? 'Créer' : 'Create', primary: true),
                          DemoPointer(
                            progress: clock.slice(5, 0.25, 0.45),
                            size: 80,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) => Text(
    label,
    style: AppTypography.body.copyWith(
      fontSize: 12,
      color: AppColors.secondaryLabel.withValues(alpha: 0.7),
      letterSpacing: 2,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _glassField(
    String text, {
    required bool placeholder,
    bool caret = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.inputGlassGradient,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.border.withValues(alpha: 0.88),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.glassShadow.withValues(alpha: 0.14),
            blurRadius: 16,
            offset: const Offset(0, 8),
            spreadRadius: -10,
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: text),
            if (caret)
              TextSpan(
                text: '|',
                style: TextStyle(color: AppColors.primaryOrange),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.callout.copyWith(
          color: placeholder ? AppColors.tertiaryLabel : AppColors.label,
        ),
      ),
    );
  }

  Widget _typeChip(String name, Color color, bool selected) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: color.withValues(alpha: selected ? 0.28 : 0.13),
        border: Border.all(
          color: color.withValues(alpha: selected ? 0.9 : 0.45),
          width: selected ? 1.2 : 0.7,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 7),
          Text(
            name,
            style: AppTypography.mono.copyWith(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppColors.label,
            ),
          ),
        ],
      ),
    );
  }

  Widget _labelledPicker(String label, String value, IconData icon) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel(label),
        const SizedBox(height: 8),
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          borderRadius: 12,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Flexible only so the widest-possible font can't blow the row
              // out; with the app's real mono face this never truncates.
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.mono.copyWith(fontSize: 12),
                ),
              ),
              Icon(icon, size: 14, color: AppColors.primaryOrange),
            ],
          ),
        ),
      ],
    );
  }

  Widget _durationCard(int minutes, double plusTap) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      borderRadius: 12,
      child: Row(
        children: [
          _durationButton(CupertinoIcons.minus, 0),
          const Spacer(),
          Column(
            children: [
              Text(
                '$minutes',
                style: AppTypography.mono.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppColors.label,
                ),
              ),
              Text(
                'MIN',
                style: AppTypography.mono.copyWith(
                  fontSize: 9,
                  color: AppColors.tertiaryLabel,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const Spacer(),
          _durationButton(CupertinoIcons.add, plusTap),
        ],
      ),
    );
  }

  Widget _durationButton(IconData icon, double tap) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.accentMuted,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 14, color: AppColors.primaryOrange),
        ),
        DemoPointer(progress: tap, size: 46),
      ],
    );
  }

  Widget _sheetButton(String label, {required bool primary}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: primary
            ? CupertinoColors.white
            : AppColors.backgroundLight.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: AppTypography.mono.copyWith(
          fontSize: 13,
          color: primary ? CupertinoColors.black : AppColors.label,
          fontWeight: primary ? FontWeight.w900 : FontWeight.w700,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SCREEN TIME — the module's own screen first, then blocking, then a limit.
//
// Blocking apps is one of three things this module does, so the demo starts on
// `screen_time_manager_screen.dart` — the screen the user actually lands on —
// and navigates into `screen_time_screen.dart` from there.
//
//   0  the module's screen
//   1  a tap on "Block Apps And Sites" pushes the blocking list in
//   2  the blocking list at rest
//   3  a tap on a row opens the manage sheet
//   4  the slider gives that app a daily budget
//   5  "Save daily limit" — the sheet drops
//   6  the row now carries its limit
// ---------------------------------------------------------------------------

class ScreenTimeDemo extends StatelessWidget {
  final bool isFr;
  const ScreenTimeDemo({super.key, required this.isFr});

  @override
  Widget build(BuildContext context) {
    return DemoStage(
      phaseCount: 7,
      phaseWeights: demoPhaseWeights(
        lines: [
          isFr ? 'Apps et sites bloqués.' : 'Blocked apps and sites.',
          null,
          null,
          null,
          isFr ? 'Ou un temps limite par jour.' : 'Or a daily budget.',
          null,
          null,
        ],
        gestureEnds: const [0, 1, 0.8, 1, 0.78, 1, 0.45],
      ),
      lines: isFr
          ? const {0: 'Apps et sites bloqués.', 4: 'Ou un temps limite par jour.'}
          : const {0: 'Blocked apps and sites.', 4: 'Or a daily budget.'},
      replayLabel: isFr ? 'Revoir' : 'Watch again',
      builder: (clock) => _ScreenTimeScreen(clock: clock, isFr: isFr),
    );
  }
}

/// A faithful replay of `features/legacy/screen_time_screen.dart`
/// (`_modernBlockingScaffold`) with `features/legacy/manage_blocked_item_sheet.dart`
/// sliding over it.
class _ScreenTimeScreen extends StatelessWidget {
  final DemoClock clock;
  final bool isFr;

  const _ScreenTimeScreen({required this.clock, required this.isFr});

  /// The non-linear stops the real slider snaps to.
  static const List<int> _limitStops = [
    0,
    5,
    10,
    15,
    20,
    30,
    45,
    60,
    90,
    120,
    150,
    180,
    210,
    240,
  ];

  /// Index of the 30-minute stop the demo settles on.
  static const int _targetStop = 5;

  @override
  Widget build(BuildContext context) {
    // The blocking screen is pushed on top of the module screen in phase 1 and
    // stays there — the same Cupertino push the app performs.
    final push = Curves.easeOutCubic.transform(clock.at(1));

    // The whole screen sits under the app's own Cupertino theme in production;
    // pin it here so the filled button and the slider keep the right accent
    // wherever the demo is hosted.
    return CupertinoTheme(
      data: CupertinoThemeData(primaryColor: AppColors.accent),
      child: ClipRect(
        child: Stack(
          children: [
            Transform.translate(
              offset: Offset(-_kCanvasWidth / 3 * push, 0),
              child: _managerScreen(),
            ),
            if (push > 0.001)
              Transform.translate(
                offset: Offset(_kCanvasWidth * (1 - push), 0),
                child: ColoredBox(
                  color: AppColors.background,
                  child: Column(
                    children: [
                      _navBar(),
                      Expanded(
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            maxHeight: double.infinity,
                            child: _list(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            _manageSheet(),
          ],
        ),
      ),
    );
  }

  // --- screen_time_manager_screen.dart -------------------------------------

  Widget _managerScreen() {
    // Phase 0 circles the card the walkthrough is about to open, and lets go
    // once the tap has landed in phase 1.
    final pointed = clock.hold(0, 0, 1, 0.26);

    return SizedBox(
      width: _kCanvasWidth,
      child: Stack(
        children: [
          ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: double.infinity,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 64, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        DemoSpotlight(
                          strength: pointed,
                          radius: 28,
                          child: _blockingHero(),
                        ),
                        DemoPointer(
                          progress: clock.slice(1, 0, 0.24),
                          size: 150,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _statsCluster(),
                    const SizedBox(height: 14),
                    _managerAction(
                      icon: CupertinoIcons.person_2_fill,
                      title: isFr ? 'Hors ligne, ensemble' : 'Offline Together',
                      subtitle: isFr ? 'Des sessions sans téléphone, à plusieurs' : 'Shared no-phone sessions',
                      locked: true,
                    ),
                    const SizedBox(height: 10),
                    _managerAction(
                      icon: CupertinoIcons.rosette,
                      title: isFr ? 'Amis et classement' : 'Friends & Leaderboard',
                      subtitle: isFr ? 'Classements mondiaux' : 'Global rankings',
                      locked: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: _managerHeader(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _managerHeader() {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Icon(CupertinoIcons.back, size: 20, color: AppColors.secondaryLabel),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              isFr ? 'Temps d\'écran' : 'Screen Time',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.callout.copyWith(
                fontSize: 16,
                color: AppColors.secondaryLabel,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Spacer(),
          Icon(CupertinoIcons.house, size: 20, color: AppColors.secondaryLabel),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              isFr ? 'Accueil' : 'Home',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.callout.copyWith(
                fontSize: 16,
                color: AppColors.secondaryLabel,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statsCluster() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _metricTile(
                isFr ? 'AUJOURD\'HUI' : 'TODAY',
                '2h 10m',
                isFr ? 'privé, sur l\'appareil' : 'private on-device',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: _metricTile(isFr ? '7 J MOY.' : '7D AVG', '2h 48m', isFr ? '7 derniers jours' : 'last 7 days')),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _smallTile(
                CupertinoIcons.lock_shield_fill,
                AppColors.success,
                isFr ? 'Accès' : 'Access',
                isFr ? 'Approuvé' : 'Approved',
                AppColors.success,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _smallTile(
                CupertinoIcons.star_fill,
                AppColors.rankAccent,
                isFr ? 'Rang' : 'Rank',
                'Bronze',
                AppColors.rankAccent,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _metricTile(String label, String value, String subtitle) {
    return Container(
      constraints: const BoxConstraints(minHeight: 100),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: AppColors.backgroundLight.withValues(alpha: 0.5),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.48),
          width: 0.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.overline.copyWith(
              fontSize: 11,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            style: AppTypography.title3.copyWith(
              fontSize: 30,
              color: AppColors.label,
              fontWeight: FontWeight.w700,
              height: 0.95,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.subhead.copyWith(
              fontSize: 12,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _smallTile(
    IconData icon,
    Color iconColor,
    String label,
    String value,
    Color valueColor,
  ) {
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: AppColors.backgroundLight.withValues(alpha: 0.42),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.38),
          width: 0.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: iconColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.overline.copyWith(
                    fontSize: 11,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: AppTypography.title3.copyWith(
                fontSize: 24,
                color: valueColor,
                fontWeight: FontWeight.w700,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// `screen_time_manager_screen.dart`'s `_blockingHeroCard`, metric for
  /// metric: 26/40/26/44 padding, 28pt radius, 84pt icon circle.
  Widget _blockingHero() {
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 40, 26, 44),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.cardBackgroundStrong.withValues(alpha: 0.98),
            AppColors.background.withValues(alpha: 0.82),
          ],
        ),
        border: Border.all(
          color: AppColors.border.withValues(alpha: 0.40),
          width: 0.5,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.glassShadow.withValues(alpha: 0.42),
            blurRadius: 32,
            offset: const Offset(0, 14),
            spreadRadius: -10,
          ),
          BoxShadow(
            color: AppColors.glassShadow.withValues(alpha: 0.22),
            blurRadius: 8,
            offset: const Offset(0, 4),
            spreadRadius: -4,
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isFr ? 'Bloquer apps\net sites' : 'Block Apps\nAnd Sites',
                  style: AppTypography.largeTitle.copyWith(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    color: AppColors.label,
                    height: 1.02,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isFr
                      ? '2 apps protégées sur cet appareil'
                      : '2 protected on this device',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.subhead.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.secondaryLabel,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.backgroundLight.withValues(alpha: 0.46),
                  AppColors.surface.withValues(alpha: 0.18),
                ],
              ),
              border: Border.all(
                color: AppColors.border.withValues(alpha: 0.32),
                width: 0.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.glassShadow.withValues(alpha: 0.22),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                  spreadRadius: -4,
                ),
              ],
            ),
            child: Icon(
              CupertinoIcons.nosign,
              color: AppColors.secondaryLabel,
              size: 34,
            ),
          ),
        ],
      ),
    );
  }

  Widget _managerAction({
    required IconData icon,
    required String title,
    required String subtitle,
    bool locked = false,
  }) {
    // Mirrors the real row's locked treatment: dimmed a step throughout, and a
    // SOON tag where the chevron would be.
    final muted = locked ? 0.45 : 1.0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: locked
            ? AppColors.cardBase.withValues(alpha: 0.45)
            : AppColors.cardBase,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(
            0xFFFFFFFF,
          ).withValues(alpha: locked ? 0.05 : 0.10),
          width: 0.5,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: const Color(0xFFFFFFFF).withValues(alpha: 0.06 * muted),
              border: Border.all(
                color: const Color(0xFFFFFFFF).withValues(alpha: 0.08 * muted),
                width: 0.5,
              ),
            ),
            child: Icon(
              icon,
              color: AppColors.label.withValues(alpha: 0.92 * muted),
              size: 19,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.headline.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: locked ? AppColors.secondaryLabel : AppColors.label,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.subhead.copyWith(
                    fontSize: 13,
                    color: locked
                        ? AppColors.tertiaryLabel
                        : AppColors.secondaryLabel,
                    fontWeight: FontWeight.w400,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (locked)
            SoonTag(label: isFr ? 'Bientôt' : 'Soon')
          else
            Icon(
              CupertinoIcons.chevron_right,
              color: AppColors.tertiaryLabel.withValues(alpha: 0.75),
              size: 15,
            ),
        ],
      ),
    );
  }

  Widget _navBar() {
    return Container(
      height: 44,
      color: AppColors.background.withValues(alpha: 0.82),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.chevron_left,
            color: AppColors.secondaryLabel,
            size: 22,
          ),
          Expanded(
            child: Center(
              child: Text(
                isFr ? 'Temps d\'écran' : 'Screen Time Control',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.mono.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: AppColors.label,
                ),
              ),
            ),
          ),
          Icon(
            CupertinoIcons.refresh,
            color: AppColors.secondaryLabel,
            size: 22,
          ),
        ],
      ),
    );
  }

  Widget _list() {
    final saved = clock.slice(5, 0.45, 1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(
            isFr ? 'Applis bloquées' : 'Blocked apps',
            withAdd: true,
          ),
          const SizedBox(height: 10),
          // "Block apps and sites" gets circled before it is opened, so the
          // user sees *where* this lives before seeing what is behind it.
          DemoSpotlight(
            strength: clock.hold(0, 0.4, 1, 0.3, fade: 0.6),
            radius: 18,
            inflate: const EdgeInsets.all(5),
            child: _chooseAppsCard(),
          ),
          const SizedBox(height: 10),
          DemoSpotlight(
            // Framed twice: when it's the row to open, and again when it comes
            // back carrying its limit.
            strength:
                clock.hold(2, 0.5, 3, 0.26, fade: 0.3) +
                clock.hold(6, 0.15, 6, 1, fade: 0.3),
            radius: 15,
            inflate: const EdgeInsets.all(4),
            child: _blockedRow(
              'Instagram',
              saved > 0.5 ? '30 min' : (isFr ? 'Toujours' : 'Always'),
              tap: clock.slice(3, 0, 0.24),
              highlight: saved,
            ),
          ),
          const SizedBox(height: 7),
          _blockedRow('TikTok', isFr ? 'Toujours' : 'Always'),
          const SizedBox(height: 36),
          _sectionTitle(
            isFr ? 'Sites bloqués' : 'Blocked websites',
            withAdd: true,
          ),
          const SizedBox(height: 12),
          _adultShieldCard(),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, {required bool withAdd}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.title1.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: AppColors.label,
              letterSpacing: 0,
            ),
          ),
        ),
        if (withAdd)
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              color: AppColors.backgroundLight.withValues(alpha: 0.46),
              border: Border.all(
                color: AppColors.glassBorder.withValues(alpha: 0.6),
                width: 0.5,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              CupertinoIcons.add,
              color: AppColors.secondaryLabel,
              size: 22,
            ),
          ),
      ],
    );
  }

  Widget _chooseAppsCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 28, 18, 28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: AppColors.backgroundLight.withValues(alpha: 0.62),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.72),
          width: 0.6,
        ),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.add_circled,
            size: 22,
            color: AppColors.secondaryLabel,
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Text(
              isFr ? 'Choisir les apps\nà bloquer' : 'Choose apps to\nblock',
              maxLines: 2,
              style: AppTypography.title3.copyWith(
                fontSize: 16,
                height: 1.18,
                fontWeight: FontWeight.w700,
                color: AppColors.label,
                letterSpacing: -0.2,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Icon(
            CupertinoIcons.chevron_right,
            size: 16,
            color: AppColors.secondaryLabel.withValues(alpha: 0.7),
          ),
        ],
      ),
    );
  }

  Widget _blockedRow(
    String title,
    String trailingHint, {
    double tap = 0,
    double highlight = 0,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        color: AppColors.backgroundLight.withValues(alpha: 0.52),
        border: Border.all(
          color: Color.lerp(
            AppColors.glassBorder.withValues(alpha: 0.5),
            AppColors.accent,
            highlight * (1 - highlight) * 4,
          )!,
          width: 0.5,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.22),
            blurRadius: 18,
            offset: const Offset(0, 8),
            spreadRadius: -14,
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.callout.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.label,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                trailingHint,
                style: AppTypography.caption1.copyWith(
                  fontSize: 11,
                  color: AppColors.tertiaryLabel.withValues(alpha: 0.85),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                CupertinoIcons.chevron_right,
                size: 14,
                color: AppColors.tertiaryLabel.withValues(alpha: 0.55),
              ),
            ],
          ),
          DemoPointer(progress: tap, size: 110),
        ],
      ),
    );
  }

  Widget _adultShieldCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: AppColors.backgroundLight.withValues(alpha: 0.52),
        border: Border.all(
          color: AppColors.error.withValues(alpha: 0.22),
          width: 0.5,
        ),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.exclamationmark_shield,
            size: 16,
            color: AppColors.error,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              isFr ? 'Bloqueur de contenus adultes' : 'Porn Blocker',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.title3.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.label,
              ),
            ),
          ),
          const SizedBox(width: 12),
          IgnorePointer(
            child: CupertinoSwitch(
              value: true,
              onChanged: (_) {},
              activeTrackColor: AppColors.error.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );
  }

  // --- manage_blocked_item_sheet.dart --------------------------------------

  Widget _manageSheet() {
    final shown = (clock.at(3) - clock.slice(5, 0, 0.4)).clamp(0.0, 1.0);
    if (shown <= 0.001) return const SizedBox.shrink();

    // The slider walks the non-linear stop list, exactly like the real one.
    final travel = clock.slice(4, 0.18, 0.78);
    final stopIndex = (_targetStop * travel).round();
    final minutes = _limitStops[stopIndex];

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: FractionalTranslation(
        translation: Offset(0, 1 - Curves.easeOutCubic.transform(shown)),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.96),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(
                color: AppColors.glassBorder.withValues(alpha: 0.30),
                width: 0.5,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: CupertinoColors.black.withValues(alpha: 0.45),
                blurRadius: 30,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.glassBorder.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Instagram',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.title2.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.label,
                ),
              ),
              const SizedBox(height: 24),
              _dailyLimitSection(minutes, stopIndex),
              const SizedBox(height: 18),
              _settingsRow(),
              const SizedBox(height: 12),
              Center(
                child: Text(
                  isFr ? 'Fermer' : 'Close',
                  style: AppTypography.callout.copyWith(
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dailyLimitSection(int minutes, int stopIndex) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.backgroundLight.withValues(alpha: 0.40),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.22),
          width: 0.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  minutes == 0 ? (isFr ? 'Toujours bloqué' : 'Always blocked') : '$minutes min',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.title2.copyWith(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: AppColors.label,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (minutes > 0)
                Text(
                  isFr ? '/ jour' : '/ day',
                  style: AppTypography.subhead.copyWith(
                    color: AppColors.tertiaryLabel,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          DemoSpotlight(
            strength: clock.hold(4, 0.1, 4, 0.80, fade: 0.25),
            radius: 12,
            child: SizedBox(
              width: double.infinity,
              child: IgnorePointer(
                child: CupertinoSlider(
                  value: stopIndex.toDouble(),
                  min: 0,
                  max: (_limitStops.length - 1).toDouble(),
                  divisions: _limitStops.length - 1,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                '4 h',
                style: AppTypography.caption1.copyWith(
                  color: AppColors.tertiaryLabel,
                  fontSize: 11,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Stack(
            alignment: Alignment.center,
            children: [
              DemoSpotlight(
                // Circled as soon as the slider has settled on a value: the
                // budget is chosen, this is the button that keeps it.
                strength: clock.hold(4, 0.80, 5, 0.24),
                radius: 8,
                inflate: const EdgeInsets.all(4),
                child: Container(
                  width: double.infinity,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isFr ? 'Enregistrer la limite quotidienne' : 'Save daily limit',
                    style: AppTypography.callout.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.onAccent,
                    ),
                  ),
                ),
              ),
              DemoPointer(progress: clock.slice(5, 0, 0.22), size: 90),
            ],
          ),
        ],
      ),
    );
  }

  Widget _settingsRow() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.backgroundLight.withValues(alpha: 0.40),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.22),
          width: 0.5,
        ),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.delete, size: 16, color: AppColors.error),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              isFr ? 'Retirer de la liste' : 'Remove from list',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.callout.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.label,
              ),
            ),
          ),
          Icon(
            CupertinoIcons.chevron_right,
            size: 14,
            color: AppColors.tertiaryLabel.withValues(alpha: 0.55),
          ),
        ],
      ),
    );
  }
}

/// The halo blink, shared by every [DemoSpotlight] under one [DemoFrame].
///
/// Falls back to a steady 1 outside a frame, so a spotlight used on its own
/// still draws — it just doesn't breathe.
class DemoPulse extends InheritedWidget {
  final double pulse;

  const DemoPulse({super.key, required this.pulse, required super.child});

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DemoPulse>()?.pulse ?? 1.0;

  @override
  bool updateShouldNotify(DemoPulse oldWidget) => oldWidget.pulse != pulse;
}

/// Frames the thing the demo is talking about, the way a person points at a
/// screen: a ring drawn *around* the element, held while it matters.
///
/// Different job from [DemoPointer], which says "someone touched here". This one
/// says "look at this". Used together they read as a hand moving to a control
/// and pressing it.
class DemoSpotlight extends StatelessWidget {
  /// 0 → invisible, 1 → fully drawn.
  final double strength;
  final double radius;
  final EdgeInsets inflate;
  final Widget child;

  const DemoSpotlight({
    super.key,
    required this.strength,
    required this.child,
    this.radius = 16,
    this.inflate = const EdgeInsets.all(6),
  });

  @override
  Widget build(BuildContext context) {
    // The exact ring the first-run checklist blinks on the real screen. Same
    // widget, not a lookalike: what the demo circles and what the checklist
    // circles have to be recognisably the same promise.
    return GuideHalo(
      presence: Curves.easeOutCubic.transform(strength.clamp(0.0, 1.0)),
      pulse: DemoPulse.of(context),
      radius: radius,
      inflate: inflate,
      child: child,
    );
  }
}

/// The pointer the demos move around the screen: it arrives, presses, leaves.
///
/// It replaces a ring that was flashed on the control instead. That ring took
/// its radius from a 0 → 1 → 0 beat, so inside one single tap it grew, shrank
/// and grew again while fading in and out — the zoom-dezoom-zoom the demos kept
/// being accused of. Nothing about a tap moves backwards, so nothing here does
/// either: [progress] only ever runs forward, and each part of the gesture owns
/// its own slice of it.
///
/// It also answers the question the ring never did — *where the finger came
/// from*. A mark that appears on the control says a tap happened; a pointer
/// that travels to the control shows the user the move they have to make.
class DemoPointer extends StatelessWidget {
  /// 0 → 1 across the whole gesture.
  ///
  /// Must come from `clock.slice`, never `clock.beat`: a value that comes back
  /// down makes the cursor retrace its own path and undoes the press.
  final double progress;

  /// Diameter of the press ripple — how big the "landed here" mark reads.
  final double size;

  const DemoPointer({super.key, required this.progress, this.size = 64});

  /// Where the pointer comes in from: below and to the right, the way a hand
  /// reaches across a phone.
  static const Offset _approach = Offset(38, 46);

  /// The gesture, in three parts. Travel is the long one — it is the part that
  /// teaches; the press and the exit only have to land.
  static const double pressAt = 0.46;
  static const double leaveAt = 0.68;

  @override
  Widget build(BuildContext context) {
    // Strictly inside the window: `slice` sits at 1 for the whole rest of the
    // demo, and a pointer left parked on a control it already tapped is worse
    // than no pointer at all.
    if (progress <= 0 || progress >= 1) return const SizedBox.shrink();

    final arrive = Curves.easeOutCubic.transform(
      (progress / pressAt).clamp(0.0, 1.0),
    );
    final press = ((progress - pressAt) / (leaveAt - pressAt)).clamp(0.0, 1.0);
    final leave = Curves.easeInCubic.transform(
      ((progress - leaveAt) / (1 - leaveAt)).clamp(0.0, 1.0),
    );

    // In from the approach, out the same way — so the eye leaves the control by
    // the road it came in on.
    final glide =
        Offset.lerp(_approach, Offset.zero, arrive)! + _approach * leave;
    // The tip has to sit on the control, not the middle of the glyph.
    const tipToCentre = Offset(_cursorWidth / 2, _cursorHeight / 2);

    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            // One expansion, one fade. No second bounce — that was the bug.
            if (press > 0 && press < 1)
              Container(
                width:
                    size * (0.24 + 0.76 * Curves.easeOutCubic.transform(press)),
                height:
                    size * (0.24 + 0.76 * Curves.easeOutCubic.transform(press)),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.label.withValues(alpha: 0.10 * (1 - press)),
                  border: Border.all(
                    color: AppColors.label.withValues(
                      alpha: 0.38 * (1 - press),
                    ),
                    width: 1.4,
                  ),
                ),
              ),
            Transform.translate(
              offset: glide + tipToCentre,
              child: Opacity(
                opacity: (arrive - leave).clamp(0.0, 1.0),
                child: Transform.scale(
                  // Dips as the press lands and comes back up as it releases —
                  // pivoting on the tip, which is the point that must not move.
                  scale: 1 - 0.16 * _dip(press),
                  alignment: Alignment.topLeft,
                  child: const CustomPaint(
                    size: Size(_cursorWidth, _cursorHeight),
                    painter: _CursorPainter(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static double _dip(double press) => press <= 0 || press >= 1
      ? 0
      : Curves.easeOut.transform(1 - (press * 2 - 1).abs());
}

const double _cursorWidth = 15;
const double _cursorHeight = 23;

/// The arrow itself, painted rather than pulled from an icon font: it has to
/// read the same on any background the demos put behind it, and an outlined
/// white arrow is the one pointer shape nobody has to be taught.
class _CursorPainter extends CustomPainter {
  const _CursorPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Classic arrow, in its own 12.6 × 19.4 space, then scaled to fit.
    const points = <Offset>[
      Offset(0, 0),
      Offset(0, 16.6),
      Offset(4.3, 12.7),
      Offset(7.1, 19.4),
      Offset(9.9, 18.1),
      Offset(7.2, 11.7),
      Offset(12.6, 11.3),
    ];
    final scale = size.height / 19.4;
    final path = Path()
      ..moveTo(points.first.dx * scale, points.first.dy * scale);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx * scale, point.dy * scale);
    }
    path.close();

    canvas.drawShadow(path, CupertinoColors.black, 3, false);
    canvas.drawPath(path, Paint()..color = CupertinoColors.white);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = CupertinoColors.black.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(_CursorPainter oldDelegate) => false;
}

/// The narrator's line under a demo — a breathing orb + the typing line.
class _NarratedLine extends StatelessWidget {
  /// Which phase is speaking. Moving to the next phase is a new line; the same
  /// phase re-said in the other language is not — see [TypingNarrator.speechId].
  final int phase;
  final String text;
  const _NarratedLine({required this.phase, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2, right: 10),
          child: NarratorMark(size: 22),
        ),
        Expanded(
          child: TypingNarrator(
            speechId: phase,
            text: text,
            style: AppTypography.footnote.copyWith(
              fontSize: 14,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: AppColors.secondaryLabel,
            ),
          ),
        ),
      ],
    );
  }
}
