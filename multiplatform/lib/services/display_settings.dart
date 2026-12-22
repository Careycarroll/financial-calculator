import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persistent display & readability settings (font scale + night contrast).
class DisplaySettings extends ChangeNotifier {
  static const _scaleKey = 'fc_display_text_scale_v1';
  static const _contrastKey = 'fc_display_high_contrast_v1';

  DisplaySettings._internal();
  static final DisplaySettings instance = DisplaySettings._internal();

  double _textScale = 1.0;
  bool _highContrast = false;
  bool _loaded = false;

  double get textScale => _textScale;
  bool get highContrast => _highContrast;
  bool get isNightComfort => _textScale >= 1.15 && _highContrast;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedScale = prefs.getDouble(_scaleKey);
      final savedContrast = prefs.getBool(_contrastKey);
      if (savedScale != null) {
        _textScale = savedScale.clamp(0.9, 1.5);
      }
      if (savedContrast != null) {
        _highContrast = savedContrast;
      }
      notifyListeners();
    } catch (_) {
      // Ignore storage errors in headless/test environments.
    }
  }

  Future<void> setTextScale(double scale) async {
    final next = scale.clamp(0.9, 1.5);
    if ((next - _textScale).abs() < 0.001) return;
    _textScale = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_scaleKey, _textScale);
    } catch (_) {}
  }

  Future<void> setHighContrast(bool enabled) async {
    if (enabled == _highContrast) return;
    _highContrast = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_contrastKey, _highContrast);
    } catch (_) {}
  }

  Future<void> applyNightComfort() async {
    _textScale = 1.25;
    _highContrast = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_scaleKey, _textScale);
      await prefs.setBool(_contrastKey, _highContrast);
    } catch (_) {}
  }

  Future<void> resetToDayDefault() async {
    _textScale = 1.0;
    _highContrast = false;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_scaleKey, _textScale);
      await prefs.setBool(_contrastKey, _highContrast);
    } catch (_) {}
  }
}
