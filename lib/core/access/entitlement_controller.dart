import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/new_account_copy.dart';
import '../config/tester_config.dart';
import '../utils/app_logger.dart';
import 'access_repository.dart';
import 'access_tier.dart';
import 'package_tier.dart';
import 'paid_feature.dart';
import 'purchases_gateway.dart';

/// The one place that knows which plan the signed-in user is on.
///
/// The server decides (`get_my_access`). This object fetches the answer, keeps
/// it per account so a cold start does not flicker, refreshes it when it can
/// have changed (app foregrounded, RevenueCat reports a change, a purchase),
/// and lets the rest of the app ask `can(feature)` instead of comparing plans.
class EntitlementController extends ChangeNotifier with WidgetsBindingObserver {
  EntitlementController({
    AccessRepository? repository,
    PurchasesGateway? purchases,
    String? Function()? currentUserId,
    Stream<String?>? userChanges,
    DateTime Function()? clock,
    bool Function(String uid)? isNewAccount,
    this.graceDuration = const Duration(hours: 24),
    this.resolutionDeadline = const Duration(seconds: 6),
  }) : _repository = repository ?? AccessRepository(),
       _purchases = purchases ?? const RevenueCatGateway(),
       _currentUserId =
           currentUserId ??
           (() => Supabase.instance.client.auth.currentUser?.id),
       _userChanges =
           userChanges ??
           Supabase.instance.client.auth.onAuthStateChange.map(
             (state) => state.session?.user.id,
           ),
       _clock = clock ?? DateTime.now,
       _isNewAccount = isNewAccount ?? _createdMomentsAgo {
    WidgetsBinding.instance.addObserver(this);
    _userSubscription = _userChanges.listen((uid) {
      if (uid != _uid) unawaited(_adoptUser(uid));
    });
    _stopListeningToPurchases = _purchases.listen(() => unawaited(refresh()));
    _ready = _adoptUser(_currentUserId());
  }

  /// How long the store's word is trusted while the webhook has not yet written
  /// the plan to the database.
  final Duration graceDuration;

  /// The longest a first resolution waits for the server when nothing is
  /// remembered on this device. Past it the plan is free until the server
  /// answers, so a slow or missing network cannot hold the home screen back.
  final Duration resolutionDeadline;

  final AccessRepository _repository;
  final PurchasesGateway _purchases;
  final bool Function(String uid) _isNewAccount;

  /// An account created moments ago on this device (see [NewAccountCopy]).
  static bool _createdMomentsAgo(String uid) {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      return user != null && user.id == uid && NewAccountCopy.isNew(user);
    } catch (_) {
      return false;
    }
  }
  final String? Function() _currentUserId;
  final Stream<String?> _userChanges;
  final DateTime Function() _clock;

  StreamSubscription<String?>? _userSubscription;
  void Function()? _stopListeningToPurchases;
  Timer? _graceExpiry;
  Timer? _resolutionTimer;
  Future<void>? _inFlight;
  late final Future<void> _ready;

  String? _uid;
  int _generation = 0;
  AccessTier _serverTier = AccessTier.free;
  GraceWindow? _grace;
  bool _resolved = false;
  bool _disposed = false;

  /// What listeners were last told. A refresh that finds nothing new, which is
  /// most of them, must not rebuild every screen that watches the plan.
  (AccessTier, bool, bool)? _published;

  /// Completes once the first resolution is over: the remembered plan has been
  /// read and the server has answered, or failed to.
  @visibleForTesting
  Future<void> get ready => _ready;

  /// The plan in force: the server's, or the one the store vouches for while
  /// the server catches up after a purchase, whichever is higher.
  AccessTier get tier {
    if (TesterConfig.devForcePremium) return AccessTier.god;
    final grace = _grace;
    if (grace != null && grace.isActiveAt(_clock())) {
      return AccessTier.highest(_serverTier, grace.tier);
    }
    return _serverTier;
  }

  /// False until the plan of the current account is known: from the cache the
  /// last time, or from the server. A screen whose shape depends on the plan
  /// waits for this rather than guessing "free" and flipping a moment later.
  /// It also turns true when the server cannot be reached and nothing was
  /// remembered, in which case the plan is free.
  bool get isResolved => _resolved;

  /// The plan comes from the store, not yet from the server.
  bool get isProvisional {
    final grace = _grace;
    return grace != null &&
        grace.isActiveAt(_clock()) &&
        grace.tier.index > _serverTier.index;
  }

  bool can(PaidFeature feature) => tier.atLeast(feature.requiredTier);

  /// Asks the server for the plan. Never throws: on failure the plan already
  /// known is kept. Calls made while one is running share its result.
  Future<void> refresh() {
    final running = _inFlight;
    if (running != null) return running;
    final run = _fetchPlan();
    _inFlight = run;
    return run.whenComplete(() {
      if (identical(_inFlight, run)) _inFlight = null;
    });
  }

  /// To call right after the store confirmed a purchase or a restore.
  ///
  /// Takes the plan from the entitlements RevenueCat reports as active and
  /// holds it for [graceDuration], for this account only, so the buyer is not
  /// told "free" in the seconds before the webhook writes the subscription.
  /// Returns false when there is nothing to vouch for: no active entitlement of
  /// ours, or a store customer that is not the signed-in account.
  Future<bool> startPurchaseGrace() async {
    final generation = _generation;
    final uid = _uid;
    if (uid == null) return false;
    if (await _purchases.appUserId() != uid) return false;
    final vouched = tierOfEntitlements(await _purchases.activeEntitlementIds());
    if (vouched == null || generation != _generation) return false;

    final grace = GraceWindow(
      tier: vouched,
      until: _clock().add(graceDuration),
    );
    _grace = grace;
    _scheduleGraceExpiry();
    _publish();
    await _repository.writeGrace(uid, grace);
    return true;
  }

  Future<void> _fetchPlan() async {
    final generation = _generation;
    final uid = _uid;
    if (uid == null) return;
    AccessSnapshot? snapshot;
    try {
      snapshot = await _repository.fetch();
    } catch (error) {
      AppLogger.error('reading the plan', error);
    }
    // The account changed while the request was out: its answer is not ours.
    if (generation != _generation) return;

    if (snapshot != null) {
      _serverTier = snapshot.tier;
      final grace = _grace;
      if (grace != null && snapshot.tier.atLeast(grace.tier)) {
        _grace = null;
        _graceExpiry?.cancel();
        unawaited(_repository.writeGrace(uid, null));
      }
    }
    _resolutionTimer?.cancel();
    _resolved = true;
    _publish();
    if (snapshot != null) await _repository.cacheTier(uid, snapshot.tier);
  }

  /// A new account (or none) is now signed in. Nothing of the previous one's
  /// plan survives: back to free, then whatever this account last had on this
  /// device, then the server.
  Future<void> _adoptUser(String? uid) async {
    final generation = ++_generation;
    _uid = uid;
    _serverTier = AccessTier.free;
    _grace = null;
    _graceExpiry?.cancel();
    _resolutionTimer?.cancel();
    _inFlight = null;
    _resolved = uid == null;
    _publish();
    if (uid == null) return;

    final remembered = await _repository.readCachedTier(uid);
    final grace = await _repository.readGrace(uid);
    if (generation != _generation) return;

    if (remembered != null) {
      _serverTier = remembered;
      _resolved = true;
    } else if (_isNewAccount(uid)) {
      // An account created moments ago has bought nothing yet: it is free until
      // the server says otherwise, and its home opens at once (L39).
      _resolved = true;
    }
    if (grace != null && grace.isActiveAt(_clock())) {
      _grace = grace;
      _scheduleGraceExpiry();
    }
    _publish();
    if (!_resolved) _armResolutionDeadline(generation);
    await refresh();
  }

  /// With nothing remembered, the first answer may never come: a request that
  /// hangs is neither a success nor a failure. Past the deadline the plan is
  /// resolved as free, and [_fetchPlan] corrects it when the server answers.
  void _armResolutionDeadline(int generation) {
    _resolutionTimer = Timer(resolutionDeadline, () {
      if (generation != _generation || _resolved) return;
      _resolved = true;
      _publish();
    });
  }

  /// The grace has no event of its own when it runs out: schedule one, so a
  /// screen showing the provisional plan is told to look again.
  void _scheduleGraceExpiry() {
    _graceExpiry?.cancel();
    final grace = _grace;
    if (grace == null) return;
    _graceExpiry = Timer(grace.until.difference(_clock()), _publish);
  }

  void _publish() {
    if (_disposed) return;
    final current = (tier, _resolved, isProvisional);
    if (current == _published) return;
    _published = current;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _userSubscription?.cancel();
    _stopListeningToPurchases?.call();
    _graceExpiry?.cancel();
    _resolutionTimer?.cancel();
    super.dispose();
  }
}
