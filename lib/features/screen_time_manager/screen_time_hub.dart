import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../components/private_screen_time_summary.dart';
import '../../components/soon_tag.dart';
import '../../components/skeleton.dart';
import '../../core/app_events.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/app_logger.dart';
import '../../core/widgets/rank_art.dart';
import '../control_center_setup/control_center_setup_models.dart';
import '../control_center_setup/control_center_setup_store.dart';
import '../control_center_setup/onboarding_traps.dart';
import '../first_run/widgets/rank_unlock_overlay.dart' show RankLook;
import '../first_run/first_run_models.dart';
import '../first_run/widgets/first_run_beacon.dart';
import '../screen_time_setup/screen_time_setup_controller.dart';
import '../setup/setup_flow_controller.dart';
import 'screen_time_hub_source.dart';

/// How the hub lays its parts out.
enum ScreenTimeHubLayout {
  /// God's `/screen-time-manager`: every part, in a list that scrolls.
  scrolling,

  /// The base home: the block, today's numbers and the rank on one screen,
  /// nothing scrolls, and the host puts Blackout under it.
  oneScreen,
}

/// The Screen Time mini-app: the door to blocking, today's numbers and rank,
/// and, for God, the way into the stats.
///
/// A body, not a screen. It is drawn in two places that bring their own frame:
/// the base home, which uses [ScreenTimeHubLayout.oneScreen], and the
/// `/screen-time-manager` route, where God reaches it from the Control Center
/// with a back header ([ScreenTimeHubLayout.scrolling]). The host owns the
/// header and chooses the [padding] that clears it.
class ScreenTimeHub extends StatefulWidget {
  const ScreenTimeHub({
    super.key,
    required this.padding,
    this.source,
    this.layout = ScreenTimeHubLayout.scrolling,
  });

  /// Around the content, host header included.
  final EdgeInsets padding;

  /// Where the numbers come from. The repositories unless a test says otherwise.
  final ScreenTimeHubSource? source;

  final ScreenTimeHubLayout layout;

  @override
  State<ScreenTimeHub> createState() => _ScreenTimeHubState();
}

class _ScreenTimeHubState extends State<ScreenTimeHub>
    with WidgetsBindingObserver {
  late final ScreenTimeHubSource _source =
      widget.source ?? RepositoryScreenTimeHubSource();

  ScreenTimeHubSnapshot _snapshot = ScreenTimeHubSnapshot.empty;

  /// The daily objective set in the onboarding, once read. Null when none was set.
  int? _goalMinutes;

  /// The traps picked in the onboarding, once read. Shown on the block card
  /// until something is really blocked.
  List<String> _trapIds = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // What the hub showed last time is on its first frame (L39).
    final known = ScreenTimeHubLastKnown.peek();
    if (known != null) {
      _snapshot = known;
      _read = true;
    } else {
      unawaited(_showLastKnown());
    }
    unawaited(_load());
    unawaited(_loadChoices());
    appDataChanged.addListener(_onDataChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepareAccess());
  }

  @override
  void dispose() {
    appDataChanged.removeListener(_onDataChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Apps were blocked elsewhere (the onboarding's blocks becoming real on the
  /// first arrival, the editor): the count and the native shield follow.
  void _onDataChanged() {
    unawaited(_load());
    unawaited(_loadChoices());
  }

  /// The user may have changed the Screen Time permission in Settings while the
  /// app was away: the summary follows it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    unawaited(context.read<ScreenTimeSetupController>().refreshAndSync());
  }

  /// Reads the permission once, so the summary is shown or left out on what the
  /// system says rather than on a guess made before it answered.
  Future<void> _prepareAccess() async {
    if (!mounted) return;
    final access = context.read<ScreenTimeSetupController>();
    await access.initialize();
    if (!mounted) return;
    await access.refreshAndSync();
  }

  /// The hub is on screen at once, with what was known last time. The fresh
  /// figures replace it when they arrive, and never the other way round.
  Future<void> _showLastKnown() async {
    final known = await ScreenTimeHubLastKnown.read();
    if (!mounted || known == null || _snapshot.hasLogs) return;
    setState(() {
      _snapshot = known;
      _read = true;
    });
  }

  /// False until figures have been shown once, remembered or fresh, or a read
  /// has failed: until then the figures are bones, after that a dash means
  /// "not known".
  bool _read = false;

  /// A failed read keeps what is already on screen: the last known figures, or
  /// dashes.
  Future<void> _load() async {
    // One read at a time, and one more after it if anything changed meanwhile:
    // a load also syncs the native shield, and an older read finishing last
    // would push a shorter block list than the one now on record.
    if (_loading) {
      _reloadRequested = true;
      return;
    }
    _loading = true;
    try {
      do {
        _reloadRequested = false;
        try {
          final fresh = await _source.load();
          if (!mounted) return;
          setState(() {
            _snapshot = fresh;
            _read = true;
          });
        } catch (error) {
          AppLogger.error('Could not load the Screen Time hub.', error);
          if (mounted && !_read) setState(() => _read = true);
        }
      } while (_reloadRequested && mounted);
    } finally {
      _loading = false;
    }
  }

  bool _loading = false;
  bool _reloadRequested = false;

  /// The onboarding's answers are read once, next to the figures: the objective
  /// and the traps are not numbers that change while the hub is on screen.
  Future<void> _loadChoices() async {
    try {
      final store = await ControlCenterSetupStore.create();
      final choices = await store.loadChoices();
      if (!mounted) return;
      setState(() {
        _goalMinutes = choices.dailyTargetMinutes;
        _trapIds = choices.trapIds;
      });
    } catch (error) {
      AppLogger.warning('Could not read the onboarding choices. $error');
    }
  }

  String _t(String key) => context.read<LanguageProvider>().t(key);

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    context.watch<LanguageProvider>().languageCode;
    final access = context.watch<ScreenTimeSetupController>();
    final onIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

    final oneScreen = widget.layout == ScreenTimeHubLayout.oneScreen;
    final block = ScreenTimeBlockCard(
      blockedTargets: _snapshot.blockedTargets,
      pendingTrapIds: _trapIds,
      dense: oneScreen,
      countPending: !_read,
    );
    final summary = ScreenTimeSummary(
      todayMinutes: _snapshot.hasLogs ? _snapshot.todayMinutes() : null,
      avg7dMinutes: _snapshot.hasLogs ? _snapshot.averageDailyMinutes() : null,
      goalMinutes: _goalMinutes,
      pending: !_read,
    );
    final rank = ScreenTimeRankTile(
      rankName: _snapshot.rankName,
      compact: oneScreen,
      pending: !_read,
    );
    // On iPhone the summary is Apple's own report, and without the access it
    // would show its own invitation to grant it. So it is left out in both
    // layouts until the access has been granted, and its place is kept once it
    // has: the invitation is asked on the first block, never here.
    final showSummary = !onIos || access.hasKnownAccess;

    return Skeleton(
      active: !_read,
      child: _layout(block, summary, rank, showSummary),
    );
  }

  Widget _layout(Widget block, Widget summary, Widget rank, bool showSummary) {
    return switch (widget.layout) {
      ScreenTimeHubLayout.scrolling => ListView(
        padding: widget.padding,
        children: [
          block,
          const SizedBox(height: 14),
          if (showSummary) ...[summary, const SizedBox(height: 12)],
          rank,
          const SizedBox(height: 14),
          KeyedSubtree(
            key: const Key('screen-time-hub-stats'),
            child: _actionCard(
              icon: CupertinoIcons.chart_bar_alt_fill,
              iconColor: AppColors.secondaryLabel,
              title: _t('hub_stats_title'),
              subtitle: _t('hub_stats_subtitle'),
              onTap: () => context.push('/insights'),
            ),
          ),
          const SizedBox(height: 10),
          _actionCard(
            icon: CupertinoIcons.person_2_fill,
            iconColor: AppColors.secondaryLabel,
            title: _t('hub_offline_together_title'),
            subtitle: _t('hub_offline_together_subtitle'),
            onTap: () => _showComingSoon(
              title: _t('hub_offline_together_title'),
              message: _t('hub_offline_together_locked'),
            ),
            locked: true,
          ),
          const SizedBox(height: 10),
          _actionCard(
            icon: CupertinoIcons.rosette,
            iconColor: AppColors.secondaryLabel,
            title: _t('leaderboard_title'),
            subtitle: _t('hub_global_rankings'),
            onTap: () => _showComingSoon(
              title: _t('leaderboard_title'),
              message: _t('hub_friends_locked'),
            ),
            locked: true,
          ),
        ],
      ),
      ScreenTimeHubLayout.oneScreen => Padding(
        padding: widget.padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            block,
            const SizedBox(height: 12),
            if (showSummary) ...[summary, const SizedBox(height: 12)],
            rank,
            // Whatever the screen has left over sits above Blackout, which
            // is pinned to the bottom by the host.
            const Spacer(),
          ],
        ),
      ),
    };
  }

  Widget _actionCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool locked = false,
  }) {
    // Flat, Apple-style menu rows: a single solid fill with a thin hairline
    // white border, like the cells in Settings.app. No gradient, no glass, no
    // hero treatment — the blocking card above is the emphasis on this screen,
    // and these rows stay equal-weight beneath it.
    //
    // A locked row is drawn as unavailable rather than merely marked so: a lock
    // glyph at the end of an otherwise normal row reads as "protected", not as
    // "not built yet", and users kept tapping these two expecting a feature.
    // Everything is dimmed a step and the trailing chevron becomes a SOON tag,
    // so the row announces its state before it is touched. It stays tappable —
    // the dialog is what explains *why*.
    final muted = locked ? 0.45 : 1.0;
    return _ScreenTimePressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: locked
              ? AppColors.cardBase.withValues(alpha: 0.45)
              : AppColors.cardBase,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(
              0xFFFFFFFF,
            ).withValues(alpha: locked ? 0.05 : 0.10),
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: const Color(0xFFFFFFFF).withValues(alpha: 0.06 * muted),
                border: Border.all(
                  color: const Color(
                    0xFFFFFFFF,
                  ).withValues(alpha: 0.08 * muted),
                  width: 0.5,
                ),
              ),
              child: Icon(
                icon,
                color: AppColors.label.withValues(alpha: 0.92 * muted),
                size: 19,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.headline.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: locked
                          ? AppColors.secondaryLabel
                          : AppColors.label,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.subhead.copyWith(
                      fontSize: 13,
                      color: locked
                          ? AppColors.tertiaryLabel
                          : AppColors.secondaryLabel,
                      fontWeight: FontWeight.w400,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (locked)
              SoonTag(label: _t('hub_soon'))
            else
              Icon(
                CupertinoIcons.chevron_right,
                color: AppColors.tertiaryLabel.withValues(alpha: 0.75),
                size: 15,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showComingSoon({
    required String title,
    required String message,
  }) {
    return showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('$message\n\n${_t('hub_coming_soon').toUpperCase()}'),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: Text(_t('ok')),
          ),
        ],
      ),
    );
  }
}

/// The door to blocking, and the one thing this mini-app actually does, at the
/// size it deserves.
///
/// The first time the user opens it, Apple's Screen Time sheet is the next thing
/// they see: the access is asked here, on the tap, rather than on a card that
/// invites them to turn it on. Refused, they stay where they are.
class ScreenTimeBlockCard extends StatelessWidget {
  const ScreenTimeBlockCard({
    super.key,
    required this.blockedTargets,
    this.pendingTrapIds = const [],
    this.pendingLimitMinutes,
    this.pendingBlockCount,
    this.dense = false,
    this.countPending = false,
  });

  /// The blocked count is not read yet: the line that states it is a bone (a
  /// dash once read means it could not be read).
  final bool countPending;

  /// The one-screen home's version: the height and the matter of the two
  /// summary tiles under it, so the Screen Time half of the home reads as one
  /// block of equal parts, and Blackout keeps the rest of the screen.
  final bool dense;

  /// Height of the home's card: the native summary's own height, so the card
  /// and the tiles under it make one even grid.
  static const double homeHeight = 104;

  Widget _homeCard(
    LanguageProvider language, {
    required int? count,
    required int? limit,
    required List<OnboardingTrap> pending,
  }) {
    final secondary = AppTypography.subhead.copyWith(
      fontSize: 13,
      height: 1.2,
      fontWeight: FontWeight.w500,
      color: AppColors.secondaryLabel,
    );
    final picked = pendingBlockCount;
    final Widget detail;
    if (picked != null) {
      // The onboarding aperçu on iPhone: the apps picked in Apple's list are
      // counted, with the allowance they will get once the account exists.
      detail = Text(
        picked == 0
            ? language.t('hub_to_block')
            : language
                  .t(
                    picked == 1
                        ? 'l30_block_pending_one'
                        : 'l30_block_pending_many',
                  )
                  .replaceFirst('{n}', '$picked')
                  .replaceFirst(
                    '{limit}',
                    durationLabel(language, limit ?? kTrapDailyLimitMinutes),
                  ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: secondary,
      );
    } else if (pending.isEmpty) {
      detail = BoneSwap(
        pending: countPending,
        bone: Align(
          alignment: Alignment.centerLeft,
          child: Bone.text(secondary, width: 104),
        ),
        child: Text(
          language
              .t(
                count != null && count <= 1
                    ? 'hub_protected_one'
                    : 'hub_protected_many',
              )
              .replaceFirst('{count}', count == null ? '—' : '$count'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: secondary,
        ),
      );
    } else {
      detail = Row(
        children: [
          Text(
            limit == null
                ? language.t('hub_to_block')
                : durationLabel(language, limit),
            style: secondary,
          ),
          const SizedBox(width: 8),
          // The traps picked in the onboarding, as many as the line holds.
          Expanded(
            child: ClipRect(
              child: Row(
                children: [
                  for (final trap in pending) ...[
                    TrapSquare(trap: trap, side: 18),
                    const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Builder(
      builder: (context) => FirstRunBeacon(
        steps: const {FirstRunStep.blockApp, FirstRunStep.blockSite},
        radius: 20,
        child: _ScreenTimePressScale(
          onTap: () => _openBlocking(context),
          child: Container(
            key: const Key('screen-time-hub-block'),
            height: homeHeight,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: AppColors.backgroundLight.withValues(alpha: 0.5),
              border: Border.all(
                color: AppColors.glassBorder.withValues(alpha: 0.48),
                width: 0.5,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The action, on two lines, in the voice of the
                      // figures beside it: the tiles say how much, this says
                      // what to do about it.
                      Text(
                        '${language.t('hub_block_title_line1')}\n'
                        '${language.t('hub_block_title_line2')}',
                        maxLines: 2,
                        style: AppTypography.title3.copyWith(
                          fontSize: 22,
                          height: 1.08,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: AppColors.label,
                        ),
                      ),
                      const Spacer(),
                      SizedBox(height: 18, child: detail),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.label.withValues(alpha: 0.07),
                    border: Border.all(
                      color: AppColors.glassBorder.withValues(alpha: 0.4),
                      width: 0.5,
                    ),
                  ),
                  child: Icon(
                    CupertinoIcons.nosign,
                    size: 26,
                    color: AppColors.label,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Blocked apps, blocked sites and the adult-content shield, counted once each.
  /// Null until known: the line then shows a dash in place of the count.
  final int? blockedTargets;

  /// The traps picked in the onboarding. While nothing is really blocked they
  /// stand in the card as still to block, with no count: the card says what the
  /// user built, and invites them to block it. Once a block exists the count
  /// takes their place.
  final List<String> pendingTrapIds;

  /// The daily allowance the picked traps are about to get, once the access
  /// answer has settled which of them are blocked (D16). Shown in place of "to
  /// block" for those traps, without a count: nothing is applied on the device yet.
  final int? pendingLimitMinutes;

  /// The onboarding aperçu on iPhone: how many apps were picked in Apple's list
  /// (0 before the pick). Those cannot be drawn, so the home card counts them.
  /// Null everywhere else.
  final int? pendingBlockCount;

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final count = blockedTargets;
    final limit = pendingLimitMinutes;
    final pending = count == 0
        ? [for (final id in pendingTrapIds) ?OnboardingTraps.byId(id)]
        : const <OnboardingTrap>[];
    if (dense) {
      return _homeCard(language, count: count, limit: limit, pending: pending);
    }
    return FirstRunBeacon(
      // Blinks through both blocking lines of the first-run checklist: one
      // door, two steps.
      steps: const {FirstRunStep.blockApp, FirstRunStep.blockSite},
      radius: 28,
      child: _ScreenTimePressScale(
        onTap: () => _openBlocking(context),
        child: Container(
          key: const Key('screen-time-hub-block'),
          padding: const EdgeInsets.fromLTRB(26, 40, 26, 44),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.cardBackgroundStrong.withValues(alpha: 0.98),
                AppColors.background.withValues(alpha: 0.82),
              ],
            ),
            border: Border.all(
              color: AppColors.border.withValues(alpha: 0.40),
              width: 0.5,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.glassShadow.withValues(alpha: 0.42),
                blurRadius: 32,
                offset: const Offset(0, 14),
                spreadRadius: -10,
              ),
              BoxShadow(
                color: AppColors.glassShadow.withValues(alpha: 0.22),
                blurRadius: 8,
                offset: const Offset(0, 4),
                spreadRadius: -4,
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Scaled down to the width rather than wrapped: the two
                    // lines keep their place on a small phone and the title
                    // never runs out of the card.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${language.t('hub_block_title_line1')}\n'
                        '${language.t('hub_block_title_line2')}',
                        style: AppTypography.largeTitle.copyWith(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          color: AppColors.label,
                          height: 1.02,
                          letterSpacing: -0.6,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (pending.isEmpty)
                      BoneSwap(
                        pending: countPending,
                        bone: Align(
                          alignment: Alignment.centerLeft,
                          child: Bone.text(
                            AppTypography.subhead.copyWith(fontSize: 13),
                            width: 104,
                          ),
                        ),
                        child: Text(
                          language
                              .t(
                                count != null && count <= 1
                                    ? 'hub_protected_one'
                                    : 'hub_protected_many',
                              )
                              .replaceFirst(
                                '{count}',
                                count == null ? '—' : '$count',
                              ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.subhead.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.secondaryLabel,
                          ),
                        ),
                      )
                    else ...[
                      Text(
                        limit == null
                            ? language.t('hub_to_block')
                            : durationLabel(language, limit),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.subhead.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.secondaryLabel,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        children: [
                          for (final trap in pending)
                            TrapSquare(trap: trap, side: 26),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppColors.backgroundLight.withValues(alpha: 0.46),
                      AppColors.surface.withValues(alpha: 0.18),
                    ],
                  ),
                  border: Border.all(
                    color: AppColors.border.withValues(alpha: 0.32),
                    width: 0.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.glassShadow.withValues(alpha: 0.22),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                      spreadRadius: -4,
                    ),
                  ],
                ),
                child: Icon(
                  CupertinoIcons.nosign,
                  color: AppColors.secondaryLabel,
                  size: 34,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for the blocking access when the user wants to block, then opens the
/// blocking editor if they have it.
///
/// On iOS the access is asked first, through the same call as the Screen Time
/// setup. If it is still missing afterwards, the tap explains why in the same
/// dialog Blackout shows, and never does nothing. On Android the first block
/// opens the permission screen, and the editor follows once all three are on.
/// Elsewhere there is nothing to ask and the editor opens straight away.
Future<void> _openBlocking(BuildContext context) async {
  final onIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  final onAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  if (onAndroid) {
    final permissions = context.read<SetupFlowController>();
    await permissions.initialize();
    await permissions.refreshPermissionStates();
    if (!context.mounted) return;
    if (!permissions.allPermissionsGranted) {
      await context.push('/setup?origin=screen-time');
      if (!context.mounted) return;
      await permissions.refreshPermissionStates();
      if (!context.mounted || !permissions.allPermissionsGranted) return;
    }
  }
  if (onIos) {
    final access = context.read<ScreenTimeSetupController>();
    await access.initialize();
    await access.refreshAndSync();
    if (!context.mounted) return;
    // A device that cannot grant the access has nothing to ask for: the editor
    // deals with that case, as it always has.
    if (access.isSupported && !access.isAuthorized) {
      await access.requestScreenTimeAccess();
      await access.refreshAndSync();
      if (!context.mounted) return;
      if (!access.isAuthorized) {
        await _explainMissingAccess(context, access);
        return;
      }
    }
  }
  if (!context.mounted) return;
  await context.push('/screen-time');
}

/// The dialog Blackout shows when Screen Time is not allowed, with the same
/// action: once refused, the way forward is the Settings.
Future<void> _explainMissingAccess(
  BuildContext context,
  ScreenTimeSetupController access,
) {
  final language = context.read<LanguageProvider>();
  final canOpenSettings = access.shouldOpenSettings;
  return showCupertinoDialog<void>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(language.t('hub_block_setup_title')),
      content: Text(language.t('hub_block_setup_message')),
      actions: [
        if (canOpenSettings)
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(access.openSystemSettings());
            },
            child: Text(language.t('open_settings')),
          ),
        CupertinoDialogAction(
          isDefaultAction: !canOpenSettings,
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(language.t('ok')),
        ),
      ],
    ),
  );
}

/// Today's screen time and the 7-day average. Native on iOS, where Apple's own
/// report renders them; private tiles elsewhere. Both open the stats.
class ScreenTimeSummary extends StatelessWidget {
  const ScreenTimeSummary({
    super.key,
    required this.todayMinutes,
    required this.avg7dMinutes,
    this.goalMinutes,
    this.pending = false,
  });

  /// The logs are not read yet: the figures are bones (a dash once read means
  /// nothing was measured).
  final bool pending;

  /// Null until the logs are known: a dash, not a zero that was never measured.
  final int? todayMinutes;
  final int? avg7dMinutes;

  /// The daily objective, drawn under the figures when there is one.
  final int? goalMinutes;

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    // Real iOS Screen Time (today + 7-day average) via the native
    // DeviceActivityReport. Falls back to the app's own logs on non-iOS. The
    // frame sits under the native tiles, with the same labels they show.
    final summary = PrivateScreenTimeSummary(
      frame: PrivateScreenTimeFrame(
        todayTitle: language.t('hub_today').toUpperCase(),
        todaySubtitle: language.t('hub_private_on_device'),
        averageTitle: language.t('hub_average_7d').toUpperCase(),
        averageSubtitle: language.t('hub_last_7_days'),
      ),
      fallback: Row(
        children: [
          Expanded(
            child: _MetricTile(
              tileKey: const Key('screen-time-hub-today'),
              label: language.t('hub_today').toUpperCase(),
              value: _durationOrDash(language, todayMinutes),
              pending: pending,
              subtitle: language.t('hub_private_on_device'),
              onTap: () => context.push('/insights'),
            ),
          ),
          // 10 between them, as Apple's report spaces its two tiles.
          const SizedBox(width: 10),
          Expanded(
            child: _MetricTile(
              tileKey: const Key('screen-time-hub-average'),
              label: language.t('hub_average_7d').toUpperCase(),
              value: _durationOrDash(language, avg7dMinutes),
              pending: pending,
              subtitle: language.t('hub_last_7_days'),
              onTap: () => context.push('/insights'),
            ),
          ),
        ],
      ),
    );
    final goal = goalMinutes;
    if (goal == null) return summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        summary,
        ScreenTimeGoalLegend(minutes: goal),
      ],
    );
  }
}

/// The objective under the summary, as "Objectif : 3 h". Shared with the
/// onboarding aperçu, so the goal reads the same on both.
class ScreenTimeGoalLegend extends StatelessWidget {
  const ScreenTimeGoalLegend({super.key, required this.minutes});

  final int minutes;

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        language
            .t('l19_goal_legend')
            .replaceFirst('{duration}', durationLabel(language, minutes)),
        style: AppTypography.subhead.copyWith(
          fontSize: 13,
          color: AppColors.secondaryLabel,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// The rank, with its badge. Opens the rank screen.
class ScreenTimeRankTile extends StatelessWidget {
  const ScreenTimeRankTile({
    super.key,
    required this.rankName,
    this.compact = false,
    this.pending = false,
  });

  /// Not read yet: the rank and its badge are bones (a dash once read means
  /// the rank could not be read).
  final bool pending;

  /// One line, for the one-screen home: the badge, the word and the rank.
  final bool compact;

  /// The rank as the server names it, such as `Bronze`, translated here. Null
  /// until known: a dash, with an empty place where the badge goes, so the tile
  /// keeps its size.
  final String? rankName;

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final name = rankName;
    if (compact) {
      return FirstRunBeacon(
        step: FirstRunStep.openRank,
        radius: 20,
        child: _RankLine(
          label: language.t('rank'),
          value: name == null ? '—' : _localizedRankName(language, name),
          pending: pending,
          badge: pending
              ? const Bone.circle(size: 24)
              : name == null
              ? const SizedBox(width: 24, height: 24)
              : _FlatRankBadge(rankName: name, size: 24),
          onTap: () => context.push('/rank'),
        ),
      );
    }
    return FirstRunBeacon(
      step: FirstRunStep.openRank,
      radius: 20,
      child: _SmallTile(
        label: language.t('rank'),
        value: name == null ? '—' : _localizedRankName(language, name),
        // The text colour: the rank's tint is carried by its badge, and the
        // accent on light glass fell under readable contrast (L42).
        valueColor: AppColors.label,
        pending: pending,
        leading: pending
            ? const Bone.circle(size: 22)
            : name == null
            ? const SizedBox(width: 22, height: 22)
            : _FlatRankBadge(rankName: name, size: 22),
        onTap: () => context.push('/rank'),
      ),
    );
  }
}

/// The rank as a flat mark in its metal's colour, for the home's small rank row
/// (L42). The rendered 3D medal was the only glossy picture among flat line
/// icons and read as a blob at this size; it stays on the rank screen, where
/// it is large.
class _FlatRankBadge extends StatelessWidget {
  const _FlatRankBadge({required this.rankName, required this.size});

  final String rankName;
  final double size;

  @override
  Widget build(BuildContext context) {
    final look = RankLook.of(rankName);
    // On light glass a pale metal (silver, platinum) washes out: its deep
    // shade carries it there.
    final ink = AppColors.isDark ? look.base : look.deep;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: look.base.withValues(alpha: 0.16),
      ),
      child: Icon(CupertinoIcons.rosette, size: size * 0.66, color: ink),
    );
  }
}

TextStyle get _metricValueStyle => AppTypography.title3.copyWith(
  fontSize: 32,
  color: AppColors.label,
  fontWeight: FontWeight.w700,
);

TextStyle get _rankValueStyle => AppTypography.headline.copyWith(
  fontSize: 17,
  fontWeight: FontWeight.w700,
  color: AppColors.label,
);

String _durationOrDash(LanguageProvider language, int? minutes) =>
    minutes == null ? '—' : durationLabel(language, minutes);

/// A duration in the app's own format: "45m" and "1h 30m" in English, "45 min"
/// and "1 h 30 min" in French.
String durationLabel(LanguageProvider language, int minutes) {
  if (minutes < 60) {
    return language
        .t('hub_duration_minutes')
        .replaceFirst('{minutes}', '$minutes');
  }
  final hours = minutes ~/ 60;
  final remaining = minutes % 60;
  if (remaining == 0) {
    return language.t('hub_duration_hours').replaceFirst('{hours}', '$hours');
  }
  return language
      .t('hub_duration_hours_minutes')
      .replaceFirst('{hours}', '$hours')
      .replaceFirst('{minutes}', '$remaining');
}

String _localizedRankName(LanguageProvider language, String rawRankName) {
  switch (RankArt.canonicalKey(rawRankName)) {
    case 'awakened':
      return language.t('rank_awakened');
    case 'immortal':
      return language.t('rank_immortal');
    case 'diamond':
      return language.t('rank_diamond');
    case 'platinum':
      return language.t('rank_platinum');
    case 'gold':
      return language.t('rank_gold');
    case 'silver':
      return language.t('rank_silver');
    case 'bronze':
      return language.t('rank_bronze');
    case 'sleeping':
    default:
      return language.t('rank_asleep');
  }
}

/// Today's or the week's figure, where Apple's report is not available. Drawn
/// exactly as the native tiles are on iPhone (`ScreenTimeMetricView.swift`
/// and `PrivateScreenTimeFrame`): their own raised fill, a little lighter than
/// the block card's glass, a 1-point edge, corners of 18.
class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.onTap,
    this.tileKey,
    this.pending = false,
  });

  final String label;
  final String value;

  /// Not read yet: the figure is a bone.
  final bool pending;
  final String subtitle;
  final VoidCallback onTap;
  final Key? tileKey;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      key: tileKey,
      height: 104,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.cardBackgroundStrong,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.overline.copyWith(
              fontSize: 12,
              color: AppColors.secondaryLabel,
              fontWeight: FontWeight.w600,
              letterSpacing: 2,
            ),
          ),
          const Spacer(),
          // "1 h 30 min" is wider than "1h 30m": shrink to the tile rather than
          // spill out of it.
          BoneSwap(
            pending: pending,
            bone: Align(
              alignment: Alignment.centerLeft,
              child: Bone.text(_metricValueStyle, width: 92),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: _metricValueStyle),
            ),
          ),
          const Spacer(),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.subhead.copyWith(
              fontSize: 12,
              color: AppColors.tertiaryLabel,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
    return _ScreenTimePressScale(onTap: onTap, child: tile);
  }
}

class _SmallTile extends StatelessWidget {
  const _SmallTile({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.leading,
    required this.onTap,
    this.pending = false,
  });

  final String label;
  final String value;
  final Color valueColor;
  final Widget leading;
  final VoidCallback onTap;

  /// Not read yet: the value is a bone.
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final valueStyle = AppTypography.title3.copyWith(
      fontSize: 24,
      color: valueColor,
      fontWeight: FontWeight.w700,
      height: 1,
    );
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 96),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: AppColors.backgroundLight.withValues(alpha: 0.42),
          border: Border.all(
            color: AppColors.glassBorder.withValues(alpha: 0.38),
            width: 0.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                leading,
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: AppTypography.overline.copyWith(
                      fontSize: 11,
                      color: AppColors.secondaryLabel,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            BoneSwap(
              pending: pending,
              bone: Align(
                alignment: Alignment.centerLeft,
                child: Bone.text(valueStyle, width: 84),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, maxLines: 1, style: valueStyle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The rank on one line: badge, word, rank, and the chevron that opens it.
class _RankLine extends StatelessWidget {
  const _RankLine({
    required this.label,
    required this.value,
    required this.badge,
    required this.onTap,
    this.pending = false,
  });

  final String label;
  final String value;
  final Widget badge;
  final VoidCallback onTap;

  /// Not read yet: the rank is a bone.
  final bool pending;

  @override
  Widget build(BuildContext context) {
    return _ScreenTimePressScale(
      onTap: onTap,
      child: Container(
        height: 54,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: AppColors.backgroundLight.withValues(alpha: 0.42),
          border: Border.all(
            color: AppColors.glassBorder.withValues(alpha: 0.38),
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            // The badge starts on the cards' text edge (16), like everything
            // above it.
            SizedBox(width: 24, child: badge),
            const SizedBox(width: 12),
            Text(
              label,
              style: AppTypography.subhead.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: AppColors.secondaryLabel,
              ),
            ),
            const Spacer(),
            BoneSwap(
              pending: pending,
              bone: Bone.text(_rankValueStyle, width: 64),
              child: Text(value, maxLines: 1, style: _rankValueStyle),
            ),
            const SizedBox(width: 6),
            Icon(
              CupertinoIcons.chevron_right,
              size: 14,
              color: AppColors.tertiaryLabel,
            ),
          ],
        ),
      ),
    );
  }
}

class _ScreenTimePressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _ScreenTimePressScale({required this.child, required this.onTap});

  @override
  State<_ScreenTimePressScale> createState() => _ScreenTimePressScaleState();
}

class _ScreenTimePressScaleState extends State<_ScreenTimePressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onTap,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
