import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every column the app selects from `profiles` must actually be granted to it.
///
/// `public.profiles` lost its table-wide SELECT grant on 2026-07-30 — that
/// grant was what let any holder of the public anon key dump every user's
/// email. Since then the table has an explicit column list instead, and a
/// column added later starts with **no read privilege at all**.
///
/// RLS does not save you here, and that is the trap this check exists for: RLS
/// decides which *rows* you may see, column privileges decide which *columns*
/// you may name. `first_run_completed` was added a month later by a migration
/// that checked the policies, correctly concluded they covered the new column,
/// and never granted it. PostgreSQL then refused the whole SELECT — not just
/// that column — so `lookupProfile()` failed for every user, every time. It
/// failed quietly: the repository catches, reports the profile as unreachable,
/// and the first-run guide reads a failed lookup as "never seen". Reinstalling
/// the app replayed the guide, and the cross-device `setup_completed` flag had
/// been inert for a month without anyone noticing.
void main() {
  final migrations = Directory('supabase/migrations');
  final repository = File('lib/core/repositories/user_repository.dart');

  test('the app selects no profiles column it has not been granted', () {
    expect(migrations.existsSync(), isTrue);
    expect(repository.existsSync(), isTrue);

    // What the app asks for: the `_profileColumns` constant, which is written
    // as adjacent string literals across several lines.
    final constant = RegExp(
      r'_profileColumns\s*=\s*((?:\s*[\x27"][^\x27"]*[\x27"])+)\s*;',
    ).firstMatch(repository.readAsStringSync());
    expect(
      constant,
      isNotNull,
      reason: '_profileColumns not found — has the constant been renamed?',
    );

    final selected = RegExp(r'[\x27"]([^\x27"]*)[\x27"]')
        .allMatches(constant!.group(1)!)
        .map((m) => m.group(1)!)
        .join()
        .split(',')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toSet();

    expect(selected, contains('id'), reason: 'parsed column list looks wrong');

    // What the database allows: every `grant select (...) on public.profiles`
    // across the migrations. Grants are cumulative, and no migration revokes a
    // column privilege, so their union is the effective set.
    final granted = <String>{};
    final grant = RegExp(
      r'grant\s+select\s*\(([^)]*)\)\s*on\s+public\.profiles',
      caseSensitive: false,
      multiLine: true,
    );

    final files = migrations
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    for (final file in files) {
      for (final match in grant.allMatches(file.readAsStringSync())) {
        granted.addAll(
          match.group(1)!.split(',').map((c) => c.trim()).where((c) => c.isNotEmpty),
        );
      }
    }

    expect(
      granted,
      isNotEmpty,
      reason: 'no column grants found — has the migration format changed?',
    );

    final ungranted = selected.difference(granted).toList()..sort();

    expect(
      ungranted,
      isEmpty,
      reason:
          'These columns are selected by UserRepository but never granted on '
          'public.profiles:\n'
          '  ${ungranted.join('\n  ')}\n\n'
          'PostgreSQL rejects the entire SELECT when one column is not '
          'readable, so this does not degrade — it takes the whole profile '
          'lookup down, quietly. Add a `grant select (<column>) on '
          'public.profiles to authenticated;` migration.',
    );
  });
}
