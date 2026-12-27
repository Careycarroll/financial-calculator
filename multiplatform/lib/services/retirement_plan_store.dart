import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'diagnostics_log.dart';

/// Persistent local workspace storage for Retirement Guided Flow inputs.
class RetirementPlanStore extends ChangeNotifier {
  static const _prefsKey = 'fc_retirement_guided_v1';

  RetirementPlanStore._internal();
  static final RetirementPlanStore instance = RetirementPlanStore._internal();

  bool _loaded = false;

  int step = 0;
  int currentAge = 34;
  int retirementAge = 62;
  int lifeExpectancy = 92;
  double annualIncome = 135000;
  double annualExpenses = 72000;
  double swrPct = 4.0;
  double inflationPct = 2.5;

  double currentSavings = 180000;
  double monthlyContribution = 2500;
  double nominalReturnPct = 8.0;
  double annualVolPct = 13.0;
  double taxDragPct = 10.0;
  bool fatTails = false;

  double ssAnnual = 30000;
  int ssStartAge = 67;
  double tipsFloorAnnual = 0;
  int tipsFloorYears = 0;
  double healthcareShock = 10000;
  double guardrailBandPct = 20.0;

  Future<void> reload() async {
    step = 0;
    currentAge = 34;
    retirementAge = 62;
    lifeExpectancy = 92;
    annualIncome = 135000;
    annualExpenses = 72000;
    swrPct = 4.0;
    inflationPct = 2.5;
    currentSavings = 180000;
    monthlyContribution = 2500;
    nominalReturnPct = 8.0;
    annualVolPct = 13.0;
    taxDragPct = 10.0;
    fatTails = false;
    ssAnnual = 30000;
    ssStartAge = 67;
    tipsFloorAnnual = 0;
    tipsFloorYears = 0;
    healthcareShock = 10000;
    guardrailBandPct = 20.0;
    _loaded = false;
    await ensureLoaded();
    notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        step = (m['step'] as num?)?.toInt().clamp(0, 3) ?? step;
        currentAge = (m['currentAge'] as num?)?.toInt() ?? currentAge;
        retirementAge = (m['retirementAge'] as num?)?.toInt() ?? retirementAge;
        lifeExpectancy = (m['lifeExpectancy'] as num?)?.toInt() ?? lifeExpectancy;
        annualIncome = (m['annualIncome'] as num?)?.toDouble() ?? annualIncome;
        annualExpenses = (m['annualExpenses'] as num?)?.toDouble() ?? annualExpenses;
        swrPct = (m['swrPct'] as num?)?.toDouble() ?? swrPct;
        inflationPct = (m['inflationPct'] as num?)?.toDouble() ?? inflationPct;
        currentSavings = (m['currentSavings'] as num?)?.toDouble() ?? currentSavings;
        monthlyContribution =
            (m['monthlyContribution'] as num?)?.toDouble() ?? monthlyContribution;
        nominalReturnPct =
            (m['nominalReturnPct'] as num?)?.toDouble() ?? nominalReturnPct;
        annualVolPct = (m['annualVolPct'] as num?)?.toDouble() ?? annualVolPct;
        taxDragPct = (m['taxDragPct'] as num?)?.toDouble() ?? taxDragPct;
        fatTails = (m['fatTails'] as bool?) ?? fatTails;
        ssAnnual = (m['ssAnnual'] as num?)?.toDouble() ?? ssAnnual;
        ssStartAge = (m['ssStartAge'] as num?)?.toInt() ?? ssStartAge;
        tipsFloorAnnual =
            (m['tipsFloorAnnual'] as num?)?.toDouble() ?? tipsFloorAnnual;
        tipsFloorYears =
            (m['tipsFloorYears'] as num?)?.toInt() ?? tipsFloorYears;
        healthcareShock =
            (m['healthcareShock'] as num?)?.toDouble() ?? healthcareShock;
        guardrailBandPct =
            (m['guardrailBandPct'] as num?)?.toDouble() ?? guardrailBandPct;
        notifyListeners();
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'RetirementPlan',
        'Failed to load saved retirement plan',
        e,
      );
    }
  }

  Future<void> save() async {
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'step': step,
          'currentAge': currentAge,
          'retirementAge': retirementAge,
          'lifeExpectancy': lifeExpectancy,
          'annualIncome': annualIncome,
          'annualExpenses': annualExpenses,
          'swrPct': swrPct,
          'inflationPct': inflationPct,
          'currentSavings': currentSavings,
          'monthlyContribution': monthlyContribution,
          'nominalReturnPct': nominalReturnPct,
          'annualVolPct': annualVolPct,
          'taxDragPct': taxDragPct,
          'fatTails': fatTails,
          'ssAnnual': ssAnnual,
          'ssStartAge': ssStartAge,
          'tipsFloorAnnual': tipsFloorAnnual,
          'tipsFloorYears': tipsFloorYears,
          'healthcareShock': healthcareShock,
          'guardrailBandPct': guardrailBandPct,
        }),
      );
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'RetirementPlan',
        'Failed to save retirement plan',
        e,
      );
    }
  }

  Future<void> resetToDefaults() async {
    step = 0;
    currentAge = 34;
    retirementAge = 62;
    lifeExpectancy = 92;
    annualIncome = 135000;
    annualExpenses = 72000;
    swrPct = 4.0;
    inflationPct = 2.5;
    currentSavings = 180000;
    monthlyContribution = 2500;
    nominalReturnPct = 8.0;
    annualVolPct = 13.0;
    taxDragPct = 10.0;
    fatTails = false;
    ssAnnual = 30000;
    ssStartAge = 67;
    tipsFloorAnnual = 0;
    tipsFloorYears = 0;
    healthcareShock = 10000;
    guardrailBandPct = 20.0;
    await save();
  }
}
