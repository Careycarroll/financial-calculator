import 'package:financial_calculator/features/investment_db/data/event_attribution_service.dart';
import 'package:financial_calculator/features/investment_db/data/institutional_chart_prefs.dart';
import 'package:financial_calculator/features/investment_db/data/market_db.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<SeriesPoint> buildSeries(List<double> closes, {DateTime? start}) {
    final out = <SeriesPoint>[];
    var d = start ?? DateTime.utc(2024, 1, 2);
    var i = 0;
    while (i < closes.length) {
      if (d.weekday != DateTime.saturday && d.weekday != DateTime.sunday) {
        final iso =
            '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        out.add(SeriesPoint(date: iso, value: closes[i]));
        i++;
      }
      d = d.add(const Duration(days: 1));
    }
    return out;
  }

  group('EventAttributionService (#241)', () {
    test('classifies SEC 8-K Item 2.02 as earningsFiling', () {
      expect(
        EventAttributionService.classifySecFilingKind(
          '8-K — Current report (Items 2.02, 9.01)',
        ),
        TimelineEventKind.earningsFiling,
      );
      expect(
        EventAttributionService.classifySecFilingKind(
          '8-K — Current report (Items 5.02)',
        ),
        TimelineEventKind.secFiling,
      );
      expect(
        EventAttributionService.classifySecFilingKind('10-Q — Quarterly report'),
        TimelineEventKind.secFiling,
      );
    });

    test('detects spikes and matches proximate weekend catalysts', () {
      final closes = <double>[];
      var price = 100.0;
      for (var i = 0; i < 90; i++) {
        if (i == 70) {
          price *= 1.12;
        } else {
          price *= i.isEven ? 1.003 : 0.997;
        }
        closes.add(price);
      }
      final series = buildSeries(closes);
      final spikeDate = series[70].date;
      // Place an earnings 8-K one calendar day after the spike (within ±3d).
      final spikeDt = DateTime.parse(spikeDate);
      final earnDt = spikeDt.add(const Duration(days: 1));
      final earnIso =
          '${earnDt.year.toString().padLeft(4, '0')}-${earnDt.month.toString().padLeft(2, '0')}-${earnDt.day.toString().padLeft(2, '0')}';
      final farDt = spikeDt.add(const Duration(days: 15));
      final farIso =
          '${farDt.year.toString().padLeft(4, '0')}-${farDt.month.toString().padLeft(2, '0')}-${farDt.day.toString().padLeft(2, '0')}';

      final timeline = EventAttributionService.buildTimelineAndMatch(
        symbol: 'AAPL',
        series: series,
        includeFomc: false,
        storedEvents: [
          StoredMarketEvent(
            symbol: 'AAPL',
            date: earnIso,
            kind: TimelineEventKind.earningsFiling,
            title: '8-K — Current report (Items 2.02)',
            source: 'sec_edgar',
            fetchedAt: '2026-12-26T00:00:00Z',
          ),
          StoredMarketEvent(
            symbol: 'AAPL',
            date: farIso,
            kind: TimelineEventKind.secFiling,
            title: '10-Q — Quarterly report',
            source: 'sec_edgar',
            fetchedAt: '2026-12-26T00:00:00Z',
          ),
        ],
      );

      final spike = timeline.firstWhere(
        (e) => e.kind == TimelineEventKind.spikeUp && e.date == spikeDate,
      );
      expect(spike.fwd5dPct, isNotNull);
      expect(spike.matchedCatalysts.map((c) => c.date), [earnIso]);
    });

    test('coalesces volatility bursts and detects drawdown troughs', () {
      final closes = <double>[];
      var price = 100.0;
      for (var i = 0; i < 160; i++) {
        if (i >= 100 && i < 120) {
          // Sharp drawdown & elevated daily swings.
          price *= i.isEven ? 0.96 : 1.01;
        } else if (i >= 120) {
          price *= 1.012;
        } else {
          price *= i.isEven ? 1.002 : 0.998;
        }
        closes.add(price);
      }
      final series = buildSeries(closes);
      final bursts = EventAttributionService.detectVolatilityBursts(
        symbol: 'SPY',
        series: series,
      );
      expect(bursts, isNotEmpty);
      expect(bursts.length, lessThanOrEqualTo(3));

      final troughs = EventAttributionService.detectDrawdownTroughs(
        symbol: 'SPY',
        series: series,
        minDrawdownPct: 8.0,
      );
      expect(troughs, isNotEmpty);
      expect(troughs.first.magnitude!, lessThanOrEqualTo(-8.0));
    });

    test('InstitutionalChartPrefs defaults new event toggles to false and round-trips', () {
      final legacy = InstitutionalChartPrefs.fromJson(const {});
      expect(legacy.showSpikeMarkers, isFalse);
      expect(legacy.showVolDrawdownMarkers, isFalse);
      expect(legacy.showEarningsMarkers, isFalse);

      final updated = legacy.copyWith(
        showSpikeMarkers: true,
        showVolDrawdownMarkers: true,
        showEarningsMarkers: true,
      );
      final decoded = InstitutionalChartPrefs.fromJson(updated.toJson());
      expect(decoded.showSpikeMarkers, isTrue);
      expect(decoded.showVolDrawdownMarkers, isTrue);
      expect(decoded.showEarningsMarkers, isTrue);
    });
  });
}
