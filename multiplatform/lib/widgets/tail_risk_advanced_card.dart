import 'package:material_ui/material_ui.dart';

import '../engine/tail_risk_engine.dart';
import '../services/compute_runner.dart';
import '../theme/app_theme.dart';
import 'studio_templates.dart';

class _TailRiskAsyncPayload {
  final BootstrapRiskResult iid;
  final BootstrapRiskResult block;
  final CopulaSimulationResult? gaussianCopula;
  final CopulaSimulationResult? studentTCopula;

  const _TailRiskAsyncPayload({
    required this.iid,
    required this.block,
    this.gaussianCopula,
    this.studentTCopula,
  });
}

/// Advanced tail-risk diagnostics backed by `tail_risk_engine.dart` (#281).
///
/// Renders sample moments (skew, excess kurtosis, volatility clustering),
/// Gaussian vs. Cornish-Fisher vs. historical VaR/CVaR (with an explicit warning
/// banner when `cfMonotonic == false`), IID vs. circular block bootstrap
/// resampling offloaded via `compute_runner.dart`, and Gaussian vs. Student-t
/// copula joint-crash metrics when 2+ assets are aligned.
class TailRiskAdvancedCard extends StatefulWidget {
  final String focusTicker;
  final List<double> focusReturns;
  final List<String> assetTickers;
  final List<List<double>> alignedAssetReturns;
  final List<double>? assetWeights;
  final int bootstrapIterations;
  final double initialConfidence;
  final bool offloadCompute;

  const TailRiskAdvancedCard({
    super.key,
    required this.focusTicker,
    required this.focusReturns,
    required this.assetTickers,
    required this.alignedAssetReturns,
    this.assetWeights,
    this.bootstrapIterations = 2000,
    this.initialConfidence = 0.95,
    this.offloadCompute = true,
  });

  @override
  State<TailRiskAdvancedCard> createState() => _TailRiskAdvancedCardState();
}

class _TailRiskAdvancedCardState extends State<TailRiskAdvancedCard> {
  final LatestRequestToken _token = LatestRequestToken();
  late double _confidence;
  String? _lastKey;
  _TailRiskAsyncPayload? _asyncPayload;
  bool _loading = false;
  String? _asyncError;

  @override
  void initState() {
    super.initState();
    _confidence = widget.initialConfidence;
    _scheduleCompute();
  }

  @override
  void didUpdateWidget(covariant TailRiskAdvancedCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextKey = _computeKey();
    if (nextKey != _lastKey) {
      _scheduleCompute();
    }
  }

  @override
  void dispose() {
    _token.invalidate();
    super.dispose();
  }

  String _seriesSignature(List<double> values) {
    if (values.isEmpty) return '0';
    final n = values.length;
    final first = values.first.toStringAsFixed(6);
    final mid = values[n ~/ 2].toStringAsFixed(6);
    final last = values.last.toStringAsFixed(6);
    double sum = 0.0;
    for (final v in values) {
      sum += v;
    }
    return '$n:$first:$mid:$last:${sum.toStringAsFixed(6)}';
  }

  List<double> _normalizedWeights(int count) {
    final supplied = widget.assetWeights;
    if (supplied != null && supplied.length == count) {
      double sum = 0.0;
      for (final w in supplied) {
        if (w.isFinite && w > 0) sum += w;
      }
      if (sum > 1e-9) {
        return [
          for (final w in supplied) (w.isFinite && w > 0 ? w / sum : 0.0),
        ];
      }
    }
    return List<double>.filled(count, 1.0 / count);
  }

  String _computeKey() {
    final assetSig = [
      for (int i = 0; i < widget.alignedAssetReturns.length; i++)
        '${i < widget.assetTickers.length ? widget.assetTickers[i] : i}=${_seriesSignature(widget.alignedAssetReturns[i])}',
    ].join(';');
    final wSig = widget.assetWeights
            ?.map((w) => w.toStringAsFixed(4))
            .join(',') ??
        'eq';
    return '${widget.focusTicker}|${_confidence.toStringAsFixed(3)}|'
        '${widget.bootstrapIterations}|${_seriesSignature(widget.focusReturns)}|'
        '$assetSig|$wSig';
  }

  Future<void> _scheduleCompute() async {
    final key = _computeKey();
    _lastKey = key;

    final focusReturns = List<double>.from(widget.focusReturns);
    if (focusReturns.length < 5) {
      _token.invalidate();
      if (mounted) {
        setState(() {
          _asyncPayload = null;
          _asyncError = null;
          _loading = false;
        });
      }
      return;
    }

    final assetCount = widget.alignedAssetReturns.length;
    final copulaEligible = assetCount >= 2 &&
        widget.alignedAssetReturns.every((s) => s.length >= 10) &&
        widget.alignedAssetReturns
            .every((s) => s.length == widget.alignedAssetReturns.first.length);
    final copulaMatrix = copulaEligible
        ? [for (final s in widget.alignedAssetReturns) List<double>.from(s)]
        : const <List<double>>[];
    final weights = copulaEligible ? _normalizedWeights(assetCount) : const <double>[];
    final conf = _confidence;
    final iterations = widget.bootstrapIterations;
    final ticket = _token.next();

    if (mounted) {
      setState(() {
        _loading = true;
        _asyncError = null;
      });
    }

    try {
      final result = await runMaybeOffMainThread(
        () {
          final iid = runIidBootstrap(
            focusReturns,
            iterations: iterations,
            confidence: conf,
          );
          final block = runCircularBlockBootstrap(
            focusReturns,
            iterations: iterations,
            confidence: conf,
          );
          CopulaSimulationResult? gaussCop;
          CopulaSimulationResult? tCop;
          if (copulaMatrix.length >= 2) {
            final copSims = iterations >= 2000 ? 2500 : iterations;
            gaussCop = simulateCopulaReturns(
              assetReturns: copulaMatrix,
              weights: weights,
              copulaType: CopulaType.gaussian,
              simulations: copSims,
              confidence: conf,
            );
            tCop = simulateCopulaReturns(
              assetReturns: copulaMatrix,
              weights: weights,
              copulaType: CopulaType.studentT,
              degreesOfFreedom: 4.0,
              simulations: copSims,
              confidence: conf,
            );
          }
          return _TailRiskAsyncPayload(
            iid: iid,
            block: block,
            gaussianCopula: gaussCop,
            studentTCopula: tCop,
          );
        },
        shouldOffload: widget.offloadCompute && iterations >= 500,
      );
      if (!mounted || !_token.isLatest(ticket)) return;
      setState(() {
        _asyncPayload = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || !_token.isLatest(ticket)) return;
      setState(() {
        _asyncError = e.toString();
        _loading = false;
      });
    }
  }

  String _fmtPct(double decimal) {
    if (!decimal.isFinite) return '—';
    return '${(decimal * 100).toStringAsFixed(2)}%';
  }

  String _fmtNum(double v, {int digits = 2}) {
    if (!v.isFinite) return '—';
    return v.toStringAsFixed(digits);
  }

  @override
  Widget build(BuildContext context) {
    CornishFisherResult? cf;
    String? cfErr;
    if (widget.focusReturns.length >= 5) {
      try {
        cf = computeCornishFisherVar(
          widget.focusReturns,
          confidence: _confidence,
        );
      } catch (e) {
        cfErr = e.toString();
      }
    }

    final confPct = (_confidence * 100).round();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Advanced Tail-Risk Diagnostics — ${widget.focusTicker}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const InfoBubbleIcon(
                      title: 'Cornish-Fisher, Block Bootstrap & Copulas',
                      message:
                          'Cornish-Fisher adjusts Gaussian VaR for observed skewness and excess kurtosis. '
                          'Circular block bootstrap preserves volatility clustering across consecutive months, '
                          'while the Student-t copula models joint lower-tail crash dependence across multiple assets.',
                      size: 14,
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final c in [0.95, 0.99])
                      ChoiceChip(
                        label: Text('${(c * 100).round()}%'),
                        selected: (_confidence - c).abs() < 1e-6,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          if ((_confidence - c).abs() < 1e-6) return;
                          setState(() => _confidence = c);
                          _scheduleCompute();
                        },
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (widget.focusReturns.length < 5)
              const Text(
                'Need at least 5 aligned monthly observations to compute advanced tail-risk diagnostics.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              )
            else if (cfErr != null)
              Text(
                cfErr,
                style: const TextStyle(fontSize: 12, color: AppColors.negative),
              )
            else if (cf != null) ...[
              _buildMomentsStrip(cf.moments),
              if (!cf.cfMonotonic) ...[
                const SizedBox(height: 10),
                _buildNonMonotonicBanner(cf),
              ],
              const SizedBox(height: 12),
              _buildCornishFisherTable(cf, confPct),
              const SizedBox(height: 12),
              if (_loading) ...[
                const LinearProgressIndicator(minHeight: 2),
                const SizedBox(height: 6),
                const Text(
                  'Running IID vs. circular block bootstrap and copula stress...',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              ] else if (_asyncError != null)
                Text(
                  'Bootstrap error: $_asyncError',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.negative),
                )
              else if (_asyncPayload != null) ...[
                _buildBootstrapTable(_asyncPayload!, confPct),
                if (_asyncPayload!.gaussianCopula != null &&
                    _asyncPayload!.studentTCopula != null) ...[
                  const SizedBox(height: 12),
                  _buildCopulaComparison(
                    _asyncPayload!.gaussianCopula!,
                    _asyncPayload!.studentTCopula!,
                    confPct,
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMomentsStrip(DistributionMoments m) {
    final skewColor = m.skewness < -0.3
        ? AppColors.negative
        : (m.skewness > 0.3 ? AppColors.positive : AppColors.textPrimary);
    final kurtColor = m.excessKurtosis > 1.5
        ? AppColors.negative
        : (m.excessKurtosis > 0.5 ? AppColors.warning : AppColors.textPrimary);
    final clustColor =
        m.lag1AbsAutocorr > 0.15 ? AppColors.warning : AppColors.textPrimary;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _metricPill('Obs', '${m.count}M', AppColors.textPrimary),
        _metricPill('Skewness', _fmtNum(m.skewness), skewColor),
        _metricPill('Excess Kurtosis', _fmtNum(m.excessKurtosis), kurtColor),
        _metricPill('Lag-1 Autocorr', _fmtNum(m.lag1Autocorr), AppColors.textPrimary),
        _metricPill('Vol Clustering |r|', _fmtNum(m.lag1AbsAutocorr), clustColor),
      ],
    );
  }

  Widget _metricPill(String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNonMonotonicBanner(CornishFisherResult cf) {
    return Container(
      key: const Key('cf_non_monotonic_warning'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.55)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.warning,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              cf.warning ??
                  'Cornish-Fisher expansion is non-monotonic for these moments; prefer historical or bootstrap CVaR.',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCornishFisherTable(CornishFisherResult cf, int confPct) {
    final penalty = cf.nonNormalTailPenalty;
    final penaltyColor = penalty > 0.002
        ? AppColors.negative
        : (penalty < -0.002 ? AppColors.positive : AppColors.textSecondary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Parametric vs. Historical Tail Risk ($confPct% Monthly)',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            Text(
              'CF Tail Penalty: ${penalty >= 0 ? "+" : ""}${_fmtPct(penalty)}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: penaltyColor,
              ),
            ),
          ],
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
            columns: [
              const DataColumn(label: Text('Estimator')),
              DataColumn(label: Text('VaR $confPct%'), numeric: true),
              DataColumn(label: Text('CVaR $confPct%'), numeric: true),
              const DataColumn(label: Text('Quantile / Note')),
            ],
            rows: [
              DataRow(
                cells: [
                  const DataCell(Text('Gaussian (Normal)')),
                  DataCell(Text(_fmtPct(cf.gaussianVar))),
                  DataCell(Text(_fmtPct(cf.gaussianCvar))),
                  DataCell(Text('z = ${_fmtNum(cf.gaussianZ)}')),
                ],
              ),
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      cf.cfMonotonic ? 'Cornish-Fisher' : 'Cornish-Fisher*',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: cf.cfMonotonic
                            ? AppColors.accent
                            : AppColors.warning,
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      _fmtPct(cf.cornishFisherVar),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: cf.cfMonotonic
                            ? AppColors.textPrimary
                            : AppColors.warning,
                      ),
                    ),
                  ),
                  const DataCell(Text('—')),
                  DataCell(
                    Text(
                      cf.cfMonotonic
                          ? 'z_CF = ${_fmtNum(cf.cornishFisherZ)}'
                          : 'Non-monotonic (z_CF = ${_fmtNum(cf.cornishFisherZ)})',
                    ),
                  ),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(
                    Text(
                      'Historical Empirical',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  DataCell(Text(_fmtPct(cf.historicalVar))),
                  DataCell(
                    Text(
                      _fmtPct(cf.historicalCvar),
                      style: const TextStyle(color: AppColors.negative),
                    ),
                  ),
                  DataCell(Text('${cf.moments.count} obs')),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBootstrapTable(_TailRiskAsyncPayload data, int confPct) {
    final iid = data.iid;
    final blk = data.block;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Bootstrap Resampling (${blk.iterations} paths · ${blk.horizonLength}M horizon · Block L=${blk.blockLength})',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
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
            columns: [
              const DataColumn(label: Text('Method')),
              DataColumn(label: Text('Period VaR $confPct%'), numeric: true),
              DataColumn(label: Text('Period CVaR $confPct%'), numeric: true),
              DataColumn(label: Text('Horizon VaR $confPct%'), numeric: true),
              DataColumn(label: Text('Horizon CVaR $confPct%'), numeric: true),
              const DataColumn(label: Text('Vol Clust. |r|'), numeric: true),
            ],
            rows: [
              DataRow(
                cells: [
                  const DataCell(Text('IID Bootstrap')),
                  DataCell(Text(_fmtPct(iid.periodVar))),
                  DataCell(Text(_fmtPct(iid.periodCvar))),
                  DataCell(Text(_fmtPct(iid.cumulativeVar))),
                  DataCell(Text(_fmtPct(iid.cumulativeCvar))),
                  DataCell(Text(_fmtNum(iid.meanLag1AbsAutocorr))),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(
                    Text(
                      'Circular Block',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                  DataCell(Text(_fmtPct(blk.periodVar))),
                  DataCell(
                    Text(
                      _fmtPct(blk.periodCvar),
                      style: const TextStyle(color: AppColors.negative),
                    ),
                  ),
                  DataCell(Text(_fmtPct(blk.cumulativeVar))),
                  DataCell(
                    Text(
                      _fmtPct(blk.cumulativeCvar),
                      style: const TextStyle(color: AppColors.negative),
                    ),
                  ),
                  DataCell(Text(_fmtNum(blk.meanLag1AbsAutocorr))),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCopulaComparison(
    CopulaSimulationResult gauss,
    CopulaSimulationResult studentT,
    int confPct,
  ) {
    final usingCustomWeights = widget.assetWeights != null &&
        widget.assetWeights!.length == gauss.assetCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Multivariate Copula Stress (${gauss.assetCount} assets · '
          '${usingCustomWeights ? "active weights" : "equal weights"} · '
          '${gauss.simulations} sims)',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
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
            columns: [
              const DataColumn(label: Text('Copula')),
              DataColumn(label: Text('Port VaR $confPct%'), numeric: true),
              DataColumn(label: Text('Port CVaR $confPct%'), numeric: true),
              const DataColumn(label: Text('Joint Tail 5%'), numeric: true),
              const DataColumn(label: Text('df'), numeric: true),
            ],
            rows: [
              DataRow(
                cells: [
                  const DataCell(Text('Gaussian')),
                  DataCell(Text(_fmtPct(gauss.portfolioVar))),
                  DataCell(Text(_fmtPct(gauss.portfolioCvar))),
                  DataCell(Text(_fmtPct(gauss.avgLowerTailCoExceedance5))),
                  const DataCell(Text('∞')),
                ],
              ),
              DataRow(
                cells: [
                  const DataCell(
                    Text(
                      'Student-t',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.purple,
                      ),
                    ),
                  ),
                  DataCell(Text(_fmtPct(studentT.portfolioVar))),
                  DataCell(
                    Text(
                      _fmtPct(studentT.portfolioCvar),
                      style: const TextStyle(color: AppColors.negative),
                    ),
                  ),
                  DataCell(
                    Text(
                      _fmtPct(studentT.avgLowerTailCoExceedance5),
                      style: const TextStyle(color: AppColors.warning),
                    ),
                  ),
                  DataCell(Text(_fmtNum(studentT.degreesOfFreedom, digits: 0))),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
