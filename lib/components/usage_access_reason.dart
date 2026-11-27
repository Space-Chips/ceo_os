import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../core/providers/language_provider.dart';

/// One sentence on why WakeApp needs usage access, shown before the Settings
/// open. Answers true when the user agrees to open them.
///
/// Shared by the blocking editor and the onboarding: usage access is what the
/// app limits need, and both places ask for it the same way.
Future<bool> confirmUsageAccessReason(BuildContext context) async {
  final language = context.read<LanguageProvider>();
  final confirmed = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(language.t('l20_usage_title')),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(language.t('l20_usage_reason')),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(language.t('l20_not_now')),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(language.t('open_settings')),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
