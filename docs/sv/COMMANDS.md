🌐 **Språk:** [English](../en/COMMANDS.md) | **Svenska**

# Kommandoreferens (`/fqxp`)

Samtliga slash-kommandon i ForeverQuestXP fungerar med både `/fqxp` och `/foreverquestxp` (definierade i `SlashCmdList["FOREVERQUESTXP"]` i `Commands.lua`). Kommandon är skiftlägesokänsliga.

---

## Huvudfönster & Flikar

| Kommando | Alias | Beskrivning |
| :--- | :--- | :--- |
| `/fqxp` | `/foreverquestxp` | Öppna eller stäng huvudfönstret (kommer ihåg senaste flik & position; stängs även med `ESC` utan taint) |
| `/fqxp gjorda` | `done` | Öppna Flik **1. Gjorda** (alla avklarade quests) |
| `/fqxp aktiva` | `active`, `xp` | Öppna Flik **2. Aktiva** (aktiva quests, kluster, XP-decay & 40-logg-rådgivare) |
| `/fqxp har` | `here`, `nearby` | Öppna Flik **3. Ta upp** (ej tagna quests i närheten / samma målområde) |
| `/fqxp serier` | `rec`, `next` | Öppna Flik **4. Serier** (bästa quest-serierna över hela Azeroth) |
| `/fqxp zoner` | `zones` | Öppna Flik **5. Zoner** (bästa zoner rankade efter tillgänglig XP & restid) |
| `/fqxp gear` | `utrustning`, `ah` | Öppna Flik **6. Gear** (utrustning, bag-uppgraderingar, AH-skanner & Gear-Sets) |
| `/fqxp yrken` | `prof`, `mining`, `eng` | Öppna Flik **7. Yrken** (Mining, Engineering & First Aid, bag + bank) |
| `/fqxp dung` | `dungeons`, `dungeon` | Öppna Flik **8. Dung.** (dungeon-paket & delning med grupp) |
| `/fqxp strid` | `combat`, `pally`, `grupp` | Öppna Flik **9. Strid** (Paladin-spelbok, roller, Blessing-plan & instans-taktik) |

---

## HUD:ar, Auto-Rutt & Larm

| Kommando | Alias | Beskrivning |
| :--- | :--- | :--- |
| `/fqxp hud` | — | Visa eller göm **Leveling HUD** (XP/timme, tid till ding, 3-färgad XP-bar & Auto-Rutt) |
| `/fqxp pallyhud` | `combathud` | Visa eller göm **Pally Coach HUD** (rollbyte, timer-bar & 1-klicks Blessings) |
| `/fqxp rutt` | `route` | Slå av eller på **Auto-Rutt**-raden på Leveling HUD |
| `/fqxp loot` | — | Slå av eller på **BoE & Recept Loot-larm** i chatten |
| `/fqxp resetxp` | — | Nollställ aktuell XP/timme-session på Leveling HUD |
| `/fqxp undo` | `angra`, `ångra`, `undoreset` | Ångra senaste nollställningen av XP/timme-sessionen |

---

## Paladin-roller & Gear-Sets

| Kommando | Beskrivning |
| :--- | :--- |
| `/fqxp ret` | Byt aktiv roll till **RET** och utrusta sparat `RET`-gear-set om ett sådant finns |
| `/fqxp tank` | Byt aktiv roll till **TANK** och utrusta sparat `TANK`-gear-set om ett sådant finns |
| `/fqxp heal` | Byt aktiv roll till **HEAL** och utrusta sparat `HEAL`-gear-set om ett sådant finns |

> **Tips:** För att spara nuvarande gear som set för en roll, `Shift + klicka` eller `högerklicka` på rollknappen i **Pally Coach HUD** (eller klicka **Spara Set** på Flik 9).

---

## Export, Synk & Felsökning

| Kommando | Alias | Beskrivning |
| :--- | :--- | :--- |
| `/fqxp export` | `json` | Öppna exportfönstret med komplett quest- och karaktärsdata i **JSON-format** |
| `/fqxp text` | `summary` | Öppna exportfönstret med en läsbar **textsammanfattning** |
| `/fqxp stats` | — | Uppdaterar data och skriver en snabb sammanfattning (gjorda quests, aktiva, logg-XP, redo-XP och databas-backend) i chatten |
| `/fqxp sync` | — | Uppdaterar MCP-snapshoten i minnet (kör därefter `/reload` i spelet för att skriva filen till disk) |
| `/fqxp unhide` | — | Återställer alla manuellt dolda quests (högerklick) och automatiskt dolda quests (ej erbjudna av NPC) |
| `/fqxp why <questID>` | — | Inspekterar råmetadata från QuestieDB för ett specifikt quest-ID (t.ex. `/fqxp why 98230`), inklusive krav på ras/klass/förquests, breadcrumb-status och varför questen eventuellt filtrerats bort |
| `/fqxp debug` | — | Kontrollerar addon-version, QuestieDB-status (`_G.LibQuestieDB`), aktiv databas-backend, `raceID` och statistik från senaste rekommendationsskanningen |

> Alla okända underkommandon (t.ex. `/fqxp help`) skriver ut en kommandosammanfattning direkt i chatten.

---

## Snabbkommandon med mus & tangentbord

- **Leveling HUD:**
  - `Vänsterklick`: Öppnar huvudfönstret (eller hoppar direkt till Flik 2 om ny level är redo att lämnas in).
  - `Shift + högerklick`: Nollställer XP/timme-sessionen.
  - `Vänsterklick` på **Auto-Rutt**: Sätter kartnål på Stopp #1 (`Shift + vänsterklick` skriver `/way` i chatten).
  - `Högerklick` på **Auto-Rutt**: Döljer/hoppar över Stopp #1.
- **Pally Coach HUD (gruppknappar):**
  - `Vänsterklick`: Kasta tilldelad Blessing (fungerar i strid).
  - `Shift + vänsterklick`: Purify / Cleanse.
  - `Ctrl + vänsterklick`: Blessing of Protection (BoP).
  - `Alt + vänsterklick`: Blessing of Freedom.
  - `Högerklick` (ur strid): Byt tilldelad Blessing för spelaren.
