import 'package:shared_preferences/shared_preferences.dart';

import '../utils/app_logger.dart';
import 'notification_catalog.dart';

/// User controls over notification volume: per-channel mute, quiet hours, and a
/// hard daily cap.
///
/// These are the guardrails that let the app carry many notification *types*
/// without ever feeling loud. [NotifTier.p0] bypasses all of them — a blackout
/// starting at 23:00 is the whole point of the product, not noise.
class NotificationPrefs {
  static const String _channelPrefix = 'notif_channel_enabled_v1_';
  static const String _quietStartKey = 'notif_quiet_start_hour_v1';
  static const String _quietEndKey = 'notif_quiet_end_hour_v1';
  static const String _dailyCapKey = 'notif_daily_cap_v1';

  static const int defaultQuietStartHour = 22;
  static const int defaultQuietEndHour = 7;
  /// Deliberately high: being forgotten costs more than being insistent, and an
  /// app nobody opens is not saved by restraint. The user can still turn it
  /// down — the setting takes anything from 1 to 20 — but the default no longer
  /// throws away reminders they asked for.
  static const int defaultDailyCap = 12;

  final Set<NotifChannel> _muted = {};
  int _quietStartHour = defaultQuietStartHour;
  int _quietEndHour = defaultQuietEndHour;
  int _dailyCap = defaultDailyCap;

  int get quietStartHour => _quietStartHour;
  int get quietEndHour => _quietEndHour;
  int get dailyCap => _dailyCap;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _muted.clear();
      for (final channel in NotifChannel.values) {
        final enabled = prefs.getBool('$_channelPrefix${channel.name}') ?? true;
        if (!enabled) _muted.add(channel);
      }
      _quietStartHour = prefs.getInt(_quietStartKey) ?? defaultQuietStartHour;
      _quietEndHour = prefs.getInt(_quietEndKey) ?? defaultQuietEndHour;
      _dailyCap = prefs.getInt(_dailyCapKey) ?? defaultDailyCap;
    } catch (e) {
      AppLogger.error('notification prefs load', e);
    }
  }

  bool isChannelEnabled(NotifChannel channel) => !_muted.contains(channel);

  Future<void> setChannelEnabled(NotifChannel channel, bool enabled) async {
    if (enabled) {
      _muted.remove(channel);
    } else {
      _muted.add(channel);
    }
    await _write((p) => p.setBool('$_channelPrefix${channel.name}', enabled));
  }

  Future<void> setQuietHours({required int start, required int end}) async {
    _quietStartHour = start.clamp(0, 23);
    _quietEndHour = end.clamp(0, 23);
    await _write((p) async {
      await p.setInt(_quietStartKey, _quietStartHour);
      await p.setInt(_quietEndKey, _quietEndHour);
    });
  }

  Future<void> setDailyCap(int cap) async {
    _dailyCap = cap.clamp(1, 20);
    await _write((p) => p.setInt(_dailyCapKey, _dailyCap));
  }

  /// Quiet hours wrap around midnight (22:00 → 07:00 is the default).
  bool isQuiet(DateTime at) {
    if (_quietStartHour == _quietEndHour) return false;
    final hour = at.hour;
    if (_quietStartHour < _quietEndHour) {
      return hour >= _quietStartHour && hour < _quietEndHour;
    }
    return hour >= _quietStartHour || hour < _quietEndHour;
  }

  Future<void> _write(Future<void> Function(SharedPreferences) op) async {
    try {
      await op(await SharedPreferences.getInstance());
    } catch (e) {
      AppLogger.error('notification prefs write', e);
    }
  }
}
