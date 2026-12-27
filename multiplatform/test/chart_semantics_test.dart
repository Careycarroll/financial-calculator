import 'package:financial_calculator/models/sensitivity_grid.dart';
import 'package:financial_calculator/widgets/backtest_charts.dart';
import 'package:financial_calculator/widgets/pca_charts.dart';
import 'package:financial_calculator/widgets/sensitivity_heatmap_card.dart';
import 'package:financial_calculator/widgets/template_charts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Custom chart wrappers expose meaningful Semantics labels (#293)', (tester) async {
    final semHandle = tester.ensureSemantics();
    try {

    final grid = SensitivityGrid(
      metricLabel: 'Success Rate',
      xLabel: 'SWR',
      yLabel: 'Return',
      xValues: const [3.5, 4.0],
      yValues: const [6.0, 8.0],
      matrix: const [
        [92.0, 80.0],
        [97.0, 89.0],
      ],
      baselineRow: 1,
      baselineCol: 1,
      minValue: 80.0,
      maxValue: 97.0,
      threshold: 85.0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                SensitivityHeatmapCard(
                  grid: grid,
                  formatX: (x) => '${x.toStringAsFixed(1)}%',
                  formatY: (y) => '${y.toStringAsFixed(1)}%',
                  formatValue: (v) => '${v.toStringAsFixed(0)}%',
                ),
                const AllocationDonutChart(
                  slices: [
                    DonutSlice(label: 'VOO', valuePct: 60, color: Colors.blue),
                    DonutSlice(label: 'BND', valuePct: 40, color: Colors.green),
                  ],
                ),
                const ScreePlotChart(
                  varianceRatios: [0.65, 0.25, 0.10],
                  cumulativeRatios: [0.65, 0.90, 1.00],
                ),
                const PercentileFanChart(
                  points: [
                    FanBandPoint(year: 0, p10: 100000, p25: 100000, p50: 100000, p75: 100000, p90: 100000),
                    FanBandPoint(year: 10, p10: 120000, p25: 150000, p50: 200000, p75: 260000, p90: 320000),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel(RegExp(r'Success Rate heatmap.*75% pass rate')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Allocation donut chart.*VOO 60\.0%.*BND 40\.0%')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'PCA scree plot.*PC1 explains 65\.0%')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Percentile fan chart.*final median \$200000')),
      findsOneWidget,
    );
    } finally {
      semHandle.dispose();
    }
  });
}
