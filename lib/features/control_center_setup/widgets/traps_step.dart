import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/liquid_button.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../onboarding_traps.dart';
import 'fly_to_slot_overlay.dart';

/// One tile is a colour square, a gap and the name under it. The grid cell is
/// exactly that, with the name at the largest text scale its label takes, so no
/// tile can spill out of its cell.
const double _trapSide = 52;
const double _trapLabelGap = 4;
const double _trapLabelSize = 12;
const double _trapLabelLineHeight = 1.35;
const double _trapCellHeight =
    _trapSide +
    _trapLabelGap +
    _trapLabelSize * kTrapTextScaleMax * _trapLabelLineHeight;

/// The traps step: the apps that take the user's time.
///
/// Each pick flies to the Screen Time block in the aperçu above, so the block
/// visibly fills as the choices are made. The button reads "Continuer" once an
/// app is picked and "Passer" before that.
class TrapsStep extends StatefulWidget {
  /// The room this step needs under the aperçu, for the eight apps laid out in
  /// two rows: the rows and the gap between them, the button, and the margins
  /// round them (6 above, 8 between the rows, 12 and 48 for the button, 14 below).
  static const double stepHeight = 88 + 2 * _trapCellHeight;

  const TrapsStep({
    super.key,
    required this.selectedIds,
    required this.blockKey,
    required this.onPick,
    required this.onContinue,
  });

  final List<String> selectedIds;

  /// The Screen Time block's slot in the aperçu: where a pick flies to.
  final GlobalKey blockKey;

  /// Called on every tap, whether the app is picked or taken back. The walk
  /// owns the choice; this step only shows it.
  final ValueChanged<OnboardingTrap> onPick;

  final VoidCallback onContinue;

  @override
  State<TrapsStep> createState() => _TrapsStepState();
}

class _TrapsStepState extends State<TrapsStep> with TickerProviderStateMixin {
  static const int _columns = 4;
  static const double _gap = 8;

  /// One key per tile, so a pick can read where its tile sits on screen.
  final Map<String, GlobalKey> _tileKeys = {};

  GlobalKey _keyFor(String id) => _tileKeys.putIfAbsent(id, () => GlobalKey());

  void _tap(OnboardingTrap trap) {
    final picking = !widget.selectedIds.contains(trap.id);
    if (picking) {
      final from = _rectOf(_keyFor(trap.id));
      final to = _rectOf(widget.blockKey);
      if (from != null && to != null) {
        unawaited(
          FlyToSlotOverlay.flyWidget(
            context: context,
            vsync: this,
            from: from,
            to: to,
            ghost: _TrapGhost(trap: trap),
          ),
        );
      }
    }
    widget.onPick(trap);
  }

  /// Where a keyed box sits on screen, with any scaling above it applied.
  ///
  /// The two corners are mapped separately: the box's own size is in its
  /// unscaled units, and the aperçu draws its canvas down with a FittedBox.
  static Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return Rect.fromPoints(
      box.localToGlobal(Offset.zero),
      box.localToGlobal(box.size.bottomRight(Offset.zero)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final traps = OnboardingTraps.all;
    final picked = widget.selectedIds.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var row = 0; row < traps.length; row += _columns) ...[
            if (row > 0) const SizedBox(height: _gap),
            Row(
              children: [
                for (
                  var i = row;
                  i < row + _columns && i < traps.length;
                  i++
                ) ...[
                  if (i > row) const SizedBox(width: _gap),
                  Expanded(
                    child: SizedBox(
                      height: _trapCellHeight,
                      child: _TrapTile(
                        key: _keyFor(traps[i].id),
                        trap: traps[i],
                        selected: widget.selectedIds.contains(traps[i].id),
                        onTap: () => _tap(traps[i]),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 12),
          LiquidButton(
            label: picked
                ? language.t('l12_continue')
                : language.t('l19_traps_skip'),
            fullWidth: true,
            height: 48,
            onPressed: widget.onContinue,
          ),
        ],
      ),
    );
  }
}

/// One app: its colour square, its initial, and its name under it.
class _TrapTile extends StatelessWidget {
  const _TrapTile({
    super.key,
    required this.trap,
    required this.selected,
    this.onTap,
  });

  final OnboardingTrap trap;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: kTrapTextScaleMax);
    final tile = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TrapSquare(trap: trap, side: _trapSide, selected: selected),
        const SizedBox(height: _trapLabelGap),
        Text(
          trap.name,
          textScaler: scaler,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.footnote.copyWith(
            fontSize: _trapLabelSize,
            fontWeight: FontWeight.w600,
            height: _trapLabelLineHeight,
            color: selected ? AppColors.label : AppColors.secondaryLabel,
          ),
        ),
      ],
    );
    final onTap = this.onTap;
    if (onTap == null) return tile;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: tile,
    );
  }
}

/// The stand-in that flies from a tile to the Screen Time block.
class _TrapGhost extends StatelessWidget {
  const _TrapGhost({required this.trap});

  final OnboardingTrap trap;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: 76,
        height: _trapCellHeight,
        child: _TrapTile(trap: trap, selected: true),
      ),
    );
  }
}
