import 'package:flutter/foundation.dart';

class DiagnosticEntry {
  final DateTime timestamp;
  final String source;
  final String message;
  final bool isError;

  const DiagnosticEntry({
    required this.timestamp,
    required this.source,
    required this.message,
    this.isError = false,
  });
}

class DiagnosticsLog extends ChangeNotifier {
  DiagnosticsLog._internal();
  static final DiagnosticsLog instance = DiagnosticsLog._internal();

  final List<DiagnosticEntry> _entries = [];
  static const int _maxEntries = 100;

  List<DiagnosticEntry> get entries => List.unmodifiable(_entries);
  bool get hasErrors => _entries.any((e) => e.isError);

  void log(String source, String message, {bool isError = false}) {
    _entries.insert(
      0,
      DiagnosticEntry(
        timestamp: DateTime.now(),
        source: source,
        message: message,
        isError: isError,
      ),
    );
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
    if (kDebugMode) {
      debugPrint('[$source] ${isError ? 'ERROR: ' : ''}$message');
    }
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }
}
