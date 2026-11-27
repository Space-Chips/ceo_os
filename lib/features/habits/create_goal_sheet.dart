import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/providers/language_provider.dart';
import '../../core/repositories/feature_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Standalone goal-creation sheet, shared by the Goals tab ("+ Goal" button,
/// empty state) and the AddHabitSheet's inline "+ Create Goal" actions.
///
/// Returns the created goal's display name, or null if cancelled.
Future<String?> showCreateGoalSheet(BuildContext context) {
  return showCupertinoModalPopup<String?>(
    context: context,
    builder: (_) => const CreateGoalSheet(),
  );
}

/// Objectives store name/icon/note in a single title field, separated by
/// `|||` — same scheme the habits feature has always used.
const String goalFieldSeparator = '|||';

String parseGoalName(String? rawTitle) {
  final raw = (rawTitle ?? '').trim();
  if (raw.isEmpty) return '';
  return raw.split(goalFieldSeparator).first.trim();
}

String serializeGoal({required String name, String icon = '', String note = ''}) {
  final cleanName = name.replaceAll(goalFieldSeparator, ' ').trim();
  final cleanIcon = icon.replaceAll(goalFieldSeparator, ' ').trim();
  final cleanNote = note.replaceAll(goalFieldSeparator, ' ').trim();
  if (cleanIcon.isEmpty && cleanNote.isEmpty) return cleanName;
  return '$cleanName$goalFieldSeparator$cleanIcon$goalFieldSeparator$cleanNote';
}

IconData goalIconData(String? iconName) {
  switch ((iconName ?? '').toLowerCase()) {
    case 'briefcase':
      return CupertinoIcons.briefcase;
    case 'bolt':
      return CupertinoIcons.bolt;
    case 'book':
      return CupertinoIcons.book;
    case 'heart':
      return CupertinoIcons.heart;
    case 'dumbbell':
      return CupertinoIcons.sportscourt;
    case 'chart':
      return CupertinoIcons.chart_bar;
    case 'star':
      return CupertinoIcons.star;
    case 'target':
    default:
      return CupertinoIcons.scope;
  }
}

class CreateGoalSheet extends StatefulWidget {
  const CreateGoalSheet({super.key});

  @override
  State<CreateGoalSheet> createState() => _CreateGoalSheetState();
}

class _CreateGoalSheetState extends State<CreateGoalSheet> {
  static const List<String> _goalIcons = [
    'target',
    'briefcase',
    'bolt',
    'book',
    'heart',
    'dumbbell',
    'chart',
    'star',
  ];

  final FeatureRepository _featureRepository = FeatureRepository();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  String _selectedIcon = 'target';
  bool _creating = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() => _creating = true);
    await _featureRepository.createObjective(
      serializeGoal(
        name: name,
        icon: _selectedIcon,
        note: _noteCtrl.text.trim(),
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop(name);
  }

  String _t(String key) => context.read<LanguageProvider>().t(key);

  @override
  Widget build(BuildContext context) {
    context.watch<LanguageProvider>();
    final media = MediaQuery.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + media.viewInsets.bottom),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.background.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: AppColors.border.withValues(alpha: 0.30),
                width: 0.5,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('habits_create_goal'),
                  style: AppTypography.title2.copyWith(
                    fontSize: 18,
                    color: AppColors.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                _textField(
                  controller: _nameCtrl,
                  placeholder: _t('habits_goal_name_required'),
                  autofocus: true,
                ),
                const SizedBox(height: 12),
                _textField(
                  controller: _noteCtrl,
                  placeholder: _t('habits_goal_precision_optional'),
                  maxLines: 2,
                ),
                const SizedBox(height: 16),
                Text(
                  _t('habits_icon_optional'),
                  style: AppTypography.overline.copyWith(
                    fontSize: 12,
                    letterSpacing: 2,
                    color: AppColors.secondaryLabel.withValues(alpha: 0.6),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: _goalIcons.map((iconName) {
                    final selected = _selectedIcon == iconName;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _selectedIcon = iconName),
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: selected
                              ? AppColors.white.withValues(alpha: 0.1)
                              : AppColors.white.withValues(alpha: 0.04),
                          border: Border.all(
                            color: selected
                                ? AppColors.selectionOutline
                                : AppColors.white.withValues(alpha: 0.08),
                            width: 1,
                          ),
                        ),
                        child: Icon(
                          goalIconData(iconName),
                          size: 30,
                          color: selected
                              ? AppColors.accentIcon
                              : AppColors.secondaryLabel,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        label: _t('cancel'),
                        dark: true,
                        onPressed: _creating
                            ? null
                            : () => Navigator.of(context).pop(null),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _actionButton(
                        label: _creating ? _t('habits_creating') : _t('create'),
                        onPressed: _creating ? null : _create,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String placeholder,
    bool autofocus = false,
    int maxLines = 1,
  }) {
    return CupertinoTextField(
      controller: controller,
      placeholder: placeholder,
      autofocus: autofocus,
      maxLines: maxLines,
      style: AppTypography.body.copyWith(
        fontSize: 15,
        color: AppColors.label,
      ),
      placeholderStyle: AppTypography.body.copyWith(
        fontSize: 15,
        color: AppColors.tertiaryLabel,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.inputBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.inputBorder),
      ),
    );
  }

  Widget _actionButton({
    required String label,
    VoidCallback? onPressed,
    bool dark = false,
  }) {
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(vertical: 13),
      color: dark
          ? AppColors.backgroundLight.withValues(alpha: 0.6)
          : AppColors.white,
      borderRadius: BorderRadius.circular(14),
      onPressed: onPressed,
      child: Text(
        label,
        style: AppTypography.mono.copyWith(
          fontSize: 14,
          color: dark ? AppColors.label : AppColors.black,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
