# ForeverQuestXP (WoW Forever AddOn v0.16.0)

Ett heltäckande leveling-, gear-, yrkes- och Paladin-stridsaddon för **World of Warcraft: Forever** (`Interface: 16001`), med valfri **MCP-server** för AI-integration.

## Funktioner

### 9 flikar i huvudfönstret (`/fqxp`)
1. **1. Gjorda** – Alla avklarade quests (`C_QuestLog.GetAllCompletedQuestIDs`), sökbara & sorterbara med loggad XP och tidpunkt.
2. **2. Aktiva** – Sorterade på högst XP, kluster ("Gör ihop"), avstånd, redo först, zon eller level — inkl. **40-quest-logg-rådgivare (`[Släng?]`)** och **XP-decay-varning före ding**.
3. **3. Ta upp** – Ej tagna quests i din zon / radie med start-NPC, avstånd, överlapp mot aktiva quests, breadcrumb-filtrering och klass-markering (`[Paladin]`).
4. **4. Serier** – Hela quest-serier över Azeroth med `[Aktiv]` / `[Klar!]` / `[Hämta]`-status, full steg-för-steg-historik vid hover och total kedje-XP.
5. **5. Zoner** – Rankar alla zoner efter tillgänglig XP, antal quests/serier, restid (till fots vs mount) och hur många levels zonen motsvarar.
6. **6. Gear** – Analyserar all utrustning inkl. **vapen-DPS & svinghastighet**, **1-klicks bag-uppgraderingar**, solo-quest-uppgraderingar, **live Auction House-skanner** och **Gear-Set Manager** (`RET` / `TANK` / `HEAL`).
7. **7. Yrken** – Mining, Engineering & First Aid (bag + bank) med tydlig levla-nu-plan, spara-för-framtiden-skydd, sälj/vinstkalkylator (craft vs råmaterial) och live AH-säljpriser.
8. **8. Dung.** – Dungeon-paket nära din level med aktiv + hämtbar XP, gear-uppgraderingar, bedömning ("Värt en runda?") och **Dela med grupp**-knapp.
9. **9. Strid** – Paladin-spelbok anpassad efter **din level (inkl. varje jämn tränar-level 2–60), dina talents och vapenhastighet**, Gear-Sets, gruppens Blessing-plan och instans-taktiker.

### Flytande HUD:ar & verktyg
- **Leveling HUD** – Live XP/timme, tid till ding, 3-färgad XP-bar, Auto-Rutt, `[Stadscheck]` och klickbar Smart Coach.
- **Pally Coach HUD** – Flyttbar stridskort-HUD med 1-klicks roll/gear-set-byte (`RET` | `TANK` | `HEAL`), Seal-timer / 5-sekundersregel (FSR), och **5 `SecureActionButtonTemplate`-rader** för 1-klicks Blessing (vänsterklick), Purify/Cleanse (`Shift`), BoP (`Ctrl`), Freedom (`Alt`) och blessing-override (`Högerklick` ur strid).
- **MCP-server (`mcp_server/foreverquestxp_mcp.py`)** – Läser WoW:s `SavedVariables`-snapshot och exponerar status, quests, gear, yrken, dungeons och stridsroll via Model Context Protocol.

## Installation (WoW Forever)

Kopiera addon-filerna till din WoW Forever-mapp (eller kör `deploy.ps1`):

```powershell
powershell -ExecutionPolicy Bypass -File .\deploy.ps1
```

Målmapp: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverQuestXP`

## Kommandon i spelet

- `/fqxp` – Öppna/stäng huvudfönstret (kommer ihåg position & senaste flik; stängs med `ESC` utan taint)
- `/fqxp gjorda` | `/fqxp aktiva` | `/fqxp har` | `/fqxp serier` | `/fqxp zoner` | `/fqxp gear` | `/fqxp yrken` | `/fqxp dung` | `/fqxp strid`
- `/fqxp hud` | `/fqxp pallyhud` – Visa/göm Leveling HUD eller Pally Coach HUD
- `/fqxp ret` | `/fqxp tank` | `/fqxp heal` – Byt aktiv roll (och utrusta sparat gear-set)
- `/fqxp resetxp` | `/fqxp undo` – Nollställ eller ångra XP/timme-session
- `/fqxp export` | `/fqxp text` – Exportera quest-data som JSON eller text
- `/fqxp stats` | `/fqxp sync` | `/fqxp debug`
