import '../../core/http/app_http_client.dart';
import '../../domain/models/company.dart';
import '../../domain/models/feed_item.dart';
import '../../domain/models/feed_source.dart';
import '../../domain/models/financial_snapshot.dart';
import '../../domain/repositories/feed_repository.dart';
import '../../domain/services/deduplicator.dart';
import '../cache/research_cache.dart';
import '../sources/economist_source.dart';
import '../sources/google_news_source.dart';
import '../sources/press_releases_source.dart';
import '../sources/sec_edgar_feed_source.dart';
import '../sources/sec_financial_snapshot_source.dart';
import '../sources/seeking_alpha_source.dart';
import '../sources/yahoo_finance_source.dart';

/// Aggregates live RSS/Atom feeds and on-demand SEC EDGAR data with caching.
class FeedRepositoryImpl implements FeedRepository {
  FeedRepositoryImpl({
    required this._googleNews,
    required this._yahooFinance,
    required this._pressReleases,
    required this._seekingAlpha,
    required this._economist,
    required this._secEdgar,
    required this._secFinancialSnapshot,
    this._cache,
    Duration Function()? feedTtlProvider,
    Duration Function()? snapshotTtlProvider,
  }) : _feedTtlProvider =
           feedTtlProvider ?? (() => const Duration(minutes: 15)),
       _snapshotTtlProvider =
           snapshotTtlProvider ?? (() => const Duration(hours: 24));

  factory FeedRepositoryImpl.fromHttpClient(
    AppHttpClient httpClient, {
    ResearchCache? cache,
    Duration Function()? feedTtlProvider,
    Duration Function()? snapshotTtlProvider,
  }) {
    return FeedRepositoryImpl(
      googleNews: GoogleNewsSource(httpClient),
      yahooFinance: YahooFinanceSource(httpClient),
      pressReleases: PressReleasesSource(httpClient),
      seekingAlpha: SeekingAlphaSource(httpClient),
      economist: EconomistSource(httpClient),
      secEdgar: SecEdgarFeedSource(httpClient),
      secFinancialSnapshot: SecFinancialSnapshotSource(httpClient),
      cache: cache,
      feedTtlProvider: feedTtlProvider,
      snapshotTtlProvider: snapshotTtlProvider,
    );
  }

  final GoogleNewsSource _googleNews;
  final YahooFinanceSource _yahooFinance;
  final PressReleasesSource _pressReleases;
  final SeekingAlphaSource _seekingAlpha;
  final EconomistSource _economist;
  final SecEdgarFeedSource _secEdgar;
  final SecFinancialSnapshotSource _secFinancialSnapshot;
  final ResearchCache? _cache;
  final Duration Function() _feedTtlProvider;
  final Duration Function() _snapshotTtlProvider;

  static String _feedCacheKey(Company company, Set<FeedSource> sources) {
    final sorted = sources.map((s) => s.name).toList()..sort();
    return '${company.cik10}:${sorted.join(",")}';
  }

  @override
  Future<FeedFetchResult> fetchCompanyFeed(
    Company company, {
    Set<FeedSource>? sources,
    bool forceRefresh = false,
  }) async {
    final activeSources = sources ?? FeedSource.values.toSet();
    final cacheKey = _feedCacheKey(company, activeSources);

    if (!forceRefresh && _cache != null) {
      final cached = await _cache.readFeed(cacheKey, _feedTtlProvider());
      if (cached != null) {
        return FeedFetchResult(items: cached);
      }
    }

    final items = <FeedItem>[];
    final errors = <FeedSource, String>{};

    await Future.wait(
      activeSources.map((source) async {
        try {
          final fetched = await _fetchSource(source, company);
          items.addAll(fetched);
        } on HttpFetchException catch (e) {
          errors[source] = e.message;
        } catch (e) {
          errors[source] = e.toString();
        }
      }),
    );

    final deduplicated = FeedDeduplicator.deduplicate(items);
    if (_cache != null && deduplicated.isNotEmpty) {
      await _cache.writeFeed(cacheKey, deduplicated);
    }

    return FeedFetchResult(
      items: deduplicated,
      sourceErrors: Map.unmodifiable(errors),
    );
  }

  @override
  Future<FinancialSnapshot> fetchFinancialSnapshot(
    Company company, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cache != null) {
      final cached = await _cache.readSnapshot(
        company.cik10,
        _snapshotTtlProvider(),
      );
      if (cached != null) return cached;
    }

    final snapshot = await _secFinancialSnapshot.fetch(company);
    if (_cache != null && !snapshot.isEmpty) {
      await _cache.writeSnapshot(company.cik10, snapshot);
    }
    return snapshot;
  }

  Future<List<FeedItem>> _fetchSource(FeedSource source, Company company) {
    switch (source) {
      case FeedSource.googleNews:
        return _googleNews.fetch(company);
      case FeedSource.yahooFinance:
        return _yahooFinance.fetch(company);
      case FeedSource.pressReleases:
        return _pressReleases.fetch(company);
      case FeedSource.seekingAlpha:
        return _seekingAlpha.fetch(company);
      case FeedSource.economist:
        return _economist.fetchCompany(company);
      case FeedSource.secEdgar:
        return _secEdgar.fetch(company);
    }
  }
}
