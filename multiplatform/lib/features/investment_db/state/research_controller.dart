import 'package:flutter/foundation.dart';

import '../domain/models/company.dart';
import '../domain/models/feed_item.dart';
import '../domain/models/feed_source.dart';
import '../domain/models/financial_snapshot.dart';
import '../domain/models/research_tag.dart';
import '../domain/repositories/feed_repository.dart';
import '../domain/repositories/ticker_repository.dart';
import '../domain/services/deduplicator.dart';

/// Coordinates company search, ticker resolution, feed loading, and filters.
class ResearchController extends ChangeNotifier {
  ResearchController({
    required this._tickerRepository,
    required this._feedRepository,
  });

  final TickerRepository _tickerRepository;
  final FeedRepository _feedRepository;

  static const Set<FeedSource> _defaultSources = {
    FeedSource.googleNews,
    FeedSource.yahooFinance,
    FeedSource.pressReleases,
    FeedSource.seekingAlpha,
    FeedSource.economist,
  };

  String _query = '';
  List<Company> _searchResults = const [];
  bool _isSearching = false;

  Company? _selectedCompany;
  List<FeedItem> _allItems = const [];
  bool _isLoadingFeed = false;
  bool _secLoaded = false;
  bool _isLoadingSec = false;
  FinancialSnapshot? _financialSnapshot;
  bool _isLoadingSnapshot = false;
  String? _snapshotError;
  Map<FeedSource, String> _sourceErrors = const {};
  String? _generalError;

  Set<FeedSource> _selectedSources = const {};
  Set<ResearchTag> _selectedTags = const {};
  FeedItem? _selectedItem;

  int _searchEpoch = 0;
  int _feedEpoch = 0;

  String get query => _query;
  List<Company> get searchResults => _searchResults;
  bool get isSearching => _isSearching;

  Company? get selectedCompany => _selectedCompany;
  List<FeedItem> get allItems => _allItems;
  bool get isLoadingFeed => _isLoadingFeed;
  bool get secLoaded => _secLoaded;
  bool get isLoadingSec => _isLoadingSec;
  FinancialSnapshot? get financialSnapshot => _financialSnapshot;
  bool get isLoadingSnapshot => _isLoadingSnapshot;
  String? get snapshotError => _snapshotError;
  Map<FeedSource, String> get sourceErrors => _sourceErrors;
  String? get generalError => _generalError;

  Set<FeedSource> get selectedSources => _selectedSources;
  Set<ResearchTag> get selectedTags => _selectedTags;
  FeedItem? get selectedItem => _selectedItem;

  bool get hasActiveFilters =>
      _selectedSources.isNotEmpty || _selectedTags.isNotEmpty;

  bool get hasCorsError =>
      _sourceErrors.values.any((msg) => msg.toLowerCase().contains('cors'));

  /// Items filtered by the active source and tag selections.
  List<FeedItem> get filteredItems {
    if (!hasActiveFilters) return _allItems;

    return _allItems
        .where((item) {
          final matchesSource =
              _selectedSources.isEmpty ||
              item.allSources.any(_selectedSources.contains);
          final matchesTag =
              _selectedTags.isEmpty || item.tags.any(_selectedTags.contains);
          return matchesSource && matchesTag;
        })
        .toList(growable: false);
  }

  /// Updates the search query and fetches ranked autocomplete suggestions.
  Future<void> updateQuery(String value) async {
    _query = value;
    final trimmed = value.trim();
    final epoch = ++_searchEpoch;

    if (trimmed.isEmpty) {
      _searchResults = const [];
      _isSearching = false;
      notifyListeners();
      return;
    }

    _isSearching = true;
    notifyListeners();

    try {
      final results = await _tickerRepository.search(trimmed, limit: 12);
      if (epoch != _searchEpoch) return;
      _searchResults = results;
    } catch (_) {
      if (epoch != _searchEpoch) return;
      _searchResults = const [];
    } finally {
      if (epoch == _searchEpoch) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  /// Resolves [rawQuery] to an exact match or top search hit, then loads its feed.
  Future<void> submitQuery(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return;

    _generalError = null;
    final exact = await _tickerRepository.resolveExact(trimmed);
    if (exact != null) {
      await selectCompany(exact);
      return;
    }

    final matches = await _tickerRepository.search(trimmed, limit: 1);
    if (matches.isNotEmpty) {
      await selectCompany(matches.first);
      return;
    }

    _generalError = 'No public company found matching "$trimmed".';
    notifyListeners();
  }

  /// Selects [company], clears suggestions, and fetches news feeds (SEC on-demand).
  Future<void> selectCompany(Company company) async {
    _selectedCompany = company;
    _query = '${company.ticker} — ${company.name}';
    _searchResults = const [];
    _generalError = null;
    _selectedItem = null;
    _secLoaded = false;
    _isLoadingSec = false;
    _financialSnapshot = null;
    _isLoadingSnapshot = false;
    _snapshotError = null;
    await refreshFeed();
    loadSecFilings();
  }

  /// Reloads feeds for [selectedCompany] (includes SEC EDGAR only if already loaded).
  Future<void> refreshFeed({bool forceRefresh = false}) async {
    final company = _selectedCompany;
    if (company == null) return;

    final epoch = ++_feedEpoch;
    _isLoadingFeed = true;
    _sourceErrors = const {};
    _generalError = null;
    notifyListeners();

    final sources = {..._defaultSources, if (_secLoaded) FeedSource.secEdgar};

    try {
      final result = await _feedRepository.fetchCompanyFeed(
        company,
        sources: sources,
        forceRefresh: forceRefresh,
      );
      if (epoch != _feedEpoch) return;

      _allItems = result.items;
      _sourceErrors = result.sourceErrors;
      if (_selectedItem != null && !_allItems.contains(_selectedItem)) {
        _selectedItem = null;
      }
    } catch (error) {
      if (epoch != _feedEpoch) return;
      _generalError = 'Unable to load feed: $error';
    } finally {
      if (epoch == _feedEpoch) {
        _isLoadingFeed = false;
        notifyListeners();
      }
    }
  }

  /// Fetches SEC EDGAR filings on demand and merges them into the feed.
  Future<void> loadSecFilings({bool forceRefresh = false}) async {
    final company = _selectedCompany;
    if (company == null || _isLoadingSec) return;

    final epoch = _feedEpoch;
    _isLoadingSec = true;
    notifyListeners();

    try {
      final result = await _feedRepository.fetchCompanyFeed(
        company,
        sources: const {FeedSource.secEdgar},
        forceRefresh: forceRefresh,
      );
      if (epoch != _feedEpoch) return;

      final nonSecItems = _allItems
          .where((item) => item.source != FeedSource.secEdgar)
          .toList(growable: false);
      _allItems = FeedDeduplicator.deduplicate([
        ...nonSecItems,
        ...result.items,
      ]);

      final nextErrors = {..._sourceErrors}..remove(FeedSource.secEdgar);
      nextErrors.addAll(result.sourceErrors);
      _sourceErrors = Map.unmodifiable(nextErrors);
      if (!result.sourceErrors.containsKey(FeedSource.secEdgar)) {
        _secLoaded = true;
      }
    } catch (error) {
      if (epoch != _feedEpoch) return;
      _sourceErrors = Map.unmodifiable({
        ..._sourceErrors,
        FeedSource.secEdgar: error.toString(),
      });
    } finally {
      if (epoch == _feedEpoch) {
        _isLoadingSec = false;
        notifyListeners();
      }
    }
  }

  /// Fetches SEC EDGAR XBRL financial snapshot on demand.
  Future<void> loadFinancialSnapshot({bool forceRefresh = false}) async {
    final company = _selectedCompany;
    if (company == null || _isLoadingSnapshot) return;

    final epoch = _feedEpoch;
    _isLoadingSnapshot = true;
    _snapshotError = null;
    notifyListeners();

    try {
      final snapshot = await _feedRepository.fetchFinancialSnapshot(
        company,
        forceRefresh: forceRefresh,
      );
      if (epoch != _feedEpoch) return;
      _financialSnapshot = snapshot;
      if (snapshot.isEmpty) {
        _snapshotError = 'No US-GAAP XBRL metrics found for ${company.ticker}.';
      }
    } catch (error) {
      if (epoch != _feedEpoch) return;
      _snapshotError = 'Unable to load financial snapshot: $error';
    } finally {
      if (epoch == _feedEpoch) {
        _isLoadingSnapshot = false;
        notifyListeners();
      }
    }
  }

  void toggleSource(FeedSource source) {
    final next = {..._selectedSources};
    if (!next.add(source)) {
      next.remove(source);
    }
    _selectedSources = Set.unmodifiable(next);
    notifyListeners();
  }

  void toggleTag(ResearchTag tag) {
    final next = {..._selectedTags};
    if (!next.add(tag)) {
      next.remove(tag);
    }
    _selectedTags = Set.unmodifiable(next);
    notifyListeners();
  }

  void clearFilters() {
    if (!hasActiveFilters) return;
    _selectedSources = const {};
    _selectedTags = const {};
    notifyListeners();
  }

  void selectItem(FeedItem? item) {
    _selectedItem = item;
    notifyListeners();
  }

  void clearSelection() {
    _feedEpoch++;
    _selectedCompany = null;
    _allItems = const [];
    _sourceErrors = const {};
    _generalError = null;
    _selectedItem = null;
    _isLoadingFeed = false;
    _secLoaded = false;
    _isLoadingSec = false;
    _financialSnapshot = null;
    _isLoadingSnapshot = false;
    _snapshotError = null;
    _query = '';
    _searchResults = const [];
    notifyListeners();
  }
}
