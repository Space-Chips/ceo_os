import '../../core/access/access_tier.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/services/user_scoped_prefs.dart';
import 'first_run_models.dart';

/// Where the guide's memory lives.
///
/// Two halves, and it needs both. On the device, keyed by account, so a second
/// person signing in on the same phone is not handed the first one's finished
/// checklist. On the account, so the person who did finish it is not walked
/// through it again after a reinstall — which is what `profiles.setup_completed`
/// had done for the control-center setup all along, and what the guide had no
/// equivalent of.
class FirstRunStore {
  static const _kVisited = 'first_run_visited_steps';
  static const _kDismissed = 'first_run_dismissed';
  static const _kArrived = 'first_run_arrived';
  static const _kArmed = 'first_run_armed';
  static const _kTier = 'first_run_tier';

  /// The three keys as they were written before the guide knew about accounts.
  /// Claimed once, by the first signed-in user to launch the scoped build.
  static const legacyKeys = [_kVisited, _kDismissed, _kArrived];

  /// What a guest can already have decided about the guide.
  ///
  /// Onboarding now ends before the account exists, so the guide is armed under
  /// the guest scope and has to travel with the control centre when the account
  /// appears. Without this the guide would be armed for nobody, and the new
  /// account would land on its menu with no checklist at all.
  static const scopedKeys = [_kArmed, _kVisited, _kDismissed, _kArrived];

  final UserScopedPrefs _prefs;
  final FirstRunRemote _remote;

  const FirstRunStore._(this._prefs, this._remote);

  static Future<FirstRunStore> open({
    UserScopedPrefs? prefs,
    FirstRunRemote? remote,
  }) async {
    final scoped = prefs ?? await UserScopedPrefs.open();
    // Before the first read, not on some later launch: a user updating the app
    // has to find their own history under their own key straight away, or the
    // guide replays once before the migration ever gets a chance to run.
    await scoped.adoptLegacy(legacyKeys);
    return FirstRunStore._(scoped, remote ?? ProfileFirstRunRemote());
  }

  bool get dismissed => _prefs.getBool(_kDismissed) ?? false;

  bool get arrived => _prefs.getBool(_kArrived) ?? false;

  /// Whether the guide has been handed to this user *now*, by finishing setup.
  ///
  /// Without this the guide had no idea where the user came from: it opened for
  /// anyone who had neither dismissed nor completed it, so signing back in with
  /// a step still outstanding put the checklist back on screen — over a home
  /// the user had been using for weeks.
  ///
  /// Defaults to false, and that is the point: the guide belongs to the walk
  /// out of setup. Anything else — a launch, a sign-in, a reinstall — leaves it
  /// closed.
  bool get armed => _prefs.getBool(_kArmed) ?? false;

  /// Setup just ended; the checklist is what the user meets on the menu.
  Future<void> arm() => _prefs.setBool(_kArmed, true);

  /// Called when the session ends. A guide left unfinished is not resumed by
  /// the next sign-in — it is offered once, on the way out of setup, and a
  /// returning user gets their home rather than a checklist.
  Future<void> disarm() => _prefs.setBool(_kArmed, false);

  /// The plan the guide last saw this account on, or null on a device that has
  /// never recorded one.
  ///
  /// Kept so that a plan granted while the app was closed (a purchase made on
  /// another device, say) reads as a passage on the next launch, the same as one
  /// made here.
  AccessTier? get lastTier {
    final raw = _prefs.getString(_kTier);
    for (final tier in AccessTier.values) {
      if (tier.name == raw) return tier;
    }
    return null;
  }

  Future<void> setLastTier(AccessTier tier) =>
      _prefs.setString(_kTier, tier.name);

  Set<FirstRunStep> get visited => (_prefs.getStringList(_kVisited) ?? const [])
      .map(_stepFromName)
      .whereType<FirstRunStep>()
      .toSet();

  Future<void> setVisited(Set<FirstRunStep> steps) =>
      _prefs.setStringList(_kVisited, [for (final s in steps) s.name]);

  Future<void> setDismissed(bool value) => _prefs.setBool(_kDismissed, value);

  /// The guide has nothing left to point at — on this device and on the
  /// account, so the next device knows too.
  Future<void> markArrived() async {
    await _prefs.setBool(_kArrived, true);
    await _remote.setCompleted(true);
  }

  /// Whether the account already says this guide is behind the user.
  ///
  /// Asked only when the device has nothing to say. A fresh install has no
  /// local memory at all, and that is the whole case this flag exists for; on
  /// a device that already knows, the server has nothing to add.
  ///
  /// Answering `true` closes the panel as well as marking the arrival: the
  /// guide is not owed its farewell twice, and a user reinstalling is not
  /// looking for a goodbye card from a guide they finished months ago.
  Future<bool> resolveArrivedOnAccount() async {
    if (arrived) return true;
    if (!await _remote.isCompleted()) return false;
    await _prefs.setBool(_kArrived, true);
    await _prefs.setBool(_kDismissed, true);
    return true;
  }

  /// Puts the whole guide back — including on the account. Clearing only the
  /// local half would have the next launch read the server and put it away
  /// again, which is exactly what "replay the guide" is asking us not to do.
  Future<void> reset() async {
    await _prefs.remove(_kVisited);
    await _prefs.setBool(_kDismissed, false);
    await _prefs.setBool(_kArrived, false);
    // Replaying the guide is a deliberate request, so it also re-arms it —
    // clearing the rest and leaving it disarmed would put the guide back and
    // then refuse to show it.
    await _prefs.setBool(_kArmed, true);
    await _remote.setCompleted(false);
  }

  static FirstRunStep? _stepFromName(String raw) {
    for (final step in FirstRunStep.values) {
      if (step.name == raw) return step;
    }
    return null;
  }
}

/// The account-side half of the guide's memory.
abstract class FirstRunRemote {
  Future<bool> isCompleted();

  Future<void> setCompleted(bool completed);
}

/// Backed by `profiles.first_run_completed`.
///
/// Every call is guarded and every failure reads as "not completed": showing
/// the guide to someone who has already seen it costs them a dismissal, while
/// hiding it on a failed read costs a new user the only walkthrough they get.
class ProfileFirstRunRemote implements FirstRunRemote {
  late final UserRepository _users = UserRepository();

  @override
  Future<bool> isCompleted() async {
    try {
      return (await _users.lookupProfile()).profile?.firstRunCompleted ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setCompleted(bool completed) async {
    try {
      await _users.setFirstRunCompletedRemote(completed);
    } catch (_) {
      // Best effort: the device already remembers, and the flag is re-sent the
      // next time the guide settles.
    }
  }
}
