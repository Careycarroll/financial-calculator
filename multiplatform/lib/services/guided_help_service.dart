import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'diagnostics_log.dart';

/// Persists non-secret onboarding / guided-help state (`fc_guided_help_v1`),
/// including whether the Home `GettingStartedCard` is dismissed and explicit
/// milestones that cannot be inferred purely from empty/non-empty stores.
class GuidedHelpService extends ChangeNotifier {
  static const String prefsKey = 'fc_guided_help_v1';

  GuidedHelpService._internal();
  static final GuidedHelpService instance = GuidedHelpService._internal();

  bool _loaded = false;
  bool _dismissed = false;
  bool _objectiveBriefCopied = false;
  bool _portfolioReviewed = false;

  bool get dismissed => _dismissed;
  bool get objectiveBriefCopied => _objectiveBriefCopied;
  bool get portfolioReviewed => _portfolioReviewed;

  Future<void> reload() async {
    _loaded = false;
    _dismissed = false;
    _objectiveBriefCopied = false;
    _portfolioReviewed = false;
    await ensureLoaded();
    notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _dismissed = decoded['dismissed'] == true;
        _objectiveBriefCopied = decoded['objectiveBriefCopied'] == true;
        _portfolioReviewed = decoded['portfolioReviewed'] == true;
      }
      notifyListeners();
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'GuidedHelpService',
        'Reset malformed guided help state',
        e,
      );
    }
  }

  Future<void> setDismissed(bool value) async {
    if (_dismissed == value) return;
    _dismissed = value;
    notifyListeners();
    await _persist();
  }

  void markObjectiveBriefCopied() {
    if (_objectiveBriefCopied) return;
    _objectiveBriefCopied = true;
    notifyListeners();
    unawaited(_persist());
  }

  void markPortfolioReviewed() {
    if (_portfolioReviewed) return;
    _portfolioReviewed = true;
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        prefsKey,
        jsonEncode({
          'dismissed': _dismissed,
          'objectiveBriefCopied': _objectiveBriefCopied,
          'portfolioReviewed': _portfolioReviewed,
        }),
      );
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'GuidedHelpService',
        'Failed to save guided help state',
        e,
      );
    }
  }
}
