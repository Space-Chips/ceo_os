import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/app_logger.dart';

/// Registers this device with APNs and files its token against the account.
///
/// Everything else in this package is a local notification: the device
/// schedules it for itself, so the app can only ever say things it already
/// knows. The notifications most worth sending are the ones it cannot know —
/// someone passed you on the leaderboard, your rank moved — because the server
/// is what discovers them. This is the address the server sends to.
///
/// No Firebase. The token comes straight from `registerForRemoteNotifications`
/// through a method channel, and the Edge Function signs its own provider token
/// and talks to Apple directly. One less SDK in the app, one less registry to
/// keep in sync with this table.
class PushTokenService {
  PushTokenService._();
  static final PushTokenService instance = PushTokenService._();

  static const MethodChannel _channel = MethodChannel('com.wakeapp.ceoos/push');

  /// The environment the token was minted in. APNs runs two disjoint ones and
  /// rejects a token in the wrong host, so the sender has to be told which —
  /// a debug build and a TestFlight build on the same phone differ here.
  static const String _sandbox = 'sandbox';
  static const String _production = 'production';

  bool _registering = false;
  String? _lastFiledToken;

  SupabaseClient get _client => Supabase.instance.client;

  /// Asks iOS for a token and files it. Safe to call on every launch and every
  /// sign-in: it is serialized, and a token that has not changed since the last
  /// successful write is not written again.
  ///
  /// Silent on failure by design. Push is an enhancement over a notification
  /// system that already works locally; a device that never gets registered
  /// loses the leaderboard nudges and nothing else, which is not worth an error
  /// in front of the user.
  Future<void> register() async {
    if (!Platform.isIOS) return;
    if (_registering) return;
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return;

    _registering = true;
    try {
      final token = await _requestToken();
      if (token == null || token.isEmpty) return;
      if (token == _lastFiledToken) return;

      await _client.from('device_tokens').upsert({
        'created_by': userId,
        'token': token,
        'platform': 'ios',
        'environment': _environment,
        'locale': _locale,
      }, onConflict: 'token');

      _lastFiledToken = token;
    } catch (e) {
      AppLogger.warning('Push token registration failed. $e');
    } finally {
      _registering = false;
    }
  }

  /// Drops this device's token when the account signs out.
  ///
  /// Without it, the phone keeps receiving the previous account's pushes until
  /// something else happens to overwrite the row — and on a shared or resold
  /// device, "something else" may never happen.
  Future<void> unregister() async {
    final token = _lastFiledToken;
    _lastFiledToken = null;
    if (token == null) return;
    try {
      await _client.from('device_tokens').delete().eq('token', token);
    } catch (e) {
      AppLogger.warning('Push token removal failed. $e');
    }
  }

  Future<String?> _requestToken() async {
    try {
      return await _channel.invokeMethod<String>('registerForPush');
    } on MissingPluginException {
      // The native side is not wired in this build. Local notifications still
      // work; only server-sent ones are unavailable.
      return null;
    } on PlatformException catch (e) {
      // The user declined notifications, or the device has no APNs entitlement.
      AppLogger.warning('APNs registration refused. ${e.message}');
      return null;
    }
  }

  /// Which APNs host will accept this token.
  ///
  /// It follows the signing, not the build flavour: a development-signed app
  /// gets sandbox tokens, a distribution-signed one gets production. Debug and
  /// profile builds are development-signed; release — including TestFlight —
  /// is not.
  String get _environment => kReleaseMode ? _production : _sandbox;

  String get _locale {
    final code = Platform.localeName.toLowerCase();
    return code.startsWith('fr') ? 'fr' : 'en';
  }
}
