import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The device's copy of what the account holds: the last answer of every read,
/// kept so that a screen opens on it at once (L39).
///
/// WakeApp is not an online app. A screen is drawn from this copy on its first
/// frame; the network only brings it up to date afterwards. So every read comes
/// in two halves:
/// - a `peek`, synchronous, from this copy: null only when the device has never
///   held the data (a fresh install signing into an account it has not seen);
/// - the network read, which writes its answer here.
///
/// The copy is loaded once, before the first screen ([warmUp]); from then on a
/// peek reads memory. Keys are scoped to the signed-in account, so switching
/// accounts on one device never shows one account's data to another.
class OfflineCache {
  OfflineCache._();

  static SharedPreferences? _prefs;

  /// Loads the device's copy into memory. Called before the first frame: every
  /// peek after it is synchronous.
  static Future<void> warmUp() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  /// The device's preferences, in memory once [warmUp] has run; null before.
  /// For stores that read their own keys on a page's first frame.
  static SharedPreferences? get memory => _prefs;

  /// Forgets the instance loaded by [warmUp], for a test that replaces the
  /// stored values.
  @visibleForTesting
  static void debugForget() => _prefs = null;

  static String? get _uid {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  /// The signed-in account, to note when a read starts: a write that lands
  /// after another account has signed in must not go into that account's copy.
  static String? get owner => _uid;

  /// Whether a read started for [owner] may still write: the account is the
  /// same. Null means the caller did not say, and the write goes ahead.
  static bool _stillOwnedBy(String? owner) => owner == null || owner == _uid;

  static String _scopedKey(String base, [String? uid]) =>
      'cache::${uid ?? _uid ?? 'guest'}::$base';

  static Future<SharedPreferences> get _store async =>
      _prefs ??= await SharedPreferences.getInstance();

  // ── Lists ─────────────────────────────────────────────────────────────────

  /// Persist a list of JSON-serialisable maps under [key].
  static Future<void> writeList(
    String key,
    List<Map<String, dynamic>> items, {
    String? owner,
  }) async {
    if (!_stillOwnedBy(owner)) return;
    try {
      final prefs = await _store;
      await prefs.setString(_scopedKey(key), jsonEncode(items));
    } catch (_) {}
  }

  /// The list kept under [key], read from memory. Null when the device holds
  /// none, or before [warmUp].
  static List<Map<String, dynamic>>? peekList(String key) =>
      _decodeList(_prefs?.getString(_scopedKey(key)));

  /// Read a previously persisted list of maps under [key]. Returns null if
  /// nothing was cached or if the cached blob can't be decoded.
  static Future<List<Map<String, dynamic>>?> readList(String key) async {
    try {
      final prefs = await _store;
      return _decodeList(prefs.getString(_scopedKey(key)));
    } catch (_) {
      return null;
    }
  }

  static List<Map<String, dynamic>>? _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  /// [peekList], each map turned into a model by [parser]. Null when the device
  /// holds none or a row no longer parses.
  static List<T>? peekTypedList<T>(
    String key,
    T Function(Map<String, dynamic>) parser,
  ) {
    final raw = peekList(key);
    if (raw == null) return null;
    try {
      return raw.map(parser).toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  /// Convenience wrapper to read a list of typed entities. [parser] gets
  /// each map and returns a domain model.
  static Future<List<T>?> readTypedList<T>(
    String key,
    T Function(Map<String, dynamic>) parser,
  ) async {
    final raw = await readList(key);
    if (raw == null) return null;
    try {
      return raw.map(parser).toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  // ── Single records ────────────────────────────────────────────────────────

  /// Persist one JSON-serialisable record under [key].
  static Future<void> writeMap(
    String key,
    Map<String, dynamic> value, {
    String? owner,
  }) async {
    if (!_stillOwnedBy(owner)) return;
    try {
      final prefs = await _store;
      await prefs.setString(_scopedKey(key), jsonEncode(value));
    } catch (_) {}
  }

  /// The record kept under [key], read from memory. Null when the device holds
  /// none, or before [warmUp].
  static Map<String, dynamic>? peekMap(String key) {
    final raw = _prefs?.getString(_scopedKey(key));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  // ── Stores that name their own keys ───────────────────────────────────────

  /// The string kept under [key] as it is, for a store that scopes its keys
  /// itself (the habit repository). Read from memory; null before [warmUp].
  static String? peekRaw(String key) => _prefs?.getString(key);

  /// The string list kept under [key] as it is; null before [warmUp].
  static List<String>? peekRawList(String key) => _prefs?.getStringList(key);

  /// Writes [value] under [key] as it is, if the device holds nothing there.
  static Future<void> seedRaw(String key, String value) async {
    try {
      final prefs = await _store;
      if (!prefs.containsKey(key)) await prefs.setString(key, value);
    } catch (_) {}
  }

  // ── A new account ─────────────────────────────────────────────────────────

  /// Gives an account created on this device an empty copy of [lists] and the
  /// given [records]: it has nothing yet, and its screens can say so at once
  /// instead of waiting for the server to confirm it. Only what the device does
  /// not hold already is written.
  static Future<void> seedNewAccount(
    String uid, {
    required List<String> lists,
    Map<String, Map<String, dynamic>> records = const {},
  }) async {
    try {
      final prefs = await _store;
      for (final key in lists) {
        final scoped = _scopedKey(key, uid);
        if (!prefs.containsKey(scoped)) await prefs.setString(scoped, '[]');
      }
      for (final entry in records.entries) {
        final scoped = _scopedKey(entry.key, uid);
        if (!prefs.containsKey(scoped)) {
          await prefs.setString(scoped, jsonEncode(entry.value));
        }
      }
    } catch (_) {}
  }

  /// Erase a single cache key.
  static Future<void> clear(String key) async {
    try {
      final prefs = await _store;
      await prefs.remove(_scopedKey(key));
    } catch (_) {}
  }
}
