import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/assumption_auditor.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';

void main() {
  group('AssumptionAuditor', () {
    test('passes clean seeded and pinned Monte Carlo envelope', () {
      final env = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: 42,
        dataSnapshotId: 'snap_1234',
        inputs: {
          'horizonYears': 30,
          'expectedReturn': 0.07,
          'volatility': 0.15,
          'expenseRatio': 0.0003,
        },
        outputs: {'medianEndingBalance': 842500.0},
      );

      final report = AssumptionAuditor.audit(env);
      expect(report.isClean, isTrue);
      expect(report.safeForAutomation, isTrue);
    });

    test('flags invalid correlation matrix and non-finite output as critical', () {
      final env = ToolIoEnvelope.now(
        tool: 'portfolio_optimizer',
        dataSnapshotId: 'snap_1234',
        inputs: {
          'correlationMatrix': [
            [1.0, 1.5],
            [1.5, 1.0],
          ],
        },
        outputs: {'sharpe': double.nan},
      );

      final report = AssumptionAuditor.audit(env);
      expect(report.hasCritical, isTrue);
      expect(report.safeForAutomation, isFalse);
      final codes = report.flags.map((f) => f.code).toSet();
      expect(codes, contains(AuditFlagCodes.invalidCorrelation));
      expect(codes, contains(AuditFlagCodes.nonFiniteOutput));
    });

    test('flags missing seed, short lookback, zero fees, and concentration', () {
      final env = ToolIoEnvelope.now(
        tool: 'monte_carlo',
        inputs: {
          'lookbackYears': 1.5,
          'expenseRatio': 0.0,
          'weights': {'AAPL': 0.8, 'BND': 0.2},
          'distribution': 'normal',
        },
      );

      final report = AssumptionAuditor.audit(env);
      expect(report.safeForAutomation, isTrue);
      final codes = report.flags.map((f) => f.code).toSet();
      expect(codes, contains(AuditFlagCodes.missingSeed));
      expect(codes, contains(AuditFlagCodes.missingSnapshot));
      expect(codes, contains(AuditFlagCodes.shortLookback));
      expect(codes, contains(AuditFlagCodes.zeroFees));
      expect(codes, contains(AuditFlagCodes.concentratedWeight));
      expect(codes, contains(AuditFlagCodes.fatTailUnderstatement));
    });

    test('flags mixed provenance, fallback rows, and unbounded asOfDate', () {
      final mixed = ToolIoEnvelope.now(
        tool: 'portfolio_backtest',
        dataSnapshotId: 'snap_abcd',
        provenance: {
          'sources': ['local_csv', 'yahoo_chart_v8'],
          'adjustmentTypes': ['priceOnly', 'totalReturnAdj'],
          'hasMixedSources': true,
          'hasMixedAdjustments': true,
          'hasAdjustmentFallback': true,
          'hasLegacyUnverifiedSource': true,
        },
        inputs: {'initialBalance': 10000.0},
      );
      final codes = AssumptionAuditor.audit(mixed).flags.map((f) => f.code).toSet();
      expect(codes, contains(AuditFlagCodes.unboundedAsOfDate));
      expect(codes, contains(AuditFlagCodes.mixedDataSources));
      expect(codes, contains(AuditFlagCodes.mixedAdjustmentTypes));
      expect(codes, contains(AuditFlagCodes.unadjustedFallback));
      expect(codes, contains(AuditFlagCodes.legacyUnverifiedSource));
    });
  });
}
