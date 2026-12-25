import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/run_memo_exporter.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';

void main() {
  group('RunMemoExporter', () {
    test('exports Markdown memo with metadata, tables, audit, and token', () {
      final env = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 42,
        dataSnapshotId: 'snap_2026',
        inputs: {
          'horizonYears': 30,
          'expectedReturn': 0.07,
        },
        outputs: {
          'medianEndingBalance': 842500.0,
        },
      );

      final md = RunMemoExporter.toMarkdown(
        env,
        title: 'Retirement Baseline Memo',
        thesis: 'Test 7% nominal baseline with pinned snapshot.',
      );

      expect(md, contains('# Retirement Baseline Memo'));
      expect(md, contains('> Test 7% nominal baseline with pinned snapshot.'));
      expect(md, contains('`monte_carlo`'));
      expect(md, contains('`snap_2026`'));
      expect(md, contains('PASS (no critical flags)'));
      expect(md, contains('`horizonYears`'));
      expect(md, contains('`medianEndingBalance`'));
      expect(md, contains('## Replay Token'));
      expect(md, contains('z1:'));
    });

    test('surfaces critical audit flags in memo and share payload', () {
      final env = ToolIoEnvelope.now(
        tool: 'portfolio_optimizer',
        inputs: {
          'correlationMatrix': [
            [1.0, 2.0],
            [2.0, 1.0],
          ],
        },
      );

      final md = RunMemoExporter.toMarkdown(env, includeToken: false);
      expect(md, contains('BLOCKED (critical flags)'));
      expect(md, contains('**[CRITICAL]**'));
      expect(md, isNot(contains('## Replay Token')));

      final payload = RunMemoExporter.toSharePayload(env, thesis: 'Bad matrix');
      expect(payload['safeForAutomation'], isFalse);
      expect(payload['thesis'], 'Bad matrix');
      expect((payload['replayToken'] as String).startsWith('z1:'), isTrue);
    });
  });
}
