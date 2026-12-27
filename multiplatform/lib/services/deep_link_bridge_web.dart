import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../navigation/deep_link.dart';

Future<DeepLinkTarget?> getInitialDeepLink() async {
  try {
    final uri = Uri.tryParse(web.window.location.href);
    if (uri == null) return null;
    final parsed = parseDeepLinkUri(uri);
    return parsed.isEmpty ? null : parsed;
  } catch (_) {
    return null;
  }
}

void listenDeepLinks(void Function(DeepLinkTarget target) onLink) {
  web.window.addEventListener(
    'hashchange',
    ((web.Event _) {
      final uri = Uri.tryParse(web.window.location.href);
      if (uri == null) return;
      final parsed = parseDeepLinkUri(uri);
      if (!parsed.isEmpty) onLink(parsed);
    }).toJS,
  );
}

void syncActiveToolUrl(String toolId) {
  try {
    final nextHash = toolId == 'launcher' ? '#/' : '#/$toolId';
    if (web.window.location.hash == nextHash) return;
    web.window.history.replaceState(null, '', nextHash);
  } catch (_) {}
}
