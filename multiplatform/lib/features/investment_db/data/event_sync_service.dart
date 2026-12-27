import '../core/http/app_http_client.dart';
import 'api_keys.dart';
import 'event_attribution_service.dart';
import 'fred_calendar_service.dart';
import 'market_db.dart';
import 'repositories/ticker_repository_impl.dart';
import 'sources/sec_edgar_feed_source.dart';
import 'sources/sec_edgar_ticker_source.dart';

/// Result returned by [EventSyncService.syncForSymbol].
class EventSyncResult {
  final int secEventsSaved;
  final int macroEventsSaved;
  final bool skippedRecent;
  final String message;

  const EventSyncResult({
    this.secEventsSaved = 0,
    this.macroEventsSaved = 0,
    this.skippedRecent = false,
    required this.message,
  });
}

/// Syncs authoritative SEC EDGAR filings (`8-K` Item `2.02` earnings releases,
/// `10-Q`, `10-K`) and optional FRED key macro release dates into SQLite
/// `market_events` with a 24h skip-recent cache (#241).
class EventSyncService {
  static final AppHttpClient _sharedHttp = DefaultAppHttpClient();
  static final TickerRepositoryImpl _sharedTickerRepo = TickerRepositoryImpl(
    SecEdgarTickerSource(_sharedHttp),
  );
  static final SecEdgarFeedSource _sharedSecFeed =
      SecEdgarFeedSource(_sharedHttp);
  static final RegExp _filedDateRe = RegExp(r'Filed (\d{4}-\d{2}-\d{2})');

  static const Duration defaultTtl = Duration(hours: 24);
  static const List<String> _keyFredReleasePatterns = [
    'consumer price index',
    'employment situation',
    'gross domestic product',
    'personal income and outlays',
    'producer price index',
    'advance monthly sales for retail',
    'retail sales',
    'federal open market committee',
    'h.15 selected interest rates',
  ];

  /// Fetches and caches SEC filings for [symbol] plus optional FRED macro
  /// releases (when `FRED_API_KEY` exists in `.env` beside the DB).
  static Future<EventSyncResult> syncForSymbol({
    required MarketDb db,
    required String symbol,
    bool force = false,
    Duration ttl = defaultTtl,
  }) async {
    final sym = symbol.trim().toUpperCase();
    final now = DateTime.now().toUtc();
    final nowIso = now.toIso8601String();
    var secSaved = 0;
    var macroSaved = 0;
    var skippedSec = false;
    final notes = <String>[];

    // 1) SEC EDGAR filings (free, authoritative, no API key required).
    final lastSec = await db.lastEventSyncAt(sym);
    if (!force && lastSec != null && now.difference(lastSec.toUtc()) < ttl) {
      skippedSec = true;
    } else {
      try {
        final company = await _sharedTickerRepo.resolveExact(sym);
        if (company == null) {
          notes.add('No SEC CIK for $sym (ETF/index/non-US)');
        } else {
          final items = await _sharedSecFeed.fetch(
            company,
            maxItems: 80,
            maxForm4Items: 0,
          );
          final toSave = <StoredMarketEvent>[];
          for (final item in items) {
            final match = _filedDateRe.firstMatch(item.summary);
            final dt = item.publishedAt.toUtc();
            final dateStr = match?.group(1) ??
                '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
            final kind =
                EventAttributionService.classifySecFilingKind(item.title);
            toSave.add(
              StoredMarketEvent(
                symbol: sym,
                date: dateStr,
                kind: kind,
                title: item.title,
                detail: item.summary,
                url: item.url,
                source: 'sec_edgar',
                fetchedAt: nowIso,
              ),
            );
          }
          if (toSave.isNotEmpty) {
            await db.upsertMarketEvents(toSave);
            secSaved = toSave.length;
          }
        }
      } catch (e) {
        notes.add('SEC sync skipped: $e');
      }
    }

    // 2) Optional FRED macro calendar releases (only when API key exists).
    final lastMacro =
        await db.lastEventSyncAt(EventAttributionService.macroSymbol);
    final fredKey = await ApiKeys.getFredKey();
    if (fredKey.trim().isNotEmpty &&
        (force ||
            lastMacro == null ||
            now.difference(lastMacro.toUtc()) >= ttl)) {
      try {
        final releases = await FredCalendarService.fetchUpcoming(
          apiKey: fredKey,
          daysAhead: 120,
        );
        final filtered = <StoredMarketEvent>[];
        for (final r in releases) {
          final lower = r.releaseName.toLowerCase();
          if (!_keyFredReleasePatterns.any(lower.contains)) continue;
          filtered.add(
            StoredMarketEvent(
              symbol: EventAttributionService.macroSymbol,
              date: r.date,
              kind: TimelineEventKind.macroRelease,
              title: r.releaseName,
              detail: 'FRED release #${r.releaseId} (${r.date})',
              source: 'fred_calendar',
              fetchedAt: nowIso,
            ),
          );
        }
        if (filtered.isNotEmpty) {
          await db.upsertMarketEvents(filtered);
          macroSaved = filtered.length;
        }
      } catch (e) {
        notes.add('FRED sync skipped: $e');
      }
    }

    if (skippedSec && macroSaved == 0 && notes.isEmpty) {
      return const EventSyncResult(
        skippedRecent: true,
        message: 'Events already synced within the last 24h.',
      );
    }
    final summaryParts = <String>[
      if (secSaved > 0) '$secSaved SEC filings',
      if (macroSaved > 0) '$macroSaved macro releases',
      ...notes,
    ];
    return EventSyncResult(
      secEventsSaved: secSaved,
      macroEventsSaved: macroSaved,
      message: summaryParts.isEmpty
          ? 'No new events found.'
          : summaryParts.join(' · '),
    );
  }
}
