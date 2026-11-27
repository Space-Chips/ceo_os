import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../components/components.dart';
import '../../components/skeleton.dart';
import '../../core/access/access_repository.dart';
import '../../core/access/access_tier.dart';
import '../../core/access/entitlement_controller.dart';
import '../../core/access/paid_feature.dart';
import '../../core/access/paywall_launcher.dart';
import '../../core/config/apple_review_compliance.dart';
import '../../core/config/debug_tools.dart';
import '../first_run/onboarding_reset.dart';
import '../../core/models/user_models.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/ceo_mode_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/repositories/settings_repository.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/theme_access.dart';
import '../../core/theme/theme_catalog.dart';
import '../../core/widgets/rank_art.dart';
import '../../components/glass_card.dart';
import '../../components/legal_document_sheet.dart';
import '../../components/neo_mono_text.dart';

String _localizedRankDisplay(LanguageProvider language, String rawRankName) {
  switch (RankArt.canonicalKey(rawRankName)) {
    case 'awakened':
      return language.t('rank_awakened');
    case 'immortal':
      return language.t('rank_immortal');
    case 'diamond':
      return language.t('rank_diamond');
    case 'platinum':
      return language.t('rank_platinum');
    case 'gold':
      return language.t('rank_gold');
    case 'silver':
      return language.t('rank_silver');
    case 'bronze':
      return language.t('rank_bronze');
    case 'sleeping':
    default:
      return language.t('rank_asleep');
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.users});

  /// Where the profile, the rank and the streak are read. The repository
  /// unless a test says otherwise.
  final UserRepository? users;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _SelectionOption {
  final String id;
  final String title;
  final String subtitle;
  final bool selected;
  final bool isPro;
  final bool locked;
  final bool disabled;

  const _SelectionOption({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.selected,
    this.isPro = false,
    this.locked = false,
    this.disabled = false,
  });
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const Set<String> _availableLanguageCodes = {'en', 'fr'};
  static const List<_LanguageOption> _languages = [
    _LanguageOption(code: 'en', label: 'English', nativeLabel: 'English'),
    _LanguageOption(code: 'fr', label: 'French', nativeLabel: 'Français'),
  ];

  late final UserRepository _userRepository = widget.users ?? UserRepository();
  final SettingsRepository _settingsRepository = SettingsRepository();
  final TextEditingController _nameCtrl = TextEditingController();

  Profile? _profile;
  UserRank? _rank;
  WinStreak? _streak;

  /// Whether the first read is done. Until then the identity and rank cards
  /// show bones; a later read keeps the figures on screen.
  bool _hasLoaded = false;
  bool _isSaving = false;
  bool _isThemeSaving = false;
  final AccessRepository _access = AccessRepository();
  bool _isSettingsSaving = false;

  String _t(String key) => context.read<LanguageProvider>().t(key);

  @override
  void initState() {
    super.initState();
    // The profile, rank and streak the device holds are on the first frame
    // (L39); the reads below only bring them up to date.
    final profile = _userRepository.peekProfile();
    final rank = _userRepository.peekUserRank();
    final streak = _userRepository.peekWinStreak();
    if (profile != null && rank != null && streak != null) {
      _applyName(profile.profile);
      _profile = profile.profile;
      _rank = rank.rank;
      _streak = streak.streak;
      _hasLoaded = true;
    }
    _load();
  }

  /// Puts [profile]'s name in the field, unless the user has started editing
  /// it: a refresh landing while they type must not take it back.
  void _applyName(Profile? profile) {
    if (_nameCtrl.text == (_profile?.fullName ?? '')) {
      _nameCtrl.text = profile?.fullName ?? '';
    }
  }

  Future<void> _load() async {
    try {
      // Side by side: none of the three reads waits on another.
      final (profile, rank, streak) = await (
        _userRepository.getProfile(),
        _userRepository.getUserRank(),
        _userRepository.getWinStreak(),
      ).wait;
      if (mounted) {
        setState(() {
          _applyName(profile);
          _profile = profile;
          _rank = rank;
          _streak = streak;
          _hasLoaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _hasLoaded = true);
    }
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    await _userRepository.updateProfile(fullName: _nameCtrl.text.trim());
    await _load();
    if (mounted) {
      setState(() => _isSaving = false);
    }
  }

  Future<void> _showThemePicker() async {
    final themeProvider = context.read<ThemeProvider>();
    final entitlements = context.read<EntitlementController>();
    final config = await _access.fetchConfig();
    final proThemeIds = config.proThemes;
    final orderedPresets = [...themeProvider.presets]
      ..sort((a, b) {
        final aPro = proThemeIds.contains(a.id);
        final bPro = proThemeIds.contains(b.id);
        if (aPro == bPro) {
          return themeProvider.presets.indexOf(a) -
              themeProvider.presets.indexOf(b);
        }
        return aPro ? 1 : -1;
      });
    final selected = await _showSelectionSheet(
      title: _t('interface_appearance'),
      subtitle: _t('profile_theme_picker_subtitle'),
      options: [
        for (final preset in orderedPresets)
          _SelectionOption(
            id: preset.id,
            title: _themeDisplayName(preset),
            subtitle: _themeSubtitle(proThemeIds, preset),
            selected: preset.id == themeProvider.currentPreset.id,
            isPro: proThemeIds.contains(preset.id),
            locked: !isThemeAvailable(preset.id, entitlements.tier, config),
          ),
      ],
    );

    if (selected == null || selected == themeProvider.currentPreset.id) return;

    if (!isThemeAvailable(selected, entitlements.tier, config)) {
      if (!mounted) return;
      await showPaywall(context, feature: PaidFeature.advancedThemes);
      return;
    }

    setState(() => _isThemeSaving = true);
    try {
      await themeProvider.saveThemeForCurrentUser(selected);
    } catch (_) {
      if (!mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: Text(_t('theme_sync_error'), style: AppTypography.mono),
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _t('theme_sync_error_message'),
              style: AppTypography.mono.copyWith(
                fontSize: 12,
                color: AppColors.secondaryLabel,
              ),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                _t('ok'),
                style: AppTypography.mono.copyWith(
                  color: AppColors.primaryOrange,
                ),
              ),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isThemeSaving = false);
      }
    }
  }

  String _themeSubtitle(Set<String> proThemeIds, AppThemePreset preset) {
    if (!proThemeIds.contains(preset.id)) {
      return preset.isDark ? _t('dark_theme') : _t('light_theme');
    }
    return _t('theme_pro_subtitle');
  }

  String _themeDisplayName(AppThemePreset preset) {
    switch (preset.id) {
      case 'carbon_system':
        return _t('theme_carbon_system');
      case 'ember_protocol':
        return _t('theme_ember_protocol');
      case 'royal_violet':
        return _t('theme_royal_violet');
      case 'modern_desert':
        return _t('theme_modern_desert');
      case 'cloud_studio':
        return _t('theme_cloud_studio');
      default:
        return preset.name;
    }
  }

  String _languageLabel(String code) {
    final normalized = code.toLowerCase();
    for (final option in _languages) {
      if (option.code == normalized) return option.nativeLabel;
    }
    return 'English';
  }

  Future<void> _showLanguagePicker() async {
    final languageProvider = context.read<LanguageProvider>();
    final current = languageProvider.languageCode.toLowerCase();
    final selected = await _showSelectionSheet(
      title: _t('language'),
      subtitle: _t('language_picker_subtitle'),
      options: [
        for (final option in _languages)
          _SelectionOption(
            id: option.code,
            title: option.nativeLabel,
            subtitle: option.label,
            selected: option.code == current,
            disabled: !_availableLanguageCodes.contains(option.code),
          ),
      ],
    );
    if (selected == null || selected == current) return;
    setState(() => _isSettingsSaving = true);
    try {
      await languageProvider.setLanguage(selected, persistToCloud: true);
      await _settingsRepository.updateLanguageCode(selected);
      await _load();
    } finally {
      if (mounted) setState(() => _isSettingsSaving = false);
    }
  }

  Future<void> _openPrivacyPolicy() {
    final isFr = context.read<LanguageProvider>().languageCode.startsWith('fr');
    return LegalDocumentSheet.showPrivacyPolicy(context, isFr: isFr);
  }

  Future<void> _openTermsOfUse() {
    final isFr = context.read<LanguageProvider>().languageCode.startsWith('fr');
    return LegalDocumentSheet.showTermsOfUse(context, isFr: isFr);
  }

  Future<void> _openPermissionsPolicy() {
    return _showInfoDialog(
      title: _t('permissions'),
      message:
          _t('l16_privacy_access_note'),
    );
  }

  Future<void> _openContactSupport() {
    return _showInfoDialog(
      title: _t('contact_support'),
      message:
          _t('l16_contact_support_note'),
    );
  }

  /// Soft account deletion with a 3-day grace period. We present it as the
  /// account "being deleted", but technically we schedule deletion 3 days out
  /// (`requestAccountDeletion`) then sign the user out. They can recover by
  /// logging back in within the window. A "Type DELETE" gate plus an optional
  /// reason field guard the action.
  /// Puts the guided first run back to the beginning.
  ///
  /// Confirmed first, and the dialog says plainly what it does *not* touch:
  /// "reset" next to an account is a word that reads as "delete my things" to
  /// anyone who has been burned once.
  Future<void> _replayOnboarding() async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text(_t('replay_guide'), style: AppTypography.mono),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            _t('replay_guide_hint'),
            style: AppTypography.mono.copyWith(
              fontSize: 12,
              color: AppColors.secondaryLabel,
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('replay_guide_confirm')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await resetOnboarding(context.read<CeoModeProvider>());
    if (!mounted) return;
    // Sent home rather than left on this screen: the checklist's first lines
    // point at controls that live there, and a guide pointing off-screen is
    // the one thing it must never do.
    context.go('/home');
  }

  Future<void> _openDataDeletionFlow() async {
    final confirmCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();

    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final canDelete = confirmCtrl.text.trim().toUpperCase() == 'DELETE';
            return CupertinoAlertDialog(
              title: Text(_t('data_deletion'), style: AppTypography.mono),
              content: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _t('deletion_scheduled_grace_hint'),
                      style: AppTypography.mono.copyWith(
                        fontSize: 12,
                        color: AppColors.secondaryLabel,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _t('deletion_reason_label'),
                      style: AppTypography.mono.copyWith(
                        fontSize: 11,
                        color: AppColors.tertiaryLabel,
                      ),
                    ),
                    const SizedBox(height: 6),
                    CupertinoTextField(
                      controller: reasonCtrl,
                      placeholder: _t('deletion_reason_placeholder'),
                      maxLines: 3,
                      minLines: 2,
                      style: AppTypography.mono.copyWith(fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    CupertinoTextField(
                      controller: confirmCtrl,
                      placeholder: _t('type_delete'),
                      autocorrect: false,
                      textCapitalization: TextCapitalization.characters,
                      onChanged: (_) => setDialogState(() {}),
                      style: AppTypography.mono.copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
              actions: [
                CupertinoDialogAction(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text(
                    _t('cancel'),
                    style: AppTypography.mono.copyWith(
                      color: AppColors.secondaryLabel,
                    ),
                  ),
                ),
                CupertinoDialogAction(
                  isDestructiveAction: true,
                  onPressed: canDelete
                      ? () => Navigator.of(dialogContext).pop(true)
                      : null,
                  child: Text(
                    _t('delete'),
                    style: AppTypography.mono.copyWith(
                      color: canDelete
                          ? AppColors.error
                          : AppColors.tertiaryLabel,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    final reason = reasonCtrl.text.trim();
    confirmCtrl.dispose();
    reasonCtrl.dispose();

    if (confirmed != true || !mounted) return;

    final auth = context.read<AuthProvider>();
    try {
      await _userRepository.requestAccountDeletion(
        reason: reason.isEmpty ? null : reason,
      );
    } catch (_) {
      if (!mounted) return;
      await _showInfoDialog(
        title: _t('deletion_failed'),
        message: _t('deletion_failed_message'),
      );
      return;
    }

    if (mounted) {
      await _showInfoDialog(
        title: _t('account_deletion_requested'),
        message: _t('account_deletion_requested_message'),
      );
    }
    await auth.logout();
  }

  Future<void> _showInfoDialog({
    required String title,
    required String message,
  }) {
    return showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title, style: AppTypography.mono),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            message,
            style: AppTypography.mono.copyWith(
              fontSize: 12,
              color: AppColors.secondaryLabel,
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              _t('ok'),
              style: AppTypography.mono.copyWith(
                color: AppColors.primaryOrange,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final theme = context.watch<ThemeProvider>();
    final language = context.watch<LanguageProvider>();
    final languageCode = language.languageCode.toLowerCase();
    // Not kDebugMode: the notifications this section exists to check only
    // behave for real in a release build on a real phone.
    final showDebugTools = kDebugToolsEnabled;
    final godPlan = context.select<EntitlementController, bool>(
      (access) => access.tier == AccessTier.god,
    );
    final pending = !_hasLoaded;

    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      navigationBar: CupertinoNavigationBar(
        leading: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          minimumSize: const Size(44, 44),
          onPressed: () => context.go('/home'),
          child: Icon(CupertinoIcons.back, color: AppColors.primaryOrange),
        ),
        middle: NeoMonoText(
          language.t('profile'),
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          // Only once the profile is read: before, or after a failed read,
          // the field is empty and saving it would erase the name.
          onPressed: _isSaving || _profile == null ? null : _save,
          child: Text(
            _isSaving ? language.t('saving') : language.t('save'),
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: AppColors.primaryOrange,
            ),
          ),
        ),
        backgroundColor: AppColors.background,
        border: null,
      ),
      child: SafeArea(
        // The page is known before the profile is read, except the name,
        // the email and the rank: those are bones until the first read.
        child: Skeleton(
          active: pending,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              GlassCard(
                padding: const EdgeInsets.all(20),
                borderRadius: 20,
                showEdgeGlow: false,
                gradientColors: [
                  AppColors.cardBackgroundAlt,
                  AppColors.cardBase,
                ],
                border: Border.all(color: AppColors.border, width: 1),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      language.t('display_name'),
                      style: AppTypography.overline.copyWith(
                        fontSize: 11,
                        letterSpacing: 1.5,
                        color: AppColors.secondaryLabel.withValues(alpha: 0.55),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: AppColors.inputBackground,
                        border: Border.all(color: AppColors.inputBorder),
                      ),
                      child: BoneSwap(
                        pending: pending,
                        bone: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Bone.text(_nameStyle, width: 116),
                          ),
                        ),
                        child: CupertinoTextField(
                          controller: _nameCtrl,
                          placeholder: language.t('your_name'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: null,
                          style: _nameStyle,
                          placeholderStyle: _nameStyle.copyWith(
                            color: AppColors.secondaryLabel.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    BoneSwap(
                      pending: pending,
                      bone: Align(
                        alignment: Alignment.centerLeft,
                        child: Bone.text(_emailStyle, width: 168),
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(_profile?.email ?? '-', style: _emailStyle),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              GlassCard(
                padding: const EdgeInsets.all(20),
                borderRadius: 20,
                showEdgeGlow: false,
                gradientColors: [
                  AppColors.cardBackgroundAlt,
                  AppColors.cardBase,
                ],
                border: Border.all(color: AppColors.border, width: 1),
                child: Column(
                  children: [
                    BoneSwap(
                      pending: pending,
                      bone: const SizedBox.square(
                        dimension: _rankArtSize,
                        // The medal fills a little less than its box.
                        child: Center(child: Bone.circle(size: 72)),
                      ),
                      child: RankArt(
                        rankName: _rank?.rankName ?? _t('rank_asleep'),
                        size: RankArtSize.md,
                        dimension: _rankArtSize,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Row(
                        children: [
                          _metric(
                            _t('rank_title').toUpperCase(),
                            RankArt.displayName(
                              _rank?.rankName ?? _t('rank_asleep'),
                            ),
                            pending: pending,
                            boneWidth: 66,
                          ),
                          _metric(
                            _t('rank_level').toUpperCase(),
                            '${_rank?.rankLevel ?? 1}',
                            pending: pending,
                            boneWidth: 18,
                          ),
                          // The total counts the tasks and habits too, which
                          // only God opens.
                          if (godPlan)
                            _metric(
                              _t('rank_points').toUpperCase(),
                              '${_rank?.totalRankPoints ?? 0}',
                              pending: pending,
                              boneWidth: 46,
                            ),
                        ],
                      ),
                    ),
                    _divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Row(
                        children: [
                          _metric(
                            language.t('streak'),
                            '${_streak?.currentStreak ?? 0}d',
                            valueColor: AppColors.warning,
                            valueSize: 20,
                            valueWeight: FontWeight.w700,
                            pending: pending,
                            boneWidth: 34,
                          ),
                          _metric(
                            language.t('rank_best'),
                            '${_streak?.longestStreak ?? 0}d',
                            valueSize: 20,
                            valueWeight: FontWeight.w700,
                            pending: pending,
                            boneWidth: 40,
                          ),
                          _metric(
                            language.t('blackout_sessions_completed'),
                            '${_streak?.totalCompletedSessions ?? 0}',
                            valueSize: 20,
                            valueWeight: FontWeight.w700,
                            pending: pending,
                            boneWidth: 26,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _sectionHeader(language.t('system_preferences')),
              const SizedBox(height: 10),
              Column(
                children: [
                  _settingRow(
                    label: language.t('interface_appearance'),
                    onTap: _isThemeSaving ? null : _showThemePicker,
                    trailing: _isThemeSaving
                        ? CupertinoActivityIndicator(
                            color: AppColors.primaryOrange,
                          )
                        : _rowValueChevron(
                            theme.currentPreset.name.toUpperCase(),
                          ),
                  ),
                  const SizedBox(height: 12),
                  _settingRow(
                    label: language.t('language'),
                    onTap: _isSettingsSaving ? null : _showLanguagePicker,
                    trailing: _isSettingsSaving
                        ? CupertinoActivityIndicator(
                            color: AppColors.primaryOrange,
                          )
                        : _rowValueChevron(_languageLabel(languageCode)),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _sectionHeader(language.t('settings_legal')),
              const SizedBox(height: 10),
              Column(
                children: [
                  _settingRow(
                    label: language.t('privacy_policy'),
                    onTap: _openPrivacyPolicy,
                    leadingIcon: CupertinoIcons.lock_shield,
                    trailing: _rowArrow(),
                  ),
                  const SizedBox(height: 12),
                  _settingRow(
                    label: language.t('permissions'),
                    onTap: _openPermissionsPolicy,
                    leadingIcon: CupertinoIcons.hand_raised,
                    trailing: _rowArrow(),
                  ),
                  const SizedBox(height: 12),
                  _settingRow(
                    label: language.t('terms_of_use'),
                    onTap: _openTermsOfUse,
                    leadingIcon: CupertinoIcons.doc_text,
                    trailing: _rowArrow(),
                  ),
                  const SizedBox(height: 12),
                  _settingRow(
                    label: language.t('contact_support'),
                    onTap: _openContactSupport,
                    leadingIcon: CupertinoIcons.chat_bubble_text,
                    trailing: Icon(
                      CupertinoIcons.doc_on_doc,
                      size: 16,
                      color: AppColors.tertiaryLabel.withValues(alpha: 0.6),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _settingRow(
                    label: language.t('data_deletion'),
                    onTap: _openDataDeletionFlow,
                    leadingIcon: CupertinoIcons.delete,
                    leadingColor: AppColors.error,
                    trailing: Icon(
                      CupertinoIcons.delete,
                      size: 16,
                      color: AppColors.error,
                    ),
                    isDanger: true,
                  ),
                ],
              ),
              if (showDebugTools) ...[
                const SizedBox(height: 24),
                _sectionHeader(language.t('debug')),
                const SizedBox(height: 10),
                CustomPaint(
                  painter: _DashedBorderPainter(
                    color: AppColors.borderStrong,
                    radius: 16,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      color: AppColors.sectionBackground,
                    ),
                    child: Column(
                      children: [
                        _settingRow(
                          label: language.t('database_write_checks'),
                          onTap: () => context.push('/debug/database'),
                          leadingIcon: CupertinoIcons.lab_flask,
                          leadingColor: AppColors.tertiaryLabel,
                          trailing: Icon(
                            CupertinoIcons.chevron_right,
                            size: 16,
                            color: AppColors.tertiaryLabel.withValues(
                              alpha: 0.4,
                            ),
                          ),
                        ),
                        // A route with no door is a route nobody can reach:
                        // there is no address bar on a phone.
                        //
                        _settingRow(
                          label: 'Notifications (debug)',
                          onTap: () =>
                              context.push('/debug/notifications'),
                          leadingIcon: CupertinoIcons.bell_circle,
                          leadingColor: AppColors.tertiaryLabel,
                          trailing: Icon(
                            CupertinoIcons.chevron_right,
                            size: 16,
                            color: AppColors.tertiaryLabel.withValues(
                              alpha: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              _sectionHeader(language.t('actions')),
              const SizedBox(height: 10),
              _actionButton(
                label: language.t('replay_guide'),
                onPressed: () => unawaited(_replayOnboarding()),
              ),
              const SizedBox(height: 10),
              if (AppleReviewCompliance.allowSocialScreenTimeSurfaces) ...[
                _actionButton(
                  label: language.t('open_leaderboard'),
                  onPressed: () => context.push('/leaderboard'),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  color: AppColors.error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                  onPressed: () => auth.logout(),
                  child: NeoMonoText(
                    language.t('terminate_session'),
                    fontSize: 14,
                    color: AppColors.error,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingRow({
    required String label,
    required Widget trailing,
    VoidCallback? onTap,
    IconData? leadingIcon,
    Color? leadingColor,
    bool isDanger = false,
  }) {
    final row = Container(
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: AppColors.pillBackground,
        border: Border.all(color: AppColors.pillBorder, width: 1),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          if (leadingIcon != null) ...[
            Icon(
              leadingIcon,
              size: 16,
              color:
                  leadingColor ??
                  AppColors.secondaryLabel.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: SizedBox(
              height: 18,
              child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: AppTypography.callout.copyWith(
                    fontSize: 13,
                    color: isDanger ? AppColors.error : AppColors.label,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
          trailing,
        ],
      ),
    );

    if (onTap == null) return row;

    return _PressScale(
      pressedScale: 0.98,
      child: GestureDetector(onTap: onTap, child: row),
    );
  }

  Widget _sectionHeader(String text) => Padding(
    padding: const EdgeInsets.only(left: 4),
    child: Text(
      text,
      style: AppTypography.overline.copyWith(
        color: AppColors.secondaryLabel.withValues(alpha: 0.5),
        fontSize: 11,
        letterSpacing: 2,
      ),
    ),
  );

  Widget _divider() => Container(height: 1, color: AppColors.border);

  /// One figure of the rank card under its label. While [pending] the label is
  /// there and the figure is a bone [boneWidth] wide.
  Widget _metric(
    String label,
    String value, {
    Color? valueColor,
    double valueSize = 18,
    FontWeight valueWeight = FontWeight.w600,
    bool pending = false,
    double boneWidth = 40,
  }) {
    final valueStyle = AppTypography.title3.copyWith(
      fontSize: valueSize,
      fontWeight: valueWeight,
      color: valueColor ?? AppColors.label,
    );
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.overline.copyWith(
              fontSize: 11,
              letterSpacing: 1.5,
              color: AppColors.secondaryLabel.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 6),
          BoneSwap(
            pending: pending,
            bone: Align(
              alignment: Alignment.centerLeft,
              child: Bone.text(valueStyle, width: boneWidth),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(value, style: valueStyle),
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingCard({required Widget child}) {
    return GlassCard(
      padding: const EdgeInsets.all(0),
      borderRadius: 18,
      showEdgeGlow: false,
      gradientColors: [AppColors.cardBackgroundAlt, AppColors.cardBase],
      border: Border.all(color: AppColors.border, width: 1),
      child: child,
    );
  }

  Widget _rowArrow() => Icon(
    CupertinoIcons.chevron_right,
    size: 16,
    color: AppColors.tertiaryLabel.withValues(alpha: 0.4),
  );

  Widget _rowValueChevron(String value, {Color? valueColor}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTypography.caption1.copyWith(
            fontSize: 11,
            color: valueColor ?? AppColors.secondaryLabel,
          ),
        ),
        const SizedBox(width: 8),
        _rowArrow(),
      ],
    );
  }

  Widget _adaptiveSwitch({
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return CupertinoSwitch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: const Color(0xFF4C7DFF),
      inactiveTrackColor: CupertinoColors.white.withValues(alpha: 0.15),
      thumbColor: CupertinoColors.white,
    );
  }

  Widget _actionButton({
    required String label,
    required VoidCallback onPressed,
  }) {
    return _PressScale(
      pressedScale: 0.98,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          width: double.infinity,
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: AppColors.buttonGradient,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.glassShadowSoft,
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppTypography.callout.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.onAccent,
            ),
          ),
        ),
      ),
    );
  }

  Future<String?> _showSelectionSheet({
    required String title,
    required String subtitle,
    required List<_SelectionOption> options,
  }) {
    return showCupertinoModalPopup<String>(
      context: context,
      builder: (popupContext) => _buildBottomSheetShell(
        context: popupContext,
        heightFactor: 0.62,
        title: title,
        subtitle: subtitle,
        onClose: () => Navigator.of(popupContext).pop(),
        child: Expanded(
          child: ListView.separated(
            itemCount: options.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final option = options[index];
              return _PressScale(
                pressedScale: 0.98,
                child: GestureDetector(
                  onTap: () => Navigator.of(popupContext).pop(option.id),
                  child: Container(
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      color: option.selected
                          ? const Color(0xFF4C7DFF).withValues(alpha: 0.08)
                          : CupertinoColors.white.withValues(alpha: 0.04),
                      border: Border.all(
                        color: option.selected
                            ? const Color(0xFF4C7DFF).withValues(alpha: 0.35)
                            : CupertinoColors.white.withValues(alpha: 0.06),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      option.title,
                                      style: AppTypography.callout.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.label,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (option.isPro) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        color: AppColors.accentSurfaceSoft,
                                        border: Border.all(
                                          color: AppColors.activeBorder,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (option.locked) ...[
                                            Icon(
                                              CupertinoIcons.lock_fill,
                                              size: 9,
                                              color: AppColors.accent,
                                            ),
                                            const SizedBox(width: 3),
                                          ],
                                          Text(
                                            _t('theme_pro_badge'),
                                            style: AppTypography.caption2
                                                .copyWith(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.accent,
                                                  letterSpacing: 0.5,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                option.subtitle,
                                style: AppTypography.caption1.copyWith(
                                  fontSize: 11,
                                  color: AppColors.secondaryLabel,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (option.selected)
                          Icon(
                            CupertinoIcons.check_mark_circled_solid,
                            size: 18,
                            color: const Color(0xFF4C7DFF),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBottomSheetShell({
    required BuildContext context,
    required String title,
    required String subtitle,
    required VoidCallback onClose,
    required Widget child,
    double heightFactor = 0.62,
  }) {
    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.of(context).size.height * heightFactor,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: AppColors.backgroundElevated.withValues(alpha: 0.98),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: AppColors.borderStrong, width: 0.8),
          boxShadow: [
            BoxShadow(
              color: AppColors.glassShadow,
              blurRadius: 28,
              offset: Offset(0, -8),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderStrong,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppTypography.title3.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.label,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: AppTypography.subhead.copyWith(
                          fontSize: 12,
                          color: AppColors.secondaryLabel.withValues(
                            alpha: 0.75,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _PressScale(
                  pressedScale: 0.94,
                  child: GestureDetector(
                    onTap: onClose,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: AppColors.topBarControlBackground,
                        border: Border.all(
                          color: AppColors.topBarControlBorder,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        CupertinoIcons.xmark,
                        size: 16,
                        color: AppColors.secondaryLabel,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }

  Widget _popupToggleRow({
    required String label,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: AppColors.pillBackground,
        border: Border.all(color: AppColors.pillBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.callout.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.label,
              ),
            ),
          ),
          _adaptiveSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

const double _rankArtSize = 84;

TextStyle get _nameStyle => AppTypography.body.copyWith(
  fontSize: 16,
  fontWeight: FontWeight.w500,
  color: AppColors.label,
);

TextStyle get _emailStyle => AppTypography.subhead.copyWith(
  fontSize: 13,
  color: AppColors.secondaryLabel.withValues(alpha: 0.6),
);

class _PressScale extends StatefulWidget {
  final Widget child;
  final double pressedScale;

  const _PressScale({required this.child, required this.pressedScale});

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    final rect = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );

    for (final metric in rect.computeMetrics()) {
      double distance = 0;
      const dash = 6.0;
      const gap = 4.0;
      while (distance < metric.length) {
        final next = distance + dash;
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}

class _SettingsSection {
  final String title;
  final String body;

  const _SettingsSection(this.title, this.body);
}

class _LanguageOption {
  final String code;
  final String label;
  final String nativeLabel;

  const _LanguageOption({
    required this.code,
    required this.label,
    required this.nativeLabel,
  });
}
