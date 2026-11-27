import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/glass_card.dart';
import '../../../components/liquid_button.dart';
import '../../../components/typing_narrator.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../control_center_setup_models.dart';
import 'module_demos.dart';

/// How the control center is turned on and off, walked through on the real
/// screens.
///
/// Same rule as every other demo here: the canvas is a faithful copy of
/// `features/home/home_screen.dart` — its floating shortcuts bar, its Dashboard
/// card, its 2×2 app grid — with the real side menu (`SideMenu` and
/// its module toggle rows) sliding in over it. Plays once, narrating each phase
/// into the conversation the user has been reading since the welcome screen.
class DashboardIntroScreen extends StatelessWidget {
  final ControlCenterSetupState state;
  final VoidCallback onContinue;

  /// Narrates a phase into the host's conversation.
  ///
  /// Takes the line unsaid — a [NarratedLine] — rather than a sentence: the
  /// host keeps the whole conversation so it can re-read it in the other
  /// language, and a phase handed over as finished text would be the one line
  /// stuck in the language it was first said in.
  final void Function(String key, NarratedLine line) onNarrate;
  final bool isFr;

  const DashboardIntroScreen({
    super.key,
    required this.state,
    required this.onContinue,
    required this.onNarrate,
    required this.isFr,
  });

  /// The goal of this walkthrough: the user leaves knowing where to turn an app
  /// on and off.
  ///
  /// One idea per line, no commentary. Each line names the next thing that
  /// happens on screen — nothing else.
  /// Mirrors `_HomeCanvas`: with a single app enabled the walkthrough switches
  /// one **on** instead of off, so the lines have to follow.
  int get _enabledCount {
    final picked = state.selectedModules
        .whereType<ControlCenterModuleItem>()
        .length;
    return picked == 0 ? MainModule.values.length : picked;
  }

  List<String> _linesFor(bool isFr) {
    final turningOn = _enabledCount < 2;
    final two = _enabledCount >= 3;
    return isFr
        // Short on purpose: the phase lasts exactly as long as its line, so
        // every word here is a word the user waits through. What the sentence
        // used to describe ("tes apps, et ton dashboard en haut") is on screen
        // already — the animation says it faster than the narrator can.
        ? [
            'Ton accueil.',
            'Le rond ouvre le menu.',
            'Toutes tes apps sont là.',
            if (turningOn)
              'Tu en allumes une.'
            else
              (two ? 'Tu en coupes deux.' : 'Tu en coupes une.'),
            if (turningOn)
              "Elle arrive sur l'accueil."
            else
              (two ? "Elles quittent l'accueil." : "Elle quitte l'accueil."),
            'Tu reviens quand tu veux.',
          ]
        : [
            'Your home.',
            'The circle opens the menu.',
            'Every app is here.',
            if (turningOn)
              'You switch one on.'
            else
              (two ? 'You turn two off.' : 'You turn one off.'),
            if (turningOn)
              'It shows up on your home.'
            else
              (two ? 'They leave your home.' : 'It leaves your home.'),
            'Come back any time.',
          ];
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    final modules = state.selectedModules
        .whereType<ControlCenterModuleItem>()
        .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Expanded(
            child: DemoPlayback(
              phaseCount: 6,
              // Every phase used to hold 5.6s whatever it had to say, so a
              // three-word line left four seconds of silence. Each phase is now
              // its own sentence plus its own gesture, and stops there.
              phaseWeights: demoPhaseWeights(
                lines: _linesFor(isFr),
                gestureEnds: const [0, 1, 0, 0.72, 0.55, 0],
              ),
              replayLabel: isFr ? 'Revoir' : 'Watch again',
              onPhaseChanged: (i) =>
                  onNarrate('dash-intro:$i', (isFr) => _linesFor(isFr)[i]),
              builder: (context, clock) => DemoFrame(
                canvasHeight: _HomeCanvas.viewportHeight,
                pulse: clock.blink,
                child: _HomeCanvas(
                  clock: clock,
                  isFr: isFr,
                  modules: modules,
                  language: context.watch<LanguageProvider>(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          LiquidButton(
            label: isFr ? 'Continuer' : 'Continue',
            onPressed: onContinue,
          ),
        ],
      ),
    );
  }
}

/// A faithful replay of `features/home/home_screen.dart` with its side menu.
class _HomeCanvas extends StatelessWidget {
  static const double viewportHeight = 820;

  /// `(390 * 0.81).clamp(286, 352)` — the real panel width on this canvas.
  static const double _menuWidth = 315.9;

  final DemoClock clock;
  final bool isFr;
  final List<ControlCenterModuleItem> modules;

  /// Named through the catalog, not typed out here: this canvas is a replay of
  /// the real side menu, so it has to say the same words the real one says.
  final LanguageProvider language;

  const _HomeCanvas({
    required this.clock,
    required this.isFr,
    required this.modules,
    required this.language,
  });

  String _name(MainModule module) =>
      ControlCenterModuleItem(module).localizedTitle(language);

  /// The side menu always lists every system module — that is what the real
  /// `SideMenu` does. The user's picks are the ones already switched
  /// on; the rest sit there switched off, which is exactly how they get added
  /// later.
  List<_MenuRow> get _menuRows {
    final picked = modules.map((m) => m.module).toSet();
    final all = picked.isEmpty ? MainModule.values.toSet() : picked;
    return [
      _MenuRow(
        MainModule.todo,
        _name(MainModule.todo),
        CupertinoIcons.check_mark_circled,
        CupertinoIcons.list_bullet,
        '3',
        all.contains(MainModule.todo),
      ),
      _MenuRow(
        MainModule.habits,
        _name(MainModule.habits),
        CupertinoIcons.checkmark_circle,
        CupertinoIcons.flame_fill,
        '4',
        all.contains(MainModule.habits),
      ),
      _MenuRow(
        MainModule.schedule,
        _name(MainModule.schedule),
        CupertinoIcons.calendar,
        CupertinoIcons.calendar,
        '2',
        all.contains(MainModule.schedule),
      ),
      _MenuRow(
        MainModule.screenTime,
        _name(MainModule.screenTime),
        CupertinoIcons.shield,
        CupertinoIcons.nosign,
        null,
        all.contains(MainModule.screenTime),
      ),
    ];
  }

  List<_MenuRow> get _enabledRows =>
      _menuRows.where((row) => row.enabled).toList();

  /// Which apps get flipped in phase 3, and in which direction.
  ///
  /// With a single app enabled there is nothing to switch off — turning it off
  /// would empty the home and teach nothing. So the demo switches one **on**
  /// instead, which is the more useful lesson for that user anyway: the apps
  /// they didn't pick are right there.
  ///
  /// Covers every case the setup can produce: 1, 2, 3 or 4 apps.
  bool get _isTurningOn => _enabledRows.length < 2;

  List<_MenuRow> get _targets {
    if (_isTurningOn) {
      return _menuRows.where((row) => !row.enabled).take(1).toList();
    }
    // Never the last one, and never more than two.
    final count = _enabledRows.length >= 3 ? 2 : 1;
    return _enabledRows.reversed.take(count).toList();
  }

  /// Whether a row's switch is on at this point in the timeline.
  bool _isOnNow(_MenuRow row) {
    final index = _targets.indexWhere((t) => t.module == row.module);
    if (index < 0) return row.enabled;
    final flipped = clock.at(3) > (index == 0 ? 0.34 : 0.66);
    if (!flipped) return row.enabled;
    return _isTurningOn;
  }

  /// The home grid only reacts once the menu is out of the way — that is the
  /// whole point of the phase-4 line.
  List<_MenuRow> get _visibleCards {
    final revealed = clock.slice(4, 0.2, 0.55) > 0.5;
    final rows = revealed ? _menuRows.where(_isOnNow).toList() : _enabledRows;
    return rows.take(4).toList();
  }

  /// How far the side menu has slid out: in on phase 1, out on phase 4.
  ///
  /// Read by the panel itself and by every toggle row, so it lives in one
  /// place — a second copy of this expression would drift the standing rings
  /// out of step with the panel carrying them.
  double get _menuProgress =>
      (clock.at(1) - clock.slice(4, 0, 0.5)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final menu = _menuProgress;
    final menuEased = Curves.easeOutCubic.transform(menu);

    return Stack(
      children: [
        _home(),
        // The menu darkens the screen behind it, like a real modal panel.
        if (menu > 0.001)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: AppColors.black.withValues(alpha: 0.55 * menuEased),
              ),
            ),
          ),
        if (menu > 0.001)
          Transform.translate(
            offset: Offset(-_menuWidth * (1 - menuEased), 0),
            child: _sideMenu(),
          ),
      ],
    );
  }

  // --- home screen ---------------------------------------------------------

  Widget _home() {
    return Stack(
      children: [
        ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            maxHeight: double.infinity,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 80, 20, 96),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _dashboardMainCard(),
                  const SizedBox(height: 14),
                  _appsGrid(),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: _topShortcutsBar(),
          ),
        ),
      ],
    );
  }

  Widget _topShortcutsBar() {
    // Circled from the first frame, released once the tap has landed.
    //
    // This used to tint the control's own border orange, which said "this is
    // selected" rather than "look here" — and looked nothing like the ring the
    // first-run checklist blinks on this exact circle later on. One gesture,
    // one drawing: [DemoSpotlight] is that ring.
    // Circled twice: once at the start, to open the menu — and again on the
    // last phase, whose whole line is "come back any time". Saying that while
    // pointing at nothing left the user to remember which of five controls it
    // was.
    final pointed =
        clock.hold(0, 0, 1, 0.24) + clock.hold(5, 0.02, 5, 1, fade: 0.08);
    return Row(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            DemoSpotlight(
              strength: pointed,
              // 22 + the 5pt inflate = a 54pt circle around a 44pt one.
              radius: 22,
              inflate: const EdgeInsets.all(5),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppColors.backgroundLight.withValues(alpha: 0.30),
                      AppColors.surface.withValues(alpha: 0.20),
                    ],
                  ),
                  border: Border.all(
                    color: AppColors.glassBorder.withValues(alpha: 0.22),
                    width: 0.5,
                  ),
                ),
                child: Icon(
                  CupertinoIcons.person_fill,
                  color: AppColors.secondaryLabel,
                  size: 18,
                ),
              ),
            ),
            DemoPointer(progress: clock.slice(1, 0, 0.22), size: 72),
          ],
        ),
        const SizedBox(width: 9),
        // Flexible, like the real bar: the pill is the one element allowed to
        // give way when the row runs out of room.
        Flexible(child: SizedBox(width: 126, child: _shortcutPill())),
        const SizedBox(width: 7),
        _shortcutCircle(CupertinoIcons.bolt_fill),
        const SizedBox(width: 7),
        _shortcutCircle(CupertinoIcons.doc_text_fill),
        const SizedBox(width: 7),
        _streakPill(),
      ],
    );
  }

  BoxDecoration _glassControl({required double radius, BoxShape? shape}) {
    return BoxDecoration(
      shape: shape ?? BoxShape.rectangle,
      borderRadius: shape == null ? BorderRadius.circular(radius) : null,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          AppColors.backgroundLight.withValues(alpha: 0.30),
          AppColors.surface.withValues(alpha: 0.20),
        ],
      ),
      border: Border.all(
        color: AppColors.glassBorder.withValues(alpha: 0.22),
        width: 0.5,
      ),
    );
  }

  Widget _shortcutPill() {
    return Container(
      height: 44,
      decoration: _glassControl(radius: 18),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.arrow_up_circle_fill,
            color: AppColors.secondaryLabel,
            size: 12,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'WakeApp Pro',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.footnote.copyWith(
                fontSize: 35 / 3,
                fontWeight: FontWeight.w600,
                color: AppColors.secondaryLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _shortcutCircle(IconData icon) {
    return Container(
      width: 44,
      height: 44,
      decoration: _glassControl(radius: 16),
      child: Center(
        child: Icon(icon, color: AppColors.secondaryLabel, size: 19),
      ),
    );
  }

  Widget _streakPill() {
    return Container(
      constraints: const BoxConstraints(minWidth: 52, minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: _glassControl(radius: 18),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(CupertinoIcons.flame_fill, size: 14, color: AppColors.warning),
          const SizedBox(width: 6),
          Text(
            '5',
            style: AppTypography.footnote.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.warning,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dashboardMainCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      borderRadius: 28,
      showEdgeGlow: false,
      gradientColors: [
        AppColors.cardBackgroundStrong.withValues(alpha: 0.72),
        AppColors.cardBase.withValues(alpha: 0.68),
      ],
      border: Border.all(
        color: AppColors.border.withValues(alpha: 0.32),
        width: 0.4,
      ),
      child: SizedBox(
        height: 148,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    language.t('l16b_intro_dashboard'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.largeTitle.copyWith(
                      fontSize: 30,
                      height: 0.95,
                      fontWeight: FontWeight.w800,
                      color: AppColors.label,
                    ),
                  ),
                  const Spacer(),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: _metric(3, language.t('l16b_intro_tasks')),
                      ),
                      const SizedBox(width: 14),
                      Flexible(child: _metric(4, language.t('habits'))),
                      const SizedBox(width: 14),
                      Flexible(child: _metric(2, language.t('events'))),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 104,
              height: 104,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.white.withValues(alpha: 0.28),
                  width: 1.0,
                ),
              ),
              child: Center(
                child: Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.white.withValues(alpha: 0.1),
                      width: 0.8,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      '82',
                      style: AppTypography.timer.copyWith(
                        fontSize: 60,
                        height: 0.95,
                        color: AppColors.label,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(int value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$value',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.mono.copyWith(
            fontSize: 24,
            height: 0.95,
            color: AppColors.label,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.caption1.copyWith(
            fontSize: 12,
            letterSpacing: 0.7,
            color: AppColors.secondaryLabel,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  /// Phase 4 is the payoff of the switch: one square lands on the home, or one
  /// leaves it. The grid re-flows either way, and the ring is what says which
  /// square to watch — without it the user sees four cards become three and has
  /// to work out for themselves which one went.
  double _cardPointed(_MenuRow card) {
    if (!_targets.any((target) => target.module == card.module)) return 0;
    return _isTurningOn
        // Lands first, then is circled.
        ? clock.hold(4, 0.42, 5, 0)
        // Circled first, then goes.
        : clock.hold(4, 0.08, 4, 0.40);
  }

  Widget _appsGrid() {
    final visible = _visibleCards;
    final rowA = visible.take(2).toList();
    final rowB = visible.skip(2).take(2).toList();

    Widget row(List<_MenuRow> cards) {
      if (cards.isEmpty) return const SizedBox.shrink();
      return Row(
        children: [
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: _appCard(cards[0], pointed: _cardPointed(cards[0])),
            ),
          ),
          const SizedBox(width: 14),
          if (cards.length > 1)
            Expanded(
              child: AspectRatio(
                aspectRatio: 1,
                child: _appCard(cards[1], pointed: _cardPointed(cards[1])),
              ),
            )
          // A lone card on the second row keeps its square footprint rather
          // than stretching across the width.
          else
            const Spacer(),
        ],
      );
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      child: Column(
        children: [
          row(rowA),
          if (rowA.isNotEmpty && rowB.isNotEmpty) const SizedBox(height: 14),
          row(rowB),
        ],
      ),
    );
  }

  Widget _appCard(_MenuRow card, {double pointed = 0}) {
    return DemoSpotlight(
      strength: pointed,
      radius: 24,
      child: GlassCard(
        padding: const EdgeInsets.all(12),
        borderRadius: 24,
        level: GlassCardLevel.elevated,
        showEdgeGlow: false,
        gradientColors: [AppColors.cardRaised, AppColors.cardBase],
        border: Border.all(
          color: AppColors.borderStrong.withValues(alpha: 0.28),
          width: 0.4,
        ),
        child: SizedBox.expand(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: AppColors.background.withValues(alpha: 0.46),
                      border: Border.all(
                        color: AppColors.white.withValues(alpha: 0.04),
                        width: 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.black.withValues(alpha: 0.16),
                          blurRadius: 14,
                          offset: const Offset(0, 8),
                          spreadRadius: -12,
                        ),
                      ],
                    ),
                    child: Icon(
                      card.cardIcon,
                      color: AppColors.accentSecondary,
                      size: 30,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: AppColors.background.withValues(alpha: 0.38),
                      border: Border.all(
                        color: AppColors.glassBorder.withValues(alpha: 0.28),
                        width: 0.4,
                      ),
                    ),
                    child: Icon(
                      CupertinoIcons.add,
                      size: 17,
                      color: AppColors.secondaryLabel,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Text(
                      card.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.mono.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.label,
                      ),
                    ),
                  ),
                  if (card.badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: AppColors.accentSecondary.withValues(
                          alpha: 0.12,
                        ),
                        border: Border.all(
                          color: AppColors.accentSecondary.withValues(
                            alpha: 0.35,
                          ),
                          width: 0.5,
                        ),
                      ),
                      child: Text(
                        card.badge!,
                        style: AppTypography.mono.copyWith(
                          fontSize: 10,
                          color: AppColors.accentSecondary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- side menu -----------------------------------------------------------

  Widget _sideMenu() {
    return SizedBox(
      width: _menuWidth,
      height: viewportHeight,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.background.withValues(alpha: 0.985),
          borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(24),
          ),
          border: Border(
            right: BorderSide(
              color: AppColors.glassBorder.withValues(alpha: 0.5),
              width: 0.55,
            ),
          ),
        ),
        child: Stack(
          children: [
            ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 96),
                      _menuAction(
                        language.t('l16b_intro_profile_settings'),
                        CupertinoIcons.person_fill,
                      ),
                      const SizedBox(height: 10),
                      _menuAction(
                        language.t('l16b_intro_widget_configuration'),
                        CupertinoIcons.square_grid_2x2_fill,
                      ),
                      const SizedBox(height: 10),
                      _menuAction(
                        language.t('side_menu_upgrade'),
                        CupertinoIcons.arrow_up_circle_fill,
                      ),
                      const SizedBox(height: 22),
                      Text(
                        language.t('side_menu_modules'),
                        style: AppTypography.subhead.copyWith(
                          fontSize: 13,
                          color: AppColors.tertiaryLabel.withValues(
                            alpha: 0.85,
                          ),
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (var i = 0; i < _menuRows.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _moduleToggleRow(i),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'WakeApp',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.largeTitle.copyWith(
                          fontSize: 36,
                          height: 1,
                          letterSpacing: -0.6,
                          fontWeight: FontWeight.w800,
                          color: AppColors.label,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: AppColors.backgroundLight.withValues(
                          alpha: 0.34,
                        ),
                      ),
                      child: Icon(
                        CupertinoIcons.xmark,
                        size: 20,
                        color: AppColors.secondaryLabel,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menuAction(String label, IconData icon) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      borderRadius: 18,
      border: Border.all(
        color: AppColors.glassBorder.withValues(alpha: 0.30),
        width: 0.5,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: AppColors.backgroundLight.withValues(alpha: 0.55),
              border: Border.all(
                color: AppColors.glassBorder.withValues(alpha: 0.30),
                width: 0.5,
              ),
            ),
            child: Icon(icon, size: 18, color: AppColors.secondaryLabel),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.callout.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.label,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            CupertinoIcons.chevron_right,
            size: 16,
            color: AppColors.tertiaryLabel.withValues(alpha: 0.85),
          ),
        ],
      ),
    );
  }

  /// Every app the user picked is already on when the menu opens — animating
  /// them switching on would be a beat that never happens in the app. The apps
  /// they didn't pick are here too, switched off: that's how you'd add one.
  /// The only real interaction is the ones switched off in phase 3.
  Widget _moduleToggleRow(int index) {
    final card = _menuRows[index];
    final enabled = _isOnNow(card);
    final targetRank = _targets.indexWhere((t) => t.module == card.module);
    final isTarget = targetRank >= 0;
    // Circled a beat before its switch is touched, released once it has
    // flipped. The ring says *which app*; the tap ring says *where on it*.
    // Windows sit just outside each tap's own beat, so the two never fight.
    final pointed = !isTarget
        ? 0.0
        : targetRank == 0
        ? (clock.slice(3, 0.04, 0.16) - clock.slice(3, 0.44, 0.58)).clamp(
            0.0,
            1.0,
          )
        : (clock.slice(3, 0.36, 0.48) - clock.slice(3, 0.76, 0.90)).clamp(
            0.0,
            1.0,
          );
    return DemoSpotlight(
      strength: pointed,
      radius: 18,
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        borderRadius: 18,
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.30),
          width: 0.5,
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: AppColors.backgroundLight.withValues(alpha: 0.55),
                border: Border.all(
                  color: AppColors.glassBorder.withValues(alpha: 0.30),
                  width: 0.5,
                ),
              ),
              child: Icon(
                card.menuIcon,
                size: 18,
                color: AppColors.secondaryLabel,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                card.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.callout.copyWith(
                  fontSize: 15,
                  color: AppColors.label,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Stack(
              alignment: Alignment.center,
              children: [
                // The switches are the point of this screen, so each one wears
                // a ring for as long as the menu is out — not only in the
                // instant a finger reaches it. It steps aside while the row's
                // own "look here" ring is up (`1 - pointed`): two rings on the
                // same control at once read as noise rather than emphasis.
                DemoSpotlight(
                  strength: _menuProgress * 0.6 * (1 - pointed),
                  radius: 14,
                  inflate: const EdgeInsets.all(4),
                  child: Transform.scale(
                    scale: 0.85,
                    child: IgnorePointer(
                      child: CupertinoSwitch(
                        value: enabled,
                        onChanged: (_) {},
                        activeTrackColor: CupertinoColors.systemGrey3,
                      ),
                    ),
                  ),
                ),
                if (isTarget)
                  DemoPointer(
                    progress: targetRank == 0
                        ? clock.slice(3, 0.2, 0.4)
                        : clock.slice(3, 0.52, 0.72),
                    size: 60,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One system module: its row in the side menu, and its card on home when it is
/// switched on.
class _MenuRow {
  final MainModule module;
  final String title;
  final IconData menuIcon;
  final IconData cardIcon;
  final String? badge;
  final bool enabled;

  const _MenuRow(
    this.module,
    this.title,
    this.menuIcon,
    this.cardIcon,
    this.badge,
    this.enabled,
  );
}
