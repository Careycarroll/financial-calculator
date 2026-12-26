/// Signature for reporting non-finite engine output paths to a logger.
typedef NumericWatchdogReporter = void Function(
  String tool,
  String? runId,
  List<String> badPaths,
);

/// Scans structured engine outputs for `NaN`, `Infinity`, or `-Infinity` values
/// and invokes [onViolation] (if registered by the host app) for any offenders.
abstract final class NumericWatchdog {
  /// Optional host callback (wired to `DiagnosticsLog` in Flutter `main.dart`).
  static NumericWatchdogReporter? onViolation;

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
      onViolation?.call(tool, runId, badPaths);
    }
    return badPaths;
  }
}
