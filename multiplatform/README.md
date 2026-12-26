# financial_calculator

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Headless CLI & MCP Server (`#231`)

All 7 deterministic engine adapters (`monte_carlo`, `dca`, `portfolio_backtest`, `black_litterman`, `portfolio_optimizer`, `capm`, `factor_regression`) plus `audit_envelope` and `diff_runs` can run directly in pure Dart without launching the Flutter UI:

```bash
cd multiplatform
dart run bin/financial_calc_cli.dart list --pretty
dart run bin/financial_calc_cli.dart run portfolio_backtest --as-of 2022-12 --memo
dart run bin/financial_calc_cli.dart mcp --db /path/to/market_data.db
```

Optional environment variables: `FC_MARKET_DB`, `FC_FACTOR_DATA`, `FC_DATA_DIR`.

For fast (~10 ms) MCP startup, compile a local native binary:

```bash
cd multiplatform && dart compile exe bin/financial_calc_cli.dart -o bin/financial_calc
```

Example MCP client config (`mcpServers`):

```json
{
  "financial-calculator": {
    "command": "/ABSOLUTE/PATH/TO/multiplatform/bin/financial_calc",
    "args": ["mcp", "--db", "/ABSOLUTE/PATH/TO/market_data.db"]
  }
}
```
