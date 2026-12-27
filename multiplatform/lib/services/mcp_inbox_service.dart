import '../models/market_hypothesis.dart';
import '../models/tool_io_envelope.dart';
import 'diagnostics_log.dart';
import 'hypothesis_store.dart';
import 'mcp_inbox_loader_stub.dart'
    if (dart.library.io) 'mcp_inbox_loader_io.dart' as loader;
import 'run_journal_service.dart';

/// Result of draining staged MCP `--allow-writes` inbox items (#317).
class McpInboxDrainResult {
  final int draftsIngested;
  final int runsIngested;
  final int skipped;

  const McpInboxDrainResult({
    this.draftsIngested = 0,
    this.runsIngested = 0,
    this.skipped = 0,
  });

  int get totalIngested => draftsIngested + runsIngested;
}

/// Drains staged sidecar `mcp_inbox.json` items written by the headless MCP
/// server (`--allow-writes`) into [HypothesisStore.drafts] and
/// [RunJournalService] so macOS `cfprefsd` never clobbers live writes (#317).
class McpInboxService {
  McpInboxService._();
  static final McpInboxService instance = McpInboxService._();

  bool _draining = false;

  Future<McpInboxDrainResult> drainIfPresent() async {
    if (_draining) return const McpInboxDrainResult();
    _draining = true;
    try {
      final raw = await loader.takeMcpInboxPayload();
      if (raw == null || raw.isEmpty) {
        return const McpInboxDrainResult();
      }

      var draftsIngested = 0;
      var runsIngested = 0;
      var skipped = 0;

      final rawDrafts = raw['draftHypotheses'];
      if (rawDrafts is List && rawDrafts.isNotEmpty) {
        await HypothesisStore.instance.ensureLoaded();
        for (final item in rawDrafts) {
          if (item is! Map) {
            skipped++;
            continue;
          }
          try {
            final draft = MarketHypothesisDraft.fromJson(
              Map<String, dynamic>.from(item),
            );
            await HypothesisStore.instance.addDraft(draft);
            draftsIngested++;
          } catch (e) {
            skipped++;
            DiagnosticsLog.reportRecoverable(
              'McpInbox',
              'Skipped invalid staged hypothesis draft',
              e,
            );
          }
        }
      }

      final rawRuns = raw['pinnedRuns'];
      if (rawRuns is List && rawRuns.isNotEmpty) {
        await RunJournalService.instance.ensureLoaded();
        for (final item in rawRuns) {
          if (item is! Map) {
            skipped++;
            continue;
          }
          try {
            final entry = RunJournalEntry.fromJson(
              Map<String, dynamic>.from(item),
            );
            await RunJournalService.instance.pinRun(
              entry.envelope,
              note: entry.note,
            );
            runsIngested++;
          } catch (e) {
            skipped++;
            DiagnosticsLog.reportRecoverable(
              'McpInbox',
              'Skipped invalid staged pinned run',
              e,
            );
          }
        }
      }

      if (draftsIngested > 0 || runsIngested > 0) {
        DiagnosticsLog.instance.log(
          'McpInbox',
          'Ingested $draftsIngested draft(s) and $runsIngested pinned run(s)'
              '${skipped > 0 ? ' ($skipped skipped)' : ''}.',
        );
      }
      return McpInboxDrainResult(
        draftsIngested: draftsIngested,
        runsIngested: runsIngested,
        skipped: skipped,
      );
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'McpInbox',
        'Failed to drain MCP inbox',
        e,
      );
      return const McpInboxDrainResult();
    } finally {
      _draining = false;
    }
  }
}

/// Pure helper allowing tests to inspect inbox JSON decoding without IO.
ToolIoEnvelope decodeStagedRunEnvelope(Map<String, dynamic> item) =>
    RunJournalEntry.fromJson(item).envelope;
