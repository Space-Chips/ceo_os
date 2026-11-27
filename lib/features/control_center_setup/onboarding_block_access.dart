import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../components/usage_access_reason.dart';
import '../../core/providers/language_provider.dart';
import '../../core/services/picker_chrome.dart';
import '../../core/services/screen_time_service.dart';
import 'control_center_setup_models.dart';
import 'onboarding_traps.dart';

/// Asks for the access the picked traps need, on each platform's own terms (D16).
///
/// Returns the apps to block once the account exists. The list is empty when
/// the user refused, left the prompt, or nothing picked is installed: the walk
/// goes on in every case.
///
/// [pickerHeader] is the line the iOS picker shows; [beforePicker] runs just
/// before it opens, so the narrator can say the same thing in the conversation.
Future<List<PendingBlock>> askForTrapBlocks({
  required BuildContext context,
  required List<String> trapIds,
  required String pickerHeader,
  required VoidCallback beforePicker,
}) {
  if (kIsWeb) return Future.value(const []);
  if (Platform.isIOS) {
    return _askIos(
      context,
      pickerHeader: pickerHeader,
      beforePicker: beforePicker,
    );
  }
  if (Platform.isAndroid) return _askAndroid(context, trapIds: trapIds);
  return Future.value(const []);
}

/// Apple's own prompt first, then its picker. Apple does not let an app
/// pre-tick the apps, which is why the header asks the user to tick them.
Future<List<PendingBlock>> _askIos(
  BuildContext context, {
  required String pickerHeader,
  required VoidCallback beforePicker,
}) async {
  // Read before the first await: the context is not to be used once the prompt
  // and the picker have taken the user away.
  final language = context.read<LanguageProvider>();
  final fallbackName = language.t('screen_time_blocked_app');
  final chrome = PickerChrome.apps(language, header: pickerHeader);
  final screenTime = ScreenTimeService();
  if (!await screenTime.isAuthorized()) {
    final granted = await screenTime.requestPermissions();
    if (!granted) return const [];
  }
  beforePicker();
  final selections = await screenTime.openFamilyActivityPickerWithMetadata(
    chrome: chrome,
  );
  if (selections == null) return const [];

  final seen = <String>{};
  final blocks = <PendingBlock>[];
  for (final selection in selections) {
    // The picker can hand back the same token twice; one block is enough.
    if (!seen.add(selection.payload)) continue;
    final label = selection.preferredLabel?.trim();
    final bundle = selection.bundleIdentifier?.trim();
    blocks.add(
      PendingBlock(
        platform: BlockPlatform.ios,
        name: (label != null && label.isNotEmpty)
            ? label
            : ((bundle != null && bundle.isNotEmpty) ? bundle : fallbackName),
        nativeIdentifier: bundle,
        nativePayload: selection.payload,
      ),
    );
  }
  return blocks;
}

/// Android's explanation first (Google Play asks for it before any Settings
/// screen), then usage access, which the limits need. The installed apps of the
/// picked traps are the ones to block: an app that is not there has nothing to
/// block.
Future<List<PendingBlock>> _askAndroid(
  BuildContext context, {
  required List<String> trapIds,
}) async {
  final granted = await context.push<bool>('/setup?origin=onboarding');
  if (granted != true || !context.mounted) return const [];

  final screenTime = ScreenTimeService();
  final usage = await screenTime.getUsageAccessPermissionState();
  if (usage != FocusPermissionState.approved && context.mounted) {
    if (await confirmUsageAccessReason(context)) {
      await screenTime.openUsageAccessSettings();
    }
  }

  final wanted = OnboardingTraps.androidPackagesFor(trapIds).toSet();
  final launchable = await screenTime.listAndroidLaunchableApps();
  return [
    for (final app in launchable)
      if (wanted.contains(app.packageName))
        PendingBlock(
          platform: BlockPlatform.android,
          name: app.name,
          nativeIdentifier: app.packageName,
        ),
  ];
}
