# Master Manual QA Checklist

All-in-one hands-on testing playbook covering **every closed or shipped GitHub issue** in `financial-calculator` (through P1 `#288`, P2 `#277`–`#285`/`#309`/`#314`–`#316`, P3 `#317`/`#318`/`#301`/`#287`/`#302`/`#291`–`#294`/`#310`, P4 `#300`/`#239`/`#299`/`#298`/`#244`/`#290`/`#240`/`#230`, BYOK AI `#319` + guardrails + native tool calling, UX `#320`/`#321`/`#324`, and Getting Started / External AI Brief / per-studio `ⓘ` info strip).
Check off items as you go. Every Flutter studio in `multiplatform/` is grouped by its left-rail domain so you can test top-to-bottom in one pass or pick a domain per session.

> **Legend**
>
> - **(UI)** — Has interactive screens you can click through directly in the app.
> - **(Engine-only)** — Pure calculation/validation module with no dedicated screen yet; verified via targeted `flutter test` commands in [Part D](#part-d-engine-only-validation--automation-issues).
> - **(Legacy ref)** — Originally built in the vanilla JS web app (`legacy/`); ported or superseded in `multiplatform/` (spot-check notes in [Part E](#part-e-legacy-web-root-legacy-archive-checks)).

---

## Before You Start

1. Pull latest `main` and **restart / rebuild** (don't rely on hot reload) so bundled Roboto / Roboto Mono fonts (`multiplatform/assets/fonts/`) and new assets load cleanly:
   ```bash
   cd multiplatform && flutter run -d macos
   ```

   *(To also verify `Dev Inspector` in release/profile mode, add `--dart-define=DEV_TOOLS=true`; it is enabled automatically in debug builds.)*
2. *(Optional)* Verify your local SQLite Market DB path under **Markets → DB Setup** so live ticker/macro views, **Auto-Pull Macro & News**, **Evaluate Due**, and thesis `snap_...` pinning have real data.
3. Keep the terminal open alongside the app to spot any layout overflows, assertion errors, or `[PERF]` warnings.

---

## Part A — App Shell, Settings & Reusable Studio Standards

Covers `#193`, `#194`, `#195`, `#204`, `#218`, `#220`, `#221`, `#227`, `#228`, `#229`, `#252`, `#261`, `#271`.

- [ ] **Startup screen (`#221`, `#295`, `5baf377`):** Launch the app and confirm no leftover temporary demo scaffolding appears, Home subtitle reads `"7-domain workspace — select any studio below or use the primary rail."`, and **Template Gallery** is hidden in release builds (visible only in debug or `--dart-define=DEV_TOOLS=true`).
- [ ] **No stale top-bar chrome (`#304`, `5baf377`):** Open a `StudioScaffold` studio (e.g., **Backtest** or **Factor Lab**) so `?` and `⋮` appear on the top toolstrip, then switch directly to a non-`StudioScaffold` view (**Markets → DB Setup**, **Research & 10-K**, or **Macro Calendar**). Confirm `?` and `⋮` disappear immediately, and reappear properly when switching back to the cached studio.
- [ ] **Domain navigation & hover pre-mount:** Click across left-rail domains (`Home`, `Markets`, `Factors`, `Portfolios`, `Simulation`, `Screener`, `Journal`). Confirm switching between recently visited studios feels instant and preserves state.
- [ ] **Controls collapse handle (`#193`, `#229`):** On any studio with a left controls panel, hover near the panel's right edge and click `<` to collapse; verify `>` appears flush to the left rail and clicking it restores the panel. Also confirm **Hide Controls** / **Show Controls** works inside the panel and in `⋮`.
- [ ] **Standardized 5-slot `⋮` menu (`#271`):** Open the `⋮` overflow menu on 2–3 studios (e.g., **Backtest**, **Factor Lab**, **Journal**). Confirm the exact 5-slot order:
  1. Hide/Show Controls
  2. JSON I/O (`ToolJsonIoButton`)
  3. Export (`ExportMenuButton`)
  4. Market DB (`TickerImportButton`)
  5. Portfolios (`PortfolioPickerButton`)
- [ ] **Dual-panel Ticker Picker (`#227`):** On any ticker studio (plus **Monte Carlo → Holdings** and **Journal → New Thesis**), click `manage_search`. Confirm Market DB + loaded/imported multi-select search appears on the left (stays open as you add multiple tickers) and saved portfolios appear on the right.
- [ ] **Portfolio Saver & persistence (`#194`, `#312`, `337b0b5`):** Save a custom portfolio with weights + benchmark, restart the app, and confirm it persists and loads cleanly via **Portfolios** in `⋮` or the Ticker Picker. Star a portfolio as base startup portfolio and confirm the star persists across restarts; then remove a ticker or load a different basket and confirm `_basePortfolioId` clears cleanly and stale removed-ticker weights do not linger in `SharedPreferences`.
- [ ] **Multi-format Export Engine (`#195`):** Open `⋮ → Export` on a chart/table studio (e.g., **Backtest** or **Optimizer**) and verify CSV, JSON, XLSX, PNG, and PDF exports complete cleanly without errors.
- [ ] **JSON I/O, compact replay tokens, AI Prompt & RunDiff preview (`#228`, `#261`, `#316`, `128b35e`):** Open `⋮ → JSON I/O → Export JSON`. Click **Token** (copies compressed `z1:`/`j1:` token), **Min**, **Memo**, and **JSON**. Switch to **Import JSON**, click **Copy AI Prompt** and confirm the clipboard includes the tool description, decimal/percent unit rules, active `AssumptionAuditor` flags, example inputs, and live envelope JSON. Paste a modified envelope or token, click **Preview Import**, confirm `RunDiff` deltas + audit flags display without mutating studio state, test **Back**, then click **Preview Import → Confirm & Apply**. Also test **Load Example** and confirm pasting the AI prompt template shows a clear guard error.
- [ ] **Global Point-in-Time `As-Of` cutoff & data provenance (`#243`, `7e1be44`):**
  - [ ] Click **`As-Of: Live`** in the top workspace bar; pick a preset (e.g., `2022-12`) or type `YYYY-MM` / `YYYY-MM-DD`, click **Apply**, and confirm the pill turns amber (`PIT: 2022-12`) and persists across app restarts.
  - [ ] Switch across 2–3 ticker studios (e.g., **Backtest**, **Factor Lab**, **Optimizer**, **Tactical**, **DCA**) and confirm observations strictly stop at `<= 2022-12` (no look-ahead leakage; cached studios recompute immediately).
  - [ ] Open `⋮ → JSON I/O → Export JSON` (and **Memo**) and confirm `asOfDate`, `provenance` (`sources`, `adjustmentTypes`, `hasAdjustmentFallback`, `series`), the **As-Of Cutoff** row, and the **Data Provenance** Markdown table appear. Confirm `AssumptionAuditor` flags `audit_revised_vintage_limitation` (and `audit_legacy_unverified_source` on pre-migration `'yfinance'` DB rows).
  - [ ] In **Backtest**, toggle **DRIP / Reinvest Dividends** off and confirm export marks effective adjustment as `syntheticUnadjusted`.
  - [ ] Click **`PIT: 2022-12` → Reset to Live** and confirm full history restores.
  - [ ] In **`⋮ → Market DB`** (CSV Mapper), verify the new **Adjustment** dropdown defaults to `Unknown`, allows selecting `Total Return (Div + Split)` / `Split-Adjusted Only` / `Price Only (Unadjusted)`, and resets back to `Unknown` after importing.
  - [ ] Confirm **Data & Auto-Import** / DB sync tags newly synced Yahoo bars as `source = 'yahoo_chart_v8'` with exact per-row `adj_fallback` (`0`/`1`), while legacy `'yfinance'` rows remain honestly flagged until re-synced.
  - [ ] **Partial-month return guard (`#305`, `86519b4`):** Set `As-Of` to a mid-month date (e.g., `2025-05-15` or today mid-month), run **Backtest** / **Factor Lab** via headless CLI (`dart run bin/financial_calc_cli.dart run factor_regression --db <path> --as-of 2025-05-15`), and confirm incomplete trailing months are dropped by default with `partial_month_dropped` warning & provenance note (and match UI loader `loadMarketDbTickerFromDb` identically).
- [ ] **Educational Studio Guides & hover explainers (`#223`):**
  - [ ] Open 3–4 studios across domains (e.g., **Optimizer**, **Backtest**, **Options & Stress Lab**, **Valuation**, **What-If Sandbox**, **Journal**) and click the compact **`?`** icon left of `⋮` in the top toolstrip.
  - [ ] Confirm the guide dialog opens cleanly (including at `1.35×` text scale) with **How to Read It**, **Key Metrics & Terms** (with formulas), **Common Pitfalls**, and **Copy Markdown**, while the 5-slot `⋮` menu stays unchanged.
  - [ ] Hover/tap newly added `InfoBubbleIcon` / `infoText` bubbles on **CAPM**, **PCA**, **Tactical**, **DCA**, **Econ & Cost**, **TVM & Loan**, **Valuation**, **Portfolio Drift**, **Retirement Guided**, **Sensitivity Heatmaps**, **What-If Sandbox**, and **Journal → Calibration**.
- [ ] **Data & Auto-Import setting (`#252`):** Open app Settings → **Data & Auto-Import**. Toggle auto-import settings, confirm startup sync runs non-blockingly with skip-recent behavior, and verify the UI stays responsive.
- [ ] **Display Settings:** Change font scale or grid column count / row height and confirm text remains readable without clipped buttons.
- [ ] **`ChartTypeSwitcher` across studios (`#220`, `31144bf`):** On charts across **Backtest**, **Optimizer**, **Factor Lab**, **PCA**, **Monte Carlo**, **Asset Analytics**, and **Manager Performance**, test switching modes via the compact top-right pill:
  - [ ] Time series (`MultiSeriesLineChart`, `RollingLoadingsChart`, `ResidualsTimeSeriesChart`): `Line`, `Area`, `Stepped Line`, `Column` (where offered) with accurate hover tooltips.
  - [ ] Comparison (`AnnualComparisonBarChart`, `FactorLoadingsChart`, `GroupedExposureChart`): `Grouped Bar`, `Diverging Bar` (legend switches to excess return `+` / `−`), `Dumbbell`, `Lollipop`, and `Radar` (shown only when `>= 3` factors/loadings).
  - [ ] Distribution & combo (`ReturnHistogramChart`, `ScreePlotChart`, `RollingAlphaR2Chart`): `Histogram + Curve` (Gaussian overlay), `Box & Whisker` (5-number summary hover), `Area + Line`, `Stacked Bar + Total`, and `Bar + Line`.
  - [ ] Confirm selections persist across app restarts on core studios with explicit `storageId`s and work in-memory on secondary charts.
- [ ] **`CustomizableDashboardGrid` rollout & resizing (`#218`, `abcff78`):** Open 3–4 newly gridded studios (e.g., **Backtest**, **Efficient Frontier**, **Black-Litterman**, **Monte Carlo**, **Fixed Income**, **Retirement / FIRE**):
  - [ ] Confirm **Customize Grid** toolbar appears on all 22 chart screens (31 unique `storageKey`s across tabs/modes), while Scorecards, BLUF banners, and mode `SegmentedButton`s stay pinned above the grid.
  - [ ] Drag/resize chart cards shorter and taller (including with `#220` `ChartTypeSwitcher` pills visible) and confirm all 14 chart widgets scale cleanly via `DashboardCardSizeScope` without clipping or dead space.
  - [ ] Confirm table and heatmap cards (`AnalyticsTableCard`, `CorrelationHeatmapGrid`, `SensitivityHeatmapCard`) auto-fit cleanly, and switching `SegmentedButton` tabs loads independent layouts.
- [ ] **`#243` / `#286` / `#282` Run Journal storage, Cross-Engine Sanity & warnings (`337b0b5`, `128b35e`):** Open **Journal → Runs & Diff**, confirm the storage-usage chip (e.g., `1.2 KB / 4 MB`) renders beside **Clear Unpinned**, existing `v1` pinned runs migrate transparently to `v2` (`z1:` compressed on macOS preserving `provenance`, `warnings`, `errors`, and `outputs`), and pinning a run shows a SnackBar error instead of falsely marking it pinned if storage rejects the write. Select two runs from different tools (e.g., **Backtest** vs **CAPM** or **Factor Lab**) and confirm the **Cross-Engine Sanity** pass/mismatch banner checks overlapping metrics (`annualReturn`, `volatility`, `sharpe`, `maxDrawdown`, `alpha`, `beta`).
- [ ] **Formula Inspector on flagship KPIs (`#283`, `9728530`):** On **Backtest**, **CAPM / SML**, **Factor Lab**, **Optimizer**, **Fixed Income**, **Monte Carlo**, and **Valuation**, tap the compact `fx` (**Show your work**) icon inside key `ScorecardMetric` cards and confirm `FormulaInspectorDialog` opens with exact formula and live runtime terms.
- [ ] **Heavy Monte Carlo isolate offload (`#285`, `9728530`):** In **Monte Carlo**, raise trials to `>= 2000` and drag sliders rapidly; confirm UI stays responsive with no freeze, stale runs are discarded, and **Sensitivity Heatmaps** keeps its fast `O(1)` closed-form lognormal shortcut.

---

## Part B — Studio-by-Studio Walkthrough (By Left-Rail Domain)

### 1. Home / Dev (`#193`, `#233`, `#246`, `#249`, `#250`, `#251`, `#267`)

#### Template Gallery (`#193`)

- [ ] Open **Home → Templates** and confirm all 4 reusable M3 studio page templates preview cleanly with no console errors.

#### Dev Inspector (`#267`, `#233`, `#246`, `#249`, `#250`, `#251`)

- [ ] Open **Home → Dev Inspector** (debug build or `--dart-define=DEV_TOOLS=true`).
- [ ] **Logs / Perf tab (`#306`, `337b0b5`):** Interact with a studio (e.g., Backtest or Optimizer), then return to Dev Inspector and confirm log filter chips (`ALL`, tag chips) and **Pause** / **Resume** work, timing rows (`Label`, `Count`, `Min (ms)`, `Avg (ms)`, `Max (ms)`) populate, and any recoverable storage/decode/network failures now surface via `DiagnosticsLog.reportRecoverable` (without spamming `ERROR` on headless `MissingPluginException`).
- [ ] **`Token / Audit` tab (`#233`, `#246`, `#261`):** Paste a `z1:`/`j1:` token or envelope JSON copied from any studio; verify it decodes, runs `AssumptionAuditor` flags, and previews the Markdown memo.
- [ ] **Formula Inspector (`#249`):** Click the **Show Your Work** (`FormulaInspectorButton`) icon inside Dev Inspector and confirm step-by-step formula derivations render clearly.
- [ ] **Built-In Golden Benchmarks (`#251`):** Open the Benchmarks tab and confirm `GoldenBenchmarks` reference datasets (CAPM textbook, Fama-French mini, 2-asset zero-corr) display expected metrics.

---

### 2. Markets (`#215`, `#226`, `#252`)

- [ ] **Markets → DB Setup (`#215`, `#289`, `#303`, `#311`, `86519b4`):**
  - [ ] Verify the current market data source (post-Stooq replacement), DB path, and sync status. Trigger a small sync (or confirm recent-skip count) and verify no crashes.
  - [ ] **WAL & live cache refresh (`#311`):** On a fresh DB (or after importing Nasdaq symbols / finishing a sync), open `manage_search` in any ticker studio without restarting the app and confirm newly created DBs / synced symbols appear immediately. Confirm no `database is locked` errors occur when opening Markets/Charts while a sync is running.
  - [ ] **Retry Failed & rate-limit resilience (`#289`):** Confirm transient `429`/`5xx`/network errors retry with backoff + `Retry-After` rather than failing immediately. If any symbols fail (e.g., offline or invalid ticker), confirm the compact failure summary list appears with per-symbol reasons and **Retry Failed** re-runs only failed Yahoo/FRED items.
  - [ ] **Split/dividend restatement detection (`#303`):** When a ticker splits or pays a dividend causing historical `adj_close` to shift (`> 1e-4`), confirm Step 4 displays `"N restated"`, `fetch_log.notes` records `restated_backfills=...`, and **Dev Inspector** logs a `WARN` entry from `SyncService` after the atomic `range=max` replacement completes.
- [ ] **Markets → Markets:** Confirm sortable ticker table loads with daily close, `% gain`, 52W range, matrix/P/E stats, and RSI. Sort by multiple columns and search/filter a ticker.
- [ ] **Markets → Expanded Institutional Chart (`#226`, `3a49ba7`–`a9aa9c1`):** Select a ticker and click **Expand** (`open_in_full`); confirm split-pane stays clean when collapsed and the expanded view unlocks:
  - [ ] **Price modes & scale:** Switch `Line` / `Candles` / `OHLC`, toggle `Log` scale and bottom up/down `Vol` histogram; hover to verify OHLCV + range % tooltip.
  - [ ] **Smooth pan & zoom (`6fef5db`, `5476f91`–`a9aa9c1`):** Scroll-wheel zoom anchored at cursor X (confirm page does not jump while zooming, and scrolls normally at bounds), continuous sub-pixel trackpad pinch/two-finger pan with no initial stutter or snap-back on repeated swipes/pan-to-pinch, horizontal click-drag pan with flick inertia when zoomed in, damped Y-axis tracking, double-click reset, and click **`N bars · Reset`** pill (responds instantly, including mid-debounce right after scrolling). Confirm hover tooltips hide during active pan/zoom, `QuantMetricsCard`, `RSI` (no tween lag), `Drawdown`, and `Rel Str` sync ~180ms after gesture pause/momentum settles, and date labels adapt (`MM-DD` / `YYYY-MM` / `YYYY`).
  - [ ] **Benchmark overlay & rebase:** Pick `SPY` (`+ SPY` or dropdown), verify `Rebase: 0%` / `Rebase: 100` toggle, spread readout in hover tooltip, and baseline dashed line.
  - [ ] **Technical overlays & reference lines:** Toggle `SMA 50`, `SMA 200`, `EMA 20`, `Bollinger`, `52W H/L`, and click **Levels** to set/clear custom **Cost Basis** and **Invalidation Level** lines.
  - [ ] **Two-point drag ruler:** Toggle **Measure**, drag (or click A then B) across a swing; verify shaded band, summary banner (`%`, `$`, trading/cal days, CAGR, window Max DD), and **Clear**.
  - [ ] **Event markers & attribution click-through (`#226`, `#241`, `0804665`):**
    - [ ] Toggle **Theses** (matches saved `MarketHypothesis` entries) and **FOMC** (40 verified 2022–2026 release dates + any cached FRED macro releases); confirm labels appear on hover.
    - [ ] Toggle **Spikes**, **Vol / DD**, and **Earnings / 8-K** (all default `false` on fresh prefs). Click **Sync Events** on a US single stock (e.g., `AAPL` / `NVDA`) to pull SEC EDGAR `8-K` Item `2.02` earnings + `10-Q`/`10-K` filings (and optional key FRED releases if `FRED_API_KEY` is configured), then confirm purple `E` markers render cleanly and pan/zoom stays smooth.
    - [ ] Click a marker on the chart (when not in **Measure** mode) and confirm `WindowResearchSheet` opens pre-centered on `±5` trading days with macro shifts and headlines.
  - [ ] **Sub-panes & persistence:** Toggle `RSI`, `Drawdown`, and `Rel Str` sub-panes (verify responsive wrapping at narrow widths / `1.35×` scale). Restart the app and confirm chart mode, toggles (incl. `Spikes` / `Vol / DD` / `Earnings / 8-K`), and benchmark persist.
- [ ] **Markets → Spike Attribution & Unified Timeline (`#241`, `0804665`):**
  - [ ] Pick a ticker and click **Sync Events** (toolbar sync icon); confirm status snackbar reports SEC filings (and optional FRED macro releases) cached in SQLite `market_events`, or graceful skip notice on ETFs/indexes without a CIK.
  - [ ] Verify filter chips (`All`, `Spikes`, `Vol Bursts`, `Drawdowns`, `Earnings / 8-K`, `Macro / FOMC`, `Notes / Theses`) filter cleanly (including at `1.35×` text scale).
  - [ ] Confirm sustained high-volatility periods emit onset markers rather than repetitive spam (P75 hysteresis reset), move cards show `±2d` proximate catalyst badges (`Earnings 8-K`, `FOMC`, notes, theses), and tapping a timeline card opens `WindowResearchSheet` (and tapping a spike opens note annotation).
- [ ] **Markets → Stress Lab (`#279`, `1834cd5`):** Run a historical regime replay and slippage-adjusted backtest; inspect Sortino/Calmar/Alpha and custom DCA views. Below the chart, verify the **Markov Regime-Switching Stress Test** card renders 4 regimes (`Disinflation`, `Zero-Rate Melt-Up`, `Stagflation`, `Liquidity Crunch`), stationary vs. simulated occupancy & expected duration (mo), Student-t toggle, Gaussian baseline comparison (`P5`/`P50`/`P95`), sleeve proxy breakdown, `\$10k` / `\$100.0k` / `\$1.00M` `O(1)` balance chips, and **Inspect JSON** dialog.
- [ ] **Markets → Econ Reports:** Confirm downloaded FRED macro series populate a sortable table; click a series (e.g., `DGS10` or `CPIAUCSL`) to inspect the interactive chart and recent observations.
- [ ] **Markets → Macro Calendar:** Confirm upcoming releases, guides, and macro event context render cleanly.
- [ ] **Markets → Research & 10-K:** Search a stock ticker (e.g., `AAPL` / `MSFT` / `NVDA`), inspect live SEC filings, news feeds, statements, and 10-K health scoring (requires internet for live SEC/news).

---

### 3. Factors (`#7`–`#10`, `#76`, `#84`, `#89`, `#120`, `#121`, `#129`, `#196`–`#198`)

#### Factor Lab (`#84`, `#89`, `#196`–`#198` lineage)

- [ ] Switch factor models (`CAPM`, `FF3`, `Carhart 4`, `FF5`, `FF6`). Confirm betas, t-stats, p-values, R², and annualized alpha update.
- [ ] Adjust rolling window length and inspect rolling factor drift charts.
- [ ] **Grid modes & radar (`#218`, `#220`):** Confirm `Single Fund` and `Overlay` each keep their own independent grid layout, `All Funds` stays linear for multi-ticker scrolling, and `Exposure Profile` / `Grouped Factor Exposure` expose `Radar` only when `>= 3` factors are present.
- [ ] Export **`⋮` → JSON I/O → Export JSON** and confirm a real `snap_...` `dataSnapshotId` appears (`#274`).

#### Factor X-Ray & ETF Overlap (`#278`, `9af52bd`)

- [ ] Open **Factors → Factor X-Ray**. Confirm the 5-slot `⋮` menu, `?` guide, `ExportPayload`, and illustrative **Sample / Illustrative Holdings** banner appear (covering `VOO`, `SPY`, `QQQ`, `VTI`, `SCHD`, `BND`).
- [ ] Verify multi-factor OLS beta bars, significance stars, variance shares, and explicit unavailable labels for missing Duration/Credit series.
- [ ] Click **Paste Custom Holdings**, paste CSV (`TICKER,WEIGHT_PCT[,SECTOR[,NAME]]`) or JSON holdings for two overlapping tickers, and confirm pairwise overlap severity (`low`/`moderate`/`high`/`redundant`), `OverlapFlagCode` banners, and look-through effective holdings update immediately.

#### CAPM / SML (`#7`–`#10`, `#196`)

- [ ] Change benchmark ticker and risk-free rate `Rf`; confirm SML scatter plot, dual-beta/alpha scorecard, and universe rows update.
- [ ] Pan/zoom the scatter chart and verify labels do not overlap catastrophically.

#### PCA & Eigen-Portfolios (`#89`, `#197`)

- [ ] Switch between **Correlation** and **Covariance** matrix modes with 3+ active tickers.
- [ ] Confirm scree plot, explained variance %, component loadings table, and orthogonal eigen-portfolios update cleanly.
- [ ] **Scree chart switching (`#220`):** Switch Scree Plot between `Bar + Line`, `Area + Line`, and `Stacked Bar + Total` and confirm hover tooltips and persistence across restarts (`pca_scree`).

#### Manager Performance & Factor Matching (`#76`, `#120`, `#121`, `#129`, `#198`)

- [ ] Compare an active fund/ETF vs a benchmark; verify trailing returns, excess return, tracking error, information ratio, rolling excess chart, and style matching metrics.
- [ ] **Aligned annual bar chart (`#220`):** Confirm Annual Returns switches between `Grouped Bar`, `Diverging Bar`, and `Dumbbell` via the shared `AnnualComparisonBarChart` (persisted as `mgr_annual`), and **Factor Matching** keeps its own separate grid layout (`#218`).
- [ ] Confirm market-timing / attribution outputs render without `NaN`s when overlapping history is sufficient.

---

### 4. Portfolios (`#45`, `#47`, `#49`, `#66`, `#68`, `#70`, `#72`, `#78`, `#80`, `#86`, `#93`, `#114`, `#122`, `#126`, `#127`, `#199`–`#201`, `#217`, `#219`, `#222`, `#225`, `#247`, `#276`, `4d8bc72`)

#### Portfolio Backtest Studio (`#45`, `#47`, `#78`, `#80`, `#199`, `#225`, `#276`)

- [ ] Configure 2+ holdings with custom weights (verify weight inputs have comfortable spacing and normalize cleanly — `#49`).
- [ ] Test **Rebalance** frequency (none / monthly / annual / band), **Cashflows**, **Leverage**, **DRIP / Reinvest Dividends**, **Style Analysis**, **Factor Regression**, and **Regime Performance**.
- [ ] Verify growth chart, underwater drawdown chart, monthly return heatmap, income table, crisis replay table, and holdings contribution table all render cleanly.
- [ ] **Split income & histogram modes (`#218`, `#220`):** Confirm Annual Income chart and Annual Income Breakdown table drag/resize as separate grid cards, and Monthly Return Distribution switches between `Histogram`, `Histogram + Curve`, and `Box & Whisker` (`bt_histogram`).
- [ ] **Per-ticker half-spreads (`#225`, `#276`):** Open sidebar **`Settings`** → **Implementation Friction**.
  - [ ] Confirm helper text clarifies `Rebalance Cost` is the flat round-trip fallback while per-ticker overrides set one-way half-spread bps.
  - [ ] Toggle **Use Per-Ticker Half-Spreads** on; confirm one row appears per active holding with a pre-assigned `LiquidityTier` dropdown.
  - [ ] Set one holding to **Custom bps** (e.g., `50`) and confirm ending balance/CAGR drops compared to `0 bps`.
  - [ ] Open **`⋮` → JSON I/O → Export JSON** and confirm `perTickerHalfSpreadBps` appears when on (omitted when off), and re-importing restores the toggle and custom values.
- [ ] **Synthetic Benchmarks (`#280`, `9af52bd`):** Under sidebar **`Assets`** → **Benchmark → `Synthetic...`**, create and save a custom benchmark (`weightedBasket`, `inflationPlusSpread`, `riskFreePlusSpread`, or `compositeBlend`), toggle **Exclude Mag-7**, test **Export JSON** / **Import JSON**, click **Save & Use**, and confirm it persists across restarts and appears in the Benchmark dropdown. Also verify `WeightAllocationEditor` header wraps cleanly inside the narrow sidebar (no `RenderFlex` overflow at `1.35×` text scale).
- [ ] Click the header book icon (`Log thesis to Hypothesis Journal`) and confirm the Quick-Log dialog pre-fills active holdings and benchmark.

#### Efficient Frontier (`#66`, `#114`, `#122`, `#200`)

- [ ] Confirm frontier curve, Capital Allocation Line (CAL), tangency / min-vol weights, and High-DPI donut/allocation cards render crisply without label clipping or overflow.
- [ ] Toggle constraints / robust (resampled) / excess-return modes and verify weights and Sharpe ratios update.

#### Portfolio Optimization Studio (`#68`, `#72`, `#126`, `#127`, `#200`, `#217`, `#219`, `#222`, `4d8bc72`)

- [ ] Switch optimization goals (`Max Sharpe`, `Risk Parity`, `HRP`, `Min CVaR`, `Utility`, etc.) and covariance estimators (including **Ledoit-Wolf** shrinkage `#126` and **HRP** `#127`). Confirm metrics table (`CAGR`, `Vol`, `Sharpe`, `Sortino`, `Max DD`, `CVaR 95%`, `ENB`, `Turn %`) updates.
- [ ] **FF6 Momentum bug fix (`4d8bc72`):** Locate **FF6 Factor Exposure Check (Provided vs. Optimal)** and confirm it renders cleanly with a **Momentum (MOM)** row (no `UMD`, no `NaN`, no silent omission) and fits vertically inside its card.
- [ ] **Dashboard grid sizing (`#217`, `#219`, `#222`):**
  - [ ] Inspect **Efficient Frontier**, **Asset Correlation Matrix**, **Portfolio Transition**, and **Factor Exposure** cards on initial load — confirm none are clipped or squashed.
  - [ ] Change Display Settings grid column count or row height; confirm **Auto-Fit** auto-runs and cards reflow with minimal empty space.
  - [ ] Resize a card manually, then click **Auto-Fit** and **Reset** in the toolbar. Confirm clean packing.
  - [ ] Narrow the window or card width tightly around **Efficient Frontier** and confirm **zero** `ArgumentError` / `double.clamp` exceptions appear in the terminal.
- [ ] Click the header book icon and confirm Quick-Log opens pre-filled.

#### Black-Litterman & Rolling Optimization (`#70`, `#72`, `#201`)

- [ ] Add/edit investor views (absolute/relative or factor views), adjust `δ` (risk aversion) and `τ`, and verify prior vs posterior weights & implied vs posterior returns update.
- [ ] Inspect rolling allocation drift view and confirm smooth rendering without long UI freezes.

#### Tactical Asset Allocation (`#86`, `#93`)

- [ ] Switch between models (Dual Momentum, SMA/EMA timing, Adaptive Allocation, Target Vol, Valuation) and lookback months.
- [ ] Confirm tactical equity curve, buy-and-hold comparison, risk-on/safe-haven weight % chart, and CSV export work.

#### Portfolio Drift & Regime Alerts (`#247`, `#276`)

- [ ] On initial load, confirm `60/40 Classic` loads at exact target weights (green in-band banner, **Log Rebalance Check** hidden, header book icon still available).
- [ ] Drag a **Current Live Weights (%)** slider past `±5%` (or push **Curr. Drawdown** below floor / **Eq/Bond Corr** above limit).
- [ ] Confirm the banner turns warning/critical, shows the alert(s), and reveals **Log Rebalance Check**.
- [ ] Toggle **Buy-Only (Cash Flow) Mode** and adjust **New Cash**; confirm trade ticket shows BUY-only deployment into underweight assets.
- [ ] Switch **Account Type** to **Taxable**, tweak Fed/State/Gain % sliders, and confirm `Est. Tax ($)` populates on SELL trades.
- [ ] Click **Log Rebalance Check** and verify the **Log Thesis to Journal** modal opens pre-filled with breached tickers, alert summary, proposed BUY/SELL trades, tax drag (when taxable), breached `HypothesisDataPoint`s, and auto-selected decision (**Swap** for allocation drift, **Watch** for macro-only breach).
- [ ] Test **Copy Memo** in the sidebar and confirm clean Markdown rebalance ticket is copied.

---

### 5. Simulation (`#1`–`#6`, `#17`, `#41`, `#51`, `#61`, `#116`, `#118`, `#119`, `#125`, `#128`, `#202`, `#203`, `#235`, `#245`, `#248`, `#253`)

#### Monte Carlo & Financial Goals (`#51`, `#116`, `#202`, `#253`)

- [ ] Run parameterized and historical/bootstrap simulation models; verify fan charts, success rate %, median/p10/p90 real wealth, SWR targets, and donut contrast (`#116`).
- [ ] **Seeded determinism (`#253`):** Open `⋮ → JSON I/O → Export JSON` twice with unchanged inputs and confirm identical `runId`, `seed`, and output metrics.
- [ ] Open the **Holdings** tab and verify `TickerUniverseBar` + `manage_search` opens the dual-panel Ticker Picker (`#227`).

#### DCA vs. Lump Sum Comparator (`#1`–`#6`, `#17`, `#41`)

- [ ] Adjust capital, DCA deployment window (months), and `cashEarnsRf` toggle; verify Lump Sum vs DCA ending balance, CAGR/IRR, max drawdown, and rolling win-rate.
- [ ] Confirm `dataSnapshotId` populates on export (`#274`).

#### Fixed Income & Bond Analytics (`#118`, `#119`, `#128`, `#203`)

- [ ] Adjust coupon, yield/price, maturity, and frequency; confirm YTM, Macaulay/Modified duration, convexity, spot/forward curves, and Key Rate Duration (KRD) chart/table update cleanly.
- [ ] **Sidebar overflow fix (`abcff78`):** Increase font scale (e.g., `1.35×` in Display Settings) and confirm `Coupon Frequency` and `Bond Tax Regime` labels ellipsize cleanly with zero `RenderFlex` overflow.

#### Retirement Guided Flow

- [ ] Step through all 4 wizard steps (goals, savings fan, Social Security bridge, stress-test) and confirm forward/back navigation preserves inputs.

#### Retirement, FIRE & Projections (`#61`, `#277`, `1834cd5`)

- [ ] Test Lean/Fat/Coast FIRE inputs, collapsible sections / summary chips, compounding projections, and guardrail drawdown view.
- [ ] In **Drawdown**, verify the **Dynamic Withdrawal & Longevity Comparison** card compares `Fixed Real`, `Guyton-Klinger`, `VPW`, and `CAPE-Based` side by side with SSA-style mortality basis chips (`Male` / `Female` / `Unisex` / `Joint`), survival bars, `O(1)` balance rescaling, and exported metrics in `ExportPayload` / JSON I/O.

#### Roth vs. Traditional Tax Analyzer (`#235`)

- [ ] Adjust current vs retirement marginal tax rates, horizon, and contribution amount; confirm after-tax wealth comparison and break-even tax rate update cleanly.

#### TVM, Cash Flow & Loan Studio

- [ ] Test PV/FV, NPV/IRR/Payback, extra-payment amortization, and refinance comparison calculations.

#### Options & Market Stress Lab (`#125`)

- [ ] Test Black-Scholes Greeks, multi-leg payoff diagram, implied volatility solver / put-call parity checks, and historical crash stress table.

#### Sensitivity Heatmaps (`#245`)

- [ ] Click **Import Base Case from Monte Carlo** (or adjust center assumption sliders directly).
- [ ] Confirm the 2D grid updates smoothly with no lag and highlights pass/fail danger zones.

#### What-If Sandbox (`#248`)

- [ ] Click **Import Base Case from Monte Carlo** (or use default base).
- [ ] Fork 2+ non-destructive scenario branches using macro shock presets; confirm the `BASE` branch stays unmodified, probability-weighted outcomes recalculate, and the IC policy scorecard updates.

---

### 6. Screener (`#19`, `#23`, `#25`, `#27`, `#29`, `#31`, `#33`, `#37`, `#123`, `#124`)

#### Time-Series & Tail-Risk Workbench (`#19`, `#23`, `#31`, `#123`, `#281`, `1834cd5`)

- [ ] Select 1+ tickers and verify CAGR, vol, skewness, excess kurtosis, VaR/CVaR (95%), Omega, Ulcer Index, win rate, underwater drawdowns, and rolling return/vol/Sharpe charts.
- [ ] Inspect **Advanced Tail-Risk Diagnostics** below the table: toggle `95%` / `99%`, confirm skewness/kurtosis/lag-1 `|r|` volatility clustering pills, Gaussian vs. Cornish-Fisher vs. historical VaR/CVaR (warning banner when `cfMonotonic == false`), IID vs. circular block bootstrap, and Gaussian vs. Student-t copula stress (with 2+ active tickers).

#### Fund Screener & Rankings (`#27`, `#33`)

- [ ] Apply filter thresholds and click column headers to sort ascending/descending by quality score, Sharpe, Sortino, Calmar, Max DD, etc. Confirm rows filter and reorder accurately.

#### Asset Correlation Matrix (`#29`, `#37`)

- [ ] Select 3+ tickers, switch correlation regimes (if shown), and confirm the heatmap matrix, Effective Number of Bets (`ENB`), and CSV export render cleanly.

#### Equity Valuation & 10-K Analyzer (`#124`)

- [ ] Adjust multi-stage DCF assumptions, Graham Number inputs, 5-stage DuPont ROE breakdown, and Altman Z-Score fields; confirm valuations update with zero `NaN`s.

#### Econ & Managerial Cost Studio

- [ ] Adjust break-even CVP, Supply/Demand deadweight loss, and Consumer Utility inputs; confirm charts and outputs respond cleanly.

---

### 7. Journal (`#224`, `#225`, `#232`, `#273`, `#274`, `#275`, `#276`)

Click **Journal** on the left navigation rail (top-level domain).

- [ ] Confirm all 5 tabs fit cleanly on desktop: `Queue`, `New Thesis`, `Calibration`, `Friction Lab`, `Runs & Diff`.

#### `New Thesis` & Automations (`#224`, `#274`, `#276`)

- [ ] Click `manage_search` on **Tickers**, **Bench**, and **CF (opt)**; confirm dual-panel `TickerPickerDialog` works.
- [ ] Set a **recent** As-Of Date, enter a ticker (e.g., `SMH`), and click **Auto-Pull Macro & News**. Verify macro chips (`VIX`, `SPY 1M`, `SPY 3M`, `10Y`) and news/SEC filings load; remove an irrelevant item and add a manual article.
- [ ] Set a **backdated** As-Of Date (> 5 days ago) and verify live RSS news is skipped instead of stamped onto the old thesis.
- [ ] Set **Bench** (`SPY`) and **CF (opt)** (`SGOV`), fill summary/reasoning/invalidation, and save. Confirm redirect to **`Queue`**.
- [ ] Click **Copy AI Prompt** and confirm valid JSON schema instructions (including optional `counterfactualTicker`) copy to clipboard.
- [ ] Open `⋮ → JSON I/O → Import JSON`, test pasting raw JSON, a `` ```json ``-fenced response, plain prose (expects clear error, no crash), and **Load Example** (no duplicates on second import).

#### `Queue`, Batch Eval, Reviews, Dual Benchmark & Snapshots (`#224`, `#274`, `#276`)

- [ ] Confirm the **Journal** rail icon badge shows the count of theses due for review.
- [ ] Confirm a thesis saved with Market DB tickers shows a compact monospace `snap_...` badge chip and `CF SGOV` (when set).
- [ ] Filter by `All`, `Pending`, `Due for Review`, `Reviewed`.
- [ ] Click **Evaluate Due (N)**; confirm Market DB preview banners show Gross, Net Excess, and estimated friction bps.
- [ ] Click **Review** on a thesis with `CF = SGOV`. Confirm **`SGOV Counterfactual Return (%)`** appears, click **Auto-Evaluate from Market DB**, add a post-mortem note, and save. Verify original thesis stays immutable and review appends below with **`vs CF (SGOV): ...`**.
- [ ] Export **`Queue` → `⋮` → Export CSV** and confirm `counterfactual` and `dataSnapshotId` columns populate.
- [ ] *(Optional restatement check — `#274`)* Export Journal JSON, change a thesis's `dataSnapshotId` to `"snap_0000000000000000"` with a fresh `id`, re-import, and run **Evaluate Due** / **Auto-Evaluate from Market DB**. Confirm:
  - Amber mismatch warning banner displays pinned vs current short IDs.
  - Warning logs in **Dev Inspector** (`JOURNAL`).
  - Appended review stores the current review-window `dataSnapshotId` without mutating the thesis's original pinned ID.

#### `Calibration` (`#224`, `#276`)

- [ ] Confirm summary KPIs (`Reviewed`, `Hit Rate`, `Overconf. Gap`, `Brier Score`, `Avg Gross Excess`, `Avg Net Excess`) plus **`Beat Counterfactual`** and **`Avg vs CF (N)`** render once counterfactual reviews exist.
- [ ] Confirm all 5 bucket cards render: `By Macro Regime (VIX)`, `By Confidence (1–5)`, `By Category`, `By Horizon (Trading Days)`, `By Decision`.

#### `Friction Lab` (`#225`)

- [ ] Test notional, From/To tickers & liquidity tiers (`Ultra-Liquid ETF` through `Custom`), expected gross edge, horizon years, **Tax-Advantaged** vs **Taxable**, **Long-Term** vs **Short-Term**, and exit round-trip toggle. Confirm tax drag, breakeven bps, and verdict update cleanly.

#### `Runs & Diff` & Universal Pin Run (`#232`, `#273`)

- [ ] On **Monte Carlo** or **Backtest**, open `⋮ → JSON I/O → Export JSON`, type a thesis note, click **Pin Run**, reopen to verify reload persistence. Change one parameter and pin a second run.
- [ ] Return to **Journal → `Runs & Diff`**:
  - [ ] Confirm counts, tool filter, **Auto-log runs** toggle, and **Clear Unpinned** work.
  - [ ] Click **Set A** and **Set B**; verify delta table (`Field`, `Before`, `After`, `Delta`) and `+warn:` / `-warn:` chips.
  - [ ] Compare two runs from *different* tools and confirm the mismatch guard handles it cleanly.
  - [ ] Test note editing, compact token copy, promoting an unpinned run, and **Use as Evidence** (jumps to **`New Thesis`** with run chip attached).
- [ ] Save a thesis with an attached run, then click the `runId` chip on its **`Queue`** card; confirm it jumps back to **`Runs & Diff`**.

#### Investment Committee Memo — Markdown & Roboto PDF (`#275`)

- [ ] On a thesis with macro context, data points, articles, a linked run, and a review, click **IC Memo → Copy Markdown** and verify all 8 sections (Thesis Snapshot incl. `Counterfactual` & `Data Snapshot`, Thesis & Invalidation, Sizing/Exit/Friction, Macro Context, Quantitative Observations, Evidence links/excerpts, Linked Model Runs w/ audit & replay token, Post-Mortem Reviews).
- [ ] Click **IC Memo → Save Markdown (.md)** and open the file to verify clean formatting and escaped table pipes.
- [ ] Click **IC Memo → Save PDF (.pdf)** and open in **Preview**: confirm **Roboto** + **Roboto Mono** render cleanly (no missing-glyph boxes for `Δ`, `—`, `•`, `%`, `$`), clickable URLs work, and multi-page headers/footers (`Page X of Y`) look crisp.

---

## Part C — `MarketDataSnapshot` Pinning Spot-Check (`#274`)

All 14 data-backed studio exports populate `dataSnapshotId` (`snap_<16 hex>`) lazily inside `⋮ → JSON I/O → Export JSON`:

- [ ] `portfolio_backtest`
- [ ] `portfolio_optimizer`
- [ ] `factor_regression`
- [ ] `capm` (`capm_regression`)
- [ ] `black_litterman`
- [ ] `efficient_frontier`
- [ ] `pca`
- [ ] `tactical_allocation`
- [ ] `asset_analytics`
- [ ] `asset_correlation`
- [ ] `fund_screener`
- [ ] `manager_performance`
- [ ] `dca` (`dca_comparator`)
- [ ] `monte_carlo` (populated when workspace holdings produce historical annual returns; omitted when cleared)

Confirm **Assumption Audit** in Export JSON no longer flags `unpinned_data_snapshot` for these exports, and verify the new `provenance` block (`sources`, `adjustmentTypes`, `series`) populates (`#243`). When global `PIT: YYYY-MM` mode is enabled, confirm `asOfDate` matches the active cutoff and travels inside compact `z1:`/`j1:` tokens.

---

## Part D — Engine-Only, Validation & Automation Issues

Run these commands from `multiplatform/` to verify engines and backend invariants without dedicated UI tabs:

```bash
# Quant engines (now wired into UI in P2 Wave 3: #277–#281)
cd multiplatform && flutter test \
  test/tail_risk_engine_test.dart \
  test/regime_switching_engine_test.dart \
  test/dynamic_withdrawal_engine_test.dart \
  test/factor_xray_engine_test.dart \
  test/synthetic_benchmark_engine_test.dart \
  test/wave3a_engine_widgets_test.dart \
  test/wave3b_benchmark_and_xray_test.dart \
  -r compact
```

- [ ] **`#238`** `tail_risk_engine_test.dart` — Cornish-Fisher VaR/CVaR, bootstrap, copulas.
- [ ] **`#234`** `regime_switching_engine_test.dart` — Staged Markov regime-switching stress testing.
- [ ] **`#236`** `dynamic_withdrawal_engine_test.dart` — Sequence-of-returns, dynamic guardrails & mortality tables.
- [ ] **`#237`** `factor_xray_engine_test.dart` — 2-stage factor exposure X-ray & ETF overlap detector.
- [ ] **`#242`** `synthetic_benchmark_engine_test.dart` — Staged synthetic benchmark builder.

```bash
# Contracts, determinism, sanity checks, golden files & studio stress tests
cd multiplatform && flutter test \
  test/adapter_cache_and_sanity_test.dart \
  test/assumption_auditor_test.dart \
  test/chart_type_switcher_test.dart \
  test/compute_runner_test.dart \
  test/cross_engine_sanity_test.dart \
  test/customizable_dashboard_grid_test.dart \
  test/engine_result_cache_test.dart \
  test/envelope_adapter_roundtrip_test.dart \
  test/event_attribution_service_test.dart \
  test/formula_trace_test.dart \
  test/golden_benchmarks_test.dart \
  test/headless_tool_runner_test.dart \
  test/institutional_chart_math_test.dart \
  test/institutional_market_chart_test.dart \
  test/market_db_pipeline_e2e_test.dart \
  test/market_snapshot_service_test.dart \
  test/mcp_contract_test.dart \
  test/mcp_resources_prompts_test.dart \
  test/mcp_server_test.dart \
  test/monthly_return_aggregator_test.dart \
  test/numeric_watchdog_adapters_test.dart \
  test/run_diff_test.dart \
  test/run_journal_service_test.dart \
  test/scorecard_formula_trace_test.dart \
  test/series_provenance_test.dart \
  test/studio_chrome_switch_test.dart \
  test/studio_edge_cases_stress_test.dart \
  test/studio_guide_coverage_test.dart \
  test/studio_menu_and_export_smoke_test.dart \
  test/sync_service_test.dart \
  test/tool_io_envelope_test.dart \
  test/tool_io_golden_test.dart \
  test/tool_json_io_dialog_test.dart \
  test/workspace_context_test.dart \
  -r compact
```

- [ ] **`#223`** Pure-Dart `kStudioGuides` coverage (26 studios), `StudioGuideButton` dialog at `1.35×` text scale, and `StudioScaffold.activeGuide` auto-registration (`studio_guide_coverage_test.dart`).
- [ ] **`#243`** Data provenance, CSV fallback detection, `trimFactorFundsAsOf`, `asOfDate` token/adapter parity, `AssumptionAuditor` provenance flags, and `RunMemoExporter` provenance table (`series_provenance_test.dart`, `assumption_auditor_test.dart`, `envelope_adapter_roundtrip_test.dart`, `studio_edge_cases_stress_test.dart`).
- [ ] **`#231`** Pure-Dart `HeadlessToolRunner` (all 7 adapters + `inlineSeries` + `asOfDate` + missing-DB fallback) and zero-dependency JSON-RPC 2.0 `McpStdioServer` (`headless_tool_runner_test.dart`, `mcp_server_test.dart`).
- [ ] **`#241`** SEC `8-K` Item `2.02` classification, spike detection + `±2` trading-day catalyst matching, P75 hysteresis vol-burst coalescing, drawdown troughs, and `InstitutionalChartPrefs` event toggle defaults/round-trip (`event_attribution_service_test.dart`).
- [ ] **`#305`** Pure-Dart `aggregateDailyToMonthlyReturns` partial trailing-month guard across explicit mid-month `YYYY-MM-DD` cutoffs, month-end weekends, Good Friday 3-day gap, live/stale trailing months, and opt-in retention (`monthly_return_aggregator_test.dart`).
- [ ] **`#289` & `#303`** `SyncService` `Retry-After` parsing, bounded retries (`429`/`5xx`/`SocketException`), no-retry `404`, `isCancelled` stop, `onlySymbols` targeted retry, 2-for-1 split & ex-dividend `range=max` auto-backfill, and unchanged-overlap fast path (`sync_service_test.dart`).
- [ ] **`#311` & `#307`** SQLite `WAL` + `busy_timeout=5000` concurrent read/write safety, `invalidateMarketDbCache()`, synthetic restatement sync -> identical UI/CLI loaders -> ground-truth `portfolio_backtest` & OLS `factor_regression` outputs (`market_db_pipeline_e2e_test.dart`).
- [ ] **`#313`** `NumericWatchdog.scanOutputs` nested `NaN`/`Infinity` detection, all 7 JSON engine adapters wired, and zero false-positive violations (`numeric_watchdog_adapters_test.dart`).
- [ ] **`#312`** `WorkspaceContext` `basePortfolioId` removal on `null`/`resetDefaults()`/basket mutation, `preserveBasePortfolio`, and `_weightsPct` pruning (`workspace_context_test.dart`).
- [ ] **`#286` & `#306`** `RunJournalService` `v1 -> v2` `z1:` migration preserving `provenance`/`warnings`, fault-isolated corrupt-entry skipping, write-failure surfacing, and `DiagnosticsLog.reportRecoverable` (`run_journal_service_test.dart`).
- [ ] **`#304`** Clearing `StudioScaffold.activeActionsTrigger` / `activeGuide` on switch from a cached `IndexedStack` studio to a plain view, then restoring on return (`studio_chrome_switch_test.dart`).
- [ ] **`#309` & `#282`** Bounded `EngineResultCache` hit/miss + series-change invalidation across all 6 remaining adapters and canonical nested `CrossEngineSanity` metric comparisons (`adapter_cache_and_sanity_test.dart`).
- [ ] **`#314`** Schema vs example input validation, full in-process MCP JSON-RPC round-trips across all 7 calc tools + 3 utilities (incl. `cross_engine_sanity`), notification silence, `asOfDate` look-ahead guard, `safeForAutomation` critical flag, and `NumericWatchdog` adapter coverage (`mcp_contract_test.dart`).
- [ ] **`#316`** `buildToolAiPrompt` output, **Copy AI Prompt** clipboard action, and 2-step **Preview Import → Back → Confirm & Apply** flow (`tool_json_io_dialog_test.dart`).
- [ ] **`#315`** Read-only MCP utilities (`render_memo`, `encode_token`, `decode_token`), Market DB tools (`list_tickers`, `get_series_provenance`, `get_fred_series`, `get_events`), Workspace tools (`list_saved_portfolios`, `get_due_hypotheses`, `get_run_journal`), `resources/list`+`read`, and `prompts/list`+`get` (`mcp_resources_prompts_test.dart`).
- [ ] **`#283`** Lazy `ScorecardGrid` `traceBuilder` invoked only on tap (`scorecard_formula_trace_test.dart`).
- [ ] **`#285`** `compute_runner` parity, error propagation, and `LatestRequestToken` stale-result cancellation (`compute_runner_test.dart`).
- [ ] **`#277`, `#279`, `#281`** Wave 3A widget tests: Cornish-Fisher non-monotonic warning banner, 4-strategy dynamic withdrawal + `O(1)` scaling, `classifyMacroSleeves`, and 4-regime Markov card (`wave3a_engine_widgets_test.dart`).
- [ ] **`#278`, `#280`** Wave 3B tests: `SyntheticBenchmarkStore` CRUD/fault isolation, `SyntheticBenchmarkDialog` Mag-7 exclusion, CSV/JSON holdings parser, `partialDisclosure` / `redundantFundPair` banners, and `FactorXrayScreen` 1.35× mount (`wave3b_benchmark_and_xray_test.dart`).
- [ ] **`#284` (Waves 4A–4C & P4)** All 29 pure-Dart JSON adapters (`fixed_income`, `options_stress`, `retirement_fire`, `roth_traditional`, `tax_location`, `tax_phase2`, `tvm_loan`, `valuation`, `pca`, `tactical_allocation`, `manager_performance`, `trading_friction`, `dynamic_withdrawal`, `regime_switching`, `tail_risk`, `synthetic_benchmark`, `factor_xray`, `social_security`, `tips_ladder`, `balance_sheet`, `fx_decomposition`, `tax_loss_harvesting` + original 7) wired into `kHeadlessToolSpecs`, `kStudioGuides`, `HeadlessToolRunner`, compact-token roundtrip parity, `NumericWatchdog`, and in-process MCP contract tests (`envelope_adapter_roundtrip_test.dart`, `numeric_watchdog_adapters_test.dart`, `mcp_contract_test.dart`, `headless_tool_runner_test.dart`, `studio_guide_coverage_test.dart`). Verify 5 internal/library-only engines remain documented (`econ_cost`, `hypothesis_evaluation`, `optimization`, `screener`, `timeseries`).

### Headless CLI & MCP Smoke Check (`#231`, `21de6a9` / `9953072`)

```bash
cd multiplatform && dart run bin/financial_calc_cli.dart list --pretty
cd multiplatform && dart run bin/financial_calc_cli.dart run portfolio_backtest --as-of 2022-12 --memo
cd multiplatform && dart build cli -t bin/financial_calc_cli.dart
```

- [ ] `list` prints all **29** calculation tools + **14** read-only utility tools (plus 2 opt-in `--allow-writes` staging tools: `draft_hypothesis`, `pin_run`) with zero Flutter imports.
- [ ] `run portfolio_backtest --as-of 2022-12 --memo` outputs Markdown with `| As-Of Cutoff | \`2022-12\` |`, `## Data Provenance`, and a real `snap_...` ID.
- [ ] `dart build cli -t bin/financial_calc_cli.dart` produces `build/cli/macos_arm64/bundle/bin/financial_calc_cli` alongside `bundle/lib/` (keep them together).
- [ ] *(Optional)* Wire `mcp` subcommand into an MCP client config (see `multiplatform/README.md`) and verify `tools/list` and a `calc_monte_carlo` call.

- [ ] **`#233`** Assumption auditor (`assumption_auditor_test.dart`).
- [ ] **`#249`** Formula trace (`formula_trace_test.dart`).
- [ ] **`#250`** Cross-engine sanity checks (`cross_engine_sanity_test.dart`).
- [ ] **`#251`** Golden benchmarks (`golden_benchmarks_test.dart`).
- [ ] **`#253`–`#259`** PRNG seed determinism, frozen snapshots, strict unit contracts, content-hashed `runId`s, math validation/error codes, execution limits, structured warnings (`tool_io_envelope_test.dart`, `tool_io_golden_test.dart`, `market_snapshot_service_test.dart`).
- [ ] **`#260`–`#261`** Golden-file JSON regression & compact `z1:`/`j1:` token round-trips (`envelope_adapter_roundtrip_test.dart`, `tool_io_golden_test.dart`).
- [ ] **`#264` & `#271`** Headless edge-case stress tests (1.35× text scale, empty/malformed inputs, unmount safety) and 5-slot studio menu smoke tests (`studio_edge_cases_stress_test.dart`, `studio_menu_and_export_smoke_test.dart`).
- [ ] **`#220`** Chart type switcher modes, cross-shape persistence, diverging excess legend, and 1.35× scaling (`chart_type_switcher_test.dart`).
- [ ] **`#218`** `DashboardCardSizeScope` resizing across chart widgets and 1.35× grid rollout checks (`customizable_dashboard_grid_test.dart`).
- [ ] **`#226`** Institutional chart math, `InstitutionalChartPrefs` persistence, candles/OHLC/log/overlays/ruler/benchmark, debounced scroll zoom + drag pan + instant mid-debounce reset pill, stale-echo & pan-to-pinch snap-back guard, and `1.35×` sub-panes (`institutional_chart_math_test.dart`, `institutional_market_chart_test.dart`).

### Full Suites (Run at the End)

```bash
cd multiplatform && flutter analyze && flutter test
```

```bash
cd .. && npm test
```

- [ ] `flutter analyze` clean (strict zero errors/warnings/infos; enforced across Web, Android, and macOS CI workflows under `#296`).
- [ ] `flutter build web` succeeds (confirms JS/`dart2js` compatibility, including dual 32-bit FNV-1a fix in `engine_result_cache.dart`).
- [ ] Full `flutter test` suite passes.
- [ ] Web `npm test` suite passes *(archived under `legacy/`; no longer root-level — see `#297`)*.

---

## Part E — Legacy Web Root (`legacy/`) Archive Checks

The vanilla JS web app issues (`#1`–`#182`) were largely ported to `multiplatform/` (tracked above). Spot-check `legacy/` only if you still use the static web build:

- [ ] **Web navigation, search & polish (`#11`–`#14`, `#21`, `#35`, `#43`, `#53`, `#55`, `#57`, `#59`, `#63`, `#65`, `#74`, `#82`, `#91`, `#95`, `#97`, `#100`, `#102`, `#104`, `#106`, `#108`, `#110`, `#112`):** Load `legacy/` home page, search tools, open suite dropdowns, confirm no header flashing or native number spin buttons, and verify executive print/CSV export (`#65`).
- [ ] **Educational guides & hover explainers (`#39`, `#88`, `#149`–`#182`):** Spot-check collapsible executive decision guides & tooltips on Optimization, Backtest, Tactical, Factor, Analytics, Fixed Income, Monte Carlo, Retirement, Stress, Derivatives, Valuation, and DCA pages. *(Bringing these into Flutter is tracked as open issue `#223`.)*
- [ ] **Docs / workflow (`#15`):** Superseded by `AGENTS.md`.

---

## Part E2 — P3 Shipped Features (`#317`, `#318`, `#301`, `#287`, `#302`, `#291`, `#292`, `#293`, `#294`, `#310`)

Shipped on `main` and ready to close after manual QA:

- [ ] **Declarative `run_pipeline` (`#318`):** Run `dart run bin/financial_calc_cli.dart pipeline --input <recipe.json> --memo` and verify combined Markdown summary, per-step `runId`s, `z1:` replay token, and audit halt behavior.
- [ ] **Opt-in MCP writes (`#317`):** Verify `mcp` without `--allow-writes` omits/rejects `draft_hypothesis` and `pin_run`; with `--allow-writes --prefs-file <tmp.json>` verify critical audit flags block writes unless `overrideAudit: true` + `overrideReason` are passed, and drafts never overwrite immutable logged hypotheses.
- [ ] **Out-of-Sample Walk-Forward Validator (`#301`):** Open **Portfolio Optimizer → History** and **Tactical Asset Allocation**, toggle Rolling vs. Expanding, Train/Hold windows, and Liquidity Tier friction, and verify IS vs. OOS Sharpe degradation, turnover, net CAGR, and cost drag update cleanly.
- [ ] **Workspace Backup & Restore (`#287`):** Open **Settings → Export / Restore Backup**, export JSON, confirm `api_key_fred` is absent, edit a portfolio/setting, preview restore in **Merge** and **Replace** modes, and verify live stores refresh while API keys stay intact.
- [ ] **Proactive Alerts Digest (`#302`):** On **Home → All Studios**, confirm the digest defaults to off, tap **Enable Digest**, verify linked portfolio drift alerts and due/overdue thesis reviews appear with deep links, and verify **Snooze 24h**, **Resume**, and **Mute** persist across reloads.
- [ ] **Command Palette & `PlatformMenuBar` (`#291`):** Press `Cmd/Ctrl+K` (or click the search icon in the rail), search studios/portfolios/tickers/actions, use arrow keys + Enter + Esc, test `Cmd/Ctrl+,`, `Cmd/Ctrl+E`, `Cmd/Ctrl+\`, and confirm the macOS native menu bar mirrors navigation and actions.
- [ ] **URL routing & `fincalc://` deep links (`#292`):** On Web, verify switching studios syncs `#/<studio-id>` and reloading opens that studio; run `dart run bin/financial_calc_cli.dart run tvm_loan` and verify `openUrl` starts with `fincalc://open?tool=tvm-loans&run=`; on macOS (after rebuilding the app bundle), verify opening the `fincalc://` link opens the target studio and shows the **Apply to Studio / Copy JSON / Pin Run** banner.
- [ ] **Chart & Control Semantics (`#293`):** Enable VoiceOver/TalkBack and spot-check `InstitutionalMarketChart`, `SensitivityHeatmapCard`, `AllocationDonutChart`, `ScreePlotChart`, `PercentileFanChart`, and studio `_EdgeCollapseHandle` announce concise metric/range/action summaries.
- [ ] **Light Theme & `ThemeMode` (`#294`):** Open **Settings → Appearance Mode**, toggle **System / Dark / Light** and select **Crisp Daylight**, then spot-check core studios, `Investment DB` screens (`Markets`, `Spike Attribution`, `Setup`, `10-K Analyzer`, `Stress Lab`, `Econ Reports`, `FRED Calendar`), and charts for legible ink, borders, and gridlines. Confirm dark-mode presets remain crisp and `ThemeMode` persists across reloads and backups.
- [ ] **Monolith Decomposition (`#310`):** Spot-check the 8 decomposed modules behave identically (`Factor X-Ray`, `Factor Regression`/overlay/radar charts, `Monte Carlo`, `Black-Litterman`, `Portfolio Optimizer`, `Portfolio Backtest`, `Institutional Market Chart` pan/zoom/ruler/overlays, and `Hypothesis Journal` across all 5 tabs and post-mortem review dialog).

---

## Part E3 — P4 Shipped Features (`#300`, `#239`, `#299`, `#298`, `#244`, `#290`, `#240`, `#230`)

Ready to commit & QA:

- [ ] **Social Security & TIPS Ladder (`#300`):** Open **Simulation → SS & TIPS** (`retirement-income`).
  - Toggle **Single** (9 claiming ages 62–70) vs **Married** (81 pairs, top 12 shown ranked by mortality-weighted PV); verify spousal top-up, survivor step-up, break-even vs 62, cumulative chart, and JSON I/O / CSV export.
  - Switch to **TIPS Ladder**, toggle **Offset floor with selected SS**, adjust flat real yield / coupon / fee / portfolio balance, and verify backward-induction coupons lower earlier-rung par, funding ratio updates, and remaining portfolio balances accurately.
  - Click **Apply to Retirement Plan**, then open **Retirement Guided Flow → Step 3** to confirm the TIPS floor subtitle appears and **Monte Carlo → Goals & ALM → Import SS & TIPS Floor** imports both goals cleanly.
  - CLI check: `cd multiplatform && dart run bin/financial_calc_cli.dart run social_security` and `dart run bin/financial_calc_cli.dart run tips_ladder`.
- [ ] **Personal Balance Sheet (`#239`):** Open **Portfolios → Balance Sheet** (`personal-balance-sheet`).
  - Verify Comprehensive vs Tangible vs Liquid Net Worth scorecards, composition chart, and warning flags (LTV > 80%, ISO AMT exposure, SS claiming upside).
  - Add/delete a liquid account, ISO grant, and other debt; reload to confirm `fc_balance_sheet_v1` persistence and confirm it exports/restores via **Settings → Export / Restore Backup** (`#287`) while preserving `api_key_fred`.
  - Toggle **Single** / **Married** Social Security mode and confirm PV matches the shared `social_security_engine.dart` output.
  - CLI check: `cd multiplatform && dart run bin/financial_calc_cli.dart run balance_sheet`.
- [ ] **FX Return Decomposition & Hedging (`#299`):** Open **Portfolio Backtest** or **Time-Series & Tail-Risk Workbench**, expand **Multi-Currency & FX-Hedged Decomposition**, switch between `DEXUSEU` / `DEXUSUK` / `DEXJPUS` / `DEXCAUS`, adjust hedge ratio & rate differential, optionally paste `YYYY-MM,spot` CSV, and verify local + FX + cross-term equals USD return.
  - CLI check: `cd multiplatform && dart run bin/financial_calc_cli.dart run fx_decomposition`.
- [ ] **Tax-Loss Harvesting & Wash-Sale Tracker (`#298`):** Open **Portfolios → Tax-Loss Harvest** (`tax-loss-harvesting`), add a taxable loss lot, add a Roth/Taxable buy within ±30 days for a substantially-identical ETF (`VOO` vs `SPY`) and confirm wash-sale flagging + substitute suggestions net of friction, test CSV import/export, and verify backup round-trip via `#287`.
  - CLI check: `cd multiplatform && dart run bin/financial_calc_cli.dart run tax_loss_harvesting`.
- [ ] **Visual Pipeline Canvas (`#244`):** Open **Simulation → Pipelines** (`pipeline-studio`).
  - Verify all 3 starter templates (*Factor → Black-Litterman → Monte Carlo*, *Optimizer & Backtest Sanity Audit*, *Social Security → TIPS → Balance Sheet*) drag/pan/zoom cleanly and execute end-to-end with **DONE** status, step safety chips, combined `RunMemoExporter` Markdown, and `z1:` replay token copy.
  - Add a cycle via `dependsOn` and confirm **DAG Validation Error** highlights cleanly; edit a `$ref` binding and inputs JSON; save/reload and confirm `fc_pipeline_recipes_v1` persists and exports/restores via `#287`.
  - CLI parity: copy a recipe JSON from **Copy Recipe JSON**, run `cd multiplatform && dart run bin/financial_calc_cli.dart pipeline --input <file.json> --memo`, and verify matching `runId`s and `z1:` replay token.
- [ ] **Read-Only Web Mode for Market DB (`#290`):** Build/run Web (`flutter build web` or `flutter run -d chrome`), open any Market DB tab (`Markets`, `Spike Attribution`, `Stress Lab`, `Econ Reports`, `FRED Calendar`), and verify the bundled demo snapshot tickers (`SPY`, `QQQ`, `VTI`, `BND`, `GLD`) + FRED macro cards render cleanly. Click **Upload CSV / JSON**, paste `date,close` rows, and verify the merged ticker appears and clears cleanly. Docs: [WEB_MARKET_DB_OPTIONS.md](multiplatform/docs/WEB_MARKET_DB_OPTIONS.md).
- [ ] **10-K & SEC Filing Diff (`#240`):** Open **Markets → Research & 10-K** → select a ticker → **10-K Health** → toggle **Compare Filing (Diff)**. Click **Run Filing Diff** on the offline sample excerpt (or paste HTML/text from two 10-Ks), verify Risk Factors / MD&A / Footnotes added/removed/modified counts, materiality scores, YoY XBRL delta table, and **Copy AI Prompt**. Click **List Recent 10-K/10-Q** to verify live EDGAR listing when online.
- [ ] **Natural-Language Scenario Compiler (`#230`):** Press `Cmd/Ctrl+K` → **Natural-Language Scenario Compiler**. Click example chips (`60/40 if rates jump 200bps and tech drops 35%`, `retire at 58 with $80k spend and 3.5% inflation`, `tax-loss harvest NVDA vs SMH`), confirm parsed JSON, explicit inferred defaults, `AUDIT PASS`, **Copy JSON**, **Copy AI Prompt**, and **Open Studio** navigation. Try an unrecognized prompt to confirm clarification + AI prompt fallback. Docs: [NL_SCENARIO_COMPILER.md](multiplatform/docs/NL_SCENARIO_COMPILER.md).

---

## Part F — Keychain, BYOK AI Assistant, Onboarding & UX Verification (`#288`, `#319`, `#320`, `#321`, `#324`)

All planned P1, P2, P3, and P4 issues (including **`#288`** OS keychain migration and **`#319`** multi-provider BYOK AI assistant!) are now implemented locally.

- [ ] **Keychain (`#288`) — macOS/Android:** Save a FRED key in **Markets → DB Setup → Step 3**, restart app, confirm key persists, status says *"Secured in OS Keychain / Keystore"*, and `api_key_fred` is absent from `~/Library/Preferences/...plist`. Confirm **no `.env` fallback** is used by `Macro Calendar` or `EventSyncService`.
- [ ] **Keychain (`#288`) — Clear Key & Web:** Click **Clear FRED Key**, restart app, confirm field stays empty. On Web, open **DB Setup** and confirm API key entry is disabled with the security notice.
- [ ] **BYOK AI Assistant (`#319`):** Open **Settings → AI Assistant (BYOK)**, test switching between **Google Gemini**, **OpenAI (GPT)**, **Anthropic (Claude)**, **Ollama (Local)**, and **OpenAI-Compatible**, save a key (or run local Ollama with no key), and click **Test Connection**.
- [ ] **Grounded Chat (`#319`):** Press `Cmd/Ctrl+K` → **Ask AI Assistant (BYOK)**, confirm privacy badge (`LOCAL ONLY` for Ollama vs. `CLOUD: <PROVIDER>`), ask `"retire at 58 with $80k spend and 3.5% inflation"`, verify grounded `runId` badge + **Open in Studio** button, and verify **Summarize w/ AI** appears in **10-K Compare Filing (Diff)** and **Ask AI** appears in **Scenario Compiler**.
- [ ] **Backup Exclusion (`#287` + `#319`):** Export workspace backup JSON and confirm non-secret `aiSettings` (provider/model) is included while `api_key_ai_*` and `api_key_fred` are absent.
- [ ] **Web Disabled (`#319`):** On Web, open **Ask AI Assistant** / **AI Settings** and verify direct cloud API keys are disabled with **Copy AI Prompt** fallback.
- [ ] **Inline FRED Key in Settings (`#320`):** Open **Settings → AI & Keys**, verify the shared **FRED API Key** input, **Save Key**, and **Clear Key** appear directly under BYOK AI settings (with **Open Market DB Setup** link below). Save/clear a key and confirm **Markets → DB Setup → Step 3** reflects the identical keychain state without duplicating logic.
- [ ] **Non-Blocking AI Side Drawer (`#321`):** On a wide window (`>= 960px`), click the left-rail **Ask AI** (`auto_awesome`) icon or press **`Cmd/Ctrl+J`** (or macOS menu **Toggle AI Assistant** / `Cmd/Ctrl+K → Ask AI Assistant (BYOK)`). Verify the right-side drawer opens alongside the active studio without blocking charts, switching studios keeps the session transcript intact, hiding/reopening preserves the chat, and shrinking below `960px` falls back cleanly to the modal dialog.
- [ ] **AI Usage Tracking & Free-Tier Guardrails:** Open **Ask AI** and verify the header pill displays `Today: N/20 req · X tok` (or `Local · N req` for Ollama). Open **Settings → AI & Keys**, verify **Usage & Guardrails** displays live counts, **Reset Today**, **Usage Dashboard** link, **Daily Req Warn**, **Daily Tok Warn**, **Max Output Tok**, **Max History Msgs**, **Max Tool Rounds**, and **Tool Calling Mode** (`Off / Fast / Tools`). Verify pasting a large prompt shows the estimated input token warning, hitting a `429` shows a real cooldown timer (**Override** re-enables) or daily quota banner (**Usage Dashboard** / **AI Settings** / **Copy Prompt**), and `fc_ai_usage_v1` stores only aggregate counts (zero prompts/secrets, excluded from workspace backups).
- [ ] **BYOK Native Tool & Function Calling:** In **Ask AI**, switch the compact **`Off / Fast / Tools`** segmented toggle to **`Tools`** and ask `"Run a retirement FIRE calculation and list my saved portfolios"` or `"Run a 2-step pipeline with FIRE and TVM loan"`. Confirm collapsible tool-call trace chips appear above the reply (`tool · PASS · Nms`), expanding shows `args`, `runId`, preview JSON, and **Open in Studio**, live round progress + **Stop** button work during multi-round calls, and flipping to **`Fast`** keeps single-shot `#230` grounding to conserve free-tier quota.
- [ ] **Getting Started Card, External AI Objective Brief & Studio Info Strip:**
  - On **Home → All Studios**, verify the dismissible **Getting Started** card auto-detects live completion across API keys, Market DB (bundled notice on Web), Portfolio, Objective Brief, and Pinned Run; dismiss and re-enable via **Settings → Workspace → Show Getting Started Card on Home**.
  - Open **Objective Brief** (or `Cmd/Ctrl+K → Investing Objective & External AI Brief`), verify privacy-gated checkboxes exclude unchecked stores (zero secrets ever exported), **Copy Master Prompt** marks Step 4 done, and **Paste AI Plan / JSON** strips code fences, detects single `ToolIoEnvelope` vs multi-step `Pipeline` recipe, previews `AssumptionAuditor` flags, and routes cleanly.
  - Inside any flagship studio (e.g. **Portfolio Backtest**, **Optimizer**, **Factor X-Ray**, **Monte Carlo**, **Pipelines**), click the **`ⓘ`** button next to `?` in the top toolstrip to toggle the collapsible summary, 3 numbered steps, **Load Example**, and **Next Studio** chips. Confirm switching away clears the toggle cleanly.
- [ ] **Debug Log Selection & Sync Error Logging:** Open **Debug Log** (red badge on Settings gear when errors occur), drag-select multi-line entries via `SelectionArea`, click per-row copy icon + header **Copy** (`Copied` check state), confirm `FlutterError.onError` includes the relevant error-causing widget line, and confirm Yahoo/FRED sync failures log individually under `SyncService`.
- [ ] **Navigation Rail Bottom Icons:** Verify the 4 bottom rail buttons (**Ask AI**, **Search**, **Collapse**, **Settings**) render with zero bottom `RenderFlex` overflow on standard and compact desktop windows.
- [ ] **Unit Tests (`#288`, `#319`, `#320`, `#321`, `#324`):** `cd multiplatform && flutter test -r compact test/external_ai_brief_service_test.dart test/getting_started_and_info_strip_test.dart test/studio_menu_and_export_smoke_test.dart test/studio_guide_coverage_test.dart test/ai_tool_calling_test.dart test/ai_tool_dispatcher_test.dart test/secure_key_store_test.dart test/ai_chat_service_test.dart test/ai_usage_guardrails_test.dart test/settings_dialog_test.dart test/ux_320_321_test.dart test/workspace_backup_service_test.dart` passes (verifies migration, failed-write fallback, Web disabled policy, Gemini `x-goog-api-key` header, schema sanitization & `thoughtSignature` preservation, OpenAI/Anthropic/Ollama multi-round tool loops, `AiToolDispatcher` + `externalFundResolver`, token usage & `429` `RetryInfo`/`QuotaFailure` parsing, history/grounding trimming, `AiUsageTracker` rollover & fault isolation, inline FRED key editor, `360px` AI drawer at `1.35×`, Getting Started / Objective Brief / `ⓘ` strip, and backup exclusion).

---

## Part G — Notes / Bugs Found During QA

| Section / Issue | Steps to Reproduce | Expected vs Actual | Screenshot / Log |
| --------------- | ------------------ | ------------------ | ---------------- |
|                 |                    |                    |                  |
