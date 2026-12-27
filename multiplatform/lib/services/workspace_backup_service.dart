import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/market_hypothesis.dart';
import '../models/saved_portfolio.dart';
import 'ai_provider_config.dart';
import 'balance_sheet_store.dart';
import 'diagnostics_log.dart';
import 'display_settings.dart';
import 'hypothesis_store.dart';
import 'pipeline_recipe_store.dart';
import 'portfolio_store.dart';
import 'retirement_plan_store.dart';
import 'run_journal_service.dart';
import 'synthetic_benchmark_store.dart';
import 'tax_lots_store.dart';
import 'ticker_universe_store.dart';
import 'workspace_context.dart';

enum BackupRestoreMode { merge, replace }

/// Summary preview computed before applying a workspace backup restore (#287).
class WorkspaceBackupPreview {
  final int schemaVersion;
  final String? exportedAt;
  final bool hasWorkspace;
  final int portfolioCount;
  final int journalEntryCount;
  final bool migratedFromV1Journal;
  final int hypothesisCount;
  final int reviewCount;
  final int draftCount;
  final int syntheticBenchmarkCount;
  final bool hasRetirement;
  final bool hasBalanceSheet;
  final int taxLotCount;
  final int pipelineRecipeCount;
  final bool hasAiSettings;
  final int displaySettingCount;
  final bool hasInstitutionalChartPrefs;
  final bool hasTickerFolder;
  final int cacheSettingCount;
  final int chartTypeCount;
  final int dashboardLayoutCount;
  final int skippedExcludedKeys;
  final List<String> warnings;

  const WorkspaceBackupPreview({
    required this.schemaVersion,
    this.exportedAt,
    this.hasWorkspace = false,
    this.portfolioCount = 0,
    this.journalEntryCount = 0,
    this.migratedFromV1Journal = false,
    this.hypothesisCount = 0,
    this.reviewCount = 0,
    this.draftCount = 0,
    this.syntheticBenchmarkCount = 0,
    this.hasRetirement = false,
    this.hasBalanceSheet = false,
    this.taxLotCount = 0,
    this.pipelineRecipeCount = 0,
    this.hasAiSettings = false,
    this.displaySettingCount = 0,
    this.hasInstitutionalChartPrefs = false,
    this.hasTickerFolder = false,
    this.cacheSettingCount = 0,
    this.chartTypeCount = 0,
    this.dashboardLayoutCount = 0,
    this.skippedExcludedKeys = 0,
    this.warnings = const [],
  });

  bool get isEmpty =>
      !hasWorkspace &&
      portfolioCount == 0 &&
      journalEntryCount == 0 &&
      hypothesisCount == 0 &&
      reviewCount == 0 &&
      draftCount == 0 &&
      syntheticBenchmarkCount == 0 &&
      !hasRetirement &&
      !hasBalanceSheet &&
      taxLotCount == 0 &&
      pipelineRecipeCount == 0 &&
      !hasAiSettings &&
      displaySettingCount == 0 &&
      !hasInstitutionalChartPrefs &&
      !hasTickerFolder &&
      cacheSettingCount == 0 &&
      chartTypeCount == 0 &&
      dashboardLayoutCount == 0;

  List<String> toSummaryLines() => [
        if (hasWorkspace) 'Workspace assumptions & alerts settings',
        if (portfolioCount > 0) '$portfolioCount saved portfolio(s)',
        if (journalEntryCount > 0)
          '$journalEntryCount run journal entr${journalEntryCount == 1 ? 'y' : 'ies'}'
              '${migratedFromV1Journal ? ' (migrated from v1)' : ''}',
        if (hypothesisCount > 0 || reviewCount > 0 || draftCount > 0)
          '$hypothesisCount hypothes${hypothesisCount == 1 ? 'is' : 'es'}, '
              '$reviewCount review(s), $draftCount draft(s)',
        if (syntheticBenchmarkCount > 0)
          '$syntheticBenchmarkCount synthetic benchmark(s)',
        if (hasRetirement) 'Retirement guided plan inputs',
        if (hasBalanceSheet) 'Personal balance sheet snapshot',
        if (taxLotCount > 0) '$taxLotCount tax lot(s)',
        if (pipelineRecipeCount > 0) '$pipelineRecipeCount pipeline recipe(s)',
        if (hasAiSettings) 'AI provider & model preferences (no API keys)',
        if (displaySettingCount > 0) '$displaySettingCount display setting(s)',
        if (hasInstitutionalChartPrefs) 'Institutional chart preferences',
        if (hasTickerFolder) 'Local ticker folder path',
        if (cacheSettingCount > 0) '$cacheSettingCount cache retention setting(s)',
        if (chartTypeCount > 0) '$chartTypeCount per-card chart type(s)',
        if (dashboardLayoutCount > 0)
          '$dashboardLayoutCount dashboard grid layout(s)',
        if (skippedExcludedKeys > 0)
          'Skipped $skippedExcludedKeys excluded/secret/unknown key(s)',
      ];
}

/// Validated parsed backup payload ready for preview or restore.
class ParsedWorkspaceBackup {
  final WorkspaceBackupPreview preview;
  final Map<String, dynamic> _stores;

  const ParsedWorkspaceBackup._({
    required this.preview,
    required this._stores,
  });
}

/// Versioned single-file JSON backup/restore service across all non-secret
/// `SharedPreferences` stores (#287).
///
/// Explicitly excludes secrets (`api_key_*`, incl. `api_key_fred`) and
/// transient research caches (`cr_tickers_v1`) on both export and restore.
class WorkspaceBackupService {
  WorkspaceBackupService._();

  static const String formatId = 'financial_calculator_workspace_backup';
  static const int currentSchemaVersion = 1;

  static const String _workspacePrefix = 'fc_workspace_v1_';
  static const String _portfoliosKey = 'fc_saved_portfolios_v1';
  static const String _journalV2Key = 'fc_run_journal_entries_v2';
  static const String _journalV1Key = 'fc_run_journal_entries_v1';
  static const String _journalAutoLogKey = 'fc_run_journal_auto_log_v1';
  static const String _hypothesesKey = 'fc_market_hypotheses_v1';
  static const String _retirementKey = 'fc_retirement_guided_v1';
  static const String _balanceSheetKey = 'fc_balance_sheet_v1';
  static const String _taxLotsKey = 'fc_tax_lots_v1';
  static const String _pipelineRecipesKey = 'fc_pipeline_recipes_v1';
  static const String _aiSettingsKey = 'fc_ai_settings_v1';
  static const String _syntheticBenchmarksKey = 'fc_synthetic_benchmarks_v1';
  static const String _displayPrefix = 'fc_display_';
  static const String _instChartPrefsKey = 'fc_markets_inst_chart_prefs_v1';
  static const String _tickerFolderKey = 'ticker_universe_folder_v1';
  static const String _cacheFeedKey = 'cr_setting_feed_minutes';
  static const String _cacheSnapshotKey = 'cr_setting_snapshot_days';
  static const String _cacheTickerKey = 'cr_setting_ticker_days';
  static const String _chartTypePrefix = 'fc_chart_type_';
  static const String _dashGridPrefix = 'fc_dash_grid_v2_';

  static const List<String> _workspaceSuffixes = [
    'tickers',
    'weights',
    'base_pf_id',
    'focus',
    'bench',
    'rf',
    'win',
    'as_of',
    'alerts_enabled',
    'alerts_snoozed_until',
  ];

  static const Set<String> _cacheSettingKeys = {
    _cacheFeedKey,
    _cacheSnapshotKey,
    _cacheTickerKey,
  };

  static const Set<String> _displayDoubleKeys = {
    'fc_display_text_scale_v1',
    'fc_display_grid_row_h_v1',
  };

  static const Set<String> _displayIntKeys = {
    'fc_display_custom_accent_v1',
    'fc_display_grid_cols_v1',
  };

  static const Set<String> _displayBoolKeys = {
    'fc_display_high_contrast_v1',
  };

  static const Set<String> _knownStoreSections = {
    'workspace',
    'portfolios',
    'runJournal',
    'hypotheses',
    'retirement',
    'balanceSheet',
    'taxLots',
    'pipelineRecipes',
    'aiSettings',
    'syntheticBenchmarks',
    'displaySettings',
    'institutionalChartPrefs',
    'tickerUniverseFolder',
    'cacheSettings',
    'chartTypes',
    'dashboardLayouts',
  };

  /// Returns `true` for secrets and transient caches that must never be
  /// exported, overwritten, or cleared by backup/restore.
  static bool isExcludedKey(String key) =>
      key.startsWith('api_key_') || key == 'cr_tickers_v1';

  static bool _isManagedNonSecretKey(String key) {
    if (isExcludedKey(key)) return false;
    if (key.startsWith(_workspacePrefix)) return true;
    if (key == _portfoliosKey ||
        key == _journalV2Key ||
        key == _journalV1Key ||
        key == _journalAutoLogKey ||
        key == _hypothesesKey ||
        key == _retirementKey ||
        key == _balanceSheetKey ||
        key == _taxLotsKey ||
        key == _pipelineRecipesKey ||
        key == _aiSettingsKey ||
        key == _syntheticBenchmarksKey ||
        key == _instChartPrefsKey ||
        key == _tickerFolderKey) {
      return true;
    }
    if (key.startsWith(_displayPrefix)) return true;
    if (_cacheSettingKeys.contains(key)) return true;
    if (key.startsWith(_chartTypePrefix)) return true;
    if (key.startsWith(_dashGridPrefix)) return true;
    return false;
  }

  /// Exports all non-secret persisted workspace state as pretty-printed JSON.
  static Future<String> exportBackupJson({
    SharedPreferences? prefs,
    DateTime? now,
  }) async {
    final sp = prefs ?? await SharedPreferences.getInstance();
    final stores = <String, dynamic>{};

    // Workspace context
    final ws = <String, dynamic>{};
    for (final suffix in _workspaceSuffixes) {
      final k = '$_workspacePrefix$suffix';
      if (!sp.containsKey(k)) continue;
      final val = sp.get(k);
      if (suffix == 'weights' && val is String && val.isNotEmpty) {
        try {
          ws[suffix] = jsonDecode(val);
        } catch (_) {
          ws[suffix] = val;
        }
      } else if (val != null) {
        ws[suffix] = val;
      }
    }
    if (ws.isNotEmpty) stores['workspace'] = ws;

    // Saved portfolios
    final rawPortfolios = sp.getString(_portfoliosKey);
    if (rawPortfolios != null && rawPortfolios.trim().isNotEmpty) {
      stores['portfolios'] = jsonDecode(rawPortfolios);
    }

    // Run journal (prefer v2; fall back to legacy v1 if v2 absent)
    final journalSection = <String, dynamic>{};
    final autoLog = sp.getBool(_journalAutoLogKey);
    if (autoLog != null) journalSection['autoLogEnabled'] = autoLog;
    final rawJ2 = sp.getString(_journalV2Key);
    final rawJ1 = sp.getString(_journalV1Key);
    final rawJournal = (rawJ2 != null && rawJ2.trim().isNotEmpty)
        ? rawJ2
        : (rawJ1 != null && rawJ1.trim().isNotEmpty ? rawJ1 : null);
    if (rawJournal != null) {
      final decoded = jsonDecode(rawJournal);
      if (decoded is List) {
        final portableEntries = <Map<String, dynamic>>[];
        for (final item in decoded) {
          if (item is! Map) continue;
          try {
            final entry = RunJournalEntry.fromJson(
              Map<String, dynamic>.from(item),
            );
            // Export portable plain JSON envelopes (re-compressed on IO restore).
            portableEntries.add(entry.toJson());
          } catch (e) {
            DiagnosticsLog.reportRecoverable(
              'WorkspaceBackup',
              'Skipped corrupt run journal entry during export',
              e,
              isError: false,
            );
          }
        }
        journalSection['entries'] = portableEntries;
      }
    }
    if (journalSection.isNotEmpty) stores['runJournal'] = journalSection;

    // Hypotheses & reviews & drafts
    final rawHyps = sp.getString(_hypothesesKey);
    if (rawHyps != null && rawHyps.trim().isNotEmpty) {
      stores['hypotheses'] = jsonDecode(rawHyps);
    }

    // Retirement guided plan
    final rawRet = sp.getString(_retirementKey);
    if (rawRet != null && rawRet.trim().isNotEmpty) {
      stores['retirement'] = jsonDecode(rawRet);
    }

    // Personal balance sheet (#239)
    final rawBs = sp.getString(_balanceSheetKey);
    if (rawBs != null && rawBs.trim().isNotEmpty) {
      stores['balanceSheet'] = jsonDecode(rawBs);
    }

    // Tax lots & wash-sale activity (#298)
    final rawTax = sp.getString(_taxLotsKey);
    if (rawTax != null && rawTax.trim().isNotEmpty) {
      stores['taxLots'] = jsonDecode(rawTax);
    }

    // Visual pipeline recipes (#244)
    final rawPipes = sp.getString(_pipelineRecipesKey);
    if (rawPipes != null && rawPipes.trim().isNotEmpty) {
      stores['pipelineRecipes'] = jsonDecode(rawPipes);
    }

    // Non-secret AI provider/model preferences (#319)
    final rawAi = sp.getString(_aiSettingsKey);
    if (rawAi != null && rawAi.trim().isNotEmpty) {
      stores['aiSettings'] = jsonDecode(rawAi);
    }

    // Synthetic benchmarks
    final rawSynth = sp.getString(_syntheticBenchmarksKey);
    if (rawSynth != null && rawSynth.trim().isNotEmpty) {
      stores['syntheticBenchmarks'] = jsonDecode(rawSynth);
    }

    // Display settings (all fc_display_* keys)
    final display = <String, dynamic>{};
    final chartTypes = <String, String>{};
    final dashLayouts = <String, dynamic>{};
    final cacheSettings = <String, int>{};

    final keys = sp.getKeys().toList()..sort();
    for (final k in keys) {
      if (isExcludedKey(k)) continue;
      if (k.startsWith(_displayPrefix)) {
        final v = sp.get(k);
        if (v != null) display[k] = v;
      } else if (k.startsWith(_chartTypePrefix)) {
        final v = sp.getString(k);
        if (v != null) chartTypes[k] = v;
      } else if (k.startsWith(_dashGridPrefix)) {
        final v = sp.getString(k);
        if (v != null && v.isNotEmpty) {
          try {
            dashLayouts[k] = jsonDecode(v);
          } catch (_) {
            dashLayouts[k] = v;
          }
        }
      } else if (_cacheSettingKeys.contains(k)) {
        final v = sp.getInt(k);
        if (v != null) cacheSettings[k] = v;
      }
    }

    if (display.isNotEmpty) stores['displaySettings'] = display;

    final rawInst = sp.getString(_instChartPrefsKey);
    if (rawInst != null && rawInst.trim().isNotEmpty) {
      stores['institutionalChartPrefs'] = jsonDecode(rawInst);
    }

    final folder = sp.getString(_tickerFolderKey);
    if (folder != null && folder.trim().isNotEmpty) {
      stores['tickerUniverseFolder'] = folder.trim();
    }

    if (cacheSettings.isNotEmpty) stores['cacheSettings'] = cacheSettings;
    if (chartTypes.isNotEmpty) stores['chartTypes'] = chartTypes;
    if (dashLayouts.isNotEmpty) stores['dashboardLayouts'] = dashLayouts;

    final payload = {
      'format': formatId,
      'schemaVersion': currentSchemaVersion,
      'exportedAt': (now ?? DateTime.now().toUtc()).toUtc().toIso8601String(),
      'stores': stores,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Parses, validates, and summarizes a backup JSON string without mutating
  /// storage. Throws [FormatException] on invalid JSON or unsupported versions.
  static ParsedWorkspaceBackup parseAndPreview(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Backup file must be a JSON object.');
    }
    final root = Map<String, dynamic>.from(decoded);
    final format = root['format'];
    if (format != formatId) {
      throw FormatException(
        'Unrecognized backup format "$format" (expected "$formatId").',
      );
    }
    final version = root['schemaVersion'];
    if (version is! int || version != currentSchemaVersion) {
      throw FormatException(
        'Unsupported backup schemaVersion "$version" '
        '(supported: $currentSchemaVersion).',
      );
    }
    final rawStores = root['stores'];
    if (rawStores is! Map) {
      throw const FormatException('Backup "stores" field must be an object.');
    }

    final sanitized = <String, dynamic>{};
    var skippedExcluded = 0;
    final warnings = <String>[];

    for (final entry in rawStores.entries) {
      final key = entry.key.toString();
      if (isExcludedKey(key) || !_knownStoreSections.contains(key)) {
        skippedExcluded++;
        continue;
      }
      sanitized[key] = entry.value;
    }

    // Also strip excluded keys embedded inside map sections just in case.
    for (final mapSection in [
      'workspace',
      'displaySettings',
      'cacheSettings',
      'chartTypes',
      'dashboardLayouts',
    ]) {
      final section = sanitized[mapSection];
      if (section is Map) {
        final cleaned = <String, dynamic>{};
        for (final e in section.entries) {
          final k = e.key.toString();
          if (isExcludedKey(k)) {
            skippedExcluded++;
          } else {
            cleaned[k] = e.value;
          }
        }
        sanitized[mapSection] = cleaned;
      }
    }

    final wsMap = sanitized['workspace'];
    final portfolios = sanitized['portfolios'];
    final portfolioCount = portfolios is List ? portfolios.length : 0;

    var journalCount = 0;
    var migratedV1 = false;
    final journalSection = sanitized['runJournal'];
    if (journalSection is Map) {
      final entries = journalSection['entries'];
      if (entries is List) {
        journalCount = entries.length;
      }
      final jVer = journalSection['version'];
      if (jVer == 1 || journalSection.containsKey(_journalV1Key)) {
        migratedV1 = true;
      }
    }

    var hypCount = 0;
    var reviewCount = 0;
    var draftCount = 0;
    final hypSection = sanitized['hypotheses'];
    if (hypSection is Map) {
      if (hypSection['hypotheses'] is List) {
        hypCount = (hypSection['hypotheses'] as List).length;
      }
      if (hypSection['reviews'] is List) {
        reviewCount = (hypSection['reviews'] as List).length;
      }
      if (hypSection['drafts'] is List) {
        draftCount = (hypSection['drafts'] as List).length;
      }
    }

    final synthList = sanitized['syntheticBenchmarks'];
    final synthCount = synthList is List ? synthList.length : 0;
    final displayMap = sanitized['displaySettings'];
    final cacheMap = sanitized['cacheSettings'];
    final chartTypeMap = sanitized['chartTypes'];
    final dashMap = sanitized['dashboardLayouts'];

    if (skippedExcluded > 0) {
      warnings.add(
        '$skippedExcluded excluded, secret, or unknown key(s) will be ignored.',
      );
    }
    if (migratedV1) {
      warnings.add(
        'Legacy v1 run journal entries will be migrated to v2 storage.',
      );
    }

    final preview = WorkspaceBackupPreview(
      schemaVersion: version,
      exportedAt: root['exportedAt'] as String?,
      hasWorkspace: wsMap is Map && wsMap.isNotEmpty,
      portfolioCount: portfolioCount,
      journalEntryCount: journalCount,
      migratedFromV1Journal: migratedV1,
      hypothesisCount: hypCount,
      reviewCount: reviewCount,
      draftCount: draftCount,
      syntheticBenchmarkCount: synthCount,
      hasRetirement: sanitized['retirement'] is Map,
      hasBalanceSheet: sanitized['balanceSheet'] is Map,
      taxLotCount: sanitized['taxLots'] is Map &&
              (sanitized['taxLots'] as Map)['lots'] is List
          ? ((sanitized['taxLots'] as Map)['lots'] as List).length
          : 0,
      pipelineRecipeCount: sanitized['pipelineRecipes'] is List
          ? (sanitized['pipelineRecipes'] as List).length
          : 0,
      hasAiSettings: sanitized['aiSettings'] is Map,
      displaySettingCount: displayMap is Map ? displayMap.length : 0,
      hasInstitutionalChartPrefs: sanitized['institutionalChartPrefs'] is Map,
      hasTickerFolder: sanitized['tickerUniverseFolder'] is String &&
          (sanitized['tickerUniverseFolder'] as String).trim().isNotEmpty,
      cacheSettingCount: cacheMap is Map ? cacheMap.length : 0,
      chartTypeCount: chartTypeMap is Map ? chartTypeMap.length : 0,
      dashboardLayoutCount: dashMap is Map ? dashMap.length : 0,
      skippedExcludedKeys: skippedExcluded,
      warnings: warnings,
    );

    return ParsedWorkspaceBackup._(preview: preview, stores: sanitized);
  }

  /// Applies a validated [ParsedWorkspaceBackup] in either `merge` or
  /// `replace` mode without ever modifying `api_key_*` or `cr_tickers_v1`.
  static Future<WorkspaceBackupPreview> restoreBackup(
    ParsedWorkspaceBackup backup, {
    required BackupRestoreMode mode,
    SharedPreferences? prefs,
    bool reloadLiveStores = true,
  }) async {
    final sp = prefs ?? await SharedPreferences.getInstance();
    final stores = backup._stores;

    if (mode == BackupRestoreMode.replace) {
      final toRemove =
          sp.getKeys().where(_isManagedNonSecretKey).toList(growable: false);
      for (final k in toRemove) {
        await sp.remove(k);
      }
    }

    // 1. Workspace assumptions
    final ws = stores['workspace'];
    if (ws is Map) {
      await _applyWorkspaceSection(sp, Map<String, dynamic>.from(ws));
    }

    // 2. Saved portfolios
    final rawPortfolios = stores['portfolios'];
    if (rawPortfolios is List) {
      await _applyPortfolios(sp, rawPortfolios, mode: mode);
    }

    // 3. Run journal (v2; migrates any v1 payload)
    final journalSection = stores['runJournal'];
    if (journalSection is Map) {
      await _applyRunJournal(
        sp,
        Map<String, dynamic>.from(journalSection),
        mode: mode,
      );
    }

    // 4. Hypotheses (immutable in merge mode)
    final hypSection = stores['hypotheses'];
    if (hypSection is Map) {
      await _applyHypotheses(
        sp,
        Map<String, dynamic>.from(hypSection),
        mode: mode,
      );
    }

    // 5. Retirement guided plan
    final ret = stores['retirement'];
    if (ret is Map) {
      final base = <String, dynamic>{};
      if (mode == BackupRestoreMode.merge) {
        final existing = sp.getString(_retirementKey);
        if (existing != null && existing.isNotEmpty) {
          try {
            base.addAll(Map<String, dynamic>.from(jsonDecode(existing) as Map));
          } catch (_) {}
        }
      }
      base.addAll(Map<String, dynamic>.from(ret));
      await sp.setString(_retirementKey, jsonEncode(base));
    }

    // 5b. Personal balance sheet (#239)
    final bs = stores['balanceSheet'];
    if (bs is Map) {
      final base = <String, dynamic>{};
      if (mode == BackupRestoreMode.merge) {
        final existing = sp.getString(_balanceSheetKey);
        if (existing != null && existing.isNotEmpty) {
          try {
            base.addAll(Map<String, dynamic>.from(jsonDecode(existing) as Map));
          } catch (_) {}
        }
      }
      base.addAll(Map<String, dynamic>.from(bs));
      await sp.setString(_balanceSheetKey, jsonEncode(base));
    }

    // 5c. Tax lots & wash-sale activity (#298)
    final taxLots = stores['taxLots'];
    if (taxLots is Map) {
      await sp.setString(_taxLotsKey, jsonEncode(taxLots));
    }

    // 5d. Visual pipeline recipes (#244)
    final rawPipes = stores['pipelineRecipes'];
    if (rawPipes is List) {
      await _applyPipelineRecipes(sp, rawPipes, mode: mode);
    }

    // 5e. Non-secret AI provider settings (#319)
    final aiSettings = stores['aiSettings'];
    if (aiSettings is Map) {
      await sp.setString(_aiSettingsKey, jsonEncode(aiSettings));
    }

    // 6. Synthetic benchmarks
    final synth = stores['syntheticBenchmarks'];
    if (synth is List) {
      await _applySyntheticBenchmarks(sp, synth, mode: mode);
    }

    // 7. Display settings
    final display = stores['displaySettings'];
    if (display is Map) {
      for (final e in display.entries) {
        final k = e.key.toString();
        if (!k.startsWith(_displayPrefix) || isExcludedKey(k)) continue;
        await _writeTypedDisplayValue(sp, k, e.value);
      }
    }

    // 8. Institutional chart prefs
    final inst = stores['institutionalChartPrefs'];
    if (inst is Map) {
      final base = <String, dynamic>{};
      if (mode == BackupRestoreMode.merge) {
        final existing = sp.getString(_instChartPrefsKey);
        if (existing != null && existing.isNotEmpty) {
          try {
            base.addAll(Map<String, dynamic>.from(jsonDecode(existing) as Map));
          } catch (_) {}
        }
      }
      base.addAll(Map<String, dynamic>.from(inst));
      await sp.setString(_instChartPrefsKey, jsonEncode(base));
    }

    // 9. Local ticker folder
    final folder = stores['tickerUniverseFolder'];
    if (folder is String && folder.trim().isNotEmpty) {
      await sp.setString(_tickerFolderKey, folder.trim());
    }

    // 10. Cache retention settings
    final cache = stores['cacheSettings'];
    if (cache is Map) {
      for (final e in cache.entries) {
        final k = e.key.toString();
        if (!_cacheSettingKeys.contains(k) || isExcludedKey(k)) continue;
        if (e.value is num) {
          await sp.setInt(k, (e.value as num).toInt());
        }
      }
    }

    // 11. Per-card chart types
    final chartTypes = stores['chartTypes'];
    if (chartTypes is Map) {
      for (final e in chartTypes.entries) {
        final k = e.key.toString();
        if (!k.startsWith(_chartTypePrefix) || isExcludedKey(k)) continue;
        if (e.value is String) {
          await sp.setString(k, e.value as String);
        }
      }
    }

    // 12. Dashboard layouts
    final layouts = stores['dashboardLayouts'];
    if (layouts is Map) {
      for (final e in layouts.entries) {
        final k = e.key.toString();
        if (!k.startsWith(_dashGridPrefix) || isExcludedKey(k)) continue;
        final val = e.value;
        await sp.setString(k, val is String ? val : jsonEncode(val));
      }
    }

    if (reloadLiveStores) {
      await Future.wait([
        WorkspaceContext.instance.reload(),
        PortfolioStore.instance.reload(),
        RunJournalService.instance.reload(),
        HypothesisStore.instance.reload(),
        RetirementPlanStore.instance.reload(),
        BalanceSheetStore.instance.reload(),
        TaxLotsStore.instance.reload(),
        PipelineRecipeStore.instance.reload(),
        AiProviderConfig.instance.reload(),
        SyntheticBenchmarkStore.instance.reload(),
        DisplaySettings.instance.reload(),
        TickerUniverseStore.instance.reloadFolderPreference(),
      ]);
    }

    return backup.preview;
  }

  static Future<void> _applyWorkspaceSection(
    SharedPreferences sp,
    Map<String, dynamic> ws,
  ) async {
    for (final e in ws.entries) {
      final suffix = e.key;
      if (!_workspaceSuffixes.contains(suffix)) continue;
      final k = '$_workspacePrefix$suffix';
      final val = e.value;
      if (suffix == 'tickers' && val is List) {
        await sp.setStringList(
          k,
          [for (final t in val) if (t is String) t],
        );
      } else if (suffix == 'weights') {
        await sp.setString(k, val is String ? val : jsonEncode(val));
      } else if (suffix == 'rf' && val is num) {
        await sp.setDouble(k, val.toDouble());
      } else if (suffix == 'alerts_enabled' && val is bool) {
        await sp.setBool(k, val);
      } else if (val is String) {
        await sp.setString(k, val);
      }
    }
  }

  static Future<void> _applyPortfolios(
    SharedPreferences sp,
    List<dynamic> incomingRaw, {
    required BackupRestoreMode mode,
  }) async {
    final incoming = <SavedPortfolio>[];
    for (final item in incomingRaw) {
      if (item is! Map) continue;
      incoming.add(SavedPortfolio.fromJson(Map<String, dynamic>.from(item)));
    }
    List<SavedPortfolio> result;
    if (mode == BackupRestoreMode.replace) {
      result = incoming;
    } else {
      final existingRaw = sp.getString(_portfoliosKey);
      result = (existingRaw != null && existingRaw.trim().isNotEmpty)
          ? SavedPortfolio.decodeList(existingRaw)
          : <SavedPortfolio>[];
      for (final p in incoming) {
        final idx = result.indexWhere((e) => e.id == p.id);
        if (idx >= 0) {
          result[idx] = p;
        } else {
          result.add(p);
        }
      }
    }
    await sp.setString(_portfoliosKey, SavedPortfolio.encodeList(result));
  }

  static Future<void> _applyRunJournal(
    SharedPreferences sp,
    Map<String, dynamic> section, {
    required BackupRestoreMode mode,
  }) async {
    if (section['autoLogEnabled'] is bool) {
      await sp.setBool(_journalAutoLogKey, section['autoLogEnabled'] as bool);
    }

    final rawList = section['entries'] is List
        ? section['entries'] as List
        : (section[_journalV1Key] is List
            ? section[_journalV1Key] as List
            : null);
    if (rawList == null) return;

    final byId = <String, RunJournalEntry>{};
    if (mode == BackupRestoreMode.merge) {
      final existingRaw =
          sp.getString(_journalV2Key) ?? sp.getString(_journalV1Key);
      if (existingRaw != null && existingRaw.trim().isNotEmpty) {
        try {
          final existingList = jsonDecode(existingRaw);
          if (existingList is List) {
            for (final item in existingList) {
              if (item is! Map) continue;
              try {
                final entry = RunJournalEntry.fromJson(
                  Map<String, dynamic>.from(item),
                );
                if (entry.runId.isNotEmpty) byId[entry.runId] = entry;
              } catch (_) {}
            }
          }
        } catch (_) {}
      }
    }

    for (final item in rawList) {
      if (item is! Map) continue;
      try {
        final entry = RunJournalEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.runId.isEmpty) continue;
        final existing = byId[entry.runId];
        if (existing == null) {
          byId[entry.runId] = entry;
        } else if (existing.pinned && !entry.pinned) {
          // Keep existing pinned entry over an unpinned duplicate.
          continue;
        } else if (entry.pinned && !existing.pinned) {
          byId[entry.runId] = entry;
        } else if (entry.savedAt.compareTo(existing.savedAt) >= 0) {
          byId[entry.runId] = entry;
        }
      } catch (e) {
        DiagnosticsLog.reportRecoverable(
          'WorkspaceBackup',
          'Skipped corrupt run journal entry during restore',
          e,
          isError: false,
        );
      }
    }

    await sp.setString(
      _journalV2Key,
      jsonEncode(byId.values.map((e) => e.toStorageJson()).toList()),
    );
    await sp.remove(_journalV1Key);
  }

  static Future<void> _applyHypotheses(
    SharedPreferences sp,
    Map<String, dynamic> incoming, {
    required BackupRestoreMode mode,
  }) async {
    final hypById = <String, MarketHypothesis>{};
    final draftsById = <String, MarketHypothesisDraft>{};
    final reviewsByKey = <String, HypothesisReview>{};

    String reviewKey(HypothesisReview r) =>
        '${r.hypothesisId}|${r.reviewedAt}|${r.entryDate}|${r.exitDate}';

    void ingest(Map<String, dynamic> raw, {required bool overwriteDrafts}) {
      for (final h in (raw['hypotheses'] as List<dynamic>?) ?? const []) {
        if (h is! Map) continue;
        try {
          final parsed = MarketHypothesis.fromJson(
            Map<String, dynamic>.from(h),
          );
          // Existing immutable hypotheses are never overwritten.
          hypById.putIfAbsent(parsed.id, () => parsed);
        } catch (_) {}
      }
      for (final r in (raw['reviews'] as List<dynamic>?) ?? const []) {
        if (r is! Map) continue;
        try {
          final parsed = HypothesisReview.fromJson(
            Map<String, dynamic>.from(r),
          );
          if (parsed.hypothesisId.isNotEmpty) {
            reviewsByKey.putIfAbsent(reviewKey(parsed), () => parsed);
          }
        } catch (_) {}
      }
      for (final d in (raw['drafts'] as List<dynamic>?) ?? const []) {
        if (d is! Map) continue;
        try {
          final parsed = MarketHypothesisDraft.fromJson(
            Map<String, dynamic>.from(d),
          );
          if (hypById.containsKey(parsed.id)) continue;
          if (overwriteDrafts || !draftsById.containsKey(parsed.id)) {
            draftsById[parsed.id] = parsed;
          }
        } catch (_) {}
      }
    }

    if (mode == BackupRestoreMode.merge) {
      final existingRaw = sp.getString(_hypothesesKey);
      if (existingRaw != null && existingRaw.trim().isNotEmpty) {
        try {
          ingest(
            Map<String, dynamic>.from(jsonDecode(existingRaw) as Map),
            overwriteDrafts: false,
          );
        } catch (_) {}
      }
    }
    ingest(incoming, overwriteDrafts: true);

    final sortedHyps = hypById.values.toList()
      ..sort((a, b) => b.asOfDate.compareTo(a.asOfDate));
    final payload = {
      'version': 1,
      'hypotheses': [for (final h in sortedHyps) h.toJson()],
      'reviews': [for (final r in reviewsByKey.values) r.toJson()],
      if (draftsById.isNotEmpty)
        'drafts': [for (final d in draftsById.values) d.toJson()],
    };
    await sp.setString(_hypothesesKey, jsonEncode(payload));
  }

  static Future<void> _applyPipelineRecipes(
    SharedPreferences sp,
    List<dynamic> incomingRaw, {
    required BackupRestoreMode mode,
  }) async {
    final byId = <String, Map<String, dynamic>>{};
    if (mode == BackupRestoreMode.merge) {
      final existingRaw = sp.getString(_pipelineRecipesKey);
      if (existingRaw != null && existingRaw.trim().isNotEmpty) {
        try {
          final existing = jsonDecode(existingRaw);
          if (existing is List) {
            for (final item in existing) {
              if (item is! Map) continue;
              final m = Map<String, dynamic>.from(item);
              final id = (m['id'] as String?)?.trim();
              if (id != null && id.isNotEmpty) byId[id] = m;
            }
          }
        } catch (_) {}
      }
    }
    for (final item in incomingRaw) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final id = (m['id'] as String?)?.trim();
      if (id != null && id.isNotEmpty) byId[id] = m;
    }
    await sp.setString(_pipelineRecipesKey, jsonEncode(byId.values.toList()));
  }

  static Future<void> _applySyntheticBenchmarks(
    SharedPreferences sp,
    List<dynamic> incomingRaw, {
    required BackupRestoreMode mode,
  }) async {
    final byId = <String, Map<String, dynamic>>{};
    if (mode == BackupRestoreMode.merge) {
      final existingRaw = sp.getString(_syntheticBenchmarksKey);
      if (existingRaw != null && existingRaw.trim().isNotEmpty) {
        try {
          final existing = jsonDecode(existingRaw);
          if (existing is List) {
            for (final item in existing) {
              if (item is! Map) continue;
              final m = Map<String, dynamic>.from(item);
              final id = (m['id'] as String?)?.trim().toUpperCase();
              if (id != null && id.isNotEmpty) byId[id] = m;
            }
          }
        } catch (_) {}
      }
    }
    for (final item in incomingRaw) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final id = (m['id'] as String?)?.trim().toUpperCase();
      if (id != null && id.isNotEmpty) byId[id] = m;
    }
    await sp.setString(_syntheticBenchmarksKey, jsonEncode(byId.values.toList()));
  }

  static Future<void> _writeTypedDisplayValue(
    SharedPreferences sp,
    String key,
    dynamic value,
  ) async {
    if (_displayDoubleKeys.contains(key) && value is num) {
      await sp.setDouble(key, value.toDouble());
    } else if (_displayIntKeys.contains(key) && value is num) {
      await sp.setInt(key, value.toInt());
    } else if (_displayBoolKeys.contains(key) && value is bool) {
      await sp.setBool(key, value);
    } else if (value is bool) {
      await sp.setBool(key, value);
    } else if (value is int) {
      await sp.setInt(key, value);
    } else if (value is double) {
      await sp.setDouble(key, value);
    } else if (value is String) {
      await sp.setString(key, value);
    } else if (value is List) {
      await sp.setStringList(
        key,
        [for (final v in value) if (v is String) v],
      );
    }
  }
}
