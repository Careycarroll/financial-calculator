import '../models/series_provenance.dart';
import 'factor_engine.dart';

enum CsvValueKind {
  price,
  returnDecimal,
  returnPercent,
}

class CsvTableInspection {
  final String delimiter;
  final List<String> headers;
  final List<List<String>> previewRows;
  final int dateColIndex;
  final int valueColIndex;
  final CsvValueKind valueKind;

  const CsvTableInspection({
    required this.delimiter,
    required this.headers,
    required this.previewRows,
    required this.dateColIndex,
    required this.valueColIndex,
    required this.valueKind,
  });
}

class DailyPriceRow {
  final String date;
  final double close;
  final double adjClose;

  const DailyPriceRow({
    required this.date,
    required this.close,
    required this.adjClose,
  });
}

class ParsedCsvResult {
  final String ticker;
  final List<DailyPriceRow> rows;
  final List<String> warnings;
  final bool hasAdjCloseColumn;
  final int adjFallbackCount;

  const ParsedCsvResult({
    required this.ticker,
    required this.rows,
    required this.warnings,
    this.hasAdjCloseColumn = false,
    this.adjFallbackCount = 0,
  });
}

class MonthlyPriceRow {
  final String date;
  final String firstTradingDate;
  final double close;
  final double adjClose;

  const MonthlyPriceRow({
    required this.date,
    required this.firstTradingDate,
    required this.close,
    required this.adjClose,
  });
}

/// Extracts uppercase ticker symbol from filenames like "VOO.csv" or "voo.us.txt".
String extractTickerFromFilename(String filename) {
  final base = filename.split(RegExp(r'[/\\]')).last;
  final cleaned = base
      .replaceAll(RegExp(r'\.(us|txt|csv)$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\.(us|txt|csv)$', caseSensitive: false), '')
      .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '')
      .toUpperCase();
  return cleaned.isEmpty ? 'CUSTOM' : cleaned;
}

/// Detects delimiter among tab, semicolon, and comma.
String detectDelimiter(String headerLine) {
  final tabs = '\t'.allMatches(headerLine).length;
  final semis = ';'.allMatches(headerLine).length;
  final commas = ','.allMatches(headerLine).length;
  if (tabs >= commas && tabs >= semis && tabs > 0) return '\t';
  if (semis > commas && semis > 0) return ';';
  return ',';
}

/// Normalizes YYYY-MM-DD, YYYYMMDD, YYYY/MM/DD, or MM/DD/YYYY into YYYY-MM-DD (or YYYY-MM).
String? normalizeDateString(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;

  final compact = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(s);
  if (compact != null) {
    return '${compact.group(1)}-${compact.group(2)}-${compact.group(3)}';
  }

  final ymd = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(s);
  if (ymd != null) {
    return '${ymd.group(1)}-${ymd.group(2)!.padLeft(2, '0')}-${ymd.group(3)!.padLeft(2, '0')}';
  }

  final mdy = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(s);
  if (mdy != null) {
    return '${mdy.group(3)}-${mdy.group(1)!.padLeft(2, '0')}-${mdy.group(2)!.padLeft(2, '0')}';
  }

  final ym = RegExp(r'^(\d{4})[-/.](\d{1,2})$').firstMatch(s);
  if (ym != null) {
    return '${ym.group(1)}-${ym.group(2)!.padLeft(2, '0')}';
  }

  return null;
}

/// Inspects raw delimited text for an Excel-style column-mapping preview.
CsvTableInspection inspectCsvTable(String text, {int maxPreviewRows = 5}) {
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.isEmpty) {
    throw const FormatException('Paste CSV, TSV, or Stooq rows first.');
  }

  final delimiter = detectDelimiter(lines.first);
  List<String> splitRow(String line) => line
      .split(delimiter)
      .map((c) => c.trim().replaceAll(RegExp(r'''^["'<]+|["'>]+$'''), ''))
      .toList();

  final headers = splitRow(lines.first);
  final norm = headers
      .map((h) => h.toLowerCase().replaceAll(RegExp(r'''[\s_<>\-'"]+'''), ''))
      .toList();

  int dateIdx = norm.indexWhere(
    (h) => h == 'date' || h == 'datetime' || h == 'timestamp' || h == 'month',
  );
  if (dateIdx == -1) dateIdx = 0;

  int valIdx = norm.indexWhere(
    (h) => h == 'adjclose' || h == 'adjustedclose' || h == 'adj_close',
  );
  var kind = CsvValueKind.price;
  if (valIdx == -1) {
    valIdx = norm.indexWhere((h) => h == 'close' || h == 'last' || h == 'price');
  }
  if (valIdx == -1) {
    valIdx = norm.indexWhere(
      (h) => h.contains('return') || h == 'ret' || h.contains('pct'),
    );
    if (valIdx != -1) kind = CsvValueKind.returnDecimal;
  }
  if (valIdx == -1) {
    valIdx = headers.length > 1 ? 1 : 0;
  }

  final previewRows = <List<String>>[];
  for (int i = 1; i < lines.length && previewRows.length < maxPreviewRows; i++) {
    previewRows.add(splitRow(lines[i]));
  }

  // Detect percent strings like "2.45%" regardless of header name
  if (previewRows.isNotEmpty && valIdx < previewRows.first.length) {
    if (previewRows.any((r) => valIdx < r.length && r[valIdx].contains('%'))) {
      kind = CsvValueKind.returnPercent;
    }
  }

  return CsvTableInspection(
    delimiter: delimiter,
    headers: headers,
    previewRows: previewRows,
    dateColIndex: dateIdx,
    valueColIndex: valIdx,
    valueKind: kind,
  );
}

/// Parses delimited text using explicit column mapping into a [FactorFund].
FactorFund parseMappedTableToFactorFund(
  String text, {
  required int dateColIndex,
  required int valueColIndex,
  required CsvValueKind valueKind,
  String filename = 'custom.csv',
  String? tickerOverride,
  String? nameOverride,
  PriceAdjustmentType adjustmentType = PriceAdjustmentType.unknown,
  String source = 'local_csv',
}) {
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.length < 2) {
    throw FormatException('File "$filename" contains no data rows.');
  }

  final delimiter = detectDelimiter(lines.first);
  final sym = (tickerOverride != null && tickerOverride.trim().isNotEmpty)
      ? tickerOverride.trim().toUpperCase()
      : extractTickerFromFilename(filename);

  if (valueKind == CsvValueKind.price) {
    final rows = <DailyPriceRow>[];
    for (int i = 1; i < lines.length; i++) {
      final parts = lines[i]
          .split(delimiter)
          .map((p) => p.trim().replaceAll(RegExp(r'''^["']|["']$'''), ''))
          .toList();
      if (dateColIndex >= parts.length || valueColIndex >= parts.length) continue;

      final normDate = normalizeDateString(parts[dateColIndex]);
      final numStr = parts[valueColIndex].replaceAll(RegExp(r'[,$]'), '');
      final val = double.tryParse(numStr);
      if (normDate != null && val != null && val.isFinite && val > 0) {
        rows.add(DailyPriceRow(date: normDate, close: val, adjClose: val));
      }
    }
    final monthly = resampleToMonthly(rows);
    if (monthly.length < 2) {
      throw FormatException('Need at least 2 months of price data in "$filename".');
    }
    final returns = <MonthlyReturnPoint>[];
    for (int i = 1; i < monthly.length; i++) {
      final prev = monthly[i - 1].adjClose;
      final curr = monthly[i].adjClose;
      if (prev > 0) {
        returns.add(MonthlyReturnPoint(date: monthly[i].date, ret: (curr - prev) / prev));
      }
    }
    return FactorFund(
      ticker: sym,
      name: (nameOverride != null && nameOverride.trim().isNotEmpty)
          ? nameOverride.trim()
          : '$sym (Imported)',
      returns: returns,
      provenance: SeriesProvenance(
        source: source,
        adjustmentType: adjustmentType,
        firstDate: returns.first.date,
        lastDate: returns.last.date,
        fetchedAt: DateTime.now().toUtc().toIso8601String(),
        observationCount: returns.length,
        vintageStatus: DataVintageStatus.unknown,
      ),
    );
  }

  // Return mode (monthly returns directly)
  final monthMap = <String, double>{};
  for (int i = 1; i < lines.length; i++) {
    final parts = lines[i]
        .split(delimiter)
        .map((p) => p.trim().replaceAll(RegExp(r'''^["']|["']$'''), ''))
        .toList();
    if (dateColIndex >= parts.length || valueColIndex >= parts.length) continue;

    final normDate = normalizeDateString(parts[dateColIndex]);
    if (normDate == null) continue;
    final yyyymm = normDate.length >= 7 ? normDate.substring(0, 7) : normDate;

    final rawValStr = parts[valueColIndex].replaceAll('%', '').trim();
    final val = double.tryParse(rawValStr);
    if (val == null || !val.isFinite) continue;

    final dec = (valueKind == CsvValueKind.returnPercent || parts[valueColIndex].contains('%'))
        ? val / 100.0
        : val;
    monthMap[yyyymm] = dec;
  }

  if (monthMap.length < 2) {
    throw FormatException('Need at least 2 monthly return rows in "$filename".');
  }
  final keys = monthMap.keys.toList()..sort();
  final returns = [for (final k in keys) MonthlyReturnPoint(date: k, ret: monthMap[k]!)];
  return FactorFund(
    ticker: sym,
    name: (nameOverride != null && nameOverride.trim().isNotEmpty)
        ? nameOverride.trim()
        : '$sym (Imported)',
    returns: returns,
    provenance: SeriesProvenance(
      source: source,
      adjustmentType: adjustmentType,
      firstDate: returns.first.date,
      lastDate: returns.last.date,
      fetchedAt: DateTime.now().toUtc().toIso8601String(),
      observationCount: returns.length,
      vintageStatus: DataVintageStatus.unknown,
    ),
  );
}

/// Parses Yahoo Finance CSV or Stooq .us.txt data into daily price rows.
ParsedCsvResult parseCsvPrices(String text, {String filename = 'data.csv'}) {
  final inspection = inspectCsvTable(text, maxPreviewRows: 1);
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.length < 2) {
    throw FormatException('File "$filename" contains no data rows.');
  }

  final normHeaders = inspection.headers
      .map((h) => h.toLowerCase().replaceAll(RegExp(r'''[\s_<>\-'"]+'''), ''))
      .toList();

  final dateIdx = normHeaders.indexWhere(
    (h) => h == 'date' || h == 'datetime' || h == 'timestamp',
  );
  final adjIdx = normHeaders.indexWhere(
    (h) => h == 'adjclose' || h == 'adjustedclose' || h == 'adj_close',
  );
  final closeIdx = normHeaders.indexWhere(
    (h) => h == 'close' || h == 'last',
  );

  if (dateIdx == -1) {
    throw FormatException('Could not find a "Date" column in "$filename".');
  }
  if (adjIdx == -1 && closeIdx == -1) {
    throw FormatException('Could not find "Adj Close" or "Close" in "$filename".');
  }

  final warnings = <String>[];
  if (adjIdx == -1) {
    warnings.add('Using unadjusted "Close" (no "Adj Close" column in "$filename").');
  }

  final rows = <DailyPriceRow>[];
  var adjFallbackCount = 0;
  for (int i = 1; i < lines.length; i++) {
    final parts = lines[i]
        .split(inspection.delimiter)
        .map((p) => p.trim().replaceAll(RegExp(r'''^["']|["']$'''), ''))
        .toList();
    if (parts.length <= dateIdx) continue;

    final normalizedDate = normalizeDateString(parts[dateIdx]);
    final adjClose = adjIdx != -1 && adjIdx < parts.length
        ? double.tryParse(parts[adjIdx])
        : null;
    final rawClose = closeIdx != -1 && closeIdx < parts.length
        ? double.tryParse(parts[closeIdx])
        : null;

    if (adjIdx != -1 && adjClose == null && rawClose != null) {
      adjFallbackCount++;
    }
    final validAdj = adjClose ?? rawClose;
    final validClose = rawClose ?? validAdj;

    if (normalizedDate != null &&
        validAdj != null &&
        validClose != null &&
        validAdj.isFinite &&
        validAdj > 0) {
      rows.add(DailyPriceRow(
        date: normalizedDate,
        close: validClose,
        adjClose: validAdj,
      ));
    }
  }

  if (rows.isEmpty) {
    throw FormatException('No valid numeric price rows found in "$filename".');
  }

  return ParsedCsvResult(
    ticker: extractTickerFromFilename(filename),
    rows: rows,
    warnings: warnings,
    hasAdjCloseColumn: adjIdx != -1,
    adjFallbackCount: adjFallbackCount,
  );
}

/// Resamples daily rows to monthly records using the first trading day of each month.
List<MonthlyPriceRow> resampleToMonthly(List<DailyPriceRow> rows) {
  if (rows.isEmpty) return const [];
  final sorted = [...rows]..sort((a, b) => a.date.compareTo(b.date));
  final ymdRe = RegExp(r'^(\d{4})[-/.](\d{1,2})');
  final ymRe = RegExp(r'^\d{4}-\d{2}$');

  final monthMap = <String, MonthlyPriceRow>{};
  for (final r in sorted) {
    String? yyyymm;
    final match = ymdRe.firstMatch(r.date);
    if (match != null) {
      yyyymm = '${match.group(1)}-${match.group(2)!.padLeft(2, '0')}';
    } else if (ymRe.hasMatch(r.date)) {
      yyyymm = r.date;
    }
    if (yyyymm == null) continue;

    monthMap.putIfAbsent(
      yyyymm,
      () => MonthlyPriceRow(
        date: yyyymm!,
        firstTradingDate: r.date,
        close: r.close,
        adjClose: r.adjClose,
      ),
    );
  }

  final keys = monthMap.keys.toList()..sort();
  return [for (final k in keys) monthMap[k]!];
}

/// Converts CSV/Stooq price text into a [FactorFund] with monthly percentage returns.
FactorFund parseCsvToFactorFund(
  String text, {
  String filename = 'data.csv',
  String? tickerOverride,
  String? nameOverride,
  String source = 'local_csv',
  PriceAdjustmentType? adjustmentTypeOverride,
}) {
  final parsed = parseCsvPrices(text, filename: filename);
  final monthly = resampleToMonthly(parsed.rows);
  if (monthly.length < 2) {
    throw FormatException('Need at least 2 months of data in "$filename".');
  }

  final returns = <MonthlyReturnPoint>[];
  for (int i = 1; i < monthly.length; i++) {
    final prev = monthly[i - 1].adjClose;
    final curr = monthly[i].adjClose;
    if (prev > 0) {
      returns.add(MonthlyReturnPoint(
        date: monthly[i].date,
        ret: (curr - prev) / prev,
      ));
    }
  }

  final sym = (tickerOverride != null && tickerOverride.trim().isNotEmpty)
      ? tickerOverride.trim().toUpperCase()
      : parsed.ticker;

  final inferredAdj = adjustmentTypeOverride ??
      (parsed.hasAdjCloseColumn
          ? PriceAdjustmentType.totalReturnAdj
          : PriceAdjustmentType.priceOnly);
  final note = parsed.warnings.isNotEmpty
      ? parsed.warnings.join(' ')
      : (parsed.adjFallbackCount > 0
          ? '${parsed.adjFallbackCount} row(s) fell back from missing Adj Close to Close.'
          : null);

  return FactorFund(
    ticker: sym,
    name: (nameOverride != null && nameOverride.trim().isNotEmpty)
        ? nameOverride.trim()
        : '$sym (Imported)',
    returns: returns,
    provenance: SeriesProvenance(
      source: source,
      adjustmentType: inferredAdj,
      firstDate: returns.first.date,
      lastDate: returns.last.date,
      fetchedAt: DateTime.now().toUtc().toIso8601String(),
      observationCount: returns.length,
      hasAdjustmentFallback: parsed.adjFallbackCount > 0,
      vintageStatus: DataVintageStatus.unknown,
      note: note,
    ),
  );
}
