🌐 **Language:** **English** | [Svenska](../sv/MCP_SETUP.md)

# MCP Server & AI Integration (`docs/en/MCP_SETUP.md`)

ForeverQuestXP includes a local **Model Context Protocol (MCP)** server (`mcp_server/foreverquestxp_mcp.py`) that allows AI clients (such as Antigravity, Claude Desktop, or other MCP-compatible tools) to read live data about your **World of Warcraft: Forever** character — strictly **read-only** with **zero external Python dependencies**.

---

## How It Works

1. **In-memory addon snapshot:**
   Inside WoW, `Collector.WriteMCPSnapshot()` writes a clean JSON snapshot into the `mcpSnapshotJSON` field of your character's `SavedVariablesPerCharacter` (`ForeverQuestXPCharDB`).
2. **Flush to disk via `/reload` or logout:**
   WoW writes its `SavedVariables` files to disk only when you run `/reload` or log out.
   - To force a fresh snapshot before reloading, run `/fqxp sync` followed by `/reload` in-game.
   - To include bank inventory in profession analysis, open your bank once before running `/reload`.
3. **Read-only access via the MCP server:**
   `mcp_server/foreverquestxp_mcp.py` scans for per-character `ForeverQuestXP.lua` files under WoW's `WTF\Account` directory (sorted by most recently modified), extracts `mcpSnapshotJSON`, and responds over `stdio` using JSON-RPC 2.0.

### Default `SavedVariables` Path

The server automatically searches for files matching:

```text
<WOW_FOREVER_WTF>\<ACCOUNT>\<REALM>\<CHARACTER>\SavedVariables\ForeverQuestXP.lua
```

- **Default (`DEFAULT_WTF_ROOT`):**
  `C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account`
- **Custom path:** Set the `WOW_FOREVER_WTF` environment variable if WoW Forever is installed in another location (e.g. `D:\Games\World of Warcraft\_forever_\WTF\Account`).

---

## Requirements & Configuration

- **Python 3.9+** (uses only the Python standard library — no `pip install` required).
- **ForeverQuestXP** installed and enabled in WoW Forever, with at least one `/reload` completed.

### Example MCP Client Configuration (`mcp_config.json`)

```json
{
  "mcpServers": {
    "foreverquestxp": {
      "command": "python",
      "args": [
        "C:\\path\\to\\ForeverQuestXP\\mcp_server\\foreverquestxp_mcp.py"
      ],
      "env": {
        "WOW_FOREVER_WTF": "C:\\Program Files (x86)\\World of Warcraft\\_forever_\\WTF\\Account"
      }
    }
  }
}
```

> Omit the `env` block if your WoW Forever installation uses the default path.

---

## Exposed MCP Tools

The server (`foreverquestxp`, JSON-RPC 2.0 over stdio) exposes the following **10 tools**:

| Tool | Parameters | What It Returns |
| :--- | :--- | :--- |
| `wow_list_characters` | *(none)* | List of all WoW Forever characters with a local `ForeverQuestXP.lua` file, sorted by most recently synced (name, realm, class, level, zone, addon version). |
| `wow_get_status` | `character?` | Character live status: level, class, race, zone, coordinates, XP, stabilized XP/hour (Quests vs Mobs), mobs killed, Smart Coach tips, gear/profession summary, **Auto-Route**, **combat role**, and sync age. |
| `wow_get_active_quests` | `character?`, `hide_dungeons?`, `solo_only?`, `ready_only?` | All active quests in your quest log with XP, objective progress, target area/turn-in NPC, coordinates, distance, and overlapping *"Do Together"* clusters. |
| `wow_get_nearby_quests` | `character?`, `max_distance_yards?`, `current_zone_only?`, `overlap_only?`, `hide_dungeons?`, `solo_only?`, `limit?` (default `25`) | Unpicked quests near your character or sharing objective areas with active quests — ideal before heading out into a zone. |
| `wow_get_best_chains` | `character?`, `zone?`, `hide_dungeons?`, `solo_only?`, `unpicked_only?`, `limit?` (default `15`) | Top quest chains ranked by remaining chain XP, including full step-by-step progression and current step. |
| `wow_get_best_zones` | `character?`, `sort_by?` (`totalXP` \| `distance` \| `available`), `limit?` (default `15`) | Zones ranked by total available quest XP, equivalent levels, quest/chain count, and travel distance. |
| `wow_get_gear` | `character?`, `weak_only?` | Current equipment (all slots with iLvl, stats, armor type, and status), weakest slots, matching quest upgrades, concrete AH buying advice (category, level range, best suffix & budget), and current gold. |
| `wow_get_professions` | `character?` | Mining, Engineering & First Aid skill levels, materials across Bag & Bank (with keep/smelt/sell guidance), next recipes to craft for fastest skill-ups + profit, recommended Mining zones, and bank contents. |
| `wow_get_dungeons` | `character?` | Aggregated dungeon packages near your character's level: active vs missing quests (with pickup NPC), total quest XP, and matching gear upgrades. |
| `wow_check_completed` | `character?`, `quest_ids?` (`integer[]`) | Checks whether specific quest IDs have been completed, plus total completed quest count and most recently turned-in quests. |

---

## Troubleshooting

- **No character `SavedVariables` found:** Verify that `WOW_FOREVER_WTF` points to the right `WTF\Account` directory and that you have run `/reload` at least once with ForeverQuestXP enabled.
- **Stale data (high `ageSeconds`):** Run `/fqxp sync` followed by `/reload` in WoW Forever to flush the latest snapshot to disk.
- **Missing bank contents in `wow_get_professions`:** Open your bank in-game so `Professions.SnapshotBank()` captures your bank inventory, then run `/reload`.
