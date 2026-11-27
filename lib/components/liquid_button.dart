import 'package:flutter/cupertino.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';

class LiquidButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;
  final TextStyle? labelStyle;
  final bool fullWidth;
  final List<Color>? gradient;
  final double height;
  final double borderRadius;

  const LiquidButton({
    super.key,
    required this.label,
    this.onPressed,
    this.isLoading = false,
    this.icon,
    this.labelStyle,
    this.fullWidth = false,
    this.gradient,
    this.height = 52,
    this.borderRadius = 18,
  });

  @override
  State<LiquidButton> createState() => _LiquidButtonState();
}

class _LiquidButtonState extends State<LiquidButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  bool get _pressed => _controller.value > 0.01;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
    );
    _scaleAnimation = Tween<double>(
      begin: 1,
      end: 0.98,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Loading keeps the button's fill: the press was taken, the button is
    // working. Only a button with nothing to do is drawn switched off.
    final disabled = widget.onPressed == null;
    final busy = disabled || widget.isLoading;
    final colors = widget.gradient ?? AppColors.primaryActionFill;
    final fill = disabled
        ? [
            AppColors.label.withValues(alpha: 0.10),
            AppColors.label.withValues(alpha: 0.07),
          ]
        : colors;
    final ink = disabled ? AppColors.tertiaryLabel : AppColors.inkOn(colors);
    final textStyle =
        widget.labelStyle ??
        AppTypography.callout.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        );
    final radius = BorderRadius.circular(widget.borderRadius);

    return Semantics(
      button: true,
      enabled: !busy,
      child: GestureDetector(
        onTapDown: busy ? null : (_) => _controller.forward(),
        onTapUp: busy ? null : (_) => _controller.reverse(),
        onTapCancel: busy ? null : () => _controller.reverse(),
        onTap: busy ? null : widget.onPressed,
        child: ScaleTransition(
          scale: _scaleAnimation,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            width: widget.fullWidth ? double.infinity : null,
            height: widget.height,
            padding: widget.fullWidth
                ? null
                : const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(
              borderRadius: radius,
              // A solid key, lit from above: the same matter as the paywall's
              // and Blackout's main buttons, so the app has one kind of main
              // button and not a glass one beside two solid ones.
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: fill,
              ),
              boxShadow: disabled
                  ? const []
                  : [
                      BoxShadow(
                        color: AppColors.black.withValues(
                          alpha: AppColors.isDark ? 0.34 : 0.14,
                        ),
                        blurRadius: _pressed ? 8 : 16,
                        offset: Offset(0, _pressed ? 3 : 7),
                        spreadRadius: -6,
                      ),
                    ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                children: [
                  if (!disabled)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Container(
                          height: 1,
                          color: AppColors.white.withValues(alpha: 0.32),
                        ),
                      ),
                    ),
                  Center(
                    child: widget.isLoading
                        ? CupertinoActivityIndicator(color: ink)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.icon != null) ...[
                                Icon(widget.icon, color: ink, size: 18),
                                const SizedBox(width: 8),
                              ],
                              // A long localized label on a narrow phone
                              // must shrink into the button, not spill out
                              // of it.
                              Flexible(
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textStyle.copyWith(color: ink),
                                ),
                              ),
                            ],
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
}
