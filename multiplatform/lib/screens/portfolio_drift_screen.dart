import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/market_hypothesis.dart';
import '../models/portfolio_drift_monitor.dart';
import '../models/saved_portfolio.dart';
import '../models/tool_io_envelope.dart';
import '../services/portfolio_store.dart';
import '../theme/app_theme.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/quick_log_hypothesis_dialog.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

/// Interactive Portfolio Drift & Regime Alerting studio (#247).
class PortfolioDriftScreen extends StatefulWidget {
  const PortfolioDriftScreen({super.key});

  @override
  State<PortfolioDriftScreen> createState() => _PortfolioDriftScreenState();
}

class _PortfolioDriftScreenState extends State<PortfolioDriftScreen> {
  static final SavedPortfolio _defaultPortfolio = SavedPortfolio(
    id: 'default_60_40',
    name: 'Core 60/40 (Demo Target)',
    holdings: const [
      PortfolioHolding(ticker: 'VTI', name: 'US Total Market', weightPct: 60),
      PortfolioHolding(ticker: 'BND', name: 'Total Bond', weightPct: 40),
    ],
    updatedAt: DateTime(2026, 1, 1),
  );

  List<SavedPortfolio> _saved = const [];
  SavedPortfolio _target = _defaultPortfolio;
  final Map<String, double> _currentWeights = {'VTI': 68.0, 'BND': 32.0};

  double _portfolioValue = 250000.0;
  double _maxDriftPct = 5.0;
  double _maxDrawdownPct = -15.0;
  double _maxCorr = 0.50;
  double _currentDrawdownPct = -9.5;
  double _currentCorr = 0.25;
  double _targetBeta = 0.60;
  double _currentBeta = 0.65;
  double _maxBetaDrift = 0.25;
  RebalanceAccountType _accountType = RebalanceAccountType.roth;
  double _fedCapGainsPct = 15.0;
  double _stateTaxPct = 5.0;
  double _avgGainPct = 40.0;
  bool _buyOnlyMode = false;
  double _newCash = 10000.0;

  @override
  void initState() {
    super.initState();
    _loadSavedPortfolios();
  }

  Future<void> _loadSavedPortfolios() async {
    await PortfolioStore.instance.ensureLoaded();
    final list = PortfolioStore.instance.portfolios;
    if (!mounted) return;
    setState(() {
      _saved = list;
      if (list.isNotEmpty) {
        _selectPortfolio(list.first);
      }
    });
  }

  void _selectPortfolio(SavedPortfolio p) {
    _target = p;
    _currentWeights
      ..clear()
      ..addEntries(
        p.holdings.map((h) => MapEntry(h.ticker.toUpperCase(), h.weightPct)),
      );
  }

  void _setLiveWeight(String ticker, double newValue) {
    final target = newValue.clamp(0.0, 100.0);
    final others = _currentWeights.keys.where((k) => k != ticker).toList();
    setState(() {
      if (others.isEmpty) {
        _currentWeights[ticker] = 100.0;
        return;
      }
      _currentWeights[ticker] = target;
      final remaining = (100.0 - target).clamp(0.0, 100.0);
      final otherSum = others.fold<double>(
        0.0,
        (sum, k) => sum + (_currentWeights[k] ?? 0.0),
      );
      for (final k in others) {
        _currentWeights[k] = otherSum > 0
            ? remaining * ((_currentWeights[k] ?? 0.0) / otherSum)
            : remaining / others.length;
      }
    });
  }

  Future<void> _copyMemo(DriftMonitorReport report) async {
    await Clipboard.setData(ClipboardData(text: report.toMarkdown()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied Drift & Rebalance Markdown memo.')),
    );
  }

  Future<void> _openLogThesis(DriftMonitorReport report) async {
    final breachedTickers = report.alerts
        .map((a) => a.ticker?.trim().toUpperCase())
        .whereType<String>()
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList(growable: false);
    final tickers = breachedTickers.isNotEmpty
        ? breachedTickers
        : _target.holdings
            .map((h) => h.ticker.trim().toUpperCase())
            .where((t) => t.isNotEmpty)
            .toSet()
            .toList(growable: false);
    final categories = report.alerts.map((a) => a.category).toSet();
    final hasAllocBreach = categories.contains('allocation');
    final onlyMacroBreach = categories.isNotEmpty &&
        categories.every((c) => c == 'correlation' || c == 'drawdown');
    final tradeLines = [
      for (final t in report.trades)
        if (t.action != 'HOLD')
          '${t.action} ${t.ticker} \$${t.dollarTrade.abs().toStringAsFixed(0)} (${t.deltaPct >= 0 ? '+' : ''}${t.deltaPct.toStringAsFixed(1)}%)',
    ];
    final reasoningParts = <String>[
      if (report.alerts.isNotEmpty) ...report.alerts.map((a) => a.message),
      if (tradeLines.isNotEmpty) 'Proposed trades: ${tradeLines.join(', ')}.',
      if (report.totalEstimatedTaxDrag > 0)
        'Est. taxable drag: \$${report.totalEstimatedTaxDrag.toStringAsFixed(0)}.',
    ];
    final dataPoints = <HypothesisDataPoint>[
      for (final a in report.alerts)
        HypothesisDataPoint(
          label: a.ticker != null
              ? '${a.ticker} Drift'
              : switch (a.category) {
                  'drawdown' => 'Drawdown',
                  'correlation' => 'Eq/Bond Corr',
                  'factor_tilt' => 'Portfolio Beta',
                  _ => a.category,
                },
          value: a.category == 'allocation' || a.category == 'drawdown'
              ? '${a.current.toStringAsFixed(1)}%'
              : a.current.toStringAsFixed(2),
          source: 'Portfolio Drift Monitor',
        ),
      if (report.totalEstimatedTaxDrag > 0)
        HypothesisDataPoint(
          label: 'Est. Tax Drag',
          value: '\$${report.totalEstimatedTaxDrag.toStringAsFixed(0)}',
          source: 'Portfolio Drift Monitor',
        ),
    ];

    await showQuickLogHypothesisDialog(
      context,
      initialTickers: tickers,
      initialBenchmark: _target.benchmarkTicker.trim().isNotEmpty
          ? _target.benchmarkTicker.trim().toUpperCase()
          : 'SPY',
      initialCategory: onlyMacroBreach
          ? HypothesisCategory.macro
          : HypothesisCategory.positionThesis,
      initialDirection: HypothesisDirection.relativeOutperform,
      initialDecision: hasAllocBreach
          ? HypothesisDecision.swap
          : HypothesisDecision.watch,
      initialSummary: report.isClean
          ? 'Portfolio check on ${report.portfolioName} (in band)'
          : 'Drift alert on ${report.portfolioName}: ${report.alerts.length} breach(es) (${categories.join(', ')})',
      initialReasoning: reasoningParts.join('\n'),
      initialDataPoints: dataPoints,
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = PortfolioDriftMonitor.evaluate(
      target: _target,
      currentWeightsPct: _currentWeights,
      portfolioValue: _portfolioValue,
      thresholds: DriftThresholds(
        maxHoldingDriftPct: _maxDriftPct,
        maxDrawdownPct: _maxDrawdownPct,
        maxEquityBondCorr: _maxCorr,
        maxFactorTiltDelta: _maxBetaDrift,
      ),
      currentDrawdownPct: _currentDrawdownPct,
      equityBondCorrelation: _currentCorr,
      targetBeta: _targetBeta,
      currentBeta: _currentBeta,
      buyOnlyMode: _buyOnlyMode,
      newCashContribution: _newCash,
      taxConfig: RebalanceTaxConfig(
        accountType: _accountType,
        federalCapGainsPct: _fedCapGainsPct,
        stateTaxPct: _stateTaxPct,
        avgUnrealizedGainPct: _avgGainPct,
      ),
      logToDiagnostics: true,
    );

    final bannerColor = report.hasCritical
        ? AppColors.negative
        : report.alerts.isNotEmpty
            ? AppColors.warning
            : AppColors.positive;

    return StudioScaffold(
      title: 'Portfolio Drift & Regime Alerts',
      subtitle:
          'Compare current weights & regime metrics against saved target allocations with rebalance trade tickets',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'portfolio_drift',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'portfolio_drift',
            inputs: {
              'portfolioValue': _portfolioValue,
              'maxDriftPct': _maxDriftPct,
              'maxDrawdownPct': _maxDrawdownPct,
              'maxCorr': _maxCorr,
              'currentDrawdownPct': _currentDrawdownPct,
              'currentCorr': _currentCorr,
              'targetBeta': _targetBeta,
              'currentBeta': _currentBeta,
              'maxBetaDrift': _maxBetaDrift,
              'buyOnlyMode': _buyOnlyMode,
              'newCash': _newCash,
              'accountType': _accountType.name,
              'fedCapGainsPct': _fedCapGainsPct,
              'stateTaxPct': _stateTaxPct,
              'avgGainPct': _avgGainPct,
              'currentWeights': _currentWeights,
            },
            outputs: {
              'alertCount': report.alerts.length,
              'totalEstimatedTaxDrag': report.totalEstimatedTaxDrag,
            },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              _portfolioValue = (inp['portfolioValue'] as num?)?.toDouble() ?? _portfolioValue;
              _maxDriftPct = (inp['maxDriftPct'] as num?)?.toDouble() ?? _maxDriftPct;
              _maxDrawdownPct = (inp['maxDrawdownPct'] as num?)?.toDouble() ?? _maxDrawdownPct;
              _maxCorr = (inp['maxCorr'] as num?)?.toDouble() ?? _maxCorr;
              _currentDrawdownPct = (inp['currentDrawdownPct'] as num?)?.toDouble() ?? _currentDrawdownPct;
              _currentCorr = (inp['currentCorr'] as num?)?.toDouble() ?? _currentCorr;
              _targetBeta = (inp['targetBeta'] as num?)?.toDouble() ?? _targetBeta;
              _currentBeta = (inp['currentBeta'] as num?)?.toDouble() ?? _currentBeta;
              _maxBetaDrift = (inp['maxBetaDrift'] as num?)?.toDouble() ?? _maxBetaDrift;
              _buyOnlyMode = (inp['buyOnlyMode'] as bool?) ?? _buyOnlyMode;
              _newCash = (inp['newCash'] as num?)?.toDouble() ?? _newCash;
              _fedCapGainsPct = (inp['fedCapGainsPct'] as num?)?.toDouble() ?? _fedCapGainsPct;
              _stateTaxPct = (inp['stateTaxPct'] as num?)?.toDouble() ?? _stateTaxPct;
              _avgGainPct = (inp['avgGainPct'] as num?)?.toDouble() ?? _avgGainPct;
              final rawAcct = inp['accountType'];
              if (rawAcct is String) {
                for (final t in RebalanceAccountType.values) {
                  if (t.name == rawAcct) _accountType = t;
                }
              }
              final rawW = inp['currentWeights'];
              if (rawW is Map) {
                _currentWeights
                  ..clear()
                  ..addEntries(
                    rawW.entries.map(
                      (e) => MapEntry(e.key.toString(), (e.value as num).toDouble()),
                    ),
                  );
              }
            });
          },
        ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'portfolio_drift_alerts',
          csvHeaders: const ['Category', 'Ticker', 'Severity', 'Detail'],
          csvRows: [
            for (final a in report.alerts)
              [a.category, a.ticker ?? '', a.severity.name, a.message],
          ],
          jsonPayload: {
            'portfolioValue': _portfolioValue,
            'alertCount': report.alerts.length,
            'totalEstimatedTaxDrag': report.totalEstimatedTaxDrag,
            'currentWeights': _currentWeights,
          },
        ),
      ),
      headerActions: [
        IconButton(
          tooltip: 'Log thesis to Hypothesis Journal',
          icon: const Icon(Icons.menu_book_outlined, size: 18),
          onPressed: () => _openLogThesis(report),
        ),
      ],
      sidebar: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 28),
                ),
                onPressed: () => _copyMemo(report),
                icon: const Icon(Icons.description_outlined, size: 14),
                label: const Text('Copy Memo', style: TextStyle(fontSize: 11)),
              ),
              const SizedBox(height: 10),
              const Text(
                'Target Portfolio',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              DropdownButton<SavedPortfolio>(
                isExpanded: true,
                value: _target,
                onChanged: (p) {
                  if (p != null) setState(() => _selectPortfolio(p));
                },
                items: [
                  DropdownMenuItem(
                    value: _defaultPortfolio,
                    child: Text(_defaultPortfolio.name),
                  ),
                  for (final p in _saved)
                    DropdownMenuItem(value: p, child: Text(p.name)),
                ],
              ),
              const SizedBox(height: 12),
              _slider(
                'Portfolio Value',
                '\$${(_portfolioValue / 1000).toStringAsFixed(0)}k',
                _portfolioValue.clamp(10000, 2000000),
                10000,
                2000000,
                (v) => setState(() => _portfolioValue = v),
              ),
              _slider(
                'Drift Limit (±%)',
                '${_maxDriftPct.toStringAsFixed(1)}%',
                _maxDriftPct,
                1.0,
                15.0,
                (v) => setState(() => _maxDriftPct = v),
              ),
              _slider(
                'Drawdown Floor',
                '${_maxDrawdownPct.toStringAsFixed(0)}%',
                _maxDrawdownPct,
                -40.0,
                -5.0,
                (v) => setState(() => _maxDrawdownPct = v),
              ),
              _slider(
                'Curr. Drawdown',
                '${_currentDrawdownPct.toStringAsFixed(1)}%',
                _currentDrawdownPct,
                -50.0,
                0.0,
                (v) => setState(() => _currentDrawdownPct = v),
              ),
              _slider(
                'Eq/Bond Corr',
                _currentCorr.toStringAsFixed(2),
                _currentCorr,
                -1.0,
                1.0,
                (v) => setState(() => _currentCorr = v),
              ),
              _slider(
                'Corr Limit',
                _maxCorr.toStringAsFixed(2),
                _maxCorr,
                -0.2,
                0.9,
                (v) => setState(() => _maxCorr = v),
              ),
              _slider(
                'Target Beta',
                _targetBeta.toStringAsFixed(2),
                _targetBeta,
                0.0,
                2.0,
                (v) => setState(() => _targetBeta = v),
              ),
              _slider(
                'Current Beta',
                _currentBeta.toStringAsFixed(2),
                _currentBeta,
                0.0,
                2.0,
                (v) => setState(() => _currentBeta = v),
              ),
              _slider(
                'Beta Limit (±)',
                _maxBetaDrift.toStringAsFixed(2),
                _maxBetaDrift,
                0.05,
                0.8,
                (v) => setState(() => _maxBetaDrift = v),
              ),
              const SizedBox(height: 8),
              const Text(
                'Account Type (default: Roth)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              DropdownButton<RebalanceAccountType>(
                isExpanded: true,
                value: _accountType,
                onChanged: (v) {
                  if (v != null) setState(() => _accountType = v);
                },
                items: const [
                  DropdownMenuItem(
                    value: RebalanceAccountType.roth,
                    child: Text('Roth (0% tax drag)'),
                  ),
                  DropdownMenuItem(
                    value: RebalanceAccountType.traditional,
                    child: Text('Traditional / IRA (deferred)'),
                  ),
                  DropdownMenuItem(
                    value: RebalanceAccountType.taxable,
                    child: Text('Taxable (cap gains + state)'),
                  ),
                ],
              ),
              if (_accountType == RebalanceAccountType.taxable) ...[
                _slider(
                  'Fed Cap Gains',
                  '${_fedCapGainsPct.toStringAsFixed(1)}%',
                  _fedCapGainsPct,
                  0.0,
                  37.0,
                  (v) => setState(() => _fedCapGainsPct = v),
                ),
                _slider(
                  'State Tax',
                  '${_stateTaxPct.toStringAsFixed(1)}%',
                  _stateTaxPct,
                  0.0,
                  15.0,
                  (v) => setState(() => _stateTaxPct = v),
                ),
                _slider(
                  'Avg Gain %',
                  '${_avgGainPct.toStringAsFixed(0)}%',
                  _avgGainPct,
                  0.0,
                  100.0,
                  (v) => setState(() => _avgGainPct = v),
                ),
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Buy-Only (Cash Flow) Mode'),
                value: _buyOnlyMode,
                onChanged: (v) => setState(() => _buyOnlyMode = v),
              ),
              if (_buyOnlyMode)
                _slider(
                  'New Cash',
                  '\$${(_newCash / 1000).toStringAsFixed(1)}k',
                  _newCash.clamp(0, 100000),
                  0,
                  100000,
                  (v) => setState(() => _newCash = v),
                ),
            ],
          ),
        ),
      ),
      sections: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(
                  report.isClean
                      ? Icons.verified_user_outlined
                      : Icons.warning_amber_rounded,
                  color: bannerColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    report.isClean
                        ? 'IN BAND — No allocation drift or regime breaches.'
                        : '${report.alerts.length} ALERT(S) — '
                            '${report.alerts.map((a) => a.message).join(' · ')}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: bannerColor,
                    ),
                  ),
                ),
                if (!report.isClean) ...[
                  const SizedBox(width: 10),
                  FilledButton.tonalIcon(
                    onPressed: () => _openLogThesis(report),
                    icon: const Icon(Icons.menu_book_outlined, size: 16),
                    label: const Text(
                      'Log Rebalance Check',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Current Live Weights (%)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final h in _target.holdings)
                  _slider(
                    '${h.ticker} (tgt ${h.weightPct.toStringAsFixed(0)}%)',
                    '${(_currentWeights[h.ticker.toUpperCase()] ?? 0).toStringAsFixed(1)}%',
                    (_currentWeights[h.ticker.toUpperCase()] ?? 0)
                        .clamp(0.0, 100.0),
                    0.0,
                    100.0,
                    (v) => _setLiveWeight(h.ticker.toUpperCase(), v),
                  ),
              ],
            ),
          ),
        ),
        AnalyticsTableCard(
          infoText:
              'Generates rebalance trades when live weight drifts beyond target bands. Buy-Only deploys new cash into underweight holdings to avoid taxable sells; Est. Tax estimates realized gain tax on SELL legs.',
          title:
              'Rebalance Trade Ticket (${_buyOnlyMode ? 'Buy-Only Cash Flow' : 'Full Buy/Sell'} · '
              '${_accountType.name.toUpperCase()}'
              '${report.totalEstimatedTaxDrag > 0 ? ' · Est. Tax \$${report.totalEstimatedTaxDrag.toStringAsFixed(0)}' : ''})',
          columns: const [
            DataColumn(label: Text('Ticker')),
            DataColumn(label: Text('Action')),
            DataColumn(label: Text('Current %'), numeric: true),
            DataColumn(label: Text('Target %'), numeric: true),
            DataColumn(label: Text('Drift %'), numeric: true),
            DataColumn(label: Text('Trade (\$)'), numeric: true),
            DataColumn(label: Text('Est. Tax (\$)'), numeric: true),
          ],
          rows: [
            for (final t in report.trades)
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      t.ticker,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  DataCell(
                    Text(
                      t.action,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: t.action == 'BUY'
                            ? AppColors.positive
                            : t.action == 'SELL'
                                ? AppColors.negative
                                : AppColors.textMuted,
                      ),
                    ),
                  ),
                  DataCell(Text('${t.currentPct.toStringAsFixed(1)}%')),
                  DataCell(Text('${t.targetPct.toStringAsFixed(1)}%')),
                  DataCell(
                    Text(
                      '${t.deltaPct >= 0 ? '+' : ''}${t.deltaPct.toStringAsFixed(1)}%',
                    ),
                  ),
                  DataCell(
                    Text(
                      '${t.dollarTrade >= 0 ? '+' : '-'}\$${t.dollarTrade.abs().toStringAsFixed(0)}',
                    ),
                  ),
                  DataCell(
                    Text(
                      '\$${t.estimatedTaxDrag.toStringAsFixed(0)}',
                      style: TextStyle(
                        color: t.estimatedTaxDrag > 0
                            ? AppColors.warning
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _slider(
    String label,
    String display,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) =>
      Row(
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(
              display,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
            ),
          ),
        ],
      );
}
