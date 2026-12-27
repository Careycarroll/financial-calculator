import '../../models/series_provenance.dart';
import '../../models/tool_io_envelope.dart';
import '../../services/engine_result_cache.dart';
import '../../services/numeric_watchdog.dart';
import '../factor_engine.dart';
import '../portfolio_backtest_engine.dart';

/// Shared bounded LRU cache (max 16 entries) for deterministic portfolio
/// backtest runs (#309).
final EngineResultCache<ToolIoEnvelope> portfolioBacktestEnvelopeCache =
    EngineResultCache<ToolIoEnvelope>(maxEntries: 16);

/// Executes [runPortfolioBacktest] from a [ToolIoEnvelope] input payload and
/// returns a new [ToolIoEnvelope] populated with deterministic outputs.
///
/// The caller supplies resolved [holdings] and [benchmark].
ToolIoEnvelope runPortfolioBacktestFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> holdings,
  required FactorFund benchmark,
}) {
  if (envelope.tool != 'portfolio_backtest') {
    throw FormatException(
      'Expected tool "portfolio_backtest", got "${envelope.tool}".',
    );
  }
  if (holdings.isEmpty) {
    throw const FormatException(
      'No resolved holdings provided for portfolio_backtest run.',
    );
  }

  final inp = envelope.inputs;
  final warnings = <ToolWarning>[];

  final initialBalance = (inp['initialBalance'] as num?)?.toDouble() ?? 10000.0;
  if (initialBalance <= 0) {
    throw const FormatException('inputs.initialBalance must be > 0.');
  }

  final rawWeights = inp['weightsPct'];
  final weightsPct = rawWeights is Map
      ? rawWeights.map(
          (k, v) => MapEntry(k.toString().toUpperCase(), (v as num).toDouble()),
        )
      : {
          for (final h in holdings) h.ticker: 100.0 / holdings.length,
        };

  final rebalName =
      (inp['rebalance'] as String?) ?? RebalanceFrequency.annual.name;
  final rebalance = RebalanceFrequency.values.firstWhere(
    (r) => r.name == rebalName,
    orElse: () {
      warnings.add(
        ToolWarning(
          code: 'unknown_rebalance_fallback',
          message: 'Unknown rebalance "$rebalName"; falling back to annual.',
          field: 'rebalance',
        ),
      );
      return RebalanceFrequency.annual;
    },
  );

  final rawSpreads = inp['perTickerHalfSpreadBps'];
  Map<String, double>? perTickerHalfSpreadBps;
  if (rawSpreads is Map && rawSpreads.isNotEmpty) {
    final parsed = <String, double>{};
    for (final entry in rawSpreads.entries) {
      final rawVal = entry.value;
      if (rawVal is num && rawVal.isFinite && rawVal >= 0) {
        final sym = entry.key.toString().trim().toUpperCase();
        if (sym.isNotEmpty) parsed[sym] = rawVal.toDouble();
      }
    }
    if (parsed.isNotEmpty) perTickerHalfSpreadBps = parsed;
  }

  final asOfRaw = envelope.asOfDate ?? (inp['asOfDate'] as String?);
  final asOfYm = normalizeAsOfYm(asOfRaw);
  final effHoldings = trimFactorFundsAsOf(holdings, asOfYm);
  final effBenchmark = trimFactorFundAsOf(benchmark, asOfYm);
  final rawEndYm = inp['endYm'] as String?;
  final effectiveEndYm = (asOfYm != null &&
          (rawEndYm == null ||
              rawEndYm.isEmpty ||
              asOfYm.compareTo(rawEndYm) < 0))
      ? asOfYm
      : rawEndYm;
  final reinvestDividends = (inp['reinvestDividends'] as bool?) ?? true;
  final allEffFunds = [...effHoldings, effBenchmark];
  final cacheKey = EngineResultCache.fingerprint([
    ToolIoEnvelope.computeRunId(
      schemaVersion: envelope.schemaVersion,
      engineVersion: envelope.engineVersion,
      tool: 'portfolio_backtest',
      inputs: inp,
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
    ),
    for (final f in allEffFunds) ...[
      f.ticker,
      f.provenance?.source,
      f.provenance?.hasAdjustmentFallback,
      for (final p in f.returns) ...[p.date, p.ret],
    ],
  ]);

  return portfolioBacktestEnvelopeCache.getOrCompute(cacheKey, () {
    if (asOfYm != null) {
      warnings.add(
        ToolWarning(
          code: ToolWarningCodes.asOfCutoffApplied,
          message: 'Trimmed input observations to <= $asOfYm.',
          field: 'asOfDate',
        ),
      );
    }
    if (!reinvestDividends) {
      warnings.add(
        const ToolWarning(
          code: ToolWarningCodes.syntheticUnadjustedMode,
          message:
              'reinvestDividends=false subtracts synthetic estimated yield from adjusted returns rather than using true price-only series.',
          field: 'reinvestDividends',
        ),
      );
    }
    if (allEffFunds.any((f) => f.provenance?.hasAdjustmentFallback == true)) {
      warnings.add(
        const ToolWarning(
          code: ToolWarningCodes.adjustmentFallbackDetected,
          message:
              'One or more series contain rows that fell back from missing adj_close to close.',
          field: 'provenance',
        ),
      );
    }

    final res = runPortfolioBacktest(
      holdings: effHoldings,
      weightsPct: weightsPct,
      benchmark: effBenchmark,
      initialBalance: initialBalance,
      monthlyContribution: (inp['monthlyContribution'] as num?)?.toDouble() ?? 0.0,
      rebalance: rebalance,
      reinvestDividends: reinvestDividends,
      expenseRatioAnnual: (inp['expenseRatioAnnual'] as num?)?.toDouble() ?? 0.0,
      rebalanceCostBps: (inp['rebalanceCostBps'] as num?)?.toDouble() ?? 0.0,
      perTickerHalfSpreadBps: perTickerHalfSpreadBps,
      annualRf: (inp['annualRf'] as num?)?.toDouble() ?? 0.03,
      startYm: inp['startYm'] as String?,
      endYm: effectiveEndYm,
      includeYtd: (inp['includeYtd'] as bool?) ?? true,
      maxMonths: (inp['maxMonths'] as num?)?.toInt(),
    );

    final provenance = buildFundsProvenanceSummary(
      allEffFunds,
      asOfDate: asOfYm,
      effectiveAdjustmentOverride:
          reinvestDividends ? null : PriceAdjustmentType.syntheticUnadjusted,
    );

    Map<String, dynamic> statsJson(PortfolioSummaryStats s) => {
          'initialBalance': s.initialBalance,
          'finalBalance': s.finalBalance,
          'totalContributed': s.totalContributed,
          'cagr': s.cagr,
          'annualVolatility': s.annualVolatility,
          'sharpeRatio': s.sharpeRatio,
          'sortinoRatio': s.sortinoRatio,
          'maxDrawdown': s.maxDrawdown,
          'var95Monthly': s.var95Monthly,
          'cvar95Monthly': s.cvar95Monthly,
          'calmarRatio': s.calmarRatio,
          'bestYear': {'year': s.bestYear.year, 'ret': s.bestYear.ret},
          'worstYear': {'year': s.worstYear.year, 'ret': s.worstYear.ret},
        };

    final outEnv = ToolIoEnvelope.now(
      tool: 'portfolio_backtest',
      dataSnapshotId: envelope.dataSnapshotId,
      asOfDate: asOfYm,
      provenance: provenance,
      inputs: inp,
      outputs: {
        'portfolio': statsJson(res.portfolioStats),
        'benchmark': statsJson(res.benchmarkStats),
        'benchmarkTicker': effBenchmark.ticker,
        'holdings': [for (final h in effHoldings) h.ticker],
        'months': res.months,
      },
      warnings: warnings,
    );
    NumericWatchdog.scanOutputs(
      tool: outEnv.tool,
      runId: outEnv.runId,
      outputs: outEnv.outputs,
    );
    return outEnv;
  });
}
