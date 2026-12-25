import 'dart:io';

/// Returns current process resident memory (RSS) in megabytes, or null if
/// unavailable on this platform.
double? currentRssMb() => ProcessInfo.currentRss / (1024 * 1024);
