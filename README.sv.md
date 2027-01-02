<div align="center">

<p>🌐 <b>Språk:</b> <a href="README.md">English</a> | <b>Svenska</b></p>

<img src="docs/images/hero.jpg" alt="ForeverQuestXP — Din in-game leveling-coach för World of Warcraft: Forever" width="850" />

### Din in-game leveling-coach och allt-i-ett-assistent för World of Warcraft: Forever

[![Version](https://img.shields.io/badge/Version-v0.17.1-4cc9f0?style=for-the-badge)](ForeverQuestXP.toc)
[![WoW Forever](https://img.shields.io/badge/WoW%20Forever-16001-f4a261?style=for-the-badge)](ForeverQuestXP.toc)
[![QuestieDB](https://img.shields.io/badge/QuestieDB-Optional-2a9d8f?style=for-the-badge)](docs/sv/FEATURES.md)
[![MCP-Server](https://img.shields.io/badge/MCP--Server-Inkluderad-9b5de5?style=for-the-badge)](docs/sv/MCP_SETUP.md)

[![Multi-Level Verification](https://github.com/capathida/ForeverQuestXP/actions/workflows/verify.yml/badge.svg?branch=main)](https://github.com/capathida/ForeverQuestXP/actions/workflows/verify.yml)
[![Tests](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fcapathida%2FForeverQuestXP%2Fgh-pages%2Fbadges%2Ftests.json&style=flat-square)](https://capathida.github.io/ForeverQuestXP/)
[![Luacheck Hygiene](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fcapathida%2FForeverQuestXP%2Fgh-pages%2Fbadges%2Fhygiene.json&style=flat-square)](https://capathida.github.io/ForeverQuestXP/)
[![MCP Parse](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fcapathida%2FForeverQuestXP%2Fgh-pages%2Fbadges%2Fmcp-perf.json&style=flat-square)](https://capathida.github.io/ForeverQuestXP/)
[![CI Dashboard](https://img.shields.io/badge/CI%20Dashboard-Live%20Metrics-1f6feb?style=flat-square&logo=githubactions&logoColor=white)](https://capathida.github.io/ForeverQuestXP/)

Slipp Alt-Tab, spretiga quest-rutter och missade uppgraderingar. ForeverQuestXP räknar ut vilka quests du ska göra ihop för högst XP/timme, hittar gear-uppgraderingar i väskorna och på AH med 1 klick, bygger en smart craft- och säljplan för Mining, Engineering & First Aid (bag + bank) — och ger Paladins en helt taint-fri 1-klicks strids-HUD för Blessings, Dispel och roll-sets.

</div>

---

## Varför ForeverQuestXP?

- **Smartare leveling — från start till 60:** Gruppera aktiva quests i *"Gör ihop"*-kluster, få **XP-decay-varningar innan du dingar**, slipp full quest-logg med `[Släng?]`-rådgivaren och följ **Auto-Rutt** direkt på din Leveling HUD med stabiliserad XP/timme och tid till ding.
- **Inga missade uppgraderingar:** Analysera all utrustning (inkl. vapen-DPS & svinghastighet), utrusta bättre prylar ur väskorna med **1 klick**, hitta solo-quest-uppgraderingar, kör **live Auction House-skanning** och växla kompletta **Gear-Sets** (`RET` / `TANK` / `HEAL`).
- **Full koll på yrken & guld (Bag + Bank):** Samla material från både väskor och bank för **Mining, Engineering & First Aid** med färdig *Levla NU*-plan, skydd mot att råka sälja framtida mats, craft-vs-råmaterial-vinstkalkylator och live AH-säljpriser.
- **Byggd för Paladins — helt utan taint:** Flyttbar **Pally Coach HUD** med 1-klicks rollbyte, Seal-/sving-/FSR-timer, level- och talent-anpassad spelbok samt 5 förskapade `SecureActionButtonTemplate`-rader för Blessing, Purify/Cleanse (`Shift`), BoP (`Ctrl`) och Freedom (`Alt`) — som fungerar mitt i strid.

---

## Snabbinstallation

1. **Ladda ner eller klona repot** och kopiera addon-filerna till din WoW Forever AddOns-mapp med det medföljande PowerShell-skriptet:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1
   ```

   **Målmapp:**
   ```text
   C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverQuestXP
   ```

2. **(Valfritt, rekommenderat)** Installera **Questie / QuestieDB** om du vill låsa upp hela databasen för ej tagna quests, fulla quest-serier över Azeroth, zonranking och quest-belöningsuppgraderingar.
3. **Starta spelet** (eller kör `/reload`) och öppna huvudfönstret med:

   ```text
   /fqxp
   ```

---

<!-- Avkommentera nedanstående sektion när docs/images/tab-active.png och docs/images/pally-hud.gif har lagts till:

## En snabb titt inuti addonet

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/tab-active.png" alt="Flik 2: Aktiva quests, kluster och XP-decay" width="100%" /><br />
      <sub><b>Flik 2: Aktiva</b> — Kluster ("Gör ihop"), XP-decay-varningar &amp; 40-logg-rådgivare</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/pally-hud.gif" alt="Pally Coach HUD i aktion" width="100%" /><br />
      <sub><b>Pally Coach HUD</b> — 1-klicks rollbyte, Seal/FSR-mätare &amp; taint-fria Blessings i strid</sub>
    </td>
  </tr>
</table>

---
-->

## De 9 flikarna i `/fqxp`

1. **1. Gjorda** – Alla avklarade quests, sökbara & sorterbara med loggad XP och tidpunkt.
2. **2. Aktiva** – Sortera på högst XP, *"Gör ihop"*-kluster, avstånd eller redo först, med `[Släng?]`-råd & XP-decay-varning.
3. **3. Ta upp** – Ej tagna quests i din zon/radie med start-NPC, överlapp mot aktiva quests och breadcrumb-filtrering.
4. **4. Serier** – Hela quest-kedjor över Azeroth med `[Aktiv]` / `[Klar!]` / `[Hämta]`-status och total kedje-XP.
5. **5. Zoner** – Rankar zoner efter tillgänglig XP, antal quests/serier, restid (till fots vs mount) och motsvarande levels.
6. **6. Gear** – Vapen-DPS & svinghastighet, 1-klicks bag-uppgraderingar, quest-uppgraderingar, live AH-skanner & Gear-Sets.
7. **7. Yrken** – Mining, Engineering & First Aid (bag + bank) med levla-nu-plan, spara-skydd, vinstkalkylator & live AH-priser.
8. **8. Dung.** – Dungeon-paket nära din level med aktiv + hämtbar XP, gear-uppgraderingar, *"Värt en runda?"* & **Dela med grupp**.
9. **9. Strid** – Paladin-spelbok anpassad efter level (2–60), talents och vapenhastighet, Gear-Sets, Blessing-plan & instans-taktik.

---

## Dokumentation & Fördjupning

- 📖 **[Alla funktioner & HUD-guider (`docs/sv/FEATURES.md`)](docs/sv/FEATURES.md)** *(🇬🇧 [English](docs/en/FEATURES.md))* – Detaljerad genomgång av alla 9 flikar, Leveling HUD och Pally Coach HUD.
- ⌨️ **[Komplett kommandoreferens (`docs/sv/COMMANDS.md`)](docs/sv/COMMANDS.md)** *(🇬🇧 [English](docs/en/COMMANDS.md))* – Alla `/fqxp`-kommandon, alias och mus-/tangentbordsgenvägar.
- 🤖 **[MCP-server & AI-integration (`docs/sv/MCP_SETUP.md`)](docs/sv/MCP_SETUP.md)** *(🇬🇧 [English](docs/en/MCP_SETUP.md))* – Koppla din WoW Forever-karaktär till AI-verktyg via `mcp_server/foreverquestxp_mcp.py`.
- 🧱 **[Arkitektur & Domänkarta (`docs/ARCHITECTURE.md` — engelska)](docs/ARCHITECTURE.md)** – Mappstruktur, laddningsordning, `ns.*`-kontrakt och snabbkarta över vilka 1–2 filer du öppnar per område.
- 🛡️ **[Verifiering & WoW Forever-testning (`docs/VERIFICATION.md` — engelska)](docs/VERIFICATION.md)** – 5-stegs CI-verifiering (`wow-secret-lint`, Secret Value-tester, Taint-analys) samt in-game checklista med Blizzards restriktions-CVars.
- 🏷️ **[Automatisk versionshantering (`docs/VERSIONING.md` — engelska)](docs/VERSIONING.md) & [`CHANGELOG.md`](CHANGELOG.md)** – SemVer (`major`/`minor`/`patch`) per PR via Conventional Commits och `bump:*`-labels med automatisk release, taggning och GitHub Releases.

<details>
<summary><b>Snabbkommandon i spelet (klicka för att fälla ut)</b></summary>

<br />

| Kommando | Funktion |
| :--- | :--- |
| `/fqxp` | Öppna/stäng huvudfönstret (stängs även med `ESC` utan taint) |
| `/fqxp aktiva` / `har` / `serier` / `zoner` | Hoppa direkt till respektive leveling-flik |
| `/fqxp gear` / `yrken` / `dung` / `strid` | Hoppa direkt till Gear, Yrken, Dungeons eller Strid |
| `/fqxp hud` / `/fqxp pallyhud` | Visa eller göm Leveling HUD respektive Pally Coach HUD |
| `/fqxp ret` / `tank` / `heal` | Byt aktiv Paladin-roll och utrusta sparat gear-set |
| `/fqxp rutt` / `/fqxp loot` | Slå av/på Auto-Rutt på HUD respektive BoE & Recept Loot-larm |
| `/fqxp resetxp` / `/fqxp undo` | Nollställ eller ångra XP/timme-sessionen |
| `/fqxp sync` | Uppdatera MCP-snapshoten i minnet (kör sedan `/reload`) |
| `/fqxp stats` / `export` / `debug` | Snabbstatistik, JSON-export eller QuestieDB-felsökning |

Se hela listan med alla alias i [`docs/sv/COMMANDS.md`](docs/sv/COMMANDS.md).

</details>
