part of 'factor_xray_engine.dart';

// ---------------------------------------------------------------------------
// Stage 2: Cached ETF / Fund Holdings Overlap Plan & Look-Through Evaluator
// ---------------------------------------------------------------------------

/// Builds the weight-independent Stage-2 [HoldingsOverlapPlan] across
/// [fundTickers].
///
/// Constituents are matched across funds via shared ISIN, shared CUSIP, or
/// normalized uppercase ticker (with optional [tickerAliases]).
HoldingsOverlapPlan prepareHoldingsOverlapPlan({
  required List<String> fundTickers,
  required Map<String, FundHoldingsProfile> profiles,
  Map<String, String> tickerAliases = const {},
}) {
  if (fundTickers.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'fundTickers',
      message: 'At least one fund ticker is required for overlap analysis.',
    );
  }

  final normalizedFunds = <String>[];
  final seen = <String>{};
  for (final raw in fundTickers) {
    final t = raw.trim().toUpperCase();
    if (t.isNotEmpty && seen.add(t)) {
      normalizedFunds.add(t);
    }
  }
  final upperProfiles = <String, FundHoldingsProfile>{
    for (final e in profiles.entries) e.key.trim().toUpperCase(): e.value,
  };
  final upperAliases = <String, String>{
    for (final e in tickerAliases.entries)
      e.key.trim().toUpperCase(): e.value.trim().toUpperCase(),
  };

  // Canonicalize identifiers across all funds via ISIN / CUSIP / alias union-find.
  final idToCanonical = <String, String>{};
  final tickerCanonical = <String, String>{};

  String resolveKey(FundConstituent c) {
    final rawTicker = c.ticker.trim().toUpperCase();
    final aliasedTicker = upperAliases[rawTicker] ?? rawTicker;
    final isin = _cleanId(c.isin);
    final cusip = _cleanId(c.cusip);

    String? key;
    if (isin != null && idToCanonical.containsKey('ISIN:$isin')) {
      key = idToCanonical['ISIN:$isin'];
    } else if (cusip != null && idToCanonical.containsKey('CUSIP:$cusip')) {
      key = idToCanonical['CUSIP:$cusip'];
    } else if (aliasedTicker.isNotEmpty &&
        tickerCanonical.containsKey(aliasedTicker)) {
      key = tickerCanonical[aliasedTicker];
    }

    key ??= aliasedTicker.isNotEmpty
        ? aliasedTicker
        : (isin != null ? 'ISIN:$isin' : 'CUSIP:${cusip ?? 'UNKNOWN'}');

    if (isin != null) idToCanonical.putIfAbsent('ISIN:$isin', () => key!);
    if (cusip != null) idToCanonical.putIfAbsent('CUSIP:$cusip', () => key!);
    if (aliasedTicker.isNotEmpty) {
      tickerCanonical.putIfAbsent(aliasedTicker, () => key!);
    }
    return key;
  }

  final holdingsByFund = <String, Map<String, _NormalizedConstituent>>{};
  final coverageByFund = <String, FundCoverageInfo>{};
  final impliedDurationByFund = <String, double>{};
  final impliedSpreadBpsByFund = <String, double>{};

  for (final ft in normalizedFunds) {
    final profile = upperProfiles[ft];
    if (profile == null || profile.holdings.isEmpty) {
      holdingsByFund[ft] = const {};
      coverageByFund[ft] = FundCoverageInfo(
        fundTicker: ft,
        holdingCount: 0,
        disclosedWeight: 0.0,
        missingWeight: 1.0,
        isMissingProfile: true,
        isPartialDisclosure: false,
        isGrossExposureOver100: false,
        asOfDate: profile?.asOfDate,
        source: profile?.source,
      );
      continue;
    }

    final merged = <String, _NormalizedConstituent>{};
    var disclosed = 0.0;
    var durNum = 0.0;
    var durDen = 0.0;
    var sprNum = 0.0;
    var sprDen = 0.0;

    for (final c in profile.holdings) {
      if (!c.weight.isFinite || c.weight < 0) {
        throw ToolValidationException(
          code: ToolErrorCodes.weightsSumInvalid,
          field: 'profiles.$ft.${c.ticker}',
          message: 'Constituent weight must be finite and non-negative.',
        );
      }
      if (c.weight == 0.0) continue;
      final key = resolveKey(c);
      final dispTicker =
          (upperAliases[c.ticker.trim().toUpperCase()] ?? c.ticker.trim().toUpperCase());
      final existing = merged[key];
      if (existing == null) {
        merged[key] = _NormalizedConstituent(
          canonicalKey: key,
          ticker: dispTicker.isNotEmpty ? dispTicker : key,
          name: c.name,
          weight: c.weight,
          sector: c.sector,
          assetClass: c.assetClass,
          modifiedDurationYears: c.modifiedDurationYears,
          creditSpreadBps: c.creditSpreadBps,
        );
      } else {
        merged[key] = _NormalizedConstituent(
          canonicalKey: key,
          ticker: existing.ticker,
          name: existing.name.isNotEmpty ? existing.name : c.name,
          weight: existing.weight + c.weight,
          sector: existing.sector ?? c.sector,
          assetClass: existing.assetClass ?? c.assetClass,
          modifiedDurationYears:
              existing.modifiedDurationYears ?? c.modifiedDurationYears,
          creditSpreadBps: existing.creditSpreadBps ?? c.creditSpreadBps,
        );
      }
      disclosed += c.weight;
      if (c.modifiedDurationYears != null && c.modifiedDurationYears!.isFinite) {
        durNum += c.weight * c.modifiedDurationYears!;
        durDen += c.weight;
      }
      if (c.creditSpreadBps != null && c.creditSpreadBps!.isFinite) {
        sprNum += c.weight * c.creditSpreadBps!;
        sprDen += c.weight;
      }
    }

    if (durDen > 1e-12) impliedDurationByFund[ft] = durNum / durDen;
    if (sprDen > 1e-12) impliedSpreadBpsByFund[ft] = sprNum / sprDen;

    holdingsByFund[ft] = merged;
    coverageByFund[ft] = FundCoverageInfo(
      fundTicker: ft,
      holdingCount: merged.length,
      disclosedWeight: disclosed,
      missingWeight: math.max(0.0, 1.0 - disclosed),
      isMissingProfile: merged.isEmpty,
      isPartialDisclosure: merged.isNotEmpty && disclosed < 0.95,
      isGrossExposureOver100: disclosed > 1.05,
      asOfDate: profile.asOfDate,
      source: profile.source,
    );
  }

  // Pairwise fund-level overlap matrix (independent of portfolio weights).
  final n = normalizedFunds.length;
  final matrix = List.generate(n, (_) => List<double>.filled(n, 0.0));
  final pairs = <FundPairOverlap>[];

  for (int i = 0; i < n; i++) {
    final ftA = normalizedFunds[i];
    final mapA = holdingsByFund[ftA]!;
    matrix[i][i] = mapA.isEmpty ? 0.0 : 1.0;

    for (int j = i + 1; j < n; j++) {
      final ftB = normalizedFunds[j];
      final mapB = holdingsByFund[ftB]!;
      if (mapA.isEmpty || mapB.isEmpty) continue;

      final smaller = mapA.length <= mapB.length ? mapA : mapB;
      final larger = mapA.length <= mapB.length ? mapB : mapA;

      var weightedOverlap = 0.0;
      final shared = <SharedHoldingItem>[];
      for (final entry in smaller.entries) {
        final other = larger[entry.key];
        if (other == null) continue;
        final cA = mapA[entry.key]!;
        final cB = mapB[entry.key]!;
        final ov = math.min(cA.weight, cB.weight);
        weightedOverlap += ov;
        shared.add(SharedHoldingItem(
          canonicalKey: entry.key,
          ticker: cA.ticker.isNotEmpty ? cA.ticker : cB.ticker,
          name: cA.name.isNotEmpty ? cA.name : cB.name,
          weightInA: cA.weight,
          weightInB: cB.weight,
          overlapWeight: ov,
        ));
      }

      shared.sort((a, b) => b.overlapWeight.compareTo(a.overlapWeight));
      final unionCount = mapA.length + mapB.length - shared.length;
      final jaccard = unionCount > 0 ? shared.length / unionCount : 0.0;

      matrix[i][j] = weightedOverlap;
      matrix[j][i] = weightedOverlap;

      pairs.add(FundPairOverlap(
        fundA: ftA,
        fundB: ftB,
        weightedOverlap: weightedOverlap,
        jaccardOverlap: jaccard,
        sharedCount: shared.length,
        unionCount: unionCount,
        severity: OverlapSeverity.fromWeightedOverlap(weightedOverlap),
        topSharedHoldings: shared.take(10).toList(),
      ));
    }
  }

  pairs.sort((a, b) => b.weightedOverlap.compareTo(a.weightedOverlap));

  return HoldingsOverlapPlan._(
    fundTickers: normalizedFunds,
    coverageByFund: coverageByFund,
    pairwiseOverlapMatrix: matrix,
    pairwiseOverlaps: pairs,
    holdingsByFund: holdingsByFund,
    impliedDurationByFund: impliedDurationByFund,
    impliedSpreadBpsByFund: impliedSpreadBpsByFund,
  );
}

/// Evaluates look-through holdings, HHI / effective holdings, duplicate exposure,
/// sector/asset-class rollup, and overlap flags for portfolio [weights].
HoldingsOverlapResult evaluateHoldingsOverlap(
  HoldingsOverlapPlan plan,
  Map<String, double> weights, {
  bool normalizeWeights = false,
  double duplicateHoldingThreshold = 0.05,
  double concentrationThreshold = 0.10,
}) {
  final normW = _validateAndPrepareWeights(weights, normalize: normalizeWeights);
  final activeFunds = [
    for (final e in normW.entries)
      if (e.value > 0) e.key,
  ];

  // Aggregate look-through holdings across active funds.
  final aggWeight = <String, double>{};
  final aggContrib = <String, Map<String, double>>{};
  final aggMeta = <String, _NormalizedConstituent>{};
  final aggExpanded = <String, bool>{};
  final sectorWeights = <String, double>{};
  final assetClassWeights = <String, double>{};

  var totalDisclosed = 0.0;
  var totalUndisclosed = 0.0;
  var anyHasSector = false;
  var anyHasAssetClass = false;
  var unclassifiedSector = 0.0;
  var unclassifiedAssetClass = 0.0;

  final flags = <XrayFlag>[];

  for (final ft in activeFunds) {
    final wFund = normW[ft]!;
    final cov = plan.coverageByFund[ft];
    final constituents = plan._holdingsByFund[ft];

    if (cov == null || cov.isMissingProfile || constituents == null || constituents.isEmpty) {
      totalUndisclosed += wFund;
      final key = 'UNEXPANDED:$ft';
      aggWeight[key] = (aggWeight[key] ?? 0.0) + wFund;
      aggContrib.putIfAbsent(key, () => {})[ft] = wFund;
      aggMeta[key] = _NormalizedConstituent(
        canonicalKey: key,
        ticker: ft,
        name: '$ft (unexpanded)',
        weight: 1.0,
      );
      aggExpanded[key] = false;
      flags.add(XrayFlag(
        code: OverlapFlagCode.missingHoldings,
        severity: 'info',
        tickers: [ft],
        value: wFund,
        message: 'No constituent holdings profile supplied for $ft.',
      ));
      continue;
    }

    if (cov.isPartialDisclosure) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.partialDisclosure,
        severity: 'warning',
        tickers: [ft],
        value: cov.disclosedWeight,
        message:
            '$ft discloses ${(cov.disclosedWeight * 100).toStringAsFixed(1)}% of holdings; overlap may be understated.',
      ));
    }
    if (cov.isGrossExposureOver100) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.grossExposureOver100,
        severity: 'warning',
        tickers: [ft],
        value: cov.disclosedWeight,
        message:
            '$ft constituent weights sum to ${(cov.disclosedWeight * 100).toStringAsFixed(1)}% (> 105%, gross/leveraged).',
      ));
    }

    totalDisclosed += wFund * cov.disclosedWeight;
    totalUndisclosed += wFund * cov.missingWeight;

    for (final c in constituents.values) {
      final eff = wFund * c.weight;
      final key = c.canonicalKey;
      aggWeight[key] = (aggWeight[key] ?? 0.0) + eff;
      final contrib = aggContrib.putIfAbsent(key, () => {});
      contrib[ft] = (contrib[ft] ?? 0.0) + eff;
      aggExpanded[key] = true;
      aggMeta.putIfAbsent(key, () => c);

      final sec = c.sector?.trim();
      if (sec != null && sec.isNotEmpty) {
        anyHasSector = true;
        sectorWeights[sec] = (sectorWeights[sec] ?? 0.0) + eff;
      } else {
        unclassifiedSector += eff;
      }

      final ac = c.assetClass?.trim();
      if (ac != null && ac.isNotEmpty) {
        anyHasAssetClass = true;
        assetClassWeights[ac] = (assetClassWeights[ac] ?? 0.0) + eff;
      } else {
        unclassifiedAssetClass += eff;
      }
    }
  }

  if (anyHasSector && unclassifiedSector > 1e-12) {
    sectorWeights['Unclassified'] = unclassifiedSector;
  }
  if (anyHasAssetClass && unclassifiedAssetClass > 1e-12) {
    assetClassWeights['Unclassified'] = unclassifiedAssetClass;
  }

  final lookThrough = <LookThroughHolding>[];
  var duplicateExposureWeight = 0.0;
  var disclosedHhi = 0.0;
  var disclosedCount = 0;

  for (final entry in aggWeight.entries) {
    final key = entry.key;
    final eff = entry.value;
    final contrib = aggContrib[key]!;
    final meta = aggMeta[key]!;
    final isExpanded = aggExpanded[key] ?? false;
    final isDuplicate = isExpanded && contrib.length >= 2;
    if (isExpanded) {
      disclosedCount++;
      if (isDuplicate) duplicateExposureWeight += eff;
      if (totalDisclosed > 1e-12) {
        final share = eff / totalDisclosed;
        disclosedHhi += share * share;
      }
    }

    lookThrough.add(LookThroughHolding(
      canonicalKey: key,
      ticker: meta.ticker,
      name: meta.name,
      effectiveWeight: eff,
      fundContributions: contrib,
      fundCount: contrib.length,
      isDuplicate: isDuplicate,
      isExpanded: isExpanded,
      sector: meta.sector,
      assetClass: meta.assetClass,
    ));
  }

  lookThrough.sort((a, b) => b.effectiveWeight.compareTo(a.effectiveWeight));

  final disclosedEffectiveHoldings =
      disclosedHhi > 1e-12 ? 1.0 / disclosedHhi : 0.0;
  final duplicateRatio =
      totalDisclosed > 1e-12 ? duplicateExposureWeight / totalDisclosed : 0.0;

  // Decorate active pairwise overlaps with effective portfolio duplicate weight.
  final activePairs = <FundPairOverlap>[];
  for (final pair in plan.pairwiseOverlaps) {
    final wA = normW[pair.fundA] ?? 0.0;
    final wB = normW[pair.fundB] ?? 0.0;
    if (wA <= 0 || wB <= 0) continue;

    final mapA = plan._holdingsByFund[pair.fundA]!;
    final mapB = plan._holdingsByFund[pair.fundB]!;
    final smaller = mapA.length <= mapB.length ? mapA : mapB;
    final larger = mapA.length <= mapB.length ? mapB : mapA;
    var effPairOv = 0.0;
    for (final entry in smaller.entries) {
      if (!larger.containsKey(entry.key)) continue;
      effPairOv += math.min(
        wA * mapA[entry.key]!.weight,
        wB * mapB[entry.key]!.weight,
      );
    }

    final decorated = pair.withEffectivePortfolioOverlap(effPairOv);
    activePairs.add(decorated);

    if (decorated.severity == OverlapSeverity.redundant) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.redundantFundPair,
        severity: 'critical',
        tickers: [pair.fundA, pair.fundB],
        value: pair.weightedOverlap,
        message:
            '${pair.fundA} and ${pair.fundB} overlap by ${(pair.weightedOverlap * 100).toStringAsFixed(1)}% (redundant).',
      ));
    } else if (decorated.severity == OverlapSeverity.high) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.highOverlapPair,
        severity: 'warning',
        tickers: [pair.fundA, pair.fundB],
        value: pair.weightedOverlap,
        message:
            '${pair.fundA} and ${pair.fundB} overlap by ${(pair.weightedOverlap * 100).toStringAsFixed(1)}% (high).',
      ));
    }
  }

  // Flag concentrated and heavily duplicated look-through holdings.
  for (final h in lookThrough) {
    if (!h.isExpanded) continue;
    if (h.effectiveWeight >= concentrationThreshold) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.hiddenConcentration,
        severity: h.isDuplicate ? 'warning' : 'info',
        tickers: [h.ticker, ...h.fundContributions.keys],
        value: h.effectiveWeight,
        message:
            '${h.ticker} represents ${(h.effectiveWeight * 100).toStringAsFixed(1)}% look-through weight across ${h.fundCount} fund(s).',
      ));
    }
    if (h.isDuplicate && h.effectiveWeight >= duplicateHoldingThreshold) {
      flags.add(XrayFlag(
        code: OverlapFlagCode.duplicateHolding,
        severity: 'info',
        tickers: [h.ticker, ...h.fundContributions.keys],
        value: h.effectiveWeight,
        message:
            '${h.ticker} is duplicated across ${h.fundCount} funds (${(h.effectiveWeight * 100).toStringAsFixed(1)}% total).',
      ));
    }
  }

  return HoldingsOverlapResult(
    normalizedWeights: normW,
    nominalFundCount: activeFunds.length,
    totalDisclosedHoldingsCount: disclosedCount,
    totalDisclosedWeight: totalDisclosed,
    totalUndisclosedWeight: totalUndisclosed,
    duplicateExposureWeight: duplicateExposureWeight,
    duplicateExposureRatio: duplicateRatio,
    disclosedHhi: disclosedHhi,
    disclosedEffectiveHoldings: disclosedEffectiveHoldings,
    lookThroughHoldings: lookThrough,
    topOverlappingPairs: activePairs,
    pairwiseOverlapMatrix: plan.pairwiseOverlapMatrix,
    matrixFundTickers: plan.fundTickers,
    coverageByFund: plan.coverageByFund,
    sectorWeights: sectorWeights,
    assetClassWeights: assetClassWeights,
    flags: flags,
  );
}

