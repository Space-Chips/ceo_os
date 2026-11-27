import 'package:flutter/cupertino.dart';

import '../../../components/skeleton.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

// The glass controls of the home screens' top bar, shared by the Control Center
// (God) and the base home (Free / Pro) so both bars are the same object, not
// two look-alikes that drift apart.

/// Lifts and glows under a finger or a pointer. Wraps a control; owns no look.
class InteractiveLift extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final double hoverScale;
  final double pressedScale;
  final Color glowColor;
  final Color? longPressGlowColor;

  const InteractiveLift({
    super.key,
    required this.child,
    required this.onTap,
    required this.borderRadius,
    required this.glowColor,
    this.hoverScale = 1.012,
    this.pressedScale = 1.022,
    this.longPressGlowColor,
  });

  @override
  State<InteractiveLift> createState() => _InteractiveLiftState();
}

class _InteractiveLiftState extends State<InteractiveLift> {
  bool _isHovered = false;
  bool _isPressed = false;
  bool _isLongPressed = false;

  bool get _interactive => widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final scale = _isPressed
        ? widget.pressedScale
        : (_isHovered ? widget.hoverScale : 1.0);
    final lift = _isPressed ? -1.0 : (_isHovered ? -2.0 : 0.0);
    final glow = _isLongPressed
        ? (widget.longPressGlowColor ?? widget.glowColor)
        : widget.glowColor;

    return MouseRegion(
      cursor: _interactive
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: _interactive ? (_) => setState(() => _isHovered = true) : null,
      onExit: _interactive
          ? (_) {
              if (!mounted) return;
              setState(() {
                _isHovered = false;
                _isPressed = false;
                _isLongPressed = false;
              });
            }
          : null,
      child: GestureDetector(
        onTap: _interactive ? widget.onTap : null,
        onTapDown: _interactive
            ? (_) => setState(() {
                _isPressed = true;
              })
            : null,
        onTapUp: _interactive
            ? (_) => setState(() => _isPressed = false)
            : null,
        onTapCancel: _interactive
            ? () => setState(() => _isPressed = false)
            : null,
        onLongPressStart: _interactive && widget.longPressGlowColor != null
            ? (_) => setState(() => _isLongPressed = true)
            : null,
        onLongPressEnd: _interactive && widget.longPressGlowColor != null
            ? (_) => setState(() => _isLongPressed = false)
            : null,
        behavior: HitTestBehavior.translucent,
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(0, lift, 0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              boxShadow: [
                BoxShadow(
                  // Nothing at rest: the pills are translucent, and any glow
                  // under them shows through as a pale block behind the label.
                  color: glow.withValues(
                    alpha: _isLongPressed
                        ? 0.2
                        : (_isPressed ? 0.2 : (_isHovered ? 0.14 : 0)),
                  ),
                  blurRadius: _isLongPressed
                      ? 20
                      : (_isPressed ? 24 : (_isHovered ? 18 : 8)),
                  offset: Offset(
                    0,
                    _isLongPressed
                        ? 6
                        : (_isPressed ? 6 : (_isHovered ? 8 : 4)),
                  ),
                  spreadRadius: _isLongPressed
                      ? -8
                      : (_isPressed ? -10 : (_isHovered ? -12 : -16)),
                ),
                // The same for the shadow: only while pressed or hovered.
                BoxShadow(
                  color: AppColors.glassShadow.withValues(
                    alpha: _isPressed ? 0.18 : (_isHovered ? 0.24 : 0),
                  ),
                  blurRadius: _isPressed ? 12 : (_isHovered ? 14 : 10),
                  offset: Offset(0, _isPressed ? 5 : (_isHovered ? 8 : 4)),
                  spreadRadius: -10,
                ),
              ],
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// A rounded glass pill with an icon and a one-line label.
class ShortcutPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color iconColor;
  final Color labelColor;
  final VoidCallback onTap;
  final Widget? leading;
  final double? labelFontSize;
  final FontWeight? labelFontWeight;
  final double iconSize;

  const ShortcutPill({
    super.key,
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.labelColor,
    required this.onTap,
    this.leading,
    this.labelFontSize,
    this.labelFontWeight,
    this.iconSize = 12,
  });

  @override
  Widget build(BuildContext context) {
    return InteractiveLift(
      onTap: onTap,
      borderRadius: 18,
      glowColor: labelColor.withValues(alpha: 0.18),
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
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
          // The label sits on the pill's middle line.
          alignment: AlignmentDirectional.centerStart,
          children: [
            Positioned(
              top: 1,
              left: 8,
              right: 8,
              child: Container(
                height: 1,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: AppColors.glassHighlight.withValues(alpha: 0.22),
                ),
              ),
            ),
            // The pill wraps its label, with the same 14 on both sides: a
            // fixed width left a hole after a short label.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  leading ?? Icon(icon, color: iconColor, size: iconSize),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(
                        fontSize: labelFontSize ?? 35 / 3,
                        fontWeight: labelFontWeight ?? FontWeight.w600,
                        color: labelColor,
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
}

/// The win-streak flame and its count.
class StreakPill extends StatelessWidget {
  /// Null until the streak is read: its figure is a bone, never a zero that
  /// was not measured.
  final int? streak;
  final VoidCallback onTap;

  const StreakPill({super.key, required this.streak, required this.onTap});

  TextStyle get _figureStyle => AppTypography.footnote.copyWith(
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: AppColors.warning,
  );

  @override
  Widget build(BuildContext context) {
    return InteractiveLift(
      onTap: onTap,
      borderRadius: 18,
      glowColor: AppColors.warning.withValues(alpha: 0.18),
      child: Container(
        constraints: const BoxConstraints(minWidth: 52, minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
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
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.flame_fill, size: 14, color: AppColors.warning),
            const SizedBox(width: 6),
            BoneSwap(
              pending: streak == null,
              bone: Bone.text(_figureStyle, width: 14),
              child: Text('${streak ?? ''}', style: _figureStyle),
            ),
          ],
        ),
      ),
    );
  }
}
