import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/access/blackout_policy.dart';
import '../../../core/access/paid_feature.dart';
import '../../../core/access/paywall_launcher.dart';
import '../../../core/providers/ceo_mode_provider.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../blackout_session_start.dart';

/// Blackout on the base home: the hero of the screen, and the shortest way to
/// a session. Open the app, check the duration, hold: that is all.
///
/// What the card is for, and how it is built for it:
/// - the duration is the one thing the user decides here, so it is the largest
///   thing on the card, and it says when the session will end, which is what
///   the user is really agreeing to;
/// - the ruler that sets it and the button that starts it sit at the bottom,
///   under the thumb, and the free room goes to the figure in the middle;
/// - the plan's limit is drawn in the ruler itself: the steps it does not
///   cover are dimmed behind a lock, and touching them opens the offer;
/// - the card answers two gestures, and only two: a tap anywhere opens the
///   Blackout screen, as it always has, and a hold of a second on the button
///   starts the session from here, the button filling as it goes. A stray tap
///   never locks the phone; a hold let go too early says to hold;
/// - it is one of the home's cards: the same glass, the same corners, the
///   theme's own colours. What makes it the hero is its size, its eclipse (the
///   light going out, drawn in the theme's light) and its key, the app's main
///   button.
///
/// The card picks one of three densities from the height it is given, from an
/// iPhone SE to a Pro Max, and never scales its text down to fit.
class BlackoutHeroCard extends StatefulWidget {
  const BlackoutHeroCard({super.key, this.openPaywall = showPaywall})
    : preview = false;

  /// The card as the onboarding aperçu draws it: the same face, still, and
  /// without the provider, so it starts nothing and reads nothing.
  const BlackoutHeroCard.preview({super.key})
    : preview = true,
      openPaywall = showPaywall;

  /// Opens the upgrade offer when a locked duration is touched or a start is
  /// refused by the plan. The real paywall unless a test says otherwise.
  final BlackoutPaywallOpener openPaywall;

  final bool preview;

  @override
  State<BlackoutHeroCard> createState() => _BlackoutHeroCardState();
}

/// Corner radius of the card, shared with the beacon that frames it: the
/// radius of the home's other cards, since Blackout is one of them.
const double blackoutHeroRadius = 20;

/// The card's colours, read from the theme in use (L32).
///
/// Blackout belongs to the home: it is made of the same glass as the cards
/// above it, its eclipse and its ruler are lit with the theme's own light, and
/// it starts with the app's main key. Nothing in it is fixed, so a change of
/// theme recolours it, the light themes included.
@immutable
class _HeroPalette {
  const _HeroPalette._({
    required this.themeId,
    required this.surface,
    required this.border,
    required this.light,
    required this.lightSoft,
    required this.moon,
    required this.label,
    required this.secondary,
    required this.key,
    required this.keyInk,
    required this.charge,
    required this.isLight,
    required this.tick,
  });

  factory _HeroPalette.current() {
    // A grey accent cannot light anything: Carbon's eclipse has a silver
    // corona, as a real one does, drawn in the text colour.
    final mono = AppColors.isMonochromeAccent;
    final key = AppColors.primaryActionFill;
    final ink = AppColors.inkOn(key);
    return _HeroPalette._(
      themeId: AppColors.themeId,
      // The block card's glass, so the two read as one family.
      surface: AppColors.backgroundLight.withValues(alpha: 0.5),
      border: AppColors.glassBorder.withValues(alpha: 0.48),
      light: mono ? AppColors.label : AppColors.accent,
      lightSoft: mono ? AppColors.label : AppColors.accentLight,
      // The moon is the page showing through: the darkest thing on a dark
      // theme, a shade under the card on a light one.
      // A light theme's moon is a faint shade of ink, so it reads as a disc in
      // front of the light and not as a smudge on the glass.
      moon: AppColors.isDark
          ? AppColors.background
          : AppColors.label.withValues(alpha: 0.07),
      label: AppColors.label,
      secondary: AppColors.secondaryLabel,
      key: key,
      keyInk: ink,
      // The key itself, a third of the way toward its label: the charge
      // shows on every theme's key, and a bright edge leads it.
      charge: Color.lerp(key.last, ink, 0.32)!,
      isLight: !AppColors.isDark,
      // On light glass a glowing accent washes out: the marks that must be
      // seen (the lit ticks, the needle) take the accent's deep shade.
      tick: AppColors.isDark
          ? (mono ? AppColors.label : AppColors.accent)
          : AppColors.accentDeep,
    );
  }

  final String themeId;
  final Color surface;
  final Color border;

  /// The eclipse's light, the ruler's lit ticks and the live marks.
  final Color light;
  final Color lightSoft;
  final Color moon;
  final Color label;
  final Color secondary;

  /// The start key: the app's main button.
  final List<Color> key;
  final Color keyInk;

  /// What fills the key while it is held.
  final Color charge;

  final bool isLight;

  /// The lit ticks and the needle of the ruler.
  final Color tick;

  /// A quiet fill or line on the card: the text colour, faint.
  Color quiet(double alpha) => label.withValues(alpha: alpha);

  @override
  bool operator ==(Object other) =>
      other is _HeroPalette && other.themeId == themeId;

  @override
  int get hashCode => themeId.hashCode;
}

/// Hands the card's palette to the pieces drawn inside it.
class _Palette extends InheritedWidget {
  const _Palette({required this.palette, required super.child});

  final _HeroPalette palette;

  static _HeroPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Palette>()?.palette ??
      _HeroPalette.current();

  @override
  bool updateShouldNotify(_Palette oldWidget) => oldWidget.palette != palette;
}

class _BlackoutHeroCardState extends State<BlackoutHeroCard> {
  Timer? _saveWidgetDuration;

  @override
  void initState() {
    super.initState();
    if (widget.preview) return;
    // Before the first frame: the duration and a running session come from the
    // device at once (L39).
    unawaited(context.read<CeoModeProvider>().initialize());
    // The card is read on the home, not only on the Blackout screen: the day's
    // count is read here too, so the locks are right before the first touch.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<CeoModeProvider>().refreshAllowance());
    });
  }

  @override
  void dispose() {
    _saveWidgetDuration?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.preview) {
      return _BlackoutHeroFace(
        selectedMinutes: 30,
        allowance: const BlackoutAllowance(maxMinutes: 30, canStartNow: true),
        session: null,
        interactive: false,
        onOpen: () {},
        onSelect: (_) {},
        onLocked: () {},
        onHold: () {},
      );
    }
    final ceo = context.watch<CeoModeProvider>();
    return _BlackoutHeroFace(
      selectedMinutes: ceo.selectedDurationMinutes,
      allowance: ceo.allowance,
      session: ceo.isSessionActive
          ? _RunningSession(
              clock: ceo.isExitPending
                  ? ceo.exitCountdownLabel
                  : ceo.sessionTimerLabel,
              remainingSeconds: ceo.sessionRemainingSeconds,
              totalSeconds: ceo.selectedDurationMinutes * 60,
              exitPending: ceo.isExitPending,
            )
          : null,
      interactive: true,
      onOpen: _openScreen,
      onSelect: (minutes) => _select(ceo, minutes),
      onLocked: () =>
          widget.openPaywall(context, feature: PaidFeature.blackoutUnlimited),
      onHold: () => _launch(ceo),
    );
  }

  void _openScreen() => context.push('/ceo-mode');

  void _select(CeoModeProvider ceo, int minutes) {
    ceo.setDuration(minutes);
    // The ruler moves step by step under the finger: the home-screen widget is
    // told once it has come to rest.
    _saveWidgetDuration?.cancel();
    _saveWidgetDuration = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(saveBlackoutWidgetDuration(minutes)),
    );
  }

  Future<void> _launch(CeoModeProvider ceo) async {
    // A hold starts the session from here, the first one included: the
    // briefing, said once, comes up first and the session follows it, with no
    // second gesture (see [startBlackoutSession]).
    ceo.setDuration(ceo.selectedDurationMinutes);
    final started = await startBlackoutSession(
      context,
      provider: ceo,
      openPaywall: widget.openPaywall,
    );
    // The running session is shown in full, where it can be left only as the
    // Blackout screen allows.
    if (started && mounted) _openScreen();
  }
}

/// A session under way, as the card shows it.
class _RunningSession {
  const _RunningSession({
    required this.clock,
    required this.remainingSeconds,
    required this.totalSeconds,
    required this.exitPending,
  });

  /// The time left, as the Blackout screen writes it.
  final String clock;
  final int remainingSeconds;
  final int totalSeconds;

  /// The user asked to leave and the exit window is counting down.
  final bool exitPending;

  double get elapsedFraction => totalSeconds <= 0
      ? 0
      : (1 - remainingSeconds / totalSeconds).clamp(0.0, 1.0);
}

/// How much the card can say, from the height it is given. Whatever the
/// density, the card's text starts 16 in, on the same edge as the cards above
/// it on the home.
enum _Density { micro, compact, regular, tall }

/// The sizes of one density. The figure takes what the height allows within
/// its range; everything else is fixed, so the card reads the same at every
/// height of a density.
class _Metrics {
  const _Metrics._({
    required this.density,
    required this.padding,
    required this.titleSize,
    required this.figureSize,
    required this.rulerHeight,
    required this.buttonHeight,
    required this.gap,
  });

  factory _Metrics.forHeight(double height) {
    // The onboarding aperçu and the smallest Android phones: the duration and
    // the hold, without the ruler. The full screen still sets the duration.
    if (height < 222) {
      return const _Metrics._(
        density: _Density.micro,
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12),
        titleSize: 17,
        figureSize: 34,
        rulerHeight: 0,
        buttonHeight: 46,
        gap: 8,
      );
    }
    if (height < 300) {
      return const _Metrics._(
        density: _Density.compact,
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16),
        titleSize: 20,
        figureSize: 48,
        rulerHeight: 46,
        buttonHeight: 52,
        gap: 12,
      );
    }
    if (height < 410) {
      return _Metrics._(
        density: _Density.regular,
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
        titleSize: 22,
        figureSize: (height * 0.21).clamp(64.0, 84.0),
        rulerHeight: 52,
        buttonHeight: 56,
        gap: 16,
      );
    }
    return _Metrics._(
      density: _Density.tall,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 22),
      titleSize: 24,
      figureSize: (height * 0.25).clamp(88.0, 116.0),
      rulerHeight: 56,
      buttonHeight: 60,
      gap: 18,
    );
  }

  final _Density density;
  final EdgeInsets padding;
  final double titleSize;
  final double figureSize;
  final double rulerHeight;
  final double buttonHeight;
  final double gap;

  /// The figure and its end share one line.
  bool get compact => density == _Density.compact || density == _Density.micro;

  bool get showRuler => density != _Density.micro;
}

/// The card itself, drawn from its inputs alone, so the home and the aperçu
/// share one face.
class _BlackoutHeroFace extends StatefulWidget {
  const _BlackoutHeroFace({
    required this.selectedMinutes,
    required this.allowance,
    required this.session,
    required this.interactive,
    required this.onOpen,
    required this.onSelect,
    required this.onLocked,
    required this.onHold,
  });

  /// The duration the next session will use.
  final int selectedMinutes;

  /// What the plan allows: the steps it does not cover carry a lock, and when
  /// the day's session is spent the card says so.
  final BlackoutAllowance allowance;

  /// The session under way, or null when none is running.
  final _RunningSession? session;

  /// False in the aperçu: everything is drawn, nothing answers.
  final bool interactive;

  final VoidCallback onOpen;
  final ValueChanged<int> onSelect;
  final VoidCallback onLocked;

  /// The hold completed, or the launch was asked for by assistive technology.
  final VoidCallback onHold;

  @override
  State<_BlackoutHeroFace> createState() => _BlackoutHeroFaceState();
}

class _BlackoutHeroFaceState extends State<_BlackoutHeroFace>
    with SingleTickerProviderStateMixin {
  /// The slow breath of the corona. Under reduced motion it rests.
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  /// Moves "ends at" on with the clock while the card sits on the screen.
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && widget.session == null) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _breath.stop();
      _breath.value = 0.5;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    // Rebuilt with the theme: the colours below are read from it.
    context.watch<ThemeProvider>();
    final palette = _HeroPalette.current();
    final running = widget.session != null;
    return _Palette(
      palette: palette,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(blackoutHeroRadius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(blackoutHeroRadius),
            border: Border.all(color: palette.border, width: 0.5),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _EclipsePainter(
                    breath: _breath,
                    intensity: running ? 1.35 : 1,
                    palette: palette,
                  ),
                ),
              ),
              // A tap anywhere opens the Blackout screen. The ruler and the
              // button sit inside and keep their own gestures: being deeper,
              // they win the touches that land on them.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.interactive ? widget.onOpen : null,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final metrics = _Metrics.forHeight(box.maxHeight);
                    return Padding(
                      padding: metrics.padding,
                      child: _content(language, metrics),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(LanguageProvider language, _Metrics metrics) {
    final session = widget.session;
    if (session != null) return _running(language, metrics, session);
    if (!widget.allowance.canStartNow) return _spent(language, metrics);
    return _ready(language, metrics);
  }

  /// Nothing running: the duration, the ruler, the hold.
  Widget _ready(LanguageProvider language, _Metrics metrics) {
    final endsAt = DateTime.now().add(
      Duration(minutes: widget.selectedMinutes),
    );
    final endsLabel = language
        .t('l29_bo_ends')
        .replaceFirst('{t}', _clockLabel(language, endsAt));
    final duration = _DurationFigure(
      minutes: widget.selectedMinutes,
      size: metrics.figureSize,
      languageCode: language.languageCode,
    );
    final ends = _EndsLabel(text: endsLabel, compact: metrics.compact);
    final ruler = metrics.showRuler
        ? _DurationRuler(
            options: blackoutDurations,
            selected: widget.selectedMinutes,
            allowance: widget.allowance,
            height: metrics.rulerHeight,
            interactive: widget.interactive,
            semanticsLabel: language.t('l29_bo_duration'),
            valueLabel: (minutes) => blackoutDurationLabel(language, minutes),
            onSelect: widget.onSelect,
            onLocked: widget.onLocked,
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: language.t('l29_bo_title'),
          subtitle: metrics.compact ? null : language.t('l29_bo_subtitle'),
          size: metrics.titleSize,
          settingsLabel: language.t('l29_bo_settings'),
          onOpen: widget.interactive ? widget.onOpen : null,
        ),
        Expanded(
          child: metrics.compact
              // The figure and its ruler are one group, centred in the room
              // the card has: given more than its compact face needs, the card
              // spreads it above and below them, not all under the title.
              // Given a few points less (the bottom of the compact range), the
              // group shrinks a little rather than spilling over the key.
              ? LayoutBuilder(
                  builder: (context, room) => Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: room.maxWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Centred, as the ruler and the button under it are.
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                duration,
                                const SizedBox(width: 14),
                                ends,
                              ],
                            ),
                            ?ruler,
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [duration, const SizedBox(height: 6), ends],
                  ),
                ),
        ),
        if (!metrics.compact) ?ruler,
        SizedBox(height: metrics.gap),
        _HoldButton(
          label: language.t('l28_hold_to_start'),
          hint: language.t('l29_bo_hold_hint'),
          semanticsValue: blackoutDurationLabel(
            language,
            widget.selectedMinutes,
          ),
          height: metrics.buttonHeight,
          enabled: widget.interactive,
          onTap: widget.onOpen,
          onComplete: widget.onHold,
        ),
      ],
    );
  }

  /// A session under way: the time left, its end, and the way back into it.
  Widget _running(
    LanguageProvider language,
    _Metrics metrics,
    _RunningSession session,
  ) {
    final p = _HeroPalette.current();
    final endsAt = DateTime.now().add(
      Duration(seconds: session.remainingSeconds),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: language.t('l29_bo_title'),
          subtitle: null,
          size: metrics.titleSize,
          badge: language.t(
            session.exitPending ? 'l29_bo_exiting' : 'l29_bo_running',
          ),
          settingsLabel: language.t('l28_open_session'),
          onOpen: widget.onOpen,
        ),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // "1:24:13" is wider than any duration: the clock alone may
                // come down to the width, never the rest of the card.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    session.clock,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: metrics.figureSize,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -metrics.figureSize * 0.03,
                      color: p.label,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                if (!session.exitPending)
                  _EndsLabel(
                    text: language
                        .t('l29_bo_ends')
                        .replaceFirst('{t}', _clockLabel(language, endsAt)),
                    compact: metrics.compact,
                  ),
              ],
            ),
          ),
        ),
        _ProgressLine(fraction: session.elapsedFraction),
        SizedBox(height: metrics.gap),
        _CardButton(
          label: language.t('l28_open_session'),
          icon: CupertinoIcons.arrow_up_right,
          height: metrics.buttonHeight,
          filled: false,
          onTap: widget.onOpen,
        ),
      ],
    );
  }

  /// The free plan's session of the day is spent: the card says when the
  /// next one comes, and offers the plan that has no limit.
  Widget _spent(LanguageProvider language, _Metrics metrics) {
    final p = _HeroPalette.current();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // No promise line here: nothing is locked until tomorrow.
        _Header(
          title: language.t('l29_bo_title'),
          subtitle: null,
          size: metrics.titleSize,
          settingsLabel: language.t('l29_bo_settings'),
          onOpen: widget.interactive ? widget.onOpen : null,
        ),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: metrics.compact ? 32 : 40,
                  height: metrics.compact ? 32 : 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    // The day's session done: a mark in the theme's light, not a
                    // grey that reads as switched off.
                    color: p.light.withValues(alpha: 0.14),
                  ),
                  child: Icon(
                    CupertinoIcons.checkmark_alt,
                    size: metrics.compact ? 16 : 20,
                    color: p.tick,
                  ),
                ),
                SizedBox(height: metrics.compact ? 8 : 14),
                Text(
                  language.t('l29_bo_done_title'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: metrics.compact ? 20 : 24,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: p.label,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  language.t('l29_bo_done_next'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: p.secondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        _CardButton(
          label: language.t('l29_bo_unlock'),
          icon: CupertinoIcons.lock_open_fill,
          height: metrics.buttonHeight,
          filled: true,
          onTap: widget.interactive ? widget.onLocked : null,
        ),
      ],
    );
  }
}

/// A time of day as the user's language writes it: 19:24, or 7:24 PM.
String _clockLabel(LanguageProvider language, DateTime time) {
  final minutes = time.minute.toString().padLeft(2, '0');
  if (language.languageCode == 'en') {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    return '$hour:$minutes ${time.hour < 12 ? 'AM' : 'PM'}';
  }
  return '${time.hour.toString().padLeft(2, '0')}:$minutes';
}

/// The title of the card, its one-line promise, and the way to the full
/// Blackout screen. While a session runs, a badge says so.
class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.subtitle,
    required this.size,
    required this.settingsLabel,
    required this.onOpen,
    this.badge,
  });

  final String title;
  final String? subtitle;
  final double size;
  final String settingsLabel;
  final VoidCallback? onOpen;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    final subtitle = this.subtitle;
    final badge = this.badge;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The title needs no gesture of its own: a tap anywhere on the card
        // opens the Blackout screen.
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: size,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: p.label,
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(width: 10),
                    _LiveBadge(label: badge),
                  ],
                ],
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                    color: p.secondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Semantics(
          button: true,
          label: settingsLabel,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen,
            // 44 points to touch, drawn smaller: it is the second way in.
            child: SizedBox(
              width: 44,
              height: 44,
              child: Align(
                alignment: Alignment.topRight,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.quiet(0.07),
                    border: Border.all(color: p.quiet(0.12), width: 0.6),
                  ),
                  child: Icon(
                    CupertinoIcons.slider_horizontal_3,
                    size: 16,
                    color: p.label,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "In progress", with a dot.
class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: p.light.withValues(alpha: 0.14),
        border: Border.all(color: p.light.withValues(alpha: 0.35), width: 0.6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(shape: BoxShape.circle, color: p.light),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.lightSoft,
            ),
          ),
        ],
      ),
    );
  }
}

/// The duration, large: figures in white, units smaller and dimmer.
class _DurationFigure extends StatelessWidget {
  const _DurationFigure({
    required this.minutes,
    required this.size,
    required this.languageCode,
  });

  final int minutes;
  final double size;
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    final figure = TextStyle(
      fontSize: size,
      height: 1,
      fontWeight: FontWeight.w700,
      letterSpacing: -size * 0.035,
      color: p.label,
      // Proportional figures: a tabular "1" stands in a wide cell and leaves
      // a hole before its unit. The value changes by steps, not by ticks.
    );
    final unit = TextStyle(
      fontSize: size * 0.4,
      height: 1,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3,
      color: p.secondary,
    );
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    final english = languageCode == 'en';
    final spans = <InlineSpan>[
      if (hours == 0) ...[
        TextSpan(text: '$rest', style: figure),
        TextSpan(text: ' min', style: unit),
      ] else ...[
        TextSpan(text: '$hours', style: figure),
        TextSpan(text: english ? 'h' : ' h', style: unit),
        if (rest > 0) ...[
          TextSpan(text: ' ', style: unit),
          TextSpan(text: rest.toString().padLeft(2, '0'), style: figure),
        ],
      ],
    ];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 120),
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: Text.rich(
        TextSpan(children: spans),
        key: ValueKey(minutes),
        maxLines: 1,
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// "Ends at 19:24": what the user agrees to, quieter than the figure above it.
class _EndsLabel extends StatelessWidget {
  const _EndsLabel({required this.text, required this.compact});

  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    return Text(
      text,
      maxLines: 1,
      style: TextStyle(
        fontSize: compact ? 14 : 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: p.label.withValues(alpha: 0.7),
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// The ruler that sets the duration, as a dial: the needle stands still in the
/// middle and the ruler moves under it, a tick every five minutes, a step
/// every quarter hour, a label every half hour. Drag it, or touch a step.
///
/// The steps beyond the plan stay on the ruler, dimmed past a lock and the
/// plan's name: pushed there, the ruler stretches a little and comes back;
/// touched there, it opens the offer.
class _DurationRuler extends StatefulWidget {
  const _DurationRuler({
    required this.options,
    required this.selected,
    required this.allowance,
    required this.height,
    required this.interactive,
    required this.semanticsLabel,
    required this.valueLabel,
    required this.onSelect,
    required this.onLocked,
  });

  final List<int> options;
  final int selected;
  final BlackoutAllowance allowance;
  final double height;
  final bool interactive;
  final String semanticsLabel;
  final String Function(int minutes) valueLabel;
  final ValueChanged<int> onSelect;
  final VoidCallback onLocked;

  @override
  State<_DurationRuler> createState() => _DurationRulerState();
}

class _DurationRulerState extends State<_DurationRuler>
    with TickerProviderStateMixin {
  /// Points between two quarter-hour steps.
  static const double _spacing = 32;

  /// Where the ruler stands under the needle, in steps. Between two steps
  /// while it moves, on one when it rests.
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: _indexOf(widget.selected).toDouble(),
  );

  /// The lock pulses when the ruler is pushed into it.
  late final AnimationController _bump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  bool _dragging = false;

  /// The finger's position in steps, before the stretch past the ends.
  double _raw = 0;

  /// Set once a drag has pushed into the lock, so it pulses once per push.
  bool _pushedLock = false;

  late int _reported = _indexOf(widget.selected);

  @override
  void didUpdateWidget(covariant _DurationRuler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dragging) return;
    // Moved from elsewhere (the Blackout screen, the plan's limit): the
    // ruler follows.
    final index = _indexOf(widget.selected);
    _reported = index;
    if (!_position.isAnimating && (_position.value - index).abs() > 0.01) {
      _settleTo(index);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _bump.dispose();
    super.dispose();
  }

  /// The step closest to [minutes].
  int _indexOf(int minutes) {
    var best = 0;
    for (var i = 1; i < widget.options.length; i++) {
      if ((widget.options[i] - minutes).abs() <
          (widget.options[best] - minutes).abs()) {
        best = i;
      }
    }
    return best;
  }

  /// The last step the plan allows.
  int get _lastAllowed {
    if (widget.allowance.isUnlimited) return widget.options.length - 1;
    final index = widget.options.lastIndexWhere(
      widget.allowance.allowsDuration,
    );
    return index >= 0 ? index : 0;
  }

  void _settleTo(int index) {
    _position.animateTo(
      index.toDouble(),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _report(int index) {
    if (index == _reported) return;
    _reported = index;
    HapticFeedback.selectionClick();
    widget.onSelect(widget.options[index]);
  }

  /// Past either end the ruler follows the finger at a third of its pace.
  double _stretch(double raw) {
    final last = _lastAllowed.toDouble();
    if (raw > last) return last + (raw - last) * 0.3;
    if (raw < 0) return raw * 0.3;
    return raw;
  }

  void _dragStart(DragStartDetails details) {
    _dragging = true;
    _pushedLock = false;
    _position.stop();
    _raw = _position.value;
  }

  void _dragUpdate(DragUpdateDetails details) {
    _raw -= details.delta.dx / _spacing;
    _position.value = _stretch(_raw);
    _report(_position.value.round().clamp(0, _lastAllowed));
    final locked = _lastAllowed < widget.options.length - 1;
    if (locked && !_pushedLock && _raw > _lastAllowed + 0.6) {
      _pushedLock = true;
      HapticFeedback.mediumImpact();
      _bump.forward(from: 0);
    }
  }

  void _dragEnd(DragEndDetails details) {
    _dragging = false;
    // A flick carries the ruler on a little, then it rests on a step.
    final projected =
        _position.value - details.velocity.pixelsPerSecond.dx / _spacing * 0.12;
    final target = projected.round().clamp(0, _lastAllowed);
    _report(target);
    _settleTo(target);
  }

  void _tap(TapUpDetails details, double width) {
    final index =
        (_position.value + (details.localPosition.dx - width / 2) / _spacing)
            .round();
    if (index < 0 || index >= widget.options.length) return;
    if (index > _lastAllowed) {
      _bump.forward(from: 0);
      widget.onLocked();
      return;
    }
    _report(index);
    _settleTo(index);
  }

  void _step(int direction) {
    final next = _reported + direction;
    if (next < 0 || next >= widget.options.length) return;
    if (next > _lastAllowed) {
      widget.onLocked();
      return;
    }
    _report(next);
    _settleTo(next);
  }

  @override
  Widget build(BuildContext context) {
    final index = _reported;
    final labels = <int, String>{
      for (var i = 0; i < widget.options.length; i++)
        if (_labelled(widget.options[i])) i: _shortLabel(widget.options[i]),
    };
    final fontFamily = DefaultTextStyle.of(context).style.fontFamily;
    return Semantics(
      slider: true,
      label: widget.semanticsLabel,
      value: widget.valueLabel(widget.options[index]),
      increasedValue: index + 1 < widget.options.length
          ? widget.valueLabel(widget.options[index + 1])
          : null,
      decreasedValue: index > 0
          ? widget.valueLabel(widget.options[index - 1])
          : null,
      onIncrease: widget.interactive ? () => _step(1) : null,
      onDecrease: widget.interactive ? () => _step(-1) : null,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: widget.interactive
                ? (details) => _tap(details, width)
                : null,
            onHorizontalDragStart: widget.interactive ? _dragStart : null,
            onHorizontalDragUpdate: widget.interactive ? _dragUpdate : null,
            onHorizontalDragEnd: widget.interactive ? _dragEnd : null,
            child: AnimatedBuilder(
              animation: Listenable.merge([_position, _bump]),
              builder: (context, _) => CustomPaint(
                size: Size(width, widget.height),
                painter: _RulerPainter(
                  fontFamily: fontFamily,
                  position: _position.value,
                  spacing: _spacing,
                  count: widget.options.length,
                  lastAllowed: _lastAllowed,
                  labels: labels,
                  bump: _bump.value,
                  palette: _Palette.of(context),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// The steps that carry a label: the first, then every half hour.
  static bool _labelled(int minutes) => minutes == 15 || minutes % 30 == 0;

  static String _shortLabel(int minutes) {
    if (minutes < 60) return '$minutes';
    final rest = minutes % 60;
    return rest == 0 ? '${minutes ~/ 60}h' : '${minutes ~/ 60}h$rest';
  }
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({
    required this.fontFamily,
    required this.position,
    required this.spacing,
    required this.count,
    required this.lastAllowed,
    required this.labels,
    required this.bump,
    required this.palette,
  });

  /// The card's colours: the ticks are lit with the theme's light.
  final _HeroPalette palette;

  /// Five-minute ticks in a quarter-hour step.
  static const int _ticksPerStep = 3;

  /// The app's text face: a painter does not inherit it.
  final String? fontFamily;
  final double position;
  final double spacing;
  final int count;
  final int lastAllowed;
  final Map<int, String> labels;
  final double bump;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    const labelRow = 13.0;
    final tickBase = size.height - labelRow - 7;
    final major = math.min(18.0, tickBase - 8);
    final step = major * 0.62;
    final minor = major * 0.36;
    final center = size.width / 2;
    final half = size.width / 2;
    final selected = position.round().clamp(0, count - 1);

    // The ruler fades out toward both edges, as a dial turning away.
    double fade(double x) => (1 - math.pow((x - center).abs() / half, 2.4))
        .clamp(0.0, 1.0)
        .toDouble();

    for (var k = 0; k <= (count - 1) * _ticksPerStep; k++) {
      final at = k / _ticksPerStep;
      final x = center + (at - position) * spacing;
      final visibility = fade(x);
      if (visibility <= 0) continue;
      final onStep = k % _ticksPerStep == 0;
      final labelled = onStep && labels.containsKey(k ~/ _ticksPerStep);
      final locked = at > lastAllowed + 1e-6;
      final lit = !locked && at <= position + 1e-6;
      final Color color;
      final double alpha;
      if (lit) {
        color = p.tick;
        alpha = onStep ? 0.95 : 0.55;
      } else if (locked) {
        // Still the ruler, a step back: what Pro adds is visible, not hidden.
        color = p.label;
        alpha = onStep ? 0.24 : 0.1;
      } else {
        color = p.label;
        alpha = onStep ? 0.5 : 0.24;
      }
      final height = labelled ? major : (onStep ? step : minor);
      canvas.drawLine(
        Offset(x, tickBase - height),
        Offset(x, tickBase),
        Paint()
          ..color = color.withValues(alpha: alpha * visibility)
          ..strokeWidth = onStep ? 2 : 1.2
          ..strokeCap = StrokeCap.round,
      );
    }

    // The labels, dimmed past the plan, and in place of the first one the
    // plan does not allow, the lock and the plan's name.
    final labelTop = tickBase + 7;
    var lockDrawn = false;
    final sortedLabels = labels.keys.toList()..sort();
    for (final index in sortedLabels) {
      final x = center + (index - position) * spacing;
      final visibility = fade(x);
      if (index > lastAllowed && !lockDrawn) {
        lockDrawn = true;
        _drawLock(canvas, x, labelTop, visibility);
        continue;
      }
      if (visibility <= 0) continue;
      final locked = index > lastAllowed;
      final isSelected = index == selected && !locked;
      _drawText(
        canvas,
        labels[index]!,
        Offset(x, labelTop),
        TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          height: 1,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          color: (isSelected ? p.label : p.secondary).withValues(
            alpha: visibility * (locked ? 0.62 : 1),
          ),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }

    // The needle, still in the middle.
    final needle = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        center - 1.75,
        tickBase - major - 7,
        center + 1.75,
        tickBase + 2,
      ),
      const Radius.circular(2),
    );
    // A glow only where it reads as light: on light glass it only fades it.
    if (!p.isLight) {
      canvas.drawRRect(
        needle.inflate(3),
        Paint()
          ..color = p.light.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawRRect(needle, Paint()..color = p.isLight ? p.tick : p.lightSoft);
  }

  void _drawLock(Canvas canvas, double x, double top, double visibility) {
    final p = palette;
    if (visibility <= 0) return;
    final pulse = math.sin(bump * math.pi);
    final color = Color.lerp(
      p.label.withValues(alpha: 0.8),
      p.label,
      pulse,
    )!.withValues(alpha: (0.8 + 0.2 * pulse) * visibility);
    final lock = CupertinoIcons.lock_fill;
    final painter = TextPainter(
      text: TextSpan(
        children: [
          TextSpan(
            text: String.fromCharCode(lock.codePoint),
            style: TextStyle(
              fontFamily: lock.fontFamily,
              package: lock.fontPackage,
              fontSize: 10 * (1 + 0.2 * pulse),
              height: 1,
              color: color,
            ),
          ),
          TextSpan(
            text: ' Pro',
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: 12,
              height: 1,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(x - painter.width / 2, top));
  }

  void _drawText(Canvas canvas, String text, Offset center, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(center.dx - painter.width / 2, center.dy));
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.position != position ||
      old.lastAllowed != lastAllowed ||
      old.count != count ||
      old.bump != bump ||
      old.fontFamily != fontFamily ||
      old.palette != palette ||
      old.labels.length != labels.length;
}

/// The start: a press held for a second, the button filling as it goes.
///
/// A tap opens the Blackout screen, like a tap anywhere else on the card. A
/// press held past [_tapLimit] is a hold: let go before the end, it runs back
/// and the button says to hold; held to the end, the session starts.
class _HoldButton extends StatefulWidget {
  const _HoldButton({
    required this.label,
    required this.hint,
    required this.semanticsValue,
    required this.height,
    required this.enabled,
    required this.onTap,
    required this.onComplete,
  });

  final String label;
  final String hint;
  final String semanticsValue;
  final double height;
  final bool enabled;

  /// A tap: the Blackout screen opens.
  final VoidCallback onTap;

  /// The hold went to the end: the session starts.
  final VoidCallback onComplete;

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton>
    with TickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..addStatusListener(_onHoldStatus);

  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  /// A release sooner than this is a tap, not a hold let go.
  static const Duration _tapLimit = Duration(milliseconds: 250);

  bool _hinting = false;
  Timer? _hintTimer;

  /// A press is under way.
  bool _pressing = false;

  /// The press became a hold: the light tick has been felt.
  Timer? _holdTick;

  /// This press already started the session: its release does nothing more.
  bool _fired = false;

  @override
  void dispose() {
    _hintTimer?.cancel();
    _holdTick?.cancel();
    _hold.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _onHoldStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    HapticFeedback.heavyImpact();
    _fired = true;
    _hold.value = 0;
    widget.onComplete();
  }

  void _down() {
    if (!widget.enabled) return;
    _pressing = true;
    _fired = false;
    _hold.forward(from: 0);
    // Felt once the press has lasted longer than a tap: the hold has begun.
    _holdTick?.cancel();
    _holdTick = Timer(_tapLimit, HapticFeedback.lightImpact);
  }

  void _up() {
    final pressing = _pressing;
    _pressing = false;
    _holdTick?.cancel();
    if (!widget.enabled || !pressing || _fired) return;
    // How long the press lasted, read from the charge itself: it has run for
    // exactly that long since the finger came down.
    final held = _hold.duration! * _hold.value;
    _hold.animateBack(0, duration: const Duration(milliseconds: 240));
    if (held < _tapLimit) {
      widget.onTap();
      return;
    }
    // A hold let go before the end: nothing starts, and the button says why.
    _shake.forward(from: 0);
    setState(() => _hinting = true);
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _hinting = false);
    });
  }

  /// The finger slid away or the system took the touch: nothing happens.
  void _cancel() {
    _pressing = false;
    _holdTick?.cancel();
    if (!widget.enabled || _fired) return;
    _hold.animateBack(0, duration: const Duration(milliseconds: 240));
  }

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    final ink = p.keyInk;
    return Semantics(
      button: true,
      label: widget.label,
      value: widget.semanticsValue,
      onTap: widget.enabled ? widget.onTap : null,
      onLongPress: widget.enabled ? widget.onComplete : null,
      // A tap recogniser rather than raw pointers: it takes the touch from the
      // card's own tap, and gives it up if the finger slides away. It has no
      // deadline, so it follows a press held for as long as the user holds.
      // In the aperçu, where it answers nothing, the key is drawn quieter, so
      // it never outshouts the real button of the screen around it.
      child: Opacity(
        opacity: widget.enabled ? 1 : 0.5,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: (_) => _down(),
          onTapUp: (_) => _up(),
          onTapCancel: _cancel,
          child: AnimatedBuilder(
            animation: Listenable.merge([_hold, _shake]),
            builder: (context, child) {
              final shake = _shake.value;
              final dx = math.sin(shake * math.pi * 5) * 7 * (1 - shake);
              final press = math.min(1.0, _hold.value * 5);
              return Transform.translate(
                offset: Offset(dx, 0),
                child: Transform.scale(
                  scale: 1 - 0.025 * press,
                  child: Container(
                    height: widget.height,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: p.key,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: p.light.withValues(
                            alpha: 0.28 + 0.2 * _hold.value,
                          ),
                          blurRadius: 22,
                          offset: const Offset(0, 8),
                          spreadRadius: -8,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // The charge, filling from the left, led by a bright
                          // edge so its progress reads on every theme's key.
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: _hold.value,
                              heightFactor: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      p.charge,
                                      Color.lerp(p.charge, p.key.first, 0.25)!,
                                    ],
                                  ),
                                  border: _hold.value > 0.01
                                      ? Border(
                                          right: BorderSide(
                                            width: 2,
                                            color:
                                                p.charge.computeLuminance() >
                                                    0.35
                                                ? p.keyInk.withValues(
                                                    alpha: 0.55,
                                                  )
                                                : AppColors.white.withValues(
                                                    alpha: 0.85,
                                                  ),
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          ),
                          // The lit top edge of a raised key.
                          Align(
                            alignment: Alignment.topCenter,
                            child: Container(height: 1, color: p.quiet(0.5)),
                          ),
                          child!,
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                // Brought down only where the card itself is small, as in the
                // onboarding aperçu: on a phone the label always fits.
                child: Padding(
                  key: ValueKey(_hinting),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _hinting ? widget.hint : widget.label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: ink,
                      ),
                    ),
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

/// A plain button of the card: the amber key, or the dark one beside it.
class _CardButton extends StatelessWidget {
  const _CardButton({
    required this.label,
    required this.icon,
    required this.height,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final double height;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    final color = filled ? p.keyInk : p.label;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: filled
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: p.key,
                  )
                : null,
            color: filled ? null : p.quiet(0.07),
            border: filled
                ? null
                : Border.all(color: p.quiet(0.14), width: 0.6),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: color,
                ),
              ),
              const SizedBox(width: 8),
              Icon(icon, size: 16, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// How much of the session has gone.
class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 4,
        width: double.infinity,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: p.quiet(0.1))),
            FractionallySizedBox(
              widthFactor: fraction,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [p.light, p.lightSoft]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The eclipse in the top corner: a dark disc, the corona glowing around it,
/// and the bright bead where the light breaks through, turned toward the
/// figure. It breathes slowly, and burns brighter while a session runs.
class _EclipsePainter extends CustomPainter {
  _EclipsePainter({
    required this.breath,
    required this.intensity,
    required this.palette,
  }) : super(repaint: breath);

  final Animation<double> breath;
  final double intensity;

  /// The theme's light for the corona, the page's dark for the moon.
  final _HeroPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    // Sized by the shorter side, so on a short card the rim stays in the
    // corner instead of running behind the figure.
    final r = math.min(size.width * 0.5, size.height * 0.6);
    final center = Offset(size.width + r * 0.08, -r * 0.42);
    final reach = r * 1.9;
    final glow = ((p.isLight ? 0.4 : 0.3) + 0.1 * breath.value) * intensity;

    canvas.drawCircle(
      center,
      reach,
      Paint()
        ..shader = RadialGradient(
          colors: [
            p.light.withValues(alpha: glow),
            p.light.withValues(alpha: glow * 0.28),
            p.light.withValues(alpha: glow * 0.08),
            p.light.withValues(alpha: 0),
          ],
          stops: [r / reach, (r * 1.12) / reach, (r * 1.45) / reach, 1],
        ).createShader(Rect.fromCircle(center: center, radius: reach)),
    );

    // The moon itself, a shade under the surface: a silhouette lit from
    // behind, not a hole in the card.
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.3, -0.3),
          colors: [
            p.moon,
            p.moon.withValues(alpha: p.moon.a * 0.82),
          ],
          stops: const [0.6, 1],
        ).createShader(Rect.fromCircle(center: center, radius: r))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );

    // The rim: light only on the side facing the card, soft, brightest where
    // the light breaks through, and no hard line anywhere.
    const bead = 2.35; // radians, toward the lower left
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, p.isLight ? 0.7 : 1.4)
        ..shader = SweepGradient(
          colors: [
            p.lightSoft.withValues(alpha: 0),
            p.lightSoft.withValues(alpha: 0.22),
            p.lightSoft.withValues(alpha: 0.75 * intensity),
            p.lightSoft.withValues(alpha: 0.22),
            p.lightSoft.withValues(alpha: 0),
          ],
          stops: const [0.2, 0.3, 0.375, 0.47, 0.6],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );

    final beadAt = center + Offset(math.cos(bead), math.sin(bead)) * r;
    canvas.drawCircle(
      beadAt,
      18,
      Paint()
        ..color = p.light.withValues(alpha: 0.32 * intensity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
  }

  @override
  bool shouldRepaint(_EclipsePainter old) =>
      old.intensity != intensity || old.palette != palette;
}
