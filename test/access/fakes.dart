import 'dart:async';

import 'package:ceo_os/core/access/access_repository.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/entitlement_controller.dart';
import 'package:ceo_os/core/access/purchases_gateway.dart';

/// The server and the device's memory, in memory.
class FakeAccessRepository extends AccessRepository {
  /// What `get_my_access` answers, per user: the RPC reads the session, so the
  /// answer follows whoever is signed in.
  final Map<String, AccessTier> serverTierOf = {};

  /// Replaces the answer when set: a held request, or a failure.
  Future<AccessSnapshot> Function(String? uid)? onFetch;

  final Map<String, AccessTier> cache = {};
  final Map<String, GraceWindow> graces = {};

  String? signedInAs;
  int fetches = 0;

  @override
  Future<AccessSnapshot> fetch() {
    fetches++;
    final uid = signedInAs;
    final custom = onFetch;
    if (custom != null) return custom(uid);
    return Future.value(
      AccessSnapshot(tier: serverTierOf[uid] ?? AccessTier.free),
    );
  }

  @override
  Future<AccessTier?> readCachedTier(String uid) async => cache[uid];

  @override
  Future<void> cacheTier(String uid, AccessTier tier) async =>
      cache[uid] = tier;

  @override
  Future<GraceWindow?> readGrace(String uid) async => graces[uid];

  @override
  Future<void> writeGrace(String uid, GraceWindow? grace) async {
    if (grace == null) {
      graces.remove(uid);
    } else {
      graces[uid] = grace;
    }
  }
}

/// RevenueCat, reduced to what the plan system asks of it.
class FakePurchases implements PurchasesGateway {
  Set<String> active = {};
  String? customerId;
  final List<void Function()> _listeners = [];

  /// RevenueCat reports a change in the customer's info.
  void emitChange() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  Future<Set<String>> activeEntitlementIds() async => active;

  @override
  Future<String?> appUserId() async => customerId;

  @override
  void Function() listen(void Function() onChanged) {
    _listeners.add(onChanged);
    return () => _listeners.remove(onChanged);
  }
}

/// A controller wired to fakes, with a clock the test moves by hand.
class AccessHarness {
  /// [seed] runs before the controller is built, to set up what the device
  /// remembers from the last run.
  AccessHarness({
    String? signedInAs = 'user-a',
    void Function(FakeAccessRepository repository)? seed,
  }) {
    uid = signedInAs;
    repository.signedInAs = signedInAs;
    seed?.call(repository);
    purchases.customerId = signedInAs;
    controller = EntitlementController(
      repository: repository,
      purchases: purchases,
      currentUserId: () => uid,
      userChanges: _users.stream,
      clock: () => now,
    );
  }

  final repository = FakeAccessRepository();
  final purchases = FakePurchases();
  final StreamController<String?> _users =
      StreamController<String?>.broadcast();
  late final EntitlementController controller;

  String? uid;
  DateTime now = DateTime.utc(2026, 10, 10, 12);

  /// The signed-in account changes (sign-in, sign-out or switch).
  Future<void> signInAs(String? next) async {
    uid = next;
    repository.signedInAs = next;
    purchases.customerId = next;
    _users.add(next);
    // Let the controller finish adopting the account.
    await pump();
  }

  /// Lets every pending microtask and async hop of the controller settle.
  Future<void> pump() => Future<void>.delayed(Duration.zero);

  Future<void> dispose() async {
    controller.dispose();
    await _users.close();
  }
}
