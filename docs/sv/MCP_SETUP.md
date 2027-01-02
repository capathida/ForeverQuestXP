🌐 **Språk:** [English](../en/MCP_SETUP.md) | **Svenska**

# MCP-server & AI-integration (`docs/sv/MCP_SETUP.md`)

ForeverQuestXP inkluderar en lokal **Model Context Protocol (MCP)**-server (`mcp_server/foreverquestxp_mcp.py`) som låter AI-klienter (t.ex. Antigravity, Claude Desktop eller andra MCP-kompatibla verktyg) läsa live-data om din karaktär i **World of Warcraft: Forever** — helt **read-only** och med **noll externa Python-beroenden**.

---

## Hur det fungerar

1. **Addonets snapshot i minnet:**
   Inuti WoW skriver `Collector.WriteMCPSnapshot()` en ren JSON-snapshot till fältet `mcpSnapshotJSON` i karaktärens `SavedVariablesPerCharacter` (`ForeverQuestXPCharDB`).
2. **Synk till disk via `/reload` eller utloggning:**
   WoW skriver sina `SavedVariables`-filer till disk först vid `/reload` eller när du loggar ut.
   - Vill du tvinga en färsk snapshot innan du reloadar, kör `/fqxp sync` följt av `/reload` i spelet.
   - För att få med bankinnehåll i yrkesanalysen, öppna banken en gång innan `/reload`.
3. **Read-only-läsning via MCP-servern:**
   `mcp_server/foreverquestxp_mcp.py` skannar efter karaktärsspecifika `ForeverQuestXP.lua`-filer under WoW:s `WTF\Account`-mapp (sorterat efter senast ändrad fil), extraherar `mcpSnapshotJSON` och svarar över `stdio` med JSON-RPC 2.0.

### Standard-sökväg till `SavedVariables`

Servern letar automatiskt efter filer som matchar:

```text
<WOW_FOREVER_WTF>\<KONTO>\<REALM>\<KARAKTÄR>\SavedVariables\ForeverQuestXP.lua
```

- **Standardvärde (`DEFAULT_WTF_ROOT`):**
  `C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account`
- **Anpassad sökväg:** Sätt miljövariabeln `WOW_FOREVER_WTF` om du har installerat WoW Forever på en annan plats (t.ex. `D:\Games\World of Warcraft\_forever_\WTF\Account`).

---

## Krav & Konfiguration

- **Python 3.9+** (använder enbart Python standard library — inget `pip install` behövs).
- **ForeverQuestXP** installerat och aktivt i WoW Forever, med minst en körd `/reload`.

### Exempel på MCP-klientkonfiguration (`mcp_config.json`)

```json
{
  "mcpServers": {
    "foreverquestxp": {
      "command": "python",
      "args": [
        "C:\\sökväg\\till\\ForeverQuestXP\\mcp_server\\foreverquestxp_mcp.py"
      ],
      "env": {
        "WOW_FOREVER_WTF": "C:\\Program Files (x86)\\World of Warcraft\\_forever_\\WTF\\Account"
      }
    }
  }
}
```

> Utelämna `env`-blocket om din WoW Forever-installation ligger på standardsökvägen.

---

## Exponerade MCP-verktyg

Servern (`foreverquestxp`, protokoll JSON-RPC 2.0 över stdio) exponerar följande **10 verktyg**:

| Verktyg | Parametrar | Vad det returnerar |
| :--- | :--- | :--- |
| `wow_list_characters` | *(inga)* | Lista över alla WoW Forever-karaktärer som har `ForeverQuestXP.lua` på datorn, sorterade efter senast synkade (namn, realm, klass, level, zon, addon-version). |
| `wow_get_status` | `character?` | Karaktärens live-status: level, klass, ras, zon, koordinater, XP, stabiliserad XP/timme (Quests vs Monster), antal dödade mobs, Smart Coach-tips, gear-/yrkessammanfattning, **Auto-Rutt**, **stridsroll** och synkålder. |
| `wow_get_active_quests` | `character?`, `hide_dungeons?`, `solo_only?`, `ready_only?` | Alla aktiva quests i quest-loggen med XP, målprogress, målområde/inlämnings-NPC, koordinater, avstånd och överlappande *"Gör ihop"*-kluster. |
| `wow_get_nearby_quests` | `character?`, `max_distance_yards?`, `current_zone_only?`, `overlap_only?`, `hide_dungeons?`, `solo_only?`, `limit?` (default `25`) | Ej tagna quests nära karaktären eller som delar målområde med aktiva quests — perfekt innan man ger sig ut i en zon. |
| `wow_get_best_chains` | `character?`, `zone?`, `hide_dungeons?`, `solo_only?`, `unpicked_only?`, `limit?` (default `15`) | Bästa quest-serierna rankade på kvarvarande kedje-XP, inklusive full steg-för-steg-lista och nuvarande steg. |
| `wow_get_best_zones` | `character?`, `sort_by?` (`totalXP` \| `distance` \| `available`), `limit?` (default `15`) | Rankade zoner utifrån total tillgänglig quest-XP, motsvarande antal levels, antal quests/serier och avstånd. |
| `wow_get_gear` | `character?`, `weak_only?` | Nuvarande utrustning (alla slots med iLvl, stats, rustningstyp och status), svagaste slots, matchande quest-uppgraderingar, konkreta AH-köpråd (kategori, level-intervall, bästa suffix & budget) samt aktuellt guld. |
| `wow_get_professions` | `character?` | Mining-, Engineering- & First Aid-skill, material i både Bag & Bank (med behåll/smält/sälj-bedömning), nästa recept att crafta för snabbast skill + vinst, rekommenderade Mining-zoner samt bankinnehåll. |
| `wow_get_dungeons` | `character?` | Samlade dungeon-paket nära karaktärens level: aktiva vs saknade quests (inkl. hämtnings-NPC), total quest-XP och passande gear-uppgraderingar. |
| `wow_check_completed` | `character?`, `quest_ids?` (`integer[]`) | Kontrollerar om specifika quest-ID:n är avklarade, samt visar totalt antal gjorda quests och senast inlämnade quests. |

---

## Felsökning

- **"Hittade inga karaktärs-SavedVariables"**: Kontrollera att `WOW_FOREVER_WTF` pekar på rätt `WTF\Account`-mapp och att du har kört `/reload` minst en gång med ForeverQuestXP aktivt.
- **Gammal data (hög `ageSeconds`)**: Kör `/fqxp sync` och sedan `/reload` i WoW Forever för att skriva den senaste snapshoten till disk.
- **Saknat bankinnehåll i `wow_get_professions`**: Öppna din bank i spelet så att `Professions.SnapshotBank()` sparar bankens innehåll, och kör därefter `/reload`.
