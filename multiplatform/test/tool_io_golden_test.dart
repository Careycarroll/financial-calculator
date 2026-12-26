import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/engine_execution_limits.dart';
import 'package:financial_calculator/models/market_data_snapshot.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/models/tool_validation.dart';

void main() {
  group('Golden ToolIoEnvelope runId (#256)', () {
    test('identical logical inputs with different key order yield same runId', () {
      final idA = ToolIoEnvelope.computeRunId(
        tool: 'monte_carlo',
        inputs: {'b': 2, 'a': 1},
        dataSnapshotId: 'snap_01',
        seed: 42,
      );
      final idB = ToolIoEnvelope.computeRunId(
        tool: 'monte_carlo',
        inputs: {'a': 1, 'b': 2},
        dataSnapshotId: 'snap_01',
        seed: 42,
      );
      expect(idA, equals(idB));
      expect(idA.length, equals(16));
    });

    test('different seed produces different runId', () {
      final idA = ToolIoEnvelope.computeRunId(
        tool: 'monte_carlo',
        inputs: {'a': 1},
        seed: 42,
      );
      final idB = ToolIoEnvelope.computeRunId(
        tool: 'monte_carlo',
        inputs: {'a': 1},
        seed: 43,
      );
      expect(idA, isNot(equals(idB)));
    });
  });

  group('ToolValidation (#255, #257)', () {
    test('normalizes percent vs decimal rates', () {
      expect(
        ToolValidation.normalizeRate(7, field: 'rf', unit: 'percent'),
        closeTo(0.07, 1e-12),
      );
      expect(
        ToolValidation.normalizeRate(0.07, field: 'rf', unit: 'decimal'),
        closeTo(0.07, 1e-12),
      );
      expect(
        () => ToolValidation.normalizeRate(7, field: 'rf', unit: 'bps'),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('rejects weights not summing to 1', () {
      expect(
        () => ToolValidation.validateWeightsSum([0.5, 0.2], field: 'weights'),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => ToolValidation.validateWeightsSum([0.6, 0.4], field: 'weights'),
        returnsNormally,
      );
    });

    test('rejects inverted date range', () {
      expect(
        () => ToolValidation.validateDateRange('2025-01', '2024-01'),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('MarketDataSnapshot (#254)', () {
    test('trims future dates and hashes deterministically', () {
      final snap = MarketDataSnapshot.freeze(
        asOfDate: '2025-06-30',
        series: {
          'SPY': [
            (date: '2025-06-01', value: 500.0),
            (date: '2025-06-30', value: 510.0),
            (date: '2025-07-15', value: 520.0),
          ],
        },
      );
      expect(snap.series['SPY']!.length, equals(2));
      expect(snap.snapshotId, startsWith('snap_'));
      final roundTrip = MarketDataSnapshot.fromJson(snap.toJson());
      expect(roundTrip.snapshotId, equals(snap.snapshotId));
    });

    test('computeSnapshotId is invariant to unsorted map key order', () {
      final a = MarketDataSnapshot.computeSnapshotId(
        asOfDate: '2025-06-30',
        series: const {
          'VTI': [(date: '2025-06-01', value: 250.0)],
          'BND': [(date: '2025-06-01', value: 72.0)],
        },
      );
      final b = MarketDataSnapshot.computeSnapshotId(
        asOfDate: '2025-06-30',
        series: const {
          'BND': [(date: '2025-06-01', value: 72.0)],
          'VTI': [(date: '2025-06-01', value: 250.0)],
        },
      );
      expect(a, equals(b));
    });
  });

  group('EngineExecutionLimits (#258)', () {
    test('rejects excessive simulation counts', () {
      const limits = EngineExecutionLimits(maxSimulations: 1000);
      expect(limits.enforceSimulations(500), equals(500));
      expect(
        () => limits.enforceSimulations(5000),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });
}
