import 'tool_io_envelope.dart';

/// Represents a single changed field between two [ToolIoEnvelope] runs.
class FieldDelta {
  final String key;
  final Object? before;
  final Object? after;
  final double? numericDelta;

  const FieldDelta({
    required this.key,
    required this.before,
    required this.after,
    this.numericDelta,
  });

  bool get isNumeric => numericDelta != null;
}

/// Side-by-side structured diff between two runs of the same tool.
class RunDiff {
  final String tool;
  final String? beforeRunId;
  final String? afterRunId;
  final List<FieldDelta> inputChanges;
  final List<FieldDelta> outputChanges;
  final List<String> warningsAdded;
  final List<String> warningsRemoved;

  const RunDiff({
    required this.tool,
    this.beforeRunId,
    this.afterRunId,
    required this.inputChanges,
    required this.outputChanges,
    required this.warningsAdded,
    required this.warningsRemoved,
  });

  bool get hasChanges =>
      inputChanges.isNotEmpty ||
      outputChanges.isNotEmpty ||
      warningsAdded.isNotEmpty ||
      warningsRemoved.isNotEmpty;

  /// Computes a deterministic side-by-side diff of inputs, outputs, and
  /// machine-readable warning codes between [before] and [after].
  factory RunDiff.compare(ToolIoEnvelope before, ToolIoEnvelope after) {
    if (before.tool != after.tool) {
      throw FormatException(
        'Cannot diff runs from different tools: "${before.tool}" vs "${after.tool}".',
      );
    }

    List<FieldDelta> diffMaps(
      Map<String, dynamic> a,
      Map<String, dynamic> b,
    ) {
      final keys = <String>{...a.keys, ...b.keys}.toList()..sort();
      final out = <FieldDelta>[];
      for (final k in keys) {
        final va = a[k];
        final vb = b[k];
        if (ToolIoEnvelope.canonicalJsonEncode(va) ==
            ToolIoEnvelope.canonicalJsonEncode(vb)) {
          continue;
        }
        double? delta;
        if (va is num && vb is num) {
          delta = vb.toDouble() - va.toDouble();
        }
        out.add(FieldDelta(
          key: k,
          before: va,
          after: vb,
          numericDelta: delta,
        ));
      }
      return out;
    }

    final beforeWarnCodes = {for (final w in before.warnings) w.code};
    final afterWarnCodes = {for (final w in after.warnings) w.code};

    return RunDiff(
      tool: before.tool,
      beforeRunId: before.runId,
      afterRunId: after.runId,
      inputChanges: diffMaps(before.inputs, after.inputs),
      outputChanges: diffMaps(
        before.outputs ?? const {},
        after.outputs ?? const {},
      ),
      warningsAdded: afterWarnCodes.difference(beforeWarnCodes).toList()..sort(),
      warningsRemoved: beforeWarnCodes.difference(afterWarnCodes).toList()..sort(),
    );
  }
}
