import '../models/company.dart';

/// Resolves company names and ticker symbols to [Company] records.
abstract interface class TickerRepository {
  /// Returns ranked company matches for [query] (ticker or name substring).
  Future<List<Company>> search(String query, {int limit = 15});

  /// Resolves an exact ticker symbol or exact company name, or `null` if none.
  Future<Company?> resolveExact(String tickerOrName);
}
