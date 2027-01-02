# GitHub Copilot Instructions — ForeverQuestXP

## Project Overview

ForeverQuestXP is an in-game leveling coach, gear/AH/profession advisor, and taint-free Paladin combat HUD for **World of Warcraft: Forever** (`Interface: 16001`, Mainline/Midnight 12.1.5 architecture with *Secret Values*), paired with a read-only local Python MCP server.

Start with `docs/ARCHITECTURE.md` for the full domain map and which 1–2 files to edit for any feature.

- **WoW Addon (Lua 5.1, 39 files in 5 layers):** Loaded in strict layer order declared in `ForeverQuestXP.toc`:
  1. `Core/` — `Core/Init.lua` *(first)*, `Core/WoWAPI.lua`, `Core/Map.lua`, `Core/QuestieAdapter.lua` (`ns.VERSION`, `ns.DB`, `ns.API`)
  2. `Data/` — `Data/Quests.lua`, `Data/Gear.lua`, `Data/Professions.lua`, `Data/Combat.lua`, `Data/HUD.lua` (`ns.Data`)
  3. `Modules/` — `Modules/Quests/*`, `Modules/Gear/*`, `Modules/Professions/*`, `Modules/Combat/*`, `Modules/HUD/*` (`ns.Collector`, `ns.Export`, `ns.Gear`, `ns.Professions`, `ns.Combat`, `ns.HUD`)
  4. `UI/` — `UI/Widgets.lua`, `UI/Dialogs.lua`, `UI/Minimap.lua`, `UI/Frame.lua` (Tab Registry via `UI.RegisterTab`), `UI/Tab*.lua` (9 independent tabs)
  5. Bootstrap — `Commands.lua` (`/fqxp` commands), `Events.lua` *(last, central event dispatch)*
- **Python MCP Server & Tooling:** `mcp_server/foreverquestxp_mcp.py` (read-only SavedVariables reader), `scripts/verify/` (L1–L5 guardrails), `scripts/versioning/bump_version.py` (SemVer automation), `tests/lua/`, and `tests/python/`.
- **Language convention:**
  - **English** is the primary language for Pull Requests, GitHub issues, repository templates, developer docs (`docs/ARCHITECTURE.md`, `docs/VERIFICATION.md`, `docs/VERSIONING.md`), and primary user documentation (`README.md`, `docs/en/*.md`).
  - Keep **Swedish** user-facing companion documentation (`README.sv.md`, `docs/sv/*.md`) in sync whenever user-facing features, commands, or MCP setup instructions change.
  - Keep existing in-game WoW addon UI strings, chat messages, and slash-command help in **Swedish** for now (single-language addon until in-game localization is introduced; see #60). Code identifiers and verification scripts follow existing conventions.

---

## Lua 5.1 & WoW: Forever (`16001`) Rules

1. **Strict Lua 5.1 compatibility:**
   - Every addon `.lua` file listed in `ForeverQuestXP.toc` must compile with `luac5.1 -p` and pass `luacheck` using `.luacheckrc` (`std = "lua51"`).
   - Never use Lua 5.2+/5.3+/5.4 syntax (no `goto`, integer division `//`, native bitwise operators `& | ~ << >>`, `<const>`, `<close>`, `table.pack`, or `table.unpack`). Use WoW's `bit` library and `unpack`.
2. **Shared addon namespace & globals:**
   - Every addon `.lua` file must declare `local ADDON_NAME, ns = ...` (or `local _, ns = ...`) at the top.
   - Do not introduce undeclared globals. Permitted writable globals are listed in `.luacheckrc` (`ForeverQuestXPDB`, `ForeverQuestXPCharDB`, `SLASH_FOREVERQUESTXP1`, `SLASH_FOREVERQUESTXP2`, `SlashCmdList`).
3. **Secret Values (WoW Forever / Midnight 12.1.5):**
   - Values returned from unit, aura, cooldown, casting, threat, quest, or chat APIs can be **Secret Values** during restricted states.
   - Always guard potentially secret values with `issecretvalue()` / `canaccessvalue()` and `C_Secrets` restriction checks before comparisons, string formatting/concatenation, arithmetic, or table indexing.
   - Changes must pass `wow-secret-lint . --strict --conditional=warn`.
4. **Forbidden / removed APIs:**
   - Never register `COMBAT_LOG_EVENT` or `COMBAT_LOG_EVENT_UNFILTERED`.
   - Never call `loadstring()`, `load()`, `RunScript()`, `dofile()`, `loadfile()`, or `ReloadUI()`.
   - Never hook removed tooltip scripts (`OnTooltipSetUnit`, `OnTooltipSetItem`, `OnTooltipSetSpell`, `OnTooltipSetQuest`) without a `HasScript` guard (prefer `TooltipDataProcessor`).
   - Never check `GetBuildInfo() >= 100000` (WoW Forever reports interface `16001`; use `WOW_PROJECT_ID` or explicit feature detection).
   - Never use obfuscated `string.char(...)` payloads.
5. **Combat taint & performance:**
   - Every `:SetAttribute(...)` call must be guarded by `InCombatLockdown()` in the same function.
   - `Modules/Combat/HUD.lua` must keep `SecureActionButtonTemplate` frames parented directly to `UIParent` (never to `UI.frame`).
   - Do not mutate `UISpecialFrames`; ESC-close is handled cleanly via `UI/Widgets.lua` (`SyncEscapeKeyCapture`).
   - Throttle `OnUpdate` handlers and high-frequency events (e.g. via `C_Timer`); avoid per-frame table allocations.

---

## Architecture, Versioning & Repository Rules

- **Strict layer boundaries:** Dependency direction is `Core/` → `Data/` → `Modules/` → `UI/` → `Commands.lua` / `Events.lua`. Domain modules in `Modules/*` must not call `UI/Tab*.lua` directly; wire cross-domain events in `Events.lua`. Register tabs via `UI.RegisterTab` in `UI/Frame.lua`.
- **TOC & deployment:** Every addon `.lua` file must be listed in `ForeverQuestXP.toc` in valid layer order (`Core/Init.lua` first, `Events.lua` last). `deploy.ps1` reads `ForeverQuestXP.toc` dynamically and recreates subdirectories automatically.
- **Module size budget (enforced in L4 CI):** Keep every Lua file ≤ **1,000 LOC** (warning threshold); hard ceiling is **1,500 LOC**.
- **Automatic SemVer versioning (`docs/VERSIONING.md`):** Use **Conventional Commits** for PR titles (`feat:`, `fix:`, `perf:`, `refactor:`, `docs:`, `chore:`, `ci:`, `test:`). Do not manually bump version numbers in normal PRs — CI updates `ForeverQuestXP.toc`, `Core/Init.lua` (`ns.VERSION`), `mcp_server/foreverquestxp_mcp.py` (`SERVER_VERSION`), `README.md`, `README.sv.md`, `docs/en/FEATURES.md`, `docs/sv/FEATURES.md`, and `CHANGELOG.md` automatically on merge via `scripts/versioning/bump_version.py`.
- **Docs integrity:** Keep all relative Markdown and image links in `README.md`, `README.sv.md`, `docs/*.md`, `docs/en/*.md`, and `docs/sv/*.md` valid, and maintain file parity between `docs/en/` and `docs/sv/`.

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
# L1: Static analysis (all 39 TOC Lua 5.1 files + Python)
mapfile -t LUA_FILES < <(python3 scripts/verify/toc_utils.py --list-lua)
for f in "${LUA_FILES[@]}"; do luac5.1 -p "$f"; done
luacheck "${LUA_FILES[@]}" --no-color --codes --ignore 2 3 581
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
