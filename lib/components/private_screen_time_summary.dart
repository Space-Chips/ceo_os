import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../core/providers/language_provider.dart';
import '../core/providers/theme_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';

/// Embeds the native `DeviceActivityReport` summary — today's real screen time
/// and the 7-day daily average — rendered by the `ScreenTimeReport` extension.
///
/// This is the only iOS-sanctioned way to surface Screen Time totals: Apple
/// never hands the raw numbers to the app process, so we can only host the
/// report's SwiftUI view (registered natively as
/// `com.ceoos.app/private_screen_time_summary`). The totals count active
/// foreground usage only (screen on) and exclude background audio.
///
/// Data is not retroactive — it accumulates from the moment Screen Time access
/// is granted. When access is missing the native view renders its own
/// "grant access" fallback cards.
class PrivateScreenTimeSummary extends StatelessWidget {
  final double height;

  /// Shown on platforms without the native report (non-iOS).
  final Widget fallback;

  /// Drawn under the native view, so the two tiles are already in place before
  /// the report has rendered. Left out where null.
  final Widget? frame;

  const PrivateScreenTimeSummary({
    super.key,
    required this.fallback,
    this.frame,
    this.height = 104,
  });

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || !Platform.isIOS) return fallback;
    // The native DeviceActivityReport renders once at creation and never
    // re-reads the App Group theme tokens or the language, so the platform view
    // must be recreated (fresh key) whenever either changes.
    final themeId = context.watch<ThemeProvider>().currentPreset.id;
    final languageCode = context.watch<LanguageProvider>().languageCode;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (frame case final placeholder?) placeholder,
          UiKitView(
            key: ValueKey(
              'private_screen_time_summary_${themeId}_$languageCode',
            ),
            viewType: 'com.ceoos.app/private_screen_time_summary',
            creationParams: const <String, dynamic>{},
            creationParamsCodec: const StandardMessageCodec(),
            gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
            hitTestBehavior: PlatformViewHitTestBehavior.transparent,
          ),
        ],
      ),
    );
  }
}

/// The two native tiles, drawn in Flutter with the same radius, colours and
/// labels, and no figure: a dash until the native report covers them.
class PrivateScreenTimeFrame extends StatelessWidget {
  const PrivateScreenTimeFrame({
    super.key,
    required this.todayTitle,
    required this.todaySubtitle,
    required this.averageTitle,
    required this.averageSubtitle,
  });

  final String todayTitle;
  final String todaySubtitle;
  final String averageTitle;
  final String averageSubtitle;

  @override
  Widget build(BuildContext context) {
    // The native tiles carry the figures for VoiceOver; this copy would only
    // announce a dash twice.
    return ExcludeSemantics(
      child: Row(
        children: [
          Expanded(
            child: _FrameTile(title: todayTitle, subtitle: todaySubtitle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _FrameTile(title: averageTitle, subtitle: averageSubtitle),
          ),
        ],
      ),
    );
  }
}

class _FrameTile extends StatelessWidget {
  const _FrameTile({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.cardBackgroundStrong,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.overline.copyWith(
                fontSize: 12,
                color: AppColors.secondaryLabel,
                fontWeight: FontWeight.w600,
                letterSpacing: 2,
              ),
            ),
            const Spacer(),
            Text(
              '—',
              style: AppTypography.title3.copyWith(
                fontSize: 32,
                color: AppColors.label,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.subhead.copyWith(
                fontSize: 12,
                color: AppColors.tertiaryLabel,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
