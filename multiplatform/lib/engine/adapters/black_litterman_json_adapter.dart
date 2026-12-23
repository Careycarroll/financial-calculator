import '../../models/tool_io_envelope.dart';
import '../black_litterman_engine.dart';
import '../factor_engine.dart';

/// Executes [runBlackLitterman] from a [ToolIoEnvelope] input payload and
/// returns a new [ToolIoEnvelope] populated with deterministic outputs.
///
/// The caller supplies resolved [funds] matching the requested tickers.
ToolIoEnvelope runBlackLittermanFromEnvelope(
  ToolIoEnvelope envelope, {
  required List<FactorFund> funds,
}) {
  if (envelope.tool != 'black_litterman') {
    throw FormatException(
      'Expected tool "black_litterman", got "${envelope.tool}".',
    );
  }
  if (funds.length < 2) {
    throw const FormatException(
      'At least 2 resolved funds are required for black_litterman.',
    );
  }

  final inp = envelope.inputs;
  final rawPrior = inp['priorWeights'];
  final priorWeights = rawPrior is List && rawPrior.length == funds.length
      ? rawPrior.map((e) => (e as num).toDouble()).toList()
      : List<double>.filled(funds.length, 1.0 / funds.length);

  final res = runBlackLitterman(
    funds: funds,
    priorWeights: priorWeights,
    views: const [],
    riskAversion: (inp['riskAversion'] as num?)?.toDouble() ?? 2.5,
    targetBenchmarkReturn: (inp['targetBenchmarkReturn'] as num?)?.toDouble(),
    tau: (inp['tau'] as num?)?.toDouble() ?? 0.05,
    minWeight: (inp['minWeight'] as num?)?.toDouble() ?? 0.0,
    maxWeight: (inp['maxWeight'] as num?)?.toDouble() ?? 1.0,
    annualRf: (inp['annualRf'] as num?)?.toDouble() ?? 0.03,
    rollingLookbackMonths: (inp['rollingLookbackMonths'] as num?)?.toInt() ?? 36,
    maxMonths: (inp['maxMonths'] as num?)?.toInt(),
  );

  return ToolIoEnvelope.now(
    tool: 'black_litterman',
    dataSnapshotId: envelope.dataSnapshotId,
    inputs: inp,
    outputs: {
      'sampleMonths': res.sampleMonths,
      'effectiveRiskAversion': res.effectiveRiskAversion,
      'trackingErrorVsPrior': res.trackingErrorVsPrior,
      'informationRatioVsPrior': res.informationRatioVsPrior,
      'assets': [
        for (final a in res.assets)
          {
            'ticker': a.ticker,
            'priorWeight': a.priorWeight,
            'blWeight': a.blWeight,
            'impliedReturn': a.impliedReturn,
            'posteriorReturn': a.posteriorReturn,
            'historicalReturn': a.historicalReturn,
            'volatility': a.volatility,
          },
      ],
    },
  );
}
