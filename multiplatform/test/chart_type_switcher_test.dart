import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/engine/portfolio_backtest_engine.dart';
import 'package:financial_calculator/widgets/backtest_charts.dart';
import 'package:financial_calculator/widgets/chart_registry.dart';
import 'package:financial_calculator/widgets/factor_charts.dart';
import 'package:financial_calculator/widgets/pca_charts.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapChart(
  Widget child, {
  double width = 760,
  double textScale = 1.0,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 900),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

Future<void> _switchTo(WidgetTester tester, String targetLabel) async {
  await tester.tap(find.byType(ChartTypeSwitcher));
  await tester.pumpAndSettle();
  await tester.tap(find.text(targetLabel).last);
  await tester.pumpAndSettle();
  expect(find.text(targetLabel), findsOneWidget);
  expect(tester.takeException(), isNull);
}

Future<void> _hoverCenter(WidgetTester tester, Finder chartFinder) async {
  final rect = tester.getRect(chartFinder);
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: rect.center);
  addTearDown(gesture.removePointer);
  await tester.pump();
  await gesture.moveTo(rect.center + const Offset(12, 0));
  await tester.pump();
  expect(tester.takeException(), isNull);
}

List<FactorLoadingResult> _sampleLoadings({int count = 3}) {
  const base = [
    FactorLoadingResult(
      key: 'mkt',
      symbol: 'MKT',
      name: 'Market Excess',
      colorHex: '#38BDF8',
      beta: 1.02,
      stdError: 0.04,
      tStat: 25.5,
      pVal: 0.0001,
      stars: '***',
    ),
    FactorLoadingResult(
      key: 'smb',
      symbol: 'SMB',
      name: 'Size',
      colorHex: '#34D399',
      beta: -0.21,
      stdError: 0.05,
      tStat: -4.2,
      pVal: 0.0001,
      stars: '***',
    ),
    FactorLoadingResult(
      key: 'hml',
      symbol: 'HML',
      name: 'Value',
      colorHex: '#FBBF24',
      beta: 0.34,
      stdError: 0.06,
      tStat: 5.6,
      pVal: 0.0001,
      stars: '***',
    ),
  ];
  return base.take(count).toList();
}

List<RollingRegressionPoint> _sampleRolling() => const [
  RollingRegressionPoint(
    date: '2022-01',
    alphaAnnualized: 0.021,
    rSquared: 0.88,
    loadings: {'mkt': 0.98, 'smb': -0.15, 'hml': 0.25},
  ),
  RollingRegressionPoint(
    date: '2022-06',
    alphaAnnualized: -0.014,
    rSquared: 0.82,
    loadings: {'mkt': 1.05, 'smb': -0.22, 'hml': 0.31},
  ),
  RollingRegressionPoint(
    date: '2022-12',
    alphaAnnualized: 0.032,
    rSquared: 0.91,
    loadings: {'mkt': 1.01, 'smb': -0.18, 'hml': 0.29},
  ),
  RollingRegressionPoint(
    date: '2023-06',
    alphaAnnualized: 0.008,
    rSquared: 0.85,
    loadings: {'mkt': 0.96, 'smb': -0.10, 'hml': 0.38},
  ),
];

List<BacktestAnnualRow> _sampleAnnual() => const [
  BacktestAnnualRow(year: '2021', portfolioReturn: 0.24, benchmarkReturn: 0.21),
  BacktestAnnualRow(year: '2022', portfolioReturn: -0.14, benchmarkReturn: -0.18),
  BacktestAnnualRow(year: '2023', portfolioReturn: 0.19, benchmarkReturn: 0.22),
  BacktestAnnualRow(year: '2024', portfolioReturn: 0.16, benchmarkReturn: 0.14),
];

List<HistogramBin> _sampleBins() => const [
  HistogramBin(label: '-6%', count: 3, midpointPct: -6.0),
  HistogramBin(label: '-3%', count: 12, midpointPct: -3.0),
  HistogramBin(label: '0%', count: 28, midpointPct: 0.0),
  HistogramBin(label: '+3%', count: 34, midpointPct: 3.0),
  HistogramBin(label: '+6%', count: 15, midpointPct: 6.0),
  HistogramBin(label: '+9%', count: 5, midpointPct: 9.0),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ChartRegistry.loadForCard', () {
    test('round-trips matching shape and rejects mismatched shape by default',
        () async {
      await ChartRegistry.saveForCard('c1', ChartType.area);
      expect(
        await ChartRegistry.loadForCard('c1', shape: ChartDataShape.timeSeries),
        ChartType.area,
      );
      expect(
        await ChartRegistry.loadForCard('c1', shape: ChartDataShape.comparison),
        isNull,
      );
    });

    test('supports cross-shape allowed lists and rejects disallowed entries',
        () async {
      await ChartRegistry.saveForCard('hist', ChartType.histogramAndCurve);
      expect(
        await ChartRegistry.loadForCard(
          'hist',
          shape: ChartDataShape.distribution,
        ),
        isNull,
      );
      expect(
        await ChartRegistry.loadForCard(
          'hist',
          shape: ChartDataShape.distribution,
          allowed: const [
            ChartType.histogram,
            ChartType.histogramAndCurve,
            ChartType.boxWhisker,
          ],
        ),
        ChartType.histogramAndCurve,
      );

      await ChartRegistry.saveForCard('hist', ChartType.donut);
      expect(
        await ChartRegistry.loadForCard(
          'hist',
          shape: ChartDataShape.distribution,
          allowed: const [
            ChartType.histogram,
            ChartType.histogramAndCurve,
            ChartType.boxWhisker,
          ],
        ),
        isNull,
      );
    });
  });

  group('SwitchableChartHost lifecycle', () {
    testWidgets('persists choice per storageId and resets on storageId change',
        (tester) async {
      await ChartRegistry.saveForCard('card_b', ChartType.steppedLine);

      await tester.pumpWidget(
        _wrapChart(
          SwitchableChartHost(
            shape: ChartDataShape.timeSeries,
            allowed: const [
              ChartType.line,
              ChartType.area,
              ChartType.steppedLine,
            ],
            defaultType: ChartType.line,
            storageId: 'card_a',
            builder: (_, type) => Text('active:${type.name}'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('active:line'), findsOneWidget);

      await _switchTo(tester, 'Area');
      expect(find.text('active:area'), findsOneWidget);
      expect(
        await ChartRegistry.loadForCard(
          'card_a',
          shape: ChartDataShape.timeSeries,
        ),
        ChartType.area,
      );

      await tester.pumpWidget(
        _wrapChart(
          SwitchableChartHost(
            shape: ChartDataShape.timeSeries,
            allowed: const [
              ChartType.line,
              ChartType.area,
              ChartType.steppedLine,
            ],
            defaultType: ChartType.line,
            storageId: 'card_b',
            builder: (_, type) => Text('active:${type.name}'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('active:steppedLine'), findsOneWidget);
    });
  });

  group('Time series chart switchers', () {
    testWidgets('MultiSeriesLineChart switches across all modes with hover',
        (tester) async {
      await tester.pumpWidget(
        _wrapChart(
          const MultiSeriesLineChart(
            storageId: 'test_ms',
            unitSuffix: '%',
            series: [
              OverlayLineSeries(
                label: 'Portfolio',
                color: Colors.lightBlueAccent,
                dates: ['2022-01', '2022-06', '2022-12', '2023-06'],
                values: [0.0, 5.2, -2.1, 11.4],
              ),
              OverlayLineSeries(
                label: 'Benchmark',
                color: Colors.amberAccent,
                dates: ['2022-01', '2022-06', '2022-12', '2023-06'],
                values: [0.0, 3.8, -4.0, 8.9],
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _hoverCenter(tester, find.byType(MultiSeriesLineChart));
      for (final label in ['Area', 'Stepped Line', 'Column', 'Line']) {
        await _switchTo(tester, label);
      }
      expect(
        await ChartRegistry.loadForCard(
          'test_ms',
          shape: ChartDataShape.timeSeries,
        ),
        ChartType.line,
      );
    });

    testWidgets('RollingLoadingsChart and ResidualsTimeSeriesChart switch',
        (tester) async {
      final loadings = _sampleLoadings();
      final rolling = _sampleRolling();
      await tester.pumpWidget(
        _wrapChart(
          RollingLoadingsChart(points: rolling, factorMeta: loadings),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Area', 'Stepped Line', 'Line']) {
        await _switchTo(tester, label);
      }

      await tester.pumpWidget(
        _wrapChart(
          const ResidualsTimeSeriesChart(
            dates: ['2022-01', '2022-02', '2022-03', '2022-04'],
            residuals: [0.012, -0.008, 0.021, -0.004],
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Line', 'Area', 'Column']) {
        await _switchTo(tester, label);
      }
    });
  });

  group('Comparison chart switchers', () {
    testWidgets('AnnualComparisonBarChart switches and handles hover',
        (tester) async {
      await tester.pumpWidget(
        _wrapChart(
          AnnualComparisonBarChart(
            storageId: 'test_annual',
            benchmarkLabel: 'SPY',
            rows: _sampleAnnual(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _switchTo(tester, 'Diverging Bar');
      expect(find.text('Underperformance (−)'), findsOneWidget);
      await _switchTo(tester, 'Dumbbell');
      expect(find.text('SPY'), findsOneWidget);
      await _switchTo(tester, 'Grouped Bar');
      await _hoverCenter(tester, find.byType(AnnualComparisonBarChart));
    });

    testWidgets('FactorLoadingsChart supports radar when >= 3 loadings only',
        (tester) async {
      await tester.pumpWidget(
        _wrapChart(FactorLoadingsChart(loadings: _sampleLoadings(count: 3))),
      );
      await tester.pumpAndSettle();
      await _switchTo(tester, 'Lollipop');
      await _switchTo(tester, 'Radar');
      await _hoverCenter(tester, find.byType(FactorLoadingsChart));

      // Shrink to 2 factors: radar disappears and falls back to divergingBar.
      await tester.pumpWidget(
        _wrapChart(FactorLoadingsChart(loadings: _sampleLoadings(count: 2))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Diverging Bar'), findsOneWidget);
      await tester.tap(find.byType(ChartTypeSwitcher));
      await tester.pumpAndSettle();
      expect(find.text('Radar'), findsNothing);
    });

    testWidgets('GroupedExposureChart switches across groupedBar, dumbbell, radar',
        (tester) async {
      await tester.pumpWidget(
        _wrapChart(
          const GroupedExposureChart(
            factors: [
              (key: 'mkt', symbol: 'MKT'),
              (key: 'smb', symbol: 'SMB'),
              (key: 'hml', symbol: 'HML'),
            ],
            funds: [
              GroupedExposureFund(
                ticker: 'VTI',
                color: Colors.lightBlueAccent,
                betasByFactorKey: {'mkt': 1.0, 'smb': 0.05, 'hml': 0.02},
              ),
              GroupedExposureFund(
                ticker: 'AVUV',
                color: Colors.amberAccent,
                betasByFactorKey: {'mkt': 1.12, 'smb': 0.78, 'hml': 0.61},
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Dumbbell', 'Radar', 'Grouped Bar']) {
        await _switchTo(tester, label);
      }
    });
  });

  group('Distribution and combo chart switchers', () {
    testWidgets('ReturnHistogramChart switches and persists cross-shape modes',
        (tester) async {
      await tester.pumpWidget(
        _wrapChart(
          ReturnHistogramChart(
            storageId: 'test_hist',
            bins: _sampleBins(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _switchTo(tester, 'Histogram + Curve');
      expect(
        await ChartRegistry.loadForCard(
          'test_hist',
          shape: ChartDataShape.distribution,
          allowed: const [
            ChartType.histogram,
            ChartType.histogramAndCurve,
            ChartType.boxWhisker,
          ],
        ),
        ChartType.histogramAndCurve,
      );
      await _switchTo(tester, 'Box & Whisker');
      await _hoverCenter(tester, find.byType(ReturnHistogramChart));

      // Single-bin edge case should stay safe in all modes.
      await tester.pumpWidget(
        _wrapChart(
          const ReturnHistogramChart(
            bins: [HistogramBin(label: '0%', count: 10, midpointPct: 0.0)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _switchTo(tester, 'Histogram + Curve');
      await _switchTo(tester, 'Box & Whisker');
    });

    testWidgets('ScreePlotChart and RollingAlphaR2Chart switch at 1.35x scale',
        (tester) async {
      await tester.pumpWidget(
        _wrapChart(
          const ScreePlotChart(
            storageId: 'test_scree',
            varianceRatios: [0.68, 0.21, 0.11],
            cumulativeRatios: [0.68, 0.89, 1.0],
          ),
          width: 420,
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Area + Line', 'Stacked Bar + Total', 'Bar + Line']) {
        await _switchTo(tester, label);
      }

      await tester.pumpWidget(
        _wrapChart(
          RollingAlphaR2Chart(
            storageId: 'test_alpha_r2',
            points: _sampleRolling(),
          ),
          width: 420,
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Area + Line', 'Bar + Line', 'Line']) {
        await _switchTo(tester, label);
      }
    });
  });
}
