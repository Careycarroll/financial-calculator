import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../engine/factor_engine.dart';

FactorDataset? _cachedDataset;

/// Flutter asset loader for the bundled `assets/data/factor_data.json` dataset.
/// Kept separate from `engine/factor_engine.dart` so all calculation engines
/// remain pure Dart and runnable from headless CLI / MCP servers (#231).
Future<FactorDataset> loadFactorDatasetFromAssets() async {
  if (_cachedDataset != null) return _cachedDataset!;
  final raw = await rootBundle.loadString('assets/data/factor_data.json');
  _cachedDataset = FactorDataset.fromJson(
    jsonDecode(raw) as Map<String, dynamic>,
  );
  return _cachedDataset!;
}
