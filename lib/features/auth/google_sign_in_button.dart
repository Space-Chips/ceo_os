import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';

import '../../core/providers/auth_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/app_logger.dart';
import 'auth_support.dart';

/// "Sign in with Google" button, following Google's brand guidelines: a
/// light pill with the four-colour "G" mark and the "Sign in with Google"
/// wording, both of which Google requires to stay intact.
///
/// The actual flow lives in [AuthProvider.signInWithGoogle] (native
/// google_sign_in on mobile, OAuth redirect fallback on web/desktop).
class GoogleSignInButton extends StatefulWidget {
  final VoidCallback? onSuccess;

  /// Optional async guard run BEFORE the Google flow starts (e.g. an age gate).
  /// If it returns false the sign-in is aborted. Lets a single tap chain
  /// gate → sign-in instead of forcing a second tap.
  final Future<bool> Function()? beforeSignIn;

  const GoogleSignInButton({super.key, this.onSuccess, this.beforeSignIn});

  @override
  State<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<GoogleSignInButton> {
  bool _loading = false;

  Future<void> _onPressed() async {
    if (_loading) return;
    if (widget.beforeSignIn != null) {
      final passed = await widget.beforeSignIn!();
      if (!passed || !mounted) return;
    }
    setState(() => _loading = true);
    try {
      await context.read<AuthProvider>().signInWithGoogle();
      widget.onSuccess?.call();
    } catch (e, stack) {
      AppLogger.error(
        '[GoogleSignIn] failure — type=${e.runtimeType} '
        'message=${e.toString()}',
        e,
      );
      AppLogger.error('[GoogleSignIn] stack trace', stack);
      if (!mounted) return;
      final raw = e.toString().toLowerCase();
      if (raw.contains('canceled') || raw.contains('cancelled')) {
        // User dismissed the Google sheet on purpose — silent no-op.
        return;
      }
      final language = context.read<LanguageProvider>();
      final humanized = humanizeAuthError(e, language: language);
      final detail = kDebugMode
          ? '\n\n— debug —\n${e.runtimeType}: ${e.toString().split('\n').first}'
          : '';
      await showAuthDialog(
        context,
        title: language.t('auth_error_title'),
        message: '$humanized$detail',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _PressScale(
      onTap: _onPressed,
      child: Container(
        height: 50,
        width: double.infinity,
        decoration: BoxDecoration(
          color: CupertinoColors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: AppColors.glassShadow.withValues(alpha: 0.18),
              blurRadius: 16,
              offset: const Offset(0, 6),
              spreadRadius: -8,
            ),
          ],
        ),
        child: Center(
          child: _loading
              ? const CupertinoActivityIndicator(
                  color: CupertinoColors.black,
                  radius: 10,
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _GoogleGlyph(size: 20),
                    const SizedBox(width: 10),
                    Text(
                      context.watch<LanguageProvider>().t('l16_sign_in_with_google'),
                      style: AppTypography.body.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: CupertinoColors.black,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The four-colour Google "G", drawn as a CustomPaint so no asset/font is
/// required and it stays crisp at any size.
class _GoogleGlyph extends StatelessWidget {
  final double size;

  const _GoogleGlyph({required this.size});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GoogleGlyphPainter()),
    );
  }
}

class _GoogleGlyphPainter extends CustomPainter {
  static const _blue = Color(0xFF4285F4);
  static const _red = Color(0xFFEA4335);
  static const _yellow = Color(0xFFFBBC05);
  static const _green = Color(0xFF34A853);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = w * 0.22;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      w - stroke,
      w - stroke,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Four coloured arcs approximating the Google "G" ring.
    void arc(double startDeg, double sweepDeg, Color color) {
      paint.color = color;
      canvas.drawArc(
        rect,
        startDeg * 3.1415926535 / 180,
        sweepDeg * 3.1415926535 / 180,
        false,
        paint,
      );
    }

    arc(-15, -110, _yellow); // bottom-left
    arc(-125, -100, _green); // upper-left
    arc(135, -90, _red); // top
    arc(45, -60, _blue); // right

    // The horizontal blue bar of the "G".
    final barPaint = Paint()
      ..color = _blue
      ..style = PaintingStyle.fill;
    final barRect = Rect.fromLTWH(
      w * 0.52,
      w * 0.42,
      w * 0.46,
      stroke,
    );
    canvas.drawRect(barRect, barPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Mirror of the subtle press-scale used by the Apple button on auth surfaces.
class _PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _PressScale({required this.child, this.onTap});

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.97),
      onTapCancel: () => setState(() => _scale = 1.0),
      onTapUp: (_) {
        setState(() => _scale = 1.0);
        widget.onTap?.call();
      },
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
