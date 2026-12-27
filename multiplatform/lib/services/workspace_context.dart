import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/series_provenance.dart';
import 'diagnostics_log.dart';
import 'ticker_universe_store.dart';

enum DateWindowPreset {
  max('Max', null),
  y10('10Y', 120),
  y5('5Y', 60),
  y3('3Y', 36);

  final String label;
  final int? months;
  const DateWindowPreset(this.label, this.months);
}

class GuidedWorkflowStep {
  final String toolId;
  final String label;
  final String why;

  const GuidedWorkflowStep({
    required this.toolId,
    required this.label,
    required this.why,
  });
}

class GuidedWorkflow {
  final String id;
  final String title;
  final String summary;
  final List<GuidedWorkflowStep> steps;

  const GuidedWorkflow({
    required this.id,
    required this.title,
    required this.summary,
    required this.steps,
  });
}

const guidedWorkflows = [
  GuidedWorkflow(
    id: 'evaluate-fund',
    title: 'Evaluate a Fund / ETF',
    summary: 'Screen candidates, check CAPM alpha/beta, verify factor tilts, and check correlation.',
    steps: [
      GuidedWorkflowStep(
        toolId: 'factor-lab',
        label: '1. Factor Lab',
        why: 'Verify size, value, profitability, and momentum exposures.',
      ),
      GuidedWorkflowStep(
        toolId: 'capm-sml',
        label: '2. CAPM / SML',
        why: 'Compare excess return vs. market beta against your benchmark.',
      ),
      GuidedWorkflowStep(
        toolId: 'asset-correlation',
        label: '3. Correlation',
        why: 'Confirm diversification benefit against existing holdings.',
      ),
    ],
  ),
  GuidedWorkflow(
    id: 'build-portfolio',
    title: 'Build & Stress-Test a Portfolio',
    summary: 'Optimize weights, inspect historical drawdowns, and simulate future outcomes.',
    steps: [
      GuidedWorkflowStep(
        toolId: 'efficient-frontier',
        label: '1. Efficient Frontier',
        why: 'Find optimal risk-adjusted weights for your basket.',
      ),
      GuidedWorkflowStep(
        toolId: 'portfolio-backtest',
        label: '2. Backtest',
        why: 'Inspect historical growth, CAGR, and worst drawdowns.',
      ),
      GuidedWorkflowStep(
        toolId: 'monte-carlo',
        label: '3. Monte Carlo',
        why: 'Stress-test retirement/withdrawal probabilities.',
      ),
    ],
  ),
  GuidedWorkflow(
    id: 'plan-retirement',
    title: 'Plan & Stress-Test Retirement',
    summary: 'Walk through goals, accumulation, Social Security bridge, and drawdown guardrails.',
    steps: [
      GuidedWorkflowStep(
        toolId: 'retirement-guided',
        label: '1. Retirement Guide',
        why: 'Set age, spending, savings, Social Security, and review your readiness verdict.',
      ),
      GuidedWorkflowStep(
        toolId: 'retirement-fire',
        label: '2. FIRE & Drawdown',
        why: 'Inspect 5-year compounding schedules and guardrail sensitivity.',
      ),
      GuidedWorkflowStep(
        toolId: 'monte-carlo',
        label: '3. Monte Carlo',
        why: 'Test portfolio glide paths and custom asset allocations.',
      ),
    ],
  ),
];

/// Persistent global workspace holding shared assumptions across all studios.
class WorkspaceContext extends ChangeNotifier {
  static const _prefsKey = 'fc_workspace_v1';

  WorkspaceContext._internal();
  static final WorkspaceContext instance = WorkspaceContext._internal();

  List<String> _activeTickers = ['IJS', 'IWN', 'RZV', 'VBR'];
  Map<String, double> _weightsPct = {'IJS': 25, 'IWN': 25, 'RZV': 25, 'VBR': 25};
  String _focusTicker = 'IJS';
  String _benchmarkTicker = 'VOO';
  double _riskFreeRateAnnual = 0.03;
  DateWindowPreset _dateWindow = DateWindowPreset.max;
  String? _asOfDate;
  bool _alertsDigestEnabled = false;
  DateTime? _alertsDigestSnoozedUntil;
  bool _loaded = false;

  GuidedWorkflow? _activeWorkflow;
  int _workflowStepIndex = 0;
  String? _pendingToolId;
  String? _basePortfolioId;

  List<String> get activeTickers => List.unmodifiable(_activeTickers);
  String? get basePortfolioId => _basePortfolioId;
  Map<String, double> get weightsPct => Map.unmodifiable(_weightsPct);
  String get focusTicker => _focusTicker;
  String get benchmarkTicker => _benchmarkTicker;
  double get riskFreeRateAnnual => _riskFreeRateAnnual;
  DateWindowPreset get dateWindow => _dateWindow;
  /// Optional point-in-time cutoff (`YYYY-MM` or `YYYY-MM-DD`). Null = live.
  String? get asOfDate => _asOfDate;
  /// Normalized `YYYY-MM` cutoff for monthly return engines, or null = live.
  String? get asOfYm => normalizeAsOfYm(_asOfDate);
  bool get alertsDigestEnabled => _alertsDigestEnabled;
  DateTime? get alertsDigestSnoozedUntil => _alertsDigestSnoozedUntil;
  bool isAlertsDigestSnoozed({DateTime? now}) {
    final until = _alertsDigestSnoozedUntil;
    if (until == null) return false;
    return (now ?? DateTime.now().toUtc()).isBefore(until);
  }
  bool isAlertsDigestVisible({DateTime? now}) =>
      _alertsDigestEnabled && !isAlertsDigestSnoozed(now: now);
  GuidedWorkflow? get activeWorkflow => _activeWorkflow;
  int get workflowStepIndex => _workflowStepIndex;

  Future<void> reload() async {
    _loaded = false;
    await ensureLoaded();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList('${_prefsKey}_tickers');
      _activeTickers =
          (raw != null && raw.isNotEmpty) ? raw : ['IJS', 'IWN', 'RZV', 'VBR'];
      final rawWeights = prefs.getString('${_prefsKey}_weights');
      if (rawWeights != null && rawWeights.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawWeights) as Map<String, dynamic>;
          _weightsPct = {
            for (final e in decoded.entries)
              e.key: (e.value as num).toDouble(),
          };
        } catch (e) {
          DiagnosticsLog.reportRecoverable(
            'Workspace',
            'Failed to decode saved weights',
            e,
          );
        }
      } else {
        _weightsPct = {'IJS': 25, 'IWN': 25, 'RZV': 25, 'VBR': 25};
      }
      _basePortfolioId = prefs.getString('${_prefsKey}_base_pf_id');
      _focusTicker = prefs.getString('${_prefsKey}_focus') ?? _activeTickers.first;
      _benchmarkTicker = prefs.getString('${_prefsKey}_bench') ?? 'VOO';
      _riskFreeRateAnnual = prefs.getDouble('${_prefsKey}_rf') ?? 0.03;
      final winName = prefs.getString('${_prefsKey}_win');
      _dateWindow = winName != null
          ? DateWindowPreset.values.firstWhere(
              (w) => w.name == winName,
              orElse: () => DateWindowPreset.max,
            )
          : DateWindowPreset.max;
      final savedAsOf = prefs.getString('${_prefsKey}_as_of');
      _asOfDate = (savedAsOf != null && savedAsOf.trim().isNotEmpty)
          ? savedAsOf.trim()
          : null;
      _alertsDigestEnabled = prefs.getBool('${_prefsKey}_alerts_enabled') ?? false;
      final rawSnooze = prefs.getString('${_prefsKey}_alerts_snoozed_until');
      _alertsDigestSnoozedUntil =
          (rawSnooze != null && rawSnooze.trim().isNotEmpty)
              ? DateTime.tryParse(rawSnooze.trim())
              : null;
      notifyListeners();
      // Auto-restore local ticker folder & resolve active base tickers
      await TickerUniverseStore.instance.ensureRestoredAndResolve(_activeTickers);
      notifyListeners();
    } catch (e) {
      DiagnosticsLog.instance.log('Workspace', 'Using in-memory defaults: $e');
    }
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('${_prefsKey}_tickers', _activeTickers);
      await prefs.setString('${_prefsKey}_weights', jsonEncode(_weightsPct));
      if (_basePortfolioId != null) {
        await prefs.setString('${_prefsKey}_base_pf_id', _basePortfolioId!);
      } else {
        await prefs.remove('${_prefsKey}_base_pf_id');
      }
      await prefs.setString('${_prefsKey}_focus', _focusTicker);
      await prefs.setString('${_prefsKey}_bench', _benchmarkTicker);
      await prefs.setDouble('${_prefsKey}_rf', _riskFreeRateAnnual);
      await prefs.setString('${_prefsKey}_win', _dateWindow.name);
      if (_asOfDate != null && _asOfDate!.isNotEmpty) {
        await prefs.setString('${_prefsKey}_as_of', _asOfDate!);
      } else {
        await prefs.remove('${_prefsKey}_as_of');
      }
      await prefs.setBool('${_prefsKey}_alerts_enabled', _alertsDigestEnabled);
      if (_alertsDigestSnoozedUntil != null) {
        await prefs.setString(
          '${_prefsKey}_alerts_snoozed_until',
          _alertsDigestSnoozedUntil!.toUtc().toIso8601String(),
        );
      } else {
        await prefs.remove('${_prefsKey}_alerts_snoozed_until');
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'Workspace',
        'Failed to save workspace preferences',
        e,
      );
    }
  }

  void setActiveTickers(
    List<String> tickers, {
    String? focus,
    Map<String, double>? weightsPct,
    bool preserveBasePortfolio = false,
  }) {
    if (tickers.isEmpty) return;
    _activeTickers = List.from(tickers);
    final activeSet = _activeTickers.toSet();
    if (weightsPct != null) {
      _weightsPct = {
        for (final e in weightsPct.entries)
          if (activeSet.contains(e.key)) e.key: e.value,
      };
    } else {
      final eq = 100.0 / _activeTickers.length;
      _weightsPct = {for (final t in _activeTickers) t: eq};
    }
    if (!preserveBasePortfolio) {
      _basePortfolioId = null;
    }
    if (focus != null && _activeTickers.contains(focus)) {
      _focusTicker = focus;
    } else if (!_activeTickers.contains(_focusTicker)) {
      _focusTicker = _activeTickers.first;
    }
    _savePrefs();
    notifyListeners();
  }

  void setFocusTicker(String ticker) {
    if (!_activeTickers.contains(ticker)) {
      _activeTickers = [..._activeTickers, ticker];
    }
    _focusTicker = ticker;
    _savePrefs();
    notifyListeners();
  }

  void removeActiveTicker(String ticker) {
    if (_activeTickers.length <= 1) return;
    _activeTickers = _activeTickers.where((t) => t != ticker).toList();
    _weightsPct = Map<String, double>.from(_weightsPct)..remove(ticker);
    _basePortfolioId = null;
    if (_focusTicker == ticker) {
      _focusTicker = _activeTickers.first;
    }
    _savePrefs();
    notifyListeners();
  }

  void setBenchmarkTicker(String ticker) {
    final clean = ticker.trim().toUpperCase();
    if (clean.isEmpty) return;
    _benchmarkTicker = clean;
    _savePrefs();
    notifyListeners();
  }

  void setRiskFreeRateAnnual(double rate) {
    _riskFreeRateAnnual = rate.clamp(0.0, 0.15);
    _savePrefs();
    notifyListeners();
  }

  void setDateWindow(DateWindowPreset preset) {
    _dateWindow = preset;
    _savePrefs();
    notifyListeners();
  }

  /// Sets the global point-in-time cutoff (`YYYY-MM` or `YYYY-MM-DD`).
  /// Passing null or blank returns to live (unbounded) mode.
  void setAsOfDate(String? raw) {
    final cleaned = raw?.trim();
    if (cleaned == null || cleaned.isEmpty) {
      if (_asOfDate == null) return;
      _asOfDate = null;
    } else if (RegExp(r'^\d{4}-\d{2}(-\d{2})?$').hasMatch(cleaned)) {
      if (_asOfDate == cleaned) return;
      _asOfDate = cleaned;
    } else {
      return;
    }
    _savePrefs();
    notifyListeners();
  }

  void startWorkflow(GuidedWorkflow workflow, {int stepIndex = 0}) {
    _activeWorkflow = workflow;
    _workflowStepIndex = stepIndex.clamp(0, workflow.steps.length - 1);
    notifyListeners();
  }

  void setWorkflowStep(int stepIndex) {
    final wf = _activeWorkflow;
    if (wf == null) return;
    _workflowStepIndex = stepIndex.clamp(0, wf.steps.length - 1);
    notifyListeners();
  }

  void exitWorkflow() {
    _activeWorkflow = null;
    _workflowStepIndex = 0;
    notifyListeners();
  }

  String? consumePendingToolId() {
    final id = _pendingToolId;
    _pendingToolId = null;
    return id;
  }

  void requestOpenTool(String toolId) {
    _pendingToolId = toolId;
    notifyListeners();
  }

  void setBasePortfolioId(String? id) {
    _basePortfolioId = id;
    _savePrefs();
    notifyListeners();
  }

  void setAlertsDigestEnabled(bool enabled) {
    if (_alertsDigestEnabled == enabled) return;
    _alertsDigestEnabled = enabled;
    if (enabled) {
      _alertsDigestSnoozedUntil = null;
    }
    _savePrefs();
    notifyListeners();
  }

  void snoozeAlertsDigest(Duration duration, {DateTime? now}) {
    _alertsDigestSnoozedUntil = (now ?? DateTime.now().toUtc()).add(duration);
    _savePrefs();
    notifyListeners();
  }

  void clearAlertsDigestSnooze() {
    if (_alertsDigestSnoozedUntil == null) return;
    _alertsDigestSnoozedUntil = null;
    _savePrefs();
    notifyListeners();
  }

  void resetDefaults() {
    _activeTickers = ['IJS', 'IWN', 'RZV', 'VBR'];
    _weightsPct = {'IJS': 25, 'IWN': 25, 'RZV': 25, 'VBR': 25};
    _focusTicker = 'IJS';
    _benchmarkTicker = 'VOO';
    _riskFreeRateAnnual = 0.03;
    _dateWindow = DateWindowPreset.max;
    _asOfDate = null;
    _basePortfolioId = null;
    _alertsDigestEnabled = false;
    _alertsDigestSnoozedUntil = null;
    _savePrefs();
    notifyListeners();
  }
}
