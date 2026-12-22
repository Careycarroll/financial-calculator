/// Deterministic topic categories assigned to research feed items.
enum ResearchTag {
  secFiling('SEC Filing'),
  pressRelease('Press Release'),
  earnings('Earnings'),
  guidance('Guidance'),
  ma('M&A'),
  analyst('Analyst'),
  macro('Macro'),
  news('News');

  const ResearchTag(this.label);

  final String label;
}
