import '../../models/settings_models.dart';
import '../../utils/app_logger.dart';
import '../notification_catalog.dart';
import '../notification_scheduler.dart';

/// Blocking notifications the app can know about ahead of time:
///   • a blackout session reaching its end;
///   • a scheduled pause about to expire, i.e. blocking about to resume.
///
/// Daily screen-time limits are deliberately NOT here. Their trigger is real
/// usage crossing a DeviceActivity threshold, which only iOS knows about and
/// only the FocusActivityMonitor extension observes — nothing in Dart can
/// predict when it happens, so those notifications are posted from Swift.
class BlockingNotificationSource {
  BlockingNotificationSource({
    required DateTime? Function() blackoutEndAt,
    required DateTime? Function() blackoutStartAt,
    required Future<List<RestPeriod>> Function() restPeriods,
    required NotifTranslator translator,
  }) : _blackoutEndAt = blackoutEndAt,
       _blackoutStartAt = blackoutStartAt,
       _restPeriods = restPeriods,
       _t = translator;

  static const String sourceId = 'blocking';

  /// How long before blocking resumes the user is warned. Enough to wrap up,
  /// short enough to still be actionable.
  static const Duration warning = Duration(minutes: 5);

  final DateTime? Function() _blackoutEndAt;
  final DateTime? Function() _blackoutStartAt;
  final Future<List<RestPeriod>> Function() _restPeriods;
  final NotifTranslator _t;

  Future<List<NotifRequest>> call(DateTime now, DateTime horizon) async {
    return [
      ..._blackout(now, horizon),
      ...await _pauses(now, horizon),
    ];
  }

  Iterable<NotifRequest> _blackout(DateTime now, DateTime horizon) sync* {
    final endAt = _blackoutEndAt();
    if (endAt == null) return;

    // Keyed on the end instant: starting a new session yields a new id, so a
    // stale reminder from a previous session can never survive a resync.
    final key = '${endAt.millisecondsSinceEpoch}';

    // A session gets no five-minute warning. Telling someone in deep focus that
    // their focus is about to end interrupts the very thing the session exists
    // to protect — the app would be doing to the user what it was built to stop
    // other apps doing. The end itself still lands, because that one is news.
    if (endAt.isAfter(now) && !endAt.isAfter(horizon)) {
      yield NotifRequest(
        kind: NotifKind.blackoutEnded,
        entityKey: key,
        title: _t('notif_blackout_ended_title'),
        body: _endedBody(endAt),
        when: endAt,
      );
    }
  }

  /// States what the session was worth, because this is the one notification in
  /// the app that lands on a success.
  ///
  /// The figure is honest: this request is only ever scheduled for a session
  /// still running, and abandoning one rewrites the whole schedule through
  /// `_persistState`, so a delivered "held" body means the session went the
  /// distance. Falls back to the plain copy when the start instant is unknown —
  /// a restored session whose start was not persisted — rather than guessing.
  String _endedBody(DateTime endAt) {
    final startAt = _blackoutStartAt();
    if (startAt == null) return _t('notif_blackout_ended_body');
    final held = endAt.difference(startAt);
    if (held.inMinutes < 1) return _t('notif_blackout_ended_body');
    return _t(
      'notif_blackout_ended_body_held',
    ).replaceAll('{duration}', _durationLabel(held));
  }

  /// Sessions run from 15 minutes to 4 hours, so minutes alone would read as
  /// "240 min" at the top of the range.
  String _durationLabel(Duration held) {
    final hours = held.inHours;
    final minutes = held.inMinutes % 60;
    if (hours == 0) {
      return _t('notif_duration_min').replaceAll('{minutes}', '$minutes');
    }
    if (minutes == 0) {
      return _t('notif_duration_h').replaceAll('{hours}', '$hours');
    }
    return _t('notif_duration_h_min')
        .replaceAll('{hours}', '$hours')
        .replaceAll('{minutes}', minutes.toString().padLeft(2, '0'));
  }

  Future<List<NotifRequest>> _pauses(DateTime now, DateTime horizon) async {
    final List<RestPeriod> periods;
    try {
      periods = await _restPeriods();
    } catch (e) {
      AppLogger.error('blocking notifications: rest periods', e);
      return const [];
    }

    final requests = <NotifRequest>[];
    for (final period in periods) {
      if (!period.active) continue;
      final end = period.endTime;
      if (end == null) continue;
      final warnAt = end.subtract(warning);
      if (!warnAt.isAfter(now) || warnAt.isAfter(horizon)) continue;
      requests.add(
        NotifRequest(
          kind: NotifKind.pauseEnding,
          entityKey: period.id,
          title: _t('notif_pause_ending_title'),
          body: _t(
            'notif_pause_ending_body',
          ).replaceAll('{minutes}', '${warning.inMinutes}'),
          when: warnAt,
        ),
      );
    }
    return requests;
  }
}
