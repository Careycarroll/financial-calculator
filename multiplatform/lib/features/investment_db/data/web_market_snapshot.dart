import 'dart:convert';

/// Read-only price point for the Flutter Web Market DB prototype (#290).
class WebPricePoint {
  final String date; // YYYY-MM or YYYY-MM-DD
  final double close;

  const WebPricePoint({required this.date, required this.close});

  Map<String, dynamic> toJson() => {'date': date, 'close': close};

  factory WebPricePoint.fromJson(Map<String, dynamic> json) => WebPricePoint(
        date: (json['date'] as String?)?.trim() ?? '',
        close: (json['close'] as num?)?.toDouble() ?? 0.0,
      );
}

/// Read-only ticker record inside a [WebMarketSnapshot].
class WebTickerSeries {
  final String symbol;
  final String name;
  final String assetClass;
  final String source; // 'demo_snapshot' | 'csv_upload' | 'json_upload'
  final List<WebPricePoint> points;

  const WebTickerSeries({
    required this.symbol,
    required this.name,
    this.assetClass = 'Equity',
    this.source = 'demo_snapshot',
    required this.points,
  });

  double get latestClose => points.isNotEmpty ? points.last.close : 0.0;
  double get priorClose =>
      points.length >= 2 ? points[points.length - 2].close : latestClose;
  double get periodChangePct =>
      priorClose > 0 ? ((latestClose / priorClose) - 1.0) * 100.0 : 0.0;
  double get totalChangePct => (points.length >= 2 && points.first.close > 0)
      ? ((latestClose / points.first.close) - 1.0) * 100.0
      : 0.0;
  double get rangeLow => points.isEmpty
      ? 0.0
      : points.map((p) => p.close).reduce((a, b) => a < b ? a : b);
  double get rangeHigh => points.isEmpty
      ? 0.0
      : points.map((p) => p.close).reduce((a, b) => a > b ? a : b);
  String get dateSpan => points.isEmpty
      ? '—'
      : '${points.first.date} .. ${points.last.date}';

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'name': name,
        'assetClass': assetClass,
        'source': source,
        'points': [for (final p in points) p.toJson()],
      };

  factory WebTickerSeries.fromJson(
    Map<String, dynamic> json, {
    String sourceOverride = 'json_upload',
  }) {
    final rawPts = json['points'];
    final pts = <WebPricePoint>[
      if (rawPts is List)
        for (final item in rawPts)
          if (item is Map)
            WebPricePoint.fromJson(Map<String, dynamic>.from(item)),
    ]..sort((a, b) => a.date.compareTo(b.date));
    return WebTickerSeries(
      symbol: ((json['symbol'] as String?) ?? 'UNKNOWN').trim().toUpperCase(),
      name: ((json['name'] as String?) ?? '').trim().isNotEmpty
          ? (json['name'] as String).trim()
          : ((json['symbol'] as String?) ?? 'UNKNOWN').trim().toUpperCase(),
      assetClass: (json['assetClass'] as String?)?.trim() ?? 'Equity',
      source: (json['source'] as String?)?.trim() ?? sourceOverride,
      points: pts,
    );
  }
}

/// Read-only FRED macro series summary for Web Mode (#290).
class WebFredSeries {
  final String seriesId;
  final String title;
  final String units;
  final String asOfDate;
  final double latestValue;
  final double priorValue;

  const WebFredSeries({
    required this.seriesId,
    required this.title,
    required this.units,
    required this.asOfDate,
    required this.latestValue,
    required this.priorValue,
  });

  double get delta => latestValue - priorValue;

  Map<String, dynamic> toJson() => {
        'seriesId': seriesId,
        'title': title,
        'units': units,
        'asOfDate': asOfDate,
        'latestValue': latestValue,
        'priorValue': priorValue,
      };

  factory WebFredSeries.fromJson(Map<String, dynamic> json) => WebFredSeries(
        seriesId: ((json['seriesId'] as String?) ?? '').trim().toUpperCase(),
        title: (json['title'] as String?)?.trim() ?? '',
        units: (json['units'] as String?)?.trim() ?? '',
        asOfDate: (json['asOfDate'] as String?)?.trim() ?? '',
        latestValue: (json['latestValue'] as num?)?.toDouble() ?? 0.0,
        priorValue: (json['priorValue'] as num?)?.toDouble() ?? 0.0,
      );
}

/// Container for the bundled read-only demo snapshot plus optional user uploads.
class WebMarketSnapshot {
  final String snapshotLabel;
  final String asOfDate;
  final List<WebTickerSeries> tickers;
  final List<WebFredSeries> fredSeries;

  const WebMarketSnapshot({
    required this.snapshotLabel,
    required this.asOfDate,
    required this.tickers,
    required this.fredSeries,
  });

  WebMarketSnapshot mergeUploads(List<WebTickerSeries> uploadedTickers) {
    final bySym = <String, WebTickerSeries>{
      for (final t in tickers) t.symbol: t,
    };
    for (final u in uploadedTickers) {
      bySym[u.symbol] = u;
    }
    return WebMarketSnapshot(
      snapshotLabel: snapshotLabel,
      asOfDate: asOfDate,
      tickers: bySym.values.toList()
        ..sort((a, b) => a.symbol.compareTo(b.symbol)),
      fredSeries: fredSeries,
    );
  }
}

/// Parses a `date,close` (or `date,adj_close`) CSV snippet into a
/// [WebTickerSeries] for instant read-only Web inspection.
WebTickerSeries parseWebPriceCsv({
  required String symbol,
  required String csvText,
  String assetClass = 'Uploaded',
}) {
  final cleanSym = symbol.trim().toUpperCase();
  if (cleanSym.isEmpty) {
    throw const FormatException('Ticker symbol cannot be empty.');
  }
  final lines = const LineSplitter().convert(csvText);
  final points = <WebPricePoint>[];
  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final parts = line.split(',');
    if (parts.length < 2) continue;
    final d = parts[0].trim();
    if (d.toLowerCase() == 'date') continue;
    final price = double.tryParse(parts[parts.length - 1].trim()) ??
        double.tryParse(parts[1].trim());
    if (price == null || !price.isFinite || price <= 0) continue;
    points.add(WebPricePoint(date: d, close: price));
  }
  if (points.isEmpty) {
    throw const FormatException(
      'No valid "date,close" rows found. Example:\n2026-01-31,512.40\n2026-02-28,524.10',
    );
  }
  points.sort((a, b) => a.date.compareTo(b.date));
  return WebTickerSeries(
    symbol: cleanSym,
    name: '$cleanSym (Uploaded CSV)',
    assetClass: assetClass,
    source: 'csv_upload',
    points: points,
  );
}

/// Parses a JSON array or `{ "tickers": [...] }` object into uploaded
/// [WebTickerSeries] entries.
List<WebTickerSeries> parseWebMarketSnapshotJson(String rawJson) {
  final decoded = jsonDecode(rawJson);
  final List<dynamic> rawList;
  if (decoded is List) {
    rawList = decoded;
  } else if (decoded is Map && decoded['tickers'] is List) {
    rawList = decoded['tickers'] as List<dynamic>;
  } else {
    throw const FormatException(
      'Expected a JSON array of ticker objects or {"tickers": [...]}.',
    );
  }
  final out = <WebTickerSeries>[];
  for (final item in rawList) {
    if (item is Map) {
      final parsed = WebTickerSeries.fromJson(Map<String, dynamic>.from(item));
      if (parsed.points.isNotEmpty) out.add(parsed);
    }
  }
  if (out.isEmpty) {
    throw const FormatException('JSON contained no tickers with price points.');
  }
  return out;
}

/// Compact illustrative demo snapshot compiled directly into Dart so Web builds
/// load instantly with zero WASM overhead or extra asset configuration (#290).
WebMarketSnapshot buildDefaultDemoWebMarketSnapshot() => const WebMarketSnapshot(
      snapshotLabel: 'Illustrative Bundled Demo Snapshot (Read-Only)',
      asOfDate: '2026-11-30',
      tickers: [
        WebTickerSeries(
          symbol: 'SPY',
          name: 'SPDR S&P 500 ETF Trust',
          assetClass: 'US Equity',
          points: [
            WebPricePoint(date: '2026-06', close: 548.20),
            WebPricePoint(date: '2026-07', close: 556.80),
            WebPricePoint(date: '2026-08', close: 549.40),
            WebPricePoint(date: '2026-09', close: 562.10),
            WebPricePoint(date: '2026-10', close: 571.50),
            WebPricePoint(date: '2026-11', close: 583.40),
          ],
        ),
        WebTickerSeries(
          symbol: 'QQQ',
          name: 'Invesco QQQ Trust',
          assetClass: 'US Growth',
          points: [
            WebPricePoint(date: '2026-06', close: 472.10),
            WebPricePoint(date: '2026-07', close: 486.30),
            WebPricePoint(date: '2026-08', close: 471.80),
            WebPricePoint(date: '2026-09', close: 492.40),
            WebPricePoint(date: '2026-10', close: 505.20),
            WebPricePoint(date: '2026-11', close: 519.60),
          ],
        ),
        WebTickerSeries(
          symbol: 'VTI',
          name: 'Vanguard Total Stock Market ETF',
          assetClass: 'US Equity',
          points: [
            WebPricePoint(date: '2026-06', close: 270.40),
            WebPricePoint(date: '2026-07', close: 275.10),
            WebPricePoint(date: '2026-08', close: 272.00),
            WebPricePoint(date: '2026-09', close: 278.90),
            WebPricePoint(date: '2026-10', close: 283.10),
            WebPricePoint(date: '2026-11', close: 289.50),
          ],
        ),
        WebTickerSeries(
          symbol: 'BND',
          name: 'Vanguard Total Bond Market ETF',
          assetClass: 'Fixed Income',
          points: [
            WebPricePoint(date: '2026-06', close: 72.15),
            WebPricePoint(date: '2026-07', close: 72.90),
            WebPricePoint(date: '2026-08', close: 73.45),
            WebPricePoint(date: '2026-09', close: 73.10),
            WebPricePoint(date: '2026-10', close: 72.65),
            WebPricePoint(date: '2026-11', close: 73.30),
          ],
        ),
        WebTickerSeries(
          symbol: 'GLD',
          name: 'SPDR Gold Shares',
          assetClass: 'Commodities',
          points: [
            WebPricePoint(date: '2026-06', close: 224.80),
            WebPricePoint(date: '2026-07', close: 229.60),
            WebPricePoint(date: '2026-08', close: 235.10),
            WebPricePoint(date: '2026-09', close: 241.00),
            WebPricePoint(date: '2026-10', close: 239.20),
            WebPricePoint(date: '2026-11', close: 246.70),
          ],
        ),
      ],
      fredSeries: [
        WebFredSeries(
          seriesId: 'DGS10',
          title: '10-Year Treasury Yield',
          units: '%',
          asOfDate: '2026-11-27',
          latestValue: 4.22,
          priorValue: 4.31,
        ),
        WebFredSeries(
          seriesId: 'T10Y2Y',
          title: '10Y − 2Y Treasury Spread',
          units: '%',
          asOfDate: '2026-11-27',
          latestValue: 0.28,
          priorValue: 0.19,
        ),
        WebFredSeries(
          seriesId: 'FEDFUNDS',
          title: 'Effective Federal Funds Rate',
          units: '%',
          asOfDate: '2026-11-01',
          latestValue: 3.75,
          priorValue: 4.00,
        ),
        WebFredSeries(
          seriesId: 'CPIAUCSL',
          title: 'CPI All Urban (YoY est.)',
          units: '%',
          asOfDate: '2026-10-01',
          latestValue: 2.6,
          priorValue: 2.7,
        ),
        WebFredSeries(
          seriesId: 'UNRATE',
          title: 'US Unemployment Rate',
          units: '%',
          asOfDate: '2026-10-01',
          latestValue: 4.1,
          priorValue: 4.1,
        ),
        WebFredSeries(
          seriesId: 'DEXUSEU',
          title: 'USD / EUR Spot Rate',
          units: 'USD/EUR',
          asOfDate: '2026-11-27',
          latestValue: 1.072,
          priorValue: 1.064,
        ),
        WebFredSeries(
          seriesId: 'DEXJPUS',
          title: 'JPY / USD Spot Rate',
          units: 'JPY/USD',
          asOfDate: '2026-11-27',
          latestValue: 149.8,
          priorValue: 151.2,
        ),
      ],
    );
