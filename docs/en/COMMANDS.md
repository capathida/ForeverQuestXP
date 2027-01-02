🌐 **Language:** **English** | [Svenska](../sv/COMMANDS.md)

# Command Reference (`/fqxp`)

All slash commands in ForeverQuestXP work with both `/fqxp` and `/foreverquestxp` (defined in `SlashCmdList["FOREVERQUESTXP"]` in `Commands.lua`). Commands are case-insensitive.

---

## Main Window & Tabs

| Command | Aliases | Description |
| :--- | :--- | :--- |
| `/fqxp` | `/foreverquestxp` | Open or close the main window (remembers last tab & position; also closes with `ESC` without taint) |
| `/fqxp done` | `gjorda` | Open Tab **1. Done (`1. Gjorda`)** (all completed quests) |
| `/fqxp active` | `aktiva`, `xp` | Open Tab **2. Active (`2. Aktiva`)** (active quests, clusters, XP-decay & 40-log advisor) |
| `/fqxp nearby` | `here`, `har` | Open Tab **3. Pick Up (`3. Ta upp`)** (unpicked nearby quests / overlapping objectives) |
| `/fqxp next` | `rec`, `serier` | Open Tab **4. Chains (`4. Serier`)** (best quest chains across all of Azeroth) |
| `/fqxp zones` | `zoner` | Open Tab **5. Zones (`5. Zoner`)** (best zones ranked by available XP & travel time) |
| `/fqxp gear` | `utrustning`, `ah` | Open Tab **6. Gear (`6. Gear`)** (equipped gear, bag upgrades, AH scanner & Gear Sets) |
| `/fqxp prof` | `yrken`, `mining`, `eng` | Open Tab **7. Professions (`7. Yrken`)** (Mining, Engineering & First Aid, bag + bank) |
| `/fqxp dung` | `dungeons`, `dungeon` | Open Tab **8. Dungeons (`8. Dung.`)** (dungeon packages & party quest sharing) |
| `/fqxp combat` | `strid`, `pally`, `grupp` | Open Tab **9. Combat (`9. Strid`)** (Paladin playbook, roles, Blessing plan & instance tactics) |

---

## HUDs, Auto-Route & Alerts

| Command | Aliases | Description |
| :--- | :--- | :--- |
| `/fqxp hud` | — | Show or hide the **Leveling HUD** (XP/hour, time to ding, 3-color XP bar & Auto-Route) |
| `/fqxp pallyhud` | `combathud` | Show or hide the **Pally Coach HUD** (role swap, timer bar & 1-click Blessings) |
| `/fqxp route` | `rutt` | Toggle the **Auto-Route** row on the Leveling HUD |
| `/fqxp loot` | — | Toggle **BoE & Recipe Loot Alerts** in chat |
| `/fqxp resetxp` | — | Reset the current XP/hour session on the Leveling HUD |
| `/fqxp undo` | `angra`, `ångra`, `undoreset` | Undo the most recent XP/hour session reset |

---

## Paladin Roles & Gear Sets

| Command | Description |
| :--- | :--- |
| `/fqxp ret` | Switch active role to **RET** and equip the saved `RET` gear set if present |
| `/fqxp tank` | Switch active role to **TANK** and equip the saved `TANK` gear set if present |
| `/fqxp heal` | Switch active role to **HEAL** and equip the saved `HEAL` gear set if present |

> **Tip:** To save your current gear as a set for a role, `Shift + click` or `right-click` the role button on the **Pally Coach HUD** (or click **Spara Set** on Tab 9).

---

## Export, Sync & Diagnostics

| Command | Aliases | Description |
| :--- | :--- | :--- |
| `/fqxp export` | `json` | Open the export dialog with complete quest & character data in **JSON format** |
| `/fqxp text` | `summary` | Open the export dialog with a readable **text summary** |
| `/fqxp stats` | — | Refreshes data and prints a quick summary (completed quests, active, log XP, ready XP, and DB backend) in chat |
| `/fqxp sync` | — | Refreshes the in-memory MCP snapshot (then run `/reload` in-game to flush it to disk) |
| `/fqxp unhide` | — | Restores all manually hidden quests (right-click) and auto-hidden quests (not offered by NPC) |
| `/fqxp why <questID>` | — | Inspects raw QuestieDB metadata for a specific quest ID (e.g. `/fqxp why 98230`), including race/class/prerequisite checks, breadcrumb status, and filter reasons |
| `/fqxp debug` | — | Displays addon version, QuestieDB status (`_G.LibQuestieDB`), active DB backend, `raceID`, and statistics from the latest recommendation scan |

> Any unrecognized subcommand (e.g. `/fqxp help`) prints a command summary directly in chat.

---

## Mouse & Keyboard Shortcuts

- **Leveling HUD:**
  - `Left-click`: Opens the main window (or jumps directly to Tab 2 if a new level is ready to turn in).
  - `Shift + right-click`: Resets the XP/hour session.
  - `Left-click` on **Auto-Route**: Places a map pin on Stop #1 (`Shift + left-click` prints `/way` in chat).
  - `Right-click` on **Auto-Route**: Hides/skips Stop #1.
- **Pally Coach HUD (party rows):**
  - `Left-click`: Cast assigned Blessing (works in combat).
  - `Shift + left-click`: Purify / Cleanse.
  - `Ctrl + left-click`: Blessing of Protection (BoP).
  - `Alt + left-click`: Blessing of Freedom.
  - `Right-click` (out of combat): Cycle the assigned Blessing for that player.
