import 'package:financial_calculator/models/studio_guide_registry.dart';
import 'package:financial_calculator/widgets/studio_guide_dialog.dart';
import 'package:financial_calculator/widgets/studio_templates.dart';
import 'package:financial_calculator/widgets/tool_json_io_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('StudioGuideRegistry (#223)', () {
    test('covers every tool in kToolExampleInputs plus all sibling studios', () {
      for (final toolId in kToolExampleInputs.keys) {
        expect(
          kStudioGuides.containsKey(toolId),
          isTrue,
          reason: 'Missing StudioGuideContent for "$toolId".',
        );
      }
      expect(kStudioGuides.length, greaterThanOrEqualTo(26));
      for (final entry in kStudioGuides.entries) {
        final g = entry.value;
        expect(g.toolId, entry.key);
        expect(g.title.trim(), isNotEmpty);
        expect(g.summary.trim(), isNotEmpty);
        expect(g.keyMetrics, isNotEmpty, reason: '${entry.key} missing keyMetrics');
        expect(g.pitfalls, isNotEmpty, reason: '${entry.key} missing pitfalls');
        final md = g.toMarkdown();
        expect(md, contains('# ${g.title}'));
        expect(md, contains('## Key Metrics & Terms'));
      }
    });

    testWidgets('StudioGuideButton opens dialog cleanly at 1.35x text scale',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final guide = kStudioGuides['portfolio_optimizer']!;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
            child: Scaffold(body: Center(child: StudioGuideButton(guide: guide))),
          ),
        ),
      );
      await tester.tap(find.byType(StudioGuideButton));
      await tester.pumpAndSettle();

      expect(find.text('${guide.title} — Guide'), findsOneWidget);
      expect(find.text('Copy Markdown'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('${guide.title} — Guide'), findsNothing);
    });

    testWidgets('StudioScaffold auto-registers activeGuide from ToolJsonIoButton',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StudioScaffold(
              title: 'PCA Test',
              subtitle: 'Subtitle',
              jsonIoButton: ToolJsonIoButton(
                toolId: 'pca',
                buildExportEnvelope: () => throw UnimplementedError(),
                onImportEnvelope: (_) {},
              ),
              sections: const [Text('Body')],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(StudioScaffold.activeGuide.value?.toolId, 'pca');
    });
  });
}
