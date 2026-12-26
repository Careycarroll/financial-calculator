import 'assumption_auditor.dart';
import 'market_hypothesis.dart';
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
    buf.writeln(
      '| As-Of Cutoff | `${envelope.asOfDate ?? 'live (latest)'}` |',
    );
    if (envelope.seed != null) {
      buf.writeln('| Seed | `${envelope.seed}` |');
    }
    buf.writeln(
      '| Automation Safety | ${audit.safeForAutomation ? 'PASS (no critical flags)' : 'BLOCKED (critical flags)'} |',
    );
    buf.writeln();

    // Data provenance table
    final prov = envelope.provenance;
    final seriesMap = prov?['series'];
    if (prov != null && seriesMap is Map && seriesMap.isNotEmpty) {
      buf.writeln('## Data Provenance');
      buf.writeln();
      final sources = (prov['sources'] as List?)?.join(', ') ?? 'unknown';
      final adjs = (prov['adjustmentTypes'] as List?)?.join(', ') ?? 'unknown';
      buf.writeln('- **Sources:** `$sources`');
      buf.writeln('- **Adjustments:** `$adjs`');
      if (prov['note'] is String && (prov['note'] as String).isNotEmpty) {
        buf.writeln('- **Note:** ${prov['note']}');
      }
      buf.writeln();
      buf.writeln('| Series | Source | Adjustment | Range | Obs | Fallback |');
      buf.writeln('| --- | --- | --- | --- | --- | --- |');
      final sKeys = seriesMap.keys.map((k) => k.toString()).toList()..sort();
      for (final sk in sKeys) {
        final raw = seriesMap[sk];
        if (raw is! Map) continue;
        final src = raw['source'] ?? 'unknown';
        final adj = raw['adjustmentType'] ?? 'unknown';
        final first = raw['firstDate'] ?? '?';
        final last = raw['lastDate'] ?? '?';
        final obs = raw['observationCount'] ?? '?';
        final fb = raw['hasAdjustmentFallback'] == true ? 'YES' : 'no';
        buf.writeln('| `$sk` | `$src` | `$adj` | `$first..$last` | $obs | $fb |');
      }
      buf.writeln();
    }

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

  /// Renders a complete Investment Committee memo in Markdown bundling an
  /// immutable [MarketHypothesis], its macro context, curated news/SEC
  /// articles (+ excerpts), sizing/exit rules, optional linked model runs,
  /// estimated execution friction, and appended [HypothesisReview] post-mortems.
  static String toInvestmentCommitteeMarkdown({
    required MarketHypothesis hypothesis,
    String? statusLabel,
    List<HypothesisReview> reviews = const [],
    List<ToolIoEnvelope> linkedRunEnvelopes = const [],
    Map<String, String> linkedRunNotes = const {},
    double? estimatedFrictionBps,
    bool includeReplayTokens = false,
  }) {
    final buf = StringBuffer();
    final sortedReviews = List<HypothesisReview>.from(reviews)
      ..sort((a, b) => a.reviewedAt.compareTo(b.reviewedAt));
    final latestReview = sortedReviews.isNotEmpty ? sortedReviews.last : null;
    final derivedStatus = statusLabel ??
        (latestReview != null
            ? (latestReview.hit ? 'Reviewed · Hit' : 'Reviewed · Miss')
            : 'Open');
    final dueDate = hypothesis.approximateDueDate;
    final dueIso = '${dueDate.year.toString().padLeft(4, '0')}-'
        '${dueDate.month.toString().padLeft(2, '0')}-'
        '${dueDate.day.toString().padLeft(2, '0')}';

    buf.writeln('# Investment Committee Memo: ${_cleanInline(hypothesis.eventSummary)}');
    buf.writeln();
    final cfBadge = hypothesis.counterfactualTicker != null
        ? ' (CF: **${hypothesis.counterfactualTicker}**)'
        : '';
    buf.writeln(
      '> **${hypothesis.affectedTickers.join(', ')}** vs **${hypothesis.benchmarkTicker}**$cfBadge · '
      '${hypothesis.direction.label} · Decision: **${hypothesis.decision.label}** · '
      'Status: **$derivedStatus**',
    );
    buf.writeln();

    // 1. Immutable Thesis Snapshot
    buf.writeln('## Thesis Snapshot');
    buf.writeln();
    buf.writeln('| Field | Value |');
    buf.writeln('| --- | --- |');
    buf.writeln('| Hypothesis ID | `${_cell(hypothesis.id)}` |');
    buf.writeln('| As-Of Date | `${hypothesis.asOfDate}` |');
    if (hypothesis.createdAt.isNotEmpty) {
      buf.writeln('| Locked At | `${_cell(hypothesis.createdAt)}` |');
    }
    buf.writeln('| Category | ${hypothesis.category.label} |');
    buf.writeln('| Tickers | `${hypothesis.affectedTickers.join(', ')}` |');
    buf.writeln('| Benchmark | `${hypothesis.benchmarkTicker}` |');
    if (hypothesis.counterfactualTicker != null) {
      buf.writeln('| Counterfactual | `${hypothesis.counterfactualTicker}` |');
    }
    buf.writeln('| Direction | ${hypothesis.direction.label} |');
    buf.writeln('| Portfolio Decision | ${hypothesis.decision.label} |');
    buf.writeln('| Horizon | ${hypothesis.horizonDays} trading days (due ~$dueIso) |');
    buf.writeln('| Confidence | ${hypothesis.confidence} / 5 |');
    if (hypothesis.dataSnapshotId != null) {
      buf.writeln('| Data Snapshot | `${_cell(hypothesis.dataSnapshotId!)}` |');
    }
    buf.writeln('| Status | $derivedStatus |');
    buf.writeln();

    // 2. Reasoning & Invalidation
    buf.writeln('## Thesis & Invalidation');
    buf.writeln();
    if (hypothesis.reasoning.trim().isNotEmpty) {
      buf.writeln(hypothesis.reasoning.trim());
    } else {
      buf.writeln('_No reasoning text recorded._');
    }
    buf.writeln();
    if (hypothesis.invalidationNote.trim().isNotEmpty) {
      buf.writeln('**Invalidation Criteria:** ${hypothesis.invalidationNote.trim()}');
      buf.writeln();
    }

    // 3. Sizing, Exit Rules & Friction Estimate
    final hasSizing = hypothesis.positionSizePct != null ||
        hypothesis.expectedExcessDecimal != null ||
        (hypothesis.stopRule != null && hypothesis.stopRule!.trim().isNotEmpty) ||
        estimatedFrictionBps != null;
    if (hasSizing) {
      buf.writeln('## Sizing, Exit Rules & Friction');
      buf.writeln();
      buf.writeln('| Rule / Estimate | Value |');
      buf.writeln('| --- | --- |');
      if (hypothesis.positionSizePct != null) {
        buf.writeln(
          '| Target Position Size | ${hypothesis.positionSizePct!.toStringAsFixed(2)}% |',
        );
      }
      if (hypothesis.expectedExcessDecimal != null) {
        buf.writeln(
          '| Expected Excess Return | ${(hypothesis.expectedExcessDecimal! * 100).toStringAsFixed(2)}% |',
        );
      }
      if (hypothesis.stopRule != null &&
          hypothesis.stopRule!.trim().isNotEmpty) {
        buf.writeln('| Stop / Exit Rule | ${_cell(hypothesis.stopRule!.trim())} |');
      }
      if (estimatedFrictionBps != null) {
        buf.writeln(
          '| Est. Round-Trip Friction | ${estimatedFrictionBps.toStringAsFixed(1)} bps |',
        );
      }
      buf.writeln();
    }

    // 4. Macro Context
    final m = hypothesis.macroContext;
    if (m != null &&
        (m.vix != null ||
            m.spy1mPct != null ||
            m.spy3mPct != null ||
            m.treasury10yPct != null)) {
      buf.writeln('## Macro Context (As-Of Snapshot)');
      buf.writeln();
      buf.writeln('| Indicator | Reading |');
      buf.writeln('| --- | --- |');
      if (m.vix != null) {
        buf.writeln('| VIX | ${m.vix!.toStringAsFixed(2)} |');
      }
      if (m.spy1mPct != null) {
        buf.writeln('| SPY 1M Return | ${(m.spy1mPct! * 100).toStringAsFixed(2)}% |');
      }
      if (m.spy3mPct != null) {
        buf.writeln('| SPY 3M Return | ${(m.spy3mPct! * 100).toStringAsFixed(2)}% |');
      }
      if (m.treasury10yPct != null) {
        buf.writeln(
          '| 10Y Treasury Yield | ${(m.treasury10yPct! * 100).toStringAsFixed(2)}% |',
        );
      }
      buf.writeln();
    }

    // 5. Key Data Points
    if (hypothesis.dataPoints.isNotEmpty) {
      buf.writeln('## Quantitative Observations');
      buf.writeln();
      buf.writeln('| Metric | Value | Source |');
      buf.writeln('| --- | --- | --- |');
      for (final d in hypothesis.dataPoints) {
        final val = '${d.value}${d.unit ?? ''}';
        buf.writeln('| ${_cell(d.label)} | ${_cell(val)} | ${_cell(d.source ?? '—')} |');
      }
      buf.writeln();
    }

    // 6. Curated News & SEC Filings
    if (hypothesis.articles.isNotEmpty) {
      buf.writeln('## Evidence: News & SEC Filings');
      buf.writeln();
      for (final a in hypothesis.articles) {
        final title = _cleanInline(a.title);
        final metaParts = <String>[
          if (a.source != null && a.source!.trim().isNotEmpty) a.source!.trim(),
          if (a.publishedAt != null && a.publishedAt!.trim().isNotEmpty)
            a.publishedAt!.trim(),
        ];
        final metaSuffix = metaParts.isNotEmpty ? ' (${metaParts.join(', ')})' : '';
        final url = a.url?.trim() ?? '';
        if (url.isNotEmpty) {
          buf.writeln('- [$title]($url)$metaSuffix');
        } else {
          buf.writeln('- $title$metaSuffix');
        }
        if (a.excerpt != null && a.excerpt!.trim().isNotEmpty) {
          buf.writeln('  > ${_cleanInline(a.excerpt!)}');
        }
      }
      buf.writeln();
    }

    // 7. Linked Model Runs
    if (hypothesis.linkedRunIds.isNotEmpty) {
      final envById = <String, ToolIoEnvelope>{
        for (final env in linkedRunEnvelopes)
          if (env.runId != null && env.runId!.isNotEmpty) env.runId!: env,
      };
      buf.writeln('## Linked Model Runs');
      buf.writeln();
      for (final rid in hypothesis.linkedRunIds) {
        final env = envById[rid];
        if (env == null) {
          buf.writeln('- **`$rid`** — _not found in local Run Journal_');
          continue;
        }
        final audit = AssumptionAuditor.audit(env);
        final note = linkedRunNotes[rid]?.trim() ?? '';
        buf.writeln('### `${env.tool}` · `$rid`');
        buf.writeln();
        if (note.isNotEmpty) {
          buf.writeln('> $note');
          buf.writeln();
        }
        buf.writeln('| Field | Value |');
        buf.writeln('| --- | --- |');
        buf.writeln('| Snapshot | `${env.dataSnapshotId ?? 'unpinned (live)'}` |');
        if (env.seed != null) {
          buf.writeln('| Seed | `${env.seed}` |');
        }
        buf.writeln(
          '| Audit | ${audit.safeForAutomation ? 'PASS' : 'BLOCKED'} (${audit.flags.length} flag(s)) |',
        );
        if (env.outputs != null && env.outputs!.isNotEmpty) {
          final outKeys = env.outputs!.keys.toList()..sort();
          for (final k in outKeys.take(10)) {
            buf.writeln('| Out: `$k` | `${_cell(_formatValue(env.outputs![k]))}` |');
          }
        }
        buf.writeln();
        if (env.warnings.isNotEmpty) {
          for (final w in env.warnings) {
            buf.writeln('- **Warning** `${w.code}`: ${_cleanInline(w.message)}');
          }
          buf.writeln();
        }
        if (includeReplayTokens) {
          buf.writeln('```text');
          buf.writeln(env.encodeCompactToken());
          buf.writeln('```');
          buf.writeln();
        }
      }
    }

    // 8. Appended Post-Mortem Reviews
    buf.writeln('## Post-Mortem Reviews');
    buf.writeln();
    if (sortedReviews.isEmpty) {
      buf.writeln('_No reviews appended yet._');
    } else {
      for (int i = 0; i < sortedReviews.length; i++) {
        final r = sortedReviews[i];
        buf.writeln(
          '### Review ${i + 1} (${r.entryDate} → ${r.exitDate}) · ${r.hit ? 'HIT' : 'MISS'}',
        );
        buf.writeln();
        buf.writeln('| Metric | Value |');
        buf.writeln('| --- | --- |');
        buf.writeln('| Trading Days Elapsed | ${r.tradingDaysElapsed} |');
        buf.writeln('| Gross Return | ${(r.grossReturnDecimal * 100).toStringAsFixed(2)}% |');
        buf.writeln('| Benchmark Return | ${(r.benchmarkReturnDecimal * 100).toStringAsFixed(2)}% |');
        buf.writeln('| Excess Return | ${(r.excessReturnDecimal * 100).toStringAsFixed(2)}% |');
        if (r.counterfactualReturnDecimal != null) {
          buf.writeln(
            '| Counterfactual Return${hypothesis.counterfactualTicker != null ? ' (${hypothesis.counterfactualTicker})' : ''} | ${(r.counterfactualReturnDecimal! * 100).toStringAsFixed(2)}% |',
          );
        }
        if (r.counterfactualExcessReturnDecimal != null) {
          buf.writeln(
            '| Excess vs Counterfactual | ${(r.counterfactualExcessReturnDecimal! * 100).toStringAsFixed(2)}% |',
          );
        }
        buf.writeln('| Friction Applied | ${r.frictionBps.toStringAsFixed(1)} bps |');
        buf.writeln('| Net Excess Return | ${(r.netExcessReturnDecimal * 100).toStringAsFixed(2)}% |');
        buf.writeln('| Max Drawdown | ${(r.maxDrawdownDecimal * 100).toStringAsFixed(2)}% |');
        if (r.dataSnapshotId != null) {
          buf.writeln('| Data Snapshot | `${_cell(r.dataSnapshotId!)}` |');
        }
        buf.writeln('| Invalidation Triggered | ${r.invalidationTriggered ? 'Yes' : 'No'} |');
        buf.writeln();
        if (r.postMortemNote.trim().isNotEmpty) {
          buf.writeln(r.postMortemNote.trim());
          buf.writeln();
        }
      }
    }

    return buf.toString();
  }

  static String _defaultTitle(String tool) =>
      'Run Memo: ${tool.replaceAll('_', ' ')}';

  static String _cleanInline(String s) =>
      s.replaceAll('\n', ' ').replaceAll('\r', '').trim();

  static String _cell(String s) => _cleanInline(s).replaceAll('|', r'\|');

  static String _formatValue(Object? value) {
    if (value is double) {
      if (!value.isFinite) return value.toString();
      return value.toStringAsFixed(4);
    }
    return value.toString();
  }
}
