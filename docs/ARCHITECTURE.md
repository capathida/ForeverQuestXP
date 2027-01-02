# Architecture & Domain Map (`ForeverQuestXP`)

This document is the starting point for both developers and AI agents. The codebase is organized into small, domain-scoped modules (≤ 1,000 LOC per Lua file) so changes in any area typically require reading and editing only **1–2 files**.

---

## 1. Layers & Load Order ([`ForeverQuestXP.toc`](../ForeverQuestXP.toc))

All 39 Lua files open with `local _, ns = ...` and load in strict layer order (automatically verified by L4 CI in [`scripts/verify/check_architecture.py`](../scripts/verify/check_architecture.py)):

| Layer | Directory / Files | Responsibility | Public `ns.*` Contracts |
| :--- | :--- | :--- | :--- |
| **1. Core** | `Core/Init.lua` *(first)*, `Core/WoWAPI.lua`, `Core/Map.lua`, `Core/QuestieAdapter.lua` | Addon init, SavedVariables, XP curves, WoW Forever wrappers, zone/distance map, QuestieDB bridge | `ns.VERSION`, `ns.DB`, `ns.API` |
| **2. Data** | `Data/Quests.lua`, `Data/Gear.lua`, `Data/Professions.lua`, `Data/Combat.lua`, `Data/HUD.lua` | Pure static lookup tables (zone maps, dungeons, stat weights, recipes, Paladin tables) | `ns.Data` |
| **3. Modules** | `Modules/Quests/*`, `Modules/Gear/*`, `Modules/Professions/*`, `Modules/Combat/*`, `Modules/HUD/*` | Domain business logic, scanners, planners, MCP export, and standalone HUD frames | `ns.Collector`, `ns.Export`, `ns.Gear`, `ns.Professions`, `ns.Combat`, `ns.HUD` |
| **4. UI** | `UI/Widgets.lua`, `UI/Dialogs.lua`, `UI/Minimap.lua`, `UI/Frame.lua`, `UI/Tab*.lua` (9 tabs) | Shared components, main window with **Tab Registry** (`UI.RegisterTab`), and 9 independent tabs | `ns.UI` |
| **5. Bootstrap** | `Commands.lua`, `Events.lua` *(last)* | `/fqxp` slash commands and central event dispatch & lifecycle | `ns.Events` |
| **Outside WoW** | `mcp_server/`, `scripts/verify/`, `scripts/versioning/`, `tests/` | Read-only Python MCP server, 5-level verification (L1–L5), SemVer releases & Lua/Python test suites | — |

**L4 size budget (CI):** warning above **1,000 LOC** (`WARN_LOC_THRESHOLD`), hard ceiling **1,500 LOC** (`MAX_LOC_CEILING`).

---

## 2. Quick Map — Which 1–2 Files Should I Open?

| Area / Problem | Open These 1–2 Files First | Static Data (if needed) |
| :--- | :--- | :--- |
| **SavedVariables, settings & defaults** | `Core/Init.lua` | — |
| **WoW API compatibility, XP curves, formatting** | `Core/WoWAPI.lua` | — |
| **Map IDs, zone coordinates, distance & travel time** | `Core/Map.lua` | `Data/Quests.lua` |
| **QuestieDB adapter, NPC/object lookups, fallbacks** | `Core/QuestieAdapter.lua` | `Data/Quests.lua` |
| **Quest chains, breadcrumbs & prerequisites** | `Modules/Quests/Chains.lua` | `Data/Quests.lua` |
| **Active/completed/nearby quests, clusters, XP decay** | `Modules/Quests/Collector.lua` | `Data/Quests.lua` |
| **Zone ranking, Auto-Route & Dungeon packages** | `Modules/Quests/Routing.lua` | `Data/Quests.lua` |
| **MCP snapshot (JSON/SavedVariables) & MCP tools** | `Modules/Quests/Export.lua`, `mcp_server/foreverquestxp_mcp.py` | — |
| **Quest reward index for gear upgrades** | `Modules/Gear/RewardIndex.lua` | `Data/Gear.lua` |
| **Gear analysis, weapon DPS, bag upgrades** | `Modules/Gear/Scanner.lua` | `Data/Gear.lua` |
| **Live Auction House scanner (Gear)** | `Modules/Gear/AHScanner.lua` | `Data/Gear.lua` |
| **Gear Sets (`RET`/`TANK`/`HEAL`) & BoE/Recipe alerts** | `Modules/Gear/SetsAndLoot.lua` | `Data/Gear.lua` |
| **Profession planner (Mining/Eng/First Aid, bag + bank)** | `Modules/Professions/Planner.lua` | `Data/Professions.lua` |
| **Live Auction House prices (Profession mats)** | `Modules/Professions/AHScanner.lua` | `Data/Professions.lua` |
| **Paladin combat engine, roles, talents & blessings** | `Modules/Combat/Engine.lua` | `Data/Combat.lua` |
| **Pally Coach HUD & taint-free SecureActionButtons** | `Modules/Combat/HUD.lua` | `Data/Combat.lua` |
| **Tab 9 Paladin playbook & instance tactics** | `Modules/Combat/Playbook.lua`, `UI/TabCombat.lua` | `Data/Combat.lua` |
| **Leveling HUD: XP/hour, rolling buckets, time to ding** | `Modules/HUD/Tracker.lua` | `Data/HUD.lua` |
| **Leveling HUD: visual frame & Auto-Route row** | `Modules/HUD/Frame.lua` | `Data/HUD.lua` |
| **Main window, row rendering, search/filter & ESC close** | `UI/Frame.lua`, `UI/Widgets.lua` | — |
| **Export dialog & Minimap button** | `UI/Dialogs.lua`, `UI/Minimap.lua` | — |
| **A specific UI tab (1–9)** | `UI/TabDone.lua` … `UI/TabCombat.lua` | — |
| **Slash commands (`/fqxp ...`)** | `Commands.lua` | — |
| **WoW events, throttling, login/combat/AH lifecycle** | `Events.lua` | — |
| **Verification (L1–L5) & automatic SemVer release** | `scripts/verify/check_architecture.py`, `scripts/versioning/bump_version.py` | [`VERIFICATION.md`](VERIFICATION.md), [`VERSIONING.md`](VERSIONING.md) |

---

## 3. UI Tab Registry & Module Boundaries

- **Tab Registry (`UI/Frame.lua`):** Each tab file (`UI/TabDone.lua` … `UI/TabCombat.lua`) loads after `UI/Frame.lua` and registers itself via `UI.RegisterTab({ id, label, buildRows, renderRow, showTooltip, onClick, ... })`. The main window contains no hardcoded logic for individual tabs.
- **Dependency direction:** `Core/` → `Data/` → `Modules/` → `UI/` → `Commands.lua` / `Events.lua`. Domain modules in `Modules/*` must not call `UI/Tab*.lua` directly; `Events.lua` wires cross-domain event flows and UI refreshes.
- **Deployment:** [`deploy.ps1`](../deploy.ps1) reads the file list dynamically from [`ForeverQuestXP.toc`](../ForeverQuestXP.toc) and recreates all subdirectories automatically — new modules only need to be added to `.toc`.

---

## 4. WoW: Forever (`16001`) Safety & Taint Invariants

1. **Taint-free secure buttons:** `Modules/Combat/HUD.lua` parents all `SecureActionButtonTemplate` rows directly to `UIParent` (never as children of the main window) and guards every `SetAttribute` / layout change with `InCombatLockdown()`.
2. **No `UISpecialFrames` mutation:** The main window handles `ESC` closing via `UI/Widgets.lua` (`SyncEscapeKeyCapture`) without touching Blizzard's global `UISpecialFrames` table.
3. **Secret Values (`16001` / Midnight engine):** Any values returned from auras, cooldowns, unit identity, or quest/chat events are checked with a local `issecretvalue()` guard before comparisons or string formatting. Strictly enforced via `wow-secret-lint` in L3.
4. **Forbidden APIs:** Never use `COMBAT_LOG_EVENT_UNFILTERED`, `ReloadUI()`, removed tooltip hooks, or `GetBuildInfo >= 100000` assumptions.
5. **Read-only MCP server:** [`mcp_server/foreverquestxp_mcp.py`](../mcp_server/foreverquestxp_mcp.py) may only read `SavedVariables` (enforced via AST check in L3). See [`en/MCP_SETUP.md`](en/MCP_SETUP.md) *(🇸🇪 [Svenska](sv/MCP_SETUP.md))*.
