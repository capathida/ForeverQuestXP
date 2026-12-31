local _, ns = ...

local API = ns.API
local DB = ns.DB
local Collector = ns.Collector
local Gear = ns.Gear

Gear.slots = {}
Gear.summary = {
    avgIlvl = 0,
    weakCount = 0,
    urgentCount = 0,
    moneyCopper = 0,
    primaryArmorName = "",
    bestSuffixes = "",
}
Gear.topQuestUpgrades = {}
Gear.ahShoppingList = {}
Gear.questToRewards = nil -- Lazy reverse index: [questID] = { { itemID, name, ilvl, reqLvl, classID, subClassID, equipLoc }, ... }
Gear.isAHOpen = false
Gear.ahScan = {
    active = false,
    mode = nil,
    queue = {},
    index = 0,
    awaiting = false,
    sentAt = 0,
    foundSlots = 0,
    resultsSummary = {},
}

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

local IsSecret = issecretvalue or function() return false end

local function GetPlayerClassProfile()
    local token = "PALADIN"
    if UnitClass then
        local _, ct = UnitClass("player")
        if ct and not IsSecret(ct) then
            token = ct
        end
    end
    return CLASS_PROFILES[token] or CLASS_PROFILES.PALADIN, token
end

local function SafeItemInfoInstant(itemIDOrLink)
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, id, iType, iSubType, equipLoc, icon, classID, subClassID = pcall(C_Item.GetItemInfoInstant, itemIDOrLink)
        if ok and id then
            return id, iType, iSubType, equipLoc, icon, classID, subClassID
        end
    end
    if GetItemInfoInstant then
        local ok, id, iType, iSubType, equipLoc, icon, classID, subClassID = pcall(GetItemInfoInstant, itemIDOrLink)
        if ok and id then
            return id, iType, iSubType, equipLoc, icon, classID, subClassID
        end
    end
    return nil
end

local function SafeItemInfo(itemLink)
    if C_Item and C_Item.GetItemInfo then
        local ok, name, link, quality, ilvl, minLvl, iType, iSubType, _, equipLoc, _, sellPrice, classID, subClassID, bindType = pcall(C_Item.GetItemInfo, itemLink)
        if ok and name then
            return name, link, quality, ilvl, minLvl, iType, iSubType, equipLoc, classID, subClassID, sellPrice, bindType
        end
    end
    if GetItemInfo then
        local ok, name, link, quality, ilvl, minLvl, iType, iSubType, _, equipLoc, _, sellPrice, classID, subClassID, bindType = pcall(GetItemInfo, itemLink)
        if ok and name then
            return name, link, quality, ilvl, minLvl, iType, iSubType, equipLoc, classID, subClassID, sellPrice, bindType
        end
    end
    return nil
end

local weaponSpeedCache = {}
local scanTooltip = nil

local function ScanWeaponSpeed(itemLink)
    if not itemLink or type(itemLink) ~= "string" then return nil end
    local cacheKey = string.match(itemLink, "(item:%d+)") or itemLink
    if weaponSpeedCache[cacheKey] ~= nil then
        return weaponSpeedCache[cacheKey] or nil
    end

    local foundSpeed = nil
    -- 1. Modern C_TooltipInfo (noll frame-overhead!)
    if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
        local ok, tipData = pcall(C_TooltipInfo.GetHyperlink, itemLink)
        if ok and type(tipData) == "table" and type(tipData.lines) == "table" then
            for _, line in ipairs(tipData.lines) do
                local rTxt = line.rightText or ""
                local lTxt = line.leftText or ""
                local spdStr = string.match(rTxt, "[Ss]peed%s+(%d+[%.%,]%d+)")
                    or string.match(rTxt, "[Hh]astighet%s+(%d+[%.%,]%d+)")
                    or string.match(lTxt, "[Ss]peed%s+(%d+[%.%,]%d+)")
                if spdStr then
                    spdStr = string.gsub(spdStr, ",", ".")
                    foundSpeed = tonumber(spdStr)
                    if foundSpeed and foundSpeed > 0.5 and foundSpeed < 6.0 then
                        break
                    else
                        foundSpeed = nil
                    end
                end
            end
        end
    end

    -- 2. Classic dold GameTooltip fallback
    if not foundSpeed and CreateFrame and UIParent then
        if not scanTooltip then
            local okT, tt = pcall(CreateFrame, "GameTooltip", "ForeverQuestXPWeaponScanTip", nil, "GameTooltipTemplate")
            if okT and tt then
                scanTooltip = tt
            end
        end
        if scanTooltip and scanTooltip.SetOwner and scanTooltip.SetHyperlink then
            pcall(scanTooltip.SetOwner, scanTooltip, WorldFrame or UIParent, "ANCHOR_NONE")
            local okH = pcall(scanTooltip.SetHyperlink, scanTooltip, itemLink)
            if okH then
                for i = 2, 8 do
                    local rFs = _G["ForeverQuestXPWeaponScanTipTextRight" .. i]
                    local rTxt = (rFs and rFs.GetText and rFs:GetText()) or ""
                    if rTxt ~= "" then
                        local spdStr = string.match(rTxt, "(%d+[%.%,]%d+)")
                        if spdStr then
                            spdStr = string.gsub(spdStr, ",", ".")
                            local sp = tonumber(spdStr)
                            if sp and sp >= 1.0 and sp <= 5.0 then
                                foundSpeed = sp
                                break
                            end
                        end
                    end
                end
            end
            pcall(scanTooltip.Hide, scanTooltip)
        end
    end

    if foundSpeed then
        weaponSpeedCache[cacheKey] = foundSpeed
    end
    return foundSpeed
end

-- Poängsätter vapen efter verklig DPS + långsam 2H-svinghastighet (avgörande för Paladin Seal of Command / Warrior / Shaman!)
local function AdjustWeaponEffectiveIlvl(baseEffIlvl, equipLoc, statsTable, classToken)
    if type(statsTable) ~= "table" then return baseEffIlvl end
    if issecretvalue and issecretvalue(classToken) then classToken = nil end
    local dps = tonumber(statsTable["DPS"]) or 0
    local spd = tonumber(statsTable["Speed"]) or 0
    local adjusted = baseEffIlvl

    -- I Classic motsvarar ~0.85 DPS ungefär 1 vapen-iLvl i mid-level; belöna hög verklig DPS utöver rå iLvl!
    if dps > 0 and baseEffIlvl > 0 then
        local expectedDps = math.max(3.0, baseEffIlvl * 0.78)
        local dpsDelta = (dps - expectedDps) * 1.15
        if dpsDelta > 8 then dpsDelta = 8 elseif dpsDelta < -8 then dpsDelta = -8 end
        adjusted = adjusted + math.floor(dpsDelta + 0.5)
    end

    -- Långsamt 2H-vapen ger markant högre burst & Seal of Command-skada för Ret Paladin / Arms Warrior / Enh Shaman
    if equipLoc == "INVTYPE_2HWEAPON" and spd > 0 then
        if classToken == "PALADIN" or classToken == "WARRIOR" or classToken == "SHAMAN" then
            if spd >= 3.70 then
                adjusted = adjusted + 5
            elseif spd >= 3.50 then
                adjusted = adjusted + 4
            elseif spd >= 3.30 then
                adjusted = adjusted + 2
            elseif spd < 2.80 then
                adjusted = adjusted - 3
            end
        end
    end

    return math.max(1, adjusted)
end

local function FormatItemStats(itemLink)
    if not itemLink then return "", {} end
    local statsFn = (C_Item and C_Item.GetItemStats) or GetItemStats
    if not statsFn then return "", {} end
    local ok, raw = pcall(statsFn, itemLink)
    if not ok or type(raw) ~= "table" then return "", {} end

    local parts = {}
    local clean = {}
    for _, def in ipairs(STAT_LABELS) do
        local v = tonumber(raw[def.key]) or 0
        if v > 0 then
            v = math.floor(v + 0.5)
            clean[def.short] = v
            if def.short ~= "Armor" then
                parts[#parts + 1] = string.format("+%d %s", v, def.short)
            end
        end
    end
    local dps = tonumber(raw["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"]) or 0
    if dps > 0 then
        clean["DPS"] = math.floor(dps * 10 + 0.5) / 10
        local spd = ScanWeaponSpeed(itemLink)
        if spd and spd > 0 then
            clean["Speed"] = spd
            table.insert(parts, 1, string.format("%.1f DPS (%.2fs)", dps, spd))
        else
            table.insert(parts, 1, string.format("%.1f DPS", dps))
        end
    end
    if #parts == 0 and (clean["Armor"] or 0) > 0 then
        parts[1] = string.format("%d Armor", clean["Armor"])
    end
    return table.concat(parts, ", "), clean
end

function Gear.FormatMoney(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then
        return string.format("%dg %ds", g, s)
    elseif s > 0 then
        return string.format("%ds", s)
    else
        return string.format("%dc", c)
    end
end

local function SuggestedAHBudget(playerLevel, isWeapon)
    if playerLevel < 15 then
        return isWeapon and "max 10-25s" or "max 5-15s"
    elseif playerLevel < 25 then
        return isWeapon and "max 30-75s" or "max 15-40s"
    elseif playerLevel < 35 then
        return isWeapon and "max 1-2g" or "max 30s-1g"
    elseif playerLevel < 45 then
        return isWeapon and "max 2-4g" or "max 75s-2g"
    else
        return isWeapon and "max 4-8g" or "max 1.5-3.5g"
    end
end

-- ============================================================================
-- Reverse Quest Reward Index (byggs 1 gång ur QuestieDB.Item.questRewards)
-- ============================================================================

function Gear.EnsureRewardIndex()
    if Gear.questToRewards then
        return Gear.questToRewards
    end

    local map = {}
    if not DB.IsAvailable() or DB.backend ~= "libquestiedb" or not DB.lib or not DB.lib.Item then
        return map
    end

    local itemAPI = DB.lib.Item
    if type(itemAPI.GetAllIds) ~= "function" then
        return map
    end

    local okIds, allItems = pcall(itemAPI.GetAllIds, false)
    if not okIds or type(allItems) ~= "table" then
        return map
    end

    local function ReadField(iid, key)
        if type(itemAPI[key]) == "function" then
            local ok, v = pcall(itemAPI[key], iid)
            if ok then return v end
        elseif type(itemAPI.Get) == "function" then
            local ok, v = pcall(itemAPI.Get, iid, key)
            if ok then return v end
        end
        return nil
    end

    for i = 1, #allItems do
        local iid = allItems[i]
        if type(iid) == "number" then
            local qRew = ReadField(iid, "questRewards")
            if type(qRew) == "table" and #qRew > 0 then
                local cls = tonumber(ReadField(iid, "class")) or 0
                if cls == 2 or cls == 4 then
                    local subCls = tonumber(ReadField(iid, "subClass")) or 0
                    local ilvl = tonumber(ReadField(iid, "itemLevel")) or 0
                    local reqLvl = tonumber(ReadField(iid, "requiredLevel")) or 0
                    local iName = ReadField(iid, "name") or ("Item #" .. iid)
                    local _, _, iSubType, equipLoc = SafeItemInfoInstant(iid)
                    if equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP" and equipLoc ~= "INVTYPE_BAG" then
                        local entry = {
                            itemID = iid,
                            name = iName,
                            ilvl = ilvl,
                            reqLvl = reqLvl,
                            classID = cls,
                            subClassID = subCls,
                            subType = iSubType or ARMOR_SUBCLASS_NAMES[subCls] or "",
                            equipLoc = equipLoc,
                        }
                        for _, qid in ipairs(qRew) do
                            if type(qid) == "number" and qid > 0 then
                                local bucket = map[qid]
                                if not bucket then
                                    bucket = {}
                                    map[qid] = bucket
                                end
                                bucket[#bucket + 1] = entry
                            end
                        end
                    end
                end
            end
        end
    end

    if next(map) ~= nil then
        Gear.questToRewards = map
    end
    return map
end

local function IsItemUsableByPlayer(item, profile, playerLevel)
    if not item or not item.equipLoc then return false end
    if item.reqLvl and item.reqLvl > (playerLevel + 3) then return false end

    if item.classID == 4 then
        -- Armor
        if item.equipLoc == "INVTYPE_SHIELD" then
            return profile.canShield
        elseif item.equipLoc == "INVTYPE_HOLDABLE" then
            return profile.canOffhandHold
        elseif item.equipLoc == "INVTYPE_CLOAK" or item.equipLoc == "INVTYPE_NECK"
            or item.equipLoc == "INVTYPE_FINGER" or item.equipLoc == "INVTYPE_TRINKET"
        then
            return true
        elseif item.equipLoc == "INVTYPE_RELIC" then
            if not profile.isRelicClass then return false end
            if profile.relicSubClass and item.subClassID and item.subClassID > 0 then
                return item.subClassID == profile.relicSubClass
            end
            return true
        else
            local maxA = profile.maxArmor(playerLevel)
            -- Tillåt primär armor-typ (och 1 steg under om låg level, men föredra primär i poängsättning)
            return item.subClassID >= 1 and item.subClassID <= maxA
        end
    elseif item.classID == 2 then
        -- Weapon
        if item.equipLoc == "INVTYPE_WEAPONOFFHAND" and not profile.canDualWield then
            return false
        end
        return profile.weapons[item.subClassID] and true or false
    end
    return false
end

local function EvaluateItemStatsForClass(itemName, statsTable, profile)
    local lowerName = string.lower(itemName or "")
    for _, bad in ipairs(profile.badSuffixes or {}) do
        if string.find(lowerName, bad, 1, true) then
            return false, false
        end
    end

    local isGoodMatch = false
    for _, good in ipairs(profile.goodSuffixes or {}) do
        if string.find(lowerName, good, 1, true) then
            isGoodMatch = true
            break
        end
    end

    if type(statsTable) == "table" then
        local hasAnyNonArmorStat = false
        local hasWantedStat = false
        local wanted = profile.wantedStats or {}
        for k, v in pairs(statsTable) do
            if k ~= "Armor" and k ~= "DPS" and k ~= "Speed" and (tonumber(v) or 0) > 0 then
                hasAnyNonArmorStat = true
                if wanted[k] then
                    hasWantedStat = true
                end
            end
        end
        if hasAnyNonArmorStat and not hasWantedStat then
            return false, false
        end
        if hasWantedStat then
            isGoodMatch = true
        end
    end

    return true, isGoodMatch
end

local function GetBagNumSlots(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
        if ok and type(n) == "number" then return n end
    elseif GetContainerNumSlots then
        local ok, n = pcall(GetContainerNumSlots, bag)
        if ok and type(n) == "number" then return n end
    end
    return 0
end

local function GetBagItemLink(bag, slot)
    if C_Container and C_Container.GetContainerItemLink then
        local ok, link = pcall(C_Container.GetContainerItemLink, bag, slot)
        if ok then return link end
    elseif GetContainerItemLink then
        local ok, link = pcall(GetContainerItemLink, bag, slot)
        if ok then return link end
    end
    return nil
end

local function ScanBagsForUpgrades(slots, profile, playerLevel, primaryArmor, classToken)
    if issecretvalue and issecretvalue(classToken) then classToken = nil end
    for _, sl in ipairs(slots) do
        sl.bagUpgrades = {}
        sl.bestBagUpgrade = nil
        sl.hasReadyBagUpgrade = false
    end

    local maxBag = NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local numSlots = GetBagNumSlots(bag)
        for bagSlot = 1, numSlots do
            local link = GetBagItemLink(bag, bagSlot)
            if link then
                local iid, _, iSubType, equipLoc, _, classID, subClassID = SafeItemInfoInstant(link)
                if iid and (classID == 2 or classID == 4) and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG" then
                    local name, _, quality, ilvl, minLvl, _, _, gEquipLoc, gCls, gSubCls = SafeItemInfo(link)
                    if name then
                        quality = quality or 1
                        ilvl = ilvl or 0
                        minLvl = minLvl or 0
                        equipLoc = gEquipLoc or equipLoc
                        classID = gCls or classID
                        subClassID = gSubCls or subClassID

                        if GetDetailedItemLevelInfo then
                            local okDet, detIlvl = pcall(GetDetailedItemLevelInfo, link)
                            if okDet and type(detIlvl) == "number" and detIlvl > 0 then
                                ilvl = detIlvl
                            end
                        end

                        local itemStub = {
                            classID = classID,
                            subClassID = subClassID,
                            equipLoc = equipLoc,
                            reqLvl = minLvl,
                        }
                        if quality >= 1 and minLvl <= (playerLevel + 2) and IsItemUsableByPlayer(itemStub, profile, playerLevel) then
                            local statsStr, statsTable = FormatItemStats(link)
                            local statsOk, isGoodMatch = EvaluateItemStatsForClass(name, statsTable, profile)
                            if statsOk then
                                -- Hitta matchande slot(s); för Ring/Trinket -> jämför mot svagaste
                                local matched = {}
                                for _, sl in ipairs(slots) do
                                    if not sl.notApplicable and sl.equipLocs and sl.equipLocs[equipLoc] then
                                        if not (sl.isOffhand and (equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONOFFHAND") and not profile.canDualWield) then
                                            matched[#matched + 1] = sl
                                        end
                                    end
                                end
                                if #matched > 1 then
                                    table.sort(matched, function(a, b)
                                        if a.urgency ~= b.urgency then return a.urgency > b.urgency end
                                        return (a.effectiveIlvl or 0) < (b.effectiveIlvl or 0)
                                    end)
                                    matched = { matched[1] }
                                end

                                for _, sl in ipairs(matched) do
                                    local itemWrongArmor = sl.isArmor and classID == 4 and subClassID > 0 and subClassID < primaryArmor and playerLevel >= 12
                                    -- Föreslå inte sämre rustningstyp eller grått/vitt skräp över grön+ utrustning
                                    local skipWeak = (itemWrongArmor and sl.hasItem and not sl.wrongArmor)
                                        or (quality <= 1 and sl.hasItem and (sl.quality or 0) >= 2)
                                    if not skipWeak then
                                        local bagEff = ilvl
                                        if quality == 1 then bagEff = math.max(1, ilvl - 6)
                                        elseif quality == 3 then bagEff = ilvl + 5
                                        elseif quality >= 4 then bagEff = ilvl + 10 end
                                        if itemWrongArmor then bagEff = math.max(1, bagEff - 5) end
                                        if classID == 2 then
                                            bagEff = AdjustWeaponEffectiveIlvl(bagEff, equipLoc, statsTable, classToken)
                                        end

                                        -- Liten stat-bonus om föremålet i bagen har bra klass-stats
                                        local eqOk, eqGood = true, false
                                        if sl.hasItem then
                                            eqOk, eqGood = EvaluateItemStatsForClass(sl.name, sl.stats, profile)
                                        end
                                        local bagScore = bagEff + (isGoodMatch and 2 or 0)
                                        local eqScore = sl.hasItem and ((sl.effectiveIlvl or 0) + (eqGood and 2 or (not eqOk and -5 or 0))) or 0
                                        local gain = sl.hasItem and (bagEff - (sl.effectiveIlvl or 0)) or ilvl

                                        if (not sl.hasItem and (quality >= 2 or ilvl >= math.max(5, playerLevel - 10)))
                                            or (sl.hasItem and (bagScore >= eqScore + 2 or (sl.wrongArmor and not itemWrongArmor and bagEff >= (sl.effectiveIlvl or 0))))
                                        then
                                            local canEquipNow = (minLvl <= playerLevel)
                                            sl.bagUpgrades[#sl.bagUpgrades + 1] = {
                                                bag = bag,
                                                bagSlot = bagSlot,
                                                itemID = iid,
                                                name = name,
                                                link = link,
                                                quality = quality,
                                                qualityColor = QUALITY_COLORS[quality] or "1eff00",
                                                ilvl = ilvl,
                                                effectiveIlvl = bagEff,
                                                ilvlGain = math.max(1, gain),
                                                score = bagScore + (canEquipNow and 50 or 0),
                                                statsStr = statsStr,
                                                canEquipNow = canEquipNow,
                                                reqLvl = minLvl,
                                            }
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local readyBagCount = 0
    for _, sl in ipairs(slots) do
        if #sl.bagUpgrades > 0 then
            table.sort(sl.bagUpgrades, function(a, b) return a.score > b.score end)
            while #sl.bagUpgrades > 3 do
                table.remove(sl.bagUpgrades)
            end
            sl.bestBagUpgrade = sl.bagUpgrades[1]
            if sl.bestBagUpgrade and sl.bestBagUpgrade.canEquipNow then
                sl.hasReadyBagUpgrade = true
                readyBagCount = readyBagCount + 1
            end
        end
    end
    return readyBagCount
end

Gear._pendingEquip = {}
local PENDING_EQUIP_TIMEOUT = 20
local EQUIP_VERIFY_DELAY = 1.5

local function HasBindConfirmPopupVisible()
    if not StaticPopup_Visible then return false end
    local popups = { "EQUIP_BIND", "EQUIP_BIND_TRADEABLE", "EQUIP_BIND_REFUNDABLE" }
    for _, key in ipairs(popups) do
        local ok, shown = pcall(StaticPopup_Visible, key)
        if ok and shown then
            return true
        end
    end
    return false
end

local function IsExpectedItemEquipped(slotID, expectedLink, expectedItemID, prevLink)
    if not slotID or not GetInventoryItemLink then return false end
    local ok, eqLink = pcall(GetInventoryItemLink, "player", slotID)
    if not ok or not eqLink then return false end
    if prevLink and eqLink == prevLink then
        return false
    end
    if expectedLink and eqLink == expectedLink then
        return true
    end
    if expectedItemID then
        local eqID = SafeItemInfoInstant(eqLink)
        if eqID and eqID == expectedItemID then
            return true
        end
    end
    return false
end

local function PrintEquippedConfirmation(pending)
    ns.Print(string.format("|cff44dd66Utrustade:|r |cff%s%s|r i |cffffffff%s|r (+%d iLvl)!",
        pending.qualityColor or "1eff00", pending.name or "", pending.label or "", pending.ilvlGain or 0))
end

function Gear.OnEquipmentChanged(slotID)
    if type(Gear._pendingEquip) ~= "table" then return false end
    local now = (GetTime and GetTime()) or 0

    -- Rensa utgångna väntande byten (t.ex. avbruten Bind-on-Equip-dialog)
    for sid, rec in pairs(Gear._pendingEquip) do
        if not rec or (now - (rec.requestedAt or 0)) > PENDING_EQUIP_TIMEOUT then
            Gear._pendingEquip[sid] = nil
        end
    end

    local function VerifySlot(sid)
        local pending = Gear._pendingEquip[sid]
        if not pending then return false end
        if IsExpectedItemEquipped(sid, pending.link, pending.itemID, pending.prevLink) then
            Gear._pendingEquip[sid] = nil
            PrintEquippedConfirmation(pending)
            return true
        end
        return false
    end

    if slotID then
        return VerifySlot(slotID)
    end
    local confirmed = false
    for sid in pairs(Gear._pendingEquip) do
        if VerifySlot(sid) then
            confirmed = true
        end
    end
    return confirmed
end

function Gear.EquipBagUpgrade(slotRec)
    if not slotRec or not slotRec.bestBagUpgrade then return false end
    local u = slotRec.bestBagUpgrade
    if not u.canEquipNow then
        ns.Print(string.format("|cffffd166%s|r i din bag kräver |cffffffffLevel %d|r innan du kan ta på dig den.", u.name or "", u.reqLvl or 0))
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("|cffff6644Kan inte byta utrustning i strid!|r Prova igen så fort striden är slut.")
        return false
    end

    local pickupFn = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
    local targetBag, targetSlot = u.bag, u.bagSlot
    if targetBag and targetSlot then
        local curBagLink = GetBagItemLink(targetBag, targetSlot)
        if not curBagLink or (u.link and curBagLink ~= u.link) then
            targetBag, targetSlot = nil, nil
        end
    end
    if not targetBag then
        local maxBag = NUM_BAG_SLOTS or 4
        for bag = 0, maxBag do
            local num = GetBagNumSlots(bag)
            for slot = 1, num do
                local lnk = GetBagItemLink(bag, slot)
                if lnk and ((u.link and lnk == u.link) or (not u.link and SafeItemInfoInstant(lnk) == u.itemID)) then
                    targetBag, targetSlot = bag, slot
                    break
                end
            end
            if targetBag then break end
        end
    end

    if not targetBag or not targetSlot then
        ns.Print(string.format("|cffffaa44Kunde inte hitta %s i väskan – uppdaterar utrustningslistan.|r", u.name or "föremålet"))
        return false
    end

    local prevLink = nil
    if slotRec.slotID and GetInventoryItemLink then
        local okPrev, lnk = pcall(GetInventoryItemLink, "player", slotRec.slotID)
        if okPrev then prevLink = lnk end
    end

    local pending = {
        slotID = slotRec.slotID,
        label = slotRec.label,
        name = u.name,
        link = u.link,
        itemID = u.itemID,
        prevLink = prevLink,
        qualityColor = u.qualityColor,
        ilvlGain = u.ilvlGain,
        requestedAt = (GetTime and GetTime()) or 0,
    }
    -- Registrera före equip-anropet så även synkront triggat PLAYER_EQUIPMENT_CHANGED fångas upp!
    Gear._pendingEquip = Gear._pendingEquip or {}
    if slotRec.slotID then
        Gear._pendingEquip[slotRec.slotID] = pending
    end

    local attempted = false
    if ClearCursor then pcall(ClearCursor) end
    if pickupFn and EquipCursorItem then
        local okP = pcall(pickupFn, targetBag, targetSlot)
        if okP then
            attempted = pcall(EquipCursorItem, slotRec.slotID)
        end
        if ClearCursor then pcall(ClearCursor) end
    elseif EquipItemByName then
        attempted = pcall(EquipItemByName, u.link or u.itemID, slotRec.slotID)
    end

    if not attempted then
        if slotRec.slotID and Gear._pendingEquip[slotRec.slotID] == pending then
            Gear._pendingEquip[slotRec.slotID] = nil
        end
        ns.Print(string.format("|cffffaa44Kunde inte utrusta %s i %s.|r", u.name or "föremålet", slotRec.label or ""))
        return false
    end

    -- Om PLAYER_EQUIPMENT_CHANGED redan bekräftade synkront under equip-anropet -> klart!
    if slotRec.slotID and Gear._pendingEquip[slotRec.slotID] ~= pending then
        return true
    end

    -- Verifiera direkt mot GetInventoryItemLink ifall bytet slog igenom direkt
    if IsExpectedItemEquipped(slotRec.slotID, u.link, u.itemID, prevLink) then
        if slotRec.slotID then
            Gear._pendingEquip[slotRec.slotID] = nil
        end
        PrintEquippedConfirmation(pending)
        return true
    end

    -- Annars avvakta PLAYER_EQUIPMENT_CHANGED (server-svar eller Bind-on-Equip-dialog)
    if C_Timer and C_Timer.After and slotRec.slotID then
        local sid = slotRec.slotID
        C_Timer.After(EQUIP_VERIFY_DELAY, function()
            if Gear._pendingEquip[sid] ~= pending then return end
            if IsExpectedItemEquipped(sid, pending.link, pending.itemID, pending.prevLink) then
                Gear._pendingEquip[sid] = nil
                PrintEquippedConfirmation(pending)
            elseif not HasBindConfirmPopupVisible() then
                Gear._pendingEquip[sid] = nil
                ns.Print(string.format("|cffffaa44Kunde inte utrusta %s i %s|r (kräver bekräftelse eller kan inte användas i den platsen).",
                    pending.name or "föremålet", pending.label or ""))
            end
        end)
    end
    return false
end

-- ============================================================================
-- Full Gear Scan + Upgrade Matching + AH Shopping List
-- ============================================================================

function Gear.Scan()
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    local profile, classToken = GetPlayerClassProfile()
    local primaryArmor = profile.armorAt(playerLevel)
    local primaryArmorName = ARMOR_SUBCLASS_NAMES[primaryArmor] or "Armor"
    local moneyCopper = GetMoney and GetMoney() or 0

    -- Kolla om spelaren har ett 2H-vapen utrustat i Main Hand
    local mainHandLink = GetInventoryItemLink and GetInventoryItemLink("player", 16) or nil
    local hasTwoHand = false
    if mainHandLink then
        local _, _, _, mhEquipLoc = SafeItemInfoInstant(mainHandLink)
        if mhEquipLoc == "INVTYPE_2HWEAPON" then
            hasTwoHand = true
        end
    end

    local slots = {}
    local slotByKey = {}
    local ilvlSum, ilvlCount = 0, 0
    local weakCount, urgentCount = 0, 0

    for _, def in ipairs(SLOT_DEFS) do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", def.slotID) or nil
        local itemID, name, quality, ilvl, minLvl, subType, equipLoc, classID, subClassID = nil, nil, 0, 0, 0, "", "", 0, 0
        local statsStr, statsTable = "", {}

        if link then
            local iid, _, iSubType, eLoc, _, cID, scID = SafeItemInfoInstant(link)
            itemID = iid
            subType = iSubType or ""
            equipLoc = eLoc or ""
            classID = cID or 0
            subClassID = scID or 0

            local gName, _, gQual, gIlvl, gMinLvl, _, gSubType, gEquipLoc, gCls, gSubCls = SafeItemInfo(link)
            if gName then
                name = gName
                quality = gQual or 1
                ilvl = gIlvl or 0
                minLvl = gMinLvl or 0
                subType = gSubType or subType
                equipLoc = gEquipLoc or equipLoc
                classID = gCls or classID
                subClassID = gSubCls or subClassID
            else
                name = string.match(link, "%[(.-)%]") or ("Item #" .. tostring(itemID or 0))
                quality = 1
            end

            if GetDetailedItemLevelInfo then
                local okDet, detIlvl = pcall(GetDetailedItemLevelInfo, link)
                if okDet and type(detIlvl) == "number" and detIlvl > 0 then
                    ilvl = detIlvl
                end
            end
            statsStr, statsTable = FormatItemStats(link)
        end

        local effectiveMinLvl = def.minLvl
        if def.isRelic and profile.isRelicClass then
            effectiveMinLvl = 48
        end

        local notApplicable = false
        local naReason = nil
        if not link then
            if def.isOffhand and hasTwoHand then
                notApplicable = true
                naReason = "2H-vapen utrustat"
            elseif playerLevel < effectiveMinLvl then
                notApplicable = true
                naReason = "Från ~Lv " .. effectiveMinLvl .. "+"
            end
        end

        local wrongArmor = false
        if link and def.isArmor and classID == 4 and subClassID > 0 and subClassID < primaryArmor and playerLevel >= 12 then
            wrongArmor = true
        end

        -- Kvalitetsjusterad effektiv iLvl
        local effectiveIlvl = ilvl
        if link then
            if quality == 0 then
                effectiveIlvl = math.max(1, ilvl - 10)
            elseif quality == 1 then
                effectiveIlvl = math.max(1, ilvl - 6)
            elseif quality == 3 then
                effectiveIlvl = ilvl + 5
            elseif quality >= 4 then
                effectiveIlvl = ilvl + 10
            end
            if wrongArmor then
                effectiveIlvl = math.max(1, effectiveIlvl - 5)
            end
            if classID == 2 then
                effectiveIlvl = AdjustWeaponEffectiveIlvl(effectiveIlvl, equipLoc, statsTable, classToken)
            end
        end

        local targetIlvl = playerLevel
        local deficit = link and (targetIlvl - effectiveIlvl) or (notApplicable and 0 or targetIlvl)

        local urgency = 0
        local statusLabel = "OK"
        local statusColor = "44dd66"

        if notApplicable then
            urgency = -1
            statusLabel = naReason or "-"
            statusColor = "888888"
        elseif not link then
            urgency = 3
            statusLabel = "TOM!"
            statusColor = "ff4444"
            weakCount = weakCount + 1
            urgentCount = urgentCount + 1
        elseif (quality <= 1 and playerLevel >= 14) or deficit >= 9 then
            urgency = 2
            statusLabel = "BYT UT!"
            statusColor = "ff6644"
            weakCount = weakCount + 1
            urgentCount = urgentCount + 1
        elseif deficit >= 6 or wrongArmor then
            urgency = 1
            statusLabel = wrongArmor and "Fel typ" or "Svag"
            statusColor = "ffd166"
            weakCount = weakCount + 1
        elseif effectiveIlvl >= playerLevel + 3 then
            urgency = 0
            statusLabel = "Stark"
            statusColor = "4cc9f0"
        end

        if link and not notApplicable then
            ilvlSum = ilvlSum + ilvl
            ilvlCount = ilvlCount + 1
        end

        -- Bygg konkret AH-sökguide för denna slot
        local ahMinLvl = math.max(1, playerLevel - 5)
        local ahMaxLvl = playerLevel
        local ahCategory = def.isArmor and ("Armor -> " .. primaryArmorName .. " -> " .. def.ahSlot)
            or (def.isWeapon and "Weapon (2H el. 1H)" or ("Armor -> " .. def.ahSlot))
        local ahShort = def.isArmor and string.format("%s %d-%d", primaryArmorName, ahMinLvl, ahMaxLvl)
            or string.format("%s %d-%d", def.ahSlot, ahMinLvl, ahMaxLvl)
        local ahBudget = SuggestedAHBudget(playerLevel, def.isWeapon)
        local ahQuerySuffix = profile.suffixes[1] or "of the Bear"

        -- Bifoga ev. cachade live AH-fynd för denna slot (och läk ev. gamla "Item #123"-namn via QuestieDB/GetItemInfo!)
        local cachedAH = ns.charDB and ns.charDB.ahScanCache and ns.charDB.ahScanCache[def.key] or nil
        local ahDeals = (type(cachedAH) == "table" and type(cachedAH.deals) == "table") and cachedAH.deals or {}
        local ahScannedAt = (type(cachedAH) == "table" and tonumber(cachedAH.scannedAt)) or 0
        for _, dl in ipairs(ahDeals) do
            if dl.itemID and dl.itemID > 0 and (not dl.name or dl.name == "" or string.find(dl.name, "^Item #")) then
                local gName, gLink, gQual, gIlvl = SafeItemInfo(dl.itemID)
                if gName then
                    dl.name = gName
                    if gQual and gQual > 0 then dl.quality = gQual end
                    if gIlvl and gIlvl > 0 then dl.ilvl = gIlvl end
                    if gLink and (not dl.statsStr or dl.statsStr == "") then
                        dl.statsStr = select(1, FormatItemStats(gLink)) or ""
                    end
                else
                    local qm = DB.GetItemMeta and DB.GetItemMeta(dl.itemID) or nil
                    if qm and qm.name then
                        dl.name = qm.name
                        if (dl.ilvl or 0) == 0 and qm.ilvl > 0 then dl.ilvl = qm.ilvl end
                    end
                    if C_Item and C_Item.RequestLoadItemDataByID then
                        pcall(C_Item.RequestLoadItemDataByID, dl.itemID)
                    end
                end
            end
        end

        local rec = {
            slotID = def.slotID,
            key = def.key,
            label = def.label,
            ahSlot = def.ahSlot,
            invType = def.invType,
            invEnum = def.invEnum,
            primaryArmor = primaryArmor,
            isArmor = def.isArmor and true or false,
            isWeapon = def.isWeapon and true or false,
            isOffhand = def.isOffhand and true or false,
            equipLocs = def.equipLocs,
            hasItem = link ~= nil,
            notApplicable = notApplicable,
            naReason = naReason,
            itemID = itemID,
            name = name or (notApplicable and naReason or "Tom slot"),
            link = link,
            quality = quality,
            qualityColor = QUALITY_COLORS[quality] or "ffffff",
            ilvl = ilvl,
            minLvl = minLvl,
            effectiveIlvl = effectiveIlvl,
            targetIlvl = targetIlvl,
            deficit = deficit,
            subType = subType,
            equipLoc = equipLoc,
            wrongArmor = wrongArmor,
            statsStr = statsStr,
            stats = statsTable,
            urgency = urgency,
            statusLabel = statusLabel,
            statusColor = statusColor,
            ahCategory = ahCategory,
            ahShort = ahShort,
            ahMinLvl = ahMinLvl,
            ahMaxLvl = ahMaxLvl,
            ahBudget = ahBudget,
            ahQuerySuffix = ahQuerySuffix,
            ahSuffixHint = profile.suffixHint,
            ahDeals = ahDeals,
            ahScannedAt = ahScannedAt,
            bestAHDeal = ahDeals[1],
            questUpgrades = {},
        }

        slots[#slots + 1] = rec
        slotByKey[def.key] = rec
    end

    -- Matcha quest-belöningar från aktiva & tillgängliga quests mot spelarens slots!
    local rewardMap = Gear.EnsureRewardIndex()
    local candidateQuests = {}
    local seenQ = {}

    for _, aq in ipairs(Collector.activeList or {}) do
        if aq.questID and not seenQ[aq.questID] and not Collector.IsHiddenBySoloMode(aq) then
            seenQ[aq.questID] = true
            candidateQuests[#candidateQuests + 1] = {
                questID = aq.questID,
                name = aq.title,
                zone = aq.zone,
                level = aq.level,
                isActive = true,
                isComplete = aq.isComplete and true or false,
                isDungeon = aq.isDungeon and true or false,
                dungeonName = aq.dungeonName,
                isGroup = aq.isGroup and true or false,
                isElite = aq.isElite and true or false,
                mapID = aq.mapID,
                x = aq.x,
                y = aq.y,
                distYards = aq.distanceYards,
            }
        end
    end

    for _, rq in ipairs(Collector.recommendations or {}) do
        if rq.questID and not seenQ[rq.questID] and not rq.tooHighRequiredLevel and not Collector.IsHiddenBySoloMode(rq) then
            seenQ[rq.questID] = true
            candidateQuests[#candidateQuests + 1] = {
                questID = rq.questID,
                name = rq.name,
                zone = rq.zone,
                level = rq.level,
                isActive = rq.isActive and true or false,
                isComplete = rq.isComplete and true or false,
                isDungeon = rq.isDungeon and true or false,
                dungeonName = rq.dungeonName,
                isGroup = rq.isGroup and true or false,
                isElite = rq.isElite and true or false,
                mapID = rq.mapID,
                x = rq.x,
                y = rq.y,
                distYards = rq.distanceYards,
            }
        end
    end

    local allUpgrades = {}

    for _, cq in ipairs(candidateQuests) do
        local rewards = rewardMap[cq.questID]
        if rewards then
            for _, item in ipairs(rewards) do
                if IsItemUsableByPlayer(item, profile, playerLevel) then
                    -- Hitta vilka slots detta item passar i (för Ring/Trinket -> välj den svagaste av de två!)
                    local matchedSlots = {}
                    for _, sl in ipairs(slots) do
                        if not sl.notApplicable and sl.equipLocs[item.equipLoc] then
                            if not (sl.isOffhand and (item.equipLoc == "INVTYPE_WEAPON" or item.equipLoc == "INVTYPE_WEAPONOFFHAND") and not profile.canDualWield) then
                                matchedSlots[#matchedSlots + 1] = sl
                            end
                        end
                    end

                    -- Om 2 matchande slots (t.ex. Ring 1 + Ring 2), knyt bara till den svagaste
                    if #matchedSlots > 1 then
                        table.sort(matchedSlots, function(a, b)
                            if a.urgency ~= b.urgency then return a.urgency > b.urgency end
                            return (a.effectiveIlvl or 0) < (b.effectiveIlvl or 0)
                        end)
                        matchedSlots = { matchedSlots[1] }
                    end

                    for _, sl in ipairs(matchedSlots) do
                        -- Undvik att rekommendera lägre rustningstyp (t.ex. Cloth) till en Mail/Plate-slot om spelaren redan har rätt typ
                        local itemWrongArmor = sl.isArmor and item.classID == 4 and item.subClassID > 0 and item.subClassID < primaryArmor
                        if not (itemWrongArmor and not sl.wrongArmor and sl.hasItem) then
                            local effectiveRewardIlvl = item.ilvl
                            if itemWrongArmor then
                                effectiveRewardIlvl = effectiveRewardIlvl - 5
                            end
                            local rewStatsStr, rewStatsTbl = "", nil
                            local _, rewLink, rewQual = SafeItemInfo(item.itemID)
                            if rewQual == 3 then effectiveRewardIlvl = effectiveRewardIlvl + 5
                            elseif rewQual and rewQual >= 4 then effectiveRewardIlvl = effectiveRewardIlvl + 10 end
                            if rewLink then
                                rewStatsStr, rewStatsTbl = FormatItemStats(rewLink)
                                if item.classID == 2 then
                                    effectiveRewardIlvl = AdjustWeaponEffectiveIlvl(effectiveRewardIlvl, item.equipLoc, rewStatsTbl, classToken)
                                end
                            elseif C_Item and C_Item.RequestLoadItemDataByID then
                                pcall(C_Item.RequestLoadItemDataByID, item.itemID)
                            end
                            local gain = sl.hasItem and (effectiveRewardIlvl - sl.effectiveIlvl) or effectiveRewardIlvl
                            if (not sl.hasItem and item.ilvl >= math.max(10, playerLevel - 8)) or gain >= 2 then
                                local isSoloQuest = (not cq.isDungeon) and (not cq.isGroup) and (not cq.isElite)
                                local score = gain * 10
                                    + (cq.isActive and 40 or 0)
                                    + (isSoloQuest and 80 or -40)
                                    + (sl.urgency * 20)
                                    - ((cq.distYards and cq.distYards < 2000) and 0 or 10)

                                local up = {
                                    slotKey = sl.key,
                                    slotLabel = sl.label,
                                    questID = cq.questID,
                                    questName = cq.name,
                                    zone = cq.zone,
                                    questLevel = cq.level,
                                    isActive = cq.isActive,
                                    isComplete = cq.isComplete,
                                    isDungeon = cq.isDungeon,
                                    dungeonName = cq.dungeonName,
                                    isGroup = cq.isGroup,
                                    isElite = cq.isElite,
                                    isSolo = isSoloQuest,
                                    mapID = cq.mapID,
                                    x = cq.x,
                                    y = cq.y,
                                    distYards = cq.distYards,
                                    itemID = item.itemID,
                                    itemName = item.name,
                                    itemLevel = item.ilvl,
                                    itemStats = rewStatsStr,
                                    subType = item.subType,
                                    ilvlGain = gain,
                                    score = score,
                                }
                                sl.questUpgrades[#sl.questUpgrades + 1] = up
                                allUpgrades[#allUpgrades + 1] = up
                            end
                        end
                    end
                end
            end
        end
    end

    -- Sortera uppgraderingar per slot (behåll topp solo-quests först!) och bygg AH-inköpslista
    local ahList = {}
    for _, sl in ipairs(slots) do
        table.sort(sl.questUpgrades, function(a, b) return a.score > b.score end)
        local soloUps, groupUps = {}, {}
        for _, u in ipairs(sl.questUpgrades) do
            if u.isSolo then
                if #soloUps < 3 then soloUps[#soloUps + 1] = u end
            else
                if #groupUps < 2 then groupUps[#groupUps + 1] = u end
            end
        end
        sl.soloUpgrades = soloUps
        sl.groupUpgrades = groupUps
        sl.bestSoloUpgrade = soloUps[1]
        sl.bestUpgrade = soloUps[1] or groupUps[1]
        -- Kombinerad lista med solo först (max 4)
        local merged = {}
        for _, u in ipairs(soloUps) do merged[#merged + 1] = u end
        for _, u in ipairs(groupUps) do
            if #merged < 4 then merged[#merged + 1] = u end
        end
        sl.questUpgrades = merged

        if sl.urgency >= 1 and not sl.notApplicable then
            local hasSoloQuest = (#soloUps > 0)
            ahList[#ahList + 1] = {
                slotKey = sl.key,
                slotLabel = sl.label,
                currentName = sl.name,
                currentIlvl = sl.ilvl,
                urgency = sl.urgency,
                statusLabel = sl.statusLabel,
                ahCategory = sl.ahCategory,
                ahMinLvl = sl.ahMinLvl,
                ahMaxLvl = sl.ahMaxLvl,
                ahBudget = sl.ahBudget,
                ahQuerySuffix = sl.ahQuerySuffix,
                ahSuffixHint = sl.ahSuffixHint,
                hasSoloQuestUpgrade = hasSoloQuest,
                bestQuestName = sl.bestSoloUpgrade and sl.bestSoloUpgrade.questName or (sl.bestUpgrade and sl.bestUpgrade.questName or nil),
            }
        end
    end

    table.sort(ahList, function(a, b)
        if a.urgency ~= b.urgency then return a.urgency > b.urgency end
        if a.hasSoloQuestUpgrade ~= b.hasSoloQuestUpgrade then return not a.hasSoloQuestUpgrade end
        return (a.currentIlvl or 0) < (b.currentIlvl or 0)
    end)

    table.sort(allUpgrades, function(a, b) return a.score > b.score end)
    local topUp = {}
    for i = 1, math.min(15, #allUpgrades) do
        topUp[i] = allUpgrades[i]
    end

    -- Skanna spelarens bags (0..4) efter uppgraderingar som redan ligger i väskan!
    local bagUpgradeCount = ScanBagsForUpgrades(slots, profile, playerLevel, primaryArmor, classToken)

    Gear.slots = slots
    Gear.topQuestUpgrades = topUp
    Gear.ahShoppingList = ahList
    Gear.summary = {
        avgIlvl = (ilvlCount > 0) and (math.floor((ilvlSum / ilvlCount) * 10 + 0.5) / 10) or 0,
        weakCount = weakCount,
        urgentCount = urgentCount,
        bagUpgradeCount = bagUpgradeCount,
        moneyCopper = moneyCopper,
        primaryArmorName = ARMOR_SUBCLASS_SV[primaryArmor] or primaryArmorName,
        bestSuffixes = profile.suffixHint,
        statHint = profile.statHint,
        classToken = classToken,
    }
    return slots
end

-- ============================================================================
-- Live Auction House Skanner (stöder både Classic AH och modern C_AuctionHouse)
-- ============================================================================

function Gear.IsAHOpen()
    if Gear.isAHOpen then return true end
    if AuctionFrame and AuctionFrame:IsShown() then return true end
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then return true end
    return false
end

local function ResolveInventoryType(slotRec)
    if not slotRec then return nil end
    if slotRec.invEnum and Enum and Enum.InventoryType and Enum.InventoryType[slotRec.invEnum] then
        return Enum.InventoryType[slotRec.invEnum]
    end
    return slotRec.invType
end

local function NotifyUIRefresh()
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then
        ns.UI.RenderList()
    end
end

local function FinishAHScan(aborted)
    local st = Gear.ahScan
    st.active = false
    st.awaiting = false

    Gear.Scan()
    if Collector.WriteMCPSnapshot then
        Collector.WriteMCPSnapshot()
    end
    NotifyUIRefresh()

    if aborted then
        ns.Print("AH-skanning avbruten (Auction House stängdes).")
        return
    end

    if #st.resultsSummary > 0 then
        ns.Print(string.format("|cff44dd66AH-skanning klar!|r Hittade billiga uppgraderingar för %d slot(s):", #st.resultsSummary))
        for _, line in ipairs(st.resultsSummary) do
            ns.Print("  • " .. line)
        end
        ns.Print("Se alla detaljer i |cffffffff6. Utrustning|r (Shift+klick fyller i namnet direkt i AH!).")
    else
        ns.Print("|cffffd166AH-skanning klar:|r Hittade inga billiga uppgraderingar med Buyout på AH just nu för dina skannade slots.")
    end
end

local function SendNextAHQuery()
    local st = Gear.ahScan
    if not st.active then return end
    if not Gear.IsAHOpen() then
        FinishAHScan(true)
        return
    end

    local now = GetTime and GetTime() or 0
    if st.awaiting then
        if (now - (st.sentAt or 0)) < 5.5 then
            return
        end
        -- Timeout på denna slot -> gå vidare
        st.awaiting = false
        st.index = st.index + 1
    end

    local job = st.queue[st.index]
    if not job then
        FinishAHScan(false)
        return
    end

    local sl = job.primarySlot
    local invType = ResolveInventoryType(sl)
    local classID = sl.isWeapon and 2 or 4
    local subClassID = sl.isArmor and sl.primaryArmor or nil

    if st.mode == "modern" and C_AuctionHouse and C_AuctionHouse.SendBrowseQuery then
        if (now - (st.sentAt or 0)) < 0.7 then
            return
        end
        local filters = {}
        if Enum and Enum.AuctionHouseFilter then
            if Enum.AuctionHouseFilter.UsableOnly then filters[#filters + 1] = Enum.AuctionHouseFilter.UsableOnly end
            if Enum.AuctionHouseFilter.UncommonQuality then filters[#filters + 1] = Enum.AuctionHouseFilter.UncommonQuality end
            if Enum.AuctionHouseFilter.RareQuality then filters[#filters + 1] = Enum.AuctionHouseFilter.RareQuality end
        end
        local sorts = {}
        if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
            sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
        end
        local classFilters = {}
        if invType then
            classFilters[1] = { classID = classID, subClassID = subClassID, inventoryType = invType }
        elseif classID then
            classFilters[1] = { classID = classID, subClassID = subClassID }
        end

        st.awaiting = true
        st.sentAt = now
        NotifyUIRefresh()
        pcall(C_AuctionHouse.SendBrowseQuery, {
            searchString = "",
            sorts = sorts,
            filters = filters,
            minLevel = sl.ahMinLvl or 1,
            maxLevel = sl.ahMaxLvl or 60,
            itemClassFilters = classFilters,
        })
        return
    end

    -- Classic AH API
    if QueryAuctionItems then
        local canQuery = true
        if CanSendAuctionQuery then
            local okC, cq = pcall(CanSendAuctionQuery)
            if okC then canQuery = cq and true or false end
        end
        if not canQuery then
            return
        end

        -- Sortera billigast Buyout först om möjligt
        if SortAuctionSetSort then
            pcall(SortAuctionSetSort, "list", "buyout", false)
        end

        local filterData = nil
        if invType then
            filterData = { { classID = classID, subClassID = subClassID, inventoryType = invType } }
        else
            filterData = { { classID = classID, subClassID = subClassID } }
        end

        st.awaiting = true
        st.sentAt = now
        NotifyUIRefresh()
        local okQ = pcall(QueryAuctionItems, "", sl.ahMinLvl or 1, sl.ahMaxLvl or 60, 0, true, 2, false, false, filterData)
        if not okQ then
            -- Fallback utan filterData om äldre klient
            pcall(QueryAuctionItems, sl.ahQuerySuffix or "", sl.ahMinLvl or 1, sl.ahMaxLvl or 60, 0, true, 2, false, false)
        end
    else
        FinishAHScan(true)
    end
end

local function ScheduleAHPump()
    if not Gear.ahScan.active then return end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.35, function()
            if Gear.ahScan.active then
                SendNextAHQuery()
                if Gear.ahScan.active then
                    ScheduleAHPump()
                end
            end
        end)
    end
end

local function EvaluateCandidateStats(cand, profile)
    return EvaluateItemStatsForClass(cand.name, cand.statsTable, profile)
end

local function CollectAndStoreDeals(job, rawCandidates)
    local sl = job.primarySlot
    local profile, classToken = GetPlayerClassProfile()
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    local valid = {}
    local seenByName = {}
    local filteredBadStats = 0

    for _, cand in ipairs(rawCandidates) do
        local buyout = tonumber(cand.buyoutCopper) or 0
        if buyout > 0 and (cand.quality or 0) >= 2 then
            local equipLoc = cand.equipLoc or ""
            local matchesSlot = (equipLoc ~= "" and sl.equipLocs and sl.equipLocs[equipLoc]) and true or false
            if matchesSlot and (sl.isOffhand and (equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONOFFHAND") and not profile.canDualWield) then
                matchesSlot = false
            end
            if matchesSlot then
                local usable = IsItemUsableByPlayer({
                    classID = cand.classID,
                    subClassID = cand.subClassID,
                    equipLoc = equipLoc,
                    reqLvl = cand.minLvl or 0,
                }, profile, playerLevel)
                -- För rustnings-slots: kräv rätt primär rustningstyp (t.ex. Mail för Lv 30 Paladin)
                local armorOk = usable
                if armorOk and sl.isArmor and cand.classID == 4 and cand.subClassID and cand.subClassID > 0 and cand.subClassID < (sl.primaryArmor or 1) then
                    armorOk = false
                end
                if armorOk then
                    local effIlvl = cand.ilvl or 0
                    if cand.quality == 3 then effIlvl = effIlvl + 5
                    elseif cand.quality >= 4 then effIlvl = effIlvl + 10 end
                    if cand.classID == 2 then
                        effIlvl = AdjustWeaponEffectiveIlvl(effIlvl, equipLoc, cand.statsTable, classToken)
                    end

                    local isUpgrade = (not sl.hasItem)
                        or sl.wrongArmor
                        or (sl.quality <= 1)
                        or (effIlvl >= (sl.effectiveIlvl or 0) + 1)
                    if isUpgrade then
                        local statsOk, isGoodMatch = EvaluateCandidateStats(cand, profile)
                        if not statsOk then
                            filteredBadStats = filteredBadStats + 1
                        else
                            cand.isGoodMatch = isGoodMatch
                            local key = string.lower(cand.name or "")
                            local prev = seenByName[key]
                            if not prev or buyout < prev.buyoutCopper then
                                seenByName[key] = cand
                            end
                        end
                    end
                end
            end
        end
    end

    for _, c in pairs(seenByName) do
        valid[#valid + 1] = c
    end
    table.sort(valid, function(a, b)
        -- Prioritera träffar med bekräftat bra stats för klassen, därefter billigast Buyout!
        local ga, gb = a.isGoodMatch and 1 or 0, b.isGoodMatch and 1 or 0
        if ga ~= gb then
            return ga > gb
        end
        if a.buyoutCopper ~= b.buyoutCopper then
            return a.buyoutCopper < b.buyoutCopper
        end
        return (a.ilvl or 0) > (b.ilvl or 0)
    end)

    local top3 = {}
    for i = 1, math.min(3, #valid) do
        top3[i] = valid[i]
    end

    if ns.charDB then
        ns.charDB.ahScanCache = ns.charDB.ahScanCache or {}
        local nowUnix = time and time() or 0
        for _, targetKey in ipairs(job.slotKeys) do
            ns.charDB.ahScanCache[targetKey] = {
                scannedAt = nowUnix,
                deals = top3,
                filteredBadStats = filteredBadStats,
            }
        end
    end

    if top3[1] then
        local best = top3[1]
        local statPart = (best.statsStr and best.statsStr ~= "") and (" (" .. best.statsStr .. ")") or ""
        local skipNote = (filteredBadStats > 0) and string.format(" |cffaaaaaa(%d fel-stat bortfiltrerade)|r", filteredBadStats) or ""
        Gear.ahScan.resultsSummary[#Gear.ahScan.resultsSummary + 1] = string.format(
            "|cff88aacc%s:|r |cff%s%s|r iLvl %d%s – |cff44dd66%s|r%s",
            sl.label or "", QUALITY_COLORS[best.quality or 2] or "1eff00",
            best.name or "", best.ilvl or 0, statPart, Gear.FormatMoney(best.buyoutCopper), skipNote
        )
    end
end

function Gear.OnAHResultsUpdate(eventType)
    local st = Gear.ahScan
    if not st.active or not st.awaiting then return end
    local job = st.queue[st.index]
    if not job then return end

    local candidates = {}

    if eventType == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" and C_AuctionHouse and C_AuctionHouse.GetBrowseResults then
        if C_AuctionHouse.HasFullBrowseResults then
            local okFull, isFull = pcall(C_AuctionHouse.HasFullBrowseResults)
            local now = GetTime and GetTime() or 0
            if okFull and not isFull and (now - (st.sentAt or 0)) < 2.5 then
                return
            end
        end
        local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
        if ok and type(results) == "table" then
            for _, res in ipairs(results) do
                local iid = res.itemKey and res.itemKey.itemID or nil
                local buyout = tonumber(res.minPrice) or 0
                if iid and buyout > 0 then
                    local _, _, iSubType, eLoc, _, cID, scID = SafeItemInfoInstant(iid)
                    local iName, iLink, qual, ilvl, minLvl = nil, nil, nil, nil, nil
                    -- 1. Hämta namn/kvalitet från C_AuctionHouse.GetItemKeyInfo FÖRST så random suffixes ("of the Bear"/"of the Owl") bevaras!
                    if C_AuctionHouse.GetItemKeyInfo and res.itemKey then
                        local okK, kInfo = pcall(C_AuctionHouse.GetItemKeyInfo, res.itemKey)
                        if okK and type(kInfo) == "table" then
                            if kInfo.itemName and kInfo.itemName ~= "" then
                                iName = kInfo.itemName
                            end
                            if kInfo.quality then
                                qual = kInfo.quality
                            end
                        end
                    end
                    local gName, gLink, gQual, gIlvl, gMinLvl = SafeItemInfo(iid)
                    if not iName or iName == "" then iName = gName end
                    iLink = gLink
                    qual = qual or gQual
                    ilvl = gIlvl
                    minLvl = gMinLvl
                    -- 2. Synkron fallback via QuestieDB (ger alltid riktigt namn + iLvl direkt!)
                    local qMeta = DB.GetItemMeta and DB.GetItemMeta(iid) or nil
                    if (not iName or iName == "") and qMeta and qMeta.name then
                        iName = qMeta.name
                    end
                    if (not ilvl or ilvl == 0) then
                        ilvl = (res.itemKey and res.itemKey.itemLevel) or (qMeta and qMeta.ilvl) or 0
                    end
                    if (not minLvl or minLvl == 0) and qMeta and qMeta.reqLvl then
                        minLvl = qMeta.reqLvl
                    end
                    if not iLink and C_Item and C_Item.RequestLoadItemDataByID then
                        pcall(C_Item.RequestLoadItemDataByID, iid)
                    end
                    local statsStr, statsTable = "", nil
                    if iLink then
                        statsStr, statsTable = FormatItemStats(iLink)
                    end
                    candidates[#candidates + 1] = {
                        itemID = iid,
                        name = iName or ("Item #" .. iid),
                        link = iLink,
                        quality = qual or 2,
                        ilvl = ilvl or 0,
                        minLvl = minLvl or 0,
                        classID = cID or (qMeta and qMeta.classID) or 0,
                        subClassID = scID or (qMeta and qMeta.subClassID) or 0,
                        equipLoc = eLoc or "",
                        buyoutCopper = buyout,
                        statsStr = statsStr,
                        statsTable = statsTable,
                    }
                end
            end
        end
    elseif eventType == "AUCTION_ITEM_LIST_UPDATE" and GetNumAuctionItems and GetAuctionItemInfo then
        local okNum, numBatch = pcall(GetNumAuctionItems, "list")
        numBatch = (okNum and tonumber(numBatch)) or 0
        for i = 1, numBatch do
            local okI, name, _, count, quality, canUse, level, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = pcall(GetAuctionItemInfo, "list", i)
            if okI and name and (buyoutPrice or 0) > 0 and (canUse ~= false) then
                local link = GetAuctionItemLink and GetAuctionItemLink("list", i) or nil
                local ref = link or itemId
                if ref then
                    local iid, _, _, eLoc, _, cID, scID = SafeItemInfoInstant(ref)
                    local resolvedID = iid or itemId
                    local _, _, gQual, ilvl, minLvl = SafeItemInfo(ref)
                    if link and GetDetailedItemLevelInfo then
                        local okD, dIlvl = pcall(GetDetailedItemLevelInfo, link)
                        if okD and type(dIlvl) == "number" and dIlvl > 0 then ilvl = dIlvl end
                    end
                    local qMeta = (resolvedID and DB.GetItemMeta) and DB.GetItemMeta(resolvedID) or nil
                    if (not ilvl or ilvl == 0) and qMeta and qMeta.ilvl and qMeta.ilvl > 0 then
                        ilvl = qMeta.ilvl
                    end
                    if not minLvl or minLvl == 0 then
                        minLvl = (level and level > 0 and level) or (qMeta and qMeta.reqLvl) or 0
                    end
                    if (not ilvl or ilvl == 0) and resolvedID and C_Item and C_Item.RequestLoadItemDataByID then
                        pcall(C_Item.RequestLoadItemDataByID, resolvedID)
                    end
                    local statsStr, statsTable = "", nil
                    if link then
                        statsStr, statsTable = FormatItemStats(link)
                    end
                    local unitBuyout = (count and count > 1) and math.floor(buyoutPrice / count) or buyoutPrice
                    candidates[#candidates + 1] = {
                        itemID = resolvedID or 0,
                        name = name,
                        link = link,
                        quality = quality or gQual or 2,
                        ilvl = ilvl or 0,
                        minLvl = minLvl or 0,
                        classID = cID or (qMeta and qMeta.classID) or 0,
                        subClassID = scID or (qMeta and qMeta.subClassID) or 0,
                        equipLoc = eLoc or "",
                        buyoutCopper = unitBuyout,
                        statsStr = statsStr,
                        statsTable = statsTable,
                    }
                end
            end
        end
    end

    CollectAndStoreDeals(job, candidates)
    st.awaiting = false
    st.index = st.index + 1
    NotifyUIRefresh()
    SendNextAHQuery()
end

function Gear.StartAHScan()
    if Gear.ahScan.active then
        ns.Print("AH-skanning pågår redan...")
        return false
    end
    if ns.Professions and ns.Professions.ahScan and ns.Professions.ahScan.active then
        ns.Print("Vänta tills yrkes-skanningen på AH är klar först.")
        return false
    end
    if not Gear.IsAHOpen() then
        ns.Print("|cffffd166Öppna Auction House först|r (t.ex. i Ironforge eller Stormwind) och klicka sen på |cffffffffSkanna AH|r!")
        return false
    end

    Gear.Scan()
    local queue = {}
    local seenAhSlot = {}

    -- 1. Prioritera alla svaga/tomma slots (urgency >= 1)
    local sortedSlots = {}
    for _, sl in ipairs(Gear.slots or {}) do
        if not sl.notApplicable and (sl.invType or sl.isWeapon) then
            sortedSlots[#sortedSlots + 1] = sl
        end
    end
    table.sort(sortedSlots, function(a, b)
        if a.urgency ~= b.urgency then return a.urgency > b.urgency end
        return (a.deficit or 0) > (b.deficit or 0)
    end)

    for _, sl in ipairs(sortedSlots) do
        if sl.urgency >= 1 then
            local bucket = seenAhSlot[sl.ahSlot]
            if bucket then
                bucket.slotKeys[#bucket.slotKeys + 1] = sl.key
            else
                local job = { primarySlot = sl, slotKeys = { sl.key } }
                seenAhSlot[sl.ahSlot] = job
                queue[#queue + 1] = job
            end
        end
    end

    -- Om inga slots är markerade som svaga -> skanna de 3 lägsta iLvl-slotsen ändå!
    if #queue == 0 then
        for i = 1, math.min(3, #sortedSlots) do
            local sl = sortedSlots[i]
            queue[#queue + 1] = { primarySlot = sl, slotKeys = { sl.key } }
        end
    end

    local mode = (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and AuctionHouseFrame and AuctionHouseFrame:IsShown())
        and "modern" or "classic"

    Gear.ahScan = {
        active = true,
        mode = mode,
        queue = queue,
        index = 1,
        awaiting = false,
        sentAt = 0,
        resultsSummary = {},
    }

    ns.Print(string.format("|cff4cc9f0Skannar Auction House|r efter billiga uppgraderingar för |cffffffff%d slot(s)|r...", #queue))
    NotifyUIRefresh()
    SendNextAHQuery()
    ScheduleAHPump()
    return true
end

-- ============================================================================
-- Auction House Snabbsökning / Kopierbar guide
-- ============================================================================

function Gear.OnItemInfoReceived(itemID, success)
    if not success or not itemID then return false end
    if Gear._pendingLootItems and Gear._pendingLootItems[itemID] then
        local lnk = Gear._pendingLootItems[itemID]
        Gear._pendingLootItems[itemID] = nil
        Gear.EvaluateLootItem(itemID, type(lnk) == "string" and lnk or nil)
    end
    if not ns.charDB or type(ns.charDB.ahScanCache) ~= "table" then return false end
    local updated = false
    for _, entry in pairs(ns.charDB.ahScanCache) do
        if type(entry) == "table" and type(entry.deals) == "table" then
            for _, dl in ipairs(entry.deals) do
                if dl.itemID == itemID then
                    local gName, gLink, gQual, gIlvl = SafeItemInfo(itemID)
                    if gName and gName ~= "" then
                        if not dl.name or dl.name == "" or string.find(dl.name, "^Item #") then
                            dl.name = gName
                        end
                        if gQual and gQual > 0 then dl.quality = gQual end
                        if gIlvl and gIlvl > 0 then dl.ilvl = gIlvl end
                        if gLink then
                            dl.statsStr = select(1, FormatItemStats(gLink)) or dl.statsStr or ""
                        end
                        updated = true
                    end
                end
            end
        end
    end
    return updated
end

-- ============================================================================
-- Loot-Alert: BoE Gear, Uppgraderingar & Sällsynta Recept
-- ============================================================================

Gear._pendingLootItems = {}
Gear._recentLootAlerted = {}

function Gear.EvaluateLootItem(itemID, itemLink)
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.lootAlert == false then
        return
    end
    local ref = (type(itemLink) == "string" and itemLink ~= "") and itemLink or itemID
    if not ref then return end
    local name, link, quality, ilvl, reqLvl, itemType, subType, equipLoc, classID, subClassID, sellPrice, bindType = SafeItemInfo(ref)
    if not name or not link then
        if itemID and C_Item and C_Item.RequestLoadItemDataByID then
            Gear._pendingLootItems[itemID] = (type(itemLink) == "string" and itemLink ~= "") and itemLink or true
            pcall(C_Item.RequestLoadItemDataByID, itemID)
        end
        return
    end

    local now = GetTime and GetTime() or 0
    local dedupKey = tostring(itemID)
    if (now - (Gear._recentLootAlerted[dedupKey] or 0)) < 5 then
        return
    end

    -- 1. Recept / Plans / Schematics (classID == 9)
    if classID == 9 and (quality or 0) >= 2 then
        Gear._recentLootAlerted[dedupKey] = now
        ns.Print(string.format("|cffffd166[Loot: Recept!]|r %s – kolla AH innan du säljer till vendor!", link))
        return
    end

    -- 2. BoE-rustning/vapen (bindType == 2 eller Enum.ItemBind.OnEquip) av Grön+ (quality >= 2)
    local isBoE = (bindType == 2) or (Enum and Enum.ItemBind and Enum.ItemBind.OnEquip and bindType == Enum.ItemBind.OnEquip)
    if (quality or 0) >= 2 and isBoE and equipLoc and equipLoc ~= "" then
        Gear._recentLootAlerted[dedupKey] = now
        -- Kolla om den är en direkt uppgradering för någon av våra slots!
        local matchedUpgradeSlot = nil
        local bestGain = 0
        local profile, classToken = GetPlayerClassProfile()
        local playerLevel = UnitLevel and UnitLevel("player") or 1
        local eff = ilvl or 0
        if quality == 3 then eff = eff + 5 elseif quality >= 4 then eff = eff + 10 end
        local _, lootStats = FormatItemStats(link)
        if classID == 2 then
            eff = AdjustWeaponEffectiveIlvl(eff, equipLoc, lootStats, classToken)
        end

        local itemStub = {
            classID = classID,
            subClassID = subClassID,
            equipLoc = equipLoc,
            reqLvl = reqLvl or 0,
        }
        if IsItemUsableByPlayer(itemStub, profile, playerLevel) then
            local statsOk = EvaluateItemStatsForClass(name, lootStats, profile)
            for _, sl in ipairs(Gear.slots or {}) do
                if not sl.notApplicable and sl.equipLocs and sl.equipLocs[equipLoc] then
                    if not (sl.isOffhand and (equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONOFFHAND") and not profile.canDualWield) then
                        local armorOk = true
                        if sl.isArmor and classID == 4 and subClassID and subClassID > 0 and subClassID < (sl.primaryArmor or 1) then
                            armorOk = false
                        end
                        if armorOk and statsOk then
                            local gain = eff - (sl.effectiveIlvl or 0)
                            if (not sl.hasItem or sl.wrongArmor or gain >= 2) and gain > bestGain then
                                bestGain = gain
                                matchedUpgradeSlot = sl
                            end
                        end
                    end
                end
            end
        end

        if matchedUpgradeSlot then
            ns.Print(string.format(
                "|cff44dd66[Loot: UPPGRADERING!]|r %s till |cffffffff%s|r (+%d iLvl) – öppna |cffffffff/fqxp gear|r för 1-klick!",
                link, matchedUpgradeSlot.label or "", bestGain
            ))
        elseif quality >= 3 or (ilvl or 0) >= 25 then
            local vTxt = (sellPrice and sellPrice > 0) and (" |cffaaaaaa(Vendor " .. Gear.FormatMoney(sellPrice) .. ")|r") or ""
            ns.Print(string.format(
                "|cffffd166[Loot: BoE till AH!]|r %s (iLvl %d)%s – kolla AH innan du säljer till vendor!",
                link, ilvl or 0, vTxt
            ))
        end
    end
end

function Gear.HandleLootMessage(msg)
    if msg == nil or (issecretvalue and issecretvalue(msg)) or type(msg) ~= "string" then return end
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.lootAlert == false then
        return
    end
    -- Bara egen loot ("You receive loot:" / aldrig annans "Player receives loot:")
    local isSelf = string.find(msg, "^You receive loot:") or string.find(msg, "^You create:")
    if not isSelf then return end

    local itemLink = string.match(msg, "(|c%x+|Hitem:.-|h%[.-%]|h|r)") or string.match(msg, "(|Hitem:.-|h%[.-%]|h)")
    if not itemLink then return end
    local itemID = tonumber(string.match(itemLink, "item:(%d+)"))
    if itemID then
        Gear.EvaluateLootItem(itemID, itemLink)
    end
end

function Gear.TriggerAHSearch(slotRec)
    if not slotRec then return end
    local bestDeal = slotRec.bestAHDeal
    local dealName = bestDeal and bestDeal.name or nil
    if bestDeal and bestDeal.itemID and (not dealName or dealName == "" or string.find(dealName, "^Item #")) then
        local gName = SafeItemInfo(bestDeal.itemID)
        local qm = (not gName and DB.GetItemMeta) and DB.GetItemMeta(bestDeal.itemID) or nil
        dealName = gName or (qm and qm.name) or nil
        if dealName then
            bestDeal.name = dealName
        end
    end
    local hasRealDealName = (dealName ~= nil and dealName ~= "" and not string.find(dealName, "^Item #"))
    local searchText = hasRealDealName and dealName or (slotRec.ahQuerySuffix or "")

    -- Classic Auction House (AuctionFrame)
    if AuctionFrame and AuctionFrame:IsShown() then
        if BrowseName and BrowseName.SetText then
            BrowseName:SetText(searchText)
        end
        if BrowseMinLevel and BrowseMinLevel.SetText then
            BrowseMinLevel:SetText(hasRealDealName and "" or tostring(slotRec.ahMinLvl or 1))
        end
        if BrowseMaxLevel and BrowseMaxLevel.SetText then
            BrowseMaxLevel:SetText(hasRealDealName and "" or tostring(slotRec.ahMaxLvl or 60))
        end
        if hasRealDealName and bestDeal then
            ns.Print(string.format(
                "|cff44dd66AH ifyllt för %s:|r '|cffffffff%s|r' (senast sedd för |cff44dd66%s|r Buyout) – klicka Search på AH!",
                slotRec.label or "", dealName, Gear.FormatMoney(bestDeal.buyoutCopper)
            ))
        else
            ns.Print(string.format(
                "|cff44dd66AH ifyllt för %s:|r Söktext '|cffffffff%s|r' (Lv %d-%d). Välj kategori |cffffd166%s|r + Grön (Uncommon) (%s)!",
                slotRec.label or "", searchText, slotRec.ahMinLvl or 1, slotRec.ahMaxLvl or 60,
                slotRec.ahCategory or "", slotRec.ahBudget or ""
            ))
        end
        return
    end

    -- Modern Auction House (AuctionHouseFrame) -> fyll i sökrutan OCH kör sökningen direkt!
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        if AuctionHouseFrame.SearchBar and AuctionHouseFrame.SearchBar.SearchBox and AuctionHouseFrame.SearchBar.SearchBox.SetText then
            AuctionHouseFrame.SearchBar.SearchBox:SetText(searchText)
        end
        if C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and hasRealDealName then
            local sorts = {}
            if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
                sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
            end
            pcall(C_AuctionHouse.SendBrowseQuery, {
                searchString = searchText,
                sorts = sorts,
                filters = {},
            })
            ns.Print(string.format(
                "|cff44dd66Söker direkt på AH efter %s:|r '|cffffffff%s|r' (från |cff44dd66%s|r Buyout)!",
                slotRec.label or "", searchText, Gear.FormatMoney(bestDeal and bestDeal.buyoutCopper or 0)
            ))
        else
            ns.Print(string.format(
                "|cff44dd66AH-sök ifylld för %s:|r '|cffffffff%s|r' | Kategori: |cffffd166%s|r | Lv %d-%d | Budget: %s",
                slotRec.label or "", searchText, slotRec.ahCategory or "",
                slotRec.ahMinLvl or 1, slotRec.ahMaxLvl or 60, slotRec.ahBudget or ""
            ))
        end
        return
    end

    -- AH ej öppet -> skriv ut tydlig inköpsguide i chatten
    if hasRealDealName and bestDeal then
        ns.Print(string.format(
            "|cffffd166Senaste AH-fynd för %s:|r |cffffffff%s|r (iLvl %d%s) – |cff44dd66%s|r Buyout!",
            slotRec.label or "", dealName, bestDeal.ilvl or 0,
            (bestDeal.statsStr and bestDeal.statsStr ~= "") and (", " .. bestDeal.statsStr) or "",
            Gear.FormatMoney(bestDeal.buyoutCopper)
        ))
    else
        ns.Print(string.format(
            "|cffffd166AH-tips för %s (%s):|r Kategori |cffffffff%s|r | Lv |cffffffff%d-%d|r | Sök suffix: |cff4cc9f0%s|r | Budget: |cff44dd66%s|r",
            slotRec.label or "", slotRec.statusLabel or "",
            slotRec.ahCategory or "", slotRec.ahMinLvl or 1, slotRec.ahMaxLvl or 60,
            slotRec.ahSuffixHint or searchText, slotRec.ahBudget or ""
        ))
    end
end

-- ============================================================================
-- Gear-Set Manager (Retribution 2H / Tank 1H+Sköld / Healer Int+Spirit)
-- ============================================================================

Gear.ROLE_SETS = {
    RET  = { key = "RET",  label = "Retribution (2H DPS)",    short = "Ret (2H)",      color = "f48cba" },
    TANK = { key = "TANK", label = "Tank (1H + Sköld)",       short = "Tank (Sköld)",  color = "4cc9f0" },
    HEAL = { key = "HEAL", label = "Healer (Holy / Int)",     short = "Healer (Int)",  color = "44dd66" },
}

local EQUIP_SLOT_ORDER = { 16, 17, 18, 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14 }

-- Normaliserar item-länk till level-oberoende identitet (itemID + enchant + gems + suffixID),
-- så level-up aldrig bryter matchning medan random-suffix ("of the Bear" vs "of the Owl") hålls isär!
local function GetItemIdentityKey(link, fallbackItemID)
    if type(link) == "string" and link ~= "" then
        -- Endast itemID + suffixID (6:e fältet efter ID) -> enchants/gems/level påverkar aldrig identiteten
        local iid, suffix = string.match(link, "item:(%d+):%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:(%-?%d*)")
        if iid then
            if suffix == nil or suffix == "" then suffix = "0" end
            return "item:" .. iid .. ":" .. suffix
        end
        local idFromLink = string.match(link, "item:(%d+)")
        if idFromLink then return "item:" .. idFromLink end
    end
    if fallbackItemID then
        return "item:" .. tostring(fallbackItemID)
    end
    return nil
end

local function GetPairedAltSlot(slotID)
    if slotID == 11 then return 12
    elseif slotID == 12 then return 11
    elseif slotID == 13 then return 14
    elseif slotID == 14 then return 13
    end
    return nil
end

local function SavedEntryMatchesLink(it, curLink)
    if not it or not curLink then return false end
    local savedKey = GetItemIdentityKey(it.link, it.itemID)
    local curKey = GetItemIdentityKey(curLink)
    if it.link and string.find(savedKey or "", "^item:%d+:") then
        return curKey == savedKey
    end
    local curID = SafeItemInfoInstant(curLink)
    return curID ~= nil and curID == it.itemID
end

function Gear.GetEquipmentSetSummary(roleKey)
    roleKey = string.upper(tostring(roleKey or "RET"))
    local meta = Gear.ROLE_SETS[roleKey] or Gear.ROLE_SETS.RET
    local saved = ns.charDB and ns.charDB.gearSets and ns.charDB.gearSets[roleKey] or nil
    if not saved or type(saved.items) ~= "table" or (saved.count or 0) == 0 then
        return {
            key = roleKey,
            label = meta.label,
            short = meta.short,
            color = meta.color,
            exists = false,
            count = 0,
            equippedMatch = 0,
            missingFromBags = 0,
            weaponSummary = "Ej sparat ännu (Shift+klicka för att spara nuvarande gear)",
        }
    end

    -- Räkna hur många sparade delar som sitter på nu resp. finns i bags
    local bagCountsByKey = {}
    local bagCountsByID = {}
    local maxBag = NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local num = GetBagNumSlots(bag)
        for slot = 1, num do
            local lnk = GetBagItemLink(bag, slot)
            if lnk then
                local k = GetItemIdentityKey(lnk)
                if k then bagCountsByKey[k] = (bagCountsByKey[k] or 0) + 1 end
                local iid = SafeItemInfoInstant(lnk)
                if iid then bagCountsByID[iid] = (bagCountsByID[iid] or 0) + 1 end
            end
        end
    end

    local equippedMatch = 0
    local missing = 0
    local total = 0
    local slotSatisfied = {}
    local invConsumed = {}

    -- Pass 1: Exakt slot-matchning
    for _, slotID in ipairs(EQUIP_SLOT_ORDER) do
        local it = saved.items[slotID]
        if type(it) == "table" and it.itemID then
            total = total + 1
            local curLink = GetInventoryItemLink and GetInventoryItemLink("player", slotID) or nil
            if curLink and SavedEntryMatchesLink(it, curLink) then
                equippedMatch = equippedMatch + 1
                slotSatisfied[slotID] = true
                invConsumed[slotID] = true
            end
        end
    end

    -- Pass 2: Kors-slot (Ring 1<->2, Trinket 1<->2) eller i väskan
    for _, slotID in ipairs(EQUIP_SLOT_ORDER) do
        local it = saved.items[slotID]
        if type(it) == "table" and it.itemID and not slotSatisfied[slotID] then
            local altSlot = GetPairedAltSlot(slotID)
            local altLink = (altSlot and not invConsumed[altSlot] and GetInventoryItemLink) and GetInventoryItemLink("player", altSlot) or nil
            if altLink and SavedEntryMatchesLink(it, altLink) then
                equippedMatch = equippedMatch + 1
                invConsumed[altSlot] = true
            else
                local savedKey = GetItemIdentityKey(it.link, it.itemID)
                local hasFullKey = (it.link ~= nil and string.find(savedKey or "", "^item:%d+:") ~= nil)
                if savedKey and (bagCountsByKey[savedKey] or 0) > 0 then
                    bagCountsByKey[savedKey] = bagCountsByKey[savedKey] - 1
                    bagCountsByID[it.itemID] = math.max(0, (bagCountsByID[it.itemID] or 1) - 1)
                elseif not hasFullKey and (bagCountsByID[it.itemID] or 0) > 0 then
                    bagCountsByID[it.itemID] = bagCountsByID[it.itemID] - 1
                else
                    missing = missing + 1
                end
            end
        end
    end

    local mh = saved.items[16] and saved.items[16].name or nil
    local oh = saved.items[17] and saved.items[17].name or nil
    local wepTxt = mh and (oh and (mh .. " + " .. oh) or mh) or string.format("%d delar", total)

    return {
        key = roleKey,
        label = meta.label,
        short = meta.short,
        color = meta.color,
        exists = true,
        savedAt = saved.savedAt or 0,
        count = total,
        equippedMatch = equippedMatch,
        isFullyEquipped = (total > 0 and equippedMatch == total),
        missingFromBags = missing,
        weaponSummary = wepTxt,
    }
end

function Gear.SaveEquipmentSet(roleKey)
    if not ns.charDB then return false end
    roleKey = string.upper(tostring(roleKey or "RET"))
    local meta = Gear.ROLE_SETS[roleKey]
    if not meta then return false end

    ns.charDB.gearSets = ns.charDB.gearSets or {}
    local items = {}
    local count = 0

    for _, slotID in ipairs(EQUIP_SLOT_ORDER) do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slotID) or nil
        if link then
            local iid = SafeItemInfoInstant(link)
            local nm = SafeItemInfo(link) or string.match(link, "%[(.-)%]") or ("Item #" .. tostring(iid or 0))
            if iid and iid > 0 then
                items[slotID] = {
                    itemID = iid,
                    name = nm,
                    link = link,
                }
                count = count + 1
            end
        end
    end

    if count == 0 then
        ns.Print("Hittade ingen utrustad gear att spara.")
        return false
    end

    ns.charDB.gearSets[roleKey] = {
        savedAt = time and time() or 0,
        count = count,
        items = items,
    }

    local mh = items[16] and items[16].name or "-"
    local oh = items[17] and (" + " .. items[17].name) or ""
    ns.Print(string.format("|cff44dd66Gear-set sparat:|r |cff%s[%s]|r (%d delar, %s%s)!",
        meta.color, meta.label, count, mh, oh))
    if Collector.WriteMCPSnapshot then
        Collector.WriteMCPSnapshot()
    end
    return true
end

function Gear.EquipEquipmentSet(roleKey, alsoSwitchRole)
    roleKey = string.upper(tostring(roleKey or "RET"))
    local meta = Gear.ROLE_SETS[roleKey] or Gear.ROLE_SETS.RET
    local saved = ns.charDB and ns.charDB.gearSets and ns.charDB.gearSets[roleKey] or nil

    if alsoSwitchRole ~= false and ns.Combat and ns.Combat.SetRole then
        ns.Combat.SetRole(roleKey, true)
    end

    if not saved or type(saved.items) ~= "table" or (saved.count or 0) == 0 then
        ns.Print(string.format("Inget sparat |cff%s%s|r-set ännu. Ta på rätt utrustning och |cffffffffShift+klicka|r på rollen för att spara setet!",
            meta.color, meta.short))
        return false
    end

    if InCombatLockdown and InCombatLockdown() then
        ns.Print(string.format("|cffffaa44Strid pågår:|r Rollen byttes till |cff%s%s|r, men rustning kan bara bytas ur strid!",
            meta.color, meta.short))
        return false
    end

    local swapped = 0
    local missingNames = {}
    local pickupFn = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem

    local function FindItemInBags(savedEntry)
        local savedKey = GetItemIdentityKey(savedEntry.link, savedEntry.itemID)
        local hasFullKey = (savedEntry.link ~= nil and string.find(savedKey or "", "^item:%d+:") ~= nil)
        local maxBag = NUM_BAG_SLOTS or 4
        local fallbackBag, fallbackSlot = nil, nil
        for bag = 0, maxBag do
            local num = GetBagNumSlots(bag)
            for slot = 1, num do
                local lnk = GetBagItemLink(bag, slot)
                if lnk then
                    if savedKey and GetItemIdentityKey(lnk) == savedKey then
                        return bag, slot
                    end
                    if not hasFullKey and not fallbackBag then
                        local iid = SafeItemInfoInstant(lnk)
                        if iid == savedEntry.itemID then
                            fallbackBag, fallbackSlot = bag, slot
                        end
                    end
                end
            end
        end
        return fallbackBag, fallbackSlot
    end

    if ClearCursor then pcall(ClearCursor) end

    -- EQUIP_SLOT_ORDER lägger Slot 16 (MainHand) FÖRE Slot 17 (OffHand/Sköld) så 2H -> 1H+Sköld alltid fungerar direkt!
    for _, slotID in ipairs(EQUIP_SLOT_ORDER) do
        local it = saved.items[slotID]
        if type(it) == "table" and it.itemID then
            local curLink = GetInventoryItemLink and GetInventoryItemLink("player", slotID) or nil
            if not (curLink and SavedEntryMatchesLink(it, curLink)) then
                local bag, bagSlot = FindItemInBags(it)
                if bag and bagSlot and pickupFn and EquipCursorItem then
                    local okP = pcall(pickupFn, bag, bagSlot)
                    if okP then
                        local okE = pcall(EquipCursorItem, slotID)
                        if okE then
                            swapped = swapped + 1
                        end
                    end
                    if ClearCursor then pcall(ClearCursor) end
                else
                    -- Kolla om föremålet sitter i par-sloten (Ring 1<->2 eller Trinket 1<->2)
                    local altSlot = GetPairedAltSlot(slotID)
                    local altLink = (altSlot and GetInventoryItemLink) and GetInventoryItemLink("player", altSlot) or nil
                    local altSaved = altSlot and saved.items[altSlot] or nil
                    local altNeedsItsCurrent = (altSaved and altLink and SavedEntryMatchesLink(altSaved, altLink))
                    if altSlot and altLink and SavedEntryMatchesLink(it, altLink) and not altNeedsItsCurrent then
                        if PickupInventoryItem and EquipCursorItem then
                            local okP = pcall(PickupInventoryItem, altSlot)
                            if okP then
                                local okE = pcall(EquipCursorItem, slotID)
                                if okE then
                                    swapped = swapped + 1
                                end
                                -- Den undanträngda ringen/trinketen ligger nu på markören -> lägg den i den lediga par-sloten
                                if CursorHasItem and CursorHasItem() then
                                    pcall(PickupInventoryItem, altSlot)
                                end
                            end
                            if ClearCursor then pcall(ClearCursor) end
                        end
                    else
                        missingNames[#missingNames + 1] = it.name or ("Item #" .. it.itemID)
                    end
                end
            end
        end
    end

    if swapped > 0 then
        ns.Print(string.format("|cff44dd66Bytte till %s:|r Utrustade %d del(ar)%s!",
            meta.label, swapped,
            (#missingNames > 0) and string.format(" |cffffaa44(saknade i väska: %s)|r", table.concat(missingNames, ", ")) or ""))
    elseif #missingNames > 0 then
        ns.Print(string.format("|cffffaa44%s:|r Saknar i väskan: %s", meta.label, table.concat(missingNames, ", ")))
    else
        ns.Print(string.format("|cff4cc9f0%s|r är redan på dig!", meta.label))
    end
    return true
end
