import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/adapters/monte_carlo_json_adapter.dart';
import '../models/sandbox_analytics.dart';
import '../models/tool_io_envelope.dart';
import '../models/what_if_sandbox.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

/// Interactive institutional What-If Sandbox studio (#248).
///
/// Supports one-click macro [RegimeShockPresets] forking, live
/// probability-weighted scenario outcomes, IC guardrail policy scoring,
/// and Markdown comparison memo export.
class WhatIfSandboxScreen extends StatefulWidget {
  const WhatIfSandboxScreen({super.key});

  @override
  State<WhatIfSandboxScreen> createState() => _WhatIfSandboxScreenState();
}

class _WhatIfSandboxScreenState extends State<WhatIfSandboxScreen> {
  late WhatIfSandbox _sandbox;
  final Map<String, double> _weights = {};
  final Set<String> _pinnedIds = {};
  String? _statusMessage;

  static const List<ScenarioPolicy> _policies = [
    ScenarioPolicy(
      id: 'success_rate',
      label: 'Success >= 80%',
      metric: 'successRatePct',
      minValue: 80.0,
    ),
    ScenarioPolicy(
      id: 'automation_safe',
      label: 'Safe for automation',
      requireSafeForAutomation: true,
    ),
  ];

  @override
  void initState() {
    super.initState();
    final baseInput = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      dataSnapshotId: 'snap_baseline',
      inputs: const {
        'initialBalance': 100000.0,
        'horizonYears': 30,
        'numSimulations': 500,
        'model': 'parameterized',
        'expectedAnnualReturn': 0.07,
        'annualVolatility': 0.15,
        'fixedInflationRate': 0.025,
      },
    );
    final baseRun = runMonteCarloFromEnvelope(baseInput);
    _sandbox = WhatIfSandbox.fromBase(baseRun, baseName: 'Base Case');
    _weights[_sandbox.baseBranch.id] = 1.0;
  }

  ToolIoEnvelope _runMonteCarlo(Map<String, dynamic> inputs, {int? seed}) {
    return runMonteCarloFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'monte_carlo',
        seed: seed ?? 42,
        dataSnapshotId: _sandbox.baseBranch.envelope.dataSnapshotId,
        inputs: inputs,
      ),
    );
  }

  void _forkPreset(RegimeShockPreset preset) {
    final mappedOverrides = <String, dynamic>{
      ...preset.inputOverrides,
      if (preset.inputOverrides.containsKey('expectedReturn'))
        'expectedAnnualReturn': preset.inputOverrides['expectedReturn'],
    }..remove('expectedReturn');

    final count = _sandbox.branches
        .where((b) => b.name == preset.name || b.name.startsWith('${preset.name} ('))
        .length;
    final branchName = count == 0 ? preset.name : '${preset.name} (${count + 1})';

    final branch = _sandbox.fork(
      name: branchName,
      inputOverrides: mappedOverrides,
      note: preset.description,
    );
    final executed = _runMonteCarlo(
      branch.envelope.inputs,
      seed: branch.envelope.seed,
    );
    _sandbox.updateBranchOutputs(branch.id, executed.outputs ?? const {});
    _weights[branch.id] = 0.0;
    _setWeight(branch.id, 0.2);
    setState(() => _statusMessage = 'Simulated "$branchName" (500 paths).');
  }

  Future<void> _importBaseDialog() async {
    final ctrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Base Case from Monte Carlo'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          decoration: const InputDecoration(
            hintText: 'Paste z1:/j1: Token or ToolIoEnvelope JSON from Monte Carlo...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Load Base'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      final raw = ctrl.text.trim();
      final env = (raw.startsWith('z1:') || raw.startsWith('j1:'))
          ? ToolIoEnvelope.decodeCompactToken(raw)
          : ToolIoEnvelope.parse(raw);
      if (env.tool != 'monte_carlo') {
        setState(
          () => _statusMessage = 'Expected "monte_carlo", got "${env.tool}".',
        );
        return;
      }
      final baseRun = _runMonteCarlo(env.inputs, seed: env.seed);
      setState(() {
        _sandbox = WhatIfSandbox.fromBase(baseRun, baseName: 'Base Case');
        _weights
          ..clear()
          ..[_sandbox.baseBranch.id] = 1.0;
        _pinnedIds.clear();
        _statusMessage = 'Loaded Base Case from imported Monte Carlo run.';
      });
    } catch (e) {
      setState(() => _statusMessage = 'Import failed: $e');
    }
  }

  void _resetAll() {
    setState(() {
      final baseId = _sandbox.baseBranch.id;
      _sandbox.branches.removeWhere((b) => !b.isBase);
      _weights
        ..clear()
        ..[baseId] = 1.0;
      _pinnedIds.clear();
      _statusMessage = 'Reset to Base Case.';
    });
  }

  Future<void> _forkCustomDialog({SandboxBranch? existing}) async {
    final curInputs = existing?.envelope.inputs;
    final nameCtrl = TextEditingController(
      text: existing?.name ?? 'Custom Scenario',
    );
    final retCtrl = TextEditingController(
      text: ((curInputs?['expectedAnnualReturn'] as num?)?.toDouble() ?? 0.055)
          .toString(),
    );
    final volCtrl = TextEditingController(
      text: ((curInputs?['annualVolatility'] as num?)?.toDouble() ?? 0.18)
          .toString(),
    );
    final infCtrl = TextEditingController(
      text: ((curInputs?['fixedInflationRate'] as num?)?.toDouble() ?? 0.03)
          .toString(),
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          existing == null ? 'Fork Custom Scenario' : 'Edit Scenario',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 4),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Scenario Name'),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: retCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Expected Return (decimal, e.g. 0.055)',
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: volCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Annual Volatility (decimal, e.g. 0.18)',
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: infCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Inflation Rate (decimal, e.g. 0.03)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(existing == null ? 'Fork' : 'Save'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final ret = double.tryParse(retCtrl.text.trim()) ?? 0.055;
    final vol = double.tryParse(volCtrl.text.trim()) ?? 0.18;
    final inf = double.tryParse(infCtrl.text.trim()) ?? 0.03;
    final name = nameCtrl.text.trim().isEmpty
        ? 'Custom Scenario'
        : nameCtrl.text.trim();

    if (existing != null) {
      final updatedInputs = <String, dynamic>{
        ...existing.envelope.inputs,
        'expectedAnnualReturn': ret,
        'annualVolatility': vol,
        'fixedInflationRate': inf,
      };
      final executed = _runMonteCarlo(
        updatedInputs,
        seed: existing.envelope.seed,
      );
      final idx = _sandbox.branches.indexWhere((b) => b.id == existing.id);
      if (idx != -1) {
        setState(() {
          _sandbox.branches[idx] = existing.copyWith(
            name: name,
            envelope: executed,
          );
          _statusMessage = 'Re-simulated "$name" (500 paths).';
        });
      }
      return;
    }

    _forkPreset(
      RegimeShockPreset(
        id: 'custom',
        name: name,
        description: 'Custom user override scenario.',
        inputOverrides: {
          'expectedAnnualReturn': ret,
          'annualVolatility': vol,
          'fixedInflationRate': inf,
        },
      ),
    );
  }

  void _togglePin(String branchId) {
    setState(() {
      if (_pinnedIds.contains(branchId)) {
        _pinnedIds.remove(branchId);
      } else {
        _pinnedIds.add(branchId);
      }
    });
  }

  void _setWeight(String branchId, double newValue) {
    final pinnedSum = _sandbox.branches
        .map((b) => b.id)
        .where((id) => id != branchId && _pinnedIds.contains(id))
        .fold<double>(0.0, (sum, id) => sum + (_weights[id] ?? 0.0));
    final maxAllowed = (1.0 - pinnedSum).clamp(0.0, 1.0);
    final target = newValue.clamp(0.0, maxAllowed);

    final adjustableOthers = _sandbox.branches
        .map((b) => b.id)
        .where((id) => id != branchId && !_pinnedIds.contains(id))
        .toList();

    setState(() {
      if (adjustableOthers.isEmpty) {
        _weights[branchId] = maxAllowed;
        return;
      }
      _weights[branchId] = target;
      final remaining = (maxAllowed - target).clamp(0.0, 1.0);
      final otherSum = adjustableOthers.fold<double>(
        0.0,
        (sum, id) => sum + (_weights[id] ?? 0.0),
      );
      for (final id in adjustableOthers) {
        _weights[id] = otherSum > 0
            ? remaining * ((_weights[id] ?? 0.0) / otherSum)
            : remaining / adjustableOthers.length;
      }
    });
  }

  void _removeBranch(String id) {
    setState(() {
      if (_sandbox.removeBranch(id)) {
        _weights.remove(id);
        _pinnedIds.remove(id);
        final adjustable = _sandbox.branches
            .map((b) => b.id)
            .where((bid) => !_pinnedIds.contains(bid))
            .toList();
        final pinnedSum = _sandbox.branches
            .map((b) => b.id)
            .where(_pinnedIds.contains)
            .fold<double>(0.0, (acc, bid) => acc + (_weights[bid] ?? 0.0));
        final remaining = (1.0 - pinnedSum).clamp(0.0, 1.0);
        final sum = adjustable.fold<double>(
          0.0,
          (acc, bid) => acc + (_weights[bid] ?? 0.0),
        );
        if (adjustable.isNotEmpty) {
          for (final bid in adjustable) {
            _weights[bid] = sum > 0
                ? remaining * ((_weights[bid] ?? 0.0) / sum)
                : remaining / adjustable.length;
          }
        }
        _statusMessage = 'Removed branch.';
      }
    });
  }

  Future<void> _copyComparisonMemo(SandboxBranch branch) async {
    final memo = _sandbox.comparisonMemo(
      branch.id,
      thesis: branch.note,
    );
    await Clipboard.setData(ClipboardData(text: memo));
    if (!mounted) return;
    setState(() => _statusMessage = 'Copied comparison memo for "${branch.name}".');
  }

  @override
  Widget build(BuildContext context) {
    WeightedScenarioReport? weighted;
    try {
      weighted = WeightedScenarioReport.compute(
        _sandbox,
        metric: 'medianFinalReal',
        branchWeights: _weights,
      );
    } catch (_) {
      weighted = null;
    }

    return StudioScaffold(
      guideId: 'what_if_sandbox',
      title: 'What-If Sandbox',
      subtitle: 'Scenario branches, macro shock presets, probability-weighted outcomes & IC scorecard',
      jsonIoButton: ToolJsonIoButton(
        toolId: 'monte_carlo',
        buildExportEnvelope: () => _sandbox.baseBranch.envelope,
        onImportEnvelope: (env) {
          final baseRun = _runMonteCarlo(env.inputs, seed: env.seed);
          setState(() {
            _sandbox = WhatIfSandbox.fromBase(baseRun, baseName: 'Base Case');
            _weights
              ..clear()
              ..[_sandbox.baseBranch.id] = 1.0;
            _pinnedIds.clear();
            _statusMessage = 'Loaded Base Case from JSON I/O.';
          });
        },
      ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'what_if_sandbox',
          csvHeaders: const ['Branch', 'Weight'],
          csvRows: [
            for (final b in _sandbox.branches)
              [
                b.name,
                (_weights[b.id] ?? 0.0).toStringAsFixed(3),
              ],
          ],
          jsonPayload: {
            'baseBranch': _sandbox.baseBranch.name,
            'branchCount': _sandbox.branches.length,
            'branches': [
              for (final b in _sandbox.branches)
                {
                  'id': b.id,
                  'name': b.name,
                  'weight': _weights[b.id] ?? 0.0,
                },
            ],
          },
        ),
      ),
      sections: [
        if (_statusMessage != null)
          Text(
            _statusMessage!,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in RegimeShockPresets.all)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 15),
                  label: Text(preset.name),
                  tooltip: preset.description,
                  onPressed: () => _forkPreset(preset),
                ),
              ActionChip(
                avatar: const Icon(Icons.input, size: 15),
                label: const Text('Import Base'),
                tooltip: 'Paste a Monte Carlo Token or JSON as the Base Case',
                onPressed: _importBaseDialog,
              ),
              ActionChip(
                avatar: const Icon(Icons.tune, size: 15),
                label: const Text('Custom'),
                tooltip: 'Fork a custom return/volatility/inflation scenario',
                onPressed: _forkCustomDialog,
              ),
              if (_sandbox.branches.length > 1)
                ActionChip(
                  avatar: const Icon(Icons.restart_alt, size: 15),
                  label: const Text('Reset All'),
                  tooltip: 'Remove all forked branches and reset Base Case to 100%',
                  onPressed: _resetAll,
                ),
              const InfoBubbleIcon(
                title: 'Non-Destructive Branching',
                message:
                    'Each scenario forks off the immutable BASE envelope. Adjust branch probabilities to compute expected outcomes while monitoring the worst individual stress branch.',
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (weighted != null) _buildWeightedSummary(weighted),
          const SizedBox(height: 16),
          for (final branch in _sandbox.branches) _buildBranchCard(branch, weighted),
      ],
    );
  }

  Widget _buildWeightedSummary(WeightedScenarioReport report) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          spacing: 24,
          runSpacing: 10,
          children: [
            _metricTile(
              'Weighted Expected Balance',
              '\$${report.expectedValue.toStringAsFixed(0)}',
              AppColors.accent,
            ),
            _metricTile(
              'Weighted Spread (σ)',
              '\$${report.weightedStdDev.toStringAsFixed(0)}',
              AppColors.warning,
            ),
            _metricTile(
              'Range (Min – Max)',
              '\$${report.minOutcome.toStringAsFixed(0)} – \$${report.maxOutcome.toStringAsFixed(0)}',
              AppColors.textPrimary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _metricTile(String label, String value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      );

  Widget _buildBranchCard(
    SandboxBranch branch,
    WeightedScenarioReport? weighted,
  ) {
    final bal = (branch.envelope.outputs?['medianFinalReal'] as num?)
        ?.toDouble();
    final succ = (branch.envelope.outputs?['successRatePct'] as num?)
        ?.toDouble();
    final ret =
        (branch.envelope.inputs['expectedAnnualReturn'] as num?)?.toDouble();
    final vol =
        (branch.envelope.inputs['annualVolatility'] as num?)?.toDouble();
    final inf =
        (branch.envelope.inputs['fixedInflationRate'] as num?)?.toDouble();
    final weight = _weights[branch.id] ?? 0.0;
    final isPinned = _pinnedIds.contains(branch.id);
    final normPct =
        ((weighted?.normalizedWeights[branch.id] ?? 0.0) * 100).toStringAsFixed(1);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  branch.name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                if (branch.isBase)
                  const Chip(
                    label: Text('BASE', style: TextStyle(fontSize: 10)),
                    visualDensity: VisualDensity.compact,
                  ),
                const Spacer(),
                if (!branch.isBase) ...[
                  IconButton(
                    tooltip: 'Edit scenario assumptions',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _forkCustomDialog(existing: branch),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                  ),
                  TextButton.icon(
                    onPressed: () => _copyComparisonMemo(branch),
                    icon: const Icon(Icons.description_outlined, size: 14),
                    label: const Text('Copy Diff Memo'),
                  ),
                  IconButton(
                    tooltip: 'Remove branch',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _removeBranch(branch.id),
                    icon: const Icon(Icons.delete_outline, size: 18),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Median (Real): ${bal != null ? '\$${bal.toStringAsFixed(0)}' : '—'} · '
              'Success: ${succ != null ? '${succ.toStringAsFixed(1)}%' : '—'} · '
              'Weight: $normPct%',
              style: const TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Return: ${ret != null ? '${(ret * 100).toStringAsFixed(1)}%' : '—'} · '
              'Vol: ${vol != null ? '${(vol * 100).toStringAsFixed(1)}%' : '—'} · '
              'Inflation: ${inf != null ? '${(inf * 100).toStringAsFixed(1)}%' : '—'}',
              style: const TextStyle(
                fontSize: 11.5,
                fontFamily: 'monospace',
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                IconButton(
                  tooltip: isPinned ? 'Unpin weight' : 'Pin weight',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: () => _togglePin(branch.id),
                  icon: Icon(
                    isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                    size: 16,
                    color: isPinned ? AppColors.accent : AppColors.textMuted,
                  ),
                ),
                const Text(
                  'Weight:',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
                Expanded(
                  child: Slider(
                    value: weight.clamp(0.0, 1.0),
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    onChanged:
                        isPinned ? null : (v) => _setWeight(branch.id, v),
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    weight.toStringAsFixed(2),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final p in _policies)
                  () {
                    final res = p.evaluate(branch);
                    final color =
                        res.passed ? AppColors.positive : AppColors.negative;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: color.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        '${res.passed ? 'PASS' : 'FAIL'}: ${p.label}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    );
                  }(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
