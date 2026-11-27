import 'package:flutter/cupertino.dart';

import '../core/services/trial_offer.dart';
import '../core/theme/app_colors.dart';
import 'skeleton.dart';

/// The free trial as three days on one lit line: today (everything opens),
/// the reminder, and the first charge with its real price. The days are days
/// of the trial rather than calendar dates, so the line stays one row on a
/// small screen.
///
/// The line is lit from today to the reminder, the part the user lives for
/// free, and fades toward the charge. It sits on the paywall's night surface
/// and uses its colours.
///
/// Everything dynamic comes from the caller (the timeline from [TrialTimeline],
/// the price from the store product), so this line can never state a number the
/// store does not. Its words come from the translation tables.
class TrialTimelineCard extends StatelessWidget {
  final TrialTimeline timeline;

  /// Store-formatted price taken at the end of the trial ("12,99 €").
  final String priceLabel;
  final BillingCadence cadence;

  /// Looks a translation key up in the app's language.
  final String Function(String key) t;

  const TrialTimelineCard({
    super.key,
    required this.timeline,
    required this.priceLabel,
    required this.cadence,
    required this.t,
  });

  static const double _dot = 26;

  List<_Point> _points() {
    final perPeriod = switch (cadence) {
      BillingCadence.week => t('paywall_per_week'),
      BillingCadence.month => t('paywall_per_month'),
      BillingCadence.other => '',
    };
    final reminderDay = timeline.reminderDay;
    return [
      _Point(
        icon: CupertinoIcons.lock_open_fill,
        tone: _Tone.lit,
        title: t('paywall_tl_start'),
        sub: t('paywall_tl_start_sub'),
      ),
      if (reminderDay != null)
        _Point(
          icon: CupertinoIcons.bell_fill,
          tone: _Tone.soft,
          title: t('paywall_tl_reminder').replaceAll('{day}', '$reminderDay'),
          sub: t('paywall_tl_reminder_sub'),
        ),
      _Point(
        icon: CupertinoIcons.creditcard_fill,
        tone: _Tone.plain,
        title: t(
          'paywall_tl_charge',
        ).replaceAll('{day}', '${timeline.trialDays}'),
        sub: t(
          'paywall_tl_charge_sub',
        ).replaceAll('{amount}', '$priceLabel$perPeriod'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final points = _points();
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: points.map((p) => '${p.title} ${p.sub}').join(', '),
      child: Stack(
        children: [
          // The line, behind the marks: lit through the free days, fading
          // toward the charge.
          Positioned(
            left: _dot / 2,
            right: _dot / 2,
            top: _dot / 2 - 1,
            child: Container(
              height: 2,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(1),
                gradient: LinearGradient(
                  colors: [
                    AppColors.paywallAccent,
                    AppColors.paywallAccent.withValues(alpha: 0.7),
                    AppColors.white.withValues(alpha: 0.14),
                  ],
                  stops: points.length == 3
                      ? const [0, 0.5, 1]
                      : const [0, 0.1, 1],
                ),
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < points.length; i++)
                Expanded(
                  child: _PointColumn(
                    point: points[i],
                    alignment: i == 0
                        ? CrossAxisAlignment.start
                        : i == points.length - 1
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.center,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The timeline's place while the store has not said whether there is a
/// trial: the line, three marks and their two lines of text, as bones, at the
/// card's exact height (most users are offered one).
class TrialTimelineBone extends StatelessWidget {
  const TrialTimelineBone({super.key});

  static const _title = TextStyle(fontSize: 13, height: 1.2);
  static const _sub = TextStyle(fontSize: 12, height: 1.25);

  @override
  Widget build(BuildContext context) {
    Widget point(CrossAxisAlignment alignment, double title, double sub) =>
        Column(
          crossAxisAlignment: alignment,
          children: [
            const Bone.circle(size: TrialTimelineCard._dot),
            const SizedBox(height: 7),
            Bone.text(_title, width: title),
            Bone.text(_sub, width: sub),
          ],
        );
    return Stack(
      children: [
        const Positioned(
          left: TrialTimelineCard._dot / 2,
          right: TrialTimelineCard._dot / 2,
          top: TrialTimelineCard._dot / 2 - 1,
          child: Bone(height: 2, radius: 1),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: point(CrossAxisAlignment.start, 74, 44)),
            Expanded(child: point(CrossAxisAlignment.center, 56, 42)),
            Expanded(child: point(CrossAxisAlignment.end, 54, 66)),
          ],
        ),
      ],
    );
  }
}

/// How bright a mark is: today is lit, the reminder glows, the charge is plain.
enum _Tone { lit, soft, plain }

class _Point {
  final IconData icon;
  final _Tone tone;
  final String title;
  final String sub;

  const _Point({
    required this.icon,
    required this.tone,
    required this.title,
    required this.sub,
  });
}

/// One day: its mark on the line, then its name and what happens.
class _PointColumn extends StatelessWidget {
  final _Point point;
  final CrossAxisAlignment alignment;

  const _PointColumn({required this.point, required this.alignment});

  @override
  Widget build(BuildContext context) {
    final (Color fill, Color border, Color ink) = switch (point.tone) {
      _Tone.lit => (
        AppColors.paywallAccent,
        AppColors.paywallAccent,
        AppColors.paywallInk,
      ),
      _Tone.soft => (
        AppColors.paywallGround,
        AppColors.paywallAccent.withValues(alpha: 0.7),
        AppColors.paywallAccentLight,
      ),
      _Tone.plain => (
        AppColors.paywallGround,
        AppColors.white.withValues(alpha: 0.2),
        AppColors.paywallSecondary,
      ),
    };
    final textAlign = switch (alignment) {
      CrossAxisAlignment.start => TextAlign.start,
      CrossAxisAlignment.end => TextAlign.end,
      _ => TextAlign.center,
    };
    return Column(
      crossAxisAlignment: alignment,
      children: [
        Container(
          width: TrialTimelineCard._dot,
          height: TrialTimelineCard._dot,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: Border.all(color: border, width: 1.2),
          ),
          child: Icon(point.icon, size: 12, color: ink),
        ),
        const SizedBox(height: 7),
        Text(
          point.title,
          textAlign: textAlign,
          style: const TextStyle(
            fontSize: 13,
            height: 1.2,
            fontWeight: FontWeight.w700,
            color: AppColors.paywallLabel,
          ),
        ),
        Text(
          point.sub,
          textAlign: textAlign,
          style: const TextStyle(
            fontSize: 12,
            height: 1.25,
            fontWeight: FontWeight.w500,
            color: AppColors.paywallSecondary,
          ),
        ),
      ],
    );
  }
}
