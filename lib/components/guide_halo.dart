import 'package:flutter/cupertino.dart';

import '../core/theme/app_colors.dart';

/// How long one full blink takes — dark, flash, hold, fall, dark again.
///
/// A single constant for the whole product. The checklist's beacon and the
/// demos' spotlight are the same gesture — the app pointing at a control — so
/// they cannot blink at two different rates: the user would read them as two
/// unrelated effects.
///
/// It used to be three seconds, which is a breathing rate, not a blinking one:
/// the ring got brighter and dimmer so slowly that the eye read "this one is
/// lit", never "this one is flashing at me". Just under a second puts it in the
/// band the eye actually reads as an alarm without turning it into a strobe.
const Duration kGuideHaloPeriod = Duration(milliseconds: 1100);

/// Where the blink is parked when the user has asked the system for less
/// motion.
///
/// Not zero: the halo's job is to say *this control, here*, and that has to
/// survive. Only the flashing goes — the ring stays plainly lit, a little below
/// its own peak so it sits quietly on the screen.
const double kGuideHaloStillPulse = 0.7;

/// The accent, or the text colour where the accent is a grey: a grey ring
/// read as something switched off.
Color get _ringColor =>
    AppColors.isMonochromeAccent ? AppColors.label : AppColors.primaryOrange;

/// The ring the app draws around something it is asking the user to look at.
///
/// On a card or a button, [onEdge]: the control's own outline lights up, a
/// stroke laid on its edge with its own [radius], the glow behind it (L44: a
/// second line drawn a few points outside read as something added around the
/// card, not as the card itself blinking). Around a bare text, which has no
/// edge, the ring is drawn outside it, [inflate] away. Either way nothing is
/// painted over the content: whatever is being pointed at stays readable.
///
/// [presence] fades the whole halo in and out; [pulse] says where the blink
/// currently is, 0 at its darkest and 1 at its brightest. Keeping the two apart
/// is what lets a demo fade a halo in on a control while the blink keeps its
/// own, constant rhythm.
class GuideHalo extends StatelessWidget {
  final double presence;
  final double pulse;
  final double radius;
  final EdgeInsets inflate;

  /// Lights the child's own outline instead of circling it: [radius] must then
  /// be the child's corner radius, and [inflate] is not used.
  final bool onEdge;
  final Widget child;

  const GuideHalo({
    super.key,
    required this.child,
    this.presence = 1,
    this.pulse = 1,
    this.radius = 16,
    this.inflate = const EdgeInsets.all(5),
    this.onEdge = false,
  });

  /// The blink itself, for a driver that only knows how long it has run: one
  /// cycle of [kGuideHaloPeriod], 0 at its darkest and 1 at its brightest.
  ///
  /// Deriving it from elapsed time — not from a demo's own progress — is what
  /// keeps every halo on screen blinking in unison even though the phases
  /// around them have wildly different lengths.
  static double pulseAt(Duration elapsed) {
    final period = kGuideHaloPeriod.inMicroseconds;
    final cycle = (elapsed.inMicroseconds % period) / period;
    return _wave(cycle);
  }

  /// The shape of one blink, over a cycle running 0 → 1.
  ///
  /// The old shape was a symmetric eased triangle: it spent every single frame
  /// on its way somewhere, which is exactly what a breath looks like. A blink
  /// has flat parts. This one rests dark, snaps on, *stays* on long enough to
  /// be caught out of the corner of an eye, falls back, and rests dark again —
  /// and the dark rest is the longest part of the cycle, because a light that
  /// is off two fifths of the time is the only kind the eye calls blinking.
  ///
  /// It stays symmetric about the half-cycle, so a driver that only knows the
  /// period still finds the peak exactly halfway through it.
  static double _wave(double cycle) {
    const attackStart = 0.19;
    const attackEnd = 0.34;
    const decayStart = 0.66;
    const decayEnd = 0.81;

    if (cycle < attackStart || cycle >= decayEnd) return 0;
    if (cycle < attackEnd) {
      return Curves.easeOutCubic.transform(
        (cycle - attackStart) / (attackEnd - attackStart),
      );
    }
    if (cycle < decayStart) return 1;
    return 1 -
        Curves.easeInOutCubic.transform(
          (cycle - decayStart) / (decayEnd - decayStart),
        );
  }

  @override
  Widget build(BuildContext context) {
    final on = presence.clamp(0.0, 1.0);
    if (on <= 0.01) return child;

    // Handled here rather than in each driver: the halo is the one thing on
    // screen that flashes, so this is the one place that has to answer for it.
    // Whoever is driving the blink can keep driving it — the ring simply stops
    // listening and holds still.
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final t = still ? kGuideHaloStillPulse : pulse.clamp(0.0, 1.0);
    // The same light in both forms: the trough near nothing, so the eye reads
    // a light going on and off, and the glow fully out at the trough.
    final stroke = _ringColor.withValues(alpha: on * (0.22 + 0.58 * t));
    final glow = _ringColor.withValues(alpha: on * 0.22 * t);

    if (onEdge) {
      final shape = BorderRadius.circular(radius);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          // The glow under the control: only what spills past its edge shows.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: shape,
                  boxShadow: [BoxShadow(color: glow, blurRadius: 4 + 10 * t)],
                ),
              ),
            ),
          ),
          child,
          // Its own outline, lit: a stroke on the edge, inside it as the
          // control's border is, and wider than it, so it is that border that
          // seems to light up. Over the control, but only on its edge.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: shape,
                  border: Border.all(color: stroke, width: 1 + 0.5 * t),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Under the child, not over it. A box shadow is a blurred *fill*, not a
        // ring: painted on top it spread a veil across the whole card, and the
        // brighter the blink got the more it greyed out the very thing it was
        // pointing at. Behind the child, the card hides the fill's middle and
        // only the part that overshoots — the ring and its glow — is ever seen.
        Positioned(
          left: -inflate.left,
          right: -inflate.right,
          top: -inflate.top,
          bottom: -inflate.bottom,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius + inflate.left),
                // The trough used to sit at 0.35 against a 0.95 peak — under
                // three to one, which the eye happily reads as one steady ring
                // that wobbles. Taking the trough down near nothing is what
                // turns the same ring into a light going on and off; the little
                // that is left keeps the target findable during the dark rest.
                border: Border.all(
                  color: stroke,
                  // A fine ring that breathes: it points at the card without
                  // shouting over the cards around it.
                  width: 1 + 0.5 * t,
                ),
                boxShadow: [
                  BoxShadow(
                    // Fully out at the trough. The glow is the part that is
                    // seen peripherally, so it is the part that has to actually
                    // leave, not merely dim.
                    color: glow,
                    blurRadius: 4 + 10 * t,
                  ),
                ],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
