import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../../components/glass_card.dart';
import '../../../components/skeleton.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../state/blackout_stats.dart';

/// A section title, in the capitals the app uses for its section headers.
class InsightsSectionHeader extends StatelessWidget {
  const InsightsSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: AppTypography.overline.copyWith(
        fontSize: 14,
        letterSpacing: 1.9,
        fontWeight: FontWeight.w800,
        color: AppColors.secondaryLabel,
      ),
    );
  }
}

/// One figure on its own card. Figures are never grouped under one shared
/// card: each tile stands by itself.
///
/// Before its figure is read the tile is already there, label and frame
/// included: a null [value] draws a bone of [boneWidth] in its place, and the
/// figure fades in over it once known.
class InsightsStatTile extends StatelessWidget {
  const InsightsStatTile({
    super.key,
    required this.label,
    required this.value,
    this.leading,
    this.caption,
    this.boneWidth = 72,
    this.captionBone = false,
  });

  /// Null when the label itself depends on figures not read yet.
  final String? label;

  /// Null while the figure is not read yet.
  final String? value;
  final Widget? leading;
  final String? caption;

  /// Width of the bone standing in for [value]: tiles differ, as their figures
  /// do.
  final double boneWidth;

  /// Whether the caption is a figure too: while [value] is pending, a bone
  /// stands in for it.
  final bool captionBone;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    final value = this.value;
    final caption = this.caption;
    final pending = value == null;
    final labelStyle = AppTypography.caption1.copyWith(
      fontSize: 11,
      letterSpacing: 1.1,
      fontWeight: FontWeight.w700,
      color: AppColors.secondaryLabel,
    );
    final valueStyle = AppTypography.mono.copyWith(
      fontSize: 22,
      fontWeight: FontWeight.w800,
      color: AppColors.label,
    );
    final captionStyle = AppTypography.footnote.copyWith(
      fontSize: 12,
      color: AppColors.tertiaryLabel,
    );
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          BoneSwap(
            pending: label == null,
            bone: _start(Bone.text(labelStyle, width: 112)),
            child: _start(
              Text(
                label?.toUpperCase() ?? '',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: labelStyle,
              ),
            ),
          ),
          const SizedBox(height: 8),
          BoneSwap(
            pending: pending,
            bone: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 8)],
                Bone.text(valueStyle, width: boneWidth),
              ],
            ),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 8)],
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value ?? '',
                      maxLines: 1,
                      style: valueStyle,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (caption != null || (pending && captionBone)) ...[
            const SizedBox(height: 6),
            BoneSwap(
              pending: pending && captionBone,
              bone: _start(Bone.text(captionStyle, width: 96)),
              child: _start(Text(caption ?? '', style: captionStyle)),
            ),
          ],
        ],
      ),
    );
  }

  /// Holds a slot at the start of the full line, so a bone and the text that
  /// replaces it begin at the same place.
  static Widget _start(Widget child) =>
      Align(alignment: Alignment.centerLeft, child: child);
}

/// Two tiles side by side, as tall as the taller of the two.
class InsightsTilePair extends StatelessWidget {
  const InsightsTilePair({
    super.key,
    required this.first,
    required this.second,
  });

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: first),
          const SizedBox(width: 12),
          Expanded(child: second),
        ],
      ),
    );
  }
}

/// A chart on its own card, with a short title above it.
class InsightsChartCard extends StatelessWidget {
  const InsightsChartCard({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTypography.headline.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.label,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

/// One bar per week, the tallest one at the top of the area. A week with no
/// session keeps a faint stub so the eight weeks stay readable.
///
/// Null [minutes] (not read yet) draws the eight bars as bones of uneven
/// heights, in the same area.
class InsightsWeeklyBars extends StatelessWidget {
  const InsightsWeeklyBars({super.key, required this.minutes});

  final List<int>? minutes;

  /// Heights of the bone bars, as a share of the tallest: uneven, like weeks.
  static const List<double> _boneHeights = [
    0.42, 0.66, 0.5, 0.84, 0.58, 1, 0.46, 0.74, //
  ];

  @override
  Widget build(BuildContext context) {
    final minutes = this.minutes;
    return BoneSwap(
      pending: minutes == null,
      bone: _bars([
        for (final share in _boneHeights)
          Bone(height: 4 + 100 * share, radius: 4),
      ]),
      child: _bars(_valueBars(minutes ?? const [])),
    );
  }

  static Widget _bars(List<Widget> bars) {
    return SizedBox(
      height: 110,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final bar in bars)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: bar,
              ),
            ),
        ],
      ),
    );
  }

  static List<Widget> _valueBars(List<int> minutes) {
    final highest = minutes.fold<int>(
      0,
      (best, value) => math.max(best, value),
    );
    return [
      for (final value in minutes)
        Container(
          height: highest == 0 ? 4 : 4 + 100 * value / highest,
          decoration: BoxDecoration(
            color: AppColors.rankAccent.withValues(
              alpha: value == 0 ? 0.14 : 0.85,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
    ];
  }
}

/// The activity map: one column per week, Monday on top, the darker the more
/// minutes that day. [cells] holds twelve weeks of seven days, column by column.
///
/// Null [cells] (not read yet) draws the same twelve weeks with a bone in each
/// day.
class InsightsActivityMap extends StatelessWidget {
  const InsightsActivityMap({super.key, required this.cells});

  final List<BlackoutHeatCell>? cells;

  static const int _boneWeeks = 12;

  @override
  Widget build(BuildContext context) {
    final cells = this.cells;
    return BoneSwap(
      pending: cells == null,
      bone: _grid(
        _boneWeeks,
        (_) => const Bone(height: double.infinity, radius: 3),
      ),
      child: cells == null ? const SizedBox.shrink() : _valueGrid(cells),
    );
  }

  static Widget _valueGrid(List<BlackoutHeatCell> cells) {
    var highest = 0;
    for (final cell in cells) {
      if (cell.minutes > highest) highest = cell.minutes;
    }
    return _grid(
      cells.length ~/ 7,
      (index) => DecoratedBox(
        decoration: BoxDecoration(
          color: _cellColor(cells[index], highest),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
  }

  static Widget _grid(int weeks, Widget Function(int index) day) {
    return Row(
      children: [
        for (var week = 0; week < weeks; week++)
          Expanded(
            child: Column(
              children: [
                for (var weekday = 0; weekday < 7; weekday++)
                  AspectRatio(
                    aspectRatio: 1,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: day(week * 7 + weekday),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// A day without Blackout: a tint of the text colour, so the cell reads on
  /// a dark card and on a light one. Days still to come are fainter.
  static Color get emptyCellColor => AppColors.label.withValues(alpha: 0.07);
  static Color get _futureCellColor => AppColors.label.withValues(alpha: 0.03);

  /// A day with Blackout, [share] of the busiest day (0 to 1). Light themes
  /// take the deeper accent from a higher floor: their pale accent at a quarter
  /// was the grey of an empty day.
  static Color activityColor(double share) {
    final floor = AppColors.isDark ? 0.25 : 0.4;
    final color = AppColors.isDark ? AppColors.rankAccent : AppColors.accent;
    return color.withValues(alpha: floor + (1 - floor) * share);
  }

  static Color _cellColor(BlackoutHeatCell cell, int highest) {
    if (cell.future) return _futureCellColor;
    if (cell.minutes <= 0 || highest <= 0) return emptyCellColor;
    return activityColor(cell.minutes / highest);
  }
}

/// The key under the activity map: from less to more, in five steps.
class InsightsHeatLegend extends StatelessWidget {
  const InsightsHeatLegend({super.key, required this.less, required this.more});

  final String less;
  final String more;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.caption1.copyWith(
      fontSize: 11,
      color: AppColors.tertiaryLabel,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(less, style: style),
        const SizedBox(width: 6),
        // An empty day, then the lightest to the busiest day of the map.
        for (final share in const [null, 0.0, 1 / 3, 2 / 3, 1.0])
          Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(
              color: share == null
                  ? InsightsActivityMap.emptyCellColor
                  : InsightsActivityMap.activityColor(share),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        const SizedBox(width: 6),
        Text(more, style: style),
      ],
    );
  }
}
