import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'diagnostics_log.dart';

class AppThemePreset {
  final String id;
  final String name;
  final String description;
  final Color bg;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color accent;
  final Color positive;
  final Color negative;

  const AppThemePreset({
    required this.id,
    required this.name,
    required this.description,
    required this.bg,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.accent,
    required this.positive,
    required this.negative,
  });

  static const midnightNavy = AppThemePreset(
    id: 'midnight_navy',
    name: 'Midnight Navy',
    description: 'Deep blue-slate terminal',
    bg: Color(0xFF090D16),
    surface: Color(0xFF0F172A),
    surfaceElevated: Color(0xFF1E293B),
    border: Color(0xFF26334D),
    accent: Color(0xFF38BDF8),
    positive: Color(0xFF34D399),
    negative: Color(0xFFF87171),
  );

  static const koyfinCharcoal = AppThemePreset(
    id: 'koyfin_charcoal',
    name: 'Koyfin Charcoal',
    description: 'Neutral charcoal surfaces',
    bg: Color(0xFF0D0E11),
    surface: Color(0xFF15171C),
    surfaceElevated: Color(0xFF1E2128),
    border: Color(0xFF262A34),
    accent: Color(0xFF4F9CF9),
    positive: Color(0xFF26C281),
    negative: Color(0xFFEF5350),
  );

  static const linearSlate = AppThemePreset(
    id: 'linear_slate',
    name: 'Linear Slate',
    description: 'Minimalist graphite & indigo',
    bg: Color(0xFF0B0C0E),
    surface: Color(0xFF141518),
    surfaceElevated: Color(0xFF1D1F24),
    border: Color(0xFF25272C),
    accent: Color(0xFF7C8CFF),
    positive: Color(0xFF34D399),
    negative: Color(0xFFF472B6),
  );

  static const emeraldQuant = AppThemePreset(
    id: 'emerald_quant',
    name: 'Emerald Quant',
    description: 'Dark pine & teal accents',
    bg: Color(0xFF0A0F0E),
    surface: Color(0xFF111A18),
    surfaceElevated: Color(0xFF192623),
    border: Color(0xFF1F2E2A),
    accent: Color(0xFF2DD4BF),
    positive: Color(0xFF4ADE80),
    negative: Color(0xFFFB7185),
  );

  static const amberTerminal = AppThemePreset(
    id: 'amber_terminal',
    name: 'Amber Terminal',
    description: 'Warm carbon & gold',
    bg: Color(0xFF0E0C09),
    surface: Color(0xFF171410),
    surfaceElevated: Color(0xFF221D17),
    border: Color(0xFF2C261E),
    accent: Color(0xFFF59E0B),
    positive: Color(0xFF34D399),
    negative: Color(0xFFF87171),
  );

  static const List<AppThemePreset> all = [
    midnightNavy,
    koyfinCharcoal,
    linearSlate,
    emeraldQuant,
    amberTerminal,
  ];

  static AppThemePreset byId(String? id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return midnightNavy;
  }
}

/// Persistent display, readability, and color pattern settings.
class DisplaySettings extends ChangeNotifier {
  static const _scaleKey = 'fc_display_text_scale_v1';
  static const _contrastKey = 'fc_display_high_contrast_v1';
  static const _presetKey = 'fc_display_theme_preset_v1';
  static const _accentKey = 'fc_display_custom_accent_v1';
  static const _gridColsKey = 'fc_display_grid_cols_v1';
  static const _gridRowKey = 'fc_display_grid_row_h_v1';

  DisplaySettings._internal();
  static final DisplaySettings instance = DisplaySettings._internal();

  double _textScale = 1.0;
  bool _highContrast = false;
  String _presetId = AppThemePreset.midnightNavy.id;
  int? _customAccentValue;
  int _gridColumns = 24;
  double _gridRowHeight = 28;
  bool _loaded = false;

  double get textScale => _textScale;
  bool get highContrast => _highContrast;
  AppThemePreset get preset => AppThemePreset.byId(_presetId);
  Color? get customAccent =>
      _customAccentValue != null ? Color(_customAccentValue!) : null;
  Color get effectiveAccent => customAccent ?? preset.accent;
  int get gridColumns => _gridColumns;
  double get gridRowHeight => _gridRowHeight;
  bool get isNightComfort => _textScale >= 1.15 && _highContrast;

  Future<void> reload() async {
    _loaded = false;
    await load();
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedScale = prefs.getDouble(_scaleKey);
      final savedContrast = prefs.getBool(_contrastKey);
      final savedPreset = prefs.getString(_presetKey);
      final savedAccent = prefs.getInt(_accentKey);
      _textScale = savedScale != null ? savedScale.clamp(0.9, 1.5) : 1.0;
      _highContrast = savedContrast ?? false;
      _presetId = savedPreset ?? AppThemePreset.midnightNavy.id;
      _customAccentValue = savedAccent;
      final savedCols = prefs.getInt(_gridColsKey);
      final savedRowH = prefs.getDouble(_gridRowKey);
      _gridColumns = savedCols != null ? savedCols.clamp(6, 48) : 24;
      _gridRowHeight = savedRowH != null ? savedRowH.clamp(16.0, 64.0) : 28.0;
      notifyListeners();
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to load display settings',
        e,
      );
    }
  }

  Future<void> setPreset(String presetId) async {
    if (presetId == _presetId && _customAccentValue == null) return;
    _presetId = presetId;
    _customAccentValue = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_presetKey, _presetId);
      await prefs.remove(_accentKey);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to save preset',
        e,
      );
    }
  }

  Future<void> setGridColumns(int cols) async {
    final next = cols.clamp(6, 48);
    if (next == _gridColumns) return;
    _gridColumns = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_gridColsKey, _gridColumns);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to save grid columns',
        e,
      );
    }
  }

  Future<void> setGridRowHeight(double rowH) async {
    final next = rowH.clamp(16.0, 64.0);
    if ((next - _gridRowHeight).abs() < 0.5) return;
    _gridRowHeight = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_gridRowKey, _gridRowHeight);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to save grid row height',
        e,
      );
    }
  }

  Future<void> setCustomAccent(Color? color) async {
    final val = color?.toARGB32();
    if (val == _customAccentValue) return;
    _customAccentValue = val;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (val == null) {
        await prefs.remove(_accentKey);
      } else {
        await prefs.setInt(_accentKey, val);
      }
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to save custom accent',
        e,
      );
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
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to save text scale',
        e,
      );
    }
  }

  Future<void> setHighContrast(bool enabled) async {
    if (enabled == _highContrast) return;
    _highContrast = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_contrastKey, _highContrast);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to save high contrast setting',
        e,
      );
    }
  }

  Future<void> applyNightComfort() async {
    _textScale = 1.25;
    _highContrast = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_scaleKey, _textScale);
      await prefs.setBool(_contrastKey, _highContrast);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to save night comfort preset',
        e,
      );
    }
  }

  Future<void> resetToDayDefault() async {
    _textScale = 1.0;
    _highContrast = false;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_scaleKey, _textScale);
      await prefs.setBool(_contrastKey, _highContrast);
    } catch (e) {
      DiagnosticsLog.reportRecoverable(
        'DisplaySettings',
        'Failed to save day default preset',
        e,
      );
    }
  }
}
