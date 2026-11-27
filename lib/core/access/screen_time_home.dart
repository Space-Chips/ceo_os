import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'access_tier.dart';
import 'entitlement_controller.dart';

/// Back from the Screen Time pages, to the screen where Screen Time lives for
/// the plan on this account.
///
/// Free and Pro: the Screen Time mini-app is the home itself, so this is /home.
/// God: the Control Center is the home and the mini-app sits under it.
void goToScreenTimeHome(BuildContext context) {
  final tier = context.read<EntitlementController>().tier;
  context.go(tier == AccessTier.god ? '/screen-time-manager' : '/home');
}
