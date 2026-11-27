import 'package:flutter/cupertino.dart';

import '../control_center_setup_models.dart';
import 'control_center_slot.dart';

class ControlCenterSlotGrid extends StatefulWidget {
  final List<ControlCenterItem?> slots;
  final void Function(int index)? onTapEmptySlot;
  final void Function(String itemId)? onRemoveItem;
  final bool showRemove;
  final List<double>? appearProgressByIndex;
  final int? pulsingIndex;
  final List<GlobalKey>? slotKeys;

  /// Show only the slots that matter *right now*: everything already filled,
  /// plus one empty one. Each new empty slot zooms itself in.
  ///
  /// Four empty squares at once read as four chores; one square reads as one
  /// invitation, and the next one only shows up once the first is filled — so
  /// the user is never looking at a hole they left behind.
  final bool revealProgressively;

  /// Whether the empty invitation is allowed on screen yet. The narrator says
  /// what the slot is *before* it exists; it appears once the line has finished
  /// being written, not while the user is still reading.
  final bool revealEnabled;

  const ControlCenterSlotGrid({
    super.key,
    required this.slots,
    this.onTapEmptySlot,
    this.onRemoveItem,
    this.showRemove = false,
    this.appearProgressByIndex,
    this.pulsingIndex,
    this.slotKeys,
    this.revealProgressively = false,
    this.revealEnabled = true,
  });

  @override
  State<ControlCenterSlotGrid> createState() => _ControlCenterSlotGridState();
}

class _ControlCenterSlotGridState extends State<ControlCenterSlotGrid>
    with SingleTickerProviderStateMixin {
  // Long enough to read as a zoom rather than a pop.
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );

  late int _visible = _targetVisible;

  @override
  void initState() {
    super.initState();
    if (!widget.revealProgressively) {
      _reveal.value = 1;
    } else if (_visible > 0) {
      _reveal.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant ControlCenterSlotGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _targetVisible;
    if (target != _visible) {
      final grew = target > _visible;
      setState(() => _visible = target);
      // Only the newly revealed slot animates; the ones already there stay put.
      if (widget.revealProgressively && grew) _reveal.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  List<ControlCenterItem?> get _normalized {
    final out = widget.slots.take(4).toList();
    while (out.length < 4) {
      out.add(null);
    }
    return out;
  }

  int get _targetVisible {
    if (!widget.revealProgressively) return 4;
    final filled = _normalized.where((slot) => slot != null).length;
    // What is already filled stays put; only the empty invitation waits for the
    // narrator to finish saying what it is.
    if (!widget.revealEnabled) return filled;
    return (filled + 1).clamp(0, 4);
  }

  double _appearFor(int index) {
    if (widget.revealProgressively) {
      return index == _visible - 1 ? _reveal.value : 1;
    }
    final provided = widget.appearProgressByIndex;
    if (provided == null) return 1;
    return provided.length > index ? provided[index] : 1;
  }

  Widget _slotTile(int index, List<ControlCenterItem?> slots) {
    final item = slots[index];
    final keys = widget.slotKeys;
    return Container(
      key: keys != null && keys.length > index ? keys[index] : null,
      child: ControlCenterSlot(
        item: item,
        appearProgress: _appearFor(index),
        pulse: widget.pulsingIndex == index,
        showRemove: widget.showRemove,
        onTap: item == null && widget.onTapEmptySlot != null
            ? () => widget.onTapEmptySlot!(index)
            : null,
        // A slot that cannot be emptied offers no remove control at all: a
        // button that does nothing is worse than no button (D12).
        onRemove:
            item != null &&
                widget.onRemoveItem != null &&
                !ControlCenterCatalog.alwaysOnItemIds.contains(item.id)
            ? () => widget.onRemoveItem!(item.id)
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slots = _normalized;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Two columns, square tiles — the same cell size whether one slot is
        // showing or four, so nothing resizes as the grid fills up.
        final tile = ((constraints.maxWidth - 12) / 2) - 0.01;

        return AnimatedBuilder(
          animation: _reveal,
          builder: (context, _) {
            final count = widget.revealProgressively ? _visible : 4;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (int i = 0; i < count; i++)
                  SizedBox(
                    width: tile,
                    height: tile,
                    child: _slotTile(i, slots),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
