import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/glass_card.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../control_center_setup_models.dart';

class FlyToSlotOverlay {
  static Future<void> flyItem({
    required BuildContext context,
    required TickerProvider vsync,
    required Rect from,
    required Rect to,
    required ControlCenterItem item,
  }) {
    return flyWidget(
      context: context,
      vsync: vsync,
      from: from,
      to: to,
      ghost: _GhostCard(item: item),
    );
  }

  /// Flies [ghost], a stand-in for whatever was picked, from [from] to [to] over
  /// everything on screen, then takes it away.
  static Future<void> flyWidget({
    required BuildContext context,
    required TickerProvider vsync,
    required Rect from,
    required Rect to,
    required Widget ghost,
  }) async {
    final overlay = Overlay.of(context);

    final controller = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 520),
    );
    final curved = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) {
        final t = curved.value;
        final left = lerpDouble(from.left, to.left, t)!;
        final top = lerpDouble(from.top, to.top, t)!;
        final width = lerpDouble(from.width, to.width, t)!;
        final height = lerpDouble(from.height, to.height, t)!;
        final opacity = (1.0 - (t * 0.2)).clamp(0.0, 1.0);
        final scale = lerpDouble(1.0, 0.98, t)!;
        // Positioned has to be a direct child of the overlay's stack. Wrapped in
        // anything else it trips an assertion on every frame of the flight, and
        // the ghost flickers over the whole screen. The pass-through goes inside.
        return Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity,
              child: Transform.scale(scale: scale, child: ghost),
            ),
          ),
        );
      },
    );

    overlay.insert(entry);
    controller.addListener(entry.markNeedsBuild);
    await controller.forward().orCancel.catchError((_) {});
    entry.remove();
    controller.dispose();
  }
}

class _GhostCard extends StatelessWidget {
  final ControlCenterItem item;

  const _GhostCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      level: GlassCardLevel.elevated,
      padding: const EdgeInsets.all(12),
      borderRadius: 18,
      showEdgeGlow: true,
      glowColor: AppColors.accent.withValues(alpha: 0.12),
      gradientColors: [AppColors.cardBackgroundStrong, AppColors.cardBase],
      border: Border.all(color: AppColors.borderStrong, width: 1),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(item.icon, color: AppColors.accentIcon, size: 22),
          const SizedBox(height: 10),
          Text(
            item.localizedTitle(context.watch<LanguageProvider>()),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.footnote.copyWith(
              color: AppColors.label,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
