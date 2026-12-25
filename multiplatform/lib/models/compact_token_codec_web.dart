import 'dart:convert';

/// Encodes UTF-8 JSON into a Base64url token (`j1:`) on web targets
/// where `dart:io` `zlib` is unavailable.
String encodeCompactTokenPayload(String canonicalJson) {
  return 'j1:${base64UrlEncode(utf8.encode(canonicalJson)).replaceAll('=', '')}';
}

/// Decodes a `j1:` plain Base64url compact token on web targets.
String decodeCompactTokenPayload(String token) {
  final trimmed = token.trim();
  if (trimmed.startsWith('j1:')) {
    final encoded = _padBase64Url(trimmed.substring(3));
    return utf8.decode(base64Url.decode(encoded));
  }
  if (trimmed.startsWith('z1:')) {
    throw const FormatException(
      'Zlib-compressed compact tokens ("z1:") are not supported on web.',
    );
  }
  throw const FormatException(
    'Invalid compact token prefix (expected "z1:" or "j1:").',
  );
}

String _padBase64Url(String raw) {
  final rem = raw.length % 4;
  return rem == 0 ? raw : raw + ('=' * (4 - rem));
}
