import 'package:financial_calculator/models/market_hypothesis.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/screens/hypothesis_journal_screen.dart';
import 'package:financial_calculator/services/hypothesis_store.dart';
import 'package:financial_calculator/services/run_journal_service.dart';
import 'package:financial_calculator/widgets/tool_json_io_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    final journal = RunJournalService.instance;
    for (final e in List.of(journal.entries)) {
      await journal.remove(e.runId);
    }
    final store = HypothesisStore.instance;
    for (final h in List.of(store.hypotheses)) {
      await store.deleteHypothesis(h.id);
    }
  });

  testWidgets('ToolJsonIoDialog pins current run with thesis note',
      (tester) async {
    final env = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      inputs: const {'initialBalance': 100000, 'horizonYears': 20},
      outputs: const {'medianEndBalance': 350000},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showToolJsonIoDialog(
                context,
                toolId: 'monte_carlo',
                buildExportEnvelope: () => env,
                onImportEnvelope: (_) {},
              ),
              child: const Text('Open IO'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open IO'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Export JSON'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'Base case retirement run',
    );
    await tester.tap(find.text('Pin Run'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Pinned'), findsOneWidget);
    final entries = RunJournalService.instance.entries;
    expect(entries, hasLength(1));
    expect(entries.first.pinned, isTrue);
    expect(entries.first.note, 'Base case retirement run');
    expect(entries.first.envelope.tool, 'monte_carlo');
  });

  testWidgets(
      'Runs & Diff tab diffs numeric deltas, guards mismatched tools, and attaches run evidence',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runA = await RunJournalService.instance.pinRun(
      ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 7,
        inputs: const {'expectedAnnualReturn': 0.07},
        outputs: const {'medianEndBalance': 250000},
      ),
      note: 'Conservative 7%',
    );
    final runB = await RunJournalService.instance.pinRun(
      ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 7,
        inputs: const {'expectedAnnualReturn': 0.09},
        outputs: const {'medianEndBalance': 310000},
        warnings: const [
          ToolWarning(
            code: ToolWarningCodes.shortSample,
            message: 'Short sample warning',
          ),
        ],
      ),
      note: 'Base 9%',
    );
    await RunJournalService.instance.pinRun(
      ToolIoEnvelope.now(
        tool: 'dca',
        inputs: const {'totalCapital': 50000},
        outputs: const {'lumpSumEnd': 58000},
      ),
      note: 'Other tool',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HypothesisJournalScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Runs & Diff tab.
    await tester.tap(find.text('Runs & Diff'));
    await tester.pumpAndSettle();

    expect(find.textContaining('3 pinned'), findsOneWidget);

    // Select A = Conservative 7%, B = Base 9% via run card Set A / Set B chips.
    final setAButtons = find.text('Set A');
    final setBButtons = find.text('Set B');
    // Entries are sorted newest-first; tap buttons scoped by finding card indices.
    final idxA = RunJournalService.instance.entries
        .indexWhere((e) => e.runId == runA.runId);
    final idxB = RunJournalService.instance.entries
        .indexWhere((e) => e.runId == runB.runId);
    final idxOther = RunJournalService.instance.entries
        .indexWhere((e) => e.envelope.tool == 'dca');

    await tester.tap(setAButtons.at(idxA));
    await tester.pumpAndSettle();
    await tester.tap(setBButtons.at(idxB));
    await tester.pumpAndSettle();

    expect(find.text('+60000.0'), findsOneWidget);
    expect(find.text('+warn: short_sample'), findsOneWidget);

    // Selecting a run from a different tool shows mismatch guard cleanly.
    await tester.tap(setBButtons.at(idxOther));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cannot diff different tools'), findsOneWidget);

    // Attach runA as evidence -> switches to New Thesis with chip visible.
    final useEvidenceButtons = find.text('Use as Evidence');
    await tester.tap(useEvidenceButtons.at(idxA));
    await tester.pumpAndSettle();

    final shortId = runA.runId.length > 10
        ? runA.runId.substring(0, 10)
        : runA.runId;
    expect(find.text('Log New Hypothesis'), findsOneWidget);
    expect(find.text(shortId), findsOneWidget);
  });

  testWidgets('Queue card IC Memo menu copies complete Markdown memo',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map;
        copiedText = args['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final pinned = await RunJournalService.instance.pinRun(
      ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 9,
        inputs: const {'horizonYears': 15},
        outputs: const {'medianEndBalance': 275000.0},
      ),
      note: 'Evidence run for IC memo',
    );
    await HypothesisStore.instance.addHypothesis(
      MarketHypothesis(
        id: 'hyp_memo_ui',
        asOfDate: '2026-12-20',
        category: HypothesisCategory.macro,
        eventSummary: 'Rate Cut Cycle Memo',
        reasoning: 'Duration tailwind on lower real yields.',
        invalidationNote: 'Core CPI re-accelerates > 3.5%.',
        affectedTickers: const ['TLT'],
        direction: HypothesisDirection.bullish,
        horizonDays: 63,
        confidence: 4,
        decision: HypothesisDecision.watch,
        linkedRunIds: [pinned.runId],
        createdAt: '2026-12-20T12:00:00Z',
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: HypothesisJournalScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('IC Memo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy Markdown'));
    await tester.pumpAndSettle();

    expect(copiedText, isNotNull);
    expect(copiedText, contains('# Investment Committee Memo: Rate Cut Cycle Memo'));
    expect(copiedText, contains('Duration tailwind on lower real yields.'));
    expect(copiedText, contains('Evidence run for IC memo'));
    expect(copiedText, contains(pinned.runId));
  });
}
