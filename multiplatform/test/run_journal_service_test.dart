import 'dart:convert';

import 'package:financial_calculator/models/tool_io_envelope.dart';
import 'package:financial_calculator/services/diagnostics_log.dart';
import 'package:financial_calculator/services/run_journal_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ToolIoEnvelope _sampleEnv(String idSuffix, {Map<String, dynamic>? outputs}) {
  return ToolIoEnvelope.now(
    tool: 'monte_carlo',
    seed: 42,
    asOfDate: '2025-12',
    provenance: const {
      'sources': ['yahoo_chart_v8'],
      'asOfDate': '2025-12',
    },
    warnings: const [
      ToolWarning(
        code: ToolWarningCodes.asOfCutoffApplied,
        message: 'Trimmed to 2025-12.',
      ),
    ],
    inputs: {'initialBalance': 100000, 'tag': idSuffix},
    outputs: outputs ?? {'medianEndBalance': 250000.0},
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RunJournalService.instance.resetForTesting();
    DiagnosticsLog.instance.clear();
  });

  test('migrates v1 entries to v2 z1: storage preserving provenance and warnings (#286)', () async {
    final env = _sampleEnv('legacy');
    final legacyEntry = RunJournalEntry(
      runId: env.runId!,
      envelope: env,
      note: 'Legacy thesis note',
      pinned: true,
      savedAt: '2026-01-01T00:00:00.000Z',
    );
    SharedPreferences.setMockInitialValues({
      'fc_run_journal_entries_v1': jsonEncode([legacyEntry.toJson()]),
    });

    final journal = RunJournalService.instance;
    await journal.ensureLoaded();

    expect(journal.entries, hasLength(1));
    expect(journal.entries.first.note, 'Legacy thesis note');
    expect(journal.entries.first.envelope.outputs?['medianEndBalance'], 250000.0);
    expect(journal.entries.first.envelope.provenance?['sources'], ['yahoo_chart_v8']);
    expect(
      journal.entries.first.envelope.warnings.first.code,
      ToolWarningCodes.asOfCutoffApplied,
    );
    expect(journal.estimatedBytes, greaterThan(0));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('fc_run_journal_entries_v1'), isFalse);
    final rawV2 = prefs.getString('fc_run_journal_entries_v2');
    expect(rawV2, isNotNull);
    final listV2 = jsonDecode(rawV2!) as List<dynamic>;
    expect((listV2.first as Map)['token'].toString(), startsWith('z1:'));

    // Reload from v2 cleanly.
    journal.resetForTesting();
    await journal.ensureLoaded();
    expect(journal.entries, hasLength(1));
    expect(journal.entries.first.envelope.provenance?['asOfDate'], '2025-12');
    expect(journal.entries.first.envelope.warnings, hasLength(1));
  });

  test('fault-isolated decode skips corrupt entries without wiping valid runs (#286)', () async {
    final valid = _sampleEnv('good');
    final validEntry = RunJournalEntry(
      runId: valid.runId!,
      envelope: valid,
      note: 'Keep me',
      pinned: true,
      savedAt: '2026-01-02T00:00:00.000Z',
    );
    SharedPreferences.setMockInitialValues({
      'fc_run_journal_entries_v2': jsonEncode([
        {'runId': 'bad', 'token': 'z1:NOT_VALID_ZLIB'},
        validEntry.toStorageJson(),
      ]),
    });

    final journal = RunJournalService.instance;
    await journal.ensureLoaded();

    expect(journal.entries, hasLength(1));
    expect(journal.entries.first.note, 'Keep me');
    expect(journal.skippedCorruptCount, 1);
    expect(DiagnosticsLog.instance.hasErrors, isTrue);

    journal.dismissCorruptWarning();
    expect(journal.skippedCorruptCount, 0);
  });

  test('surfaces write failure via lastPersistError and DiagnosticsLog (#286)', () async {
    final journal = RunJournalService.instance;
    await journal.ensureLoaded();
    journal.stringWriterOverride = (_, _) async => false;

    await journal.pinRun(_sampleEnv('overflow'), note: 'Should warn');

    expect(journal.lastPersistError, isNotNull);
    expect(journal.lastPersistError, contains('Storage rejected'));
    expect(DiagnosticsLog.instance.hasErrors, isTrue);

    journal.stringWriterOverride = (_, _) async => throw StateError('QuotaExceededError');
    await journal.pinRun(_sampleEnv('quota'), note: 'Throws');
    expect(journal.lastPersistError, contains('QuotaExceededError'));

    journal.clearLastPersistError();
    expect(journal.lastPersistError, isNull);
  });

  test('DiagnosticsLog.reportRecoverable downgrades MissingPluginException to info (#306)', () {
    DiagnosticsLog.instance.clear();
    DiagnosticsLog.reportRecoverable(
      'DisplaySettings',
      'load',
      Exception('MissingPluginException(No implementation found)'),
    );
    expect(DiagnosticsLog.instance.hasErrors, isFalse);
    expect(DiagnosticsLog.instance.entries.first.tag, DiagnosticTag.info);

    DiagnosticsLog.reportRecoverable(
      'DisplaySettings',
      'decode',
      const FormatException('bad json'),
    );
    expect(DiagnosticsLog.instance.hasErrors, isTrue);
    expect(DiagnosticsLog.instance.entries.first.tag, DiagnosticTag.error);
  });
}
