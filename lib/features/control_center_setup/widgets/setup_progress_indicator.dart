import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_colors.dart';

class SetupProgressIndicator extends StatelessWidget {
  final int currentIndex;
  final int total;

  const SetupProgressIndicator({
    super.key,
    required this.currentIndex,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    final progress = total <= 0 ? 0.0 : (currentIndex + 1) / total;
    return Container(
      // Full width, on its own line under the header. It used to sit in that
      // row between a link and the language toggle, where it was both too
      // short to read as progress and the reason the link had no room. It is
      // the only thing up there that is not a control; it belongs under them,
      // not among them.
      // Explicit, not inherited: a Column gives its children loose horizontal
      // constraints, so without this the bar shrank to its own fill and sat
      // centred — a short dash floating under the header rather than a rule
      // running the width of the screen.
      width: double.infinity,
      height: 3,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: AppColors.white.withValues(alpha: 0.08),
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: progress.clamp(0, 1)),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) {
          return FractionallySizedBox(
            widthFactor: v,
            alignment: Alignment.centerLeft,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(colors: AppColors.buttonGradient),
              ),
            ),
          );
        },
      ),
    );
  }
}
