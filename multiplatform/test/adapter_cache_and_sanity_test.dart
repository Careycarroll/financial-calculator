import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/engine/adapters/black_litterman_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/capm_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/dca_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/factor_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/portfolio_backtest_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/portfolio_optimizer_json_adapter.dart';
import 'package:financial_calculator/engine/capm_engine.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/models/cross_engine_sanity.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:flutter_test/flutter_test.dart';

FactorFund _fund(String ticker, double shift) => FactorFund(
      ticker: ticker,
      name: ticker,
      returns: [
        for (var i = 0; i < 24; i++)
          MonthlyReturnPoint(
            date:
                '${2023 + (i ~/ 12)}-${((i % 12) + 1).toString().padLeft(2, '0')}',
            ret: shift + ((i % 5) - 2) * 0.01,
          ),
      ],
    );

void main() {
  test('all 6 newly cached adapters record cache miss then hit and invalidate on series change (#309)', () {
    blackLittermanEnvelopeCache.clear();
    capmEnvelopeCache.clear();
    dcaEnvelopeCache.clear();
    factorEnvelopeCache.clear();
    portfolioBacktestEnvelopeCache.clear();
    portfolioOptimizerEnvelopeCache.clear();

    final a1 = _fund('AAA', 0.01);
    final a2 = _fund('AAA', 0.02); // Altered series must miss cache
    final b = _fund('BBB', 0.005);

    // 1. Black-Litterman
    final blEnv = ToolIoEnvelope.now(tool: 'black_litterman', inputs: const {});
    runBlackLittermanFromEnvelope(blEnv, funds: [a1, b]);
    runBlackLittermanFromEnvelope(blEnv, funds: [a1, b]);
    runBlackLittermanFromEnvelope(blEnv, funds: [a2, b]);
    expect(blackLittermanEnvelopeCache.misses, 2);
    expect(blackLittermanEnvelopeCache.hits, 1);

    // 2. CAPM
    final capmEnv = ToolIoEnvelope.now(tool: 'capm', inputs: const {});
    final pairs1 = [
      for (var i = 0; i < 24; i++)
        AlignedReturnPair(
          date: a1.returns[i].date,
          rFund: a1.returns[i].ret,
          rBench: b.returns[i].ret,
        ),
    ];
    final pairs2 = [
      for (var i = 0; i < 24; i++)
        AlignedReturnPair(
          date: a2.returns[i].date,
          rFund: a2.returns[i].ret,
          rBench: b.returns[i].ret,
        ),
    ];
    runCapmFromEnvelope(capmEnv, pairs: pairs1);
    runCapmFromEnvelope(capmEnv, pairs: pairs1);
    runCapmFromEnvelope(capmEnv, pairs: pairs2);
    expect(capmEnvelopeCache.misses, 2);
    expect(capmEnvelopeCache.hits, 1);

    // 3. DCA
    final dcaEnv = ToolIoEnvelope.now(
      tool: 'dca',
      inputs: const {'totalCapital': 10000, 'dcaMonths': 6},
    );
    runDcaFromEnvelope(dcaEnv, funds: [a1, b]);
    runDcaFromEnvelope(dcaEnv, funds: [a1, b]);
    runDcaFromEnvelope(dcaEnv, funds: [a2, b]);
    expect(dcaEnvelopeCache.misses, 2);
    expect(dcaEnvelopeCache.hits, 1);

    // 4. Factor Regression
    final facEnv = ToolIoEnvelope.now(
      tool: 'factor_regression',
      inputs: const {'factorKeys': ['mkt_rf']},
    );
    List<AlignedFactorPoint> makeAligned(FactorFund f) => [
          for (var i = 0; i < 24; i++)
            AlignedFactorPoint(
              date: f.returns[i].date,
              fundReturn: f.returns[i].ret,
              rf: 0.002,
              fundExcess: f.returns[i].ret - 0.002,
              factors: FactorObservation(
                date: f.returns[i].date,
                mktRf: b.returns[i].ret - 0.002,
                smb: 0,
                hml: 0,
                rmw: 0,
                cma: 0,
                mom: 0,
                rf: 0.002,
              ),
            ),
        ];
    runFactorRegressionFromEnvelope(facEnv, alignedData: makeAligned(a1));
    runFactorRegressionFromEnvelope(facEnv, alignedData: makeAligned(a1));
    runFactorRegressionFromEnvelope(facEnv, alignedData: makeAligned(a2));
    expect(factorEnvelopeCache.misses, 2);
    expect(factorEnvelopeCache.hits, 1);

    // 5. Portfolio Backtest
    final btEnv = ToolIoEnvelope.now(
      tool: 'portfolio_backtest',
      inputs: const {'initialBalance': 10000},
    );
    runPortfolioBacktestFromEnvelope(btEnv, holdings: [a1, b], benchmark: b);
    runPortfolioBacktestFromEnvelope(btEnv, holdings: [a1, b], benchmark: b);
    runPortfolioBacktestFromEnvelope(btEnv, holdings: [a2, b], benchmark: b);
    expect(portfolioBacktestEnvelopeCache.misses, 2);
    expect(portfolioBacktestEnvelopeCache.hits, 1);

    // 6. Portfolio Optimizer
    final optEnv = ToolIoEnvelope.now(
      tool: 'portfolio_optimizer',
      inputs: const {},
    );
    runPortfolioOptimizerFromEnvelope(optEnv, funds: [a1, b], benchmark: b);
    runPortfolioOptimizerFromEnvelope(optEnv, funds: [a1, b], benchmark: b);
    runPortfolioOptimizerFromEnvelope(optEnv, funds: [a2, b], benchmark: b);
    expect(portfolioOptimizerEnvelopeCache.misses, 2);
    expect(portfolioOptimizerEnvelopeCache.hits, 1);
  });

  test('CrossEngineSanity compares real nested CAPM vs Factor Regression & Backtest outputs (#282)', () {
    final capm = ToolIoEnvelope.now(
      tool: 'capm',
      dataSnapshotId: 'snap_same',
      inputs: const {},
      outputs: const {'beta': 1.02, 'annualizedAlpha': 0.015},
    );
    final factor = ToolIoEnvelope.now(
      tool: 'factor_regression',
      dataSnapshotId: 'snap_same',
      inputs: const {},
      outputs: const {
        'alphaAnnualized': 0.014,
        'loadings': [
          {'key': 'mkt_rf', 'beta': 1.15},
        ],
      },
    );
    final bt = ToolIoEnvelope.now(
      tool: 'portfolio_backtest',
      dataSnapshotId: 'snap_same',
      inputs: const {},
      outputs: const {
        'portfolio': {
          'cagr': 0.11,
          'annualVolatility': 0.16,
          'sharpeRatio': 0.50,
          'maxDrawdown': -0.22,
        },
      },
    );
    final dca = ToolIoEnvelope.now(
      tool: 'dca',
      dataSnapshotId: 'snap_same',
      inputs: const {},
      outputs: const {'lumpSumCagr': 0.111, 'lumpSumMaxDd': -0.221},
    );

    final report = CrossEngineSanity.compare([capm, factor, bt, dca]);
    expect(report.comparisonsRun, 4); // beta, alpha, annualReturn, maxDrawdown
    expect(report.passed, isFalse);
    expect(report.discrepancies.single.metric, 'beta');

    final cliReport = HeadlessToolRunner.sanityPayloads(
      rawEnvelopes: [capm.toJson(), factor.encodeCompactToken()],
    );
    expect(cliReport['comparisonsRun'], isA<int>());
  });
}
