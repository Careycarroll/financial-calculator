/// Supported live research feed providers.
enum FeedSource {
  googleNews('Google News'),
  yahooFinance('Yahoo Finance'),
  pressReleases('Press Releases'),
  seekingAlpha('Seeking Alpha'),
  economist('The Economist'),
  secEdgar('SEC EDGAR');

  const FeedSource(this.label);

  final String label;
}
