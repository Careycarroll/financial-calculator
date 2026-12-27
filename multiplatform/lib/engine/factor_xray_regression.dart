part of 'factor_xray_engine.dart';

// ---------------------------------------------------------------------------
// Stage 1: Cached Factor Regression Plan & Fast Weight Evaluator
// ---------------------------------------------------------------------------

/// Builds the weight-independent Stage-1 [FactorXrayPlan] across [funds] on
/// their shared aligned date window.
///
/// Optional [durationCreditSeries] enables `duration` and `credit` factors. If
/// omitted or lacking usable overlap, those factors are recorded in
/// [FactorXrayPlan.unavailableFactors] rather than filled with zeros.
FactorXrayPlan prepareFactorXrayPlan({
  required List<FactorFund> funds,
  required List<FactorObservation> factorSeries,
  List<DurationCreditObservation>? durationCreditSeries,
  double? durationProxyYears,
  double? creditSpreadDurationYears,
  bool includeInvestmentFactor = true,
  String? startDate,
  String? endDate,
  Map<String, FactorDefinition> definitions = const {},
}) {
  ToolValidation.validateDateRange(startDate, endDate);
  if (funds.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientAssets,
      field: 'funds',
      message: 'At least one fund is required for factor X-ray.',
    );
  }
  if (factorSeries.isEmpty) {
    throw const ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'factorSeries',
      message: 'Factor return series must not be empty.',
    );
  }

  final seenTickers = <String>{};
  final tickers = <String>[];
  final fundRetMaps = <Map<String, double>>[];
  final originalCounts = <int>[];
  for (final f in funds) {
    final t = f.ticker.trim().toUpperCase();
    if (t.isEmpty) {
      throw const ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'funds.ticker',
        message: 'Fund ticker must not be empty.',
      );
    }
    if (!seenTickers.add(t)) {
      throw ToolValidationException(
        code: ToolErrorCodes.invalidBounds,
        field: 'funds.$t',
        message: 'Duplicate fund ticker "$t" in prepareFactorXrayPlan.',
      );
    }
    tickers.add(t);
    fundRetMaps.add({for (final pt in f.returns) pt.date: pt.ret});
    originalCounts.add(f.returns.length);
  }

  final ffMap = <String, FactorObservation>{
    for (final f in factorSeries)
      if ((startDate == null || f.date.compareTo(startDate) >= 0) &&
          (endDate == null || f.date.compareTo(endDate) <= 0))
        f.date: f,
  };

  final dcMap = <String, DurationCreditObservation>{};
  bool hasAnyDuration = false;
  bool hasAnyCredit = false;
  if (durationCreditSeries != null) {
    for (final obs in durationCreditSeries) {
      if (startDate != null && obs.date.compareTo(startDate) < 0) continue;
      if (endDate != null && obs.date.compareTo(endDate) > 0) continue;
      dcMap[obs.date] = obs;
      if (obs.duration != null && obs.duration!.isFinite) hasAnyDuration = true;
      if (obs.credit != null && obs.credit!.isFinite) hasAnyCredit = true;
    }
  }

  final unavailable = <XrayFactorKind, FactorUnavailableReason>{};
  if (!hasAnyDuration) {
    unavailable[XrayFactorKind.duration] = FactorUnavailableReason.noSeries;
  }
  if (!hasAnyCredit) {
    unavailable[XrayFactorKind.credit] = FactorUnavailableReason.noSeries;
  }

  final candidateFactors = <XrayFactorKind>[
    XrayFactorKind.market,
    XrayFactorKind.size,
    XrayFactorKind.value,
    XrayFactorKind.quality,
    if (includeInvestmentFactor) XrayFactorKind.investment,
    XrayFactorKind.momentum,
  ];

  // Common dates shared by all funds and the Fama-French series.
  var baseDates = ffMap.keys
      .where((d) => fundRetMaps.every((m) => m.containsKey(d)))
      .toList()
    ..sort();

  // Include duration / credit only when non-null overlap preserves a valid sample.
  final activeFactors = List<XrayFactorKind>.from(candidateFactors);
  if (hasAnyDuration || hasAnyCredit) {
    final withBoth = (hasAnyDuration && hasAnyCredit)
        ? baseDates
            .where((d) =>
                dcMap[d]?.duration != null &&
                dcMap[d]!.duration!.isFinite &&
                dcMap[d]?.credit != null &&
                dcMap[d]!.credit!.isFinite)
            .toList()
        : null;

    if (withBoth != null && withBoth.length > candidateFactors.length + 4) {
      activeFactors
        ..add(XrayFactorKind.duration)
        ..add(XrayFactorKind.credit);
      baseDates = withBoth;
    } else {
      if (hasAnyDuration) {
        final withDur = baseDates
            .where((d) => dcMap[d]?.duration != null && dcMap[d]!.duration!.isFinite)
            .toList();
        if (withDur.length > activeFactors.length + 3) {
          activeFactors.add(XrayFactorKind.duration);
          baseDates = withDur;
        } else {
          unavailable[XrayFactorKind.duration] =
              FactorUnavailableReason.insufficientOverlap;
        }
      }
      if (hasAnyCredit) {
        final withCred = baseDates
            .where((d) => dcMap[d]?.credit != null && dcMap[d]!.credit!.isFinite)
            .toList();
        if (withCred.length > activeFactors.length + 3) {
          activeFactors.add(XrayFactorKind.credit);
          baseDates = withCred;
        } else {
          unavailable[XrayFactorKind.credit] =
              FactorUnavailableReason.insufficientOverlap;
        }
      }
    }
  }

  // Drop any factor that is strictly constant over the aligned window so
  // (X^T X) never blows up unnecessarily (e.g., flat credit spread).
  double factorValueAt(XrayFactorKind kind, String date) {
    switch (kind) {
      case XrayFactorKind.duration:
        return dcMap[date]!.duration!;
      case XrayFactorKind.credit:
        return dcMap[date]!.credit!;
      default:
        return ffMap[date]!.valueFor(kind.key);
    }
  }

  final finalFactors = <XrayFactorKind>[];
  for (final fk in activeFactors) {
    if (baseDates.isEmpty) break;
    final firstVal = factorValueAt(fk, baseDates.first);
    var varianceAccum = 0.0;
    for (final d in baseDates) {
      final diff = factorValueAt(fk, d) - firstVal;
      varianceAccum += diff * diff;
    }
    if (varianceAccum <= 1e-18) {
      unavailable[fk] = FactorUnavailableReason.constantFactor;
    } else {
      finalFactors.add(fk);
    }
  }

  final t = baseDates.length;
  final m = funds.length;
  final k = finalFactors.length;
  if (t <= k + 2) {
    throw ToolValidationException(
      code: ToolErrorCodes.insufficientObservations,
      field: 'funds',
      message:
          'Need > ${k + 2} overlapping months across funds and factors (found $t).',
    );
  }

  // Build X (T x (K+1)) and Y (T x M excess returns).
  final x = List.generate(t, (_) => List<double>.filled(k + 1, 0.0));
  final y = List.generate(t, (_) => List<double>.filled(m, 0.0));
  final fCols = List.generate(k, (_) => List<double>.filled(t, 0.0));
  final meanY = List<double>.filled(m, 0.0);

  for (int row = 0; row < t; row++) {
    final d = baseDates[row];
    final ff = ffMap[d]!;
    x[row][0] = 1.0;
    for (int j = 0; j < k; j++) {
      final v = factorValueAt(finalFactors[j], d);
      x[row][j + 1] = v;
      fCols[j][row] = v;
    }
    for (int i = 0; i < m; i++) {
      final ex = fundRetMaps[i][d]! - ff.rf;
      y[row][i] = ex;
      meanY[i] += ex;
    }
  }
  for (int i = 0; i < m; i++) {
    meanY[i] /= t;
  }

  final xt = matrixTranspose(x);
  final xtx = matrixMultiply(xt, x);
  late final List<List<double>> xtxInv;
  try {
    xtxInv = invertMatrix(xtx);
  } on StateError catch (e) {
    throw ToolValidationException(
      code: ToolErrorCodes.negativeVariance,
      field: 'factorSeries',
      message: 'Factor matrix is collinear or near-singular: ${e.message}',
    );
  }
  final xty = matrixMultiply(xt, y);
  final betaMat = matrixMultiply(xtxInv, xty); // (K+1) x M

  final alphaMonthlyByFund = List<double>.generate(m, (i) => betaMat[0][i]);
  final betasByFund = List.generate(
    m,
    (i) => List<double>.generate(k, (j) => betaMat[j + 1][i]),
  );

  // Residuals E = Y - X * B (T x M) and cross-products E^T E and C_y.
  final residuals = List.generate(t, (_) => List<double>.filled(m, 0.0));
  final centeredY = List.generate(t, (_) => List<double>.filled(m, 0.0));
  for (int row = 0; row < t; row++) {
    for (int i = 0; i < m; i++) {
      var yHat = betaMat[0][i];
      for (int j = 0; j < k; j++) {
        yHat += betaMat[j + 1][i] * x[row][j + 1];
      }
      residuals[row][i] = y[row][i] - yHat;
      centeredY[row][i] = y[row][i] - meanY[i];
    }
  }

  final ete = _symmetricCrossProduct(residuals, t, m);
  final centeredYty = _symmetricCrossProduct(centeredY, t, m);

  // Factor monthly means & sample covariance matrix Sigma_f (denom T - 1).
  final factorMeans = List<double>.filled(k, 0.0);
  for (int j = 0; j < k; j++) {
    factorMeans[j] = fCols[j].reduce((a, b) => a + b) / t;
  }
  final factorCov = List.generate(k, (_) => List<double>.filled(k, 0.0));
  final covDenom = math.max(1, t - 1);
  for (int j = 0; j < k; j++) {
    for (int l = j; l < k; l++) {
      var acc = 0.0;
      for (int row = 0; row < t; row++) {
        acc += (fCols[j][row] - factorMeans[j]) * (fCols[l][row] - factorMeans[l]);
      }
      final c = acc / covDenom;
      factorCov[j][l] = c;
      factorCov[l][j] = c;
    }
  }

  final df = t - k - 1;
  final fundSummaries = <FundFactorSummary>[];
  final planFlags = <XrayFlag>[];
  for (int i = 0; i < m; i++) {
    final rss = ete[i][i];
    final tss = centeredYty[i][i];
    final r2 = tss > 0 ? math.max(0.0, 1.0 - rss / tss) : 0.0;
    final rse = math.sqrt(math.max(0.0, rss / math.max(1, df)));
    final aMo = alphaMonthlyByFund[i];
    fundSummaries.add(FundFactorSummary(
      ticker: tickers[i],
      name: funds[i].name,
      originalMonths: originalCounts[i],
      commonMonths: t,
      alphaMonthly: aMo,
      alphaAnnualized: _annualizeMonthlyAlpha(aMo),
      rSquared: r2,
      residualStdErr: rse,
      betas: {
        for (int j = 0; j < k; j++) finalFactors[j]: betasByFund[i][j],
      },
    ));
    if (originalCounts[i] > 0 && t < originalCounts[i] * 0.75) {
      planFlags.add(XrayFlag(
        code: OverlapFlagCode.shortCommonWindow,
        severity: 'info',
        tickers: [tickers[i]],
        value: t.toDouble(),
        message:
            'Common window ($t mo) dropped ${originalCounts[i] - t} months from ${tickers[i]}.',
      ));
    }
  }
  if (t < 24) {
    planFlags.add(XrayFlag(
      code: OverlapFlagCode.shortCommonWindow,
      severity: 'warning',
      value: t.toDouble(),
      message:
          'Only $t common monthly observations (< 24); factor loadings may be noisy.',
    ));
  }
  for (final entry in unavailable.entries) {
    planFlags.add(XrayFlag(
      code: OverlapFlagCode.factorUnavailable,
      severity: 'info',
      message: '${entry.key.label} factor unavailable: ${entry.value.description}.',
    ));
  }

  return FactorXrayPlan._(
    tickers: tickers,
    tickerToIndex: {for (int i = 0; i < m; i++) tickers[i]: i},
    activeFactors: finalFactors,
    unavailableFactors: unavailable,
    definitions: definitions,
    sampleMonths: t,
    degreesOfFreedom: df,
    startDate: baseDates.first,
    endDate: baseDates.last,
    fundSummaries: fundSummaries,
    durationProxyYears: durationProxyYears,
    creditSpreadDurationYears: creditSpreadDurationYears,
    planFlags: planFlags,
    alphaMonthlyByFund: alphaMonthlyByFund,
    betasByFund: betasByFund,
    xtxInv: xtxInv,
    ete: ete,
    centeredYty: centeredYty,
    factorCov: factorCov,
    factorMeanMonthly: factorMeans,
  );
}

/// Evaluates portfolio factor tilts, exact OLS `t`-stats / `R²`, and Euler
/// variance decomposition for [weights] using a cached [FactorXrayPlan].
///
/// Runs in `O(M*K + K^2 + M^2)` with zero matrix inversions.
FactorXrayResult evaluateFactorXrayWeights(
  FactorXrayPlan plan,
  Map<String, double> weights, {
  bool normalizeWeights = false,
  Map<String, FundCharacteristics>? fundCharacteristics,
  HoldingsOverlapPlan? holdingsPlan,
}) {
  final normW = _validateAndPrepareWeights(weights, normalize: normalizeWeights);
  for (final t in normW.keys) {
    if (!plan.tickerToIndex.containsKey(t)) {
      throw ToolValidationException(
        code: ToolErrorCodes.insufficientAssets,
        field: 'weights.$t',
        message: 'Ticker "$t" is not present in the cached FactorXrayPlan.',
      );
    }
  }

  final m = plan.tickers.length;
  final k = plan.activeFactors.length;
  final wVec = List<double>.filled(m, 0.0);
  normW.forEach((ticker, w) {
    wVec[plan.tickerToIndex[ticker]!] = w;
  });

  // Exact OLS linearity: alpha_p = sum w_i alpha_i, beta_p = sum w_i beta_i.
  var alphaMonthly = 0.0;
  final betaP = List<double>.filled(k, 0.0);
  for (int i = 0; i < m; i++) {
    final wi = wVec[i];
    if (wi == 0.0) continue;
    alphaMonthly += wi * plan._alphaMonthlyByFund[i];
    final bi = plan._betasByFund[i];
    for (int j = 0; j < k; j++) {
      betaP[j] += wi * bi[j];
    }
  }

  // Exact quadratic forms: RSS_p = w^T (E^T E) w, TSS_p = w^T C_y w.
  final rss = math.max(0.0, _quadForm(plan._ete, wVec));
  final tss = math.max(0.0, _quadForm(plan._centeredYty, wVec));

  final n = plan.sampleMonths;
  final df = plan.degreesOfFreedom;
  final s2 = rss / math.max(1, df);
  final residualStdErr = math.sqrt(math.max(0.0, s2));
  final rSquared = tss > 1e-18 ? math.max(0.0, 1.0 - rss / tss) : 0.0;
  final adjRSquared = (tss > 1e-18 && df > 0 && n > 1)
      ? math.max(0.0, 1.0 - (rss / df) / (tss / (n - 1)))
      : 0.0;
  final fStat = (k > 0 && s2 > 1e-18 && tss > rss)
      ? ((tss - rss) / k) / s2
      : 0.0;

  final alphaAnnualized = _annualizeMonthlyAlpha(alphaMonthly);
  final alphaSe = math.sqrt(math.max(0.0, s2 * plan._xtxInv[0][0]));
  final alphaTStat = alphaSe > 1e-15 ? alphaMonthly / alphaSe : 0.0;
  final alphaPVal = alphaSe > 1e-15 ? tDistPValue(alphaTStat, df) : 1.0;

  // Sample variance identity (denom T - 1):
  //   Var(y_p) = beta_p^T Sigma_f beta_p + w^T (E^T E / (T - 1)) w
  final varDenom = math.max(1, n - 1);
  final totalVar = tss / varDenom;
  final idioVar = rss / varDenom;
  final sigmaFBeta = List<double>.filled(k, 0.0);
  var factorVar = 0.0;
  for (int j = 0; j < k; j++) {
    var acc = 0.0;
    for (int l = 0; l < k; l++) {
      acc += plan._factorCov[j][l] * betaP[l];
    }
    sigmaFBeta[j] = acc;
    factorVar += betaP[j] * acc;
  }

  final hasVariance = totalVar > 1e-18;
  final factorVarShare = hasVariance ? factorVar / totalVar : 0.0;
  final idioVarShare = hasVariance ? idioVar / totalVar : 0.0;

  // Build ordered exposure details covering all 8 canonical dimensions.
  final activeIndex = <XrayFactorKind, int>{
    for (int j = 0; j < k; j++) plan.activeFactors[j]: j,
  };
  final exposures = <FactorExposureDetail>[];
  for (final kind in XrayFactorKind.values) {
    final idx = activeIndex[kind];
    final def = plan.definitions[kind.key];
    if (idx == null) {
      exposures.add(FactorExposureDetail(
        kind: kind,
        key: kind.key,
        symbol: def?.symbol ?? kind.symbol,
        name: def?.name ?? kind.label,
        availability: FactorAvailability.unavailable,
        unavailableReason: plan.unavailableFactors[kind],
        tiltLabel: 'Unavailable',
      ));
      continue;
    }

    final b = betaP[idx];
    final se = math.sqrt(math.max(0.0, s2 * plan._xtxInv[idx + 1][idx + 1]));
    final tStat = se > 1e-15 ? b / se : 0.0;
    final pVal = se > 1e-15 ? tDistPValue(tStat, df) : 1.0;
    final annFacRet = plan._factorMeanMonthly[idx] * 12.0;
    final contrib = b * annFacRet;
    final varContrib = b * sigmaFBeta[idx];
    final varShare = hasVariance ? varContrib / totalVar : 0.0;

    exposures.add(FactorExposureDetail(
      kind: kind,
      key: kind.key,
      symbol: def?.symbol ?? kind.symbol,
      name: def?.name ?? kind.label,
      availability: FactorAvailability.available,
      beta: b,
      stdError: se,
      tStat: tStat,
      pVal: pVal,
      stars: getSignificanceStars(pVal),
      isStatisticallySignificant: pVal < 0.05,
      tiltLabel: _classifyTilt(kind, b),
      annualizedFactorReturn: annFacRet,
      annualizedReturnContribution: contrib,
      varianceContribution: varContrib,
      varianceShare: varShare,
    ));
  }

  final flags = List<XrayFlag>.from(plan.planFlags);
  final chars = _computeCharacteristicsSummary(
    normW,
    fundCharacteristics: fundCharacteristics,
    holdingsPlan: holdingsPlan,
    durationBeta: activeIndex.containsKey(XrayFactorKind.duration)
        ? betaP[activeIndex[XrayFactorKind.duration]!]
        : null,
    durationProxyYears: plan.durationProxyYears,
    flags: flags,
  );

  return FactorXrayResult(
    normalizedWeights: normW,
    sampleMonths: n,
    degreesOfFreedom: df,
    startDate: plan.startDate,
    endDate: plan.endDate,
    alphaMonthly: alphaMonthly,
    alphaAnnualized: alphaAnnualized,
    alphaStdError: alphaSe,
    alphaTStat: alphaTStat,
    alphaPVal: alphaPVal,
    alphaStars: getSignificanceStars(alphaPVal),
    rSquared: rSquared,
    adjRSquared: adjRSquared,
    fStat: fStat,
    residualStdErr: residualStdErr,
    annualizedResidualStdErr: residualStdErr * math.sqrt(12.0),
    totalExcessVarianceMonthly: totalVar,
    annualizedExcessVol: math.sqrt(math.max(0.0, totalVar)) * math.sqrt(12.0),
    factorVarianceMonthly: factorVar,
    idiosyncraticVarianceMonthly: idioVar,
    factorVarianceShare: factorVarShare,
    idiosyncraticVarianceShare: idioVarShare,
    exposures: exposures,
    characteristics: chars,
    flags: flags,
  );
}

