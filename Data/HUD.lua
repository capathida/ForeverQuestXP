local _, ns = ...

ns.Data = ns.Data or {}
local HUDData = {}
ns.Data.HUD = HUDData

-- Viktiga Paladin-milstolpar för snabb levling
local PALADIN_MILESTONES = {
    { minLvl = 10, maxLvl = 16, checkDoneIDs = { 1644, 1648, 2998, 3000 }, text = "Lv 12: Tome of Divinity (Resurrection)" },
    { minLvl = 18, maxLvl = 27, checkDoneIDs = { 1654 },                   text = "Lv 20: Verigan's Fist (grym 2H-mace!)" },
    { minLvl = 38, maxLvl = 42, checkDoneIDs = { 1661 },                   text = "Lv 40: Summon Warhorse (gratis mount! + Plate!)" },
    { minLvl = 48, maxLvl = 55, checkDoneIDs = { 8418, 8420, 8421 },       text = "Lv 50: Paladin Sunken Temple-quest" },
    { minLvl = 58, maxLvl = 60, checkDoneIDs = { 7647 },                   text = "Lv 60: Charger (100% mount-kedjan)" },
}

local MAJOR_HUBS = {
    ["Stormwind City"] = true,
    ["Ironforge"] = true,
    ["Darnassus"] = true,
    ["Orgrimmar"] = true,
    ["Thunder Bluff"] = true,
    ["Undercity"] = true,
    ["Booty Bay"] = true,
}

local PALADIN_TRAINER_HIGHLIGHTS = {
    [10] = "Redemption-kedjan & nya ranks",
    [12] = "Purify & nya spell-ranks",
    [20] = "Flash of Light, Seal & Verigan's Fist!",
    [30] = "Divine Intervention & nya ranks",
    [32] = "Nya spell-ranks hos Paladin-tränare!",
    [34] = "Nya spell-ranks hos Paladin-tränare!",
    [36] = "Concentration Aura & nya ranks!",
    [38] = "Nya spell-ranks hos Paladin-tränare!",
    [40] = "GRATIS MOUNT (Warhorse) + PLATE-ARMOR!",
    [42] = "Cleanse & nya spell-ranks!",
    [50] = "Nya ranks + Sunken Temple klassquest!",
    [60] = "Charger (100% mount) & max ranks!",
}

HUDData.PALADIN_MILESTONES = PALADIN_MILESTONES
HUDData.MAJOR_HUBS = MAJOR_HUBS
HUDData.PALADIN_TRAINER_HIGHLIGHTS = PALADIN_TRAINER_HIGHLIGHTS
