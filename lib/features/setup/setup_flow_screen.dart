import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../components/ambient_backdrop.dart';
import '../../components/glass_card.dart';
import '../../components/liquid_button.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'setup_flow_controller.dart';

/// The explanation Google Play requires before the Accessibility settings open,
/// with one button to open them and one to decline. Coming back with the service
/// on closes this screen with `true`. Coming back with it still off leaves the
/// screen where it is and says nothing about the refusal.
class SetupFlowScreen extends StatefulWidget {
  const SetupFlowScreen({super.key});

  @override
  State<SetupFlowScreen> createState() => _SetupFlowScreenState();
}

class _SetupFlowScreenState extends State<SetupFlowScreen>
    with WidgetsBindingObserver {
  final ValueNotifier<bool> _showReturnOverlay = ValueNotifier(false);
  bool _closing = false;

  /// The Settings were opened from this screen. Set on the tap, so the hint below
  /// only speaks about a return from them.
  bool _openedSettings = false;

  /// Back from the Settings with the service still not connected.
  bool _backWithoutAccess = false;

  String _t(String key) => context.read<LanguageProvider>().t(key);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_ensureInitialized());
  }

  Future<void> _ensureInitialized() async {
    final controller = context.read<SetupFlowController>();
    await controller.initialize();
    // The controller outlives this screen, so its state may be from an earlier
    // visit: read it again before deciding there is nothing left to explain.
    await controller.refreshPermissionStates();
    if (!mounted) return;
    if (controller.allPermissionsGranted) _close(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _showReturnOverlay.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_handleReturnFromSettings());
    }
  }

  /// Re-reads the real state on every return to the app. A switch still off is
  /// not treated as a refusal: the screen simply stays up.
  Future<void> _handleReturnFromSettings() async {
    if (_closing) return;
    final controller = context.read<SetupFlowController>();
    // Android binds the service a moment after the switch is turned on, and the
    // user can be back before it has. Asked again for a few seconds, so a switch
    // just turned on is not taken for one left off.
    for (var attempt = 0; attempt < 8; attempt++) {
      await controller.refreshPermissionStates();
      if (!mounted || _closing) return;
      if (controller.allPermissionsGranted) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (!mounted) return;
    if (!controller.allPermissionsGranted) {
      // The switch may well be on already, while the service is not connected:
      // the hint says how to reset it. The native state does not tell the two
      // apart, so the hint is shown on the return, not on the state.
      if (_openedSettings) setState(() => _backWithoutAccess = true);
      return;
    }
    _showReturnOverlay.value = true;
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) _close(true);
  }

  void _close(bool granted) {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop(granted);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    context.watch<LanguageProvider>().languageCode;
    return Consumer<SetupFlowController>(
      // No loading state: nothing on this page comes from the permission read.
      // The explanation and its two buttons are the same whatever it finds, so
      // the page is drawn at once, and closes by itself if the read finds the
      // service already connected.
      builder: (context, controller, _) {
        return AmbientBackdrop(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: Stack(
                children: [
                  const _SetupDecorations(),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 18,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            _t('l20_setup_title'),
                            style: AppTypography.largeTitle.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: AppColors.label,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Expanded(
                          child: SingleChildScrollView(
                            child: GlassCard(
                              level: GlassCardLevel.elevated,
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _Point(text: _t('l20_setup_reads')),
                                  const SizedBox(height: 14),
                                  _Point(text: _t('l20_setup_uses')),
                                  const SizedBox(height: 14),
                                  _Point(text: _t('l20_setup_device')),
                                  const SizedBox(height: 14),
                                  _Point(text: _t('l20_setup_not_read')),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _SettingsPath(text: _t('setup_if_switch_disabled')),
                        if (_backWithoutAccess) ...[
                          const SizedBox(height: 10),
                          Text(
                            _t('setup_already_on_hint'),
                            style: AppTypography.footnote.copyWith(
                              color: AppColors.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        LiquidButton(
                          label: _t('l20_setup_accept'),
                          fullWidth: true,
                          height: 56,
                          onPressed: () {
                            setState(() => _openedSettings = true);
                            unawaited(controller.openAccessibilitySettings());
                          },
                        ),
                        CupertinoButton(
                          onPressed: () => _close(false),
                          child: Text(
                            _t('l20_not_now'),
                            style: AppTypography.body.copyWith(
                              color: AppColors.secondaryLabel,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: _showReturnOverlay,
                    builder: (context, visible, _) {
                      return IgnorePointer(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          opacity: visible ? 1 : 0,
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  AppColors.accent.withValues(alpha: 0.12),
                                  AppColors.themeGlow.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                            child: Center(
                              child: AnimatedScale(
                                scale: visible ? 1 : 0.98,
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                child: GlassCard(
                                  level: GlassCardLevel.elevated,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 14,
                                  ),
                                  borderRadius: 18,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        CupertinoIcons.checkmark_seal_fill,
                                        color: AppColors.success,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        _t('setup_back_in_wakeapp'),
                                        style: AppTypography.footnote
                                            .copyWith(
                                              color: AppColors.label,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Point extends StatelessWidget {
  final String text;

  const _Point({required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: AppColors.accent,
              shape: BoxShape.circle,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: AppTypography.body.copyWith(color: AppColors.label),
          ),
        ),
      ],
    );
  }
}

/// The path to Android's restricted-settings switch. Its `{menu}` step is the
/// app-info menu, drawn as the three-dot icon the phone shows rather than a
/// character the font may not have.
class _SettingsPath extends StatelessWidget {
  final String text;

  const _SettingsPath({required this.text});

  static const _menu = '{menu}';

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.footnote.copyWith(
      color: AppColors.secondaryLabel,
    );
    final parts = text.split(_menu);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(
                  CupertinoIcons.ellipsis_vertical,
                  size: style.fontSize,
                  color: style.color,
                ),
              ),
            TextSpan(text: parts[i]),
          ],
        ],
      ),
    );
  }
}

class _SetupDecorations extends StatelessWidget {
  const _SetupDecorations();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -120,
            right: -80,
            child: _GlowBlob(
              size: 240,
              colors: [
                AppColors.accent.withValues(alpha: 0.16),
                AppColors.accentLight.withValues(alpha: 0.02),
              ],
            ),
          ),
          Positioned(
            bottom: -140,
            left: -60,
            child: _GlowBlob(
              size: 260,
              colors: [
                AppColors.themeGlow.withValues(alpha: 0.12),
                AppColors.background.withValues(alpha: 0),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GlowBlob extends StatelessWidget {
  final double size;
  final List<Color> colors;

  const _GlowBlob({required this.size, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: colors, stops: const [0.0, 1.0]),
      ),
    );
  }
}
