🌐 **Språk:** [English](../en/FEATURES.md) | **Svenska**

# Funktioner i ForeverQuestXP (v0.17.1)

ForeverQuestXP är ett komplett leveling-, gear-, yrkes- och Paladin-stridsaddon byggt för **World of Warcraft: Forever** (`Interface: 16001`), med valfritt stöd för **QuestieDB** för fullständig quest-, kedje- och belöningsanalys.

---

## Huvudfönstret (`/fqxp`)

Huvudfönstret öppnas och stängs med `/fqxp` (eller via minimap-knappen), kommer ihåg både sin senaste position och aktiv flik, och kan stängas med `ESC` utan UI-taint. Längst upp finns en klickbar **Smart Coach-banner** som leder dig direkt till nästa bästa åtgärd, samt ett snabbsökfält för namn, zon eller Quest ID.

### 1. Gjorda (`1. Gjorda`)
- Samlar samtliga avklarade quests via `C_QuestLog.GetAllCompletedQuestIDs`.
- Sökbar och sorterbar på **Senast gjord**, **ID (högst/lägst)**, **Namn (A–Ö)** och **Avstånd**.
- Visar loggad XP och tidpunkt för inlämningar som skett med addonet aktivt.

### 2. Aktiva (`2. Aktiva`)
- Ger full överblick över hela din quest-logg med total logg-XP, redo-XP och avstånd.
- **Sortering:** Högst XP, **Gör ihop** (kluster av quests med överlappande målområden), Avstånd, Redo först, Zon eller Level.
- **40-quest-logg-rådgivare (`[Släng?]`):** Markerar vilka quests som är säkra att släppa när quest-loggen närmar sig fullt.
- **XP-decay-varning före ding:** Varnar i förväg om aktiva quests riskerar att tappa XP när du går upp i level.

### 3. Ta upp (`3. Ta upp`)
- Visar ej tagna quests i din nuvarande zon eller inom valbar radie (`Denna zon`, `< 500 yd`, `< 1 000 yd`, `< 1 500 yd`, `< 2 500 yd`).
- **Visningslägen:** `Ej tagna`, `Alla (+logg)` och `För aktiva` (visar bara ej tagna quests som delar målområde med dina aktiva quests).
- **Sortering:** Avstånd, Samma mål, Kedje-XP, Enskild XP eller Level.
- Visar start-NPC, avstånd, överlapp mot aktiva quests, automatisk **breadcrumb-filtrering** (döljer passerade hänvisningsquests) samt klassmarkeringar (t.ex. `[Paladin]`).
- Högerklick låter dig dölja quests manuellt (återställs med `/fqxp unhide`).

### 4. Serier (`4. Serier`)
- Kartlägger hela quest-kedjor över hela Azeroth och rankar dem på kvarvarande **Kedje-XP**, Avstånd, Enskild XP eller Level.
- Visar tydlig status per kedja (`[Aktiv]`, `[Klar!]`, `[Hämta]`), filtrering mellan aktiva serier, nya serier och alla, samt justerbart level-spann.
- Hovra över en rad för att se hela steg-för-steg-historiken och total kedje-XP.

### 5. Zoner (`5. Zoner`)
- Rankar alla zoner utifrån **Total XP**, **Avstånd**, **Flest quests** eller **Flest serier**.
- Räknar ut beräknad **restid** (tar hänsyn till gånghastighet vs mount) och hur många **levels** den tillgängliga quest-XP:n i zonen motsvarar.

### 6. Gear (`6. Gear`)
- Analyserar samtliga utrustningsslots med iLvl, stats, rustningstyp samt **vapen-DPS och svinghastighet**.
- **Sortering:** Svagast först, Bästa quest-uppgr., Lägst iLvl eller Slot-ordning.
- **1-klicks bag-uppgraderingar:** Flaggar direkt om du har en bättre pryl i väskorna och låter dig utrusta den med ett klick.
- **Solo-quest-uppgraderingar:** Matchar dina svagaste slots mot aktiva och tillgängliga quest-belöningar.
- **Live Auction House-skanner (`Skanna AH`):** Skannar aktuella auktioner direkt i AH-fönstret och lyfter fram prisvärda uppgraderingar utifrån dina svaga slots och din budget.
- **Gear-Set Manager:** Sparar och växlar kompletta utrustningsset för `RET`, `TANK` och `HEAL`.
- **BoE & Recept Loot-larm:** Meddelar i chatten när du lootar värdefulla BoE-uppgraderingar eller recept (kan växlas med `/fqxp loot`).

### 7. Yrken (`7. Yrken`)
- Komplett stöd för **Mining**, **Engineering** och **First Aid** med sammanslagen överblick över både **Bag och Bank** (bankinnehållet synkas automatiskt när du öppnar banken).
- **Vyfilter:**
  - `Levla NU` – Tydlig steg-för-steg-plan över exakt vilka recept du ska crafta för snabbast skill-ups med material du redan har.
  - `Spara / Sälj` – Skyddar material du behöver för framtida skill-nivåer och markerar överskott som kan säljas.
  - `Mina / Samla` – Rekommenderade Mining-zoner för din aktuella skill.
  - `Nytta + Vinst` – Kalkylator som jämför craft-värde mot råmaterial.
  - `Allt` – Samlad översikt.
- **Live AH-säljpriser (`Kolla Säljpriser`):** Hämtar aktuella säljpriser på Auction House för dina säljbara material och crafts.

### 8. Dung. (`8. Dung.`)
- Samlar dungeon-paket nära din level och sorterar på **Mest Total XP**, **Flest Quests** eller **Närmast Level**.
- Visar hur många dungeon-quests du redan har kontra saknar (med hämtnings-NPC), total quest-XP, passande gear-uppgraderingar och en samlad bedömning (*"Värt en runda?"*).
- **Dela med grupp-knapp:** Delar dina aktiva dungeon-quests med gruppen direkt från fliken.

### 9. Strid (`9. Strid`)
- Skräddarsydd **Paladin-spelbok** som automatiskt anpassas efter **din level** (inkl. varje jämn tränar-level 2–60), **dina aktiva talents** och **vapenhastighet**.
- **Vyfilter:** `Allt`, `Sets & Grupp`, `Roll-guide` och `Instans-taktik`.
- Snabbknappar direkt i verktygsfältet för att växla roll (`Roll: RET/TANK/HEAL`), spara nuvarande gear som aktivt roll-set (`Spara Set`) samt visa/gömma **Pally Coach HUD**.
- Innehåller gruppens automatiska **Blessing-plan** och instansspecifika taktiker.

---

## Flytande HUD:ar

### Leveling HUD (`/fqxp hud`)
En kompakt, flyttbar HUD som ger full kontroll på leveling-tempot utan att täcka skärmen:
- **Stabiliserad XP/timme & tid till ding:** Separerar quest-XP (60-minutersfönster) och monster-XP (15-minutersfönster), pausar automatiskt vid `> 5 min` AFK och överlever `/reload`.
- **3-färgad XP-bar:**
  - **Lila:** Nuvarande XP.
  - **Grön:** Redo att lämna in (lyser upp med *"NY LEVEL REDO!"* när dina klara quests räcker till ding).
  - **Blå:** Pågående aktiva quests i loggen.
- **Auto-Rutt (`Nästa Stopp`):** Restidsoptimerad GPS-kedja direkt i HUD:en.
  - **Vänsterklick:** Sätter kartnål på Stopp #1 (`Shift + vänsterklick` skriver `/way` i chatten).
  - **Högerklick:** Döljer/hoppar över Stopp #1 om questen saknas.
  - **Hovra:** Visar hela rutten med avstånd, beräknad restid, Hearthstone-optimering och total XP.
- **`[Stadscheck]` & milstolpar:** Påminner om klass-tränare, ny gear eller stadssysslor när du kommer till en stad eller närmar dig en ny tränar-level.
- **Snabbinteraktion:** Vänsterklick öppnar huvudfönstret (eller hoppar direkt till Flik 2 om du har ding redo). `Shift + högerklick` nollställer XP/timme-sessionen (kan ångras med `/fqxp undo`).

### Pally Coach HUD (`/fqxp pallyhud`)
En flyttbar stridskort-HUD byggd för Paladins — helt **taint-fri i strid** tack vare förskapade `SecureActionButtonTemplate`-knappar:
- **1-klicks roll- och gear-set-byte (`RET` | `TANK` | `HEAL`):**
  - **Vänsterklick:** Byter aktiv stridsroll och tar på det sparade gear-setet (ur strid).
  - **Shift+klick / Högerklick:** Sparar din nuvarande utrustning som gear-set för den rollen.
- **Taktisk live-larmrad & timer-mätare:** Visar akuta stridspåminnelser samt realtidsmätare för **Seal-timer / svingtimer / 5-sekundersregel (FSR)**.
- **5 `SecureActionButtonTemplate`-rader (`player` + `party1..4`):**
  - **Vänsterklick:** Kastar tilldelad **Blessing** direkt (fungerar även mitt i strid).
  - **Shift + vänsterklick:** Kastar **Purify / Cleanse** (markerar automatiskt dispellbara debuffs).
  - **Ctrl + vänsterklick:** Kastar **Blessing of Protection (BoP)**.
  - **Alt + vänsterklick:** Kastar **Blessing of Freedom** (varnar när en gruppmedlem är snarad/rotad).
  - **Högerklick (ur strid):** Växlar manuellt vilken Blessing som är tilldelad spelaren.

---

## Se även

- [Kommandoreferens (`docs/sv/COMMANDS.md`)](COMMANDS.md)
- [MCP-server & AI-integration (`docs/sv/MCP_SETUP.md`)](MCP_SETUP.md)
- [Arkitektur & Domänkarta (`docs/ARCHITECTURE.md` — engelska)](../ARCHITECTURE.md)
