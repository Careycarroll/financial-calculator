import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/tool_io_envelope.dart';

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

  factory RunJournalEntry.fromJson(Map<String, dynamic> json) {
    final env = ToolIoEnvelope.fromJson(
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

  static const String _entriesKey = 'fc_run_journal_entries_v1';
  static const String _autoLogKey = 'fc_run_journal_auto_log_v1';
  static const int maxUnpinnedEntries = 200;

  bool _loaded = false;
  bool _autoLogEnabled = false;
  final Map<String, RunJournalEntry> _entries = {};

  bool get autoLogEnabled => _autoLogEnabled;
  List<RunJournalEntry> get entries => _entries.values.toList()
    ..sort((a, b) => b.savedAt.compareTo(a.savedAt));

  List<RunJournalEntry> entriesForTool(String tool) =>
      entries.where((e) => e.envelope.tool == tool).toList();

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _autoLogEnabled = prefs.getBool(_autoLogKey) ?? false;
      final raw = prefs.getString(_entriesKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        for (final item in decoded) {
          final entry = RunJournalEntry.fromJson(
            Map<String, dynamic>.from(item as Map),
          );
          if (entry.runId.isNotEmpty) {
            _entries[entry.runId] = entry;
          }
        }
      }
      notifyListeners();
    } catch (_) {
      // Keep empty state in headless/test environments.
    }
  }

  Future<void> setAutoLogEnabled(bool enabled) async {
    if (_autoLogEnabled == enabled) return;
    _autoLogEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoLogKey, enabled);
    } catch (_) {}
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

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        _entries.values.map((e) => e.toJson()).toList(),
      );
      await prefs.setString(_entriesKey, encoded);
    } catch (_) {}
  }
}
