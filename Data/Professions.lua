local _, ns = ...

ns.Data = ns.Data or {}
local ProfData = {}
ns.Data.Professions = ProfData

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

ProfData.MAT_DB = MAT_DB
ProfData.MINING_ROADMAP = MINING_ROADMAP
ProfData.ENG_ROADMAP = ENG_ROADMAP
ProfData.FIRST_AID_ROADMAP = FIRST_AID_ROADMAP
