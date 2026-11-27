import 'dart:async';

import 'package:ceo_os/core/access/access_repository.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/paid_feature.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AccessHarness harness;

  AccessHarness start({String? signedInAs = 'user-a'}) {
    harness = AccessHarness(signedInAs: signedInAs);
    addTearDown(harness.dispose);
    return harness;
  }

  group('reading the plan', () {
    test(
      'is free and unresolved until the plan is known, then follows the server',
      () async {
        start().repository.serverTierOf['user-a'] = AccessTier.pro;

        expect(harness.controller.tier, AccessTier.free);
        expect(harness.controller.isResolved, isFalse);

        await harness.controller.ready;

        expect(harness.controller.tier, AccessTier.pro);
        expect(harness.controller.isResolved, isTrue);
        expect(harness.repository.cache['user-a'], AccessTier.pro);
      },
    );

    test(
      'a cold start shows the remembered plan while the server is still answering',
      () async {
        final held = Completer<AccessSnapshot>();
        harness = AccessHarness(
          seed: (repository) {
            repository.cache['user-a'] = AccessTier.god;
            repository.onFetch = (_) => held.future;
          },
        );
        addTearDown(harness.dispose);
        await harness.pump();

        expect(
          harness.controller.tier,
          AccessTier.god,
          reason: 'no flicker to free',
        );
        expect(harness.controller.isResolved, isTrue);

        held.complete(const AccessSnapshot(tier: AccessTier.pro));
        await harness.controller.ready;
        expect(
          harness.controller.tier,
          AccessTier.pro,
          reason: 'the server has the last word',
        );
      },
    );

    test('a failed read keeps the plan already known', () async {
      start().repository.serverTierOf['user-a'] = AccessTier.god;
      await harness.controller.ready;

      harness.repository.onFetch = (_) async => throw Exception('offline');
      await harness.controller.refresh();

      expect(harness.controller.tier, AccessTier.god);
    });

    test(
      'with nothing remembered and no server, the plan is free and the question is closed',
      () async {
        start();
        harness.repository.onFetch = (_) async => throw Exception('offline');
        await harness.controller.ready;

        expect(harness.controller.tier, AccessTier.free);
        expect(harness.controller.isResolved, isTrue);
      },
    );

    test('the plan follows the server when it changes', () async {
      start().repository.serverTierOf['user-a'] = AccessTier.god;
      await harness.controller.ready;

      harness.repository.serverTierOf['user-a'] = AccessTier.free;
      await harness.controller.refresh();

      expect(harness.controller.tier, AccessTier.free);
    });

    test('simultaneous refreshes share one request', () async {
      start();
      await harness.controller.ready;
      final before = harness.repository.fetches;

      await Future.wait([
        harness.controller.refresh(),
        harness.controller.refresh(),
        harness.controller.refresh(),
      ]);

      expect(harness.repository.fetches - before, 1);
    });

    test('listeners are told when something changed, and only then', () async {
      start().repository.serverTierOf['user-a'] = AccessTier.pro;
      var told = 0;
      harness.controller.addListener(() => told++);

      await harness.controller.ready;
      expect(told, greaterThan(0), reason: 'the plan arrived');

      told = 0;
      await harness.controller.refresh();
      await harness.controller.refresh();
      expect(told, 0, reason: 'the same answer again changes nothing');

      harness.repository.serverTierOf['user-a'] = AccessTier.god;
      await harness.controller.refresh();
      expect(told, 1);
    });

    test(
      'coming back to the app, and a RevenueCat change, both ask again',
      () async {
        start();
        await harness.controller.ready;

        var before = harness.repository.fetches;
        harness.controller.didChangeAppLifecycleState(
          AppLifecycleState.resumed,
        );
        await harness.pump();
        expect(harness.repository.fetches - before, 1, reason: 'resumed');

        harness.controller.didChangeAppLifecycleState(AppLifecycleState.paused);
        await harness.pump();
        expect(
          harness.repository.fetches - before,
          1,
          reason: 'paused asks nothing',
        );

        before = harness.repository.fetches;
        harness.purchases.emitChange();
        await harness.pump();
        expect(
          harness.repository.fetches - before,
          1,
          reason: 'RevenueCat change',
        );
      },
    );
  });

  group('the plan is per account', () {
    test('switching user does not carry the plan over', () async {
      start().repository.serverTierOf['user-a'] = AccessTier.god;
      await harness.controller.ready;
      expect(harness.controller.tier, AccessTier.god);

      harness.repository.serverTierOf['user-b'] = AccessTier.free;
      await harness.signInAs('user-b');

      expect(harness.controller.tier, AccessTier.free);
      expect(harness.repository.cache['user-b'], AccessTier.free);
    });

    test(
      'the new account starts from free, not from the previous plan, while its own answer is out',
      () async {
        start().repository.serverTierOf['user-a'] = AccessTier.god;
        await harness.controller.ready;

        final held = Completer<AccessSnapshot>();
        harness.repository.onFetch = (_) => held.future;
        await harness.signInAs('user-b');

        expect(harness.controller.tier, AccessTier.free);
        expect(harness.controller.isResolved, isFalse);

        held.complete(const AccessSnapshot(tier: AccessTier.pro));
        await harness.pump();
        expect(harness.controller.tier, AccessTier.pro);
      },
    );

    test('each account reads its own remembered plan', () async {
      start();
      harness.repository.cache['user-a'] = AccessTier.god;
      harness.repository.cache['user-b'] = AccessTier.pro;
      harness.repository.onFetch = (_) => Completer<AccessSnapshot>().future;

      await harness.signInAs('user-b');
      expect(harness.controller.tier, AccessTier.pro);

      await harness.signInAs('user-a');
      expect(harness.controller.tier, AccessTier.god);

      await harness.signInAs('user-c');
      expect(
        harness.controller.tier,
        AccessTier.free,
        reason: 'nothing remembered',
      );
    });

    test(
      'an answer for the previous account arriving late is ignored',
      () async {
        start().repository.serverTierOf['user-a'] = AccessTier.free;
        await harness.controller.ready;

        final lateForA = Completer<AccessSnapshot>();
        harness.repository.onFetch = (_) => lateForA.future;
        final slow = harness.controller.refresh();

        harness.repository.onFetch = null;
        harness.repository.serverTierOf['user-b'] = AccessTier.free;
        await harness.signInAs('user-b');

        lateForA.complete(const AccessSnapshot(tier: AccessTier.god));
        await slow;
        await harness.pump();

        expect(harness.controller.tier, AccessTier.free);
      },
    );

    test('signing out leaves the free plan, resolved', () async {
      start().repository.serverTierOf['user-a'] = AccessTier.god;
      await harness.controller.ready;

      final fetchesBefore = harness.repository.fetches;
      await harness.signInAs(null);

      expect(harness.controller.tier, AccessTier.free);
      expect(harness.controller.isResolved, isTrue);
      expect(
        harness.repository.fetches,
        fetchesBefore,
        reason: 'nobody to ask for',
      );
    });
  });

  group('just after a purchase', () {
    test(
      'the store\'s entitlement gives the plan while the server has not caught up',
      () async {
        start().repository.serverTierOf['user-a'] = AccessTier.free;
        await harness.controller.ready;

        harness.purchases.active = {'premium', 'pro'};
        final vouched = await harness.controller.startPurchaseGrace();

        expect(vouched, isTrue);
        expect(harness.controller.tier, AccessTier.god);
        expect(harness.controller.isProvisional, isTrue);
        expect(harness.controller.can(PaidFeature.dashboard), isTrue);

        await harness.controller.refresh();
        expect(
          harness.controller.tier,
          AccessTier.god,
          reason: 'the server is still behind',
        );
      },
    );

    test('a Pro entitlement alone gives Pro, not God', () async {
      start();
      await harness.controller.ready;

      harness.purchases.active = {'pro'};
      await harness.controller.startPurchaseGrace();

      expect(harness.controller.tier, AccessTier.pro);
      expect(harness.controller.can(PaidFeature.advancedStats), isTrue);
      expect(harness.controller.can(PaidFeature.habits), isFalse);
    });

    test(
      'once the grace has run out, the server\'s plan is the plan',
      () async {
        start().repository.serverTierOf['user-a'] = AccessTier.free;
        await harness.controller.ready;
        harness.purchases.active = {'premium'};
        await harness.controller.startPurchaseGrace();
        expect(harness.controller.tier, AccessTier.god);

        harness.now = harness.now
            .add(harness.controller.graceDuration)
            .add(const Duration(seconds: 1));

        expect(harness.controller.tier, AccessTier.free);
        expect(harness.controller.isProvisional, isFalse);
      },
    );

    test(
      'the grace ends as soon as the server agrees, so a later downgrade applies at once',
      () async {
        start().repository.serverTierOf['user-a'] = AccessTier.free;
        await harness.controller.ready;
        harness.purchases.active = {'premium'};
        await harness.controller.startPurchaseGrace();

        harness.repository.serverTierOf['user-a'] = AccessTier.god;
        await harness.controller.refresh();
        expect(harness.controller.isProvisional, isFalse);
        expect(harness.repository.graces, isEmpty);

        harness.repository.serverTierOf['user-a'] = AccessTier.free;
        await harness.controller.refresh();
        expect(harness.controller.tier, AccessTier.free);
      },
    );

    test(
      'with no entitlement of ours active there is nothing to vouch for',
      () async {
        start();
        await harness.controller.ready;

        harness.purchases.active = {'some_other_entitlement'};
        expect(await harness.controller.startPurchaseGrace(), isFalse);

        harness.purchases.active = {};
        expect(await harness.controller.startPurchaseGrace(), isFalse);
        expect(harness.controller.tier, AccessTier.free);
      },
    );

    test(
      'a store customer who is not the signed-in account vouches for nothing',
      () async {
        start();
        await harness.controller.ready;

        harness.purchases.customerId = 'someone-else';
        harness.purchases.active = {'premium'};

        expect(await harness.controller.startPurchaseGrace(), isFalse);
        expect(harness.controller.tier, AccessTier.free);
      },
    );

    test(
      'the grace belongs to the account that bought, not to the next one',
      () async {
        start().repository.serverTierOf['user-a'] = AccessTier.free;
        await harness.controller.ready;
        harness.purchases.active = {'premium'};
        await harness.controller.startPurchaseGrace();
        expect(harness.controller.tier, AccessTier.god);

        await harness.signInAs('user-b');
        expect(harness.controller.tier, AccessTier.free);
        expect(harness.controller.isProvisional, isFalse);

        // Back on the buyer's account, inside the window: it is still theirs.
        await harness.signInAs('user-a');
        expect(harness.controller.tier, AccessTier.god);
      },
    );

    test(
      'a grace that ran out while the app was closed is not revived',
      () async {
        start();
        await harness.controller.ready;
        harness.repository.graces['user-a'] = GraceWindow(
          tier: AccessTier.god,
          until: harness.now.subtract(const Duration(hours: 1)),
        );

        await harness.signInAs('user-b');
        await harness.signInAs('user-a');

        expect(harness.controller.tier, AccessTier.free);
      },
    );
  });
}
