import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/supabase_service.dart';
import 'access_config.dart';
import 'access_tier.dart';

/// What `get_my_access()` says about the signed-in user.
@immutable
class AccessSnapshot {
  final AccessTier tier;

  /// `subscription`, `override`, `grandfathered` or `none`.
  final String source;
  final DateTime? expiresAt;

  const AccessSnapshot({
    required this.tier,
    this.source = 'none',
    this.expiresAt,
  });

  factory AccessSnapshot.fromJson(Object? raw) {
    if (raw is! Map) {
      throw FormatException('get_my_access returned ${raw.runtimeType}');
    }
    final expires = raw['expires_at'];
    return AccessSnapshot(
      tier: AccessTier.fromServer(raw['tier']),
      source: raw['source']?.toString() ?? 'none',
      expiresAt: expires == null ? null : DateTime.tryParse(expires.toString()),
    );
  }
}

/// A plan the store vouches for while the webhook has not written it yet.
@immutable
class GraceWindow {
  final AccessTier tier;
  final DateTime until;

  const GraceWindow({required this.tier, required this.until});

  bool isActiveAt(DateTime now) => until.isAfter(now);
}

/// Everything the plan system reads or remembers: the server's answer, the
/// config rows, and what a cold start needs before the network has replied.
class AccessRepository {
  final SupabaseService _supabaseService;

  AccessRepository({SupabaseService? supabaseService})
    : _supabaseService = supabaseService ?? SupabaseService();

  static const String _tierCacheKey = 'access_tier_v1';
  static const String _graceKey = 'access_grace_v1';

  SupabaseClient get _client => _supabaseService.client;

  /// One round trip. Throws when the server cannot be reached or answers
  /// something unreadable: the caller keeps what it already knew.
  Future<AccessSnapshot> fetch() async {
    final result = await _client.rpc('get_my_access');
    return AccessSnapshot.fromJson(result);
  }

  /// Best effort: defaults keep the app usable offline.
  Future<AccessConfig> fetchConfig() async {
    final global = await _readConfigRow('global');
    final premium = await _readConfigRow('premium');
    return AccessConfig.fromRows(global: global, premium: premium);
  }

  Future<Map<String, dynamic>> _readConfigRow(String key) async {
    try {
      final row = await _client
          .from('app_configs')
          .select('config_value')
          .eq('config_key', key)
          .maybeSingle();
      final value = row?['config_value'];
      if (value is Map) return Map<String, dynamic>.from(value);
    } catch (_) {
      // Remote config is best effort.
    }
    return const <String, dynamic>{};
  }

  // ── Per-account memory ──
  // Keyed by user id: a plan must never follow the device from one account to
  // the next.

  Future<AccessTier?> readCachedTier(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_tierCacheKey::$uid');
      return raw == null ? null : AccessTier.fromServer(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> cacheTier(String uid, AccessTier tier) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_tierCacheKey::$uid', tier.name);
    } catch (_) {}
  }

  Future<GraceWindow?> readGrace(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_graceKey::$uid');
      if (raw == null) return null;
      final parts = raw.split('|');
      if (parts.length != 2) return null;
      final tier = AccessTier.fromServer(parts[0]);
      final until = DateTime.tryParse(parts[1]);
      if (tier == AccessTier.free || until == null) return null;
      return GraceWindow(tier: tier, until: until);
    } catch (_) {
      return null;
    }
  }

  Future<void> writeGrace(String uid, GraceWindow? grace) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '$_graceKey::$uid';
      if (grace == null) {
        await prefs.remove(key);
      } else {
        await prefs.setString(
          key,
          '${grace.tier.name}|${grace.until.toUtc().toIso8601String()}',
        );
      }
    } catch (_) {}
  }
}
