export 'compute_runner_web.dart'
    if (dart.library.io) 'compute_runner_io.dart';

/// Monotonic ticket gate preventing stale async compute completions from
/// overwriting newer slider/input edits (#285).
class LatestRequestToken {
  int _current = 0;

  /// Issues a fresh ticket and invalidates all earlier tickets.
  int next() => ++_current;

  /// Returns `true` only if [ticket] is still the latest issued request.
  bool isLatest(int ticket) => ticket == _current;

  /// Cancels any currently in-flight ticket without issuing a new one.
  void invalidate() => _current++;
}
