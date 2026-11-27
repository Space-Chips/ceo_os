import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:adaptive_platform_ui/adaptive_platform_ui.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app_links/app_links.dart';
import 'components/typing_narrator.dart';
import 'core/services/offline_cache.dart';
import 'core/config/supabase_config.dart';
import 'features/auth/pending_signup_store.dart';
import 'core/access/entitlement_controller.dart';
import 'core/access/god_surfaces.dart';
import 'core/providers/auth_provider.dart';
import 'core/providers/connectivity_provider.dart';
import 'core/services/sync_service.dart';
import 'core/providers/theme_provider.dart';
import 'core/providers/task_provider.dart';
import 'core/providers/habit_provider.dart';
import 'core/providers/ceo_mode_provider.dart';
import 'core/providers/language_provider.dart';
import 'core/services/billing_service.dart';
import 'features/setup/setup_flow_controller.dart';
import 'features/screen_time_setup/screen_time_setup_controller.dart';
import 'core/router/app_router.dart';
import 'core/services/home_widget_service.dart';
import 'core/notifications/notification_center.dart';
import 'core/notifications/notification_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/theme_catalog.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarBrightness: Brightness.dark,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.systemBackground,
    ),
  );

  if (!SupabaseConfig.hasRequiredConfiguration) {
    runApp(
      StartupConfigurationErrorApp(
        missingKeys: SupabaseConfig.missingRequiredKeys,
      ),
    );
    return;
  }
  // Surface, in debug only, when a build forgot to inject --dart-define values
  // and silently fell back to the embedded production keys.
  assert(() {
    if (!SupabaseConfig.isConfiguredFromEnvironment) {
      debugPrint(
        '[SupabaseConfig] No --dart-define provided; using embedded fallback values. '
        'Production builds must pass SUPABASE_URL and SUPABASE_ANON_KEY.',
      );
    }
    return true;
  }());
  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.anonKey,
  );
  // Awaited, unlike the rest: the router's very first redirect decides whether
  // a cold launch lands on the welcome intro or back on a sign-up still
  // waiting for its code, and it decides it synchronously.
  await PendingSignupStore.hydrate();
  // The device's copy of the account, in memory before the first frame: every
  // screen opens on it at once and the network only brings it up to date (L39).
  await OfflineCache.warmUp();
  unawaited(NotificationCenter.instance.init());
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => ConnectivityProvider()..initialize(),
        ),
        ProxyProvider<ConnectivityProvider, SyncService>(
          lazy: false,
          update: (_, conn, prev) => prev ?? SyncService(connectivity: conn),
          dispose: (_, sync) => sync.dispose(),
        ),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        // The plan of the signed-in user, asked by every locked screen. Eager,
        // so the plan is already being read (from the cache, then the server)
        // before the first screen that depends on it is built.
        ChangeNotifierProvider(
          lazy: false,
          create: (context) {
            final entitlements = EntitlementController();
            BillingService().bindEntitlements(entitlements);
            // The theme follows the plan: a Pro theme the plan no longer opens
            // goes back to the default.
            context.read<ThemeProvider>().followPlan(entitlements);
            // Once, at start-up, and never awaited: the store's configuration
            // and the trial-reminder registration happen in the background so
            // no network call holds up the first screen. Idempotent by design.
            unawaited(BillingService().initialize());
            return entitlements;
          },
        ),
        // Built eagerly because GodSurfaces follows the plan from the first
        // launch and reads them then: a notification exists to reach someone
        // who is *not* in the app, so its schedule cannot wait for a screen.
        ChangeNotifierProvider(lazy: false, create: (_) => TaskProvider()),
        ChangeNotifierProvider(lazy: false, create: (_) => HabitProvider()),
        ChangeNotifierProvider(
          lazy: false,
          create: (context) => CeoModeProvider(
            entitlements: context.read<EntitlementController>(),
          ),
        ),
        // The God-only surfaces outside the screens (agenda, task and habit
        // notifications, God widgets) switch with the plan. Built after the
        // providers it reads.
        Provider<GodSurfaces>(
          lazy: false,
          create: (context) => GodSurfaces(
            entitlements: context.read<EntitlementController>(),
            tasks: context.read<TaskProvider>(),
            habits: context.read<HabitProvider>(),
            language: context.read<LanguageProvider>(),
            ceoMode: context.read<CeoModeProvider>(),
          )..start(),
          dispose: (_, surfaces) => surfaces.dispose(),
        ),
        ChangeNotifierProvider(create: (_) => SetupFlowController()),
        ChangeNotifierProvider(
          lazy: false,
          create: (_) => ScreenTimeSetupController()..initialize(),
        ),
      ],
      child: const CeoOsApp(),
    ),
  );
}

class CeoOsApp extends StatefulWidget {
  const CeoOsApp({super.key});

  @override
  State<CeoOsApp> createState() => _CeoOsAppState();
}

class _CeoOsAppState extends State<CeoOsApp> {
  late GoRouter _router;

  /// Notification copy is baked in when a notification is scheduled, so the
  /// schedule has to be rebuilt whenever the user switches language.
  String? _notifLanguageCode;
  StreamSubscription<Uri?>? _homeWidgetClicks;
  StreamSubscription<Uri>? _appLinksSub;
  final AppLinks _appLinks = AppLinks();

  @override
  void initState() {
    super.initState();
    // The narrator's mark is on the very first onboarding screen: decoded now,
    // it is there on that screen's first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(NarratorMark.precache(context));
    });
    _router = AppRouter.create(context);
    NotificationRouter.attach(_router);
    unawaited(_initHomeWidgetLinks());
    unawaited(_initAppLinks());
  }

  Future<void> _initHomeWidgetLinks() async {
    try {
      await CeoHomeWidgetService.ensureInitialized();
      final initial = await HomeWidget.initiallyLaunchedFromHomeWidget();
      _handleHomeWidgetUri(initial);
      _homeWidgetClicks = HomeWidget.widgetClicked.listen(_handleHomeWidgetUri);
    } on MissingPluginException {
      // Desktop targets do not provide the HomeWidget plugin.
    }
  }

  // Routes a deep link (or a home widget tap) is allowed to land on.
  // Mirrors AppRouter — explicit allowlist prevents external links from
  // navigating into auth / setup / debug screens that should only be reached
  // by the in-app flow.
  static const Set<String> _allowedExternalNavPaths = {
    '/home',
    '/tasks',
    '/habits',
    '/calendar',
    '/ceo-mode',
    '/insights',
    '/dashboard',
    '/profile',
    '/rank',
    '/leaderboard',
    '/notes',
    '/upgrade',
    '/win-streak',
    '/screen-time',
    '/screen-time-manager',
    '/screen-time-manager/blocking',
    '/event-types',
    '/widget-configuration',
  };

  bool _isAllowedNavPath(String path) {
    if (path.isEmpty) return false;
    return _allowedExternalNavPaths.contains(path);
  }

  void _handleHomeWidgetUri(Uri? uri) {
    if (uri == null) return;
    if (uri.scheme.isNotEmpty && uri.scheme.toLowerCase() != 'ceoos') return;
    final path = uri.path;
    if (!_isAllowedNavPath(path)) return;
    final query = uri.hasQuery ? '?${uri.query}' : '';
    _router.go('$path$query');
  }

  Future<void> _initAppLinks() async {
    try {
      final initial = await _appLinks.getInitialLink();
      _handleDeepLink(initial);
      _appLinksSub = _appLinks.uriLinkStream.listen(_handleDeepLink);
    } catch (_) {
      // Best effort only: HomeWidget taps still work through the plugin stream.
    }
  }

  void _handleDeepLink(Uri? uri) {
    if (uri == null) return;
    if (uri.scheme.toLowerCase() != 'ceoos') return;

    // Supabase auth callbacks (email confirmation, OAuth) arrive as
    // ceoos://auth/callback?code=... — supabase_flutter listens to incoming
    // app_links itself and exchanges the code via getSessionFromUrl, then
    // emits onAuthStateChange which the GoRouter redirect picks up to send
    // the user to /control-center-setup. We intentionally do NOT call
    // getSessionFromUrl here ourselves: doing it twice burns the single-use
    // code and surfaces "otp_expired" on the second call.
    final isAuthCallback =
        (uri.host == 'auth' && uri.pathSegments.contains('callback')) ||
        uri.path == '/auth/callback' ||
        uri.path.startsWith('/auth/callback');
    if (isAuthCallback) return;

    final path = uri.path;
    if (!_isAllowedNavPath(path)) return;
    final query = uri.hasQuery ? '?${uri.query}' : '';
    _router.go('$path$query');
  }

  @override
  void dispose() {
    _homeWidgetClicks?.cancel();
    _appLinksSub?.cancel();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<ThemeProvider, LanguageProvider>(
      builder: (context, theme, language, _) {
        if (_notifLanguageCode != language.languageCode) {
          _notifLanguageCode = language.languageCode;
          unawaited(NotificationCenter.instance.setTranslator(language.t));
        }
        final overlayStyle = SystemUiOverlayStyle(
          statusBarBrightness: theme.currentPreset.isDark
              ? Brightness.dark
              : Brightness.light,
          statusBarIconBrightness: theme.currentPreset.isDark
              ? Brightness.light
              : Brightness.dark,
          systemNavigationBarColor: AppColors.systemBackground,
          systemNavigationBarIconBrightness: theme.currentPreset.isDark
              ? Brightness.light
              : Brightness.dark,
        );
        SystemChrome.setSystemUIOverlayStyle(overlayStyle);
        final lightTone = AppThemeTone.light;
        final darkTone = AppThemeTone.dark;
        return AdaptiveApp.router(
          title: language.t('app_name'),
          themeMode: theme.themeMode,
          cupertinoLightTheme: AppTheme.cupertinoForTone(lightTone),
          cupertinoDarkTheme: AppTheme.cupertinoForTone(darkTone),
          materialLightTheme: AppTheme.materialForTone(lightTone),
          materialDarkTheme: AppTheme.materialForTone(darkTone),
          routerConfig: _router,
        );
      },
    );
  }
}

class StartupConfigurationErrorApp extends StatelessWidget {
  final List<String> missingKeys;

  const StartupConfigurationErrorApp({super.key, required this.missingKeys});

  @override
  Widget build(BuildContext context) {
    const background = Color(0xFF09111A);
    const panel = Color(0xFF101B28);
    const border = Color(0xFF223246);
    const accent = Color(0xFF7DD3FC);
    const textPrimary = Color(0xFFF4F8FC);
    const textSecondary = Color(0xFF9CB3C9);
    const codeBackground = Color(0xFF0B1420);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: border),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 28,
                        offset: Offset(0, 14),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'Startup blocked',
                          style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'WakeApp needs Supabase credentials before it can start.',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Missing values: ${missingKeys.join(', ')}',
                        style: const TextStyle(
                          color: textSecondary,
                          fontSize: 15,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: codeBackground,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: border.withValues(alpha: 0.9),
                          ),
                        ),
                        child: const SelectableText(
                          'flutter run \\\n'
                          '  --dart-define=SUPABASE_URL=https://your-project.supabase.co \\\n'
                          '  --dart-define=SUPABASE_ANON_KEY=your-anon-key',
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 13,
                            height: 1.45,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'If you launch from VS Code, the workspace now prompts for these values automatically on the next run.',
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 14,
                          height: 1.45,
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
    );
  }
}
