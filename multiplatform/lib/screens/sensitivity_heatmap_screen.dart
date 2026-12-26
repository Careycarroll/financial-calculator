import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/monte_carlo_engine.dart';
import '../models/sensitivity_grid.dart';
import '../models/tool_io_envelope.dart';
import '../services/perf_timer.dart';
import '../theme/app_theme.dart';
import '../widgets/sensitivity_heatmap_card.dart';
import '../widgets/export_menu_button.dart';
import '../widgets/studio_templates.dart';
import '../widgets/tool_json_io_dialog.dart';

enum _HeatAxis {
  expectedReturn('Expected Return', 'expectedAnnualReturn', 0.015, 0.0, 0.25),
  volatility('Volatility', 'annualVolatility', 0.04, 0.02, 0.60),
  inflation('Inflation', 'fixedInflationRate', 0.01, 0.0, 0.12),
  horizon('Horizon (yrs)', 'horizonYears', 5.0, 5.0, 60.0);

  final String label;
  final String inputKey;
  final double stepSize;
  final double minBound;
  final double maxBound;

  const _HeatAxis(
    this.label,
    this.inputKey,
    this.stepSize,
    this.minBound,
    this.maxBound,
  );
}

enum _HeatMetric {
  medianFinalReal('Median Final (Real)', 'medianFinalReal'),
  successRatePct('Success Rate (%)', 'successRatePct'),
  p10FinalReal('P10 Downside (Real)', 'p10FinalReal');

  final String label;
  final String outputKey;

  const _HeatMetric(this.label, this.outputKey);
}

/// Interactive Sensitivity Heatmaps studio (#245) powered by the real seeded
/// `runMonteCarloFromEnvelope` engine.
class SensitivityHeatmapScreen extends StatefulWidget {
  const SensitivityHeatmapScreen({super.key});

  @override
  State<SensitivityHeatmapScreen> createState() =>
      _SensitivityHeatmapScreenState();
}

class _SensitivityHeatmapScreenState extends State<SensitivityHeatmapScreen> {
  _HeatAxis _xAxis = _HeatAxis.expectedReturn;
  _HeatAxis _yAxis = _HeatAxis.inflation;
  _HeatMetric _metric = _HeatMetric.medianFinalReal;

  double _initialBalance = 100000.0;
  double _baseReturn = 0.07;
  double _baseVol = 0.15;
  double _baseInflation = 0.025;
  int _baseHorizon = 30;
  int _seed = 42;
  String _model = 'parameterized';
  List<double> _histReturns = const [];

  SensitivityGrid? _cachedGrid;
  String? _cachedGridKey;
  int? _selRow;
  int? _selCol;
  String? _selSummary;
  String? _statusMessage;

  // Separate slider drag state from committed grid inputs so dragging stays 60fps.
  double _committedReturn = 0.07;
  double _committedVol = 0.15;
  double _committedInflation = 0.025;
  int _committedHorizon = 30;

  double _centerFor(_HeatAxis axis) => switch (axis) {
        _HeatAxis.expectedReturn => _committedReturn,
        _HeatAxis.volatility => _committedVol,
        _HeatAxis.inflation => _committedInflation,
        _HeatAxis.horizon => _committedHorizon.toDouble(),
      };

  String _formatAxis(_HeatAxis axis, double value) =>
      axis == _HeatAxis.horizon
          ? '${value.round()}y'
          : '${(value * 100).toStringAsFixed(1)}%';

  String _formatMetric(_HeatMetric metric, double value) {
    if (metric == _HeatMetric.successRatePct) {
      return '${value.toStringAsFixed(1)}%';
    }
    if (value.abs() >= 1000000) {
      return '\$${(value / 1000000).toStringAsFixed(2)}M';
    }
    if (value.abs() >= 1000) {
      return '\$${(value / 1000).toStringAsFixed(0)}k';
    }
    return '\$${value.toStringAsFixed(0)}';
  }

  Future<void> _importBaseDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Base Case from Monte Carlo'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          decoration: const InputDecoration(
            hintText: 'Paste z1:/j1: Token or ToolIoEnvelope JSON...',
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
    if (ok != true || !mounted) return;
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
      final inp = env.inputs;
      setState(() {
        _initialBalance =
            (inp['initialBalance'] as num?)?.toDouble() ?? _initialBalance;
        _baseReturn =
            (inp['expectedAnnualReturn'] as num?)?.toDouble() ?? _baseReturn;
        _baseVol = (inp['annualVolatility'] as num?)?.toDouble() ?? _baseVol;
        _baseInflation =
            (inp['fixedInflationRate'] as num?)?.toDouble() ?? _baseInflation;
        _baseHorizon = (inp['horizonYears'] as num?)?.toInt() ?? _baseHorizon;
        _committedReturn = _baseReturn;
        _committedVol = _baseVol;
        _committedInflation = _baseInflation;
        _committedHorizon = _baseHorizon;
        _cachedGrid = null;
        _seed = env.seed ?? _seed;
        _model = (inp['model'] as String?) ?? _model;
        _histReturns = (inp['historicalAnnualReturns'] as List?)
                ?.map((e) => (e as num).toDouble())
                .toList() ??
            const [];
        _selRow = null;
        _selCol = null;
        _selSummary = null;
        _statusMessage = 'Loaded Monte Carlo base ($_model).';
      });
    } catch (e) {
      setState(() => _statusMessage = 'Import failed: $e');
    }
  }

  // Stage 2 memoized cache: nominal Monte Carlo results keyed strictly by the
  // inputs that actually affect simulated paths (excludes initialBalance and
  // fixedInflationRate so those sliders only perform O(1) scaling/deflation).
  final Map<String, ({double medianNom, double p10Nom, double successRatePct})>
      _nominalCache = {};
  int? _nominalCacheSeed;
  int _nominalCacheHistLen = -1;

  SensitivityGrid _buildGrid() {
    final key =
        '${_xAxis.name}|${_yAxis.name}|${_metric.name}|$_initialBalance|'
        '$_committedReturn|$_committedVol|$_committedInflation|'
        '$_committedHorizon|$_seed|$_model|${_histReturns.length}';
    if (_cachedGrid != null && _cachedGridKey == key) {
      return _cachedGrid!;
    }

    if (_nominalCacheSeed != _seed ||
        _nominalCacheHistLen != _histReturns.length) {
      _nominalCache.clear();
      _nominalCacheSeed = _seed;
      _nominalCacheHistLen = _histReturns.length;
    }

    final xVals = SensitivityGrid.axisRange(
      center: _centerFor(_xAxis),
      stepSize: _xAxis.stepSize,
      steps: 5,
      min: _xAxis.minBound,
      max: _xAxis.maxBound,
    );
    final yVals = SensitivityGrid.axisRange(
      center: _centerFor(_yAxis),
      stepSize: _yAxis.stepSize,
      steps: 5,
      min: _yAxis.minBound,
      max: _yAxis.maxBound,
    );

    final threshold = _metric == _HeatMetric.successRatePct
        ? 80.0
        : _initialBalance;

    final mcModel = MonteCarloModel.values.firstWhere(
      (m) => m.name == _model,
      orElse: () => MonteCarloModel.parameterized,
    );

    _cachedGridKey = key;
    _cachedGrid = PerfTimer.measure(
      'SensitivityHeatmapScreen.buildGrid (5x5)',
      () => SensitivityGrid.compute(
        xLabel: _xAxis.label,
        yLabel: _yAxis.label,
        metricLabel: _metric.label,
        xValues: xVals,
        yValues: yVals,
        baselineX: _centerFor(_xAxis),
        baselineY: _centerFor(_yAxis),
        threshold: threshold,
        evaluate: (x, y) {
          var ret = _committedReturn;
          var vol = _committedVol;
          var infl = _committedInflation;
          var horizon = _committedHorizon;

          void applyAxis(_HeatAxis axis, double v) {
            switch (axis) {
              case _HeatAxis.expectedReturn:
                ret = v;
              case _HeatAxis.volatility:
                vol = v;
              case _HeatAxis.inflation:
                infl = v;
              case _HeatAxis.horizon:
                horizon = v.round();
            }
          }

          applyAxis(_xAxis, x);
          applyAxis(_yAxis, y);

          // Exact closed-form lognormal shortcut for parameterized wealth
          // metrics (no cashflows / glide path): O(1), zero sampling noise.
          if (mcModel == MonteCarloModel.parameterized &&
              _metric != _HeatMetric.successRatePct) {
            final drift = (ret - 0.5 * vol * vol) * horizon;
            final medianNom = _initialBalance * math.exp(drift);
            final deflator = math.pow(1.0 + infl, horizon).toDouble();
            final medianReal = medianNom / deflator;
            if (_metric == _HeatMetric.medianFinalReal) return medianReal;
            // P10 = -1.2815515655 sigma from median in log space.
            return medianReal * math.exp(-1.2815515655 * vol * math.sqrt(horizon));
          }

          // Staged/memoized path for blockBootstrap or successRatePct:
          // call runMonteCarloSimulation directly with unit balance, zero
          // inflation, and computeSwrTargets: false (skips SWR binary search,
          // envelope hashing, and 16-entry LRU cache thrashing).
          final stageKey =
              '${mcModel.name}|$horizon|${ret.toStringAsFixed(6)}|${vol.toStringAsFixed(6)}';
          final stage = _nominalCache.putIfAbsent(stageKey, () {
            final sim = runMonteCarloSimulation(
              initialBalance: 1.0,
              horizonYears: horizon,
              numSimulations: 60,
              model: mcModel,
              historicalAnnualReturns: _histReturns,
              expectedAnnualReturn: ret,
              annualVolatility: vol,
              useGlidePath: false,
              useHistoricalInflation: false,
              fixedInflationRate: 0.0,
              computeSwrTargets: false,
              seed: _seed,
            );
            return (
              medianNom: sim.medianFinalNominal,
              p10Nom: sim.p10FinalReal,
              successRatePct: sim.successRatePct,
            );
          });

          if (_metric == _HeatMetric.successRatePct) {
            return stage.successRatePct;
          }
          final deflator = math.pow(1.0 + infl, horizon).toDouble();
          final scale = _initialBalance / deflator;
          return _metric == _HeatMetric.medianFinalReal
              ? stage.medianNom * scale
              : stage.p10Nom * scale;
        },
      ),
    );
    return _cachedGrid!;
  }

  @override
  Widget build(BuildContext context) {
    final grid = _buildGrid();

    return StudioScaffold(
      guideId: 'sensitivity_heatmap',
      title: 'Sensitivity Heatmaps',
      subtitle: 'Interactive 2D Monte Carlo grids with live center assumption sliders',
      jsonIoButton: ToolJsonIoButton(
          toolId: 'monte_carlo',
          buildExportEnvelope: () => ToolIoEnvelope.now(
            tool: 'monte_carlo',
            seed: _seed,
            inputs: {
              'initialBalance': _initialBalance,
              'horizonYears': _committedHorizon,
              'numSimulations': 60,
              'model': _model,
              'expectedAnnualReturn': _committedReturn,
              'annualVolatility': _committedVol,
              'fixedInflationRate': _committedInflation,
              if (_histReturns.isNotEmpty)
                'historicalAnnualReturns': _histReturns,
            },
          ),
          onImportEnvelope: (env) {
            final inp = env.inputs;
            setState(() {
              _initialBalance =
                  (inp['initialBalance'] as num?)?.toDouble() ?? _initialBalance;
              _baseReturn =
                  (inp['expectedAnnualReturn'] as num?)?.toDouble() ?? _baseReturn;
              _baseVol =
                  (inp['annualVolatility'] as num?)?.toDouble() ?? _baseVol;
              _baseInflation =
                  (inp['fixedInflationRate'] as num?)?.toDouble() ?? _baseInflation;
              _baseHorizon =
                  (inp['horizonYears'] as num?)?.toInt() ?? _baseHorizon;
              _committedReturn = _baseReturn;
              _committedVol = _baseVol;
              _committedInflation = _baseInflation;
              _committedHorizon = _baseHorizon;
              _seed = env.seed ?? _seed;
              _model = (inp['model'] as String?) ?? _model;
              _histReturns = (inp['historicalAnnualReturns'] as List?)
                      ?.map((e) => (e as num).toDouble())
                      .toList() ??
                  const [];
              _cachedGrid = null;
              _statusMessage = 'Loaded base from JSON I/O ($_model).';
            });
          },
        ),
      exportButton: ExportMenuButton(
        buildPayload: () => ExportPayload(
          baseFileName: 'sensitivity_heatmap',
          csvHeaders: const ['Parameter', 'Value'],
          csvRows: [
            ['Initial Balance', _initialBalance.toStringAsFixed(0)],
            ['Return', _committedReturn.toStringAsFixed(4)],
            ['Volatility', _committedVol.toStringAsFixed(4)],
            ['Inflation', _committedInflation.toStringAsFixed(4)],
            ['Horizon Years', '$_committedHorizon'],
            ['Model', _model],
          ],
          jsonPayload: {
            'model': _model,
            'seed': _seed,
            'initialBalance': _initialBalance,
            'expectedAnnualReturn': _committedReturn,
            'annualVolatility': _committedVol,
            'fixedInflationRate': _committedInflation,
            'horizonYears': _committedHorizon,
          },
        ),
      ),
      sections: [
        Row(
          children: [
            const Expanded(
              child: SizedBox.shrink(),
            ),
            ActionChip(
              avatar: const Icon(Icons.input, size: 15),
              label: const Text('Import Base'),
              tooltip: 'Paste a Monte Carlo Token or JSON as the center point',
              onPressed: _importBaseDialog,
            ),
          ],
        ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              _statusMessage!,
              style: const TextStyle(fontSize: 11.5, color: AppColors.accent),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _axisDropdown('X Axis', _xAxis, (v) {
                if (v != null && v != _yAxis) setState(() => _xAxis = v);
              }),
              _axisDropdown('Y Axis', _yAxis, (v) {
                if (v != null && v != _xAxis) setState(() => _yAxis = v);
              }),
              DropdownButton<_HeatMetric>(
                value: _metric,
                onChanged: (v) {
                  if (v != null) setState(() => _metric = v);
                },
                items: [
                  for (final m in _HeatMetric.values)
                    DropdownMenuItem(value: m, child: Text(m.label)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          SensitivityHeatmapCard(
            grid: grid,
            selectedRow: _selRow,
            selectedCol: _selCol,
            formatX: (x) => _formatAxis(_xAxis, x),
            formatY: (y) => _formatAxis(_yAxis, y),
            formatValue: (v) => _formatMetric(_metric, v),
            onCellTap: (r, c, x, y, v) => setState(() {
              _selRow = r;
              _selCol = c;
              _selSummary =
                  '${_xAxis.label}: ${_formatAxis(_xAxis, x)} · '
                  '${_yAxis.label}: ${_formatAxis(_yAxis, y)}  →  '
                  '${_metric.label}: ${_formatMetric(_metric, v)}';
            }),
          ),
          if (_selSummary != null) ...[
            const SizedBox(height: 8),
            Text(
              'Selected: $_selSummary',
              style: const TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: AppColors.accent,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Center Assumptions (Live Sliders)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      InfoBubbleIcon(
                        title: '2D Sensitivity Heatmap',
                        message:
                            'Sweeps two assumptions simultaneously around these center sliders while holding all other inputs fixed. Look for wide green stability plateaus rather than narrow optimal edges.',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _sliderRow(
                    'Expected Return',
                    '${(_baseReturn * 100).toStringAsFixed(1)}%',
                    _baseReturn.clamp(0.0, 0.20),
                    0.0,
                    0.20,
                    (v) => setState(() => _baseReturn = v),
                    (v) => setState(() => _committedReturn = v),
                  ),
                  _sliderRow(
                    'Annual Volatility',
                    '${(_baseVol * 100).toStringAsFixed(1)}%',
                    _baseVol.clamp(0.02, 0.45),
                    0.02,
                    0.45,
                    (v) => setState(() => _baseVol = v),
                    (v) => setState(() => _committedVol = v),
                  ),
                  _sliderRow(
                    'Inflation Rate',
                    '${(_baseInflation * 100).toStringAsFixed(1)}%',
                    _baseInflation.clamp(0.0, 0.10),
                    0.0,
                    0.10,
                    (v) => setState(() => _baseInflation = v),
                    (v) => setState(() => _committedInflation = v),
                  ),
                  _sliderRow(
                    'Horizon',
                    '$_baseHorizon yrs',
                    _baseHorizon.toDouble().clamp(5, 50),
                    5,
                    50,
                    (v) => setState(() => _baseHorizon = v.round()),
                    (v) => setState(() => _committedHorizon = v.round()),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _axisDropdown(
    String prefix,
    _HeatAxis value,
    ValueChanged<_HeatAxis?> onChanged,
  ) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$prefix: ',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          DropdownButton<_HeatAxis>(
            value: value,
            onChanged: onChanged,
            items: [
              for (final a in _HeatAxis.values)
                DropdownMenuItem(value: a, child: Text(a.label)),
            ],
          ),
        ],
      );

  Widget _sliderRow(
    String label,
    String display,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
    ValueChanged<double> onChangeEnd,
  ) =>
      Row(
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: 40,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(
              display,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
        ],
      );
}
