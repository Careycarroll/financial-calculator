class FredGuideEntry {
  final String meaning;
  final String impact;
  const FredGuideEntry({required this.meaning, required this.impact});
}

const Map<String, FredGuideEntry> fredGuide = {
  'DFII10': FredGuideEntry(
    meaning: '10-year inflation-adjusted (real) Treasury yield.',
    impact: 'Higher real yields pressure equity valuations and strengthen USD. Falling real yields are a tailwind for stocks and gold (GLDM).',
  ),
  'DGS2': FredGuideEntry(
    meaning: '2-year Treasury yield, tracking expected Fed policy over the next 24 months.',
    impact: 'Rapid spikes (+25 bps/21D) signal tighter policy and hurt risk assets. Falling DGS2 eases financial conditions.',
  ),
  'DGS10': FredGuideEntry(
    meaning: 'Nominal 10-year Treasury benchmark yield (real yield + expected inflation).',
    impact: 'Drives mortgage rates, corporate borrowing costs, and equity-bond correlation.',
  ),
  'T10Y2Y': FredGuideEntry(
    meaning: '10-year minus 2-year Treasury yield spread (yield curve slope).',
    impact: 'Inversion (< 0) warns of tight policy. Bull-steepening from negative toward positive often signals Fed easing.',
  ),
  'FEDFUNDS': FredGuideEntry(
    meaning: 'Effective Federal Funds Rate — the overnight interest rate set by Fed policy.',
    impact: 'Sets the baseline yield for cash/T-bill sleeves like SGOV and BIL.',
  ),
  'RRPONTSYD': FredGuideEntry(
    meaning: 'Overnight Reverse Repo facility balance (excess cash parked at the Fed).',
    impact: 'Draining ON RRP adds liquidity to markets. Once near zero, further QT pulls from bank reserves.',
  ),
  'WTREGEN': FredGuideEntry(
    meaning: 'Treasury General Account (U.S. government checking account at the Fed).',
    impact: 'Rising TGA drains market liquidity; falling TGA injects liquidity into markets.',
  ),
  'T10YIE': FredGuideEntry(
    meaning: '10-year market-implied breakeven inflation rate (DGS10 minus DFII10).',
    impact: 'Rising breakevens favor real assets, energy (XLE), copper (COPX), and managed futures (DBMF).',
  ),
  'T5YIFR': FredGuideEntry(
    meaning: '5-year, 5-year forward inflation expectation.',
    impact: 'Shows whether long-run inflation expectations remain anchored (~2.0%–2.5%).',
  ),
  'CPIAUCSL': FredGuideEntry(
    meaning: 'Headline Consumer Price Index (monthly level including food & energy).',
    impact: 'Hotter trends keep yields elevated; cooling trends support equity multiple expansion.',
  ),
  'PCEPILFE': FredGuideEntry(
    meaning: 'Core PCE Price Index (ex-food & energy) — the Fed preferred inflation gauge.',
    impact: 'Directly shapes Fed policy direction. Sustained deceleration gives room to ease.',
  ),
  'ICSA': FredGuideEntry(
    meaning: 'Weekly Initial Jobless Claims — real-time measure of new layoffs.',
    impact: 'Low/falling claims support risk-on exposure. Sustained spikes signal labor weakening.',
  ),
  'UNRATE': FredGuideEntry(
    meaning: 'U.S. headline unemployment rate (monthly).',
    impact: 'Rapid upward moves historically align with recessionary drawdowns and credit widening.',
  ),
  'SAHMREALTIME': FredGuideEntry(
    meaning: 'Real-time Sahm Rule Recession Indicator (unemployment rise vs. 12M low).',
    impact: 'Readings >= 0.50 mark recession onset (>= 0.30 is an early warning in v5.1).',
  ),
  'MANEMP': FredGuideEntry(
    meaning: 'All Employees in Manufacturing (monthly payroll count; replaces CES3000000001).',
    impact: 'Cyclical barometer for industrial demand and capex (XLI, COPX).',
  ),
  'INDPRO': FredGuideEntry(
    meaning: 'Industrial Production Index (monthly real output of mfg, mining, utilities).',
    impact: 'Broad growth gauge supporting cyclicals and energy during expansion.',
  ),
  'BAMLH0A0HYM2': FredGuideEntry(
    meaning: 'ICE BofA U.S. High Yield Option-Adjusted Spread over Treasuries.',
    impact: 'Below 300 bps = calm credit. Rapid widening (+60 bps/21D or > 400 bps) is a stress trigger.',
  ),
  'DTWEXBGS': FredGuideEntry(
    meaning: 'Nominal Broad U.S. Dollar Index (trade-weighted USD).',
    impact: 'A surging USD pressures commodities, gold (GLDM), and unhedged international ETFs (EFA).',
  ),
  'M2SL': FredGuideEntry(
    meaning: 'M2 Money Supply (cash, checking, savings, retail money market funds).',
    impact: 'Expanding M2 supports asset appreciation; contracting M2 creates liquidity drag.',
  ),
  'WALCL': FredGuideEntry(
    meaning: 'Federal Reserve Total Assets (balance sheet size).',
    impact: 'Expanding (QE) injects liquidity; shrinking (QT) gradually removes liquidity.',
  ),
  'NFCI': FredGuideEntry(
    meaning: 'Chicago Fed National Financial Conditions Index.',
    impact: 'Below 0 = looser-than-average conditions (bullish). Above 0 and rising = tightening stress.',
  ),
  // --- Expanded Macro Indicators ---
  'HOUST': FredGuideEntry(
    meaning: 'New Privately-Owned Housing Units Started (monthly, annualized).',
    impact: 'Leading cyclical indicator for construction, lumber, homebuilders, and broader credit demand.',
  ),
  'PERMIT': FredGuideEntry(
    meaning: 'New Private Housing Units Authorized by Building Permits.',
    impact: 'Leads housing starts by 1–2 months; turns down well before most recessions.',
  ),
  'CSUSHPINSA': FredGuideEntry(
    meaning: 'S&P CoreLogic Case-Shiller U.S. National Home Price Index.',
    impact: 'Tracks household wealth effect and shelter inflation lag entering CPI.',
  ),
  'MORTGAGE30US': FredGuideEntry(
    meaning: '30-Year Fixed Rate Mortgage Average in the United States.',
    impact: 'Directly impacts housing affordability, refinancing activity, and consumer disposable income.',
  ),
  'UMCSENT': FredGuideEntry(
    meaning: 'University of Michigan Consumer Sentiment Index.',
    impact: 'Tracks household confidence and spending appetite; extreme lows often mark contrarian setups.',
  ),
  'RSAFS': FredGuideEntry(
    meaning: 'Advance Retail Sales: Retail Trade and Food Services.',
    impact: 'Monthly pulse on U.S. consumer spending (~70% of GDP).',
  ),
  'PCE': FredGuideEntry(
    meaning: 'Personal Consumption Expenditures (total monthly consumer spending).',
    impact: 'Broader spending gauge than retail sales, including services.',
  ),
  'PAYEMS': FredGuideEntry(
    meaning: 'All Employees, Total Nonfarm Payrolls (headline monthly jobs report).',
    impact: 'Primary labor market health gauge; sharp slowdowns shift Fed policy toward cuts.',
  ),
  'CIVPART': FredGuideEntry(
    meaning: 'Labor Force Participation Rate (working-age population employed or seeking work).',
    impact: 'Shows labor supply slack and long-run growth potential.',
  ),
  'CES0500000003': FredGuideEntry(
    meaning: 'Average Hourly Earnings of All Employees, Total Private.',
    impact: 'Key wage-inflation pressure gauge watched closely by the Fed.',
  ),
  'GDPC1': FredGuideEntry(
    meaning: 'Real Gross Domestic Product (quarterly, inflation-adjusted).',
    impact: 'Headline measure of total U.S. economic output and expansion/contraction cycles.',
  ),
  'T10Y3M': FredGuideEntry(
    meaning: '10-Year minus 3-Month Treasury yield spread.',
    impact: 'The Fed’s preferred recession-probability yield curve spread.',
  ),
  'SOFR': FredGuideEntry(
    meaning: 'Secured Overnight Financing Rate (benchmark overnight Treasury repo rate).',
    impact: 'Core plumbing rate for short-term institutional funding and liquidity stress.',
  ),
  'STLFSI4': FredGuideEntry(
    meaning: 'St. Louis Fed Financial Stress Index (weekly).',
    impact: 'Above 0 indicates above-average financial market stress across rates, credit, and equities.',
  ),
};
