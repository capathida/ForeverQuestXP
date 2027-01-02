## Sammanfattning

<!-- Beskriv kort vad denna PR ändrar och varför. -->

## Relaterad issue

<!-- Använd t.ex. "Closes #12" eller "Relates to #4" -->
- 

## Typ av ändring

<!-- PR-titeln styr automatisk SemVer enligt docs/VERSIONING.md (ändra inte versionsnummer manuellt). -->
- [ ] `feat:` Ny funktion (`minor`)
- [ ] `fix:` Buggfix (`patch`)
- [ ] `perf:` / `refactor:` Prestanda eller kodstruktur (`patch`)
- [ ] `docs:` / `ci:` / `chore:` / `test:` Dokumentation, CI, tester eller underhåll (ingen bump)
- [ ] Breaking change (`!:` eller `BREAKING CHANGE:` — `major`)

## Checklista

- [ ] PR-titeln följer Conventional Commits och inga versionsnummer har bumpats manuellt (sköts av `version-bump.yml`).
- [ ] Full verifiering har körts lokalt (`python3 scripts/verify/run_all.py`) eller via CI utan fel.
- [ ] **Lua / WoW Forever (`16001`)** *(om tillämpligt)*:
  - [ ] Nya/flyttade `.lua`-filer ligger i `ForeverQuestXP.toc` i korrekt lagerordning (`Core/` → `Data/` → `Modules/` → `UI/` → `Commands.lua` → `Events.lua`).
  - [ ] Moduler håller sig inom storleksbudget (≤ 1 000 LOC) och följer Lua 5.1.
  - [ ] Eventuella *Secret Values* är skyddade (`issecretvalue` / `canaccessvalue` / `C_Secrets`) och `:SetAttribute` skyddas av `InCombatLockdown()`.
- [ ] **Python / MCP** *(om tillämpligt)*: `mcp_server/foreverquestxp_mcp.py` är fortsatt strikt read-only och `pytest tests/python/` passerar.
- [ ] **Dokumentation** *(om tillämpligt)*: `README.md` / `docs/*.md` har uppdaterats och relativa länkar fungerar.

## Testning

<!-- Beskriv kort hur ändringen verifierats (lokala tester, in-game i WoW Forever, MCP-klient, etc.). -->
