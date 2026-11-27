import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/liquid_button.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

/// The access step (D16): the narrator asks for the access the picked apps need,
/// and the user answers once. Then the walk goes on to the look.
///
/// The answer buttons wait for the narrator's line to settle, as the goal's do.
/// Once answered, the step has its one button left: the way on.
class AccessStep extends StatelessWidget {
  const AccessStep({
    super.key,
    required this.allowKey,
    this.noteKey,
    required this.ready,
    required this.decided,
    required this.busy,
    required this.onAllow,
    required this.onLater,
    required this.onContinue,
  });

  /// The translation key of the main answer: "Autoriser" on Android, "Choisir
  /// mes apps" on iPhone, where the answer opens Apple's picker.
  final String allowKey;

  /// A quiet line above the answer, before it is given: on iPhone, that Apple
  /// asks first. Kept out of the narrator's line so the line stays short.
  final String? noteKey;

  /// The narrator's line has finished being written.
  final bool ready;

  /// The access was answered, whatever the outcome.
  final bool decided;

  /// The platform's own prompt or picker is up: no second answer meanwhile.
  final bool busy;

  final VoidCallback onAllow;
  final VoidCallback onLater;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    // At the foot of the step, where the goal's and the grid's buttons sit:
    // the main answer stays under the thumb from one step to the next.
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
        child: AnimatedOpacity(
          opacity: ready ? 1 : 0,
          duration: const Duration(milliseconds: 260),
          child: IgnorePointer(
            ignoring: !ready || busy,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (noteKey case final note? when !decided) ...[
                  Text(
                    language.t(note),
                    textAlign: TextAlign.center,
                    style: AppTypography.subhead.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.secondaryLabel,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                LiquidButton(
                  label: language.t(decided ? 'l12_continue' : allowKey),
                  fullWidth: true,
                  height: 52,
                  isLoading: busy,
                  onPressed: decided ? onContinue : onAllow,
                ),
                // The room of the second answer is kept once it is gone, so
                // the main button does not move when the step is answered.
                SizedBox(
                  height: 48,
                  child: decided
                      ? null
                      : CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(120, 44),
                          onPressed: onLater,
                          child: Text(
                            language.t('l26_access_later'),
                            style: AppTypography.subhead.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: AppColors.secondaryLabel,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
