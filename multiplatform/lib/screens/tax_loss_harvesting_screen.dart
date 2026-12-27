import 'package:material_ui/material_ui.dart';

import '../engine/tax_loss_harvesting_engine.dart';
import '../engine/trading_friction_engine.dart';
import '../models/tool_io_envelope.dart';
import '../services/tax_lots_store.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

/// Studio for Tax-Loss Harvesting lot scanning, ±30-day wash-sale tracking,
/// correlated substitute ETFs, and trade-ticket export (#298).
class TaxLossHarvestingScreen extends StatefulWidget {
  const TaxLossHarvestingScreen({super.key});

  @override
  State<TaxLossHarvestingScreen> createState() =>
      _TaxLossHarvestingScreenState();
}

class _TaxLossHarvestingScreenState extends State<TaxLossHarvestingScreen> {
  double _minLossDollars = 500;
  double _minLossPct = 3.0;
  double _shortTermTaxPct = 32.0;
  double _longTermTaxPct = 15.0;
  double _stateTaxPct = 5.0;
  late String _harvestDate;

  TaxLotsStore get _store => TaxLotsStore.instance;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _harvestDate =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    _store.ensureLoaded();
  }

  String _fmtDollar(double v) => '\$${v.toStringAsFixed(0)}';

  Future<void> _showAddLotDialog() async {
    final tickerCtrl = TextEditingController(text: 'VOO');
    final dateCtrl = TextEditingController(text: '2025-10-15');
    final sharesCtrl = TextEditingController(text: '50');
    final basisCtrl = TextEditingController(text: '520');
    final priceCtrl = TextEditingController(text: '485');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Tax Lot'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: tickerCtrl, decoration: const InputDecoration(labelText: 'Ticker')),
            TextField(controller: dateCtrl, decoration: const InputDecoration(labelText: 'Acquired (YYYY-MM-DD)')),
            TextField(controller: sharesCtrl, decoration: const InputDecoration(labelText: 'Shares')),
            TextField(controller: basisCtrl, decoration: const InputDecoration(labelText: 'Cost Basis / Share (\$)')),
            TextField(controller: priceCtrl, decoration: const InputDecoration(labelText: 'Current Price (\$)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok == true) {
      final t = tickerCtrl.text.trim().toUpperCase();
      if (t.isNotEmpty) {
        final next = [
          ..._store.lots,
          TaxLotEntry(
            id: 'lot_${DateTime.now().microsecondsSinceEpoch}',
            ticker: t,
            acquiredDate: dateCtrl.text.trim(),
            shares: (double.tryParse(sharesCtrl.text.trim()) ?? 0).clamp(0.0, 1e8),
            costBasisPerShare: (double.tryParse(basisCtrl.text.trim()) ?? 0).clamp(0.0, 1e6),
            currentPrice: (double.tryParse(priceCtrl.text.trim()) ?? 0).clamp(0.0, 1e6),
            liquidityTier: LiquidityTier.ultraLiquidEtf,
          ),
        ];
        await _store.setData(lots: next, purchases: _store.purchases);
      }
    }
    tickerCtrl.dispose();
    dateCtrl.dispose();
    sharesCtrl.dispose();
    basisCtrl.dispose();
    priceCtrl.dispose();
  }

  Future<void> _showAddPurchaseDialog() async {
    final tickerCtrl = TextEditingController(text: 'VOO');
    final dateCtrl = TextEditingController(text: _harvestDate);
    final sharesCtrl = TextEditingController(text: '10');
    String acct = 'roth';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Add Recent/Planned Buy (Wash-Sale Check)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: tickerCtrl, decoration: const InputDecoration(labelText: 'Ticker')),
              TextField(controller: dateCtrl, decoration: const InputDecoration(labelText: 'Trade Date (YYYY-MM-DD)')),
              TextField(controller: sharesCtrl, decoration: const InputDecoration(labelText: 'Shares')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: acct,
                decoration: const InputDecoration(labelText: 'Account'),
                items: const [
                  DropdownMenuItem(value: 'taxable', child: Text('Taxable')),
                  DropdownMenuItem(value: 'traditional', child: Text('Traditional IRA / 401k')),
                  DropdownMenuItem(value: 'roth', child: Text('Roth IRA')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => acct = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok == true) {
      final t = tickerCtrl.text.trim().toUpperCase();
      if (t.isNotEmpty) {
        final nextTx = [
          ..._store.purchases,
          WashSaleActivity(
            ticker: t,
            date: dateCtrl.text.trim(),
            shares: (double.tryParse(sharesCtrl.text.trim()) ?? 0).clamp(0.0, 1e8),
            accountType: acct,
          ),
        ];
        await _store.setData(lots: _store.lots, purchases: nextTx);
      }
    }
    tickerCtrl.dispose();
    dateCtrl.dispose();
    sharesCtrl.dispose();
  }

  Future<void> _showImportCsvDialog() async {
    final csvCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Tax Lots CSV'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: csvCtrl,
            maxLines: 6,
            decoration: const InputDecoration(
              hintText: 'SPY,2025-09-01,50,580,530,taxable\nSMH,2024-07-01,80,260,225,taxable',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
        ],
      ),
    );
    if (ok == true) {
      final parsed = parseTaxLotsCsv(csvCtrl.text);
      if (parsed.isNotEmpty) {
        await _store.setData(lots: parsed, purchases: _store.purchases);
      }
    }
    csvCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final res = analyzeTaxLossHarvesting(
          lots: _store.lots,
          harvestDate: _harvestDate,
          recentOrPlannedPurchases: _store.purchases,
          minLossDollars: _minLossDollars,
          minLossPct: _minLossPct,
          shortTermTaxPct: _shortTermTaxPct,
          longTermTaxPct: _longTermTaxPct,
          stateTaxPct: _stateTaxPct,
        );

        return StudioScaffold(
          title: 'Tax-Loss Harvesting',
          subtitle:
              'Scan taxable lots for loss harvesting, enforce ±30-day cross-account wash-sale checks, and rank substitutes net of friction.',
          guideId: 'tax_loss_harvesting',
          jsonIoButton: ToolJsonIoButton(
            toolId: 'tax_loss_harvesting',
            buildExportEnvelope: () => ToolIoEnvelope.now(
              tool: 'tax_loss_harvesting',
              inputs: {
                'harvestDate': _harvestDate,
                'minLossDollars': _minLossDollars,
                'minLossPct': _minLossPct,
                'shortTermTaxPct': _shortTermTaxPct,
                'longTermTaxPct': _longTermTaxPct,
                'stateTaxPct': _stateTaxPct,
                'lots': [for (final l in _store.lots) l.toJson()],
                'recentOrPlannedPurchases': [
                  for (final p in _store.purchases) p.toJson(),
                ],
              },
              outputs: res.toJson(),
            ),
            onImportEnvelope: (env) {
              if (env.tool != 'tax_loss_harvesting') return;
              final inp = env.inputs;
              final rawLots = inp['lots'];
              final nextLots = rawLots is List
                  ? [
                      for (final x in rawLots)
                        if (x is Map)
                          TaxLotEntry.fromJson(Map<String, dynamic>.from(x)),
                    ]
                  : _store.lots;
              final rawTx = inp['recentOrPlannedPurchases'];
              final nextTx = rawTx is List
                  ? [
                      for (final x in rawTx)
                        if (x is Map)
                          WashSaleActivity.fromJson(
                            Map<String, dynamic>.from(x),
                          ),
                    ]
                  : _store.purchases;
              setState(() {
                _harvestDate = (inp['harvestDate'] as String?) ?? _harvestDate;
                _minLossDollars = (inp['minLossDollars'] as num?)?.toDouble() ?? _minLossDollars;
                _minLossPct = (inp['minLossPct'] as num?)?.toDouble() ?? _minLossPct;
                _shortTermTaxPct = (inp['shortTermTaxPct'] as num?)?.toDouble() ?? _shortTermTaxPct;
                _longTermTaxPct = (inp['longTermTaxPct'] as num?)?.toDouble() ?? _longTermTaxPct;
                _stateTaxPct = (inp['stateTaxPct'] as num?)?.toDouble() ?? _stateTaxPct;
              });
              _store.setData(lots: nextLots, purchases: nextTx);
            },
          ),
          exportButton: ExportMenuButton(
            buildPayload: () => ExportPayload(
              baseFileName: 'tlh_trade_ticket',
              csvHeaders: const [
                'Ticker',
                'Acquired',
                'Term',
                'Shares',
                'LossUSD',
                'TaxSavingsUSD',
                'FrictionUSD',
                'NetAlphaUSD',
                'WashSaleRisk',
                'SuggestedReplacement',
              ],
              csvRows: [
                for (final c in res.candidates.where((c) => c.meetsThreshold))
                  [
                    c.lot.ticker,
                    c.lot.acquiredDate,
                    c.isLongTerm ? 'LT' : 'ST',
                    c.lot.shares.toStringAsFixed(2),
                    c.unrealizedLossUsd.toStringAsFixed(2),
                    c.grossTaxSavingsUsd.toStringAsFixed(2),
                    c.estimatedRoundTripFrictionUsd.toStringAsFixed(2),
                    c.netTaxAlphaUsd.toStringAsFixed(2),
                    c.hasWashSaleRisk ? 'YES' : 'NO',
                    c.replacements.isNotEmpty ? c.replacements.first.ticker : '-',
                  ],
              ],
              jsonPayload: res.toJson(),
            ),
          ),
          sidebar: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ParameterSliderGroup(
                title: 'Thresholds & Tax Rates',
                items: [
                  ParameterSliderItem(
                    id: 'minUsd',
                    label: 'Min Loss (\$)',
                    value: _minLossDollars,
                    min: 0,
                    max: 10000,
                    divisions: 40,
                    formatValue: _fmtDollar,
                  ),
                  ParameterSliderItem(
                    id: 'minPct',
                    label: 'Min Loss (%)',
                    value: _minLossPct,
                    min: 0,
                    max: 25,
                    divisions: 25,
                    formatValue: (v) => '${v.toStringAsFixed(0)}%',
                  ),
                  ParameterSliderItem(
                    id: 'st',
                    label: 'Short-Term Fed %',
                    value: _shortTermTaxPct,
                    min: 10,
                    max: 40,
                    divisions: 30,
                    formatValue: (v) => '${v.round()}%',
                  ),
                  ParameterSliderItem(
                    id: 'lt',
                    label: 'Long-Term Fed %',
                    value: _longTermTaxPct,
                    min: 0,
                    max: 24,
                    divisions: 24,
                    formatValue: (v) => '${v.round()}%',
                  ),
                  ParameterSliderItem(
                    id: 'state',
                    label: 'State Tax %',
                    value: _stateTaxPct,
                    min: 0,
                    max: 15,
                    divisions: 30,
                    formatValue: (v) => '${v.toStringAsFixed(1)}%',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'minUsd') _minLossDollars = val;
                  if (id == 'minPct') _minLossPct = val;
                  if (id == 'st') _shortTermTaxPct = val;
                  if (id == 'lt') _longTermTaxPct = val;
                  if (id == 'state') _stateTaxPct = val;
                }),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: _showAddLotDialog,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Tax Lot'),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _showAddPurchaseDialog,
                icon: const Icon(Icons.warning_amber_outlined, size: 16),
                label: const Text('Add Buy / DRIP Check'),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _showImportCsvDialog,
                icon: const Icon(Icons.upload_file, size: 16),
                label: const Text('Import Lots CSV'),
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: _store.resetToDefaults,
                icon: const Icon(Icons.restart_alt, size: 16),
                label: const Text('Reset Sample Lots'),
              ),
            ],
          ),
          sections: [
            ScorecardGrid(
              metrics: [
                ScorecardMetric(
                  title: 'Harvestable Loss',
                  value: _fmtDollar(res.totalHarvestableLossUsd),
                  subtitle: '${res.candidates.where((c) => c.meetsThreshold).length} qualifying lot(s)',
                  valueColor: AppColors.accent,
                ),
                ScorecardMetric(
                  title: 'Gross Tax Savings',
                  value: _fmtDollar(res.totalEstimatedTaxSavingsUsd),
                  subtitle: 'Friction: ${_fmtDollar(res.totalFrictionUsd)}',
                ),
                ScorecardMetric(
                  title: 'Net Tax Alpha',
                  value: _fmtDollar(res.totalNetTaxAlphaUsd),
                  subtitle: 'After round-trip spread/slippage',
                  valueColor: AppColors.positive,
                ),
                ScorecardMetric(
                  title: 'Wash-Sale Risks',
                  value: '${res.washSaleFlaggedCount}',
                  subtitle: '±30 calendar days incl. IRAs',
                  valueColor: res.washSaleFlaggedCount > 0
                      ? AppColors.warning
                      : AppColors.positive,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Tax-Loss Harvesting Candidates & Wash-Sale Status',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 34,
                        dataRowMinHeight: 32,
                        dataRowMaxHeight: 42,
                        columns: const [
                          DataColumn(label: Text('Ticker')),
                          DataColumn(label: Text('Acquired')),
                          DataColumn(label: Text('Term')),
                          DataColumn(label: Text('Loss'), numeric: true),
                          DataColumn(label: Text('Tax Save'), numeric: true),
                          DataColumn(label: Text('Friction'), numeric: true),
                          DataColumn(label: Text('Net Alpha'), numeric: true),
                          DataColumn(label: Text('Wash Sale')),
                          DataColumn(label: Text('Substitutes')),
                        ],
                        rows: [
                          for (final c in res.candidates)
                            DataRow(
                              cells: [
                                DataCell(Text(c.lot.ticker, style: const TextStyle(fontWeight: FontWeight.w700))),
                                DataCell(Text(c.lot.acquiredDate)),
                                DataCell(Text(c.isLongTerm ? 'LT (${c.holdingDays}d)' : 'ST (${c.holdingDays}d)')),
                                DataCell(Text('${_fmtDollar(c.unrealizedLossUsd)} (-${c.lossPct.toStringAsFixed(1)}%)')),
                                DataCell(Text(_fmtDollar(c.grossTaxSavingsUsd))),
                                DataCell(Text(_fmtDollar(c.estimatedRoundTripFrictionUsd))),
                                DataCell(Text(_fmtDollar(c.netTaxAlphaUsd))),
                                DataCell(
                                  Text(
                                    c.hasWashSaleRisk ? 'FLAGGED' : 'Clear',
                                    style: TextStyle(
                                      color: c.hasWashSaleRisk ? AppColors.warning : AppColors.positive,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    c.replacements.isEmpty
                                        ? '—'
                                        : c.replacements.map((r) => '${r.ticker} (${r.correlation.toStringAsFixed(2)})').join(', '),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    if (res.candidates.any((c) => c.hasWashSaleRisk)) ...[
                      const SizedBox(height: 10),
                      for (final c in res.candidates.where((c) => c.hasWashSaleRisk))
                        for (final reason in c.washSaleReasons)
                          Text(
                            '• ${c.lot.ticker}: $reason',
                            style: TextStyle(fontSize: 12, color: AppColors.warning),
                          ),
                    ],
                  ],
                ),
              ),
            ),
            if (_store.purchases.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Tracked Buy / DRIP Transactions (±30d Window)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      for (int i = 0; i < _store.purchases.length; i++)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${_store.purchases[i].ticker} · ${_store.purchases[i].date}'),
                          subtitle: Text('${_store.purchases[i].shares} sh · ${_store.purchases[i].accountType.toUpperCase()}'),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 17),
                            onPressed: () {
                              final next = List<WashSaleActivity>.from(_store.purchases)..removeAt(i);
                              _store.setData(lots: _store.lots, purchases: next);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
