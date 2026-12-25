/// Pure-Dart 2D sensitivity matrix generator (#245).
///
/// Evaluates a scalar metric across a grid of `(xValues, yValues)` assumption
/// pairs so studios can render red/amber/green heatmaps and surface danger
/// zones relative to an optional [threshold].
class SensitivityGrid {
  final String xLabel;
  final String yLabel;
  final String metricLabel;
  final List<double> xValues;
  final List<double> yValues;
  final List<List<double>> matrix; // [row = yIdx][col = xIdx]
  final double minValue;
  final double maxValue;
  final double? threshold;
  final int baselineRow;
  final int baselineCol;

  const SensitivityGrid({
    required this.xLabel,
    required this.yLabel,
    required this.metricLabel,
    required this.xValues,
    required this.yValues,
    required this.matrix,
    required this.minValue,
    required this.maxValue,
    this.threshold,
    this.baselineRow = -1,
    this.baselineCol = -1,
  });

  /// Builds a `[yValues.length][xValues.length]` matrix by evaluating
  /// `evaluate(x, y)` for every cell.
  factory SensitivityGrid.compute({
    required String xLabel,
    required String yLabel,
    required String metricLabel,
    required List<double> xValues,
    required List<double> yValues,
    required double Function(double x, double y) evaluate,
    double? threshold,
    double? baselineX,
    double? baselineY,
  }) {
    if (xValues.isEmpty || yValues.isEmpty) {
      throw ArgumentError('xValues and yValues must be non-empty.');
    }

    var minVal = double.infinity;
    var maxVal = double.negativeInfinity;
    final rows = <List<double>>[];

    for (final y in yValues) {
      final row = <double>[];
      for (final x in xValues) {
        final v = evaluate(x, y);
        row.add(v);
        if (v.isFinite) {
          if (v < minVal) minVal = v;
          if (v > maxVal) maxVal = v;
        }
      }
      rows.add(row);
    }

    if (!minVal.isFinite || !maxVal.isFinite) {
      minVal = 0.0;
      maxVal = 0.0;
    }

    return SensitivityGrid(
      xLabel: xLabel,
      yLabel: yLabel,
      metricLabel: metricLabel,
      xValues: xValues,
      yValues: yValues,
      matrix: rows,
      minValue: minVal,
      maxValue: maxVal,
      threshold: threshold,
      baselineCol: baselineX == null ? -1 : _nearestIndex(xValues, baselineX),
      baselineRow: baselineY == null ? -1 : _nearestIndex(yValues, baselineY),
    );
  }

  /// Generates [steps] evenly spaced values centered around [center] with
  /// spacing [stepSize], optionally clamped to `[min, max]`.
  static List<double> axisRange({
    required double center,
    required double stepSize,
    int steps = 5,
    double? min,
    double? max,
  }) {
    final half = steps ~/ 2;
    return [
      for (var i = -half; i <= half; i++)
        () {
          var v = center + (i * stepSize);
          if (min != null && v < min) v = min;
          if (max != null && v > max) v = max;
          return v;
        }(),
    ];
  }

  /// Returns the normalized position `[0.0, 1.0]` of [value] within
  /// `[minValue, maxValue]`. Returns `0.5` when the grid is flat.
  double normalize(double value) {
    if (!value.isFinite) return 0.0;
    final span = maxValue - minValue;
    if (span <= 0) return 0.5;
    return ((value - minValue) / span).clamp(0.0, 1.0);
  }

  /// Counts how many cells fall strictly below [threshold] (returns `0` when
  /// [threshold] is null).
  int get failingCellCount {
    final t = threshold;
    if (t == null) return 0;
    var count = 0;
    for (final row in matrix) {
      for (final v in row) {
        if (!v.isFinite || v < t) count++;
      }
    }
    return count;
  }

  int get totalCellCount => xValues.length * yValues.length;

  /// Fraction of cells meeting or exceeding [threshold].
  double get passRatePct =>
      totalCellCount == 0
          ? 0.0
          : ((totalCellCount - failingCellCount) / totalCellCount) * 100.0;

  static int _nearestIndex(List<double> values, double target) {
    var bestIdx = 0;
    var bestDist = (values.first - target).abs();
    for (var i = 1; i < values.length; i++) {
      final d = (values[i] - target).abs();
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }
}
