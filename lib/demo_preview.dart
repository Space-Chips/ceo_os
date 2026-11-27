import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'components/narrator_language_toggle.dart';
import 'core/config/supabase_config.dart';
import 'core/providers/language_provider.dart';
import 'core/theme/app_colors.dart';
import 'features/control_center_setup/control_center_setup_models.dart';
import 'features/control_center_setup/widgets/module_demos.dart';
import 'features/first_run/first_run_controller.dart';
import 'features/first_run/first_run_models.dart';
import 'features/first_run/widgets/first_run_overlay.dart';
import 'features/first_run/widgets/rank_unlock_overlay.dart';

/// Throwaway entrypoint for eyeballing the onboarding pieces on a device without
/// going through signup and setup. Run with:
///   flutter run -t lib/demo_preview.dart
///
/// Supabase is booted because [LanguageProvider] reads its client, and the
/// pieces on show now carry the real [NarratorLanguageToggle] — the point of
/// this entrypoint is to judge the shipped widget, not a stand-in for it.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    anonKey: SupabaseConfig.anonKey,
  );
  runApp(const _DemoPreviewApp());
}

class _DemoPreviewApp extends StatefulWidget {
  const _DemoPreviewApp();

  @override
  State<_DemoPreviewApp> createState() => _DemoPreviewAppState();
}

class _DemoPreviewAppState extends State<_DemoPreviewApp> {
  int _index = 0;

  /// Stubbed with every module enabled and nothing done yet — the fullest
  /// version of the checklist.
  final FirstRunController _firstRun = FirstRunController();
  bool _firstRunReady = false;

  static const List<String> _names = [
    'To-Do',
    'Habits',
    'Planning',
    'Écran',
    'Guide',
    'Pack',
  ];

  /// Bumped to rebuild the overlay from scratch, so the pack can be replayed
  /// without restarting the app.
  int _packRun = 0;

  @override
  void initState() {
    super.initState();
    _firstRun
        .initialize(
          enabledModules: MainModule.values.toSet(),
          probe: const FirstRunSnapshot(),
        )
        .then((_) {
          if (mounted) setState(() => _firstRunReady = true);
        });
  }

  @override
  void dispose() {
    _firstRun.dispose();
    super.dispose();
  }

  Widget _body(bool isFr) {
    switch (_index) {
      case 1:
        return HabitsDemo(isFr: isFr);
      case 2:
        return ScheduleDemo(isFr: isFr);
      case 3:
        return ScreenTimeDemo(isFr: isFr);
      case 4:
        if (!_firstRunReady) {
          return const Center(child: CupertinoActivityIndicator());
        }
        // The panel is meant to float over the product — show it that way.
        return Stack(
          children: [
            Center(
              child: Text(
                isFr ? 'ton app, ici' : 'your app, here',
                style: TextStyle(color: AppColors.tertiaryLabel),
              ),
            ),
            AnimatedBuilder(
              animation: _firstRun,
              builder: (context, _) =>
                  FirstRunOverlay(controller: _firstRun, isFr: isFr),
            ),
          ],
        );
      case 5:
        // Cycles through every rank so each pack can be judged on its own.
        const ranks = [
          'bronze',
          'silver',
          'gold',
          'platinum',
          'diamond',
          'immortal',
          'awakened',
        ];
        final rank = ranks[_packRun % ranks.length];
        return RankUnlockOverlay(
          key: ValueKey('pack-$_packRun'),
          isFr: isFr,
          rankName: rank,
          onDone: () => setState(() => _packRun++),
        );
      default:
        return TasksDemo(isFr: isFr);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The guide is a full screen of its own; the demos are widgets that need a
    // host with padding.
    final isFullScreen = _index == 4 || _index == 5;
    return ChangeNotifierProvider<LanguageProvider>(
      create: (_) => LanguageProvider(),
      child: Builder(builder: (context) => _scaffold(context, isFullScreen)),
    );
  }

  Widget _scaffold(BuildContext context, bool isFullScreen) {
    final isFr = NarratorLanguageToggle.watch(context);
    return CupertinoApp(
      debugShowCheckedModeBanner: false,
      home: CupertinoPageScaffold(
        backgroundColor: AppColors.background,
        child: SafeArea(
          bottom: !isFullScreen,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: CupertinoSlidingSegmentedControl<int>(
                        groupValue: _index,
                        children: {
                          for (var i = 0; i < _names.length; i++)
                            i: Text(
                              _names[i],
                              style: const TextStyle(fontSize: 11),
                            ),
                        },
                        onValueChanged: (v) => setState(() => _index = v ?? 0),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // The real thing. No ValueKey on the pieces below either,
                    // so flipping it re-paces what is playing where it stands
                    // instead of restarting it — which is the whole point of
                    // looking at this on a device.
                    const NarratorLanguageToggle(prominent: true),
                  ],
                ),
              ),
              // Expanded has to stay a direct child of the Column, so the
              // language is read above rather than in a Builder here.
              Expanded(
                child: isFullScreen
                    ? _body(isFr)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                        child: _body(isFr),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
