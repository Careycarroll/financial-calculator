import 'dart:io';

import 'package:flutter/services.dart';

import '../navigation/deep_link.dart';

const MethodChannel _channel =
    MethodChannel('com.example.financialCalculator/deep_link');

Future<DeepLinkTarget?> getInitialDeepLink() async {
  if (!Platform.isMacOS) return null;
  try {
    final raw = await _channel.invokeMethod<String>('getInitialLink');
    if (raw == null || raw.trim().isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return null;
    final parsed = parseDeepLinkUri(uri);
    return parsed.isEmpty ? null : parsed;
  } catch (_) {
    return null;
  }
}

void listenDeepLinks(void Function(DeepLinkTarget target) onLink) {
  if (!Platform.isMacOS) return;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'onDeepLink' && call.arguments is String) {
      final raw = (call.arguments as String).trim();
      final uri = Uri.tryParse(raw);
      if (uri == null) return;
      final parsed = parseDeepLinkUri(uri);
      if (!parsed.isEmpty) onLink(parsed);
    }
  });
}

void syncActiveToolUrl(String toolId) {}
