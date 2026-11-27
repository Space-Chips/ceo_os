import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../components/ambient_backdrop.dart';
import '../../../components/glass_card.dart';
import '../../../components/private_screen_time_summary.dart';
import '../../../components/skeleton.dart';
import '../../../core/access/entitlement_controller.dart';
import '../../../core/access/paid_feature.dart';
import '../../../core/access/paywall_launcher.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/rank_art.dart';
import '../../screen_time_setup/screen_time_setup_controller.dart';
import '../state/blackout_stats.dart';
import '../state/insights_controller.dart';
import 'insights_format.dart';
import 'insights_widgets.dart';

/// Shown where a figure is not known: no session yet, or history unreadable.
const String _dash = '—';

/// The stats: the screen time of the day, the Blackout record, and, for Pro and
/// God, the advanced figures. Reached from the side menu.
class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key, this.createController});

  /// Builds the controller for the plan. Reads the repositories unless a test
  /// says otherwise.
  final InsightsController Function(EntitlementController entitlements)?
  createController;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<InsightsController>(
      create: (context) {
        final entitlements = context.read<EntitlementController>();
        final controller =
            createController?.call(entitlements) ??
            InsightsController(entitlements: entitlements);
        unawaited(controller.load());
        return controller;
      },
      child: const _InsightsView(),
    );
  }
}

class _InsightsView extends StatefulWidget {
  const _InsightsView();

  @override
  State<_InsightsView> createState() => _InsightsViewState();
}

class _InsightsViewState extends State<_InsightsView>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // After the first frame: the permission state notifies its listeners, and
    // that must not happen while this page is still being built.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_prepareAccess()),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The Screen Time permission may have been changed in Settings while the app
  /// was away: the summary follows it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    unawaited(context.read<ScreenTimeSetupController>().refreshAndSync());
  }

  Future<void> _prepareAccess() async {
    if (!mounted) return;
    final access = context.read<ScreenTimeSetupController>();
    await access.initialize();
    if (!mounted) return;
    await access.refreshAndSync();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    final language = context.watch<LanguageProvider>();
    final insights = context.watch<InsightsController>();
    final access = context.watch<ScreenTimeSetupController>();
    final onIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    // The first read. Until it is done the page stands with bones where its
    // figures go; nothing is read again afterwards.
    final waiting = insights.loading || (onIos && access.isLoading);
    // The advanced figures come after the rest, and only for a plan that can
    // see them: their bones stay until then.
    final advancedPending =
        !insights.planResolved || insights.advancedLoading;
    // On iPhone the summary is Apple's own report, and without the permission
    // it has nothing to show: it is left out rather than replaced by an
    // invitation. While the permission is being read, the last known answer
    // keeps its place.
    final showSummary =
        !onIos || (waiting ? access.hasKnownAccess : access.isAuthorized);

    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: AmbientBackdrop(
        child: SafeArea(
          child: Skeleton(
            active: waiting || advancedPending,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              children: [
                _topBar(context, language),
                const SizedBox(height: 10),
                Text(
                  language.t('insights_title'),
                  style: AppTypography.largeTitle.copyWith(
                    fontSize: 42,
                    height: 0.95,
                    letterSpacing: -1.4,
                    fontWeight: FontWeight.w700,
                    color: AppColors.label,
                  ),
                ),
                const SizedBox(height: 22),
                if (showSummary) ...[
                  _screenTimeSection(
                    language,
                    insights,
                    waiting: waiting,
                    onIos: onIos,
                  ),
                  const SizedBox(height: 22),
                ],
                _blackoutSection(language, insights, waiting: waiting),
                const SizedBox(height: 22),
                _advancedSection(language, insights),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context, LanguageProvider language) {
    return SizedBox(
      height: 42,
      child: Align(
        alignment: Alignment.centerLeft,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          minimumSize: Size.zero,
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.back,
                size: 20,
                color: AppColors.secondaryLabel,
              ),
              const SizedBox(width: 4),
              Text(
                language.t('back'),
                style: AppTypography.mono.copyWith(
                  fontSize: 16,
                  color: AppColors.secondaryLabel,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _screenTimeSection(
    LanguageProvider language,
    InsightsController insights, {
    required bool waiting,
    required bool onIos,
  }) {
    // A dash, not a zero, while nothing has been measured: on Android without usage
    // access there are no figures at all, as on the hub.
    final known = insights.screenTime.hasLogs;
    final String? today = waiting
        ? null
        : known
        ? insightsDuration(language, insights.screenTime.todayMinutes())
        : '—';
    final String? average = waiting
        ? null
        : known
        ? insightsDuration(language, insights.screenTime.averageDailyMinutes())
        : '—';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InsightsSectionHeader(language.t('insights_section_screen_time')),
        const SizedBox(height: 10),
        BoneSwap(
          pending: onIos && waiting,
          bone: const _ReportSummaryBones(),
          child: PrivateScreenTimeSummary(
            fallback: InsightsTilePair(
              first: InsightsStatTile(
                label: language.t('hub_today'),
                value: today,
                boneWidth: 74,
              ),
              second: InsightsStatTile(
                label: language.t('hub_average_7d'),
                value: average,
                caption: language.t('hub_last_7_days'),
                boneWidth: 92,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _blackoutSection(
    LanguageProvider language,
    InsightsController insights, {
    required bool waiting,
  }) {
    final week = insights.week;
    final streak = insights.streak;
    final rankName = insights.rankName;
    final rankLeading = waiting
        ? const SizedBox.square(
            dimension: 22,
            child: Center(child: Bone.circle(size: 19)),
          )
        : (rankName == null || rankName.isEmpty)
        ? null
        : RankArt(rankName: rankName, size: RankArtSize.sm, dimension: 22);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InsightsSectionHeader(language.t('insights_section_blackout')),
        const SizedBox(height: 10),
        InsightsTilePair(
          first: InsightsStatTile(
            label: language.t('rank'),
            value: waiting ? null : insightsRankLabel(language, rankName),
            leading: rankLeading,
            boneWidth: 70,
          ),
          second: InsightsStatTile(
            label: language.t('insights_streak_current'),
            value: waiting
                ? null
                : insightsDays(language, streak?.currentStreak ?? 0),
            boneWidth: 54,
          ),
        ),
        const SizedBox(height: 12),
        InsightsTilePair(
          first: InsightsStatTile(
            label: language.t('insights_streak_best'),
            value: waiting
                ? null
                : insightsDays(language, streak?.longestStreak ?? 0),
            boneWidth: 64,
          ),
          second: InsightsStatTile(
            label: language.t('insights_week_sessions'),
            value: waiting
                ? null
                : week == null
                ? _dash
                : '${week.completedSessions}',
            boneWidth: 30,
          ),
        ),
        const SizedBox(height: 12),
        InsightsStatTile(
          label: language.t('insights_week_time'),
          value: waiting
              ? null
              : week == null
              ? _dash
              : insightsDuration(language, week.completedMinutes),
          boneWidth: 96,
        ),
        // What the week amounts to is said only once it has been read.
        if (!waiting)
          if (week == null) ...[
            const SizedBox(height: 10),
            _note(language.t('insights_history_unavailable')),
          ] else if (week.completedSessions == 0) ...[
            const SizedBox(height: 10),
            _note(language.t('insights_week_empty')),
          ],
      ],
    );
  }

  Widget _advancedSection(
    LanguageProvider language,
    InsightsController insights,
  ) {
    final Widget body;
    if (insights.planResolved && !insights.advancedUnlocked) {
      body = const _LockedAdvanced();
    } else if (insights.advancedUnavailable) {
      body = _note(language.t('insights_history_unavailable'));
    } else {
      // Until the plan is known, and then until the history is read, the
      // figures stand as bones: a Pro account must not flash the paywall.
      body = _advancedFigures(language, insights.advanced);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InsightsSectionHeader(language.t('insights_section_advanced')),
        const SizedBox(height: 10),
        body,
      ],
    );
  }

  /// The advanced figures; bones in their place while [stats] is null.
  Widget _advancedFigures(
    LanguageProvider language,
    BlackoutAdvancedStats? stats,
  ) {
    final next = stats == null ? null : nextHourRank(stats.rankMinutes);
    final bestHour = stats?.bestStartHour;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InsightsTilePair(
          first: InsightsStatTile(
            label: language.t('insights_last_30_days'),
            value: stats == null
                ? null
                : insightsDuration(language, stats.minutesLast30Days),
            boneWidth: 86,
          ),
          second: InsightsStatTile(
            label: language.t('insights_total_hours'),
            value: stats == null
                ? null
                : insightsDuration(language, stats.rankMinutes),
            boneWidth: 66,
          ),
        ),
        const SizedBox(height: 12),
        InsightsStatTile(
          label: stats == null
              ? null
              : next == null
              ? language.t('insights_top_hour_rank')
              : language
                    .t('insights_hours_to_next')
                    .replaceFirst(
                      '{rank}',
                      insightsStepLabel(language, next.rank),
                    ),
          value: stats == null
              ? null
              : next == null
              ? language.t('rank_awakened')
              : insightsDuration(language, next.remainingMinutes),
          boneWidth: 104,
        ),
        const SizedBox(height: 12),
        InsightsChartCard(
          title: language.t('insights_weekly_title'),
          child: InsightsWeeklyBars(minutes: stats?.weeklyMinutes),
        ),
        const SizedBox(height: 12),
        InsightsChartCard(
          title: language.t('insights_heatmap_title'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InsightsActivityMap(cells: stats?.heatmap),
              const SizedBox(height: 10),
              InsightsHeatLegend(
                less: language.t('insights_heat_less'),
                more: language.t('insights_heat_more'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        InsightsStatTile(
          label: language.t('insights_early_exits'),
          value: stats == null ? null : '${stats.earlyExits}',
          caption: stats == null
              ? null
              : language
                    .t('insights_early_exits_of')
                    .replaceFirst('{total}', '${stats.closedSessions}'),
          captionBone: true,
          boneWidth: 30,
        ),
        const SizedBox(height: 12),
        InsightsStatTile(
          label: language.t('insights_best_hour'),
          value: stats == null
              ? null
              : bestHour == null
              ? _dash
              : insightsHourRange(language, bestHour),
          caption: stats != null && bestHour == null
              ? language.t('insights_best_hour_empty')
              : null,
          boneWidth: 118,
        ),
      ],
    );
  }

  Widget _note(String text) {
    return Text(
      text,
      style: AppTypography.footnote.copyWith(
        fontSize: 13,
        height: 1.35,
        color: AppColors.tertiaryLabel,
      ),
    );
  }
}

/// Apple's screen-time report before the permission is read: its two tiles
/// with their own radius, colours and labels, as the hub's frame draws them,
/// and a bone where the report writes each figure.
class _ReportSummaryBones extends StatelessWidget {
  const _ReportSummaryBones();

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    return SizedBox(
      height: 104,
      child: Row(
        children: [
          Expanded(
            child: _tile(
              language.t('hub_today').toUpperCase(),
              language.t('hub_private_on_device'),
              boneWidth: 78,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _tile(
              language.t('hub_average_7d').toUpperCase(),
              language.t('hub_last_7_days'),
              boneWidth: 96,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(String title, String subtitle, {required double boneWidth}) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.cardBackgroundStrong,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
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
            Bone.text(
              AppTypography.title3.copyWith(fontSize: 32, height: 1),
              width: boneWidth,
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
      ),
    );
  }
}

/// The advanced figures for a plan that cannot see them: the same shape, blurred,
/// with sample values that stand for nothing, and an invitation to the paywall.
/// No figure of the account is read or computed here.
class _LockedAdvanced extends StatelessWidget {
  const _LockedAdvanced();

  static const List<int> _sampleWeeks = [20, 45, 30, 70, 55, 90, 40, 80];

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    return Stack(
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InsightsChartCard(
                  title: language.t('insights_weekly_title'),
                  child: const InsightsWeeklyBars(minutes: _sampleWeeks),
                ),
                const SizedBox(height: 12),
                InsightsChartCard(
                  title: language.t('insights_heatmap_title'),
                  child: InsightsActivityMap(
                    cells: [
                      for (var i = 0; i < 84; i++)
                        BlackoutHeatCell(
                          minutes: (i * 37 % 5) * 15,
                          future: false,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: Center(
            child: GlassCard(
              padding: const EdgeInsets.all(20),
              borderRadius: 22,
              level: GlassCardLevel.elevated,
              showEdgeGlow: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.lock_fill,
                    size: 26,
                    color: AppColors.primaryOrange,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    language.t('insights_locked_title'),
                    textAlign: TextAlign.center,
                    style: AppTypography.headline.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.label,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    language.t('insights_locked_body'),
                    textAlign: TextAlign.center,
                    style: AppTypography.subhead.copyWith(
                      fontSize: 13,
                      color: AppColors.secondaryLabel,
                    ),
                  ),
                  const SizedBox(height: 14),
                  CupertinoButton(
                    color: AppColors.primaryOrange,
                    borderRadius: BorderRadius.circular(14),
                    minimumSize: const Size(44, 44),
                    onPressed: () => unawaited(
                      showPaywall(context, feature: PaidFeature.advancedStats),
                    ),
                    child: Text(
                      language.t('insights_locked_cta'),
                      style: AppTypography.callout.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.background,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
