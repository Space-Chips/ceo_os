import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../components/glass_card.dart';
import '../../components/liquid_button.dart';
import '../../components/narrator_language_toggle.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'auth_support.dart';
import 'pending_signup_store.dart';

/// Where a brand-new account confirms its email — by typing the six-digit code
/// Supabase just sent, not by leaving for a mail client and hoping to find the
/// way back.
///
/// The screen this replaces was purely informative ("go check your inbox"),
/// which made the confirmation happen somewhere the app could not see: the
/// user left, tapped a link, and came back — or didn't. Here the whole
/// confirmation happens on one screen, keyboard already open, and the code is
/// the only thing between signing up and being set up.
class SignupCodeScreen extends StatefulWidget {
  final String email;

  /// How the screen confirms a code. Production leaves this null and the
  /// screen asks [AuthProvider]. It exists because `AuthProvider` reads
  /// `Supabase.instance` in a field initializer, so a test cannot hand the
  /// screen a stand-in provider — and a screen whose one job cannot be
  /// exercised without a live backend is a screen nothing checks.
  final Future<void> Function(String code)? verifyCode;

  /// How the screen asks for another code. Same seam, same reason.
  final Future<void> Function()? resendCode;

  const SignupCodeScreen({
    super.key,
    required this.email,
    this.verifyCode,
    this.resendCode,
  });

  @override
  State<SignupCodeScreen> createState() => _SignupCodeScreenState();
}

class _SignupCodeScreenState extends State<SignupCodeScreen> {
  /// Mirrors "Email OTP length" in the project's Auth settings. The two have
  /// to agree: a box count that does not match the server's length is a screen
  /// that can never submit a complete code.
  static const int _codeLength = 6;

  /// Mirrors the project's `Minimum interval per user`. The server is the one
  /// that enforces it; the countdown only stops the user from spending a
  /// request on an answer that is already decided.
  static const Duration _resendCooldown = Duration(seconds: 60);

  /// Mirrors "Email OTP expiration". Used for *wording only* — never to reject
  /// a code, which stays the server's call. GoTrue answers a wrong code and an
  /// expired one with the same `otp_expired`, so this is what lets the screen
  /// tell the user which of the two actually happened.
  static const Duration _codeLifetime = Duration(seconds: 600);

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  bool _verifying = false;
  bool _resending = false;
  String? _error;

  /// When the code currently in the user's inbox was sent. Read from disk on
  /// entry so a relaunch shows a truthful countdown instead of restarting it,
  /// and refreshed on every resend.
  late DateTime _sentAt;
  Timer? _ticker;

  /// The last code we actually sent to the server. Guards the auto-submit:
  /// without it, every rebuild that leaves six digits in the field — a failed
  /// attempt the user has not edited yet, a rotation, a keyboard dismissal —
  /// would fire another verification and burn through the attempt budget.
  String _submitted = '';

  @override
  void initState() {
    super.initState();
    _sentAt = PendingSignupStore.current?.sentAt ?? DateTime.now();
    _remaining = _remainingFrom(_sentAt);
    _startTicker();
    // The keyboard is the first thing this screen has to offer; asking for it
    // after the first frame is what makes it open with the screen rather than
    // after a tap the user should not have to make.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Seconds left before another code may be asked for.
  ///
  /// Seeded from when the code was actually sent, not from 60 — coming back to
  /// this screen, or relaunching the app onto it, must not hand out a fresh
  /// minute of waiting. From there it is counted down rather than recomputed,
  /// so a suspended app can only ever make the user wait slightly *longer*.
  /// That direction is safe: the interval is enforced by the server, and this
  /// number only decides when to stop offering a request that would be refused.
  int _remaining = 0;

  int _remainingFrom(DateTime sentAt) {
    final left = _resendCooldown - DateTime.now().difference(sentAt);
    return left.isNegative ? 0 : left.inSeconds + 1;
  }

  /// Runs a one-second tick only while there is a countdown to redraw, and
  /// stops itself the moment there is not. A timer that keeps firing after the
  /// button is enabled rebuilds the screen once a second forever, for nothing.
  void _startTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (_remaining <= 0) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _remaining--);
      if (_remaining <= 0) {
        timer.cancel();
        _ticker = null;
      }
    });
  }

  void _onChanged(String value) {
    setState(() {
      // Any edit is the user answering the error, so it stops being true.
      if (_error != null) _error = null;
    });
    if (value.length == _codeLength && value != _submitted && !_verifying) {
      _verify(value);
    }
  }

  Future<void> _verify(String code) async {
    setState(() {
      _verifying = true;
      _submitted = code;
    });

    final language = context.read<LanguageProvider>();
    final verify =
        widget.verifyCode ??
        (String value) => context.read<AuthProvider>().verifySignupCode(
          email: widget.email,
          token: value,
        );

    try {
      await verify(code);
      // Deliberately no navigation. The session opens, `onAuthStateChange`
      // fires, and the router's redirect sends a freshly-created account to
      // the control-center setup on its own. Pushing a route here as well is
      // how the setup gets entered twice.
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _codeErrorMessage(error, language);
        // Clear the boxes so the next attempt starts from an empty field
        // instead of asking the user to delete six digits first.
        _controller.clear();
        _submitted = '';
      });
      _focusNode.requestFocus();
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _resend() async {
    if (_remaining > 0 || _resending) return;

    setState(() {
      _resending = true;
      _error = null;
    });

    final language = context.read<LanguageProvider>();
    final resend =
        widget.resendCode ??
        () => context.read<AuthProvider>().resendSignupCode(widget.email);

    try {
      await resend();
      if (!mounted) return;
      setState(() {
        // A new code is in flight, so the old one is not what the user should
        // be typing and the countdown starts from now.
        _sentAt = DateTime.now();
        _remaining = _resendCooldown.inSeconds;
        _controller.clear();
        _submitted = '';
      });
      _startTicker();
      _focusNode.requestFocus();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = humanizeAuthError(error, language: language));
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  /// Leaves for the sign-up form, having forgotten the address — otherwise the
  /// next cold start would drag the user back here to confirm the very address
  /// they just said was wrong.
  Future<void> _changeAddress() async {
    await PendingSignupStore.clear();
    if (!mounted) return;
    context.go('/signup');
  }

  /// Turns a failed verification into a sentence that says what to do next.
  ///
  /// The rate limit is the one case the server names unambiguously, and the
  /// one case where trying again immediately cannot work. Wrong and expired
  /// share `otp_expired`, so they are told apart here by the clock: past the
  /// code's lifetime, "expired" is the true answer and "wrong code" would send
  /// the user hunting for a typo that is not there.
  String _codeErrorMessage(Object error, LanguageProvider language) {
    if (error is AuthApiException) {
      if (error.statusCode == '429' ||
          error.code == 'over_request_rate_limit' ||
          error.code == 'over_email_send_rate_limit') {
        return language.t('auth_code_error_too_many');
      }
      if (error.code == 'otp_expired' ||
          error.code == 'otp_disabled' ||
          error.statusCode == '403') {
        final age = DateTime.now().difference(_sentAt);
        return age > _codeLifetime
            ? language.t('auth_code_error_expired')
            : language.t('auth_code_error_invalid');
      }
    }
    // Network failures and everything else keep the shared vocabulary the rest
    // of the auth flow already speaks.
    return humanizeAuthError(error, language: language);
  }

  void _focusField() {
    _focusNode.requestFocus();
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    final language = context.watch<LanguageProvider>();
    final remaining = _remaining;

    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: Stack(
        children: [
          // Background glow — same accent as the rest of the auth flow.
          Positioned(
            bottom: -100,
            left: -50,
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
          SafeArea(
            child: Stack(
              children: [
                // AutofillGroup is what lets iOS offer the code it just read in
                // Mail above the keyboard. Without it the hint is inert and the
                // user has to leave the app to fetch six digits by hand.
                AutofillGroup(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 72, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.primaryOrange.withValues(
                                  alpha: 0.18,
                                ),
                              ),
                              child: Icon(
                                CupertinoIcons.envelope_open,
                                size: 40,
                                color: AppColors.primaryOrange,
                              ),
                            ),
                          ),
                          const SizedBox(height: 28),
                          Text(
                            language.t('auth_code_title'),
                            textAlign: TextAlign.center,
                            style: AppTypography.largeTitle.copyWith(
                              fontSize: 31,
                              fontWeight: FontWeight.w700,
                              color: AppColors.label,
                              letterSpacing: -0.95,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _Subtitle(email: widget.email),
                          const SizedBox(height: 32),
                          _CodeField(
                            controller: _controller,
                            focusNode: _focusNode,
                            length: _codeLength,
                            hasError: _error != null,
                            enabled: !_verifying,
                            onChanged: _onChanged,
                            onTap: _focusField,
                          ),
                          const SizedBox(height: 16),
                          _StatusLine(
                            verifying: _verifying,
                            error: _error,
                            verifyingLabel: language.t('auth_code_verifying'),
                          ),
                          const SizedBox(height: 20),
                          LiquidButton(
                            // Disabled, not hidden: a button that disappears
                            // for a minute reads as a feature that broke.
                            onPressed: remaining > 0 ? null : _resend,
                            isLoading: _resending,
                            label: remaining > 0
                                ? language
                                      .t('auth_code_resend_in')
                                      .replaceAll('{seconds}', '$remaining')
                                : language.t('auth_code_resend'),
                          ),
                          const SizedBox(height: 14),
                          Center(
                            child: CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              onPressed: _changeAddress,
                              child: Text(
                                language.t('auth_code_wrong_address'),
                                textAlign: TextAlign.center,
                                style: AppTypography.footnote.copyWith(
                                  fontSize: 13,
                                  color: AppColors.primaryOrange,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 26),
                          GlassCard(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 18,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    language.t('auth_email_sent_tip_title'),
                                    style: AppTypography.footnote.copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.tertiaryLabel,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    language.t('auth_email_sent_tip_body'),
                                    style: AppTypography.body.copyWith(
                                      fontSize: 14,
                                      color: AppColors.secondaryLabel,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Positioned(
                  top: 4,
                  right: 4,
                  child: NarratorLanguageToggle(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "We sent a 6-digit code to `<email>`" — the address in bold, because
/// the one mistake this screen has to make visible is a typo in it.
class _Subtitle extends StatelessWidget {
  final String email;

  const _Subtitle({required this.email});

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final template = language.t('auth_code_subtitle');
    final base = AppTypography.body.copyWith(
      fontSize: 15,
      color: AppColors.secondaryLabel,
      height: 1.45,
    );

    final parts = template.split('{email}');
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: parts.first),
          TextSpan(
            text: email,
            style: base.copyWith(
              color: AppColors.label,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (parts.length > 1) TextSpan(text: parts.last),
        ],
      ),
      textAlign: TextAlign.center,
      style: base,
    );
  }
}

/// Six boxes, one field.
///
/// Six real text fields is the obvious build and the wrong one: selection,
/// paste and backspace all have to be re-implemented across them, and each is
/// re-implemented slightly wrong. Here the boxes are decoration drawn from the
/// text, and a single transparent field laid over them keeps every behaviour
/// the platform already provides — including the paste menu and iOS's
/// one-time-code suggestion.
class _CodeField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final int length;
  final bool hasError;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final VoidCallback onTap;

  const _CodeField({
    required this.controller,
    required this.focusNode,
    required this.length,
    required this.hasError,
    required this.enabled,
    required this.onChanged,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, focusNode]),
      builder: (context, _) {
        final code = controller.text;
        final focused = focusNode.hasFocus;
        return SizedBox(
          height: 62,
          child: Stack(
            children: [
              Row(
                children: [
                  for (int i = 0; i < length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _CodeBox(
                        digit: i < code.length ? code[i] : null,
                        active: focused && i == code.length,
                        hasError: hasError,
                      ),
                    ),
                  ],
                ],
              ),
              Positioned.fill(
                child: GestureDetector(
                  onTap: onTap,
                  behavior: HitTestBehavior.translucent,
                  child: CupertinoTextField(
                    controller: controller,
                    focusNode: focusNode,
                    enabled: enabled,
                    onChanged: onChanged,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(length),
                    ],
                    // The field is present and interactive but never drawn:
                    // the boxes behind it are the visible code.
                    decoration: null,
                    padding: EdgeInsets.zero,
                    showCursor: false,
                    cursorColor: const Color(0x00000000),
                    style: const TextStyle(
                      color: Color(0x00000000),
                      fontSize: 24,
                      letterSpacing: 24,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CodeBox extends StatelessWidget {
  final String? digit;
  final bool active;
  final bool hasError;

  const _CodeBox({
    required this.digit,
    required this.active,
    required this.hasError,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = hasError
        ? AppColors.error.withValues(alpha: 0.75)
        : active
        ? AppColors.primaryOrange
        : AppColors.border;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: active ? 1.8 : 1),
      ),
      child: Text(
        digit ?? '',
        style: AppTypography.largeTitle.copyWith(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          color: AppColors.label,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// One line under the boxes, reserved whether or not it has something to say —
/// so an error appearing does not shove the whole screen upward.
class _StatusLine extends StatelessWidget {
  final bool verifying;
  final String? error;
  final String verifyingLabel;

  const _StatusLine({
    required this.verifying,
    required this.error,
    required this.verifyingLabel,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: Center(
        child: verifying
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CupertinoActivityIndicator(radius: 8),
                  const SizedBox(width: 8),
                  Text(
                    verifyingLabel,
                    style: AppTypography.footnote.copyWith(
                      fontSize: 13,
                      color: AppColors.secondaryLabel,
                    ),
                  ),
                ],
              )
            : error == null
            ? const SizedBox.shrink()
            : Text(
                error!,
                textAlign: TextAlign.center,
                style: AppTypography.footnote.copyWith(
                  fontSize: 13,
                  color: AppColors.error,
                  height: 1.35,
                ),
              ),
      ),
    );
  }
}
