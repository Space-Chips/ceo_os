import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/liquid_button.dart';
import '../../../core/providers/language_provider.dart';

/// The last step of the base walk: the finished app is on screen above, and
/// this one button keeps it. It appears once the narrator has finished speaking.
class RevealStep extends StatelessWidget {
  const RevealStep({super.key, required this.ready, required this.onKeep});

  /// The narrator has finished the line.
  final bool ready;

  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    if (!ready) return const SizedBox.shrink();
    final label = context.watch<LanguageProvider>().t('l19_reveal_keep');
    return Padding(
      // 22 above: clear air between the aperçu and the one real button.
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
      child: LiquidButton(
        label: label,
        fullWidth: true,
        height: 54,
        onPressed: onKeep,
      ),
    );
  }
}
