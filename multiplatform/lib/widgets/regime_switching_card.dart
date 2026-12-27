import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/regime_switching_engine.dart';
import '../services/compute_runner.dart';
import '../theme/app_theme.dart';
import 'studio_templates.dart';

/// Maps arbitrary ETF ticker weights into 3 macro sleeves `(equity, bond, cash)`
/// so `StressLabScreen` presets drive the 4-regime Markov stress model (#279).
({double equity, double bond, double cash}) classifyMacroSleeves(
  Map<String, double> weights,
) {
  const cashTickers = {'SGOV', 'BIL', 'SHV', 'TBIL', 'USFR', 'VMFXX'};
  const bondTickers = {'TLT', 'IEF', 'SHY', 'BND', 'AGG', 'TIP', 'LQD', 'HYG', 'GOVT'};

  double eq = 0.0;
  double bd = 0.0;
  double cs = 0.0;
  double total = 0.0;

  for (final entry in weights.entries) {
    final w = entry.value;
    if (!w.isFinite || w <= 0) continue;
    final sym = entry.key.trim().toUpperCase();
    total += w;
    if (cashTickers.contains(sym)) {
      cs += w;
    } else if (bondTickers.contains(sym)) {
      bd += w;
    } else {
      eq += w;
    }
  }
  if (total <= 1e-9) {
    return (equity: 0.6, bond: 0.0, cash: 0.4);
  }
  return (equity: eq / total, bond: bd / total, cash: cs / total);
}

/// Interactive 4-regime Markov regime-switching stress card backed by
/// `regime_switching_engine.dart` (#279).
///
/// Caches the stage-1 [RegimeShockPlan] off-thread via `compute_runner.dart`
/// and uses [evaluateWeightsOnPlan] for fast weight changes and `O(1)`
/// [scaleRegimeStressResult] for balance changes.
class RegimeSwitchingCard extends StatefulWidget {
  final Map<String, double> presetWeights;
  final String presetName;
  final double initialBalance;
  final int simulations;
  final bool offloadCompute;

  const RegimeSwitchingCard({
    super.key,
    required this.presetWeights,
    this.presetName = 'Portfolio',
    this.initialBalance = 10000.0,
    this.simulations = 2000,
    this.offloadCompute = true,
  });

  @override
  State<RegimeSwitchingCard> createState() => _RegimeSwitchingCardState();
}

class _RegimeSwitchingCardState extends State<RegimeSwitchingCard> {
  final LatestRequestToken _token = LatestRequestToken();

  MacroRegime _initialRegime = MacroRegime.disinflation;
  int _horizonMonths = 120;
  bool _useFatTails = true;
  late double _balance;

  RegimeShockPlan? _plan;
  String? _planKey;
  RegimeStressResult? _result;
  String? _evalKey;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _balance = widget.initialBalance;
    _recomputeIfNeeded();
  }

  @override
  void didUpdateWidget(covariant RegimeSwitchingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _recomputeIfNeeded();
  }

  @override
  void dispose() {
    _token.invalidate();
    super.dispose();
  }

  String _makePlanKey() =>
      '$_horizonMonths|${widget.simulations}|${_initialRegime.name}|$_useFatTails';

  String _makeEvalKey(
    String planKey,
    ({double equity, double bond, double cash}) s,
  ) =>
      '$planKey|${s.equity.toStringAsFixed(4)}|'
      '${s.bond.toStringAsFixed(4)}|${s.cash.toStringAsFixed(4)}';

  Future<void> _recomputeIfNeeded() async {
    final sleeves = classifyMacroSleeves(widget.presetWeights);
    final pKey = _makePlanKey();
    final eKey = _makeEvalKey(pKey, sleeves);

    // O(1) exact rescaling when only balance changed.
    if (_plan != null &&
        _planKey == pKey &&
        _evalKey == eKey &&
        _result != null) {
      if ((_result!.initialBalance - _balance).abs() > 1e-6) {
        setState(() {
          _result = scaleRegimeStressResult(_result!, _balance);
        });
      }
      return;
    }

    // Fast Stage-2 weight re-evaluation on cached Markov shock plan.
    if (_plan != null && _planKey == pKey) {
      final plan = _plan!;
      final bal = _balance;
      final res = evaluateWeightsOnPlan(
        plan,
        equityWeight: sleeves.equity,
        bondWeight: sleeves.bond,
        cashWeight: sleeves.cash,
        initialBalance: bal,
      );
      _evalKey = eKey;
      if (mounted) {
        setState(() {
          _result = res;
          _error = null;
          _loading = false;
        });
      }
      return;
    }

    final horizon = _horizonMonths;
    final sims = widget.simulations;
    final initReg = _initialRegime;
    final fatTails = _useFatTails;
    final bal = _balance;
    final ticket = _token.next();

    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final (plan, res) = await runMaybeOffMainThread(
        () {
          final p = generateRegimeShockPlan(
            horizonMonths: horizon,
            simulations: sims,
            initialRegime: initReg,
            useFatTails: fatTails,
            seed: 42,
          );
          final r = evaluateWeightsOnPlan(
            p,
            equityWeight: sleeves.equity,
            bondWeight: sleeves.bond,
            cashWeight: sleeves.cash,
            initialBalance: bal,
          );
          return (p, r);
        },
        shouldOffload: widget.offloadCompute && sims >= 500,
      );
      if (!mounted || !_token.isLatest(ticket)) return;
      _plan = plan;
      _planKey = pKey;
      _evalKey = eKey;
      setState(() {
        _result = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || !_token.isLatest(ticket)) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Map<String, Object?> _buildInspectJson(RegimeStressResult r) {
    final plan = _plan;
    return {
      'preset': widget.presetName,
      'sleeves': {
        'equity': r.equityWeight,
        'bond': r.bondWeight,
        'cash': r.cashWeight,
      },
      'initialBalance': r.initialBalance,
      'horizonMonths': r.horizonMonths,
      'simulations': r.simulations,
      'initialRegime': r.initialRegime.name,
      'useFatTails': r.useFatTails,
      'transitionMatrix': plan?.transitionMatrix,
      'terminalPercentiles': {
        'p5': r.p5,
        'p50': r.p50,
        'p95': r.p95,
        'var95Return': r.var95TerminalReturn,
        'cvar95Return': r.cvar95TerminalReturn,
        'probLoss': r.probLoss,
        'maxDrawdownP50': r.maxDrawdownP50,
        'maxDrawdownP95': r.maxDrawdownP95,
      },
      'gaussianBaseline': {
        'meanAnnual': r.gaussianBaseline.meanAnnual,
        'volAnnual': r.gaussianBaseline.volAnnual,
        'terminalP5': r.gaussianBaseline.terminalP5,
        'terminalP50': r.gaussianBaseline.terminalP50,
        'terminalP95': r.gaussianBaseline.terminalP95,
        'var95Return': r.gaussianBaseline.var95TerminalReturn,
        'probLoss': r.gaussianBaseline.probLoss,
      },
      'regimeTailPenalty': r.regimeTailPenalty,
    };
  }

  Future<void> _showJsonDialog(RegimeStressResult r) async {
    final pretty = const JsonEncoder.withIndent('  ').convert(_buildInspectJson(r));
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161B22),
        title: const Text(
          'Regime-Switching Model JSON',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: SelectableText(
              pretty,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: pretty));
              Navigator.pop(ctx);
            },
            child: const Text('Copy JSON'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String _fmtUsd(double v) {
    if (!v.isFinite) return '—';
    if (v.abs() >= 1e6) return '\$${(v / 1e6).toStringAsFixed(2)}M';
    if (v.abs() >= 1e4) return '\$${(v / 1e3).toStringAsFixed(1)}k';
    return '\$${v.toStringAsFixed(0)}';
  }

  String _fmtPct(double v) {
    if (!v.isFinite) return '—';
    return '${(v * 100).toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final sleeves = classifyMacroSleeves(widget.presetWeights);
    final res = _result;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Flexible(
                    child: Text(
                      'Markov Regime-Switching Stress Test',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const InfoBubbleIcon(
                    title: '4-Regime Markov Chain + Student-t Shocks',
                    message:
                        'Simulates stochastic transitions across Disinflation, Zero-Rate Melt-Up, '
                        'Stagflation (positive stock/bond correlation), and Liquidity Crunch regimes. '
                        'Compares terminal P5/P50/P95 outcomes against a closed-form stationary Gaussian baseline.',
                    size: 14,
                  ),
                ],
              ),
              if (res != null)
                TextButton.icon(
                  onPressed: () => _showJsonDialog(res),
                  icon: const Icon(Icons.data_object, size: 14),
                  label: const Text('Inspect JSON', style: TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${widget.presetName} sleeve proxy: '
            '${(sleeves.equity * 100).round()}% Eq · '
            '${(sleeves.bond * 100).round()}% Bd · '
            '${(sleeves.cash * 100).round()}% Cash',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Start:',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
              for (final reg in MacroRegime.values)
                ChoiceChip(
                  label: Text(reg.label, style: const TextStyle(fontSize: 11)),
                  selected: _initialRegime == reg,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    if (_initialRegime == reg) return;
                    setState(() => _initialRegime = reg);
                    _recomputeIfNeeded();
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final h in [36, 60, 120])
                ChoiceChip(
                  label: Text('${h ~/ 12}Y', style: const TextStyle(fontSize: 11)),
                  selected: _horizonMonths == h,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    if (_horizonMonths == h) return;
                    setState(() => _horizonMonths = h);
                    _recomputeIfNeeded();
                  },
                ),
              const SizedBox(width: 6),
              for (final b in [10000.0, 100000.0, 1000000.0])
                ChoiceChip(
                  label: Text(_fmtUsd(b), style: const TextStyle(fontSize: 11)),
                  selected: (_balance - b).abs() < 1.0,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    if ((_balance - b).abs() < 1.0) return;
                    setState(() => _balance = b);
                    _recomputeIfNeeded();
                  },
                ),
              FilterChip(
                label: const Text('Student-t Tails', style: TextStyle(fontSize: 11)),
                selected: _useFatTails,
                visualDensity: VisualDensity.compact,
                onSelected: (v) {
                  setState(() => _useFatTails = v);
                  _recomputeIfNeeded();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(fontSize: 12, color: AppColors.negative),
            )
          else if (_loading && res == null) ...[
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 6),
            Text(
              'Simulating 4-regime Markov chain paths...',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
          ] else if (res != null) ...[
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            _buildSummaryPills(res),
            const SizedBox(height: 12),
            _buildBaselineTable(res),
            const SizedBox(height: 12),
            _buildOccupancyTable(res),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryPills(RegimeStressResult r) {
    final penalty = r.regimeTailPenalty;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _pill('Tail Penalty vs Gauss', '${penalty >= 0 ? "+" : ""}${_fmtPct(penalty)}',
            penalty > 0.01 ? AppColors.negative : AppColors.textPrimary),
        _pill('CVaR 95% Term', _fmtPct(r.cvar95TerminalReturn), AppColors.negative),
        _pill('Max DD (P50)', _fmtPct(r.maxDrawdownP50), AppColors.warning),
        _pill('Max DD (Worst 5%)', _fmtPct(r.maxDrawdownP95), AppColors.negative),
      ],
    );
  }

  Widget _pill(String label, String val, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1117),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
          Text(
            val,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildBaselineTable(RegimeStressResult r) {
    final base = r.gaussianBaseline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Regime-Switching vs. Stationary Gaussian Baseline',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.ink(0.72),
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 34,
            dataRowMinHeight: 34,
            dataRowMaxHeight: 44,
            horizontalMargin: 10,
            columnSpacing: 18,
            columns: const [
              DataColumn(label: Text('Metric')),
              DataColumn(label: Text('Regime-Switch'), numeric: true),
              DataColumn(label: Text('Gaussian'), numeric: true),
              DataColumn(label: Text('Diff'), numeric: true),
            ],
            rows: [
              _compRow('Terminal P5', _fmtUsd(r.p5), _fmtUsd(base.terminalP5),
                  _fmtUsd(r.p5 - base.terminalP5), r.p5 < base.terminalP5),
              _compRow('Terminal P50', _fmtUsd(r.p50), _fmtUsd(base.terminalP50),
                  _fmtUsd(r.p50 - base.terminalP50), r.p50 < base.terminalP50),
              _compRow('Terminal P95', _fmtUsd(r.p95), _fmtUsd(base.terminalP95),
                  _fmtUsd(r.p95 - base.terminalP95), false),
              _compRow(
                  'VaR 95% Return',
                  _fmtPct(r.var95TerminalReturn),
                  _fmtPct(base.var95TerminalReturn),
                  _fmtPct(r.var95TerminalReturn - base.var95TerminalReturn),
                  r.var95TerminalReturn < base.var95TerminalReturn),
              _compRow('Prob. of Loss', _fmtPct(r.probLoss), _fmtPct(base.probLoss),
                  _fmtPct(r.probLoss - base.probLoss), r.probLoss > base.probLoss),
            ],
          ),
        ),
      ],
    );
  }

  DataRow _compRow(
    String metric,
    String regimeVal,
    String gaussVal,
    String diffVal,
    bool worse,
  ) {
    return DataRow(
      cells: [
        DataCell(Text(metric)),
        DataCell(
          Text(
            regimeVal,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        DataCell(Text(gaussVal)),
        DataCell(
          Text(
            diffVal,
            style: TextStyle(color: worse ? AppColors.negative : AppColors.positive),
          ),
        ),
      ],
    );
  }

  Widget _buildOccupancyTable(RegimeStressResult r) {
    final paramsByRegime = {
      for (final p in (_plan?.regimes ?? defaultMacroRegimes())) p.regime: p,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '4-Regime Occupancy, Expected Duration & Dynamics',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.ink(0.72),
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 34,
            dataRowMinHeight: 34,
            dataRowMaxHeight: 44,
            horizontalMargin: 10,
            columnSpacing: 16,
            columns: const [
              DataColumn(label: Text('Regime')),
              DataColumn(label: Text('Stationary'), numeric: true),
              DataColumn(label: Text('Simulated'), numeric: true),
              DataColumn(label: Text('Exp. Dur (mo)'), numeric: true),
              DataColumn(label: Text('Port Mean'), numeric: true),
              DataColumn(label: Text('Port Vol'), numeric: true),
              DataColumn(label: Text('Eq-Bd Corr'), numeric: true),
              DataColumn(label: Text('df'), numeric: true),
            ],
            rows: [
              for (final s in r.regimeStats) ...[
                () {
                  final p = paramsByRegime[s.regime];
                  final dur = s.expectedDurationMonths.isFinite
                      ? '${s.expectedDurationMonths.toStringAsFixed(1)} mo'
                      : '∞';
                  return DataRow(
                    cells: [
                      DataCell(
                        Text(
                          s.regime.label,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      DataCell(Text(_fmtPct(s.stationaryShare))),
                      DataCell(Text(_fmtPct(s.simulatedShare))),
                      DataCell(Text(dur)),
                      DataCell(Text(_fmtPct(s.analyticMeanAnnual))),
                      DataCell(Text(_fmtPct(s.analyticVolAnnual))),
                      DataCell(
                        Text(
                          p == null ? '—' : p.equityBondCorr.toStringAsFixed(2),
                        ),
                      ),
                      DataCell(
                        Text(
                          !r.useFatTails || p == null
                              ? '∞'
                              : p.fatTailDf.toStringAsFixed(0),
                        ),
                      ),
                    ],
                  );
                }(),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
