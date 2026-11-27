import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/liquid_button.dart';
import '../../../core/providers/language_provider.dart';
import '../control_center_setup_models.dart';
import 'control_center_slot_grid.dart';

/// The empty control center: a single slot, zooming itself into existence.
///
/// The grid owns the reveal (see [ControlCenterSlotGrid.revealProgressively]),
/// so there is nothing to sequence here.
class ControlCenterEmptyState extends StatelessWidget {
  final VoidCallback onPrimary;

  /// The narrator says what the slot is before it exists — see
  /// [ControlCenterSlotGrid.revealEnabled].
  final bool revealSlot;

  const ControlCenterEmptyState({
    super.key,
    required this.onPrimary,
    this.revealSlot = true,
  });

  @override
  Widget build(BuildContext context) {
    final isFr = context
        .watch<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    final empty = ControlCenterSetupState.initial().copyWith(
      selectedModules: const [],
      selectedShortcuts: const [],
      enabledDashboardWidgets: const {},
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          ControlCenterSlotGrid(
            slots: empty.slots,
            revealProgressively: true,
            revealEnabled: revealSlot,
            onTapEmptySlot: (_) => onPrimary(),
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
