import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/widgets/tool_json_io_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('buildToolAiPrompt bundles tool description, unit rules, example inputs, and audit flags (#316)', () {
    final env = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      inputs: const {'initialBalance': 50000, 'expectedAnnualReturn': 0.08},
    );
    final prompt = buildToolAiPrompt(
      toolId: 'monte_carlo',
      currentEnvelopeJson: env.toJson(),
      activeAuditFlags: const ['[warning] audit_zero_fees: Fee is zero'],
    );
    expect(prompt, contains('monte_carlo'));
    expect(prompt, contains('decimal form by default'));
    expect(prompt, contains('audit_zero_fees'));
    expect(prompt, contains('Example inputs for "monte_carlo"'));
    expect(prompt, contains('50000'));
  });

  testWidgets('ToolJsonIoDialog copies AI prompt and previews RunDiff before applying import (#316)', (tester) async {
    String? clipboardText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final current = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      inputs: const {
        'initialBalance': 100000,
        'horizonYears': 20,
        'expectedAnnualReturn': 0.08,
        'annualVolatility': 0.15,
      },
    );
    final updated = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      inputs: const {
        'initialBalance': 150000,
        'horizonYears': 25,
        'expectedAnnualReturn': 0.08,
        'annualVolatility': 0.15,
      },
    );
    ToolIoEnvelope? applied;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showToolJsonIoDialog(
                context,
                toolId: 'monte_carlo',
                buildExportEnvelope: () => current,
                onImportEnvelope: (env) => applied = env,
              ),
              child: const Text('Open IO'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open IO'));
    await tester.pumpAndSettle();

    // 1. Copy AI Prompt populates clipboard.
    await tester.tap(find.text('Copy AI Prompt'));
    await tester.pumpAndSettle();
    expect(clipboardText, contains('Update or analyze the "monte_carlo"'));
    expect(clipboardText, contains('decimal form by default'));

    // 2. Preview Import shows RunDiff deltas and does NOT apply yet.
    await tester.enterText(find.byType(TextField), updated.toPrettyJson());
    await tester.tap(find.text('Preview Import'));
    await tester.pumpAndSettle();

    expect(applied, isNull);
    expect(find.textContaining('RunDiff Preview:'), findsOneWidget);
    expect(find.textContaining('input.initialBalance: 100000 → 150000'), findsOneWidget);

    // 3. Back returns to editor without applying.
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(applied, isNull);
    expect(find.text('Preview Import'), findsOneWidget);

    // 4. Preview again -> Confirm & Apply commits imported envelope.
    await tester.tap(find.text('Preview Import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm & Apply'));
    await tester.pumpAndSettle();

    expect(applied, isNotNull);
    expect(applied!.inputs['initialBalance'], 150000);
  });
}
