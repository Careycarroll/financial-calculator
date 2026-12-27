import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/fx_decomposition_engine.dart';
import '../theme/app_theme.dart';
import 'studio_templates.dart';

/// Compact reusable FX decomposition & hedged-vs-unhedged comparison card
/// mounted inside `PortfolioBacktestScreen` and `AssetAnalyticsScreen` (#299).
class FxDecompositionCard extends StatefulWidget {
  final String title;
  final List<({String date, double ret})> assetReturns;

  const FxDecompositionCard({
    super.key,
    this.title = 'Multi-Currency & FX-Hedged Decomposition',
    required this.assetReturns,
  });

  @override
  State<FxDecompositionCard> createState() => _FxDecompositionCardState();
}

class _FxDecompositionCardState extends State<FxDecompositionCard> {
  String _pairId = 'DEXUSEU';
  double _hedgeRatioPct = 100.0;
  double _domesticRatePct = 4.5;
  double _foreignRatePct = 2.5;
  bool _returnsAreUsd = true;
  bool _expanded = false;
  final TextEditingController _csvCtrl = TextEditingController();

  @override
  void dispose() {
    _csvCtrl.dispose();
    super.dispose();
  }

  List<({String date, double fxReturn})> _resolveFxReturns(
    FxQuoteConvention convention,
  ) {
    final raw = _csvCtrl.text.trim();
    if (raw.isNotEmpty) {
      final spots = parseFxSpotCsv(raw);
      final parsed = fxReturnsFromSpotSeries(spots, convention: convention);
      if (parsed.isNotEmpty) return parsed;
    }
    // Deterministic illustrative monthly FX move when no CSV/FRED spot is pasted.
    final out = <({String date, double fxReturn})>[];
    for (int i = 0; i < widget.assetReturns.length; i++) {
      final wave = 0.012 * math.sin(i * 0.45) - 0.002 * math.cos(i * 0.2);
      out.add((date: widget.assetReturns[i].date, fxReturn: wave));
    }
    return out;
  }

  String _fmtPct(double v) =>
      '${v >= 0 ? '+' : ''}${(v * 100.0).toStringAsFixed(2)}%';

  @override
  Widget build(BuildContext context) {
    final preset = findFxPreset(_pairId) ?? kFxSeriesPresets.first;
    final usingCustomCsv = _csvCtrl.text.trim().isNotEmpty;

    FxDecompositionResult? res;
    String? err;
    if (widget.assetReturns.length >= 2) {
      try {
        final fxRet = _resolveFxReturns(preset.convention);
        res = decomposeFxReturns(
          assetReturns: widget.assetReturns,
          fxReturns: fxRet,
          fredPairId: preset.fredId,
          convention: preset.convention,
          returnsAreUsd: _returnsAreUsd,
          hedgeRatio: _hedgeRatioPct / 100.0,
          domesticRatePct: _domesticRatePct,
          foreignRatePct: _foreignRatePct,
        );
      } catch (e) {
        err = e.toString();
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        usingCustomCsv
                            ? 'Using pasted FX spot CSV (${preset.convention.name})'
                            : 'Illustrative FX fallback — expand to paste FRED ${preset.fredId} CSV (date,spot)',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: Icon(_expanded ? Icons.expand_less : Icons.tune, size: 16),
                  label: Text(_expanded ? 'Hide' : 'Configure'),
                ),
              ],
            ),
            if (_expanded) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 210,
                    child: DropdownButtonFormField<String>(
                      initialValue: _pairId,
                      decoration: const InputDecoration(
                        labelText: 'FRED FX Pair',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final p in kFxSeriesPresets)
                          DropdownMenuItem(value: p.fredId, child: Text(p.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _pairId = v);
                      },
                    ),
                  ),
                  FilterChip(
                    label: Text(_returnsAreUsd ? 'Inputs: USD' : 'Inputs: Local'),
                    selected: _returnsAreUsd,
                    onSelected: (v) => setState(() => _returnsAreUsd = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ParameterSliderGroup(
                title: 'Hedge Ratio & Short-Rate Carry',
                items: [
                  ParameterSliderItem(
                    id: 'hedge',
                    label: 'FX Hedge Ratio',
                    value: _hedgeRatioPct,
                    min: 0,
                    max: 100,
                    divisions: 20,
                    formatValue: (v) => '${v.round()}%',
                  ),
                  ParameterSliderItem(
                    id: 'dom',
                    label: 'USD Rate',
                    value: _domesticRatePct,
                    min: 0,
                    max: 10,
                    divisions: 40,
                    formatValue: (v) => '${v.toStringAsFixed(2)}%',
                  ),
                  ParameterSliderItem(
                    id: 'for',
                    label: 'Foreign Rate',
                    value: _foreignRatePct,
                    min: -1,
                    max: 10,
                    divisions: 44,
                    formatValue: (v) => '${v.toStringAsFixed(2)}%',
                  ),
                ],
                onChanged: (id, val) => setState(() {
                  if (id == 'hedge') _hedgeRatioPct = val;
                  if (id == 'dom') _domesticRatePct = val;
                  if (id == 'for') _foreignRatePct = val;
                }),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _csvCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Optional FX Spot CSV (${preset.fredId}: YYYY-MM,spot)',
                  hintText: '2024-01,1.08\n2024-02,1.09',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
            const SizedBox(height: 10),
            if (err != null)
              Text(
                err,
                style: TextStyle(fontSize: 12, color: AppColors.warning),
              )
            else if (res != null)
              ScorecardGrid(
                metrics: [
                  ScorecardMetric(
                    title: 'USD Return (Unhedged)',
                    value: _fmtPct(res.cumulativeUsdReturn),
                    subtitle: 'Vol ${(res.annualizedUsdVol * 100).toStringAsFixed(1)}%',
                  ),
                  ScorecardMetric(
                    title: 'Local Return',
                    value: _fmtPct(res.cumulativeLocalReturn),
                    subtitle: 'FX: ${_fmtPct(res.cumulativeFxReturn)} · Cross: ${_fmtPct(res.cumulativeCrossTerm)}',
                    valueColor: AppColors.accent,
                  ),
                  ScorecardMetric(
                    title: 'Hedged (${(res.hedgeRatio * 100).round()}%)',
                    value: _fmtPct(res.cumulativeHedgedReturn),
                    subtitle: 'Vol ${(res.annualizedHedgedVol * 100).toStringAsFixed(1)}%',
                    valueColor: AppColors.positive,
                  ),
                  ScorecardMetric(
                    title: 'Vol Reduction',
                    value: '${res.hedgeVolatilityReductionPct.toStringAsFixed(1)}%',
                    subtitle: '${res.periods} overlapping months',
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
