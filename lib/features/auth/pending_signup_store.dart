import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A sign-up that has been created but not yet confirmed, and the moment its
/// code was last sent.
@immutable
class PendingSignup {
  final String email;
  final DateTime sentAt;

  const PendingSignup({required this.email, required this.sentAt});

  @override
  bool operator ==(Object other) =>
      other is PendingSignup && other.email == email && other.sentAt == sentAt;

  @override
  int get hashCode => Object.hash(email, sentAt);
}

/// Remembers who the app is waiting on a code from, across app deaths.
///
/// The address used to travel only as the router's `extra`, which is memory:
/// kill the app while the user is in their mail client — exactly where this
/// flow sends them — and the confirmation screen comes back not knowing whose
/// account it is confirming, with no way to resend and nothing to show. So it
/// is written to disk the moment the account is created and cleared the moment
/// it is confirmed.
///
/// Device-scoped, not user-scoped: there is no user yet. And read through a
/// static cache hydrated once at startup, because the router's redirect that
/// decides where a cold launch lands is synchronous — an address that only
/// arrives one frame later is an address the redirect has already ignored.
class PendingSignupStore {
  static const _keyEmail = 'auth.pending_signup.email.v1';
  static const _keySentAt = 'auth.pending_signup.sent_at.v1';

  static PendingSignup? _current;

  /// The sign-up awaiting confirmation, or null. Safe to read synchronously
  /// once [hydrate] has run.
  static PendingSignup? get current => _current;

  /// Loads the pending sign-up into memory. Called once from `main()` before
  /// the first frame.
  static Future<void> hydrate() async {
    final prefs = await SharedPreferences.getInstance();
    final email = prefs.getString(_keyEmail);
    final sentAt = prefs.getString(_keySentAt);
    if (email == null || email.isEmpty) {
      _current = null;
      return;
    }
    _current = PendingSignup(
      email: email,
      // A missing or unreadable timestamp must not throw away a perfectly good
      // address: the epoch simply reads as "sent long ago", which is the safe
      // answer — the resend button is enabled and the code is called expired.
      sentAt:
          DateTime.tryParse(sentAt ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// Records (or refreshes) the sign-up awaiting a code. Called after the
  /// account is created and again after every resend, so the countdown and the
  /// expiry wording survive a relaunch.
  static Future<void> remember(String email, {DateTime? sentAt}) async {
    final stamped = sentAt ?? DateTime.now();
    _current = PendingSignup(email: email.trim(), sentAt: stamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyEmail, email.trim());
    await prefs.setString(_keySentAt, stamped.toIso8601String());
  }

  /// Forgets it — on a confirmed code, or when the user says the address is
  /// wrong and goes back to fix it.
  static Future<void> clear() async {
    _current = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyEmail);
    await prefs.remove(_keySentAt);
  }

  @visibleForTesting
  static void setForTest(PendingSignup? value) => _current = value;
}
