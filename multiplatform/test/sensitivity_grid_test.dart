import 'package:flutter_test/flutter_test.dart';

import 'package:financial_calculator/models/sensitivity_grid.dart';

void main() {
  group('SensitivityGrid', () {
    test('computes matrix, bounds, baseline cell, and threshold pass rate', () {
      final grid = SensitivityGrid.compute(
        xLabel: 'Return',
        yLabel: 'Inflation',
        metricLabel: 'Real Spread',
        xValues: const [0.04, 0.06, 0.08],
        yValues: const [0.02, 0.04],
        baselineX: 0.06,
        baselineY: 0.02,
        threshold: 0.03,
        evaluate: (x, y) => x - y,
      );

      expect(grid.matrix.length, 2);
      expect(grid.matrix.first.length, 3);
      expect(grid.minValue, closeTo(0.0, 1e-9));
      expect(grid.maxValue, closeTo(0.06, 1e-9));
      expect(grid.baselineRow, 0);
      expect(grid.baselineCol, 1);

      // Cells >= 0.03: (0.06,0.02)=0.04, (0.08,0.02)=0.06, (0.08,0.04)=0.04 -> 3 of 6
      // Floating point guard: 0.04 - 0.02 = 0.02, 0.06 - 0.04 = 0.02
      expect(grid.failingCellCount, 3);
      expect(grid.passRatePct, closeTo(50.0, 1e-9));
      expect(grid.normalize(0.03), closeTo(0.5, 1e-9));
    });

    test('axisRange builds clamped centered values', () {
      final vals = SensitivityGrid.axisRange(
        center: 0.02,
        stepSize: 0.015,
        steps: 5,
        min: 0.0,
      );
      expect(vals.length, 5);
      expect(vals.first, 0.0);
      expect(vals[2], closeTo(0.02, 1e-9));
      expect(vals.last, closeTo(0.05, 1e-9));
    });

    test('handles flat grids without dividing by zero', () {
      final grid = SensitivityGrid.compute(
        xLabel: 'X',
        yLabel: 'Y',
        metricLabel: 'Flat',
        xValues: const [1, 2],
        yValues: const [1, 2],
        evaluate: (_, _) => 42.0,
      );
      expect(grid.normalize(42.0), 0.5);
    });
  });
}
