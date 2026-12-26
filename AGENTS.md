# AGENTS.md — working with this repo

Rules for any AI agent working in `financial-calculator`.

---

## Environment & Stack
- **OS / Shell:** macOS, `zsh`, Node.js (`npm test` runs all 30 engine & UI test suites).
- **Architecture:** Pure vanilla ES modules, HTML5 Canvas, and CSS — zero external runtime libraries (web root), plus Flutter/Dart in `multiplatform/` (macOS & Web).
- **GitHub CLI:** `gh` is installed and authenticated, but use it sparingly (see Token & Tool Efficiency).

---

## Token & Tool Efficiency
- **Avoid high-token-consumption tasks** such as running verbose `gh` CLI commands (`gh issue list`, `gh pr view`, bulk `gh issue create` loops, or polling `gh` status) unless explicitly requested by the user.
- **Prefer local `git` commands** (`git status`, `git diff --stat`, `git commit`, `git push`) over `gh` API/GraphQL calls when possible.
- **Filter noisy test output** when inspecting results (e.g., `npm test 2>&1 | grep -E 'PASS|FAIL|Error|✓|❌'`), and keep command outputs concise.
- **Offload token-heavy commands to the user's terminal** unless explicitly asked to run them:
  - Full builds & dev servers (`flutter build web`, `flutter build macos`, `flutter run ...`).
  - Full test suites (`flutter test`, `npm test`) — write tests and run targeted `flutter analyze` or filtered checks when needed; let the user run full suites and report failures.
  - Dependency/scaffolding commands (`flutter pub add/get`, `flutter create`, `flutter doctor`).
  - `git` and `gh` branch/PR/issue workflows — provide ready-to-run commands for the user to execute in terminal. When providing `gh` commands to review issues, always include comments (e.g., `gh issue view <num> --comments` or `--json number,title,body,comments`).

---

## Read Real Shapes Before Writing Code
- Never infer a field name, DOM ID, JSON key, function signature, or file path from memory. Read the actual module or HTML file first.
- Check both `portfolio-optimization/index.html` and `portfolio-optimization/efficient-frontier.html` when touching Efficient Frontier UI — they must stay in sync.

---

## Reusable Studio Patterns (`multiplatform/lib/`)
- **Studio controls toggle:** `StudioScaffold` in `widgets/studio_templates.dart` owns the hover-reveal `_EdgeCollapseHandle` (`<` on the panel's right edge inside the corner curve; `>` flush to the left rail when collapsed, with `left: 0` on both `SingleChildScrollView` and `RepaintBoundary` padding).
- **Studio 3-dot menu (`⋮`):** `StudioScaffold` enforces 5 fixed slots in order: (1) Hide/Show Controls (disabled only when `sidebar == null`), (2) `jsonIoButton`, (3) `exportButton` (disabled only when `buildPayload == null`), (4) `marketDbButton` (defaults to always-enabled `TickerImportButton`), (5) `portfoliosButton` (defaults to always-enabled `PortfolioPickerButton`, with `onLoadPortfolio` optional so Load disables when omitted). Put studio tab `SegmentedButton`s in `sections`, not `headerActions`.
- **Ticker picker:** All 14 studios use `TickerUniverseBar` (including Monte Carlo's **Holdings** tab). Its `Icons.manage_search` button opens the dual-panel `TickerPickerDialog` (`widgets/ticker_picker_dialog.dart`): Market DB (`listMarketDbTickers()`) + loaded/imported/indexed multi-select search on the left (stays open after adding) and `PortfolioStore` saved portfolios on the right.
- **JSON I/O & deterministic adapters:**
  - Envelope schema: `models/tool_io_envelope.dart` (`ToolIoEnvelope`, `ToolWarning`, `ToolWarningCodes`, `schemaVersion: 1`, `engineVersion`, `runId` via pure-Dart 64-bit FNV-1a `computeRunId`, `canonicalJsonEncode`, optional `seed` / `dataSnapshotId`).
  - Validation & limits: `models/tool_validation.dart` (`ToolErrorCodes`, `ToolValidationException`, `ToolValidation.normalizeRate` / `validateWeightsSum` / `validateDateRange` / `requirePositive` / `requireNonNegative`), `models/engine_execution_limits.dart` (`EngineExecutionLimits`), `models/market_data_snapshot.dart` (`MarketDataSnapshot.freeze` + `snap_<hex>` hashing).
  - Run journal & diffing: `models/run_diff.dart` (`RunDiff.compare`) and `services/run_journal_service.dart` (`RunJournalService`, deduplicated by `runId`, `pinRun` + optional auto-log capped at 200 unpinned entries).
  - Auto-import & fast sync skip: `features/investment_db/data/auto_import_service.dart` (`AutoImportService`, non-blocking startup sync wired in `main.dart` Settings) and `features/investment_db/data/sync_service.dart` (`skipRecent` / `recentThreshold`, `skipped` count).
  - Engine adapters (`engine/adapters/`): `monte_carlo`, `dca`, `portfolio_backtest`, `black_litterman`, `portfolio_optimizer`, `capm`, `factor_regression` (all emit structured `ToolWarning`s; `black_litterman` and `dca` use `ToolValidation`).
  - Shared UI: `ToolJsonIoButton` / `showToolJsonIoDialog` (`widgets/tool_json_io_dialog.dart`), wired into all 14 studios' `headerActions` (`⋮` menu) with `kToolExampleInputs` and a **Load Example** button.
  - Tests: `test/tool_io_envelope_test.dart`, `test/monte_carlo_json_adapter_test.dart`, `test/tool_io_golden_test.dart`, `test/run_diff_test.dart` (use `package:financial_calculator/...` imports).
- **Performance & new-studio standards:**
  - **Staged / memoized pipelines:** Split expensive calculations into cached stages keyed *only* by the inputs each stage depends on (e.g., cache unit-balance, zero-inflation simulated results so balance/inflation sliders only scale/deflate in `O(1)`).
  - **Simpler/exact math first:** Prefer closed-form analytical equations or exact scaling identities when valid (e.g., lognormal wealth for `parameterized` sweeps with no cashflows) instead of re-running Monte Carlo loops.
  - **No envelope overhead in hot loops:** For grids/sweeps, call core engine functions directly with unused heavy flags disabled (e.g., `computeSwrTargets: false`) instead of wrapping every cell in `ToolIoEnvelope` hashing and small LRU caches.
  - **Auto-tested registration:** Register every new studio in `buildStudioTools()` (`navigation/studio_registry.dart`) so `test/studio_menu_and_export_smoke_test.dart` automatically checks its 5-slot menu, JSON I/O token round-trip, and `ExportPayload`.
  - **Simulated UI & adapter test coverage:** Whenever adding a new engine adapter, add a compact-token replay parity test in `test/envelope_adapter_roundtrip_test.dart`. Whenever adding a new complex studio or shared widget, add headless edge-case checks (1.35× text scale, empty/unresolved state, partial/malformed inputs, unmount safety) in `test/studio_edge_cases_stress_test.dart`.
  - **Debug & perf instrumentation:** Wrap heavy engine/grid/data calls in `PerfTimer.measure(...)` / `PerfTimer.measureAsync(...)` (no-ops in release) and log notable events or errors via `DiagnosticsLog.instance.log(source, message, tag: ..., isError: ...)` so they surface in `DevInspectorScreen` (enabled in debug builds or `--dart-define=DEV_TOOLS=true`). Do not duplicate the tag name in `source`.
  - **Diagnose jank/stutter with Dev Inspector before guessing:** After one speculative fix fails to resolve lag, stutter, or snap-back, add low-noise tracing gated on `kDebugMode || bool.fromEnvironment('DEV_TOOLS', defaultValue: false)` to `DiagnosticsLog` (gesture burst starts/first few events, inter-event gaps, camera/state sync & echo transitions, slow `paint()`/`build()` timings, and `SchedulerBinding.instance.addTimingsCallback` `build`/`raster`/`total` spikes) and have the user copy lines from **Dev Inspector → Live Stream → Copy**. Keep `mirrorToConsole = false`, and keep high-frequency gestures out of parent `setState()` (use `ChangeNotifier` + `CustomPainter(repaint:)` and `ValueNotifier`s).

---

## Command & Git Workflow
- **Chain gated commands with `&&`** so any validation failure stops the chain before committing, pushing, or merging:
  ```bash
  npm test && git add <files> && git commit -m "..."
  ```
- **Standard delivery flow (solo dev):** Commit and push directly to `main` (no feature branches or PRs needed). Leave unrelated pre-existing working tree changes unstaged.
- Never leave uncommitted work across turns.
- **Commit messages:** Explain **why** and what broke or changed, not just a list of files.

---

## Reporting Findings
When a check reveals a problem:
1. State what is broken in one line before any explanation.
2. Separate *your* bugs from pre-existing ones explicitly.
3. Correct earlier numbers or claims plainly if they turn out wrong.
4. Recommend one option with its tradeoff in a sentence — do not pad.
