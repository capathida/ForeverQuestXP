# Verification & Testing for WoW: Forever (`16001`)

This document covers both the **automated 5-level verification pipeline** (CI + local) and **in-game verification** tailored specifically for **World of Warcraft: Forever** (`Interface: 16001`, Mainline/Midnight 12.1.5 architecture with *Secret Values*).

---

## 1. Automated Verification (CI & Local)

Every PR, push to `main`, and scheduled weekly run (`cron: "43 4 * * 1"`) executes [`.github/workflows/verify.yml`](../.github/workflows/verify.yml) across five levels plus post-merge checks:

| Level | What Is Verified | Tools |
| :--- | :--- | :--- |
| **L1 — Static Code Analysis** | Lua 5.1 syntax, globals, unreachable code, **diff-based Luacheck hygiene on PRs** (blocks new `W2xx`/`W3xx`/`W581`), Python lint | `luac5.1 -p`, `luacheck`, `scripts/verify/check_luacheck_hygiene.py`, `ruff` |
| **L2 — Unit, Integration & Coverage Tests** | XP curves, HUD rollover, CombatLockdown, deep integration tests for `Modules/*` & all 9 `UI/Tab*.lua`, **WoW Forever Secret Values runtime simulation**, plus Python MCP server with **code coverage (`pytest-cov`)** | `lua5.1 tests/lua/run_lua_tests.lua`, `pytest --cov=mcp_server` |
| **L3 — Security, Secret Values & WoW Taint** | Full dataflow analysis of Midnight/Forever Secret Values (`--strict --conditional=warn`), forbidden APIs (`COMBAT_LOG_EVENT_UNFILTERED`, `ReloadUI`, removed tooltip hooks, `GetBuildInfo >= 100000` pitfall), Blizzard Add-On Policy, CombatLockdown guards, MCP read-only AST & Bandit | `Booyaka101/wow-secret-lint`, `ruff --select S`, `scripts/verify/check_security.py` |
| **L4 — Architecture & Repo Integrity** | `## Interface: 16001`, TOC headers & strict load order (`Core/Init.lua` → `Events.lua`), `local ..., ns = ...`, `deploy.ps1` sync, version consistency, module size budgets (`≤ 1,000` warn / `1,500` cap, see [`ARCHITECTURE.md`](ARCHITECTURE.md)), bilingual EN/SV doc parity & Markdown links | `scripts/verify/check_architecture.py` |
| **L5 — Performance & Memory** | Lua 5.1 micro-benchmarks (time & GC memory), MCP parser (~500 KB snapshot), `C_Timer` throttling, `OnUpdate` audit, and **historical baseline comparison** against `gh-pages` `history.json` on `main` | `scripts/verify/check_performance.py`, `scripts/verify/check_perf_regression.py`, `tests/lua/bench_lua.lua` |
| **Post-merge — Packaging Dry-Run** | Builds a dry-run `.zip` from [`.pkgmeta`](../.pkgmeta) on `main` and verifies that all 39 Lua files + `ForeverQuestXP.toc` are included while `docs/`, `tests/`, `scripts/`, `mcp_server/`, `README*.md`, `CHANGELOG.md`, and `.github/` never leak | `scripts/verify/check_packaging.py` |

### Run Full Verification Locally

```bash
python3 scripts/verify/run_all.py
```

*(Automatically runs L1–L5, diff-based Luacheck hygiene, `pytest-cov` if installed, `.pkgmeta`/`.zip` dry-run packaging, and `npx wow-secret-lint . --strict --conditional=warn` when Node.js is available.)*

### CI Visualization & Code Scanning

In addition to the five verification levels, the CI pipeline provides direct visual feedback on Pull Requests and after merges to `main`:

- **PR-vs-`main` delta in the sticky PR comment:** `verification-summary` fetches the latest `latest.json` from `gh-pages` and reports concrete deltas against `main` (`±LOC` per module/layer in `Core/`, `Data/`, `Modules/`, `UI/`, `±ms` for MCP/Lua benchmarks, `±count` Luacheck warnings and tests).
- **Inline annotations in the PR diff (*Files changed*):** `ruff --output-format=github`, `luacheck` (via `scripts/verify/gha_annotations.py`), `scripts/verify/check_security.py`, and `scripts/verify/check_architecture.py` emit GitHub Actions annotations (`::error` / `::warning`) directly on affected files and lines.
- **Per-test reports in the *Checks* tab:** Both `tests/lua/run_lua_tests.lua` (`--junit-xml`) and `pytest` (`--junitxml`) export JUnit XML published via `dorny/test-reporter`.
- **SARIF in *Security → Code scanning*:** Alongside CodeQL (`python`/`actions`) and Ruff Bandit SARIF in [`.github/workflows/codeql.yml`](../.github/workflows/codeql.yml), `scripts/verify/check_security.py --sarif-out` exports WoW Lua taint, policy, and Secret Values findings in SARIF 2.1.0 format.

---

## 2. In-Game Verification on WoW: Forever

Automated tests cover code, dataflow, and mocked Secret Values, but the following checklist should always be smoke-tested directly in the **WoW: Forever** client before major releases:

### A. Enable Error & Taint Logging
Install **`!BugTabs Forever`** (or **`BugGrabber` + `BugSack`**) and enable:

```lua
/console scriptErrors 1
/console taintLog 1
```

*(Use `/console taintLog 2` for deeper debugging and inspect `Logs/taint.log` after the session. Note that the client pauses error reporting after 100 Lua errors in a single session.)*

### B. Simulate Midnight/Forever Restrictions Without Pulling a Boss
Blizzard's built-in restriction CVars let you test Secret Values and combat/instance lockdowns anywhere in the world:

```lua
-- Enable restrictions for smoke testing
/run C_CVar.SetCVar("addonCombatRestrictionsForced", 1)
/run C_CVar.SetCVar("addonEncounterRestrictionsForced", 1)
/run C_CVar.SetCVar("addonMapRestrictionsForced", 1)
/run C_CVar.SetCVar("addonChatRestrictionsForced", 1)
```

Verify that all of the following work without a single Lua error or taint warning:
1. Open and close the main window via `/fqxp` and **ESC**.
2. Switch tabs (Active, Chains, Zones, Gear, Professions, Combat) and hover tooltips.
3. Show/update the **Leveling HUD** and **Pally Coach HUD** while `addonCombatRestrictionsForced = 1` (no false missing aura/seal alerts and no `SetAttribute` errors).
4. Run `/fqxp debug` and verify the output.
5. Disable the restriction CVars after testing:

```lua
-- Reset after testing
/run C_CVar.SetCVar("addonCombatRestrictionsForced", 0)
/run C_CVar.SetCVar("addonEncounterRestrictionsForced", 0)
/run C_CVar.SetCVar("addonMapRestrictionsForced", 0)
/run C_CVar.SetCVar("addonChatRestrictionsForced", 0)
```

*(Tip: The **Addon Restriction Tester** (`/art`) addon provides checkboxes for all six CVars directly in-game.)*

### C. Performance & CPU Check (`C_AddOnProfiler`)
Inspect the addon's real CPU usage in-game (or directly inside `!BugTabs Forever`):

```lua
/run local p = C_AddOnProfiler; if p then print("FQXP peak ms:", p.GetAddOnMetric("ForeverQuestXP", Enum.AddOnProfilerMetric.PeakTime), "avg ms:", p.GetAddOnMetric("ForeverQuestXP", Enum.AddOnProfilerMetric.SessionAverageTime)) end
```

### D. Recommended Community QA Tools
* **`!BugTabs Forever`** — captures Lua errors, taint, and per-addon CPU time via `C_AddOnProfiler`.
* **`CheckThat`** — in-game step-by-step checklist for WoW Forever that persists across `/reload`.
* **`Forever UI Studio`** — pixel and anchor-point inspector against Forever's native UI.
