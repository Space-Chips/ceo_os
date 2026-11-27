import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

class BlockingScreen extends StatelessWidget {
  const BlockingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    final isFr = context
        .watch<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      navigationBar: CupertinoNavigationBar(
        middle: Text(isFr ? 'Bloqué' : 'Blocked'),
      ),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              isFr
                  ? 'Cette app ou ce site est bloqué pour le moment.'
                  : 'This app or website is blocked right now.',
              textAlign: TextAlign.center,
              style: AppTypography.body.copyWith(
                color: AppColors.secondaryLabel,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
