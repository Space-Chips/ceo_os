import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/services/screen_time_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/app_logger.dart';
import '../../../components/components.dart';
import '../../../components/liquid_button.dart';
import '../../../components/skeleton.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/language_provider.dart';

/// The categories Android blocks by, with the translation key of each name. The keys
/// are the ones native code classifies apps by (SystemPackages.categoryKey).
const Map<String, String> androidBlockCategoryLabelKeys = {
  'social': 'l16_category_social',
  'game': 'l16_category_games',
  'video': 'l16_category_video',
  'audio': 'l16_category_audio',
  'news': 'l16_category_news',
  'productivity': 'l16_category_productivity',
};

class _SelectableApp {
  final String name;
  final String packageName;
  final Uint8List? icon;

  const _SelectableApp({
    required this.name,
    required this.packageName,
    this.icon,
  });
}

class AppSelectionSheet extends StatefulWidget {
  final List<String> initialSelectedPackages;
  final List<String> initialSelectedCategories;
  final bool allowCategories;
  final bool returnSelectedApps;
  final String initialQuery;

  /// Once the phone's apps are read, keeps only the initially selected packages
  /// that are installed. Set where the preselection is a guess, such as the
  /// onboarding's traps, so the counter only counts what can be blocked. A list
  /// the user already holds is left as it is.
  final bool installedPreselectionOnly;

  const AppSelectionSheet({
    super.key,
    this.initialSelectedPackages = const [],
    this.initialSelectedCategories = const [],
    this.allowCategories = true,
    this.returnSelectedApps = false,
    this.initialQuery = '',
    this.installedPreselectionOnly = false,
  });

  @override
  State<AppSelectionSheet> createState() => _AppSelectionSheetState();
}

class _AppSelectionSheetState extends State<AppSelectionSheet> {
  final List<_SelectableApp> _allApps = [];
  final List<_SelectableApp> _filteredApps = [];
  final Set<String> _selectedPackages = {};
  final Set<String> _selectedCategories = {};
  final ScreenTimeService _screenTimeService = ScreenTimeService();
  final TextEditingController _searchCtrl = TextEditingController();

  /// The phone's apps are being read, once, when the sheet opens. The list is
  /// a skeleton meanwhile.
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _selectedPackages.addAll(widget.initialSelectedPackages);
    _selectedCategories.addAll(widget.initialSelectedCategories);
    _searchCtrl.text = widget.initialQuery.trim();
    _loadApps();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadApps() async {
    var loadedApps = const <_SelectableApp>[];
    // Only a read that worked may drop anything: a failed one says nothing about
    // which packages are installed.
    var listed = false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        loadedApps = (await _screenTimeService.listAndroidLaunchableApps())
            .map(
              (app) => _SelectableApp(
                name: app.name,
                packageName: app.packageName,
                icon: app.iconBytes,
              ),
            )
            .toList(growable: false);
        listed = true;
      } catch (error) {
        AppLogger.error('Error loading apps.', error);
      }
    }

    if (!mounted) return;
    _allApps
      ..clear()
      ..addAll(loadedApps);
    // The list is hidden while it loads, so nothing selected so far was picked
    // by the user: what is ticked here is the preselection alone.
    if (listed && widget.installedPreselectionOnly) {
      final installed = {for (final app in loadedApps) app.packageName};
      _selectedPackages.removeWhere((pkg) => !installed.contains(pkg));
    }
    _applyFilter(_searchCtrl.text, shouldRebuild: false);
    setState(() => _isLoading = false);
  }

  String _normalize(String value) => value.trim().toLowerCase();

  int _matchRank(_SelectableApp app, String query) {
    if (query.isEmpty) return 0;
    final name = _normalize(app.name);
    final packageName = _normalize(app.packageName);
    if (name == query) return 0;
    if (name.startsWith(query)) return 1;
    if (packageName == query) return 2;
    if (packageName.startsWith(query)) return 3;
    if (name.contains(' $query')) return 4;
    if (packageName.contains(query)) return 5;
    return 6;
  }

  bool _matches(_SelectableApp app, String query) {
    if (query.isEmpty) return true;
    final normalized = _normalize(query);
    return _normalize(app.name).contains(normalized) ||
        _normalize(app.packageName).contains(normalized);
  }

  void _applyFilter(String rawQuery, {bool shouldRebuild = true}) {
    final query = _normalize(rawQuery);
    final matches = _allApps.where((app) => _matches(app, query)).toList()
      ..sort((left, right) {
        final rank = _matchRank(left, query).compareTo(
          _matchRank(right, query),
        );
        if (rank != 0) return rank;
        return _normalize(left.name).compareTo(_normalize(right.name));
      });

    _filteredApps
      ..clear()
      ..addAll(matches);

    if (shouldRebuild && mounted) {
      setState(() {});
    }
  }

  void _togglePackage(String packageName) {
    setState(() {
      if (_selectedPackages.contains(packageName)) {
        _selectedPackages.remove(packageName);
      } else {
        _selectedPackages.add(packageName);
      }
    });
  }

  void _toggleCategory(String categoryKey) {
    setState(() {
      if (_selectedCategories.contains(categoryKey)) {
        _selectedCategories.remove(categoryKey);
      } else {
        _selectedCategories.add(categoryKey);
      }
    });
  }

  String _t(String key) => context.read<LanguageProvider>().t(key);

  String _selectionSummary() {
    final appCount = _selectedPackages.length;
    final categoryCount = _selectedCategories.length;
    if (appCount == 0 && categoryCount == 0) return _t('l16_no_selection');
    if (categoryCount == 0) {
      return appCount == 1
          ? _t('l16_one_app_selected')
          : _t('l16_apps_selected').replaceAll('{count}', '$appCount');
    }
    if (appCount == 0) {
      return categoryCount == 1
          ? _t('l16_one_category_selected')
          : _t('l16_categories_selected').replaceAll('{count}', '$categoryCount');
    }
    return _t('l16_apps_categories_summary')
        .replaceAll('{apps}', '$appCount')
        .replaceAll('{categories}', '$categoryCount');
  }

  void _saveSelection() {
    final selectedApps = _allApps
        .where((app) => _selectedPackages.contains(app.packageName))
        .map(
          (app) => {
            'name': app.name,
            'packageName': app.packageName,
          },
        )
        .toList(growable: false);

    Navigator.pop(context, {
      'packages': _selectedPackages.toList(),
      'categories': _selectedCategories.toList(),
      if (widget.returnSelectedApps) 'selected_apps': selectedApps,
    });
  }

  @override
  Widget build(BuildContext context) {
    context.watch<LanguageProvider>();
    return Material(
      color: Colors.transparent,
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          decoration: TextDecoration.none,
          decorationColor: Colors.transparent,
        ),
        child: Container(
          height: MediaQuery.of(context).size.height * 0.92,
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.98),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            border: Border(
              top: BorderSide(
                color: AppColors.white.withValues(alpha: 0.06),
                width: 1,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.glassShadow.withValues(alpha: 0.38),
                blurRadius: 40,
                offset: const Offset(0, -10),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            // One light for the sheet: the list and, when the preselection
            // waits on what is installed, the count above it.
            child: Skeleton(
              active: _isLoading,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                    child: Column(
                      children: [
                        Container(
                          width: 42,
                          height: 5,
                          decoration: BoxDecoration(
                            color: AppColors.glassBorder,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.allowCategories
                                        ? _t('l16_choose_distractions')
                                        : _t('l16_choose_apps_to_block'),
                                    style: AppTypography.title3.copyWith(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.label,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _t('l16_search_installed_hint'),
                                    style: AppTypography.footnote.copyWith(
                                      fontSize: 13,
                                      height: 1.35,
                                      color: AppColors.secondaryLabel.withValues(
                                        alpha: 0.82,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: AppColors.white.withValues(alpha: 0.06),
                                ),
                              ),
                              // A preselection that keeps only what is installed
                              // is not counted until the apps are read. The bone
                              // is as long as "3 apps selected", so the hint
                              // beside it wraps as it will once counted.
                              child: BoneSwap(
                                pending: _isLoading &&
                                    widget.installedPreselectionOnly,
                                bone: Bone.text(_summaryStyle, width: 126),
                                child: Text(
                                  _selectionSummary(),
                                  style: _summaryStyle,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        CupertinoSearchTextField(
                          controller: _searchCtrl,
                          autofocus: true,
                          onChanged: _applyFilter,
                          backgroundColor: AppColors.cardRaised.withValues(
                            alpha: 0.78,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          style: AppTypography.body.copyWith(
                            fontSize: 15,
                            color: AppColors.label,
                          ),
                          placeholder: _t('l16_search_apps'),
                          placeholderStyle: AppTypography.body.copyWith(
                            fontSize: 15,
                            color: AppColors.tertiaryLabel,
                          ),
                          prefixInsets: const EdgeInsetsDirectional.only(
                            start: 14,
                          ),
                          suffixInsets: const EdgeInsetsDirectional.only(end: 12),
                        ),
                      ],
                    ),
                  ),
                  if (widget.allowCategories) ...[
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        children: androidBlockCategoryLabelKeys.entries.map((entry) {
                          final isSelected = _selectedCategories.contains(
                            entry.key,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () => _toggleCategory(entry.key),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppColors.primaryOrange.withValues(
                                          alpha: 0.18,
                                        )
                                      : AppColors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: isSelected
                                        ? AppColors.primaryOrange.withValues(
                                            alpha: 0.65,
                                          )
                                        : AppColors.white.withValues(alpha: 0.06),
                                  ),
                                ),
                                child: Text(
                                  _t(entry.value),
                                  style: AppTypography.footnote.copyWith(
                                    fontSize: 12,
                                    color: isSelected
                                        ? AppColors.primaryOrange
                                        : AppColors.secondaryLabel,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(growable: false),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Expanded(
                    child: BoneSwap(
                      pending: _isLoading,
                      bone: const _AppListSkeleton(),
                      child: _buildContent(),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                    decoration: BoxDecoration(
                      color: AppColors.background.withValues(alpha: 0.96),
                      border: Border(
                        top: BorderSide(
                          color: AppColors.white.withValues(alpha: 0.06),
                        ),
                      ),
                    ),
                    // Saving gets the wider share: its label is the long one
                    // ("Enregistrer la sélection"), and at half the bar it was
                    // cut off on every phone.
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            color: AppColors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(16),
                            onPressed: () => Navigator.pop(context),
                            child: Text(
                              _t('cancel'),
                              style: AppTypography.callout.copyWith(
                                color: AppColors.secondaryLabel,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final label = _t('l16_save_selection');
                              return LiquidButton(
                                label: label,
                                onPressed: _saveSelection,
                                fullWidth: true,
                                height: 52,
                                labelStyle: _fitLabel(
                                  context,
                                  label,
                                  AppTypography.callout.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                  // 14 of air each side: a full-width
                                  // button has no padding of its own.
                                  constraints.maxWidth - 28,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// [style] made smaller, down to 13 points, until [text] fits [width] on one
  /// line. A label that already fits keeps its size.
  static TextStyle _fitLabel(
    BuildContext context,
    String text,
    TextStyle style,
    double width,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final natural = painter.width;
    painter.dispose();
    if (natural <= width || width <= 0) return style;
    final size = style.fontSize ?? 16;
    return style.copyWith(fontSize: (size * width / natural).clamp(13, size));
  }

  TextStyle get _summaryStyle => AppTypography.caption1.copyWith(
    fontSize: 11,
    color: AppColors.secondaryLabel,
    fontWeight: FontWeight.w700,
  );

  Widget _buildContent() {
    if (_filteredApps.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  CupertinoIcons.search,
                  color: AppColors.secondaryLabel,
                  size: 26,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _t('l16_no_apps_found'),
                style: AppTypography.title3.copyWith(
                  fontSize: 20,
                  color: AppColors.label,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _t('l16_try_different_app'),
                textAlign: TextAlign.center,
                style: AppTypography.footnote.copyWith(
                  fontSize: 13,
                  height: 1.35,
                  color: AppColors.secondaryLabel.withValues(alpha: 0.82),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return CupertinoScrollbar(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        itemCount: _filteredApps.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final app = _filteredApps[index];
          return _AppRow(
            app: app,
            selected: _selectedPackages.contains(app.packageName),
            onTap: () => _togglePackage(app.packageName),
          );
        },
      ),
    );
  }
}

/// The list before the phone's apps are read: the rows of a full list, each
/// with its icon, name, package and toggle as bones.
class _AppListSkeleton extends StatelessWidget {
  const _AppListSkeleton();

  /// Name and package lengths, as shares of the text column: uneven, like
  /// real apps, the package always the longer of the two.
  static const List<(double, double)> _widths = [
    (0.42, 0.7),
    (0.6, 0.82),
    (0.34, 0.62),
    (0.52, 0.9),
    (0.3, 0.58),
    (0.66, 0.78),
    (0.46, 0.68),
    (0.38, 0.86),
    (0.56, 0.64),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      itemCount: _widths.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) => _AppRow(
        app: null,
        nameWidth: _widths[index].$1,
        packageWidth: _widths[index].$2,
      ),
    );
  }
}

/// One app of the list. Without an [app] (the list not read yet) the icon, the
/// name, the package and the toggle are bones in the same frame.
class _AppRow extends StatelessWidget {
  final _SelectableApp? app;
  final bool selected;
  final VoidCallback? onTap;
  final double nameWidth;
  final double packageWidth;

  const _AppRow({
    required this.app,
    this.selected = false,
    this.onTap,
    this.nameWidth = 0.5,
    this.packageWidth = 0.7,
  });

  @override
  Widget build(BuildContext context) {
    final app = this.app;
    final isSelected = selected;
    final nameStyle = AppTypography.headline.copyWith(
      fontSize: 15,
      color: AppColors.label,
    );
    final packageStyle = AppTypography.footnote.copyWith(
      fontSize: 12,
      color: AppColors.secondaryLabel.withValues(alpha: 0.76),
    );
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primaryOrange.withValues(alpha: 0.1)
              : AppColors.cardBase,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? AppColors.primaryOrange.withValues(alpha: 0.65)
                : AppColors.border,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.glassShadow.withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 8),
              spreadRadius: -12,
            ),
          ],
        ),
        child: Row(
          children: [
            if (app == null)
              const Bone(width: 48, height: 48, radius: 16)
            else
              _AppIconBadge(iconBytes: app.icon, appName: app.name),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (app == null)
                    FractionallySizedBox(
                      widthFactor: nameWidth,
                      child: Bone.text(nameStyle),
                    )
                  else
                    Text(
                      app.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: nameStyle,
                    ),
                  const SizedBox(height: 4),
                  if (app == null)
                    FractionallySizedBox(
                      widthFactor: packageWidth,
                      child: Bone.text(packageStyle),
                    )
                  else
                    Text(
                      app.packageName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: packageStyle,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (app == null)
              const Bone.circle(size: 28)
            else
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primaryOrange
                      : AppColors.white.withValues(alpha: 0.05),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected
                        ? AppColors.primaryOrange
                        : AppColors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Icon(
                  isSelected ? CupertinoIcons.checkmark : CupertinoIcons.add,
                  size: 15,
                  color: isSelected
                      ? AppColors.onAccent
                      : AppColors.secondaryLabel,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AppIconBadge extends StatelessWidget {
  final Uint8List? iconBytes;
  final String appName;

  const _AppIconBadge({required this.iconBytes, required this.appName});

  @override
  Widget build(BuildContext context) {
    final initial = appName.trim().isEmpty
        ? '?'
        : appName.trim().characters.first.toUpperCase();

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.06)),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: iconBytes != null
          // The native icons are 96 px squares: decode them at that width, not at
          // full size, for every row of the list.
          ? Image.memory(
              iconBytes!,
              width: 48,
              height: 48,
              fit: BoxFit.cover,
              cacheWidth: 96,
            )
          : Text(
              initial,
              style: AppTypography.headline.copyWith(
                color: AppColors.label,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}
