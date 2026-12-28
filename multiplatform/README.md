# financial_calculator (`multiplatform/`)

Flutter/Dart workstation for portfolio analytics, factor modeling, retirement planning, local Market DB research, and deterministic headless execution.

## Supported Platforms

- **macOS** (`macos/`) — Full local SQLite Market DB + sync pipeline, desktop layouts, native CLI/MCP bundle.
- **Web** (`web/`) — Deployed via GitHub Pages (`.github/workflows/deploy-pages.yml`). Local SQLite setup/sync is desktop/mobile-only.
- **Android** (`android/`) — Release APK built in CI (`.github/workflows/build-android.yml`).
- **iOS** — *Not currently scaffolded* (`ios/` directory is absent).

## Local Development

```bash
cd multiplatform
flutter pub get
flutter run -d macos    # desktop (supports Market DB + sync)
flutter run -d chrome   # web
```

Pass `--dart-define=DEV_TOOLS=true` to show **Dev Inspector** and **Template Gallery** in profile/release builds (enabled automatically in debug mode).

## Checks & Tests

```bash
cd multiplatform
flutter analyze
flutter test
```

CI runs `flutter analyze` and `flutter test` across Web (`deploy-pages.yml`), Android (`build-android.yml`), and macOS (`build-macos.yml`).

## Android Release & Signing

CI builds an unsigned/debug-signed APK artifact (`financial-calculator-android-apk`) for verification. To publish a signed release build:

1. Generate a keystore (`keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`).
2. Store credentials outside git (`android/key.properties` or GitHub Actions secrets) and configure `signingConfigs.release` in `android/app/build.gradle.kts`.
3. Build with `flutter build apk --release` (or `flutter build appbundle --release` for Play Store).

## AI Assistant (BYOK), Keychain & External AI Workflow

- **Keychain-only secrets:** FRED and BYOK AI provider keys are stored strictly in OS Keychain / Android Keystore via `SecureKeyStore` (no `.env` fallback; disabled on Web builds; excluded from workspace backups). Manage both inline under **Settings → AI & Keys**.
- **In-app Ask AI drawer (`Cmd/Ctrl+J`):** Left-rail non-blocking right-side drawer (`>= 960 px`, modal fallback below `960 px`) supporting **Google Gemini**, **OpenAI**, **Anthropic**, **Ollama (Local)**, and **OpenAI-Compatible** endpoints with **Fetch Models** discovery.
  - **`Off / Fast / Tools` modes:** Switch cleanly between chat-only, single-shot deterministic grounding (quota-saving), and multi-round native tool/function calling across all **29** engines, `run_pipeline`, verification helpers, and read-only Market DB/workspace stores (with live progress, **Stop** cancel, and expandable tool-call trace chips).
  - **Free-tier guardrails:** `AiUsageTracker` tracks device-local daily aggregate requests/tokens (`fc_ai_usage_v1`, zero prompts or keys stored), caps history/grounding/output tokens, parses Gemini `RetryInfo` / `QuotaFailure` and OpenAI/Anthropic rate-limit headers, and surfaces non-blocking soft warnings + `429` cooldown countdown banners with official dashboard links.
- **Zero-API External AI Brief:** On **Home → Getting Started** (or `Cmd/Ctrl+K → Investing Objective & External AI Brief`), configure an investing objective, opt into specific non-secret workspace snapshots, copy/download a goal-scoped Markdown Master Prompt for any external AI, and paste returned `ToolIoEnvelope` or `Pipeline` JSON straight back into **Paste AI Plan / JSON**.
- **Per-studio `ⓘ` info strip:** Every `StudioScaffold` studio exposes an inline `ⓘ` toggle next to `?` showing a concise purpose, 3 numbered steps, **Load Example**, and **Next Studio** chips.

## Headless CLI & MCP Server (`#231`, `#284`, `#317`, `#318`)

All **29** deterministic engine adapters plus **14** read-only utility tools (`audit_envelope`, `diff_runs`, `cross_engine_sanity`, `render_memo`, `encode_token`, `decode_token`, `list_tickers`, `get_series_provenance`, `get_fred_series`, `get_events`, `list_saved_portfolios`, `get_due_hypotheses`, `get_run_journal`, `run_pipeline`) run directly in pure Dart without launching the Flutter UI. Passing `--allow-writes` to `mcp` additionally exposes **2** audit-gated staging tools (`draft_hypothesis`, `pin_run`):

```bash
cd multiplatform
dart run bin/financial_calc_cli.dart list --pretty
dart run bin/financial_calc_cli.dart run portfolio_backtest --as-of 2022-12 --memo
dart run bin/financial_calc_cli.dart pipeline --input recipe.json --memo
dart run bin/financial_calc_cli.dart mcp --db /path/to/market_data.db
```

Optional environment variables: `FC_MARKET_DB`, `FC_FACTOR_DATA`, `FC_DATA_DIR`, `FC_PREFS_JSON`, `FC_MCP_INBOX`.

For fast (~10 ms) MCP startup, build a local native CLI bundle (required on Dart 3.14+ because `sqflite_common_ffi` uses `sqlite3`/`objective_c` build hooks, so `dart build cli` replaces `dart compile exe`):

```bash
cd multiplatform && dart build cli -t bin/financial_calc_cli.dart
```

This writes the executable and its bundled dynamic libraries under `multiplatform/build/cli/macos_arm64/bundle/` (keep `bin/` alongside `lib/`).

Example MCP client config (`mcpServers`):

```json
{
  "financial-calculator": {
    "command": "/ABSOLUTE/PATH/TO/multiplatform/build/cli/macos_arm64/bundle/bin/financial_calc_cli",
    "args": ["mcp", "--db", "/ABSOLUTE/PATH/TO/market_data.db"]
  }
}
```
