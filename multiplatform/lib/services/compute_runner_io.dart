import 'dart:isolate';

/// Runs a pure-Dart synchronous calculation [task] on a background isolate on
/// native platforms (`macos`, `android`, CLI) so heavy simulations and
/// sensitivity sweeps never block UI frames (#285).
Future<R> runOffMainThread<R>(R Function() task) => Isolate.run(task);

/// Runs [task] in a background isolate only when [shouldOffload] is `true`,
/// keeping sub-millisecond closed-form calculations synchronous to avoid
/// isolate spawn overhead.
Future<R> runMaybeOffMainThread<R>(
  R Function() task, {
  required bool shouldOffload,
}) async {
  if (!shouldOffload) return task();
  return Isolate.run(task);
}
