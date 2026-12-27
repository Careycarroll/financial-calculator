import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

enum DiagnosticTag { info, warn, error, perf }

class DiagnosticEntry {
  final DateTime timestamp;
  final String source;
  final String message;
  final DiagnosticTag tag;
  final bool isError;

  const DiagnosticEntry({
    required this.timestamp,
    required this.source,
    required this.message,
    this.tag = DiagnosticTag.info,
    this.isError = false,
  });

  String get formattedLine {
    final ts =
        '${timestamp.hour.toString().padLeft(2, '0')}:'
        '${timestamp.minute.toString().padLeft(2, '0')}:'
        '${timestamp.second.toString().padLeft(2, '0')}.'
        '${timestamp.millisecond.toString().padLeft(3, '0')}';
    final tagLabel = tag.name.toUpperCase();
    return source.toUpperCase() == tagLabel
        ? '$ts [$tagLabel] $message'
        : '$ts [$tagLabel] [$source] $message';
  }
}

class DiagnosticsLog extends ChangeNotifier {
  DiagnosticsLog._internal();
  static final DiagnosticsLog instance = DiagnosticsLog._internal();

  final List<DiagnosticEntry> _entries = [];
  static const int _maxEntries = 500;

  /// When false (default), logs stay inside the in-app Dev Inspector instead
  /// of spamming the terminal stdout.
  bool mirrorToConsole = false;

  /// Newest-first view (kept for backward compatibility with existing callers).
  List<DiagnosticEntry> get entries =>
      List.unmodifiable(_entries.reversed);

  /// Chronological oldest-to-newest view for terminal-style streaming.
  List<DiagnosticEntry> get chronological => List.unmodifiable(_entries);

  bool get hasErrors =>
      _entries.any((e) => e.isError || e.tag == DiagnosticTag.error);

  /// Records a recoverable persistence, decode, or I/O error without throwing.
  ///
  /// Headless test missing-plugin exceptions are downgraded to [DiagnosticTag.info]
  /// so real storage/corruption failures remain high-signal in Dev Inspector.
  static void reportRecoverable(
    String source,
    String operation,
    Object error, {
    bool isError = true,
  }) {
    final msg = error.toString();
    final isMissingPlugin =
        msg.contains('MissingPluginException') || error is UnimplementedError;
    final tag = isMissingPlugin
        ? DiagnosticTag.info
        : (isError ? DiagnosticTag.error : DiagnosticTag.warn);
    instance.log(
      source,
      '$operation: $msg',
      tag: tag,
      isError: !isMissingPlugin && isError,
    );
  }

  void log(
    String source,
    String message, {
    bool isError = false,
    DiagnosticTag? tag,
  }) {
    final resolvedTag =
        tag ?? (isError ? DiagnosticTag.error : DiagnosticTag.info);
    final entry = DiagnosticEntry(
      timestamp: DateTime.now(),
      source: source,
      message: message,
      tag: resolvedTag,
      isError: isError || resolvedTag == DiagnosticTag.error,
    );
    _entries.add(entry);
    if (_entries.length > _maxEntries) {
      _entries.removeRange(0, _entries.length - _maxEntries);
    }
    if (kDebugMode && mirrorToConsole) {
      debugPrint(entry.formattedLine);
    }
    _notifySafely();
  }

  bool _notifyScheduled = false;

  void _notifySafely() {
    SchedulerPhase? phase;
    try {
      phase = SchedulerBinding.instance.schedulerPhase;
    } catch (_) {
      // Headless unit test without Flutter bindings initialized.
      notifyListeners();
      return;
    }
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      if (_notifyScheduled) return;
      _notifyScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _notifyScheduled = false;
        notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }
}
