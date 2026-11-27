import 'package:ceo_os/core/services/user_scoped_prefs.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_store.dart';
import 'package:ceo_os/features/first_run/first_run_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Onboarding builds the control centre before the account exists.
///
/// Everything the user designs is therefore written under the `guest` scope by
/// somebody who does not exist yet. Two moments decide what becomes of it, and
/// they must not be confused: signing *up* means that work is theirs, signing
/// *in* to an account they already have means their account wins and the draft
/// goes. Getting the first one wrong throws away the user's work at the exact
/// point they committed to the product.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const slots = 'control_center.slot_items.v1';
  const completed = 'control_center.setup_completed.v1';

  Future<SharedPreferences> guestBuiltSomething() async {
    SharedPreferences.setMockInitialValues({
      '$slots::${UserScopedPrefs.guestId}': ['module_habits', '', '', ''],
      '$completed::${UserScopedPrefs.guestId}': true,
    });
    return SharedPreferences.getInstance();
  }

  test('signing up hands the guest\'s work to the new account', () async {
    final prefs = await guestBuiltSomething();
    final account = await UserScopedPrefs.open(prefs: prefs, userId: 'user-1');

    await account.adoptGuest(ControlCenterSetupStore.scopedKeys);

    expect(account.getStringList(slots), ['module_habits', '', '', '']);
    expect(account.getBool(completed), isTrue);
  });

  test('the guest scope is emptied once adopted', () async {
    final prefs = await guestBuiltSomething();
    final account = await UserScopedPrefs.open(prefs: prefs, userId: 'user-1');

    await account.adoptGuest(ControlCenterSetupStore.scopedKeys);

    // Otherwise the next person to sign up on this device inherits a
    // stranger's control centre.
    expect(prefs.get('$slots::${UserScopedPrefs.guestId}'), isNull);
    expect(prefs.get('$completed::${UserScopedPrefs.guestId}'), isNull);
  });

  test('an account that is already configured is not overwritten', () async {
    final prefs = await guestBuiltSomething();
    await prefs.setStringList(slots, const []);
    final account = await UserScopedPrefs.open(prefs: prefs, userId: 'user-1');
    await account.setStringList(slots, const ['module_todo', '', '', '']);

    await account.adoptGuest(ControlCenterSetupStore.scopedKeys);

    // Configured on another device, and that is the authoritative answer — a
    // guest draft made here must not undo it.
    expect(account.getStringList(slots), ['module_todo', '', '', '']);
  });

  test('adoption never runs for a guest', () async {
    final prefs = await guestBuiltSomething();
    final stillGuest = await UserScopedPrefs.open(
      prefs: prefs,
      userId: UserScopedPrefs.guestId,
    );

    await stillGuest.adoptGuest(ControlCenterSetupStore.scopedKeys);

    // Nothing consumed: the values are still there for the account that is
    // about to be created.
    expect(prefs.get('$slots::${UserScopedPrefs.guestId}'), isNotNull);
  });

  test('signing into an existing account discards the draft', () async {
    final prefs = await guestBuiltSomething();

    await UserScopedPrefs.discardGuest(
      ControlCenterSetupStore.scopedKeys,
      prefs: prefs,
    );

    expect(prefs.get('$slots::${UserScopedPrefs.guestId}'), isNull);
    expect(prefs.get('$completed::${UserScopedPrefs.guestId}'), isNull);
  });

  test('the guide travels with the configuration', () async {
    // Onboarding arms the guide on the way out of setup, which now happens
    // before the account exists. Left behind, the new account would land on
    // its menu with no checklist at all.
    SharedPreferences.setMockInitialValues({
      'first_run_armed::${UserScopedPrefs.guestId}': true,
      '$completed::${UserScopedPrefs.guestId}': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final account = await UserScopedPrefs.open(prefs: prefs, userId: 'user-1');

    await account.adoptGuest([
      ...ControlCenterSetupStore.scopedKeys,
      ...FirstRunStore.scopedKeys,
    ]);

    expect(account.getBool('first_run_armed'), isTrue);
    expect(prefs.get('first_run_armed::${UserScopedPrefs.guestId}'), isNull);
  });

  test('signing in throws the armed guide away with the draft', () async {
    // The other half. Someone who abandons onboarding to sign into an account
    // they already have must not be greeted by a checklist for a setup they
    // never finished and no longer own.
    SharedPreferences.setMockInitialValues({
      'first_run_armed::${UserScopedPrefs.guestId}': true,
    });
    final prefs = await SharedPreferences.getInstance();

    await UserScopedPrefs.discardGuest([
      ...ControlCenterSetupStore.scopedKeys,
      ...FirstRunStore.scopedKeys,
    ], prefs: prefs);

    expect(prefs.get('first_run_armed::${UserScopedPrefs.guestId}'), isNull);
  });

  test('the key list covers everything the store writes', () {
    // A key the store owns but this list forgets is a setting that quietly
    // fails to follow the user into their account.
    expect(
      ControlCenterSetupStore.scopedKeys,
      contains(ControlCenterSetupStore.keyCompleted),
    );
    expect(ControlCenterSetupStore.scopedKeys, hasLength(4));
  });
}
