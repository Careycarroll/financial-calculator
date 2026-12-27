import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../widgets/regime_switching_card.dart';
import '../../data/backtest_engine.dart';
import '../../data/market_db.dart';
import '../../../../theme/app_theme.dart';

class StressLabScreen extends StatefulWidget {
  final MarketDb db;
  const StressLabScreen({super.key, required this.db});

  @override
  State<StressLabScreen> createState() => _StressLabScreenState();
}

class _StressLabScreenState extends State<StressLabScreen> {
  static const _presets = <String, Map<String, double>>{
    '60/40 (SPY/SGOV)': {'SPY': 0.6, 'SGOV': 0.4},
    'Safe Havens': {'GLDM': 0.35, 'DBMF': 0.35, 'BIL': 0.30},
    'Growth Tilt': {'SMH': 0.35, 'IGV': 0.25, 'QUAL': 0.25, 'BIL': 0.15},
    'All-Weather': {'SPY': 0.30, 'GLDM': 0.20, 'DBMF': 0.20, 'EFA': 0.15, 'BIL': 0.15},
  };

  static const _ranges = <String, (String? start, String? end)>{
    'YTD': ('2026-01-01', null),
    '1Y': ('2025-12-21', null),
    '3Y': ('2023-12-21', null),
    '5Y': ('2021-12-21', null),
    '10Y': ('2016-12-21', null),
    'MAX': (null, null),
    'COVID 2020': ('2020-02-01', '2020-08-31'),
    '2022 Shock': ('2022-01-01', '2022-12-31'),
  };

  String _preset = '60/40 (SPY/SGOV)';
  String _strategy = 'rebal_annual'; // hold | rebal_annual | dca_monthly
  String _range = '5Y';
  double _monthlyDca = 500.0;
  bool _loading = true;
  BacktestResult? _result;
  int? _zoomStartIdx;
  int? _zoomEndIdx;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _loading = true);
    final (s, e) = _ranges[_range]!;
    final res = await BacktestEngine.run(
      db: widget.db,
      weights: _presets[_preset]!,
      strategy: _strategy,
      startDate: s,
      endDate: e,
      monthlyContribution: _monthlyDca,
    );
    if (!mounted) return;
    setState(() {
      _result = res;
      _zoomStartIdx = null;
      _zoomEndIdx = null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final weights = _presets[_preset]!;
    final weightsSummary = weights.entries
        .map((e) => '${e.key} ${(e.value * 100).round()}%')
        .join('  •  ');

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final name in _presets.keys)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(name, style: const TextStyle(fontSize: 12)),
                              selected: _preset == name,
                              onSelected: (_) {
                                _preset = name;
                                _run();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(weightsSummary, style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final s in [
                          ('hold', 'Buy & Hold'),
                          ('rebal_annual', 'Annual Rebal'),
                          ('dca_monthly', 'Monthly DCA (\$${_monthlyDca.round()})'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(s.$2, style: const TextStyle(fontSize: 11.5)),
                              selected: _strategy == s.$1,
                              onSelected: (_) {
                                _strategy = s.$1;
                                _run();
                              },
                            ),
                          ),
                        const SizedBox(width: 10),
                        for (final r in _ranges.keys)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(r, style: const TextStyle(fontSize: 11.5)),
                              selected: _range == r,
                              onSelected: (_) {
                                _range = r;
                                _run();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_strategy == 'dca_monthly') ...[
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          Text('Monthly DCA:',
                              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                          const SizedBox(width: 8),
                          for (final amt in [100.0, 250.0, 500.0, 1000.0, 2000.0])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text('\$${amt.round()}',
                                    style: const TextStyle(fontSize: 11)),
                                selected: _monthlyDca == amt,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) {
                                  _monthlyDca = amt;
                                  _run();
                                },
                              ),
                            ),
                          ActionChip(
                            label: const Text('Custom...',
                                style: TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                            onPressed: _editCustomDca,
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: LinearProgressIndicator()),
                    )
                  else if (_result == null)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text(
                          'Not enough overlapping price history for this preset & range.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  else ...[
                    _buildMetrics(_result!),
                    const SizedBox(height: 14),
                    _buildChart(_result!),
                  ],
                  const SizedBox(height: 14),
                  RegimeSwitchingCard(
                    presetWeights: weights,
                    presetName: _preset,
                    initialBalance: 10000.0,
                  ),
                ],
          ),
        ),
      ),
    );
  }

  Future<void> _editCustomDca() async {
    final ctrl = TextEditingController(text: _monthlyDca.round().toString());
    final parsed = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161B22),
        title: const Text('Custom Monthly DCA',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            prefixText: '\$ ',
            labelText: 'Amount per month',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (v) {
            final d = double.tryParse(v.replaceAll(',', '').trim());
            if (d != null && d > 0) Navigator.pop(ctx, d);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final d = double.tryParse(ctrl.text.replaceAll(',', '').trim());
              if (d != null && d > 0) Navigator.pop(ctx, d);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (parsed != null && parsed > 0) {
      setState(() => _monthlyDca = parsed);
      await _run();
    }
  }

  Widget _buildMetrics(BacktestResult r) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _stat('Final Value', '\$${r.finalValue.toStringAsFixed(0)}',
            sub: 'Contributed \$${r.totalContributed.toStringAsFixed(0)}',
            color: r.finalValue >= r.totalContributed ? const Color(0xFF3FB950) : const Color(0xFFF85149)),
        _stat('Total Return', '${r.totalReturnPct >= 0 ? "+" : ""}${r.totalReturnPct.toStringAsFixed(1)}%',
            color: r.totalReturnPct >= 0 ? const Color(0xFF3FB950) : const Color(0xFFF85149)),
        _stat('CAGR', '${r.cagrPct >= 0 ? "+" : ""}${r.cagrPct.toStringAsFixed(2)}%',
            color: r.cagrPct >= 0 ? const Color(0xFF3FB950) : const Color(0xFFF85149)),
        _stat('Max Drawdown', '${r.maxDrawdownPct.toStringAsFixed(2)}%',
            sub: '${r.maxDrawdownDurationDays} trading days',
            color: const Color(0xFFF85149)),
        _stat('Ann. Vol', '${r.annVolPct.toStringAsFixed(1)}%'),
        _stat('Sharpe', r.sharpe.toStringAsFixed(2),
            color: r.sharpe >= 1.0 ? const Color(0xFF3FB950) : (r.sharpe < 0 ? const Color(0xFFF85149) : AppColors.textPrimary)),
        _stat('Sortino', r.sortino.toStringAsFixed(2),
            color: r.sortino >= 1.2 ? const Color(0xFF3FB950) : (r.sortino < 0 ? const Color(0xFFF85149) : AppColors.textPrimary)),
        _stat('Calmar', r.calmar.toStringAsFixed(2)),
        if (r.beta != null)
          _stat('Beta vs SPY', r.beta!.toStringAsFixed(2),
              sub: r.alphaPct != null
                  ? 'Alpha ${r.alphaPct! >= 0 ? "+" : ""}${r.alphaPct!.toStringAsFixed(2)}%/yr'
                  : null),
        _stat('Est. Cost Drag', '\$${r.costDragUsd.toStringAsFixed(0)}',
            sub: '5 bps slippage'),
      ],
    );
  }

  Widget _stat(String label, String val, {Color? color, String? sub}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          Text(val, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color ?? AppColors.textPrimary)),
          if (sub != null) Text(sub, style: TextStyle(fontSize: 9.5, color: AppColors.textMuted)),
        ],
      ),
    );
  }

  Widget _buildChart(BacktestResult r) {
    final totalLen = r.dates.length;
    final int start = (_zoomStartIdx ?? 0).clamp(0, math.max(0, totalLen - 5)).toInt();
    final int end = (_zoomEndIdx ?? totalLen).clamp(start + 5, totalLen).toInt();
    final curLen = end - start;
    final isZoomed = start > 0 || end < totalLen;

    final pSpots = <FlSpot>[];
    final bSpots = <FlSpot>[];
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (int i = 0; i < curLen; i++) {
      final pv = r.portfolioValues[start + i];
      final bv = r.benchmarkValues[start + i];
      pSpots.add(FlSpot(i.toDouble(), pv));
      bSpots.add(FlSpot(i.toDouble(), bv));
      minY = math.min(minY, math.min(pv, bv));
      maxY = math.max(maxY, math.max(pv, bv));
    }
    final pad = (maxY - minY) * 0.06;
    minY -= pad == 0 ? 100 : pad;
    maxY += pad == 0 ? 100 : pad;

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
          Row(
            children: [
              const Text('Growth of \$10,000', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              if (isZoomed) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => setState(() {
                    _zoomStartIdx = null;
                    _zoomEndIdx = null;
                  }),
                  child: const Icon(Icons.zoom_out_map, size: 16, color: Color(0xFF56D4DD)),
                ),
              ],
              const Spacer(),
              const Text('Portfolio', style: TextStyle(fontSize: 11, color: Color(0xFF58A6FF), fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              const Text('SPY', style: TextStyle(fontSize: 11, color: Color(0xFFF0883E), fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: (MediaQuery.sizeOf(context).height * 0.50).clamp(320.0, 620.0),
            child: LayoutBuilder(
              builder: (context, chartBox) => Listener(
                behavior: HitTestBehavior.translucent,
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent && totalLen > 10) {
                    final zoomIn = event.scrollDelta.dy < 0;
                    final delta = math.max(1, (curLen * 0.06).round());
                    final newLen = (zoomIn ? curLen - delta : curLen + delta).clamp(10, totalLen);
                    if (newLen == curLen) return;
                    final w = chartBox.maxWidth <= 0 ? 1.0 : chartBox.maxWidth;
                    final anchor = (event.localPosition.dx / w).clamp(0.0, 1.0);
                    final diff = curLen - newLen;
                    final int newStart = (start + (diff * anchor).round()).clamp(0, totalLen - newLen).toInt();
                    setState(() {
                      if (newLen >= totalLen) {
                        _zoomStartIdx = null;
                        _zoomEndIdx = null;
                      } else {
                        _zoomStartIdx = newStart;
                        _zoomEndIdx = newStart + newLen;
                      }
                    });
                  }
                },
                onPointerPanZoomUpdate: (event) {
                  if (totalLen <= 10) return;
                  if ((event.scale - 1.0).abs() > 0.08) {
                    final dampedScale = 1.0 + (event.scale - 1.0) * 0.04;
                    final targetLen = (curLen / dampedScale).round().clamp(10, totalLen);
                    if (targetLen == curLen) return;
                    final w = chartBox.maxWidth <= 0 ? 1.0 : chartBox.maxWidth;
                    final anchor = (event.localPosition.dx / w).clamp(0.0, 1.0);
                    final diff = curLen - targetLen;
                    final int newStart = (start + (diff * anchor).round()).clamp(0, totalLen - targetLen).toInt();
                    setState(() {
                      if (targetLen >= totalLen) {
                        _zoomStartIdx = null;
                        _zoomEndIdx = null;
                      } else {
                        _zoomStartIdx = newStart;
                        _zoomEndIdx = newStart + targetLen;
                      }
                    });
                  } else if (event.panDelta.dx.abs() > 1.0 && curLen < totalLen) {
                    final shift = (-event.panDelta.dx / 6.0).round();
                    if (shift == 0) return;
                    final int newStart = (start + shift).clamp(0, totalLen - curLen).toInt();
                    if (newStart == start) return;
                    setState(() {
                      _zoomStartIdx = newStart;
                      _zoomEndIdx = newStart + curLen;
                    });
                  }
                },
                child: LineChart(
                  LineChartData(
                    minY: minY,
                    maxY: maxY,
                    gridData: const FlGridData(show: true, drawVerticalLine: false),
                    borderData: FlBorderData(show: true, border: Border.all(color: const Color(0xFF21262D))),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 24,
                          interval: math.max(1, (curLen / 5).ceilToDouble()),
                          getTitlesWidget: (v, meta) {
                            final idx = v.toInt();
                            if (idx < 0 || idx >= curLen) return const SizedBox.shrink();
                            final raw = r.dates[start + idx];
                            final label = curLen <= 180
                                ? raw.substring(5)
                                : curLen <= 760
                                    ? raw.substring(0, 7)
                                    : raw.substring(0, 4);
                            return SideTitleWidget(
                              meta: meta,
                              fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                              space: 4,
                              child: Text(label, style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                            );
                          },
                        ),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: pSpots,
                        isCurved: false,
                        color: const Color(0xFF58A6FF),
                        barWidth: 2.0,
                        dotData: const FlDotData(show: false),
                      ),
                      LineChartBarData(
                        spots: bSpots,
                        isCurved: false,
                        color: const Color(0xFFF0883E),
                        barWidth: 1.5,
                        dotData: const FlDotData(show: false),
                      ),
                    ],
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipColor: (_) => const Color(0xFF161B22).withValues(alpha: 0.94),
                        getTooltipItems: (spots) => [
                          for (int i = 0; i < spots.length; i++)
                            LineTooltipItem(
                              '${i == 0 ? "${r.dates[start + spots[i].spotIndex]}\n" : ""}${spots[i].barIndex == 0 ? "Port" : "SPY"}: \$${spots[i].y.toStringAsFixed(0)}',
                              TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: spots[i].bar.color ?? AppColors.textPrimary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
