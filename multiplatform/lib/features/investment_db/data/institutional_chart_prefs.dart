import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/diagnostics_log.dart';

enum InstitutionalPriceMode {
  line('Line'),
  candlestick('Candles'),
  ohlc('OHLC');

  final String label;
  const InstitutionalPriceMode(this.label);
}

/// Persisted display preferences for the expanded institutional chart view.
class InstitutionalChartPrefs {
  static const _storageKey = 'fc_markets_inst_chart_prefs_v1';

  final InstitutionalPriceMode priceMode;
  final bool logScale;
  final bool showVolume;
  final bool showSma50;
  final bool showSma200;
  final bool showEma20;
  final bool showBollinger;
  final bool show52WeekLines;
  final bool showHypothesisMarkers;
  final bool showFomcMarkers;
  final bool showSpikeMarkers;
  final bool showVolDrawdownMarkers;
  final bool showEarningsMarkers;
  final bool showRsiPane;
  final bool showDrawdownPane;
  final bool showRelStrengthPane;
  final bool rebaseAsPercent;
  final String? benchmarkTicker;

  const InstitutionalChartPrefs({
    this.priceMode = InstitutionalPriceMode.candlestick,
    this.logScale = false,
    this.showVolume = true,
    this.showSma50 = true,
    this.showSma200 = true,
    this.showEma20 = false,
    this.showBollinger = false,
    this.show52WeekLines = true,
    this.showHypothesisMarkers = true,
    this.showFomcMarkers = false,
    this.showSpikeMarkers = false,
    this.showVolDrawdownMarkers = false,
    this.showEarningsMarkers = false,
    this.showRsiPane = true,
    this.showDrawdownPane = true,
    this.showRelStrengthPane = true,
    this.rebaseAsPercent = true,
    this.benchmarkTicker,
  });

  InstitutionalChartPrefs copyWith({
    InstitutionalPriceMode? priceMode,
    bool? logScale,
    bool? showVolume,
    bool? showSma50,
    bool? showSma200,
    bool? showEma20,
    bool? showBollinger,
    bool? show52WeekLines,
    bool? showHypothesisMarkers,
    bool? showFomcMarkers,
    bool? showSpikeMarkers,
    bool? showVolDrawdownMarkers,
    bool? showEarningsMarkers,
    bool? showRsiPane,
    bool? showDrawdownPane,
    bool? showRelStrengthPane,
    bool? rebaseAsPercent,
    String? benchmarkTicker,
    bool clearBenchmark = false,
  }) {
    return InstitutionalChartPrefs(
      priceMode: priceMode ?? this.priceMode,
      logScale: logScale ?? this.logScale,
      showVolume: showVolume ?? this.showVolume,
      showSma50: showSma50 ?? this.showSma50,
      showSma200: showSma200 ?? this.showSma200,
      showEma20: showEma20 ?? this.showEma20,
      showBollinger: showBollinger ?? this.showBollinger,
      show52WeekLines: show52WeekLines ?? this.show52WeekLines,
      showHypothesisMarkers:
          showHypothesisMarkers ?? this.showHypothesisMarkers,
      showFomcMarkers: showFomcMarkers ?? this.showFomcMarkers,
      showSpikeMarkers: showSpikeMarkers ?? this.showSpikeMarkers,
      showVolDrawdownMarkers:
          showVolDrawdownMarkers ?? this.showVolDrawdownMarkers,
      showEarningsMarkers: showEarningsMarkers ?? this.showEarningsMarkers,
      showRsiPane: showRsiPane ?? this.showRsiPane,
      showDrawdownPane: showDrawdownPane ?? this.showDrawdownPane,
      showRelStrengthPane: showRelStrengthPane ?? this.showRelStrengthPane,
      rebaseAsPercent: rebaseAsPercent ?? this.rebaseAsPercent,
      benchmarkTicker:
          clearBenchmark ? null : (benchmarkTicker ?? this.benchmarkTicker),
    );
  }

  Map<String, dynamic> toJson() => {
    'priceMode': priceMode.name,
    'logScale': logScale,
    'showVolume': showVolume,
    'showSma50': showSma50,
    'showSma200': showSma200,
    'showEma20': showEma20,
    'showBollinger': showBollinger,
    'show52WeekLines': show52WeekLines,
    'showHypothesisMarkers': showHypothesisMarkers,
    'showFomcMarkers': showFomcMarkers,
    'showSpikeMarkers': showSpikeMarkers,
    'showVolDrawdownMarkers': showVolDrawdownMarkers,
    'showEarningsMarkers': showEarningsMarkers,
    'showRsiPane': showRsiPane,
    'showDrawdownPane': showDrawdownPane,
    'showRelStrengthPane': showRelStrengthPane,
    'rebaseAsPercent': rebaseAsPercent,
    'benchmarkTicker': benchmarkTicker,
  };

  static InstitutionalChartPrefs fromJson(Map<String, dynamic> j) {
    final modeName = j['priceMode'] as String?;
    final mode = InstitutionalPriceMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => InstitutionalPriceMode.candlestick,
    );
    return InstitutionalChartPrefs(
      priceMode: mode,
      logScale: (j['logScale'] as bool?) ?? false,
      showVolume: (j['showVolume'] as bool?) ?? true,
      showSma50: (j['showSma50'] as bool?) ?? true,
      showSma200: (j['showSma200'] as bool?) ?? true,
      showEma20: (j['showEma20'] as bool?) ?? false,
      showBollinger: (j['showBollinger'] as bool?) ?? false,
      show52WeekLines: (j['show52WeekLines'] as bool?) ?? true,
      showHypothesisMarkers: (j['showHypothesisMarkers'] as bool?) ?? true,
      showFomcMarkers: (j['showFomcMarkers'] as bool?) ?? false,
      showSpikeMarkers: (j['showSpikeMarkers'] as bool?) ?? false,
      showVolDrawdownMarkers: (j['showVolDrawdownMarkers'] as bool?) ?? false,
      showEarningsMarkers: (j['showEarningsMarkers'] as bool?) ?? false,
      showRsiPane: (j['showRsiPane'] as bool?) ?? true,
      showDrawdownPane: (j['showDrawdownPane'] as bool?) ?? true,
      showRelStrengthPane: (j['showRelStrengthPane'] as bool?) ?? true,
      rebaseAsPercent: (j['rebaseAsPercent'] as bool?) ?? true,
      benchmarkTicker: j['benchmarkTicker'] as String?,
    );
  }

  static Future<InstitutionalChartPrefs> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return const InstitutionalChartPrefs();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return fromJson(decoded);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ChartPrefs',
        'Failed to load institutional chart prefs',
        e,
      );
    }
    return const InstitutionalChartPrefs();
  }

  static Future<void> save(InstitutionalChartPrefs value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(value.toJson()));
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'ChartPrefs',
        'Failed to save institutional chart prefs',
        e,
      );
    }
  }
}
