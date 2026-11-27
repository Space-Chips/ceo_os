import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../access/entitlement_controller.dart';
import '../access/paid_feature.dart';
import '../access/paywall_launcher.dart';
import '../providers/auth_provider.dart';
import '../providers/ceo_mode_provider.dart';
import '../config/apple_review_compliance.dart';
import '../config/debug_tools.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../../features/auth/pending_signup_store.dart';
import '../../features/auth/signup_code_screen.dart';
import '../../features/auth/login_screen.dart';
import '../../features/auth/signup_screen.dart';
import '../../features/tasks/tasks_screen.dart';
import '../../features/habits/habits_screen.dart';
import '../../features/ceo_mode/ceo_mode_screen.dart';
import '../../features/calendar/calendar_screen.dart';
import '../../features/control_center_setup/control_center_setup_screen.dart';
import '../../features/first_run/first_run_page.dart';
import '../../features/first_run/rank_unlock_gate.dart';
import '../../features/home/home_entry.dart';
import '../../features/home/home_landing_duties.dart';
import '../../features/debug/database_debug_screen.dart';
import '../../features/debug/theme_preview_screen.dart';
import '../../features/debug/notifications_debug_screen.dart';
import '../../features/debug/widget_gallery_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/leaderboard/leaderboard_screen.dart';
import '../../features/rank/rank_screen.dart';
import '../../features/legacy/notes_screen.dart';
import '../../features/legacy/win_streak_screen.dart';
import '../../features/legacy/screen_time_screen.dart';
import '../../features/widget_configuration/widget_configuration_screen.dart';
import '../../features/premium/upgrade_screen.dart';
import '../../features/screen_time_manager/screen_time_manager_screen.dart';
import '../../features/screen_time_manager/blocking_screen.dart';
import '../../features/legacy/event_types_screen.dart';
import '../../features/setup/setup_flow_screen.dart';
import '../../features/insights/ui/insights_screen.dart';

/// The God-only routes and the feature each one stands for. Whatever leads
/// here (a link, a deep link, a notification, a widget) without the plan goes
/// to /home with the paywall open on that feature. This is the one table.
const Map<String, PaidFeature> requiredFeatureForPath = {
  '/tasks': PaidFeature.tasks,
  '/habits': PaidFeature.habits,
  '/calendar': PaidFeature.schedule,
  '/event-types': PaidFeature.schedule,
  '/notes': PaidFeature.notes,
  '/dashboard': PaidFeature.dashboard,
};

/// App router — AdaptiveApp.router with AdaptiveBottomNavigationBar shell.
class AppRouter {
  static GoRouter create(BuildContext context) {
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    const envInitialLocation = String.fromEnvironment('INITIAL_LOCATION');
    final initialLocation = envInitialLocation.trim().isEmpty
        ? '/home'
        : envInitialLocation.trim();
    return GoRouter(
      initialLocation: initialLocation,
      debugLogDiagnostics: false,
      routes: [
        GoRoute(
          path: '/setup',
          builder: (context, state) => const SetupFlowScreen(),
        ),
        // ── Auth ──
        // The intro is the first step of the setup now, not a screen before
        // it, so this address only forwards. Kept because the redirect below,
        // deep links and older sessions still name it.
        GoRoute(
          path: '/welcome',
          redirect: (context, state) => '/control-center-setup',
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) => const LoginScreen(),
        ),
        GoRoute(
          path: '/signup',
          builder: (context, state) => const SignupScreen(),
        ),
        GoRoute(
          path: '/signup-code',
          builder: (context, state) {
            final passed = (state.extra is String)
                ? state.extra as String
                : (state.uri.queryParameters['email'] ?? '');
            // `extra` lives in memory only: after an app death it is gone and
            // the screen would not know whose account it is confirming. The
            // address written at sign-up is the fallback.
            final email = passed.trim().isNotEmpty
                ? passed.trim()
                : (PendingSignupStore.current?.email ?? '');
            return SignupCodeScreen(email: email);
          },
        ),

        // ── Onboarding ──
        GoRoute(
          path: '/control-center-setup',
          builder: (context, state) {
            final edit = state.uri.queryParameters['edit'] == 'true';
            return ControlCenterSetupScreen(isEditing: edit);
          },
        ),
        GoRoute(
          path: '/screen-time-manager/blocking',
          builder: (context, state) => const BlockingScreen(),
        ),

        // ── Main App Shell ──
        ShellRoute(
          // No transition on the shell itself.
          //
          // Left to `builder`, go_router wraps the shell in the platform's
          // page — on iOS, a slide. For the duration of that slide the
          // outgoing shell and the incoming one are both mounted, and
          // go_router hands both their navigator the *same* key
          // (`GlobalObjectKey(navigatorKey.hashCode)`). Flutter resolves the
          // clash by moving the navigator to the newcomer, which leaves the
          // departing shell's Stack holding a child that is no longer there —
          // "parts of the widget tree being truncated unexpectedly". In debug
          // that is a loud error; in release it is a screen that quietly stops
          // refreshing, a back that skips, state surviving across screens.
          //
          // Cutting the transition removes the window in which two shells
          // exist. It also matches what the shell already does inside itself:
          // every route below uses NoTransitionPage.
          pageBuilder: (context, state, child) =>
              NoTransitionPage(child: _AppShell(child: child)),
          routes: [
            GoRoute(
              path: '/home',
              pageBuilder: (context, state) => NoTransitionPage(
                child: HomeLandingDuties(
                  child: _OpenPaywallFor(
                    feature: _refusedFeature(
                      state.uri.queryParameters['paywall'],
                    ),
                    child: const HomeEntry(),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/tasks',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: TasksScreen()),
            ),
            GoRoute(
              path: '/habits',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: HabitsScreen()),
            ),
            GoRoute(
              path: '/calendar',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: CalendarScreen()),
            ),
            GoRoute(
              path: '/ceo-mode',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: CeoModeScreen()),
            ),
            GoRoute(
              path: '/insights',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: InsightsScreen()),
            ),
            GoRoute(
              path: '/dashboard',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: DashboardScreen()),
            ),
            GoRoute(
              path: '/settings',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: SettingsScreen()),
            ),
            if (kDebugToolsEnabled)
              GoRoute(
                path: '/debug/database',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: DatabaseDebugScreen()),
              ),
            if (kDebugToolsEnabled)
              GoRoute(
                path: '/debug/themes',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: ThemePreviewScreen()),
              ),
            if (kDebugToolsEnabled)
              GoRoute(
                path: '/debug/widgets',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: WidgetGalleryScreen()),
              ),
            // Same gate as the other diagnostic screens, deliberately: an
            // Xcode Archive does not apply --dart-define, so the submitted
            // build never sets DEBUG_TOOLS and never compiles this in. A
            // release build made for testing does — which is the only place
            // notification delivery can be observed for real.
            if (kDebugToolsEnabled)
              GoRoute(
                path: '/debug/notifications',
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: NotificationsDebugScreen(),
                ),
              ),
            GoRoute(
              path: '/profile',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: ProfileScreen()),
            ),
            GoRoute(
              path: '/rank',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: RankScreen()),
            ),
            if (AppleReviewCompliance.allowSocialScreenTimeSurfaces)
              GoRoute(
                path: '/leaderboard',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: LeaderboardScreen()),
              ),
            GoRoute(
              path: '/notes',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: NotesScreen()),
            ),
            GoRoute(
              path: '/widget-configuration',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: WidgetConfigurationScreen()),
            ),
            GoRoute(
              path: '/upgrade',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: UpgradeScreen()),
            ),
            GoRoute(
              path: '/win-streak',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: WinStreakScreen()),
            ),
            GoRoute(
              path: '/screen-time',
              pageBuilder: (context, state) => NoTransitionPage(
                child: ScreenTimeScreen(
                  initialSection: state.uri.queryParameters['section'],
                ),
              ),
            ),
            GoRoute(
              path: '/screen-time-manager',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: ScreenTimeManagerScreen()),
            ),
            GoRoute(
              path: '/event-types',
              pageBuilder: (context, state) =>
                  const NoTransitionPage(child: EventTypesScreen()),
            ),
          ],
        ),
      ],
      redirect: (context, state) {
        final auth = context.read<AuthProvider>();
        final loggingIn =
            state.matchedLocation == '/login' ||
            state.matchedLocation == '/signup' ||
            state.matchedLocation == '/signup-code' ||
            state.matchedLocation == '/welcome';
        // Everywhere someone without an account is allowed to be.
        //
        // Wider than the auth pages, and deliberately a *separate* set from
        // `loggingIn`: onboarding now builds the control centre before asking
        // for an account, so /control-center-setup has to be reachable with no
        // session. It must not join `loggingIn` though — that set also drives
        // the signed-in branch below, which sends people *to*
        // /control-center-setup, and a location that both redirects away from
        // itself and towards itself is a loop.
        final setupFlow = state.matchedLocation == '/setup';
        final setupOrigin = state.uri.queryParameters['origin'];
        // The Android explanation the onboarding asks for before the account
        // exists (D16). It is let through by its origin only, and its way back
        // is the caller's: the config, never /welcome, so no loop.
        final onboardingAccess =
            isAndroid && setupFlow && setupOrigin == 'onboarding';
        final beforeAccount =
            loggingIn ||
            state.matchedLocation == '/control-center-setup' ||
            onboardingAccess;

        // 1. If not logged in and nowhere they are allowed to be, go through
        //    the welcome intro first — the default entry point for a brand-new
        //    session, which now runs straight into building the control centre.
        if (!auth.isAuthenticated) {
          if (!beforeAccount) {
            // Unless an account is already created and only waiting on its
            // code. Sending that user back through the intro invites them to
            // sign up a second time for an address that is already taken —
            // the confirmation screen is where they left off, and it can both
            // resend the code and let them correct the address.
            return PendingSignupStore.current != null
                ? '/signup-code'
                : '/welcome';
          }
          return null;
        }

        // 2. Onboarding is over for anyone who has an account. Absolutely.
        //
        //    Stated here, once, rather than defended path by path. Sign-up and
        //    sign-in both come *after* onboarding now, so neither can lead back
        //    into it — and every attempt to enforce that at the far end of each
        //    route missed one. The menu itself was still pushing setup whenever
        //    an account had no local configuration, which on a fresh install is
        //    every returning user.
        //
        //    The one exception is deliberate: rebuilding the control centre
        //    from the profile, which asks for it by name.
        if (auth.isAuthenticated &&
            state.matchedLocation == '/control-center-setup' &&
            state.uri.queryParameters['edit'] != 'true') {
          return '/home';
        }

        // 3. Signed in and standing on an auth page: the menu, always.
        //
        //    This branch used to consult the setup flag and send anyone it
        //    called unconfigured back through /control-center-setup. That made
        //    sense when setup came *after* the account. It no longer can:
        //    onboarding builds the control centre first and asks for the
        //    account last, so by the time anybody reaches an auth page one of
        //    two things is true. Either they have just finished onboarding and
        //    are signing up — their centre is built and waiting to be attached
        //    — or they took the "already have an account" shortcut, which
        //    exists precisely to skip onboarding and land on the menu they
        //    already own.
        //
        //    Neither wants to be walked through setup, and the flag cannot tell
        //    them apart from someone genuinely new — it only ever said "this
        //    account has no configuration on the server", which is also true of
        //    every account whose first write has not landed yet.
        if (auth.isAuthenticated && loggingIn) {
          return '/home';
        }

        if (auth.isAuthenticated && setupFlow) {
          if (!isAndroid) {
            return '/home';
          }
          // Only the places that need the explanation before Settings may open
          // it: the first screen-time block, the start of a Blackout, and the
          // onboarding's access step.
          if (setupOrigin != 'screen-time' &&
              setupOrigin != 'blackout' &&
              setupOrigin != 'onboarding') {
            return '/home';
          }
          return null;
        }

        // A God route the plan does not open. Decided only once the plan is
        // known: until then the route is left alone, and the plan arriving
        // re-runs this redirect (refreshListenable below).
        final feature = requiredFeatureForPath[state.matchedLocation];
        if (feature != null) {
          final access = context.read<EntitlementController>();
          if (access.isResolved && !access.can(feature)) {
            return '/home?paywall=${feature.name}';
          }
        }

        return null;
      },
      refreshListenable: Listenable.merge([
        context.read<AuthProvider>(),
        context.read<EntitlementController>(),
      ]),
    );
  }

  /// The feature a redirect named in `/home?paywall=`, if any and if it is one
  /// this build knows.
  static PaidFeature? _refusedFeature(String? name) =>
      name == null ? null : PaidFeature.values.asNameMap()[name];
}

/// Opens the paywall for the feature a redirect refused, once the home it was
/// sent to is on screen. Only while the plan still refuses it: the plan may
/// have arrived in the meantime.
class _OpenPaywallFor extends StatefulWidget {
  const _OpenPaywallFor({required this.feature, required this.child});

  final PaidFeature? feature;
  final Widget child;

  @override
  State<_OpenPaywallFor> createState() => _OpenPaywallForState();
}

class _OpenPaywallForState extends State<_OpenPaywallFor> {
  @override
  void initState() {
    super.initState();
    _openIfRefused();
  }

  @override
  void didUpdateWidget(covariant _OpenPaywallFor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.feature != oldWidget.feature) _openIfRefused();
  }

  void _openIfRefused() {
    final feature = widget.feature;
    if (feature == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final access = context.read<EntitlementController>();
      if (!access.can(feature)) showPaywall(context, feature: feature);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _GlobalAtmosphereLayer extends StatelessWidget {
  const _GlobalAtmosphereLayer();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: -120,
          left: -80,
          child: Container(
            width: 280,
            height: 280,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primaryOrange.withValues(alpha: 0.06),
            ),
          ),
        ),
        Positioned(
          bottom: -140,
          right: -90,
          child: Container(
            width: 320,
            height: 320,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accentSecondary.withValues(alpha: 0.05),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            height: 1,
            color: Colors.white.withValues(alpha: 0.06),
          ),
        ),
      ],
    );
  }
}

class _GlobalNoisePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..style = PaintingStyle.fill;
    final dark = Paint()..style = PaintingStyle.fill;
    var seed = 0x1f123bb5 ^ size.width.floor() ^ (size.height.floor() << 2);

    double next() {
      seed = (1103515245 * seed + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    for (var i = 0; i < 220; i++) {
      final x = next() * size.width;
      final y = next() * size.height;
      final d = 0.8 + (next() * 1.2);
      light.color = Colors.white.withValues(alpha: 0.02 + (next() * 0.07));
      canvas.drawRect(Rect.fromLTWH(x, y, d, d), light);
    }

    for (var i = 0; i < 120; i++) {
      final x = next() * size.width;
      final y = next() * size.height;
      final d = 0.7 + next();
      dark.color = Colors.black.withValues(alpha: 0.01 + (next() * 0.05));
      canvas.drawRect(Rect.fromLTWH(x, y, d, d), dark);
    }
  }

  @override
  bool shouldRepaint(covariant _GlobalNoisePainter oldDelegate) => false;
}

/// App shell: the global layers that sit over every screen.
class _AppShell extends StatelessWidget {
  final Widget child;
  const _AppShell({required this.child});

  @override
  Widget build(BuildContext context) {
    // The actual current location (top of the navigation stack, including
    // imperatively pushed routes) rather than matchedLocation, which reflects
    // only the shell's declarative route. The Blackout lock below reads it to
    // know whether it is already on /ceo-mode.
    final location = GoRouter.of(
      context,
    ).routeInformationProvider.value.uri.path;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          child,
          const Positioned.fill(
            child: IgnorePointer(child: _GlobalAtmosphereLayer()),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.075,
                child: CustomPaint(painter: _GlobalNoisePainter()),
              ),
            ),
          ),
          // First-run checklist. Lives in the shell, over the product, so the
          // user keeps the menu and the screen they are learning to use — a
          // full page here would turn the guide back into a tunnel.
          // Filled, not pinned to the bottom edge: the panel positions itself
          // inside this box now that it can be dragged, and a Stack whose only
          // child is positioned collapses to nothing — which is why the panel
          // came up squashed. It stays click-through outside the panel.
          const Positioned.fill(child: FirstRunPage()),
          // The Bronze pack. Full-screen and above the checklist, because it is
          // a moment rather than a companion — and independent of the guide, so
          // a user who adds Screen Time months later still earns it.
          const Positioned.fill(child: RankUnlockGate()),
          Positioned.fill(
            child: Consumer<CeoModeProvider>(
              builder: (context, ceo, _) {
                final lockActive =
                    ceo.isSessionActive && location != '/ceo-mode';
                if (!lockActive) return const SizedBox.shrink();

                return Container(
                  color: AppColors.background.withValues(alpha: 0.94),
                  child: SafeArea(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: GestureDetector(
                          onTap: () => context.go('/ceo-mode'),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                              child: Container(
                                padding: const EdgeInsets.all(22),
                                decoration: BoxDecoration(
                                  color: AppColors.backgroundLight.withValues(
                                    alpha: 0.82,
                                  ),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: AppColors.primaryOrange.withValues(
                                      alpha: 0.35,
                                    ),
                                    width: 0.7,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      CupertinoIcons.lock_shield_fill,
                                      size: 30,
                                      color: AppColors.primaryOrange,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'BLACKOUT ACTIVE',
                                      style: AppTypography.mono.copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.primaryOrange,
                                        letterSpacing: 1.4,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      ceo.homeCardLabel,
                                      textAlign: TextAlign.center,
                                      style: AppTypography.mono.copyWith(
                                        fontSize: 14,
                                        color: AppColors.secondaryLabel,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Tap to return to session',
                                      style: AppTypography.mono.copyWith(
                                        fontSize: 11,
                                        color: AppColors.tertiaryLabel,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
