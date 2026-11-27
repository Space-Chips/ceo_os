import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';

import '../../../components/glass_card.dart';
import '../../../core/access/access_tier.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

/// One line of the side menu: a label to translate, an icon, and the route it
/// opens.
@immutable
class SideMenuEntry {
  const SideMenuEntry({
    required this.labelKey,
    required this.icon,
    required this.route,
  });

  final String labelKey;
  final IconData icon;
  final String route;
}

/// What the side menu lists for [tier]. One menu for every home; the plan
/// decides what is in it.
///
/// Free and Pro get Settings, Widgets and Stats, and nothing else. God also gets
/// Upgrade, and the System Modules switches, which are passed separately as
/// [SideMenuModules] because they are a live setting rather than a route.
List<SideMenuEntry> sideMenuEntriesFor(AccessTier tier) => [
  const SideMenuEntry(
    labelKey: 'side_menu_settings',
    icon: CupertinoIcons.person_fill,
    route: '/profile',
  ),
  const SideMenuEntry(
    labelKey: 'side_menu_widgets',
    icon: CupertinoIcons.square_grid_2x2_fill,
    route: '/widget-configuration',
  ),
  const SideMenuEntry(
    labelKey: 'side_menu_stats',
    icon: CupertinoIcons.chart_bar_alt_fill,
    route: '/insights',
  ),
  if (tier == AccessTier.god)
    const SideMenuEntry(
      labelKey: 'side_menu_upgrade',
      icon: CupertinoIcons.arrow_up_circle_fill,
      route: '/upgrade',
    ),
];

/// One System Module switch: its id, its translated name and its icon.
@immutable
class SideMenuModule {
  const SideMenuModule({
    required this.moduleId,
    required this.titleKey,
    required this.icon,
  });

  final String moduleId;
  final String titleKey;
  final IconData icon;
}

/// The God-only System Modules switches: what to list, how many may be on at
/// once, and which are on. Their state belongs to the caller: the menu asks
/// [onToggle] and shows whatever the answer says.
@immutable
class SideMenuModules {
  const SideMenuModules({
    required this.options,
    required this.maxActive,
    required this.initialActiveApps,
    required this.onToggle,
  });

  final List<SideMenuModule> options;

  /// How many modules may be on at once. Another switch locks at this count.
  final int maxActive;

  final Set<String> initialActiveApps;
  final Future<bool> Function(String moduleId, bool enabled) onToggle;
}

/// Opens the side menu from the left, the way the Control Center always has.
///
/// Tapping an entry closes the menu first, then calls [onOpen] with its route,
/// so the host decides how the route opens.
Future<void> showSideMenu(
  BuildContext context, {
  required List<SideMenuEntry> entries,
  required void Function(String route) onOpen,
  SideMenuModules? modules,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: AppColors.background.withValues(alpha: 0.72),
    barrierLabel: context.read<LanguageProvider>().t('secondary_menu'),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (sheetContext, _, __) {
      return Align(
        alignment: Alignment.centerLeft,
        child: SideMenu(entries: entries, onOpen: onOpen, modules: modules),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(-1, 0),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      );
    },
  );
}

/// The side menu itself. Use [showSideMenu] to open it.
class SideMenu extends StatefulWidget {
  const SideMenu({
    super.key,
    required this.entries,
    required this.onOpen,
    this.modules,
  });

  final List<SideMenuEntry> entries;
  final void Function(String route) onOpen;
  final SideMenuModules? modules;

  @override
  State<SideMenu> createState() => _SideMenuState();
}

class _SideMenuState extends State<SideMenu> {
  late Set<String> _active;
  final Set<String> _saving = <String>{};

  @override
  void initState() {
    super.initState();
    final modules = widget.modules;
    if (modules == null) {
      _active = <String>{};
      return;
    }
    final known = {for (final option in modules.options) option.moduleId};
    _active = modules.initialActiveApps.where(known.contains).toSet();
  }

  Future<void> _onToggle(
    SideMenuModules modules,
    SideMenuModule option,
    bool value,
  ) async {
    final previous = Set<String>.from(_active);
    setState(() {
      if (value) {
        _active.add(option.moduleId);
      } else {
        _active.remove(option.moduleId);
      }
      _saving.add(option.moduleId);
    });

    final success = await modules.onToggle(option.moduleId, value);
    if (!mounted) return;

    setState(() {
      if (!success) {
        _active = previous;
      }
      _saving.remove(option.moduleId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final screen = MediaQuery.of(context).size;
    final panelWidth = (screen.width * 0.81).clamp(286.0, 352.0);
    final modules = widget.modules;
    return SizedBox(
      width: panelWidth,
      height: screen.height,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.background.withValues(alpha: 0.985),
          borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(24),
          ),
          border: Border(
            right: BorderSide(
              color: AppColors.glassBorder.withValues(alpha: 0.5),
              width: 0.55,
            ),
          ),
        ),
        child: SafeArea(
          top: true,
          child: Stack(
            children: [
              // Passes under the sticky title below.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: ListView(
                  padding: const EdgeInsets.only(top: 96, bottom: 28),
                  children: [
                    for (final entry in widget.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _SheetActionButton(
                          label: language.t(entry.labelKey),
                          icon: entry.icon,
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onOpen(entry.route);
                          },
                        ),
                      ),
                    if (modules != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        language.t('side_menu_modules'),
                        style: AppTypography.subhead.copyWith(
                          fontSize: 13,
                          color: AppColors.tertiaryLabel.withValues(
                            alpha: 0.85,
                          ),
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final option in modules.options)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _ModuleToggleCard(
                            option: option,
                            enabled: _active.contains(option.moduleId),
                            saving: _saving.contains(option.moduleId),
                            locked:
                                !_active.contains(option.moduleId) &&
                                _active.length >= modules.maxActive,
                            onChanged: (value) =>
                                _onToggle(modules, option, value),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
                      child: Row(
                        children: [
                          // Shrinks rather than pushing the close button off
                          // the panel on a narrow screen or a large text size.
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'WakeApp',
                                style: AppTypography.largeTitle.copyWith(
                                  fontSize: 36,
                                  height: 1,
                                  letterSpacing: -0.6,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.label,
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () => Navigator.of(context).pop(),
                            child: Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: AppColors.backgroundLight.withValues(
                                  alpha: 0.34,
                                ),
                                border: Border.all(
                                  color: AppColors.glassBorder.withValues(
                                    alpha: 0.68,
                                  ),
                                  width: 0.75,
                                ),
                              ),
                              child: Icon(
                                CupertinoIcons.xmark,
                                size: 22,
                                color: AppColors.secondaryLabel,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _SheetActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        borderRadius: 18,
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.30),
          width: 0.5,
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: AppColors.backgroundLight.withValues(alpha: 0.55),
                border: Border.all(
                  color: AppColors.glassBorder.withValues(alpha: 0.30),
                  width: 0.5,
                ),
              ),
              child: Icon(icon, size: 18, color: AppColors.secondaryLabel),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: AppTypography.callout.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.label,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              CupertinoIcons.chevron_right,
              size: 16,
              color: AppColors.tertiaryLabel.withValues(alpha: 0.85),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModuleToggleCard extends StatelessWidget {
  final SideMenuModule option;
  final bool enabled;
  final bool saving;
  final bool locked;
  final ValueChanged<bool> onChanged;

  const _ModuleToggleCard({
    required this.option,
    required this.enabled,
    required this.saving,
    required this.onChanged,
    this.locked = false,
  });

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    // Straight from the translation table: a hard-coded English label used to
    // sit in front of this lookup, so the side menu stayed English while the
    // home card behind it was already translated.
    final displayLabel = language.t(option.titleKey);
    return Opacity(
      opacity: locked ? 0.4 : 1,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: (saving || locked) ? null : () => onChanged(!enabled),
        child: GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          borderRadius: 18,
          border: Border.all(
            color: AppColors.glassBorder.withValues(alpha: 0.30),
            width: 0.5,
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: AppColors.backgroundLight.withValues(alpha: 0.55),
                  border: Border.all(
                    color: AppColors.glassBorder.withValues(alpha: 0.30),
                    width: 0.5,
                  ),
                ),
                child: Icon(
                  option.icon,
                  size: 18,
                  color: AppColors.secondaryLabel,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  displayLabel,
                  style: AppTypography.callout.copyWith(
                    fontSize: 15,
                    color: AppColors.label,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (saving)
                CupertinoActivityIndicator(color: AppColors.accent)
              else
                Transform.scale(
                  scale: 0.85,
                  child: CupertinoSwitch(
                    value: enabled,
                    onChanged: locked ? null : onChanged,
                    activeTrackColor: CupertinoColors.systemGrey3,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

