import '../engine/adapters/balance_sheet_json_adapter.dart';
import '../engine/adapters/black_litterman_json_adapter.dart';
import '../engine/adapters/capm_json_adapter.dart';
import '../engine/adapters/dca_json_adapter.dart';
import '../engine/adapters/dynamic_withdrawal_json_adapter.dart';
import '../engine/adapters/factor_json_adapter.dart';
import '../engine/adapters/factor_xray_json_adapter.dart';
import '../engine/adapters/fixed_income_json_adapter.dart';
import '../engine/adapters/fx_decomposition_json_adapter.dart';
import '../engine/adapters/manager_performance_json_adapter.dart';
import '../engine/adapters/monte_carlo_json_adapter.dart';
import '../engine/adapters/options_stress_json_adapter.dart';
import '../engine/adapters/pca_json_adapter.dart';
import '../engine/adapters/portfolio_backtest_json_adapter.dart';
import '../engine/adapters/portfolio_optimizer_json_adapter.dart';
import '../engine/adapters/regime_switching_json_adapter.dart';
import '../engine/adapters/retirement_fire_json_adapter.dart';
import '../engine/adapters/roth_traditional_json_adapter.dart';
import '../engine/adapters/social_security_json_adapter.dart';
import '../engine/adapters/synthetic_benchmark_json_adapter.dart';
import '../engine/adapters/tactical_allocation_json_adapter.dart';
import '../engine/adapters/tail_risk_json_adapter.dart';
import '../engine/adapters/tax_location_json_adapter.dart';
import '../engine/adapters/tax_loss_harvesting_json_adapter.dart';
import '../engine/adapters/tax_phase2_json_adapter.dart';
import '../engine/adapters/tips_ladder_json_adapter.dart';
import '../engine/adapters/trading_friction_json_adapter.dart';
import '../engine/adapters/tvm_loan_json_adapter.dart';
import '../engine/adapters/valuation_json_adapter.dart';
import '../engine/capm_engine.dart';
import '../engine/factor_engine.dart';
import '../engine/pipeline_dag_engine.dart';
import '../models/assumption_auditor.dart';
import '../models/market_data_snapshot.dart';
import '../models/run_memo_exporter.dart';
import '../models/series_provenance.dart';
import '../models/tool_io_envelope.dart';
import 'factor_dataset_loader.dart';

/// Web- and desktop-safe pipeline executor delegating directly to
/// [PipelineDagEngine] and the 29 pure-Dart `*_json_adapter.dart` engines
/// (#244). Contains zero `dart:io` or SQLite imports.
class PipelineExecutionService {
  PipelineExecutionService({
    this.datasetOverride,
    this.externalFundResolver,
  });

  final FactorDataset? datasetOverride;

  /// Optional external series lookup (e.g. `market_db.loadMarketDbTicker` on
  /// desktop/mobile) so synced Market DB tickers work inside pipelines and
  /// BYOK tool calls while keeping this service Web-safe.
  final Future<FactorFund?> Function(String symbol, {String? asOfDate})?
      externalFundResolver;

  FactorDataset? _cachedDataset;

  Future<FactorDataset> _getDataset() async {
    if (datasetOverride != null) return datasetOverride!;
    _cachedDataset ??= await loadFactorDatasetFromAssets();
    return _cachedDataset!;
  }

  Future<PipelineRunResult> execute(
    Map<String, dynamic> recipe, {
    String? asOfDateOverride,
    int? seedOverride,
    bool? haltOnCriticalOverride,
  }) {
    final dag = PipelineDagEngine(
      executeEngine: ({
        required stepId,
        required tool,
        required inputs,
        required asOfDate,
        required seed,
      }) async {
        final env = await _runAdapter(
          tool: tool,
          inputs: inputs,
          asOfDate: asOfDate,
          seed: seed,
        );
        final audit = AssumptionAuditor.audit(env);
        final memo = RunMemoExporter.toMarkdown(env, auditReport: audit);
        return PipelineStepResult(
          id: stepId,
          tool: tool,
          runId: env.runId,
          payload: {
            'envelope': env.toJson(),
            'audit': audit.toJson(),
            'memoMarkdown': memo,
          },
          envelope: env,
          audit: audit,
          memoMarkdown: memo,
        );
      },
    );
    return dag.execute(
      recipe,
      asOfDateOverride: asOfDateOverride,
      seedOverride: seedOverride,
      haltOnCriticalOverride: haltOnCriticalOverride,
    );
  }

  Future<ToolIoEnvelope> _runAdapter({
    required String tool,
    required Map<String, dynamic> inputs,
    required String? asOfDate,
    required int? seed,
  }) async {
    final effectiveInputs = Map<String, dynamic>.from(inputs);
    final asOfYm = normalizeAsOfYm(asOfDate);
    final inlineFunds = _parseInlineSeries(effectiveInputs.remove('inlineSeries'));

    switch (tool) {
      case 'monte_carlo':
        return runMonteCarloFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            seed: seed ?? (effectiveInputs['seed'] as num?)?.toInt() ?? 42,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          ),
        );
      case 'balance_sheet':
        return runBalanceSheetFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'dynamic_withdrawal':
        return runDynamicWithdrawalFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            seed: seed ?? (effectiveInputs['seed'] as num?)?.toInt() ?? 42,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          ),
        );
      case 'fixed_income':
        return runFixedIncomeFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'fx_decomposition':
        return runFxDecompositionFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'options_stress':
        return runOptionsStressFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'regime_switching':
        return runRegimeSwitchingFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            seed: seed ?? (effectiveInputs['seed'] as num?)?.toInt() ?? 42,
            asOfDate: asOfYm,
            inputs: effectiveInputs,
          ),
        );
      case 'retirement_fire':
        return runRetirementFireFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'roth_traditional':
        return runRothTraditionalFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'social_security':
        return runSocialSecurityFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'tax_location':
        return runTaxLocationFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'tax_loss_harvesting':
        return runTaxLossHarvestingFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'tax_phase2':
        return runTaxPhase2FromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'tips_ladder':
        return runTipsLadderFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'trading_friction':
        return runTradingFrictionFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'tvm_loan':
        return runTvmLoanFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'valuation':
        return runValuationFromEnvelope(
          ToolIoEnvelope.now(tool: tool, asOfDate: asOfYm, inputs: effectiveInputs),
        );
      case 'dca':
      case 'portfolio_backtest':
      case 'black_litterman':
      case 'portfolio_optimizer':
      case 'capm':
      case 'factor_regression':
      case 'pca':
      case 'tactical_allocation':
      case 'manager_performance':
      case 'tail_risk':
      case 'synthetic_benchmark':
      case 'factor_xray':
        return _runSeriesTool(
          tool: tool,
          inputs: effectiveInputs,
          inlineFunds: inlineFunds,
          asOfYm: asOfYm,
          seed: seed,
        );
      default:
        throw FormatException('Unsupported pipeline engine tool "$tool".');
    }
  }

  Future<ToolIoEnvelope> _runSeriesTool({
    required String tool,
    required Map<String, dynamic> inputs,
    required Map<String, FactorFund> inlineFunds,
    required String? asOfYm,
    required int? seed,
  }) async {
    final ds = await _getDataset();
    final kindStr = (inputs['kind'] as String?) ??
        ((inputs['spec'] is Map) ? ((inputs['spec'] as Map)['kind'] as String?) : null);
    final synthNeedsUniverse =
        kindStr != 'inflationPlusSpread' && kindStr != 'riskFreePlusSpread';

    final requestedTickers = _extractTickers(inputs, ds);
    final resolved = <FactorFund>[];
    for (final t in requestedTickers) {
      final f = await _resolveFund(t, ds, inlineFunds, asOfYm);
      if (f != null) resolved.add(f);
    }
    if (resolved.isEmpty && (tool != 'synthetic_benchmark' || synthNeedsUniverse)) {
      throw FormatException(
        'No bundled/inline series found for ${requestedTickers.join(', ')}. '
        'Available bundled tickers: ${ds.preloadedFunds.map((f) => f.ticker).join(', ')}.',
      );
    }

    final effFactors = trimFactorSeriesAsOf(ds.factorSeries, asOfYm);
    final mkt = trimFactorFundAsOf(_mktProxy(ds.factorSeries), asOfYm);

    switch (tool) {
      case 'dca':
        return runDcaFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId(resolved, asOfYm: asOfYm),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          funds: resolved,
        );
      case 'portfolio_backtest':
        final benchSym = (inputs['benchmarkTicker'] as String?) ?? 'MKT';
        final bench =
            (await _resolveFund(benchSym, ds, inlineFunds, asOfYm)) ?? mkt;
        return runPortfolioBacktestFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId([...resolved, bench], asOfYm: asOfYm),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          holdings: resolved,
          benchmark: bench,
        );
      case 'black_litterman':
        if (resolved.length < 2) {
          throw const FormatException(
            'black_litterman requires at least 2 resolved tickers.',
          );
        }
        return runBlackLittermanFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId(resolved, asOfYm: asOfYm),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          funds: resolved,
        );
      case 'portfolio_optimizer':
        if (resolved.length < 2) {
          throw const FormatException(
            'portfolio_optimizer requires at least 2 resolved tickers.',
          );
        }
        final benchSym = inputs['benchmarkTicker'] as String?;
        final bench = benchSym == null
            ? null
            : await _resolveFund(benchSym, ds, inlineFunds, asOfYm);
        return runPortfolioOptimizerFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId([...resolved, ?bench], asOfYm: asOfYm),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          funds: resolved,
          benchmark: bench,
        );
      case 'capm':
        final focus = resolved.first;
        final benchSym = (inputs['benchmarkTicker'] as String?) ?? 'MKT';
        final bench =
            (await _resolveFund(benchSym, ds, inlineFunds, asOfYm)) ?? mkt;
        final pairs = alignFundAndBenchmark(
          focus.returns,
          bench.returns,
          maxMonths: (inputs['maxMonths'] as num?)?.toInt(),
        );
        final prov = buildFundsProvenanceSummary([focus, bench], asOfDate: asOfYm);
        final rawOut = runCapmFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId([focus, bench], asOfYm: asOfYm),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          pairs: pairs,
        );
        return ToolIoEnvelope.now(
          tool: rawOut.tool,
          dataSnapshotId: rawOut.dataSnapshotId,
          asOfDate: rawOut.asOfDate,
          provenance: prov,
          inputs: rawOut.inputs,
          outputs: rawOut.outputs,
          warnings: rawOut.warnings,
          errors: rawOut.errors,
        );
      case 'factor_regression':
        final focus = resolved.first;
        var aligned = alignFundWithFactors(focus.returns, effFactors);
        final maxMonths = (inputs['maxMonths'] as num?)?.toInt();
        if (maxMonths != null && aligned.length > maxMonths) {
          aligned = aligned.sublist(aligned.length - maxMonths);
        }
        inputs['factorKeys'] ??= const ['mkt_rf', 'smb', 'hml', 'rmw', 'cma'];
        final prov = buildFundsProvenanceSummary(
          [focus],
          factorSeries: effFactors,
          asOfDate: asOfYm,
        );
        final rawOut = runFactorRegressionFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId(
              [focus],
              factorSeries: effFactors,
              asOfYm: asOfYm,
            ),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          alignedData: aligned,
          definitions: ds.definitions,
        );
        return ToolIoEnvelope.now(
          tool: rawOut.tool,
          dataSnapshotId: rawOut.dataSnapshotId,
          asOfDate: rawOut.asOfDate,
          provenance: prov,
          inputs: rawOut.inputs,
          outputs: rawOut.outputs,
          warnings: rawOut.warnings,
          errors: rawOut.errors,
        );
      case 'pca':
        if (resolved.length < 2) {
          throw const FormatException('pca requires at least 2 resolved tickers.');
        }
        return runPcaFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId(resolved, asOfYm: asOfYm),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          funds: resolved,
        );
      case 'tactical_allocation':
        final safeSym = inputs['safeHavenTicker'] as String?;
        final benchSym = inputs['benchmarkTicker'] as String?;
        final safeHaven = safeSym == null
            ? null
            : await _resolveFund(safeSym, ds, inlineFunds, asOfYm);
        final bench = benchSym == null
            ? null
            : await _resolveFund(benchSym, ds, inlineFunds, asOfYm);
        return runTacticalAllocationFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId(
              [...resolved, ?safeHaven, ?bench],
              asOfYm: asOfYm,
            ),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          riskFunds: resolved,
          safeHavenFund: safeHaven,
          benchmark: bench,
        );
      case 'manager_performance':
        final manager = resolved.first;
        final benchSym = inputs['benchmarkTicker'] as String?;
        final bench = (benchSym == null
                ? null
                : await _resolveFund(benchSym, ds, inlineFunds, asOfYm)) ??
            (resolved.length >= 2 ? resolved[1] : mkt);
        return runManagerPerformanceFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId([manager, bench], asOfYm: asOfYm),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          manager: manager,
          benchmark: bench,
        );
      case 'tail_risk':
        return runTailRiskFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            seed: seed ?? (inputs['seed'] as num?)?.toInt() ?? 42,
            dataSnapshotId: _snapshotId(resolved, asOfYm: asOfYm),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          funds: resolved,
        );
      case 'synthetic_benchmark':
        return runSyntheticBenchmarkFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId(
              resolved,
              factorSeries: effFactors,
              asOfYm: asOfYm,
            ),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          universeFunds: resolved,
          factorSeries: effFactors,
        );
      case 'factor_xray':
        return runFactorXrayFromEnvelope(
          ToolIoEnvelope.now(
            tool: tool,
            dataSnapshotId: _snapshotId(
              resolved,
              factorSeries: effFactors,
              asOfYm: asOfYm,
            ),
            asOfDate: asOfYm,
            inputs: inputs,
          ),
          funds: resolved,
          factorSeries: effFactors,
          definitions: ds.definitions,
        );
      default:
        throw FormatException('Unsupported series tool "$tool".');
    }
  }

  Future<FactorFund?> _resolveFund(
    String rawSymbol,
    FactorDataset ds,
    Map<String, FactorFund> inlineFunds,
    String? asOfYm,
  ) async {
    final sym = rawSymbol.trim().toUpperCase();
    if (sym.isEmpty) return null;
    if (inlineFunds.containsKey(sym)) {
      return trimFactorFundAsOf(inlineFunds[sym]!, asOfYm);
    }
    if (sym == 'MKT') {
      return trimFactorFundAsOf(_mktProxy(ds.factorSeries), asOfYm);
    }
    if (externalFundResolver != null) {
      final external = await externalFundResolver!(sym, asOfDate: asOfYm);
      if (external != null) {
        return trimFactorFundAsOf(external, asOfYm);
      }
    }
    for (final f in ds.preloadedFunds) {
      if (f.ticker.toUpperCase() == sym) {
        return trimFactorFundAsOf(f, asOfYm);
      }
    }
    return null;
  }

  List<String> _extractTickers(Map<String, dynamic> inputs, FactorDataset ds) {
    final rawList = inputs['tickers'];
    if (rawList is List && rawList.isNotEmpty) {
      return [
        for (final t in rawList)
          if (t.toString().trim().isNotEmpty) t.toString().trim().toUpperCase(),
      ];
    }
    final single = inputs['ticker'] ?? inputs['focusTicker'];
    if (single is String && single.trim().isNotEmpty) {
      return [single.trim().toUpperCase()];
    }
    return [for (final f in ds.preloadedFunds.take(4)) f.ticker];
  }

  Map<String, FactorFund> _parseInlineSeries(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, FactorFund>{};
    for (final entry in raw.entries) {
      final sym = entry.key.toString().trim().toUpperCase();
      final list = entry.value;
      if (sym.isEmpty || list is! List) continue;
      final returns = <MonthlyReturnPoint>[];
      for (final item in list) {
        if (item is Map && item['date'] != null && item['ret'] is num) {
          returns.add(
            MonthlyReturnPoint(
              date: item['date'].toString(),
              ret: (item['ret'] as num).toDouble(),
            ),
          );
        }
      }
      if (returns.isEmpty) continue;
      returns.sort((a, b) => a.date.compareTo(b.date));
      out[sym] = FactorFund(
        ticker: sym,
        name: '$sym (Inline JSON)',
        returns: returns,
        provenance: SeriesProvenance(
          source: 'inline_json',
          adjustmentType: PriceAdjustmentType.unknown,
          firstDate: returns.first.date,
          lastDate: returns.last.date,
          observationCount: returns.length,
          vintageStatus: DataVintageStatus.unknown,
        ),
      );
    }
    return out;
  }

  FactorFund _mktProxy(List<FactorObservation> series) => FactorFund(
        ticker: 'MKT',
        name: 'Broad Market (FF Mkt-RF + RF)',
        returns: [
          for (final pt in series)
            MonthlyReturnPoint(date: pt.date, ret: pt.mktRf + pt.rf),
        ],
        provenance: SeriesProvenance(
          source: 'bundled_json',
          adjustmentType: PriceAdjustmentType.macroLevel,
          firstDate: series.isNotEmpty ? series.first.date : null,
          lastDate: series.isNotEmpty ? series.last.date : null,
          observationCount: series.length,
          vintageStatus: DataVintageStatus.frozenSnapshot,
          note: 'Derived from Fama-French MKT-RF + RF',
        ),
      );

  String? _snapshotId(
    List<FactorFund> funds, {
    List<FactorObservation>? factorSeries,
    String? asOfYm,
  }) {
    final series = <String, List<({String date, double value})>>{};
    var latest = '';
    for (final f in funds) {
      if (f.returns.isEmpty) continue;
      series[f.ticker.trim().toUpperCase()] = [
        for (final p in f.returns) (date: p.date, value: p.ret),
      ];
      for (final p in f.returns) {
        if (p.date.compareTo(latest) > 0) latest = p.date;
      }
    }
    if (factorSeries != null && factorSeries.isNotEmpty) {
      series['__FF_MKT_RF__'] = [
        for (final o in factorSeries) (date: o.date, value: o.mktRf),
      ];
      series['__FF_RF__'] = [
        for (final o in factorSeries) (date: o.date, value: o.rf),
      ];
      for (final o in factorSeries) {
        if (o.date.compareTo(latest) > 0) latest = o.date;
      }
    }
    if (series.isEmpty) return null;
    final anchor = asOfYm ?? latest;
    if (anchor.isEmpty) return null;
    final snap = MarketDataSnapshot.freeze(asOfDate: anchor, series: series);
    return snap.series.values.any((pts) => pts.isNotEmpty)
        ? snap.snapshotId
        : null;
  }
}
