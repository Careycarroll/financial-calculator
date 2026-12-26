import '../../models/tool_io_envelope.dart';
import '../factor_engine.dart';
import '../portfolio_backtest_engine.dart';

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

  final res = runPortfolioBacktest(
    holdings: holdings,
    weightsPct: weightsPct,
    benchmark: benchmark,
    initialBalance: initialBalance,
    monthlyContribution: (inp['monthlyContribution'] as num?)?.toDouble() ?? 0.0,
    rebalance: rebalance,
    reinvestDividends: (inp['reinvestDividends'] as bool?) ?? true,
    expenseRatioAnnual: (inp['expenseRatioAnnual'] as num?)?.toDouble() ?? 0.0,
    rebalanceCostBps: (inp['rebalanceCostBps'] as num?)?.toDouble() ?? 0.0,
    perTickerHalfSpreadBps: perTickerHalfSpreadBps,
    annualRf: (inp['annualRf'] as num?)?.toDouble() ?? 0.03,
    startYm: inp['startYm'] as String?,
    endYm: inp['endYm'] as String?,
    includeYtd: (inp['includeYtd'] as bool?) ?? true,
    maxMonths: (inp['maxMonths'] as num?)?.toInt(),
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

  return ToolIoEnvelope.now(
    tool: 'portfolio_backtest',
    dataSnapshotId: envelope.dataSnapshotId,
    inputs: inp,
    outputs: {
      'portfolio': statsJson(res.portfolioStats),
      'benchmark': statsJson(res.benchmarkStats),
      'benchmarkTicker': benchmark.ticker,
      'holdings': [for (final h in holdings) h.ticker],
      'months': res.months,
    },
    warnings: warnings,
  );
}
