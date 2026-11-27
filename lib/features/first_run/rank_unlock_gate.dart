import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../components/narrator_language_toggle.dart';
import '../../core/app_events.dart';
import '../../core/models/user_models.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/widgets/rank_art.dart';
import 'widgets/rank_unlock_overlay.dart';

/// Owns one rule: **every rank the user reaches gets opened.**
///
/// Not "Bronze after the first session" any more. That was the first case, and
/// hard-coding it meant the second rank arrived with no ceremony at all — and
/// worse, that the pack celebrated a rank the server had not actually granted.
/// So the gate watches the real rank instead: whenever it is higher than the
/// last one celebrated, a pack for *that* rank is offered.
///
/// Consequences worth stating, because they are the point:
///  * The rank shown is the one the profile holds. The animation cannot lie.
///  * Bronze still lands on the first completed session — that is now a
///    property of when the server grants it, not of this widget.
///  * A user who somehow jumps two ranks sees the higher one, once.
class RankUnlockGate extends StatefulWidget {
  /// How the current rank is read. Overridden in tests only — the gate's whole
  /// job is a decision about *when* to celebrate, and that decision was
  /// untestable while it built its own repository.
  final Future<UserRank?> Function()? readRank;

  const RankUnlockGate({super.key, this.readRank});

  /// Highest rank level already celebrated. Written when the pack is opened.
  static const String prefKey = 'rank_celebrated_level';

  /// True while a rank pack is on screen.
  ///
  /// The first completed Blackout session is both what unlocks Bronze and what
  /// earns the rating prompt, so without this the store sheet would land on top
  /// of the unlock animation every time. Anything that wants to wait its turn
  /// watches this — same contract as
  /// `PremiumOnboardingPromptService.isShowing`.
  static final ValueNotifier<bool> isCelebrating = ValueNotifier<bool>(false);

  /// The pre-grouping key, kept only so users who opened the Bronze pack under
  /// the old build are not shown it a second time.
  static const String legacyBronzeKey = 'rank_bronze_pack_opened';

  @override
  State<RankUnlockGate> createState() => _RankUnlockGateState();
}

class _RankUnlockGateState extends State<RankUnlockGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  late final Future<UserRank?> Function() _readRank =
      widget.readRank ?? UserRepository().getUserRank;

  /// Null until the flag has been read. Nothing is shown before that: guessing
  /// would replay a pack on every cold start.
  int? _celebratedLevel;

  /// The rank whose pack is on screen, if any.
  String? _showing;
  int? _showingLevel;

  /// Single writer for [_showing], so the public flag can never drift from the
  /// three places that open and close a pack. Call inside `setState`.
  void _setShowing(String? name, int? level) {
    _showing = name;
    _showingLevel = level;
    RankUnlockGate.isCelebrating.value = name != null;
  }

  bool _checking = false;

  /// A signal arrived while a check was in flight.
  ///
  /// This is the whole reason the Bronze pack could go missing after the first
  /// Blackout. The moment a session is recorded is *exactly* when the gate is
  /// most likely to be mid-check — the app has just come back, boot fires one
  /// read, and the session close fires another a beat later. The second one
  /// used to be dropped, and the first had started before the session existed,
  /// so it answered "no rank yet". Nothing looked again, and the one moment
  /// the whole guide builds towards was silently lost.
  bool _again = false;

  bool _wired = false;

  GoRouteInformationProvider? _routes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_wired) return;
    _wired = true;
    // A completed session announces itself, so no polling. The route listener
    // catches a rank granted while the app was away.
    appDataChanged.addListener(_signal);
    onboardingReset.addListener(_forget);
    _routes = GoRouter.of(context).routeInformationProvider
      ..addListener(_signal);
    unawaited(_boot());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A Blackout ends while the user is looking at something else — that is
    // what a Blackout is. Coming back is therefore a normal way to arrive at a
    // rank that was granted with nobody watching.
    if (state == AppLifecycleState.resumed) _signal();
  }

  @override
  void dispose() {
    appDataChanged.removeListener(_signal);
    onboardingReset.removeListener(_forget);
    _routes?.removeListener(_signal);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Forgets which packs have been opened, so every rank the user holds is
  /// celebrated again from Bronze up.
  ///
  /// Clearing the stored flag is not enough on its own: this widget is mounted
  /// for the life of the app shell and keeps the last read in memory, so
  /// wiping prefs behind its back would change nothing until the next launch.
  void _forget() {
    unawaited(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(RankUnlockGate.prefKey);
      await prefs.remove(RankUnlockGate.legacyBronzeKey);
      if (!mounted) return;
      setState(() {
        _celebratedLevel = 0;
        _setShowing(null, null);
      });
      _signal();
    }());
  }

  /// Something happened that might have changed the rank.
  ///
  /// Never drops the news: a signal landing mid-check is remembered and
  /// re-read once the current one is done.
  void _signal() {
    if (_checking) {
      _again = true;
      return;
    }
    unawaited(_check());
  }

  Future<void> _boot() async {
    final prefs = await SharedPreferences.getInstance();
    var level = prefs.getInt(RankUnlockGate.prefKey);
    // Migrate the one-off Bronze flag: whoever opened that pack is at level 1.
    if (level == null &&
        (prefs.getBool(RankUnlockGate.legacyBronzeKey) ?? false)) {
      level = 1;
      await prefs.setInt(RankUnlockGate.prefKey, 1);
    }
    if (!mounted) return;
    setState(() => _celebratedLevel = level ?? 0);
    _signal();
  }

  /// Re-reads the rank. Guarded against overlapping runs: the notifier and the
  /// router can both fire in the same frame.
  Future<void> _check() async {
    if (_celebratedLevel == null || _showing != null || _checking) return;
    _checking = true;
    try {
      final rank = await _readRank();
      final level = rank?.rankLevel ?? 0;
      final name = rank?.rankName;
      if (!mounted || name == null || level <= _celebratedLevel!) return;
      setState(() => _setShowing(name, level));
    } catch (_) {
      // A failed read leaves the pack unopened — it is offered again on the
      // next signal. Showing one on a failure would celebrate nothing.
    } finally {
      _checking = false;
      if (_again && mounted) {
        _again = false;
        unawaited(_check());
      }
    }
  }

  Future<void> _opened() async {
    final level = _showingLevel ?? 1;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(RankUnlockGate.prefKey, level);
    if (!mounted) return;
    setState(() {
      _celebratedLevel = level;
      _setShowing(null, null);
    });
    // A user can cross two ranks between two launches; look again.
    _signal();
  }

  // watch, not read: the overlay now carries the language toggle, so a switch
  // has to rebuild the host that feeds it `isFr` — otherwise the toggle would
  // change the stored language and nothing on screen.
  bool get _isFr => NarratorLanguageToggle.watch(context);

  @override
  Widget build(BuildContext context) {
    final showing = _showing;
    if (showing == null) return const SizedBox.shrink();
    return RankUnlockOverlay(
      // Keyed by rank so a second pack rebuilds from scratch rather than
      // reusing the first one's finished controllers.
      key: ValueKey('rank-pack-${RankArt.canonicalKey(showing)}'),
      isFr: _isFr,
      rankName: showing,
      onDone: () => unawaited(_opened()),
    );
  }
}
