import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../components/liquid_button.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../screen_time_manager/screen_time_hub.dart' show durationLabel;
import '../control_center_setup_models.dart';

/// The goal step: how much of the declared time the user wants back.
///
/// One number, set with − and + in quarter hours, the way a goal is set in
/// Apple's Fitness app. It never goes under 15 minutes nor over the time the
/// user said they spend on their phone. Under it, that declared time as a bar,
/// with the part taken back lit, and what it adds up to in a year.
class GoalStep extends StatefulWidget {
  const GoalStep({
    super.key,
    required this.declaredMinutes,
    required this.ready,
    required this.answered,
    required this.onChoose,
    this.onChanged,
  });

  /// The minutes a day the user said they spend: the ceiling of the goal.
  final int declaredMinutes;

  /// The question has been said in full. The control waits for it, as the
  /// intro's answer row does, so nothing is picked over the question.
  final bool ready;

  /// The answer is on its way and the walk is moving on.
  final bool answered;

  /// The minutes a day the user wants back.
  final ValueChanged<int> onChoose;

  /// The minutes on the control as they move, the first value included, so
  /// the aperçu above can show the goal before it is confirmed.
  final ValueChanged<int>? onChanged;

  /// What the control needs under the aperçu, for the step zone's budget: the
  /// control itself (about 232) and some air between it and the aperçu.
  static const double stepHeight = 252;

  @override
  State<GoalStep> createState() => _GoalStepState();
}

class _GoalStepState extends State<GoalStep> {
  static const int _step = 15;
  late int _minutes = _initialMinutes();
  Timer? _repeat;

  @override
  void initState() {
    super.initState();
    // Told after the first frame: the parent rebuilds on it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onChanged?.call(_minutes);
    });
  }

  int get _min => math.min(_step, _max);
  int get _max => math.max(1, widget.declaredMinutes);

  /// A third of the declared time, on the quarter hour: an ambitious goal the
  /// user can still keep, which they then move up or down.
  int _initialMinutes() {
    final third = (widget.declaredMinutes / 3 / _step).round() * _step;
    return third.clamp(_min, _max);
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  void _nudge(int direction) {
    final next = direction > 0
        ? math.min(_max, (_minutes ~/ _step + 1) * _step)
        : math.max(_min, ((_minutes - 1) ~/ _step) * _step);
    if (next == _minutes) {
      _repeat?.cancel();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _minutes = next);
    widget.onChanged?.call(next);
  }

  void _startRepeat(int direction) {
    _repeat?.cancel();
    _repeat = Timer.periodic(
      const Duration(milliseconds: 110),
      (_) => _nudge(direction),
    );
  }

  void _stopRepeat() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final enabled = widget.ready && !widget.answered;
    final remaining = widget.declaredMinutes - _minutes;
    final days = wakingDaysPerYear(_minutes / 60);

    // At the foot of the step, as every step's main button is: the air the
    // budget keeps goes between the aperçu and the figure.
    return Align(
      alignment: Alignment.bottomCenter,
      child: AnimatedOpacity(
        opacity: widget.ready ? 1 : 0,
        duration: const Duration(milliseconds: 280),
        child: IgnorePointer(
          ignoring: !enabled,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _StepButton(
                      icon: CupertinoIcons.minus,
                      label: language.t('l29_goal_less'),
                      enabled: _minutes > _min,
                      onTap: () => _nudge(-1),
                      onHoldStart: () => _startRepeat(-1),
                      onHoldEnd: _stopRepeat,
                    ),
                    Expanded(
                      child: _GoalValue(
                        minutes: _minutes,
                        caption: language.t('l29_goal_caption'),
                      ),
                    ),
                    _StepButton(
                      icon: CupertinoIcons.plus,
                      label: language.t('l29_goal_more'),
                      enabled: _minutes < _max,
                      onTap: () => _nudge(1),
                      onHoldStart: () => _startRepeat(1),
                      onHoldEnd: _stopRepeat,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _ShareBar(fraction: _minutes / _max),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        language
                            .t('l29_goal_remaining')
                            .replaceFirst(
                              '{x}',
                              durationLabel(language, remaining),
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.secondaryLabel,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ),
                    Text(
                      language.t('l29_goal_days').replaceFirst('{n}', '$days'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                        letterSpacing: -0.1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                LiquidButton(
                  label: language.t('l29_goal_confirm'),
                  fullWidth: true,
                  height: 54,
                  onPressed: enabled ? () => widget.onChoose(_minutes) : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The goal, large: hours and minutes in figures, their units smaller.
class _GoalValue extends StatelessWidget {
  const _GoalValue({required this.minutes, required this.caption});

  final int minutes;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    final figure = TextStyle(
      fontSize: 52,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -2,
      color: AppColors.label,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final unit = TextStyle(
      fontSize: 22,
      height: 1,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.4,
      color: AppColors.secondaryLabel,
    );
    final spans = <InlineSpan>[
      // Spaces set in the unit's size, so "1 h 45" keeps an even rhythm.
      if (hours > 0) ...[
        TextSpan(text: '$hours', style: figure),
        TextSpan(text: ' h ', style: unit),
      ],
      if (rest > 0 || hours == 0) ...[
        TextSpan(
          text: hours > 0 ? rest.toString().padLeft(2, '0') : '$rest',
          style: figure,
        ),
        if (hours == 0) TextSpan(text: ' min', style: unit),
      ],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 140),
            transitionBuilder: (child, animation) =>
                FadeTransition(opacity: animation, child: child),
            child: Text.rich(
              TextSpan(children: spans),
              key: ValueKey(minutes),
              textAlign: TextAlign.center,
              maxLines: 1,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: AppColors.secondaryLabel,
            letterSpacing: -0.1,
          ),
        ),
      ],
    );
  }
}

/// The declared time as one bar, with the share taken back lit from the left.
class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 8,
        width: double.infinity,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(color: AppColors.label.withValues(alpha: 0.08)),
            ),
            AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              widthFactor: fraction.clamp(0.0, 1.0),
              heightFactor: 1,
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(
                    colors: [AppColors.accentDeep, AppColors.accent],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round − or + button. A tap moves a quarter hour; holding keeps moving.
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    required this.onHoldStart,
    required this.onHoldEnd,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onHoldStart;
  final VoidCallback onHoldEnd;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        onLongPressStart: enabled ? (_) => onHoldStart() : null,
        onLongPressEnd: (_) => onHoldEnd(),
        onLongPressCancel: onHoldEnd,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: enabled ? 1 : 0.3,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.label.withValues(alpha: 0.07),
              border: Border.all(
                color: AppColors.label.withValues(alpha: 0.12),
              ),
            ),
            child: Icon(icon, size: 22, color: AppColors.label),
          ),
        ),
      ),
    );
  }
}
