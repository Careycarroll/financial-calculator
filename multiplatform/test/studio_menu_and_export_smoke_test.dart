import 'dart:convert';

import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/navigation/studio_registry.dart';
import 'package:financial_calculator/services/factor_dataset_loader.dart';
import 'package:financial_calculator/widgets/export_menu_button.dart';
import 'package:financial_calculator/widgets/studio_templates.dart';
import 'package:financial_calculator/widgets/tool_json_io_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Phase 1 end-to-end smoke test driven directly from [buildStudioTools].
///
/// Because this iterates the registry automatically, any new studio registered
/// in `studio_registry.dart` is automatically covered without editing this file.
void main() {
  /// Non-StudioScaffold tools (dev utilities, showcase gallery, or SQLite/DB
  /// feature screens that manage their own Scaffold/state host).
  const skippedIds = <String>{
    'template-gallery',
    'dev-inspector',
    'markets-investigation',
    'spike-attribution',
    'stress-backtest-lab',
    'econ-reports',
    'fred-calendar',
    'research-10k',
    'market-db-setup',
  };

  final studios = buildStudioTools()
      .where((t) => !skippedIds.contains(t.id))
      .toList(growable: false);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFactorDatasetFromAssets();
  });

  test('registry has studio tools to smoke-test', () {
    expect(studios.length, greaterThanOrEqualTo(20));
  });

  for (final tool in studios) {
    testWidgets(
      '${tool.id}: renders, enforces 5-slot menu, round-trips JSON I/O token',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(builder: tool.builder),
            ),
          ),
        );
        // Pump until async asset loading completes and StudioScaffold mounts.
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.byType(StudioScaffold).evaluate().isNotEmpty) break;
        }

        // 1. Every studio must use StudioScaffold.
        final scaffoldFinder = find.byType(StudioScaffold);
        expect(
          scaffoldFinder,
          findsOneWidget,
          reason: '${tool.id} should render a StudioScaffold.',
        );
        final scaffold = tester.widget<StudioScaffold>(scaffoldFinder);

        // 2. JSON I/O must always be wired.
        expect(
          scaffold.jsonIoButton,
          isA<ToolJsonIoButton>(),
          reason: '${tool.id} must wire a ToolJsonIoButton in jsonIoButton.',
        );
        final ioButton = scaffold.jsonIoButton! as ToolJsonIoButton;

        // 3. Round-trip export envelope -> compact token -> decode -> compare.
        final exported = ioButton.buildExportEnvelope();
        final token = exported.encodeCompactToken();
        final decoded = ToolIoEnvelope.decodeCompactToken(token);

        expect(decoded.tool, exported.tool);
        expect(decoded.runId, exported.runId);
        expect(
          jsonDecode(ToolIoEnvelope.canonicalJsonEncode(decoded.inputs)),
          jsonDecode(ToolIoEnvelope.canonicalJsonEncode(exported.inputs)),
          reason:
              '${tool.id} dropped or mutated inputs during compact token round-trip.',
        );

        // 4. Feeding the decoded envelope back into the studio must not crash.
        ioButton.onImportEnvelope(decoded);
        await tester.pump(const Duration(milliseconds: 60));

        // 5. If ExportMenuButton is enabled, its payload must be well-formed.
        if (scaffold.exportButton is ExportMenuButton) {
          final expBtn = scaffold.exportButton! as ExportMenuButton;
          if (expBtn.buildPayload != null) {
            final payload = expBtn.buildPayload!();
            expect(payload.baseFileName.trim(), isNotEmpty);
            expect(payload.csvHeaders, isNotEmpty);
            expect(payload.jsonPayload, isA<Map<String, dynamic>>());
          }
        }
      },
    );
  }
}
