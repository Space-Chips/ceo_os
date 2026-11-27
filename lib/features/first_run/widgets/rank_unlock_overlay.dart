import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../components/narrator_language_toggle.dart';
import '../../../components/typing_narrator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/rank_art.dart';

/// The reward at the end of the guided first run: opening the Bronze pack.
///
/// Built as a pack opening rather than a toast on purpose. Finishing the setup
/// is the one moment the app can make feel earned, and a banner saying
/// "congratulations" earns nothing. So: a sealed pack that charges and gives,
/// a burst, and the rank coming out of it.
///
/// Three rules kept it from turning into a cartoon:
///  * **It opens on its own (L41).** It used to wait for a hold, and people
///    seeing it for the first time did not guess they had to keep their thumb
///    down: the moment was lost on them. Now the pack lands, charges with the
///    haptic ramp, and gives; a tap opens it at once.
///  * **One accent colour.** Bronze, plus the app's own accent. Confetti in six
///    colours is what cheap feels like.
///  * **It ends.** The drifting embers settle, the narrator says its piece, and
///    the button hands the app over. No loop, no second act.
///
/// `prefers-reduced-motion` is honoured throughout: the shake, the shards and
/// the embers are dropped, the charge is skipped and the reveal becomes a plain
/// fade.
class RankUnlockOverlay extends StatefulWidget {
  /// Which rank came out of the pack. Bronze for the first run.
  final String rankName;

  final bool isFr;

  /// Called when the user takes the app back. The overlay does not remove
  /// itself — whoever put it up decides when it goes.
  final VoidCallback onDone;

  const RankUnlockOverlay({
    super.key,
    required this.onDone,
    required this.isFr,
    this.rankName = 'bronze',
  });

  @override
  State<RankUnlockOverlay> createState() => _RankUnlockOverlayState();
}

enum _Act { sealed, opening, revealed }

class _RankUnlockOverlayState extends State<RankUnlockOverlay>
    with TickerProviderStateMixin {
  /// Runs forever, slowly: the rays behind the pack and the drifting embers.
  /// Kept apart from the beats so the background never stutters when an act
  /// starts or ends.
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..repeat();

  /// 0 → sealed, 1 → about to give. Runs once the pack has landed.
  late final AnimationController _charge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );

  /// The burst and everything after it.
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2900),
  );

  _Act _act = _Act.sealed;
  bool _handedOver = false;

  /// Fixed seed: the burst must look the same every time it is replayed in a
  /// test, and "different every run" is not a feature anyone asked for.
  late final List<_Shard> _shards = _Shard.spray(
    math.Random(7),
    (46 + 44 * look.intensity).round(),
  );
  late final List<_Ember> _embers = _Ember.drift(
    math.Random(11),
    (22 + 22 * look.intensity).round(),
  );

  /// Sparks circling the sealed pack — the "something is in there" signal. The
  /// pack used to appear and sit inert until touched.
  late final List<_Orbiter> _orbiters = _Orbiter.ring(
    math.Random(23),
    (7 + 9 * look.intensity).round(),
  );

  /// The pack's arrival: it rises into place rather than cutting in. Once it
  /// has landed, it charges and opens on its own.
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward().whenComplete(_charge.forward);

  /// Haptic steps already fired during the charge, so the ramp ticks once per
  /// step instead of on every frame.
  int _lastHapticStep = 0;

  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void initState() {
    super.initState();
    _charge.addListener(_onCharge);
    // Without motion there is no charge to watch: the pack opens at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reduceMotion) _openNow();
    });
    _burst.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() => _act = _Act.revealed);
      }
    });
  }

  @override
  void dispose() {
    _charge.removeListener(_onCharge);
    _entrance.dispose();
    _ambient.dispose();
    _charge.dispose();
    _burst.dispose();
    super.dispose();
  }

  /// The charge ramps: rarer taps at first, then a stutter as it approaches
  /// giving. It is the only thing telling the thumb it is nearly there.
  void _onCharge() {
    if (_act != _Act.sealed) return;
    final step = (_charge.value * _charge.value * 14).floor();
    if (step != _lastHapticStep && !_reduceMotion) {
      _lastHapticStep = step;
      HapticFeedback.selectionClick();
    }
    if (_charge.value >= 1.0) _open();
  }

  void _open() {
    if (_act != _Act.sealed) return;
    setState(() => _act = _Act.opening);
    HapticFeedback.heavyImpact();
    _burst.forward(from: 0);
  }

  /// A tap does not wait for the charge.
  void _openNow() {
    if (_act != _Act.sealed) return;
    _charge.value = 1;
    _open();
  }

  void _handOver() {
    if (_handedOver) return;
    _handedOver = true;
    widget.onDone();
  }

  bool get _isFr => widget.isFr;

  /// Colour and loudness for the rank being opened. Read from one place so the
  /// art, the metal and the intensity can never disagree.
  RankLook get look => RankLook.of(widget.rankName);

  @override
  Widget build(BuildContext context) {
    final display = RankArt.displayName(widget.rankName).toUpperCase();
    // Expanded rather than `Positioned.fill`: this is dropped both straight
    // into a route body and as a Stack child, and `Positioned` only survives
    // the second.
    return SizedBox.expand(
      child: AnimatedBuilder(
        animation: Listenable.merge([_ambient, _charge, _burst, _entrance]),
        child: null,
        builder: (context, _) {
          final burst = _burst.value;
          // The white flash is short and sharp — long flashes read as a bug.
          final flash = burst <= 0 ? 0.0 : (1 - (burst / 0.13)).clamp(0.0, 1.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              _scrim(),
              _backdropRays(burst),
              if (!_reduceMotion && burst > 0.02 && burst < 0.6)
                IgnorePointer(
                  child: CustomPaint(
                    painter: _ShockwavePainter(
                      t: ((burst - 0.02) / 0.5).clamp(0.0, 1.0),
                      look: look,
                    ),
                  ),
                ),
              if (!_reduceMotion && burst > 0 && burst < 0.45)
                IgnorePointer(
                  child: CustomPaint(
                    painter: _StreakPainter(
                      t: (burst / 0.4).clamp(0.0, 1.0),
                      look: look,
                    ),
                  ),
                ),
              if (!_reduceMotion && _act == _Act.sealed)
                IgnorePointer(
                  child: CustomPaint(
                    painter: _OrbiterPainter(
                      orbiters: _orbiters,
                      t: _ambient.value,
                      charge: _charge.value,
                      entrance: _entrance.value,
                      look: look,
                    ),
                  ),
                ),
              Center(
                child: _act == _Act.sealed || burst < 0.22
                    ? _pack()
                    : _reveal(display, burst),
              ),
              if (!_reduceMotion && burst > 0 && burst < 0.9)
                IgnorePointer(
                  child: CustomPaint(
                    painter: _ShardPainter(
                      shards: _shards,
                      t: (burst / 0.85).clamp(0.0, 1.0),
                      look: look,
                    ),
                  ),
                ),
              if (!_reduceMotion && burst > 0.3)
                IgnorePointer(
                  child: CustomPaint(
                    painter: _EmberPainter(
                      embers: _embers,
                      t: _ambient.value,
                      strength: ((burst - 0.3) / 0.3).clamp(0.0, 1.0),
                      look: look,
                    ),
                  ),
                ),
              if (flash > 0)
                IgnorePointer(
                  child: ColoredBox(
                    color: CupertinoColors.white.withValues(
                      alpha: flash * 0.92,
                    ),
                  ),
                ),
              // Painted last so it darkens everything, including the flash:
              // without it the burst reads as a flat bright rectangle.
              const IgnorePointer(
                child: CustomPaint(painter: _VignettePainter()),
              ),
              _caption(display, burst),
              // Last, so it is above the pack's own tap-to-open gesture: this
              // is a full screen the narrator speaks on, and the cinematic runs
              // long enough that "wait for it to end" is not an answer.
              const Positioned(
                top: 0,
                right: 0,
                child: SafeArea(child: NarratorLanguageToggle(prominent: true)),
              ),
            ],
          );
        },
      ),
    );
  }

  // ── the ground ────────────────────────────────────────────────────────────

  /// Darkens as the charge builds: the room dims around the pack, so the eye is
  /// pushed onto it without anything having to move.
  Widget _scrim() {
    final dim = 0.86 + 0.12 * _charge.value;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 1.1,
            colors: [
              look.deep.withValues(alpha: 0.30 + 0.25 * _burst.value),
              AppColors.background.withValues(alpha: dim),
              AppColors.background.withValues(alpha: 0.99),
            ],
            stops: const [0, 0.55, 1],
          ),
        ),
      ),
    );
  }

  /// The rotating star behind everything. Faint while sealed, wide open after
  /// the burst — it is what makes the rank read as *emitting* rather than
  /// pasted on.
  Widget _backdropRays(double burst) {
    final open = _act == _Act.sealed
        ? 0.10 + 0.35 * Curves.easeIn.transform(_charge.value)
        : (0.28 + 0.72 * Curves.easeOutCubic.transform(burst));
    return IgnorePointer(
      child: CustomPaint(
        painter: _RayPainter(
          turn: _ambient.value,
          strength: _reduceMotion ? 0.35 : open,
          look: look,
        ),
      ),
    );
  }

  // ── act one: the sealed pack ──────────────────────────────────────────────

  Widget _pack() {
    final c = Curves.easeIn.transform(_charge.value);
    // Shake grows with the charge and gets faster as it goes — the pack is
    // straining. Frequency and amplitude both climb, which is what reads as
    // "about to give" rather than "vibrating".
    final shake = _reduceMotion
        ? Offset.zero
        : Offset(
            math.sin(_ambient.value * math.pi * 2 * 40 + c * 30) * 7 * c * c,
            math.cos(_ambient.value * math.pi * 2 * 33 + c * 30) * 4 * c * c,
          );

    // Untouched, it is not still: a slow bob and a small tilt, so the object
    // reads as suspended rather than pasted onto the background. This is the
    // difference between a screen and a thing you want to touch.
    final idle = _reduceMotion ? 0.0 : math.sin(_ambient.value * math.pi * 2);
    final bob = idle * 6 * (1 - c);
    final tilt = idle * 0.035 * (1 - c);

    // Rises into place with a small overshoot. A pack that is simply *there*
    // on the first frame has already lost the moment.
    final entered = _reduceMotion
        ? 1.0
        : Curves.easeOutBack.transform(_entrance.value);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openNow,
      child: Opacity(
        opacity: _reduceMotion
            ? 1
            : Curves.easeOut.transform((_entrance.value * 2.2).clamp(0.0, 1.0)),
        child: Transform.translate(
          offset: shake + Offset(0, bob + 70 * (1 - entered)),
          child: Transform.rotate(
            angle: tilt,
            child: Transform.scale(
              scale: (1 + 0.07 * c) * (0.86 + 0.14 * entered),
              child: SizedBox(
                width: 232,
                height: 300,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(232, 300),
                      painter: _PackPainter(charge: c, look: look),
                    ),
                    // The charge filling: the pack is about to give.
                    Positioned(bottom: -34, child: _chargeBar(c)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chargeBar(double c) {
    return SizedBox(
      width: 150,
      height: 3,
      child: CustomPaint(
        painter: _ChargeBarPainter(progress: c, look: look),
      ),
    );
  }

  // ── act two: what came out of it ──────────────────────────────────────────

  Widget _reveal(String display, double burst) {
    // Starts after the flash, overshoots, settles. The overshoot is the whole
    // trick: a linear scale-in reads as a dialog, a back-out reads as launched.
    final t = ((burst - 0.16) / 0.5).clamp(0.0, 1.0);
    final scale = _reduceMotion
        ? 1.0
        : 0.24 + 0.86 * Curves.easeOutBack.transform(t);
    // Settled, it breathes: a medal that freezes the instant it lands looks
    // like an image. This one keeps floating, very slightly.
    final settled = Curves.easeOut.transform(
      ((burst - 0.62) / 0.2).clamp(0.0, 1.0),
    );
    final float = _reduceMotion
        ? 0.0
        : math.sin(_ambient.value * math.pi * 2) * 5 * settled;
    final spin = _reduceMotion
        ? 0.0
        : (1 - t) * 0.5 +
              math.cos(_ambient.value * math.pi * 2) * 0.02 * settled;

    return Opacity(
      opacity: _reduceMotion ? Curves.easeOut.transform(t) : 1,
      child: Transform.translate(
        offset: Offset(0, float),
        child: Transform.rotate(
          angle: spin,
          child: Transform.scale(
            scale: scale,
            child: SizedBox(
              width: 260,
              height: 260,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: look.base.withValues(alpha: 0.42 * t),
                          blurRadius: 90,
                          spreadRadius: 12,
                        ),
                      ],
                    ),
                    child: const SizedBox.square(dimension: 190),
                  ),
                  // A pool of light under it. Without a ground the medal floats
                  // in a void, which is what makes these screens look cheap.
                  Positioned(
                    bottom: 6,
                    child: IgnorePointer(
                      child: Container(
                        width: 190 * t,
                        height: 26,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(13),
                          gradient: RadialGradient(
                            colors: [
                              look.base.withValues(alpha: 0.42 * t),
                              look.base.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  RankArt(
                    rankName: widget.rankName,
                    size: RankArtSize.hero,
                    dimension: 230,
                    fit: BoxFit.contain,
                  ),
                  // One gloss sweep across the medal, once, as it lands. Twice
                  // would look like a loading shimmer.
                  if (!_reduceMotion)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _SheenPainter(
                            t: ((burst - 0.42) / 0.34).clamp(0.0, 1.0),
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
    );
  }

  /// The words, under everything. They arrive *after* the medal has landed —
  /// speaking over the burst would waste both.
  Widget _caption(String display, double burst) {
    final shown = ((burst - 0.52) / 0.22).clamp(0.0, 1.0);
    if (shown <= 0) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 52),
        child: Opacity(
          opacity: shown,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - shown)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isFr ? 'RANG DÉBLOQUÉ' : 'RANK UNLOCKED',
                  style: AppTypography.overline.copyWith(
                    fontSize: 10.5,
                    letterSpacing: 3,
                    fontWeight: FontWeight.w800,
                    color: AppColors.secondaryLabel,
                  ),
                ),
                const SizedBox(height: 6),
                // Bronze on bronze: the name is the trophy, so it gets the
                // gradient rather than a flat label.
                ShaderMask(
                  shaderCallback: (rect) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [look.light, look.base, look.deep],
                  ).createShader(rect),
                  child: _StaggeredName(
                    text: display,
                    // Letters land one after another and the tracking closes
                    // as they do — a name that simply fades in has no arrival.
                    progress: shown,
                    still: _reduceMotion,
                  ),
                ),
                const SizedBox(height: 18),
                if (_act == _Act.revealed) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: NarratorMark(size: 24),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TypingNarrator(
                          speechId: 'rank-unlock-line',
                          // The one line here that is not about the control
                          // center. It used to say "your center is set" — the
                          // same sentence the setup screen ends on, in both
                          // languages, so the reward repeated a screen the
                          // user had already left. What has just happened is
                          // a rank being earned; that is what it says now.
                          text: _isFr
                              ? "Celui-là est à toi. Les suivants se méritent."
                              : 'That one is yours. The next ones are earned.',
                          style: AppTypography.callout.copyWith(
                            fontSize: 15,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: AppColors.label,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _doneButton(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _doneButton() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _handOver,
      child: Container(
        key: const ValueKey('rank-unlock-done'),
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(colors: [look.light, look.base]),
          boxShadow: [
            BoxShadow(
              color: look.base.withValues(alpha: 0.34),
              blurRadius: 26,
              offset: const Offset(0, 10),
              spreadRadius: -6,
            ),
          ],
        ),
        child: Text(
          _isFr ? "C'est parti" : "Let's go",
          style: AppTypography.callout.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: CupertinoColors.black.withValues(alpha: 0.86),
          ),
        ),
      ),
    );
  }
}

// ── palette ─────────────────────────────────────────────────────────────────

/// What a rank looks and feels like when it is opened.
///
/// Every rank gets its own pack. Reusing bronze for all eight would make the
/// eighth unlock feel exactly like the first, which is the opposite of what a
/// ladder is for — so the metal changes, and so does how much the screen does
/// about it.
class RankLook {
  final Color light;
  final Color base;
  final Color deep;

  /// How loud the celebration is, 0 → 1. Drives shard count, streak count and
  /// ring count, so a late rank is visibly a bigger deal than an early one
  /// without any of it being hand-animated twice.
  final double intensity;

  const RankLook({
    required this.light,
    required this.base,
    required this.deep,
    required this.intensity,
  });

  /// Looked up by the same canonical key the art uses, so a rank can never end
  /// up with one rank's picture and another's colours.
  static RankLook of(String rankName) =>
      switch (RankArt.canonicalKey(rankName)) {
        'bronze' => const RankLook(
          light: Color(0xFFF0C08A),
          base: Color(0xFFCD7F32),
          deep: Color(0xFF6B3A12),
          intensity: 0.0,
        ),
        'silver' => const RankLook(
          light: Color(0xFFF4F7FA),
          base: Color(0xFFB9C3CC),
          deep: Color(0xFF5A646E),
          intensity: 0.16,
        ),
        'gold' => const RankLook(
          light: Color(0xFFFFE9A8),
          base: Color(0xFFE8B53C),
          deep: Color(0xFF7A5410),
          intensity: 0.34,
        ),
        'platinum' => const RankLook(
          light: Color(0xFFEAF6FF),
          base: Color(0xFF9FD4E8),
          deep: Color(0xFF3A6C80),
          intensity: 0.5,
        ),
        'diamond' => const RankLook(
          light: Color(0xFFDFF6FF),
          base: Color(0xFF6FD4F5),
          deep: Color(0xFF16607C),
          intensity: 0.68,
        ),
        'immortal' => const RankLook(
          light: Color(0xFFEBD6FF),
          base: Color(0xFF9B5CF6),
          deep: Color(0xFF3C1668),
          intensity: 0.84,
        ),
        'awakened' => const RankLook(
          light: Color(0xFFFFE2C4),
          base: Color(0xFFFF7A2F),
          deep: Color(0xFF7A2A00),
          intensity: 1.0,
        ),
        // 'sleeping' and anything unknown: the muted, pre-rank look. It should
        // never actually be opened, but it must not throw if it is.
        _ => const RankLook(
          light: Color(0xFFD8D8D8),
          base: Color(0xFF8A8A8A),
          deep: Color(0xFF3A3A3A),
          intensity: 0.0,
        ),
      };
}

// ── the pack ────────────────────────────────────────────────────────────────

/// The sealed pack: a bronze-foil card with a seam down the middle that opens
/// as the charge builds, leaking light.
class _PackPainter extends CustomPainter {
  final RankLook look;
  final double charge;

  _PackPainter({required this.charge, required this.look});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(26));

    // Body: brushed bronze, lit from the top-left.
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(look.deep, CupertinoColors.black, 0.55)!,
            look.deep,
            Color.lerp(look.deep, CupertinoColors.black, 0.7)!,
          ],
          stops: const [0, 0.45, 1],
        ).createShader(rect),
    );

    // A soft diagonal foil highlight, so it reads as metal rather than card.
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawPath(
      Path()
        ..moveTo(-size.width * 0.1, size.height * 0.62)
        ..lineTo(size.width * 0.55, -size.height * 0.06)
        ..lineTo(size.width * 0.86, -size.height * 0.06)
        ..lineTo(size.width * 0.16, size.height * 0.78)
        ..close(),
      Paint()..color = look.light.withValues(alpha: 0.11 + 0.12 * charge),
    );
    canvas.restore();

    // Edge.
    canvas.drawRRect(
      rrect.deflate(0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = look.light.withValues(alpha: 0.42 + 0.5 * charge),
    );

    // The seam. It stays hairline until the charge is well under way, then
    // gapes — most of the drama lives in these last few pixels.
    final gap = 1.2 + 26 * charge * charge;
    final glow = Paint()
      ..color = CupertinoColors.white.withValues(alpha: 0.20 + 0.8 * charge)
      ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, 3 + 22 * charge);
    final seam = Rect.fromCenter(
      center: rect.center,
      width: gap,
      height: size.height * (0.86 + 0.14 * charge),
    );
    canvas.drawRect(seam, glow);
    canvas.drawRect(
      seam.deflate(gap * 0.28),
      Paint()
        ..color = CupertinoColors.white.withValues(alpha: 0.5 + 0.5 * charge),
    );

    // The mark on the front, dimming out as the light takes over.
    final markAlpha = (1 - charge * 1.4).clamp(0.0, 1.0);
    if (markAlpha > 0) {
      final marker = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = look.light.withValues(alpha: 0.55 * markAlpha);
      final c = rect.center;
      const r = 34.0;
      canvas.drawCircle(c, r, marker);
      for (var i = 0; i < 8; i++) {
        final a = i * math.pi / 4;
        canvas.drawLine(
          c + Offset(math.cos(a), math.sin(a)) * (r + 10),
          c + Offset(math.cos(a), math.sin(a)) * (r + 20),
          marker,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PackPainter old) =>
      old.charge != charge || old.look != look;
}

/// The bar under the pack that the thumb is filling.
class _ChargeBarPainter extends CustomPainter {
  final RankLook look;
  final double progress;

  _ChargeBarPainter({required this.progress, required this.look});

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = AppColors.label.withValues(alpha: 0.12),
    );
    if (progress <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width * progress, size.height),
        r,
      ),
      Paint()
        ..shader = LinearGradient(
          colors: [look.base, look.light],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_ChargeBarPainter old) =>
      old.progress != progress || old.look != look;
}

// ── the light behind it ─────────────────────────────────────────────────────

/// Twelve rays, slowly turning. Alternating lengths keep it from reading as a
/// loading spinner.
class _RayPainter extends CustomPainter {
  final RankLook look;
  final double turn;
  final double strength;

  _RayPainter({required this.turn, required this.strength, required this.look});

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0.01) return;
    final center = size.center(Offset.zero);
    final reach = size.longestSide * 0.75;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(turn * math.pi * 2);
    const count = 12;
    for (var i = 0; i < count; i++) {
      final a = i * 2 * math.pi / count;
      final long = i.isEven ? 1.0 : 0.62;
      final half = 0.055 * (0.6 + 0.4 * long);
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(
          math.cos(a - half) * reach * long,
          math.sin(a - half) * reach * long,
        )
        ..lineTo(
          math.cos(a + half) * reach * long,
          math.sin(a + half) * reach * long,
        )
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.radial(Offset.zero, reach, [
            look.light.withValues(alpha: 0.34 * strength),
            look.base.withValues(alpha: 0),
          ]),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RayPainter old) =>
      old.turn != turn || old.strength != strength;
}

/// The one gloss sweep across the medal as it lands.
class _SheenPainter extends CustomPainter {
  final double t;

  _SheenPainter({required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final x = ui.lerpDouble(-size.width, size.width * 2, t)!;
    canvas.save();
    canvas.clipPath(
      Path()..addOval(
        Rect.fromCircle(
          center: size.center(Offset.zero),
          radius: size.shortestSide * 0.46,
        ),
      ),
    );
    canvas.translate(x, 0);
    canvas.rotate(-0.5);
    canvas.drawRect(
      Rect.fromLTWH(
        -size.width,
        -size.height,
        size.width * 0.34,
        size.height * 3,
      ),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(-size.width, 0),
          Offset(-size.width + size.width * 0.34, 0),
          [
            CupertinoColors.white.withValues(alpha: 0),
            CupertinoColors.white.withValues(alpha: 0.42),
            CupertinoColors.white.withValues(alpha: 0),
          ],
          [0, 0.5, 1],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SheenPainter old) => old.t != t;
}

// ── the burst ───────────────────────────────────────────────────────────────

/// One piece of the pack, thrown outward.
class _Shard {
  final double angle;
  final double speed;
  final double size;
  final double spin;
  final double delay;
  final bool light;

  const _Shard({
    required this.angle,
    required this.speed,
    required this.size,
    required this.spin,
    required this.delay,
    required this.light,
  });

  static List<_Shard> spray(math.Random random, int count) => [
    for (var i = 0; i < count; i++)
      _Shard(
        // Seeded off the index rather than purely random so the spray stays
        // even — pure randomness clumps, and a clumped burst looks broken.
        angle: (i / count) * math.pi * 2 + random.nextDouble() * 0.34,
        speed: 0.45 + random.nextDouble() * 0.75,
        size: 3 + random.nextDouble() * 9,
        spin: (random.nextDouble() - 0.5) * 9,
        delay: random.nextDouble() * 0.12,
        light: random.nextDouble() < 0.34,
      ),
  ];
}

class _ShardPainter extends CustomPainter {
  final RankLook look;
  final List<_Shard> shards;
  final double t;

  _ShardPainter({required this.shards, required this.t, required this.look});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final reach = size.longestSide * 0.62;
    for (final shard in shards) {
      final local = ((t - shard.delay) / (1 - shard.delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      // Fast out, then dragged down: thrown, not floated.
      final travel = Curves.easeOutCubic.transform(local);
      final drop = local * local * size.height * 0.30;
      final position =
          center +
          Offset(math.cos(shard.angle), math.sin(shard.angle)) *
              reach *
              shard.speed *
              travel +
          Offset(0, drop);
      final fade = (1 - local * 1.25).clamp(0.0, 1.0);
      if (fade <= 0) continue;

      canvas.save();
      canvas.translate(position.dx, position.dy);
      canvas.rotate(shard.spin * travel);
      final side = shard.size * (1 - 0.35 * local);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: side, height: side * 1.5),
          const Radius.circular(1.5),
        ),
        Paint()
          ..color = (shard.light ? look.light : look.base).withValues(
            alpha: fade,
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ShardPainter old) => old.t != t || old.look != look;
}

/// A slow spark drifting upward after the burst — what keeps the reveal alive
/// while the narrator talks, without anything moving fast enough to distract.
class _Ember {
  final double x;
  final double phase;
  final double speed;
  final double radius;
  final double sway;

  const _Ember({
    required this.x,
    required this.phase,
    required this.speed,
    required this.radius,
    required this.sway,
  });

  static List<_Ember> drift(math.Random random, int count) => [
    for (var i = 0; i < count; i++)
      _Ember(
        x: random.nextDouble(),
        phase: random.nextDouble(),
        speed: 0.35 + random.nextDouble() * 0.5,
        radius: 0.9 + random.nextDouble() * 2.1,
        sway: 8 + random.nextDouble() * 26,
      ),
  ];
}

class _EmberPainter extends CustomPainter {
  final RankLook look;
  final List<_Ember> embers;
  final double t;
  final double strength;

  _EmberPainter({
    required this.embers,
    required this.t,
    required this.strength,
    required this.look,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (strength <= 0.01) return;
    for (final ember in embers) {
      final progress = (ember.phase + t * ember.speed) % 1;
      final y = size.height * (1.05 - progress * 1.15);
      final x =
          size.width * ember.x +
          math.sin((progress + ember.phase) * math.pi * 3) * ember.sway;
      // Fades in off the bottom and out at the top, so nothing pops.
      final fade =
          math.sin(progress * math.pi).clamp(0.0, 1.0) * 0.55 * strength;
      canvas.drawCircle(
        Offset(x, y),
        ember.radius,
        Paint()
          ..color = look.light.withValues(alpha: fade)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 2),
      );
    }
  }

  @override
  bool shouldRepaint(_EmberPainter old) =>
      old.t != t || old.strength != strength;
}

/// Two rings thrown outward at the moment the pack gives.
///
/// The single most legible cue that something *happened*: shards say debris,
/// a shockwave says force. Staggered, because one ring reads as a loading
/// spinner and three read as a cartoon.
class _ShockwavePainter extends CustomPainter {
  final RankLook look;
  final double t;

  _ShockwavePainter({required this.t, required this.look});

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final center = size.center(Offset.zero);
    final reach = size.longestSide * 0.62;
    final rings = look.intensity > 0.6
        ? const [0.0, 0.11, 0.22]
        : const [0.0, 0.13];
    for (final delay in rings) {
      final local = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (local <= 0 || local >= 1) continue;
      // Fast out, then easing to a stop: a ring at constant speed looks drawn.
      final radius = reach * Curves.easeOutQuart.transform(local);
      final fade = (1 - local) * (1 - local);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 + 5 * fade
          ..color = look.light.withValues(alpha: 0.55 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(_ShockwavePainter old) => old.t != t || old.look != look;
}

/// Long thin blades of light that shoot out and retract.
///
/// Different job from the slow background rays: those are ambience, these are
/// the impact. They exist for about a third of a second and then are gone.
class _StreakPainter extends CustomPainter {
  final RankLook look;
  final double t;

  _StreakPainter({required this.t, required this.look});

  static const List<double> _angles = [
    -1.9,
    -1.35,
    -0.55,
    0.25,
    0.95,
    1.75,
    2.5,
    -2.7,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final center = size.center(Offset.zero);
    final reach = size.longestSide * 0.7;
    // Out fast, back in — the retraction is what stops it reading as a star
    // sticker pasted over the screen.
    final extend = Curves.easeOutQuint.transform(math.min(1, t * 1.9));
    final pull = Curves.easeInCubic.transform(
      ((t - 0.5) / 0.5).clamp(0.0, 1.0),
    );
    final fade = (1 - pull);
    if (fade <= 0) return;

    // A late rank throws every blade; an early one throws half of them.
    final count = (_angles.length * (0.5 + 0.5 * look.intensity)).round().clamp(
      4,
      _angles.length,
    );
    for (var i = 0; i < count; i++) {
      final angle = _angles[i];
      final long = (i.isEven ? 1.0 : 0.66) * (extend - pull * 0.75);
      if (long <= 0) continue;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final from = center + direction * 40;
      final to = center + direction * reach * long;
      canvas.drawLine(
        from,
        to,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.5 * fade
          ..shader = ui.Gradient.linear(from, to, [
            CupertinoColors.white.withValues(alpha: 0.85 * fade),
            look.light.withValues(alpha: 0),
          ]),
      );
    }
  }

  @override
  bool shouldRepaint(_StreakPainter old) => old.t != t || old.look != look;
}

/// Darkens the corners. Cheap, and it does more for the sense of depth than
/// any amount of extra particles.
class _VignettePainter extends CustomPainter {
  const _VignettePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          size.center(Offset.zero),
          size.longestSide * 0.62,
          [
            CupertinoColors.black.withValues(alpha: 0),
            CupertinoColors.black.withValues(alpha: 0.55),
          ],
          [0.55, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_VignettePainter old) => false;
}

/// The rank's name, arriving one letter at a time with the tracking closing
/// behind it.
class _StaggeredName extends StatelessWidget {
  final String text;

  /// 0 → nothing, 1 → fully set.
  final double progress;

  final bool still;

  const _StaggeredName({
    required this.text,
    required this.progress,
    required this.still,
  });

  @override
  Widget build(BuildContext context) {
    final letters = text.split('');
    final style = AppTypography.largeTitle.copyWith(
      fontSize: 40,
      height: 1,
      // Wide on arrival, closing as it settles.
      letterSpacing: still
          ? 4
          : ui.lerpDouble(16, 4, Curves.easeOutCubic.transform(progress))!,
      fontWeight: FontWeight.w900,
      color: CupertinoColors.white,
    );
    if (still) return Text(text, style: style);

    // One label for the whole word: a screen reader must say "Bronze", not
    // spell it out. The per-letter Texts are a visual device, nothing more.
    return Semantics(
      label: text,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < letters.length; i++)
              Builder(
                builder: (context) {
                  // Each letter gets its own slice of the reveal, overlapping so
                  // the word arrives as one movement rather than a ticker.
                  final start = (i / letters.length) * 0.55;
                  final local = ((progress - start) / 0.45).clamp(0.0, 1.0);
                  final eased = Curves.easeOutCubic.transform(local);
                  return Opacity(
                    opacity: eased,
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - eased)),
                      child: Text(letters[i], style: style),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// A spark circling the sealed pack.
class _Orbiter {
  final double angle;
  final double radius;
  final double speed;
  final double size;

  const _Orbiter({
    required this.angle,
    required this.radius,
    required this.speed,
    required this.size,
  });

  static List<_Orbiter> ring(math.Random random, int count) => [
    for (var i = 0; i < count; i++)
      _Orbiter(
        // Spread by index rather than at random: pure randomness clumps, and a
        // clumped orbit reads as a bug.
        angle: (i / count) * math.pi * 2 + random.nextDouble() * 0.4,
        radius: 138 + random.nextDouble() * 62,
        speed: (random.nextBool() ? 1 : -1) * (0.4 + random.nextDouble() * 0.5),
        size: 1.2 + random.nextDouble() * 2.2,
      ),
  ];
}

/// Draws the orbit, and tightens it as the charge builds — the pack is pulling
/// its own light in before it gives.
class _OrbiterPainter extends CustomPainter {
  final List<_Orbiter> orbiters;
  final double t;
  final double charge;
  final double entrance;
  final RankLook look;

  _OrbiterPainter({
    required this.orbiters,
    required this.t,
    required this.charge,
    required this.entrance,
    required this.look,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (entrance <= 0.05) return;
    final center = size.center(Offset.zero);
    final arrive = Curves.easeOut.transform(entrance);
    for (final orbiter in orbiters) {
      final angle = orbiter.angle + t * math.pi * 2 * orbiter.speed;
      // Drawn in from outside on arrival, then drawn *toward* the pack as the
      // charge builds.
      final radius =
          orbiter.radius *
          (0.55 + 0.45 * arrive) *
          (1 - 0.42 * charge * charge);
      final position =
          center + Offset(math.cos(angle), math.sin(angle)) * radius;
      final alpha = (0.20 + 0.65 * charge) * arrive;
      canvas.drawCircle(
        position,
        orbiter.size * (1 + 0.6 * charge),
        Paint()
          ..color = look.light.withValues(alpha: alpha)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 2.5),
      );
    }
  }

  @override
  bool shouldRepaint(_OrbiterPainter old) =>
      old.t != t || old.charge != charge || old.entrance != entrance;
}
