# Verifiering & Testning för WoW: Forever (`16001`)

Det här dokumentet beskriver både den **automatiska 5-stegsverifieringen** (CI + lokalt) och **in-game-verifiering** specifikt anpassad för **World of Warcraft: Forever** (`Interface: 16001`, Mainline/Midnight 12.1.5-arkitektur med *Secret Values*).

---

## 1. Automatisk verifiering (CI & lokalt)

Varje PR, push till `main` och schemalagd veckokörning (`cron: "43 4 * * 1"`) kör [`.github/workflows/verify.yml`](../.github/workflows/verify.yml) i fem nivåer samt post-merge-kontroller:

| Nivå | Vad som verifieras | Verktyg |
| :--- | :--- | :--- |
| **L1 — Statisk kodanalys** | Lua 5.1-syntax, globala variabler, onåbar kod, **diff-baserad Luacheck-hygien på PR:er** (blockerar nya `W2xx`/`W3xx`/`W581`), Python-lint | `luac5.1 -p`, `luacheck`, `scripts/verify/check_luacheck_hygiene.py`, `ruff` |
| **L2 — Enhets-, integration- & täckningstester** | XP-kurvor, HUD-rollover, CombatLockdown, djupa integrationstester för `Modules/*` & samtliga 9 `UI/Tab*.lua`, **WoW Forever Secret Values runtime-simulering**, samt Python MCP-server med **kodtäckningsrapport (`pytest-cov`)** | `lua5.1 tests/lua/run_lua_tests.lua`, `pytest --cov=mcp_server` |
| **L3 — Säkerhet, Secret Values & WoW Taint** | Full dataflödesanalys av Midnight/Forever Secret Values (`--strict --conditional=warn`), förbjudna API:er (`COMBAT_LOG_EVENT_UNFILTERED`, `ReloadUI`, borttagna tooltip-hooks, `GetBuildInfo >= 100000`-fällan), Blizzard Add-On Policy, CombatLockdown-guards, MCP read-only AST & Bandit | `Booyaka101/wow-secret-lint`, `ruff --select S`, `scripts/verify/check_security.py` |
| **L4 — Arkitektur & Repo-integritet** | `## Interface: 16001`, TOC-headers & strikt lagerordning (`Core/Init.lua` → `Events.lua`), `local ..., ns = ...`, `deploy.ps1`-synk, versionskonsistens, modulstorlekar (`≤ 1 000` varning / `1 500` tak, se [`ARCHITECTURE.md`](ARCHITECTURE.md)), Markdown-länkar | `scripts/verify/check_architecture.py` |
| **L5 — Prestanda & Minne** | Lua 5.1-mikrobenchmarks (tid & GC-minne), MCP-parser (~500 KB snapshot), `C_Timer`-throttling, `OnUpdate`-audit samt **historisk baslinjejämförelse** mot `gh-pages` `history.json` på `main` | `scripts/verify/check_performance.py`, `scripts/verify/check_perf_regression.py`, `tests/lua/bench_lua.lua` |
| **Post-merge — Paketerings-torrkörning** | Bygger dry-run `.zip` utifrån [`.pkgmeta`](../.pkgmeta) på `main` och verifierar att alla 39 Lua-filer + `ForeverQuestXP.toc` ingår utan att `docs/`, `tests/`, `scripts/`, `mcp_server/`, `README.md`, `CHANGELOG.md` eller `.github/` läcker | `scripts/verify/check_packaging.py` |

### Kör hela verifieringen lokalt

```bash
python3 scripts/verify/run_all.py
```

*(Kör automatiskt L1–L5, diff-baserad Luacheck-hygien, `pytest-cov` om installerat, `.pkgmeta`/`.zip`-torrkörning samt `npx wow-secret-lint . --strict --conditional=warn` om Node.js finns installerat.)*

### CI-visualisering & Code Scanning

Förutom de fem verifieringsnivåerna ger CI-pipelinen direkt visuell återkoppling i Pull Requests och efter merge till `main`:

- **PR-vs-`main` delta i sticky PR-kommentaren:** `verification-summary` hämtar senaste `latest.json` från `gh-pages` och visar konkreta skillnader mot `main` (`±LOC` per modul/lager i `Core/`, `Data/`, `Modules/`, `UI/`, `±ms` för MCP/Lua-benchmarks, `±antal` Luacheck-varningar och tester).
- **Inline-annoteringar i PR-diffen (*Files changed*):** `ruff --output-format=github`, `luacheck` (via `scripts/verify/gha_annotations.py`), `scripts/verify/check_security.py` och `scripts/verify/check_architecture.py` emittar GitHub Actions-annoteringar (`::error` / `::warning`) direkt på berörd fil och rad.
- **Per-testfallsrapporter i *Checks*-fliken:** Både `tests/lua/run_lua_tests.lua` (`--junit-xml`) och `pytest` (`--junitxml`) exporterar JUnit XML som publiceras via `dorny/test-reporter`.
- **SARIF till *Security → Code scanning*:** Utöver CodeQL (`python`/`actions`) och Ruff Bandit SARIF i [`.github/workflows/codeql.yml`](../.github/workflows/codeql.yml) exporterar `scripts/verify/check_security.py --sarif-out` WoW Lua taint-, policy- och Secret Values-fynd i SARIF 2.1.0-format.

---

## 2. In-game-verifiering på WoW: Forever

Automatiska tester täcker kod, dataflöde och mockade Secret Values, men följande bör alltid röktestas direkt i **WoW: Forever**-klienten före större release:

### A. Aktivera fel- och taint-loggning
Installera **`!BugTabs Forever`** (eller **`BugGrabber` + `BugSack`**) och slå på:

```lua
/console scriptErrors 1
/console taintLog 1
```

*(Använd `/console taintLog 2` vid djupare felsökning och kontrollera `Logs/taint.log` efter sessionen. Kom ihåg att klienten pausar felrapportering efter 100 Lua-fel i en session.)*

### B. Simulera Midnight/Forever-restriktioner utan boss-pull
Blizzards inbyggda restriktions-CVars låter dig testa Secret Values och combat/instans-lockdown var som helst i världen:

```lua
-- Slå PÅ restriktioner för röktest
/run C_CVar.SetCVar("addonCombatRestrictionsForced", 1)
/run C_CVar.SetCVar("addonEncounterRestrictionsForced", 1)
/run C_CVar.SetCVar("addonMapRestrictionsForced", 1)
/run C_CVar.SetCVar("addonChatRestrictionsForced", 1)
```

Verifiera att följande fungerar utan ett enda Lua-fel eller taint-varning:
1. Öppna och stäng huvudfönstret med `/fqxp` samt **ESC**.
2. Byt flikar (Aktiva, Serier, Zon, Gear, Yrken, Strid) och hovra tooltips.
3. Visa/uppdatera **HUD** och **Combat/Blessing-kortet** medan `addonCombatRestrictionsForced = 1` (inga falska "SAKNAR AURA / SEAL"-larm och inga `SetAttribute`-fel).
4. Kör `/fqxp debug` och verifiera utskriften.
5. Stäng AV restriktions-CVars efter testet:

```lua
-- Återställ efter test
/run C_CVar.SetCVar("addonCombatRestrictionsForced", 0)
/run C_CVar.SetCVar("addonEncounterRestrictionsForced", 0)
/run C_CVar.SetCVar("addonMapRestrictionsForced", 0)
/run C_CVar.SetCVar("addonChatRestrictionsForced", 0)
```

*(Tips: Addonet **Addon Restriction Tester** (`/art`) ger kryssrutor för alla sex CVars direkt i spelet.)*

### C. Prestanda- & CPU-kontroll (`C_AddOnProfiler`)
Kontrollera addonets faktiska CPU-tid i spelet (eller direkt i `!BugTabs Forever`):

```lua
/run local p = C_AddOnProfiler; if p then print("FQXP peak ms:", p.GetAddOnMetric("ForeverQuestXP", Enum.AddOnProfilerMetric.PeakTime), "avg ms:", p.GetAddOnMetric("ForeverQuestXP", Enum.AddOnProfilerMetric.SessionAverageTime)) end
```

### D. Rekommenderade community-verktyg för manuell QA
* **`!BugTabs Forever`** — fångar Lua-fel, taint och visar CPU-tid per addon via `C_AddOnProfiler`.
* **`CheckThat`** — steg-för-steg-checklista inne i WoW Forever som överlever `/reload`.
* **`Forever UI Studio`** — pixel- och ankarpunktsinspektor mot Forever:s native UI.
