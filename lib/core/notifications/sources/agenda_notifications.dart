import '../../models/task_models.dart';
import '../notification_catalog.dart';
import '../notification_scheduler.dart';

/// Calendar and task notifications:
///   • one morning digest of everything due today;
///   • a reminder 1 hour before each timed event;
///   • one evening-before summary per day that has events.
///
/// Events are pulled live on every sync rather than captured once, so the
/// rolling window always reflects the current calendar.
///
/// The agenda channel is by far the densest, so it is also where aggregation
/// matters most: bursts of event reminders inside the same hour collapse into a
/// single one instead of stacking.
class AgendaNotificationSource {
  AgendaNotificationSource({
    required List<CalendarEvent> Function() events,
    List<ParetoTask> Function()? tasks,
    required NotifTranslator translator,
  }) : _events = events,
       _tasks = tasks ?? _noTasks,
       _t = translator;

  static const String sourceId = 'agenda';
  static const int _summaryHour = 20;
  static const int morningHour = 8;

  /// Above this many event reminders in one clock hour, they become one.
  static const int clusterThreshold = 3;

  static List<ParetoTask> _noTasks() => const [];

  final List<CalendarEvent> Function() _events;
  final List<ParetoTask> Function() _tasks;
  final NotifTranslator _t;

  Future<List<NotifRequest>> call(DateTime now, DateTime horizon) async {
    // Events tagged `focus_plan` used to be excluded here, because the Focus
    // source sent its own reminder for them. Focus is gone, so they are plain
    // calendar events now and take the ordinary agenda reminder like the rest.
    final events = _events();

    return [
      ..._morningDigests(events, now, horizon),
      ..._collapse(_eventReminders(events, now, horizon).toList()),
      ..._eveningSummaries(events, now, horizon),
    ];
  }

  /// One notification per day covering everything due that day. This is the
  /// aggregation that lets the app carry many agenda items without sending many
  /// notifications.
  Iterable<NotifRequest> _morningDigests(
    List<CalendarEvent> events,
    DateTime now,
    DateTime horizon,
  ) sync* {
    var day = DateTime(now.year, now.month, now.day);
    while (!day.isAfter(horizon)) {
      final fireAt = DateTime(day.year, day.month, day.day, morningHour);
      if (fireAt.isAfter(now) && !fireAt.isAfter(horizon)) {
        final dayKey = _dayKey(day);
        final dayEvents = events
            .where((e) => _eventDayKey(e) == dayKey)
            .toList();
        final dayTasks = _tasks()
            .where((t) => !t.completed && _isSameDay(t.deadline, day))
            .length;

        if (dayEvents.length + dayTasks > 0) {
          yield NotifRequest(
            kind: NotifKind.agendaMorning,
            entityKey: dayKey,
            title: _digestTitle(dayEvents),
            body: _digestBody(dayEvents.length, dayTasks),
            when: fireAt,
          );
        }
      }
      day = day.add(const Duration(days: 1));
    }
  }

  /// Names the day's first timed event rather than saying "Today", which the
  /// 08:00 delivery time already implies. The body still counts the whole day,
  /// so nothing is lost by putting one item up front — it is the item that makes
  /// the notification worth reading on the lock screen.
  ///
  /// Days made only of all-day events and tasks have no first slot to name, so
  /// they keep the plain label.
  String _digestTitle(List<CalendarEvent> dayEvents) {
    final timed = dayEvents.where((e) => _eventStart(e) != null).toList()
      ..sort((a, b) => _sortKey(a.eventTime).compareTo(_sortKey(b.eventTime)));
    if (timed.isEmpty) return _t('notif_agenda_morning_title');
    return _t('notif_agenda_morning_first')
        .replaceAll('{time}', _timeLabel(timed.first.eventTime))
        .replaceAll('{title}', timed.first.title);
  }

  String _digestBody(int events, int tasks) {
    final parts = <String>[];
    if (events > 0) {
      parts.add(
        _t(
          events == 1 ? 'notif_agenda_count_event_one' : 'notif_agenda_count_event_many',
        ).replaceAll('{count}', '$events'),
      );
    }
    if (tasks > 0) {
      parts.add(
        _t(
          tasks == 1 ? 'notif_agenda_count_task_one' : 'notif_agenda_count_task_many',
        ).replaceAll('{count}', '$tasks'),
      );
    }
    return parts.join(' · ');
  }

  Iterable<NotifRequest> _eventReminders(
    List<CalendarEvent> events,
    DateTime now,
    DateTime horizon,
  ) sync* {
    for (final event in events) {
      final start = _eventStart(event);
      if (start == null) continue; // all-day events get no 1h reminder
      final fireAt = start.subtract(const Duration(hours: 1));
      if (!fireAt.isAfter(now) || fireAt.isAfter(horizon)) continue;
      yield NotifRequest(
        kind: NotifKind.agendaEventSoon,
        entityKey: event.id,
        title: event.title,
        body: _t(
          'notif_agenda_event_soon_body',
        ).replaceAll('{time}', _timeLabel(event.eventTime)),
        when: fireAt,
      );
    }
  }

  /// Merges bursts: [clusterThreshold] or more reminders inside the same clock
  /// hour become one notification announcing the count.
  ///
  /// Merging happens here rather than in the scheduler because only the source
  /// knows how to compose the replacement copy — the scheduler can drop
  /// notifications, it cannot write them.
  List<NotifRequest> _collapse(List<NotifRequest> reminders) {
    final byHour = <String, List<NotifRequest>>{};
    for (final reminder in reminders) {
      final when = reminder.when;
      final key =
          '${when.year}-${when.month}-${when.day}-${when.hour}';
      byHour.putIfAbsent(key, () => []).add(reminder);
    }

    final out = <NotifRequest>[];
    for (final entry in byHour.entries) {
      final group = entry.value;
      if (group.length < clusterThreshold) {
        out.addAll(group);
        continue;
      }
      group.sort((a, b) => a.when.compareTo(b.when));
      out.add(
        NotifRequest(
          kind: NotifKind.agendaEventCluster,
          entityKey: entry.key,
          title: _t(
            'notif_agenda_cluster_title',
          ).replaceAll('{count}', '${group.length}'),
          body: group.map((r) => '• ${r.title}').join('\n'),
          when: group.first.when,
        ),
      );
    }
    return out;
  }

  Iterable<NotifRequest> _eveningSummaries(
    List<CalendarEvent> events,
    DateTime now,
    DateTime horizon,
  ) sync* {
    final today = DateTime(now.year, now.month, now.day);
    final byDay = <String, List<CalendarEvent>>{};
    for (final event in events) {
      final day = _eventDay(event);
      if (day == null || day.isBefore(today)) continue;
      byDay.putIfAbsent(_dayKey(day), () => []).add(event);
    }

    for (final entry in byDay.entries) {
      final day = DateTime.parse(entry.key);
      final fireAt = DateTime(
        day.year,
        day.month,
        day.day,
        _summaryHour,
      ).subtract(const Duration(days: 1));
      if (!fireAt.isAfter(now) || fireAt.isAfter(horizon)) continue;

      final dayEvents = entry.value
        ..sort((a, b) => _sortKey(a.eventTime).compareTo(_sortKey(b.eventTime)));
      final count = dayEvents.length;
      final title = count == 1
          ? _t('notif_agenda_tomorrow_title_one')
          : _t(
              'notif_agenda_tomorrow_title_many',
            ).replaceAll('{count}', '$count');

      yield NotifRequest(
        kind: NotifKind.agendaEveningSummary,
        entityKey: entry.key,
        title: title,
        // Built after translation: t() collapses whitespace, so the line breaks
        // have to be added here rather than live inside a translated string.
        body: dayEvents
            .map((e) => '• ${_timeLabel(e.eventTime)}  ${e.title}')
            .join('\n'),
        when: fireAt,
      );
    }
  }

  bool _isSameDay(DateTime? value, DateTime day) =>
      value != null &&
      value.year == day.year &&
      value.month == day.month &&
      value.day == day.day;

  String? _eventDayKey(CalendarEvent event) {
    final day = _eventDay(event);
    return day == null ? null : _dayKey(day);
  }

  DateTime? _eventDay(CalendarEvent event) {
    final d = event.eventDate;
    if (d == null || d.isEmpty) return null;
    return DateTime.tryParse(d);
  }

  DateTime? _eventStart(CalendarEvent event) {
    final day = _eventDay(event);
    if (day == null) return null;
    final t = event.eventTime;
    if (t == null || t.isEmpty) return null;
    final parts = t.split(':');
    final h = int.tryParse(parts.first);
    final m = parts.length > 1 ? int.tryParse(parts[1]) : 0;
    if (h == null || h < 0 || h > 23) return null;
    return DateTime(day.year, day.month, day.day, h, m ?? 0);
  }

  String _timeLabel(String? time) {
    if (time == null || time.isEmpty) return _t('notif_agenda_all_day');
    final parts = time.split(':');
    if (parts.length < 2) return time;
    return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
  }

  int _sortKey(String? time) {
    if (time == null || time.isEmpty) return -1; // all-day first
    final parts = time.split(':');
    final h = int.tryParse(parts.first) ?? 0;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return h * 60 + m;
  }

  String _dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
