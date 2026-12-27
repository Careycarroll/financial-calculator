import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/compact_token_codec.dart';
import '../models/market_hypothesis.dart';
import '../models/saved_portfolio.dart';
import '../models/tool_io_envelope.dart';

/// Pure-Dart read-only reader for Flutter `SharedPreferences` workspace stores
/// (saved portfolios, hypotheses, and run journal entries) (#315).
///
/// Supports either an explicit JSON file (`--prefs-file` / `FC_PREFS_JSON`) or,
/// on macOS, read-only conversion of the app's `NSUserDefaults` plist via
/// `plutil -convert json -o -`.
class HeadlessWorkspaceReader {
  static const String macOsBundleId = 'com.example.financialCalculator';
  static const String portfoliosKey = 'fc_saved_portfolios_v1';
  static const String hypothesesKey = 'fc_market_hypotheses_v1';
  static const String runJournalV2Key = 'fc_run_journal_entries_v2';
  static const String runJournalV1Key = 'fc_run_journal_entries_v1';

  final String? prefsJsonPath;

  const HeadlessWorkspaceReader({this.prefsJsonPath});

  /// Loads raw key-value prefs map, returning `(data, source, unavailableReason)`.
  Future<({Map<String, dynamic>? data, String source, String? reason})>
      _loadPrefs() async {
    final explicit = prefsJsonPath?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      final file = File(explicit);
      if (!file.existsSync()) {
        return (
          data: null,
          source: 'prefs_json',
          reason: 'Workspace prefs JSON not found at "$explicit".',
        );
      }
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map) {
          return (
            data: null,
            source: 'prefs_json',
            reason: 'Workspace prefs JSON root must be an object.',
          );
        }
        return (
          data: Map<String, dynamic>.from(decoded),
          source: explicit,
          reason: null,
        );
      } catch (e) {
        return (
          data: null,
          source: 'prefs_json',
          reason: 'Failed to parse prefs JSON "$explicit": $e',
        );
      }
    }

    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home == null || home.isEmpty) {
        return (
          data: null,
          source: 'macos_plist',
          reason: 'HOME not set; pass --prefs-file or set FC_PREFS_JSON.',
        );
      }
      final plistPath = p.join(
        home,
        'Library',
        'Preferences',
        '$macOsBundleId.plist',
      );
      if (!File(plistPath).existsSync()) {
        return (
          data: null,
          source: 'macos_plist',
          reason:
              'macOS preferences plist not found at "$plistPath". Pass --prefs-file or set FC_PREFS_JSON.',
        );
      }
      try {
        final res = await Process.run(
          'plutil',
          ['-convert', 'json', '-o', '-', plistPath],
        );
        if (res.exitCode != 0) {
          return (
            data: null,
            source: 'macos_plist',
            reason: 'plutil failed (exit ${res.exitCode}): ${res.stderr}',
          );
        }
        final decoded = jsonDecode(res.stdout as String);
        if (decoded is Map) {
          return (
            data: Map<String, dynamic>.from(decoded),
            source: plistPath,
            reason: null,
          );
        }
      } catch (e) {
        return (
          data: null,
          source: 'macos_plist',
          reason: 'Failed reading macOS prefs plist: $e',
        );
      }
    }

    return (
      data: null,
      source: 'none',
      reason: 'No workspace prefs configured. Pass --prefs-file or set FC_PREFS_JSON.',
    );
  }

  Object? _lookup(Map<String, dynamic> map, String key) {
    if (map.containsKey(key)) return map[key];
    final prefixed = 'flutter.$key';
    if (map.containsKey(prefixed)) return map[prefixed];
    return null;
  }

  Future<Map<String, dynamic>> listSavedPortfolios() async {
    final loaded = await _loadPrefs();
    final data = loaded.data;
    if (data == null) {
      return {
        'available': false,
        'source': loaded.source,
        'reason': loaded.reason,
        'portfolios': const <Object>[],
      };
    }
    final raw = _lookup(data, portfoliosKey);
    if (raw is! String || raw.trim().isEmpty) {
      return {
        'available': true,
        'source': loaded.source,
        'portfolios': const <Object>[],
      };
    }
    final list = SavedPortfolio.decodeList(raw);
    return {
      'available': true,
      'source': loaded.source,
      'count': list.length,
      'portfolios': [for (final pf in list) pf.toJson()],
    };
  }

  Future<Map<String, dynamic>> getDueHypotheses({DateTime? now}) async {
    final loaded = await _loadPrefs();
    final data = loaded.data;
    if (data == null) {
      return {
        'available': false,
        'source': loaded.source,
        'reason': loaded.reason,
        'due': const <Object>[],
      };
    }
    final raw = _lookup(data, hypothesesKey);
    if (raw is! String || raw.trim().isEmpty) {
      return {
        'available': true,
        'source': loaded.source,
        'count': 0,
        'due': const <Object>[],
      };
    }
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawHyps = (decoded['hypotheses'] as List<dynamic>?) ?? const [];
    final rawReviews = (decoded['reviews'] as List<dynamic>?) ?? const [];
    final reviewedIds = <String>{
      for (final r in rawReviews)
        if (r is Map && r['hypothesisId'] is String)
          r['hypothesisId'] as String,
    };
    final refNow = now ?? DateTime.now();
    final due = <Map<String, dynamic>>[];
    for (final item in rawHyps) {
      if (item is! Map) continue;
      try {
        final h = MarketHypothesis.fromJson(Map<String, dynamic>.from(item));
        if (!reviewedIds.contains(h.id) && h.isDueBy(refNow)) {
          due.add(h.toJson());
        }
      } catch (_) {}
    }
    return {
      'available': true,
      'source': loaded.source,
      'count': due.length,
      'totalHypotheses': rawHyps.length,
      'due': due,
    };
  }

  Future<Map<String, dynamic>> getRunJournal({
    int limit = 20,
    String? tool,
  }) async {
    final loaded = await _loadPrefs();
    final data = loaded.data;
    if (data == null) {
      return {
        'available': false,
        'source': loaded.source,
        'reason': loaded.reason,
        'entries': const <Object>[],
      };
    }
    final rawV2 = _lookup(data, runJournalV2Key);
    final rawV1 = _lookup(data, runJournalV1Key);
    final raw = (rawV2 is String && rawV2.isNotEmpty)
        ? rawV2
        : (rawV1 is String && rawV1.isNotEmpty ? rawV1 : null);
    if (raw == null) {
      return {
        'available': true,
        'source': loaded.source,
        'count': 0,
        'entries': const <Object>[],
      };
    }
    final decoded = jsonDecode(raw) as List<dynamic>;
    final entries = <Map<String, dynamic>>[];
    final toolFilter = tool?.trim();
    var skipped = 0;
    for (final item in decoded) {
      if (item is! Map) {
        skipped++;
        continue;
      }
      try {
        final m = Map<String, dynamic>.from(item);
        final token = m['token'];
        final env = token is String && token.isNotEmpty
            ? ToolIoEnvelope.parse(decodeCompactTokenPayload(token))
            : ToolIoEnvelope.fromJson(
                Map<String, dynamic>.from(m['envelope'] as Map),
              );
        if (toolFilter != null &&
            toolFilter.isNotEmpty &&
            env.tool != toolFilter) {
          continue;
        }
        entries.add({
          'runId': (m['runId'] as String?) ?? env.runId ?? '',
          'note': (m['note'] as String?) ?? '',
          'pinned': (m['pinned'] as bool?) ?? false,
          'savedAt': (m['savedAt'] as String?) ?? env.timestamp,
          'envelope': env.toJson(),
        });
      } catch (_) {
        skipped++;
      }
    }
    entries.sort(
      (a, b) => (b['savedAt'] as String).compareTo(a['savedAt'] as String),
    );
    final bounded = entries.take(limit.clamp(1, 200)).toList();
    return {
      'available': true,
      'source': loaded.source,
      'count': bounded.length,
      'totalMatching': entries.length,
      if (skipped > 0) 'skippedCorruptCount': skipped,
      'entries': bounded,
    };
  }
}
