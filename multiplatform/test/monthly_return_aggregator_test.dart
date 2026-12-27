import 'package:financial_calculator/engine/monthly_return_aggregator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('aggregateDailyToMonthlyReturns (#305)', () {
    test('drops partial trailing month on explicit mid-month asOfDate', () {
      final bars = [
        (date: '2025-03-31', value: 100.0),
        (date: '2025-04-30', value: 110.0),
        (date: '2025-05-15', value: 132.0), // Mid-month spike (+20% if included)
      ];

      final res = aggregateDailyToMonthlyReturns(
        bars,
        asOfDate: '2025-05-15',
        referenceNowUtc: DateTime.utc(2026, 1, 10),
      );

      expect(res.droppedPartialMonth, '2025-05');
      expect(res.partialTrailingMonth, '2025-05');
      expect(res.usedPartialTrailingMonth, isFalse);
      expect(res.returns, hasLength(1));
      expect(res.returns.first.date, '2025-04');
      expect(res.returns.first.ret, closeTo(0.10, 1e-12));
      expect(res.provenanceNote, contains('Dropped incomplete trailing month 2025-05'));
    });

    test('retains trailing month on month-end weekday and weekend cutoff', () {
      final bars = [
        (date: '2025-03-31', value: 100.0),
        (date: '2025-04-30', value: 110.0),
        (date: '2025-05-30', value: 121.0), // Friday; May 31 is Saturday
      ];

      final friRes = aggregateDailyToMonthlyReturns(
        bars,
        asOfDate: '2025-05-30',
        referenceNowUtc: DateTime.utc(2026, 1, 10),
      );
      final satRes = aggregateDailyToMonthlyReturns(
        bars,
        asOfDate: '2025-05-31',
        referenceNowUtc: DateTime.utc(2026, 1, 10),
      );

      expect(friRes.droppedPartialMonth, isNull);
      expect(friRes.returns.map((r) => r.date).toList(), ['2025-04', '2025-05']);
      expect(friRes.returns.last.ret, closeTo(0.10, 1e-12));
      expect(satRes.droppedPartialMonth, isNull);
      expect(satRes.returns.map((r) => r.date).toList(), ['2025-04', '2025-05']);
    });

    test('keeps Good Friday month-end gap of 3 calendar days (2024-03-28)', () {
      final bars = [
        (date: '2024-02-29', value: 100.0),
        (date: '2024-03-28', value: 105.0), // Mar 29 Good Friday, Mar 30-31 weekend
      ];

      final res = aggregateDailyToMonthlyReturns(
        bars,
        asOfDate: '2024-03',
        referenceNowUtc: DateTime.utc(2026, 1, 10),
      );

      expect(res.droppedPartialMonth, isNull);
      expect(res.returns, hasLength(1));
      expect(res.returns.first.date, '2024-03');
      expect(res.returns.first.ret, closeTo(0.05, 1e-12));
    });

    test('drops live in-progress current month by default, retains on opt-in', () {
      final bars = [
        (date: '2026-10-30', value: 100.0),
        (date: '2026-11-30', value: 104.0),
        (date: '2026-12-24', value: 120.0),
      ];
      final now = DateTime.utc(2026, 12, 26);

      final dropped = aggregateDailyToMonthlyReturns(
        bars,
        referenceNowUtc: now,
      );
      expect(dropped.droppedPartialMonth, '2026-12');
      expect(dropped.usedPartialTrailingMonth, isFalse);
      expect(dropped.returns.map((r) => r.date).toList(), ['2026-11']);

      final included = aggregateDailyToMonthlyReturns(
        bars,
        includePartialTrailingMonth: true,
        referenceNowUtc: now,
      );
      expect(included.droppedPartialMonth, isNull);
      expect(included.partialTrailingMonth, '2026-12');
      expect(included.usedPartialTrailingMonth, isTrue);
      expect(included.returns.map((r) => r.date).toList(), ['2026-11', '2026-12']);
      expect(included.returns.last.ret, closeTo((120.0 / 104.0) - 1.0, 1e-12));
      expect(included.provenanceNote, contains('opt-in'));
    });

    test('drops stale past trailing month ending 4+ days before month-end', () {
      final bars = [
        (date: '2026-09-30', value: 100.0),
        (date: '2026-10-30', value: 102.0),
        (date: '2026-11-26', value: 108.0), // 30 - 26 = 4 days gap
      ];

      final res = aggregateDailyToMonthlyReturns(
        bars,
        referenceNowUtc: DateTime.utc(2026, 12, 26),
      );
      expect(res.droppedPartialMonth, '2026-11');
      expect(res.returns.map((r) => r.date).toList(), ['2026-10']);
    });

    test('sorts unsorted input bars before taking month-end close', () {
      final bars = [
        (date: '2025-04-30', value: 110.0),
        (date: '2025-03-31', value: 100.0),
        (date: '2025-04-01', value: 999.0), // Must NOT override 2025-04-30
        (date: '2025-03-03', value: 888.0),
      ];

      final res = aggregateDailyToMonthlyReturns(
        bars,
        referenceNowUtc: DateTime.utc(2026, 1, 10),
      );
      expect(res.returns, hasLength(1));
      expect(res.returns.first.ret, closeTo(0.10, 1e-12));
    });

    test('combines legacy yfinance and partial-month notes consistently', () {
      final agg = aggregateDailyToMonthlyReturns(
        [
          (date: '2025-03-31', value: 100.0),
          (date: '2025-04-30', value: 105.0),
          (date: '2025-05-15', value: 110.0),
        ],
        asOfDate: '2025-05-15',
        referenceNowUtc: DateTime.utc(2026, 1, 10),
      );
      final note = buildMarketDbProvenanceNote(
        source: 'yfinance',
        adjFallbackCount: 0,
        aggregation: agg,
      );
      expect(note, contains('Legacy DB rows'));
      expect(note, contains('2025-05'));
    });
  });
}
