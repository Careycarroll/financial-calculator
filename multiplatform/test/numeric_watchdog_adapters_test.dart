import 'dart:io';

import 'package:financial_calculator/engine/adapters/balance_sheet_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/black_litterman_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/capm_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/dca_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/dynamic_withdrawal_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/factor_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/factor_xray_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/fixed_income_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/fx_decomposition_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/manager_performance_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/options_stress_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/pca_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/portfolio_backtest_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/portfolio_optimizer_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/regime_switching_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/retirement_fire_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/roth_traditional_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/social_security_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/synthetic_benchmark_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tactical_allocation_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tail_risk_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tax_location_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tax_loss_harvesting_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tax_phase2_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tips_ladder_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/trading_friction_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/tvm_loan_json_adapter.dart';
import 'package:financial_calculator/engine/adapters/valuation_json_adapter.dart';
import 'package:financial_calculator/engine/capm_engine.dart';
import 'package:financial_calculator/engine/factor_engine.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/services/numeric_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

FactorFund _syntheticFund(String ticker, List<double> rets) {
  return FactorFund(
    ticker: ticker,
    name: ticker,
    returns: [
      for (var i = 0; i < rets.length; i++)
        MonthlyReturnPoint(
          date:
              '${2023 + (i ~/ 12)}-${((i % 12) + 1).toString().padLeft(2, '0')}',
          ret: rets[i],
        ),
    ],
  );
}

void main() {
  tearDown(() {
    NumericWatchdog.onViolation = null;
  });

  test('NumericWatchdog.scanOutputs detects nested NaN/Infinity and reports onViolation (#313)', () {
    final reports = <(String, String?, List<String>)>[];
    NumericWatchdog.onViolation = (tool, runId, paths) {
      reports.add((tool, runId, paths));
    };

    final bad = NumericWatchdog.scanOutputs(
      tool: 'capm',
      runId: 'run_test_1',
      outputs: {
        'beta': double.nan,
        'nested': {
          'ratio': double.infinity,
          'items': [
            1.0,
            {'val': double.negativeInfinity},
          ],
        },
        'clean': 42.0,
      },
    );

    expect(bad, [
      'beta=NaN',
      'nested.ratio=Infinity',
      'nested.items[1].val=-Infinity',
    ]);
    expect(reports, hasLength(1));
    expect(reports.first.$1, 'capm');
    expect(reports.first.$2, 'run_test_1');
    expect(reports.first.$3, bad);
  });

  test('every JSON engine adapter file invokes NumericWatchdog.scanOutputs (#313)', () {
    final adapterDir = Directory('lib/engine/adapters');
    final files = adapterDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    expect(files.length, greaterThanOrEqualTo(7));
    for (final file in files) {
      final src = file.readAsStringSync();
      expect(
        src.contains('NumericWatchdog.scanOutputs('),
        isTrue,
        reason: '${file.path} must call NumericWatchdog.scanOutputs(...)',
      );
    }
  });

  test('all 6 newly wired adapters run cleanly with zero non-finite violations (#313)', () {
    final violations = <String>[];
    NumericWatchdog.onViolation = (tool, _, paths) {
      violations.add('$tool: ${paths.join(', ')}');
    };

    final retsA = [for (var i = 0; i < 24; i++) 0.01 + ((i % 5) - 2) * 0.012];
    final retsB = [for (var i = 0; i < 24; i++) 0.006 + ((i % 3) - 1) * 0.008];
    final fundA = _syntheticFund('AAA', retsA);
    final fundB = _syntheticFund('BBB', retsB);

    runBlackLittermanFromEnvelope(
      ToolIoEnvelope.now(tool: 'black_litterman', inputs: const {}),
      funds: [fundA, fundB],
    );
    runCapmFromEnvelope(
      ToolIoEnvelope.now(tool: 'capm', inputs: const {'annualRf': 0.03}),
      pairs: [
        for (var i = 0; i < 24; i++)
          AlignedReturnPair(
            date: fundA.returns[i].date,
            rFund: retsA[i],
            rBench: retsB[i],
          ),
      ],
    );
    runDcaFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'dca',
        inputs: const {'totalCapital': 50000, 'dcaMonths': 6},
      ),
      funds: [fundA, fundB],
    );
    runFactorRegressionFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'factor_regression',
        inputs: const {'factorKeys': ['mkt_rf']},
      ),
      alignedData: [
        for (var i = 0; i < 24; i++)
          AlignedFactorPoint(
            date: fundA.returns[i].date,
            fundReturn: retsA[i],
            rf: 0.002,
            fundExcess: retsA[i] - 0.002,
            factors: FactorObservation(
              date: fundA.returns[i].date,
              mktRf: retsB[i] - 0.002,
              smb: 0.0,
              hml: 0.0,
              rmw: 0.0,
              cma: 0.0,
              mom: 0.0,
              rf: 0.002,
            ),
          ),
      ],
    );
    runPortfolioBacktestFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'portfolio_backtest',
        inputs: const {
          'initialBalance': 10000,
          'weightsPct': {'AAA': 60, 'BBB': 40},
        },
      ),
      holdings: [fundA, fundB],
      benchmark: fundB,
    );
    runPortfolioOptimizerFromEnvelope(
      ToolIoEnvelope.now(tool: 'portfolio_optimizer', inputs: const {}),
      funds: [fundA, fundB],
      benchmark: fundB,
    );
    runFixedIncomeFromEnvelope(ToolIoEnvelope.now(tool: 'fixed_income', inputs: const {}));
    runOptionsStressFromEnvelope(ToolIoEnvelope.now(tool: 'options_stress', inputs: const {}));
    runRetirementFireFromEnvelope(ToolIoEnvelope.now(tool: 'retirement_fire', inputs: const {'simulations': 100}));
    runRothTraditionalFromEnvelope(ToolIoEnvelope.now(tool: 'roth_traditional', inputs: const {}));
    runTaxLocationFromEnvelope(ToolIoEnvelope.now(tool: 'tax_location', inputs: const {}));
    runTaxPhase2FromEnvelope(ToolIoEnvelope.now(tool: 'tax_phase2', inputs: const {}));
    runSocialSecurityFromEnvelope(ToolIoEnvelope.now(tool: 'social_security', inputs: const {}));
    runTipsLadderFromEnvelope(ToolIoEnvelope.now(tool: 'tips_ladder', inputs: const {}));
    runBalanceSheetFromEnvelope(ToolIoEnvelope.now(tool: 'balance_sheet', inputs: const {}));
    runFxDecompositionFromEnvelope(ToolIoEnvelope.now(tool: 'fx_decomposition', inputs: const {}));
    runTaxLossHarvestingFromEnvelope(ToolIoEnvelope.now(tool: 'tax_loss_harvesting', inputs: const {}));
    runTvmLoanFromEnvelope(ToolIoEnvelope.now(tool: 'tvm_loan', inputs: const {}));
    runValuationFromEnvelope(ToolIoEnvelope.now(tool: 'valuation', inputs: const {}));
    runPcaFromEnvelope(
      ToolIoEnvelope.now(tool: 'pca', inputs: const {}),
      funds: [fundA, fundB],
    );
    runTacticalAllocationFromEnvelope(
      ToolIoEnvelope.now(tool: 'tactical_allocation', inputs: const {}),
      riskFunds: [fundA, fundB],
    );
    runManagerPerformanceFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'manager_performance',
        inputs: const {
          'rollingMonths': 12,
          'targetBetas': [1.0, 0.1],
          'candidateBetas': [
            [1.0, 0.0],
            [0.2, 0.0],
          ],
        },
      ),
      manager: fundA,
      benchmark: fundB,
    );
    runTradingFrictionFromEnvelope(
      ToolIoEnvelope.now(tool: 'trading_friction', inputs: const {}),
    );
    runDynamicWithdrawalFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'dynamic_withdrawal',
        inputs: const {'simulations': 150, 'includeSequenceOfReturns': true},
      ),
    );
    runRegimeSwitchingFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'regime_switching',
        inputs: const {
          'simulations': 150,
          'horizonMonths': 60,
          'transitionMatrix': [
            [1.0, 0.0, 0.0, 0.0],
            [0.04, 0.93, 0.02, 0.01],
            [0.08, 0.02, 0.85, 0.05],
            [0.12, 0.03, 0.10, 0.75],
          ],
        },
      ),
    );
    runTailRiskFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'tail_risk',
        inputs: const {
          'bootstrapIterations': 150,
          'copulaType': 'gaussian',
          'copulaSimulations': 200,
        },
      ),
      funds: [fundA, fundB],
    );
    final ffObs = [
      for (var i = 0; i < 24; i++)
        FactorObservation(
          date: fundA.returns[i].date,
          mktRf: ((i * 5) % 11 - 5) * 0.006,
          smb: ((i * 7) % 13 - 6) * 0.003,
          hml: ((i * 3) % 7 - 3) * 0.004,
          rmw: ((i * 2) % 5 - 2) * 0.003,
          cma: ((i * 4) % 9 - 4) * 0.002,
          mom: ((i * 11) % 17 - 8) * 0.002,
          rf: 0.002,
        ),
    ];
    runSyntheticBenchmarkFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'synthetic_benchmark',
        inputs: const {
          'kind': 'weightedBasket',
          'weightingScheme': 'equalWeight',
        },
      ),
      universeFunds: [fundA, fundB],
      factorSeries: ffObs,
    );
    runFactorXrayFromEnvelope(
      ToolIoEnvelope.now(
        tool: 'factor_xray',
        inputs: const {'includeInvestmentFactor': true},
      ),
      funds: [fundA, fundB],
      factorSeries: ffObs,
    );

    expect(violations, isEmpty);
  });
}
