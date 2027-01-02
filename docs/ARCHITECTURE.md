# Arkitektur & Domänkarta (`ForeverQuestXP`)

Det här dokumentet är startpunkten för både utvecklare och AI-agenter. Kodbasen är uppdelad i små, domänavgränsade moduler (≤ 1 000 LOC per Lua-fil) så att ändringar i ett område normalt bara kräver att **1–2 filer** läses och ändras.

---

## 1. Lager & laddningsordning ([`ForeverQuestXP.toc`](../ForeverQuestXP.toc))

Alla 39 Lua-filer öppnar med `local _, ns = ...` och laddas i strikt monolitisk lagerordning (kontrolleras automatiskt av L4 CI i [`scripts/verify/check_architecture.py`](../scripts/verify/check_architecture.py)):

| Lager | Katalog / Fil | Ansvar | Publika `ns.*`-kontrakt |
| :--- | :--- | :--- | :--- |
| **1. Core** | `Core/Init.lua` *(först)*, `Core/WoWAPI.lua`, `Core/Map.lua`, `Core/QuestieAdapter.lua` | Addon-init, SavedVariables, XP-kurvor, WoW Forever-wrappers, zon-/avståndskarta, QuestieDB-brygga | `ns.VERSION`, `ns.DB`, `ns.API` |
| **2. Data** | `Data/Quests.lua`, `Data/Gear.lua`, `Data/Professions.lua`, `Data/Combat.lua`, `Data/HUD.lua` | Rena statiska uppslagstabeller (zonkartor, dungeons, stat-vikter, recept, paladin-tabeller) | `ns.Data` |
| **3. Modules** | `Modules/Quests/*`, `Modules/Gear/*`, `Modules/Professions/*`, `Modules/Combat/*`, `Modules/HUD/*` | Affärslogik per domän, skannrar, planerare, MCP-export samt fristående HUD-ramar | `ns.Collector`, `ns.Export`, `ns.Gear`, `ns.Professions`, `ns.Combat`, `ns.HUD` |
| **4. UI** | `UI/Widgets.lua`, `UI/Dialogs.lua`, `UI/Minimap.lua`, `UI/Frame.lua`, `UI/Tab*.lua` (9 flikar) | Delade komponenter, huvudfönster med **Tab Registry** (`UI.RegisterTab`) och 9 självständiga flikar | `ns.UI` |
| **5. Bootstrap** | `Commands.lua`, `Events.lua` *(sist)* | `/fqxp`-kommandon respektive central event-dispatch & livscykel | `ns.Events` |
| **Utanför WoW** | `mcp_server/`, `scripts/verify/`, `scripts/versioning/`, `tests/` | Read-only Python MCP-server, 5-stegs verifiering (L1–L5), SemVer-release & Lua/Python-tester | — |

**L4-storleksbudget (CI):** varning över **1 000 LOC** (`WARN_LOC_THRESHOLD`), hårt tak **1 500 LOC** (`MAX_LOC_CEILING`).

---

## 2. Snabbkarta — vilka 1–2 filer ska jag öppna?

| Arbetsområde / Problem | Öppna dessa 1–2 filer först | Statisk data (vid behov) |
| :--- | :--- | :--- |
| **SavedVariables, inställningar & defaults** | `Core/Init.lua` | — |
| **WoW API-kompatibilitet, XP-kurvor, formatering** | `Core/WoWAPI.lua` | — |
| **Kart-ID, zonkoordinater, avstånd & restid** | `Core/Map.lua` | `Data/Quests.lua` |
| **QuestieDB-adapter, NPC/objekt-uppslag, fallback** | `Core/QuestieAdapter.lua` | `Data/Quests.lua` |
| **Quest-serier, breadcrumbs & pre-quests** | `Modules/Quests/Chains.lua` | `Data/Quests.lua` |
| **Aktiva/gjorda/närliggande quests, kluster, XP-decay** | `Modules/Quests/Collector.lua` | `Data/Quests.lua` |
| **Zonranking, Auto-Rutt & Dungeon-paket** | `Modules/Quests/Routing.lua` | `Data/Quests.lua` |
| **MCP-snapshot (JSON/SavedVariables) & MCP-verktyg** | `Modules/Quests/Export.lua`, `mcp_server/foreverquestxp_mcp.py` | — |
| **Quest-belöningsindex för gear-uppgraderingar** | `Modules/Gear/RewardIndex.lua` | `Data/Gear.lua` |
| **Gear-analys, vapen-DPS, bag-uppgraderingar** | `Modules/Gear/Scanner.lua` | `Data/Gear.lua` |
| **Live Auction House-skanner (Gear)** | `Modules/Gear/AHScanner.lua` | `Data/Gear.lua` |
| **Gear-Sets (`RET`/`TANK`/`HEAL`) & BoE/Recept-larm** | `Modules/Gear/SetsAndLoot.lua` | `Data/Gear.lua` |
| **Yrkesplanerare (Mining/Eng/First Aid, bag + bank)** | `Modules/Professions/Planner.lua` | `Data/Professions.lua` |
| **Live Auction House-priser (Yrkesmaterial)** | `Modules/Professions/AHScanner.lua` | `Data/Professions.lua` |
| **Paladin-stridsmotor, roller, talents & blessings** | `Modules/Combat/Engine.lua` | `Data/Combat.lua` |
| **Pally Coach HUD & taint-fria SecureActionButtons** | `Modules/Combat/HUD.lua` | `Data/Combat.lua` |
| **Flik 9 Paladin-spelbok & instans-taktik** | `Modules/Combat/Playbook.lua`, `UI/TabCombat.lua` | `Data/Combat.lua` |
| **Leveling HUD: XP/timme, rullande buckets, ding-tid** | `Modules/HUD/Tracker.lua` | `Data/HUD.lua` |
| **Leveling HUD: visuell ram & Auto-Rutt-rad** | `Modules/HUD/Frame.lua` | `Data/HUD.lua` |
| **Huvudfönster, radrendering, sök/filter & ESC-stängning** | `UI/Frame.lua`, `UI/Widgets.lua` | — |
| **Export-dialog & Minimap-knapp** | `UI/Dialogs.lua`, `UI/Minimap.lua` | — |
| **En specifik UI-flik (1–9)** | `UI/TabDone.lua` … `UI/TabCombat.lua` | — |
| **Slash-kommandon (`/fqxp ...`)** | `Commands.lua` | — |
| **WoW-events, throttling, login/combat/AH-livscykel** | `Events.lua` | — |
| **Verifiering (L1–L5) & automatisk SemVer-release** | `scripts/verify/check_architecture.py`, `scripts/versioning/bump_version.py` | [`VERIFICATION.md`](VERIFICATION.md), [`VERSIONING.md`](VERSIONING.md) |

---

## 3. UI Tab Registry & Modulgränser

- **Tab Registry (`UI/Frame.lua`):** Varje flikfil (`UI/TabDone.lua` … `UI/TabCombat.lua`) laddas efter `UI/Frame.lua` och registrerar sig via `UI.RegisterTab({ id, label, buildRows, renderRow, showTooltip, onClick, ... })`. Huvudfönstret saknar hårdkodad logik för enskilda flikar.
- **Beroenderiktning:** `Core/` → `Data/` → `Modules/` → `UI/` → `Commands.lua` / `Events.lua`. Domänmoduler i `Modules/*` anropar inte `UI/Tab*.lua` direkt; `Events.lua` binder samman event-flöden och UI-uppdateringar.
- **Deployment:** [`deploy.ps1`](../deploy.ps1) läser fil-listan dynamiskt från [`ForeverQuestXP.toc`](../ForeverQuestXP.toc) och återskapar alla undermappar automatiskt — nya moduler behöver bara läggas till i `.toc`.

---

## 4. WoW: Forever (`16001`) Säkerhets- & Taint-invarianter

1. **Taint-fria secure buttons:** `Modules/Combat/HUD.lua` skapar alla `SecureActionButtonTemplate`-rader direkt under `UIParent` (aldrig som barn till huvudfönstret) och skyddar all `SetAttribute` / layoutändring med `InCombatLockdown()`.
2. **Ingen `UISpecialFrames`:** Huvudfönstret hanterar `ESC` via `UI/Widgets.lua` (`SyncEscapeKeyCapture`) utan att röra Blizzards globala `UISpecialFrames`-tabell.
3. **Secret Values (`16001` / Midnight-motor):** Alla värden från auror, cooldowns, enhetsidentitet, quest-/chatt-events kontrolleras med lokal `issecretvalue()`-guard innan jämförelse eller strängformatering. Verifieras strikt med `wow-secret-lint` i L3.
4. **Förbjudna API:er:** Använd aldrig `COMBAT_LOG_EVENT_UNFILTERED`, `ReloadUI()`, borttagna tooltip-hooks eller `GetBuildInfo >= 100000`-antaganden.
5. **Read-only MCP-server:** [`mcp_server/foreverquestxp_mcp.py`](../mcp_server/foreverquestxp_mcp.py) får endast läsa `SavedVariables` (verifieras via AST-kontroll i L3). Se [`MCP_SETUP.md`](MCP_SETUP.md).
