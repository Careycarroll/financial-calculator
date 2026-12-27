import 'dart:convert';
import 'dart:io';

import 'package:financial_calculator/cli/mcp_server.dart';
import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/models/market_hypothesis.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/services/run_journal_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fc_mcp_writes_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Map<String, dynamic> validEnvelopeJson({String tool = 'fixed_income'}) {
    final env = ToolIoEnvelope.now(
      tool: tool,
      asOfDate: '2024-12',
      inputs: const {'faceValue': 1000, 'couponRate': 0.045, 'ytm': 0.048},
      outputs: const {'price': 976.5},
    );
    return env.toJson();
  }

  Map<String, dynamic> criticalEnvelopeJson() {
    final env = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      inputs: const {
        'correlationMatrix': [
          [1.0, 1.8],
          [1.8, 1.0],
        ],
      },
      outputs: const {'median': 100000},
    );
    return env.toJson();
  }

  Map<String, dynamic> sampleHypothesisJson({String? id}) => {
        'id': ?id,
        'asOfDate': '2024-12-15',
        'category': 'macro',
        'eventSummary': 'Rate cuts steepen the curve',
        'reasoning': 'Long duration underperforms front-end.',
        'invalidationNote': '10Y drops below 3.5%.',
        'affectedTickers': ['SPY', 'TLT'],
        'direction': 'relativeOutperform',
        'benchmarkTicker': 'SPY',
        'horizonDays': 63,
        'confidence': 3,
        'decision': 'watch',
      };

  group('MCP --allow-writes (#317)', () {
    test('omits and rejects write tools by default', () async {
      final runner = HeadlessToolRunner();
      final server = McpStdioServer(runner: runner);

      final listResp = await server.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'}),
      );
      final toolNames = [
        for (final t in (listResp!['result']['tools'] as List)) t['name'],
      ];
      expect(toolNames, isNot(contains('draft_hypothesis')));
      expect(toolNames, isNot(contains('pin_run')));

      final pinResp = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/call',
          'params': {
            'name': 'pin_run',
            'arguments': {'envelope': validEnvelopeJson()},
          },
        }),
      );
      expect(pinResp!['result']['isError'], isTrue);
      expect(
        pinResp['result']['content'][0]['text'],
        contains('--allow-writes'),
      );

      final draftResp = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/call',
          'params': {
            'name': 'draft_hypothesis',
            'arguments': {'hypothesis': sampleHypothesisJson()},
          },
        }),
      );
      expect(draftResp!['result']['isError'], isTrue);
      expect(
        draftResp['result']['content'][0]['text'],
        contains('--allow-writes'),
      );
      await runner.close();
    });

    test('persists to --prefs-file safely, gates critical flags, protects logged theses',
        () async {
      final prefsFile = File(p.join(tempDir.path, 'prefs.json'));
      await prefsFile.writeAsString(
        jsonEncode({
          'unrelated_key': 'keep_me',
          'fc_market_hypotheses_v1': jsonEncode({
            'version': 1,
            'hypotheses': [sampleHypothesisJson(id: 'immutable_1')],
            'reviews': <dynamic>[],
          }),
        }),
      );

      final runner = HeadlessToolRunner(
        config: HeadlessDataConfig(prefsJsonPath: prefsFile.path),
      );
      final server = McpStdioServer(runner: runner, allowWrites: true);

      // 1. tools/list now includes both write tools.
      final listResp = await server.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'}),
      );
      final toolNames = [
        for (final t in (listResp!['result']['tools'] as List)) t['name'],
      ];
      expect(toolNames, containsAll(['draft_hypothesis', 'pin_run']));

      // 2. pin_run rejects critical audit flags without override.
      final blockedPin = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/call',
          'params': {
            'name': 'pin_run',
            'arguments': {'envelope': criticalEnvelopeJson()},
          },
        }),
      );
      expect(blockedPin!['result']['isError'], isTrue);
      expect(
        blockedPin['result']['content'][0]['text'],
        contains('safeForAutomation=false'),
      );

      // 3. pin_run rejects overrideAudit=true without non-empty overrideReason.
      final emptyReasonPin = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/call',
          'params': {
            'name': 'pin_run',
            'arguments': {
              'envelope': criticalEnvelopeJson(),
              'overrideAudit': true,
              'overrideReason': '   ',
            },
          },
        }),
      );
      expect(emptyReasonPin!['result']['isError'], isTrue);

      // 4. pin_run succeeds with overrideAudit + rationale and writes v2 z1: entry.
      final okOverridePin = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 4,
          'method': 'tools/call',
          'params': {
            'name': 'pin_run',
            'arguments': {
              'envelope': criticalEnvelopeJson(),
              'note': 'Manual stress check',
              'overrideAudit': true,
              'overrideReason': 'Synthetic stress input verified',
            },
          },
        }),
      );
      expect(okOverridePin!['result']['isError'], isFalse);
      final pinData = okOverridePin['result']['structuredContent'] as Map;
      expect(pinData['status'], equals('persisted'));
      expect(pinData['overrideUsed'], isTrue);
      expect(pinData['note'], contains('[AUDIT OVERRIDE: Synthetic stress input verified]'));

      // Verify HeadlessWorkspaceReader decodes the written v2 entry transparently.
      final journal = await runner.workspaceReader.getRunJournal(limit: 10);
      expect(journal['count'], equals(1));
      expect(
        (journal['entries'] as List).first['note'],
        contains('Synthetic stress input verified'),
      );

      // 5. draft_hypothesis refuses to collide with immutable logged thesis id.
      final collisionResp = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 5,
          'method': 'tools/call',
          'params': {
            'name': 'draft_hypothesis',
            'arguments': {
              'hypothesis': sampleHypothesisJson(id: 'immutable_1'),
            },
          },
        }),
      );
      expect(collisionResp!['result']['isError'], isTrue);
      expect(
        collisionResp['result']['content'][0]['text'],
        contains('immutable logged thesis'),
      );

      // 6. draft_hypothesis rejects critical sourceEnvelope unless overridden.
      final blockedDraft = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 6,
          'method': 'tools/call',
          'params': {
            'name': 'draft_hypothesis',
            'arguments': {
              'hypothesis': sampleHypothesisJson(id: 'draft_bad'),
              'sourceEnvelope': criticalEnvelopeJson(),
            },
          },
        }),
      );
      expect(blockedDraft!['result']['isError'], isTrue);

      // 7. Clean draft saves to `drafts` array without mutating `hypotheses`.
      final okDraft = await server.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 7,
          'method': 'tools/call',
          'params': {
            'name': 'draft_hypothesis',
            'arguments': {
              'hypothesis': sampleHypothesisJson(id: 'draft_ok'),
              'sourceEnvelope': validEnvelopeJson(),
            },
          },
        }),
      );
      expect(okDraft!['result']['isError'], isFalse);

      final updatedPrefs =
          jsonDecode(await prefsFile.readAsString()) as Map<String, dynamic>;
      expect(updatedPrefs['unrelated_key'], equals('keep_me'));
      final hypStore = jsonDecode(
        updatedPrefs['fc_market_hypotheses_v1'] as String,
      ) as Map<String, dynamic>;
      expect((hypStore['hypotheses'] as List).length, equals(1));
      expect((hypStore['hypotheses'] as List).first['id'], equals('immutable_1'));
      expect((hypStore['drafts'] as List).length, equals(1));
      final parsedDraft = MarketHypothesisDraft.fromJson(
        Map<String, dynamic>.from((hypStore['drafts'] as List).first as Map),
      );
      expect(parsedDraft.id, equals('draft_ok'));
      expect(parsedDraft.hypothesis.linkedRunIds, isNotEmpty);

      await runner.close();
    });

    test('stages writes into sidecar mcp_inbox.json when no prefs file is given',
        () async {
      final inboxFile = File(p.join(tempDir.path, 'mcp_inbox.json'));
      final runner = HeadlessToolRunner(
        config: HeadlessDataConfig(inboxPath: inboxFile.path),
      );

      final pinRes = await runner.workspaceWriter.pinRun(
        envelopeJson: validEnvelopeJson(),
        note: 'Staged run',
      );
      expect(pinRes['status'], equals('staged_in_inbox'));

      final draftRes = await runner.workspaceWriter.draftHypothesis(
        hypothesisJson: sampleHypothesisJson(id: 'staged_draft_1'),
      );
      expect(draftRes['status'], equals('staged_in_inbox'));

      final raw = jsonDecode(await inboxFile.readAsString()) as Map<String, dynamic>;
      expect(raw['version'], equals(1));
      final runs = raw['pinnedRuns'] as List;
      final drafts = raw['draftHypotheses'] as List;
      expect(runs.length, equals(1));
      expect(drafts.length, equals(1));

      final entry = RunJournalEntry.fromJson(
        Map<String, dynamic>.from(runs.first as Map),
      );
      expect(entry.pinned, isTrue);
      expect(entry.note, equals('Staged run'));

      final draft = MarketHypothesisDraft.fromJson(
        Map<String, dynamic>.from(drafts.first as Map),
      );
      expect(draft.id, equals('staged_draft_1'));

      await runner.close();
    });
  });
}
