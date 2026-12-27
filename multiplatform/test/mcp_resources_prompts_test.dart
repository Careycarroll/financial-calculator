import 'dart:convert';
import 'dart:io';

import 'package:financial_calculator/cli/mcp_server.dart';
import 'package:financial_calculator/cli/tool_runner.dart';
import 'package:financial_calculator/models/market_hypothesis.dart';
import 'package:financial_calculator/models/saved_portfolio.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/models/tool_schema_registry.dart';
import 'package:financial_calculator/services/run_journal_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('MCP server exposes read-only Market DB, Workspace, utility tools, resources, and prompts (#315)', () async {
    final tmp = await Directory.systemTemp.createTemp('fc_mcp_ro_');
    addTearDown(() async {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final dbPath = p.join(tmp.path, 'market_data.db');
    final prefsPath = p.join(tmp.path, 'prefs.json');

    // Create synthetic Market DB with tickers, daily_prices, fred_*, market_events.
    final db = await databaseFactoryFfi.openDatabase(dbPath);
    await db.execute('''
      CREATE TABLE tickers (
        symbol TEXT PRIMARY KEY,
        asset_class TEXT,
        sleeve_eligible TEXT,
        active INTEGER
      )
    ''');
    await db.execute('''
      CREATE TABLE daily_prices (
        symbol TEXT, date TEXT, adj_close REAL, source TEXT, adj_fallback INTEGER, updated_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE fred_series (series_id TEXT PRIMARY KEY, description TEXT, active INTEGER)
    ''');
    await db.execute('''
      CREATE TABLE fred_observations (series_id TEXT, date TEXT, value REAL)
    ''');
    await db.execute('''
      CREATE TABLE market_events (
        symbol TEXT, date TEXT, kind TEXT, title TEXT, detail TEXT, url TEXT, source TEXT, fetched_at TEXT
      )
    ''');
    await db.insert('tickers', {
      'symbol': 'AAPL',
      'asset_class': 'equity',
      'sleeve_eligible': 'tier1_core',
      'active': 1,
    });
    await db.insert('daily_prices', {
      'symbol': 'AAPL',
      'date': '2025-01-31',
      'adj_close': 220.0,
      'source': 'yahoo_chart_v8',
      'adj_fallback': 1,
      'updated_at': '2025-02-01T00:00:00Z',
    });
    await db.insert('fred_series', {
      'series_id': 'DGS10',
      'description': '10Y Treasury',
      'active': 1,
    });
    await db.insert('fred_observations', {
      'series_id': 'DGS10',
      'date': '2025-01-31',
      'value': 4.54,
    });
    await db.insert('market_events', {
      'symbol': 'AAPL',
      'date': '2025-01-30',
      'kind': 'earnings',
      'title': '8-K Item 2.02 Q1 Earnings',
      'detail': 'Beat EPS',
      'url': 'https://sec.gov/example',
      'source': 'sec_edgar',
      'fetched_at': '2025-02-01T00:00:00Z',
    });
    await db.insert('market_events', {
      'symbol': '__MACRO__',
      'date': '2025-01-29',
      'kind': 'fomc',
      'title': 'FOMC Statement',
      'detail': 'Held rates',
      'url': null,
      'source': 'fomc',
      'fetched_at': '2025-02-01T00:00:00Z',
    });
    await db.close();

    // Create synthetic exported SharedPreferences JSON (with flutter. prefix).
    final portfolio = SavedPortfolio(
      id: 'pf_1',
      name: 'Core',
      holdings: const [PortfolioHolding(ticker: 'AAPL', weightPct: 100)],
      updatedAt: DateTime.utc(2025, 1, 1),
    );
    final dueHyp = MarketHypothesis(
      id: 'hyp_due',
      asOfDate: '2024-01-01',
      category: HypothesisCategory.earnings,
      eventSummary: 'Old thesis due for review',
      reasoning: 'Margin expansion',
      invalidationNote: 'GM drops',
      affectedTickers: const ['AAPL'],
      direction: HypothesisDirection.bullish,
      benchmarkTicker: 'SPY',
      horizonDays: 63,
      confidence: 4,
      decision: HypothesisDecision.hold,
      createdAt: '2024-01-01T00:00:00.000Z',
    );
    final runEnv = ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 42,
      inputs: const {'initialBalance': 100000},
      outputs: const {'medianEndBalance': 250000},
    );
    final journalEntry = RunJournalEntry(
      runId: runEnv.runId!,
      envelope: runEnv,
      note: 'Pinned via test',
      pinned: true,
      savedAt: '2025-02-01T00:00:00Z',
    );
    await File(prefsPath).writeAsString(jsonEncode({
      'flutter.fc_saved_portfolios_v1': SavedPortfolio.encodeList([portfolio]),
      'flutter.fc_market_hypotheses_v1': jsonEncode({
        'hypotheses': [dueHyp.toJson()],
        'reviews': [],
      }),
      'flutter.fc_run_journal_entries_v2':
          jsonEncode([journalEntry.toStorageJson()]),
    }));

    final runner = HeadlessToolRunner(
      config: HeadlessDataConfig(dbPath: dbPath, prefsJsonPath: prefsPath),
    );
    addTearDown(runner.close);
    final server = McpStdioServer(runner: runner);

    Future<Map<String, dynamic>> callRpc(int id, String method, Map<String, dynamic> params) async {
      final resp = await server.handleLine(jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      }));
      return resp!;
    }

    // 1. Capabilities advertise tools, resources, and prompts.
    final init = await callRpc(1, 'initialize', {});
    expect(init['result']['capabilities']['resources'], isNotNull);
    expect(init['result']['capabilities']['prompts'], isNotNull);

    // 2. Utilities: encode_token -> decode_token -> render_memo.
    final enc = await callRpc(2, 'tools/call', {
      'name': 'encode_token',
      'arguments': {'envelope': runEnv.toJson(), 'includeOutputs': true},
    });
    final token = enc['result']['structuredContent']['token'] as String;
    expect(token, startsWith('z1:'));

    final dec = await callRpc(3, 'tools/call', {
      'name': 'decode_token',
      'arguments': {'token': token},
    });
    expect(dec['result']['structuredContent']['tool'], 'monte_carlo');

    final memo = await callRpc(4, 'tools/call', {
      'name': 'render_memo',
      'arguments': {'token': token},
    });
    expect(memo['result']['structuredContent']['memoMarkdown'], contains('monte_carlo'));

    // 3. Read-only Market DB tools.
    final tickers = await callRpc(5, 'tools/call', {
      'name': 'list_tickers',
      'arguments': {'query': 'AAP'},
    });
    expect(tickers['result']['structuredContent']['marketDbCount'], 1);

    final prov = await callRpc(6, 'tools/call', {
      'name': 'get_series_provenance',
      'arguments': {'symbol': 'AAPL'},
    });
    expect(prov['result']['structuredContent']['adjFallbackCount'], 1);

    final fred = await callRpc(7, 'tools/call', {
      'name': 'get_fred_series',
      'arguments': {'seriesId': 'DGS10'},
    });
    expect(fred['result']['structuredContent']['observations'].first['value'], 4.54);

    final events = await callRpc(8, 'tools/call', {
      'name': 'get_events',
      'arguments': {'symbol': 'AAPL', 'includeMacro': true},
    });
    expect(events['result']['structuredContent']['count'], 2);

    // 4. Read-only Workspace tools.
    final pfs = await callRpc(9, 'tools/call', {
      'name': 'list_saved_portfolios',
      'arguments': {},
    });
    expect(pfs['result']['structuredContent']['count'], 1);

    final due = await callRpc(10, 'tools/call', {
      'name': 'get_due_hypotheses',
      'arguments': {},
    });
    expect(due['result']['structuredContent']['count'], 1);

    final journal = await callRpc(11, 'tools/call', {
      'name': 'get_run_journal',
      'arguments': {'limit': 10},
    });
    expect(journal['result']['structuredContent']['count'], 1);
    expect(
      journal['result']['structuredContent']['entries'].first['note'],
      'Pinned via test',
    );

    // 5. Resources list/read + error on unknown URI.
    final resList = await callRpc(12, 'resources/list', {});
    final uris = (resList['result']['resources'] as List)
        .cast<Map>()
        .map((r) => r['uri'])
        .toList();
    expect(uris, contains('fc://schemas/monte_carlo'));
    expect(uris, contains('fc://examples/monte_carlo'));
    expect(uris, contains('fc://journal/recent'));

    final resSchema = await callRpc(13, 'resources/read', {
      'uri': 'fc://schemas/${kHeadlessToolSpecs.first.toolId}',
    });
    expect(resSchema['result']['contents'].first['text'], contains('calc_monte_carlo'));

    final resJournal = await callRpc(14, 'resources/read', {
      'uri': 'fc://journal/recent',
    });
    expect(resJournal['result']['contents'].first['text'], contains('Pinned via test'));

    final resBad = await callRpc(15, 'resources/read', {'uri': 'fc://missing'});
    expect(resBad['error']['code'], -32002);

    // 6. Prompts list/get + error on unknown prompt.
    final pList = await callRpc(16, 'prompts/list', {});
    expect((pList['result']['prompts'] as List).length, 3);

    final pGet = await callRpc(17, 'prompts/get', {
      'name': 'thesis_to_envelope',
      'arguments': {'asOfDate': '2026-12-26'},
    });
    expect(
      pGet['result']['messages'].first['content']['text'],
      contains('2026-12-26'),
    );

    final pIc = await callRpc(18, 'prompts/get', {
      'name': 'ic_portfolio_review',
      'arguments': {'tickers': 'AAPL,MSFT', 'asOfDate': '2025-01'},
    });
    expect(
      pIc['result']['messages'].first['content']['text'],
      contains('AAPL,MSFT'),
    );

    final pBad = await callRpc(19, 'prompts/get', {'name': 'nope'});
    expect(pBad['error']['code'], -32602);
  });
}
