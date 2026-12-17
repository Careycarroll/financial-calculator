import 'dart:math' as math;

enum OptionStrategy {
  longCall('Long Call'),
  longPut('Long Put'),
  coveredCall('Covered Call'),
  protectivePut('Protective Put'),
  collar('Zero-Cost / Hedged Collar'),
  bullCallSpread('Bull Call Spread (Debit)'),
  bearPutSpread('Bear Put Spread (Debit)'),
  bullPutSpread('Bull Put Spread (Credit)'),
  longStraddle('Long Straddle'),
  longStrangle('Long Strangle'),
  ironCondor('Iron Condor'),
  longButterfly('Long Call Butterfly');

  final String label;
  const OptionStrategy(this.label);
}

class OptionStrategyGuide {
  final String outlook;
  final String legs;
  final String greeksProfile;
  final String explanation;
  final String keyRisk;

  const OptionStrategyGuide({
    required this.outlook,
    required this.legs,
    required this.greeksProfile,
    required this.explanation,
    required this.keyRisk,
  });
}

OptionStrategyGuide guideForOptionStrategy(
  OptionStrategy s,
  double spot,
  double strike,
  double width,
) {
  final kStr = '\$${strike.toStringAsFixed(0)}';
  final kHi = '\$${(strike + width).toStringAsFixed(0)}';
  final kLo = '\$${math.max(1.0, strike - width).toStringAsFixed(0)}';
  final kWHi = '\$${(strike + 2 * width).toStringAsFixed(0)}';
  final kWLo = '\$${math.max(1.0, strike - 2 * width).toStringAsFixed(0)}';
  switch (s) {
    case OptionStrategy.longCall:
      return OptionStrategyGuide(
        outlook: 'Bullish · High Conviction',
        legs: 'Buy 1× $kStr Call',
        greeksProfile: '+Delta · +Gamma · -Theta · +Vega',
        explanation:
            'Provides leveraged upside exposure above $kStr with strictly capped downside equal to the premium paid. Profits when the underlying rallies fast enough to overcome daily time decay (Theta).',
        keyRisk: 'Time decay accelerates inside 30 DTE; if price stays below $kStr at expiry, 100% of premium is lost.',
      );
    case OptionStrategy.longPut:
      return OptionStrategyGuide(
        outlook: 'Bearish · Crash Hedge',
        legs: 'Buy 1× $kStr Put',
        greeksProfile: '-Delta · +Gamma · -Theta · +Vega',
        explanation:
            'Gains value dollar-for-dollar below $kStr at expiration while capping max loss at the debit paid. Benefits from both falling prices and rising Implied Volatility during selloffs.',
        keyRisk: 'Theta decay and IV crush after volatility spikes can erode value even if the stock drifts slightly lower.',
      );
    case OptionStrategy.coveredCall:
      return OptionStrategyGuide(
        outlook: 'Neutral to Mildly Bullish · Income',
        legs: 'Long 100 Shares @ \$${spot.toStringAsFixed(0)} + Sell 1× $kHi Call',
        greeksProfile: '+Delta · -Gamma · +Theta · -Vega',
        explanation:
            'Generates upfront option income by selling upside above $kHi. The premium lowers your effective cost basis and cushions small pullbacks, while capping gains above $kHi.',
        keyRisk: 'Full downside equity exposure minus the call credit collected; opportunity cost if the stock surges well past $kHi.',
      );
    case OptionStrategy.protectivePut:
      return OptionStrategyGuide(
        outlook: 'Bullish with Tail Protection',
        legs: 'Long 100 Shares @ \$${spot.toStringAsFixed(0)} + Buy 1× $kLo Put',
        greeksProfile: '+Delta · +Gamma · -Theta · +Vega',
        explanation:
            'Acts as portfolio insurance: keeps unlimited upside on your shares while establishing a hard floor at $kLo. Ideal ahead of binary events or high-valuation regimes.',
        keyRisk: 'Paying the put premium acts as an ongoing drag if the market moves sideways or slowly higher.',
      );
    case OptionStrategy.collar:
      return OptionStrategyGuide(
        outlook: 'Capital Preservation · Low-Cost Hedge',
        legs: 'Long 100 Shares + Buy 1× $kLo Put + Sell 1× $kHi Call',
        greeksProfile: '+Delta (reduced) · Near-Zero Vega',
        explanation:
            'Finances a protective $kLo put floor by selling an upside $kHi call. Locks your position into a defined risk/reward band [$kLo, $kHi] for near-zero net cost.',
        keyRisk: 'Upside is capped at $kHi if the stock rallies sharply.',
      );
    case OptionStrategy.bullCallSpread:
      return OptionStrategyGuide(
        outlook: 'Moderately Bullish · Defined Risk',
        legs: 'Buy 1× $kStr Call + Sell 1× $kHi Call',
        greeksProfile: '+Delta · Lower Theta & Vega vs. Naked Call',
        explanation:
            'Selling the higher $kHi call reduces the upfront debit and lowers your breakeven compared to a standalone Long Call, in exchange for capping max profit at $kHi.',
        keyRisk: 'Losses reach 100% of net debit if the underlying closes at or below $kStr at expiration.',
      );
    case OptionStrategy.bearPutSpread:
      return OptionStrategyGuide(
        outlook: 'Moderately Bearish · Defined Risk',
        legs: 'Buy 1× $kStr Put + Sell 1× $kLo Put',
        greeksProfile: '-Delta · Lower Theta & Vega vs. Naked Put',
        explanation:
            'Finances part of a long $kStr put by selling a lower $kLo put. Cheapens bearish exposure and reduces sensitivity to IV crush, while capping max profit below $kLo.',
        keyRisk: 'Max loss (net debit) occurs if the stock finishes at or above $kStr.',
      );
    case OptionStrategy.bullPutSpread:
      return OptionStrategyGuide(
        outlook: 'Neutral to Bullish · High-Probability Credit',
        legs: 'Sell 1× $kStr Put + Buy 1× $kLo Put',
        greeksProfile: '+Delta · +Theta · -Vega',
        explanation:
            'Collects an upfront credit that you keep in full as long as the stock stays above $kStr. Time decay works in your favor every day.',
        keyRisk: 'Risk/reward is asymmetric: max loss equals spread width minus credit if the stock drops below $kLo.',
      );
    case OptionStrategy.longStraddle:
      return OptionStrategyGuide(
        outlook: 'Volatility Breakout (Direction-Agnostic)',
        legs: 'Buy 1× $kStr Call + Buy 1× $kStr Put',
        greeksProfile: 'Near-Zero Delta · High +Gamma · High -Theta · High +Vega',
        explanation:
            'Profits if the underlying makes a large move in EITHER direction beyond the upper or lower breakeven, or if Implied Volatility spikes before expiry.',
        keyRisk: 'Severe daily Theta decay and post-event IV crush if the underlying stays pinned near $kStr.',
      );
    case OptionStrategy.longStrangle:
      return OptionStrategyGuide(
        outlook: 'Large Tail Move · Lower Cost than Straddle',
        legs: 'Buy 1× $kHi Call + Buy 1× $kLo Put',
        greeksProfile: 'Near-Zero Delta · +Gamma · -Theta · +Vega',
        explanation:
            'Uses OTM options to cut upfront cost relative to a Straddle. Requires a bigger move to break even, but offers higher percentage convexity on extreme tail moves.',
        keyRisk: 'Both options expire worthless if the stock finishes anywhere between $kLo and $kHi.',
      );
    case OptionStrategy.ironCondor:
      return OptionStrategyGuide(
        outlook: 'Range-Bound / Low Volatility · Credit Income',
        legs: 'Sell $kLo/$kWLo Put Spread + Sell $kHi/$kWHi Call Spread',
        greeksProfile: 'Near-Zero Delta · -Gamma · +Theta · -Vega',
        explanation:
            'Combines a Bull Put Spread and Bear Call Spread to collect two credits. Achieves maximum profit if the stock finishes anywhere inside the inner range [$kLo, $kHi].',
        keyRisk: 'Sharp breakout past $kWLo or $kWHi produces max defined loss (wing width minus total credit).',
      );
    case OptionStrategy.longButterfly:
      return OptionStrategyGuide(
        outlook: 'Pinning Target near $kStr · Low-Cost Neutral',
        legs: 'Buy 1× $kLo Call + Sell 2× $kStr Calls + Buy 1× $kHi Call',
        greeksProfile: 'Near-Zero Delta · +Theta near $kStr',
        explanation:
            'Very low upfront debit for a high reward-to-risk ratio if the underlying settles right near $kStr at expiration. Defined risk on both sides.',
        keyRisk: 'Narrow profit tent; any move outside [$kLo, $kHi] results in losing the small net debit.',
      );
  }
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

class OptionLegQuote {
  final String action;
  final String instrument;
  final double pricePerShare;
  final double cashFlow100;

  const OptionLegQuote({
    required this.action,
    required this.instrument,
    required this.pricePerShare,
    required this.cashFlow100,
  });
}

class OptionStrategyResult {
  final BlackScholesQuote quote;
  final double netCost;
  final double capitalRequired;
  final double maxProfit;
  final double maxLoss;
  final bool maxProfitUnlimited;
  final bool maxLossUnlimited;
  final List<double> breakevens;
  final String breakevenFormula;
  final List<OptionLegQuote> legQuotes;
  final double probOfProfitPct;
  final List<String> spotLabels;
  final List<double> expiryPnl;
  final List<double> zeroLine;

  const OptionStrategyResult({
    required this.quote,
    required this.netCost,
    required this.capitalRequired,
    required this.maxProfit,
    required this.maxLoss,
    required this.maxProfitUnlimited,
    required this.maxLossUnlimited,
    required this.breakevens,
    required this.breakevenFormula,
    required this.legQuotes,
    required this.probOfProfitPct,
    required this.spotLabels,
    required this.expiryPnl,
    required this.zeroLine,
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
      case OptionStrategy.collar:
        return (s - spot) + (qHigh.callPrice - qLow.putPrice) +
            math.max(0.0, (strike - spreadWidth) - s) -
            math.max(0.0, s - (strike + spreadWidth));
      case OptionStrategy.bullCallSpread:
        final debit = qMain.callPrice - qHigh.callPrice;
        return math.max(0.0, s - strike) - math.max(0.0, s - (strike + spreadWidth)) - debit;
      case OptionStrategy.bearPutSpread:
        final debit = qMain.putPrice - qLow.putPrice;
        return math.max(0.0, strike - s) - math.max(0.0, (strike - spreadWidth) - s) - debit;
      case OptionStrategy.bullPutSpread:
        final cred = qMain.putPrice - qLow.putPrice;
        return cred - math.max(0.0, strike - s) + math.max(0.0, (strike - spreadWidth) - s);
      case OptionStrategy.longStraddle:
        return math.max(0.0, s - strike) + math.max(0.0, strike - s) - (qMain.callPrice + qMain.putPrice);
      case OptionStrategy.longStrangle:
        final cost = qHigh.callPrice + qLow.putPrice;
        return math.max(0.0, s - (strike + spreadWidth)) + math.max(0.0, (strike - spreadWidth) - s) - cost;
      case OptionStrategy.ironCondor:
        final cred = (qHigh.callPrice - qWingHigh.callPrice) + (qLow.putPrice - qWingLow.putPrice);
        final callSpreadLoss = math.max(0.0, s - (strike + spreadWidth)) - math.max(0.0, s - (strike + 2 * spreadWidth));
        final putSpreadLoss = math.max(0.0, (strike - spreadWidth) - s) - math.max(0.0, (strike - 2 * spreadWidth) - s);
        return cred - callSpreadLoss - putSpreadLoss;
      case OptionStrategy.longButterfly:
        final debit = qLow.callPrice - 2.0 * qMain.callPrice + qHigh.callPrice;
        return math.max(0.0, s - (strike - spreadWidth)) -
            2.0 * math.max(0.0, s - strike) +
            math.max(0.0, s - (strike + spreadWidth)) -
            debit;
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
    case OptionStrategy.collar:
      netCost = qLow.putPrice - qHigh.callPrice;
    case OptionStrategy.bullCallSpread:
      netCost = qMain.callPrice - qHigh.callPrice;
    case OptionStrategy.bearPutSpread:
      netCost = qMain.putPrice - qLow.putPrice;
    case OptionStrategy.bullPutSpread:
      netCost = -(qMain.putPrice - qLow.putPrice);
    case OptionStrategy.longStraddle:
      netCost = qMain.callPrice + qMain.putPrice;
    case OptionStrategy.longStrangle:
      netCost = qHigh.callPrice + qLow.putPrice;
    case OptionStrategy.ironCondor:
      netCost = -((qHigh.callPrice - qWingHigh.callPrice) + (qLow.putPrice - qWingLow.putPrice));
    case OptionStrategy.longButterfly:
      netCost = qLow.callPrice - 2.0 * qMain.callPrice + qHigh.callPrice;
  }

  final labels = <String>[];
  final pnls = <double>[];
  final zero = <double>[];
  for (int i = -15; i <= 15; i++) {
    final s = spot * (1.0 + i * 0.02);
    labels.add('\$${s.toStringAsFixed(0)}');
    pnls.add(payoffAt(s) * 100.0); // per 100-share contract
    zero.add(0.0);
  }

  // Analytical breakeven prices, boundedness, leg breakdown & formula
  final breakevens = <double>[];
  final legQuotes = <OptionLegQuote>[];
  bool maxProfitUnlim = false;
  bool maxLossUnlim = false;
  double exactMaxProfit = pnls.reduce(math.max);
  double exactMaxLoss = pnls.reduce(math.min);
  double capitalReq = (netCost * 100.0).abs();
  String beFormula = '';

  final kStr = '\$${strike.toStringAsFixed(0)}';
  final kHi = '\$${(strike + spreadWidth).toStringAsFixed(0)}';
  final kLo = '\$${math.max(1.0, strike - spreadWidth).toStringAsFixed(0)}';
  final kWHi = '\$${(strike + 2 * spreadWidth).toStringAsFixed(0)}';
  final kWLo = '\$${math.max(1.0, strike - 2 * spreadWidth).toStringAsFixed(0)}';

  switch (strategy) {
    case OptionStrategy.longCall:
      breakevens.add(strike + qMain.callPrice);
      maxProfitUnlim = true;
      exactMaxLoss = -qMain.callPrice * 100.0;
      legQuotes.add(OptionLegQuote(
        action: 'Buy 1×',
        instrument: '$kStr Call',
        pricePerShare: qMain.callPrice,
        cashFlow100: -qMain.callPrice * 100.0,
      ));
      beFormula = 'Strike ($kStr) + Call Debit (\$${qMain.callPrice.toStringAsFixed(2)}) = \$${breakevens.first.toStringAsFixed(2)}';
    case OptionStrategy.longPut:
      breakevens.add(math.max(0.0, strike - qMain.putPrice));
      exactMaxProfit = math.max(0.0, strike - qMain.putPrice) * 100.0;
      exactMaxLoss = -qMain.putPrice * 100.0;
      legQuotes.add(OptionLegQuote(
        action: 'Buy 1×',
        instrument: '$kStr Put',
        pricePerShare: qMain.putPrice,
        cashFlow100: -qMain.putPrice * 100.0,
      ));
      beFormula = 'Strike ($kStr) - Put Debit (\$${qMain.putPrice.toStringAsFixed(2)}) = \$${breakevens.first.toStringAsFixed(2)}';
    case OptionStrategy.coveredCall:
      breakevens.add(math.max(0.0, spot - qHigh.callPrice));
      exactMaxProfit = ((strike + spreadWidth - spot) + qHigh.callPrice) * 100.0;
      exactMaxLoss = -(spot - qHigh.callPrice) * 100.0;
      capitalReq = (spot - qHigh.callPrice) * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Long 100', instrument: 'Shares @ \$${spot.toStringAsFixed(0)}', pricePerShare: spot, cashFlow100: -spot * 100.0),
        OptionLegQuote(action: 'Sell 1×', instrument: '$kHi Call', pricePerShare: qHigh.callPrice, cashFlow100: qHigh.callPrice * 100.0),
      ]);
      beFormula = 'Spot (\$${spot.toStringAsFixed(2)}) - Call Credit (\$${qHigh.callPrice.toStringAsFixed(2)}) = \$${breakevens.first.toStringAsFixed(2)}';
    case OptionStrategy.protectivePut:
      breakevens.add(spot + qLow.putPrice);
      maxProfitUnlim = true;
      exactMaxLoss = -((spot - (strike - spreadWidth)) + qLow.putPrice) * 100.0;
      capitalReq = (spot + qLow.putPrice) * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Long 100', instrument: 'Shares @ \$${spot.toStringAsFixed(0)}', pricePerShare: spot, cashFlow100: -spot * 100.0),
        OptionLegQuote(action: 'Buy 1×', instrument: '$kLo Put', pricePerShare: qLow.putPrice, cashFlow100: -qLow.putPrice * 100.0),
      ]);
      beFormula = 'Spot (\$${spot.toStringAsFixed(2)}) + Put Debit (\$${qLow.putPrice.toStringAsFixed(2)}) = \$${breakevens.first.toStringAsFixed(2)}';
    case OptionStrategy.collar:
      final netDeb = qLow.putPrice - qHigh.callPrice;
      breakevens.add(math.max(0.0, spot + netDeb));
      exactMaxProfit = ((strike + spreadWidth - spot) - netDeb) * 100.0;
      exactMaxLoss = -((spot - (strike - spreadWidth)) + netDeb) * 100.0;
      capitalReq = (spot + netDeb) * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Long 100', instrument: 'Shares @ \$${spot.toStringAsFixed(0)}', pricePerShare: spot, cashFlow100: -spot * 100.0),
        OptionLegQuote(action: 'Buy 1×', instrument: '$kLo Put', pricePerShare: qLow.putPrice, cashFlow100: -qLow.putPrice * 100.0),
        OptionLegQuote(action: 'Sell 1×', instrument: '$kHi Call', pricePerShare: qHigh.callPrice, cashFlow100: qHigh.callPrice * 100.0),
      ]);
      beFormula = 'Spot (\$${spot.toStringAsFixed(2)}) ${netDeb >= 0 ? "+" : "-"} Net Option ${netDeb >= 0 ? "Debit" : "Credit"} (\$${netDeb.abs().toStringAsFixed(2)}) = \$${breakevens.first.toStringAsFixed(2)}';
    case OptionStrategy.bullCallSpread:
      final debit = qMain.callPrice - qHigh.callPrice;
      breakevens.add(strike + debit);
      exactMaxProfit = (spreadWidth - debit) * 100.0;
      exactMaxLoss = -debit * 100.0;
      capitalReq = debit * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Buy 1×', instrument: '$kStr Call', pricePerShare: qMain.callPrice, cashFlow100: -qMain.callPrice * 100.0),
        OptionLegQuote(action: 'Sell 1×', instrument: '$kHi Call', pricePerShare: qHigh.callPrice, cashFlow100: qHigh.callPrice * 100.0),
      ]);
      beFormula = 'Long Strike ($kStr) + Net Debit (\$${debit.toStringAsFixed(2)}) = \$${breakevens.first.toStringAsFixed(2)}';
    case OptionStrategy.bearPutSpread:
      final debit = qMain.putPrice - qLow.putPrice;
      breakevens.add(math.max(0.0, strike - debit));
      exactMaxProfit = (spreadWidth - debit) * 100.0;
      exactMaxLoss = -debit * 100.0;
      capitalReq = debit * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Buy 1×', instrument: '$kStr Put', pricePerShare: qMain.putPrice, cashFlow100: -qMain.putPrice * 100.0),
        OptionLegQuote(action: 'Sell 1×', instrument: '$kLo Put', pricePerShare: qLow.putPrice, cashFlow100: qLow.putPrice * 100.0),
      ]);
      beFormula = 'Long Strike ($kStr) - Net Debit (\$${debit.toStringAsFixed(2)}) = \$${breakevens.first.toStringAsFixed(2)}';
    case OptionStrategy.bullPutSpread:
      final cred = qMain.putPrice - qLow.putPrice;
      breakevens.add(math.max(0.0, strike - cred));
      exactMaxProfit = cred * 100.0;
      exactMaxLoss = -(spreadWidth - cred) * 100.0;
      capitalReq = (spreadWidth - cred) * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Sell 1×', instrument: '$kStr Put', pricePerShare: qMain.putPrice, cashFlow100: qMain.putPrice * 100.0),
        OptionLegQuote(action: 'Buy 1×', instrument: '$kLo Put', pricePerShare: qLow.putPrice, cashFlow100: -qLow.putPrice * 100.0),
      ]);
      beFormula = 'Short Strike ($kStr) - Net Credit (\$${cred.toStringAsFixed(2)}) = \$${breakevens.first.toStringAsFixed(2)}';
    case OptionStrategy.longStraddle:
      final cost = qMain.callPrice + qMain.putPrice;
      breakevens.add(math.max(0.0, strike - cost));
      breakevens.add(strike + cost);
      maxProfitUnlim = true;
      exactMaxLoss = -cost * 100.0;
      capitalReq = cost * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Buy 1×', instrument: '$kStr Call', pricePerShare: qMain.callPrice, cashFlow100: -qMain.callPrice * 100.0),
        OptionLegQuote(action: 'Buy 1×', instrument: '$kStr Put', pricePerShare: qMain.putPrice, cashFlow100: -qMain.putPrice * 100.0),
      ]);
      beFormula = 'Strike ($kStr) ± Total Debit (\$${cost.toStringAsFixed(2)}) = \$${breakevens[0].toStringAsFixed(2)} & \$${breakevens[1].toStringAsFixed(2)}';
    case OptionStrategy.longStrangle:
      final cost = qHigh.callPrice + qLow.putPrice;
      breakevens.add(math.max(0.0, (strike - spreadWidth) - cost));
      breakevens.add((strike + spreadWidth) + cost);
      maxProfitUnlim = true;
      exactMaxLoss = -cost * 100.0;
      capitalReq = cost * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Buy 1×', instrument: '$kHi Call', pricePerShare: qHigh.callPrice, cashFlow100: -qHigh.callPrice * 100.0),
        OptionLegQuote(action: 'Buy 1×', instrument: '$kLo Put', pricePerShare: qLow.putPrice, cashFlow100: -qLow.putPrice * 100.0),
      ]);
      beFormula = '$kLo - \$${cost.toStringAsFixed(2)} = \$${breakevens[0].toStringAsFixed(2)} · $kHi + \$${cost.toStringAsFixed(2)} = \$${breakevens[1].toStringAsFixed(2)}';
    case OptionStrategy.ironCondor:
      final cred = (qHigh.callPrice - qWingHigh.callPrice) + (qLow.putPrice - qWingLow.putPrice);
      breakevens.add(math.max(0.0, (strike - spreadWidth) - cred));
      breakevens.add((strike + spreadWidth) + cred);
      exactMaxProfit = cred * 100.0;
      exactMaxLoss = -(spreadWidth - cred) * 100.0;
      capitalReq = (spreadWidth - cred) * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Buy 1×', instrument: '$kWLo Put', pricePerShare: qWingLow.putPrice, cashFlow100: -qWingLow.putPrice * 100.0),
        OptionLegQuote(action: 'Sell 1×', instrument: '$kLo Put', pricePerShare: qLow.putPrice, cashFlow100: qLow.putPrice * 100.0),
        OptionLegQuote(action: 'Sell 1×', instrument: '$kHi Call', pricePerShare: qHigh.callPrice, cashFlow100: qHigh.callPrice * 100.0),
        OptionLegQuote(action: 'Buy 1×', instrument: '$kWHi Call', pricePerShare: qWingHigh.callPrice, cashFlow100: -qWingHigh.callPrice * 100.0),
      ]);
      beFormula = 'Short Strikes ($kLo / $kHi) ± Total Credit (\$${cred.toStringAsFixed(2)}) = \$${breakevens[0].toStringAsFixed(2)} & \$${breakevens[1].toStringAsFixed(2)}';
    case OptionStrategy.longButterfly:
      final debit = (qLow.callPrice - 2.0 * qMain.callPrice + qHigh.callPrice).clamp(0.01, spreadWidth);
      breakevens.add(math.max(0.0, (strike - spreadWidth) + debit));
      breakevens.add((strike + spreadWidth) - debit);
      exactMaxProfit = (spreadWidth - debit) * 100.0;
      exactMaxLoss = -debit * 100.0;
      capitalReq = debit * 100.0;
      legQuotes.addAll([
        OptionLegQuote(action: 'Buy 1×', instrument: '$kLo Call', pricePerShare: qLow.callPrice, cashFlow100: -qLow.callPrice * 100.0),
        OptionLegQuote(action: 'Sell 2×', instrument: '$kStr Call', pricePerShare: qMain.callPrice, cashFlow100: 2.0 * qMain.callPrice * 100.0),
        OptionLegQuote(action: 'Buy 1×', instrument: '$kHi Call', pricePerShare: qHigh.callPrice, cashFlow100: -qHigh.callPrice * 100.0),
      ]);
      beFormula = 'Wings ($kLo / $kHi) inward by Net Debit (\$${debit.toStringAsFixed(2)}) = \$${breakevens[0].toStringAsFixed(2)} & \$${breakevens[1].toStringAsFixed(2)}';
  }

  // Numerical Black-Scholes Probability of Profit at expiry
  final tYr = math.max(1.0 / 365.0, daysToExpiry / 365.0);
  final sigma = math.max(0.01, ivPct / 100.0);
  final r = rfPct / 100.0;
  final drift = (r - 0.5 * sigma * sigma) * tYr;
  final volT = sigma * math.sqrt(tYr);
  int profSteps = 0;
  const nGrid = 400;
  for (int i = 0; i < nGrid; i++) {
    // Quantile grid from 0.002 to 0.998
    final z = -3.0 + 6.0 * (i / (nGrid - 1));
    final sT = spot * math.exp(drift + volT * z);
    // Weight by normal PDF
    if (payoffAt(sT) > 0) profSteps++;
  }
  // Accurate weighted PoP using normal PDF weights
  double wWin = 0.0;
  double wTot = 0.0;
  for (int i = 0; i < nGrid; i++) {
    final z = -3.5 + 7.0 * (i / (nGrid - 1));
    final pdf = _normPdf(z);
    final sT = spot * math.exp(drift + volT * z);
    wTot += pdf;
    if (payoffAt(sT) > 0) wWin += pdf;
  }
  final popPct = wTot > 0 ? (wWin / wTot) * 100.0 : (profSteps / nGrid) * 100.0;

  return OptionStrategyResult(
    quote: qMain,
    netCost: netCost * 100.0,
    capitalRequired: capitalReq,
    maxProfit: exactMaxProfit,
    maxLoss: exactMaxLoss,
    maxProfitUnlimited: maxProfitUnlim,
    maxLossUnlimited: maxLossUnlim,
    breakevens: breakevens,
    breakevenFormula: beFormula,
    legQuotes: legQuotes,
    probOfProfitPct: popPct,
    spotLabels: labels,
    expiryPnl: pnls,
    zeroLine: zero,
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
