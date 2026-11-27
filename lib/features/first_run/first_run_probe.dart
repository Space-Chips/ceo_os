import '../../core/providers/habit_provider.dart';
import '../../core/providers/task_provider.dart';
import 'first_run_models.dart';

/// Reads the user's actual data to decide which first-run steps are already
/// satisfied.
///
/// This is why the guide can't lie: a step is done because the habit/task/event
/// exists, not because a sheet was closed. Someone who cancels a sheet, or
/// creates something and deletes it again, sees the step come back.
///
/// Habits and tasks come from providers, which notify on change. Everything
/// else lives behind a repository and is read asynchronously by the host, then
/// passed in here — hence the explicit flags rather than more provider reads.
class ProviderFirstRunProbe implements FirstRunProbe {
  final HabitProvider habits;
  final TaskProvider tasks;

  /// Asynchronously-read facts, supplied by the host.
  ///
  /// All default to false, which leaves their step outstanding — the safe way
  /// to be wrong: we'd ask the user to do something they've already done, never
  /// the reverse.
  final bool goalKnownPresent;
  final bool blockedAppKnownPresent;
  final bool blockedSiteKnownPresent;
  final bool blackoutSessionKnownPresent;

  const ProviderFirstRunProbe({
    required this.habits,
    required this.tasks,
    this.goalKnownPresent = false,
    this.blockedAppKnownPresent = false,
    this.blockedSiteKnownPresent = false,
    this.blackoutSessionKnownPresent = false,
  });

  @override
  bool get hasGoal => goalKnownPresent;

  @override
  bool get hasHabit => habits.habits.isNotEmpty;

  @override
  bool get hasTask => tasks.tasks.isNotEmpty;

  @override
  @override
  bool get hasEvent => tasks.events.isNotEmpty;

  @override
  bool get hasBlockedApp => blockedAppKnownPresent;

  @override
  bool get hasBlockedSite => blockedSiteKnownPresent;

  @override
  bool get hasBlackoutSession => blackoutSessionKnownPresent;
}
