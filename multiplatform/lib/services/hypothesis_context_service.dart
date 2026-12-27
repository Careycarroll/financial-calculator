import 'dart:convert';

import '../engine/trading_friction_engine.dart';
import '../features/investment_db/core/http/app_http_client.dart';
import '../features/investment_db/data/sources/google_news_source.dart';
import '../features/investment_db/data/sources/sec_edgar_feed_source.dart';
import '../features/investment_db/data/sources/sec_edgar_ticker_source.dart';
import '../features/investment_db/domain/models/company.dart';
import '../models/market_hypothesis.dart';
import 'diagnostics_log.dart';
import 'market_db_loader_stub.dart'
    if (dart.library.io) 'market_db_loader_io.dart'
    as market_db;

/// Result bundle returned by [HypothesisContextService.fetchContext].
class HypothesisContextBundle {
  final HypothesisMacroContext? macro;
  final List<HypothesisArticle> articles;
  final int secFilingCount;
  final bool liveNewsSkippedForBackdate;
  final String statusMessage;

  const HypothesisContextBundle({
    required this.macro,
    required this.articles,
    required this.secFilingCount,
    required this.liveNewsSkippedForBackdate,
    required this.statusMessage,
  });
}

/// Shared automation helper for pulling macro snapshots, company-name-resolved
/// news headlines, recent SEC EDGAR filings (8-K / 10-Q / 10-K), default trade
/// friction estimates, and AI thesis JSON prompts.
class HypothesisContextService {
  HypothesisContextService._();

  static const Set<String> _ultraLiquidEtfs = {
    'SPY',
    'VOO',
    'VTI',
    'QQQ',
    'IVV',
    'SGOV',
    'BND',
    'IEF',
    'SHY',
    'TLT',
    'GLD',
    'VXUS',
    'SMH',
    'IWM',
    'DIA',
  };

  static const Set<String> _coreSecForms = {
    '8-K',
    '8-K/A',
    '10-Q',
    '10-Q/A',
    '10-K',
    '10-K/A',
  };

  static Map<String, Company>? _companyCache;
  static bool _companyFetchAttempted = false;

  /// Returns `true` when [asOfDate] is within [maxDaysOld] calendar days of [now]
  /// (used to avoid accidentally stamping today's live RSS news onto backdated
  /// theses).
  static bool isRecentAsOfDate(
    String asOfDate, {
    int maxDaysOld = 5,
    DateTime? now,
  }) {
    final parsed = DateTime.tryParse(asOfDate.trim());
    if (parsed == null) return true;
    final ref = now ?? DateTime.now();
    final refDay = DateTime(ref.year, ref.month, ref.day);
    final asOfDay = DateTime(parsed.year, parsed.month, parsed.day);
    final diffDays = refDay.difference(asOfDay).inDays;
    return diffDays <= maxDaysOld;
  }

  /// Returns a conservative default [LiquidityTier] for [ticker] based on the
  /// curated ultra-liquid ETF list.
  static LiquidityTier defaultTierFor(String ticker) {
    final upper = ticker.trim().toUpperCase();
    return _ultraLiquidEtfs.contains(upper)
        ? LiquidityTier.ultraLiquidEtf
        : LiquidityTier.largeEtfOrStock;
  }

  /// Estimates default round-trip execution friction (bps) for swapping or
  /// evaluating [tickers] against [benchmarkTicker] using [LiquidityTier].
  static double estimateDefaultFrictionBps(
    List<String> tickers, {
    String benchmarkTicker = 'SPY',
  }) {
    final basketOneWay = tickers.isEmpty
        ? LiquidityTier.largeEtfOrStock.defaultOneWayBps
        : tickers
                .map((t) => defaultTierFor(t).defaultOneWayBps)
                .reduce((a, b) => a + b) /
            tickers.length;
    final benchOneWay = defaultTierFor(benchmarkTicker).defaultOneWayBps;
    return basketOneWay + benchOneWay;
  }

  /// Generates a ready-to-paste prompt asking an AI assistant to emit a valid
  /// `hypothesis_journal` `ToolIoEnvelope` JSON payload.
  static String buildAiThesisPrompt({String? asOfDate}) {
    final now = DateTime.now();
    final dateStr = asOfDate ??
        '${now.year.toString().padLeft(4, '0')}-'
            '${now.month.toString().padLeft(2, '0')}-'
            '${now.day.toString().padLeft(2, '0')}';
    final template = {
      'schemaVersion': 1,
      'tool': 'hypothesis_journal',
      'engineVersion': '1.0.0',
      'timestamp': now.toUtc().toIso8601String(),
      'inputs': {
        'hypotheses': [
          {
            'id': 'hyp_${dateStr.replaceAll('-', '')}_short_slug',
            'asOfDate': dateStr,
            'category': 'macro | industry | earnings | policy | geopolitical | positionThesis',
            'eventSummary': '1-2 sentence event or catalyst summary',
            'reasoning': 'Why this affects the ticker(s) vs benchmark',
            'invalidationNote': 'Specific measurable condition that proves this wrong',
            'dataPoints': [
              {'label': 'Metric name', 'value': 'Value', 'unit': '%', 'source': 'Source'},
            ],
            'articles': [
              {'title': 'Headline', 'url': 'https://...', 'source': 'Source', 'excerpt': 'Key quote'},
            ],
            'affectedTickers': ['SMH'],
            'direction': 'bullish | bearish | relativeOutperform',
            'benchmarkTicker': 'SPY',
            'counterfactualTicker': 'SGOV',
            'horizonDays': 63,
            'confidence': 3,
            'decision': 'hold | swap | watch',
            'positionSizePct': 5.0,
            'expectedExcessDecimal': 0.03,
            'stopRule': 'Exit if relative drawdown exceeds -10%',
            'createdAt': now.toUtc().toIso8601String(),
          },
        ],
        'reviews': [],
      },
    };
    return '''Convert the investment thesis/decision from our discussion into valid JSON matching the Financial Calculator Hypothesis Journal schema below.
Return ONLY a single ```json code block.
Rules:
- Use exact enum names shown for category, direction, and decision.
- horizonDays should be one of: 14, 30, 63, 126, 252.
- confidence must be an integer 1-5.
- expectedExcessDecimal must be a decimal (e.g. 0.03 for +3%).
- counterfactualTicker is optional (e.g. "SGOV" cash hurdle or an incumbent holding).
- Omit unknown optional fields or keep concise.

Schema & example:
```json
${const JsonEncoder.withIndent('  ').convert(template)}
```''';
  }

  /// Resolves a ticker symbol to its SEC EDGAR [Company] (real name + CIK),
  /// caching the directory in memory after the first fetch.
  static Future<Company> resolveCompany(String ticker) async {
    final sym = ticker.trim().toUpperCase();
    if (_companyCache != null) {
      return _companyCache![sym] ?? Company(ticker: sym, name: sym, cik: 0);
    }
    if (!_companyFetchAttempted) {
      _companyFetchAttempted = true;
      try {
        final list = await SecEdgarTickerSource(DefaultAppHttpClient()).fetchAll();
        _companyCache = {
          for (final c in list) c.ticker.toUpperCase(): c,
        };
      } catch (e) {
        DiagnosticsLog.reportRecoverable(
          'HypothesisContext',
          'Failed to load SEC EDGAR ticker directory',
          e,
          isError: false,
        );
        _companyCache = const {};
      }
    }
    return _companyCache?[sym] ?? Company(ticker: sym, name: sym, cik: 0);
  }

  /// Pulls historical Market DB macro context (always) plus company-name-resolved
  /// Google News headlines and recent SEC 8-K/10-Q/10-K filings (when
  /// [asOfDate] is recent or [forceLiveNews] is `true`).
  static Future<HypothesisContextBundle> fetchContext({
    required List<String> tickers,
    required String asOfDate,
    bool forceLiveNews = false,
    Set<String> existingTitles = const {},
    int existingArticleCount = 0,
    int maxTotalArticles = 12,
    int maxNewsPerTicker = 4,
    int maxSecPerTicker = 2,
  }) async {
    HypothesisMacroContext? macro;
    try {
      macro = await market_db.loadMarketDbMacroSnapshot(asOfDate);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'HypothesisContext',
        'Failed to load macro snapshot for $asOfDate',
        e,
        isError: false,
      );
    }

    final allowLive = forceLiveNews || isRecentAsOfDate(asOfDate);
    if (!allowLive) {
      return HypothesisContextBundle(
        macro: macro,
        articles: const [],
        secFilingCount: 0,
        liveNewsSkippedForBackdate: true,
        statusMessage:
            '${macro != null ? 'Macro stamped' : 'No DB macro data'} · skipped live news (backdated $asOfDate). Click Auto-Pull to fetch anyway.',
      );
    }

    final pulled = <HypothesisArticle>[];
    int secCount = 0;
    final seen = {for (final t in existingTitles) t.trim().toLowerCase()};

    final cleanTickers = tickers
        .map((t) => t.trim().toUpperCase())
        .where((t) => t.isNotEmpty)
        .toSet()
        .take(4)
        .toList();

    if (cleanTickers.isNotEmpty) {
      final http = DefaultAppHttpClient();
      final newsSource = GoogleNewsSource(http);
      final secSource = SecEdgarFeedSource(http);

      for (final sym in cleanTickers) {
        if (existingArticleCount + pulled.length >= maxTotalArticles) break;
        final company = await resolveCompany(sym);

        // 1. Live Google News using resolved company name (falls back to ticker).
        try {
          final items = await newsSource.fetch(company);
          for (final item in items.take(maxNewsPerTicker)) {
            final key = item.title.trim().toLowerCase();
            if (key.isEmpty || !seen.add(key)) continue;
            pulled.add(
              HypothesisArticle(
                title: item.title.trim(),
                url: item.url.trim().isEmpty ? null : item.url.trim(),
                source: item.source.name,
                publishedAt: item.publishedAt.toUtc().toIso8601String(),
              ),
            );
            if (existingArticleCount + pulled.length >= maxTotalArticles) break;
          }
        } catch (e) {
          DiagnosticsLog.reportRecoverable(
            'HypothesisContext',
            'Google News fetch skipped for $sym',
            e,
            isError: false,
          );
        }

        // 2. Recent SEC filings (8-K / 10-Q / 10-K only) when CIK is known.
        if (company.cik > 0 &&
            existingArticleCount + pulled.length < maxTotalArticles) {
          try {
            final filings = await secSource.fetch(
              company,
              maxItems: 10,
              maxForm4Items: 0,
            );
            int addedForSym = 0;
            for (final f in filings) {
              final isCore = _coreSecForms.any(
                (form) => f.title.toUpperCase().contains(form),
              );
              if (!isCore) continue;
              final label = '${company.ticker} · ${f.title.trim()}';
              final key = label.toLowerCase();
              if (!seen.add(key)) continue;
              pulled.add(
                HypothesisArticle(
                  title: label,
                  url: f.url.trim().isEmpty ? null : f.url.trim(),
                  source: 'SEC',
                  publishedAt: f.publishedAt.toUtc().toIso8601String(),
                  excerpt: f.summary.trim().isEmpty ? null : f.summary.trim(),
                ),
              );
              secCount++;
              addedForSym++;
              if (addedForSym >= maxSecPerTicker ||
                  existingArticleCount + pulled.length >= maxTotalArticles) {
                break;
              }
            }
          } catch (e) {
            DiagnosticsLog.reportRecoverable(
              'HypothesisContext',
              'SEC feed fetch skipped for $sym',
              e,
              isError: false,
            );
          }
        }
      }
    }

    final macroMsg = macro != null ? 'Macro stamped' : 'No DB macro data';
    final secMsg = secCount > 0 ? ' ($secCount SEC)' : '';
    final backdateNote =
        !isRecentAsOfDate(asOfDate) ? ' [live headlines vs $asOfDate]' : '';
    return HypothesisContextBundle(
      macro: macro,
      articles: pulled,
      secFilingCount: secCount,
      liveNewsSkippedForBackdate: false,
      statusMessage:
          '$macroMsg · added ${pulled.length} item(s)$secMsg$backdateNote.',
    );
  }
}
