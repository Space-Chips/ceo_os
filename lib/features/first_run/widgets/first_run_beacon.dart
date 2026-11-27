import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/scheduler.dart' show Ticker;
import '../../../core/app_events.dart';

import '../../../components/guide_halo.dart';
import '../first_run_models.dart';

/// Which step the guide is currently pointing at, app-wide.
///
/// A plain notifier rather than a provider: the beacons live deep inside the
/// home screen and the checklist lives in the app shell, with nothing but the
/// widget tree between them. Threading a provider through for one nullable enum
/// would cost more than it explains.
final ValueNotifier<FirstRunStep?> firstRunTarget =
    ValueNotifier<FirstRunStep?>(null);

/// The group the current step belongs to — what an app card answers for.
FirstRunGroup? get firstRunTargetGroup => firstRunTarget.value?.group;

/// Set by a screen when the user reaches somewhere the router can't see — a
/// tab, not a route. The guide listens and ticks the step off.
///
/// One notifier rather than a callback per screen: a feature should be able to
/// say "they got here" in one line, without knowing anything about the guide.
final ValueNotifier<FirstRunStep?> firstRunVisited =
    ValueNotifier<FirstRunStep?>(null);

/// The guide re-reads the user's data when a provider changes, but blocked
/// apps, websites and focus sessions live behind repositories with no provider
/// — so blocking an app ticked nothing until the user happened to navigate
/// somewhere. Re-exported from `core/app_events.dart`, where the repositories
/// can reach it without importing a widget.
ValueNotifier<int> get firstRunDataChanged => appDataChanged;

/// Call after creating something a first-run step is waiting on.
void reportFirstRunDataChange() => reportAppDataChange();

/// Makes a real control blink while the guide is asking for it.
///
/// This replaces the checklist's shortcut button on purpose: the point is not to
/// take the user somewhere, it is to teach them **where the thing lives**. A
/// button that jumps there teaches nothing — a control that pulses on the real
/// screen does.
class FirstRunBeacon extends StatefulWidget {
  /// The single step this control satisfies.
  final FirstRunStep? step;

  /// Or several — one control often covers two consecutive lines ("Block apps
  /// and sites" is behind both the app step and the site step).
  final Set<FirstRunStep>? steps;

  /// Or the whole group it answers for — an app card stays lit through every
  /// step of its app, not just the first.
  ///
  /// Exactly one of [step], [steps] or [group] is meaningful; all null disables
  /// it.
  final FirstRunGroup? group;

  /// The control's own corner radius: its outline is what blinks (L44).
  final double radius;

  /// False for a bare text, which has no outline: a ring is drawn around it.
  final bool onEdge;
  final Widget child;

  const FirstRunBeacon({
    super.key,
    this.step,
    this.steps,
    this.group,
    required this.child,
    this.radius = 24,
    this.onEdge = true,
  });

  @override
  State<FirstRunBeacon> createState() => _FirstRunBeaconState();
}

class _FirstRunBeaconState extends State<FirstRunBeacon>
    with SingleTickerProviderStateMixin {
  // A raw ticker rather than a controller ramp: the blink's shape and rate live
  // in [GuideHalo.pulseAt] and nowhere else, so a beacon on the real screen and
  // a spotlight inside a demo are literally the same waveform. A controller
  // reversing over half a period could only ever reproduce a triangle, which is
  // what made this read as breathing instead of blinking.
  late final Ticker _ticker = createTicker(_tick);
  Duration _elapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    firstRunTarget.addListener(_onTargetChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also the hook for the accessibility setting flipping mid-session: the
    // ring should stop moving the moment the user asks it to.
    _sync();
  }

  /// The user asked for less motion — the blink goes, the halo stays.
  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  bool get _isActive {
    final target = firstRunTarget.value;
    if (target == null) return false;
    if (widget.step != null) return target == widget.step;
    if (widget.steps != null) return widget.steps!.contains(target);
    if (widget.group != null) return target.group == widget.group;
    return false;
  }

  void _tick(Duration elapsed) => setState(() => _elapsed = elapsed);

  void _sync() {
    final blinking = _isActive && !_reduceMotion;
    if (blinking && !_ticker.isActive) {
      _ticker.start();
    } else if (!blinking && _ticker.isActive) {
      _ticker.stop();
      _elapsed = Duration.zero;
    }
  }

  void _onTargetChanged() {
    _sync();
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant FirstRunBeacon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.step != widget.step ||
        oldWidget.group != widget.group ||
        !setEquals(oldWidget.steps, widget.steps)) {
      _sync();
    }
  }

  @override
  void dispose() {
    firstRunTarget.removeListener(_onTargetChanged);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isActive) return widget.child;

    return GuideHalo(
      pulse: GuideHalo.pulseAt(_elapsed),
      radius: widget.radius,
      onEdge: widget.onEdge,
      child: widget.child,
    );
  }
}
