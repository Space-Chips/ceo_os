import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';

import '../../core/access/paid_feature.dart';
import '../../core/notifications/notification_center.dart';
import '../../core/providers/ceo_mode_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/services/home_widget_service.dart';
import 'blackout_briefing_screen.dart';

/// Opens the upgrade offer, preselecting the plan that unlocks [feature].
typedef BlackoutPaywallOpener =
    Future<void> Function(BuildContext context, {PaidFeature? feature});

/// Whether this runs on Android, where Blackout's protection is the
/// Accessibility service and every route to it goes through the explanation.
bool get isAndroidPlatform =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Every duration a Blackout session can last, shortest first: every quarter
/// hour from 15 minutes to 4 hours. The wheel of the Blackout screen and the
/// ruler of the home card offer the same steps, so the ruler is linear.
const List<int> blackoutDurations = [
  15, 30, 45, 60, 75, 90, 105, 120, 135, 150, 165, 180, 195, 210, 225, 240, //
];

/// The label of a duration: "15 min", "1h 30", as the wheel shows it.
String blackoutDurationLabel(LanguageProvider language, int minutes) {
  if (minutes >= 60) {
    final hours = minutes ~/ 60;
    final remainingMinutes = (minutes % 60).toString().padLeft(2, '0');
    return language
        .t('l16c_duration_hours')
        .replaceAll('{hours}', '$hours')
        .replaceAll('{minutes}', remainingMinutes);
  }
  return language
      .t('l16c_duration_minutes')
      .replaceAll('{minutes}', '$minutes');
}

/// The duration the home-screen widget shows, kept in step with the one the
/// user picks.
Future<void> saveBlackoutWidgetDuration(int minutes) async {
  await HomeWidget.saveWidgetData<int>(
    CeoHomeWidgetService.keyBlackoutDurationMinutes,
    minutes,
  );
}

/// Android: every route into the Accessibility settings goes through the
/// explanation screen first, which Google Play requires. Back from it, the
/// status is read again, and the answer says whether it was granted.
Future<bool> openProtectionExplanation(
  BuildContext context,
  CeoModeProvider provider,
) async {
  final granted = await context.push<bool>('/setup?origin=blackout');
  if (!context.mounted) return false;
  await provider.refreshProtectionStatus();
  return granted == true;
}

/// Android: true once the Accessibility service is on. Otherwise the explanation
/// is opened, and true only if it came back with the access granted.
Future<bool> protectionReady(
  BuildContext context,
  CeoModeProvider provider,
) async {
  // isAuthorized is a cached field that only refreshes on specific triggers -
  // refresh live before trusting it, so we don't needlessly send the user to
  // the explanation for something already granted.
  await provider.refreshProtectionStatus();
  if (!context.mounted) return false;
  if (provider.isAuthorized) return true;
  return openProtectionExplanation(context, provider);
}

/// Starts a Blackout session on behalf of the user, with the rules of the
/// Blackout screen: the protection (Android), the first-session briefing, the
/// plan's refusals and the errors. The Blackout screen and the home card both
/// start through here, so the two can never disagree.
///
/// [confirm] is the caller's own last step before the start, when it has one:
/// the Blackout screen asks, the home card does not, because its hold is the
/// confirmation. Returns true when the session started.
Future<bool> startBlackoutSession(
  BuildContext context, {
  required CeoModeProvider provider,
  required BlackoutPaywallOpener openPaywall,
  Future<bool> Function()? confirm,
}) async {
  // On Android the access is settled before the user is asked anything: without
  // it there is nothing to confirm. The explanation comes first, and a start
  // that gets the access carries on, with no second tap.
  if (isAndroidPlatform && !await protectionReady(context, provider)) {
    return false;
  }
  if (!context.mounted) return false;

  if (confirm != null) {
    if (!await confirm()) return false;
    if (!context.mounted) return false;
  }

  if (provider.shouldShowBlackoutBriefing) {
    await showBlackoutBriefing(context);
    if (!context.mounted) return false;
    // Marked seen even if they backed out of it: the briefing is two
    // sentences and a goodbye, not a gate — re-showing it before every
    // session would be nagging.
    await provider.markBriefingSeen();
    if (!context.mounted) return false;
  }

  // Asked once, here as well as when the Blackout screen opens: a start from
  // the home card never passes through that screen. Asking again is a no-op.
  unawaited(NotificationCenter.instance.requestPermissionsOnce());
  final success = await provider.startSession();
  if (!context.mounted || success) return success;

  await _explainRefusal(context, provider, openPaywall);
  return false;
}

Future<void> _explainRefusal(
  BuildContext context,
  CeoModeProvider provider,
  BlackoutPaywallOpener openPaywall,
) async {
  final issue = provider.lastStartIssue;
  // The plan refused: the day's session is used, or the duration is longer
  // than it covers. The way forward is the paywall.
  if (issue == 'daily_limit' || issue == 'too_long') {
    await openPaywall(context, feature: PaidFeature.blackoutUnlimited);
    return;
  }
  // Android: the service dropped between the check and the start. The
  // explanation is the way back, not a dialog that only says no.
  if (isAndroidPlatform && !provider.isAuthorized) {
    await openProtectionExplanation(context, provider);
    return;
  }
  // `read`, not `watch`: this runs outside build, where `watch` is not allowed.
  final language = context.read<LanguageProvider>();
  final (title, message) = switch (issue) {
    'block_list' => (
      language.t('blackout_block_list_required_title'),
      language.t('blackout_block_list_required_message'),
    ),
    // Not the paywall: nothing was refused by the plan, the day's count
    // could not be read. Retrying is what helps.
    'quota_unavailable' => (
      language.t('blackout_quota_unavailable_title'),
      language.t('blackout_quota_unavailable_message'),
    ),
    _ => (
      language.t('blackout_setup_required_title'),
      language.t('blackout_setup_required_message'),
    ),
  };
  await showCupertinoDialog<void>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        if (issue == 'permissions_denied')
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              Navigator.of(ctx).pop();
              await provider.openSystemSettings();
            },
            child: Text(context.read<LanguageProvider>().t('open_settings')),
          ),
        CupertinoDialogAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(context.read<LanguageProvider>().t('ok')),
        ),
      ],
    ),
  );
}
