import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/compact_token_codec.dart';
import '../models/tool_io_envelope.dart';
import 'diagnostics_log.dart';

/// Persisted journal entry wrapping a reproducible [ToolIoEnvelope]
/// with an optional thesis note and pin status.
class RunJournalEntry {
  final String runId;
  final ToolIoEnvelope envelope;
  final String note;
  final bool pinned;
  final String savedAt;

  const RunJournalEntry({
    required this.runId,
    required this.envelope,
    this.note = '',
    this.pinned = false,
    required this.savedAt,
  });

  RunJournalEntry copyWith({String? note, bool? pinned}) => RunJournalEntry(
        runId: runId,
        envelope: envelope,
        note: note ?? this.note,
        pinned: pinned ?? this.pinned,
        savedAt: savedAt,
      );

  Map<String, dynamic> toJson() => {
        'runId': runId,
        'envelope': envelope.toJson(),
        'note': note,
        'pinned': pinned,
        'savedAt': savedAt,
      };

  /// Serializes for local storage using lossless zlib compression (`z1:`) on
  /// native platforms while falling back to plain JSON on Web (avoiding `j1:`
  /// Base64url +33% expansion inside `localStorage`).
  Map<String, dynamic> toStorageJson() {
    final encoded = encodeCompactTokenPayload(
      ToolIoEnvelope.canonicalJsonEncode(envelope.toJson()),
    );
    if (encoded.startsWith('z1:')) {
      return {
        'runId': runId,
        'token': encoded,
        'note': note,
        'pinned': pinned,
        'savedAt': savedAt,
      };
    }
    return toJson();
  }

  factory RunJournalEntry.fromJson(Map<String, dynamic> json) {
    final token = json['token'];
    final env = token is String && token.isNotEmpty
        ? ToolIoEnvelope.parse(decodeCompactTokenPayload(token))
        : ToolIoEnvelope.fromJson(
            Map<String, dynamic>.from(json['envelope'] as Map),
          );
    return RunJournalEntry(
      runId: (json['runId'] as String?) ?? env.runId ?? '',
      envelope: env,
      note: (json['note'] as String?) ?? '',
      pinned: (json['pinned'] as bool?) ?? false,
      savedAt: (json['savedAt'] as String?) ?? env.timestamp,
    );
  }
}

/// Deduplicated local run journal keyed by `runId`.
///
/// Supports permanent manual pins (with thesis notes) plus optional auto-logging
/// capped at [maxUnpinnedEntries] so slider tweaks never bloat storage.
class RunJournalService extends ChangeNotifier {
  RunJournalService._internal();
  static final RunJournalService instance = RunJournalService._internal();

  static const String _legacyEntriesKey = 'fc_run_journal_entries_v1';
  static const String _entriesKey = 'fc_run_journal_entries_v2';
  static const String _autoLogKey = 'fc_run_journal_auto_log_v1';
  static const int maxUnpinnedEntries = 200;
  static const int softQuotaBytes = 4 * 1024 * 1024;
  static const int warnQuotaBytes = 2 * 1024 * 1024;

  bool _loaded = false;
  bool _autoLogEnabled = false;
  int _estimatedBytes = 0;
  int _skippedCorruptCount = 0;
  String? _lastPersistError;
  final Map<String, RunJournalEntry> _entries = {};

  /// Optional test seam for simulating `SharedPreferences.setString` failures.
  @visibleForTesting
  Future<bool> Function(String key, String value)? stringWriterOverride;

  bool get autoLogEnabled => _autoLogEnabled;
  int get estimatedBytes => _estimatedBytes;
  int get skippedCorruptCount => _skippedCorruptCount;
  String? get lastPersistError => _lastPersistError;
  bool get isNearQuota => _estimatedBytes >= warnQuotaBytes;
  double get quotaRatio => (_estimatedBytes / softQuotaBytes).clamp(0.0, 1.0);

  List<RunJournalEntry> get entries => _entries.values.toList()
    ..sort((a, b) => b.savedAt.compareTo(a.savedAt));

  List<RunJournalEntry> entriesForTool(String tool) =>
      entries.where((e) => e.envelope.tool == tool).toList();

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(bytes < 10240 ? 1 : 0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  void clearLastPersistError() {
    if (_lastPersistError == null) return;
    _lastPersistError = null;
    notifyListeners();
  }

  void dismissCorruptWarning() {
    if (_skippedCorruptCount == 0) return;
    _skippedCorruptCount = 0;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _loaded = false;
    _autoLogEnabled = false;
    _estimatedBytes = 0;
    _skippedCorruptCount = 0;
    _lastPersistError = null;
    _entries.clear();
    stringWriterOverride = null;
  }

  void _decodeEntriesFaultIsolated(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! List<dynamic>) {
      throw const FormatException('Run journal payload is not a JSON list.');
    }
    for (final item in decoded) {
      try {
        final entry = RunJournalEntry.fromJson(
          Map<String, dynamic>.from(item as Map),
        );
        if (entry.runId.isNotEmpty) {
          _entries[entry.runId] = entry;
        }
      } catch (e) {
        _skippedCorruptCount++;
        DiagnosticsLog.reportRecoverable(
          'RunJournal',
          'Skipped corrupt journal entry during load',
          e,
        );
      }
    }
  }

  Future<void> reload() async {
    _loaded = false;
    _autoLogEnabled = false;
    _estimatedBytes = 0;
    _skippedCorruptCount = 0;
    _lastPersistError = null;
    _entries.clear();
    await ensureLoaded();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _autoLogEnabled = prefs.getBool(_autoLogKey) ?? false;
      final rawV2 = prefs.getString(_entriesKey);
      if (rawV2 != null && rawV2.isNotEmpty) {
        _estimatedBytes = utf8.encode(rawV2).length;
        _decodeEntriesFaultIsolated(rawV2);
      } else {
        final rawLegacy = prefs.getString(_legacyEntriesKey);
        if (rawLegacy != null && rawLegacy.isNotEmpty) {
          _decodeEntriesFaultIsolated(rawLegacy);
          final migrated = await _persist();
          if (migrated) {
            await prefs.remove(_legacyEntriesKey);
          }
        }
      }
      notifyListeners();
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'RunJournal',
        'Failed to load persisted run journal',
        e,
      );
    }
  }

  Future<void> setAutoLogEnabled(bool enabled) async {
    if (_autoLogEnabled == enabled) return;
    _autoLogEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoLogKey, enabled);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'RunJournal',
        'Failed to save auto-log setting',
        e,
      );
    }
  }

  /// Manually pins a run permanently with an optional thesis [note].
  Future<RunJournalEntry> pinRun(
    ToolIoEnvelope envelope, {
    String note = '',
  }) async {
    final id = envelope.runId ??
        ToolIoEnvelope.computeRunId(
          schemaVersion: envelope.schemaVersion,
          engineVersion: envelope.engineVersion,
          tool: envelope.tool,
          inputs: envelope.inputs,
          dataSnapshotId: envelope.dataSnapshotId,
          asOfDate: envelope.asOfDate,
          seed: envelope.seed,
        );
    final entry = RunJournalEntry(
      runId: id,
      envelope: envelope,
      note: note,
      pinned: true,
      savedAt: DateTime.now().toUtc().toIso8601String(),
    );
    _entries[id] = entry;
    notifyListeners();
    await _persist();
    return entry;
  }

  /// Records a completed run when [autoLogEnabled] is true, deduplicating by
  /// `runId` and evicting the oldest unpinned entries past [maxUnpinnedEntries].
  Future<void> recordRun(ToolIoEnvelope envelope) async {
    if (!_autoLogEnabled) return;
    final id = envelope.runId ??
        ToolIoEnvelope.computeRunId(
          schemaVersion: envelope.schemaVersion,
          engineVersion: envelope.engineVersion,
          tool: envelope.tool,
          inputs: envelope.inputs,
          dataSnapshotId: envelope.dataSnapshotId,
          asOfDate: envelope.asOfDate,
          seed: envelope.seed,
        );
    if (_entries[id]?.pinned == true) return;
    _entries[id] = RunJournalEntry(
      runId: id,
      envelope: envelope,
      pinned: false,
      savedAt: DateTime.now().toUtc().toIso8601String(),
    );
    _evictUnpinned();
    notifyListeners();
    await _persist();
  }

  Future<void> updateNote(String runId, String note) async {
    final existing = _entries[runId];
    if (existing == null) return;
    _entries[runId] = existing.copyWith(note: note);
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String runId) async {
    if (_entries.remove(runId) == null) return;
    notifyListeners();
    await _persist();
  }

  Future<void> clearUnpinned() async {
    _entries.removeWhere((_, e) => !e.pinned);
    notifyListeners();
    await _persist();
  }

  void _evictUnpinned() {
    final unpinned = _entries.values.where((e) => !e.pinned).toList()
      ..sort((a, b) => a.savedAt.compareTo(b.savedAt));
    while (unpinned.length > maxUnpinnedEntries) {
      final oldest = unpinned.removeAt(0);
      _entries.remove(oldest.runId);
    }
  }

  Future<bool> _persist() async {
    try {
      final encoded = jsonEncode(
        _entries.values.map((e) => e.toStorageJson()).toList(),
      );
      _estimatedBytes = utf8.encode(encoded).length;
      final ok = stringWriterOverride != null
          ? await stringWriterOverride!(_entriesKey, encoded)
          : await (await SharedPreferences.getInstance())
              .setString(_entriesKey, encoded);
      if (!ok) {
        _lastPersistError =
            'Storage rejected run journal write (${formatBytes(_estimatedBytes)}). Clear unpinned runs to free space.';
        DiagnosticsLog.instance.log(
          'RunJournal',
          _lastPersistError!,
          tag: DiagnosticTag.error,
          isError: true,
        );
        notifyListeners();
        return false;
      }
      _lastPersistError = null;
      notifyListeners();
      return true;
    } catch (e) {
      _lastPersistError =
          'Could not persist run journal (${formatBytes(_estimatedBytes)}): $e';
      DiagnosticsLog.reportRecoverable(
        'RunJournal',
        'Failed to persist run journal (${formatBytes(_estimatedBytes)})',
        e,
      );
      notifyListeners();
      return false;
    }
  }
}
