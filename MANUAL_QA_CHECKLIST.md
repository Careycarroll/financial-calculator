# Manual QA Checklist

End-to-end verification guide for all issues implemented through commit `5c8a648`.
Check off items as you test. Anything marked **(Engine-only)** does not yet have a dedicated UI screen and is verified via targeted `flutter test` commands.

---

## Before You Start

1. Pull latest `main` and **restart / rebuild** the app (do not rely on hot reload) so bundled Roboto / Roboto Mono fonts under `multiplatform/assets/fonts/` and new assets are loaded:
   ```bash
   cd multiplatform && flutter run -d macos
   ```
2. *(Optional for live DB checks)* Confirm your local Market DB is connected under **Markets → DB Setup** so **Auto-Pull Macro & News**, **Evaluate Due**, and thesis `snap_...` pinning can pull real daily prices and FRED observations.
3. Keep the terminal visible while testing so you can spot any rendering/layout exceptions (especially during grid resizing and dialog interactions).

---

## Completed Issues Summary

| Issue | Area | Commit(s) | UI or Engine |
| --- | --- | --- | --- |
| `#217`, `#219`, `#222` | Dynamic dashboard grid sizing, auto-fit & chart clamp guard | `c3d22ef`, `cfe5a35`, `be97622`, `0191cea`, `5252c10` | UI |
| Bug fix (pre-existing) | Optimizer FF6 momentum key (`'umd'` → `'mom'`) | `4d8bc72` | UI + Engine |
| `#224` | Hypothesis & Event Journal, Ticker Picker, rail badge, AI JSON import, auto-context & calibration | `14845da`–`cd06477`, `fd324f2` | UI + Engine |
| `#225` | Trading friction & swap-vs-hold engine + Friction Lab tab | `eb8a278`, `c8f2d23` | UI + Engine |
| `#238` | Tail-risk & non-normal distribution engine (Cornish-Fisher, bootstrap, copulas) | `7da7bc5` | Engine-only |
| `#234` | Staged Markov regime-switching stress testing engine | `b95b023` | Engine-only |
| `#236` | Sequence-of-returns & dynamic withdrawal engine with mortality tables | `9667a20` | Engine-only |
| `#237` | Staged factor exposure X-ray & ETF overlap engine | `b7b7a91` | Engine-only |
| `#242` | Staged synthetic benchmark builder engine | `b2d6cee` | Engine-only |
| `#273` | `RunJournalService` & `RunDiff` wired into Journal **`Runs & Diff`** tab + universal **Pin Run** | `dc77c1b` | UI |
| `#275` | Investment Committee Memo export (Markdown & embedded Roboto PDF) | `93956e0` | UI |
| `#276` | Last-mile wiring: dual benchmark counterfactual (`#224`), per-ticker backtest spreads (`#225`), drift alert → Journal shortcut (`#247`) | `5727017` | UI + Engine |
| `#274` | `MarketDataSnapshot` (`snap_<hex>`) pinning across 14 studio exports & Journal restatement warnings | `5c8a648` | UI + Engine |

---

## 1. Dashboard Grid Sizing & Chart Clamp (`#217`, `#219`, `#222`)

Open **Portfolios → Optimizer** (`Portfolio Optimization Studio`).

- [ ] **Initial card proportions:** Inspect **Efficient Frontier**, **Asset Correlation Matrix**, **Portfolio Transition**, and **Factor Exposure** cards. Confirm none are clipped vertically, squashed horizontally, or overflowing.
- [ ] **Change grid columns / row height:** Open Display Settings and change the grid column count or row height. Confirm **Auto-Fit** runs automatically and cards reflow cleanly without overlapping.
- [ ] **Manual resize + Auto-Fit / Reset:** Drag a card edge to resize it, then click **Auto-Fit** and **Reset** in the grid toolbar. Confirm cards snap back to clean proportional dimensions with no gaps or overlaps.
- [ ] **Narrow chart clamp guard:** Narrow the window (or drag **Efficient Frontier** very narrow) so chart width approaches label width. Confirm the terminal logs **zero** `ArgumentError` / `double.clamp` exceptions in `drawChartGridAndAxes`.

---

## 2. Optimizer FF6 Momentum Bug Fix (`4d8bc72`)

Open **Portfolios → Optimizer** (`Portfolio Optimization Studio`).

- [ ] Select at least 2 tickers with overlapping history and locate the **FF6 Factor Exposure Check (Provided vs. Optimal)** card.
- [ ] Confirm the card **renders** (previously failed silently) with columns `Factor / Metric`, `Provided`, `Optimal`, and `Tilt Δ`.
- [ ] Confirm the **Momentum (MOM)** row displays finite numeric betas (no `NaN`, no `UMD` label).
- [ ] Check the card height inside the dashboard grid so all rows fit without clipping or awkward scrolling.

---

## 3. Hypothesis & Event Journal (`#224`)

Click **Journal** on the left navigation rail (top-level domain promoted from Markets).

### Navigation & Creation
- [ ] Confirm the 5-tab `SegmentedButton` (`Queue`, `New Thesis`, `Calibration`, `Friction Lab`, `Runs & Diff`) fits cleanly on desktop without wrapping or clipping.
- [ ] Open **`New Thesis`** tab.
- [ ] Click the search icon (`manage_search`) on **Tickers**, **Bench**, and **CF (opt)** fields. Confirm the dual-panel `TickerPickerDialog` opens (Market DB / loaded tickers on left, saved portfolios on right) and stays open when multi-selecting tickers.
- [ ] Enter a ticker (e.g., `SMH`, or load a saved portfolio), set a recent **As-Of Date**, and click **Auto-Pull Macro & News**.
  - [ ] Confirm macro chips appear (`VIX`, `SPY 1M`, `SPY 3M`, `10Y`) when Market DB has data.
  - [ ] Confirm ticker news headlines and/or recent SEC filings (8-K / 10-Q / 10-K) populate.
  - [ ] Remove an irrelevant article and manually add a note/article; confirm the curated list updates cleanly.
- [ ] Test **Auto-Pull Macro & News** with a **backdated** As-Of Date (older than 5 days). Confirm today's live RSS news is skipped rather than stamped onto the past thesis.
- [ ] Fill **Event / Thesis Summary**, **Reasoning**, **Invalidation Rule**, optional sizing/exit fields, and save. Confirm it switches back to **`Queue`** and the locked thesis card appears.

### AI Round-Trip & JSON Import
- [ ] On **`New Thesis`**, click **Copy AI Prompt**. Paste into a text editor (or AI chat) and confirm it outputs valid JSON instructions for `tool: "hypothesis_journal"` including optional `counterfactualTicker`.
- [ ] Copy a JSON response (raw JSON or wrapped in a ```` ```json ```` code fence), open **`⋮` → JSON I/O → Import JSON**, paste it, and click **Apply JSON / Token**.
- [ ] Confirm it imports cleanly without `FormatException` (and try pasting plain prompt prose with no JSON to verify a clear error message appears instead of crashing).
- [ ] Click **Load Example** on the **Import JSON** tab and apply; confirm the example thesis imports without duplicating on a second apply.

### Due Badge, Batch Eval, Review & Calibration
- [ ] Log a thesis with a past **As-Of Date** (e.g., > 90 days ago, `63d` horizon). Confirm the **Journal** rail icon badge increments to show the due count.
- [ ] On **`Queue`**, filter by **Due for Review**, then click **Evaluate Due (N)**. Confirm Market DB preview banners populate with Gross return, Net Excess, and estimated friction bps.
- [ ] Click **Review** on a thesis, tap **Auto-Evaluate from Market DB**, confirm return fields + max drawdown + trading days auto-fill, add a post-mortem note, and save. Confirm the original thesis text remains immutable while the review appends below.
- [ ] Open the **`Calibration`** tab. Confirm summary KPIs (`Reviewed`, `Hit Rate`, `Overconf. Gap`, `Brier Score`, `Avg Gross Excess`, `Avg Net Excess`) and bucket cards (`By Macro Regime (VIX)`, `By Confidence (1–5)`, `By Category`, `By Horizon (Trading Days)`, `By Decision`) render accurately.

### Cross-Studio Shortcuts
- [ ] Confirm the book icon (`Log thesis to Hypothesis Journal`) opens the compact modal pre-filled with active context on:
  - **Portfolios → Backtest**
  - **Portfolios → Optimizer**
  - **Portfolios → Drift Alerts** (see Section 7c below)

---

## 4. Trading Friction & Friction Lab (`#225`)

Open **Journal → `Friction Lab`**.

- [ ] Adjust **Notional ($)**, **From / To** tickers & liquidity tiers (`Ultra-Liquid ETF`, `Large ETF / Stock`, `Mid-Cap / Sector ETF`, `Small / Niche ETF`, `Custom`), expected gross edge %, and horizon years.
- [ ] Toggle account type between **Tax-Advantaged** and **Taxable**, set unrealized gain %, and toggle **Long-Term** vs **Short-Term**. Confirm tax drag updates and verdict transitions appropriately (`Swap` / `Marginal` / `Hold`).
- [ ] Toggle exit round-trip option and confirm total friction bps and breakeven edge increase.

---

## 5. Run Journal, Universal Pin Run & Side-by-Side Diff (`#273`)

- [ ] Open **Simulation → Monte Carlo** (or **Portfolios → Backtest**).
- [ ] Open **`⋮` → JSON I/O → Export JSON**. Enter a thesis note in the inline field and click **Pin Run**. Confirm button reflects pinned state.
- [ ] Reopen the same dialog and verify the pinned state and saved note reload automatically.
- [ ] Change one parameter (e.g., horizon, rebalance frequency, or volatility), open **`⋮` → JSON I/O → Export JSON**, enter a second note, and click **Pin Run**.
- [ ] Navigate to **Journal → `Runs & Diff`**.
  - [ ] Confirm both pinned runs appear with counts, tool filter, **Auto-log runs** toggle, and **Clear Unpinned**.
  - [ ] Click **Set A** on Run 1 and **Set B** on Run 2. Confirm the side-by-side diff table shows `Field`, `Before`, `After`, and `Delta`, plus any added/removed warning chips (`+warn:` / `-warn:`).
  - [ ] *(Cross-tool guard)* Try comparing runs from two different tools; confirm the mismatch guard handles it cleanly instead of crashing.
  - [ ] Test editing a run note, copying its compact token, promoting an unpinned entry to pinned, and clicking **Use as Evidence** (confirm it switches to **`New Thesis`** with the run chip attached).
- [ ] Save a thesis with an attached run, then on **`Queue`** click the `runId` chip on the card. Confirm it jumps straight to **`Runs & Diff`**.

---

## 6. Investment Committee Memo — Markdown & Roboto PDF (`#275`)

Open **Journal → `Queue`** on a thesis that ideally has macro context, data points, articles, a linked run, and at least one review.

- [ ] Click **IC Memo → Copy Markdown**. Paste into a Markdown viewer and verify all 8 sections render cleanly:
  1. Thesis Snapshot (incl. ID, dates, benchmark, counterfactual, snapshot ID)
  2. Thesis & Invalidation
  3. Sizing, Exit Rules & Friction
  4. Macro Context (As-Of Snapshot)
  5. Quantitative Observations
  6. Evidence: News & SEC Filings (clickable Markdown links + excerpts)
  7. Linked Model Runs (audit status, outputs, warnings, replay token — or `not found in local Run Journal` for missing IDs)
  8. Post-Mortem Reviews
- [ ] Click **IC Memo → Save Markdown (.md)** and verify the saved file opens cleanly with escaped table pipes.
- [ ] Click **IC Memo → Save PDF (.pdf)** and open the exported PDF in **Preview** (or browser PDF viewer).
  - [ ] Confirm **Roboto** (proportional) and **Roboto Mono** (code/replay tokens) render cleanly with zero missing-glyph boxes (`Δ`, `—`, `•`, `%`, `$`).
  - [ ] Confirm tables have crisp borders/padding, URLs are clickable annotations, and multi-page memos show running headers on pages 2+ and `Page X of Y` footers.

---

## 7. Last-Mile Wiring Gaps (`#276`)

### 7a. Dual Benchmark / Counterfactual (`#224`)
- [ ] In **Journal → `New Thesis`** (and in the Quick-Log modal), verify the **Bench** + **CF (opt)** fields sit cleanly side by side (e.g., `Bench: SPY`, `CF (opt): SGOV`).
- [ ] Save a thesis with `CF = SGOV` (use a past date with Market DB coverage so it can be evaluated). Confirm the Queue card shows `vs SPY` and `CF SGOV`.
- [ ] Open **Review** on that thesis and confirm a third field **`SGOV Counterfactual Return (%)`** appears. Click **Auto-Evaluate from Market DB** and verify all three returns fill.
- [ ] Save the review and verify the Queue card displays **`vs CF (SGOV): ...`** and **`Calibration`** displays **`Beat Counterfactual`** and **`Avg vs CF (1)`** KPI tiles.
- [ ] Export **IC Memo → Copy Markdown** and confirm `| Counterfactual | \`SGOV\` |` and `Counterfactual Return (SGOV)` appear.

### 7b. Per-Ticker Liquidity Tier / Half-Spreads (`#225`)
Open **Portfolios → Backtest** → sidebar **`Settings`** → **Implementation Friction**.
- [ ] Confirm helper text clarifies `Rebalance Cost` is the flat round-trip fallback while per-ticker overrides set one-way half-spread bps.
- [ ] Toggle **Use Per-Ticker Half-Spreads** on. Confirm one row appears per active holding with a pre-assigned `LiquidityTier` dropdown (`Ultra-Liquid ETF (1 bps)`, `Large ETF / Stock (3 bps)`, etc.).
- [ ] Switch one holding to **Custom bps**, enter a high spread (e.g., `50`), and confirm backtest ending balance / CAGR drops compared to `0 bps`.
- [ ] Switch rebalancing to **Monthly** or toggle off/on; confirm metrics update immediately (cache invalidates cleanly).
- [ ] Open **`⋮` → JSON I/O → Export JSON** and confirm `perTickerHalfSpreadBps` appears when toggled on and is **omitted** when toggled off.
- [ ] Re-import that JSON (via **Import JSON**) and verify the toggle, tiers, and custom bps values restore properly.

### 7c. Drift / Regime Alert → Journal Shortcut (`#247`)
Open **Portfolios → Drift Alerts**.
- [ ] Note that on initial load, `60/40 Classic` matches its target weights (in-band). Verify **Log Rebalance Check** is hidden on the green banner, while the header book icon remains enabled.
- [ ] Drag a holding's **Current Live Weights (%)** slider past `±5%` (or drag **Curr. Drawdown** below the floor / **Eq/Bond Corr** above limit).
- [ ] Confirm the banner flips to warning/critical and displays the **Log Rebalance Check** button.
- [ ] Click **Log Rebalance Check** and confirm **Log Thesis to Journal** opens pre-filled with:
  - Breached ticker(s) and benchmark
  - Summary: `Drift alert on ...: N breach(es) (...)`
  - Reasoning containing alert messages, proposed BUY/SELL trades, and estimated tax drag (test switching Account Type to **Taxable** to verify tax drag appears too)
  - Decision automatically set to **Swap** for allocation breaches (or **Watch** for macro-only breaches)
- [ ] Save the thesis and confirm it appears on **Journal → `Queue`** with the structured breached data points attached.

---

## 8. `MarketDataSnapshot` Pinning & Restatement Warnings (`#274`)

### 14 Data-Backed Studio Exports
Check **at least 3–4** of these studios (full list: `portfolio_backtest`, `portfolio_optimizer`, `factor_regression`, `capm_regression`, `black_litterman`, `efficient_frontier`, `pca`, `tactical_allocation`, `asset_analytics`, `asset_correlation`, `fund_screener`, `manager_performance`, `dca_comparator`, `monte_carlo` when historical returns are populated):
- [ ] Open **`⋮` → JSON I/O → Export JSON**.
- [ ] Confirm `dataSnapshotId` contains a real `"snap_..."` 16-hex-char hash (no longer missing / `unpinned (live)`).
- [ ] Verify the **Assumption Audit** section inside Export JSON no longer flags `unpinned_data_snapshot` for those studios.
- [ ] *(Optional)* On `monte_carlo`, clear workspace tickers so no historical annual returns are computed and confirm `dataSnapshotId` stays omitted / `null`.

### Journal Thesis Pinning & Restatement Detection
- [ ] Log a new thesis in **Journal → `New Thesis`** (or via Quick-Log) using tickers present in your local Market DB (e.g., `SPY` / `VOO`).
- [ ] Confirm the saved thesis card on **`Queue`** displays a compact monospace `snap_...` badge chip.
- [ ] Export **`Queue` → `⋮` → Export CSV** and confirm the `dataSnapshotId` column is populated.
- [ ] Export **IC Memo → Copy Markdown** and confirm `| Data Snapshot | \`snap_...\` |` appears in **Thesis Snapshot** (and inside **Post-Mortem Reviews** after running **Auto-Evaluate from Market DB**).
- [ ] *(Restatement check — optional)* Export the Journal JSON, change a thesis's `dataSnapshotId` to `"snap_0000000000000000"` with a new `id`, re-import it, and run **Evaluate Due** or **Auto-Evaluate from Market DB** in the Review dialog. Confirm:
  - An amber snapshot mismatch warning appears showing pinned vs current short IDs.
  - A warning entry is recorded in **Dev Inspector** (`DiagnosticsLog`, source `JOURNAL`).
  - Appending the review records the *current* review-window `dataSnapshotId` without overwriting the thesis's original pinned ID.

---

## 9. Engine-Only Issues (Verify via Terminal Tests)

These five quant engines have no dedicated UI tabs yet — run their unit tests to verify math, edge cases, and performance:

```bash
cd multiplatform && flutter test \
  test/tail_risk_engine_test.dart \
  test/regime_switching_engine_test.dart \
  test/dynamic_withdrawal_engine_test.dart \
  test/factor_xray_engine_test.dart \
  test/synthetic_benchmark_engine_test.dart \
  -r compact
```

- [ ] **`#238`** (`tail_risk_engine_test.dart`) — Cornish-Fisher VaR/CVaR, bootstrap, and copulas pass.
- [ ] **`#234`** (`regime_switching_engine_test.dart`) — Staged Markov regime-switching stress tests pass.
- [ ] **`#236`** (`dynamic_withdrawal_engine_test.dart`) — Sequence-of-returns, dynamic guardrails & mortality tables pass.
- [ ] **`#237`** (`factor_xray_engine_test.dart`) — 2-stage factor exposure X-ray & ETF overlap engine pass.
- [ ] **`#242`** (`synthetic_benchmark_engine_test.dart`) — Staged synthetic benchmark builder engine pass.

---

## 10. Full Regression Suite

Run both full suites from the repo root when you finish visual QA:

```bash
cd multiplatform && flutter analyze && flutter test
```

```bash
cd .. && npm test
```

- [ ] `flutter analyze` clean (note: 3 pre-existing local-underscore `info` lints in `test/envelope_adapter_roundtrip_test.dart` are unrelated).
- [ ] Full `flutter test` suite passes.
- [ ] Web `npm test` suite passes (if web root was touched).

---

## Notes / Bugs Found During QA

| Section / Issue | Steps to Reproduce | Expected vs Actual | Screenshot / Log |
| --- | --- | --- | --- |
| | | | |
