import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../utils/app_logger.dart';
import 'notification_catalog.dart';
import 'notification_prefs.dart';

/// Produces the notifications a domain wants delivered inside [now, horizon].
///
/// Sources are *pulled*, not pushed: the scheduler asks for candidates every
/// time it syncs, so a refill 24h later sees fresh data rather than a stale
/// snapshot. That is what makes the rolling window work.
typedef NotifSource =
    Future<List<NotifRequest>> Function(DateTime now, DateTime horizon);

/// Resolves a translation key. Injected so this layer never needs a
/// BuildContext or a Provider lookup.
typedef NotifTranslator = String Function(String key);

/// Picks one of a key's daily wordings.
///
/// A habit reminder fires every day and a streak warning fires most evenings.
/// One fixed sentence, read sixty times, stops being read — habituation does to
/// a notification exactly what it does to any repeated stimulus, and the copy
/// most worth landing is the copy that repeats most.
///
/// Variants are keyed `<base>`, `<base>_2`, `<base>_3`. The first has no suffix
/// so a key with no variants at all resolves unchanged, which is what makes
/// this safe to call everywhere.
///
/// [day] picks the wording, so it is fixed for a given date rather than random:
/// a rebuild of the schedule — which happens on every foreground — must not
/// reword a notification the user has already seen sitting on their lock
/// screen. The offset is derived from the base key too, so two notifications
/// on the same day do not move through their variants in lockstep.
const String kStreakAtRiskBodyKey = 'notif_streak_at_risk_body';
const String kHabitDueBodyKey = 'notif_habit_due_body';
const String kHabitDueBodyTargetKey = 'notif_habit_due_body_target';

/// Every copy key that rotates.
///
/// Sources use these constants rather than string literals, so the set a test
/// can check is the set actually in use — a rotated key missing from here would
/// be a key whose variants nobody verified exist.
const List<String> kRotatedNotifKeys = [
  kStreakAtRiskBodyKey,
  kHabitDueBodyKey,
  kHabitDueBodyTargetKey,
];

String rotatedKey(String base, DateTime day, {int variants = 3}) {
  if (variants <= 1) return base;
  final dayNumber = DateTime(day.year, day.month, day.day)
      .difference(DateTime(2020))
      .inDays;
  final index = (dayNumber + (base.hashCode & 0xFF)) % variants;
  return index == 0 ? base : '${base}_${index + 1}';
}

/// Turns the union of all sources into an OS schedule that respects the iOS
/// pending-notification cap.
///
/// iOS keeps only the 64 soonest pending local notifications and silently drops
/// the rest. So the app never schedules far ahead: it holds a short rolling
/// window and refills it whenever the app comes to the foreground. That yields
/// an unbounded stream of notifications over time from a bounded set of slots.
class NotificationScheduler {
  NotificationScheduler({
    required FlutterLocalNotificationsPlugin plugin,
    required NotificationPrefs prefs,
    required NotifTranslator translator,
  }) : _plugin = plugin,
       _prefs = prefs,
       _translate = translator;

  final FlutterLocalNotificationsPlugin _plugin;
  final NotificationPrefs _prefs;
  NotifTranslator _translate;

  /// 48 leaves 16 slots of headroom under the iOS cap of 64 — margin for
  /// notifications the OS still holds from a previous schedule.
  static const int totalBudget = 48;

  /// Long enough to survive a couple of days without the app being opened
  /// (iOS background refresh is opportunistic and cannot be relied on), short
  /// enough that the budget is never the binding constraint.
  static const Duration window = Duration(hours: 72);

  final Map<String, NotifSource> _sources = {};
  bool _syncing = false;
  bool _resyncQueued = false;

  set translator(NotifTranslator value) => _translate = value;

  void registerSource(String id, NotifSource source) {
    _sources[id] = source;
  }

  void unregisterSource(String id) {
    _sources.remove(id);
  }

  /// Rebuilds the whole OS schedule from scratch.
  ///
  /// Safe to call as often as you like: it is idempotent and serialized, so
  /// concurrent callers (a calendar reload racing an app resume) collapse into
  /// one rebuild followed by at most one more.
  Future<void> sync() async {
    if (_syncing) {
      _resyncQueued = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _resyncQueued = false;
        await _runSync();
      } while (_resyncQueued);
    } finally {
      _syncing = false;
    }
  }

  Future<void> _runSync() async {
    final now = DateTime.now();
    final horizon = now.add(window);

    final candidates = <NotifRequest>[];
    for (final entry in _sources.entries) {
      try {
        candidates.addAll(await entry.value(now, horizon));
      } catch (e) {
        AppLogger.error('notification source "${entry.key}"', e);
      }
    }

    final selected = select(candidates, now: now, horizon: horizon);
    final exactAlarms = await _exactAlarmsAllowed();

    // Only what is still *pending*, never `cancelAll()`.
    //
    // On iOS `cancelAll()` calls removeAllDeliveredNotifications as well as
    // removeAllPendingNotificationRequests, and this sync runs on every
    // return to the foreground. So opening the app — for any reason, even to
    // read the notification itself — wiped every delivered notification out
    // of Notification Centre before the user got to it. A notification that
    // vanishes when you reach for it is worse than one that never fired.
    //
    // Cancelling pending ids one by one keeps the intent (replace the whole
    // schedule) without the collateral: a delivered notification is no longer
    // pending, so its id is not in this list and it stays where it is.
    //
    // Each step is guarded on its own: one failing notification must not take
    // the rest of the schedule down with it.
    try {
      final pending = await _plugin.pendingNotificationRequests();
      for (final request in pending) {
        try {
          await _plugin.cancel(request.id);
        } catch (e) {
          AppLogger.error('notification cancel ${request.id}', e);
        }
      }
    } catch (e) {
      AppLogger.error('notification pending list', e);
    }

    for (final request in selected) {
      try {
        await _schedule(request, exactAlarms: exactAlarms);
      } catch (e) {
        AppLogger.error('notification schedule ${request.id}', e);
      }
    }
  }

  /// Android 14+ refuses exact alarms until the user allows them, and the plugin
  /// throws on each exact schedule until then, which drops that notification.
  /// Checked once per rebuild, not once per notification. iOS has no such mode,
  /// so it reports true and the value is never read there.
  Future<bool> _exactAlarmsAllowed() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    try {
      return await android.canScheduleExactNotifications() ?? false;
    } catch (e) {
      AppLogger.error('exact alarm permission check', e);
      return false;
    }
  }

  /// Filtering and budget allocation. Pure and public so it can be unit-tested
  /// without touching the plugin.
  List<NotifRequest> select(
    List<NotifRequest> candidates, {
    required DateTime now,
    required DateTime horizon,
  }) {
    final eligible = <NotifRequest>[];
    for (final c in candidates) {
      final transactional = c.spec.transactional;
      if (!c.when.isAfter(now)) continue;
      if (c.when.isAfter(horizon) && !transactional) continue;
      if (!transactional && !_prefs.isChannelEnabled(c.channel)) continue;
      // P0 is time-critical and user-configured: quiet hours never apply. A
      // transactional notice is a billing warning the user was promised, so
      // quiet hours do not hold it back either — its sender already picks a
      // civil hour.
      if (c.tier != NotifTier.p0 && !transactional && _prefs.isQuiet(c.when)) {
        continue;
      }
      eligible.add(c);
    }

    // Deduplicate: the same kind + entity must not be scheduled twice, and the
    // earlier occurrence is the meaningful one.
    eligible.sort(_byTierThenTime);
    final byId = <int, NotifRequest>{};
    for (final c in eligible) {
      byId.putIfAbsent(c.id, () => c);
    }

    final deduped = byId.values.toList()..sort(_byTierThenTime);
    return _applyBudget(_applyDailyCap(deduped));
  }

  /// At most [NotificationPrefs.dailyCap] non-P0 notifications per calendar day.
  List<NotifRequest> _applyDailyCap(List<NotifRequest> sorted) {
    final perDay = <String, int>{};
    final kept = <NotifRequest>[];
    for (final c in sorted) {
      if (c.tier == NotifTier.p0 || c.spec.transactional) {
        kept.add(c);
        continue;
      }
      final key = '${c.when.year}-${c.when.month}-${c.when.day}';
      final count = perDay[key] ?? 0;
      if (count >= _prefs.dailyCap) continue;
      perDay[key] = count + 1;
      kept.add(c);
    }
    return kept;
  }

  /// Fill by tier: P0 first, then P1, then P2, up to [totalBudget].
  ///
  /// A tier that does not use its share leaves the slots to the tier below, so
  /// the budget is never wasted — and P0 is never the one that gets cut.
  List<NotifRequest> _applyBudget(List<NotifRequest> sorted) {
    if (sorted.length <= totalBudget) return sorted;
    final kept = sorted.take(totalBudget).toList();
    AppLogger.warning(
      'notification budget: ${sorted.length} eligible, kept $totalBudget '
      '(dropped ${sorted.length - totalBudget} lowest-priority)',
    );
    return kept;
  }

  /// Tier, then precedence, then time.
  ///
  /// Precedence sits between the two on purpose: it decides who survives the
  /// daily cap, and time alone made that decision "latest in the day loses",
  /// which is not a judgement about worth. Two kinds sharing a precedence still
  /// fall back to firing order.
  static int _byTierThenTime(NotifRequest a, NotifRequest b) {
    final byTier = a.tier.index.compareTo(b.tier.index);
    if (byTier != 0) return byTier;
    final byPrecedence = a.spec.precedence.compareTo(b.spec.precedence);
    if (byPrecedence != 0) return byPrecedence;
    return a.when.compareTo(b.when);
  }

  /// Puts one request on the OS schedule, bypassing selection.
  ///
  /// Public so a single notification can be posted on demand — the only way to
  /// see what the 08:00 digest or the 20:00 streak reminder actually looks like
  /// on a lock screen without waiting for its hour. It skips quiet hours, the
  /// cap and the budget on purpose: those are properties of a *schedule*, and
  /// this puts up exactly one thing.
  Future<void> scheduleOne(NotifRequest request) async {
    await _schedule(request, exactAlarms: await _exactAlarmsAllowed());
  }

  Future<void> _schedule(
    NotifRequest request, {
    required bool exactAlarms,
  }) async {
    final channel = kNotifChannels[request.channel]!;
    final isP0 = request.tier == NotifTier.p0;

    final androidDetails = AndroidNotificationDetails(
      channel.id,
      _translate(channel.nameKey),
      channelDescription: _translate(channel.descriptionKey),
      importance: isP0 ? Importance.max : Importance.defaultImportance,
      priority: isP0 ? Priority.high : Priority.defaultPriority,
      styleInformation: BigTextStyleInformation(request.body),
    );

    final darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      threadIdentifier: channel.id,
      interruptionLevel: channel.timeSensitive
          ? InterruptionLevel.timeSensitive
          : InterruptionLevel.active,
    );

    final payload = jsonEncode({
      'kind': request.kind.name,
      'route': request.spec.route,
    });

    await _plugin.zonedSchedule(
      request.id,
      request.title,
      request.body,
      tz.TZDateTime.from(request.when, tz.local),
      NotificationDetails(android: androidDetails, iOS: darwinDetails),
      // A blackout warning that fires late is worthless, so P0 asks for an
      // exact alarm where the system allows one. Everything else stays inexact
      // and battery-friendly.
      androidScheduleMode: isP0 && exactAlarms
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: payload,
    );
  }
}
