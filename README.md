<div align="center">

<p>🌐 <b>Language:</b> <b>English</b> | <a href="README.sv.md">Svenska</a></p>

<img src="docs/images/hero.jpg" alt="ForeverQuestXP — Your in-game leveling coach for World of Warcraft: Forever" width="850" />

### Your in-game leveling coach and all-in-one assistant for World of Warcraft: Forever

[![Version](https://img.shields.io/badge/Version-v0.17.1-4cc9f0?style=for-the-badge)](ForeverQuestXP.toc)
[![WoW Forever](https://img.shields.io/badge/WoW%20Forever-16001-f4a261?style=for-the-badge)](ForeverQuestXP.toc)
[![QuestieDB](https://img.shields.io/badge/QuestieDB-Optional-2a9d8f?style=for-the-badge)](docs/en/FEATURES.md)
[![MCP Server](https://img.shields.io/badge/MCP%20Server-Included-9b5de5?style=for-the-badge)](docs/en/MCP_SETUP.md)

[![Multi-Level Verification](https://github.com/capathida/ForeverQuestXP/actions/workflows/verify.yml/badge.svg?branch=main)](https://github.com/capathida/ForeverQuestXP/actions/workflows/verify.yml)
[![Tests](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fcapathida%2FForeverQuestXP%2Fgh-pages%2Fbadges%2Ftests.json&style=flat-square)](https://capathida.github.io/ForeverQuestXP/)
[![Luacheck Hygiene](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fcapathida%2FForeverQuestXP%2Fgh-pages%2Fbadges%2Fhygiene.json&style=flat-square)](https://capathida.github.io/ForeverQuestXP/)
[![MCP Parse](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fcapathida%2FForeverQuestXP%2Fgh-pages%2Fbadges%2Fmcp-perf.json&style=flat-square)](https://capathida.github.io/ForeverQuestXP/)
[![CI Dashboard](https://img.shields.io/badge/CI%20Dashboard-Live%20Metrics-1f6feb?style=flat-square&logo=githubactions&logoColor=white)](https://capathida.github.io/ForeverQuestXP/)

Skip Alt-Tabbing, scattered quest routes, and missed upgrades. ForeverQuestXP calculates which quests to do together for maximum XP/hour, spots gear upgrades in your bags and on the Auction House with 1 click, builds a smart craft & sell plan for Mining, Engineering & First Aid (bag + bank) — and gives Paladins a completely taint-free 1-click combat HUD for Blessings, Dispels, and role gear sets.

</div>

---

## Why ForeverQuestXP?

- **Smarter leveling — from 1 to 60:** Group active quests into *"Do Together"* clusters, get **XP-decay warnings before you ding**, avoid a full quest log with the `[Drop?]` advisor, and follow **Auto-Route** directly on your Leveling HUD with stabilized XP/hour and time-to-ding.
- **No missed upgrades:** Analyze every equipped slot (including weapon DPS & swing speed), equip better items from your bags in **1 click**, discover solo quest upgrades, run a **live Auction House scan**, and swap complete **Gear Sets** (`RET` / `TANK` / `HEAL`).
- **Full control over professions & gold (Bag + Bank):** Combine materials across bags and bank for **Mining, Engineering & First Aid** with a ready-made *Level NOW* plan, protection against accidentally selling future mats, craft-vs-raw-material profit calculator, and live AH sell prices.
- **Built for Paladins — zero combat taint:** Movable **Pally Coach HUD** with 1-click role swaps, Seal/swing/FSR timer bar, level- and talent-aware playbook, and 5 pre-created `SecureActionButtonTemplate` rows for Blessing, Purify/Cleanse (`Shift`), BoP (`Ctrl`), and Freedom (`Alt`) — working reliably in the middle of combat.

---

## Quick Install

1. **Download or clone the repository** and copy the addon files to your WoW Forever AddOns folder using the included PowerShell script:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\deploy.ps1
   ```

   **Target folder:**
   ```text
   C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverQuestXP
   ```

2. **(Optional, recommended)** Install **Questie / QuestieDB** to unlock the full database for unpicked quests, full Azeroth-wide quest chains, zone ranking, and quest reward gear upgrades.
3. **Launch the game** (or run `/reload`) and open the main window with:

   ```text
   /fqxp
   ```

---

<!-- Uncomment the section below once docs/images/tab-active.png and docs/images/pally-hud.gif have been added:

## A quick look inside the addon

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/tab-active.png" alt="Tab 2: Active quests, clusters, and XP decay" width="100%" /><br />
      <sub><b>Tab 2: Active</b> — Clusters ("Do Together"), XP-decay warnings &amp; 40-log advisor</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/pally-hud.gif" alt="Pally Coach HUD in action" width="100%" /><br />
      <sub><b>Pally Coach HUD</b> — 1-click role swap, Seal/FSR bar &amp; taint-free combat Blessings</sub>
    </td>
  </tr>
</table>

---
-->

## The 9 Tabs in `/fqxp`

1. **1. Done (`1. Gjorda`)** – All completed quests, searchable & sortable with logged XP and timestamps.
2. **2. Active (`2. Aktiva`)** – Sort by highest XP, *"Do Together"* clusters, distance, or ready first, with `[Drop?]` advice & XP-decay warnings.
3. **3. Pick Up (`3. Ta upp`)** – Unpicked quests in your zone/radius with start NPC, overlap against active quests, and breadcrumb filtering.
4. **4. Chains (`4. Serier`)** – Full quest chains across Azeroth with `[Active]` / `[Ready!]` / `[Pick Up]` status and total chain XP.
5. **5. Zones (`5. Zoner`)** – Ranks zones by available XP, quest/chain count, travel time (on foot vs mount), and equivalent levels.
6. **6. Gear (`6. Gear`)** – Weapon DPS & swing speed, 1-click bag upgrades, quest upgrades, live AH scanner & Gear Sets.
7. **7. Professions (`7. Yrken`)** – Mining, Engineering & First Aid (bag + bank) with Level-NOW plan, keep-protection, profit calculator & live AH prices.
8. **8. Dungeons (`8. Dung.`)** – Dungeon packages near your level with active + available XP, gear upgrades, *"Worth a run?"* & **Share with party**.
9. **9. Combat (`9. Strid`)** – Paladin playbook tailored to your level (2–60), talents, and weapon speed, plus Gear Sets, Blessing plan & instance tactics.

---

## Documentation & Deep Dives

- 📖 **[Full Feature & HUD Guide (`docs/en/FEATURES.md`)](docs/en/FEATURES.md)** *(🇸🇪 [Svenska](docs/sv/FEATURES.md))* – Detailed walkthrough of all 9 tabs, Leveling HUD, and Pally Coach HUD.
- ⌨️ **[Complete Command Reference (`docs/en/COMMANDS.md`)](docs/en/COMMANDS.md)** *(🇸🇪 [Svenska](docs/sv/COMMANDS.md))* – All `/fqxp` slash commands, aliases, and mouse/keyboard shortcuts.
- 🤖 **[MCP Server & AI Integration (`docs/en/MCP_SETUP.md`)](docs/en/MCP_SETUP.md)** *(🇸🇪 [Svenska](docs/sv/MCP_SETUP.md))* – Connect your WoW Forever character to AI tools via `mcp_server/foreverquestxp_mcp.py`.
- 🧱 **[Architecture & Domain Map (`docs/ARCHITECTURE.md`)](docs/ARCHITECTURE.md)** – Directory layout, TOC load order, `ns.*` contracts, and quick map of which 1–2 files to open per domain.
- 🛡️ **[Verification & WoW Forever Testing (`docs/VERIFICATION.md`)](docs/VERIFICATION.md)** – 5-level CI verification (`wow-secret-lint`, Secret Value tests, Taint analysis) and in-game checklist with Blizzard's restriction CVars.
- 🏷️ **[Automatic Versioning (`docs/VERSIONING.md`)](docs/VERSIONING.md) & [`CHANGELOG.md`](CHANGELOG.md)** – SemVer (`major`/`minor`/`patch`) per PR via Conventional Commits and `bump:*` labels with automatic tagging and GitHub Releases.

<details>
<summary><b>Quick in-game commands (click to expand)</b></summary>

<br />

| Command | Function |
| :--- | :--- |
| `/fqxp` | Open/close the main window (also closes cleanly with `ESC` without taint) |
| `/fqxp active` / `nearby` / `next` / `zones` | Jump directly to the corresponding leveling tab (Swedish aliases `aktiva` / `har` / `serier` / `zoner` also work) |
| `/fqxp gear` / `prof` / `dung` / `combat` | Jump directly to Gear, Professions, Dungeons, or Combat |
| `/fqxp hud` / `/fqxp pallyhud` | Show or hide the Leveling HUD or Pally Coach HUD |
| `/fqxp ret` / `tank` / `heal` | Switch active Paladin role and equip saved gear set |
| `/fqxp route` / `/fqxp loot` | Toggle Auto-Route on Leveling HUD or BoE & Recipe Loot alerts |
| `/fqxp resetxp` / `/fqxp undo` | Reset or undo the XP/hour session |
| `/fqxp sync` | Refresh the in-memory MCP snapshot (then run `/reload`) |
| `/fqxp stats` / `export` / `debug` | Quick stats, JSON export, or QuestieDB diagnostics |

See the full list with all aliases in [`docs/en/COMMANDS.md`](docs/en/COMMANDS.md).

</details>
