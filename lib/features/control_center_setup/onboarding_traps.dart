import 'package:flutter/cupertino.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// The largest text scale the trap squares and their names take. Their sizes are
/// fixed, so an unbounded scale would push an initial or a name out of its place:
/// the grid is measured for this one.
const double kTrapTextScaleMax = 1.2;

/// An app that takes the user's time, offered on the traps step.
///
/// The name is a brand, so it is never translated. The tile is drawn from
/// [color] and [initial] rather than from a logo asset: the step ships no images
/// and no new dependency.
class OnboardingTrap {
  final String id;
  final String name;
  final String initial;
  final Color color;
  final Color textColor;

  /// The Android packages the app ships under. The blocking editor ticks these
  /// on a first block, so one app can be picked whichever build is installed.
  final List<String> androidPackages;

  const OnboardingTrap({
    required this.id,
    required this.name,
    required this.initial,
    required this.color,
    required this.textColor,
    required this.androidPackages,
  });
}

/// The eight apps the traps step offers, in the order they are drawn.
abstract final class OnboardingTraps {
  static const List<OnboardingTrap> all = [
    OnboardingTrap(
      id: 'tiktok',
      name: 'TikTok',
      initial: 'T',
      color: Color(0xFF010101),
      textColor: Color(0xFFFFFFFF),
      androidPackages: ['com.zhiliaoapp.musically', 'com.ss.android.ugc.trill'],
    ),
    OnboardingTrap(
      id: 'instagram',
      name: 'Instagram',
      initial: 'I',
      color: Color(0xFFE1306C),
      textColor: Color(0xFFFFFFFF),
      androidPackages: ['com.instagram.android'],
    ),
    OnboardingTrap(
      id: 'youtube',
      name: 'YouTube',
      initial: 'Y',
      color: Color(0xFFFF0000),
      textColor: Color(0xFFFFFFFF),
      androidPackages: ['com.google.android.youtube'],
    ),
    OnboardingTrap(
      id: 'snapchat',
      name: 'Snapchat',
      initial: 'S',
      color: Color(0xFFFFFC00),
      textColor: Color(0xFF000000),
      androidPackages: ['com.snapchat.android'],
    ),
    OnboardingTrap(
      id: 'x',
      name: 'X',
      initial: 'X',
      color: Color(0xFF000000),
      textColor: Color(0xFFFFFFFF),
      androidPackages: ['com.twitter.android'],
    ),
    OnboardingTrap(
      id: 'reddit',
      name: 'Reddit',
      initial: 'R',
      color: Color(0xFFFF4500),
      textColor: Color(0xFFFFFFFF),
      androidPackages: ['com.reddit.frontpage'],
    ),
    OnboardingTrap(
      id: 'netflix',
      name: 'Netflix',
      initial: 'N',
      color: Color(0xFFE50914),
      textColor: Color(0xFFFFFFFF),
      androidPackages: ['com.netflix.mediaclient'],
    ),
    OnboardingTrap(
      id: 'facebook',
      name: 'Facebook',
      initial: 'F',
      color: Color(0xFF1877F2),
      textColor: Color(0xFFFFFFFF),
      androidPackages: ['com.facebook.katana'],
    ),
  ];

  static OnboardingTrap? byId(String id) {
    for (final trap in all) {
      if (trap.id == id) return trap;
    }
    return null;
  }

  /// The Android packages of the traps picked by [ids], in pick order.
  static List<String> androidPackagesFor(Iterable<String> ids) => [
    for (final id in ids) ...?byId(id)?.androidPackages,
  ];
}

/// The colour square of a trap: its colour, its initial, and a contour that reads
/// on either theme. TikTok and X are nearly black, and would vanish into a dark
/// background without one.
class TrapSquare extends StatelessWidget {
  const TrapSquare({
    super.key,
    required this.trap,
    required this.side,
    this.selected = false,
  });

  final OnboardingTrap trap;
  final double side;

  /// Drawn with the stronger contour, as a pick is.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: kTrapTextScaleMax);
    return Container(
      width: side,
      height: side,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(side * 0.3),
        color: trap.color,
        border: Border.all(
          color: selected
              ? AppColors.label
              : AppColors.label.withValues(alpha: 0.28),
          width: selected ? 2 : 0.5,
        ),
      ),
      // The initial is sized from the square, so the two stay in proportion.
      child: Text(
        trap.initial,
        textScaler: scaler,
        style: AppTypography.title3.copyWith(
          fontSize: side * 0.42,
          fontWeight: FontWeight.w800,
          color: trap.textColor,
        ),
      ),
    );
  }
}
