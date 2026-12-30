local _, ns = ...

local Collector = ns.Collector
local Professions = ns.Professions

Professions.skills = {}        -- [lowerName] = { name, rank, maxRank }
Professions.bagMats = {}       -- [itemID] = count
Professions.bankMats = {}      -- [itemID] = count (sparas i ns.charDB.bankSnapshot vid BANKFRAME_OPENED)
Professions.totalMats = {}     -- [itemID] = bag + bank
Professions.rows = {}          -- Rader för Tab 7 ("7. Yrken")
Professions.matInventory = {}
Professions.gatherGoals = {}
Professions.summary = {
    miningRank = 0,
    miningMax = 0,
    engRank = 0,
    engMax = 0,
    bankSyncedAt = 0,
    miningZones = "",
    craftableNowCount = 0,
    sellableCount = 0,
    gatherGoalCount = 0,
}

-- ============================================================================
-- Katalog över Mining & Engineering-material (Classic / WoW Forever)
-- mineReq = lägsta Mining-skill som krävs för att faktiskt kunna gräva malmen/stenen
-- ============================================================================

local MAT_DB = {
    -- Malmer (Ores)
    [2770]  = { name = "Copper Ore",           cat = "ore",   mineReq = 1,   smeltMin = 1,   smeltGrey = 70,  barID = 2840, keepUntilEng = 150, zones = "Elwynn, Dun Morogh, Westfall" },
    [2771]  = { name = "Tin Ore",              cat = "ore",   mineReq = 65,  smeltMin = 65,  smeltGrey = 75,  barID = 3576, keepUntilEng = 185, zones = "Wetlands, Duskwood, Redridge, Hillsbrad" },
    [2775]  = { name = "Silver Ore",           cat = "ore",   mineReq = 75,  smeltMin = 75,  smeltGrey = 130, barID = 2842, keepUntilEng = 250, zones = "Wetlands, Duskwood, Hillsbrad (sällsynt i Tin)" },
    [2772]  = { name = "Iron Ore",             cat = "ore",   mineReq = 125, smeltMin = 125, smeltGrey = 160, barID = 3575, keepUntilEng = 225, zones = "Hillsbrad, Arathi Highlands, Alterac, 1k Needles" },
    [2776]  = { name = "Gold Ore",             cat = "ore",   mineReq = 155, smeltMin = 155, smeltGrey = 185, barID = 3577, keepUntilEng = 250, zones = "Arathi, Alterac, Badlands (sällsynt i Iron)" },
    [3858]  = { name = "Mithril Ore",          cat = "ore",   mineReq = 175, smeltMin = 175, smeltGrey = 230, barID = 3860, keepUntilEng = 275, zones = "Badlands, Tanaris, Hinterlands, Searing Gorge" },
    [7911]  = { name = "Truesilver Ore",       cat = "ore",   mineReq = 230, smeltMin = 230, smeltGrey = 250, barID = 6037, keepUntilEng = 290, zones = "Hinterlands, Tanaris, Felwood (sällsynt i Mithril)" },
    [10620] = { name = "Thorium Ore",          cat = "ore",   mineReq = 245, smeltMin = 250, smeltGrey = 290, barID = 12359,keepUntilEng = 300, zones = "Un'Goro, Winterspring, EPL, Silithus" },

    -- Tackor (Bars)
    [2840]  = { name = "Copper Bar",           cat = "bar",   mineReq = 1,   oreID = 2770,  keepUntilEng = 150, zones = "Copper Veins (Elwynn, Westfall)", sellHint = "Para ihop med Tin -> Bronze Bar så länge du har Tin, sälj överskott på AH!" },
    [3576]  = { name = "Tin Bar",              cat = "bar",   mineReq = 65,  oreID = 2771,  keepUntilEng = 185, zones = "Tin Veins (Hillsbrad, Wetlands, Duskwood)", sellHint = "Blanda 1 Tin + 1 Copper -> 2 Bronze Bar (till Bronze Framework & Explosive Sheep)!" },
    [2841]  = { name = "Bronze Bar",           cat = "bar",   mineReq = 65,  keepUntilEng = 185, zones = "Smält 1 Copper + 1 Tin (Wetlands/Hillsbrad)", sellHint = "BEHÅLL! Används till Bronze Framework (145-160), Gizmos & Explosive Sheep!" },
    [2842]  = { name = "Silver Bar",           cat = "bar",   mineReq = 75,  oreID = 2775,  keepUntilEng = 250, saveQty = 10, zones = "Silver Veins (Hillsbrad, Wetlands)", sellHint = "SPARA ~10 st till framtida Engineering-gadgets, sälj överskott dyrt på AH!" },
    [3575]  = { name = "Iron Bar",             cat = "bar",   mineReq = 125, oreID = 2772,  keepUntilEng = 225, zones = "Iron Veins (Hillsbrad, Arathi, Alterac)", sellHint = "BEHÅLL ALLT! Behövs till Iron Strut (160), Gyrochronatom (170) & Iron Grenade (175)!" },
    [3577]  = { name = "Gold Bar",             cat = "bar",   mineReq = 155, oreID = 2776,  keepUntilEng = 250, saveQty = 8,  zones = "Gold Veins (kräver Mining 155+)", sellHint = "SPARA ~8 st till Gold Power Core (150), Gyrochronatom (170) & Rocket Boots!" },
    [3859]  = { name = "Steel Bar",            cat = "bar",   mineReq = 125, keepUntilEng = 230, saveQty = 6,  zones = "Smält Iron + Coal (Mining 165-175)", sellHint = "SPARA 4-6 st till framtida gadgets, sälj överskott på AH!" },
    [3860]  = { name = "Mithril Bar",          cat = "bar",   mineReq = 175, oreID = 3858,  keepUntilEng = 275, zones = "Mithril Deposits (Mining 175+: Badlands, Tanaris)", sellHint = "BEHÅLL ALLT! Behövs massor från Eng 195 ända till 275+!" },
    [6037]  = { name = "Truesilver Bar",       cat = "bar",   mineReq = 230, oreID = 7911,  keepUntilEng = 290, saveQty = 10, zones = "Truesilver (Mining 230+: Hinterlands, Tanaris)", sellHint = "SPARA ~10 st (Truesilver Transformer 260 & topp-gadgets), sälj överskott dyrt!" },
    [12359] = { name = "Thorium Bar",          cat = "bar",   mineReq = 245, oreID = 10620, keepUntilEng = 300, zones = "Thorium Veins (Mining 245+: Un'Goro, Winterspring)", sellHint = "BEHÅLL ALLT! Behövs till Thorium Widget & Thorium Tube (250-300)!" },

    -- Stenar & Krut (Stones & Blasting Powder)
    [2835]  = { name = "Rough Stone",          cat = "stone",  mineReq = 1,   keepUntilEng = 75,  zones = "Copper Veins", sellHint = "Används bara upp till Eng 75 – sälj överskott på AH!" },
    [2836]  = { name = "Coarse Stone",         cat = "stone",  mineReq = 65,  keepUntilEng = 125, zones = "Tin Veins", sellHint = "Används bara upp till Eng 125 – sälj överskott på AH!" },
    [2838]  = { name = "Heavy Stone",          cat = "stone",  mineReq = 125, keepUntilEng = 205, zones = "Iron Veins (Hillsbrad, Arathi, Alterac)", sellHint = "BEHÅLL ALLT! Gör Heavy Blasting Powder till Explosive Sheep & Iron Grenades!" },
    [7912]  = { name = "Solid Stone",          cat = "stone",  mineReq = 175, keepUntilEng = 300, zones = "Mithril Deposits (kräver Mining 175+)", sellHint = "BEHÅLL ALLT! Solid Blasting Powder behövs 175-250 + Sapper Charges!" },
    [12365] = { name = "Dense Stone",          cat = "stone",  mineReq = 245, keepUntilEng = 300, zones = "Thorium Veins (kräver Mining 245+)", sellHint = "BEHÅLL ALLT! Dense Blasting Powder (250-300)!" },
    [4357]  = { name = "Rough Blasting Powder",  cat = "powder", mineReq = 1,   keepUntilEng = 75,  zones = "Crafta av Rough Stone" },
    [4364]  = { name = "Coarse Blasting Powder", cat = "powder", mineReq = 65,  keepUntilEng = 125, zones = "Crafta av Coarse Stone" },
    [4377]  = { name = "Heavy Blasting Powder",  cat = "powder", mineReq = 125, rawStoneID = 2838, keepUntilEng = 205, zones = "Crafta av Heavy Stone (från Iron Veins)" },
    [10505] = { name = "Solid Blasting Powder",  cat = "powder", mineReq = 175, rawStoneID = 7912, stonePerPowder = 2, keepUntilEng = 300, zones = "Crafta av Solid Stone (från Mithril)" },
    [15992] = { name = "Dense Blasting Powder",  cat = "powder", mineReq = 245, rawStoneID = 12365, stonePerPowder = 2, keepUntilEng = 300, zones = "Crafta av Dense Stone (från Thorium)" },

    -- Ädelstenar (Gems – framtidsskyddade!)
    [774]   = { name = "Malachite",            cat = "gem",   keepUntilEng = 125, saveQty = 2, sellHint = "Passerad Eng-nivå – sälj på AH!" },
    [818]   = { name = "Tigerseye",            cat = "gem",   keepUntilEng = 125, saveQty = 2, sellHint = "Passerad Eng-nivå – sälj på AH!" },
    [1210]  = { name = "Shadowgem",            cat = "gem",   keepUntilEng = 165, saveQty = 4, sellHint = "SPARA 2-4 st (Minor Recombobulator / gadgets), sälj överskott på AH!" },
    [1206]  = { name = "Moss Agate",           cat = "gem",   keepUntilEng = 200, saveQty = 4, sellHint = "SPARA 2-4 st (Green Tinted Goggles 150), sälj överskott på AH!" },
    [1705]  = { name = "Lesser Moonstone",     cat = "gem",   keepUntilEng = 210, saveQty = 4, sellHint = "SPARA 2-4 st (Bright-Eye Goggles 175 / framtida gadgets), sälj överskott!" },
    [1529]  = { name = "Jade",                 cat = "gem",   keepUntilEng = 260, saveQty = 4, sellHint = "SPARA 3-4 st! Behövs till Green Lens (245) & Battle Chicken (230)!" },
    [3864]  = { name = "Citrine",              cat = "gem",   keepUntilEng = 260, saveQty = 4, sellHint = "SPARA 4 st! Behövs till Fire Goggles (205) & Mithril Dragonling!" },
    [7909]  = { name = "Aquamarine",           cat = "gem",   keepUntilEng = 275, saveQty = 4, sellHint = "SPARA 4 st! Behövs till Catseye/Rose Goggles & World Enlarger!" },
    [7910]  = { name = "Star Ruby",            cat = "gem",   keepUntilEng = 300, saveQty = 4, sellHint = "SPARA 4 st! Behövs till Rocket Helmet, Mind Control Cap & Force Reactive Disk!" },
    [12361] = { name = "Blue Sapphire",        cat = "gem",   keepUntilEng = 300, saveQty = 4, sellHint = "SPARA! Endgame Engineering (260-300)!" },
    [12364] = { name = "Huge Emerald",         cat = "gem",   keepUntilEng = 300, saveQty = 2, sellHint = "SPARA 2 st för endgame-recept, sälj överskott dyrt!" },
    [12799] = { name = "Large Opal",           cat = "gem",   keepUntilEng = 300, saveQty = 2, sellHint = "SPARA 2 st för endgame-recept, sälj överskott dyrt!" },
    [12800] = { name = "Azerothian Diamond",   cat = "gem",   keepUntilEng = 300, saveQty = 2, sellHint = "SPARA 2 st för endgame-recept, sälj överskott dyrt!" },
    [12363] = { name = "Arcane Crystal",       cat = "gem",   keepUntilEng = 300, saveQty = 2, sellHint = "GULDGRUVA! Spara till Arcanite/endgame eller sälj svindyrt!" },

    -- Elementals
    [7067]  = { name = "Elemental Earth",      cat = "special", keepUntilEng = 300, saveQty = 6, sellHint = "SPARA ~6 st (Harm Prevention Belt / Goblin Mortar / Force Reactive Disk)!" },
    [7068]  = { name = "Elemental Fire",       cat = "special", keepUntilEng = 300, saveQty = 6, sellHint = "SPARA ~6 st (Fire Goggles 205 / Goblin Rocket Boots 225)!" },
    [7075]  = { name = "Core of Earth",        cat = "special", keepUntilEng = 300, saveQty = 4, sellHint = "SPARA ~4 st (200-300 Engineering-gadgets)!" },
    [7077]  = { name = "Heart of Fire",        cat = "special", keepUntilEng = 300, saveQty = 4, sellHint = "SPARA ~4 st (Goblin Rocket Boots / Flame Deflector)!" },

    -- Tyg & Läder
    [2589]  = { name = "Linen Cloth",          cat = "cloth",   keepUntilEng = 75,  zones = "Humanoids Lv 5-15" },
    [2592]  = { name = "Wool Cloth",           cat = "cloth",   keepUntilEng = 185, zones = "Humanoids Lv 16-26 / AH", sellHint = "SPARA! Behövs till Bronze Framework (145-160) & Explosive Sheep (150-170)!" },
    [4306]  = { name = "Silk Cloth",           cat = "cloth",   keepUntilEng = 215, zones = "Humanoids Lv 27-38 (Hillsbrad/Arathi)", sellHint = "SPARA! Behövs till Iron Grenades (175-205) & Jumper Cables!" },
    [4338]  = { name = "Mageweave Cloth",      cat = "cloth",   keepUntilEng = 260, zones = "Humanoids Lv 38-48", sellHint = "SPARA! Behövs till Unstable Trigger & Sapper Charges (200-260)!" },
    [14047] = { name = "Runecloth",            cat = "cloth",   keepUntilEng = 300, zones = "Humanoids Lv 48-60", sellHint = "SPARA! Behövs till Thorium Widget (260-285)!" },
    [2319]  = { name = "Medium Leather",       cat = "leather", keepUntilEng = 185, zones = "Köp billigt på AH (beasts Lv 20-30)", sellHint = "SPARA! Behövs till Bronze Framework (145-160) – köp billigt på AH!" },
    [4234]  = { name = "Heavy Leather",        cat = "leather", keepUntilEng = 240, zones = "Köp på AH (beasts Lv 30-40)", sellHint = "SPARA ~15-20 st (Adv. Target Dummy 185, Rocket Boots 225, Mind Control Cap)!" },
    [4304]  = { name = "Thick Leather",        cat = "leather", keepUntilEng = 285, zones = "Köp på AH (beasts Lv 40-50)", sellHint = "SPARA ~15-20 st (Green Lens 245, Rocket Helmet 235)!" },
    [8170]  = { name = "Rugged Leather",       cat = "leather", keepUntilEng = 300, zones = "Köp på AH (beasts Lv 50-60)", sellHint = "SPARA ~15 st (260-300 Engineering)!" },

    -- Delar & Vinst-crafts
    [4359]  = { name = "Handful of Copper Bolts", cat = "part", keepUntilEng = 150, zones = "Crafta av Copper Bar" },
    [4361]  = { name = "Copper Tube",          cat = "part",   keepUntilEng = 150, zones = "Crafta av Copper Bar" },
    [4371]  = { name = "Bronze Tube",          cat = "part",   keepUntilEng = 225, saveQty = 3, sellHint = "SPARA 2-3 st (framtida scopes/gadgets), SÄLJ överskott dyrt på AH (Duskwood-quest)!" },
    [4404]  = { name = "Silver Contact",       cat = "part",   keepUntilEng = 250, saveQty = 10, sellHint = "SPARA ~10 st (framtida gadgets), SÄLJ överskott på AH!" },
    [4375]  = { name = "Whirring Bronze Gizmo",cat = "part",   keepUntilEng = 185, zones = "Crafta av Bronze + Wool", sellHint = "SPARA! Används direkt i Explosive Sheep (150-170) & gadgets!" },
    [4382]  = { name = "Bronze Framework",     cat = "part",   keepUntilEng = 210, zones = "Crafta av 2 Bronze + 1 Med Leather + 1 Wool", sellHint = "SPARA! Används till Explosive Sheep (150-170) & Adv. Target Dummy (185)!" },
    [4387]  = { name = "Iron Strut",           cat = "part",   keepUntilEng = 225, zones = "Crafta av 2 Iron Bar (Eng 160)", sellHint = "SPARA! Används till Adv. Target Dummy (185) & Jumper Cables!" },
    [10558] = { name = "Gold Power Core",      cat = "part",   keepUntilEng = 250, zones = "Crafta av 1 Gold Bar (Eng 150, ger 3 st!)", sellHint = "SPARA! Används direkt till Gyrochronatom (170) & Rocket Boots!" },
    [4389]  = { name = "Gyrochronatom",        cat = "part",   keepUntilEng = 260, saveQty = 4, sellHint = "SPARA ~4 st (Adv. Dummy & Gnomish/Goblin-gadgets), SÄLJ överskott på AH!" },
    [4366]  = { name = "Target Dummy",         cat = "profit", keepUntilEng = 0,   sellHint = "ANVÄND SJÄLV (tauntar mobs i 15s!) eller sälj på AH!" },
    [4369]  = { name = "Deadly Blunderbuss",   cat = "profit", keepUntilEng = 0,   sellHint = "SÄLJ PÅ AH! Hög efterfrågan (Ashenvale-quest)!" },
    [4384]  = { name = "Explosive Sheep",      cat = "profit", keepUntilEng = 0,   sellHint = "ANVÄND SJÄLV (kul AoE-skada!) eller sälj på AH!" },
    [4390]  = { name = "Iron Grenade",         cat = "profit", keepUntilEng = 0,   sellHint = "GULDVÄRD SJÄLV (30yd AoE-stun + interrupt!) eller sälj i stacks på AH!" },
    [10559] = { name = "Mithril Tube",         cat = "part",   keepUntilEng = 260, saveQty = 6, sellHint = "SPARA ~6 st (Gnomish/Goblin-gadgets 205-250), SÄLJ överskott dyrt på AH!" },
    [10561] = { name = "Mithril Casing",       cat = "part",   keepUntilEng = 250, zones = "Crafta av Mithril Bar" },
    [10560] = { name = "Unstable Trigger",     cat = "part",   keepUntilEng = 250, zones = "Crafta av Mithril + Mageweave + Solid Powder" },
    [15994] = { name = "Thorium Widget",       cat = "profit", keepUntilEng = 0,   sellHint = "SÄLJ PÅ AH! Populär för Darkmoon Faire & crafts!" },
    [16000] = { name = "Thorium Tube",         cat = "profit", keepUntilEng = 0,   sellHint = "SÄLJ PÅ AH! Högt värde!" },
    [7191]  = { name = "Fused Wiring",         cat = "profit", keepUntilEng = 0,   sellHint = "BEHÅLL (sällsynt!) eller sälj dyrt på AH!" },
}

-- ============================================================================
-- Mining Leveling-plan (1 - 300) – exakt anpassad efter din Mining-skill!
-- ============================================================================

local MINING_ROADMAP = {
    { minM = 1,   maxM = 65,  vein = "Copper Vein",                action = "MINA COPPER", smelt = "Smält Copper Ore (ger skill till 70)",                           zones = "Elwynn, Dun Morogh, Westfall",                   tip = "Gräv all Copper + Rough Stone (bränsle för Eng 1-75)." },
    { minM = 65,  maxM = 125, vein = "Tin & Silver Vein (75+)",    action = "MINA TIN",    smelt = "Smält Tin (65-75), Bronze (65-115) & Silver (75-130)",           zones = "Wetlands, Duskwood, Redridge, Hillsbrad",        tip = "Blanda Copper + Tin -> Bronze Bar för gratis Mining upp till 115!" },
    { minM = 125, maxM = 155, vein = "Iron Deposit (125+)",        action = "MINA IRON",   smelt = "Smält Iron Ore (ger Mining 125-160!) & Silver (till 130)",       zones = "Hillsbrad, Arathi Highlands, Alterac, 1k Needles", tip = "Gräv ALL Iron + Heavy Stone längs questrutten! Smält Iron hela vägen till 160." },
    { minM = 155, maxM = 175, vein = "Iron & Gold Vein (155+)",    action = "MINA IRON/G", smelt = "Smält Gold (155-185) & Steel Bar (165-175, Iron+Coal fr vendor)", zones = "Arathi, Alterac, Badlands, Swamp of Sorrows",    tip = "Smält Steel Bar (165-175) för blixtsnabb väg in i Mithril vid 175!" },
    { minM = 175, maxM = 230, vein = "Mithril Deposit (175+)",     action = "MINA MITHRIL",smelt = "Smält Mithril Ore (ger Mining 175-230!)",                        zones = "Badlands, Tanaris, Hinterlands, Searing Gorge",  tip = "Mithril + Solid Stone är huvudbränslet för Engineering 175-250!" },
    { minM = 230, maxM = 245, vein = "Mithril & Truesilver (230+)",action = "MINA TRUES.", smelt = "Smält Truesilver Ore (ger Mining 230-250!)",                     zones = "Hinterlands, Tanaris, Felwood, Un'Goro",         tip = "Truesilver ger snabba poäng ända in i Small Thorium vid 245!" },
    { minM = 245, maxM = 300, vein = "Thorium Vein (245 / Rich 275)", action = "MINA THOR.", smelt = "Smält Thorium Ore (ger Mining 250-290!)",                      zones = "Un'Goro Crater, Winterspring, EPL, Silithus",    tip = "Thorium + Dense Stone tar både Mining & Engineering hela vägen till 300!" },
}

-- ============================================================================
-- Engineering Leveling-plan (1 - 300)
-- bonusOnly = true -> visas BARA som snabb bonus om du redan har materialet (skapar aldrig gather-spam!)
-- ============================================================================

local ENG_ROADMAP = {
    { minS = 1,   maxS = 40,  targetQty = 35, role = "part",   name = "Rough Blasting Powder",   mats = { { 2835, 1 } },                                 note = "Spara allt krut – används till dynamit & bomber upp till 75." },
    { minS = 30,  maxS = 50,  targetQty = 25, role = "part",   outputItemID = 4359, outputQty = 1, name = "Handful of Copper Bolts", mats = { { 2840, 1 } },                                 note = "Spara alla bultar – behövs i många recept upp till 150!" },
    { minS = 50,  maxS = 75,  targetQty = 20, role = "part",   outputItemID = 4361, outputQty = 1, vendorCopper = 100, name = "Copper Tube",             mats = { { 2840, 2 } },                                 note = "Spara till Deadly Blunderbuss (125) / Boomstick (+1 Weak Flux 1s fr vendor)." },
    { minS = 75,  maxS = 90,  targetQty = 25, role = "part",   name = "Coarse Blasting Powder",  mats = { { 2836, 1 } },                                 note = "Spara allt krut till Coarse Dynamite & framtida bomber." },
    { minS = 85,  maxS = 105, targetQty = 10, role = "profit", bonusOnly = true, outputItemID = 4404, outputQty = 5, name = "Silver Contact", mats = { { 2842, 1 } },                       note = "BONUS: Ger 5 st/craft av dina Silver Bars! Spara ~10, sälj resten på AH." },
    { minS = 85,  maxS = 115, targetQty = 15, role = "both",   outputItemID = 4366, outputQty = 1, name = "Target Dummy",            mats = { { 2841, 1 }, { 4359, 2 }, { 2592, 1 } },       note = "EGEN NYTTA: Tauntar mobs i 15s (räddar liv!). VINST: Säljer bra på AH!" },
    { minS = 105, maxS = 125, targetQty = 18, role = "profit", outputItemID = 4371, outputQty = 1, name = "Bronze Tube",             mats = { { 2841, 2 } },                                 note = "GULDKALV PÅ AH! Spara 2-3 st, sälj resten (köps till Duskwood-questen)!" },
    { minS = 125, maxS = 145, targetQty = 20, role = "part",   outputItemID = 4377, outputQty = 1, name = "Heavy Blasting Powder",   mats = { { 2838, 1 } },                                 note = "Mina Iron Veins för Heavy Stone! Behövs till Explosive Sheep & Iron Grenades." },
    { minS = 125, maxS = 150, targetQty = 20, role = "part",   outputItemID = 4375, outputQty = 1, name = "Whirring Bronze Gizmo",   mats = { { 2841, 2 }, { 2592, 1 } },                    note = "Snabbaste 125-150! Spara allt – används i Explosive Sheep (150-170)." },
    { minS = 125, maxS = 150, targetQty = 10, role = "profit", bonusOnly = true, outputItemID = 4369, outputQty = 1, vendorCopper = 2000, name = "Deadly Blunderbuss", mats = { { 4361, 2 }, { 4359, 4 }, { 2319, 2 } }, note = "VINST PÅ AH! Folk köper den för Ashenvale-quest (+1 Heavy Stock 20s fr vendor)." },
    { minS = 145, maxS = 160, targetQty = 15, role = "part",   outputItemID = 4382, outputQty = 1, name = "Bronze Framework",        mats = { { 2841, 2 }, { 2319, 1 }, { 2592, 1 } },       note = "HUVUDVÄG 145-160! Använder Bronze + Wool + billig Medium Leather fr AH. Spara alla!" },
    { minS = 150, maxS = 175, targetQty = 5,  role = "part",   bonusOnly = true, outputItemID = 10558, outputQty = 3, name = "Gold Power Core", mats = { { 3577, 1 } },                      note = "GRATIS BONUS AV DINA GOLD BARS! Ger 3 st/craft – spara till Gyrochronatom (170)!" },
    { minS = 150, maxS = 170, targetQty = 12, role = "both",   outputItemID = 4384, outputQty = 1, name = "Explosive Sheep",         mats = { { 4377, 2 }, { 4382, 1 }, { 4375, 1 }, { 2592, 2 } }, note = "PERFEKT 150-170! Förbrukar dina Whirring Bronze Gizmos & Bronze Frameworks! Kul själv + säljer på AH." },
    { minS = 160, maxS = 175, targetQty = 15, role = "part",   outputItemID = 4387, outputQty = 1, name = "Iron Strut",              mats = { { 3575, 2 } },                                 note = "SNABBASTE 160-175! Bara Iron Bars (från Iron Veins). Spara till Adv. Target Dummy (185)." },
    { minS = 170, maxS = 195, targetQty = 12, role = "profit", outputItemID = 4389, outputQty = 1, name = "Gyrochronatom",           mats = { { 3575, 1 }, { 10558, 1 } },                   note = "VINST PÅ AH! Använder dina Gold Power Cores + Iron Bar. Spara ~4 st, sälj resten!" },
    { minS = 175, maxS = 205, targetQty = 25, role = "both",   outputItemID = 4390, outputQty = 2, name = "Iron Grenade",            mats = { { 3575, 1 }, { 4377, 1 }, { 4306, 1 } },       note = "BÄSTA PALADIN-PRYLEN! 30yd AoE-stun + interrupt (2 st/craft)! Sälj överskott på AH!" },
    { minS = 175, maxS = 195, targetQty = 25, role = "part",   outputItemID = 10505, outputQty = 1, name = "Solid Blasting Powder",   mats = { { 7912, 2 } },                                 note = "Mina Mithril (Mining 175+) för Solid Stone! Behövs till 195-250 + Sapper Charges." },
    { minS = 185, maxS = 205, targetQty = 8,  role = "use",    name = "Advanced Target Dummy",   mats = { { 4382, 1 }, { 4389, 1 }, { 4387, 1 }, { 4234, 4 } }, note = "EGEN NYTTA: Starkare taunt-dummy för eliter/stora pulls (kan ge Fused Wiring!)." },
    { minS = 195, maxS = 215, targetQty = 20, role = "profit", outputItemID = 10559, outputQty = 1, name = "Mithril Tube",            mats = { { 3860, 3 } },                                 note = "GULDKALV PÅ AH! Spara ~6 st till Gnomish/Goblin, sälj resten dyrt!" },
    { minS = 200, maxS = 225, targetQty = 20, role = "part",   outputItemID = 10560, outputQty = 1, name = "Unstable Trigger",        mats = { { 3860, 1 }, { 4338, 1 }, { 10505, 1 } },      note = "Spara allt – behövs till Hi-Explosive Bomb & Sapper Charges!" },
    { minS = 215, maxS = 240, targetQty = 20, role = "part",   outputItemID = 10561, outputQty = 1, name = "Mithril Casing",          mats = { { 3860, 3 } },                                 note = "Spara allt – behövs till Mithril Frag Bomb & Hi-Explosive Bomb!" },
    { minS = 235, maxS = 250, targetQty = 15, role = "both",   name = "Hi-Explosive Bomb",       mats = { { 10561, 2 }, { 10560, 1 }, { 10505, 2 } },   note = "Använd själv (tung AoE-stun) eller sälj på AH!" },
    { minS = 250, maxS = 265, targetQty = 25, role = "part",   outputItemID = 15992, outputQty = 1, name = "Dense Blasting Powder",   mats = { { 12365, 2 } },                                note = "Spara allt krut till 265-300!" },
    { minS = 260, maxS = 285, targetQty = 25, role = "profit", outputItemID = 15994, outputQty = 1, name = "Thorium Widget",          mats = { { 12359, 3 }, { 14047, 1 } },                  note = "VINST PÅ AH! Hög efterfrågan (Darkmoon Faire & endgame-crafts)!" },
    { minS = 275, maxS = 300, targetQty = 20, role = "profit", outputItemID = 16000, outputQty = 1, name = "Thorium Tube",            mats = { { 12359, 6 } },                                note = "VINST PÅ AH! Tar dig ända till 300 med bra värde!" },
}

-- ============================================================================
-- First Aid Leveling-plan (1 - 300) – noll downtime vid solo-levling!
-- ============================================================================

local FIRST_AID_ROADMAP = {
    { minS = 1,   maxS = 40,  name = "Linen Bandage",           clothID = 2589,  perCraft = 1, note = "Snabb 1-40 på Linen Cloth." },
    { minS = 40,  maxS = 80,  name = "Heavy Linen Bandage",     clothID = 2589,  perCraft = 2, note = "Används ända upp till 80! Träna Journeyman vid 50." },
    { minS = 80,  maxS = 115, name = "Wool Bandage",            clothID = 2592,  perCraft = 1, note = "Bra solo-healing Lv 18-28. (Spara lite Wool till Eng 125-170!)" },
    { minS = 115, maxS = 150, name = "Heavy Wool Bandage",      clothID = 2592,  perCraft = 2, note = "Köp Expert First Aid-boken (Stromgarde/Arathi, Deneb Walker) vid 125!" },
    { minS = 150, maxS = 180, name = "Silk Bandage",            clothID = 4306,  perCraft = 1, note = "Bästa bandage Lv 28-38! Spara lite Silk till Iron Grenades (175)." },
    { minS = 180, maxS = 210, name = "Heavy Silk Bandage",      clothID = 4306,  perCraft = 2, note = "Köp manualen hos Deneb Walker (Stromgarde Keep, Arathi Highlands)!" },
    { minS = 210, maxS = 240, name = "Mageweave Bandage",       clothID = 4338,  perCraft = 1, note = "Gör Artisan First Aid-questen i Theramore (Alliance) / Hammerfall (Horde) vid 225!" },
    { minS = 240, maxS = 260, name = "Heavy Mageweave Bandage", clothID = 4338,  perCraft = 2, note = "Stark solo-heal Lv 40-52." },
    { minS = 260, maxS = 290, name = "Runecloth Bandage",       clothID = 14047, perCraft = 1, note = "Snabb 260-290 på Runecloth." },
    { minS = 290, maxS = 300, name = "Heavy Runecloth Bandage", clothID = 14047, perCraft = 2, note = "Endgame-bandage hela vägen till 300!" },
}

-- ============================================================================
-- Bag, Bank & Skill Helpers
-- ============================================================================

local function GetContainerSize(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
        if ok and type(n) == "number" then return n end
    elseif GetContainerNumSlots then
        local ok, n = pcall(GetContainerNumSlots, bag)
        if ok and type(n) == "number" then return n end
    end
    return 0
end

local function GetContainerItem(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" and info.itemID then
            return info.itemID, tonumber(info.stackCount) or 1, info.hyperlink
        end
    elseif GetContainerItemInfo then
        local ok, _, count, _, _, _, _, link, _, _, itemID = pcall(GetContainerItemInfo, bag, slot)
        if ok and (itemID or link) then
            local iid = itemID or (link and tonumber(string.match(link, "item:(%d+)")))
            if iid then
                return iid, tonumber(count) or 1, link
            end
        end
    end
    return nil, 0, nil
end

local function ScanSkills()
    local skills = {}
    local bySkillLine = {}

    if GetProfessions and GetProfessionInfo then
        local ok, p1, p2, p3, p4, p5, p6 = pcall(GetProfessions)
        if ok then
            local rawSlots = { p1, p2, p3, p4, p5, p6 }
            for i = 1, 6 do
                local idx = rawSlots[i]
                if type(idx) == "number" then
                    local okI, name, _, rank, maxRank, _, _, skillLine = pcall(GetProfessionInfo, idx)
                    if okI and name and name ~= "" then
                        local rec = {
                            name = name,
                            rank = tonumber(rank) or 0,
                            maxRank = tonumber(maxRank) or 0,
                            skillLine = tonumber(skillLine) or 0,
                        }
                        skills[string.lower(name)] = rec
                        if rec.skillLine > 0 then
                            bySkillLine[rec.skillLine] = rec
                        end
                    end
                end
            end
        end
    end

    if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
        local okT, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if okT and type(info) == "table" and info.professionName and info.professionName ~= "" and (info.skillLevel or 0) > 0 then
            local rec = {
                name = info.professionName,
                rank = tonumber(info.skillLevel) or 0,
                maxRank = tonumber(info.maxSkillLevel) or 0,
                skillLine = tonumber(info.professionID) or 0,
            }
            skills[string.lower(info.professionName)] = rec
            if rec.skillLine > 0 then bySkillLine[rec.skillLine] = rec end
        end
    elseif GetTradeSkillLine then
        local okT, tName, tRank, tMax = pcall(GetTradeSkillLine)
        if okT and type(tName) == "string" and tName ~= "" and tName ~= "UNKNOWN" and (tRank or 0) > 0 then
            skills[string.lower(tName)] = { name = tName, rank = tonumber(tRank) or 0, maxRank = tonumber(tMax) or 0 }
        end
    end

    if GetNumSkillLines and GetSkillLineInfo then
        local num = GetNumSkillLines() or 0
        for i = 1, num do
            local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
            if name and not isHeader and rank and maxRank then
                local low = string.lower(name)
                if not skills[low] then
                    skills[low] = {
                        name = name,
                        rank = tonumber(rank) or 0,
                        maxRank = tonumber(maxRank) or 0,
                    }
                end
            end
        end
    end

    if bySkillLine[186] and not skills["mining"] then skills["mining"] = bySkillLine[186] end
    if bySkillLine[202] and not skills["engineering"] then skills["engineering"] = bySkillLine[202] end
    if bySkillLine[129] and not skills["first aid"] then skills["first aid"] = bySkillLine[129] end

    Professions.skills = skills
    return skills
end

function Professions.SnapshotBank(silent)
    if not ns.charDB then return 0 end
    if BankFrame and not BankFrame:IsShown() then return 0 end
    local bankCounts = {}
    local bankNames = {}
    local seenBag = {}
    local bags = {}
    local playerMaxBag = NUM_BAG_SLOTS or 4
    local reagentBag = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or nil
    local function AddBag(b)
        if type(b) == "number" and not seenBag[b] then
            if b >= 0 and (b <= playerMaxBag or (reagentBag and b == reagentBag)) then
                return
            end
            seenBag[b] = true
            bags[#bags + 1] = b
        end
    end
    if Enum and Enum.BagIndex then
        AddBag(Enum.BagIndex.Bank)
        AddBag(Enum.BagIndex.Reagentbank)
        for i = 1, 7 do
            AddBag(Enum.BagIndex["BankBag_" .. i])
            AddBag(Enum.BagIndex["CharacterBankTab_" .. i])
        end
    end
    for _, b in ipairs({ -1, -3, 5, 6, 7, 8, 9, 10, 11, 12 }) do
        AddBag(b)
    end
    local totalSlots = 0

    for _, bag in ipairs(bags) do
        local num = GetContainerSize(bag)
        totalSlots = totalSlots + num
        for slot = 1, num do
            local iid, count, link = GetContainerItem(bag, slot)
            if iid and count > 0 then
                bankCounts[iid] = (bankCounts[iid] or 0) + count
                if not bankNames[iid] then
                    local m = MAT_DB[iid]
                    local nm = (m and m.name) or (link and string.match(link, "%[(.-)%]")) or ("Item #" .. iid)
                    bankNames[iid] = nm
                end
            end
        end
    end

    if totalSlots > 0 then
        ns.charDB.bankSnapshot = {
            scannedAt = time and time() or 0,
            counts = bankCounts,
            names = bankNames,
        }
        Professions.Scan()
        if Collector.WriteMCPSnapshot then
            Collector.WriteMCPSnapshot()
        end
        local matCount = 0
        for iid in pairs(bankCounts) do
            if MAT_DB[iid] then matCount = matCount + 1 end
        end
        if not silent then
            ns.Print(string.format("|cff44dd66Bank synkad!|r Hittade %d olika Mining/Engineering-material på banken (sparat till 7. Yrken & MCP).", matCount))
        end
        return matCount
    end
    return 0
end

local function GetCurrentMiningStage(miningRank)
    if (miningRank or 0) <= 0 then
        return nil, MINING_ROADMAP[1]
    end
    for idx, st in ipairs(MINING_ROADMAP) do
        if miningRank >= st.minM and miningRank < st.maxM then
            return st, MINING_ROADMAP[idx + 1]
        end
    end
    return MINING_ROADMAP[#MINING_ROADMAP], nil
end

local function MiningZoneAdvice(miningRank)
    local st = GetCurrentMiningStage(miningRank)
    if st then
        return string.format("%s (%d-%d): %s", st.vein, st.minM, st.maxM, st.zones)
    end
    return ""
end

-- ============================================================================
-- Huvudskanning: Exakt Level-plan för Mining & Engineering + Framtidsspar/Sälj
-- ============================================================================

function Professions.Scan()
    local skills = ScanSkills()
    local mSkill = skills["mining"] or { rank = 0, maxRank = 0 }
    local eSkill = skills["engineering"] or { rank = 0, maxRank = 0 }
    local faSkill = skills["first aid"] or { rank = 0, maxRank = 0 }
    local mRank, mMax = mSkill.rank or 0, mSkill.maxRank or 0
    local eRank, eMax = eSkill.rank or 0, eSkill.maxRank or 0
    local faRank, faMax = faSkill.rank or 0, faSkill.maxRank or 0

    if ns.charDB then
        local cache = type(ns.charDB.profSkillCache) == "table" and ns.charDB.profSkillCache or {}
        if mRank > 0 then
            cache.miningRank = mRank
            cache.miningMax = mMax
        elseif (cache.miningRank or 0) > 0 then
            mRank = cache.miningRank
            mMax = cache.miningMax or 0
        end
        if eRank > 0 then
            cache.engRank = eRank
            cache.engMax = eMax
        elseif (cache.engRank or 0) > 0 then
            eRank = cache.engRank
            eMax = cache.engMax or 0
        end
        if faRank > 0 then
            cache.faRank = faRank
            cache.faMax = faMax
        elseif (cache.faRank or 0) > 0 then
            faRank = cache.faRank
            faMax = cache.faMax or 0
        end
        ns.charDB.profSkillCache = cache
    end

    -- Skanna bags (0..4)
    local bagMats = {}
    local maxBag = NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local num = GetContainerSize(bag)
        for slot = 1, num do
            local iid, count = GetContainerItem(bag, slot)
            if iid and count > 0 then
                bagMats[iid] = (bagMats[iid] or 0) + count
            end
        end
    end

    local bankSnap = ns.charDB and ns.charDB.bankSnapshot or nil
    local bankMats = (type(bankSnap) == "table" and type(bankSnap.counts) == "table") and bankSnap.counts or {}
    local bankSyncedAt = (type(bankSnap) == "table" and tonumber(bankSnap.scannedAt)) or 0

    local totalMats = {}
    for iid, cnt in pairs(bagMats) do totalMats[iid] = (totalMats[iid] or 0) + cnt end
    for iid, cnt in pairs(bankMats) do totalMats[iid] = (totalMats[iid] or 0) + cnt end

    Professions.bagMats = bagMats
    Professions.bankMats = bankMats
    Professions.totalMats = totalMats

    -- Räkna hur mycket extra Bronze Bar som kan smältas direkt från Copper + Tin
    local copperAvail = (totalMats[2840] or 0) + (totalMats[2770] or 0)
    local tinAvail = (totalMats[3576] or 0) + (totalMats[2771] or 0)
    local bronzePairs = math.min(copperAvail, tinAvail) -- 1 Copper + 1 Tin = 2 Bronze Bar

    local rows = {}
    local craftableNowCount = 0
    local sellableCount = 0
    local neededMatsAgg = {} -- [matID] = { need = N, recipes = { ... } }

    -- 1. Tränarvarningar (Högsta prioritet)
    if mRank > 0 and mMax > 0 and mRank >= (mMax - 10) and mMax < 300 then
        rows[#rows + 1] = {
            rowType = "TRAINER",
            tag = "TRÄNA!",
            tagColor = "ff6644",
            title = string.format("Uppgradera Mining hos tränare (%d/%d)!", mRank, mMax),
            detail = "Hämta nästa Mining-nivå innan du tappar gratis skill-ups!",
            countStr = string.format("%d/%d", mRank, mMax),
            action = "TRÄNA NU",
            actionColor = "ff6644",
            priority = 100,
        }
    end
    if eRank > 0 and eMax > 0 and eRank >= (eMax - 10) and eMax < 300 then
        rows[#rows + 1] = {
            rowType = "TRAINER",
            tag = "TRÄNA!",
            tagColor = "ff6644",
            title = string.format("Uppgradera Engineering hos tränare (%d/%d)!", eRank, eMax),
            detail = "Gå till Engineering-tränare i Ironforge (Tinker Town) eller Stormwind!",
            countStr = string.format("%d/%d", eRank, eMax),
            action = "TRÄNA NU",
            actionColor = "ff6644",
            priority = 99,
        }
    end

    -- 2. MINING-PLAN FÖR DIN EXAKTA LEVEL!
    if mRank > 0 and mRank < 300 then
        local mNow, mNext = GetCurrentMiningStage(mRank)
        if mNow then
            rows[#rows + 1] = {
                rowType = "MINING",
                tag = "MINING NU",
                tagColor = "ffd166",
                title = string.format("Mining %d -> %d: Gräv %s", mRank, mNow.maxM, mNow.vein),
                detail = string.format("Zoner: %s | %s", mNow.zones, mNow.smelt),
                fullNote = string.format("Din Mining-nivå: %d/%d\nGräv: %s\nZoner: %s\nSmältning: %s\nTips: %s",
                    mRank, mMax, mNow.vein, mNow.zones, mNow.smelt, mNow.tip),
                countStr = string.format("%d -> %d", mRank, mNow.maxM),
                action = mNow.action,
                actionColor = "ffd166",
                priority = 98,
            }
        end

        -- Gratis smelting-skillups av malm du REDAN har i bag/bank!
        if mRank >= 65 and mRank < 115 and bronzePairs > 0 then
            rows[#rows + 1] = {
                rowType = "SMELT",
                tag = "SMÄLT NU",
                tagColor = "4cc9f0",
                title = "Smält Bronze Bar (ger Mining 65-115!)",
                detail = string.format("1 Copper + 1 Tin = 2 Bronze! Du har %d par -> %d Bronze Bar.", bronzePairs, bronzePairs * 2),
                countStr = string.format("Gör %d st", bronzePairs * 2),
                action = "SMÄLT NU!",
                actionColor = "44dd66",
                priority = 96,
            }
        end

        for iid, meta in pairs(MAT_DB) do
            if meta.cat == "ore" then
                local tot = totalMats[iid] or 0
                if tot > 0 and mRank >= meta.smeltMin and mRank < meta.smeltGrey then
                    rows[#rows + 1] = {
                        rowType = "SMELT",
                        tag = "SMÄLT NU",
                        tagColor = "4cc9f0",
                        title = string.format("Smält %s (ger Mining upp till %d!)", meta.name, meta.smeltGrey),
                        detail = string.format("I bag: %d | På bank: %d. Zoner: %s", bagMats[iid] or 0, bankMats[iid] or 0, meta.zones or ""),
                        countStr = string.format("%d malm", tot),
                        action = "SMÄLT NU!",
                        actionColor = "44dd66",
                        priority = 95,
                    }
                end
            end
        end

        if mNext then
            rows[#rows + 1] = {
                rowType = "MINING",
                tag = "MINING " .. mNext.minM,
                tagColor = "88aacc",
                title = string.format("Nästa Mining (%d -> %d): %s", mNext.minM, mNext.maxM, mNext.vein),
                detail = string.format("Zoner: %s | %s", mNext.zones, mNext.smelt),
                fullNote = string.format("Låses upp vid Mining %d:\nGräv: %s\nZoner: %s\nSmältning: %s\nTips: %s",
                    mNext.minM, mNext.vein, mNext.zones, mNext.smelt, mNext.tip),
                countStr = "Vid " .. mNext.minM,
                action = "NÄSTA",
                actionColor = "88aacc",
                priority = 70,
            }
        end
    end

    -- 3. ENGINEERING-PLAN FÖR DIN EXAKTA LEVEL (NU + närmaste +15 steg!)
    if eRank > 0 and eRank < 300 then
        local function CalcEffectiveMat(mid)
            local meta = MAT_DB[mid]
            local haveDirect = totalMats[mid] or 0
            local extra = 0
            local extraNote = ""
            if mid == 2841 and bronzePairs > 0 then
                -- 1 Copper + 1 Tin = 2 Bronze Bar
                extra = bronzePairs * 2
                extraNote = string.format(" (+%d smältbar Bronze)", extra)
            elseif meta and meta.oreID then
                extra = totalMats[meta.oreID] or 0
                if extra > 0 then extraNote = string.format(" (+%d malm)", extra) end
            elseif meta and meta.rawStoneID then
                local rawCnt = totalMats[meta.rawStoneID] or 0
                local per = meta.stonePerPowder or 1
                extra = math.floor(rawCnt / per)
                if extra > 0 then extraNote = string.format(" (+%d av %d sten)", extra, rawCnt) end
            end
            return haveDirect, extra, haveDirect + extra, extraNote
        end

        for _, rec in ipairs(ENG_ROADMAP) do
            local isUnlocked = (eRank >= rec.minS and eRank < rec.maxS)
            local isImmediateNext = (eRank < rec.minS and (rec.minS - eRank) <= 15 and not rec.bonusOnly)

            if isUnlocked or isImmediateNext then
                local estNeedCrafts = isUnlocked
                    and math.max(5, math.min(rec.targetQty or 15, (rec.maxS - eRank) + 3))
                    or (rec.targetQty or 15)

                local maxCraft = 999999
                local matLines = {}
                local missingBrief = {}
                local haveBrief = {}

                for _, mReq in ipairs(rec.mats) do
                    local mid, perCraft = mReq[1], mReq[2]
                    local meta = MAT_DB[mid]
                    local mName = (meta and meta.name) or ("Item #" .. mid)
                    local haveDirect, haveExtra, haveEffective, extraNote = CalcEffectiveMat(mid)
                    local canThis = math.floor(haveEffective / perCraft)
                    if canThis < maxCraft then maxCraft = canThis end

                    local totalNeededForStep = perCraft * estNeedCrafts
                    local missingForStep = math.max(0, totalNeededForStep - haveEffective)

                    matLines[#matLines + 1] = {
                        itemID = mid,
                        name = mName,
                        perCraft = perCraft,
                        haveBag = bagMats[mid] or 0,
                        haveBank = bankMats[mid] or 0,
                        haveOre = haveExtra,
                        haveTotal = haveEffective,
                        needTotal = totalNeededForStep,
                        missing = missingForStep,
                        zones = (meta and meta.zones) or "",
                    }

                    if missingForStep > 0 then
                        missingBrief[#missingBrief + 1] = string.format("%d %s", missingForStep, mName)
                    elseif haveEffective > 0 then
                        haveBrief[#haveBrief + 1] = string.format("%d %s", haveEffective, mName)
                    end
                end
                if maxCraft == 999999 then maxCraft = 0 end

                -- Bonus-recept (t.ex. Gold Power Core) visas BARA om du faktiskt redan har materialet!
                local skipRecipe = (rec.bonusOnly and maxCraft <= 0)
                if not skipRecipe then
                    if isUnlocked and maxCraft > 0 then
                        craftableNowCount = craftableNowCount + 1
                    end

                    -- Lägg till i MINA / KÖP AH-mål BARA om receptet inte är bonusOnly OCH vi kan mina materialet på vår Mining-level!
                    if not rec.bonusOnly then
                        for _, ml in ipairs(matLines) do
                            if ml.missing > 0 then
                                local meta = MAT_DB[ml.itemID]
                                local reqMine = (meta and meta.mineReq) or 0
                                local isPart = meta and meta.cat == "part"
                                -- Skapa aldrig omöjliga Mining-mål (t.ex. Solid Stone/Gold före rätt Mining-level)
                                if not isPart and (reqMine == 0 or mRank == 0 or mRank >= reqMine) then
                                    local agg = neededMatsAgg[ml.itemID]
                                    if not agg then
                                        agg = {
                                            itemID = ml.itemID,
                                            name = ml.name,
                                            have = ml.haveTotal,
                                            need = 0,
                                            recipes = {},
                                            zones = (meta and meta.zones) or "",
                                            cat = (meta and meta.cat) or "",
                                            mineReq = reqMine,
                                        }
                                        neededMatsAgg[ml.itemID] = agg
                                    end
                                    agg.need = math.max(agg.need, ml.needTotal)
                                    agg.recipes[#agg.recipes + 1] = rec.name
                                end
                            end
                        end
                    end

                    local stepTag, stepCol, actionTxt, actionCol, prio
                    if rec.bonusOnly then
                        stepTag, stepCol = "BONUS NU", "44dd66"
                        actionTxt = string.format("GÖR %d NU", maxCraft)
                        actionCol = "44dd66"
                        prio = 94
                    elseif isUnlocked then
                        if rec.role == "both" then
                            stepTag, stepCol = "ENG NU+AH", "44dd66"
                        elseif rec.role == "profit" then
                            stepTag, stepCol = "ENG+VINST", "ffd166"
                        elseif rec.role == "use" then
                            stepTag, stepCol = "ENG+NYTTA", "4cc9f0"
                        else
                            stepTag, stepCol = "ENG NU", "4cc9f0"
                        end

                        if maxCraft >= estNeedCrafts then
                            actionTxt = (rec.role == "profit" or rec.role == "both") and "CRAFT+SÄLJ!" or "CRAFTA NU!"
                            actionCol = "44dd66"
                            prio = 93
                        elseif maxCraft > 0 then
                            actionTxt = string.format("GÖR %d NU", maxCraft)
                            actionCol = "44dd66"
                            prio = 91
                        else
                            actionTxt = "SAKNA MATS"
                            actionCol = "ffd166"
                            prio = 89
                        end
                    else
                        stepTag, stepCol = "NÄSTA " .. rec.minS, "88aacc"
                        actionTxt = "Vid Eng " .. rec.minS
                        actionCol = "88aacc"
                        prio = 74
                    end

                    local detailTxt
                    if rec.bonusOnly then
                        detailTxt = string.format("Gratis skill av det du har! %s", rec.note)
                    elseif #missingBrief == 0 then
                        detailTxt = "Alla mats klara! " .. rec.note
                    elseif #haveBrief > 0 then
                        detailTxt = string.format("Har %s | Saknar: %s", table.concat(haveBrief, ", "), table.concat(missingBrief, ", "))
                    else
                        detailTxt = "Saknar: " .. table.concat(missingBrief, ", ")
                    end

                    local countLabel
                    if rec.bonusOnly then
                        countLabel = string.format("Har till %d st", maxCraft)
                    elseif isUnlocked then
                        countLabel = string.format("%d / ~%d st", maxCraft, estNeedCrafts)
                    else
                        countLabel = "Låses " .. rec.minS
                    end

                    rows[#rows + 1] = {
                        rowType = "CRAFT",
                        tag = stepTag,
                        tagColor = stepCol,
                        title = string.format("%s (Eng %d-%d)", rec.name, rec.minS, rec.maxS),
                        detail = detailTxt,
                        fullNote = rec.note,
                        matLines = matLines,
                        countStr = countLabel,
                        action = actionTxt,
                        actionColor = actionCol,
                        priority = prio,
                        canCraft = maxCraft,
                        estNeed = estNeedCrafts,
                        role = rec.role,
                        isProfit = (rec.role == "profit" or rec.role == "both"),
                        isUseful = (rec.role == "use" or rec.role == "both"),
                        isUnlocked = isUnlocked,
                        recipeMin = rec.minS,
                        recipeMax = rec.maxS,
                        recipeName = rec.name,
                        outputItemID = rec.outputItemID,
                        outputQty = rec.outputQty or 1,
                        vendorCopper = rec.vendorCopper or 0,
                        recipeMats = rec.mats,
                    }
                end
            end
        end
    end

    -- 3b. FIRST AID-PLAN (använder tyget du ändå lootar – stor solo-downtime-sparare!)
    if faRank > 0 and faRank < 300 then
        if faMax > 0 and faMax < 300 and faRank >= (faMax - 5) then
            rows[#rows + 1] = {
                rowType = "TRAINER",
                tag = "TRÄNA FA!",
                tagColor = "ff5555",
                title = string.format("Uppgradera First Aid (%d/%d)!", faRank, faMax),
                detail = (faMax == 150) and "Köp Expert First Aid-boken (Deneb Walker, Stromgarde/Arathi)!" or "Besök First Aid-tränare / Artisan-quest (Theramore/Hammerfall vid 225)!",
                fullNote = "Din First Aid närmar sig taket – uppgradera så du fortsätter få skill av tyg!",
                countStr = string.format("%d/%d", faRank, faMax),
                action = "TRÄNA NU",
                actionColor = "ff5555",
                priority = 96,
            }
        end
        for _, fa in ipairs(FIRST_AID_ROADMAP) do
            if faRank >= fa.minS and faRank < fa.maxS then
                local cMeta = MAT_DB[fa.clothID]
                local cName = (cMeta and cMeta.name) or ("Tyg #" .. fa.clothID)
                local haveCloth = totalMats[fa.clothID] or 0
                local canMake = math.floor(haveCloth / (fa.perCraft or 1))
                rows[#rows + 1] = {
                    rowType = "FIRSTAID",
                    tag = "FIRST AID",
                    tagColor = "55ddaa",
                    title = string.format("%s (FA %d-%d)", fa.name, fa.minS, fa.maxS),
                    detail = string.format("Har %d %s (%d/st) | %s", haveCloth, cName, fa.perCraft or 1, fa.note),
                    fullNote = fa.note .. string.format("\nMaterial: %d %s per bandage (du har %d i bag+bank -> %d st).", fa.perCraft or 1, cName, haveCloth, canMake),
                    countStr = (canMake > 0) and string.format("Kan göra %d", canMake) or "Saknar tyg",
                    action = (canMake > 0) and string.format("GÖR %d NU", canMake) or "LOOTA TYG",
                    actionColor = (canMake > 0) and "44dd66" or "ffd166",
                    priority = (canMake > 0) and 85 or 72,
                    canCraft = canMake,
                    isUseful = true,
                }
                break
            end
        end
    end

    -- 4. Aggregerade KONKRETA SAMLA / MINA / KÖP AH-MÅL för NU + nästa steg!
    local gatherGoals = {}
    for _, agg in pairs(neededMatsAgg) do
        local miss = math.max(0, agg.need - agg.have)
        if miss > 0 then
            gatherGoals[#gatherGoals + 1] = {
                itemID = agg.itemID,
                name = agg.name,
                have = agg.have,
                need = agg.need,
                missing = miss,
                zones = agg.zones,
                recipes = agg.recipes,
            }
            local isMineable = (agg.cat == "ore" or agg.cat == "bar" or agg.cat == "stone" or agg.cat == "powder")
            local isLeather = (agg.cat == "leather")
            local gTag = isMineable and "MINA NU!" or (isLeather and "KÖP AH" or "SAMLA")
            local gAct = isMineable and "MINA" or (isLeather and "KÖP AH" or "SAMLA/AH")
            rows[#rows + 1] = {
                rowType = "GATHER",
                tag = gTag,
                tagColor = "ffd166",
                title = string.format("%s %d st %s (har %d / mål ~%d)", isMineable and "Mina" or (isLeather and "Köp" or "Samla"), miss, agg.name, agg.have, agg.need),
                detail = (agg.zones ~= "" and (agg.zones .. " | ") or "") .. "Till: " .. table.concat(agg.recipes, ", "),
                fullNote = "Var: " .. (agg.zones ~= "" and agg.zones or "AH / mobs") .. "\nAnvänds till: " .. table.concat(agg.recipes, ", "),
                countStr = string.format("Saknar %d", miss),
                action = gAct,
                actionColor = "ffd166",
                priority = isLeather and 86 or 84,
                itemID = agg.itemID,
                itemName = agg.name,
            }
        end
    end
    table.sort(gatherGoals, function(a, b) return a.missing > b.missing end)

    -- 5. Alla dina material i Bag + Bank -> tydlig SPARA (FRAMTID) vs SÄLJ AH!
    local matInventory = {}
    local reserveCopperForBronze = (eRank < 185 and mRank >= 65) and bronzePairs or 0

    for iid, tot in pairs(totalMats) do
        local meta = MAT_DB[iid]
        if meta and tot > 0 then
            local inBag = bagMats[iid] or 0
            local inBank = bankMats[iid] or 0
            local verdict, vCol, vPrio, reason
            local isSellable = false

            if (iid == 2840 or iid == 2770) and reserveCopperForBronze > 0 then
                -- Smart Bronze-parning: spara Copper som matchar din Tin!
                local copperBarCnt = totalMats[2840] or 0
                local needHere = (iid == 2840) and math.min(tot, reserveCopperForBronze) or math.max(0, reserveCopperForBronze - copperBarCnt)
                local excess = math.max(0, tot - needHere)
                local stillNeedCopperForEng = eRank < (meta.keepUntilEng or 150)
                local stillNeedSmelt = (iid == 2770) and (mRank < (meta.smeltGrey or 70))
                if needHere > 0 and excess > 0 then
                    if stillNeedSmelt then
                        verdict = "SMÄLT!"
                        vCol = "44dd66"
                        vPrio = 80
                        reason = string.format("Smält Copper (ger Mining upp till %d) och spara %d till Bronze med din Tin!", meta.smeltGrey or 70, needHere)
                    elseif stillNeedCopperForEng then
                        verdict = "SPARA"
                        vCol = "4cc9f0"
                        vPrio = 52
                        reason = string.format("SPARA %d till Bronze (med din Tin) + resten till Engineering upp till %d!", needHere, meta.keepUntilEng or 150)
                    else
                        verdict = string.format("SÄLJ %d", excess)
                        vCol = "ffd166"
                        vPrio = 65
                        reason = string.format("SPARA %d till Bronze Bar (med dina %d Tin -> +%d Bronze!), SÄLJ %d överskott på AH!", needHere, tinAvail, bronzePairs * 2, excess)
                        isSellable = true
                    end
                elseif needHere > 0 then
                    verdict = "SPARA->BRONZE"
                    vCol = "4cc9f0"
                    vPrio = 48
                    reason = string.format("Smält ihop med din Tin till +%d Bronze Bar (behövs för Eng upp till 185)!", bronzePairs * 2)
                elseif stillNeedSmelt then
                    verdict = "SMÄLT!"
                    vCol = "44dd66"
                    vPrio = 80
                    reason = string.format("Smält Copper Ore för Mining-skill upp till %d!", meta.smeltGrey or 70)
                elseif stillNeedCopperForEng then
                    verdict = "SPARA"
                    vCol = "4cc9f0"
                    vPrio = 50
                    reason = string.format("Behövs till Engineering-recept upp till %d.", meta.keepUntilEng or 150)
                else
                    verdict = "SÄLJ AH!"
                    vCol = "44dd66"
                    vPrio = 68
                    reason = "Överskott utöver det som paras med din Tin – sälj på AH!"
                    isSellable = true
                end
            elseif (iid == 3576 or iid == 2771) and eRank < 185 and mRank >= 65 and bronzePairs > 0 then
                verdict = "SPARA->BRONZE"
                vCol = "4cc9f0"
                vPrio = 49
                reason = string.format("Smält ihop med Copper -> +%d Bronze Bar (till Bronze Framework & Explosive Sheep)!", bronzePairs * 2)
            elseif meta.cat == "profit" then
                verdict = "SÄLJ AH!"
                vCol = "44dd66"
                vPrio = 76
                reason = meta.sellHint or "Hög efterfrågan på AH!"
                isSellable = true
            elseif meta.cat == "gem" or meta.cat == "special" then
                if meta.keepUntilEng > 0 and eRank < meta.keepUntilEng then
                    local sq = meta.saveQty or 4
                    if tot > sq then
                        verdict = string.format("SÄLJ %d", tot - sq)
                        vCol = "ffd166"
                        vPrio = 66
                        reason = string.format("Spara %d till framtida Eng (upp till %d), sälj %d st på AH!", sq, meta.keepUntilEng, tot - sq)
                        isSellable = true
                    else
                        verdict = "SPARA"
                        vCol = "4cc9f0"
                        vPrio = 48
                        reason = meta.sellHint or string.format("Framtida Engineering (upp till ~%d)!", meta.keepUntilEng)
                    end
                else
                    verdict = "SÄLJ AH!"
                    vCol = "44dd66"
                    vPrio = 74
                    reason = meta.sellHint or "Passerad nivå för Eng – sälj på AH!"
                    isSellable = true
                end
            elseif meta.cat == "ore" then
                if mRank >= meta.smeltMin and mRank < meta.smeltGrey then
                    verdict = "SMÄLT!"
                    vCol = "4cc9f0"
                    vPrio = 62
                    reason = string.format("Ger Mining-skill upp till %d!", meta.smeltGrey)
                elseif eRank < (meta.keepUntilEng or 0) then
                    verdict = "SMÄLT+SPARA"
                    vCol = "4cc9f0"
                    vPrio = 46
                    reason = string.format("Smält till bar – spara till Eng upp till %d!", meta.keepUntilEng)
                else
                    verdict = "SÄLJ AH!"
                    vCol = "44dd66"
                    vPrio = 68
                    reason = "Passerad nivå för dig – smält & sälj på AH!"
                    isSellable = true
                end
            else
                if eRank < (meta.keepUntilEng or 0) then
                    local sq = meta.saveQty
                    if sq and tot > sq then
                        verdict = string.format("SÄLJ %d", tot - sq)
                        vCol = "ffd166"
                        vPrio = 65
                        reason = string.format("Spara %d till framtida Eng (upp till %d), sälj %d st på AH!", sq, meta.keepUntilEng, tot - sq)
                        isSellable = true
                    else
                        verdict = "SPARA"
                        vCol = "4cc9f0"
                        vPrio = 45
                        reason = meta.sellHint or string.format("Spara till Engineering (upp till ~%d)!", meta.keepUntilEng)
                    end
                else
                    verdict = "SÄLJ AH!"
                    vCol = "44dd66"
                    vPrio = 73
                    reason = meta.sellHint or "Du har vuxit förbi detta material – sälj på AH!"
                    isSellable = true
                end
            end

            if isSellable then sellableCount = sellableCount + 1 end

            local whereStr = (inBank > 0)
                and string.format("%d (%d+%db)", tot, inBag, inBank)
                or string.format("%d bag", inBag)

            matInventory[#matInventory + 1] = {
                itemID = iid,
                name = meta.name,
                category = meta.cat,
                inBag = inBag,
                inBank = inBank,
                total = tot,
                verdict = verdict,
                reason = reason,
            }

            rows[#rows + 1] = {
                rowType = "MAT",
                tag = isSellable and "SÄLJ AH" or (meta.cat == "gem" and "GEM" or "SPARA"),
                tagColor = vCol,
                title = meta.name,
                detail = reason,
                fullNote = string.format("I bag: %d | På bank: %d | Totalt: %d\n%s", inBag, inBank, tot, reason),
                countStr = whereStr,
                action = verdict,
                actionColor = vCol,
                priority = vPrio,
                itemID = iid,
                itemName = meta.name,
                isSellable = isSellable,
            }
        end
    end

    local totalSellCopper = 0
    -- Lägg till eventuella skannade AH-säljpriser, Craft-vs-Råvara vinstkalkyl & totalt AH-värde
    local sellCache = (ns.charDB and type(ns.charDB.ahSellCache) == "table") and ns.charDB.ahSellCache or {}
    local fmtMoney = (ns.Gear and ns.Gear.FormatMoney) or function(cp) return string.format("%.1fs", (cp or 0) / 100) end
    local function CalcSellQty(verdictStr, totalCnt)
        if not verdictStr then return 0 end
        local n = tonumber(string.match(verdictStr, "^SÄLJ (%d+)$"))
        if n then return n end
        if string.find(verdictStr, "SÄLJ", 1, true) then return totalCnt end
        return 0
    end

    -- Rekursiv råvarukostnadsberäkning för ett recept ur ahSellCache
    local recipeByOut = {}
    for _, rec in ipairs(ENG_ROADMAP) do
        if rec.outputItemID then
            recipeByOut[rec.outputItemID] = rec
        end
    end
    local function GetItemAHCost(iid, depth)
        depth = depth or 0
        local directCost = nil
        local c = sellCache[iid]
        if type(c) == "table" and (c.unitCopper or 0) > 0 then
            directCost = c.unitCopper
        end
        local meta = MAT_DB[iid]
        if not directCost and meta and meta.oreID then
            local oc = sellCache[meta.oreID]
            if type(oc) == "table" and (oc.unitCopper or 0) > 0 then directCost = oc.unitCopper end
        end
        if not directCost and meta and meta.rawStoneID then
            local sc = sellCache[meta.rawStoneID]
            if type(sc) == "table" and (sc.unitCopper or 0) > 0 then
                directCost = sc.unitCopper * (meta.stonePerPowder or 1)
            end
        end
        local craftCost = nil
        if depth < 2 and recipeByOut[iid] then
            local sub = recipeByOut[iid]
            local subSum = sub.vendorCopper or 0
            local subOk = true
            for _, sm in ipairs(sub.mats or {}) do
                local uc = GetItemAHCost(sm[1], depth + 1)
                if not uc then subOk = false; break end
                subSum = subSum + uc * (sm[2] or 1)
            end
            if subOk and subSum > 0 then
                craftCost = math.floor(subSum / (sub.outputQty or 1) + 0.5)
            end
        end
        if directCost and craftCost then
            return math.min(directCost, craftCost)
        end
        return directCost or craftCost
    end

    for _, r in ipairs(rows) do
        if r.rowType == "CRAFT" and r.outputItemID and r.recipeMats then
            local outC = sellCache[r.outputItemID]
            if type(outC) == "table" and (outC.unitCopper or 0) > 0 then
                local outTotal = outC.unitCopper * (r.outputQty or 1)
                local inTotal = r.vendorCopper or 0
                local allPriced = true
                for _, mr in ipairs(r.recipeMats) do
                    local mc = GetItemAHCost(mr[1], 0)
                    if mc and mc > 0 then
                        inTotal = inTotal + mc * (mr[2] or 1)
                    else
                        allPriced = false
                    end
                end
                r.craftOutCopper = outTotal
                if allPriced and inTotal > 0 then
                    local netProfit = math.floor(outTotal * 0.95 - inTotal + 0.5) -- efter 5% AH-avgift
                    r.craftInCopper = inTotal
                    r.netProfitCopper = netProfit
                    if netProfit >= 50 then
                        r.countStr = string.format("%s |cff44dd66(+%s)|r", r.countStr or "", fmtMoney(netProfit))
                        r.fullNote = (r.fullNote or "") .. string.format(
                            "\n|cff44dd66VINSTKALKYL (efter 5%% AH-avgift):|r Säljer för %s, råvaror kostar %s -> |cff44dd66+%s vinst/craft!|r",
                            fmtMoney(outTotal), fmtMoney(inTotal), fmtMoney(netProfit)
                        )
                    elseif netProfit <= -50 then
                        r.countStr = string.format("%s |cffff6644(-%s)|r", r.countStr or "", fmtMoney(-netProfit))
                        r.fullNote = (r.fullNote or "") .. string.format(
                            "\n|cffff6644VINSTKALKYL:|r Produkt %s vs råvaror %s -> |cffff6644-%s/craft|r (sälj råvaror om du inte behöver skill-poäng!)",
                            fmtMoney(outTotal), fmtMoney(inTotal), fmtMoney(-netProfit)
                        )
                    else
                        r.fullNote = (r.fullNote or "") .. string.format(
                            "\nVinstkalkyl: Produkt %s vs råvaror %s (~break-even).",
                            fmtMoney(outTotal), fmtMoney(inTotal)
                        )
                    end
                else
                    r.fullNote = (r.fullNote or "") .. string.format("\nLive AH-pris produkt: %s/craft", fmtMoney(outTotal))
                end
            end
        elseif r.rowType == "MAT" and r.itemID then
            local sq = r.isSellable and CalcSellQty(r.action, tonumber(string.match(r.countStr or "", "^(%d+)")) or 0) or 0
            local c = sellCache[r.itemID]
            if type(c) == "table" and (c.unitCopper or 0) > 0 then
                local unitC = c.unitCopper
                r.ahUnitCopper = unitC
                r.ahScannedAt = c.scannedAt or 0
                if sq > 0 then
                    local estTot = unitC * sq
                    totalSellCopper = totalSellCopper + estTot
                    r.ahTotalCopper = estTot
                    r.countStr = string.format("%s | %s/st", r.countStr or "", fmtMoney(unitC))
                    r.action = string.format("%s (~%s)", r.action or "", fmtMoney(estTot))
                    r.fullNote = (r.fullNote or "") .. string.format("\nLive AH-pris: %s/st -> ~%s för %d st!", fmtMoney(unitC), fmtMoney(estTot), sq)
                else
                    r.countStr = string.format("%s (%s/st)", r.countStr or "", fmtMoney(unitC))
                    r.fullNote = (r.fullNote or "") .. string.format("\nLive AH-pris just nu: %s/st", fmtMoney(unitC))
                end
            end
        end
    end

    for _, m in ipairs(matInventory) do
        local c = sellCache[m.itemID]
        if type(c) == "table" and (c.unitCopper or 0) > 0 then
            m.ahUnitCopper = c.unitCopper
            local sq = CalcSellQty(m.verdict, m.total or 0)
            m.ahEstTotalCopper = sq * c.unitCopper
        end
    end

    table.sort(rows, function(a, b)
        if (a.priority or 0) ~= (b.priority or 0) then
            return (a.priority or 0) > (b.priority or 0)
        end
        return (a.title or "") < (b.title or "")
    end)

    table.sort(matInventory, function(a, b)
        if a.verdict ~= b.verdict then return a.verdict < b.verdict end
        return a.total > b.total
    end)

    Professions.rows = rows
    Professions.matInventory = matInventory
    Professions.gatherGoals = gatherGoals
    Professions.summary = {
        miningRank = mRank,
        miningMax = mMax,
        engRank = eRank,
        engMax = eMax,
        faRank = faRank,
        faMax = faMax,
        bankSyncedAt = bankSyncedAt,
        miningZones = MiningZoneAdvice(mRank),
        craftableNowCount = craftableNowCount,
        sellableCount = sellableCount,
        totalSellCopper = totalSellCopper,
        gatherGoalCount = #gatherGoals,
    }
    return rows
end

-- ============================================================================
-- Live AH Säljpris-skanner för Sälj-listan & Vinst-recept
-- ============================================================================

Professions.ahScan = {
    active = false,
    mode = nil,
    queue = {},
    index = 0,
    awaiting = false,
    sentAt = 0,
    totalCopper = 0,
}

local function NotifyProfUI()
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.currentTab == 7 then
        ns.UI.RenderList()
    end
end

local function FinishProfAHScan(aborted)
    local st = Professions.ahScan
    local scanned = math.max(0, (st.index or 1) - 1)
    st.active = false
    st.awaiting = false
    Professions.Scan()
    if Collector.WriteMCPSnapshot then Collector.WriteMCPSnapshot() end
    NotifyProfUI()
    local fmt = (ns.Gear and ns.Gear.FormatMoney) or function(cp) return string.format("%dg", math.floor((cp or 0) / 10000)) end
    local tot = (Professions.summary and Professions.summary.totalSellCopper) or 0
    if aborted then
        ns.Print("AH säljpris-skanning avbruten.")
    elseif tot > 0 then
        ns.Print(string.format("|cff44dd66AH säljpriser klara!|r Skannade %d varor – beräknat värde att sälja: |cffffd166~%s|r!", scanned, fmt(tot)))
    else
        ns.Print(string.format("AH säljpris-skanning klar (%d varor kontrollerade).", scanned))
    end
end

local function SendNextProfAHQuery()
    local st = Professions.ahScan
    if not st.active then return end
    if ns.Gear and ns.Gear.IsAHOpen and not ns.Gear.IsAHOpen() then
        FinishProfAHScan(true)
        return
    end
    if st.index > #st.queue then
        FinishProfAHScan(false)
        return
    end
    local now = GetTime and GetTime() or 0
    if st.awaiting then
        if (now - (st.sentAt or 0)) < 4.0 then return end
        st.index = st.index + 1
        st.awaiting = false
        if st.index > #st.queue then
            FinishProfAHScan(false)
            return
        end
    end

    local job = st.queue[st.index]
    if not job then FinishProfAHScan(false) return end

    if st.mode == "modern" and C_AuctionHouse and C_AuctionHouse.SendBrowseQuery then
        if (now - (st.sentAt or 0)) < 0.7 then
            return
        end
        local sorts = {}
        if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
            sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
        end
        st.awaiting = true
        st.sentAt = now
        NotifyProfUI()
        pcall(C_AuctionHouse.SendBrowseQuery, {
            searchString = job.name,
            sorts = sorts,
            filters = {},
        })
        return
    end

    if QueryAuctionItems then
        local canQuery = true
        if CanSendAuctionQuery then
            local okC, cq = pcall(CanSendAuctionQuery)
            if okC then canQuery = cq and true or false end
        end
        if not canQuery then return end
        if SortAuctionSetSort then
            pcall(SortAuctionSetSort, "list", "buyout", false)
        end
        st.awaiting = true
        st.sentAt = now
        NotifyProfUI()
        pcall(QueryAuctionItems, job.name, nil, nil, 0, false, 0, false, true, nil)
    else
        FinishProfAHScan(true)
    end
end

local function ScheduleProfAHPump()
    if not Professions.ahScan.active then return end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.45, function()
            if Professions.ahScan.active then
                SendNextProfAHQuery()
                if Professions.ahScan.active then
                    ScheduleProfAHPump()
                end
            end
        end)
    end
end

function Professions.OnAHSellResultsUpdate(eventType)
    local st = Professions.ahScan
    if not st.active or not st.awaiting then return false end
    local job = st.queue[st.index]
    if not job then return false end

    local bestCopper = nil
    local countFound = 0
    local targetLow = string.lower(job.name or "")

    if eventType == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" and C_AuctionHouse and C_AuctionHouse.GetBrowseResults then
        if C_AuctionHouse.HasFullBrowseResults then
            local okFull, isFull = pcall(C_AuctionHouse.HasFullBrowseResults)
            local now = GetTime and GetTime() or 0
            if okFull and not isFull and (now - (st.sentAt or 0)) < 2.5 then
                return false
            end
        end
        local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
        if ok and type(results) == "table" then
            for _, res in ipairs(results) do
                local iid = res.itemKey and res.itemKey.itemID or nil
                local minP = tonumber(res.minPrice) or 0
                if iid == job.itemID and minP > 0 then
                    countFound = countFound + (tonumber(res.totalQuantity) or 1)
                    if not bestCopper or minP < bestCopper then
                        bestCopper = minP
                    end
                end
            end
        end
    elseif eventType == "AUCTION_ITEM_LIST_UPDATE" and GetNumAuctionItems and GetAuctionItemInfo then
        local okNum, numBatch = pcall(GetNumAuctionItems, "list")
        numBatch = (okNum and tonumber(numBatch)) or 0
        for i = 1, numBatch do
            local okI, name, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = pcall(GetAuctionItemInfo, "list", i)
            if okI and (buyoutPrice or 0) > 0 then
                if itemId == job.itemID or (name and string.lower(name) == targetLow) then
                    local unitP = (count and count > 1) and math.floor(buyoutPrice / count) or buyoutPrice
                    countFound = countFound + (count or 1)
                    if unitP > 0 and (not bestCopper or unitP < bestCopper) then
                        bestCopper = unitP
                    end
                end
            end
        end
    end

    if ns.charDB then
        ns.charDB.ahSellCache = ns.charDB.ahSellCache or {}
        if bestCopper and bestCopper > 0 then
            ns.charDB.ahSellCache[job.itemID] = {
                scannedAt = time and time() or 0,
                unitCopper = bestCopper,
                numResults = countFound,
                name = job.name,
            }
        else
            ns.charDB.ahSellCache[job.itemID] = nil
        end
    end

    st.awaiting = false
    st.index = st.index + 1
    NotifyProfUI()
    if st.index > #st.queue then
        FinishProfAHScan(false)
    elseif not (C_Timer and C_Timer.After) then
        SendNextProfAHQuery()
    end
    return true
end

function Professions.StartAHSellScan()
    if Professions.ahScan.active then
        ns.Print("AH säljpris-skanning pågår redan...")
        return false
    end
    if ns.Gear and ns.Gear.ahScan and ns.Gear.ahScan.active then
        ns.Print("Vänta tills gear-skanningen är klar först.")
        return false
    end
    if not (ns.Gear and ns.Gear.IsAHOpen and ns.Gear.IsAHOpen()) then
        ns.Print("|cffffd166Öppna Auction House först|r och klicka sen på |cffffffffKolla Säljpriser|r i 7. Yrken!")
        return false
    end

    Professions.Scan()
    local queue = {}
    local seen = {}
    local function AddScanItem(iid, nm)
        if iid and nm and nm ~= "" and not seen[iid] then
            seen[iid] = true
            queue[#queue + 1] = { itemID = iid, name = nm }
        end
    end

    -- 1. Alla säljbara material du har
    for _, r in ipairs(Professions.rows or {}) do
        if r.rowType == "MAT" and r.isSellable and r.itemID then
            AddScanItem(r.itemID, r.itemName or r.title)
        end
    end
    -- 2. Aktuella vinst-/nytta-crafts + deras råvaror (inkl. under-delar & råsten!) för exakt vinstkalkyl!
    local subRecipeByOut = {}
    for _, rec in ipairs(ENG_ROADMAP) do
        if rec.outputItemID then
            subRecipeByOut[rec.outputItemID] = rec
        end
    end
    local function QueueMatTree(iid, depth)
        if not iid or depth > 2 then return end
        local mMeta = MAT_DB[iid]
        if mMeta and mMeta.name then
            AddScanItem(iid, mMeta.name)
            if mMeta.rawStoneID and MAT_DB[mMeta.rawStoneID] then
                AddScanItem(mMeta.rawStoneID, MAT_DB[mMeta.rawStoneID].name)
            end
        end
        local sub = subRecipeByOut[iid]
        if sub and depth < 2 then
            for _, sm in ipairs(sub.mats or {}) do
                QueueMatTree(sm[1], depth + 1)
            end
        end
    end
    for _, r in ipairs(Professions.rows or {}) do
        if r.rowType == "CRAFT" and r.outputItemID and (r.isProfit or r.isUseful) then
            local oMeta = MAT_DB[r.outputItemID]
            AddScanItem(r.outputItemID, (oMeta and oMeta.name) or r.recipeName)
            for _, mr in ipairs(r.recipeMats or {}) do
                QueueMatTree(mr[1], 0)
            end
        end
    end

    if #queue == 0 then
        ns.Print("Hittade inga säljbara material eller vinst-recept att priskolla just nu.")
        return false
    end

    local mode = (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and AuctionHouseFrame and AuctionHouseFrame:IsShown())
        and "modern" or "classic"

    Professions.ahScan = {
        active = true,
        mode = mode,
        queue = queue,
        index = 1,
        awaiting = false,
        sentAt = 0,
    }
    ns.Print(string.format("|cff4cc9f0Kollar AH-priser|r för |cffffffff%d material & vinst-crafts|r (ger exakt Craft-vs-Råvara vinstkalkyl!)...", #queue))
    NotifyProfUI()
    SendNextProfAHQuery()
    ScheduleProfAHPump()
    return true
end
