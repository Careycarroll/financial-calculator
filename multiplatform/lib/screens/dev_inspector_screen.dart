import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models/assumption_auditor.dart';
import '../models/formula_trace.dart';
import '../models/golden_benchmarks.dart';
import '../models/run_memo_exporter.dart';
import '../models/tool_io_envelope.dart';
import '../theme/app_theme.dart';
import '../widgets/formula_inspector_dialog.dart';

/// Returns true when developer diagnostics should be visible.
/// Automatically enabled in debug builds (`flutter run`), or in release builds
/// when compiled with `--dart-define=DEV_TOOLS=true`.
const bool kShowDevInspector =
    kDebugMode || bool.fromEnvironment('DEV_TOOLS', defaultValue: false);

/// Dev-only under-the-hood inspector for manually verifying golden benchmarks,
/// compact replay tokens, safety audit flags, and Markdown memo output.
class DevInspectorScreen extends StatefulWidget {
  const DevInspectorScreen({super.key});

  @override
  State<DevInspectorScreen> createState() => _DevInspectorScreenState();
}

class _DevInspectorScreenState extends State<DevInspectorScreen> {
  final TextEditingController _tokenCtrl = TextEditingController();
  String? _decodeError;
  ToolIoEnvelope? _decoded;
  AuditReport? _audit;
  String? _memoPreview;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Icon(Icons.bug_report_outlined, color: AppColors.accent),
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
          const SizedBox(height: 16),
          _buildTokenInspectorCard(),
          const SizedBox(height: 16),
          _buildBenchmarksCard(),
        ],
      ),
    );
  }

  Widget _buildTokenInspectorCard() {
    return Card(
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
                hintText: 'Paste z1:/j1: compact token or ToolIoEnvelope JSON...',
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
                  style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBenchmarksCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Built-In Golden Benchmarks',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            for (final b in GoldenBenchmarks.all)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.verified_outlined,
                      size: 16,
                      color: AppColors.positive,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.name,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            'Expected: ${b.expectedMetrics}',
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
              ),
          ],
        ),
      ),
    );
  }
}
