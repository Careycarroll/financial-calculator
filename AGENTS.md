# AGENTS.md — working with this repo

Rules for any AI agent working in `financial-calculator`.

---

## Environment & Stack
- **OS / Shell:** macOS, `zsh`, Flutter/Dart (`multiplatform/`, Dart SDK `^3.14.0`).
- **Active App (`multiplatform/`):** Flutter targeting `macos/`, `web/`, and `android/` (`ios/` is not currently scaffolded).
  - **7** navigation domains (`studioDomains`), **34** always-on `StudioTool` entries + **2** debug-gated (`template-gallery`, `dev-inspector`).
  - **28** `StudioScaffold` screens wired with `jsonIoButton`, **29** `*_engine.dart` files (+ `monthly_return_aggregator.dart`, `csv_ticker_parser.dart`), **24** JSON engine adapters (+ **5** internal/library-only engines), and **71** `*_test.dart` files.
- **Legacy Archive (`legacy/`):** Archived vanilla ES-module JS / Canvas web app (read-only reference unless explicitly asked to touch it).
- **Headless CLI / MCP:** Pure-Dart CLI & stdio MCP server at `multiplatform/bin/financial_calc_cli.dart` (native bundle via `dart build cli -t bin/financial_calc_cli.dart` under `multiplatform/build/cli/macos_arm64/`).
- **GitHub CLI:** `gh` is installed and authenticated, but use it sparingly (see Token & Tool Efficiency).

---

## Token & Tool Efficiency
- **Avoid high-token-consumption tasks** such as verbose `gh` CLI calls (`gh issue list`, `gh pr view`, bulk loops, or polling) unless explicitly requested.
- **Prefer local `git` commands** (`git status`, `git diff --stat`, `git commit`, `git push`) over `gh` API/GraphQL calls when possible.
- **Filter noisy test output** when inspecting results (e.g., `flutter test -r compact`).
- **Offload token-heavy commands to the user's terminal** unless explicitly asked to run them:
  - Full builds & dev servers (`flutter build web`, `flutter build macos`, `flutter run ...`).
  - Full test suites (`flutter test`) — run targeted `flutter analyze` and targeted test files; let the user run full suites and report failures.
  - Dependency/scaffolding commands (`flutter pub add/get`, `flutter create`, `flutter doctor`).
  - Branch/PR/issue workflows — provide ready-to-run commands. When providing `gh` commands to review issues, always include comments (`gh issue view <num> --comments` or `--json number,title,body,comments`).

---

## Read Real Shapes Before Writing Code
- Never infer a field name, JSON key, function signature, color token, or file path from memory. Read the actual module first.
- If modifying `legacy/portfolio-optimization/`, keep `index.html` and `efficient-frontier.html` in sync.

---

## Reusable Studio Patterns (`multiplatform/lib/`)
- **Studio controls toggle:** `StudioScaffold` (`widgets/studio_templates.dart`) owns the hover-reveal `_EdgeCollapseHandle` (`<` on the panel's right edge; `>` flush to the left rail when collapsed).
- **Studio 3-dot menu (`⋮`) & chrome:** `StudioScaffold` enforces 5 fixed slots: (1) Hide/Show Controls, (2) `jsonIoButton`, (3) `exportButton`, (4) `marketDbButton` (defaults to `TickerImportButton`), (5) `portfoliosButton` (defaults to `PortfolioPickerButton`). Always call `StudioScaffold.clearActiveChrome()` on navigation switches so cached `IndexedStack` studios never leave stale `⋮`/`?` chrome behind on non-`StudioScaffold` views. Put studio tab `SegmentedButton`s in `sections`, not `headerActions`.
- **Ticker picker:** `TickerUniverseBar` opens the dual-panel `TickerPickerDialog` (`widgets/ticker_picker_dialog.dart`): Market DB (`listMarketDbTickers()`) + loaded/imported/indexed search on the left and `PortfolioStore` saved portfolios on the right.
- **Market DB & return integrity:**
  - `MarketDb.configurePragmas` sets `PRAGMA busy_timeout = 5000` and `PRAGMA journal_mode = WAL` (writable DBs) via `rawQuery`, and caches `_hasAdjFallbackCol` per connection (left `null` if `daily_prices` does not exist yet). Call `invalidateMarketDbCache()` after DB creation, sync, or universe changes.
  - Both UI (`market_db_loader_io.dart`) and CLI/MCP (`cli/tool_runner.dart`) share pure-Dart `aggregateDailyToMonthlyReturns` (`engine/monthly_return_aggregator.dart`) to guard incomplete trailing months identically and preserve raw `YYYY-MM-DD` `asOfDate` cutoffs.
  - `SyncService` (`features/investment_db/data/sync_service.dart`) stays 100% pure Dart (use callbacks like `onAutoBackfill`), retries transient `429`/`5xx`/network errors with `Retry-After`, and triggers atomic `DELETE` + `range=max` replacement on split/dividend `adj_close` restatements (`> 1e-4`).
- **JSON I/O, adapters & watchdogs:**
  - Envelope: `models/tool_io_envelope.dart` (`ToolIoEnvelope`, `ToolWarning`, `ToolWarningCodes`, `computeRunId`, `canonicalJsonEncode`, optional `seed`/`dataSnapshotId`/`asOfDate`/`provenance`).
  - Validation & limits: `models/tool_validation.dart`, `models/engine_execution_limits.dart`, `models/market_data_snapshot.dart` (`snap_<hex>`).
  - Run journal & diffing: `models/run_diff.dart` + `services/run_journal_service.dart` (`v2` storage: lossless `z1:` on IO, plain JSON on Web, `v1->v2` migration, fault-isolated decode, 4 MB soft-quota meter, explicit error surfacing).
  - Engine adapters (`engine/adapters/`): **24** pure-Dart adapters covering all headless CLI/MCP calculation engines (original 7 + Wave 4A scalar 8 + Wave 4B `pca`, `tactical_allocation`, `manager_performance`, `trading_friction` + Wave 4C `dynamic_withdrawal`, `regime_switching`, `tail_risk`, `synthetic_benchmark`, `factor_xray`) — **every adapter must call `NumericWatchdog.scanOutputs(...)`** (enforced by `test/numeric_watchdog_adapters_test.dart`). Five `*_engine.dart` files remain internal/library-only (`econ_cost_engine.dart`, `hypothesis_evaluation_engine.dart`, `optimization_engine.dart`, `screener_engine.dart`, `timeseries_engine.dart`; documented in `models/tool_schema_registry.dart`).
  - Shared UI: `ToolJsonIoButton` / `showToolJsonIoDialog` (`widgets/tool_json_io_dialog.dart`).
- **Performance & testing standards:**
  - Split expensive calculations into memoized stages keyed only by dependent inputs; prefer closed-form math when valid; avoid envelope overhead inside hot loops.
  - Register every new studio in `buildStudioTools()` (`navigation/studio_registry.dart`) so `test/studio_menu_and_export_smoke_test.dart` auto-checks its 5-slot menu, JSON I/O round-trip, and `ExportPayload`.
  - Add compact-token replay parity tests in `test/envelope_adapter_roundtrip_test.dart` for new engine adapters, and headless edge-case checks in `test/studio_edge_cases_stress_test.dart` for new complex studios/widgets.
- **Diagnostics & jank tracing:**
  - Wrap heavy calls in `PerfTimer.measure(...)` / `PerfTimer.measureAsync(...)` (no-ops in release).
  - Route notable events and recoverable storage/decode failures through `DiagnosticsLog.instance.log(...)` / `DiagnosticsLog.reportRecoverable(...)` (do not duplicate tag name in `source`; keep pure-Dart modules decoupled from Flutter).
  - After one speculative lag/stutter fix fails, add debug-gated traces (`kDebugMode || bool.fromEnvironment('DEV_TOOLS', defaultValue: false)`) with `mirrorToConsole = false` and collect lines from **Dev Inspector → Live Stream → Copy**. Keep high-frequency gestures out of parent `setState()`.

---

## Command & Git Workflow
- **Chain gated commands with `&&`** so validation failures stop commits/pushes:
  ```bash
  flutter analyze && flutter test && git add <files> && git commit -m "..."
  ```
- **Standard delivery flow (solo dev):** Commit and push directly to `main`. Leave unrelated pre-existing working tree changes unstaged. Never leave uncommitted work across turns.
- **Commit messages:** Explain **why** and what broke or changed, not just a list of files.

---

## Reporting Findings
When a check reveals a problem:
1. State what is broken in one line before any explanation.
2. Separate *your* bugs from pre-existing ones explicitly.
3. Correct earlier numbers or claims plainly if they turn out wrong.
4. Recommend one option with its tradeoff in a sentence — do not pad.
