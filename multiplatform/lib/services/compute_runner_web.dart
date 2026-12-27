/// Web fallback for [runOffMainThread]: yields back to the browser event loop
/// via `Future<void>.delayed(Duration.zero)` before invoking [task] (#285).
Future<R> runOffMainThread<R>(R Function() task) async {
  await Future<void>.delayed(Duration.zero);
  return task();
}

/// Runs [task] cooperatively after yielding when [shouldOffload] is `true`.
Future<R> runMaybeOffMainThread<R>(
  R Function() task, {
  required bool shouldOffload,
}) async {
  if (!shouldOffload) return task();
  await Future<void>.delayed(Duration.zero);
  return task();
}
