🌐 **Language:** **English** | [Svenska](../sv/FEATURES.md)

# Features in ForeverQuestXP (v0.17.1)

ForeverQuestXP is an all-in-one leveling, gear, profession, and Paladin combat addon built for **World of Warcraft: Forever** (`Interface: 16001`), with optional **QuestieDB** support for complete quest, chain, and reward analysis.

---

## The Main Window (`/fqxp`)

The main window opens and closes with `/fqxp` (or via the minimap button), remembers both its last position and active tab, and closes cleanly with `ESC` without UI taint. At the top, a clickable **Smart Coach banner** points you directly to your next best action alongside a quick search box for quest names, zones, or Quest IDs.

### 1. Done (`1. Gjorda`)
- Collects all completed quests via `C_QuestLog.GetAllCompletedQuestIDs`.
- Searchable and sortable by **Most Recent**, **ID (highest/lowest)**, **Name (A–Z)**, and **Distance**.
- Displays logged XP and turn-in timestamps for quests completed while the addon is active.

### 2. Active (`2. Aktiva`)
- Gives a full overview of your quest log with total log XP, turn-in-ready XP, and distance.
- **Sorting:** Highest XP, **Do Together** (clusters of quests sharing overlapping objective areas), Distance, Ready First, Zone, or Level.
- **40-Quest Log Advisor (`[Släng?]`):** Highlights quests that are safe to abandon when your quest log nears capacity.
- **Pre-Ding XP Decay Warning:** Warns in advance if active quests risk losing XP when you level up.

### 3. Pick Up (`3. Ta upp`)
- Lists unpicked quests in your current zone or within a selectable radius (`Current zone`, `< 500 yd`, `< 1,000 yd`, `< 1,500 yd`, `< 2,500 yd`).
- **View modes:** `Unpicked`, `All (+log)`, and `For Active` (shows only unpicked quests sharing an objective area with your active quests).
- **Sorting:** Distance, Same Objective, Chain XP, Single XP, or Level.
- Shows start NPC, distance, overlap with active quests, automatic **breadcrumb filtering** (hides skipped lead-in quests), and class tags (e.g. `[Paladin]`).
- Right-click to manually hide quests (restore anytime with `/fqxp unhide`).

### 4. Chains (`4. Serier`)
- Maps complete quest chains across all of Azeroth and ranks them by remaining **Chain XP**, Distance, Single XP, or Level.
- Displays clear status per chain (`[Aktiv]` / `[Klar!]` / `[Hämta]`), filters between active chains, new chains, and all, plus an adjustable level range.
- Hover any row to inspect the full step-by-step history and total chain XP.

### 5. Zones (`5. Zoner`)
- Ranks every zone by **Total XP**, **Distance**, **Most Quests**, or **Most Chains**.
- Estimates **travel time** (accounting for foot speed vs mount) and how many **levels** the available quest XP in the zone represents.

### 6. Gear (`6. Gear`)
- Analyzes all equipment slots with iLvl, stats, armor type, plus **weapon DPS and swing speed**.
- **Sorting:** Weakest First, Best Quest Upgrade, Lowest iLvl, or Slot Order.
- **1-Click Bag Upgrades:** Immediately flags better items in your bags and lets you equip them with a single click.
- **Solo Quest Upgrades:** Matches your weakest slots against active and available quest rewards.
- **Live Auction House Scanner (`Skanna AH`):** Scans live auctions directly in the AH window and highlights cost-effective upgrades for your weak slots within your budget.
- **Gear Set Manager:** Saves and swaps complete equipment sets for `RET`, `TANK`, and `HEAL`.
- **BoE & Recipe Loot Alerts:** Notifies you in chat when you loot valuable BoE upgrades or recipes (toggle via `/fqxp loot`).

### 7. Professions (`7. Yrken`)
- Full support for **Mining**, **Engineering**, and **First Aid** combining both **Bag and Bank** inventory (bank contents sync automatically when you open your bank).
- **View filters:**
  - `Levla NU` (*Level NOW*) – Clear step-by-step plan showing exactly which recipes to craft for the fastest skill-ups using materials you already own.
  - `Spara / Sälj` (*Keep / Sell*) – Protects materials needed for upcoming skill tiers and flags surplus items safe to sell.
  - `Mina / Samla` (*Mine / Gather*) – Recommended Mining zones for your current skill level.
  - `Nytta + Vinst` (*Utility + Profit*) – Calculator comparing crafted item value against raw materials.
  - `Allt` (*All*) – Combined overview.
- **Live AH Sell Prices (`Kolla Säljpriser`):** Fetches current Auction House sell prices for your sellable materials and crafts.

### 8. Dungeons (`8. Dung.`)
- Aggregates dungeon packages near your level and sorts by **Most Total XP**, **Most Quests**, or **Closest Level**.
- Shows how many dungeon quests you already hold vs are missing (with pickup NPC), total quest XP, matching gear upgrades, and an overall verdict (*"Worth a run?"*).
- **Share with Party button:** Shares your active dungeon quests with your group directly from the tab.

### 9. Combat (`9. Strid`)
- Tailored **Paladin playbook** that adapts automatically to **your level** (including every even trainer level from 2–60), **your active talents**, and **weapon speed**.
- **View filters:** `All`, `Sets & Group`, `Role Guide`, and `Instance Tactics`.
- Toolbar quick buttons to swap role (`RET`/`TANK`/`HEAL`), save your current gear as the active role set, and toggle the **Pally Coach HUD**.
- Includes an automatic party **Blessing plan** and instance-specific tactics.

---

## Floating HUDs

### Leveling HUD (`/fqxp hud`)
A compact, movable HUD giving full visibility into your leveling pace without cluttering the screen:
- **Stabilized XP/hour & time to ding:** Separates quest XP (60-minute rolling window) and mob XP (15-minute rolling window), pauses automatically after `> 5 min` AFK, and persists across `/reload`.
- **3-color XP bar:**
  - **Purple:** Current XP.
  - **Green:** Ready to turn in (highlights when completed quests are enough to ding).
  - **Blue:** In-progress active quests in your log.
- **Auto-Route (`Nästa Stopp`):** Travel-time-optimized GPS chain directly inside the HUD.
  - **Left-click:** Sets a map pin on Stop #1 (`Shift + left-click` prints `/way` in chat).
  - **Right-click:** Hides/skips Stop #1 if the quest is unavailable.
  - **Hover:** Displays the entire route with distances, estimated travel time, Hearthstone optimization, and total XP.
- **Town Check & milestones:** Reminds you of class trainers, gear upgrades, or town errands when arriving in town or approaching a trainer level.
- **Quick interactions:** Left-click opens the main window (or jumps directly to Tab 2 if a ding is ready). `Shift + right-click` resets the XP/hour session (undoable via `/fqxp undo`).

### Pally Coach HUD (`/fqxp pallyhud`)
A movable combat HUD built for Paladins — completely **taint-free in combat** via pre-created `SecureActionButtonTemplate` buttons:
- **1-click role & gear-set toggle (`RET` | `TANK` | `HEAL`):**
  - **Left-click:** Switches active combat role and equips the saved gear set (out of combat).
  - **Shift-click / Right-click:** Saves your current equipment as the gear set for that role.
- **Live tactical alert bar & timer bar:** Displays urgent combat reminders alongside real-time bars for **Seal timer / swing timer / 5-second rule (FSR)**.
- **5 `SecureActionButtonTemplate` rows (`player` + `party1..4`):**
  - **Left-click:** Casts the assigned **Blessing** directly (works in combat).
  - **Shift + left-click:** Casts **Purify / Cleanse** (automatically highlights dispellable debuffs).
  - **Ctrl + left-click:** Casts **Blessing of Protection (BoP)**.
  - **Alt + left-click:** Casts **Blessing of Freedom** (alerts when a party member is snared/rooted).
  - **Right-click (out of combat):** Manually cycles which Blessing is assigned to that player.

---

## See Also

- [Command Reference (`docs/en/COMMANDS.md`)](COMMANDS.md)
- [MCP Server & AI Integration (`docs/en/MCP_SETUP.md`)](MCP_SETUP.md)
- [Architecture & Domain Map (`docs/ARCHITECTURE.md`)](../ARCHITECTURE.md)
