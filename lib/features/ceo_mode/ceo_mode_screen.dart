import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/access/blackout_policy.dart';
import '../../core/access/paid_feature.dart';
import '../../core/access/paywall_launcher.dart';
import '../../core/notifications/notification_center.dart';

import '../../components/components.dart';
import '../../components/skeleton.dart';
import '../../core/providers/ceo_mode_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'blackout_session_start.dart';
import '../../components/ambient_backdrop.dart';
import '../../components/glass_card.dart';
import '../../components/liquid_button.dart';

class CeoModeScreen extends StatefulWidget {
  const CeoModeScreen({super.key, this.openPaywall = showPaywall});

  /// Opens the upgrade offer. The real paywall unless a test says otherwise.
  final Future<void> Function(BuildContext context, {PaidFeature? feature})
  openPaywall;

  @override
  State<CeoModeScreen> createState() => _CeoModeScreenState();
}

class _PressScale extends StatefulWidget {
  final Widget child;
  final double pressedScale;

  const _PressScale({required this.child, this.pressedScale = 0.97});

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 120),
        child: widget.child,
      ),
    );
  }
}

class _CeoModeScreenState extends State<CeoModeScreen> {
  String _t(String key) => context.watch<LanguageProvider>().t(key);
  bool _appliedDeepLinkParams = false;

  @override
  void initState() {
    super.initState();
    // Before the first frame: the session state is restored from the device
    // at once (L39).
    unawaited(context.read<CeoModeProvider>().initialize());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ceo = context.read<CeoModeProvider>();
      // What the plan has left today, so the wheel and the button show it
      // before the user tries rather than after.
      unawaited(ceo.refreshAllowance());
      // Opening Blackout is where the app asks to send notifications.
      //
      // It used to ask on the menu, right after setup: no context, on the one
      // screen already carrying the checklist and the paywall. Here the reason
      // is on screen — this is the feature that has to tell you when a session
      // ends — and every user reaches it, because it is a mission of the guide.
      //
      // On opening rather than on finishing a session: someone who abandons
      // their first blackout still gets asked, and asking after the fact is
      // asking about something that has already happened.
      unawaited(NotificationCenter.instance.requestPermissionsOnce());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_appliedDeepLinkParams) return;
    final params = GoRouterState.of(context).uri.queryParameters;
    final rawDuration = params['duration'];
    final rawStart = params['start'];
    if ((rawDuration == null || rawDuration.trim().isEmpty) &&
        (rawStart == null || rawStart.trim().isEmpty)) {
      return;
    }
    _appliedDeepLinkParams = true;
    final duration = int.tryParse(rawDuration ?? '');
    if (duration != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        // The widget may carry a duration the plan does not cover: it is
        // brought back to the longest one allowed, and the widget is told.
        final applied = await context
            .read<CeoModeProvider>()
            .applyRequestedDuration(
              duration.clamp(
                BlackoutDurationPicker.options.first,
                BlackoutDurationPicker.options.last,
              ),
            );
        unawaited(saveBlackoutWidgetDuration(applied));
      });
    }
  }

  Future<void> _startSession(CeoModeProvider provider) {
    return startBlackoutSession(
      context,
      provider: provider,
      openPaywall: widget.openPaywall,
      confirm: () async {
        final confirmed = await _showStartConfirmation(provider) == true;
        if (confirmed) await HapticFeedback.mediumImpact();
        return confirmed;
      },
    );
  }

  Future<void> _handleProtectionAction(CeoModeProvider provider) async {
    if (isAndroidPlatform) {
      await openProtectionExplanation(context, provider);
      return;
    }
    if (provider.protectionStatus.shouldOpenSettings) {
      await provider.openSystemSettings();
      if (!mounted) return;
      await provider.refreshProtectionStatus();
      return;
    }
    await provider.requestPermissions();
  }

  String _protectionStatusMessage(CeoModeProvider provider) {
    final status = provider.protectionStatus;
    if (provider.isAuthorized) {
      return _t('blackout_protection_granted');
    }
    // A session is running and the service is gone: nothing is blocked now.
    if (isAndroidPlatform && provider.isSessionActive) {
      return _t('l20_protection_cut');
    }
    if (!status.isSupported) {
      return isAndroidPlatform
          ? _t('blackout_protection_unavailable_android')
          : _t('blackout_protection_unavailable_ios');
    }
    if (status.shouldOpenSettings) {
      return isAndroidPlatform
          ? _t('blackout_protection_off_android')
          : _t('blackout_protection_off_ios');
    }
    return isAndroidPlatform
        ? _t('blackout_protection_grant_android')
        : _t('blackout_protection_grant_ios');
  }

  String _protectionActionLabel(CeoModeProvider provider) {
    if (provider.isAuthorized) return _t('blackout_action_refresh');
    if (!provider.protectionStatus.isSupported) {
      return _t('blackout_action_unavailable');
    }
    return provider.protectionStatus.shouldOpenSettings
        ? _t('blackout_action_open_settings')
        : _t('blackout_action_enable');
  }

  Future<bool?> _showStartConfirmation(CeoModeProvider provider) {
    return showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) {
        return CupertinoPopupSurface(
          isSurfacePainted: false,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.cardBackgroundAlt.withValues(alpha: 0.96),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.glassShadow.withValues(alpha: 0.4),
                  blurRadius: 28,
                  offset: Offset(0, -6),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.borderStrong,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Column(
                      children: [
                        Text(
                          _t('focus_session_duration'),
                          textAlign: TextAlign.center,
                          style: AppTypography.subhead.copyWith(
                            fontSize: 14,
                            color: AppColors.secondaryLabel.withValues(
                              alpha: 0.74,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          blackoutDurationLabel(
                            context.read<LanguageProvider>(),
                            provider.selectedDurationMinutes,
                          ),
                          textAlign: TextAlign.center,
                          style: AppTypography.title3.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.label,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: Text(
                        _t('cancel'),
                        style: AppTypography.callout.copyWith(
                          color: AppColors.label.withValues(alpha: 0.7),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _PressScale(
                      pressedScale: 0.97,
                      child: GestureDetector(
                        onTap: () => Navigator.of(ctx).pop(true),
                        child: Container(
                          width: double.infinity,
                          height: 52,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            gradient: const LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [Color(0xFFFFB04E), Color(0xFFFFD48A)],
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _t('blackout_confirm_start'),
                            style: AppTypography.callout.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.background,
                            ),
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
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    return Consumer<CeoModeProvider>(
      builder: (context, ceo, _) {
        final canPop = !ceo.isSessionActive;

        return PopScope(
          canPop: canPop,
          child: CupertinoPageScaffold(
            backgroundColor: AppColors.background,
            child: AmbientBackdrop(
              child: SafeArea(
                child: Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      // Until the provider has restored its state, the idle
                      // screen stands in with bones where the restored values
                      // go: it is the screen most people land on.
                      child: Skeleton(
                        active: !ceo.isInitialized,
                        child:
                            !ceo.isInitialized || ceo.state == CeoModeState.idle
                            ? _setupView(ceo)
                            : ceo.state == CeoModeState.active
                            ? _activeView(ceo)
                            : _exitPendingView(ceo),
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
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                            child: _header(ceo),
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
      },
    );
  }

  Widget _header(CeoModeProvider ceo) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            minimumSize: const Size(44, 44),
            onPressed: () => context.go('/home'),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.back,
                  size: 20,
                  color: AppColors.secondaryLabel,
                ),
                const SizedBox(width: 4),
                Text(
                  _t('home'),
                  style: AppTypography.callout.copyWith(
                    fontSize: 16,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          if (ceo.isSessionActive)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: AppColors.primaryOrange.withValues(alpha: 0.14),
                border: Border.all(
                  color: AppColors.primaryOrange.withValues(alpha: 0.42),
                  width: 0.9,
                ),
              ),
              child: Text(
                _t('blackout_locked'),
                style: AppTypography.caption1.copyWith(
                  fontSize: 10,
                  color: AppColors.primaryOrange,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _CeoCountdownRing({
    required int remainingSeconds,
    required int totalSeconds,
  }) {
    final total = totalSeconds <= 0 ? 1 : totalSeconds;
    final progress = (remainingSeconds / total).clamp(0.0, 1.0);
    final minutes = (remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (remainingSeconds % 60).toString().padLeft(2, '0');
    return SizedBox(
      height: 200,
      width: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(200, 200),
            painter: _CountdownRingPainter(
              progress: progress,
              baseColor: AppColors.borderStrong.withValues(alpha: 0.2),
              accentColor: AppColors.primaryOrange,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$minutes:$seconds',
                style: AppTypography.heroDisplay.copyWith(
                  fontSize: 46,
                  color: AppColors.primaryOrange,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _t('blackout_remaining'),
                style: AppTypography.caption1.copyWith(
                  fontSize: 11,
                  color: AppColors.secondaryLabel,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The idle screen. Before the provider is initialized ([Skeleton] above),
  /// its titles, cards and essential apps are already there; the wheel's
  /// durations, the protection line and the start button are bones.
  Widget _setupView(CeoModeProvider ceo) {
    final language = context.watch<LanguageProvider>();
    final pending = !ceo.isInitialized;
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 92, 8, 24),
      children: [
        Text(
          _t('blackout_mode'),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: '.SF Pro Display',
            fontSize: 38,
            fontWeight: FontWeight.w800,
            height: 1,
            letterSpacing: -0.6,
            color: AppColors.label,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _t('blackout_subtitle'),
          style: AppTypography.body.copyWith(
            fontSize: 14,
            height: 1.3,
            fontWeight: FontWeight.w500,
            color: AppColors.secondaryLabel.withValues(alpha: 0.78),
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          borderRadius: 24,
          level: GlassCardLevel.standard,
          showEdgeGlow: false,
          border: Border.all(
            color: AppColors.border.withValues(alpha: 0.30),
            width: 0.5,
          ),
          gradientColors: [
            AppColors.cardBackgroundStrong.withValues(alpha: 0.46),
            AppColors.cardBackgroundAlt.withValues(alpha: 0.36),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _setupSectionTitle(_t('blackout_duration')),
              const SizedBox(height: 9),
              Container(
                height: 118,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  color: AppColors.background.withValues(alpha: 0.5),
                  border: Border.all(
                    color: AppColors.border.withValues(alpha: 0.30),
                    width: 0.5,
                  ),
                ),
                child: BoneSwap(
                  pending: pending,
                  bone: const _DurationWheelBone(),
                  child: BlackoutDurationPicker(
                    selectedMinutes: ceo.selectedDurationMinutes,
                    allowance: ceo.allowance,
                    labelFor: (minutes) =>
                        blackoutDurationLabel(language, minutes),
                    lockedLabel: _t('blackout_duration_locked'),
                    onSelected: (minutes) {
                      ceo.setDuration(minutes);
                      unawaited(saveBlackoutWidgetDuration(minutes));
                    },
                    onLockedSelected: () => widget.openPaywall(
                      context,
                      feature: PaidFeature.blackoutUnlimited,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          borderRadius: 24,
          level: GlassCardLevel.standard,
          showEdgeGlow: false,
          border: Border.all(
            color: AppColors.border.withValues(alpha: 0.30),
            width: 0.5,
          ),
          gradientColors: [
            AppColors.cardBackgroundStrong.withValues(alpha: 0.46),
            AppColors.cardBackgroundAlt.withValues(alpha: 0.36),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _setupSectionTitle(_t('blackout_essential_apps')),
              const SizedBox(height: 9),
              _approvedAppItem(CupertinoIcons.phone, _t('blackout_app_phone')),
              const SizedBox(height: 6),
              _approvedAppItem(
                CupertinoIcons.chat_bubble_2,
                _t('blackout_app_messages'),
              ),
              const SizedBox(height: 6),
              _approvedAppItem(
                CupertinoIcons.calendar,
                _t('blackout_app_calendar'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          borderRadius: 18,
          level: GlassCardLevel.standard,
          showEdgeGlow: false,
          border: Border.all(
            color: AppColors.border.withValues(alpha: 0.30),
            width: 0.5,
          ),
          child: BoneSwap(
            pending: pending,
            bone: const _ProtectionLineBone(),
            child: Row(
              children: [
                Icon(
                  ceo.isAuthorized
                      ? CupertinoIcons.checkmark_shield_fill
                      : CupertinoIcons.shield_lefthalf_fill,
                  size: 18,
                  color: ceo.isAuthorized
                      ? AppColors.success
                      : AppColors.primaryOrange,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _protectionStatusMessage(ceo),
                    style: _protectionMessageStyle,
                  ),
                ),
                CupertinoButton(
                  padding: _protectionActionPadding,
                  minimumSize: Size.zero,
                  onPressed: () => _handleProtectionAction(ceo),
                  child: Text(
                    _protectionActionLabel(ceo),
                    style: _protectionActionStyle,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        // Which control stands here (start, or the day's session used) is
        // only known once the provider is ready. Until then the start button
        // stands in, switched off: its label is fixed text.
        BoneSwap(
          pending: pending,
          bone: _startButton(ceo, enabled: false),
          child: ceo.allowance.canStartNow
              ? _startButton(ceo)
              : Column(children: _dayUsedControls()),
        ),
      ],
    );
  }

  /// The start button. Switched off ([enabled] false) it is drawn as the app
  /// draws a button with nothing to do (see [LiquidButton]): a faint fill, a
  /// tertiary label, no press.
  Widget _startButton(CeoModeProvider ceo, {bool enabled = true}) {
    final busy = enabled && ceo.isBusy;
    final button = GestureDetector(
      onTap: !enabled || busy ? null : () => _startSession(ceo),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 140),
        opacity: busy ? 0.85 : 1,
        child: Container(
          width: double.infinity,
          height: _startButtonHeight,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: enabled
                  ? [
                      AppColors.label.withValues(alpha: 0.88),
                      AppColors.secondaryLabel.withValues(alpha: 0.84),
                    ]
                  : [
                      AppColors.label.withValues(alpha: 0.10),
                      AppColors.label.withValues(alpha: 0.07),
                    ],
            ),
            border: Border.all(
              color: AppColors.border.withValues(alpha: 0.40),
              width: 0.5,
            ),
          ),
          alignment: Alignment.center,
          child: busy
              ? CupertinoActivityIndicator(color: AppColors.background)
              : Text(
                  _t('blackout_confirm_start'),
                  style: AppTypography.callout.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: enabled
                        ? AppColors.background
                        : AppColors.tertiaryLabel,
                  ),
                ),
        ),
      ),
    );
    if (!enabled) return Semantics(button: true, enabled: false, child: button);
    return _PressScale(pressedScale: 0.96, child: button);
  }

  /// The free session of the day is used: the button says when the next one
  /// is, and the way to not wait is one tap away.
  List<Widget> _dayUsedControls() {
    return [
      Container(
        width: double.infinity,
        height: 54,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: AppColors.cardBackgroundStrong.withValues(alpha: 0.5),
          border: Border.all(
            color: AppColors.border.withValues(alpha: 0.30),
            width: 0.5,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          _t('blackout_free_next_session'),
          style: AppTypography.callout.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.secondaryLabel,
          ),
        ),
      ),
      const SizedBox(height: 4),
      CupertinoButton(
        minimumSize: const Size(44, 44),
        onPressed: () =>
            widget.openPaywall(context, feature: PaidFeature.blackoutUnlimited),
        child: Text(
          _t('blackout_free_unlimited_link'),
          style: AppTypography.callout.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppColors.primaryOrange,
          ),
        ),
      ),
    ];
  }

  Widget _setupSectionTitle(String label) {
    return Text(
      label,
      style: AppTypography.callout.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: AppColors.secondaryLabel,
        letterSpacing: 0,
      ),
    );
  }

  /// Shown during a session once the Accessibility service has stopped: nothing
  /// is blocked, and the way back is the explanation screen.
  Widget _protectionCutBanner(CeoModeProvider provider) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      borderRadius: 18,
      level: GlassCardLevel.standard,
      showEdgeGlow: false,
      border: Border.all(
        color: AppColors.warning.withValues(alpha: 0.5),
        width: 0.8,
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.shield_lefthalf_fill,
            size: 18,
            color: AppColors.warning,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _t('l20_protection_cut'),
              style: AppTypography.footnote.copyWith(
                fontSize: 12,
                height: 1.25,
                color: AppColors.label,
              ),
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: Size.zero,
            onPressed: () =>
                unawaited(openProtectionExplanation(context, provider)),
            child: Text(
              _t('blackout_action_open_settings'),
              style: AppTypography.mono.copyWith(
                fontSize: 11,
                color: const Color(0xFF4C7DFF),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _activeView(CeoModeProvider ceo) {
    final totalSeconds = ceo.selectedDurationMinutes * 60;
    final remainingSeconds = ceo.sessionRemainingSeconds;
    final unlockAt = DateTime.now().add(Duration(seconds: remainingSeconds));
    final unlockLabel =
        '${unlockAt.hour.toString().padLeft(2, '0')}:${unlockAt.minute.toString().padLeft(2, '0')}';
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            // Fill the available height so the card + action sit centered
            // instead of clinging to the top with a large empty gap below.
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              // Top inset clears the translucent header; content then centers.
              padding: const EdgeInsets.fromLTRB(6, 60, 6, 16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isAndroidPlatform && !ceo.isAuthorized) ...[
                    _protectionCutBanner(ceo),
                    const SizedBox(height: 14),
                  ],
                  _glowSurface(
                    glowColor: AppColors.primaryOrange.withValues(alpha: 0.22),
                    borderRadius: 32,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(20, 28, 20, 26),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(32),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppColors.cardBackgroundAlt.withValues(alpha: 0.96),
                            AppColors.cardBase.withValues(alpha: 0.98),
                          ],
                        ),
                        border: Border.all(
                          color: AppColors.primaryOrange.withValues(
                            alpha: 0.35,
                          ),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primaryOrange.withValues(
                              alpha: 0.12,
                            ),
                            blurRadius: 28,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Status badge — reinforces the locked state.
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primaryOrange.withValues(
                                alpha: 0.14,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppColors.primaryOrange.withValues(
                                  alpha: 0.42,
                                ),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  CupertinoIcons.lock_fill,
                                  size: 13,
                                  color: AppColors.primaryOrange,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  _t('blackout_active').toUpperCase(),
                                  style: AppTypography.caption1.copyWith(
                                    fontSize: 11,
                                    color: AppColors.primaryOrange,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 28),
                          // Hero — countdown ring.
                          _CeoCountdownRing(
                            remainingSeconds: remainingSeconds,
                            totalSeconds: totalSeconds,
                          ),
                          const SizedBox(height: 22),
                          // Concrete unlock time — removes ambiguity.
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.lock_open,
                                size: 14,
                                color: AppColors.secondaryLabel,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${_t('blackout_unlocks_at')} $unlockLabel',
                                style: AppTypography.subhead.copyWith(
                                  fontSize: 13,
                                  color: AppColors.secondaryLabel,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Container(
                            height: 1,
                            width: double.infinity,
                            color: AppColors.borderStrong.withValues(
                              alpha: 0.25,
                            ),
                          ),
                          const SizedBox(height: 16),
                          // Reassurance copy.
                          Text(
                            _t('blackout_active_description'),
                            textAlign: TextAlign.center,
                            style: AppTypography.subhead.copyWith(
                              fontSize: 13,
                              height: 1.4,
                              color: AppColors.secondaryLabel,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  LiquidButton(
                    label: _t(
                      'blackout_request_exit',
                    ).replaceAll('{minutes}', '10'),
                    fullWidth: true,
                    onPressed: ceo.requestExit,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _exitPendingView(CeoModeProvider ceo) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dialSize = constraints.maxWidth.clamp(260.0, 340.0);

        return SizedBox(
          height: constraints.maxHeight,
          width: double.infinity,
          child: Column(
            children: [
              const Spacer(flex: 3),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: _glowSurface(
                    glowColor: AppColors.error.withValues(alpha: 0.16),
                    borderRadius: 220,
                    child: SizedBox(
                      width: dialSize,
                      height: dialSize,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: const Alignment(0, -0.08),
                            radius: 0.92,
                            colors: [
                              AppColors.backgroundLight.withValues(alpha: 0.96),
                              AppColors.cardBackgroundAlt.withValues(
                                alpha: 0.96,
                              ),
                              AppColors.background.withValues(alpha: 0.98),
                            ],
                            stops: const [0, 0.62, 1],
                          ),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.38),
                            width: 1.15,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.error.withValues(alpha: 0.12),
                              blurRadius: 44,
                              spreadRadius: -10,
                            ),
                            BoxShadow(
                              color: AppColors.black.withValues(alpha: 0.22),
                              blurRadius: 28,
                              offset: const Offset(0, 14),
                              spreadRadius: -12,
                            ),
                          ],
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: dialSize * 0.82,
                              height: dialSize * 0.82,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.white.withValues(
                                    alpha: 0.04,
                                  ),
                                  width: 1,
                                ),
                              ),
                            ),
                            Container(
                              width: dialSize * 0.56,
                              height: dialSize * 0.56,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.white.withValues(alpha: 0.015),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: AppColors.white.withValues(
                                        alpha: 0.055,
                                      ),
                                      border: Border.all(
                                        color: AppColors.white.withValues(
                                          alpha: 0.08,
                                        ),
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      CupertinoIcons.timer,
                                      size: 22,
                                      color: AppColors.secondaryLabel,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    ceo.exitCountdownLabel,
                                    textAlign: TextAlign.center,
                                    style: AppTypography.heroDisplay.copyWith(
                                      fontSize: dialSize < 300 ? 62 : 72,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.label,
                                      letterSpacing: -2.6,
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
              ),
              const SizedBox(height: 30),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: LiquidButton(
                    label: _t('blackout_return_to_session'),
                    fullWidth: true,
                    onPressed: ceo.returnToSession,
                  ),
                ),
              ),
              if (ceo.canFinalizeExit) ...[
                const SizedBox(height: 10),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: LiquidButton(
                      label: _t('blackout_quit_now'),
                      fullWidth: true,
                      onPressed: ceo.finalizeExit,
                    ),
                  ),
                ),
              ],
              const Spacer(flex: 4),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: _blackoutRestartNotice(),
                ),
              ),
              const SizedBox(height: 4),
            ],
          ),
        );
      },
    );
  }

  /// Bottom notice on the exit-pending screen: leaving the app or locking the
  /// phone resets the exit countdown to 10:00 (anti-cheat). Theme-aware via
  /// AppColors so it reads correctly in both light and dark themes.
  Widget _blackoutRestartNotice() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.cardBackgroundStrong.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.warning.withValues(alpha: 0.30),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.warning.withValues(alpha: 0.14),
            ),
            alignment: Alignment.center,
            child: Icon(
              CupertinoIcons.lock_fill,
              size: 17,
              color: AppColors.warning,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _t('blackout_exit_reset_warning'),
              style: AppTypography.footnote.copyWith(
                fontSize: 13,
                height: 1.36,
                color: AppColors.secondaryLabel,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _approvedAppItem(IconData icon, String label) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: AppColors.background.withValues(alpha: 0.32),
        border: Border.all(
          color: AppColors.border.withValues(alpha: 0.30),
          width: 0.5,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: AppColors.moduleIconBackground.withValues(alpha: 0.72),
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: 18,
              color: AppColors.secondaryLabel.withValues(alpha: 0.82),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: AppTypography.body.copyWith(
              fontSize: 15,
              color: AppColors.label,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _glowSurface({
    required Widget child,
    required Color glowColor,
    double borderRadius = 20,
  }) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: Container(
              margin: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(borderRadius),
                boxShadow: [
                  BoxShadow(color: glowColor, blurRadius: 26, spreadRadius: -2),
                ],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

const double _startButtonHeight = 54;

const EdgeInsets _protectionActionPadding = EdgeInsets.symmetric(
  horizontal: 8,
  vertical: 4,
);

TextStyle get _protectionMessageStyle => AppTypography.footnote.copyWith(
  fontSize: 12,
  height: 1.25,
  color: AppColors.secondaryLabel,
);

TextStyle get _protectionActionStyle => AppTypography.mono.copyWith(
  fontSize: 11,
  color: const Color(0xFF4C7DFF),
  fontWeight: FontWeight.w600,
);

/// The protection line before the provider has read the protection status:
/// the shield, the status and its action are bones of their own sizes.
class _ProtectionLineBone extends StatelessWidget {
  const _ProtectionLineBone();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Bone.circle(size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.58,
              child: Bone.text(_protectionMessageStyle),
            ),
          ),
        ),
        Padding(
          padding: _protectionActionPadding,
          child: Bone.text(_protectionActionStyle, width: 56),
        ),
      ],
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  _CountdownRingPainter({
    required this.progress,
    required this.baseColor,
    required this.accentColor,
  });

  final double progress;
  final Color baseColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = 12.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide - strokeWidth) / 2;

    final basePaint = Paint()
      ..color = baseColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final progressPaint = Paint()
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: [
          accentColor.withValues(alpha: 0.12),
          accentColor.withValues(alpha: 0.7),
          accentColor,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, basePaint);
    final sweep = math.pi * 2 * progress;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.accentColor != accentColor;
  }
}

/// The wheel that sets how long a Blackout lasts.
///
/// Every duration stays on the wheel. The ones [allowance] does not cover carry
/// a lock: landing on one opens [onLockedSelected] (the upgrade offer) and
/// sends the wheel back to the last duration that was free to take. Nothing is
/// reported while the wheel is still moving, only where it comes to rest.
class BlackoutDurationPicker extends StatefulWidget {
  const BlackoutDurationPicker({
    super.key,
    required this.selectedMinutes,
    required this.allowance,
    required this.labelFor,
    required this.lockedLabel,
    required this.onSelected,
    required this.onLockedSelected,
  });

  static const List<int> options = blackoutDurations;

  /// Key of the lock shown beside [minutes], when that duration is locked.
  static Key lockKey(int minutes) =>
      ValueKey('blackout-duration-lock-$minutes');

  final int selectedMinutes;
  final BlackoutAllowance allowance;
  final String Function(int minutes) labelFor;

  /// Read aloud for the lock, which is otherwise only an icon.
  final String lockedLabel;

  /// The wheel rested on a duration the plan covers.
  final ValueChanged<int> onSelected;

  /// The wheel rested on a duration the plan does not cover.
  final VoidCallback onLockedSelected;

  @override
  State<BlackoutDurationPicker> createState() => _BlackoutDurationPickerState();
}

class _BlackoutDurationPickerState extends State<BlackoutDurationPicker> {
  static const double _lockSlot = 23;

  late final FixedExtentScrollController _controller;
  late int _pendingIndex;
  late int _allowedIndex;

  /// The nearest duration at or below [minutes] on the wheel.
  int _indexFor(int minutes) {
    final index = BlackoutDurationPicker.options.lastIndexWhere(
      (option) => option <= minutes,
    );
    return index < 0 ? 0 : index;
  }

  @override
  void initState() {
    super.initState();
    _pendingIndex = _allowedIndex = _indexFor(widget.selectedMinutes);
    _controller = FixedExtentScrollController(initialItem: _pendingIndex);
  }

  @override
  void didUpdateWidget(BlackoutDurationPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The duration changed from outside the wheel (the widget's link, a plan
    // that no longer covers the pick): the wheel follows. A change the wheel
    // itself reported already has it in place.
    if (oldWidget.selectedMinutes == widget.selectedMinutes) return;
    final index = _indexFor(widget.selectedMinutes);
    _allowedIndex = index;
    if (index != _pendingIndex) {
      _pendingIndex = index;
      _controller.jumpToItem(index);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    // Deferred: the wheel is still finishing its scroll when this arrives, and
    // sending it somewhere else from inside that would cancel the new move.
    if (notification is ScrollEndNotification) scheduleMicrotask(_settle);
    return false;
  }

  void _settle() {
    if (!mounted) return;
    final minutes = BlackoutDurationPicker.options[_pendingIndex];
    if (widget.allowance.allowsDuration(minutes)) {
      _allowedIndex = _pendingIndex;
      if (minutes != widget.selectedMinutes) widget.onSelected(minutes);
      return;
    }
    widget.onLockedSelected();
    _controller.animateToItem(
      _allowedIndex,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _row(int minutes) {
    final locked = !widget.allowance.allowsDuration(minutes);
    final chosen = minutes == widget.selectedMinutes;
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Same width on both sides, so the durations stay centred on the
          // wheel whether or not a lock sits beside them.
          const SizedBox(width: _lockSlot),
          Text(
            widget.labelFor(minutes),
            style: _wheelLabelStyle.copyWith(
              color: chosen
                  ? AppColors.label
                  : AppColors.secondaryLabel.withValues(
                      alpha: locked ? 0.3 : 0.42,
                    ),
            ),
          ),
          SizedBox(
            width: _lockSlot,
            child: locked
                ? Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      CupertinoIcons.lock_fill,
                      key: BlackoutDurationPicker.lockKey(minutes),
                      size: 15,
                      color: AppColors.primaryOrange.withValues(alpha: 0.75),
                      semanticLabel: widget.lockedLabel,
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: CupertinoPicker(
        itemExtent: _wheelItemExtent,
        scrollController: _controller,
        onSelectedItemChanged: (index) => _pendingIndex = index,
        selectionOverlay: const _WheelSelectionBand(),
        children: BlackoutDurationPicker.options
            .map(_row)
            .toList(growable: false),
      ),
    );
  }
}

const double _wheelItemExtent = 34;

TextStyle get _wheelLabelStyle =>
    AppTypography.mono.copyWith(fontSize: 21, fontWeight: FontWeight.w800);

/// The band that marks the chosen row of the duration wheel.
class _WheelSelectionBand extends StatelessWidget {
  const _WheelSelectionBand();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.border.withValues(alpha: 0.40),
          width: 0.5,
        ),
        color: AppColors.white.withValues(alpha: 0.035),
      ),
    );
  }
}

/// The duration wheel before the chosen duration is known: its band is drawn
/// for real, and the durations are bones where the wheel draws them, smaller
/// and fainter away from the band.
class _DurationWheelBone extends StatelessWidget {
  const _DurationWheelBone();

  /// The rows around the band, as the wheel shows them: distance from the
  /// centre, width of the label, how much the curve squeezes it, and how
  /// faint it is. Widths differ like "30 min" and "1 h 00" do.
  static const _neighbours = [
    (offset: -47.5, width: 66.0, squeeze: 0.45, opacity: 0.3),
    (offset: -28.5, width: 70.0, squeeze: 0.85, opacity: 0.5),
    (offset: 28.5, width: 62.0, squeeze: 0.85, opacity: 0.5),
    (offset: 47.5, width: 60.0, squeeze: 0.45, opacity: 0.3),
  ];

  @override
  Widget build(BuildContext context) {
    final label = _wheelLabelStyle;
    return SizedBox.expand(
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          const SizedBox(
            height: _wheelItemExtent,
            width: double.infinity,
            child: _WheelSelectionBand(),
          ),
          Bone.text(label, width: 73),
          for (final row in _neighbours)
            Transform.translate(
              offset: Offset(0, row.offset),
              child: Opacity(
                opacity: row.opacity,
                child: Transform.scale(
                  scaleY: row.squeeze,
                  child: Bone.text(label, width: row.width),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
