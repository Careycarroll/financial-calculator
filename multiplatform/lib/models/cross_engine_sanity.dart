import 'tool_io_envelope.dart';

/// A discrepancy detected when comparing an overlapping metric across two
/// tool envelopes.
class SanityCheckDiscrepancy {
  final String metric;
  final String toolA;
  final String toolB;
  final double valueA;
  final double valueB;
  final double absDiff;
  final double tolerance;

  const SanityCheckDiscrepancy({
    required this.metric,
    required this.toolA,
    required this.toolB,
    required this.valueA,
    required this.valueB,
    required this.absDiff,
    required this.tolerance,
  });

  ToolWarning toToolWarning() => ToolWarning(
        code: 'cross_engine_mismatch',
        field: metric,
        message:
            '$metric differs between $toolA (${valueA.toStringAsFixed(4)}) and '
            '$toolB (${valueB.toStringAsFixed(4)}); |Δ|=${absDiff.toStringAsFixed(4)} '
            '> tol=$tolerance.',
      );

  Map<String, dynamic> toJson() => {
        'metric': metric,
        'toolA': toolA,
        'toolB': toolB,
        'valueA': valueA,
        'valueB': valueB,
        'absDiff': absDiff,
        'tolerance': tolerance,
      };
}

/// Summary report produced by [CrossEngineSanity.compare].
class SanityCheckReport {
  final int comparisonsRun;
  final List<SanityCheckDiscrepancy> discrepancies;
  final List<String> notes;

  const SanityCheckReport({
    required this.comparisonsRun,
    required this.discrepancies,
    this.notes = const [],
  });

  bool get passed => discrepancies.isEmpty;
  bool get safeForAutomation => passed;

  Map<String, dynamic> toJson() => {
        'passed': passed,
        'comparisonsRun': comparisonsRun,
        'discrepancies': discrepancies.map((d) => d.toJson()).toList(),
        'notes': notes,
      };
}

/// Pure-Dart cross-engine sanity checker (#250).
///
/// Compares overlapping output metrics (e.g., `sharpe`, `beta`, `maxDrawdown`,
/// `annualReturn`, `volatility`, `alpha`) across multiple [ToolIoEnvelope]
/// runs to catch formula drift or unit mismatches before automation trusts
/// the numbers.
abstract final class CrossEngineSanity {
  static const Map<String, double> defaultTolerances = {
    'sharpe': 0.05,
    'beta': 0.03,
    'alpha': 0.005,
    'maxDrawdown': 0.01,
    'annualReturn': 0.005,
    'volatility': 0.005,
  };

  /// Compares overlapping metrics across all pairs of [envelopes] that have
  /// non-null `outputs`.
  static SanityCheckReport compare(
    List<ToolIoEnvelope> envelopes, {
    Map<String, double>? tolerances,
  }) {
    final activeTols = tolerances ?? defaultTolerances;
    final discrepancies = <SanityCheckDiscrepancy>[];
    final notes = <String>[];
    var comparisonsRun = 0;

    final withOutputs = envelopes.where((e) => e.outputs != null).toList();
    if (withOutputs.length < 2) {
      return const SanityCheckReport(
        comparisonsRun: 0,
        discrepancies: [],
        notes: ['Need at least two envelopes with outputs to cross-check.'],
      );
    }

    for (var i = 0; i < withOutputs.length; i++) {
      for (var j = i + 1; j < withOutputs.length; j++) {
        final a = withOutputs[i];
        final b = withOutputs[j];
        if (a.dataSnapshotId != null &&
            b.dataSnapshotId != null &&
            a.dataSnapshotId != b.dataSnapshotId) {
          notes.add(
            'Comparing ${a.tool} (${a.dataSnapshotId}) and ${b.tool} '
            '(${b.dataSnapshotId}) on different data snapshots.',
          );
        }

        final outA = a.outputs!;
        final outB = b.outputs!;
        for (final entry in activeTols.entries) {
          final metric = entry.key;
          final tol = entry.value;
          final valA = _asDouble(outA[metric]);
          final valB = _asDouble(outB[metric]);
          if (valA == null || valB == null) continue;
          if (!valA.isFinite || !valB.isFinite) continue;

          comparisonsRun++;
          final diff = (valA - valB).abs();
          if (diff > tol) {
            discrepancies.add(
              SanityCheckDiscrepancy(
                metric: metric,
                toolA: a.tool,
                toolB: b.tool,
                valueA: valA,
                valueB: valB,
                absDiff: diff,
                tolerance: tol,
              ),
            );
          }
        }
      }
    }

    return SanityCheckReport(
      comparisonsRun: comparisonsRun,
      discrepancies: discrepancies,
      notes: notes,
    );
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return null;
  }
}
