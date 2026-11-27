import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../first_run/widgets/first_run_beacon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/access/screen_time_home.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../components/components.dart';
import '../../components/usage_access_reason.dart';
import '../../core/models/settings_models.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/repositories/feature_repository.dart';
import '../../core/services/blocked_apps_service.dart';
import '../../core/services/classic_blocking_coordinator.dart';
import '../../core/services/classic_blocking_local_store.dart';
import '../../core/services/picker_chrome.dart';
import '../../core/services/screen_time_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/domain_utils.dart';
import '../control_center_setup/control_center_setup_store.dart';
import '../control_center_setup/onboarding_traps.dart';
import '../../components/ambient_backdrop.dart';
import '../../components/blocked_token_views.dart';
import '../../components/skeleton.dart';
import 'manage_blocked_item_sheet.dart';
import '../screen_time_manager/widgets/app_selection_sheet.dart';

class ScreenTimeScreen extends StatefulWidget {
  final String? initialSection;

  const ScreenTimeScreen({super.key, this.initialSection});

  @override
  State<ScreenTimeScreen> createState() => _ScreenTimeScreenState();
}

class _ScreenTimeScreenState extends State<ScreenTimeScreen>
    with WidgetsBindingObserver {
  static const List<String> _websiteSuggestions = [
    'youtube.com',
    'tiktok.com',
    'instagram.com',
    'facebook.com',
    'x.com',
    'twitter.com',
    'reddit.com',
    'twitch.tv',
    'netflix.com',
    'primevideo.com',
    'discord.com',
    'snapchat.com',
    'pinterest.com',
    'linkedin.com',
    'news.ycombinator.com',
    'google.com',
    'bing.com',
    'duckduckgo.com',
  ];
  final FeatureRepository _repo = FeatureRepository();
  final ScreenTimeService _screenTimeService = ScreenTimeService();
  final ClassicBlockingLocalStore _classicLocalStore =
      ClassicBlockingLocalStore();
  final ClassicBlockingCoordinator _classicCoordinator =
      ClassicBlockingCoordinator();
  final BlockedAppsService _blockedAppsService = BlockedAppsService();
  // Today's time as the native side counts it: the time-left hints on Android read it.
  AndroidTodayUsage _todayUsage = AndroidTodayUsage.empty;
  Timer? _todayUsageTimer;
  final TextEditingController _siteCtrl = TextEditingController();
  final TextEditingController _appCtrl = TextEditingController();
  final GlobalKey _accessSectionKey = GlobalKey();
  final GlobalKey _appsSectionKey = GlobalKey();
  final GlobalKey _sitesSectionKey = GlobalKey();
  final GlobalKey _pausesSectionKey = GlobalKey();
  final GlobalKey _logsSectionKey = GlobalKey();

  List<BlockedApp> _blockedApps = [];
  List<BlockedWebsite> _blockedWebsites = [];
  List<RestPeriod> _restPeriods = [];
  List<Map<String, dynamic>> _logs = [];
  Map<String, ClassicBlockBinding> _appBindings = const {};
  Map<String, ClassicBlockBinding> _websiteBindings = const {};
  bool _adultContentShieldEnabled = false;
  FocusPermissionState _usageAccessState = FocusPermissionState.unknown;

  /// A change is being saved: the controls that start another one wait.
  bool get _saving => _pendingChanges > 0;

  /// Changes asked for and not saved yet, the one being saved included.
  int _pendingChanges = 0;

  /// The last change in line: each change starts when the one before it ends.
  Future<void> _lastChange = Future.value();

  /// The lists have been read once. Until then the page shows its skeleton; a
  /// reload after that (the refresh button, a change saved) keeps the lists on
  /// screen.
  bool _hasLoaded = false;

  /// The traps picked in the onboarding, by id. Read once when the screen opens.
  List<String> _trapIds = const [];
  bool _showAddWebsite = false;
  bool _didJumpToInitialSection = false;

  bool get _isAndroid => Platform.isAndroid;
  String get totalHours {
    final seconds = _logs.fold<int>(
      0,
      (sum, log) => sum + ((log['duration_seconds'] as num?)?.toInt() ?? 0),
    );
    return (seconds / 3600).toStringAsFixed(1);
  }

  String _t(String key) => context.read<LanguageProvider>().t(key);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _takeDeviceCopy();
    _load();
    _loadTraps();
    if (_isAndroid) {
      unawaited(_refreshTodayUsage());
      _todayUsageTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(_refreshTodayUsage()),
      );
    }
  }

  /// What is blocked, as the device holds it, on the first frame (L39). On
  /// iPhone the device is the only copy; [_load] then names the apps and pushes
  /// the blocks to the system behind it.
  void _takeDeviceCopy() {
    final apps = _repo.peekBlockedApps();
    final websites = _repo.peekBlockedWebsites();
    final rests = _repo.peekRestPeriods();
    final appBindings = _classicLocalStore.peekAppBindings();
    final websiteBindings = _classicLocalStore.peekWebsiteBindings();
    if (apps == null ||
        websites == null ||
        rests == null ||
        appBindings == null ||
        websiteBindings == null) {
      return;
    }
    final sites = _splitShield(websites);
    _showLists(
      apps: apps,
      plainSites: sites.plain,
      adultShield: sites.adultShield,
      appBindings: appBindings,
      websiteBindings: websiteBindings,
    );
    _restPeriods = rests;
    _hasLoaded = true;
  }

  /// Back from the Settings the Android permission cards send the user to: the
  /// switch may have changed, so the three states are read again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshAndroidPermissions());
      unawaited(_refreshTodayUsage());
    }
  }

  Future<void> _refreshTodayUsage() async {
    if (!_isAndroid || !mounted) return;
    final usage = await _screenTimeService.getTodayUsage();
    if (mounted) setState(() => _todayUsage = usage);
  }

  Future<void> _refreshAndroidPermissions() async {
    if (!_isAndroid || !mounted) return;
    final usageAccess =
        await _screenTimeService.getUsageAccessPermissionState();
    if (!mounted) return;
    setState(() {
      _usageAccessState = usageAccess;
    });
  }

  /// The traps are read once: nothing on this screen changes them.
  Future<void> _loadTraps() async {
    try {
      final store = await ControlCenterSetupStore.create();
      final choices = await store.loadChoices();
      if (!mounted) return;
      setState(() => _trapIds = choices.trapIds);
    } catch (error) {
      AppLogger.warning('Could not read the traps for the blocked list. $error');
    }
  }

  /// The names of the picked traps, as the blocked list spells them out.
  String get _trapNames => [
    for (final id in _trapIds) ?OnboardingTraps.byId(id)?.name,
  ].join(', ');

  Future<void> _setAdultContentShieldEnabled(bool enabled) async {
    if (_saving) return;
    // Turning the shield ON is one tap. Turning it OFF goes through the same
    // two-step flow as removing a blocked app or site: the whole point of this
    // protection is to outlast the impulse that wants it gone, and a switch
    // that flips back instantly protects nobody.
    if (enabled) {
      await _runMutation(() => _repo.setAdultContentShieldEnabled(true));
      return;
    }
    await _confirmRemoveBlockedItem(
      label: _t('l16_porn_blocker'),
      onConfirm: () {
        _runMutation(() => _repo.setAdultContentShieldEnabled(false));
      },
    );
  }

  void _jumpToInitialSectionIfNeeded() {
    if (_didJumpToInitialSection) return;
    final key = _sectionKeyFor(widget.initialSection);
    if (key == null) return;
    final context = key.currentContext;
    if (context == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _jumpToInitialSectionIfNeeded();
      });
      return;
    }

    _didJumpToInitialSection = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
    });
  }

  GlobalKey? _sectionKeyFor(String? section) {
    switch ((section ?? '').trim().toLowerCase()) {
      case 'access':
        return _accessSectionKey;
      case 'apps':
        return _appsSectionKey;
      case 'websites':
        return _sitesSectionKey;
      case 'pauses':
        return _pausesSectionKey;
      case 'logs':
      case 'usage':
        return _logsSectionKey;
      default:
        return null;
    }
  }

  Future<void> _handleUsageAccess() async {
    if (_saving) return;
    if (_usageAccessState == FocusPermissionState.approved) {
      await _showNotice(
        title: _t('screen_time_usage_access_enabled'),
        message: _t('screen_time_usage_access_enabled_message'),
      );
      return;
    }
    if (!await confirmUsageAccessReason(context)) return;
    await _screenTimeService.openUsageAccessSettings();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _todayUsageTimer?.cancel();
    _siteCtrl.dispose();
    _appCtrl.dispose();
    super.dispose();
  }

  List<String> _filteredWebsiteSuggestions(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    return _websiteSuggestions
        .where((domain) => domain.contains(needle))
        .toList(growable: false);
  }

  bool _canSubmitWebsiteInput() {
    final normalized = normalizeDomainInput(
      _siteCtrl.text,
      allowedSpecialValues: {FeatureRepository.adultContentShieldMarker},
    );
    if (normalized == null) return false;
    return true;
  }

  Widget _websiteSuggestionTile(String domain) {
    return GestureDetector(
      onTap: _saving
          ? null
          : () async {
              _siteCtrl.text = domain;
              await _addBlockedWebsite(overrideDomain: domain);
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.pillBackground,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.pillBorder, width: 1),
        ),
        child: Row(
          children: [
            Icon(
              CupertinoIcons.globe,
              size: 14,
              color: AppColors.secondaryLabel,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                domain,
                style: AppTypography.callout.copyWith(
                  fontSize: 14,
                  color: AppColors.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(
              CupertinoIcons.add,
              size: 14,
              color: AppColors.secondaryLabel.withValues(alpha: 0.8),
            ),
          ],
        ),
      ),
    );
  }

  /// Whether a stored name is a stand-in rather than a real app name.
  ///
  /// This decides whether [_upgradeIosBlockedAppNames] bothers asking the
  /// system for the real name, so anything it fails to recognise is frozen
  /// under a placeholder forever — and then announced by the daily-limit
  /// notification. Placeholders are numbered ("Blocked app 3"), hence the
  /// trailing-digit strip, and they exist in both locales, hence the French
  /// entries. A test keeps this list and the translated copy in sync.
  bool _isGenericAppName(String? value) {
    var normalized = (value ?? '').trim().toLowerCase();
    if (normalized.isEmpty) return true;
    normalized = normalized
        .replaceAll(RegExp(r'\s+\d+$'), '')
        .trim();
    const generic = {
      'unknown app',
      'blocked app',
      'selected app',
      'app bloquée',
      'app inconnue',
      // The rendered form of a missing translation key, which is what shipped
      // before those keys existed. Stored names from that build still exist.
      'screen time blocked app',
      'screen time unknown app',
    };
    return generic.contains(normalized);
  }

  String _prettyBundleLabel(String bundleIdentifier) {
    final trimmed = bundleIdentifier.trim();
    if (trimmed.isEmpty) return '';
    final tail = trimmed.split('.').last.trim();
    if (tail.isEmpty) return trimmed;
    final withSpaces = tail.replaceAllMapped(
      RegExp(r'([a-z])([A-Z])'),
      (m) => '${m.group(1)} ${m.group(2)}',
    );
    return withSpaces.isEmpty ? trimmed : withSpaces;
  }

  String _formatDailyLimit(int minutes) {
    if (minutes <= 0) return _t('l16_always');
    if (minutes < 60) return '${minutes}m';
    final h = minutes ~/ 60;
    final r = minutes % 60;
    return r == 0 ? '${h}h' : '${h}h${r.toString().padLeft(2, '0')}';
  }

  /// What the row says on its right-hand side.
  ///
  /// A site with a daily limit is not blocked until that limit is spent, and
  /// nothing on screen used to say so — the row looked identical whether the
  /// block was live or still hours away. Showing the time left is what closes
  /// that gap.
  String _blockedItemHint({required String entityName, required int limitMinutes,
      required bool isWebsite, String? nativeSelector}) {
    if (limitMinutes <= 0) return _t('l16_always');
    final used = _usedMinutesForEntity(
      entityName: entityName,
      isWebsite: isWebsite,
      nativeSelector: nativeSelector,
    );
    final remaining = _remainingMinutes(
      limitMinutes: limitMinutes,
      usedMinutes: used,
    );
    if (remaining <= 0) return _t('l16_blocked');
    final left = _formatDailyLimit(remaining);
    return _t('l16_time_left').replaceAll('{time}', left);
  }

  String _displayNameForBlockedWebsite(BlockedWebsite site) {
    final domain = site.urlDomain?.trim();
    if (domain != null && domain.isNotEmpty && !domain.startsWith('selected-website-')) {
      return domain;
    }
    final binding = _websiteBindings[site.id]?.nativeIdentifier?.trim();
    if (binding != null && binding.isNotEmpty) return binding;
    return _t('l16_selected_website');
  }

  /// A category row is named after the category, in the language now on screen.
  String _categoryName(String key) => _t(androidBlockCategoryLabelKeys[key] ?? key);

  String _displayNameForBlockedApp(BlockedApp app) {
    final selector = _appBindings[app.id]?.nativeIdentifier?.trim();
    final categoryKey = selector == null ? null : androidCategoryKeyOf(selector);
    if (categoryKey != null) return _categoryName(categoryKey);
    final explicit = app.appName?.trim();
    if (explicit != null &&
        explicit.isNotEmpty &&
        !_isGenericAppName(explicit)) {
      return explicit;
    }
    final bundle = _appBindings[app.id]?.nativeIdentifier?.trim();
    if (bundle != null && bundle.isNotEmpty) {
      return _prettyBundleLabel(bundle);
    }
    return explicit?.isNotEmpty == true
        ? explicit!
        : _t('screen_time_unknown_app');
  }

  String _resolvedAppLabel(IosFamilyActivitySelection selection) {
    final preferred = selection.preferredLabel?.trim();
    if (preferred != null &&
        preferred.isNotEmpty &&
        !_isGenericAppName(preferred)) {
      return preferred;
    }
    final bundle = selection.bundleIdentifier?.trim();
    if (bundle != null && bundle.isNotEmpty) {
      final pretty = _prettyBundleLabel(bundle);
      if (pretty.isNotEmpty) return pretty;
    }
    return _t('screen_time_blocked_app');
  }

  Future<ClassicBlockingSyncResult> _syncClassicNative({
    required List<BlockedApp> apps,
    required List<BlockedWebsite> websites,
    required List<RestPeriod> rests,
    required bool adultShieldEnabled,
  }) {
    return _classicCoordinator.syncNativeState(
      apps: apps,
      websites: websites,
      restPeriods: rests,
      adultShieldEnabled: adultShieldEnabled,
    );
  }

  Future<void> _openAndroidBlockedAppsEditor() async {
    if (_saving || !_isAndroid) return;

    // Package rows and category rows are told apart by their selector, and each
    // kind is diffed on its own.
    final currentByPackage = <String, BlockedApp>{};
    final currentByCategory = <String, BlockedApp>{};
    for (final app in _blockedApps) {
      final selector = _appBindings[app.id]?.nativeIdentifier?.trim();
      if (selector == null || selector.isEmpty) continue;
      final categoryKey = androidCategoryKeyOf(selector);
      if (categoryKey != null) {
        currentByCategory.putIfAbsent(categoryKey, () => app);
      } else {
        currentByPackage.putIfAbsent(selector, () => app);
      }
    }

    // Until something is blocked, the editor opens with the traps picked in the
    // onboarding already ticked, and only the ones installed here stay ticked.
    final fromTraps = currentByPackage.isEmpty && currentByCategory.isEmpty;
    final initialPackages = fromTraps
        ? OnboardingTraps.androidPackagesFor(_trapIds)
        : currentByPackage.keys.toList(growable: false);

    final result = await showCupertinoModalPopup<Map<String, dynamic>>(
      context: context,
      builder: (_) => AppSelectionSheet(
        returnSelectedApps: true,
        initialQuery: '',
        initialSelectedPackages: initialPackages,
        initialSelectedCategories: currentByCategory.keys.toList(growable: false),
        installedPreselectionOnly: fromTraps,
      ),
    );
    final selectedCategories =
        (result?['categories'] as List?)?.whereType<String>().toSet() ??
        const <String>{};
    final selectedApps =
        (result?['selected_apps'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList(growable: false) ??
        const <Map<String, dynamic>>[];

    if (result == null) return;

    final desiredByPackage = <String, Map<String, dynamic>>{};
    for (final app in selectedApps) {
      final packageName = (app['packageName'] as String?)?.trim();
      if (packageName == null || packageName.isEmpty) continue;
      desiredByPackage[packageName] = app;
    }

    final currentPackages = currentByPackage.keys.toSet();
    final desiredPackages = desiredByPackage.keys.toSet();
    final toAdd = desiredPackages.difference(currentPackages).toList()..sort();
    final toRemove = currentPackages.difference(desiredPackages).toList()
      ..sort();
    final currentCategories = currentByCategory.keys.toSet();
    final categoriesToAdd = selectedCategories.difference(currentCategories).toList()
      ..sort();
    final categoriesToRemove = currentCategories.difference(selectedCategories).toList()
      ..sort();

    if (toAdd.isEmpty &&
        toRemove.isEmpty &&
        categoriesToAdd.isEmpty &&
        categoriesToRemove.isEmpty) {
      return;
    }

    var added = 0;
    var removed = 0;

    await _runMutation(() async {
      for (final packageName in toRemove) {
        final app = currentByPackage[packageName];
        if (app == null) continue;
        await _repo.deleteBlockedApp(app.id);
        await _classicLocalStore.removeAppBinding(app.id);
        removed++;
      }
      for (final key in categoriesToRemove) {
        final app = currentByCategory[key];
        if (app == null) continue;
        await _repo.deleteBlockedApp(app.id);
        await _classicLocalStore.removeAppBinding(app.id);
        removed++;
      }

      for (final packageName in toAdd) {
        final selected = desiredByPackage[packageName];
        if (selected == null) continue;
        final displayName =
            (selected['name'] as String?)?.trim().isNotEmpty == true
            ? (selected['name'] as String).trim()
            : packageName;
        final record = await _blockedAppsService.create(
          name: displayName,
          nativeIdentifier: packageName,
        );
        if (record == null) continue;
        added++;
      }

      for (final key in categoriesToAdd) {
        final record = await _blockedAppsService.create(
          name: _categoryName(key),
          nativeIdentifier: '$androidCategorySelectorPrefix$key',
        );
        if (record == null) continue;
        added++;
      }
    });

    if (!mounted || (added == 0 && removed == 0)) return;

    final parts = <String>[
      if (added > 0)
        added == 1
            ? _t('screen_time_one_app_added')
            : "$added ${_t('screen_time_apps_added')}",
      if (removed > 0)
        removed == 1
            ? _t('screen_time_one_app_removed')
            : "$removed ${_t('screen_time_apps_removed')}",
    ];
    await _showNotice(
      title: _t('screen_time_blocked_apps_updated'),
      message: '${parts.join(' · ')}.',
    );
  }

  Future<void> _addBlockedApp() async {
    if (_saving) return;

    if (Platform.isAndroid) {
      await _openAndroidBlockedAppsEditor();
      return;
    }

    if (Platform.isIOS) {
      final authorized = await _screenTimeService.isAuthorized();
      if (!authorized) {
        final granted = await _screenTimeService.requestPermissions();
        if (!granted) {
          await _showNotice(
            title: _t('screen_time_permissions_required'),
            message: _t('screen_time_permissions_required_apps_message'),
          );
          return;
        }
      }
      // Use the picker variant that preserves appName + bundleIdentifier so
      // each selected app keeps its real display label. The bare
      // `openFamilyActivityPicker()` (List<String>) loses that metadata and
      // falls back to the generic "Selected app" placeholder.
      final selections = await _screenTimeService
          .openFamilyActivityPickerWithMetadata(
            chrome: PickerChrome.apps(context.read<LanguageProvider>()),
          );
      final picked = (selections ?? [])
          .where((s) => s.payload.trim().isNotEmpty)
          .toList(growable: false);
      if (picked.isEmpty) {
        await _showNotice(
          title: _t('l16_selection_canceled'),
          message: _t('l16_select_app_hint'),
        );
        return;
      }

      final appBindings = await _classicLocalStore.loadAppBindings();
      final newlyCreatedIds = <String>[];
      await _runMutation(() async {
        final existingPayloads = _blockedApps
            .map((app) => appBindings[app.id]?.nativePayload?.trim())
            .whereType<String>()
            .where((p) => p.isNotEmpty)
            .toSet();
        for (final selected in picked) {
          final payload = selected.payload.trim();
          if (payload.isEmpty || existingPayloads.contains(payload)) continue;
          final resolvedLabel = _resolvedAppLabel(selected);
          final record = await _blockedAppsService.create(
            name: resolvedLabel,
            nativeIdentifier: selected.bundleIdentifier,
            nativePayload: payload,
          );
          if (record == null) continue;
          existingPayloads.add(payload);
          newlyCreatedIds.add(record.id);
        }
      });

      // Direct the user to pick a daily duration for each app they just
      // added. Sequential modal opens — the next sheet only fires after
      // they close the previous one.
      for (final id in newlyCreatedIds) {
        if (!mounted) break;
        BlockedApp? app;
        for (final a in _blockedApps) {
          if (a.id == id) {
            app = a;
            break;
          }
        }
        if (app == null) continue;
        await _openManageBlockedApp(app, isInitialSetup: true);
      }
      return;
    }

    return;
  }

  /// Adds the typed (or suggested) site and opens its settings.
  ///
  /// One tap, one site: taps that land while the permission is checked are
  /// dropped here, before [_runMutation] has set [_saving].
  Future<void> _addBlockedWebsite({String? overrideDomain}) async {
    if (_saving || _addingSite) return;
    final value = (overrideDomain ?? _siteCtrl.text).trim();
    if (value.isEmpty) return;
    _addingSite = true;
    try {
      await _addSite(value);
    } finally {
      _addingSite = false;
    }
  }

  bool _addingSite = false;

  Future<void> _addSite(String value) async {
    // Websites are typed, not picked.
    //
    // iOS used to require a trip through `FamilyActivityPicker` before a site
    // could be saved — but that picker's website section only lists domains the
    // system already knows about, and on a fresh device it is **empty**. So the
    // flow was: type a domain, open a picker with nothing in it, get told the
    // selection was cancelled, add nothing. It could not succeed.
    //
    // No token is needed: the native side already blocks plain domains
    // (`WebDomain(domain:)` in `AppDelegate.applyEffectiveShield`), fed from the
    // binding's `nativeIdentifier`. That identifier was never being written
    // here, which is the second half of why blocking a site did nothing.
    if (Platform.isIOS) {
      final authorized = await _screenTimeService.isAuthorized();
      if (!authorized) {
        final granted = await _screenTimeService.requestPermissions();
        if (!granted) {
          await _showNotice(
            title: _t('screen_time_permissions_required'),
            message: _t('l16_permissions_first_message'),
          );
          return;
        }
      }
    }

    final normalized = normalizeDomainInput(
      value,
      allowedSpecialValues: {FeatureRepository.adultContentShieldMarker},
    );
    if (normalized == null) return;

    String? createdId;
    await _runMutation(() async {
      final record = await _repo.createBlockedWebsiteRecord(normalized);
      if (record == null) return;
      // The domain *is* the binding: it is what reaches the shield.
      await _classicLocalStore.saveWebsiteBinding(
        rowId: record.id,
        nativeIdentifier: normalized,
      );
      createdId = record.id;
    });

    if (createdId == null || !mounted) return;
    // The site is in the list now: the field closes behind the sheet rather
    // than after it.
    _siteCtrl.clear();
    setState(() => _showAddWebsite = false);
    BlockedWebsite? site;
    for (final s in _blockedWebsites) {
      if (s.id == createdId) {
        site = s;
        break;
      }
    }
    if (site != null) {
      await _openManageBlockedWebsite(site, isInitialSetup: true);
    }
  }

  /// Reads the lists and shows them, then brings the system in line behind
  /// them (L43). On iPhone every list is on the device, so the read is
  /// instant; the shield, which takes the system far longer to rewrite, never
  /// holds the page up. A change saved as the page closes still reaches the
  /// shield: only the showing needs the page.
  Future<void> _load() async {
    final load = ++_loads;
    final List<BlockedApp> apps;
    final List<BlockedWebsite> websites;
    final List<RestPeriod> rests;
    final FocusPermissionState usageAccessState;
    final Map<String, ClassicBlockBinding> appBindings;
    final Map<String, ClassicBlockBinding> websiteBindings;
    final List<Map<String, dynamic>> logs;
    try {
      final appsFuture = _repo.getBlockedApps();
      final websitesFuture = _repo.getBlockedWebsites();
      final restFuture = _repo.getRestPeriods();
      final usageAccessFuture = _isAndroid
          ? _screenTimeService.getUsageAccessPermissionState()
          : Future.value(FocusPermissionState.unknown);
      final appBindingsFuture = _classicLocalStore.loadAppBindings();
      final websiteBindingsFuture = _classicLocalStore.loadWebsiteBindings();
      final logsFuture = _repo.getScreenTimeLogs(days: 14);

      apps = await appsFuture;
      websites = await websitesFuture;
      rests = await restFuture;
      usageAccessState = await usageAccessFuture;
      appBindings = await appBindingsFuture;
      websiteBindings = await websiteBindingsFuture;
      logs = await logsFuture;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasLoaded = true;
      });
      _showNotice(
        title: _t('screen_time_sync_failed'),
        message: _isAndroid
            ? _t('screen_time_sync_failed_android_message')
            : _t('screen_time_sync_failed_ios_message'),
      );
      return;
    }

    // A later read has started (the refresh button, a change saved meanwhile):
    // it shows and pushes the newer lists, and these must not come after them.
    if (load != _loads) return;
    final sites = _splitShield(websites);
    if (mounted) {
      setState(() {
        _showLists(
          apps: apps,
          plainSites: sites.plain,
          adultShield: sites.adultShield,
          appBindings: appBindings,
          websiteBindings: websiteBindings,
        );
        _restPeriods = rests;
        _logs = logs;
        _usageAccessState = usageAccessState;
        _hasLoaded = true;
      });
      _jumpToInitialSectionIfNeeded();
    }
    // The first-run guide reads blocked apps and sites straight from the
    // repository, and nothing else would tell it they changed — blocking an
    // app ticked nothing until the user happened to navigate away.
    reportFirstRunDataChange();
    unawaited(
      _bringSystemInLine(
        apps: apps,
        plainSites: sites.plain,
        adultShield: sites.adultShield,
        rests: rests,
      ),
    );
  }

  /// Puts these lists on screen, inside a setState or before the first frame,
  /// with the bindings of the rows still listed.
  void _showLists({
    required List<BlockedApp> apps,
    required List<BlockedWebsite> plainSites,
    required bool adultShield,
    required Map<String, ClassicBlockBinding> appBindings,
    required Map<String, ClassicBlockBinding> websiteBindings,
  }) {
    _blockedApps = apps;
    _blockedWebsites = plainSites;
    _adultContentShieldEnabled = adultShield;
    _appBindings = {
      for (final app in apps)
        if (appBindings[app.id] != null) app.id: appBindings[app.id]!,
    };
    _websiteBindings = {
      for (final site in plainSites)
        if (websiteBindings[site.id] != null) site.id: websiteBindings[site.id]!,
    };
    _listsShown++;
  }

  /// The sites as the repository lists them, split into the plain sites and
  /// the adult shield, which rides in the list as a marker row and is shown by
  /// its own switch.
  static ({List<BlockedWebsite> plain, bool adultShield}) _splitShield(
    List<BlockedWebsite> websites,
  ) {
    bool isShield(BlockedWebsite site) =>
        (site.urlDomain ?? '').trim() ==
        FeatureRepository.adultContentShieldMarker;
    return (
      plain: websites.where((s) => !isShield(s)).toList(growable: false),
      adultShield: websites.any(isShield),
    );
  }

  /// Counts the lists put on screen, so a late answer from the system never
  /// replaces lists newer than the ones it was asked about.
  int _listsShown = 0;

  /// Counts the reads started by [_load].
  int _loads = 0;

  /// Pushes these lists, just read, to the system's shield. Then, if they are
  /// still the ones on screen, shows what the sync filled in: the tokens it
  /// derived, and the names and domains the system can now resolve for rows
  /// that had none.
  Future<void> _bringSystemInLine({
    required List<BlockedApp> apps,
    required List<BlockedWebsite> plainSites,
    required bool adultShield,
    required List<RestPeriod> rests,
  }) async {
    final shown = _listsShown;
    try {
      await _syncClassicNative(
        apps: apps,
        websites: plainSites,
        rests: rests,
        adultShieldEnabled: adultShield,
      );
      if (!mounted || shown != _listsShown) return;
      final appBindings = await _classicLocalStore.loadAppBindings();
      final websiteBindings = await _classicLocalStore.loadWebsiteBindings();
      final namedApps = await _upgradeIosBlockedAppNames(
        apps: apps,
        appBindings: appBindings,
      );
      final namedSites = await _upgradeIosBlockedWebsiteDomains(
        websites: plainSites,
        websiteBindings: websiteBindings,
      );
      if (!mounted || shown != _listsShown) return;
      final namedPlainSites = namedSites == null
          ? plainSites
          : _splitShield(namedSites).plain;
      setState(() {
        _showLists(
          apps: namedApps ?? apps,
          plainSites: namedPlainSites,
          adultShield: adultShield,
          appBindings: appBindings,
          websiteBindings: websiteBindings,
        );
      });
      // A name the system has just resolved goes into the limit
      // notifications, which read the names the shield was handed.
      if (namedApps != null || namedSites != null) {
        await _syncClassicNative(
          apps: namedApps ?? apps,
          websites: namedPlainSites,
          rests: rests,
          adultShieldEnabled: adultShield,
        );
      }
    } catch (error) {
      AppLogger.error('Could not bring the Screen Time shield in line.', error);
    }
  }

  Future<List<BlockedApp>?> _upgradeIosBlockedAppNames({
    required List<BlockedApp> apps,
    required Map<String, ClassicBlockBinding> appBindings,
  }) async {
    if (!Platform.isIOS || apps.isEmpty) return null;

    var changed = false;
    for (final app in apps) {
      if (!_isGenericAppName(app.appName)) continue;
      final binding = appBindings[app.id];
      final payload = binding?.nativePayload?.trim();
      if (payload == null || payload.isEmpty) continue;

      final described = await _screenTimeService.describeAppSelectionPayload(
        payload,
      );
      final resolvedName = described?.preferredLabel?.trim();
      final bindingBundle = binding?.nativeIdentifier?.trim();
      final bundleFallback = (bindingBundle != null && bindingBundle.isNotEmpty)
          ? _prettyBundleLabel(bindingBundle)
          : null;
      final effectiveName = (resolvedName != null && resolvedName.isNotEmpty)
          ? resolvedName
          : bundleFallback;
      if (effectiveName == null || effectiveName.isEmpty) continue;
      if (effectiveName == app.appName?.trim()) continue;

      await _repo.updateBlockedAppName(app.id, effectiveName);
      changed = true;
    }

    if (!changed) return null;
    return _repo.getBlockedApps();
  }

  Future<List<BlockedWebsite>?> _upgradeIosBlockedWebsiteDomains({
    required List<BlockedWebsite> websites,
    required Map<String, ClassicBlockBinding> websiteBindings,
  }) async {
    if (!Platform.isIOS || websites.isEmpty) return null;

    var changed = false;
    for (final website in websites) {
      final currentDomain = website.urlDomain?.trim();
      if (currentDomain != null && currentDomain.isNotEmpty) continue;
      final payload = websiteBindings[website.id]?.nativePayload?.trim();
      if (payload == null || payload.isEmpty) continue;
      final described = await _screenTimeService.describeWebsiteSelectionPayload(
        payload,
      );
      final resolved = described?.domain?.trim();
      if (resolved == null || resolved.isEmpty) continue;
      final normalized = normalizeDomainInput(resolved) ?? resolved;
      if (normalized.trim().isEmpty) continue;
      await _repo.updateBlockedWebsiteDomain(website.id, normalized);
      changed = true;
    }

    if (!changed) return null;
    return _repo.getBlockedWebsites();
  }

  /// Saves a change, then shows the lists as they now stand. The system's
  /// shield follows behind them ([_load]): the page answers at once, and the
  /// syncs that used to follow every change, one from here, one from the hub
  /// below, one more as a safety, are a single one in the coordinator (L43).
  ///
  /// Changes are saved one after the other, never dropped: a settings sheet
  /// closes before its change is saved, and the next sheet may save its own
  /// while the first is still being written.
  Future<void> _runMutation(Future<void> Function() action) {
    if (mounted) {
      setState(() => _pendingChanges++);
    } else {
      _pendingChanges++;
    }
    final change = _lastChange.then((_) => _saveChange(action));
    _lastChange = change;
    return change;
  }

  /// One change, saved even if the page has closed meanwhile; only what it
  /// shows needs the page. Never throws: a failure is told on the page.
  Future<void> _saveChange(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (_) {
      if (mounted) {
        _showNotice(
          title: _t('screen_time_action_failed'),
          message: _t('please_try_again'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _pendingChanges--);
      } else {
        _pendingChanges--;
      }
    }
  }

  Future<void> _showNotice({required String title, required String message}) {
    return showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(message),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: Text(_t('ok')),
          ),
        ],
      ),
    );
  }

  RestPeriod? _activeRestPeriod() {
    final now = DateTime.now();
    for (final period in _restPeriods) {
      if (_isRestActive(period, now)) {
        return period;
      }
    }
    return null;
  }

  List<RestPeriod> _scheduledRestPeriods() {
    final now = DateTime.now();
    return _restPeriods
        .where((period) => _isScheduledRest(period, now))
        .toList();
  }

  bool _isRestActive(RestPeriod period, DateTime now) {
    final start = period.startTime;
    final end = period.endTime;
    if (end != null && !end.isAfter(now)) return false;
    if (start != null) {
      return !start.isAfter(now);
    }
    return period.active;
  }

  bool _isScheduledRest(RestPeriod period, DateTime now) {
    final start = period.startTime;
    final end = period.endTime;
    if (start == null || end == null) return false;
    if (!end.isAfter(start)) return false;
    return start.isAfter(now);
  }

  bool _isCompletedRest(RestPeriod period, DateTime now) {
    final end = period.endTime;
    if (end == null) return false;
    return !end.isAfter(now);
  }

  String _todayKey() => DateFormat('yyyy-MM-dd').format(DateTime.now());

  int _usedMinutesForEntity({
    required String entityName,
    required bool isWebsite,
    String? nativeSelector,
  }) {
    if (_isAndroid) {
      return _androidUsedMinutes(nativeSelector ?? entityName, isWebsite: isWebsite);
    }
    final normalized = entityName.trim().toLowerCase();
    if (normalized.isEmpty) return 0;
    final today = _todayKey();
    var seconds = 0;
    for (final log in _logs) {
      final date = (log['date'] ?? '').toString().split('T').first;
      if (date != today) continue;

      final type = (log['entity_type'] ?? '').toString().toLowerCase().trim();
      final name = (log['entity_name'] ?? '').toString().toLowerCase().trim();
      final matchesType = isWebsite
          ? (type.contains('web') || type.contains('site') || type.isEmpty)
          : (type.contains('app') ||
                type.contains('application') ||
                type.isEmpty);
      if (!matchesType) continue;

      final matchesName = isWebsite
          ? name.contains(normalized)
          : (name == normalized || name.contains(normalized));
      if (!matchesName) continue;
      seconds += (log['duration_seconds'] as num?)?.toInt() ?? 0;
    }
    return seconds ~/ 60;
  }

  /// The time today on Android, from the native count. A category row is selected by
  /// `category:<key>`, and a website is matched on its domain, without a leading www.
  int _androidUsedMinutes(String selector, {required bool isWebsite}) {
    final key = selector.trim();
    if (key.isEmpty) return 0;
    final int? millis;
    if (isWebsite) {
      final domain = key.toLowerCase().replaceFirst(RegExp(r'^www\d*\.'), '');
      millis = _todayUsage.websitesMillis[domain];
    } else {
      final categoryKey = androidCategoryKeyOf(key);
      millis = categoryKey != null
          ? _todayUsage.categoriesMillis[categoryKey]
          : _todayUsage.packagesMillis[key];
    }
    return (millis ?? 0) ~/ 60000;
  }

  int _remainingMinutes({required int limitMinutes, required int usedMinutes}) {
    final remaining = limitMinutes - usedMinutes;
    return remaining < 0 ? 0 : remaining;
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    context.watch<LanguageProvider>().languageCode;
    return _modernBlockingScaffold();
  }

  Widget _modernBlockingScaffold() {
    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      navigationBar: CupertinoNavigationBar(
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => goToScreenTimeHome(context),
          child: Icon(
            CupertinoIcons.chevron_left,
            color: AppColors.secondaryLabel,
            size: 22,
          ),
        ),
        middle: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 285),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _isAndroid
                  ? _t('l20_blocking_title')
                  : _t('screen_time_control_title'),
              maxLines: 1,
              style: AppTypography.mono.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: AppColors.label,
              ),
            ),
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _saving ? null : _load,
          child: Icon(
            CupertinoIcons.refresh,
            color: _saving ? AppColors.tertiaryLabel : AppColors.secondaryLabel,
            size: 22,
          ),
        ),
        backgroundColor: AppColors.background.withValues(alpha: 0.82),
        border: null,
      ),
      child: AmbientBackdrop(
        child: SkeletonSwap(
          loading: !_hasLoaded,
          skeleton: (_) => _modernBlockingSkeleton(),
          child: (_) => SafeArea(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  children: [
                    _modernSectionTitle(
                      key: _appsSectionKey,
                      title: _t('l16_blocked_apps'),
                      onAdd: _saving ? null : _addBlockedApp,
                    ),
                    const SizedBox(height: 10),
                    _chooseAppsCard(),
                    if (_isAndroid && _usageAccessLostWithLimits()) ...[
                      const SizedBox(height: 10),
                      _usageAccessLostCard(),
                    ],
                    if (_blockedApps.isEmpty && _trapIds.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        _t('l19_traps_list').replaceFirst('{apps}', _trapNames),
                        style: AppTypography.subhead.copyWith(
                          fontSize: 13,
                          color: AppColors.secondaryLabel,
                        ),
                      ),
                    ],
                    if (_blockedApps.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ..._blockedApps.map((app) {
                        final fallback = _displayNameForBlockedApp(app);
                        final payload = _appBindings[app.id]?.nativePayload?.trim();
                        final limit = app.timeLimitMinutes ?? 0;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: _modernBlockedItemCard(
                            title: fallback,
                            trailingHint: _blockedItemHint(
                              entityName: fallback,
                              limitMinutes: limit,
                              isWebsite: false,
                              nativeSelector: _appBindings[app.id]?.nativeIdentifier?.trim(),
                            ),
                            leadingTokenLabel:
                                (Platform.isIOS && payload != null && payload.isNotEmpty)
                                    ? BlockedAppTokenLabel(
                                        payload: payload,
                                        fallbackTitle: fallback,
                                      )
                                    : null,
                            onTap: _saving
                                ? null
                                : () => _openManageBlockedApp(app),
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 36),
                    _modernSectionTitle(
                      key: _sitesSectionKey,
                      title: _t('l16_blocked_websites'),
                      onAdd: _saving
                          ? null
                          : () => setState(
                              () => _showAddWebsite = !_showAddWebsite,
                            ),
                    ),
                    const SizedBox(height: 12),
                    _adultShieldCard(enabled: _adultContentShieldEnabled),
                    if (_showAddWebsite) ...[
                      const SizedBox(height: 10),
                      _websiteInputCard(),
                    ],
                    if (_blockedWebsites.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ..._blockedWebsites.map((site) {
                        final fallback = _displayNameForBlockedWebsite(site);
                        final payload = _websiteBindings[site.id]?.nativePayload?.trim();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: _modernBlockedItemCard(
                            title: fallback,
                            trailingHint: _blockedItemHint(
                              entityName: fallback,
                              limitMinutes: site.timeLimitMinutes ?? 0,
                              isWebsite: true,
                              nativeSelector: site.urlDomain ?? fallback,
                            ),
                            leadingTokenLabel:
                                (Platform.isIOS && payload != null && payload.isNotEmpty)
                                    ? BlockedWebsiteTokenLabel(
                                        payload: payload,
                                        fallbackTitle: fallback,
                                      )
                                    : null,
                            onTap: _saving
                                ? null
                                : () => _openManageBlockedWebsite(site),
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 36),
                    _modernSectionTitle(key: _pausesSectionKey, title: _t('l16_pause_title')),
                    const SizedBox(height: 12),
                    _planPauseCard(),
                    ..._modernPauseList(),
                  ],
                ),
              ),
        ),
      ),
    );
  }

  /// Rows of a typical blocked list, as shares of the room a name has: uneven,
  /// like real names. A handful of apps, and a site or none.
  static const List<double> _appBoneWidths = [0.46, 0.3, 0.58];
  static const List<double> _siteBoneWidths = [0.52];

  /// The blocking page before its lists are read. The section titles, the
  /// "choose apps" card, the shield's row and the pause card are the page's
  /// own; the blocked apps and sites and the shield's switch are bones. Inert:
  /// the controls are drawn as the loaded page has them, and nothing they act
  /// on is read yet. No section key here: the content holds them, and both
  /// are on screen while one fades into the other.
  Widget _modernBlockingSkeleton() {
    return IgnorePointer(
      child: SafeArea(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            // The add button is drawn, not wired: the skeleton is inert.
            _modernSectionTitle(title: _t('l16_blocked_apps'), onAdd: () {}),
            const SizedBox(height: 10),
            _chooseAppsCard(),
            const SizedBox(height: 10),
            for (final width in _appBoneWidths)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: _modernBlockedItemCard(
                  title: null,
                  boneWidth: width,
                  onTap: null,
                ),
              ),
            const SizedBox(height: 36),
            _modernSectionTitle(title: _t('l16_blocked_websites'), onAdd: () {}),
            const SizedBox(height: 12),
            _adultShieldCard(enabled: null),
            const SizedBox(height: 10),
            for (final width in _siteBoneWidths)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: _modernBlockedItemCard(
                  title: null,
                  boneWidth: width,
                  onTap: null,
                ),
              ),
            const SizedBox(height: 36),
            _modernSectionTitle(title: _t('l16_pause_title')),
            const SizedBox(height: 12),
            _planPauseCard(),
          ],
        ),
      ),
    );
  }

  Widget _modernSectionTitle({
    Key? key,
    required String title,
    VoidCallback? onAdd,
  }) {
    return Row(
      key: key,
      children: [
        Expanded(
          child: Text(
            title,
            style: AppTypography.title1.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: AppColors.label,
              letterSpacing: 0,
            ),
          ),
        ),
        if (onAdd != null) _modernAddButton(onAdd),
      ],
    );
  }

  Widget _modernAddButton(VoidCallback? onTap) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(48, 48),
      onPressed: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          color: AppColors.backgroundLight.withValues(alpha: 0.46),
          border: Border.all(
            color: AppColors.glassBorder.withValues(alpha: 0.6),
            width: 0.5,
          ),
        ),
        alignment: Alignment.center,
        child: Icon(
          CupertinoIcons.add,
          color: AppColors.secondaryLabel,
          size: 22,
        ),
      ),
    );
  }

  Widget _chooseAppsCard() {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: _saving ? null : _addBlockedApp,
      child: Container(
        // Thicker vertical padding + slightly stronger border give this CTA
        // a "hero" presence compared to the slim blocked-item rows below it
        // (which use vertical 13 + border alpha 0.5). Apple-style: clean
        // unicolor surface, no gradient, slightly elevated border.
        padding: const EdgeInsets.fromLTRB(20, 28, 18, 28),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: AppColors.backgroundLight.withValues(alpha: 0.62),
          border: Border.all(
            color: AppColors.glassBorder.withValues(alpha: 0.72),
            width: 0.6,
          ),
        ),
        child: Row(
          children: [
            Icon(
              CupertinoIcons.add_circled,
              size: 22,
              color: AppColors.secondaryLabel,
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                '${_t('l16_choose_apps_line1')}\n${_t('l16_choose_apps_line2')}',
                maxLines: 2,
                style: AppTypography.title3.copyWith(
                  fontSize: 16,
                  height: 1.18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.label,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              CupertinoIcons.chevron_right,
              size: 16,
              color: AppColors.secondaryLabel.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }

  /// Limits are set but usage access is off: no time is counted, so no app or
  /// category limit can be enforced until the access is back.
  bool _usageAccessLostWithLimits() =>
      _usageAccessState != FocusPermissionState.approved &&
      _blockedApps.any((app) => (app.timeLimitMinutes ?? 0) > 0);

  Widget _usageAccessLostCard() {
    return GestureDetector(
      onTap: _saving ? null : _handleUsageAccess,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: _modernPanelDecoration(
          radius: 20,
          borderColor: AppColors.primaryOrange.withValues(alpha: 0.4),
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.timer, size: 18, color: AppColors.primaryOrange),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t('l21_usage_lost_title'),
                    style: AppTypography.title3.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.label,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _t('l21_usage_lost_body'),
                    style: AppTypography.footnote.copyWith(
                      fontSize: 13,
                      height: 1.35,
                      color: AppColors.secondaryLabel,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The adult content shield's row. Without [enabled] (not read yet) the
  /// switch is a bone of the switch's size.
  Widget _adultShieldCard({required bool? enabled}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: _modernPanelDecoration(
        radius: 20,
        borderColor: AppColors.error.withValues(alpha: 0.22),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.exclamationmark_shield,
            size: 16,
            color: AppColors.error,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _t('l16_porn_blocker'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.title3.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.label,
              ),
            ),
          ),
          const SizedBox(width: 12),
          if (enabled == null)
            // The switch's box (59 x 39) around its track (51 x 31), so the
            // row keeps its height.
            const SizedBox(
              width: 59,
              height: 39,
              child: Center(child: Bone(width: 51, height: 31, radius: 15.5)),
            )
          else
            CupertinoSwitch(
              value: enabled,
              onChanged: _saving ? null : _setAdultContentShieldEnabled,
              activeTrackColor: AppColors.error.withValues(alpha: 0.72),
            ),
        ],
      ),
    );
  }

  Widget _planPauseCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _modernPanelDecoration(radius: 20),
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(vertical: 14),
        borderRadius: BorderRadius.circular(18),
        onPressed: _saving ? null : _openPlanPauseSheet,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppColors.glassBorder.withValues(alpha: 0.6),
              width: 0.5,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            _t('l16_plan_pause'),
            style: AppTypography.title3.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.label,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openPlanPauseSheet() async {
    if (_saving) return;

    // Minimum advance booking: 3 hours from now.
    const minAdvanceMinutes = 180;
    final now = DateTime.now();
    var initial = now.add(const Duration(minutes: minAdvanceMinutes));
    final rem = initial.minute % 5;
    if (rem != 0) {
      initial = initial.add(Duration(minutes: 5 - rem));
    }
    DateTime start = initial;
    int durationMinutes = 30;
    final reasonCtrl = TextEditingController();
    var confirmed = false;

    await showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (innerCtx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(innerCtx).bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(22),
                  ),
                  border: Border(
                    top: BorderSide(
                      color: AppColors.glassBorder.withValues(alpha: 0.5),
                      width: 0.5,
                    ),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 8),
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          color: AppColors.glassBorder.withValues(alpha: 0.6),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _t('l16_plan_pause'),
                            style: AppTypography.title3.copyWith(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: AppColors.label,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _t('l16_starts').toUpperCase(),
                            style: AppTypography.overline.copyWith(
                              fontSize: 11,
                              color: AppColors.secondaryLabel,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 158,
                        child: CupertinoDatePicker(
                          mode: CupertinoDatePickerMode.dateAndTime,
                          initialDateTime: start,
                          minimumDate: DateTime.now().add(
                            const Duration(minutes: minAdvanceMinutes),
                          ),
                          use24hFormat: true,
                          minuteInterval: 5,
                          onDateTimeChanged: (value) {
                            setSheetState(() => start = value);
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _t('blackout_duration').toUpperCase(),
                            style: AppTypography.overline.copyWith(
                              fontSize: 11,
                              color: AppColors.secondaryLabel,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: CupertinoSlidingSegmentedControl<int>(
                          groupValue: durationMinutes,
                          thumbColor: AppColors.backgroundLight,
                          backgroundColor: AppColors.backgroundLight.withValues(
                            alpha: 0.4,
                          ),
                          onValueChanged: (value) {
                            if (value != null) {
                              setSheetState(() => durationMinutes = value);
                            }
                          },
                          children: {
                            for (final entry in const [
                              [15, '15m'],
                              [30, '30m'],
                              [60, '1h'],
                              [120, '2h'],
                              [240, '4h'],
                              [480, '8h'],
                            ])
                              entry[0] as int: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Text(
                                  entry[1] as String,
                                  style: AppTypography.callout.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.label,
                                  ),
                                ),
                              ),
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _t('l16_reason').toUpperCase(),
                            style: AppTypography.overline.copyWith(
                              fontSize: 11,
                              color: AppColors.secondaryLabel,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: CupertinoTextField(
                          controller: reasonCtrl,
                          placeholder: _t('l16_reason'),
                          placeholderStyle: AppTypography.callout.copyWith(
                            fontSize: 14,
                            color: AppColors.tertiaryLabel,
                            fontWeight: FontWeight.w500,
                          ),
                          style: AppTypography.callout.copyWith(
                            fontSize: 15,
                            color: AppColors.label,
                            fontWeight: FontWeight.w500,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          maxLength: 80,
                          decoration: BoxDecoration(
                            color: AppColors.backgroundLight.withValues(
                              alpha: 0.45,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppColors.glassBorder.withValues(
                                alpha: 0.5,
                              ),
                              width: 0.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                        child: SizedBox(
                          width: double.infinity,
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            borderRadius: BorderRadius.circular(18),
                            color: AppColors.primaryOrange,
                            onPressed: () {
                              confirmed = true;
                              Navigator.pop(sheetCtx);
                            },
                            child: Text(
                              _t('dashboard_confirm'),
                              style: AppTypography.callout.copyWith(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppColors.white,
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
          },
        );
      },
    );

    final reasonInput = reasonCtrl.text;
    reasonCtrl.dispose();

    if (!confirmed) return;
    if (!mounted) return;

    final startsIn = start.difference(DateTime.now()).inMinutes;
    if (startsIn < minAdvanceMinutes) {
      await _showNotice(
        title: _t('l16_too_late_title'),
        message: _t('l16_too_late_message'),
      );
      return;
    }

    final end = start.add(Duration(minutes: durationMinutes));
    final cleaned = reasonInput.trim();
    final effectiveReason = cleaned.isEmpty ? (_t('l16_default_pause_reason')) : cleaned;
    await _runMutation(() {
      return _repo.createRestPeriod(
        startTime: start,
        endTime: end,
        active: false,
        reason: effectiveReason,
      );
    });

    if (!mounted) return;
    await _showNotice(
      title: _t('l16_pause_scheduled'),
      message:
          '${DateFormat('EEE d MMM, HH:mm').format(start)}\n${_t('l16_scheduled_duration_line').replaceAll('{duration}', _formatPauseDuration(durationMinutes))}\n${_t('l16_scheduled_reason_line').replaceAll('{reason}', effectiveReason)}',
    );
  }

  String _formatPauseDuration(int minutes) {
    if (minutes < 60) return '${minutes}m';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  List<Widget> _modernPauseList() {
    final active = _activeRestPeriod();
    final scheduled = _scheduledRestPeriods()
      ..sort((a, b) {
        final aTime = a.startTime ?? DateTime.now();
        final bTime = b.startTime ?? DateTime.now();
        return aTime.compareTo(bTime);
      });

    final now = DateTime.now();
    final history =
        _restPeriods.where((period) => _isCompletedRest(period, now)).where((
          period,
        ) {
          final end = period.endTime;
          if (end == null) return false;
          return now.difference(end).inDays <= 30;
        }).toList()..sort((a, b) {
          final aEnd = a.endTime ?? DateTime.now();
          final bEnd = b.endTime ?? DateTime.now();
          return bEnd.compareTo(aEnd);
        });
    final historyVisible = history.take(20).toList();

    if (active == null && scheduled.isEmpty && historyVisible.isEmpty) {
      return const [];
    }

    final widgets = <Widget>[const SizedBox(height: 14)];

    if (active != null) {
      widgets.add(_modernPauseRow(period: active, isActive: true));
      if (scheduled.isNotEmpty) widgets.add(const SizedBox(height: 8));
    }

    for (var i = 0; i < scheduled.length; i++) {
      widgets.add(_modernPauseRow(period: scheduled[i], isActive: false));
      if (i != scheduled.length - 1) widgets.add(const SizedBox(height: 8));
    }

    if (historyVisible.isNotEmpty) {
      widgets.add(const SizedBox(height: 26));
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Row(
            children: [
              Text(
                _t('tasks_tab_title_history').toUpperCase(),
                style: AppTypography.overline.copyWith(
                  fontSize: 11,
                  color: AppColors.secondaryLabel,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _t('l16_history_window'),
                style: AppTypography.subhead.copyWith(
                  fontSize: 11,
                  color: AppColors.tertiaryLabel,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
      widgets.add(const SizedBox(height: 8));
      for (var i = 0; i < historyVisible.length; i++) {
        widgets.add(_modernHistoryRow(historyVisible[i]));
        if (i != historyVisible.length - 1) widgets.add(const SizedBox(height: 8));
      }
      if (history.length > historyVisible.length) {
        widgets.add(const SizedBox(height: 8));
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              _t('l16_more_pauses').replaceAll('{count}', '${history.length - historyVisible.length}'),
              style: AppTypography.subhead.copyWith(
                fontSize: 11,
                color: AppColors.tertiaryLabel,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        );
      }
    }

    return widgets;
  }

  Widget _modernHistoryRow(RestPeriod period) {
    final start = period.startTime;
    final end = period.endTime;
    final durationMinutes = (start != null && end != null)
        ? end.difference(start).inMinutes
        : 0;
    final dateLabel = start == null
        ? _t('screen_time_unknown_period')
        : DateFormat('d MMM, HH:mm').format(start);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: AppColors.backgroundLight.withValues(alpha: 0.32),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.35),
          width: 0.5,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.backgroundLight.withValues(alpha: 0.45),
              border: Border.all(
                color: AppColors.glassBorder.withValues(alpha: 0.4),
                width: 0.5,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              CupertinoIcons.check_mark,
              size: 14,
              color: AppColors.secondaryLabel,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      dateLabel,
                      style: AppTypography.callout.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.label,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '· ${_formatPauseDuration(durationMinutes)}',
                      style: AppTypography.subhead.copyWith(
                        fontSize: 12,
                        color: AppColors.tertiaryLabel,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  period.reason,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.subhead.copyWith(
                    fontSize: 12,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _modernPauseRow({
    required RestPeriod period,
    required bool isActive,
  }) {
    final start = period.startTime;
    final end = period.endTime;
    final durationMinutes = (start != null && end != null)
        ? end.difference(start).inMinutes
        : 0;
    final label = start == null
        ? _t('screen_time_unknown_period')
        : DateFormat('EEE d MMM, HH:mm').format(start);
    final endsInMinutes = end != null
        ? end.difference(DateTime.now()).inMinutes
        : 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: _modernPanelDecoration(
        radius: 16,
        borderColor: isActive
            ? AppColors.primaryOrange.withValues(alpha: 0.45)
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isActive
                  ? AppColors.primaryOrange.withValues(alpha: 0.18)
                  : AppColors.backgroundLight.withValues(alpha: 0.5),
              border: Border.all(
                color: isActive
                    ? AppColors.primaryOrange.withValues(alpha: 0.55)
                    : AppColors.glassBorder.withValues(alpha: 0.5),
                width: 0.5,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              isActive
                  ? CupertinoIcons.pause_circle_fill
                  : CupertinoIcons.clock,
              size: 18,
              color: isActive
                  ? AppColors.primaryOrange
                  : AppColors.secondaryLabel,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isActive ? _t('l16_active_now') : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.headline.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.label,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isActive
                      ? _t('l16_ends_in_line').replaceAll('{duration}', _formatPauseDuration(endsInMinutes.clamp(0, 100000))).replaceAll('{reason}', '${period.reason}')
                      : (_t('l16_pause_duration_line').replaceAll('{duration}', _formatPauseDuration(durationMinutes)).replaceAll('{reason}', '${period.reason}')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.subhead.copyWith(
                    fontSize: 12,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(32, 32),
            onPressed: _saving
                ? null
                : () => _runMutation(() => _repo.deleteRestPeriod(period.id)),
            child: Icon(
              CupertinoIcons.xmark_circle,
              size: 20,
              color: AppColors.secondaryLabel,
            ),
          ),
        ],
      ),
    );
  }

  Widget _websiteInputCard() {
    // Rebuilds on every keystroke, so the matches narrow as you type. The
    // suggestion list already existed; nothing ever rendered it, which is why
    // "searching for a site" was not possible anywhere in the app.
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _siteCtrl,
      builder: (context, value, _) {
        final matches = _filteredWebsiteSuggestions(value.text);
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: _modernPanelDecoration(radius: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: CupertinoTextField(
                      controller: _siteCtrl,
                      placeholder: _t('l16_search_site'),
                      autocorrect: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) {
                        if (!_saving && _canSubmitWebsiteInput()) {
                          _addBlockedWebsite();
                        }
                      },
                      prefix: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Icon(
                          CupertinoIcons.search,
                          size: 16,
                          color: AppColors.tertiaryLabel,
                        ),
                      ),
                      style: AppTypography.callout.copyWith(
                        fontSize: 16,
                        color: AppColors.label,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.black.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    onPressed: _saving || !_canSubmitWebsiteInput()
                        ? null
                        : () => _addBlockedWebsite(),
                    child: Text(
                      _t('l16_add'),
                      style: AppTypography.callout.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.label,
                      ),
                    ),
                  ),
                ],
              ),
              // Anything can still be typed in full — the list is a shortcut
              // for the sites people actually block, not a whitelist.
              if (matches.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final domain in matches.take(6))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _websiteSuggestionTile(domain),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// One blocked app or site. Without a [title] (the list not read yet) the
  /// name and the hint are bones in the same frame, the name [boneWidth] of
  /// its room.
  Widget _modernBlockedItemCard({
    required String? title,
    required VoidCallback? onTap,
    Widget? leadingTokenLabel,
    String? trailingHint,
    double boneWidth = 0.5,
  }) {
    final fallbackTextStyle = AppTypography.callout.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: AppColors.label,
    );
    final hintStyle = AppTypography.caption1.copyWith(
      fontSize: 11,
      color: AppColors.tertiaryLabel.withValues(alpha: 0.85),
      fontWeight: FontWeight.w600,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        decoration: _modernPanelDecoration(radius: 15),
        child: Row(
          children: [
            Expanded(
              child: title == null
                  ? _blockedItemNameBone(fallbackTextStyle, boneWidth)
                  : leadingTokenLabel != null
                  ? DefaultTextStyle.merge(
                      style: fallbackTextStyle,
                      child: leadingTokenLabel,
                    )
                  : Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: fallbackTextStyle,
                    ),
            ),
            if (title == null) ...[
              const SizedBox(width: 8),
              Bone.text(hintStyle, width: 44),
            ] else if (trailingHint != null) ...[
              const SizedBox(width: 8),
              Text(trailingHint, style: hintStyle),
            ],
            const SizedBox(width: 6),
            Icon(
              CupertinoIcons.chevron_right,
              size: 14,
              color: AppColors.tertiaryLabel.withValues(alpha: 0.55),
            ),
          ],
        ),
      ),
    );
  }

  /// The name of a blocked item before it is read. On iPhone the row is
  /// Apple's own label, the app's icon then its name on one 22-point line
  /// (see [BlockedAppTokenLabel]); elsewhere it is the name alone.
  Widget _blockedItemNameBone(TextStyle style, double width) {
    final name = Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(widthFactor: width, child: Bone.text(style)),
    );
    if (defaultTargetPlatform != TargetPlatform.iOS) return name;
    return SizedBox(
      height: 22,
      child: Row(
        children: [
          const Bone(width: 20, height: 20, radius: 5),
          const SizedBox(width: 8),
          Expanded(child: name),
        ],
      ),
    );
  }

  Future<void> _openManageBlockedApp(
    dynamic app, {
    bool isInitialSetup = false,
  }) async {
    final fallback = _displayNameForBlockedApp(app);
    final payload = _appBindings[app.id]?.nativePayload?.trim();
    final currentLimit = (app.timeLimitMinutes is int)
        ? app.timeLimitMinutes as int
        : 0;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => ManageBlockedItemSheet(
        itemId: app.id,
        fallbackTitle: fallback,
        nativePayload: payload,
        currentDailyLimitMinutes: currentLimit,
        isWebsite: false,
        isInitialSetup: isInitialSetup,
        resolveDisplayName: Platform.isIOS
            ? (p) async {
                final desc = await _screenTimeService.describeAppSelectionPayload(p);
                // Mirror the list row's name resolution: never surface a
                // generic placeholder (e.g. "blocked app"). Prefer a real
                // label, then a prettified bundle id, otherwise return null
                // so the sheet keeps the good `fallbackTitle`.
                final label = desc?.preferredLabel?.trim();
                if (label != null &&
                    label.isNotEmpty &&
                    !_isGenericAppName(label)) {
                  return label;
                }
                final bundle = desc?.bundleIdentifier?.trim();
                if (bundle != null && bundle.isNotEmpty) {
                  final pretty = _prettyBundleLabel(bundle);
                  if (pretty.isNotEmpty) return pretty;
                }
                return null;
              }
            : null,
        onSetDailyLimit: (minutes) async {
          // Usage access is asked here and nowhere else: a limit on an app is
          // what needs it. The limit is saved whatever the answer.
          if (minutes > 0 &&
              _isAndroid &&
              _usageAccessState != FocusPermissionState.approved &&
              await confirmUsageAccessReason(context)) {
            await _screenTimeService.openUsageAccessSettings();
          }
          await _runMutation(() => _repo.setBlockedAppTime(app.id, minutes));
        },
        onRemove: () async {
          await _runMutation(() async {
            await _repo.deleteBlockedApp(app.id);
            await _classicLocalStore.removeAppBinding(app.id);
          });
        },
      ),
    );
  }

  Future<void> _openManageBlockedWebsite(
    dynamic site, {
    bool isInitialSetup = false,
  }) async {
    final fallback = _displayNameForBlockedWebsite(site);
    final payload = _websiteBindings[site.id]?.nativePayload?.trim();
    final currentLimit = (site.timeLimitMinutes is int)
        ? site.timeLimitMinutes as int
        : 0;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => ManageBlockedItemSheet(
        itemId: site.id,
        fallbackTitle: fallback,
        nativePayload: payload,
        currentDailyLimitMinutes: currentLimit,
        isWebsite: true,
        isInitialSetup: isInitialSetup,
        resolveDisplayName: Platform.isIOS
            ? (p) async {
                final desc =
                    await _screenTimeService.describeWebsiteSelectionPayload(p);
                final domain = desc?.domain?.trim();
                // Return null on an empty/missing domain so the sheet keeps
                // the good `fallbackTitle` instead of a blank header.
                if (domain != null && domain.isNotEmpty) return domain;
                return null;
              }
            : null,
        // Apple's DeviceActivity API doesn't expose a per-domain threshold
        // event, so the enforcement on websites is best-effort: the chosen
        // daily limit is persisted via setBlockedWebsiteTime + re-applied
        // through the classic shield syncer. (Behavior parity with apps
        // from the user's perspective, even though Apple gives us coarser
        // hooks under the hood.)
        onSetDailyLimit: (minutes) async {
          await _runMutation(
            () => _repo.setBlockedWebsiteTime(site.id, minutes),
          );
        },
        onRemove: () async {
          await _runMutation(() async {
            await _repo.deleteBlockedWebsite(site.id);
            await _classicLocalStore.removeWebsiteBinding(site.id);
          });
        },
      ),
    );
  }

  Future<void> _confirmRemoveBlockedItem({
    required String label,
    required VoidCallback onConfirm,
  }) async {
    // Two-step destructive flow to prevent accidental removal of a blocked
    // app or website (the lists are intentionally hard to leave).
    final picked = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(_t('l16_manage_block')),
        message: Text(
          _t('l16_stop_blocking_message').replaceAll('{label}', label),
        ),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop('remove'),
            child: Text(
              _t('l16_remove_from_block_list'),
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(null),
          child: Text(_t('cancel')),
        ),
      ),
    );
    if (picked != 'remove' || !mounted) return;

    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(_t('l16_are_you_sure')),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            _t('l16_unblock_message').replaceAll('{label}', label),
            style: const TextStyle(height: 1.35),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            child: Text(_t('l16_keep_blocked')),
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: Text(_t('remove')),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      onConfirm();
    }
  }

  BoxDecoration _modernPanelDecoration({
    required double radius,
    Color? borderColor,
  }) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      color: AppColors.backgroundLight.withValues(alpha: 0.52),
      border: Border.all(
        color: borderColor ?? AppColors.glassBorder.withValues(alpha: 0.5),
        width: 0.5,
      ),
      boxShadow: [
        BoxShadow(
          color: AppColors.black.withValues(alpha: 0.22),
          blurRadius: 18,
          offset: const Offset(0, 8),
          spreadRadius: -14,
        ),
      ],
    );
  }
}
