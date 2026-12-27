import 'dart:convert';

import 'package:financial_calculator/models/market_hypothesis.dart';
import 'package:financial_calculator/models/saved_portfolio.dart';
import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/services/run_journal_service.dart';
import 'package:financial_calculator/services/workspace_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ToolIoEnvelope _env(String tag) => ToolIoEnvelope.now(
      tool: 'monte_carlo',
      seed: 7,
      asOfDate: '2025-12',
      inputs: {'tag': tag, 'initialBalance': 100000},
      outputs: {'medianEndBalance': 240000.0},
    );

MarketHypothesis _hyp(String id, String summary, String asOfDate) =>
    MarketHypothesis(
      id: id,
      asOfDate: asOfDate,
      category: HypothesisCategory.macro,
      eventSummary: summary,
      reasoning: 'Test reasoning',
      invalidationNote: 'Rate cut surprise',
      affectedTickers: const ['VOO'],
      direction: HypothesisDirection.bullish,
      horizonDays: 30,
      confidence: 4,
      decision: HypothesisDecision.watch,
      createdAt: '${asOfDate}T12:00:00.000Z',
    );

SavedPortfolio _pf(String id, String name) => SavedPortfolio(
      id: id,
      name: name,
      holdings: const [
        PortfolioHolding(ticker: 'VOO', weightPct: 60),
        PortfolioHolding(ticker: 'BND', weightPct: 40),
      ],
      updatedAt: DateTime.utc(2026, 1, 1),
    );

void main() {
  test('export excludes api_key_* and cr_tickers_v1 while capturing all non-secret stores (#287)', () async {
    final envA = _env('a');
    final entryA = RunJournalEntry(
      runId: envA.runId!,
      envelope: envA,
      note: 'Pinned thesis',
      pinned: true,
      savedAt: '2026-01-02T00:00:00.000Z',
    );
    final hypA = _hyp('hyp_1', 'Original Thesis', '2025-10-01');
    final pfA = _pf('pf_1', 'Core 60/40');

    SharedPreferences.setMockInitialValues({
      'api_key_fred': 'SECRET_FRED_KEY_DO_NOT_EXPORT',
      'api_key_other': 'OTHER_SECRET',
      'cr_tickers_v1': '{"cached":true}',
      'fc_workspace_v1_tickers': ['VOO', 'BND'],
      'fc_workspace_v1_weights': jsonEncode({'VOO': 60.0, 'BND': 40.0}),
      'fc_workspace_v1_bench': 'SPY',
      'fc_workspace_v1_rf': 0.04,
      'fc_workspace_v1_alerts_enabled': true,
      'fc_saved_portfolios_v1': SavedPortfolio.encodeList([pfA]),
      'fc_run_journal_auto_log_v1': true,
      'fc_run_journal_entries_v2': jsonEncode([entryA.toStorageJson()]),
      'fc_market_hypotheses_v1': jsonEncode({
        'version': 1,
        'hypotheses': [hypA.toJson()],
        'reviews': const [],
      }),
      'fc_retirement_guided_v1': jsonEncode({'currentAge': 40}),
      'fc_synthetic_benchmarks_v1': jsonEncode([
        {'id': 'SYNTH_TEST', 'name': 'Test Synth', 'kind': 'riskFreePlusSpread'}
      ]),
      'fc_display_text_scale_v1': 1.2,
      'fc_display_high_contrast_v1': true,
      'fc_display_theme_preset_v1': 'emerald_quant',
      'fc_markets_inst_chart_prefs_v1': jsonEncode({'logScale': true}),
      'ticker_universe_folder_v1': '/tmp/tickers',
      'cr_setting_feed_minutes': 60,
      'fc_chart_type_card_1': 'line',
      'fc_dash_grid_v2_bt': jsonEncode([{'id': 'c1', 'x': 0, 'y': 0, 'w': 12, 'h': 6}]),
    });

    final prefs = await SharedPreferences.getInstance();
    final jsonText = await WorkspaceBackupService.exportBackupJson(
      prefs: prefs,
      now: DateTime.utc(2026, 12, 27),
    );

    expect(jsonText, isNot(contains('SECRET_FRED_KEY_DO_NOT_EXPORT')));
    expect(jsonText, isNot(contains('OTHER_SECRET')));
    expect(jsonText, isNot(contains('api_key_fred')));
    expect(jsonText, isNot(contains('cr_tickers_v1')));

    final parsed = WorkspaceBackupService.parseAndPreview(jsonText);
    expect(parsed.preview.schemaVersion, 1);
    expect(parsed.preview.hasWorkspace, isTrue);
    expect(parsed.preview.portfolioCount, 1);
    expect(parsed.preview.journalEntryCount, 1);
    expect(parsed.preview.hypothesisCount, 1);
    expect(parsed.preview.syntheticBenchmarkCount, 1);
    expect(parsed.preview.hasRetirement, isTrue);
    expect(parsed.preview.displaySettingCount, 3);
    expect(parsed.preview.hasInstitutionalChartPrefs, isTrue);
    expect(parsed.preview.hasTickerFolder, isTrue);
    expect(parsed.preview.cacheSettingCount, 1);
    expect(parsed.preview.chartTypeCount, 1);
    expect(parsed.preview.dashboardLayoutCount, 1);
    expect(parsed.preview.skippedExcludedKeys, 0);
  });

  test('merge mode preserves existing secrets, immutable hypotheses, and pinned runs (#287)', () async {
    final existingPf = _pf('pf_keep', 'Existing');
    final incomingPf = _pf('pf_new', 'Incoming');
    final existingHyp = _hyp('hyp_same', 'Original Immutable', '2025-09-01');
    final collidingHyp = _hyp('hyp_same', 'Attempted Overwrite', '2025-09-02');
    final newHyp = _hyp('hyp_new', 'Added Thesis', '2025-11-01');
    final envShared = _env('shared');
    final existingEntry = RunJournalEntry(
      runId: envShared.runId!,
      envelope: envShared,
      note: 'Keep pinned',
      pinned: true,
      savedAt: '2026-01-01T00:00:00.000Z',
    );
    final incomingUnpinned = RunJournalEntry(
      runId: envShared.runId!,
      envelope: envShared,
      note: 'Should not clobber pinned',
      pinned: false,
      savedAt: '2026-06-01T00:00:00.000Z',
    );

    SharedPreferences.setMockInitialValues({
      'api_key_fred': 'LIVE_FRED_KEY',
      'cr_tickers_v1': '{"live":true}',
      'fc_saved_portfolios_v1': SavedPortfolio.encodeList([existingPf]),
      'fc_run_journal_entries_v2': jsonEncode([existingEntry.toStorageJson()]),
      'fc_market_hypotheses_v1': jsonEncode({
        'version': 1,
        'hypotheses': [existingHyp.toJson()],
        'reviews': const [],
      }),
    });

    final backupPayload = jsonEncode({
      'format': WorkspaceBackupService.formatId,
      'schemaVersion': 1,
      'exportedAt': '2026-12-27T00:00:00.000Z',
      'stores': {
        'api_key_fred': 'MALICIOUS_OVERWRITE',
        'portfolios': [incomingPf.toJson()],
        'runJournal': {
          'version': 1,
          'entries': [incomingUnpinned.toJson()],
        },
        'hypotheses': {
          'version': 1,
          'hypotheses': [collidingHyp.toJson(), newHyp.toJson()],
          'reviews': const [],
        },
        'displaySettings': {
          'fc_display_text_scale_v1': 1.15,
          'api_key_nested': 'NOPE',
        },
      },
    });

    final parsed = WorkspaceBackupService.parseAndPreview(backupPayload);
    expect(parsed.preview.skippedExcludedKeys, 2);
    expect(parsed.preview.migratedFromV1Journal, isTrue);

    final prefs = await SharedPreferences.getInstance();
    await WorkspaceBackupService.restoreBackup(
      parsed,
      mode: BackupRestoreMode.merge,
      prefs: prefs,
      reloadLiveStores: false,
    );

    // Secrets & transient cache untouched
    expect(prefs.getString('api_key_fred'), 'LIVE_FRED_KEY');
    expect(prefs.getString('cr_tickers_v1'), '{"live":true}');

    // Portfolios merged
    final pfs = SavedPortfolio.decodeList(prefs.getString('fc_saved_portfolios_v1')!);
    expect(pfs.map((p) => p.id), containsAll(['pf_keep', 'pf_new']));

    // Immutable hypothesis preserved; new hypothesis added
    final hypMap = jsonDecode(prefs.getString('fc_market_hypotheses_v1')!) as Map<String, dynamic>;
    final hyps = (hypMap['hypotheses'] as List)
        .map((e) => MarketHypothesis.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    expect(hyps, hasLength(2));
    expect(hyps.firstWhere((h) => h.id == 'hyp_same').eventSummary, 'Original Immutable');
    expect(hyps.any((h) => h.id == 'hyp_new'), isTrue);

    // Pinned journal entry preserved; migrated into v2
    final jList = jsonDecode(prefs.getString('fc_run_journal_entries_v2')!) as List;
    final restoredEntry = RunJournalEntry.fromJson(Map<String, dynamic>.from(jList.first as Map));
    expect(restoredEntry.pinned, isTrue);
    expect(restoredEntry.note, 'Keep pinned');
    expect(prefs.containsKey('fc_run_journal_entries_v1'), isFalse);
    expect(prefs.getDouble('fc_display_text_scale_v1'), 1.15);
  });

  test('replace mode clears omitted non-secret keys while keeping secrets (#287)', () async {
    SharedPreferences.setMockInitialValues({
      'api_key_fred': 'KEEP_ME',
      'cr_tickers_v1': '{"keep":1}',
      'fc_saved_portfolios_v1': SavedPortfolio.encodeList([_pf('pf_old', 'Old')]),
      'fc_chart_type_old': 'donut',
      'fc_display_theme_preset_v1': 'amber_terminal',
    });

    final backupPayload = jsonEncode({
      'format': WorkspaceBackupService.formatId,
      'schemaVersion': 1,
      'stores': {
        'portfolios': [_pf('pf_only', 'Only').toJson()],
      },
    });

    final parsed = WorkspaceBackupService.parseAndPreview(backupPayload);
    final prefs = await SharedPreferences.getInstance();
    await WorkspaceBackupService.restoreBackup(
      parsed,
      mode: BackupRestoreMode.replace,
      prefs: prefs,
      reloadLiveStores: false,
    );

    expect(prefs.getString('api_key_fred'), 'KEEP_ME');
    expect(prefs.getString('cr_tickers_v1'), '{"keep":1}');
    expect(prefs.containsKey('fc_chart_type_old'), isFalse);
    expect(prefs.containsKey('fc_display_theme_preset_v1'), isFalse);

    final pfs = SavedPortfolio.decodeList(prefs.getString('fc_saved_portfolios_v1')!);
    expect(pfs.map((p) => p.id), ['pf_only']);
  });

  test('rejects invalid format and unsupported schemaVersion (#287)', () {
    expect(
      () => WorkspaceBackupService.parseAndPreview('{"format":"other","schemaVersion":1,"stores":{}}'),
      throwsFormatException,
    );
    expect(
      () => WorkspaceBackupService.parseAndPreview(
        jsonEncode({
          'format': WorkspaceBackupService.formatId,
          'schemaVersion': 99,
          'stores': {},
        }),
      ),
      throwsFormatException,
    );
  });
}
