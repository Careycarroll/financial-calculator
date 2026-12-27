import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/portfolio_backtest_engine.dart';
import '../engine/synthetic_benchmark_engine.dart';
import 'diagnostics_log.dart';

/// Persistent store for user-defined [SyntheticBenchmarkSpec] recipes (#280).
class SyntheticBenchmarkStore extends ChangeNotifier {
  static const _storageKey = 'fc_synthetic_benchmarks_v1';

  SyntheticBenchmarkStore._internal();
  static final SyntheticBenchmarkStore instance =
      SyntheticBenchmarkStore._internal();

  /// Creates an isolated instance for unit tests.
  factory SyntheticBenchmarkStore.forTest() =>
      SyntheticBenchmarkStore._internal();

  List<SyntheticBenchmarkSpec> _specs = [];
  bool _loaded = false;
  int _skippedCorruptCount = 0;
  String? _lastPersistError;

  List<SyntheticBenchmarkSpec> get specs => List.unmodifiable(_specs);
  bool get isLoaded => _loaded;
  int get skippedCorruptCount => _skippedCorruptCount;
  String? get lastPersistError => _lastPersistError;

  static List<SyntheticBenchmarkSpec> starterSpecs() => [
        SyntheticBenchmarkSpec.riskFreePlusSpread(
          id: 'SYNTH_RF_PLUS_4',
          name: 'Risk-Free + 4.0%',
          spreadAnnual: 0.04,
        ),
        SyntheticBenchmarkSpec.equalWeightExTickers(
          id: 'SYNTH_EW_EX_MAG7',
          name: 'Equal-Weight ex-Mag7 (Quarterly)',
          universeTickers: const [],
          excludedTickers: kMag7Tickers,
          rebalance: RebalanceFrequency.quarterly,
          missingHistoryPolicy: MissingHistoryPolicy.dynamicAvailable,
        ),
      ];

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await reload();
  }

  Future<void> reload() async {
    _skippedCorruptCount = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.trim().isEmpty) {
        _specs = starterSpecs();
        await _persist(prefs);
      } else {
        _specs = _decodeListFaultIsolated(raw);
      }
      _lastPersistError = null;
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'SyntheticBenchmarkStore',
        'SharedPreferences unavailable; using in-memory defaults',
        e,
      );
      if (_specs.isEmpty) {
        _specs = starterSpecs();
      }
    }
    _loaded = true;
    notifyListeners();
  }

  List<SyntheticBenchmarkSpec> _decodeListFaultIsolated(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      _skippedCorruptCount = 1;
      DiagnosticsLog.reportRecoverable(
        'SyntheticBenchmarkStore',
        'Expected JSON array in $_storageKey',
        const FormatException('Top-level payload is not a list'),
        isError: false,
      );
      return starterSpecs();
    }
    final out = <SyntheticBenchmarkSpec>[];
    for (int i = 0; i < decoded.length; i++) {
      final entry = decoded[i];
      try {
        if (entry is! Map) {
          throw const FormatException('Entry is not a JSON object');
        }
        out.add(
          SyntheticBenchmarkSpec.fromJson(Map<String, dynamic>.from(entry)),
        );
      } catch (e) {
        _skippedCorruptCount++;
        DiagnosticsLog.reportRecoverable(
          'SyntheticBenchmarkStore',
          'Skipped corrupt benchmark entry #$i',
          e,
          isError: false,
        );
      }
    }
    return out;
  }

  Future<void> saveSpec(SyntheticBenchmarkSpec spec) async {
    await ensureLoaded();
    final cleanId = spec.id.trim().toUpperCase();
    final normalized = SyntheticBenchmarkSpec(
      id: cleanId.isEmpty
          ? 'SYNTH_${DateTime.now().microsecondsSinceEpoch}'
          : cleanId,
      name: spec.name.trim().isEmpty ? cleanId : spec.name.trim(),
      kind: spec.kind,
      weights: spec.weights,
      tickers: spec.tickers,
      excludedTickers: spec.excludedTickers,
      weightingScheme: spec.weightingScheme,
      missingHistoryPolicy: spec.missingHistoryPolicy,
      rebalance: spec.rebalance,
      rebalanceCostBps: spec.rebalanceCostBps,
      annualFeeBps: spec.annualFeeBps,
      spreadAnnual: spec.spreadAnnual,
      spreadCompounding: spec.spreadCompounding,
      lagMonths: spec.lagMonths,
      childSpecs: spec.childSpecs,
    );

    final idx = _specs.indexWhere((s) => s.id == normalized.id);
    if (idx >= 0) {
      _specs[idx] = normalized;
    } else {
      _specs.insert(0, normalized);
    }
    await _persistCurrent();
    notifyListeners();
  }

  Future<void> deleteSpec(String id) async {
    await ensureLoaded();
    final cleanId = id.trim().toUpperCase();
    _specs.removeWhere((s) => s.id == cleanId);
    await _persistCurrent();
    notifyListeners();
  }

  String exportJson() =>
      const JsonEncoder.withIndent('  ').convert([
        for (final s in _specs) s.toJson(),
      ]);

  Future<int> importJson(String raw, {bool replaceExisting = false}) async {
    await ensureLoaded();
    final parsed = _decodeListFaultIsolated(raw);
    if (replaceExisting) {
      _specs = List<SyntheticBenchmarkSpec>.from(parsed);
    } else {
      for (final spec in parsed) {
        final idx = _specs.indexWhere((s) => s.id == spec.id);
        if (idx >= 0) {
          _specs[idx] = spec;
        } else {
          _specs.insert(0, spec);
        }
      }
    }
    await _persistCurrent();
    notifyListeners();
    return parsed.length;
  }

  Future<void> _persistCurrent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await _persist(prefs);
      _lastPersistError = null;
    } catch (e) {
      _lastPersistError = e.toString();
      DiagnosticsLog.reportRecoverable(
        'SyntheticBenchmarkStore',
        'Failed persisting synthetic benchmarks',
        e,
      );
    }
  }

  Future<void> _persist(SharedPreferences prefs) async {
    final encoded = jsonEncode([for (final s in _specs) s.toJson()]);
    final ok = await prefs.setString(_storageKey, encoded);
    if (!ok) {
      _lastPersistError = 'SharedPreferences.setString returned false.';
      DiagnosticsLog.reportRecoverable(
        'SyntheticBenchmarkStore',
        'setString returned false for $_storageKey',
        StateError(_lastPersistError!),
      );
    }
  }
}
