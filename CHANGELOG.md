# Changelog

Alla nämnvärda ändringar i **ForeverQuestXP** dokumenteras i den här filen.

Formatet bygger på [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) och projektet följer [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.17.1] - 2027-01-02

### Fixat
- **mcp:** retry vid halvskriven SavedVariables och UTF-8-avkodning av Lua-escapes (#14, #15) ([#52](https://github.com/capathida/ForeverQuestXP/pull/52))
## [0.17.0] - 2027-01-02

### Tillagt
- **architecture:** complete modularization with ARCHITECTURE.md & strict L4 guardrails (Phase 5) ([#49](https://github.com/capathida/ForeverQuestXP/pull/49))
## [0.16.6] - 2027-01-01

### Prestanda & Refaktorering
- **modules:** Fas 4b av #2 — modularisera Gear, Professions, Combat & HUD ([#48](https://github.com/capathida/ForeverQuestXP/pull/48))
## [0.16.5] - 2027-01-01

### Prestanda & Refaktorering
- **core,quests:** Fas 4a av #2 — modularisera Core/ och Modules/Quests/ ([#47](https://github.com/capathida/ForeverQuestXP/pull/47))
## [0.16.4] - 2027-01-01

### Prestanda & Refaktorering
- **data:** Fas 3 av #2 — separera statiska datatabeller till Data/ ([#45](https://github.com/capathida/ForeverQuestXP/pull/45))
## [0.16.3] - 2027-01-01

### Prestanda & Refaktorering
- **quests,events:** Fas 1 av #2 — separera Commands.lua, Events.lua och Modules/Quests/Export.lua ([#42](https://github.com/capathida/ForeverQuestXP/pull/42))
- **ui:** Fas 2 av #2 — modularisera UI.lua till UI/ med Tab Registry ([#44](https://github.com/capathida/ForeverQuestXP/pull/44))
## [0.16.2] - 2027-01-01

### Fixat
- **combat,tests,ci:** skydda secret UnitIsUnit (#36), lägg till regressionstester för #7–#11 (#35) & fixa L3 bandit-status ([#37](https://github.com/capathida/ForeverQuestXP/pull/37))
## [0.16.1] - 2027-01-01

### Fixat
- **gear:** Lagrar inte längre Classic AH `requiredLevel` som `itemLevel` ([`#23`](https://github.com/capathida/ForeverQuestXP/pull/23))
- **combat:** Strikt kontroll av spelarkälla för Blessings och auror ([`#24`](https://github.com/capathida/ForeverQuestXP/pull/24))
- **ui:** Köar dungeon-questdelning med `C_Timer.After` istället för synkron loop ([`#25`](https://github.com/capathida/ForeverQuestXP/pull/25))
- **hud:** Använder FIFO-köer i `RecordQuestTurnInXP` och `SyncXP` mot race conditions ([`#26`](https://github.com/capathida/ForeverQuestXP/pull/26))
- **gear:** Verifierar faktiskt equip-utfall i `EquipBagUpgrade` innan bekräftelse ([`#27`](https://github.com/capathida/ForeverQuestXP/pull/27))

### Infrastruktur & Automatisering
- **ci:** Infört 5-stegs verifieringspipeline, WoW Forever 16001 Secret Values-kontroller, sticky PR-rapporter, live CI-dashboard (`gh-pages`) samt CodeQL + Ruff Bandit SARIF ([`#29`](https://github.com/capathida/ForeverQuestXP/pull/29), [`#31`](https://github.com/capathida/ForeverQuestXP/pull/31), [`#33`](https://github.com/capathida/ForeverQuestXP/pull/33), [`#34`](https://github.com/capathida/ForeverQuestXP/pull/34))
- **versioning:** Infört automatisk SemVer-versionshantering (`major`/`minor`/`patch`) per PR med PR-preview, synkad Release-PR, `CHANGELOG.md`, git-taggar och GitHub Releases

## [0.16.0] - 2026-12-30

### Tillagt
- Initial release av **ForeverQuestXP** för WoW: Forever (`Interface: 16001`) med 9 flikar (`/fqxp`), Leveling HUD, Paladin Coach HUD, Gear/AH-analys, Yrkesplan (Mining, Engineering, First Aid) samt read-only MCP-server (`mcp_server/foreverquestxp_mcp.py`).

[Unreleased]: https://github.com/capathida/ForeverQuestXP/compare/v0.17.1...HEAD
[0.17.1]: https://github.com/capathida/ForeverQuestXP/compare/v0.17.0...v0.17.1
[0.17.0]: https://github.com/capathida/ForeverQuestXP/compare/v0.16.6...v0.17.0
[0.16.6]: https://github.com/capathida/ForeverQuestXP/compare/v0.16.5...v0.16.6
[0.16.5]: https://github.com/capathida/ForeverQuestXP/compare/v0.16.4...v0.16.5
[0.16.4]: https://github.com/capathida/ForeverQuestXP/compare/v0.16.3...v0.16.4
[0.16.3]: https://github.com/capathida/ForeverQuestXP/compare/v0.16.2...v0.16.3
[0.16.2]: https://github.com/capathida/ForeverQuestXP/compare/v0.16.1...v0.16.2
[0.16.1]: https://github.com/capathida/ForeverQuestXP/releases/tag/v0.16.1
[0.16.0]: https://github.com/capathida/ForeverQuestXP/releases/tag/v0.16.0
