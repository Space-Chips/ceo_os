import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_models.dart';
import 'package:ceo_os/features/control_center_setup/widgets/control_center_slot.dart';
import 'package:ceo_os/features/control_center_setup/widgets/control_center_slot_grid.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The empty slot is the thing the narrator introduces, so it must not be on
/// screen before the line that introduces it has finished being written.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  Future<void> pumpGrid(
    WidgetTester tester, {
    required List<ControlCenterItem?> slots,
    required bool revealEnabled,
  }) async {
    final language = LanguageProvider();
    addTearDown(language.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<LanguageProvider>.value(
        value: language,
        child: CupertinoApp(
          home: CupertinoPageScaffold(
            child: Center(
              child: SizedBox(
                width: 350,
                child: ControlCenterSlotGrid(
                  slots: slots,
                  revealProgressively: true,
                  revealEnabled: revealEnabled,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('no slot is shown while the narrator is still writing', (
    tester,
  ) async {
    await pumpGrid(
      tester,
      slots: List<ControlCenterItem?>.filled(4, null),
      revealEnabled: false,
    );
    expect(find.byType(ControlCenterSlot), findsNothing);
  });

  testWidgets('one slot appears once the line has landed', (tester) async {
    await pumpGrid(
      tester,
      slots: List<ControlCenterItem?>.filled(4, null),
      revealEnabled: true,
    );
    expect(find.byType(ControlCenterSlot), findsOneWidget);

    // And it grows in rather than snapping to full size.
    final early = tester.widget<ControlCenterSlot>(
      find.byType(ControlCenterSlot),
    );
    expect(early.appearProgress, lessThan(1));
    await tester.pump(const Duration(milliseconds: 1400));
    final settled = tester.widget<ControlCenterSlot>(
      find.byType(ControlCenterSlot),
    );
    expect(settled.appearProgress, 1);
  });

  testWidgets('filled slots stay visible even while the narrator writes', (
    tester,
  ) async {
    await pumpGrid(
      tester,
      slots: <ControlCenterItem?>[
        ControlCenterModuleItem(MainModule.todo),
        null,
        null,
        null,
      ],
      revealEnabled: false,
    );
    // The app already added is not hidden — only the next invitation waits.
    expect(find.byType(ControlCenterSlot), findsOneWidget);
  });
}
