import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// Lightweight HTTP response returned by [AppHttpClient].
class HttpResponse {
  const HttpResponse({
    required this.statusCode,
    required this.body,
    this.headers = const {},
  });

  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

/// Exception thrown when an HTTP GET fails or returns a non-2xx status code.
class HttpFetchException implements Exception {
  const HttpFetchException({
    required this.message,
    required this.uri,
    this.statusCode,
    this.isCorsLikely = false,
  });

  final String message;
  final Uri uri;
  final int? statusCode;
  final bool isCorsLikely;

  @override
  String toString() =>
      'HttpFetchException(statusCode: $statusCode, isCorsLikely: $isCorsLikely, uri: $uri, message: $message)';
}

/// Platform-aware HTTP client abstraction (direct on native, proxy-capable on Web).
abstract interface class AppHttpClient {
  Future<HttpResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration? timeout,
  });

  void close();
}

/// Default [AppHttpClient] backed by `package:http`.
class DefaultAppHttpClient implements AppHttpClient {
  DefaultAppHttpClient({
    http.Client? client,
    bool? isWeb,
    String? corsProxyUrl,
    List<String>? webCorsProxies,
    Duration? defaultTimeout,
  }) : _client = client ?? http.Client(),
       _isWeb = isWeb ?? kIsWeb,
       _webProxies = _resolveProxyChain(
         customProxy: corsProxyUrl ?? AppConfig.corsProxyUrl,
         fallbackProxies: webCorsProxies ?? AppConfig.defaultWebCorsProxies,
       ),
       _defaultTimeout = defaultTimeout ?? AppConfig.requestTimeout;

  final http.Client _client;
  final bool _isWeb;
  final List<String> _webProxies;
  final Duration _defaultTimeout;

  static List<String> _resolveProxyChain({
    required String customProxy,
    required List<String> fallbackProxies,
  }) {
    final trimmed = customProxy.trim();
    if (trimmed.isNotEmpty) {
      return [trimmed];
    }
    return fallbackProxies
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
  }

  /// Resolves the target URI, routing through [proxyPrefix] on Web when set.
  Uri resolveRequestUri(Uri target, {String? proxyPrefix}) {
    if (!_isWeb) return target;
    final prefix =
        (proxyPrefix ?? (_webProxies.isNotEmpty ? _webProxies.first : ''))
            .trim();
    if (prefix.isEmpty) return target;
    return Uri.parse('$prefix${Uri.encodeComponent(target.toString())}');
  }

  /// Strips browser-forbidden headers (such as `User-Agent`) on Web requests.
  Map<String, String> resolveHeaders(Map<String, String>? headers) {
    if (headers == null || headers.isEmpty) return const {};
    if (!_isWeb) return headers;

    return Map.fromEntries(
      headers.entries.where((e) => e.key.toLowerCase() != 'user-agent'),
    );
  }

  @override
  Future<HttpResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    final effectiveHeaders = resolveHeaders(headers);
    final effectiveTimeout = timeout ?? _defaultTimeout;

    if (!_isWeb || _webProxies.isEmpty) {
      return _executeGet(
        originalUri: uri,
        effectiveUri: uri,
        headers: effectiveHeaders,
        timeout: effectiveTimeout,
        hasProxy: false,
      );
    }

    HttpFetchException? lastError;
    for (final proxy in _webProxies) {
      final proxiedUri = resolveRequestUri(uri, proxyPrefix: proxy);
      try {
        return await _executeGet(
          originalUri: uri,
          effectiveUri: proxiedUri,
          headers: effectiveHeaders,
          timeout: effectiveTimeout,
          hasProxy: true,
        );
      } on HttpFetchException catch (error) {
        lastError = error;
      }
    }

    throw lastError!;
  }

  Future<HttpResponse> _executeGet({
    required Uri originalUri,
    required Uri effectiveUri,
    required Map<String, String> headers,
    required Duration timeout,
    required bool hasProxy,
  }) async {
    try {
      final response = await _client
          .get(effectiveUri, headers: headers)
          .timeout(timeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpFetchException(
          message: 'HTTP ${response.statusCode} while fetching $originalUri',
          uri: originalUri,
          statusCode: response.statusCode,
        );
      }

      return HttpResponse(
        statusCode: response.statusCode,
        body: response.body,
        headers: response.headers,
      );
    } on HttpFetchException {
      rethrow;
    } on http.ClientException catch (error) {
      final corsLikely = _isWeb && !hasProxy;
      throw HttpFetchException(
        message: corsLikely
            ? 'Network request blocked by browser CORS policy. Configure CORS_PROXY_URL for Web.'
            : 'Network error: ${error.message}',
        uri: originalUri,
        isCorsLikely: corsLikely,
      );
    } catch (error) {
      throw HttpFetchException(
        message: 'Request failed: $error',
        uri: originalUri,
      );
    }
  }

  @override
  void close() {
    _client.close();
  }
}
