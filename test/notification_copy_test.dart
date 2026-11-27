import 'package:ceo_os/core/notifications/notification_catalog.dart';
import 'package:ceo_os/core/notifications/notification_scheduler.dart';
import 'package:ceo_os/core/providers/language_overrides.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guards the notification copy.
///
/// `LanguageProvider.t()` falls back to the key itself when a lookup misses, so
/// a key that never made it into `fr` shows up as "notif settings quiet hint"
/// on screen instead of throwing. That is exactly the kind of language defect
/// Apple rejected this app for, and the override file has nine locale tables —
/// eight of them unreachable — so it is easy to land a key in the wrong one.
void main() {
  final en = kTranslationOverrides['en']!;
  final fr = kTranslationOverrides['fr']!;

  Iterable<String> notifKeys(Map<String, String> table) =>
      table.keys.where((key) => key.startsWith('notif_'));

  Set<String> placeholders(String value) =>
      RegExp(r'\{(\w+)\}').allMatches(value).map((m) => m.group(1)!).toSet();

  test('every notification key in en is also in fr', () {
    final missing = notifKeys(en).where((key) => !fr.containsKey(key)).toList();
    expect(missing, isEmpty, reason: 'missing from the fr table: $missing');
  });

  test('every notification key in fr is also in en', () {
    final missing = notifKeys(fr).where((key) => !en.containsKey(key)).toList();
    expect(missing, isEmpty, reason: 'missing from the en table: $missing');
  });

  test('no notification value is left empty', () {
    for (final table in [en, fr]) {
      for (final key in notifKeys(table)) {
        expect(table[key]!.trim(), isNotEmpty, reason: key);
      }
    }
  });

  test('placeholders match between en and fr', () {
    for (final key in notifKeys(en)) {
      if (!fr.containsKey(key)) continue;
      expect(
        placeholders(fr[key]!),
        placeholders(en[key]!),
        reason: '$key: placeholders drifted between locales',
      );
    }
  });

  test('values carry no underscore, which t() would turn into a space', () {
    for (final table in [en, fr]) {
      for (final key in notifKeys(table)) {
        expect(table[key]!.contains('_'), isFalse, reason: key);
      }
    }
  });

  test('every rotated wording exists in both locales', () {
    // `rotatedKey` resolves to `<base>_2` / `<base>_3` on two days out of
    // three. A variant that was never written does not throw — `t()` hands back
    // the key, so the lock screen reads "notif habit due body 2". Two thirds of
    // the days, for the notification that fires most.
    for (final base in kRotatedNotifKeys) {
      for (var day = 0; day < 3 * 7; day++) {
        final key = rotatedKey(base, DateTime(2026, 1, 1).add(Duration(days: day)));
        expect(en.containsKey(key), isTrue, reason: 'en is missing $key');
        expect(fr.containsKey(key), isTrue, reason: 'fr is missing $key');
      }
    }
  });

  test('rotation actually reaches every variant', () {
    for (final base in kRotatedNotifKeys) {
      final seen = <String>{};
      for (var day = 0; day < 3 * 7; day++) {
        seen.add(rotatedKey(base, DateTime(2026, 1, 1).add(Duration(days: day))));
      }
      expect(
        seen.length,
        3,
        reason: '$base never uses all three wordings: $seen',
      );
    }
  });

  test('the wording is stable within a day', () {
    // The schedule is rebuilt on every foreground. If the wording moved with
    // the clock, a notification already sitting on the lock screen would be
    // reworded under the reader.
    for (final base in kRotatedNotifKeys) {
      final morning = rotatedKey(base, DateTime(2026, 3, 9, 7, 5));
      final night = rotatedKey(base, DateTime(2026, 3, 9, 23, 55));
      expect(morning, night, reason: base);
    }
  });

  test('every channel in the catalog has copy in both locales', () {
    for (final spec in kNotifChannels.values) {
      for (final key in [spec.nameKey, spec.descriptionKey]) {
        expect(en.containsKey(key), isTrue, reason: 'en is missing $key');
        expect(fr.containsKey(key), isTrue, reason: 'fr is missing $key');
      }
    }
  });

  test('every channel is reachable from at least one notification kind', () {
    // The settings screen renders one toggle per channel, so a channel no kind
    // uses is a switch the user can flip with no effect anywhere. That is what
    // `system` had become before it was removed.
    final used = kNotifCatalog.values.map((spec) => spec.channel).toSet();
    final orphans = NotifChannel.values
        .where((channel) => !used.contains(channel))
        .toList();
    expect(orphans, isEmpty, reason: 'channels no notification uses: $orphans');
  });

  test('every notification kind has a channel spec', () {
    for (final entry in kNotifCatalog.entries) {
      expect(
        kNotifChannels.containsKey(entry.value.channel),
        isTrue,
        reason: '${entry.key.name} points at a channel with no spec',
      );
    }
  });

  test('the fr table is actually French, not a copy of en', () {
    // Proper nouns, and one pure format string with no words to translate.
    const sharedByDesign = {
      'notif_agenda_morning_first',
      'notif_duration_min',
      'notif_duration_h',
      'notif_duration_h_min',
      'notif_channel_agenda',
      'notif_channel_progression',
    };
    final identical = notifKeys(en)
        .where((key) => fr[key] == en[key])
        .where((key) => !sharedByDesign.contains(key))
        .toList();
    expect(identical, isEmpty, reason: 'untranslated in fr: $identical');
  });
}
