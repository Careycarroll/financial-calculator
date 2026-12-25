import 'dart:convert';
import 'dart:io';

/// Encodes UTF-8 JSON into a compact zlib-compressed Base64url token (`z1:`).
String encodeCompactTokenPayload(String canonicalJson) {
  final compressed = zlib.encode(utf8.encode(canonicalJson));
  return 'z1:${base64UrlEncode(compressed).replaceAll('=', '')}';
}

/// Decodes a compact token (`z1:` zlib-compressed or `j1:` plain Base64url).
String decodeCompactTokenPayload(String token) {
  final trimmed = token.trim();
  if (trimmed.startsWith('z1:')) {
    final encoded = _padBase64Url(trimmed.substring(3));
    final compressed = base64Url.decode(encoded);
    return utf8.decode(zlib.decode(compressed));
  }
  if (trimmed.startsWith('j1:')) {
    final encoded = _padBase64Url(trimmed.substring(3));
    return utf8.decode(base64Url.decode(encoded));
  }
  throw const FormatException(
    'Invalid compact token prefix (expected "z1:" or "j1:").',
  );
}

String _padBase64Url(String raw) {
  final rem = raw.length % 4;
  return rem == 0 ? raw : raw + ('=' * (4 - rem));
}
