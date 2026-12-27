import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/assumption_auditor.dart';
import '../models/compact_token_codec.dart';
import '../models/market_hypothesis.dart';
import '../models/tool_io_envelope.dart';
import 'workspace_reader.dart';

/// Pure-Dart opt-in writer for MCP `--allow-writes` tools (#317).
///
/// Never mutates `~/Library/Preferences/com.example.financialCalculator.plist`
/// directly (avoids silent macOS `cfprefsd` clobbering while the app runs).
///
/// Target priority:
/// 1. Explicit `--prefs-file` / `FC_PREFS_JSON` JSON file (atomic temp + rename,
///    preserving all unrelated keys; writes `fc_run_journal_entries_v2` and
///    `fc_market_hypotheses_v1.drafts` without touching immutable `hypotheses`).
/// 2. Sidecar `mcp_inbox.json` (`--inbox-file` / `FC_MCP_INBOX`, or the macOS
///    sandboxed Documents container when present), drained automatically by
///    `McpInboxService` on app launch/resume.
class HeadlessWorkspaceWriter {
  static const int maxJournalBytes = 4 * 1024 * 1024;
  static const int inboxVersion = 1;
  static const String macOsContainerDocsSubdir =
      'Library/Containers/com.example.financialCalculator/Data/Documents';

  final String? prefsJsonPath;
  final String? inboxPath;

  const HeadlessWorkspaceWriter({
    this.prefsJsonPath,
    this.inboxPath,
  });

  /// Resolves the default sidecar inbox file path for the current host.
  static String defaultInboxPath() {
    final envInbox = Platform.environment['FC_MCP_INBOX']?.trim();
    if (envInbox != null && envInbox.isNotEmpty) return envInbox;

    final home = Platform.environment['HOME'];
    if (Platform.isMacOS && home != null && home.isNotEmpty) {
      final containerDocs = p.join(home, macOsContainerDocsSubdir);
      if (Directory(containerDocs).existsSync()) {
        return p.join(containerDocs, 'mcp_inbox.json');
      }
      return p.join(
        home,
        'Library',
        'Application Support',
        'financial_calculator',
        'mcp_inbox.json',
      );
    }
    return p.join(Directory.current.path, 'mcp_inbox.json');
  }

  /// Stages or writes a pinned run (`fc_run_journal_entries_v2` compatible).
  Future<Map<String, dynamic>> pinRun({
    Map<String, dynamic>? envelopeJson,
    String? token,
    String note = '',
    bool overrideAudit = false,
    String? overrideReason,
  }) async {
    final env = _decodeEnvelope(envelopeJson: envelopeJson, token: token);
    final audit = AssumptionAuditor.audit(env);
    final overrideInfo = _enforceAuditGate(
      action: 'pin_run',
      audit: audit,
      overrideAudit: overrideAudit,
      overrideReason: overrideReason,
    );

    final runId = env.runId ??
        ToolIoEnvelope.computeRunId(
          schemaVersion: env.schemaVersion,
          engineVersion: env.engineVersion,
          tool: env.tool,
          inputs: env.inputs,
          dataSnapshotId: env.dataSnapshotId,
          asOfDate: env.asOfDate,
          seed: env.seed,
        );
    final effectiveNote = _appendOverrideNote(note, overrideInfo);
    final savedAt = DateTime.now().toUtc().toIso8601String();
    final encodedPayload = encodeCompactTokenPayload(
      ToolIoEnvelope.canonicalJsonEncode(env.toJson()),
    );
    final entry = <String, dynamic>{
      'runId': runId,
      if (encodedPayload.startsWith('z1:'))
        'token': encodedPayload
      else
        'envelope': env.toJson(),
      'note': effectiveNote,
      'pinned': true,
      'savedAt': savedAt,
    };

    final explicitPrefs = _nonEmpty(prefsJsonPath);
    if (explicitPrefs != null) {
      final prefs = await _readJsonObject(File(explicitPrefs));
      final existingRaw = prefs[HeadlessWorkspaceReader.runJournalV2Key];
      final list = <Map<String, dynamic>>[];
      if (existingRaw is String && existingRaw.trim().isNotEmpty) {
        final decoded = jsonDecode(existingRaw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map && item['runId'] != runId) {
              list.add(Map<String, dynamic>.from(item));
            }
          }
        }
      }
      list.add(entry);
      final serialized = jsonEncode(list);
      final byteSize = utf8.encode(serialized).length;
      if (byteSize > maxJournalBytes) {
        throw StateError(
          'Refusing pin_run: fc_run_journal_entries_v2 would be $byteSize bytes '
          '(exceeds soft quota of $maxJournalBytes bytes).',
        );
      }
      prefs[HeadlessWorkspaceReader.runJournalV2Key] = serialized;
      await _writeJsonAtomic(File(explicitPrefs), prefs);
      return {
        'status': 'persisted',
        'target': explicitPrefs,
        'storageKey': HeadlessWorkspaceReader.runJournalV2Key,
        'runId': runId,
        'tool': env.tool,
        'note': effectiveNote,
        'audit': audit.toJson(),
        'overrideUsed': overrideInfo.overrideUsed,
        if (overrideInfo.overrideReason != null)
          'overrideReason': overrideInfo.overrideReason,
        'journalBytes': byteSize,
      };
    }

    final targetPath = _nonEmpty(inboxPath) ?? defaultInboxPath();
    final inbox = await _readInbox(File(targetPath));
    final runs = (inbox['pinnedRuns'] as List<Map<String, dynamic>>)
        .where((r) => r['runId'] != runId)
        .toList();
    runs.add({
      ...entry,
      'audit': audit.toJson(),
      'overrideUsed': overrideInfo.overrideUsed,
      if (overrideInfo.overrideReason != null)
        'overrideReason': overrideInfo.overrideReason,
    });
    inbox['pinnedRuns'] = runs;
    await _writeJsonAtomic(File(targetPath), inbox);

    return {
      'status': 'staged_in_inbox',
      'target': targetPath,
      'runId': runId,
      'tool': env.tool,
      'note': effectiveNote,
      'audit': audit.toJson(),
      'overrideUsed': overrideInfo.overrideUsed,
      if (overrideInfo.overrideReason != null)
        'overrideReason': overrideInfo.overrideReason,
    };
  }

  /// Stages or writes a reviewable hypothesis draft without overwriting
  /// immutable logged entries in `fc_market_hypotheses_v1.hypotheses`.
  Future<Map<String, dynamic>> draftHypothesis({
    required Map<String, dynamic> hypothesisJson,
    Map<String, dynamic>? sourceEnvelopeJson,
    String? sourceToken,
    bool overrideAudit = false,
    String? overrideReason,
  }) async {
    final normalized = Map<String, dynamic>.from(hypothesisJson);
    final rawId = (normalized['id'] as String?)?.trim();
    if (rawId == null || rawId.isEmpty) {
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(RegExp(r'[^0-9]'), '');
      final slug = ((normalized['affectedTickers'] as List?)
                  ?.whereType<String>()
                  .firstOrNull ??
              'thesis')
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]'), '');
      normalized['id'] = 'draft_${stamp}_${slug.isEmpty ? 'thesis' : slug}';
    }
    if ((normalized['createdAt'] as String?)?.trim().isEmpty ?? true) {
      normalized['createdAt'] = DateTime.now().toUtc().toIso8601String();
    }

    AuditReport? combinedAudit;
    final linkedRunIds = <String>{
      if (normalized['linkedRunIds'] is List)
        for (final r in normalized['linkedRunIds'] as List)
          if (r is String && r.trim().isNotEmpty) r.trim(),
    };

    if (sourceEnvelopeJson != null || _nonEmpty(sourceToken) != null) {
      final env = _decodeEnvelope(
        envelopeJson: sourceEnvelopeJson,
        token: sourceToken,
      );
      combinedAudit = AssumptionAuditor.audit(env);
      if (env.runId != null && env.runId!.isNotEmpty) {
        linkedRunIds.add(env.runId!);
      }
      normalized['linkedRunIds'] = linkedRunIds.toList();
      if (env.dataSnapshotId != null && normalized['dataSnapshotId'] == null) {
        normalized['dataSnapshotId'] = env.dataSnapshotId;
      }
    }

    // Validate hypothesis invariants using the canonical model constructor.
    final hypothesis = MarketHypothesis.fromJson(normalized);

    final explicitPrefs = _nonEmpty(prefsJsonPath);
    Map<String, dynamic>? prefsObj;
    Map<String, dynamic>? hypsStore;
    if (explicitPrefs != null) {
      prefsObj = await _readJsonObject(File(explicitPrefs));
      final rawStore = prefsObj[HeadlessWorkspaceReader.hypothesesKey];
      if (rawStore is String && rawStore.trim().isNotEmpty) {
        hypsStore = Map<String, dynamic>.from(jsonDecode(rawStore) as Map);
      } else {
        hypsStore = {
          'version': 1,
          'hypotheses': <dynamic>[],
          'reviews': <dynamic>[],
          'drafts': <dynamic>[],
        };
      }

      // Refuse to collide with any immutable logged hypothesis.
      final logged = (hypsStore['hypotheses'] as List?) ?? const [];
      if (logged.any((h) => h is Map && h['id'] == hypothesis.id)) {
        throw StateError(
          'Hypothesis "${hypothesis.id}" already exists as an immutable logged thesis.',
        );
      }

      // If linkedRunIds reference envelopes stored in the journal and no
      // direct sourceEnvelope was passed, audit those linked runs too.
      if (combinedAudit == null && linkedRunIds.isNotEmpty) {
        combinedAudit = _auditLinkedRunsFromPrefs(prefsObj, linkedRunIds);
      }
    }

    final overrideInfo = combinedAudit != null
        ? _enforceAuditGate(
            action: 'draft_hypothesis',
            audit: combinedAudit,
            overrideAudit: overrideAudit,
            overrideReason: overrideReason,
          )
        : (overrideUsed: false, overrideReason: null);

    final stagedAt = DateTime.now().toUtc().toIso8601String();
    final draft = MarketHypothesisDraft(
      id: hypothesis.id,
      hypothesis: hypothesis,
      stagedAt: stagedAt,
      source: 'mcp',
      overrideUsed: overrideInfo.overrideUsed,
      overrideReason: overrideInfo.overrideReason,
      criticalFlags: combinedAudit == null
          ? const []
          : [
              for (final f in combinedAudit.flags)
                if (f.severity == AuditSeverity.critical) f.code,
            ],
    );

    if (explicitPrefs != null && prefsObj != null && hypsStore != null) {
      final rawDrafts = (hypsStore['drafts'] as List?) ?? const [];
      final drafts = <Map<String, dynamic>>[
        for (final item in rawDrafts)
          if (item is Map && item['id'] != draft.id)
            Map<String, dynamic>.from(item),
        draft.toJson(),
      ];
      hypsStore['drafts'] = drafts;
      prefsObj[HeadlessWorkspaceReader.hypothesesKey] = jsonEncode(hypsStore);
      await _writeJsonAtomic(File(explicitPrefs), prefsObj);
      return {
        'status': 'persisted',
        'target': explicitPrefs,
        'storageKey': HeadlessWorkspaceReader.hypothesesKey,
        'draft': draft.toJson(),
        if (combinedAudit != null) 'audit': combinedAudit.toJson(),
        'overrideUsed': overrideInfo.overrideUsed,
        if (overrideInfo.overrideReason != null)
          'overrideReason': overrideInfo.overrideReason,
      };
    }

    final targetPath = _nonEmpty(inboxPath) ?? defaultInboxPath();
    final inbox = await _readInbox(File(targetPath));
    final drafts = (inbox['draftHypotheses'] as List<Map<String, dynamic>>)
        .where((d) => d['id'] != draft.id)
        .toList();
    drafts.add(draft.toJson());
    inbox['draftHypotheses'] = drafts;
    await _writeJsonAtomic(File(targetPath), inbox);

    return {
      'status': 'staged_in_inbox',
      'target': targetPath,
      'draft': draft.toJson(),
      if (combinedAudit != null) 'audit': combinedAudit.toJson(),
      'overrideUsed': overrideInfo.overrideUsed,
      if (overrideInfo.overrideReason != null)
        'overrideReason': overrideInfo.overrideReason,
    };
  }

  AuditReport? _auditLinkedRunsFromPrefs(
    Map<String, dynamic> prefs,
    Set<String> linkedRunIds,
  ) {
    final raw = prefs[HeadlessWorkspaceReader.runJournalV2Key];
    if (raw is! String || raw.trim().isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;

    final flags = <AuditFlag>[];
    var checked = 0;
    for (final item in decoded) {
      if (item is! Map) continue;
      final id = item['runId'];
      if (id is! String || !linkedRunIds.contains(id)) continue;
      try {
        final token = item['token'];
        final env = token is String && token.isNotEmpty
            ? ToolIoEnvelope.parse(decodeCompactTokenPayload(token))
            : ToolIoEnvelope.fromJson(
                Map<String, dynamic>.from(item['envelope'] as Map),
              );
        final report = AssumptionAuditor.audit(env);
        flags.addAll(report.flags);
        checked++;
      } catch (_) {}
    }
    if (checked == 0) return null;
    return AuditReport(tool: 'draft_hypothesis', flags: flags);
  }

  ({bool overrideUsed, String? overrideReason}) _enforceAuditGate({
    required String action,
    required AuditReport audit,
    required bool overrideAudit,
    required String? overrideReason,
  }) {
    if (audit.safeForAutomation) {
      return (overrideUsed: false, overrideReason: null);
    }
    final criticalCodes = audit.flags
        .where((f) => f.severity == AuditSeverity.critical)
        .map((f) => f.code)
        .join(', ');
    if (!overrideAudit) {
      throw StateError(
        '$action rejected by AssumptionAuditor (safeForAutomation=false): '
        'critical flag(s) [$criticalCodes]. Pass overrideAudit=true with a '
        'non-empty overrideReason to record an explicit override.',
      );
    }
    final reason = _nonEmpty(overrideReason);
    if (reason == null) {
      throw ArgumentError(
        '$action overrideAudit=true requires a non-empty overrideReason.',
      );
    }
    return (overrideUsed: true, overrideReason: reason);
  }

  String _appendOverrideNote(
    String note,
    ({bool overrideUsed, String? overrideReason}) overrideInfo,
  ) {
    final trimmed = note.trim();
    if (!overrideInfo.overrideUsed) return trimmed;
    final tag = '[AUDIT OVERRIDE: ${overrideInfo.overrideReason}]';
    return trimmed.isEmpty ? tag : '$trimmed\n$tag';
  }

  ToolIoEnvelope _decodeEnvelope({
    Map<String, dynamic>? envelopeJson,
    String? token,
  }) {
    final t = _nonEmpty(token);
    if (t != null) return ToolIoEnvelope.decodeCompactToken(t);
    if (envelopeJson != null) return ToolIoEnvelope.fromJson(envelopeJson);
    throw const FormatException('Provide either "envelope" JSON or "token".');
  }

  Future<Map<String, dynamic>> _readJsonObject(File file) async {
    if (!file.existsSync()) return <String, dynamic>{};
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw FormatException('Expected JSON object in "${file.path}".');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<Map<String, dynamic>> _readInbox(File file) async {
    final raw = await _readJsonObject(file);
    return {
      'version': inboxVersion,
      'draftHypotheses': <Map<String, dynamic>>[
        if (raw['draftHypotheses'] is List)
          for (final item in raw['draftHypotheses'] as List)
            if (item is Map) Map<String, dynamic>.from(item),
      ],
      'pinnedRuns': <Map<String, dynamic>>[
        if (raw['pinnedRuns'] is List)
          for (final item in raw['pinnedRuns'] as List)
            if (item is Map) Map<String, dynamic>.from(item),
      ],
    };
  }

  Future<void> _writeJsonAtomic(File file, Map<String, dynamic> data) async {
    final parent = file.parent;
    if (!parent.existsSync()) {
      await parent.create(recursive: true);
    }
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(file.path);
  }

  static String? _nonEmpty(String? v) {
    if (v == null) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }
}
