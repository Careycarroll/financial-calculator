import 'package:financial_calculator/engine/hypothesis_evaluation_engine.dart';
import 'package:financial_calculator/models/market_hypothesis.dart';
import 'package:financial_calculator/models/tool_validation.dart';
import 'package:financial_calculator/services/hypothesis_context_service.dart';
import 'package:financial_calculator/services/hypothesis_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

MarketHypothesis _sampleHypothesis({
  String id = 'h1',
  String asOfDate = '2026-01-02',
  HypothesisCategory category = HypothesisCategory.macro,
  List<String> tickers = const ['SMH'],
  HypothesisDirection direction = HypothesisDirection.relativeOutperform,
  String benchmarkTicker = 'SPY',
  int horizonDays = 5,
  int confidence = 4,
  HypothesisDecision decision = HypothesisDecision.swap,
}) {
  return MarketHypothesis(
    id: id,
    asOfDate: asOfDate,
    category: category,
    eventSummary: 'AI capex guide raised across hyperscalers',
    reasoning: 'Order backlog extends into next 4 quarters.',
    invalidationNote: 'Hyperscaler capex cuts > 10% YoY.',
    dataPoints: const [
      HypothesisDataPoint(
        label: 'Cloud Capex YoY',
        value: '+32',
        unit: '%',
        source: 'Earnings release',
      ),
    ],
    affectedTickers: tickers,
    direction: direction,
    benchmarkTicker: benchmarkTicker,
    horizonDays: horizonDays,
    confidence: confidence,
    decision: decision,
    positionSizePct: 5.0,
    expectedExcessDecimal: 0.04,
    stopRule: 'Exit on -12% relative drawdown',
    macroContext: const HypothesisMacroContext(
      vix: 15.2,
      spy1mPct: 0.02,
      treasury10yPct: 0.042,
    ),
    createdAt: '2026-01-02T14:00:00Z',
  );
}

List<DailyPricePoint> _seriesFromCloses(
  List<String> dates,
  List<double> closes,
) =>
    [
      for (int i = 0; i < dates.length; i++)
        DailyPricePoint(date: dates[i], adjClose: closes[i]),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('MarketHypothesis model', () {
    test('round-trips JSON including data points and macro context', () {
      final original = _sampleHypothesis();
      final decoded = MarketHypothesis.fromJson(original.toJson());

      expect(decoded.id, original.id);
      expect(decoded.asOfDate, original.asOfDate);
      expect(decoded.category, HypothesisCategory.macro);
      expect(decoded.affectedTickers, ['SMH']);
      expect(decoded.dataPoints.length, 1);
      expect(decoded.dataPoints.first.label, 'Cloud Capex YoY');
      expect(decoded.macroContext?.vix, 15.2);
      expect(decoded.positionSizePct, 5.0);
    });

    test('validates required fields and bounds', () {
      expect(
        () => _sampleHypothesis(asOfDate: 'not-a-date'),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => _sampleHypothesis(tickers: const []),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => _sampleHypothesis(confidence: 6),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => _sampleHypothesis(horizonDays: 0),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('HypothesisStore', () {
    test('enforces thesis immutability and persists reviews separately',
        () async {
      final store = HypothesisStore.forTest();
      final hyp = _sampleHypothesis(
        id: 'imm-1',
        asOfDate: '2026-01-02',
        horizonDays: 14,
      );
      await store.addHypothesis(hyp);

      // Duplicate ID cannot overwrite saved thesis.
      expect(
        () => store.addHypothesis(hyp),
        throwsA(isA<StateError>()),
      );

      // Status lifecycle: pending before due date, dueForReview after.
      expect(
        store.statusFor(hyp, now: DateTime.parse('2026-01-05')),
        HypothesisStatus.pending,
      );
      expect(
        store.statusFor(hyp, now: DateTime.parse('2026-02-01')),
        HypothesisStatus.dueForReview,
      );

      final review = HypothesisReview(
        hypothesisId: 'imm-1',
        reviewedAt: '2026-02-02T10:00:00Z',
        entryDate: '2026-01-02',
        exitDate: '2026-01-23',
        tradingDaysElapsed: 14,
        grossReturnDecimal: 0.08,
        benchmarkReturnDecimal: 0.03,
        excessReturnDecimal: 0.05,
        frictionBps: 10.0,
        netExcessReturnDecimal: 0.049,
        maxDrawdownDecimal: -0.025,
        hit: true,
        postMortemNote: 'Capex beat confirmed.',
      );
      await store.appendReview(review);

      expect(store.statusFor(hyp), HypothesisStatus.reviewed);
      expect(store.reviewsFor('imm-1').length, 1);

      // Reload from SharedPreferences into a fresh instance.
      final reloaded = HypothesisStore.forTest();
      await reloaded.reload();
      expect(reloaded.hypotheses.length, 1);
      expect(reloaded.hypotheses.first.reasoning, hyp.reasoning);
      expect(reloaded.latestReviewFor('imm-1')?.postMortemNote,
          'Capex beat confirmed.');
    });
  });

  group('evaluateHypothesisOnDailySeries', () {
    const dates = [
      '2026-01-02',
      '2026-01-05',
      '2026-01-06',
      '2026-01-07',
      '2026-01-08',
      '2026-01-09',
    ];

    test('aligns weekend asOfDate to next trading day and tracks max drawdown',
        () {
      // Saturday 2026-01-03 -> should anchor on Monday 2026-01-05.
      final hyp = _sampleHypothesis(
        asOfDate: '2026-01-03',
        horizonDays: 4,
        direction: HypothesisDirection.relativeOutperform,
      );

      final review = evaluateHypothesisOnDailySeries(
        hypothesis: hyp,
        priceSeriesByTicker: {
          // 100 -> 120 -> 90 (-25% DD from peak) -> 108 -> 115 (+15%)
          'SMH': _seriesFromCloses(dates, [99, 100, 120, 90, 108, 115]),
          // 100 -> 105 (+5%)
          'SPY': _seriesFromCloses(dates, [98, 100, 101, 102, 104, 105]),
        },
        frictionBps: 20.0,
      );

      expect(review, isNotNull);
      expect(review!.entryDate, '2026-01-05');
      expect(review.exitDate, '2026-01-09');
      expect(review.grossReturnDecimal, closeTo(0.15, 1e-6));
      expect(review.benchmarkReturnDecimal, closeTo(0.05, 1e-6));
      expect(review.excessReturnDecimal, closeTo(0.10, 1e-6));
      expect(review.netExcessReturnDecimal, closeTo(0.098, 1e-6));
      expect(review.maxDrawdownDecimal, closeTo(-0.25, 1e-6));
      expect(review.hit, isTrue);
    });

    test('returns null when forward trading days are insufficient', () {
      final hyp = _sampleHypothesis(asOfDate: '2026-01-05', horizonDays: 10);
      final review = evaluateHypothesisOnDailySeries(
        hypothesis: hyp,
        priceSeriesByTicker: {
          'SMH': _seriesFromCloses(dates, [99, 100, 101, 102, 103, 104]),
          'SPY': _seriesFromCloses(dates, [98, 100, 100, 100, 100, 100]),
        },
      );
      expect(review, isNull);
    });

    test('scores bearish direction hit when return is negative', () {
      final hyp = _sampleHypothesis(
        asOfDate: '2026-01-02',
        horizonDays: 3,
        direction: HypothesisDirection.bearish,
      );
      final review = evaluateHypothesisOnDailySeries(
        hypothesis: hyp,
        priceSeriesByTicker: {
          'SMH': _seriesFromCloses(dates, [100, 95, 92, 90, 91, 92]),
          'SPY': _seriesFromCloses(dates, [100, 100, 100, 100, 100, 100]),
        },
      );
      expect(review, isNotNull);
      expect(review!.hit, isTrue);
      expect(review.grossReturnDecimal, closeTo(-0.10, 1e-6));
      expect(review.netExcessReturnDecimal, closeTo(0.10, 1e-6));
    });
  });

  group('computeCalibrationSummary', () {
    test('groups hit rate and excess returns across all dimensions', () {
      final h1 = _sampleHypothesis(
        id: 'c1',
        category: HypothesisCategory.macro,
        confidence: 5,
        horizonDays: 30,
        decision: HypothesisDecision.swap,
      );
      final h2 = _sampleHypothesis(
        id: 'c2',
        category: HypothesisCategory.macro,
        confidence: 5,
        horizonDays: 30,
        decision: HypothesisDecision.watch,
      );
      final h3 = _sampleHypothesis(
        id: 'c3',
        category: HypothesisCategory.earnings,
        confidence: 2,
        horizonDays: 14,
        decision: HypothesisDecision.hold,
      );

      final summary = computeCalibrationSummary(
        hypotheses: [h1, h2, h3],
        reviews: const [
          HypothesisReview(
            hypothesisId: 'c1',
            reviewedAt: '2026-02-01',
            entryDate: '2026-01-02',
            exitDate: '2026-02-01',
            tradingDaysElapsed: 30,
            grossReturnDecimal: 0.10,
            benchmarkReturnDecimal: 0.04,
            excessReturnDecimal: 0.06,
            netExcessReturnDecimal: 0.058,
            maxDrawdownDecimal: -0.02,
            hit: true,
          ),
          HypothesisReview(
            hypothesisId: 'c2',
            reviewedAt: '2026-02-01',
            entryDate: '2026-01-02',
            exitDate: '2026-02-01',
            tradingDaysElapsed: 30,
            grossReturnDecimal: 0.02,
            benchmarkReturnDecimal: 0.04,
            excessReturnDecimal: -0.02,
            netExcessReturnDecimal: -0.022,
            maxDrawdownDecimal: -0.05,
            hit: false,
          ),
          HypothesisReview(
            hypothesisId: 'c3',
            reviewedAt: '2026-01-20',
            entryDate: '2026-01-02',
            exitDate: '2026-01-20',
            tradingDaysElapsed: 14,
            grossReturnDecimal: 0.05,
            benchmarkReturnDecimal: 0.01,
            excessReturnDecimal: 0.04,
            netExcessReturnDecimal: 0.039,
            maxDrawdownDecimal: -0.01,
            hit: true,
          ),
        ],
      );

      expect(summary.totalReviewed, 3);
      expect(summary.totalHits, 2);
      expect(summary.overallHitRate, closeTo(2 / 3, 1e-6));

      final conf5 = summary.byConfidence.firstWhere((b) => b.key == '5');
      expect(conf5.count, 2);
      expect(conf5.hitRate, closeTo(0.5, 1e-6));
      expect(conf5.avgGrossExcessDecimal, closeTo(0.02, 1e-6));

      final macro = summary.byCategory.firstWhere((b) => b.key == 'macro');
      expect(macro.count, 2);

      final h14 = summary.byHorizonDays.firstWhere((b) => b.key == '14');
      expect(h14.hitRate, closeTo(1.0, 1e-6));

      // Overconfidence gap: expected = (1.0 + 1.0 + 0.4) / 3 = 0.8, actual = 2/3
      expect(summary.expectedHitRate, closeTo(0.8, 1e-6));
      expect(summary.overconfidenceGap, closeTo((2 / 3) - 0.8, 1e-6));
      // Brier = ((1-1)^2 + (1-0)^2 + (0.4-1)^2) / 3 = 1.36 / 3
      expect(summary.brierScore, closeTo(1.36 / 3, 1e-6));
      // Sample hypotheses all have VIX 15.2 -> Low Vol bucket
      expect(summary.byVixRegime.length, 1);
      expect(summary.byVixRegime.first.key, 'VIX < 18 (Low Vol)');
    });
  });

  group('HypothesisContextService & HypothesisArticle excerpt', () {
    test('round-trips article excerpt in JSON', () {
      const a = HypothesisArticle(
        title: '8-K Filing',
        url: 'https://www.sec.gov/example',
        source: 'SEC',
        excerpt: 'Raised FY revenue outlook by 8%.',
      );
      final decoded = HypothesisArticle.fromJson(a.toJson());
      expect(decoded.excerpt, a.excerpt);
      expect(decoded.url, a.url);
    });

    test('isRecentAsOfDate guards live news on backdated theses', () {
      final now = DateTime(2026, 12, 26);
      expect(
        HypothesisContextService.isRecentAsOfDate('2026-12-24', now: now),
        isTrue,
      );
      expect(
        HypothesisContextService.isRecentAsOfDate('2026-12-01', now: now),
        isFalse,
      );
    });

    test('estimateDefaultFrictionBps distinguishes ultra-liquid ETFs vs stocks',
        () {
      final etfBps = HypothesisContextService.estimateDefaultFrictionBps(
        ['VOO'],
        benchmarkTicker: 'SPY',
      );
      final stockBps = HypothesisContextService.estimateDefaultFrictionBps(
        ['ACME'],
        benchmarkTicker: 'SPY',
      );
      expect(etfBps, closeTo(3.0, 1e-6));
      expect(stockBps, greaterThan(etfBps));
    });

    test('buildAiThesisPrompt includes schema tool name and enums', () {
      final prompt =
          HypothesisContextService.buildAiThesisPrompt(asOfDate: '2026-12-26');
      expect(prompt, contains('"tool": "hypothesis_journal"'));
      expect(prompt, contains('2026-12-26'));
      expect(prompt, contains('relativeOutperform'));
    });

    test('linkedRunIds normalizes, deduplicates, round-trips, and defaults cleanly', () {
      final hyp = MarketHypothesis(
        id: 'run_link_1',
        asOfDate: '2026-12-26',
        category: HypothesisCategory.positionThesis,
        eventSummary: 'Evidence link test',
        reasoning: 'Pinned run confirms Sharpe shift.',
        invalidationNote: 'Edge fades',
        affectedTickers: const ['VOO'],
        direction: HypothesisDirection.bullish,
        horizonDays: 63,
        confidence: 4,
        decision: HypothesisDecision.hold,
        linkedRunIds: const ['  run_abc123  ', 'run_abc123', '', 'run_def456'],
        createdAt: '2026-12-26T12:00:00Z',
      );
      expect(hyp.linkedRunIds, const ['run_abc123', 'run_def456']);
      final json = hyp.toJson();
      expect(json['linkedRunIds'], const ['run_abc123', 'run_def456']);
      final decoded = MarketHypothesis.fromJson(json);
      expect(decoded.linkedRunIds, const ['run_abc123', 'run_def456']);

      // Legacy JSON without linkedRunIds deserializes cleanly to empty list.
      final legacyJson = Map<String, dynamic>.from(json)..remove('linkedRunIds');
      final legacyDecoded = MarketHypothesis.fromJson(legacyJson);
      expect(legacyDecoded.linkedRunIds, isEmpty);
      expect(legacyDecoded.toJson().containsKey('linkedRunIds'), isFalse);
    });

    test('dual benchmark counterfactual round-trips, omits when null, and scores cleanly', () {
      final base = _sampleHypothesis(
        id: 'cf_base',
        asOfDate: '2026-01-02',
        horizonDays: 4,
      );
      expect(base.counterfactualTicker, isNull);
      expect(base.toJson().containsKey('counterfactualTicker'), isFalse);

      final withCf = MarketHypothesis(
        id: 'cf_1',
        asOfDate: '2026-01-02',
        category: HypothesisCategory.positionThesis,
        eventSummary: 'Swap cash into semis',
        reasoning: 'Growth rebound',
        invalidationNote: 'Rates spike > 50 bps',
        affectedTickers: const ['SMH'],
        direction: HypothesisDirection.relativeOutperform,
        benchmarkTicker: 'SPY',
        counterfactualTicker: '  sgov ',
        horizonDays: 4,
        confidence: 4,
        decision: HypothesisDecision.swap,
        createdAt: '2026-01-02T14:00:00Z',
      );
      expect(withCf.counterfactualTicker, 'SGOV');
      final decoded = MarketHypothesis.fromJson(withCf.toJson());
      expect(decoded.counterfactualTicker, 'SGOV');

      const dates = [
        '2026-01-02',
        '2026-01-05',
        '2026-01-06',
        '2026-01-07',
        '2026-01-08',
      ];
      final eval = evaluateHypothesisOnDailySeries(
        hypothesis: withCf,
        priceSeriesByTicker: {
          'SMH': _seriesFromCloses(dates, [100, 102, 105, 108, 112]),
          'SPY': _seriesFromCloses(dates, [100, 101, 102, 103, 104]),
          'SGOV': _seriesFromCloses(dates, [100, 100.5, 101, 101.5, 102]),
        },
        frictionBps: 10.0,
      );
      expect(eval, isNotNull);
      expect(eval!.grossReturnDecimal, closeTo(0.12, 1e-6));
      expect(eval.benchmarkReturnDecimal, closeTo(0.04, 1e-6));
      expect(eval.counterfactualReturnDecimal, closeTo(0.02, 1e-6));
      expect(eval.counterfactualExcessReturnDecimal, closeTo(0.10, 1e-6));
      expect(eval.hit, isTrue);

      final evalJson = eval.toJson();
      final evalDecoded = HypothesisReview.fromJson(evalJson);
      expect(evalDecoded.counterfactualReturnDecimal, closeTo(0.02, 1e-6));
      expect(evalDecoded.counterfactualExcessReturnDecimal, closeTo(0.10, 1e-6));

      // Missing counterfactual series leaves CF fields null without blocking primary review.
      final evalNoCf = evaluateHypothesisOnDailySeries(
        hypothesis: withCf,
        priceSeriesByTicker: {
          'SMH': _seriesFromCloses(dates, [100, 102, 105, 108, 112]),
          'SPY': _seriesFromCloses(dates, [100, 101, 102, 103, 104]),
        },
      );
      expect(evalNoCf, isNotNull);
      expect(evalNoCf!.counterfactualReturnDecimal, isNull);
      expect(evalNoCf.counterfactualExcessReturnDecimal, isNull);
      expect(evalNoCf.toJson().containsKey('counterfactualReturnDecimal'), isFalse);

      // Calibration aggregates only reviews with counterfactual excess.
      final h2 = MarketHypothesis(
        id: 'cf_2',
        asOfDate: '2026-01-02',
        category: HypothesisCategory.positionThesis,
        eventSummary: 'Missed vs SGOV',
        reasoning: 'Lag',
        invalidationNote: 'Underperforms cash',
        affectedTickers: const ['SMH'],
        direction: HypothesisDirection.relativeOutperform,
        benchmarkTicker: 'SPY',
        counterfactualTicker: 'SGOV',
        horizonDays: 4,
        confidence: 3,
        decision: HypothesisDecision.swap,
        createdAt: '2026-01-02T14:00:00Z',
      );
      final r2 = HypothesisReview(
        hypothesisId: 'cf_2',
        reviewedAt: '2026-01-09T10:00:00Z',
        entryDate: '2026-01-02',
        exitDate: '2026-01-08',
        tradingDaysElapsed: 4,
        grossReturnDecimal: -0.02,
        benchmarkReturnDecimal: 0.01,
        excessReturnDecimal: -0.03,
        counterfactualReturnDecimal: 0.02,
        counterfactualExcessReturnDecimal: -0.04,
        netExcessReturnDecimal: -0.03,
        maxDrawdownDecimal: -0.03,
        hit: false,
      );
      final summary = computeCalibrationSummary(
        hypotheses: [withCf, h2],
        reviews: [eval, r2],
      );
      expect(summary.counterfactualCount, 2);
      expect(summary.counterfactualBeatRate, closeTo(0.5, 1e-6));
      expect(summary.avgVsCounterfactualDecimal, closeTo(0.03, 1e-6));
    });

    test('dataSnapshotId trims, round-trips, and omits when null', () {
      final base = _sampleHypothesis(id: 'snap_none');
      expect(base.dataSnapshotId, isNull);
      expect(base.toJson().containsKey('dataSnapshotId'), isFalse);

      final pinned = MarketHypothesis(
        id: 'snap_1',
        asOfDate: '2026-01-02',
        category: HypothesisCategory.positionThesis,
        eventSummary: 'Snapshot pin test',
        reasoning: 'Frozen data.',
        invalidationNote: 'Restated.',
        affectedTickers: const ['VTI'],
        direction: HypothesisDirection.bullish,
        horizonDays: 63,
        confidence: 4,
        decision: HypothesisDecision.hold,
        dataSnapshotId: '  snap_0123456789abcdef  ',
        createdAt: '2026-01-02T14:00:00Z',
      );
      expect(pinned.dataSnapshotId, 'snap_0123456789abcdef');
      final decoded = MarketHypothesis.fromJson(pinned.toJson());
      expect(decoded.dataSnapshotId, 'snap_0123456789abcdef');

      final rev = HypothesisReview(
        hypothesisId: 'snap_1',
        reviewedAt: '2026-04-02T10:00:00Z',
        entryDate: '2026-01-02',
        exitDate: '2026-04-01',
        tradingDaysElapsed: 63,
        grossReturnDecimal: 0.04,
        benchmarkReturnDecimal: 0.03,
        excessReturnDecimal: 0.01,
        netExcessReturnDecimal: 0.01,
        maxDrawdownDecimal: -0.02,
        hit: true,
        dataSnapshotId: 'snap_fedcba9876543210',
      );
      expect(
        HypothesisReview.fromJson(rev.toJson()).dataSnapshotId,
        'snap_fedcba9876543210',
      );
      final revNoSnap = HypothesisReview(
        hypothesisId: 'snap_1',
        reviewedAt: '2026-04-02T10:00:00Z',
        entryDate: '2026-01-02',
        exitDate: '2026-04-01',
        tradingDaysElapsed: 63,
        grossReturnDecimal: 0.04,
        benchmarkReturnDecimal: 0.03,
        excessReturnDecimal: 0.01,
        netExcessReturnDecimal: 0.01,
        maxDrawdownDecimal: -0.02,
        hit: true,
      );
      expect(revNoSnap.toJson().containsKey('dataSnapshotId'), isFalse);
    });
  });
}
