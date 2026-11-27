import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/repositories/feature_repository.dart';
import '../first_run/first_run_controller.dart';
import '../screen_time_manager/screen_time_hub.dart' show durationLabel;

import '../../components/ambient_backdrop.dart';
import '../../components/narrator_language_toggle.dart';
import '../../components/skeleton.dart';
import '../../components/liquid_button.dart';
import '../../core/access/access_tier.dart';
import '../../core/access/entitlement_controller.dart';
import '../../core/models/onboarding_models.dart';
import '../../core/providers/auth_provider.dart';
import '../auth/onboarding_sign_in_link.dart';
import '../auth/sign_in_shortcut.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/services/billing_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/app_logger.dart';
import 'control_center_setup_models.dart';
import 'control_center_setup_view_model.dart';
import 'onboarding_block_access.dart';
import 'onboarding_traps.dart';
import 'widgets/access_step.dart';
import 'widgets/dashboard_intro_screen.dart';
import 'widgets/dashboard_widgets_screen.dart';
import 'widgets/goal_step.dart';
import 'widgets/module_picker_screen.dart';
import 'widgets/onboarding_intro_step.dart';
import 'widgets/reveal_step.dart';
import 'widgets/setup_progress_indicator.dart';
import 'widgets/theme_picker_screen.dart';
import 'widgets/traps_step.dart';
import 'widgets/your_app_preview.dart';
import 'widgets/control_center_preview.dart';
import '../../components/typing_narrator.dart';

class ControlCenterSetupScreen extends StatefulWidget {
  final bool isEditing;

  const ControlCenterSetupScreen({super.key, this.isEditing = false});

  @override
  State<ControlCenterSetupScreen> createState() =>
      _ControlCenterSetupScreenState();
}

class _ControlCenterSetupScreenState extends State<ControlCenterSetupScreen> {
  late final ControlCenterSetupViewModel _viewModel =
      ControlCenterSetupViewModel();
  bool _didInit = false;
  // Set once the walk is over: the route may then close from any step. Without
  // it, the pop that ends setup would be taken as one step back.
  bool _leaving = false;
  SetupStep? _lastStep;
  int _lastStepIndex = 0;
  int _direction = 1;
  // The narrator's growing conversation across the whole flow. Every line is
  // keyed — a step reached, an action taken — and a key only ever speaks once,
  // so nothing is ever repeated back at the user.
  //
  // Held as [NarratedLine]s, not as sentences: this conversation is the
  // longest in the app and the language toggle sits right above it, so the
  // eight or nine lines already on screen have to switch with the one being
  // written. Storing rendered text would freeze all but the last.
  final List<_Utterance> _narration = [];
  final Set<String> _narrated = {};

  static const String _firstModuleAddKey = 'action:first-module-add';
  static const String _firstTrapKey = 'action:first-trap';

  /// Steps that keep the aperçu in the tree. It keeps its place from the goal to
  /// the reveal: the same spot, the same phone. On the theme step it is folded
  /// away (see [_StepZone.folded]) so the looks get the whole screen, and kept
  /// alive so Blackout can still land in it at the reveal.
  static const Set<SetupStep> _previewSteps = {
    SetupStep.goal,
    SetupStep.traps,
    SetupStep.access,
    SetupStep.themePicker,
    SetupStep.reveal,
  };

  /// A call to the platform's prompt is under way (D16). No second answer meanwhile.
  bool _accessBusy = false;

  /// The Screen Time block's slot in the aperçu. The traps step reads where it
  /// sits, so each pick can fly there.
  final GlobalKey _blockKey = GlobalKey();

  /// What the walk does once the narrator has finished its current line. An
  /// answer sets it, so the walk does not run ahead of the line that answers it.
  VoidCallback? _afterSettle;

  /// The minutes a day on the goal control, before they are confirmed: the
  /// aperçu's objective follows them as they move.
  int? _goalDraft;

  /// True once the newest narrator line has finished being written. Step content
  /// that the narrator introduces — the empty slot, above all — waits for this
  /// instead of appearing while the user is still reading.
  bool _lineSettled = false;

  void _narrate(String key, NarratedLine? line, {bool fromUser = false}) {
    // Null for the steps that narrate themselves phase by phase — see
    // [_narrationForStep].
    if (line == null) return;
    if (_narrated.add(key)) {
      _narration.add(_Utterance(line, fromUser: fromUser));
      // The user's own reply is not written out at them, so nothing has to
      // settle before the script moves on.
      if (!fromUser) _lineSettled = false;
    }
  }

  /// The same, from a step rather than from `build`.
  ///
  /// Step narration is added *during* the parent's build, so the new line is
  /// part of that same frame. The intro speaks from a callback instead, and
  /// mutating the list there would never reach the screen: the conversation
  /// went silent because nothing asked it to rebuild.
  void _narrateFromChild(String key, NarratedLine line, {bool fromUser = false}) {
    if (!mounted) return;
    setState(() => _narrate(key, line, fromUser: fromUser));
  }

  @override
  void initState() {
    super.initState();
    unawaited(_kickoff());
  }

  Future<void> _kickoff() async {
    // Warm the RevenueCat offerings cache while the user configures their
    // center, so the onboarding paywall shown at the end has prices ready
    // instantly instead of loading for ~2s.
    unawaited(BillingService().getPackageOptions());
    // Being here means the sign-in door was not walked through. Someone can
    // tap the link, land on the login screen, kill the app and come back to
    // onboarding — and a mark left over from that would be spent on their
    // *sign-up*, disarming the checklist they are owed. It answers for one
    // sign-in; standing in onboarding is proof that sign-in was not it.
    unawaited(SignInShortcut.clear());
    // The God walk belongs to someone on God who is building or editing their
    // centre (the route says so). Everyone else is taken through the base walk,
    // whatever the plan they are on.
    final god =
        widget.isEditing &&
        context.read<EntitlementController>().tier == AccessTier.god;
    await _viewModel.initialize(god: god);
    if (!mounted) return;
    // Short-circuit: whoever finished this already must not be walked through
    // it again. Where they go depends on whether they have an account yet.
    //
    // `/home` for a signed-in user. But a *guest* who completed the flow and
    // quit before signing up cannot go there: the router sends anyone without
    // a session back to the intro, which forwards here, which bounces to
    // `/home` again — a loop with no way out, from the one state onboarding is
    // most likely to be abandoned in. They pick up where they stopped instead,
    // on the account they were being asked to create.
    if (!widget.isEditing && _viewModel.uiState.hasCompletedSetup) {
      final signedIn = context.read<AuthProvider>().isAuthenticated;
      context.go(signedIn ? '/home' : '/signup');
      return;
    }
    setState(() => _didInit = true);
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  int _stepIndex(SetupStep step) {
    final index = _viewModel.walk.indexOf(step);
    return index == -1 ? 0 : index;
  }

  Future<void> _propagateConfigToHome() async {
    final state = _viewModel.uiState;
    // Read before the first await: the context is not to be used once the
    // walk has gone off to the network.
    final theme = context.read<ThemeProvider>();
    final modules = state.selectedModules
        .map((m) => ControlCenterCatalog.moduleIdToHomeApp[m.id])
        .whereType<String>()
        .toList(growable: false);

    debugPrint(
      '🔧CFG setup.save user=${Supabase.instance.client.auth.currentUser?.id} '
      'selectedModuleIds=${state.selectedModules.map((m) => m.id).toList()} '
      '=> homeApps=$modules',
    );

    // Persist active modules to FeatureRepository (Supabase app_settings).
    //
    // The mirror is what answers for a reinstall or a second device, so losing
    // it silently is how a user ends up with a menu nobody can rebuild. It
    // still must not block the walk out of setup — but it says so now.
    try {
      await FeatureRepository().saveActiveApps(modules);
    } catch (error) {
      AppLogger.error('Mirroring the active apps failed.', error);
    }

    // The look picked on the theme screen (D14), saved with the rest of what
    // setup leaves behind.
    try {
      await theme.saveThemeForCurrentUser(theme.currentPreset.id);
    } catch (_) {}
  }

  Future<void> _finish() async {
    // Read before the first await, for the guest hand-over below.
    final theme = context.read<ThemeProvider>();
    await _viewModel.completeSetup();
    if (!mounted) return;

    // Hand the checklist over here, before the account detour below. This is
    // the moment the guide belongs to — the walk out of setup — whether or not
    // there is an account yet. Armed under the guest scope when there is not,
    // and carried over with the rest at sign-up.
    await FirstRunController.arm();
    if (!mounted) return;

    // No account yet: this is the end of onboarding, and the moment to ask for
    // one. Everything just designed is saved under the guest scope and is
    // handed over by AuthProvider the instant the account appears — so the ask
    // comes after the value, not before it, and nothing is lost if the user
    // takes a minute to decide.
    //
    // The paywall deliberately stays behind this. It runs on the way out of
    // setup for someone who already has an account; for someone who does not,
    // it would be asking for money before an identity.
    if (!context.read<AuthProvider>().isAuthenticated) {
      // The look survives sign-up only through the pending onboarding setup.
      // The text goal, discipline and focus are not asked on this walk, so
      // those go empty and the save leaves them alone. The name, the hours, the
      // daily goal and the traps travel on their own, under the guest scope.
      theme.setPendingOnboardingSetup(
        OnboardingSetupData(
          goal: '',
          discipline: '',
          focusChallenge: '',
          themePresetId: theme.currentPreset.id,
        ),
      );
      context.go('/signup');
      return;
    }
    // Keep the router's in-memory setup flag consistent the instant setup ends,
    // so no redirect re-evaluation can bounce a just-configured user back here.
    context.read<AuthProvider>().markSetupCompletedLocally();
    await _propagateConfigToHome();
    if (!mounted) return;
    // The paywall now runs from the home screen instead, so that it covers the
    // user who leaves setup for the sign-up screen as well as this one.

    // The first-run checklist is no longer a destination: it rides along in the
    // app shell, over whatever screen the user is on. So setup ends where it
    // always did, and the guide is simply there when they arrive.

    // The walk is over, so the route may close from whatever step it was on.
    // The rebuild has to land before the pop, or PopScope still refuses it.
    setState(() => _leaving = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    // Prefer popping back to the home instance that pushed us (signup flow or
    // the customizer), so it resumes its awaited reload and rebuilds the menu
    // from the saved config. Fall back to /home when opened as a root route.
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    return ChangeNotifierProvider.value(
      value: _viewModel,
      child: Consumer<ControlCenterSetupViewModel>(
        builder: (context, viewModel, _) {
          final state = viewModel.uiState;
          final isFr = NarratorLanguageToggle.watch(context);
          final index = _stepIndex(state.currentStep);
          // Not before the view model has read what is on the device. Until
          // then `currentStep` is still the enum's default, and narrating it
          // put the empty centre's line at the top of the conversation — spoken
          // before the intro that is supposed to open it.
          if (_didInit && _lastStep != state.currentStep) {
            _direction = index >= _lastStepIndex ? 1 : -1;
            _lastStep = state.currentStep;
            _lastStepIndex = index;
            _narrate(
              'step:${state.currentStep}',
              _narrationForStep(state.currentStep),
            );
          }

          // The system back takes the same step back as the header's button, and
          // leaves the walk only where there is no step before it.
          return PopScope(
            canPop: _leaving || !viewModel.canGoBack,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) viewModel.goBack();
            },
            child: AmbientBackdrop(
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: SafeArea(
                  child: Stack(
                    children: [
                      _SetupDecorations(),
                      SkeletonSwap(
                        loading: !_didInit,
                        skeleton: (_) => const _SetupSkeleton(),
                        child: (_) => Column(
                              children: [
                                _SetupHeader(
                                  onBack: viewModel.canGoBack
                                      ? viewModel.goBack
                                      : null,
                                  stepIndex: index,
                                  stepCount: _viewModel.walk.length,
                                ),
                                const SizedBox(height: 22),
                                // Persistent narrator: the same voice from the
                                // welcome intro keeps guiding — it types the line
                                // for the current step and re-types when the step
                                // changes. Sits outside the AnimatedSwitcher so it
                                // stays put while step content slides underneath.
                                // While the intro is the only thing happening,
                                // the conversation owns the screen: it starts at
                                // the top and grows down as far as it needs,
                                // instead of being pinned to a band with empty
                                // space above and below it. Asking to start
                                // building is what lifts it back into that band —
                                // from then on the space belongs to the cards.
                                _IntroSlot(
                                  fills: state.currentStep == SetupStep.intro,
                                  child: NarratorConversation(
                                    entries: [
                                      for (final said in _narration)
                                        said.fromUser
                                            ? NarratorEntry.user(said.line(isFr))
                                            : NarratorEntry.narrator(
                                                said.line(isFr),
                                              ),
                                    ],
                                    // Unbounded during the intro: the slot
                                    // around it already gives it exactly the
                                    // height left on the screen, and a second
                                    // limit here would only re-create the band
                                    // this is meant to escape.
                                    maxHeight: state.currentStep == SetupStep.intro
                                        ? double.infinity
                                        : _narratorMaxHeight(context),
                                    onLineComplete: () {
                                      if (!_lineSettled && mounted) {
                                        setState(() => _lineSettled = true);
                                      }
                                      final next = _afterSettle;
                                      if (next != null) {
                                        _afterSettle = null;
                                        next();
                                      }
                                    },
                                  ),
                                ),
                                // The step content keeps the rest — except during
                                // the intro, where it is one input row and must
                                // not be stretched down the screen.
                                if (state.currentStep == SetupStep.intro)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(0, 8, 0, 18),
                                    child: _buildStep(context, viewModel, state),
                                  )
                                else
                                  Expanded(
                                    child: _StepZone(
                                      preview: _previewSteps.contains(
                                            state.currentStep,
                                          )
                                          ? _previewFor(state)
                                          : null,
                                      revealed:
                                          state.currentStep == SetupStep.reveal,
                                      folded:
                                          state.currentStep ==
                                          SetupStep.themePicker,
                                      step: AnimatedSwitcher(
                                        duration: const Duration(
                                          milliseconds: 460,
                                        ),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        layoutBuilder:
                                            (currentChild, previousChildren) {
                                              return Stack(
                                                children: [
                                                  ...previousChildren,
                                                  if (currentChild != null)
                                                    currentChild,
                                                ],
                                              );
                                            },
                                        transitionBuilder: (child, animation) {
                                          final curved = CurvedAnimation(
                                            parent: animation,
                                            curve: Curves.easeOutCubic,
                                          );
                                          final enteringOffset = Offset(
                                            0.12 * _direction,
                                            0,
                                          );
                                          return FadeTransition(
                                            opacity: curved,
                                            child: SlideTransition(
                                              position: Tween<Offset>(
                                                begin: enteringOffset,
                                                end: Offset.zero,
                                              ).animate(curved),
                                              child: child,
                                            ),
                                          );
                                        },
                                        child: KeyedSubtree(
                                          key: ValueKey(state.currentStep),
                                          child: _buildStep(
                                            context,
                                            viewModel,
                                            state,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// The conversation's share of the screen once the walk is under way. It
  /// follows the screen's height, so a short phone keeps room for the aperçu
  /// and the step's choices under it.
  double _narratorMaxHeight(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return math.min(210.0, math.max(100.0, height * 0.18));
  }

  /// The narrator's line for each setup step — same warm, guiding voice as the
  /// welcome intro. Fed to the persistent [TypingNarrator], which re-types it
  /// whenever the step (and therefore this line) changes.
  ///
  /// Returns a [NarratedLine] rather than a sentence so the line can be said
  /// again in the other language if the user switches after hearing it.
  NarratedLine? _narrationForStep(SetupStep step) {
    // Held on the live provider rather than on the flag alone: the lines are
    // translation keys, and `t()` follows the language the narrator is in.
    final language = context.read<LanguageProvider>();
    switch (step) {
      // Narrates itself, through the intro's own script.
      case SetupStep.intro:
        return null;
      case SetupStep.goal:
        return (_) => language
            .t('l19_goal_line')
            .replaceFirst(
              '{h}',
              durationLabel(language, _declaredMinutes()),
            );
      case SetupStep.traps:
        return (_) => language.t('l19_traps_line');
      case SetupStep.access:
        return (_) => _accessLine(language);
      case SetupStep.themePicker:
        return (isFr) => isFr
            ? "Choisis une ambiance. Tu pourras la changer quand tu veux."
            : "Pick a look. You can change it anytime.";
      case SetupStep.reveal:
        return (_) => _revealLine(language);
      case SetupStep.modulePicker:
        return (_) => language.t('l12_god_screen_time_line');
      case SetupStep.moduleConfirmation:
        return (isFr) => isFr
            ? "Parfait. Ton centre prend forme — tu pourras tout réorganiser plus tard."
            : "Nice. Here's your center taking shape — you can rearrange it anytime.";
      // These two steps narrate themselves phase by phase as their walkthrough
      // plays — a step-level line would just talk over it.
      case SetupStep.dashboardIntro:
        return null;
      case SetupStep.dashboardWidgets:
        return null;
    }
  }

  /// The hours the user declared, in whole minutes.
  int _declaredMinutes() =>
      ((_viewModel.uiState.choices.declaredHoursPerDay ?? 0) * 60).round();

  /// The apps the user picked, as the narrator names them: "TikTok et Instagram".
  String _pickedNames(LanguageProvider language) {
    final names = [
      for (final id in _viewModel.uiState.choices.trapIds)
        ?OnboardingTraps.byId(id)?.name,
    ];
    if (names.length < 2) return names.join();
    final head = names.sublist(0, names.length - 1).join(', ');
    return '$head ${language.t('l26_and')} ${names.last}';
  }

  /// The access step's line. On Android it names the apps picked in the grid
  /// and asks for the protection; on iPhone the apps are picked here, in
  /// Apple's list, so it asks for them and says Apple will ask first.
  String _accessLine(LanguageProvider language) {
    if (!trapsPickedInApp) return language.t('l30_access_line_ios');
    return language
        .t('l26_access_line_android')
        .replaceFirst('{apps}', _pickedNames(language));
  }

  /// The line Apple's picker shows above its list, and the narrator says as it
  /// opens: which apps to tick.
  String _pickLine(LanguageProvider language) {
    if (!trapsPickedInApp) return language.t('l30_pick_header');
    return language
        .t('l26_pick_line')
        .replaceFirst('{apps}', _pickedNames(language));
  }

  /// The access step's main answer, as the button and the user's bubble say it.
  static String get _accessAnswerKey =>
      trapsPickedInApp ? 'l26_access_allow' : 'l30_access_pick';

  /// The narrator's reaction to the access answer: what was blocked, and when
  /// the clock starts. Nothing blocked says where to go instead.
  String _accessReaction(LanguageProvider language, int count) {
    final limit = durationLabel(language, kTrapDailyLimitMinutes);
    if (count == 0) return language.t('l26_declined');
    if (count == 1) {
      return language.t('l26_picked_one').replaceFirst('{limit}', limit);
    }
    return language
        .t('l26_picked_many')
        .replaceFirst('{n}', '$count')
        .replaceFirst('{limit}', limit);
  }

  /// "Autoriser": the platform's own access flow, then whatever it settles on.
  Future<void> _allowAccess() async {
    if (_accessBusy) return;
    final language = context.read<LanguageProvider>();
    final turn = _narration.length;
    final pickLine = _pickLine(language);
    setState(() {
      _accessBusy = true;
      _narrate(
        'access:answer:$turn',
        (_) => language.t(_accessAnswerKey),
        fromUser: true,
      );
    });

    final blocks = await askForTrapBlocks(
      context: context,
      trapIds: _viewModel.uiState.choices.trapIds,
      pickerHeader: pickLine,
      beforePicker: () =>
          _narrateFromChild('access:pick:$turn', (_) => pickLine),
    );
    if (!mounted) return;
    setState(() => _accessBusy = false);
    _viewModel.setPendingBlocks(blocks);
    _narrateFromChild(
      'access:reaction:$turn',
      (_) => _accessReaction(language, blocks.length),
    );
  }

  /// "Plus tard": nothing is blocked now, and the walk goes on.
  void _laterAccess() {
    final language = context.read<LanguageProvider>();
    final turn = _narration.length;
    setState(() {
      _narrate(
        'access:answer:$turn',
        (_) => language.t('l26_access_later'),
        fromUser: true,
      );
    });
    _viewModel.setPendingBlocks(const []);
    _narrateFromChild(
      'access:reaction:$turn',
      (_) => _accessReaction(language, 0),
    );
  }

  /// "Voilà ton app, {prénom}." — without the name when none was typed.
  String _revealLine(LanguageProvider language) {
    final name = _viewModel.uiState.choices.name;
    return name.isEmpty
        ? language.t('l19_reveal_line_bare')
        : language.t('l19_reveal_line').replaceFirst('{name}', name);
  }

  /// The aperçu as the walk stands. Each part is placed once its step has been
  /// reached, and not before.
  YourAppPreview _previewFor(ControlCenterSetupState state) {
    final index = _stepIndex(state.currentStep);
    bool reached(SetupStep step) => index >= _stepIndex(step);
    return YourAppPreview(
      blockKey: _blockKey,
      summaryPosed: reached(SetupStep.goal),
      dailyTargetMinutes: _previewGoal(state),
      // Posed where the apps are picked: the grid on Android, the access step
      // on iPhone.
      blockPosed: reached(
        trapsPickedInApp ? SetupStep.traps : SetupStep.access,
      ),
      trapIds: state.choices.trapIds,
      // Once the access answer has settled what gets blocked, the card says
      // what the allowance will be (D16). Nothing is applied yet.
      // On iPhone nothing is drawn of the apps picked in Apple's list: the
      // card counts them.
      pendingBlockCount: trapsPickedInApp
          ? null
          : (state.choices.pendingBlocks?.length ?? 0),
      pendingLimitMinutes: (state.choices.pendingBlocks?.isNotEmpty ?? false)
          ? kTrapDailyLimitMinutes
          : null,
      // Lands at the reveal, the first time the aperçu is back after the theme
      // step, already in the look the user just picked.
      blackoutPosed: reached(SetupStep.reveal),
    );
  }

  /// The objective the aperçu shows: on the goal step, the one on the control
  /// as it moves; afterwards, the one confirmed.
  int? _previewGoal(ControlCenterSetupState state) {
    final draft = _goalDraft;
    if (state.currentStep != SetupStep.goal || draft == null) {
      return state.choices.dailyTargetMinutes;
    }
    return math.max(0, _declaredMinutes() - draft);
  }

  /// The user's answer to the goal step. Their own words land as a bubble, the
  /// narrator reacts, and the walk moves on once that reaction has been said.
  void _chooseGoal(int reductionMinutes) {
    // Already answered: the walk is on its way, and a second tap must not run
    // the step twice.
    if (_afterSettle != null) return;
    final language = context.read<LanguageProvider>();
    _viewModel.chooseDailyTarget(reductionMinutes);
    setState(() {
      final turn = _narration.length;
      _narrate(
        'goal:answer:$turn',
        (_) => durationLabel(language, reductionMinutes),
        fromUser: true,
      );
      _narrate(
        'goal:reaction:$turn',
        (_) => _goalReaction(language, reductionMinutes),
      );
      _afterSettle = _viewModel.goNext;
    });
  }

  /// A pick on the traps step. The first app ever picked is named by the
  /// narrator, once; every later one stays silent and flies to the block card.
  void _pickTrap(OnboardingTrap trap) {
    final adding = !_viewModel.uiState.choices.trapIds.contains(trap.id);
    _viewModel.toggleTrap(trap.id);
    if (!adding) return;
    final language = context.read<LanguageProvider>();
    setState(() {
      _narrate(
        _firstTrapKey,
        (_) => language.t('l19_trap_first').replaceFirst('{app}', trap.name),
      );
    });
  }

  /// Spoken once, the first time an app lands in the center. Names it and stops
  /// — the user just saw the demo, they don't need to be sold the app again.
  NarratedLine _narrationForFirstModule(MainModule module) => (isFr) {
    final name = switch (module) {
      MainModule.todo => 'To-Do',
      MainModule.habits => isFr ? 'Les habitudes' : 'Habits',
      MainModule.schedule => isFr ? 'Le planning' : 'Schedule',
      MainModule.screenTime => isFr ? "Le temps d'écran" : 'Screen time',
    };
    return isFr ? "$name, c'est en place." : '$name is in.';
  };

  Widget _buildStep(
    BuildContext context,
    ControlCenterSetupViewModel viewModel,
    ControlCenterSetupState state,
  ) {
    final isFr = NarratorLanguageToggle.watch(context);
    switch (state.currentStep) {
      case SetupStep.intro:
        return OnboardingIntroStep(
          onNarrate: _narrateFromChild,
          lineSettled: _lineSettled,
          onContinue: viewModel.goNext,
        );
      case SetupStep.goal:
        return GoalStep(
          declaredMinutes: _declaredMinutes(),
          ready: _lineSettled,
          answered: _afterSettle != null,
          onChoose: _chooseGoal,
          onChanged: (minutes) => setState(() => _goalDraft = minutes),
        );
      case SetupStep.traps:
        return TrapsStep(
          selectedIds: state.choices.trapIds,
          blockKey: _blockKey,
          onPick: _pickTrap,
          onContinue: viewModel.goNext,
        );
      case SetupStep.access:
        return AccessStep(
          allowKey: _accessAnswerKey,
          noteKey: trapsPickedInApp ? null : 'l30_access_note',
          ready: _lineSettled,
          decided: state.choices.pendingBlocks != null,
          busy: _accessBusy,
          onAllow: () => unawaited(_allowAccess()),
          onLater: _laterAccess,
          onContinue: viewModel.goNext,
        );
      case SetupStep.themePicker:
        return ThemePickerScreen(onContinue: viewModel.goNext);
      case SetupStep.reveal:
        return RevealStep(
          ready: _lineSettled,
          onKeep: () => unawaited(_finish()),
        );
      case SetupStep.modulePicker:
        return ModulePickerScreen(
          state: state,
          onAdd: (module) {
            // The first app added is a moment: the narrator names it and says
            // what it changes. It replaces the generic confirmation line rather
            // than stacking on top of it. Every later add stays silent.
            if (!_narrated.contains(_firstModuleAddKey)) {
              _narrated.add('step:${SetupStep.moduleConfirmation}');
              _narrate(_firstModuleAddKey, _narrationForFirstModule(module));
            }
            viewModel.addModule(module);
            viewModel.goNext();
          },
          onContinue: viewModel.goNext,
        );
      case SetupStep.moduleConfirmation:
        return _ModuleConfirmationScreen(
          state: state,
          onPrimary: viewModel.goNext,
          onSecondary: viewModel.goBack,
          onRemove: viewModel.removeItem,
          revealSlot: _lineSettled,
        );
      case SetupStep.dashboardIntro:
        return DashboardIntroScreen(
          state: state,
          onContinue: viewModel.goNext,
          // The walkthrough narrates itself into the same conversation the
          // user has been reading since the welcome screen.
          onNarrate: (key, line) => setState(() => _narrate(key, line)),
          isFr: isFr,
        );
      case SetupStep.dashboardWidgets:
        return DashboardWidgetsScreen(
          onNarrate: (key, line) => setState(() => _narrate(key, line)),
          isFr: isFr,
          onContinue: () => unawaited(_finish()),
        );
    }
  }
}

/// The narrator's answer to a goal: what the time given back is worth in whole
/// days a year.
String _goalReaction(LanguageProvider language, int minutes) => language
    .t('l19_goal_reaction')
    .replaceFirst('{x}', durationLabel(language, minutes))
    .replaceFirst('{n}', '${wakingDaysPerYear(minutes / 60)}');

/// The controls at the top of the walk and the progress rule under them.
///
/// The header's vertical rhythm, stated once rather than accumulated from each
/// piece's own margins: controls, 18 of air, the rule, then 22 of air before
/// the conversation (left to the page). The rule is a hairline: crowded, it
/// reads as an edge of the row above rather than as progress.
class _SetupHeader extends StatelessWidget {
  /// One step back; null where there is no step before this one, and the
  /// button is dimmed.
  final VoidCallback? onBack;

  /// Where the walk stands, for the rule. A walk of no step (not read yet)
  /// leaves the rule empty.
  final int stepIndex;
  final int stepCount;

  const _SetupHeader({
    required this.onBack,
    required this.stepIndex,
    required this.stepCount,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          // 20 left, 12 right. Not a whim: the language
          // toggle carries 8 of its own padding, so 12
          // here puts its text edge on 20 — the same
          // margin as the back button and the rule below.
          // One vertical line down each side of the
          // header instead of three near-misses.
          padding: const EdgeInsets.fromLTRB(
            20,
            6,
            12,
            0,
          ),
          child: Row(
            children: [
              _TopBackButton(
                enabled: onBack != null,
                onTap: onBack ?? () {},
              ),
              // Expanded with the link aligned left,
              // rather than a Flexible or a Spacer. A
              // Flexible on its own left the free space
              // unclaimed and packed the row to the left,
              // stranding the language toggle in the
              // middle; a Spacer beside it split that
              // space in half and truncated the link.
              // This claims it once and gives it to the
              // only item that can use it.
              const SizedBox(width: 14),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  // Both labels dropped by the same
                  // amount, so they share a baseline and
                  // sit a step below the back button
                  // rather than competing with it. They
                  // are the quiet tier of this header.
                  child: Padding(
                    padding: const EdgeInsets.only(
                      top: 10,
                    ),
                    child:
                        context
                            .watch<AuthProvider>()
                            .isAuthenticated
                        ? const SizedBox.shrink()
                        : const OnboardingSignInLink(),
                  ),
                ),
              ),
              // The conversation runs the length of the
              // whole flow, so the way out of the wrong
              // language has to be on it the whole way
              // too — not only on the welcome screen the
              // user has already left.
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: NarratorLanguageToggle(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        // Progress on its own line, full width.
        //
        // Squeezed into the row above it left three
        // controls fighting over one line and a bar too
        // short to read as progress. It is the one thing
        // here that is not a control, so it stops
        // competing with them and becomes what it always
        // wanted to be: a rule under the header.
        Padding(
          // 28, not 20: the rule sits just inside the
          // text edges of the row above rather than
          // exactly on them. Slightly shorter than the
          // header, which is what stops it reading as
          // that header's underline.
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 0),
          child: SetupProgressIndicator(
            currentIndex: stepIndex,
            total: stepCount,
          ),
        ),
      ],
    );
  }
}

/// The walk before it is read from the device, in the shape of its opening:
/// the intro, where every new user starts.
///
/// The header is the walk's own, with nothing to go back to and the rule still
/// empty (it fills as the step is known). The narrator is there; its opening,
/// about to be written, is bones where it will appear: the first line, which
/// wraps to two and settles, then the short bold line written under it. The
/// intro has nothing under the conversation until the script asks a question.
class _SetupSkeleton extends StatelessWidget {
  const _SetupSkeleton();

  /// The narrator's lines as [NarratorConversation] sets them: 21 points on a
  /// line height of 1.3, settled or being written.
  static const TextStyle _line = TextStyle(fontSize: 21, height: 1.3);
  static const TextStyle _boldLine = TextStyle(
    fontSize: 21,
    height: 1.3,
    fontWeight: FontWeight.w800,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const _SetupHeader(onBack: null, stepIndex: 0, stepCount: 0),
        const SizedBox(height: 22),
        _IntroSlot(
          fills: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2, right: 12),
                child: NarratorMark(size: 32),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FractionallySizedBox(
                      widthFactor: 0.94,
                      child: Bone.text(_line),
                    ),
                    FractionallySizedBox(
                      widthFactor: 0.62,
                      child: Bone.text(_line),
                    ),
                    // A settled line keeps 8 under it.
                    const SizedBox(height: 8),
                    FractionallySizedBox(
                      widthFactor: 0.5,
                      child: Bone.text(_boldLine),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // The intro's step area: its padding (8 above, 18 below) around an
        // answer row that is not there yet.
        const SizedBox(height: 26),
      ],
    );
  }
}

class _SetupDecorations extends StatelessWidget {
  _SetupDecorations();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: 28,
          right: -120,
          child: Container(
            width: 320,
            height: 320,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent.withValues(alpha: 0.07),
            ),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 110, sigmaY: 110),
              child: Container(
                color: AppColors.overlayScrim.withValues(alpha: 0),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -140,
          left: -140,
          child: Container(
            width: 360,
            height: 360,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.themeGlow.withValues(alpha: 0.06),
            ),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 120, sigmaY: 120),
              child: Container(
                color: AppColors.overlayScrim.withValues(alpha: 0),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TopBackButton extends StatelessWidget {
  final bool enabled;
  final VoidCallback onTap;

  const _TopBackButton({required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.25,
      child: IgnorePointer(
        ignoring: !enabled,
        child: _Pressable(
          onTap: onTap,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: AppColors.topBarControlBackground,
              border: Border.all(color: AppColors.topBarControlBorder),
            ),
            child: Icon(
              CupertinoIcons.back,
              color: AppColors.secondaryLabel,
              size: 18,
            ),
          ),
        ),
      ),
    );
  }
}

class _Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final double pressedScale;

  const _Pressable({
    required this.child,
    required this.onTap,
    this.pressedScale = 0.97,
  });

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _ModuleConfirmationScreen extends StatelessWidget {
  final ControlCenterSetupState state;
  final VoidCallback onPrimary;
  final VoidCallback onSecondary;
  final void Function(String itemId) onRemove;

  /// See [ControlCenterSlotGrid.revealEnabled] — the next empty slot waits for
  /// the narrator to finish.
  final bool revealSlot;

  const _ModuleConfirmationScreen({
    required this.state,
    required this.onPrimary,
    required this.onSecondary,
    required this.onRemove,
    required this.revealSlot,
  });

  @override
  Widget build(BuildContext context) {
    final isFr = context
        .watch<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          ControlCenterPreview(
            state: state,
            showDashboard: false,
            bare: true,
            onRemoveItem: onRemove,
            onTapEmptySlot: (_) => onSecondary(),
            revealSlotsProgressively: true,
            revealSlot: revealSlot,
          ),
          const Spacer(),
          LiquidButton(
            label: isFr ? 'Continuer' : 'Continue',
            onPressed: onPrimary,
          ),
        ],
      ),
    );
  }
}

/// One turn of the onboarding conversation, and who took it.
///
/// A [NarratedLine] rather than a finished sentence: this conversation is the
/// longest in the app and the language toggle sits right above it, so every
/// line already on screen has to switch with the one being written.
class _Utterance {
  final NarratedLine line;
  final bool fromUser;

  const _Utterance(this.line, {this.fromUser = false});
}

/// The conversation's two shapes.
///
/// During the intro it takes every pixel between the header and the answer
/// field, so the script reads from the top of the screen downwards. Once the
/// control centre starts being built it goes back to sizing itself, leaving
/// the room below to the cards.
class _IntroSlot extends StatelessWidget {
  final bool fills;
  final Widget child;

  const _IntroSlot({required this.fills, required this.child});

  @override
  Widget build(BuildContext context) {
    final padded = Padding(
      padding: const EdgeInsets.fromLTRB(24, 2, 24, 14),
      child: child,
    );
    return fills ? Expanded(child: padded) : padded;
  }
}

/// The room under the narrator once the walk is under way.
///
/// On the steps that build the app, the aperçu takes the top of this room and
/// keeps its place from the goal to the reveal, with the step's own content
/// under it. Elsewhere the step has the whole room. The aperçu's height is set
/// here, so it shares the room with what the step needs.
class _StepZone extends StatelessWidget {
  // The tallest choice step: the aperçu keeps one size from the goal to the
  // theme, so it never jumps when the step under it changes.
  static final double _choiceStepHeight = math.max(
    trapsPickedInApp ? TrapsStep.stepHeight : 0,
    GoalStep.stepHeight,
  );

  /// What the reveal needs under the aperçu: its one button (54) with the
  /// margins around it (22 above, 16 below).
  static const double _revealButtonRoom = 92;

  /// The step's own content. It keeps whatever room the aperçu leaves.
  final Widget step;

  /// The aperçu, on the steps that show one.
  final Widget? preview;

  /// The reveal. The aperçu grows to fill the room above the button.
  final bool revealed;

  /// The theme step: the aperçu folds to nothing so every look is visible
  /// without scrolling. It stays in the tree, hidden, so it keeps its state.
  final bool folded;

  const _StepZone({
    required this.step,
    this.preview,
    this.revealed = false,
    this.folded = false,
  });

  @override
  Widget build(BuildContext context) {
    final preview = this.preview;
    if (preview == null) return step;
    return LayoutBuilder(
      builder: (context, zone) {
        final target = _previewHeight(zone.maxHeight);
        return Column(
        children: [
          // Animated, so the aperçu grows into place at the reveal rather than
          // jumping to its full height, and folds away at the theme step.
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: target),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            // Offstage once folded: a frame scaled to nothing would still be
            // laid out, painted and hit-tested for no reason.
            builder: (context, height, _) {
              // Never taller than its share: when the room shrinks, as the
              // narrator's line grows, the step gets its room at once rather
              // than at the end of the animation, squeezed in the meantime.
              final shown = folded ? height : math.min(height, target);
              return Offstage(
                offstage: shown < 1,
                child: SizedBox(
                  height: math.max(shown, 1),
                  width: double.infinity,
                  child: preview,
                ),
              );
            },
          ),
          Expanded(child: step),
        ],
      );
      },
    );
  }

  /// The aperçu gets what the step leaves. It is kept between 30% and 70% of the
  /// room: the floor keeps the choices' room intact on a short screen, and the
  /// ceiling keeps the choices readable on a tablet.
  double _previewHeight(double zone) {
    if (folded) return 0;
    if (revealed) return math.max(0.0, zone - _revealButtonRoom);
    return math.min(
      zone * 0.7,
      math.max(zone * 0.3, zone - _choiceStepHeight),
    );
  }
}
