import 'package:ceo_os/core/models/settings_models.dart';
import 'package:ceo_os/core/notifications/notification_catalog.dart';
import 'package:ceo_os/core/notifications/sources/blocking_notifications.dart';
import 'package:ceo_os/core/providers/language_overrides.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 8, 11, 9);
  final horizon = now.add(const Duration(hours: 72));

  BlockingNotificationSource source({
    DateTime? blackoutEndAt,
    DateTime? blackoutStartAt,
    List<RestPeriod> restPeriods = const [],
    Future<List<RestPeriod>> Function()? restPeriodsOverride,
    String Function(String)? translator,
  }) => BlockingNotificationSource(
    blackoutEndAt: () => blackoutEndAt,
    blackoutStartAt: () => blackoutStartAt,
    restPeriods: restPeriodsOverride ?? () async => restPeriods,
    translator: translator ?? (key) => key,
  );

  /// Resolves against the shipped French copy, so a test that asserts a rendered
  /// body also proves the copy still carries the placeholder it is built around.
  String fr(String key) => kTranslationOverrides['fr']![key]!;

  Future<String> endedBody({
    required int heldMinutes,
    bool withStart = true,
  }) async {
    final endAt = now.add(const Duration(minutes: 30));
    final out = await source(
      blackoutEndAt: endAt,
      blackoutStartAt: withStart
          ? endAt.subtract(Duration(minutes: heldMinutes))
          : null,
      translator: fr,
    ).call(now, horizon);
    return out.firstWhere((r) => r.kind == NotifKind.blackoutEnded).body;
  }

  RestPeriod period(String id, DateTime? end, {bool active = true}) =>
      RestPeriod(
        id: id,
        createdBy: 'u',
        startTime: now,
        endTime: end,
        active: active,
        createdAt: now,
      );

  test(
    'emits nothing when no blackout is running and no pause is set',
    () async {
      expect(await source().call(now, horizon), isEmpty);
    },
  );

  group('the end announces what the session was worth', () {
    test('reads in minutes under an hour', () async {
      expect(
        await endedBody(heldMinutes: 45),
        '45 min tenues. Ton téléphone est déverrouillé.',
      );
    });

    test('reads in whole hours, not 240 min', () async {
      expect(
        await endedBody(heldMinutes: 240),
        '4 h tenues. Ton téléphone est déverrouillé.',
      );
    });

    test('pads the minutes of a mixed duration', () async {
      expect(
        await endedBody(heldMinutes: 125),
        '2 h 05 tenues. Ton téléphone est déverrouillé.',
      );
    });

    test(
      'falls back to the plain copy when the start instant is unknown',
      () async {
        expect(
          await endedBody(heldMinutes: 45, withStart: false),
          fr('notif_blackout_ended_body'),
        );
      },
    );
  });

  test('announces the end of a blackout, and nothing before it', () async {
    // A five-minute warning used to fire here. It was removed: telling someone
    // in deep focus that their focus is about to end interrupts the very thing
    // the session protects — the app doing to the user what it exists to stop
    // other apps doing. The end still lands, because that one is news.
    final endAt = now.add(const Duration(minutes: 30));
    final out = await source(blackoutEndAt: endAt).call(now, horizon);

    expect(out.map((r) => r.kind), [NotifKind.blackoutEnded]);
    expect(out.single.when, endAt);
  });

  test('a session running its whole course is interrupted by nothing', () async {
    final endAt = now.add(const Duration(hours: 4));
    final out = await source(blackoutEndAt: endAt).call(now, horizon);

    expect(
      out.where((r) => r.when.isBefore(endAt)),
      isEmpty,
      reason: 'nothing may fire while the session is still running',
    );
  });

  test(
    'keys blackout requests on the end instant so a new session gets a new id',
    () async {
      final first = await source(
        blackoutEndAt: now.add(const Duration(minutes: 30)),
      ).call(now, horizon);
      final second = await source(
        blackoutEndAt: now.add(const Duration(minutes: 45)),
      ).call(now, horizon);

      expect(first.first.id, isNot(second.first.id));
    },
  );

  test('warns before an active pause expires', () async {
    final end = now.add(const Duration(hours: 2));
    final out = await source(
      restPeriods: [period('p1', end)],
    ).call(now, horizon);

    expect(out.single.kind, NotifKind.pauseEnding);
    expect(out.single.when, end.subtract(BlockingNotificationSource.warning));
  });

  test('ignores inactive pauses and pauses with no end', () async {
    final out = await source(
      restPeriods: [
        period('inactive', now.add(const Duration(hours: 2)), active: false),
        period('open-ended', null),
      ],
    ).call(now, horizon);

    expect(out, isEmpty);
  });

  test(
    'a failing rest-period lookup does not take the blackout down with it',
    () async {
      final endAt = now.add(const Duration(minutes: 30));
      final out = await source(
        blackoutEndAt: endAt,
        restPeriodsOverride: () async => throw Exception('offline'),
      ).call(now, horizon);

      expect(out.map((r) => r.kind), [NotifKind.blackoutEnded]);
    },
  );
}
