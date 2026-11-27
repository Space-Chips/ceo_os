import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/liquid_button.dart';
import '../../../components/narrator_language_toggle.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../control_center_setup_models.dart';
import 'module_demos.dart';

class ModuleInfoSheet extends StatefulWidget {
  final ControlCenterModuleItem module;
  final bool canAdd;
  final VoidCallback onAdd;

  const ModuleInfoSheet({
    super.key,
    required this.module,
    required this.canAdd,
    required this.onAdd,
  });

  @override
  State<ModuleInfoSheet> createState() => _ModuleInfoSheetState();
}

class _ModuleInfoSheetState extends State<ModuleInfoSheet> {
  @override
  Widget build(BuildContext context) {
    final module = widget.module;
    final isFr = NarratorLanguageToggle.watch(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              // The demo is the point of this sheet: give it the screen.
              height: MediaQuery.of(context).size.height * 0.9,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.sectionBackground.withValues(alpha: 0.92),
                    AppColors.background.withValues(alpha: 0.92),
                  ],
                ),
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: AppColors.white.withValues(alpha: 0.06),
                            border: Border.all(
                              color: AppColors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Icon(
                            module.icon,
                            color: AppColors.accentIcon,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                module.localizedTitle(
                                  context.watch<LanguageProvider>(),
                                ),
                                style: AppTypography.title3.copyWith(
                                  color: AppColors.label,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // The demo inside this sheet narrates itself, and the
                        // sheet covers the setup screen's own toggle — so the
                        // way out of the wrong language has to be here too,
                        // reachable while the demo is still playing.
                        const NarratorLanguageToggle(),
                        const SizedBox(width: 4),
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: AppColors.white.withValues(alpha: 0.05),
                              border: Border.all(
                                color: AppColors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            child: Icon(
                              CupertinoIcons.xmark,
                              size: 18,
                              color: AppColors.secondaryLabel,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: switch (module.module) {
                        MainModule.todo => TasksDemo(isFr: isFr),
                        MainModule.habits => HabitsDemo(isFr: isFr),
                        MainModule.schedule => ScheduleDemo(isFr: isFr),
                        MainModule.screenTime => ScreenTimeDemo(isFr: isFr),
                      },
                    ),
                    const SizedBox(height: 16),
                    LiquidButton(
                      label: widget.canAdd
                          ? (isFr ? 'Ajouter' : 'Add')
                          : (isFr ? 'Ajouté' : 'Added'),
                      onPressed: widget.canAdd
                          ? () {
                              widget.onAdd();
                              Navigator.of(context).pop();
                            }
                          : null,
                    ),
                    const SizedBox(height: 10),
                    _SheetSecondaryButton(
                      label: isFr ? 'Fermer' : 'Close',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetSecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SheetSecondaryButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: AppColors.white.withValues(alpha: 0.06),
          border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
        ),
        child: Text(
          label,
          style: AppTypography.headline.copyWith(
            color: AppColors.label,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
