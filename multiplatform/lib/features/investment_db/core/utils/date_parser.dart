/// Parses feed timestamps across ISO 8601 and RFC 822 / RSS formats into UTC.
abstract final class DateParser {
  static const Map<String, int> _months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  static const Map<String, int> _tzOffsetsMinutes = {
    'gmt': 0,
    'utc': 0,
    'z': 0,
    'est': -5 * 60,
    'edt': -4 * 60,
    'cst': -6 * 60,
    'cdt': -5 * 60,
    'mst': -7 * 60,
    'mdt': -6 * 60,
    'pst': -8 * 60,
    'pdt': -7 * 60,
  };

  static final RegExp _rfc822Regex = RegExp(
    r'^(?:[A-Za-z]{3},\s*)?(\d{1,2})\s+([A-Za-z]{3})\s+(\d{2,4})\s+(\d{2}):(\d{2})(?::(\d{2}))?(?:\s+([+-]\d{4}|[A-Za-z]{1,4}))?$',
  );

  /// Attempts to parse [raw] as ISO 8601 or RFC 822, returning a UTC [DateTime].
  ///
  /// Returns `null` when [raw] is null, blank, or unrecognized.
  static DateTime? tryParse(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final iso = DateTime.tryParse(trimmed);
    if (iso != null) {
      return iso.toUtc();
    }

    return _tryParseRfc822(trimmed);
  }

  static DateTime? _tryParseRfc822(String input) {
    final match = _rfc822Regex.firstMatch(input);
    if (match == null) return null;

    final day = int.tryParse(match.group(1)!);
    final month = _months[match.group(2)!.toLowerCase()];
    var year = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final minute = int.tryParse(match.group(5)!);
    final second = match.group(6) != null ? int.tryParse(match.group(6)!) : 0;

    if (day == null ||
        month == null ||
        year == null ||
        hour == null ||
        minute == null ||
        second == null) {
      return null;
    }

    if (year < 100) {
      year += year >= 70 ? 1900 : 2000;
    }

    final offsetMinutes = _parseTzOffsetMinutes(match.group(7));
    if (offsetMinutes == null) return null;

    final utc = DateTime.utc(year, month, day, hour, minute, second);
    return utc.subtract(Duration(minutes: offsetMinutes));
  }

  static int? _parseTzOffsetMinutes(String? tz) {
    if (tz == null || tz.isEmpty) return 0;

    final named = _tzOffsetsMinutes[tz.toLowerCase()];
    if (named != null) return named;

    if ((tz.startsWith('+') || tz.startsWith('-')) && tz.length == 5) {
      final sign = tz.startsWith('-') ? -1 : 1;
      final hours = int.tryParse(tz.substring(1, 3));
      final mins = int.tryParse(tz.substring(3, 5));
      if (hours == null || mins == null) return null;
      return sign * (hours * 60 + mins);
    }

    return null;
  }
}
