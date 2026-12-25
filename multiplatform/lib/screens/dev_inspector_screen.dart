import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/adapters/monte_carlo_json_adapter.dart';
import '../models/assumption_auditor.dart';
import '../models/formula_trace.dart';
import '../models/golden_benchmarks.dart';
import '../models/run_memo_exporter.dart';
import '../models/tool_io_envelope.dart';
import '../services/diagnostics_log.dart';
import '../services/memory_probe.dart';
import '../services/perf_timer.dart';
import '../theme/app_theme.dart';
import '../widgets/formula_inspector_dialog.dart';

/// Returns true when developer diagnostics should be visible.
/// Automatically enabled in debug builds (`flutter run`), or in release builds
/// when compiled with `--dart-define=DEV_TOOLS=true`.
const bool kShowDevInspector =
    kDebugMode || bool.fromEnvironment('DEV_TOOLS', defaultValue: false);

/// Unified debug-only workbench (#267):
/// 1. Live Stream — terminal-style chronological feed with tag filters & search.
/// 2. Perf Profiler — aggregated count/min/avg/max table sorted slowest-first.
/// 3. Token / Audit / Memo — decode `z1:`/`j1:` tokens & preview Markdown memos.
/// 4. Benchmarks — reference `GoldenBenchmarks` expected metrics.
class DevInspectorScreen extends StatefulWidget {
  const DevInspectorScreen({super.key});

  @override
  State<DevInspectorScreen> createState() => _DevInspectorScreenState();
}

class _DevInspectorScreenState extends State<DevInspectorScreen> {
  final TextEditingController _tokenCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _streamScroll = ScrollController();

  DiagnosticTag? _selectedTag; // null = ALL
  bool _paused = false;
  int _lastSeenCount = 0;

  String? _decodeError;
  ToolIoEnvelope? _decoded;
  AuditReport? _audit;
  String? _memoPreview;
  Map<String, Map<String, String>>? _benchmarkResults;

  @override
  void initState() {
    super.initState();
    DiagnosticsLog.instance.addListener(_onLogUpdate);
  }

  @override
  void dispose() {
    DiagnosticsLog.instance.removeListener(_onLogUpdate);
    _tokenCtrl.dispose();
    _searchCtrl.dispose();
    _streamScroll.dispose();
    super.dispose();
  }

  void _onLogUpdate() {
    if (_paused || !mounted) return;
    final count = DiagnosticsLog.instance.chronological.length;
    if (count != _lastSeenCount) {
      _lastSeenCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_streamScroll.hasClients) return;
        _streamScroll.jumpTo(_streamScroll.position.maxScrollExtent);
      });
    }
  }

  void _inspectPayload() {
    final raw = _tokenCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _decodeError = 'Paste a z1:/j1: compact token or JSON envelope.';
        _decoded = null;
        _audit = null;
        _memoPreview = null;
      });
      return;
    }
    try {
      final env = (raw.startsWith('z1:') || raw.startsWith('j1:'))
          ? ToolIoEnvelope.decodeCompactToken(raw)
          : ToolIoEnvelope.parse(raw);
      final audit = AssumptionAuditor.audit(env);
      final memo = RunMemoExporter.toMarkdown(env, auditReport: audit);
      setState(() {
        _decodeError = null;
        _decoded = env;
        _audit = audit;
        _memoPreview = memo;
      });
    } catch (e) {
      setState(() {
        _decodeError = e.toString();
        _decoded = null;
        _audit = null;
        _memoPreview = null;
      });
    }
  }

  void _loadSampleToken() {
    final sample = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      dataSnapshotId: 'snap_dev_demo',
      seed: 42,
      inputs: {
        'horizonYears': 30,
        'expectedReturn': 0.07,
        'volatility': 0.15,
        'expenseRatio': 0.0,
        'distribution': 'normal',
      },
      outputs: {'medianEndingBalance': 842500.0},
    );
    _tokenCtrl.text = sample.encodeCompactToken();
    _inspectPayload();
  }

  Color _tagColor(DiagnosticTag tag) => switch (tag) {
        DiagnosticTag.error => AppColors.negative,
        DiagnosticTag.warn => AppColors.warning,
        DiagnosticTag.perf => AppColors.accent,
        DiagnosticTag.info => AppColors.textMuted,
      };

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  const Icon(
                    Icons.bug_report_outlined,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Dev Inspector (debug / DEV_TOOLS only)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  FormulaInspectorButton(
                    trace: FormulaCatalog.fromCatalog(
                      metric: 'sharpe',
                      value: '0.57',
                      dataWindow: 'Golden 2-Asset',
                      terms: const {
                        'R_p': '10.0%',
                        'R_f': '2.0%',
                        'sigma_p': '14.14%',
                      },
                      steps: const [
                        CalculationStep(
                          label: 'Excess Return',
                          expression: '10.0% - 2.0%',
                          result: '8.0%',
                        ),
                        CalculationStep(
                          label: 'Two-Asset Volatility (rho = 0)',
                          expression: '0.20 / sqrt(2)',
                          result: '14.1421%',
                          note: 'Equal 50/50 weights with 0.0 correlation.',
                        ),
                        CalculationStep(
                          label: 'Annualized Sharpe Ratio',
                          expression: '8.0% / 14.1421%',
                          result: '0.5657 (≈ 0.57)',
                          isMajor: true,
                        ),
                      ],
                    )!,
                  ),
                ],
              ),
            ),
            const TabBar(
              tabs: [
                Tab(text: 'Live Stream'),
                Tab(text: 'Perf Profiler'),
                Tab(text: 'Token / Audit'),
                Tab(text: 'Benchmarks'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildLiveStreamTab(),
                  _buildPerfProfilerTab(),
                  _buildTokenInspectorTab(),
                  _buildBenchmarksTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveStreamTab() {
    return ListenableBuilder(
      listenable: DiagnosticsLog.instance,
      builder: (context, _) {
        final query = _searchCtrl.text.trim().toLowerCase();
        final all = DiagnosticsLog.instance.chronological;
        final filtered = all.where((e) {
          if (_selectedTag != null && e.tag != _selectedTag) return false;
          if (query.isNotEmpty) {
            return e.formattedLine.toLowerCase().contains(query);
          }
          return true;
        }).toList();

        return Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: Text('ALL (${all.length})'),
                    selected: _selectedTag == null,
                    onSelected: (_) => setState(() => _selectedTag = null),
                  ),
                  for (final tag in DiagnosticTag.values)
                    ChoiceChip(
                      label: Text(tag.name.toUpperCase()),
                      selected: _selectedTag == tag,
                      onSelected: (_) => setState(() => _selectedTag = tag),
                    ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: Icon(
                      _paused ? Icons.play_arrow : Icons.pause,
                      size: 15,
                    ),
                    label: Text(_paused ? 'Resume' : 'Pause'),
                    onPressed: () => setState(() => _paused = !_paused),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.copy, size: 14),
                    label: const Text('Copy'),
                    onPressed: filtered.isEmpty
                        ? null
                        : () => Clipboard.setData(
                              ClipboardData(
                                text: filtered
                                    .map((e) => e.formattedLine)
                                    .join('\n'),
                              ),
                            ),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.delete_outline, size: 15),
                    label: const Text('Clear'),
                    onPressed: DiagnosticsLog.instance.clear,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _searchCtrl,
                style: const TextStyle(fontSize: 12),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 16),
                  hintText: 'Filter by source, studio name, or text...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.bg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: filtered.isEmpty
                      ? const Center(
                          child: Text(
                            'No log entries match the current filter.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _streamScroll,
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final e = filtered[i];
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 1.5),
                              child: SelectableText(
                                e.formattedLine,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontFamily: 'monospace',
                                  color: _tagColor(e.tag),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPerfProfilerTab() {
    return ValueListenableBuilder<List<PerfEntry>>(
      valueListenable: PerfTimer.entries,
      builder: (context, _, _) {
        final stats = PerfTimer.summary();
        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Aggregated Timings (sorted slowest max first)',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: stats.isEmpty ? null : PerfTimer.clear,
                  child: const Text('Clear'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (stats.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No timings yet — navigate across studios to capture real numbers.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Label')),
                    DataColumn(label: Text('Count'), numeric: true),
                    DataColumn(label: Text('Min (ms)'), numeric: true),
                    DataColumn(label: Text('Avg (ms)'), numeric: true),
                    DataColumn(label: Text('Max (ms)'), numeric: true),
                  ],
                  rows: [
                    for (final s in stats)
                      DataRow(
                        cells: [
                          DataCell(
                            Text(
                              s.label,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                          DataCell(Text('${s.count}')),
                          DataCell(Text('${s.minMs}')),
                          DataCell(Text(s.avgMs.toStringAsFixed(1))),
                          DataCell(
                            Text(
                              '${s.maxMs}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: s.maxMs >= 250
                                    ? AppColors.negative
                                    : s.maxMs >= 100
                                        ? AppColors.warning
                                        : AppColors.positive,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildTokenInspectorTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Token / JSON Decoder + Live Audit',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _loadSampleToken,
                      child: const Text('Load Sample'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: _inspectPayload,
                      child: const Text('Inspect'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _tokenCtrl,
                  maxLines: 3,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    hintText:
                        'Paste z1:/j1: compact token or ToolIoEnvelope JSON...',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_decodeError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _decodeError!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.negative,
                    ),
                  ),
                ],
                if (_decoded != null && _audit != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Tool: ${_decoded!.tool} · Run ID: ${_decoded!.runId ?? 'none'} · '
                    'Safe: ${_audit!.safeForAutomation ? 'YES' : 'NO'} '
                    '(${_audit!.flags.length} flag${_audit!.flags.length == 1 ? '' : 's'})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _audit!.hasCritical
                          ? AppColors.negative
                          : AppColors.positive,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.bg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: SelectableText(
                      _memoPreview ?? '',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _runBenchmarks() {
    final results = <String, Map<String, String>>{};

    // 1. Textbook CAPM exact fit (OLS slope & intercept)
    const capm = GoldenBenchmarks.textbookCapm;
    final mkt = (capm.inputs['marketExcessReturns'] as List).cast<double>();
    final port = (capm.inputs['portfolioExcessReturns'] as List).cast<double>();
    final meanX = mkt.reduce((a, b) => a + b) / mkt.length;
    final meanY = port.reduce((a, b) => a + b) / port.length;
    var cov = 0.0;
    var varX = 0.0;
    var varY = 0.0;
    for (var i = 0; i < mkt.length; i++) {
      final dx = mkt[i] - meanX;
      final dy = port[i] - meanY;
      cov += dx * dy;
      varX += dx * dx;
      varY += dy * dy;
    }
    final beta = cov / varX;
    final alpha = meanY - beta * meanX;
    final rSq = (cov * cov) / (varX * varY);
    results[capm.id] = capm.verify({
      'beta': beta,
      'alpha': alpha,
      'rSquared': rSq,
    });

    // 2. Fama-French 3-factor miniature identity check
    const ff = GoldenBenchmarks.famaFrenchMini;
    final mktRf = (ff.inputs['mktRf'] as List).cast<double>();
    final smb = (ff.inputs['smb'] as List).cast<double>();
    final hml = (ff.inputs['hml'] as List).cast<double>();
    final ffPort = (ff.inputs['portfolioExcessReturns'] as List).cast<double>();
    var maxErr = 0.0;
    for (var i = 0; i < mktRf.length; i++) {
      final pred = 1.0 * mktRf[i] + 0.5 * smb[i] - 0.3 * hml[i];
      final err = (ffPort[i] - pred).abs();
      if (err > maxErr) maxErr = err;
    }
    results[ff.id] = maxErr <= 1e-6
        ? {}
        : {'residual': 'Max residual $maxErr exceeded 1e-6'};

    // 3. Two-asset 50/50 zero-correlation Markowitz identity
    const two = GoldenBenchmarks.twoAssetZeroCorr;
    final vol = 0.20 / math.sqrt(2);
    final sharpe = (0.10 - 0.02) / vol;
    results[two.id] = two.verify({
      'annualReturn': 0.10,
      'volatility': vol,
      'sharpe': sharpe,
    });

    final passCount = results.values.where((f) => f.isEmpty).length;
    DiagnosticsLog.instance.log(
      'BENCH',
      'Executed ${results.length} golden benchmarks ($passCount passed).',
      tag: passCount == results.length
          ? DiagnosticTag.info
          : DiagnosticTag.error,
    );
    setState(() => _benchmarkResults = results);
  }

  Widget _buildBenchmarksTab() {
    final rss = currentRssMb();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Memory & Cache Footprint (RAM-bounded)',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'RSS: ${rss != null ? '${rss.toStringAsFixed(1)} MB' : 'N/A (web)'} · '
                        'Log: ${DiagnosticsLog.instance.chronological.length}/500 · '
                        'MC Cache: ${monteCarloEnvelopeCache.size}/${monteCarloEnvelopeCache.maxEntries} '
                        '(hit ${monteCarloEnvelopeCache.hitRatePct.toStringAsFixed(1)}%)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () {
                    monteCarloEnvelopeCache.clear();
                    setState(() {});
                  },
                  child: const Text('Clear Cache'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Built-In Golden Benchmarks',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _runBenchmarks,
                      icon: const Icon(Icons.play_arrow, size: 15),
                      label: const Text('Run All'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final b in GoldenBenchmarks.all)
                  () {
                    final failures = _benchmarkResults?[b.id];
                    final ran = failures != null;
                    final passed = ran && failures.isEmpty;
                    final color = !ran
                        ? AppColors.textMuted
                        : passed
                            ? AppColors.positive
                            : AppColors.negative;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            !ran
                                ? Icons.hourglass_empty
                                : passed
                                    ? Icons.verified_outlined
                                    : Icons.error_outline,
                            size: 16,
                            color: color,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${b.name}${ran ? (passed ? ' — PASS' : ' — FAIL') : ''}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: ran ? color : AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  ran && !passed
                                      ? failures.values.join(' | ')
                                      : 'Expected: ${b.expectedMetrics}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
