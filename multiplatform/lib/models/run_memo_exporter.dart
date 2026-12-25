import 'assumption_auditor.dart';
import 'run_diff.dart';
import 'tool_io_envelope.dart';

/// Generates shareable, reproducible Markdown investment memos and compact
/// snapshot payloads from any [ToolIoEnvelope] (#246).
abstract final class RunMemoExporter {
  /// Renders [envelope] as a self-contained Markdown investment memo complete
  /// with reproducibility metadata, automated [AssumptionAuditor] safety flags,
  /// input/output tables, and a lossless compact replay token.
  static String toMarkdown(
    ToolIoEnvelope envelope, {
    String? title,
    String? thesis,
    AuditReport? auditReport,
    bool includeToken = true,
  }) {
    final audit = auditReport ?? AssumptionAuditor.audit(envelope);
    final buf = StringBuffer();

    buf.writeln('# ${title ?? _defaultTitle(envelope.tool)}');
    buf.writeln();

    if (thesis != null && thesis.trim().isNotEmpty) {
      buf.writeln('> ${thesis.trim()}');
      buf.writeln();
    }

    // Reproducibility metadata
    buf.writeln('## Reproducibility');
    buf.writeln();
    buf.writeln('| Field | Value |');
    buf.writeln('| --- | --- |');
    buf.writeln('| Tool | `${envelope.tool}` |');
    if (envelope.runId != null) {
      buf.writeln('| Run ID | `${envelope.runId}` |');
    }
    buf.writeln(
      '| Schema / Engine | `v${envelope.schemaVersion}` / `${envelope.engineVersion}` |',
    );
    buf.writeln('| Timestamp | `${envelope.timestamp}` |');
    buf.writeln(
      '| Data Snapshot | `${envelope.dataSnapshotId ?? 'unpinned (live)'}` |',
    );
    if (envelope.seed != null) {
      buf.writeln('| Seed | `${envelope.seed}` |');
    }
    buf.writeln(
      '| Automation Safety | ${audit.safeForAutomation ? 'PASS (no critical flags)' : 'BLOCKED (critical flags)'} |',
    );
    buf.writeln();

    // Safety / Audit flags
    buf.writeln('## Safety & Assumption Audit');
    buf.writeln();
    if (audit.isClean) {
      buf.writeln('No assumption or anomaly flags raised.');
    } else {
      for (final flag in audit.flags) {
        final badge = switch (flag.severity) {
          AuditSeverity.critical => 'CRITICAL',
          AuditSeverity.warning => 'WARNING',
          AuditSeverity.info => 'INFO',
        };
        final fieldSuffix = flag.field != null ? ' (`${flag.field}`)' : '';
        buf.writeln('- **[$badge]** `${flag.code}`$fieldSuffix: ${flag.message}');
        if (flag.recommendation != null) {
          buf.writeln('  - *Recommendation:* ${flag.recommendation}');
        }
      }
    }
    buf.writeln();

    // Inputs table
    buf.writeln('## Inputs');
    buf.writeln();
    if (envelope.inputs.isEmpty) {
      buf.writeln('_No inputs recorded._');
    } else {
      buf.writeln('| Parameter | Value |');
      buf.writeln('| --- | --- |');
      final keys = envelope.inputs.keys.toList()..sort();
      for (final k in keys) {
        buf.writeln('| `$k` | `${_formatValue(envelope.inputs[k])}` |');
      }
    }
    buf.writeln();

    // Outputs table
    if (envelope.outputs != null) {
      buf.writeln('## Outputs');
      buf.writeln();
      if (envelope.outputs!.isEmpty) {
        buf.writeln('_No outputs recorded._');
      } else {
        buf.writeln('| Metric | Value |');
        buf.writeln('| --- | --- |');
        final keys = envelope.outputs!.keys.toList()..sort();
        for (final k in keys) {
          buf.writeln('| `$k` | `${_formatValue(envelope.outputs![k])}` |');
        }
      }
      buf.writeln();
    }

    // Engine warnings & errors
    if (envelope.warnings.isNotEmpty || envelope.errors.isNotEmpty) {
      buf.writeln('## Engine Warnings & Errors');
      buf.writeln();
      for (final w in envelope.warnings) {
        final f = w.field != null ? ' (`${w.field}`)' : '';
        buf.writeln('- **Warning** `${w.code}`$f: ${w.message}');
      }
      for (final e in envelope.errors) {
        buf.writeln('- **Error**: $e');
      }
      buf.writeln();
    }

    // Compact replay token
    if (includeToken) {
      final token = envelope.encodeCompactToken();
      buf.writeln('## Replay Token');
      buf.writeln();
      buf.writeln('```text');
      buf.writeln(token);
      buf.writeln('```');
    }

    return buf.toString();
  }

  /// Renders a side-by-side comparison memo between [before] (baseline) and
  /// [after] (scenario) using [RunDiff.compare].
  static String toComparisonMarkdown(
    ToolIoEnvelope before,
    ToolIoEnvelope after, {
    String? title,
    String? thesis,
  }) {
    final diff = RunDiff.compare(before, after);
    final buf = StringBuffer();

    buf.writeln(
      '# ${title ?? 'Comparison Memo: ${diff.tool.replaceAll('_', ' ')}'}',
    );
    buf.writeln();
    if (thesis != null && thesis.trim().isNotEmpty) {
      buf.writeln('> ${thesis.trim()}');
      buf.writeln();
    }

    buf.writeln('| Field | Baseline | Scenario |');
    buf.writeln('| --- | --- | --- |');
    buf.writeln(
      '| Run ID | `${before.runId ?? 'none'}` | `${after.runId ?? 'none'}` |',
    );
    buf.writeln(
      '| Snapshot | `${before.dataSnapshotId ?? 'unpinned'}` | `${after.dataSnapshotId ?? 'unpinned'}` |',
    );
    buf.writeln(
      '| Seed | `${before.seed ?? 'none'}` | `${after.seed ?? 'none'}` |',
    );
    buf.writeln();

    void writeDeltas(String heading, List<FieldDelta> deltas) {
      buf.writeln('## $heading');
      buf.writeln();
      if (deltas.isEmpty) {
        buf.writeln('_No changes._');
      } else {
        buf.writeln('| Field | Baseline | Scenario | Delta |');
        buf.writeln('| --- | --- | --- | --- |');
        for (final d in deltas) {
          final deltaStr = d.numericDelta == null
              ? '—'
              : '${d.numericDelta! >= 0 ? '+' : ''}${d.numericDelta!.toStringAsFixed(4)}';
          buf.writeln(
            '| `${d.key}` | `${_formatValue(d.before)}` | `${_formatValue(d.after)}` | `$deltaStr` |',
          );
        }
      }
      buf.writeln();
    }

    writeDeltas('Input Changes', diff.inputChanges);
    writeDeltas('Output Changes', diff.outputChanges);

    if (diff.warningsAdded.isNotEmpty || diff.warningsRemoved.isNotEmpty) {
      buf.writeln('## Warning Changes');
      buf.writeln();
      for (final w in diff.warningsAdded) {
        buf.writeln('- **Added:** `$w`');
      }
      for (final w in diff.warningsRemoved) {
        buf.writeln('- **Removed:** `$w`');
      }
      buf.writeln();
    }

    return buf.toString();
  }

  /// Returns a compact, JSON-serializable share payload linking metadata,
  /// audit summary, and lossless compact replay token.
  static Map<String, dynamic> toSharePayload(
    ToolIoEnvelope envelope, {
    String? thesis,
    AuditReport? auditReport,
  }) {
    final audit = auditReport ?? AssumptionAuditor.audit(envelope);
    return {
      'tool': envelope.tool,
      if (envelope.runId != null) 'runId': envelope.runId,
      if (envelope.dataSnapshotId != null)
        'dataSnapshotId': envelope.dataSnapshotId,
      if (envelope.seed != null) 'seed': envelope.seed,
      'timestamp': envelope.timestamp,
      if (thesis != null && thesis.trim().isNotEmpty) 'thesis': thesis.trim(),
      'safeForAutomation': audit.safeForAutomation,
      'auditSummary': audit.toJson(),
      'replayToken': envelope.encodeCompactToken(),
    };
  }

  static String _defaultTitle(String tool) =>
      'Run Memo: ${tool.replaceAll('_', ' ')}';

  static String _formatValue(Object? value) {
    if (value is double) {
      if (!value.isFinite) return value.toString();
      return value.toStringAsFixed(4);
    }
    return value.toString();
  }
}
