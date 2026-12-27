# Read-Only Web Mode Options for Market DB Studios (`#290`)

The 5 Market DB studios (`Markets`, `Spike Attribution`, `Stress Lab`, `Econ Reports`, `FRED Calendar`) rely on local SQLite (`market_data.db`) via `sqflite` / `sqflite_common_ffi`, which is unavailable in Flutter Web builds (`kIsWeb`).

## Option Comparison

| Approach | Bundle Size Impact | Cold Start | Maintenance | Supports Arbitrary `.db` | Memory Profile |
| --- | --- | --- | --- | --- | --- |
| **A. Bundled compact demo snapshot + CSV/JSON upload *(Chosen)*** | ~0–25 KB (pure Dart / JSON) | Instant (< 10 ms) | Very low (zero JS interop) | No (uses CSV/JSON) | Minimal (< 2 MB) |
| **B. `sql.js` / SQLite-WASM local `.db` import** | ~1.2–2.0 MB WASM + JS wrapper | 300–900 ms WASM init | High (COOP/COEP headers, JS interop drift, Safari memory limits) | Yes (read-only in RAM) | 2× DB file size in WASM heap |
| **C. Remote read-only API proxy** | ~0 KB | Network dependent | High (hosting, auth, CORS, rate limits) | No | Minimal |

## Decision

P4 Wave 4 ships **Option A**:
- `lib/features/investment_db/data/web_market_snapshot.dart` defines a pure-Dart read-only snapshot model (`WebMarketSnapshot`), compact demo tickers (`SPY`, `QQQ`, `VTI`, `BND`, `GLD`, `AAPL`, `MSFT`, `NVDA`) and core FRED macro series (`DGS10`, `T10Y2Y`, `FEDFUNDS`, `CPIAUCSL`, `UNRATE`, `DEXUSEU`, `DEXJPUS`), plus strict CSV (`date,close`) and JSON parsers.
- `lib/features/investment_db/ui/widgets/web_market_db_view.dart` replaces the static dead-end message in `InvestmentDbStudioLauncher` behind `if (kIsWeb)`, enabling sortable demo/uploaded ticker inspection, FRED macro cards, and in-memory CSV/JSON upload with zero WASM assets or backend hosting.

## Revisit Criteria for Option B (`sql.js`)
Only adopt Option B if users regularly need to open multi-hundred-MB local `market_data.db` files inside a browser where the native macOS/Android build is unavailable.
