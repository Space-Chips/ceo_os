import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/private_screen_time_summary.dart';
import '../../../core/access/access_tier.dart';
import '../../../core/access/entitlement_controller.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../base_home/base_home_top_bar.dart';
import '../../ceo_mode/widgets/blackout_hero_card.dart';
import '../../screen_time_manager/screen_time_hub.dart';
import 'module_demos.dart';

/// The aperçu's canvas height, in logical points at the phone's 390-point
/// width. It is drawn at this size and scaled down to the room the step leaves.
const double kAppPreviewCanvasHeight = 560;

/// The home the user is building, drawn the way it will look.
///
/// The parts are the real ones: the base home's top bar, the Screen Time block
/// card and the Blackout card, with the base home's own spacing. The summary is
/// the private tiles, not the native report: that report carries Apple's
/// invitation to grant access, which the app asks only on the first block.
///
/// Every part has its place from the start, drawn as a dashed outline, and is
/// placed into it once the user decides it. Nothing in the preview is tappable.
class YourAppPreview extends StatefulWidget {
  const YourAppPreview({
    super.key,
    required this.blockKey,
    required this.summaryPosed,
    required this.dailyTargetMinutes,
    required this.blockPosed,
    required this.trapIds,
    required this.blackoutPosed,
    this.pendingLimitMinutes,
    this.pendingBlockCount,
  });

  /// Marks the Screen Time block's slot, which is where a picked app flies to.
  final GlobalKey blockKey;

  final bool summaryPosed;

  /// The daily objective, drawn under the summary once there is one.
  final int? dailyTargetMinutes;

  final bool blockPosed;

  /// The traps picked so far. Nothing is blocked while the aperçu is built, so
  /// the block card shows them as still to block, as the home does until a real
  /// block exists.
  final List<String> trapIds;

  /// Set once the access answer has settled the blocks (D16): the card then
  /// shows the allowance they are about to get.
  final int? pendingLimitMinutes;

  /// On iPhone, the apps picked in Apple's list, which the aperçu cannot draw:
  /// the card counts them. Null on Android, where the grid's traps are drawn.
  final int? pendingBlockCount;

  final bool blackoutPosed;

  @override
  State<YourAppPreview> createState() => _YourAppPreviewState();
}

class _YourAppPreviewState extends State<YourAppPreview>
    with SingleTickerProviderStateMixin {
  /// Plays once when Blackout is placed: the card dims, then comes back.
  late final AnimationController _dip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  @override
  void didUpdateWidget(covariant YourAppPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.blackoutPosed && widget.blackoutPosed) {
      _dip.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _dip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The colours are read off the live theme: changing the look recolours the
    // preview on the spot.
    context.watch<ThemeProvider>();
    final language = context.watch<LanguageProvider>();
    final tier = context.select<EntitlementController, AccessTier>(
      (access) => access.tier,
    );
    final goal = widget.dailyTargetMinutes;

    return DemoFrame(
      canvasHeight: kAppPreviewCanvasHeight,
      pulse: 0,
      child: IgnorePointer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The real top bar, with the padding the base home gives it.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: BaseHomeTopBar(
                tier: tier,
                winStreak: 0,
                onOpenMenu: _nothing,
                onOpenPlan: _nothing,
                onOpenStreak: _nothing,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KeyedSubtree(
                    key: widget.blockKey,
                    child: _Slot(
                      posed: widget.blockPosed,
                      radius: 28,
                      child: ScreenTimeBlockCard(
                        blockedTargets: 0,
                        pendingTrapIds: widget.trapIds,
                        pendingLimitMinutes: widget.pendingLimitMinutes,
                        pendingBlockCount: widget.pendingBlockCount,
                        dense: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Slot(
                    posed: widget.summaryPosed,
                    radius: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 104,
                          child: PrivateScreenTimeFrame(
                            todayTitle: language.t('hub_today').toUpperCase(),
                            todaySubtitle: language.t('hub_private_on_device'),
                            averageTitle: language
                                .t('hub_average_7d')
                                .toUpperCase(),
                            averageSubtitle: language.t('hub_last_7_days'),
                          ),
                        ),
                        if (goal != null) ScreenTimeGoalLegend(minutes: goal),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Blackout takes the rest of the screen, as on the base home, and
            // its spacing is the base home's too.
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: _Slot(
                  posed: widget.blackoutPosed,
                  radius: blackoutHeroRadius,
                  dip: _dip,
                  child: const BlackoutHeroCard.preview(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _nothing() {}

/// One part of the preview: laid out from the start, drawn as a dashed outline
/// until the user decides it, and then the real part is placed into it.
class _Slot extends StatelessWidget {
  const _Slot({
    required this.posed,
    required this.radius,
    required this.child,
    this.dip,
  });

  final bool posed;
  final double radius;
  final Widget child;

  /// When given, the part dims and comes back each time this runs.
  final Animation<double>? dip;

  @override
  Widget build(BuildContext context) {
    var element = child;
    final animation = dip;
    if (animation != null) {
      element = AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) => Stack(
          children: [
            child!,
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    color: CupertinoColors.black.withValues(
                      alpha: 0.5 * math.sin(math.pi * animation.value),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Stack(
      children: [
        // Kept in the layout even while it is hidden, so the outline and the
        // part take exactly the same room.
        AnimatedOpacity(
          opacity: posed ? 1 : 0,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          child: element,
        ),
        Positioned.fill(
          child: AnimatedOpacity(
            opacity: posed ? 0 : 1,
            duration: const Duration(milliseconds: 260),
            child: CustomPaint(
              painter: _DashedOutlinePainter(
                radius: radius,
                color: AppColors.border.withValues(alpha: 0.6),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DashedOutlinePainter extends CustomPainter {
  const _DashedOutlinePainter({required this.radius, required this.color});

  final double radius;
  final Color color;

  static const double _dash = 6;
  static const double _step = 11;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(
          metric.extractPath(
            distance,
            math.min(distance + _dash, metric.length),
          ),
          paint,
        );
        distance += _step;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutlinePainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.color != color;
}
