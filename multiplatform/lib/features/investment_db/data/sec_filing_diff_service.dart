import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'sec_statements_service.dart';

enum FilingChangeKind { added, removed, modified }

class FilingSentenceChange {
  final FilingChangeKind kind;
  final String? priorText;
  final String? currentText;
  final int materialityScore;
  final List<String> matchedKeywords;

  const FilingSentenceChange({
    required this.kind,
    this.priorText,
    this.currentText,
    required this.materialityScore,
    this.matchedKeywords = const [],
  });

  bool get isHighMateriality => materialityScore >= 2;
}

class FilingSectionDiff {
  final String sectionName;
  final List<FilingSentenceChange> changes;

  const FilingSectionDiff({
    required this.sectionName,
    required this.changes,
  });

  int get addedCount =>
      changes.where((c) => c.kind == FilingChangeKind.added).length;
  int get removedCount =>
      changes.where((c) => c.kind == FilingChangeKind.removed).length;
  int get modifiedCount =>
      changes.where((c) => c.kind == FilingChangeKind.modified).length;
}

class FilingXbrlDelta {
  final String label;
  final String priorYear;
  final String currentYear;
  final double priorValue;
  final double currentValue;

  const FilingXbrlDelta({
    required this.label,
    required this.priorYear,
    required this.currentYear,
    required this.priorValue,
    required this.currentValue,
  });

  double get absDelta => currentValue - priorValue;
  double? get pctDelta =>
      priorValue.abs() > 1e-6 ? ((currentValue / priorValue) - 1.0) * 100.0 : null;
}

class FilingMetadataEntry {
  final String form;
  final String filingDate;
  final String reportDate;
  final String accessionNumber;
  final String primaryDocument;
  final String cik10;

  const FilingMetadataEntry({
    required this.form,
    required this.filingDate,
    required this.reportDate,
    required this.accessionNumber,
    required this.primaryDocument,
    required this.cik10,
  });

  String get edgarUrl {
    final cikNoZeros = int.tryParse(cik10)?.toString() ?? cik10;
    final accClean = accessionNumber.replaceAll('-', '');
    return 'https://www.sec.gov/Archives/edgar/data/$cikNoZeros/$accClean/$primaryDocument';
  }
}

class FilingDiffReport {
  final String ticker;
  final String priorLabel;
  final String currentLabel;
  final List<FilingSectionDiff> sections;
  final List<FilingXbrlDelta> xbrlDeltas;

  const FilingDiffReport({
    required this.ticker,
    required this.priorLabel,
    required this.currentLabel,
    required this.sections,
    this.xbrlDeltas = const [],
  });

  int get totalAdded => sections.fold(0, (s, x) => s + x.addedCount);
  int get totalRemoved => sections.fold(0, (s, x) => s + x.removedCount);
  int get totalModified => sections.fold(0, (s, x) => s + x.modifiedCount);
  int get highMaterialityCount => sections.fold(
        0,
        (s, x) => s + x.changes.where((c) => c.isHighMateriality).length,
      );
}

/// Deterministic, offline-capable SEC 10-K/10-Q filing diff & materiality
/// scorer (#240). Zero embedded LLM API keys — emits a structured
/// [buildFilingDiffAiPrompt] handoff for external AI summarization.
class SecFilingDiffService {
  SecFilingDiffService._();

  static const List<String> _materialKeywords = [
    'litigation',
    'lawsuit',
    'investigation',
    'subpoena',
    'going concern',
    'covenant',
    'default',
    'restatement',
    'impairment',
    'liquidity',
    'debt',
    'tariff',
    'antitrust',
    'cybersecurity',
    'guidance',
    'supply chain',
    'inflation',
    'artificial intelligence',
    'ai ',
    'margin',
    'concentration',
    'regulatory',
    'export control',
  ];

  /// Fetches recent 10-K / 10-K/A / 10-Q metadata from SEC EDGAR submissions API.
  static Future<List<FilingMetadataEntry>> fetchRecentFilings(
    String cik10, {
    int limit = 8,
  }) async {
    final normalized = cik10.padLeft(10, '0');
    final uri =
        Uri.parse('https://data.sec.gov/submissions/CIK$normalized.json');
    final resp = await http.get(
      uri,
      headers: const {
        'User-Agent': 'InvestmentDBApp personal-research@example.com',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 25));
    if (resp.statusCode != 200) {
      throw Exception('SEC submissions HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final recent = ((decoded['filings'] as Map<String, dynamic>?)?['recent']
            as Map<String, dynamic>?) ??
        const {};
    final forms = (recent['form'] as List?) ?? const [];
    final filingDates = (recent['filingDate'] as List?) ?? const [];
    final reportDates = (recent['reportDate'] as List?) ?? const [];
    final accessions = (recent['accessionNumber'] as List?) ?? const [];
    final docs = (recent['primaryDocument'] as List?) ?? const [];

    final out = <FilingMetadataEntry>[];
    for (var i = 0; i < forms.length && out.length < limit; i++) {
      final form = forms[i].toString();
      if (form != '10-K' && form != '10-K/A' && form != '10-Q') continue;
      out.add(
        FilingMetadataEntry(
          form: form,
          filingDate: i < filingDates.length ? filingDates[i].toString() : '',
          reportDate: i < reportDates.length ? reportDates[i].toString() : '',
          accessionNumber:
              i < accessions.length ? accessions[i].toString() : '',
          primaryDocument: i < docs.length ? docs[i].toString() : '',
          cik10: normalized,
        ),
      );
    }
    return out;
  }

  /// Strips scripts, styles, XBRL headers, HTML tags, and decodes common
  /// entities into normalized plain text.
  static String stripHtmlToText(String input) {
    var s = input;
    s = s.replaceAll(
      RegExp(r'<(script|style|ix:header)[^>]*>[\s\S]*?</\1>',
          caseSensitive: false),
      ' ',
    );
    s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    s = s.replaceAll(
      RegExp(r'</(p|div|tr|li|h[1-6])>', caseSensitive: false),
      '\n',
    );
    s = s.replaceAll(RegExp(r'<[^>]+>'), ' ');
    s = s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&#160;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&rsquo;', "'")
        .replaceAll('&lsquo;', "'")
        .replaceAll('&rdquo;', '"')
        .replaceAll('&ldquo;', '"')
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–');
    s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
    s = s.replaceAll(RegExp(r'\n{2,}'), '\n');
    return s.trim();
  }

  /// Splits plain filing text into structured sections: Item 1A Risk Factors,
  /// Item 7 MD&A, and Financial Footnotes (or `Full Excerpt` when headers are absent).
  static Map<String, String> extractFilingSections(String rawText) {
    final text = stripHtmlToText(rawText);
    if (text.isEmpty) return const {};

    final markers = <({String name, RegExp pattern})>[
      (
        name: 'Item 1A — Risk Factors',
        pattern: RegExp(r'\bitem\s+1a\.?\s*[-—:]?\s*risk\s+factors\b',
            caseSensitive: false),
      ),
      (
        name: 'Item 7 — MD&A',
        pattern: RegExp(
          r'\bitem\s+7\.?\s*[-—:]?\s*management[\u0027’]?s\s+discussion\b',
          caseSensitive: false,
        ),
      ),
      (
        name: 'Financial Footnotes',
        pattern: RegExp(
          r'\b(?:notes\s+to\s+(?:the\s+)?consolidated\s+financial\s+statements\b|note\s+\d+\s*[-—.])',
          caseSensitive: false,
        ),
      ),
    ];

    final found = <({String name, int start})>[];
    for (final m in markers) {
      final match = m.pattern.firstMatch(text);
      if (match != null) {
        found.add((name: m.name, start: match.start));
      }
    }
    if (found.isEmpty) {
      return {'Full Filing Excerpt': text};
    }

    found.sort((a, b) => a.start.compareTo(b.start));
    final sections = <String, String>{};
    for (var i = 0; i < found.length; i++) {
      final start = found[i].start;
      final end = i + 1 < found.length ? found[i + 1].start : text.length;
      final body = text.substring(start, end).trim();
      if (body.isNotEmpty) {
        sections[found[i].name] = body;
      }
    }
    return sections;
  }

  /// Computes deterministic sentence-level diffs, materiality rankings, and
  /// optional YoY XBRL numeric deltas between two filing texts.
  static FilingDiffReport diffFilingTexts({
    required String ticker,
    required String priorLabel,
    required String currentLabel,
    required String priorHtmlOrText,
    required String currentHtmlOrText,
    FinancialStatements? statements,
  }) {
    final priorSections = extractFilingSections(priorHtmlOrText);
    final currentSections = extractFilingSections(currentHtmlOrText);
    final allNames = <String>{
      ...priorSections.keys,
      ...currentSections.keys,
    }.toList();

    final diffs = <FilingSectionDiff>[];
    for (final name in allNames) {
      final changes = _diffParagraphs(
        priorSections[name] ?? '',
        currentSections[name] ?? '',
      );
      if (changes.isNotEmpty) {
        diffs.add(FilingSectionDiff(sectionName: name, changes: changes));
      }
    }

    final xbrl = statements == null ? const <FilingXbrlDelta>[] : computeXbrlDeltas(statements);
    return FilingDiffReport(
      ticker: ticker.trim().toUpperCase(),
      priorLabel: priorLabel,
      currentLabel: currentLabel,
      sections: diffs,
      xbrlDeltas: xbrl,
    );
  }

  /// Computes YoY XBRL deltas from the two most recent annual periods.
  static List<FilingXbrlDelta> computeXbrlDeltas(FinancialStatements stmts) {
    if (stmts.years.length < 2) return const [];
    final prevYr = stmts.years[stmts.years.length - 2];
    final currYr = stmts.years.last;
    final out = <FilingXbrlDelta>[];
    for (final row in [
      ...stmts.income.where((r) => r.isBold),
      ...stmts.balance.where((r) => r.isBold),
      ...stmts.cashFlow.where((r) => r.isBold),
    ]) {
      final p = row.valuesByYear[prevYr];
      final c = row.valuesByYear[currYr];
      if (p == null || c == null) continue;
      out.add(
        FilingXbrlDelta(
          label: row.label,
          priorYear: prevYr,
          currentYear: currYr,
          priorValue: p,
          currentValue: c,
        ),
      );
    }
    return out;
  }

  static List<FilingSentenceChange> _diffParagraphs(
    String priorText,
    String currentText,
  ) {
    final priorList = _splitSentences(priorText);
    final currentList = _splitSentences(currentText);

    final priorSet = priorList.toSet();
    final currentSet = currentList.toSet();

    final unmatchedPrior = [
      for (final s in priorList)
        if (!currentSet.contains(s)) s,
    ];
    final unmatchedCurr = [
      for (final s in currentList)
        if (!priorSet.contains(s)) s,
    ];

    final usedPrior = <int>{};
    final changes = <FilingSentenceChange>[];

    for (final curr in unmatchedCurr) {
      final currTokens = _tokens(curr);
      var bestIdx = -1;
      var bestSim = 0.0;
      for (var i = 0; i < unmatchedPrior.length; i++) {
        if (usedPrior.contains(i)) continue;
        final sim = _jaccard(currTokens, _tokens(unmatchedPrior[i]));
        if (sim >= 0.40 && sim > bestSim) {
          bestSim = sim;
          bestIdx = i;
        }
      }
      if (bestIdx >= 0) {
        usedPrior.add(bestIdx);
        final scored = _scoreMateriality('${unmatchedPrior[bestIdx]} $curr');
        changes.add(
          FilingSentenceChange(
            kind: FilingChangeKind.modified,
            priorText: unmatchedPrior[bestIdx],
            currentText: curr,
            materialityScore: scored.score,
            matchedKeywords: scored.keywords,
          ),
        );
      } else {
        final scored = _scoreMateriality(curr);
        changes.add(
          FilingSentenceChange(
            kind: FilingChangeKind.added,
            currentText: curr,
            materialityScore: scored.score,
            matchedKeywords: scored.keywords,
          ),
        );
      }
    }

    for (var i = 0; i < unmatchedPrior.length; i++) {
      if (usedPrior.contains(i)) continue;
      final scored = _scoreMateriality(unmatchedPrior[i]);
      changes.add(
        FilingSentenceChange(
          kind: FilingChangeKind.removed,
          priorText: unmatchedPrior[i],
          materialityScore: scored.score,
          matchedKeywords: scored.keywords,
        ),
      );
    }

    changes.sort((a, b) => b.materialityScore.compareTo(a.materialityScore));
    return changes;
  }

  static List<String> _splitSentences(String text) {
    if (text.trim().isEmpty) return const [];
    final raw = text.split(RegExp(r'(?<=[.!?])\s+|\n+'));
    return [
      for (final part in raw)
        if (part.trim().length >= 16) part.trim(),
    ];
  }

  static Set<String> _tokens(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.length >= 3)
      .toSet();

  static double _jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    final inter = a.intersection(b).length;
    final union = math.max(1, a.union(b).length);
    return inter / union;
  }

  static ({int score, List<String> keywords}) _scoreMateriality(String text) {
    final lower = text.toLowerCase();
    final hits = <String>[];
    for (final kw in _materialKeywords) {
      if (lower.contains(kw)) {
        hits.add(kw.trim());
      }
    }
    return (score: hits.length + (text.length > 160 ? 1 : 0), keywords: hits);
  }

  /// Generates a self-contained zero-API-key prompt summarizing material
  /// prose diffs and YoY XBRL deltas for pasting into any external LLM.
  static String buildFilingDiffAiPrompt(FilingDiffReport report) {
    final buf = StringBuffer()
      ..writeln(
        'Summarize the material year-over-year changes in ${report.ticker} '
        '(${report.priorLabel} → ${report.currentLabel}) below.',
      )
      ..writeln()
      ..writeln(
        'Summary counts: +${report.totalAdded} added, '
        '−${report.totalRemoved} removed, ~${report.totalModified} modified '
        '(${report.highMaterialityCount} high-materiality).',
      )
      ..writeln();

    if (report.xbrlDeltas.isNotEmpty) {
      buf.writeln('Key XBRL YoY Deltas:');
      for (final d in report.xbrlDeltas.take(10)) {
        final pct = d.pctDelta == null
            ? 'n/a'
            : '${d.pctDelta! >= 0 ? '+' : ''}${d.pctDelta!.toStringAsFixed(1)}%';
        buf.writeln(
          '- ${d.label}: ${d.priorYear}=${d.priorValue.toStringAsFixed(0)} '
          '→ ${d.currentYear}=${d.currentValue.toStringAsFixed(0)} ($pct)',
        );
      }
      buf.writeln();
    }

    for (final sec in report.sections) {
      buf.writeln('### ${sec.sectionName}');
      for (final c in sec.changes.take(8)) {
        final tag = switch (c.kind) {
          FilingChangeKind.added => '[ADDED]',
          FilingChangeKind.removed => '[REMOVED]',
          FilingChangeKind.modified => '[MODIFIED]',
        };
        final kw = c.matchedKeywords.isEmpty
            ? ''
            : ' (keywords: ${c.matchedKeywords.join(', ')})';
        if (c.kind == FilingChangeKind.modified) {
          buf
            ..writeln('- $tag$kw')
            ..writeln('  - Prior: ${c.priorText}')
            ..writeln('  - Current: ${c.currentText}');
        } else {
          buf.writeln('- $tag$kw ${c.currentText ?? c.priorText}');
        }
      }
      buf.writeln();
    }
    buf.writeln(
      'Highlight: (1) new or escalated risk factors, (2) shifts in liquidity/debt/margin language, '
      'and (3) whether management narrative matches the XBRL numeric changes.',
    );
    return buf.toString();
  }

  /// Offline sample excerpts demonstrating Risk Factors, MD&A, and Footnotes diffing.
  static ({String prior, String current}) sampleFilingPair(String ticker) => (
        prior: '''
Item 1A. Risk Factors
Our supply chain relies on single-source semiconductor packaging partners in East Asia.
Foreign exchange volatility and interest rate fluctuations may affect our operating margin.
Item 7. Management's Discussion and Analysis
Gross margin improved 120 bps year-over-year driven by higher software attach rates and disciplined cost management.
We believe existing cash balances and operating cash flows are sufficient to fund liquidity needs for the next 12 months.
Note 12. Commitments and Contingencies
The company is not currently party to any material antitrust or regulatory litigation.
''',
        current: '''
Item 1A. Risk Factors
Our supply chain relies on single-source semiconductor packaging partners in East Asia, and newly proposed tariff and export control restrictions may disrupt shipments.
Rapid deployment of artificial intelligence infrastructure introduces elevated capital expenditure and cybersecurity risks.
Item 7. Management's Discussion and Analysis
Gross margin compressed 80 bps year-over-year driven by higher artificial intelligence data center depreciation and tariff costs.
We believe existing cash balances, operating cash flows, and our \$5B revolving debt facility are sufficient to fund liquidity needs for the next 12 months.
Note 12. Commitments and Contingencies
During the fiscal year, the company received a regulatory subpoena relating to antitrust practices and faces material pending litigation.
''',
      );
}
