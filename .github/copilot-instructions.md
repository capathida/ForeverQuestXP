# GitHub Copilot Instructions — ForeverQuestXP

## Project Overview

ForeverQuestXP is an in-game leveling coach, gear/AH/profession advisor, and taint-free Paladin combat HUD for **World of Warcraft: Forever** (`Interface: 16001`, Mainline/Midnight 12.1.5 architecture with *Secret Values*), paired with a read-only local Python MCP server.

- **WoW Addon (Lua 5.1):** Root-level `.lua` files loaded in the order declared in `ForeverQuestXP.toc` (`Core.lua` → `Collector.lua` → `Gear.lua` → `Professions.lua` → `Combat.lua` → `HUD.lua` → `UI.lua`).
- **Python MCP Server:** `mcp_server/foreverquestxp_mcp.py` (reads SavedVariables snapshots for AI tooling).
- **Verification & Tests:** `scripts/verify/` (L1–L5 guardrails), `tests/lua/` (Lua 5.1 + Secret Values mock tests and benchmarks), `tests/python/` (Pytest suite for MCP server).
- **Language convention:** Keep all user-facing UI strings, chat messages, slash-command help, and user documentation (`README.md`, `docs/*.md`) in **Swedish**. Code identifiers and verification scripts follow existing conventions.

---

## Lua 5.1 & WoW: Forever (`16001`) Rules

1. **Strict Lua 5.1 compatibility:**
   - All addon `.lua` files must compile with `luac5.1 -p` and pass `luacheck` with `.luacheckrc` (`std = "lua51"`).
   - Never use Lua 5.2+/5.3+/5.4 syntax (no `goto`, integer division `//`, native bitwise operators `& | ~ << >>`, `<const>`, `<close>`, `table.pack`, or `table.unpack`). Use WoW's `bit` library and `unpack`.
2. **Shared addon namespace & globals:**
   - Every root `.lua` file must declare `local ADDON_NAME, ns = ...` (or `local _, ns = ...`) at the top.
   - Do not introduce undeclared global variables. Permitted writable globals are listed in `.luacheckrc` (`ForeverQuestXPDB`, `ForeverQuestXPCharDB`, `SLASH_FOREVERQUESTXP1`, `SLASH_FOREVERQUESTXP2`, `SlashCmdList`).
3. **Secret Values (WoW Forever / Midnight 12.1.5):**
   - Values returned from unit, aura, cooldown, casting, threat, or chat APIs can be **Secret Values** during restricted states.
   - Always guard potentially secret values with `issecretvalue()` / `canaccessvalue()` and `C_Secrets` restriction checks before comparisons, string formatting/concatenation, arithmetic, or table indexing.
   - Changes must pass `wow-secret-lint . --strict --conditional=warn`.
4. **Forbidden / removed APIs:**
   - Never register `COMBAT_LOG_EVENT` or `COMBAT_LOG_EVENT_UNFILTERED`.
   - Never call `loadstring()`, `load()`, `RunScript()`, `dofile()`, `loadfile()`, or `ReloadUI()`.
   - Never hook removed tooltip scripts (`OnTooltipSetUnit`, `OnTooltipSetItem`, `OnTooltipSetSpell`, `OnTooltipSetQuest`) without a `HasScript` guard (prefer `TooltipDataProcessor`).
   - Never check `GetBuildInfo() >= 100000` (WoW Forever reports interface `16001`; use `WOW_PROJECT_ID` or direct feature detection).
   - Never use obfuscated `string.char(...)` payloads.
5. **Combat taint & performance:**
   - Every `:SetAttribute(...)` call must be guarded by `InCombatLockdown()` in the same function.
   - Never parent `SecureActionButtonTemplate` frames to `UI.frame` (prevents ESC-close combat taint).
   - Throttle `OnUpdate` handlers and high-frequency events (e.g. via `C_Timer`); avoid per-frame table allocations.

---

## Architecture & Repository Sync

- **TOC & deploy sync:** Every root `.lua` file must be listed in `ForeverQuestXP.toc` (with `Core.lua` first and `UI.lua` last) and included in `deploy.ps1`.
- **Version consistency:** Keep the version string identical across `ForeverQuestXP.toc`, `Core.lua` (`ns.VERSION`), `mcp_server/foreverquestxp_mcp.py` (`SERVER_VERSION`), and `README.md`.
- **Module size:** Keep Lua files under the 4,000 LOC hard limit (target < 1,500 LOC when refactoring).
- **Docs integrity:** Ensure all relative Markdown and image links in `README.md` and `docs/*.md` resolve to existing files.

---

## Python MCP Server & Scripts

- Target **Python 3.10+** and follow `pyproject.toml` (`ruff` rules `E`, `F`, `W`, `B`, `S`; line length 140; `E501` ignored for Swedish strings).
- `mcp_server/foreverquestxp_mcp.py` must remain **strictly read-only** (enforced by AST checks in `scripts/verify/check_security.py`):
  - Do not import `subprocess`, `shutil`, `socket`, `urllib`, `http`, `pickle`, `ctypes`, or `requests`.
  - Do not call `eval`, `exec`, `compile`, or `__import__`.
  - Do not open files for writing (`w`, `a`, `x`, `+`) or use mutating `Path` methods (`write_text`, `write_bytes`, `unlink`, `rmdir`, `mkdir`, `chmod`, `rename`, `replace`).

---

## Verification & Testing

Run the full 5-level verification suite (matching `.github/workflows/verify.yml`) before committing or opening a PR:

```bash
python3 scripts/verify/run_all.py
```

Individual commands:

```bash
# L1: Static analysis (Lua 5.1 + Python)
for f in *.lua; do luac5.1 -p "$f"; done
luacheck *.lua --no-color --codes --ignore 2 3 581
ruff check mcp_server scripts tests

# L2: Unit, regression & Secret Value tests
lua5.1 tests/lua/run_lua_tests.lua
pytest tests/python/

# L3–L5: Security/Taint, Architecture & Performance
python3 scripts/verify/check_security.py
python3 scripts/verify/check_architecture.py
python3 scripts/verify/check_performance.py
npx wow-secret-lint . --strict --conditional=warn
```
