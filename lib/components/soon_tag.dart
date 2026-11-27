import 'package:flutter/cupertino.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';

/// The badge a section that is not built yet wears.
///
/// It says the one thing a lock glyph does not: this is coming, it is simply
/// not here now. A lock at the end of an otherwise normal row reads as
/// "protected" — users tapped those rows expecting a feature. Paired with a
/// dimmed row, the state is legible before anything is touched.
///
/// Shared rather than redeclared per screen so the setup demo and the real
/// screen cannot drift apart on what "inactive" looks like.
class SoonTag extends StatelessWidget {
  /// The caller translates the label; it is shown in capitals.
  const SoonTag({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7),
        color: const Color(0xFFFFFFFF).withValues(alpha: 0.05),
        border: Border.all(
          color: const Color(0xFFFFFFFF).withValues(alpha: 0.10),
          width: 0.5,
        ),
      ),
      child: Text(
        label.toUpperCase(),
        style: AppTypography.caption2.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: AppColors.tertiaryLabel,
        ),
      ),
    );
  }
}
