import 'dart:math' as math;

enum OptionStrategy {
  longCall('Long Call'),
  longPut('Long Put'),
  coveredCall('Covered Call'),
  protectivePut('Protective Put'),
  bullCallSpread('Bull Call Spread'),
  longStraddle('Long Straddle'),
  ironCondor('Iron Condor');

  final String label;
  const OptionStrategy(this.label);
}

enum StressScenario {
  gfc2008('2008 GFC (-50% Eq / +10% Bond)', -0.50, 0.10, 18),
  dotCom2000('2000 Dot-Com (-45% Eq / +15% Bond)', -0.45, 0.15, 30),
  covid2020('2020 COVID (-34% Eq / +6% Bond)', -0.34, 0.06, 5),
  rates2022('2022 Rate Shock (-25% Eq / -13% Bond)', -0.25, -0.13, 14),
  crash1987('1987 Black Monday (-30% Eq / +4% Bond)', -0.30, 0.04, 15);

  final String label;
  final double eqShock;
  final double bondShock;
  final int historicalMonths;
  const StressScenario(this.label, this.eqShock, this.bondShock, this.historicalMonths);
}

double _normPdf(double x) => math.exp(-0.5 * x * x) / math.sqrt(2.0 * math.pi);

/// Abramowitz & Stegun normal CDF approximation (error < 7.5e-8).
double _normCdf(double x) {
  final sign = x < 0 ? -1.0 : 1.0;
  final ax = x.abs() / math.sqrt(2.0);
  const p = 0.3275911;
  const a1 = 0.254829592;
  const a2 = -0.284496736;
  const a3 = 1.421413741;
  const a4 = -1.453152027;
  const a5 = 1.061405429;
  final t = 1.0 / (1.0 + p * ax);
  final y = 1.0 - (((((a5 * t + a4) * t) + a3) * t + a2) * t + a1) * t * math.exp(-ax * ax);
  return 0.5 * (1.0 + sign * y);
}

class BlackScholesQuote {
  final double callPrice;
  final double putPrice;
  final double callDelta;
  final double putDelta;
  final double gamma;
  final double vega;
  final double callThetaDaily;
  final double putThetaDaily;
  final double callRho;

  const BlackScholesQuote({
    required this.callPrice,
    required this.putPrice,
    required this.callDelta,
    required this.putDelta,
    required this.gamma,
    required this.vega,
    required this.callThetaDaily,
    required this.putThetaDaily,
    required this.callRho,
  });
}

class OptionStrategyResult {
  final BlackScholesQuote quote;
  final double netCost;
  final double maxProfit;
  final double maxLoss;
  final List<String> spotLabels;
  final List<double> expiryPnl;

  const OptionStrategyResult({
    required this.quote,
    required this.netCost,
    required this.maxProfit,
    required this.maxLoss,
    required this.spotLabels,
    required this.expiryPnl,
  });
}

class MarketStressResult {
  final double initialValue;
  final double portfolioShockPct;
  final double stressedValue;
  final double dollarLoss;
  final double gainNeededToRecoverPct;
  final double recoveryYears;
  final List<String> months;
  final List<double> recoveryCurve;

  const MarketStressResult({
    required this.initialValue,
    required this.portfolioShockPct,
    required this.stressedValue,
    required this.dollarLoss,
    required this.gainNeededToRecoverPct,
    required this.recoveryYears,
    required this.months,
    required this.recoveryCurve,
  });
}

BlackScholesQuote computeBlackScholes({
  required double spot,
  required double strike,
  required double daysToExpiry,
  required double ivPct,
  required double rfPct,
}) {
  final t = math.max(1.0 / 365.0, daysToExpiry / 365.0);
  final sigma = math.max(0.01, ivPct / 100.0);
  final r = rfPct / 100.0;
  final sqrtT = math.sqrt(t);

  final d1 = (math.log(spot / strike) + (r + 0.5 * sigma * sigma) * t) / (sigma * sqrtT);
  final d2 = d1 - sigma * sqrtT;
  final disc = math.exp(-r * t);

  final nd1 = _normCdf(d1);
  final nd2 = _normCdf(d2);
  final pdf1 = _normPdf(d1);

  final call = spot * nd1 - strike * disc * nd2;
  final put = strike * disc * _normCdf(-d2) - spot * _normCdf(-d1);
  final gamma = pdf1 / (spot * sigma * sqrtT);
  final vega = (spot * pdf1 * sqrtT) / 100.0; // per 1% IV
  final thetaCall = (-(spot * pdf1 * sigma) / (2.0 * sqrtT) - r * strike * disc * nd2) / 365.0;
  final thetaPut = (-(spot * pdf1 * sigma) / (2.0 * sqrtT) + r * strike * disc * _normCdf(-d2)) / 365.0;
  final rhoCall = (strike * t * disc * nd2) / 100.0;

  return BlackScholesQuote(
    callPrice: call,
    putPrice: put,
    callDelta: nd1,
    putDelta: nd1 - 1.0,
    gamma: gamma,
    vega: vega,
    callThetaDaily: thetaCall,
    putThetaDaily: thetaPut,
    callRho: rhoCall,
  );
}

OptionStrategyResult evaluateOptionStrategy({
  required OptionStrategy strategy,
  required double spot,
  required double strike,
  required double spreadWidth,
  required double daysToExpiry,
  required double ivPct,
  required double rfPct,
}) {
  final qMain = computeBlackScholes(
    spot: spot,
    strike: strike,
    daysToExpiry: daysToExpiry,
    ivPct: ivPct,
    rfPct: rfPct,
  );
  final qHigh = computeBlackScholes(
    spot: spot,
    strike: strike + spreadWidth,
    daysToExpiry: daysToExpiry,
    ivPct: ivPct,
    rfPct: rfPct,
  );
  final qLow = computeBlackScholes(
    spot: spot,
    strike: math.max(1.0, strike - spreadWidth),
    daysToExpiry: daysToExpiry,
    ivPct: ivPct,
    rfPct: rfPct,
  );
  final qWingHigh = computeBlackScholes(
    spot: spot,
    strike: strike + 2 * spreadWidth,
    daysToExpiry: daysToExpiry,
    ivPct: ivPct,
    rfPct: rfPct,
  );
  final qWingLow = computeBlackScholes(
    spot: spot,
    strike: math.max(1.0, strike - 2 * spreadWidth),
    daysToExpiry: daysToExpiry,
    ivPct: ivPct,
    rfPct: rfPct,
  );

  double netCost;
  double payoffAt(double s) {
    switch (strategy) {
      case OptionStrategy.longCall:
        return math.max(0.0, s - strike) - qMain.callPrice;
      case OptionStrategy.longPut:
        return math.max(0.0, strike - s) - qMain.putPrice;
      case OptionStrategy.coveredCall:
        return (s - spot) + qHigh.callPrice - math.max(0.0, s - (strike + spreadWidth));
      case OptionStrategy.protectivePut:
        return (s - spot) - qLow.putPrice + math.max(0.0, (strike - spreadWidth) - s);
      case OptionStrategy.bullCallSpread:
        final debit = qMain.callPrice - qHigh.callPrice;
        return math.max(0.0, s - strike) - math.max(0.0, s - (strike + spreadWidth)) - debit;
      case OptionStrategy.longStraddle:
        return math.max(0.0, s - strike) + math.max(0.0, strike - s) - (qMain.callPrice + qMain.putPrice);
      case OptionStrategy.ironCondor:
        final cred = (qHigh.callPrice - qWingHigh.callPrice) + (qLow.putPrice - qWingLow.putPrice);
        final callSpreadLoss = math.max(0.0, s - (strike + spreadWidth)) - math.max(0.0, s - (strike + 2 * spreadWidth));
        final putSpreadLoss = math.max(0.0, (strike - spreadWidth) - s) - math.max(0.0, (strike - 2 * spreadWidth) - s);
        return cred - callSpreadLoss - putSpreadLoss;
    }
  }

  switch (strategy) {
    case OptionStrategy.longCall:
      netCost = qMain.callPrice;
    case OptionStrategy.longPut:
      netCost = qMain.putPrice;
    case OptionStrategy.coveredCall:
      netCost = -qHigh.callPrice;
    case OptionStrategy.protectivePut:
      netCost = qLow.putPrice;
    case OptionStrategy.bullCallSpread:
      netCost = qMain.callPrice - qHigh.callPrice;
    case OptionStrategy.longStraddle:
      netCost = qMain.callPrice + qMain.putPrice;
    case OptionStrategy.ironCondor:
      netCost = -((qHigh.callPrice - qWingHigh.callPrice) + (qLow.putPrice - qWingLow.putPrice));
  }

  final labels = <String>[];
  final pnls = <double>[];
  for (int i = -15; i <= 15; i++) {
    final s = spot * (1.0 + i * 0.02);
    labels.add('\$${s.toStringAsFixed(0)}');
    pnls.add(payoffAt(s) * 100.0); // per 100-share contract
  }

  return OptionStrategyResult(
    quote: qMain,
    netCost: netCost * 100.0,
    maxProfit: pnls.reduce(math.max),
    maxLoss: pnls.reduce(math.min),
    spotLabels: labels,
    expiryPnl: pnls,
  );
}

MarketStressResult computeMarketStress({
  required double portfolioValue,
  required double equityWeightPct,
  required StressScenario scenario,
  required double annualRecoveryReturnPct,
}) {
  final eqW = (equityWeightPct / 100.0).clamp(0.0, 1.0);
  final bondW = 1.0 - eqW;
  final shock = eqW * scenario.eqShock + bondW * scenario.bondShock;
  final stressed = portfolioValue * (1.0 + shock);
  final loss = portfolioValue - stressed;
  final gainNeeded = stressed > 0 ? ((portfolioValue / stressed) - 1.0) * 100.0 : 0.0;

  final rAnn = math.max(0.01, annualRecoveryReturnPct / 100.0);
  final recYrs = stressed > 0 && stressed < portfolioValue
      ? math.log(portfolioValue / stressed) / math.log(1.0 + rAnn)
      : 0.0;

  final months = <String>[];
  final curve = <double>[];
  final crashMos = scenario.historicalMonths;
  final totalMos = math.max(crashMos + 24, (recYrs * 12).ceil() + crashMos);
  final mRec = math.pow(1.0 + rAnn, 1.0 / 12.0).toDouble() - 1.0;

  for (int m = 0; m <= math.min(72, totalMos); m++) {
    months.add('M$m');
    if (m <= crashMos) {
      final frac = m / crashMos;
      curve.add(portfolioValue * (1.0 + shock * frac));
    } else {
      curve.add(stressed * math.pow(1.0 + mRec, m - crashMos));
    }
  }

  return MarketStressResult(
    initialValue: portfolioValue,
    portfolioShockPct: shock * 100.0,
    stressedValue: stressed,
    dollarLoss: loss,
    gainNeededToRecoverPct: gainNeeded,
    recoveryYears: recYrs,
    months: months,
    recoveryCurve: curve,
  );
}
