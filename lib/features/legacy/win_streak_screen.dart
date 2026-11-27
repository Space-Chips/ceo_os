import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import '../../core/access/screen_time_home.dart';
import 'package:provider/provider.dart';

import '../../components/components.dart';
import '../../components/skeleton.dart';
import '../../core/models/user_models.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/repositories/feature_repository.dart';
import '../../core/repositories/win_streak_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

class WinStreakScreen extends StatefulWidget {
  const WinStreakScreen({super.key, this.features, this.winStreaks});

  /// Where the streak and the recent sessions are read. The repositories
  /// unless a test says otherwise.
  final FeatureRepository? features;
  final WinStreakRepository? winStreaks;

  @override
  State<WinStreakScreen> createState() => _WinStreakScreenState();
}

class _WinStreakScreenState extends State<WinStreakScreen> {
  late final FeatureRepository _featureRepo =
      widget.features ?? FeatureRepository();
  late final WinStreakRepository _winStreakRepo =
      widget.winStreaks ?? WinStreakRepository();

  WinStreak? _streak;
  List<Map<String, dynamic>> _recentSessions = const [];

  /// Set once the first read is done. Until then the page stands as its
  /// skeleton; it never goes back to it.
  bool _hasLoaded = false;

  @override
  void initState() {
    super.initState();
    // The streak and the sessions the device holds are on the first frame
    // (L39); the reads below only bring them up to date.
    final streak = _winStreakRepo.peekWinStreak();
    final sessions = _winStreakRepo.peekRecentSessions();
    if (streak != null && sessions != null) {
      _streak = streak.streak;
      _recentSessions = sessions.take(10).toList(growable: false);
      _hasLoaded = true;
    }
    _load();
  }

  Future<void> _load() async {
    // Side by side: neither read waits on the other.
    final (streak, sessions) = await (
      _featureRepo.getWinStreak(),
      _winStreakRepo.recentSessions(),
    ).wait;
    if (!mounted) return;
    setState(() {
      _streak = streak;
      _recentSessions = sessions;
      _hasLoaded = true;
    });
  }

  int get _successRate {
    final completed = _streak?.totalCompletedSessions ?? 0;
    final failed = _streak?.totalFailedSessions ?? 0;
    if (completed + failed == 0) return 0;
    return ((completed / (completed + failed)) * 100).round();
  }

  String _t(String key) => context.read<LanguageProvider>().t(key);

  String _sessionLine(Map<String, dynamic> row) {
    final duration = (row['duration_minutes'] as num?)?.toInt() ?? 0;
    final completed = row['completed'] == true;
    return '${completed ? _t('widget_completed') : _t('l16_stopped_early')} • ${duration}m';
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    context.watch<LanguageProvider>();
    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      child: AmbientBackdrop(
        child: SafeArea(
          child: SkeletonSwap(
            loading: !_hasLoaded,
            skeleton: (_) => _page(loaded: false),
            child: (_) => _page(loaded: true),
          ),
        ),
      ),
    );
  }

  /// Lengths of the placeholder session lines, as a share of their row.
  static const List<double> _sessionBoneWidths = [0.5, 0.42, 0.56, 0.46, 0.52];

  /// The page, or before the first read its skeleton: the bar, the cards,
  /// their icons and labels are real; the figures and the sessions are bones.
  Widget _page({required bool loaded}) {
    final sessionStyle = AppTypography.callout.copyWith(
      fontSize: 13,
      color: AppColors.secondaryLabel.withValues(alpha: 0.85),
      fontWeight: FontWeight.w600,
    );
    return ListView(
      physics: loaded ? null : const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      children: [
        _topBar(),
        const SizedBox(height: 10),
        _mainStreakCard(loaded: loaded),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: _statCard(
                icon: CupertinoIcons.rosette,
                color: AppColors.warning,
                value: loaded ? '${_streak?.longestStreak ?? 0}' : null,
                label: _t('focus_record').toUpperCase(),
                boneWidth: 34,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _statCard(
                icon: CupertinoIcons.arrow_up_right,
                color: AppColors.success,
                value: loaded ? '$_successRate%' : null,
                label: _t('focus_success').toUpperCase(),
                boneWidth: 54,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _statCard(
                icon: CupertinoIcons.check_mark_circled,
                color: AppColors.info,
                value: loaded
                    ? '${_streak?.totalCompletedSessions ?? 0}'
                    : null,
                label: _t('focus_complete').toUpperCase(),
                boneWidth: 26,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: _winCardDecoration(radius: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t('l16_recent_sessions').toUpperCase(),
                style: AppTypography.overline.copyWith(
                  fontSize: 18,
                  color: AppColors.label,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 14),
              if (!loaded)
                for (final width in _sessionBoneWidths)
                  _sessionRow(
                    FractionallySizedBox(
                      widthFactor: width,
                      child: Bone.text(sessionStyle),
                    ),
                  )
              else if (_recentSessions.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 40,
                    horizontal: 12,
                  ),
                  child: Center(
                    child: Text(
                      _t('l16_no_sessions_yet'),
                      textAlign: TextAlign.center,
                      style: AppTypography.footnote.copyWith(
                        fontSize: 13,
                        color: AppColors.tertiaryLabel.withValues(alpha: 0.65),
                        height: 1.35,
                      ),
                    ),
                  ),
                )
              else
                ..._recentSessions
                    .take(8)
                    .map(
                      (row) => _sessionRow(
                        Text(_sessionLine(row), style: sessionStyle),
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }

  /// One finished session; its line is given by [line].
  Widget _sessionRow(Widget line) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: AppColors.white.withValues(alpha: 0.04),
        ),
        child: Align(alignment: Alignment.centerLeft, child: line),
      ),
    );
  }

  Widget _topBar() {
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            minimumSize: Size.zero,
            onPressed: () => goToScreenTimeHome(context),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.back,
                  size: 20,
                  color: AppColors.secondaryLabel,
                ),
                const SizedBox(width: 4),
                Text(
                  _t('screen_time'),
                  style: AppTypography.callout.copyWith(
                    fontSize: 16,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            minimumSize: Size.zero,
            onPressed: () => context.go('/home'),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.house,
                  size: 20,
                  color: AppColors.secondaryLabel,
                ),
                const SizedBox(width: 4),
                Text(
                  _t('home'),
                  style: AppTypography.callout.copyWith(
                    fontSize: 16,
                    color: AppColors.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The current streak. Before the first read its figures and the line that
  /// depends on them are bones; the flame and the labels are already there.
  Widget _mainStreakCard({required bool loaded}) {
    final streak = _streak?.currentStreak ?? 0;
    final bestStreak = _streak?.longestStreak ?? 0;
    final streakStyle = AppTypography.heroNumber.copyWith(
      fontSize: 96,
      color: AppColors.warning,
      fontWeight: FontWeight.w700,
      height: 0.92,
    );
    final lineStyle = AppTypography.footnote.copyWith(
      fontSize: 13,
      color: AppColors.secondaryLabel.withValues(alpha: 0.7),
    );
    final bestStyle = AppTypography.footnote.copyWith(
      fontSize: 13,
      color: AppColors.secondaryLabel.withValues(alpha: 0.85),
      fontWeight: FontWeight.w600,
    );
    final momentumStyle = AppTypography.footnote.copyWith(
      fontSize: 13,
      color: AppColors.secondaryLabel.withValues(alpha: 0.6),
      fontWeight: FontWeight.w500,
    );
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: _winCardDecoration(radius: 24),
      child: Column(
        children: [
          Icon(
            CupertinoIcons.flame,
            size: 36,
            color: AppColors.primaryOrange.withValues(alpha: 0.9),
          ),
          const SizedBox(height: 12),
          Text(
            _t('insights_streak_current').toUpperCase(),
            style: AppTypography.overline.copyWith(
              fontSize: 14,
              color: AppColors.secondaryLabel.withValues(alpha: 0.7),
              fontWeight: FontWeight.w600,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 10),
          if (loaded)
            Text('$streak', style: streakStyle)
          else
            // A figure, not an avatar: a block a little wider than one digit,
            // at the numeral's height, with the corners of a card.
            Bone.text(streakStyle, width: 64, corner: 12),
          const SizedBox(height: 10),
          if (loaded)
            RichText(
              text: TextSpan(
                style: lineStyle,
                children: [
                  TextSpan(text: '${_t('l16_best_streak')} '),
                  TextSpan(
                    text: '$bestStreak ${_t('l16_days')}',
                    style: bestStyle,
                  ),
                ],
              ),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${_t('l16_best_streak')} ', style: lineStyle),
                Bone.text(bestStyle, width: 52),
              ],
            ),
          const SizedBox(height: 8),
          if (loaded)
            Text(
              streak == 0
                  ? _t('l16_start_first_session')
                  : _t('l16_keep_momentum'),
              style: momentumStyle,
            )
          else
            Bone.text(momentumStyle, width: 168),
        ],
      ),
    );
  }

  /// A figure on its own card; a bone of [boneWidth] while [value] is not
  /// read.
  Widget _statCard({
    required IconData icon,
    required Color color,
    required String? value,
    required String label,
    double boneWidth = 40,
  }) {
    final valueStyle = AppTypography.title2.copyWith(
      fontSize: 28,
      color: color,
      fontWeight: FontWeight.w700,
      height: 0.95,
    );
    return _WinPressScale(
      onTap: () {},
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: _winCardDecoration(radius: 18),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.moduleIconBackground,
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 10),
            if (value == null)
              Bone.text(valueStyle, width: boneWidth)
            else
              Text(value, style: valueStyle),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.visible,
              style: AppTypography.caption1.copyWith(
                fontSize: 10,
                color: AppColors.tertiaryLabel.withValues(alpha: 0.7),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
              ),
            ),
          ],
        ),
      ),
    );
  }

  BoxDecoration _winCardDecoration({double radius = 18}) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.cardBackgroundStrong, AppColors.cardBase],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppColors.border, width: 1),
      boxShadow: [
        BoxShadow(
          color: AppColors.glassShadow.withValues(alpha: 0.3),
          blurRadius: 30,
          offset: const Offset(0, 10),
        ),
      ],
    );
  }
}

class _WinPressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _WinPressScale({required this.child, required this.onTap});

  @override
  State<_WinPressScale> createState() => _WinPressScaleState();
}

class _WinPressScaleState extends State<_WinPressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 1.01 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onTap,
          child: widget.child,
        ),
      ),
    );
  }
}
