import 'dart:math' as math;

import 'trading_friction_engine.dart';

/// Editable default substantially-identical ETF groups used by the 30-day
/// wash-sale checker (#298).
const Map<String, List<String>> kDefaultSubstantiallyIdenticalGroups = {
  'US_SP500': ['SPY', 'VOO', 'IVV', 'SPLG'],
  'US_TOTAL_MKT': ['VTI', 'ITOT', 'SCHB', 'SWTSX'],
  'US_NASDAQ100': ['QQQ', 'QQQM'],
  'INTL_DEV': ['EFA', 'VEA', 'IEFA'],
  'INTL_TOTAL': ['VXUS', 'IXUS', 'ACWX'],
  'US_AGG_BOND': ['AGG', 'BND', 'SCHZ'],
  'US_SEMIS': ['SMH', 'SOXX'],
};

/// Individual tax lot held in a portfolio (#298).
class TaxLotEntry {
  final String id;
  final String ticker;

  /// `YYYY-MM-DD` acquisition date.
  final String acquiredDate;
  final double shares;
  final double costBasisPerShare;
  final double currentPrice;
  final String accountType; // 'taxable' | 'traditional' | 'roth'
  final String? groupOverride;
  final LiquidityTier liquidityTier;

  const TaxLotEntry({
    required this.id,
    required this.ticker,
    required this.acquiredDate,
    required this.shares,
    required this.costBasisPerShare,
    required this.currentPrice,
    this.accountType = 'taxable',
    this.groupOverride,
    this.liquidityTier = LiquidityTier.ultraLiquidEtf,
  });

  double get totalCostBasis => math.max(0.0, shares) * math.max(0.0, costBasisPerShare);
  double get marketValue => math.max(0.0, shares) * math.max(0.0, currentPrice);
  double get unrealizedGainLoss => marketValue - totalCostBasis;
  double get unrealizedLossPct =>
      totalCostBasis > 0 ? ((marketValue - totalCostBasis) / totalCostBasis) * 100.0 : 0.0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'ticker': ticker,
        'acquiredDate': acquiredDate,
        'shares': shares,
        'costBasisPerShare': costBasisPerShare,
        'currentPrice': currentPrice,
        'accountType': accountType,
        if (groupOverride != null) 'groupOverride': groupOverride,
        'liquidityTier': liquidityTier.name,
      };

  factory TaxLotEntry.fromJson(Map<String, dynamic> m) => TaxLotEntry(
        id: (m['id'] as String?) ?? '${m['ticker']}_${m['acquiredDate']}',
        ticker: ((m['ticker'] as String?) ?? '').trim().toUpperCase(),
        acquiredDate: (m['acquiredDate'] as String?) ?? '2025-01-01',
        shares: math.max(0.0, (m['shares'] as num?)?.toDouble() ?? 0.0),
        costBasisPerShare:
            math.max(0.0, (m['costBasisPerShare'] as num?)?.toDouble() ?? 0.0),
        currentPrice:
            math.max(0.0, (m['currentPrice'] as num?)?.toDouble() ?? 0.0),
        accountType: (m['accountType'] as String?) ?? 'taxable',
        groupOverride: m['groupOverride'] as String?,
        liquidityTier: LiquidityTier.values.firstWhere(
          (t) => t.name == m['liquidityTier'],
          orElse: () => LiquidityTier.ultraLiquidEtf,
        ),
      );
}

/// Recent or planned buy/DRIP transaction checked inside the ±30-day wash-sale window.
class WashSaleActivity {
  final String ticker;
  final String date; // YYYY-MM-DD
  final double shares;
  final String accountType;

  const WashSaleActivity({
    required this.ticker,
    required this.date,
    required this.shares,
    this.accountType = 'taxable',
  });

  Map<String, dynamic> toJson() => {
        'ticker': ticker,
        'date': date,
        'shares': shares,
        'accountType': accountType,
      };

  factory WashSaleActivity.fromJson(Map<String, dynamic> m) => WashSaleActivity(
        ticker: ((m['ticker'] as String?) ?? '').trim().toUpperCase(),
        date: (m['date'] as String?) ?? '2026-01-01',
        shares: math.max(0.0, (m['shares'] as num?)?.toDouble() ?? 0.0),
        accountType: (m['accountType'] as String?) ?? 'taxable',
      );
}

/// Correlated ETF substitute ranked by similarity net of bid/ask friction.
class ReplacementCandidate {
  final String ticker;
  final double correlation;
  final double oneWayFrictionBps;
  final double estimatedRoundTripCostUsd;

  const ReplacementCandidate({
    required this.ticker,
    required this.correlation,
    required this.oneWayFrictionBps,
    required this.estimatedRoundTripCostUsd,
  });

  Map<String, dynamic> toJson() => {
        'ticker': ticker,
        'correlation': correlation,
        'oneWayFrictionBps': oneWayFrictionBps,
        'estimatedRoundTripCostUsd': estimatedRoundTripCostUsd,
      };
}

/// Evaluated TLH candidate row with wash-sale conflicts and net tax alpha.
class TlhCandidateResult {
  final TaxLotEntry lot;
  final int holdingDays;
  final bool isLongTerm;
  final double unrealizedLossUsd;
  final double lossPct;
  final double grossTaxSavingsUsd;
  final double estimatedRoundTripFrictionUsd;
  final double netTaxAlphaUsd;
  final bool hasWashSaleRisk;
  final List<String> washSaleReasons;
  final List<ReplacementCandidate> replacements;
  final bool meetsThreshold;

  const TlhCandidateResult({
    required this.lot,
    required this.holdingDays,
    required this.isLongTerm,
    required this.unrealizedLossUsd,
    required this.lossPct,
    required this.grossTaxSavingsUsd,
    required this.estimatedRoundTripFrictionUsd,
    required this.netTaxAlphaUsd,
    required this.hasWashSaleRisk,
    required this.washSaleReasons,
    required this.replacements,
    required this.meetsThreshold,
  });

  Map<String, dynamic> toJson() => {
        'lot': lot.toJson(),
        'holdingDays': holdingDays,
        'isLongTerm': isLongTerm,
        'unrealizedLossUsd': unrealizedLossUsd,
        'lossPct': lossPct,
        'grossTaxSavingsUsd': grossTaxSavingsUsd,
        'estimatedRoundTripFrictionUsd': estimatedRoundTripFrictionUsd,
        'netTaxAlphaUsd': netTaxAlphaUsd,
        'hasWashSaleRisk': hasWashSaleRisk,
        'washSaleReasons': washSaleReasons,
        'replacements': [for (final r in replacements) r.toJson()],
        'meetsThreshold': meetsThreshold,
      };
}

/// Summary report returned by [analyzeTaxLossHarvesting] (#298).
class TaxLossHarvestingResult {
  final String harvestDate;
  final double minLossDollars;
  final double minLossPct;
  final List<TlhCandidateResult> candidates;
  final double totalHarvestableLossUsd;
  final double totalEstimatedTaxSavingsUsd;
  final double totalFrictionUsd;
  final double totalNetTaxAlphaUsd;
  final int washSaleFlaggedCount;

  const TaxLossHarvestingResult({
    required this.harvestDate,
    required this.minLossDollars,
    required this.minLossPct,
    required this.candidates,
    required this.totalHarvestableLossUsd,
    required this.totalEstimatedTaxSavingsUsd,
    required this.totalFrictionUsd,
    required this.totalNetTaxAlphaUsd,
    required this.washSaleFlaggedCount,
  });

  Map<String, dynamic> toJson() => {
        'harvestDate': harvestDate,
        'minLossDollars': minLossDollars,
        'minLossPct': minLossPct,
        'totalHarvestableLossUsd': totalHarvestableLossUsd,
        'totalEstimatedTaxSavingsUsd': totalEstimatedTaxSavingsUsd,
        'totalFrictionUsd': totalFrictionUsd,
        'totalNetTaxAlphaUsd': totalNetTaxAlphaUsd,
        'washSaleFlaggedCount': washSaleFlaggedCount,
        'candidates': [for (final c in candidates) c.toJson()],
      };
}

/// Default substitute ETF pool when callers do not pass a custom correlation matrix.
const Map<String, List<({String ticker, double corr, LiquidityTier tier})>>
    _kDefaultSubstituteSuggestions = {
  'SPY': [
    (ticker: 'VTI', corr: 0.99, tier: LiquidityTier.ultraLiquidEtf),
    (ticker: 'SCHX', corr: 0.99, tier: LiquidityTier.ultraLiquidEtf),
  ],
  'VOO': [
    (ticker: 'VTI', corr: 0.99, tier: LiquidityTier.ultraLiquidEtf),
    (ticker: 'ITOT', corr: 0.99, tier: LiquidityTier.ultraLiquidEtf),
  ],
  'IVV': [
    (ticker: 'VTI', corr: 0.99, tier: LiquidityTier.ultraLiquidEtf),
    (ticker: 'SCHB', corr: 0.99, tier: LiquidityTier.ultraLiquidEtf),
  ],
  'VTI': [
    (ticker: 'VV', corr: 0.99, tier: LiquidityTier.largeEtfOrStock),
    (ticker: 'SCHX', corr: 0.99, tier: LiquidityTier.ultraLiquidEtf),
  ],
  'QQQ': [
    (ticker: 'VGT', corr: 0.95, tier: LiquidityTier.largeEtfOrStock),
    (ticker: 'IWF', corr: 0.96, tier: LiquidityTier.largeEtfOrStock),
  ],
  'SMH': [
    (ticker: 'XLK', corr: 0.92, tier: LiquidityTier.ultraLiquidEtf),
    (ticker: 'VGT', corr: 0.91, tier: LiquidityTier.largeEtfOrStock),
  ],
  'AGG': [
    (ticker: 'SPAB', corr: 0.98, tier: LiquidityTier.largeEtfOrStock),
    (ticker: 'IUSB', corr: 0.97, tier: LiquidityTier.largeEtfOrStock),
  ],
  'BND': [
    (ticker: 'SPAB', corr: 0.98, tier: LiquidityTier.largeEtfOrStock),
    (ticker: 'GOVT', corr: 0.93, tier: LiquidityTier.ultraLiquidEtf),
  ],
  'VEA': [
    (ticker: 'SPDW', corr: 0.98, tier: LiquidityTier.largeEtfOrStock),
    (ticker: 'SCHF', corr: 0.98, tier: LiquidityTier.largeEtfOrStock),
  ],
};

/// Parses CSV lots: `ticker,acquiredDate,shares,costBasisPerShare,currentPrice[,accountType]`.
List<TaxLotEntry> parseTaxLotsCsv(String rawCsv) {
  final out = <TaxLotEntry>[];
  int seq = 0;
  for (final rawLine in rawCsv.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final parts = line.split(',');
    if (parts.length < 5) continue;
    final ticker = parts[0].trim().toUpperCase();
    final date = parts[1].trim();
    final shares = double.tryParse(parts[2].trim());
    final basis = double.tryParse(parts[3].trim());
    final price = double.tryParse(parts[4].trim());
    if (ticker.isEmpty ||
        shares == null ||
        basis == null ||
        price == null ||
        shares <= 0 ||
        basis < 0 ||
        price < 0) {
      continue;
    }
    final acct = parts.length >= 6 && parts[5].trim().isNotEmpty
        ? parts[5].trim().toLowerCase()
        : 'taxable';
    out.add(
      TaxLotEntry(
        id: 'csv_${seq++}_${ticker}_$date',
        ticker: ticker,
        acquiredDate: date,
        shares: shares,
        costBasisPerShare: basis,
        currentPrice: price,
        accountType: acct,
      ),
    );
  }
  return out;
}

/// Builds a trade-ticket CSV export for actionable TLH candidates.
String buildTlhTradeTicketCsv(TaxLossHarvestingResult result) {
  final buf = StringBuffer()
    ..writeln(
      'Ticker,Account,Acquired,HoldingDays,Term,Shares,LossUSD,TaxSavingsUSD,FrictionUSD,NetAlphaUSD,WashSaleRisk,SuggestedReplacement',
    );
  for (final c in result.candidates.where((c) => c.meetsThreshold)) {
    final repl = c.replacements.isNotEmpty ? c.replacements.first.ticker : '';
    buf.writeln(
      '${c.lot.ticker},${c.lot.accountType},${c.lot.acquiredDate},${c.holdingDays},'
      '${c.isLongTerm ? "LT" : "ST"},${c.lot.shares.toStringAsFixed(4)},'
      '${c.unrealizedLossUsd.toStringAsFixed(2)},${c.grossTaxSavingsUsd.toStringAsFixed(2)},'
      '${c.estimatedRoundTripFrictionUsd.toStringAsFixed(2)},${c.netTaxAlphaUsd.toStringAsFixed(2)},'
      '${c.hasWashSaleRisk ? "YES" : "NO"},$repl',
    );
  }
  return buf.toString();
}

/// Default starter lots demonstrating wash-sale detection and substitution.
List<TaxLotEntry> defaultSampleTaxLots() => const [
      TaxLotEntry(
        id: 'lot_spy_1',
        ticker: 'SPY',
        acquiredDate: '2025-09-10',
        shares: 60,
        costBasisPerShare: 585.0,
        currentPrice: 530.0,
        accountType: 'taxable',
        liquidityTier: LiquidityTier.ultraLiquidEtf,
      ),
      TaxLotEntry(
        id: 'lot_smh_1',
        ticker: 'SMH',
        acquiredDate: '2024-07-15',
        shares: 100,
        costBasisPerShare: 265.0,
        currentPrice: 228.0,
        accountType: 'taxable',
        liquidityTier: LiquidityTier.midCap,
      ),
      TaxLotEntry(
        id: 'lot_bnd_1',
        ticker: 'BND',
        acquiredDate: '2023-05-01',
        shares: 300,
        costBasisPerShare: 76.5,
        currentPrice: 71.8,
        accountType: 'taxable',
        liquidityTier: LiquidityTier.ultraLiquidEtf,
      ),
    ];

/// Scans [lots] for harvestable losses, runs ±30-day wash-sale checks across
/// [recentOrPlannedPurchases] (including substantially-identical groups and
/// cross-account IRAs), and ranks substitute ETFs net of liquidity friction.
TaxLossHarvestingResult analyzeTaxLossHarvesting({
  required List<TaxLotEntry> lots,
  required String harvestDate,
  List<WashSaleActivity> recentOrPlannedPurchases = const [],
  Map<String, List<String>> substantiallyIdenticalGroups =
      kDefaultSubstantiallyIdenticalGroups,
  Map<String, Map<String, double>>? candidateCorrelations,
  double minLossDollars = 500.0,
  double minLossPct = 3.0,
  double shortTermTaxPct = 32.0,
  double longTermTaxPct = 15.0,
  double stateTaxPct = 5.0,
}) {
  final hDate = _parseIsoDate(harvestDate) ?? DateTime.now();
  final groupByTicker = <String, String>{};
  substantiallyIdenticalGroups.forEach((group, tickers) {
    for (final t in tickers) {
      groupByTicker[t.trim().toUpperCase()] = group;
    }
  });

  String groupFor(TaxLotEntry lot) =>
      lot.groupOverride?.trim().toUpperCase() ??
      groupByTicker[lot.ticker] ??
      lot.ticker;

  final stRate = ((shortTermTaxPct + stateTaxPct).clamp(0.0, 65.0)) / 100.0;
  final ltRate = ((longTermTaxPct + stateTaxPct).clamp(0.0, 65.0)) / 100.0;

  final candidates = <TlhCandidateResult>[];
  double totalLoss = 0.0;
  double totalSavings = 0.0;
  double totalFriction = 0.0;
  double totalNetAlpha = 0.0;
  int flagged = 0;

  for (final lot in lots) {
    if (lot.accountType.toLowerCase() != 'taxable') continue;
    final gl = lot.unrealizedGainLoss;
    if (gl >= 0) continue; // Not a loss lot.
    final lossUsd = -gl;
    final lossPct = -lot.unrealizedLossPct;
    final acq = _parseIsoDate(lot.acquiredDate) ?? hDate;
    final holdingDays = math.max(0, hDate.difference(acq).inDays);
    final isLt = holdingDays > 365;
    final taxRate = isLt ? ltRate : stRate;
    final grossTaxSavings = lossUsd * taxRate;

    // Wash-sale check: ±30 calendar days inclusive across ALL accounts.
    final lotGroup = groupFor(lot);
    final washReasons = <String>[];
    for (final tx in recentOrPlannedPurchases) {
      final txDate = _parseIsoDate(tx.date);
      if (txDate == null) continue;
      final diffDays = txDate.difference(hDate).inDays.abs();
      if (diffDays > 30) continue;
      final txTicker = tx.ticker.trim().toUpperCase();
      final txGroup = groupByTicker[txTicker] ?? txTicker;
      if (txTicker == lot.ticker || txGroup == lotGroup) {
        final acctNote = tx.accountType.toLowerCase() != 'taxable'
            ? ' (${tx.accountType.toUpperCase()} cross-account — permanently disallowed)'
            : '';
        washReasons.add(
          '${tx.ticker} buy on ${tx.date} (${diffDays}d from harvest)$acctNote',
        );
      }
    }
    final hasWash = washReasons.isNotEmpty;

    // Substitutes: filter out same ticker & same substantially-identical group.
    final repl = <ReplacementCandidate>[];
    final corrMap = candidateCorrelations?[lot.ticker];
    if (corrMap != null && corrMap.isNotEmpty) {
      final entries = corrMap.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final e in entries) {
        final cand = e.key.trim().toUpperCase();
        if (cand == lot.ticker || (groupByTicker[cand] ?? cand) == lotGroup) {
          continue;
        }
        final tier = LiquidityTier.largeEtfOrStock;
        final rtCost = lot.marketValue *
            ((lot.liquidityTier.defaultOneWayBps + tier.defaultOneWayBps) / 10000.0);
        repl.add(
          ReplacementCandidate(
            ticker: cand,
            correlation: e.value,
            oneWayFrictionBps: tier.defaultOneWayBps,
            estimatedRoundTripCostUsd: rtCost,
          ),
        );
        if (repl.length >= 3) break;
      }
    } else {
      final defaults = _kDefaultSubstituteSuggestions[lot.ticker] ?? const [];
      for (final d in defaults) {
        if (d.ticker == lot.ticker ||
            (groupByTicker[d.ticker] ?? d.ticker) == lotGroup) {
          continue;
        }
        final rtCost = lot.marketValue *
            ((lot.liquidityTier.defaultOneWayBps + d.tier.defaultOneWayBps) / 10000.0);
        repl.add(
          ReplacementCandidate(
            ticker: d.ticker,
            correlation: d.corr,
            oneWayFrictionBps: d.tier.defaultOneWayBps,
            estimatedRoundTripCostUsd: rtCost,
          ),
        );
      }
    }

    final bestFriction = repl.isNotEmpty
        ? repl.first.estimatedRoundTripCostUsd
        : lot.marketValue * (lot.liquidityTier.defaultOneWayBps * 2.0 / 10000.0);
    final netAlpha = grossTaxSavings - bestFriction;
    final meets = lossUsd >= minLossDollars && lossPct >= minLossPct;

    if (meets) {
      totalLoss += lossUsd;
      totalSavings += grossTaxSavings;
      totalFriction += bestFriction;
      totalNetAlpha += netAlpha;
      if (hasWash) flagged++;
    }

    candidates.add(
      TlhCandidateResult(
        lot: lot,
        holdingDays: holdingDays,
        isLongTerm: isLt,
        unrealizedLossUsd: lossUsd,
        lossPct: lossPct,
        grossTaxSavingsUsd: grossTaxSavings,
        estimatedRoundTripFrictionUsd: bestFriction,
        netTaxAlphaUsd: netAlpha,
        hasWashSaleRisk: hasWash,
        washSaleReasons: washReasons,
        replacements: repl,
        meetsThreshold: meets,
      ),
    );
  }

  candidates.sort((a, b) => b.netTaxAlphaUsd.compareTo(a.netTaxAlphaUsd));

  return TaxLossHarvestingResult(
    harvestDate: harvestDate,
    minLossDollars: minLossDollars,
    minLossPct: minLossPct,
    candidates: candidates,
    totalHarvestableLossUsd: totalLoss,
    totalEstimatedTaxSavingsUsd: totalSavings,
    totalFrictionUsd: totalFriction,
    totalNetTaxAlphaUsd: totalNetAlpha,
    washSaleFlaggedCount: flagged,
  );
}

DateTime? _parseIsoDate(String raw) {
  final parts = raw.trim().split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime.utc(y, m, d);
}
