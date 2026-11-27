import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../components/ambient_backdrop.dart';
import '../../components/skeleton.dart';
import '../../core/access/access_tier.dart';
import '../../core/access/entitlement_controller.dart';
import '../../core/theme/app_colors.dart';
import '../base_home/base_home_screen.dart';
import 'home_screen.dart';

/// What `/home` shows: the Control Center for God, the base home for everyone
/// else.
///
/// It watches the plan, so the shape follows it live — a purchase, an
/// expiration, a restore — without a navigation and without a restart. Until
/// the plan of the signed-in account is known it shows neither: guessing "free"
/// and flipping a moment later is how a paying user used to see the wrong app
/// flash by.
class HomeEntry extends StatelessWidget {
  const HomeEntry({
    super.key,
    this.controlCenter = const HomeScreen(),
    this.baseHome = const BaseHomeScreen(),
  });

  /// What God lands on.
  final Widget controlCenter;

  /// What Free and Pro land on.
  final Widget baseHome;

  @override
  Widget build(BuildContext context) {
    final (:tier, :isResolved) = context
        .select<EntitlementController, ({AccessTier tier, bool isResolved})>(
          (access) => (tier: access.tier, isResolved: access.isResolved),
        );

    if (!isResolved) return const _PlanLoading();
    return tier == AccessTier.god ? controlCenter : baseHome;
  }
}

/// The instants before the plan is known (up to a few seconds on the first
/// launch of an account): the app's own backdrop and the one thing both homes
/// share, the ends of their top bar, as bones. Nothing that says which home is
/// coming.
class _PlanLoading extends StatelessWidget {
  const _PlanLoading();

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      key: const Key('home-entry-loading'),
      backgroundColor: AppColors.background,
      child: const AmbientBackdrop(
        child: Skeleton(
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                // The bars' own padding on both homes.
                padding: EdgeInsets.fromLTRB(20, 18, 20, 14),
                child: Row(
                  children: [
                    Bone.circle(size: 44),
                    Spacer(),
                    Bone(width: 58, height: 44, radius: 18),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
