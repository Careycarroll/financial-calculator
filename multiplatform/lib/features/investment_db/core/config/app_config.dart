/// Application-wide configuration constants and build-time environment flags.
abstract final class AppConfig {
  /// Descriptive User-Agent required by SEC EDGAR fair-access guidelines
  /// (`AppName email@domain.com`).
  static const String secUserAgent =
      'CompanyResearch research@careycarroll.com';

  /// Optional CORS proxy prefix for Web builds, passed via
  /// `--dart-define=CORS_PROXY_URL=https://your-proxy.example/?url=`.
  static const String corsProxyUrl = String.fromEnvironment('CORS_PROXY_URL');

  /// Fallback public CORS proxies used on Web when [corsProxyUrl] is unset.
  static const List<String> defaultWebCorsProxies = [
    'https://corsproxy.io/?url=',
    'https://api.allorigins.win/raw?url=',
  ];

  /// Default timeout for network requests.
  static const Duration requestTimeout = Duration(seconds: 15);
}
