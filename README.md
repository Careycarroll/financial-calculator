# Financial Calculator

Multi-platform quantitative research, portfolio analytics, and retirement planning workstation built with **Flutter / Dart** under [`multiplatform/`](multiplatform/).

**Live Web Build:** <https://careycarroll.github.io/financial-calculator/>

---

## Overview

The active application in [`multiplatform/`](multiplatform/) targets **macOS**, **Web**, and **Android** *(iOS is not currently scaffolded)*:

- **7 domains** — Home, Markets, Factors, Portfolios, Simulation, Screener, Journal
- **38 always-on studios** (+ 2 debug-only: Template Gallery & Dev Inspector gated behind `kShowDevInspector`)
- **36 pure-Dart engine modules**, **29 deterministic JSON adapters** (+ 5 internal/library-only engines + `pipeline_dag_engine` & `walk_forward_engine`; all adapters guarded by `NumericWatchdog`), and a **pure-Dart headless CLI & stdio MCP server** (`multiplatform/bin/financial_calc_cli.dart`)
- **Local SQLite Market DB** (WAL mode, split/dividend restatement detection, FRED macro sync, SEC EDGAR filings, event attribution timeline, and point-in-time `As-Of` cutoffs)
- **BYOK AI Assistant & Zero-API External AI Workflow** — OS Keychain / Keystore secret storage (disabled on Web, no `.env` fallback), non-blocking right-side **Ask AI** drawer (`Cmd/Ctrl+J`) supporting Gemini, OpenAI, Anthropic, Ollama, and OpenAI-compatible endpoints with `Fetch Models`, `Off / Fast / Tools` native function calling across all 29 engines + `run_pipeline`, daily usage/rate-limit guardrails (`fc_ai_usage_v1`), plus a **Getting Started** checklist, **Investing Objective & External AI Brief** Master Prompt + Paste-Back JSON router, and per-studio expandable **`ⓘ`** info strips
- **98 automated test suites** in `multiplatform/test/` and CI gates for Web, Android, and macOS in `.github/workflows/`

See [`multiplatform/README.md`](multiplatform/README.md) for setup, testing, Android release notes, and CLI/MCP usage, and [`MANUAL_QA_CHECKLIST.md`](MANUAL_QA_CHECKLIST.md) for the hands-on QA playbook.

---

## Quick Start

```bash
cd multiplatform
flutter pub get
flutter run -d macos   # or: flutter run -d chrome
```

To run static analysis and tests:

```bash
cd multiplatform
flutter analyze && flutter test
```

---

## Repository Layout

```text
financial-calculator/
├── multiplatform/          # Active Flutter/Dart app (macOS, Web, Android) + CLI/MCP server
├── legacy/                 # Archived vanilla JS / Canvas web calculators
├── .github/workflows/      # CI: deploy-pages, build-android, build-macos
├── AGENTS.md               # Repo rules and reusable studio conventions
└── MANUAL_QA_CHECKLIST.md  # Hands-on QA checklist
```

---

## Legacy Web Archive (`legacy/`)

The original zero-dependency vanilla JS / Canvas calculators are preserved under [`legacy/`](legacy/) (and mirrored at `/legacy/` on GitHub Pages). Serve `legacy/` locally with:

```bash
python3 -m http.server 8000 --directory legacy
```
