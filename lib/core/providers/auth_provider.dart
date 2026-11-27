import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/control_center_setup/control_center_setup_store.dart';
import '../../features/auth/pending_signup_store.dart';
import '../../features/auth/sign_in_shortcut.dart';
import '../../features/first_run/first_run_controller.dart';
import '../../features/first_run/first_run_store.dart';
import '../config/supabase_config.dart';
import '../notifications/push_token_service.dart';
import '../repositories/user_repository.dart';
import '../utils/app_logger.dart';
import '../services/user_scoped_prefs.dart';
import '../services/new_account_copy.dart';
import '../services/write_queue.dart';

/// What we know about a user's control-center setup.
///
/// Three answers, not two. A boolean folds "we could not find out" into "not
/// done", and that is the answer that walks a returning user through a
/// configuration they already have — overwriting the control center they built.
enum SetupCompletion { done, notDone, unknown }

/// The address already has an account.
///
/// Supabase never says so. With email confirmation on, signing up with a known
/// address returns a *success* carrying a decoy user — deliberately, so that
/// nobody can probe the service to find out which addresses are registered.
/// The app took that at face value and walked the user to the code screen for
/// an email that would never arrive.
///
/// The decoy is recognisable: a real new user comes back with one identity, and
/// this one comes back with none. That is the only signal there is, and it is
/// the documented one.
class EmailAlreadyRegistered implements Exception {
  const EmailAlreadyRegistered();
}

class AuthSignupResult {
  final bool requiresEmailConfirmation;

  const AuthSignupResult({required this.requiresEmailConfirmation});
}

/// Auth state management using Supabase.
class AuthProvider extends ChangeNotifier {
  // Age gate (RGPD art.8 / COPPA). Device-scoped flag so the 13+ check is only
  // shown once per device, before the very first account is created. We store
  // the boolean result, not the date of birth, to keep the footprint minimal.
  static const _ageVerifiedKey = 'auth.age_verified.v1';

  /// Minimum age required to create an account. 13 is the global floor
  /// (COPPA / Apple / Google). Can be raised later without touching callers.
  static const int minimumSignupAge = 13;

  final _supabase = Supabase.instance.client;
  User? _user;
  bool _hasCompletedOnboarding = false;
  SetupCompletion _setupCompletion = SetupCompletion.unknown;
  DateTime? _pendingDeletionDate;
  StreamSubscription<AuthState>? _authSubscription;

  AuthProvider() {
    _user = _supabase.auth.currentUser;
    _listenToAuthChanges();
    if (_user != null) {
      unawaited(_refreshSetupCompletedFlag().then((_) => notifyListeners()));
    }
  }

  User? get user => _user;
  bool get isAuthenticated => _user != null;
  bool get hasCompletedOnboarding => _hasCompletedOnboarding;

  /// `true` only when setup is known to be done — never when the answer is
  /// merely missing.
  ///
  /// The three-way state behind it is kept because the two ways of not knowing
  /// are not the same, and the lookup can fail. But nothing outside this class
  /// needs to tell them apart any more: the router used to, back when the
  /// account came before the configuration and it had to decide whether to
  /// walk someone through setup. Onboarding now happens first, so signing in
  /// always means the menu.
  bool get hasCompletedSetup => _setupCompletion == SetupCompletion.done;

  /// `true` when the signed-in user's profile carries a future
  /// `deletion_scheduled_at`, i.e. they previously requested a soft account
  /// deletion that has not yet been purged. Post-login UI uses this to offer a
  /// "cancel deletion" dialog so the user can recover their account.
  bool get hasPendingDeletion => _pendingDeletionDate != null;

  /// The date the account is scheduled to be permanently deleted, or `null`
  /// when no deletion is pending. Resolved from `profiles.deletion_scheduled_at`
  /// on each auth refresh.
  DateTime? get pendingDeletionDate => _pendingDeletionDate;

  String? get userName =>
      _user?.userMetadata?['full_name'] ?? _user?.email?.split('@').first;
  String? get userEmail => _user?.email;

  /// `true` once the user has passed the 13+ age gate on this device. Read
  /// from SharedPreferences. The gate is intentionally device-scoped (not
  /// user-scoped) since it runs before any account exists.
  Future<bool> isAgeVerified() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_ageVerifiedKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Persist that the age gate has been cleared, so we never ask again on
  /// this device.
  Future<void> setAgeVerified() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_ageVerifiedKey, true);
    } catch (_) {
      // Best effort — if persistence fails the gate simply shows again next
      // time, which is the safe direction.
    }
  }

  Future<void> _refreshSetupCompletedFlag() async {
    final userId = _user?.id;
    if (userId == null) {
      _setupCompletion = SetupCompletion.unknown;
      _pendingDeletionDate = null;
      return;
    }

    // This device first. A local `true` is proof on its own — it was written
    // by this user finishing setup here — and it needs no network.
    UserScopedPrefs? prefs;
    try {
      prefs = await UserScopedPrefs.open(userId: userId);
    } catch (_) {
      prefs = null;
    }
    if (prefs?.getBool(ControlCenterSetupStore.keyCompleted) ?? false) {
      _setupCompletion = SetupCompletion.done;
    } else {
      // A local `false` proves nothing: a fresh install has no flag either way.
      // Only the account can tell those apart, and only if it answers.
      _setupCompletion = SetupCompletion.unknown;
    }

    final lookup = await UserRepository().lookupProfile();
    if (!lookup.reached) {
      // Unanswered. Whatever the device knew stands; what it did not know
      // stays unknown rather than hardening into "not done".
      return;
    }

    final profile = lookup.profile;
    if (profile?.setupCompleted ?? false) {
      _setupCompletion = SetupCompletion.done;
      // Refresh the local cache so the next launch needs no network at all.
      try {
        await prefs?.setBool(ControlCenterSetupStore.keyCompleted, true);
      } catch (_) {
        // Best effort — the server remains the source of truth.
      }
    } else if (_setupCompletion != SetupCompletion.done) {
      // The server answered, and it says no. A missing row counts: it only
      // happens for an account that was created moments ago.
      _setupCompletion = SetupCompletion.notDone;
    }

    // Surface a pending soft-deletion so post-login UI can offer to cancel it.
    // Only treat a deletion scheduled in the FUTURE as recoverable; a past
    // timestamp means the cron is about to purge (or has purged) the account.
    final scheduledAt = profile?.deletionScheduledAt;
    _pendingDeletionDate =
        (scheduledAt != null && scheduledAt.isAfter(DateTime.now().toUtc()))
        ? scheduledAt
        : null;
  }

  /// Hands a newly-signed-in account the control centre built before it existed.
  ///
  /// Onboarding designs the centre first and asks for an account last, so the
  /// whole configuration is written under the guest scope by someone who has no
  /// id yet. This is where it becomes theirs.
  ///
  /// Gated on the account having *no configuration of its own*, rather than on
  /// "was a sign-up pending". Two reasons. A sign-up marker would miss Apple and
  /// Google, which create accounts without one. And the gate is what makes this
  /// safe: an account that configured itself on another phone can never be
  /// handed a stranger's draft, whatever is lying around on this device.
  ///
  /// The flag is pushed straight back to the server. Without that the account
  /// would be configured on this phone only, and the next device would walk the
  /// user through setup again — the exact failure this whole flow exists to end.
  Future<void> _claimGuestSetupIfUnconfigured() async {
    if (_setupCompletion == SetupCompletion.done) return;
    final userId = _user?.id;
    if (userId == null) return;

    try {
      final prefs = await UserScopedPrefs.open(userId: userId);
      // The guide's own keys travel with the configuration. Arming it here
      // instead would be this method deciding the user has just finished
      // onboarding — and it runs on every sign-in to an unconfigured account,
      // so it put the checklist in front of people who were only logging in.
      await prefs.adoptGuest([
        ...ControlCenterSetupStore.scopedKeys,
        ...FirstRunStore.scopedKeys,
      ]);
      if (prefs.getBool(ControlCenterSetupStore.keyCompleted) ?? false) {
        _setupCompletion = SetupCompletion.done;
        await UserRepository().markSetupCompletedRemote();
      }
    } catch (e) {
      // Best effort: a failure here costs the user their draft, not their
      // account, and re-running setup is recoverable. Throwing on the auth
      // listener would not be.
      AppLogger.error('Error claiming the guest setup.', e);
    }
  }

  /// Cancel a pending soft-deletion (clears `deletion_scheduled_at` /
  /// `deletion_reason` on the user's profile) and drop the local flag so the
  /// UI stops prompting. Safe to call even when nothing is pending.
  Future<void> cancelScheduledDeletion() async {
    await UserRepository().cancelScheduledDeletion();
    _pendingDeletionDate = null;
    notifyListeners();
  }

  void _listenToAuthChanges() {
    _authSubscription?.cancel();
    _authSubscription = _supabase.auth.onAuthStateChange.listen((data) async {
      // Only clear _user on explicit sign-out. Token refresh failures (e.g.
      // when offline) emit a null session that would otherwise log the user
      // out — instead we keep their cached session active until they regain
      // network and either refresh or hit an explicit signedOut event.
      if (data.event == AuthChangeEvent.signedOut) {
        _user = null;
        _setupCompletion = SetupCompletion.unknown;
        // Drop this device's push token with the session. Left behind, the
        // phone keeps receiving the previous account's notifications — and on
        // a shared device nothing else would ever overwrite it.
        unawaited(PushTokenService.instance.unregister());
      } else {
        final session = data.session;
        if (session != null) {
          _user = session.user;
          // An account created moments ago holds nothing: its device copy is
          // written empty now, so its screens open at once (L39). A first
          // sign-in with Apple or Google is such a creation.
          if (data.event == AuthChangeEvent.signedIn &&
              NewAccountCopy.justCreated(session.user)) {
            await NewAccountCopy.markCreatedHere(session.user.id);
          }
          if (NewAccountCopy.isNew(session.user)) {
            await NewAccountCopy.seed(session.user.id);
          }
          // Refresh the flag BEFORE notifying listeners so the router's
          // redirect callback (driven by AuthProvider as its refreshListenable)
          // sees up-to-date `hasCompletedSetup`. Otherwise a returning user
          // signing in via Apple on the /signup screen would be sent through
          // /control-center-setup again.
          await _refreshSetupCompletedFlag();
          // Two doors, opposite meanings. Coming through the shortcut means
          // "skip onboarding and give me my menu", so nothing from onboarding
          // follows the user in — and the guide is put away rather than merely
          // left alone, because this device may still be carrying one armed by
          // an earlier visit.
          if (await SignInShortcut.consume()) {
            await FirstRunController.disarm();
          } else {
            await _claimGuestSetupIfUnconfigured();
          }
          // File this device against the account that now owns it. Cheap and
          // idempotent, so it runs on every session event rather than only at
          // sign-in: APNs reissues tokens on reinstall, restore and OS upgrade,
          // and a stale one fails silently forever.
          unawaited(PushTokenService.instance.register());
        }
      }
      notifyListeners();
    });
  }

  /// Real login with Supabase.
  Future<void> login(String email, String password) async {
    try {
      await _supabase.auth.signInWithPassword(email: email, password: password);
      _hasCompletedOnboarding = true;
    } catch (e) {
      rethrow;
    }
  }

  // Sends the confirmed session straight back into the app via the ceoos://
  // custom scheme (matches the project's Auth site_url / redirect allow-list
  // and the intent-filter declared in AndroidManifest.xml / Info.plist).
  static const _emailConfirmationRedirect = 'ceoos://auth/callback';

  /// Real signup with Supabase.
  Future<AuthSignupResult> signup(
    String name,
    String email,
    String password,
  ) async {
    try {
      final response = await _supabase.auth.signUp(
        email: email,
        password: password,
        data: {'full_name': name},
        emailRedirectTo: _emailConfirmationRedirect,
      );
      // No session and no identity: the decoy. A genuine new account always
      // carries the identity that was just created for it.
      final identities = response.user?.identities;
      if (response.session == null &&
          identities != null &&
          identities.isEmpty) {
        throw const EmailAlreadyRegistered();
      }
      final createdId = response.user?.id;
      if (createdId != null) await NewAccountCopy.markCreatedHere(createdId);
      _hasCompletedOnboarding = true;
      return AuthSignupResult(
        requiresEmailConfirmation: response.session == null,
      );
    } catch (e) {
      rethrow;
    }
  }

  /// Confirms a freshly-created account with the six-digit code Supabase
  /// emailed it.
  ///
  /// The type matters: `OtpType.signup` is the only one that consumes a
  /// signup token. `magiclink` and `email` accept the call and then either
  /// fail without saying why or open a session for a user who was never
  /// confirmed. Expiry, attempt limits and replay protection are the server's
  /// — there is nothing to reimplement here, and a local copy would only be a
  /// weaker second answer to the same question.
  ///
  /// On success the session opens, which is enough on its own: the
  /// `onAuthStateChange` listener above and the router's redirect carry the
  /// account to its setup. Callers must not navigate as well.
  Future<void> verifySignupCode({
    required String email,
    required String token,
  }) async {
    await _supabase.auth.verifyOTP(
      type: OtpType.signup,
      email: email.trim(),
      token: token.trim(),
    );
    _hasCompletedOnboarding = true;
    // Confirmed: nothing is waiting on a code any more, so a later cold start
    // must not land back on the confirmation screen.
    await PendingSignupStore.clear();
  }

  /// Sends a fresh confirmation code to an account that is still unconfirmed.
  ///
  /// `resend` and not a second `signUp`: signing up again for an existing
  /// address is a different request with different failure modes — it can be
  /// answered "user already registered", and where it is not, it rewrites the
  /// pending user's metadata with whatever the second call happened to carry.
  /// This asks for the one thing actually wanted, another email.
  ///
  /// The send interval is the server's (`Minimum interval per user`); the
  /// screen's countdown only keeps the user from spending an attempt on a
  /// request that would be refused.
  Future<void> resendSignupCode(String email) async {
    final address = email.trim();
    await _supabase.auth.resend(type: OtpType.signup, email: address);
    await PendingSignupStore.remember(address);
  }

  Future<void> resetPassword(String email) async {
    try {
      await _supabase.auth.resetPasswordForEmail(email.trim());
    } catch (e) {
      rethrow;
    }
  }

  /// Google Sign-In integration.
  Future<void> signInWithGoogle() async {
    try {
      // 1. Web and Desktop handled differently by Supabase,
      // but for Mobile we use google_sign_in package.
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.android)) {
        if (!SupabaseConfig.hasGoogleMobileClientConfig) {
          throw StateError(
            'Google Sign-In mobile is not configured. Provide GOOGLE_WEB_CLIENT_ID and GOOGLE_IOS_CLIENT_ID via --dart-define before shipping.',
          );
        }

        final GoogleSignIn googleSignIn = GoogleSignIn(
          clientId: defaultTargetPlatform == TargetPlatform.iOS
              ? SupabaseConfig.googleIosClientId
              : null,
          serverClientId: SupabaseConfig.googleWebClientId,
        );
        final googleUser = await googleSignIn.signIn();
        if (googleUser == null) {
          throw StateError('Google Sign-In was cancelled.');
        }
        final googleAuth = await googleUser.authentication;
        final accessToken = googleAuth.accessToken;
        final idToken = googleAuth.idToken;

        if (accessToken == null || idToken == null) {
          throw 'Google Sign-In was cancelled or failed.';
        }

        await _supabase.auth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: idToken,
          accessToken: accessToken,
        );
        _hasCompletedOnboarding = true;
      } else {
        // Fallback for Web/Desktop
        await _supabase.auth.signInWithOAuth(OAuthProvider.google);
        _hasCompletedOnboarding = true;
      }
    } catch (e) {
      rethrow;
    }
  }

  /// Apple Sign-In integration (native iOS flow).
  ///
  /// We follow Supabase's recommended pattern for native id-token sign-in:
  ///   1. Generate a high-entropy raw nonce locally.
  ///   2. Send the SHA-256 hash to Apple (the id_token Apple returns includes
  ///      that hashed nonce, so we know later that the token is bound to us).
  ///   3. Hand Supabase the identity token + the original raw nonce so it
  ///      can recompute the hash and verify the binding before issuing a
  ///      Supabase session.
  ///
  /// On first sign-in only, Apple returns the user's full name. We forward it
  /// to Supabase as `full_name` metadata so the rest of the app picks it up.
  Future<void> signInWithApple() async {
    try {
      // Only iOS/macOS support native Sign in with Apple. Apple does not
      // publish a credential flow for Android/Web from this package.
      final isApplePlatform =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS);
      if (!isApplePlatform) {
        throw StateError('Sign in with Apple is only available on Apple devices.');
      }

      final rawNonce = _generateRawNonce();
      final hashedNonce = sha256
          .convert(utf8.encode(rawNonce))
          .toString();

      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );

      final idToken = credential.identityToken;
      if (idToken == null) {
        throw StateError('Apple did not return an identity token.');
      }

      await _supabase.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
        nonce: rawNonce,
      );

      // Apple only ships givenName/familyName on the FIRST sign-in. If we
      // got them, push them into Supabase user metadata so the rest of the
      // app can render a personalised greeting on subsequent launches.
      final given = credential.givenName?.trim();
      final family = credential.familyName?.trim();
      final fullName = [
        if (given != null && given.isNotEmpty) given,
        if (family != null && family.isNotEmpty) family,
      ].join(' ').trim();
      if (fullName.isNotEmpty) {
        await _supabase.auth.updateUser(
          UserAttributes(data: {'full_name': fullName}),
        );
      }

      _hasCompletedOnboarding = true;
    } catch (e) {
      rethrow;
    }
  }

  /// Cryptographically-strong random nonce — 32 url-safe characters.
  /// Used as the binding between our request to Apple and Supabase's later
  /// verification of the returned identity token.
  String _generateRawNonce([int length = 32]) {
    const charset =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }

  void completeOnboarding() {
    _hasCompletedOnboarding = true;
    notifyListeners();
  }

  /// Mark control-center setup as done in-memory the instant it finishes, so
  /// the router's redirect (driven by this provider as its refreshListenable)
  /// never sees a stale `false` on a subsequent re-evaluation. The durable
  /// flag is already persisted by the setup flow (SharedPreferences + the
  /// remote profile); this only keeps the live value consistent without waiting
  /// for the next auth-state-change to refresh it. Only ever raises the flag.
  void markSetupCompletedLocally() {
    if (_setupCompletion == SetupCompletion.done) return;
    _setupCompletion = SetupCompletion.done;
    notifyListeners();
  }

  Future<void> logout() async {
    // Clear queued offline writes before signing out so they don't flush
    // under a different account on next sign-in.
    try {
      await WriteQueue.clear();
    } catch (_) {
      // Best effort.
    }
    // Before the sign-out, while the user is still known: the guide's keys are
    // scoped per account, and disarming after the session ends would write the
    // flag under 'guest' and leave this user's own guide armed for their next
    // sign-in.
    try {
      await FirstRunController.disarm();
    } catch (_) {
      // Best effort — a guide left armed costs one dismissal, not the session.
    }
    await _supabase.auth.signOut();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}
