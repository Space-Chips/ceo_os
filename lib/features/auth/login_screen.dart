import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../components/components.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import 'apple_sign_in_button.dart';
import 'google_sign_in_button.dart';
import '../../core/theme/app_colors.dart';
import 'sign_in_shortcut.dart';
import '../../core/theme/app_typography.dart';
import 'auth_support.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _showError(dynamic error) async {
    if (!mounted) return;
    final language = context.read<LanguageProvider>();
    await showAuthDialog(
      context,
      title: language.t('auth_error_title'),
      message: humanizeAuthError(error, language: language),
    );
  }

  Future<void> _login() async {
    final language = context.read<LanguageProvider>();
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text;
    if (!isValidEmail(email)) {
      await showAuthDialog(
        context,
        title: language.t('auth_invalid_email_title'),
        message: language.t('auth_invalid_email_message'),
      );
      return;
    }
    if (password.isEmpty) {
      await showAuthDialog(
        context,
        title: language.t('auth_password_required_title'),
        message: language.t('auth_password_required_message'),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      await context.read<AuthProvider>().login(email, password);
    } catch (e) {
      await _showError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resetPassword() async {
    final language = context.read<LanguageProvider>();
    final email = _emailCtrl.text.trim();
    if (!isValidEmail(email)) {
      await showAuthDialog(
        context,
        title: language.t('auth_reset_password_title'),
        message: language.t('auth_reset_password_enter_email_first'),
      );
      return;
    }

    try {
      await context.read<AuthProvider>().resetPassword(email);
      if (!mounted) return;
      await showAuthDialog(
        context,
        title: language.t('auth_check_email_title'),
        message: language
            .t('auth_check_email_reset_message')
            .replaceAll('{email}', email),
      );
    } catch (e) {
      await _showError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    final language = context.watch<LanguageProvider>();
    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: Stack(
        children: [
          // Background Glow
          Positioned(
            top: -100,
            right: -50,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primaryOrange.withValues(alpha: 0.08),
              ),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 100, sigmaY: 100),
                child: Container(color: CupertinoColors.transparent),
              ),
            ),
          ),

          // A way back to onboarding. This screen is only ever reached by
          // stepping out of that flow, and stepping out has to be reversible —
          // otherwise a user who taps the link to check something is stranded
          // on a login they may not want. Leaving also drops the mark the link
          // set: they are carrying on with onboarding after all.
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                minimumSize: const Size(44, 44),
                onPressed: () async {
                  await SignInShortcut.clear();
                  if (context.mounted) context.go('/control-center-setup');
                },
                child: Icon(
                  CupertinoIcons.back,
                  color: AppColors.secondaryLabel,
                  size: 22,
                ),
              ),
            ),
          ),

          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header
                    Text(
                      language.t('welcome_back'),
                      textAlign: TextAlign.center,
                      style: AppTypography.largeTitle.copyWith(
                        fontSize: 31,
                        fontWeight: FontWeight.w700,
                        color: AppColors.label,
                        letterSpacing: -0.95,
                      ),
                    ),
                    const SizedBox(height: 48),

                    // Auth Form
                    GlassCard(
                      blur: 40,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GlassInputField(
                            placeholder: language.t('auth_email'),
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.username],
                            prefix: Icon(
                              CupertinoIcons.mail,
                              size: 16,
                              color: AppColors.secondaryLabel,
                            ),
                          ),
                          const SizedBox(height: 14),
                          GlassInputField(
                            placeholder: language.t('auth_password'),
                            controller: _passCtrl,
                            obscureText: true,
                            autocorrect: false,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.password],
                            prefix: Icon(
                              CupertinoIcons.lock,
                              size: 16,
                              color: AppColors.secondaryLabel,
                            ),
                          ),
                          const SizedBox(height: 28),
                          LiquidButton(
                            label: language.t('auth_sign_in'),
                            fullWidth: true,
                            isLoading: _loading,
                            onPressed: _login,
                          ),
                          const SizedBox(height: 14),
                          Center(
                            child: CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              onPressed: _loading ? null : _resetPassword,
                              child: Text(
                                language.t('auth_forgot_password'),
                                style: AppTypography.footnote.copyWith(
                                  fontSize: 13,
                                  color: AppColors.primaryOrange,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),
                    // Sign in with Apple — Apple Guideline 4.8 requires this
                    // to be offered when a third-party login is offered.
                    const AppleSignInButton(),
                    const SizedBox(height: 12),
                    const GoogleSignInButton(),
                    const SizedBox(height: 24),

                    // No way over to sign-up from here, deliberately. This
                    // screen is only ever reached as a shortcut *out* of
                    // onboarding, by someone who already has an account.
                    // Offering to create one would send them back to the start
                    // of the very flow they just left — and skip the whole
                    // onboarding that sign-up now comes at the end of.
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
