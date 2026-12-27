import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/portfolio_backtest_engine.dart';
import '../engine/synthetic_benchmark_engine.dart';
import '../services/synthetic_benchmark_store.dart';
import '../theme/app_theme.dart';

/// Opens the Synthetic Benchmark builder/manager dialog (#280).
///
/// Returns the selected benchmark ID if the user picks "Use Benchmark", or
/// `null` if dismissed.
Future<String?> showSyntheticBenchmarkDialog({
  required BuildContext context,
  required List<String> availableTickers,
  SyntheticBenchmarkStore? store,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => SyntheticBenchmarkDialog(
      availableTickers: availableTickers,
      store: store ?? SyntheticBenchmarkStore.instance,
    ),
  );
}

/// Modal dialog for creating, editing, deleting, and importing/exporting
/// [SyntheticBenchmarkSpec] definitions backed by [SyntheticBenchmarkStore].
class SyntheticBenchmarkDialog extends StatefulWidget {
  final List<String> availableTickers;
  final SyntheticBenchmarkStore store;

  const SyntheticBenchmarkDialog({
    super.key,
    required this.availableTickers,
    required this.store,
  });

  @override
  State<SyntheticBenchmarkDialog> createState() =>
      _SyntheticBenchmarkDialogState();
}

class _SyntheticBenchmarkDialogState extends State<SyntheticBenchmarkDialog> {
  final TextEditingController _idCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _tickersCtrl = TextEditingController();
  final TextEditingController _spreadPctCtrl = TextEditingController(text: '4.0');
  final TextEditingController _feeBpsCtrl = TextEditingController(text: '0');
  final TextEditingController _rebalCostBpsCtrl = TextEditingController(text: '0');
  final TextEditingController _lagCtrl = TextEditingController(text: '0');

  SyntheticBenchmarkKind _kind = SyntheticBenchmarkKind.weightedBasket;
  BasketWeightingScheme _scheme = BasketWeightingScheme.equalWeight;
  MissingHistoryPolicy _missingPolicy = MissingHistoryPolicy.dynamicAvailable;
  RebalanceFrequency _rebalance = RebalanceFrequency.quarterly;
  SpreadCompounding _compounding = SpreadCompounding.geometric;
  bool _excludeMag7 = false;
  String? _status;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    widget.store.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    if (widget.availableTickers.isNotEmpty) {
      _tickersCtrl.text = widget.availableTickers.take(5).join(', ');
    }
  }

  @override
  void dispose() {
    _idCtrl.dispose();
    _nameCtrl.dispose();
    _tickersCtrl.dispose();
    _spreadPctCtrl.dispose();
    _feeBpsCtrl.dispose();
    _rebalCostBpsCtrl.dispose();
    _lagCtrl.dispose();
    super.dispose();
  }

  void _loadSpecIntoEditor(SyntheticBenchmarkSpec s) {
    setState(() {
      _idCtrl.text = s.id;
      _nameCtrl.text = s.name;
      _kind = s.kind;
      _scheme = s.weightingScheme;
      _missingPolicy = s.missingHistoryPolicy;
      _rebalance = s.rebalance;
      _compounding = s.spreadCompounding;
      _spreadPctCtrl.text = (s.spreadAnnual * 100).toStringAsFixed(2);
      _feeBpsCtrl.text = s.annualFeeBps.toStringAsFixed(1);
      _rebalCostBpsCtrl.text = s.rebalanceCostBps.toStringAsFixed(1);
      _lagCtrl.text = s.lagMonths.toString();
      _excludeMag7 = kMag7Tickers.every((t) => s.excludedTickers.contains(t));
      if (s.weights.isNotEmpty) {
        _tickersCtrl.text = s.weights.entries
            .map((e) => '${e.key}:${(e.value * 100).toStringAsFixed(1)}')
            .join(', ');
      } else {
        _tickersCtrl.text = s.tickers.join(', ');
      }
      _status = 'Loaded ${s.id} into editor.';
      _statusIsError = false;
    });
  }

  ({List<String> tickers, Map<String, double> weights}) _parseTickerEntries(
    String raw,
  ) {
    final parts = raw
        .split(RegExp(r'[,;\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final tickers = <String>[];
    final weights = <String, double>{};
    for (final p in parts) {
      if (p.contains(':')) {
        final kv = p.split(':');
        final sym = kv.first.trim().toUpperCase();
        final numVal = double.tryParse(kv.last.trim().replaceAll('%', ''));
        if (sym.isNotEmpty && numVal != null && numVal >= 0) {
          weights[sym] = numVal > 1.0 ? numVal / 100.0 : numVal;
          tickers.add(sym);
        }
      } else {
        final sym = p.toUpperCase();
        tickers.add(sym);
      }
    }
    return (tickers: tickers, weights: weights);
  }

  Future<void> _saveCurrent() async {
    final rawId = _idCtrl.text.trim().toUpperCase();
    final id = rawId.isEmpty
        ? 'SYNTH_${DateTime.now().millisecondsSinceEpoch % 100000}'
        : (rawId.startsWith('SYNTH_') ? rawId : 'SYNTH_$rawId');
    final name = _nameCtrl.text.trim().isEmpty ? id : _nameCtrl.text.trim();
    final spreadAnnual = (double.tryParse(_spreadPctCtrl.text.trim()) ?? 0.0) / 100.0;
    final feeBps = (double.tryParse(_feeBpsCtrl.text.trim()) ?? 0.0).clamp(0.0, 9999.0);
    final rebalBps = (double.tryParse(_rebalCostBpsCtrl.text.trim()) ?? 0.0).clamp(0.0, 500.0);
    final lag = (int.tryParse(_lagCtrl.text.trim()) ?? 0).clamp(0, 24);
    final parsed = _parseTickerEntries(_tickersCtrl.text);

    if ((_kind == SyntheticBenchmarkKind.weightedBasket ||
            _kind == SyntheticBenchmarkKind.compositeBlend) &&
        parsed.tickers.isEmpty &&
        parsed.weights.isEmpty) {
      setState(() {
        _status = 'Provide at least one ticker (e.g., SPY, AGG or SPY:60, AGG:40).';
        _statusIsError = true;
      });
      return;
    }

    final weights = <String, double>{};
    if (_kind == SyntheticBenchmarkKind.compositeBlend ||
        _scheme == BasketWeightingScheme.custom) {
      if (parsed.weights.isNotEmpty) {
        final sum = parsed.weights.values.fold<double>(0.0, (a, b) => a + b);
        if (sum > 1e-9) {
          for (final e in parsed.weights.entries) {
            weights[e.key] = e.value / sum;
          }
        }
      } else if (parsed.tickers.isNotEmpty) {
        final w = 1.0 / parsed.tickers.length;
        for (final t in parsed.tickers) {
          weights[t] = w;
        }
      }
    }

    final spec = SyntheticBenchmarkSpec(
      id: id,
      name: name,
      kind: _kind,
      tickers: parsed.tickers,
      weights: weights,
      excludedTickers: _excludeMag7 ? kMag7Tickers : const {},
      weightingScheme: _scheme,
      missingHistoryPolicy: _missingPolicy,
      rebalance: _rebalance,
      rebalanceCostBps: rebalBps,
      annualFeeBps: feeBps,
      spreadAnnual: spreadAnnual,
      spreadCompounding: _compounding,
      lagMonths: lag,
    );

    await widget.store.saveSpec(spec);
    if (!mounted) return;
    setState(() {
      _idCtrl.text = spec.id;
      _status = 'Saved ${spec.id} (${spec.name}).';
      _statusIsError = false;
    });
  }

  Future<void> _importJsonDialog() async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Import Synthetic Benchmarks JSON'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: ctrl,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: 'Paste JSON array of SyntheticBenchmarkSpec objects...',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final count = await widget.store.importJson(raw);
      if (!mounted) return;
      setState(() {
        _status = 'Imported $count synthetic benchmark(s).';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = 'Import failed: $e';
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final specs = widget.store.specs;
    final needsBasket = _kind == SyntheticBenchmarkKind.weightedBasket ||
        _kind == SyntheticBenchmarkKind.compositeBlend;
    final needsSpread = _kind == SyntheticBenchmarkKind.inflationPlusSpread ||
        _kind == SyntheticBenchmarkKind.riskFreePlusSpread;

    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Synthetic Benchmark Builder'),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.store.lastPersistError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Storage warning: ${widget.store.lastPersistError}',
                    style: const TextStyle(fontSize: 11, color: AppColors.warning),
                  ),
                ),
              const Text(
                'Saved Benchmarks',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              if (specs.isEmpty)
                const Text(
                  'No synthetic benchmarks saved yet.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in specs)
                      InputChip(
                        label: Text('${s.id} · ${s.kind.label}'),
                        onPressed: () => _loadSpecIntoEditor(s),
                        onDeleted: () async {
                          await widget.store.deleteSpec(s.id);
                          if (mounted) setState(() {});
                        },
                      ),
                  ],
                ),
              const Divider(height: 24),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 200,
                    child: TextField(
                      controller: _idCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ID (e.g. SYNTH_60_40)',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Display Name',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final k in SyntheticBenchmarkKind.values)
                    ChoiceChip(
                      label: Text(k.label),
                      selected: _kind == k,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (needsBasket) ...[
                TextField(
                  controller: _tickersCtrl,
                  decoration: InputDecoration(
                    labelText: _scheme == BasketWeightingScheme.equalWeight
                        ? 'Constituent Tickers (comma-separated)'
                        : 'Weights (e.g. SPY:60, AGG:40 or SYNTH_RF_PLUS_4:50, SPY:50)',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_kind == SyntheticBenchmarkKind.weightedBasket)
                      for (final sc in BasketWeightingScheme.values)
                        ChoiceChip(
                          label: Text(sc.label),
                          selected: _scheme == sc,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => _scheme = sc),
                        ),
                    for (final mp in MissingHistoryPolicy.values)
                      ChoiceChip(
                        label: Text(mp.label),
                        selected: _missingPolicy == mp,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _missingPolicy = mp),
                      ),
                    FilterChip(
                      label: const Text('Exclude Mag-7'),
                      selected: _excludeMag7,
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) => setState(() => _excludeMag7 = v),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<RebalanceFrequency>(
                        isExpanded: true,
                        initialValue: _rebalance,
                        decoration: const InputDecoration(labelText: 'Rebalance'),
                        items: [
                          for (final rf in RebalanceFrequency.values)
                            DropdownMenuItem(value: rf, child: Text(rf.label)),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _rebalance = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _rebalCostBpsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Rebal Cost (bps)',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _feeBpsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Annual Fee (bps)',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (needsSpread) ...[
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 160,
                      child: TextField(
                        controller: _spreadPctCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Annual Spread (%)',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: TextField(
                        controller: _lagCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Lag (months)',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _feeBpsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Annual Fee (bps)',
                        ),
                      ),
                    ),
                    for (final c in SpreadCompounding.values)
                      ChoiceChip(
                        label: Text(c.label),
                        selected: _compounding == c,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _compounding = c),
                      ),
                  ],
                ),
                if (_kind == SyntheticBenchmarkKind.inflationPlusSpread)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Note: Inflation + Spread requires a monthly inflation series (e.g., FRED CPIAUCSL) when evaluated.',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ),
              ],
              if (_status != null) ...[
                const SizedBox(height: 10),
                Text(
                  _status!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: _statusIsError
                        ? AppColors.negative
                        : AppColors.positive,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: widget.store.exportJson()));
            setState(() {
              _status = 'Copied benchmarks JSON to clipboard.';
              _statusIsError = false;
            });
          },
          child: const Text('Export JSON'),
        ),
        TextButton(
          onPressed: _importJsonDialog,
          child: const Text('Import JSON'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        OutlinedButton(
          onPressed: _saveCurrent,
          child: const Text('Save'),
        ),
        FilledButton(
          onPressed: () async {
            await _saveCurrent();
            if (!context.mounted || _statusIsError) return;
            Navigator.pop(context, _idCtrl.text.trim().toUpperCase());
          },
          child: const Text('Save & Use'),
        ),
      ],
    );
  }
}
