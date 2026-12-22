/// Pure-Dart helpers for cleaning feed HTML snippets and canonicalizing URLs.
abstract final class TextSanitizer {
  static final RegExp _htmlTagRegex = RegExp(r'<[^>]*>', multiLine: true);
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _numericEntityRegex = RegExp(r'&#(x[0-9A-Fa-f]+|\d+);');

  static const Map<String, String> _namedEntities = {
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
    '&nbsp;': ' ',
    '&ndash;': '–',
    '&mdash;': '—',
    '&rsquo;': '’',
    '&lsquo;': '‘',
    '&rdquo;': '”',
    '&ldquo;': '“',
  };

  static const Set<String> _trackingParams = {
    'fbclid',
    'gclid',
    'guccounter',
    'guce_referrer',
    'guce_referrer_sig',
    'mc_cid',
    'mc_eid',
    'oc',
    'ref',
  };

  /// Removes HTML tags, decodes common entities, and collapses whitespace.
  static String stripHtml(String input) {
    if (input.isEmpty) return '';

    var text = input.replaceAll(_htmlTagRegex, ' ');
    _namedEntities.forEach((entity, replacement) {
      text = text.replaceAll(entity, replacement);
    });

    text = text.replaceAllMapped(_numericEntityRegex, (match) {
      final raw = match.group(1)!;
      final codePoint = raw.startsWith('x') || raw.startsWith('X')
          ? int.tryParse(raw.substring(1), radix: 16)
          : int.tryParse(raw);
      if (codePoint == null || codePoint <= 0 || codePoint > 0x10FFFF) {
        return match.group(0)!;
      }
      return String.fromCharCode(codePoint);
    });

    return text.replaceAll(_whitespaceRegex, ' ').trim();
  }

  /// Canonicalizes [rawUrl] by stripping tracking query parameters and
  /// normalizing scheme, host casing, and trailing slashes.
  static String normalizeUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme) return trimmed;

    final filteredQuery = <String, List<String>>{};
    uri.queryParametersAll.forEach((key, values) {
      final lower = key.toLowerCase();
      if (lower.startsWith('utm_') || _trackingParams.contains(lower)) {
        return;
      }
      filteredQuery[key] = values;
    });

    var path = uri.path;
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    final normalized = Uri(
      scheme: uri.scheme.toLowerCase(),
      userInfo: uri.userInfo,
      host: uri.host.toLowerCase(),
      port: uri.hasPort ? uri.port : null,
      path: path,
      queryParameters: filteredQuery.isEmpty ? null : filteredQuery,
    );

    return normalized.toString();
  }
}
