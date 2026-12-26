import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/hypothesis_evaluation_engine.dart';
import 'package:financial_calculator/services/market_snapshot_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MarketSnapshotService', () {
    test('idForFactorFunds is deterministic across fund ordering and sensitive to edits', () {
      const fA = FactorFund(
        ticker: 'VTI',
        name: 'Total Market',
        returns: [
          MonthlyReturnPoint(date: '2025-01', ret: 0.02),
          MonthlyReturnPoint(date: '2025-02', ret: -0.01),
        ],
      );
      const fB = FactorFund(
        ticker: 'BND',
        name: 'Total Bond',
        returns: [
          MonthlyReturnPoint(date: '2025-01', ret: 0.005),
          MonthlyReturnPoint(date: '2025-02', ret: 0.01),
        ],
      );
      const fBRestated = FactorFund(
        ticker: 'BND',
        name: 'Total Bond',
        returns: [
          MonthlyReturnPoint(date: '2025-01', ret: 0.006),
          MonthlyReturnPoint(date: '2025-02', ret: 0.01),
        ],
      );

      final idAB = MarketSnapshotService.idForFactorFunds([fA, fB]);
      final idBA = MarketSnapshotService.idForFactorFunds([fB, fA]);
      final idRestated = MarketSnapshotService.idForFactorFunds([fA, fBRestated]);

      expect(idAB, isNotNull);
      expect(idAB, startsWith('snap_'));
      expect(idAB, equals(idBA));
      expect(idRestated, isNot(equals(idAB)));
      expect(MarketSnapshotService.idForFactorFunds(const []), isNull);
    });

    test('verifyDailySnapshot ignores future rows and flags pre-asOfDate restatements', () {
      final initialSeries = <String, List<DailyPricePoint>>{
        'SMH': const [
          DailyPricePoint(date: '2026-01-02', adjClose: 100.0),
          DailyPricePoint(date: '2026-01-05', adjClose: 102.0),
        ],
        'SPY': const [
          DailyPricePoint(date: '2026-01-02', adjClose: 500.0),
          DailyPricePoint(date: '2026-01-05', adjClose: 504.0),
        ],
      };

      final pinnedId = MarketSnapshotService.idForDailySeries(
        initialSeries,
        asOfDate: '2026-01-05',
      );
      expect(pinnedId, startsWith('snap_'));

      // Appending newer trading days after asOfDate must NOT mismatch.
      final withFutureRows = <String, List<DailyPricePoint>>{
        'SMH': [
          ...initialSeries['SMH']!,
          const DailyPricePoint(date: '2026-01-06', adjClose: 110.0),
          const DailyPricePoint(date: '2026-01-07', adjClose: 112.0),
        ],
        'SPY': [
          ...initialSeries['SPY']!,
          const DailyPricePoint(date: '2026-01-06', adjClose: 508.0),
        ],
      };
      final matchCheck = MarketSnapshotService.verifyDailySnapshot(
        pinnedSnapshotId: pinnedId,
        asOfDate: '2026-01-05',
        seriesByTicker: withFutureRows,
      );
      expect(matchCheck.status, SnapshotStatus.match);
      expect(matchCheck.isMismatch, isFalse);

      // Restating an adjusted close on or before asOfDate MUST flag mismatch.
      final restated = <String, List<DailyPricePoint>>{
        'SMH': const [
          DailyPricePoint(date: '2026-01-02', adjClose: 99.5),
          DailyPricePoint(date: '2026-01-05', adjClose: 102.0),
          DailyPricePoint(date: '2026-01-06', adjClose: 110.0),
        ],
        'SPY': withFutureRows['SPY']!,
      };
      final mismatchCheck = MarketSnapshotService.verifyDailySnapshot(
        pinnedSnapshotId: pinnedId,
        asOfDate: '2026-01-05',
        seriesByTicker: restated,
      );
      expect(mismatchCheck.status, SnapshotStatus.mismatch);
      expect(mismatchCheck.isMismatch, isTrue);
      expect(mismatchCheck.pinnedId, equals(pinnedId));
      expect(mismatchCheck.currentId, isNot(equals(pinnedId)));

      // Unpinned theses stay unpinned (no warning).
      final unpinnedCheck = MarketSnapshotService.verifyDailySnapshot(
        pinnedSnapshotId: null,
        asOfDate: '2026-01-05',
        seriesByTicker: restated,
      );
      expect(unpinnedCheck.status, SnapshotStatus.unpinned);
      expect(unpinnedCheck.isMismatch, isFalse);
    });
  });
}
