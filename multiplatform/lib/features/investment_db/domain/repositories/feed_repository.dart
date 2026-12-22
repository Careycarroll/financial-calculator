import '../models/company.dart';
import '../models/feed_item.dart';
import '../models/feed_source.dart';
import '../models/financial_snapshot.dart';

/// Result of fetching a company's research feed across one or more sources.
class FeedFetchResult {
  const FeedFetchResult({required this.items, this.sourceErrors = const {}});

  final List<FeedItem> items;

  /// Non-fatal per-source errors so healthy sources still render.
  final Map<FeedSource, String> sourceErrors;

  bool get hasErrors => sourceErrors.isNotEmpty;
}

/// Fetches and aggregates live research feed items for a [Company].
abstract interface class FeedRepository {
  Future<FeedFetchResult> fetchCompanyFeed(
    Company company, {
    Set<FeedSource>? sources,
    bool forceRefresh = false,
  });

  /// Fetches an on-demand SEC EDGAR XBRL [FinancialSnapshot] for [company].
  Future<FinancialSnapshot> fetchFinancialSnapshot(
    Company company, {
    bool forceRefresh = false,
  });
}
