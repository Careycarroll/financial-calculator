import 'package:material_ui/material_ui.dart';

import '../engine/dynamic_withdrawal_engine.dart';
import '../services/compute_runner.dart';
import '../theme/app_theme.dart';
import 'studio_templates.dart';

/// Compares all 4 [DynamicWithdrawalStrategy] rules side by side with SSA-style
/// [MortalityTable] longevity-weighted survival probabilities (#277).
///
/// Caches the stage-1 [WithdrawalReturnPlan] and uses `O(1)`
/// [scaleWithdrawalResult] when only `initialBalance` changes.
class DynamicWithdrawalCard extends StatefulWidget {
  final double initialBalance;
  final double initialWithdrawalRate;
  final int horizonYears;
  final double meanRealReturn;
  final double annualVol;
  final bool useFatTails;
  final int startAge;
  final int simulations;
  final bool offloadCompute;
  final ValueChanged<List<WithdrawalStrategyResult>>? onResultsUpdated;

  const DynamicWithdrawalCard({
    super.key,
    required this.initialBalance,
    required this.initialWithdrawalRate,
    this.horizonYears = 30,
    required this.meanRealReturn,
    required this.annualVol,
    required this.useFatTails,
    this.startAge = 65,
    this.simulations = 1500,
    this.offloadCompute = true,
    this.onResultsUpdated,
  });

  @override
  State<DynamicWithdrawalCard> createState() => _DynamicWithdrawalCardState();
}

class _DynamicWithdrawalCardState extends State<DynamicWithdrawalCard> {
  final LatestRequestToken _token = LatestRequestToken();
  MortalityTable _table = MortalityTable.unisex;

  WithdrawalReturnPlan? _plan;
  String? _planKey;
  List<WithdrawalStrategyResult>? _results;
  String? _evalKey;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _recomputeIfNeeded();
  }

  @override
  void didUpdateWidget(covariant DynamicWithdrawalCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _recomputeIfNeeded();
  }

  @override
  void dispose() {
    _token.invalidate();
    super.dispose();
  }

  String _makePlanKey() =>
      '${widget.horizonYears}|${widget.simulations}|'
      '${widget.meanRealReturn.toStringAsFixed(5)}|'
      '${widget.annualVol.toStringAsFixed(5)}|${widget.useFatTails}';

  String _makeEvalKey(String planKey) =>
      '$planKey|${widget.initialWithdrawalRate.toStringAsFixed(5)}|'
      '${widget.startAge}|${_table.name}';

  String _fmtK(double v) {
    if (!v.isFinite) return '—';
    if (v.abs() >= 1e6) return '\$${(v / 1e6).toStringAsFixed(2)}M';
    return '\$${(v / 1000).toStringAsFixed(0)}k';
  }

  String _fmtPct(double v) {
    if (!v.isFinite) return '—';
    return '${(v * 100).toStringAsFixed(1)}%';
  }

  void _emitResults(List<WithdrawalStrategyResult> list) {
    widget.onResultsUpdated?.call(list);
  }

  Future<void> _recomputeIfNeeded() async {
    if (widget.initialBalance <= 0 || widget.initialWithdrawalRate <= 0) {
      _token.invalidate();
      if (mounted) {
        setState(() {
          _results = null;
          _error = 'Initial balance and withdrawal rate must be positive.';
          _loading = false;
        });
      }
      return;
    }

    final pKey = _makePlanKey();
    final eKey = _makeEvalKey(pKey);

    // O(1) exact scalar rescaling when only initialBalance changed.
    if (_plan != null &&
        _planKey == pKey &&
        _evalKey == eKey &&
        _results != null) {
      if ((_results!.first.initialBalance - widget.initialBalance).abs() > 1e-6) {
        final scaled = [
          for (final r in _results!)
            scaleWithdrawalResult(r, widget.initialBalance),
        ];
        _emitResults(scaled);
        if (mounted) setState(() => _results = scaled);
      }
      return;
    }

    // Reuse cached plan when only withdrawal rate, start age, or mortality changed.
    if (_plan != null && _planKey == pKey) {
      final cachedPlan = _plan!;
      final initBal = widget.initialBalance;
      final initWr = widget.initialWithdrawalRate;
      final startAge = widget.startAge;
      final table = _table;
      final ticket = _token.next();

      if (mounted) {
        setState(() {
          _loading = true;
          _error = null;
        });
      }
      try {
        final list = await runMaybeOffMainThread(
          () => compareWithdrawalStrategies(
            cachedPlan,
            initialBalance: initBal,
            initialWithdrawalRate: initWr,
            startAge: startAge,
            mortalityTable: table,
          ),
          shouldOffload: widget.offloadCompute && widget.simulations >= 1000,
        );
        if (!mounted || !_token.isLatest(ticket)) return;
        _evalKey = eKey;
        _emitResults(list);
        setState(() {
          _results = list;
          _loading = false;
        });
      } catch (e) {
        if (!mounted || !_token.isLatest(ticket)) return;
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
      return;
    }

    // Full stage-1 plan generation + stage-2 strategy comparison off-thread.
    final horizon = widget.horizonYears;
    final sims = widget.simulations;
    final meanReal = widget.meanRealReturn;
    final vol = widget.annualVol;
    final fatTails = widget.useFatTails;
    final initBal = widget.initialBalance;
    final initWr = widget.initialWithdrawalRate;
    final startAge = widget.startAge;
    final table = _table;
    final ticket = _token.next();

    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final (plan, list) = await runMaybeOffMainThread(
        () {
          final p = generateWithdrawalReturnPlan(
            horizonYears: horizon,
            simulations: sims,
            meanRealReturn: meanReal,
            volAnnual: vol,
            useFatTails: fatTails,
            fatTailDf: 6.0,
            seed: 42,
          );
          final res = compareWithdrawalStrategies(
            p,
            initialBalance: initBal,
            initialWithdrawalRate: initWr,
            startAge: startAge,
            mortalityTable: table,
          );
          return (p, res);
        },
        shouldOffload: widget.offloadCompute && sims >= 500,
      );
      if (!mounted || !_token.isLatest(ticket)) return;
      _plan = plan;
      _planKey = pKey;
      _evalKey = eKey;
      _emitResults(list);
      setState(() {
        _results = list;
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

  String _shortStrategyName(DynamicWithdrawalStrategy s) => switch (s) {
        DynamicWithdrawalStrategy.fixedReal => 'Fixed Real',
        DynamicWithdrawalStrategy.guytonKlinger => 'Guyton-Klinger',
        DynamicWithdrawalStrategy.vpw => 'VPW',
        DynamicWithdrawalStrategy.capeBased => 'CAPE-Based',
      };

  Color _survColor(double rate) => rate >= 0.90
      ? AppColors.positive
      : (rate >= 0.75 ? AppColors.warning : AppColors.negative);

  @override
  Widget build(BuildContext context) {
    final expLife = lifeExpectancyYears(widget.startAge, table: _table);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Flexible(
                      child: Text(
                        'Dynamic Withdrawal & Longevity Comparison',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const InfoBubbleIcon(
                      title: 'Dynamic Rules & Mortality-Weighted Survival',
                      message:
                          'Evaluates Fixed Real, Guyton-Klinger guardrails, Variable Percentage Withdrawal (VPW), '
                          'and CAPE-based rules across the exact same return paths. '
                          'Mortality-weighted survival estimates the probability the portfolio outlives the retiree(s) '
                          'using an SSA-style Gompertz-Makeham curve.',
                      size: 14,
                    ),
                  ],
                ),
                Text(
                  'Age ${widget.startAge} · E[remaining] ${expLife.toStringAsFixed(1)} yrs',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in MortalityTable.values)
                  ChoiceChip(
                    label: Text(
                      switch (t) {
                        MortalityTable.male => 'Male',
                        MortalityTable.female => 'Female',
                        MortalityTable.unisex => 'Unisex',
                        MortalityTable.jointLastSurvivor => 'Joint',
                      },
                    ),
                    selected: _table == t,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      if (_table == t) return;
                      setState(() => _table = t);
                      _recomputeIfNeeded();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (_error != null)
              Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: AppColors.negative),
              )
            else if (_loading && _results == null) ...[
              const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: 6),
              const Text(
                'Comparing 4 dynamic withdrawal rules...',
                style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ] else if (_results != null) ...[
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              _buildSurvivalBars(_results!),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 34,
                  dataRowMinHeight: 36,
                  dataRowMaxHeight: 48,
                  horizontalMargin: 10,
                  columnSpacing: 16,
                  columns: [
                    const DataColumn(label: Text('Strategy')),
                    DataColumn(
                      label: Text('${widget.horizonYears}Y Surv.'),
                      numeric: true,
                    ),
                    const DataColumn(label: Text('Longevity Surv.'), numeric: true),
                    const DataColumn(label: Text('P50 Spend/yr'), numeric: true),
                    const DataColumn(label: Text('Worst 5%'), numeric: true),
                    const DataColumn(label: Text('Spend Vol'), numeric: true),
                    const DataColumn(label: Text('End P5 / P50 / P95'), numeric: true),
                  ],
                  rows: [
                    for (final r in _results!)
                      DataRow(
                        cells: [
                          DataCell(
                            Text(
                              _shortStrategyName(r.strategy),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          DataCell(
                            Text(
                              _fmtPct(r.fixedHorizonSurvivalRate),
                              style: TextStyle(
                                color: _survColor(r.fixedHorizonSurvivalRate),
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              _fmtPct(r.mortalityWeightedSurvivalRate),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _survColor(r.mortalityWeightedSurvivalRate),
                              ),
                            ),
                          ),
                          DataCell(Text(_fmtK(r.p50AnnualSpend))),
                          DataCell(Text(_fmtK(r.worst5PctAnnualSpend))),
                          DataCell(Text(_fmtK(r.spendingVolatility))),
                          DataCell(
                            Text(
                              '${_fmtK(r.endingWealthP5)} / ${_fmtK(r.endingWealthP50)} / ${_fmtK(r.endingWealthP95)}',
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Init WR ${(widget.initialWithdrawalRate * 100).toStringAsFixed(2)}% · '
                '${widget.simulations} ${widget.useFatTails ? "Student-t" : "Normal"} paths · '
                'Basis: ${_table.label}',
                style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSurvivalBars(List<WithdrawalStrategyResult> results) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in results) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(
                      _shortStrategyName(r.strategy),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Fixed: ${_fmtPct(r.fixedHorizonSurvivalRate)} · '
                      'Longevity: ${_fmtPct(r.mortalityWeightedSurvivalRate)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    height: 7,
                    width: double.infinity,
                    color: AppColors.surfaceElevated,
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor:
                          r.mortalityWeightedSurvivalRate.clamp(0.0, 1.0),
                      child: Container(
                        color: _survColor(r.mortalityWeightedSurvivalRate),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
