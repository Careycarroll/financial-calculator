# Natural-Language Scenario Compiler (`#230`)

## Design Principles
1. **Zero embedded LLM API keys** — matching the P1–P4 local-first privacy policy, the app ships a deterministic pure-Dart compiler (`lib/cli/scenario_compiler.dart`) with a structured **Copy AI Prompt** fallback for prompts outside the deterministic grammar.
2. **One shared contract** — external MCP agents (via stdio `mcp`), CLI users, future in-app LLM plugins, and the UI **Scenario Box** (`Cmd/Ctrl+K → Natural-Language Scenario Compiler`) all emit the exact same validated `ToolIoEnvelope` and `schemaVersion: 1` `PipelineDagEngine` (`pipeline_runner`) JSON payloads.
3. **Explicit assumptions & safety gate** — every inferred default (volatility, return, starting age, lot prices, horizon) is surfaced verbatim in `inferredAssumptions`, audited via `AssumptionAuditor.audit(...)`, and never silently overwrites workspace state.

## Deterministic Grammar Coverage
| Intent Pattern | Example Prompt | Emitted Payload |
| --- | --- | --- |
| Portfolio / Macro Shock | `"60/40 if rates jump 200bps and tech drops 35%"` | `schemaVersion: 1` pipeline (`fixed_income` + `options_stress` + `monte_carlo`) |
| Retirement / FIRE | `"retire at 58 with $80k spend and 3.5% inflation"` | `retirement_fire` `ToolIoEnvelope` |
| Tax-Loss Harvesting | `"tax-loss harvest NVDA vs SMH"` | `tax_loss_harvesting` `ToolIoEnvelope` |
| Monte Carlo Simulation | `"$250k for 20 years at 7% return and 15% vol"` | `monte_carlo` `ToolIoEnvelope` |
| Fixed Income / Bond Shock | `"10 year bond 4.5% coupon rates jump 100bps"` | `fixed_income` `ToolIoEnvelope` |

## Extending with External AI / MCP Clients
When `compileNaturalLanguageScenario(prompt)` returns `matched == false`, it populates `clarificationQuestion` and `aiPromptFallback` containing canonical tool schemas from `kToolExampleInputs` and unit rules (decimal vs. percent). Pasting that prompt into any external LLM or MCP client yields a schema-valid envelope or pipeline recipe that imports straight into `ToolJsonIoButton` or **Pipeline Studio** (`#244`).
