import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/cross_engine_sanity.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';

void main() {
  group('CrossEngineSanity', () {
    test('passes when overlapping metrics agree within tolerance', () {
      final backtest = ToolIoEnvelope.now(
        tool: 'portfolio_backtest',
        dataSnapshotId: 'snap_1',
        inputs: const {},
        outputs: const {'sharpe': 1.12, 'maxDrawdown': -0.21, 'volatility': 0.14},
      );
      final optimizer = ToolIoEnvelope.now(
        tool: 'portfolio_optimizer',
        dataSnapshotId: 'snap_1',
        inputs: const {},
        outputs: const {'sharpe': 1.10, 'volatility': 0.142},
      );

      final report = CrossEngineSanity.compare([backtest, optimizer]);
      expect(report.passed, isTrue);
      expect(report.comparisonsRun, 2);
      expect(report.discrepancies, isEmpty);
    });

    test('flags metric drift exceeding tolerance', () {
      final capm = ToolIoEnvelope.now(
        tool: 'capm',
        dataSnapshotId: 'snap_1',
        inputs: const {},
        outputs: const {'beta': 1.05, 'alpha': 0.012},
      );
      final factor = ToolIoEnvelope.now(
        tool: 'factor_regression',
        dataSnapshotId: 'snap_1',
        inputs: const {},
        outputs: const {'beta': 1.24, 'alpha': 0.011},
      );

      final report = CrossEngineSanity.compare([capm, factor]);
      expect(report.passed, isFalse);
      expect(report.discrepancies.length, 1);
      expect(report.discrepancies.first.metric, 'beta');
    });

    test('notes when envelopes use different data snapshots', () {
      final a = ToolIoEnvelope.now(
        tool: 'capm',
        dataSnapshotId: 'snap_old',
        inputs: const {},
        outputs: const {'beta': 1.0},
      );
      final b = ToolIoEnvelope.now(
        tool: 'factor_regression',
        dataSnapshotId: 'snap_new',
        inputs: const {},
        outputs: const {'beta': 1.0},
      );

      final report = CrossEngineSanity.compare([a, b]);
      expect(report.passed, isTrue);
      expect(report.notes.length, 1);
    });
  });
}
