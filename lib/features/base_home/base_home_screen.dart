import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../components/ambient_backdrop.dart';
import '../../components/offline_banner.dart';
import '../../components/skeleton.dart';
import '../../core/access/access_tier.dart';
import '../../core/access/entitlement_controller.dart';
import '../../core/access/paid_feature.dart';
import '../../core/access/paywall_launcher.dart';
import '../../core/app_events.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/app_logger.dart';
import '../ceo_mode/widgets/blackout_hero_card.dart';
import '../first_run/first_run_models.dart';
import '../first_run/widgets/first_run_beacon.dart';
import '../home/widgets/side_menu.dart';
import '../screen_time_manager/screen_time_hub.dart';
import '../screen_time_manager/screen_time_hub_source.dart';
import 'base_home_top_bar.dart';

/// Opens the paywall, preselecting the plan that unlocks [feature].
typedef PaywallOpener =
    Future<void> Function(BuildContext context, {PaidFeature? feature});

/// The home of a Free or Pro user: the Screen Time block, today and the rank,
/// and Blackout filling the rest, all on one screen that does not scroll.
///
/// What does not fit here lives in the side menu, which opens from the top bar.
///
/// God lands on the Control Center instead; `HomeEntry` picks between the two,
/// live, as the plan changes.
class BaseHomeScreen extends StatefulWidget {
  const BaseHomeScreen({
    super.key,
    this.hubSource,
    this.loadWinStreak,
    this.openPaywall = showPaywall,
  });

  /// Where the hub reads its numbers. The repositories unless a test says
  /// otherwise.
  final ScreenTimeHubSource? hubSource;

  /// The current win streak. The repository unless a test says otherwise.
  final Future<int> Function()? loadWinStreak;

  final PaywallOpener openPaywall;

  @override
  State<BaseHomeScreen> createState() => _BaseHomeScreenState();
}

class _BaseHomeScreenState extends State<BaseHomeScreen> {
  late final UserRepository _users = UserRepository();

  /// Null until the first read: the pill shows a bone, not a zero.
  int? _winStreak;

  @override
  void initState() {
    super.initState();
    // The streak the device holds is on the first frame (L39); the read below
    // only brings it up to date.
    if (widget.loadWinStreak == null) {
      final held = _users.peekWinStreak();
      if (held != null) _winStreak = held.streak?.currentStreak ?? 0;
    }
    unawaited(_refreshWinStreak());
    // A finished Blackout session moves the streak, and the session screen is
    // pushed over this one: it is still mounted when the user comes back.
    appDataChanged.addListener(_onDataChanged);
  }

  @override
  void dispose() {
    appDataChanged.removeListener(_onDataChanged);
    super.dispose();
  }

  void _onDataChanged() => unawaited(_refreshWinStreak());

  Future<int> _readWinStreak() async =>
      (await _users.getWinStreak())?.currentStreak ?? 0;

  Future<void> _refreshWinStreak() async {
    try {
      final streak = await (widget.loadWinStreak ?? _readWinStreak)();
      if (!mounted) return;
      setState(() => _winStreak = streak);
    } catch (error) {
      AppLogger.warning('Could not read the win streak for the home. $error');
      if (mounted && _winStreak == null) setState(() => _winStreak = 0);
    }
  }

  /// Opens a route picked in the side menu.
  void _open(String route) {
    context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    context.watch<LanguageProvider>().languageCode;
    final tier = context.select<EntitlementController, AccessTier>(
      (access) => access.tier,
    );

    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: AmbientBackdrop(
        // One light for the whole home: the hub's bones join it.
        child: Skeleton(
          active: _winStreak == null,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                  child: BaseHomeTopBar(
                    tier: tier,
                    winStreak: _winStreak,
                    onOpenMenu: () => unawaited(
                      showSideMenu(
                        context,
                        entries: sideMenuEntriesFor(tier),
                        onOpen: _open,
                      ),
                    ),
                    onOpenPlan: () => widget.openPaywall(
                      context,
                      feature: upgradeFeatureFor(tier),
                    ),
                    onOpenStreak: () => context.push('/win-streak'),
                  ),
                ),
                const OfflineBanner(),
                // The hub takes the height its content needs, and Blackout takes
                // what is left. Sized to its content, the hub's own spacer has
                // nothing to fill, so no hole opens between the rank and the card.
                IntrinsicHeight(
                  child: ScreenTimeHub(
                    layout: ScreenTimeHubLayout.oneScreen,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    source: widget.hubSource,
                  ),
                ),
                // Blackout is the other half of the app, and the hero of this
                // screen: it takes the rest of the one screen, in reach of the
                // thumb.
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                    child: FirstRunBeacon(
                      // The guide's Blackout target, as on the Control Center:
                      // opening Blackout and running a session start from the same
                      // tap.
                      steps: const {
                        FirstRunStep.openBlackout,
                        FirstRunStep.blackoutSession,
                      },
                      radius: blackoutHeroRadius,
                      child: BlackoutHeroCard(openPaywall: widget.openPaywall),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
