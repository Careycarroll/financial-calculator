import 'package:financial_calculator/features/investment_db/data/institutional_chart_math.dart';
import 'package:financial_calculator/features/investment_db/data/institutional_chart_prefs.dart';
import 'package:financial_calculator/features/investment_db/data/market_db.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

OhlcvPoint _bar(String date, double close, {double volume = 1000}) => OhlcvPoint(
  date: date,
  open: close * 0.99,
  high: close * 1.02,
  low: close * 0.98,
  close: close,
  adjClose: close,
  volume: volume,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('FOMC statement table contains 40 exact ISO dates (2022–2026)', () {
    expect(kFomcStatementDates.length, 40);
    for (final d in kFomcStatementDates.keys) {
      expect(DateTime.tryParse(d), isNotNull, reason: 'Invalid date: $d');
    }
  });

  test('computeSma and computeEma match exact arithmetic', () {
    final vals = [1.0, 2.0, 3.0, 4.0, 5.0];
    final sma = computeSma(vals, 3);
    expect(sma, [null, null, 2.0, 3.0, 4.0]);

    final ema = computeEma(vals, 3);
    expect(ema[0], isNull);
    expect(ema[1], isNull);
    expect(ema[2], closeTo(2.0, 1e-9));
    // k = 2/(3+1) = 0.5 -> (4 - 2)*0.5 + 2 = 3.0, (5 - 3)*0.5 + 3 = 4.0
    expect(ema[3], closeTo(3.0, 1e-9));
    expect(ema[4], closeTo(4.0, 1e-9));
  });

  test('computeBollingerBands produces symmetric bands around mean', () {
    final vals = List<double>.generate(25, (i) => i.isEven ? 100.0 : 104.0);
    final bb = computeBollingerBands(vals, period: 20, numStd: 2.0);
    expect(bb.middle[18], isNull);
    expect(bb.middle[19], closeTo(102.0, 1e-9));
    expect(bb.upper[19], closeTo(106.0, 1e-9));
    expect(bb.lower[19], closeTo(98.0, 1e-9));
  });

  test('computeUnderwaterDrawdown tracks peak-to-trough declines', () {
    final pts = [
      _bar('2025-01-01', 100),
      _bar('2025-01-02', 120),
      _bar('2025-01-03', 90),
      _bar('2025-01-04', 120),
    ];
    final dd = computeUnderwaterDrawdown(pts);
    expect(dd[0], 0.0);
    expect(dd[1], 0.0);
    expect(dd[2], closeTo(-25.0, 1e-9));
    expect(dd[3], 0.0);
  });

  test('alignAndRebase and computeRelativeStrengthRatio handle date alignment', () {
    final ticker = [
      _bar('2025-01-02', 100),
      _bar('2025-01-03', 110),
      _bar('2025-01-06', 120),
    ];
    final bench = const [
      SeriesPoint(date: '2025-01-02', value: 200),
      SeriesPoint(date: '2025-01-03', value: 210),
      SeriesPoint(date: '2025-01-06', value: 200),
    ];

    final pct = alignAndRebase(ticker, bench, asPercent: true)!;
    expect(pct.tickerValues, [0.0, closeTo(10.0, 1e-9), closeTo(20.0, 1e-9)]);
    expect(pct.benchValues, [0.0, closeTo(5.0, 1e-9), closeTo(0.0, 1e-9)]);

    final idx = alignAndRebase(ticker, bench, asPercent: false)!;
    expect(idx.tickerValues.first, 100.0);
    expect(idx.benchValues.last, closeTo(100.0, 1e-9));

    final rs = computeRelativeStrengthRatio(ticker, bench);
    expect(rs.length, 3);
    expect(rs.first.value, closeTo(100.0, 1e-9));
    expect(rs.last.value, closeTo(120.0, 1e-9));
  });

  test('measureRulerWindow handles forward, reversed, and same-day drags', () {
    final pts = [
      _bar('2024-01-02', 100),
      _bar('2024-07-02', 120),
      _bar('2024-09-02', 90),
      _bar('2025-01-02', 110),
    ];
    final fwd = measureRulerWindow(pts, 0, 3)!;
    final rev = measureRulerWindow(pts, 3, 0)!;
    expect(fwd.startDate, rev.startDate);
    expect(fwd.returnPct, closeTo(10.0, 1e-9));
    expect(fwd.dollarChange, closeTo(10.0, 1e-9));
    expect(fwd.tradingDays, 3);
    expect(fwd.annualizedCagrPct, closeTo(10.0, 0.2));
    expect(fwd.maxDrawdownPct, closeTo(-25.0, 1e-9));

    final same = measureRulerWindow(pts, 1, 1)!;
    expect(same.tradingDays, 0);
    expect(same.annualizedCagrPct, isNull);
  });

  test('scaleYValue and generateYAxisTicks support linear and log scales', () {
    final lin = generateYAxisTicks(10, 100, logScale: false, targetCount: 4);
    expect(lin.first, 10);
    expect(lin.last, 100);

    final logTicks = generateYAxisTicks(10, 1000, logScale: true, targetCount: 3);
    expect(logTicks[0], closeTo(10, 1e-6));
    expect(logTicks[1], closeTo(100, 1e-6));
    expect(logTicks[2], closeTo(1000, 1e-6));
    expect(scaleYValue(100, logScale: true), closeTo(2.0, 1e-9));
  });

  test('InstitutionalChartPrefs round-trips through SharedPreferences', () async {
    SharedPreferences.setMockInitialValues({});
    const saved = InstitutionalChartPrefs(
      priceMode: InstitutionalPriceMode.ohlc,
      logScale: true,
      showVolume: false,
      showSma50: false,
      showBollinger: true,
      showFomcMarkers: true,
      rebaseAsPercent: false,
      benchmarkTicker: 'SPY',
    );
    await InstitutionalChartPrefs.save(saved);
    final loaded = await InstitutionalChartPrefs.load();
    expect(loaded.priceMode, InstitutionalPriceMode.ohlc);
    expect(loaded.logScale, isTrue);
    expect(loaded.showVolume, isFalse);
    expect(loaded.showSma50, isFalse);
    expect(loaded.showBollinger, isTrue);
    expect(loaded.showFomcMarkers, isTrue);
    expect(loaded.rebaseAsPercent, isFalse);
    expect(loaded.benchmarkTicker, 'SPY');
  });
}
