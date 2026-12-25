import 'diagnostics_log.dart';

/// Scans structured engine outputs for `NaN`, `Infinity`, or `-Infinity` values
/// and logs any offenders to [DiagnosticsLog] with [DiagnosticTag.error].
abstract final class NumericWatchdog {
  /// Returns a list of field paths containing non-finite numbers.
  static List<String> scanOutputs({
    required String tool,
    String? runId,
    required Map<String, dynamic>? outputs,
  }) {
    if (outputs == null || outputs.isEmpty) return const [];
    final badPaths = <String>[];

    void walk(Object? value, String path) {
      if (value is num && !value.isFinite) {
        badPaths.add('$path=$value');
        return;
      }
      if (value is Map) {
        for (final entry in value.entries) {
          walk(entry.value, '$path.${entry.key}');
        }
        return;
      }
      if (value is List) {
        for (var i = 0; i < value.length; i++) {
          walk(value[i], '$path[$i]');
        }
      }
    }

    for (final entry in outputs.entries) {
      walk(entry.value, entry.key);
    }

    if (badPaths.isNotEmpty) {
      DiagnosticsLog.instance.log(
        'WATCHDOG',
        '$tool (runId=${runId ?? 'none'}) emitted non-finite output(s): '
        '${badPaths.join(', ')}',
        tag: DiagnosticTag.error,
        isError: true,
      );
    }
    return badPaths;
  }
}
