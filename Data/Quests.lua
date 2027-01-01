local _, ns = ...

ns.Data = ns.Data or {}
local Quests = {}
ns.Data.Quests = Quests

-- ============================================================================
-- Statisk quest-, zon-, värdshus- och dungeon-data
-- ============================================================================

local INN_BIND_TO_ZONE = {
    ["goldshire"] = "Elwynn Forest",
    ["lion's pride inn"] = "Elwynn Forest",
    ["sentinel hill"] = "Westfall",
    ["lakeshire"] = "Redridge Mountains",
    ["darkshire"] = "Duskwood",
    ["scarlet raven tavern"] = "Duskwood",
    ["kharanos"] = "Dun Morogh",
    ["thunderbrew distillery"] = "Dun Morogh",
    ["thelsamar"] = "Loch Modan",
    ["stoutlager inn"] = "Loch Modan",
    ["menethil harbor"] = "Wetlands",
    ["deepwater tavern"] = "Wetlands",
    ["southshore"] = "Hillsbrad Foothills",
    ["refuge pointe"] = "Arathi Highlands",
    ["aerie peak"] = "The Hinterlands",
    ["auberdine"] = "Darkshore",
    ["dolanaar"] = "Teldrassil",
    ["astranaar"] = "Ashenvale",
    ["talonbranch glade"] = "Felwood",
    ["nijel's point"] = "Desolace",
    ["feathermoon stronghold"] = "Feralas",
    ["thalanaar"] = "Feralas",
    ["theramore isle"] = "Dustwallow Marsh",
    ["booty bay"] = "Stranglethorn Vale",
    ["salty sailor tavern"] = "Stranglethorn Vale",
    ["ratchet"] = "The Barrens",
    ["gadgetzan"] = "Tanaris",
    ["everlook"] = "Winterspring",
    ["cenarion hold"] = "Silithus",
    ["light's hope chapel"] = "Eastern Plaguelands",
    ["morgan's vigil"] = "Burning Steppes",
    ["nethergarde keep"] = "Blasted Lands",
    ["stonard"] = "Swamp of Sorrows",
    ["kargath"] = "Badlands",
    ["hammerfall"] = "Arathi Highlands",
    ["tarren mill"] = "Hillsbrad Foothills",
    ["the sepulcher"] = "Silverpine Forest",
    ["brill"] = "Tirisfal Glades",
    ["razor hill"] = "Durotar",
    ["the crossroads"] = "The Barrens",
    ["camp taurajo"] = "The Barrens",
    ["sun rock retreat"] = "Stonetalon Mountains",
    ["freewind post"] = "Thousand Needles",
    ["shadowprey village"] = "Desolace",
    ["camp mojache"] = "Feralas",
    ["brackenwall village"] = "Dustwallow Marsh",
    ["splintertree post"] = "Ashenvale",
    ["zoram'gar outpost"] = "Ashenvale",
    ["bloodhoof village"] = "Mulgore",
    ["grom'gol base camp"] = "Stranglethorn Vale",
    ["revantusk village"] = "The Hinterlands",
}

local SHORT_DUNGEON_NAMES = {
    ["The Deadmines"] = "Deadmines",
    ["The Stockade"] = "Stockade",
    ["Blackfathom Deeps"] = "BFD",
    ["Shadowfang Keep"] = "SFK",
    ["Wailing Caverns"] = "WC",
    ["Ragefire Chasm"] = "RFC",
    ["Gnomeregan"] = "Gnomer",
    ["Razorfen Kraul"] = "RFK",
    ["Razorfen Downs"] = "RFD",
    ["Scarlet Monastery"] = "SM",
    ["Zul'Farrak"] = "ZF",
    ["Blackrock Depths"] = "BRD",
    ["Lower Blackrock Spire"] = "LBRS",
    ["Upper Blackrock Spire"] = "UBRS",
    ["Stratholme"] = "Strat",
    ["Scholomance"] = "Scholo",
    ["Dire Maul"] = "DM",
    ["The Temple of Atal'Hakkar"] = "ST",
    ["Sunken Temple"] = "ST",
    ["Excavation Site: Wetlands"] = "Excavation",
}

local CLASS_SORT_IDS = {
    [-81] = true, [-141] = true, [-261] = true, [-162] = true,
    [-262] = true, [-82] = true, [-161] = true, [-61] = true, [-263] = true,
}

-- 0-XP / maskin-varianter som inte är riktiga XP-quests (t.ex. Sparklematic 5200 i Gnomeregan)
local ZERO_XP_MACHINE_QUESTS = {
    [2951] = true, [2952] = true, [2953] = true,
    [4601] = true, [4602] = true, [4603] = true, [4604] = true, [4605] = true, [4606] = true,
}

local CUSTOM_PREREQ_FIXES = {
    [88757] = { 87318 }, -- Accessories of the Lost kräver Hearts of the Lost
    [88758] = { 88757 }, -- Sentiments of the Lost kräver Accessories of the Lost
}

local TRICKY_REACH_QUESTS = {
    [647] = { minMountLevel = 40, reason = "Kräver mount (Lv40), Swiftness Potion eller Slow Fall för att hoppa ner till Foggy MacKreel under Thandol Span!" },
}

-- Holiday / Event / Temp quest-kategorier som inte är normala tillgängliga quests
local EVENT_OR_HOLIDAY_SORTS = {
    [-1000] = true, -- SPECIALTEMP
    [-404]  = true, -- WINTER_VEIL
    [-402]  = true, -- HARVEST_FESTIVAL
    [-378]  = true, -- CHILDRENS_WEEK
    [-376]  = true, -- LOVE_IS_IN_THE_AIR
    [-375]  = true, -- PILGRIMS_BOUNTY
    [-374]  = true, -- NOBLEGARDEN
    [-370]  = true, -- BREWFEST
    [-369]  = true, -- MIDSUMMER
    [-366]  = true, -- LUNAR_FESTIVAL
    [-364]  = true, -- DARKMOON_FAIRE
    [-41]   = true, -- DAY_OF_THE_DEAD
    [-22]   = true, -- SEASONAL
    [-21]   = true, -- HALLOWS_END
}

Quests.INN_BIND_TO_ZONE = INN_BIND_TO_ZONE
Quests.SHORT_DUNGEON_NAMES = SHORT_DUNGEON_NAMES
Quests.CLASS_SORT_IDS = CLASS_SORT_IDS
Quests.ZERO_XP_MACHINE_QUESTS = ZERO_XP_MACHINE_QUESTS
Quests.CUSTOM_PREREQ_FIXES = CUSTOM_PREREQ_FIXES
Quests.TRICKY_REACH_QUESTS = TRICKY_REACH_QUESTS
Quests.EVENT_OR_HOLIDAY_SORTS = EVENT_OR_HOLIDAY_SORTS
