import 'package:material_ui/material_ui.dart';

import '../engine/factor_engine.dart';
import '../engine/tactical_engine.dart';
import '../engine/trading_friction_engine.dart';
import '../engine/walk_forward_engine.dart';
import '../theme/app_theme.dart';
import 'factor_charts.dart';

/// Reusable memoized card for running strict zero-look-ahead rolling/expanding
/// out-of-sample walk-forward validation across optimizer objectives or
/// tactical rules (#301).
class WalkForwardValidatorCard extends StatefulWidget {
  final WalkForwardKind kind;
  final List<FactorFund> funds;
  final FactorFund? safeHavenFund;
  final FactorFund? benchmark;
  final double annualRf;
  final String? asOfDate;
  final TacticalMaType maType;
  final int lookbackMonths;
  final int topN;
  final double targetVolPct;

  const WalkForwardValidatorCard.optimizer({
    super.key,
    required this.funds,
    this.benchmark,
    required this.annualRf,
    this.asOfDate,
  })  : kind = WalkForwardKind.optimizer,
        safeHavenFund = null,
        maType = TacticalMaType.sma,
        lookbackMonths = 12,
        topN = 2,
        targetVolPct = 10.0;

  const WalkForwardValidatorCard.tactical({
    super.key,
    required this.funds,
    this.safeHavenFund,
    this.benchmark,
    required this.annualRf,
    this.asOfDate,
    this.maType = TacticalMaType.sma,
    this.lookbackMonths = 12,
    this.topN = 2,
    this.targetVolPct = 10.0,
  }) : kind = WalkForwardKind.tactical;

  @override
  State<WalkForwardValidatorCard> createState() =>
      _WalkForwardValidatorCardState();
}

class _WalkForwardValidatorCardState extends State<WalkForwardValidatorCard> {
  WalkForwardWindowMode _windowMode = WalkForwardWindowMode.rolling;
  int _trainMonths = 36;
  int _testMonths = 3;
  LiquidityTier _tier = LiquidityTier.largeEtfOrStock;

  String? _cacheKey;
  WalkForwardValidationResult? _cachedResult;
  String? _cachedError;

  static const _presetTiers = [
    LiquidityTier.ultraLiquidEtf,
    LiquidityTier.largeEtfOrStock,
    LiquidityTier.midCap,
    LiquidityTier.smallOrNicheEtf,
  ];

  static const _curveColors = [
    AppColors.positive,
    AppColors.accent,
    AppColors.purple,
    AppColors.warning,
  ];

  String _computeKey() {
    final fundKey = [
      for (final f in widget.funds)
        '${f.ticker}:${f.returns.length}:${f.returns.isEmpty ? '' : f.returns.last.date}',
    ].join('|');
    return '${widget.kind.name}|$fundKey|${widget.safeHavenFund?.ticker}|'
        '${widget.benchmark?.ticker}|${widget.annualRf}|${widget.asOfDate}|'
        '${widget.maType.name}|${widget.lookbackMonths}|${widget.topN}|'
        '${widget.targetVolPct}|${_windowMode.name}|$_trainMonths|$_testMonths|${_tier.name}';
  }

  void _ensureComputed() {
    final key = _computeKey();
    if (_cacheKey == key) return;
    _cacheKey = key;
    try {
      _cachedResult = widget.kind == WalkForwardKind.optimizer
          ? runOptimizerWalkForwardValidation(
              funds: widget.funds,
              benchmark: widget.benchmark,
              windowMode: _windowMode,
              trainMonths: _trainMonths,
              testMonths: _testMonths,
              annualRf: widget.annualRf,
              liquidityTier: _tier,
              asOfDate: widget.asOfDate,
            )
          : runTacticalWalkForwardValidation(
              riskFunds: widget.funds,
              safeHavenFund: widget.safeHavenFund,
              benchmark: widget.benchmark,
              maType: widget.maType,
              lookbackMonths: widget.lookbackMonths,
              topN: widget.topN,
              targetVolPct: widget.targetVolPct,
              windowMode: _windowMode,
              trainMonths: _trainMonths,
              testMonths: _testMonths,
              annualRf: widget.annualRf,
              liquidityTier: _tier,
              asOfDate: widget.asOfDate,
            );
      _cachedError = null;
    } catch (e) {
      _cachedResult = null;
      _cachedError = e.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureComputed();
    final res = _cachedResult;
    final err = _cachedError;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.kind == WalkForwardKind.optimizer
                          ? 'Out-of-Sample Walk-Forward Validator (Net of Friction)'
                          : 'Out-of-Sample Tactical Walk-Forward Validator (Lagged t-1)',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      widget.kind == WalkForwardKind.optimizer
                          ? 'Compares Max Sharpe, Risk Parity, HRP, and Min CVaR under Ledoit-Wolf vs. Sample covariance with zero look-ahead.'
                          : 'Evaluates all 6 timing rules strictly with t-1 lagged signals (zero same-month look-ahead) and drift-adjusted turnover costs.',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SegmentedButton<WalkForwardWindowMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: WalkForwardWindowMode.rolling,
                          label: Text('Rolling'),
                        ),
                        ButtonSegment(
                          value: WalkForwardWindowMode.expanding,
                          label: Text('Expanding'),
                        ),
                      ],
                      selected: {_windowMode},
                      onSelectionChanged: (s) =>
                          setState(() => _windowMode = s.first),
                    ),
                    _compactDropdown<int>(
                      label: 'Train',
                      value: _trainMonths,
                      items: const [24, 36, 60],
                      format: (v) => '${v}M',
                      onChanged: (v) => setState(() => _trainMonths = v),
                    ),
                    _compactDropdown<int>(
                      label: 'Hold',
                      value: _testMonths,
                      items: const [1, 3, 6, 12],
                      format: (v) => '${v}M',
                      onChanged: (v) => setState(() => _testMonths = v),
                    ),
                    _compactDropdown<LiquidityTier>(
                      label: 'Friction',
                      value: _tier,
                      items: _presetTiers,
                      format: (v) =>
                          '${v.label} (${v.defaultOneWayBps.toStringAsFixed(1)} bps)',
                      onChanged: (v) => setState(() => _tier = v),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (err != null)
              Text(err, style: const TextStyle(color: AppColors.negative, fontSize: 12))
            else if (res != null) ...[
              MultiSeriesLineChart(
                storageId: 'wf_validator_${widget.kind.name}',
                unitSuffix: '',
                height: 220,
                series: [
                  for (var i = 0; i < res.rows.take(3).length; i++)
                    OverlayLineSeries(
                      label:
                          '${res.rows[i].label} (${res.rows[i].estimatorLabel})',
                      color: _curveColors[i % _curveColors.length],
                      dates: res.dates,
                      values: res.rows[i].netOosGrowth,
                    ),
                  OverlayLineSeries(
                    label: widget.benchmark?.ticker ?? 'Equal Weight',
                    color: AppColors.textSecondary,
                    dates: res.dates,
                    values: res.benchmarkGrowth,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Candidate')),
                    DataColumn(label: Text('Est. / Mode')),
                    DataColumn(label: Text('IS Sharpe'), numeric: true),
                    DataColumn(label: Text('OOS Sharpe'), numeric: true),
                    DataColumn(label: Text('Sharpe Δ'), numeric: true),
                    DataColumn(label: Text('OOS CAGR'), numeric: true),
                    DataColumn(label: Text('Net CAGR'), numeric: true),
                    DataColumn(label: Text('Net Sharpe'), numeric: true),
                    DataColumn(label: Text('Net Max DD'), numeric: true),
                    DataColumn(label: Text('Ann. Turn.'), numeric: true),
                    DataColumn(label: Text('Cost Drag'), numeric: true),
                  ],
                  rows: [
                    for (final row in res.rows)
                      DataRow(
                        cells: [
                          DataCell(
                            Text(
                              row.label,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          DataCell(Text(row.estimatorLabel)),
                          DataCell(Text(row.inSampleSharpe.toStringAsFixed(2))),
                          DataCell(Text(row.oosSharpe.toStringAsFixed(2))),
                          DataCell(
                            Text(
                              '${row.sharpeDegradation >= 0 ? '+' : ''}${row.sharpeDegradation.toStringAsFixed(2)}',
                              style: TextStyle(
                                color: row.sharpeDegradation < -0.15
                                    ? AppColors.negative
                                    : (row.sharpeDegradation >= 0
                                        ? AppColors.positive
                                        : AppColors.textPrimary),
                              ),
                            ),
                          ),
                          DataCell(Text('${(row.oosCagr * 100).toStringAsFixed(2)}%')),
                          DataCell(Text('${(row.netOosCagr * 100).toStringAsFixed(2)}%')),
                          DataCell(
                            Text(
                              row.netOosSharpe.toStringAsFixed(2),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          DataCell(
                            Text(
                              '${(row.netOosMaxDd * 100).toStringAsFixed(1)}%',
                              style: const TextStyle(color: AppColors.negative),
                            ),
                          ),
                          DataCell(Text('${row.annualTurnoverPct.toStringAsFixed(0)}%')),
                          DataCell(
                            Text('${row.costDragBpsPerYear.toStringAsFixed(1)} bps'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Window: ${res.startDate} → ${res.endDate} · '
                '${res.rows.first.rebalanceCount} folds · '
                'One-way friction: ${res.oneWayCostBps.toStringAsFixed(1)} bps (${res.liquidityTier.label})',
                style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _compactDropdown<T>({
    required String label,
    required T value,
    required List<T> items,
    required String Function(T) format,
    required ValueChanged<T> onChanged,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
        DropdownButton<T>(
          value: value,
          isDense: true,
          underline: const SizedBox.shrink(),
          items: [
            for (final item in items)
              DropdownMenuItem<T>(
                value: item,
                child: Text(format(item), style: const TextStyle(fontSize: 11.5)),
              ),
          ],
          onChanged: (next) {
            if (next != null) onChanged(next);
          },
        ),
      ],
    );
  }
}
