local _, ns = ...

ns.Data = ns.Data or {}
local GearData = {}
ns.Data.Gear = GearData

-- ============================================================================
-- Klass-profiler (Rustningstyp, Vapen & Bästa AH-suffix)
-- ============================================================================

local ARMOR_SUBCLASS_NAMES = {
    [0] = "Smycke",
    [1] = "Cloth",
    [2] = "Leather",
    [3] = "Mail",
    [4] = "Plate",
    [6] = "Shield",
}

local ARMOR_SUBCLASS_SV = {
    [0] = "Smycke",
    [1] = "Tyg (Cloth)",
    [2] = "Läder (Leather)",
    [3] = "Ringbrynja (Mail)",
    [4] = "Plåt (Plate)",
    [6] = "Sköld",
}

local CLASS_PROFILES = {
    PALADIN = {
        armorAt = function(lvl) return (lvl >= 40) and 4 or 3 end,
        maxArmor = function(lvl) return (lvl >= 40) and 4 or 3 end,
        canShield = true,
        canOffhandHold = true,
        canDualWield = false,
        isRelicClass = true,
        relicSubClass = 7, -- Libram
        weapons = { [0]=true, [1]=true, [4]=true, [5]=true, [6]=true, [7]=true, [8]=true },
        suffixes = { "of the Bear", "of the Gorilla", "of the Tiger", "of Strength" },
        goodSuffixes = { "of the bear", "of the gorilla", "of the tiger", "of strength", "of power", "of the boar", "of stamina" },
        badSuffixes = { "of the owl", "of spirit", "of intellect", "of the whale", "of arcane wrath", "of fire wrath", "of frost wrath", "of nature's wrath", "of shadow wrath", "of sorcery", "of healing", "of restoration" },
        wantedStats = { Str = true, Stam = true, Agi = true, AP = true, Crit = true, Hit = true, Def = true },
        suffixHint = "'of the Bear' (Str+Stam), 'of the Gorilla' (Str+Int) el. 'of the Tiger'",
        statHint = "Strength + Stamina (+ gärna Intellect)",
    },
    WARRIOR = {
        armorAt = function(lvl) return (lvl >= 40) and 4 or 3 end,
        maxArmor = function(lvl) return (lvl >= 40) and 4 or 3 end,
        canShield = true,
        canOffhandHold = false,
        canDualWield = true,
        isRelicClass = false,
        weapons = { [0]=true, [1]=true, [2]=true, [3]=true, [4]=true, [5]=true, [6]=true, [7]=true, [8]=true, [10]=true, [13]=true, [15]=true, [16]=true, [18]=true },
        suffixes = { "of the Bear", "of the Tiger", "of Strength", "of the Whale" },
        goodSuffixes = { "of the bear", "of the tiger", "of strength", "of power", "of the monkey", "of stamina" },
        badSuffixes = { "of the owl", "of the eagle", "of the gorilla", "of spirit", "of intellect", "of arcane wrath", "of fire wrath", "of frost wrath", "of nature's wrath", "of shadow wrath", "of healing", "of sorcery", "of restoration" },
        wantedStats = { Str = true, Stam = true, Agi = true, AP = true, Crit = true, Hit = true, Def = true },
        suffixHint = "'of the Bear' (Str+Stam) el. 'of the Tiger' (Str+Agi)",
        statHint = "Strength + Stamina + Agility",
    },
    HUNTER = {
        armorAt = function(lvl) return (lvl >= 40) and 3 or 2 end,
        maxArmor = function(lvl) return (lvl >= 40) and 3 or 2 end,
        canShield = false,
        canOffhandHold = false,
        canDualWield = true,
        isRelicClass = false,
        weapons = { [0]=true, [1]=true, [2]=true, [3]=true, [6]=true, [7]=true, [8]=true, [10]=true, [13]=true, [15]=true, [18]=true },
        suffixes = { "of the Monkey", "of the Falcon", "of Agility" },
        goodSuffixes = { "of the monkey", "of the falcon", "of agility", "of the tiger", "of power", "of the wolf" },
        badSuffixes = { "of the owl", "of the whale", "of spirit", "of strength", "of the bear", "of arcane wrath", "of fire wrath", "of frost wrath", "of nature's wrath", "of shadow wrath", "of healing", "of sorcery", "of restoration" },
        wantedStats = { Agi = true, Stam = true, Int = true, AP = true, Crit = true, Hit = true },
        suffixHint = "'of the Monkey' (Agi+Stam) el. 'of the Falcon' (Agi+Int)",
        statHint = "Agility + Stamina + Intellect",
    },
    SHAMAN = {
        armorAt = function(lvl) return (lvl >= 40) and 3 or 2 end,
        maxArmor = function(lvl) return (lvl >= 40) and 3 or 2 end,
        canShield = true,
        canOffhandHold = true,
        canDualWield = false,
        isRelicClass = true,
        relicSubClass = 9, -- Totem
        weapons = { [0]=true, [1]=true, [4]=true, [5]=true, [10]=true, [13]=true, [15]=true },
        suffixes = { "of the Bear", "of the Gorilla", "of the Eagle", "of the Monkey" },
        goodSuffixes = { "of the bear", "of the gorilla", "of the monkey", "of the eagle", "of the tiger", "of strength", "of agility" },
        badSuffixes = { "of arcane wrath", "of shadow wrath", "of frost wrath" },
        wantedStats = { Str = true, Agi = true, Stam = true, Int = true, AP = true, SP = true, Crit = true },
        suffixHint = "'of the Bear' / 'of the Gorilla' (Enh) el. 'of the Eagle' (Ele)",
        statHint = "Strength/Agility + Stamina + Intellect",
    },
    ROGUE = {
        armorAt = function() return 2 end,
        maxArmor = function() return 2 end,
        canShield = false,
        canOffhandHold = false,
        canDualWield = true,
        isRelicClass = false,
        weapons = { [2]=true, [3]=true, [4]=true, [7]=true, [13]=true, [15]=true, [16]=true, [18]=true },
        suffixes = { "of the Monkey", "of the Tiger", "of Agility" },
        goodSuffixes = { "of the monkey", "of the tiger", "of agility", "of power", "of the bear", "of strength" },
        badSuffixes = { "of the owl", "of the eagle", "of the gorilla", "of the whale", "of the boar", "of spirit", "of intellect", "of arcane wrath", "of fire wrath", "of frost wrath", "of nature's wrath", "of shadow wrath", "of healing", "of sorcery", "of restoration" },
        wantedStats = { Agi = true, Str = true, Stam = true, AP = true, Crit = true, Hit = true },
        suffixHint = "'of the Monkey' (Agi+Stam) el. 'of the Tiger' (Agi+Str)",
        statHint = "Agility + Strength + Stamina",
    },
    DRUID = {
        armorAt = function() return 2 end,
        maxArmor = function() return 2 end,
        canShield = false,
        canOffhandHold = true,
        canDualWield = false,
        isRelicClass = true,
        relicSubClass = 8, -- Idol
        weapons = { [4]=true, [5]=true, [10]=true, [13]=true, [15]=true },
        suffixes = { "of the Monkey", "of the Bear", "of the Eagle", "of the Tiger" },
        goodSuffixes = { "of the monkey", "of the bear", "of the tiger", "of the eagle", "of agility", "of strength" },
        badSuffixes = { "of frost wrath", "of fire wrath", "of shadow wrath" },
        wantedStats = { Agi = true, Str = true, Stam = true, Int = true, AP = true, SP = true },
        suffixHint = "'of the Monkey'/'of the Bear' (Feral) el. 'of the Eagle' (Caster)",
        statHint = "Agility/Strength + Stamina (Feral) el. Intellect",
    },
    MAGE = {
        armorAt = function() return 1 end,
        maxArmor = function() return 1 end,
        canShield = false,
        canOffhandHold = true,
        canDualWield = false,
        isRelicClass = false,
        weapons = { [7]=true, [10]=true, [15]=true, [19]=true },
        suffixes = { "of the Eagle", "of the Owl", "of Frost Wrath", "of Intellect" },
        goodSuffixes = { "of the eagle", "of the owl", "of intellect", "of frost wrath", "of fire wrath", "of arcane wrath", "of sorcery" },
        badSuffixes = { "of strength", "of agility", "of the bear", "of the tiger", "of the monkey", "of the boar", "of the wolf", "of power", "of defense", "of healing", "of shadow wrath", "of nature's wrath" },
        wantedStats = { Int = true, Stam = true, Spi = true, SP = true, Crit = true, Hit = true },
        suffixHint = "'of the Eagle' (Int+Stam) el. 'of the Owl' (Int+Spi)",
        statHint = "Intellect + Stamina + Spell Power",
    },
    PRIEST = {
        armorAt = function() return 1 end,
        maxArmor = function() return 1 end,
        canShield = false,
        canOffhandHold = true,
        canDualWield = false,
        isRelicClass = false,
        weapons = { [4]=true, [10]=true, [15]=true, [19]=true },
        suffixes = { "of the Owl", "of the Eagle", "of Spirit" },
        goodSuffixes = { "of the owl", "of the eagle", "of spirit", "of intellect", "of shadow wrath", "of healing", "of restoration" },
        badSuffixes = { "of strength", "of agility", "of the bear", "of the tiger", "of the monkey", "of the boar", "of the wolf", "of power", "of defense", "of fire wrath", "of frost wrath", "of nature's wrath" },
        wantedStats = { Int = true, Spi = true, Stam = true, SP = true, Crit = true },
        suffixHint = "'of the Owl' (Int+Spi) el. 'of the Eagle' (Int+Stam)",
        statHint = "Spirit + Intellect + Stamina (och bra Wand!)",
    },
    WARLOCK = {
        armorAt = function() return 1 end,
        maxArmor = function() return 1 end,
        canShield = false,
        canOffhandHold = true,
        canDualWield = false,
        isRelicClass = false,
        weapons = { [7]=true, [10]=true, [15]=true, [19]=true },
        suffixes = { "of the Eagle", "of Shadow Wrath", "of the Owl" },
        goodSuffixes = { "of the eagle", "of shadow wrath", "of fire wrath", "of intellect", "of stamina", "of the owl", "of sorcery" },
        badSuffixes = { "of strength", "of agility", "of the bear", "of the tiger", "of the monkey", "of the boar", "of the wolf", "of power", "of defense", "of healing", "of frost wrath", "of nature's wrath" },
        wantedStats = { Stam = true, Int = true, SP = true, Spi = true, Crit = true, Hit = true },
        suffixHint = "'of the Eagle' (Int+Stam) el. 'of Shadow Wrath'",
        statHint = "Stamina + Intellect + Shadow Power",
    },
}

local SLOT_DEFS = {
    { slotID = 1,  key = "HEAD",     label = "Huvud",    ahSlot = "Head",      invType = 1,  invEnum = "IndexHeadType",     minLvl = 22, isArmor = true,   equipLocs = { INVTYPE_HEAD = true } },
    { slotID = 2,  key = "NECK",     label = "Hals",     ahSlot = "Neck",      invType = 2,  invEnum = "IndexNeckType",     minLvl = 20, isArmor = false,  equipLocs = { INVTYPE_NECK = true } },
    { slotID = 3,  key = "SHOULDER", label = "Axlar",    ahSlot = "Shoulder",  invType = 3,  invEnum = "IndexShoulderType", minLvl = 18, isArmor = true,   equipLocs = { INVTYPE_SHOULDER = true } },
    { slotID = 15, key = "BACK",     label = "Rygg",     ahSlot = "Back",      invType = 16, invEnum = "IndexCloakType",    minLvl = 8,  isArmor = false,  equipLocs = { INVTYPE_CLOAK = true } },
    { slotID = 5,  key = "CHEST",    label = "Bröst",    ahSlot = "Chest",     invType = 5,  invEnum = "IndexChestType",    minLvl = 1,  isArmor = true,   equipLocs = { INVTYPE_CHEST = true, INVTYPE_ROBE = true } },
    { slotID = 9,  key = "WRIST",    label = "Handled",  ahSlot = "Wrist",     invType = 9,  invEnum = "IndexWristType",    minLvl = 5,  isArmor = true,   equipLocs = { INVTYPE_WRIST = true } },
    { slotID = 10, key = "HANDS",    label = "Händer",   ahSlot = "Hands",     invType = 10, invEnum = "IndexHandType",     minLvl = 6,  isArmor = true,   equipLocs = { INVTYPE_HAND = true } },
    { slotID = 6,  key = "WAIST",    label = "Midja",    ahSlot = "Waist",     invType = 6,  invEnum = "IndexWaistType",    minLvl = 6,  isArmor = true,   equipLocs = { INVTYPE_WAIST = true } },
    { slotID = 7,  key = "LEGS",     label = "Ben",      ahSlot = "Legs",      invType = 7,  invEnum = "IndexLegsType",     minLvl = 1,  isArmor = true,   equipLocs = { INVTYPE_LEGS = true } },
    { slotID = 8,  key = "FEET",     label = "Fötter",   ahSlot = "Feet",      invType = 8,  invEnum = "IndexFeetType",     minLvl = 1,  isArmor = true,   equipLocs = { INVTYPE_FEET = true } },
    { slotID = 11, key = "FINGER1",  label = "Ring 1",   ahSlot = "Finger",    invType = 11, invEnum = "IndexFingerType",   minLvl = 18, isArmor = false,  equipLocs = { INVTYPE_FINGER = true } },
    { slotID = 12, key = "FINGER2",  label = "Ring 2",   ahSlot = "Finger",    invType = 11, invEnum = "IndexFingerType",   minLvl = 24, isArmor = false,  equipLocs = { INVTYPE_FINGER = true } },
    { slotID = 13, key = "TRINKET1", label = "Trinket1", ahSlot = "Trinket",   invType = 12, invEnum = "IndexTrinketType",  minLvl = 35, isArmor = false,  equipLocs = { INVTYPE_TRINKET = true } },
    { slotID = 14, key = "TRINKET2", label = "Trinket2", ahSlot = "Trinket",   invType = 12, invEnum = "IndexTrinketType",  minLvl = 45, isArmor = false,  equipLocs = { INVTYPE_TRINKET = true } },
    { slotID = 16, key = "MAINHAND", label = "Vapen",    ahSlot = "Weapon",    invType = nil, invEnum = nil,                minLvl = 1,  isWeapon = true,  equipLocs = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true } },
    { slotID = 17, key = "OFFHAND",  label = "Sköld/OH", ahSlot = "Shield/OH", invType = 14, invEnum = "IndexShieldType",   minLvl = 1,  isOffhand = true, equipLocs = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_WEAPON = true } },
    { slotID = 18, key = "RANGED",   label = "Relic/Rg", ahSlot = "Ranged",    invType = nil, invEnum = nil,                minLvl = 10, isRelic = true,   equipLocs = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true, INVTYPE_RELIC = true } },
}

local QUALITY_COLORS = {
    [0] = "9d9d9d",
    [1] = "ffffff",
    [2] = "1eff00",
    [3] = "0070dd",
    [4] = "a335ee",
    [5] = "ff8000",
}

local STAT_LABELS = {
    { key = "ITEM_MOD_STRENGTH_SHORT",       short = "Str" },
    { key = "ITEM_MOD_AGILITY_SHORT",        short = "Agi" },
    { key = "ITEM_MOD_STAMINA_SHORT",        short = "Stam" },
    { key = "ITEM_MOD_INTELLECT_SHORT",      short = "Int" },
    { key = "ITEM_MOD_SPIRIT_SHORT",         short = "Spi" },
    { key = "ITEM_MOD_ATTACK_POWER_SHORT",   short = "AP" },
    { key = "ITEM_MOD_SPELL_POWER_SHORT",    short = "SP" },
    { key = "ITEM_MOD_CRIT_RATING_SHORT",    short = "Crit" },
    { key = "ITEM_MOD_HIT_RATING_SHORT",     short = "Hit" },
    { key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", short = "Def" },
    { key = "RESISTANCE0_NAME",              short = "Armor" },
}

GearData.ARMOR_SUBCLASS_NAMES = ARMOR_SUBCLASS_NAMES
GearData.ARMOR_SUBCLASS_SV = ARMOR_SUBCLASS_SV
GearData.CLASS_PROFILES = CLASS_PROFILES
GearData.SLOT_DEFS = SLOT_DEFS
GearData.QUALITY_COLORS = QUALITY_COLORS
GearData.STAT_LABELS = STAT_LABELS
