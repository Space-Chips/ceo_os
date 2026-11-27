import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../utils/app_logger.dart';
import 'notification_catalog.dart';
import 'notification_prefs.dart';
import 'notification_router.dart';
import 'notification_scheduler.dart';

/// The single entry point to notifications.
///
/// Everything else in the app talks to this: register a source, call [sync],
/// read or change [prefs]. Nothing outside `core/notifications/` should ever
/// touch FlutterLocalNotificationsPlugin directly.
class NotificationCenter with WidgetsBindingObserver {
  NotificationCenter._();
  static final NotificationCenter instance = NotificationCenter._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final NotificationPrefs prefs = NotificationPrefs();

  NotificationScheduler? _scheduler;
  NotifTranslator _translate = (key) => key;
  bool _ready = false;

  /// The registered sources, held here rather than only in the scheduler.
  ///
  /// [init] is async and callers do not await it, so a provider built during
  /// that window would otherwise register into a null scheduler and have its
  /// source dropped for the rest of the process — silently, and permanently.
  /// This map is the source of truth; the scheduler mirrors it.
  final Map<String, NotifSource> _sources = {};

  /// Whether the timezone database resolved. If it did not, every scheduled
  /// time would be interpreted as UTC, so scheduling is skipped rather than
  /// firing notifications at the wrong hour.
  bool _timezoneResolved = false;

  Future<void> init() async {
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      try {
        tz.setLocalLocation(
          tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier),
        );
        _timezoneResolved = true;
      } catch (e) {
        AppLogger.error('notification timezone', e);
      }

      await _plugin.initialize(
        const InitializationSettings(
          // The small icon is the monochrome WakeApp silhouette, as the native notifications use.
          android: AndroidInitializationSettings('ic_stat_wakeapp'),
          iOS: DarwinInitializationSettings(
            // Permission is requested contextually, after the app has delivered
            // its first value — not on cold start.
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (response) =>
            NotificationRouter.handlePayload(response.payload),
      );

      await prefs.load();
      _scheduler = NotificationScheduler(
        plugin: _plugin,
        prefs: prefs,
        translator: (key) => _translate(key),
      );
      _sources.forEach(_scheduler!.registerSource);

      WidgetsBinding.instance.addObserver(this);
      _ready = true;

      await _createAndroidChannels();
      await _consumeLaunchPayload();
    } catch (e) {
      AppLogger.error('notification init', e);
    }
  }

  /// Resolves a translation key through whatever translator is currently wired.
  /// Sources use this rather than capturing the function, so they keep working
  /// across a language change.
  String translate(String key) => _translate(key);

  /// Wires the app's translation lookup in. Called once the LanguageProvider
  /// exists, and again whenever the user changes language — scheduled copy is
  /// baked in at schedule time, so a language change must trigger a resync.
  Future<void> setTranslator(NotifTranslator translator) async {
    _translate = translator;
    _scheduler?.translator = translator;
    if (!_ready) return;
    await _createAndroidChannels();
    await sync();
  }

  void registerSource(String id, NotifSource source) {
    _sources[id] = source;
    _scheduler?.registerSource(id, source);
  }

  void unregisterSource(String id) {
    _sources.remove(id);
    _scheduler?.unregisterSource(id);
  }

  /// Registers or drops a group of sources that belong to one plan, then
  /// rebuilds the schedule. Dropping a source is what cancels its notifications:
  /// the rebuild only schedules what the registered sources still produce.
  Future<void> setSourcesEnabled(
    Map<String, NotifSource> sources, {
    required bool enabled,
  }) async {
    for (final entry in sources.entries) {
      if (enabled) {
        registerSource(entry.key, entry.value);
      } else {
        unregisterSource(entry.key);
      }
    }
    await sync();
  }

  /// Rebuilds the schedule from every registered source. Cheap and idempotent —
  /// call it whenever underlying data changes.
  Future<void> sync() async {
    if (!_ready) await init();
    if (!_ready || !_timezoneResolved) return;
    await _scheduler?.sync();
  }

  /// Everything the OS is currently holding for this app, soonest first is not
  /// guaranteed — the platform returns them in its own order.
  ///
  /// This is the only honest answer to "will it fire, and when": the schedule
  /// the app *intends* and the schedule iOS *holds* are two different things,
  /// and only the second one wakes anybody up.
  Future<List<PendingNotificationRequest>> pending() async {
    if (!_ready) await init();
    try {
      return await _plugin.pendingNotificationRequests();
    } catch (e) {
      AppLogger.error('notification pending list', e);
      return const [];
    }
  }

  /// Posts one notification now-ish, with the real copy, so it can be seen on a
  /// lock screen instead of being taken on trust. Used by the debug screen.
  Future<void> scheduleOne(NotifRequest request) async {
    if (!_ready) await init();
    if (!_timezoneResolved) return;
    await _scheduler?.scheduleOne(request);
  }

  Future<void> cancelAll() async {
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
    } catch (e) {
      AppLogger.error('notification cancel all', e);
    }
  }

  /// Whether the OS will actually deliver anything. Every in-app preference is
  /// moot when this is false, so the settings screen leads with it.
  Future<bool> areNotificationsEnabled() async {
    if (!_ready) await init();
    try {
      final ios = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.checkPermissions();
      if (ios != null) return ios.isEnabled;
      final android = await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.areNotificationsEnabled();
      return android ?? false;
    } catch (e) {
      AppLogger.error('notification permission status', e);
      return false;
    }
  }

  /// Preference writes go through the center rather than [prefs] directly, so
  /// the schedule is always rebuilt to match. Muting a channel has to actually
  /// cancel what it had already queued.
  Future<void> setChannelEnabled(NotifChannel channel, bool enabled) async {
    await prefs.setChannelEnabled(channel, enabled);
    await sync();
  }

  Future<void> setQuietHours({required int start, required int end}) async {
    await prefs.setQuietHours(start: start, end: end);
    await sync();
  }

  Future<void> setDailyCap(int cap) async {
    await prefs.setDailyCap(cap);
    await sync();
  }

  /// Ask for permission at most once per install, at whichever moment of value
  /// the user reaches first.
  ///
  /// The prompt used to live only in the calendar, on the reasoning that the
  /// calendar was the feature that notified. It no longer is — blocking and the
  /// streak notify too — so a user who never opened the calendar was never
  /// asked, and therefore never received anything at all, including the
  /// blackout reminders that are the point of the app.
  ///
  /// Gating on a flag is what makes it safe to call from every such moment:
  /// no caller has to know about the others, and none of them can turn into a
  /// prompt the user meets twice.
  Future<bool> requestPermissionsOnce() async {
    if (!_ready) await init();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_permissionAskedKey) ?? false) {
        return areNotificationsEnabled();
      }
      await prefs.setBool(_permissionAskedKey, true);
    } catch (e) {
      // A failed flag read must not cost the user the prompt entirely; the OS
      // is the real guard against asking twice.
      AppLogger.error('notification permission flag', e);
    }
    return requestPermissions();
  }

  static const String _permissionAskedKey = 'notif_permission_asked_v1';

  /// Ask the OS for permission. Call this after the user has seen the app do
  /// something useful, never on launch. Prefer [requestPermissionsOnce] at
  /// call sites that can be reached repeatedly.
  Future<bool> requestPermissions() async {
    if (!_ready) await init();
    try {
      final ios = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      final android = await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      return ios ?? android ?? false;
    } catch (e) {
      AppLogger.error('notification permission', e);
      return false;
    }
  }

  /// Refill the rolling window every time the app comes back to the foreground.
  /// This is what turns a 72h schedule into an unbounded stream.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      sync();
    }
  }

  Future<void> _createAndroidChannels() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;
    for (final entry in kNotifChannels.entries) {
      final spec = entry.value;
      try {
        await android.createNotificationChannel(
          AndroidNotificationChannel(
            spec.id,
            _translate(spec.nameKey),
            description: _translate(spec.descriptionKey),
            importance: spec.timeSensitive
                ? Importance.max
                : Importance.defaultImportance,
          ),
        );
      } catch (e) {
        AppLogger.error('notification channel ${spec.id}', e);
      }
    }
  }

  Future<void> _consumeLaunchPayload() async {
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details?.didNotificationLaunchApp != true) return;
      NotificationRouter.handlePayload(details?.notificationResponse?.payload);
    } catch (e) {
      AppLogger.error('notification launch payload', e);
    }
  }
}
