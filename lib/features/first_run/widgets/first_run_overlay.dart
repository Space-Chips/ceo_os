import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/narrator_language_toggle.dart';
import '../../../core/services/premium_onboarding_prompt_service.dart';
import '../../../components/typing_narrator.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../control_center_setup/control_center_setup_models.dart';
import '../first_run_controller.dart';
import '../first_run_models.dart';
import 'first_run_beacon.dart';

/// The first-run checklist, as a compact panel laid over the product.
///
/// Modelled on the Stripe onboarding checklist, and on one principle above all:
/// **the product stays visible and usable**. The previous version took the whole
/// screen, which turned an accompaniment into a tunnel — the user could no
/// longer see the menu, and the guide did the navigating for them.
///
/// So: a small card that never covers the navigation. It says what is left,
/// points at the current step, and lets the user click it themselves.
///
/// It can be **dragged anywhere** and **folded to a single line**. Whatever
/// corner we chose was the wrong one on some screen, and a companion that hides
/// the thing it is pointing at has failed at its one job — so where it sits is
/// the user's call, not ours.
///
/// There is no "dismiss": it folds to a line and stays within reach until the
/// guide is finished. Hiding it outright would need a way back in, and a guide
/// you have to go looking for is a guide nobody finishes.
///
/// And no "skip": every line is something the user needs in order to use the
/// app they chose, so there is nothing here worth letting them wave away.
///
/// And no shortcut button. The panel says *what* is left; the real control on
/// the real screen blinks (see [FirstRunBeacon]) to say *where*. A button that
/// jumps straight there would spare the user the click and teach them nothing —
/// they'd finish the guide without ever learning the app.
class FirstRunOverlay extends StatefulWidget {
  final FirstRunController controller;
  final bool isFr;

  const FirstRunOverlay({
    super.key,
    required this.controller,
    required this.isFr,
  });

  @override
  State<FirstRunOverlay> createState() => _FirstRunOverlayState();
}

class _FirstRunOverlayState extends State<FirstRunOverlay> {
  bool _collapsed = false;

  /// The step the panel was pointing at last time it was built.
  ///
  /// Kept so that a change can be told apart from a first appearance: the first
  /// tells us a mission was just completed, the second that the guide has only
  /// just opened. Both deserve a word before the next instruction.
  FirstRunStep? _lastNext;
  bool _sawFirstStep = false;

  /// What the narrator is saying *instead of* the next instruction, right now.
  ///
  /// The panel used to hold one line — the instruction — and swap it the
  /// instant a mission was ticked, so finishing something was answered by being
  /// sent somewhere else. This is the beat in between: an acknowledgement of
  /// what was just done, or, at the very start, an opening that is not an order.
  String? _interlude;
  Timer? _interludeTimer;

  /// Where the user put it. Null until they move it, so the panel follows the
  /// resting corner while it changes height on its own.
  Offset? _offset;
  final GlobalKey _panelKey = GlobalKey();
  final GlobalKey _rootKey = GlobalKey();

  bool get _isFr => widget.isFr;

  String _title(FirstRunStep step) => switch (step) {
    FirstRunStep.addApp => _isFr ? 'Choisir une app' : 'Pick an app',
    FirstRunStep.habitGoal => _isFr ? 'Créer un objectif' : 'Create a goal',
    FirstRunStep.habitCreate => _isFr ? 'Créer une habitude' : 'Create a habit',
    FirstRunStep.habitGrid => _isFr ? 'Voir ta semaine' : 'See your week',
    FirstRunStep.taskCreate => _isFr ? 'Ajouter une tâche' : 'Add a task',
    FirstRunStep.taskMatrix => _isFr ? 'Voir la matrice' : 'See the matrix',
    FirstRunStep.eventCreate => _isFr ? 'Poser un créneau' : 'Book a slot',
    FirstRunStep.screenTimeUsage =>
      _isFr ? "Voir ton temps d'écran" : 'See your screen time',
    FirstRunStep.blockApp => _isFr ? 'Bloquer une app' : 'Block an app',
    FirstRunStep.blockSite => _isFr ? 'Bloquer un site' : 'Block a website',
    FirstRunStep.openBlackout => _isFr ? 'Ouvrir Blackout' : 'Open Blackout',
    FirstRunStep.blackoutSession =>
      _isFr ? 'Faire ta première session' : 'Run your first session',
    FirstRunStep.openRank => _isFr ? 'Voir ton rang' : 'See your rank',
    FirstRunStep.dashboard =>
      _isFr ? 'Ouvrir ton dashboard' : 'Open your dashboard',
  };

  /// The guide's last words.
  ///
  /// The final mission earns Bronze whether or not the user put Screen time on
  /// their home — Blackout is its own screen. But the rank itself is only
  /// reachable *from* that app, so someone without it would be handed a reward
  /// with nowhere to go and see it. They are told where it lives instead; that
  /// is the whole difference between the two endings.
  String get _farewell {
    if (widget.controller.hasModule(MainModule.screenTime)) {
      return _isFr
          ? 'Tout est en place. À toi de jouer.'
          : "It's all set up. Over to you.";
    }
    return _isFr
        ? "Première session faite. Tes rangs sont dans l'app Temps d'écran."
        : 'First session done. Your ranks live in the Screen time app.';
  }

  /// The checklist groups the user's missions under the app they belong to, so
  /// each one has to be called what that app is called on the home menu and in
  /// the setup that named it. Taken from the catalog rather than spelled out
  /// again: the three copies of these four names had already drifted apart.
  String _moduleName(MainModule module) => ControlCenterModuleItem(
    module,
  ).localizedTitle(context.watch<LanguageProvider>());

  String _groupTitle(FirstRunGroup group) => switch (group) {
    FirstRunGroup.setup => _isFr ? 'Ton centre' : 'Your center',
    FirstRunGroup.habits => _moduleName(MainModule.habits),
    FirstRunGroup.todo => _moduleName(MainModule.todo),
    FirstRunGroup.schedule => _moduleName(MainModule.schedule),
    FirstRunGroup.screenTime => _moduleName(MainModule.screenTime),
    FirstRunGroup.blackout => context.watch<LanguageProvider>().t(
      'first_run_group_blackout',
    ),
    FirstRunGroup.finish => _isFr ? 'Pour finir' : 'To finish',
  };

  /// Publishes what the beacons should blink on. Done after the frame so the
  /// notifier is never written to mid-build.
  void _publishTarget(FirstRunStep? step) {
    if (firstRunTarget.value == step) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) firstRunTarget.value = step;
    });
  }

  @override
  void initState() {
    super.initState();
    // The panel does not rebuild on its own when the sheet closes: the
    // checklist has not changed, only what is on top of it has.
    PremiumOnboardingPromptService.isShowing.addListener(_onCoverChanged);
  }

  void _onCoverChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    PremiumOnboardingPromptService.isShowing.removeListener(_onCoverChanged);
    _interludeTimer?.cancel();
    firstRunTarget.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    if (controller.isHidden) {
      _publishTarget(null);
      return const SizedBox.shrink();
    }
    // Collapsed or not, the guide keeps pointing — folding the panel away
    // shouldn't take the guidance with it.
    _publishTarget(controller.nextStep);

    // Narrow on purpose: it is a companion, not a sheet. Capped rather than
    // stretched so it never reads as a second screen.
    //
    // Positioned by the user, not by us: whatever corner we pick is the wrong
    // one on some screen, and the panel's whole job is to *not* be in the way.
    // It can be dragged anywhere and folded to a single line.
    return Stack(
      key: _rootKey,
      children: [
        Positioned(
          // Until it is moved it hangs off the bottom-left, which needs no
          // measurement. Once moved it is anchored by the point the user chose.
          left: _offset?.dx ?? 12,
          top: _offset?.dy,
          bottom: _offset == null ? 12 : null,
          child: GestureDetector(
            behavior: HitTestBehavior.deferToChild,
            onPanStart: (_) => _offset ??= _currentTopLeft(),
            onPanUpdate: _onDrag,
            child: ConstrainedBox(
              key: _panelKey,
              constraints: const BoxConstraints(maxWidth: 288),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomLeft,
                child: controller.isFinished
                    ? _done(controller)
                    : (_collapsed ? _bar(controller) : _panel(controller)),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Where the panel is right now, in this overlay's own coordinates.
  ///
  /// Read in a gesture callback, never during build — the render tree has no
  /// size yet while it is being built, and asking for one there throws.
  Offset? _currentTopLeft() {
    final panel = _panelKey.currentContext?.findRenderObject();
    final root = _rootKey.currentContext?.findRenderObject();
    if (panel is! RenderBox || root is! RenderBox) return null;
    return root.globalToLocal(panel.localToGlobal(Offset.zero));
  }

  void _onDrag(DragUpdateDetails details) {
    final panel = _panelKey.currentContext?.findRenderObject();
    final root = _rootKey.currentContext?.findRenderObject();
    if (panel is! RenderBox || root is! RenderBox) return;
    final from = _offset ?? _currentTopLeft();
    if (from == null) return;
    final size = panel.size;
    final bounds = root.size;
    // Clamped so a shove at a corner cannot post it off the screen — the guide
    // has to stay reachable, and there is no other way back to it.
    setState(() {
      _offset = Offset(
        (from.dx + details.delta.dx).clamp(
          8.0,
          math.max(8.0, bounds.width - size.width - 8),
        ),
        (from.dy + details.delta.dy).clamp(
          8.0,
          math.max(8.0, bounds.height - size.height - 8),
        ),
      );
    });
  }

  BoxDecoration get _surface => BoxDecoration(
    borderRadius: BorderRadius.circular(20),
    color: AppColors.backgroundLight.withValues(alpha: 0.97),
    border: Border.all(
      color: AppColors.glassBorder.withValues(alpha: 0.45),
      width: 0.6,
    ),
    boxShadow: [
      BoxShadow(
        color: CupertinoColors.black.withValues(alpha: 0.38),
        blurRadius: 26,
        offset: const Offset(0, 10),
        spreadRadius: -6,
      ),
    ],
  );

  /// Folded: one line. The step to do, the count, and a way back — nothing
  /// that could cover anything.
  Widget _bar(FirstRunController controller) {
    final next = controller.nextStep;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _collapsed = false),
      child: Container(
        // Same identity open or folded: it is one companion in two sizes.
        key: const ValueKey('first-run-panel'),
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
        decoration: _surface,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const NarratorMark(size: 18),
            const SizedBox(width: 9),
            Flexible(
              child: Text(
                next == null ? '' : _title(next),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.callout.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.label,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${controller.doneCount}/${controller.actionCount}',
              style: AppTypography.mono.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.tertiaryLabel,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              CupertinoIcons.chevron_up,
              size: 13,
              color: AppColors.tertiaryLabel,
            ),
          ],
        ),
      ),
    );
  }

  /// The last thing the guide says.
  ///
  /// Without it the checklist simply vanished on the last tick, which reads as
  /// a bug rather than an ending — the user is left wondering whether they
  /// finished or whether something broke. So: a count, one closing line from
  /// the narrator, and a button that puts the guide away for good.
  ///
  /// Deliberately *not* the rank pack. That is earned by a session and belongs
  /// to the session; this is the guide taking its leave.
  Widget _done(FirstRunController controller) {
    return Container(
      key: const ValueKey('first-run-panel'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: _surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(
            alignment: Alignment.centerRight,
            child: NarratorLanguageToggle(),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: NarratorMark(size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TypingNarrator(
                  // A constant key, so tests have a handle on the farewell —
                  // constant, so it is not what drives re-typing. That is
                  // [TypingNarrator.speechId]'s job, right below.
                  key: const ValueKey('first-run-farewell'),
                  speechId: 'first-run-farewell',
                  text: _farewell,
                  style: AppTypography.callout.copyWith(
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: AppColors.label,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                CupertinoIcons.checkmark_circle_fill,
                size: 15,
                color: AppColors.success,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _isFr
                      ? '${controller.actionCount} étapes terminées'
                      : '${controller.actionCount} steps done',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption1.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.secondaryLabel,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.controller.dismiss(),
            child: Container(
              key: const ValueKey('first-run-finish'),
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: AppColors.primaryOrange,
              ),
              child: Text(
                _isFr ? 'Terminer' : 'Finish',
                style: AppTypography.callout.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: CupertinoColors.black.withValues(alpha: 0.88),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// How many steps of the open group are listed at once.
  ///
  /// Screen time has six. Listing them all made the panel tall enough to cover
  /// the very controls it was pointing at — which defeats the whole design.
  /// Three is what fits without hiding the screen: the one to do, and enough of
  /// what follows to see where this is going.
  static const int _maxOpenRows = 3;

  Widget _panel(FirstRunController controller) {
    final next = controller.nextStep;
    final current = controller.currentGroup;
    final groups = controller.groups;

    // Finished groups collapse into a single line rather than one line each —
    // by the time four apps are set up, four "3/3" rows are just height.
    final settled = groups
        .where((g) => g.group != current && g.isComplete)
        .toList();
    final ahead = groups
        .where((g) => g.group != current && !g.isComplete)
        .toList();
    final open = groups.where((g) => g.group == current).toList();

    return Container(
      key: const ValueKey('first-run-panel'),
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      decoration: _surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The guide is the narrator's last surface and it can run for days,
          // long after the language was picked on the welcome screen. It is
          // also a panel, not a screen — so "top right" is the panel's own top
          // right. Only when it is open: folded, it stays one line.
          const Align(
            alignment: Alignment.centerRight,
            child: NarratorLanguageToggle(),
          ),
          _header(controller),
          if (settled.isNotEmpty) _settledLine(settled),
          for (final group in open) ...[
            _groupHeader(group, open: true),
            ..._openRows(group, next),
          ],
          for (final group in ahead) _groupHeader(group, open: false),
        ],
      ),
    );
  }

  /// The open group's rows, windowed onto the current step.
  List<Widget> _openRows(FirstRunGroupState group, FirstRunStep? next) {
    final items = group.items;
    final at = items.indexWhere((item) => item.step == next);
    // Window starts at the current step: what is behind is done, and re-reading
    // it costs the height that was hiding the screen.
    final start = at < 0 ? 0 : math.min(at, math.max(0, items.length - 1));
    final shown = items.skip(start).take(_maxOpenRows).toList();
    final hidden = items.length - start - shown.length;
    return [
      for (final item in shown) _row(item, isCurrent: item.step == next),
      if (hidden > 0)
        Padding(
          padding: const EdgeInsets.only(left: 28, top: 2, bottom: 2),
          child: Text(
            _isFr ? '+ $hidden ensuite' : '+ $hidden more',
            style: AppTypography.caption1.copyWith(
              fontSize: 11,
              color: AppColors.tertiaryLabel.withValues(alpha: 0.75),
            ),
          ),
        ),
    ];
  }

  /// Everything already finished, on one line.
  Widget _settledLine(List<FirstRunGroupState> settled) {
    final names = settled.map((g) => _groupTitle(g.group)).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.checkmark_circle_fill,
            size: 13,
            color: AppColors.success.withValues(alpha: 0.9),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              names,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.caption1.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.tertiaryLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The narrator *is* the header. It was the only way to keep a voice without
  /// adding a second surface: one line, typed, that changes with the step —
  /// above the checklist it is explaining, sharing the orb it already had.
  Widget _header(FirstRunController controller) {
    final total = controller.actionCount;
    final done = controller.doneCount;
    final next = controller.nextStep;
    _noteStepChange(next);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: NarratorMark(size: 22),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TypingNarrator(
            // Identified by step, so it re-types when the guidance changes and
            // only then — and so a language switch mid-line is understood as
            // the same guidance re-said, not as the next step.
            // The interlude has its own id so it is typed out rather than
            // silently swapped in, and so the instruction that follows is
            // typed too instead of appearing finished.
            speechId: _interlude != null ? 'interlude:$next' : next,
            text: _interlude ?? (next == null ? '' : _guidance(next)),
            // The instruction waits for the sentence before it to be *finished*,
            // not for a duration guessed in advance. A fixed timer cut the
            // opening line off mid-word — it types longer than any number I
            // would have picked, and it is the one line nobody has read before.
            onComplete: _interlude == null ? null : _endInterlude,
            style: AppTypography.callout.copyWith(
              fontSize: 13.5,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: AppColors.label,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _collapsed = true),
              child: Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 4),
                child: Icon(
                  CupertinoIcons.chevron_down,
                  size: 16,
                  color: AppColors.tertiaryLabel,
                ),
              ),
            ),
            if (total > 0)
              Text(
                '$done/$total',
                style: AppTypography.mono.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.tertiaryLabel,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _groupHeader(FirstRunGroupState group, {required bool open}) {
    return Padding(
      padding: EdgeInsets.only(top: open ? 4 : 6, bottom: open ? 2 : 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _groupTitle(group.group),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.overline.copyWith(
                fontSize: 11,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800,
                color: open
                    ? AppColors.secondaryLabel
                    : AppColors.tertiaryLabel.withValues(alpha: 0.75),
              ),
            ),
          ),
          Text(
            '${group.doneCount}/${group.total}',
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: group.isComplete
                  ? AppColors.success
                  : AppColors.tertiaryLabel,
            ),
          ),
        ],
      ),
    );
  }

  /// One short instruction per step — what to do, where. This is the narrator's
  /// whole job now, so it stays imperative and never comments.
  /// The first thing the guide ever says.
  ///
  /// Not an instruction. The checklist opens by itself, the moment setup ends,
  /// and opening with "go and do this" reads as being handed a chore before
  /// anyone has said hello.
  String get _opening => _isFr
      ? 'Ton centre est prêt. Je te montre le reste, tranquillement.'
      : "Your center is ready. I'll show you the rest, gently.";

  /// What the narrator says about the mission just finished.
  ///
  /// Short on purpose — it is an acknowledgement, not a paragraph, and the next
  /// instruction follows a beat later. Without it, ticking something off was
  /// answered only by being sent somewhere else, which reads as a machine
  /// advancing rather than someone noticing.
  String _acknowledgement(FirstRunStep step) => switch (step) {
    FirstRunStep.addApp => _isFr ? 'App ajoutée.' : 'App added.',
    FirstRunStep.habitGoal => _isFr ? 'Objectif posé.' : 'Goal set.',
    FirstRunStep.habitCreate => _isFr ? 'Habitude créée.' : 'Habit created.',
    FirstRunStep.habitGrid =>
      _isFr ? 'Voilà ta semaine.' : "That's your week.",
    FirstRunStep.taskCreate => _isFr ? 'Tâche ajoutée.' : 'Task added.',
    FirstRunStep.taskMatrix => _isFr ? 'Bien classée.' : 'Neatly sorted.',
    FirstRunStep.eventCreate => _isFr ? 'Créneau posé.' : 'Slot booked.',
    FirstRunStep.screenTimeUsage =>
      _isFr ? 'Tu as vu les chiffres.' : "You've seen the numbers.",
    FirstRunStep.blockApp => _isFr ? 'App bloquée.' : 'App blocked.',
    FirstRunStep.blockSite => _isFr ? 'Site bloqué.' : 'Site blocked.',
    FirstRunStep.openBlackout => _isFr ? 'Te voilà.' : 'There you are.',
    FirstRunStep.blackoutSession =>
      _isFr ? 'Première session faite.' : 'First session done.',
    FirstRunStep.openRank => _isFr ? 'Voilà ton rang.' : "That's your rank.",
    FirstRunStep.dashboard => _isFr ? 'Tout est là.' : "It's all there.",
  };

  /// Puts a word between the mission just finished and the next instruction.
  ///
  /// Called from build, so it defers its own state change to after the frame —
  /// and the timer that clears it is what gives the acknowledgement its moment
  /// on screen before the guide moves on.
  void _noteStepChange(FirstRunStep? next) {
    // Nothing is said while the onboarding paywall is over the app. Not a
    // delay but a refusal to *start*: `_lastNext` is left untouched, so once
    // the sheet goes the change is noticed for the first time and the opening
    // is typed where the user can read it.
    if (PremiumOnboardingPromptService.isShowing.value) return;
    if (next == _lastNext) return;
    final previous = _lastNext;
    _lastNext = next;

    if (next == null) return;
    final String line;
    if (!_sawFirstStep) {
      _sawFirstStep = true;
      line = _opening;
    } else if (previous != null) {
      line = _acknowledgement(previous);
    } else {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _interludeTimer?.cancel();
      setState(() => _interlude = line);
    });
  }

  /// The acknowledgement has been read; the instruction may follow.
  void _endInterlude() {
    _interludeTimer?.cancel();
    _interludeTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() => _interlude = null);
    });
  }

  String _guidance(FirstRunStep step) => switch (step) {
    FirstRunStep.addApp =>
      _isFr
          ? 'Ouvre le menu pour ajouter une app.'
          : 'Open the menu to add an app.',
    FirstRunStep.habitGoal =>
      _isFr
          ? "Ouvre Habitudes : un objectif d'abord."
          : 'Open Habits: a goal first.',
    FirstRunStep.habitCreate =>
      _isFr
          ? 'Rattache une habitude à cet objectif.'
          : 'Hang a habit off that goal.',
    FirstRunStep.habitGrid =>
      _isFr ? 'Ta semaine se remplit ici.' : 'Your week fills in here.',
    FirstRunStep.taskCreate =>
      _isFr
          ? 'Une tâche : son impact, sa durée.'
          : 'A task: its impact, and how long.',
    FirstRunStep.taskMatrix =>
      _isFr
          ? 'Balaie : la matrice les classe pour toi.'
          : 'Swipe: the matrix sorts them for you.',
    FirstRunStep.eventCreate =>
      _isFr ? 'Pose un créneau dans ta journée.' : 'Book a slot in your day.',
    FirstRunStep.screenTimeUsage =>
      _isFr
          ? "Ton temps d'écran : aujourd'hui, et sur 7 jours."
          : 'Your screen time: today, and over 7 days.',
    FirstRunStep.blockApp =>
      _isFr ? 'Bloque ta première app.' : 'Block your first app.',
    FirstRunStep.blockSite =>
      _isFr ? 'Et ton premier site.' : 'And your first website.',
    FirstRunStep.openBlackout => _isFr ? 'Ouvre Blackout.' : 'Open Blackout.',
    // The one step whose payoff is worth naming: a Blackout is the only
    // stretch of the day the app can promise nobody will interrupt, so the
    // line spends itself pointing at what to do with it rather than at the
    // button — the button is already blinking on the screen behind.
    FirstRunStep.blackoutSession =>
      _isFr
          ? 'Lance ta première session — et attaque ce que tu repousses. Rien ne viendra t\'interrompre.'
          : 'Start your first session — and take on what you keep putting off. Nothing will interrupt you.',
    FirstRunStep.openRank =>
      _isFr
          ? 'Ton rang monte avec tes sessions.'
          : 'Your rank climbs with your sessions.',
    FirstRunStep.dashboard =>
      _isFr
          ? 'Ouvre ton dashboard : tout y est.'
          : "Open your dashboard: it's all there.",
  };

  /// One line. Compact on purpose: the panel must not grow into a screen.
  ///
  /// Not tappable — the row is a status, not a shortcut. What guides the user is
  /// the control blinking on the screen behind.
  Widget _row(FirstRunItem item, {required bool isCurrent}) {
    final done = item.done;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done
                  ? AppColors.success.withValues(alpha: 0.9)
                  : CupertinoColors.transparent,
              border: Border.all(
                color: done
                    ? AppColors.success
                    : (isCurrent
                          ? AppColors.primaryOrange
                          : AppColors.glassBorder),
                width: isCurrent && !done ? 1.6 : 1,
              ),
            ),
            child: done
                ? const Icon(
                    CupertinoIcons.checkmark,
                    size: 11,
                    color: CupertinoColors.black,
                  )
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _title(item.step),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.callout.copyWith(
                fontSize: 14,
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                color: done ? AppColors.tertiaryLabel : AppColors.label,
                decoration: done ? TextDecoration.lineThrough : null,
                decorationColor: AppColors.tertiaryLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
