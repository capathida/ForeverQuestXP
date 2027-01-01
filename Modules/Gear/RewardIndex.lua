local _, ns = ...

local DB = ns.DB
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

local GData = ns.Data.Gear
local ARMOR_SUBCLASS_NAMES = GData.ARMOR_SUBCLASS_NAMES
local CLASS_PROFILES = GData.CLASS_PROFILES
local STAT_LABELS = GData.STAT_LABELS

local issecretvalue = issecretvalue or function() return false end

-- ============================================================================
-- Shared Gear Item, Stat & Bag Helpers
-- ============================================================================

local function GetPlayerClassProfile()
    local token = "PALADIN"
    if UnitClass then
        local _, ct = UnitClass("player")
        if ct and not issecretvalue(ct) then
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
    if issecretvalue(classToken) then classToken = nil end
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

Gear._GetPlayerClassProfile = GetPlayerClassProfile
Gear._SafeItemInfoInstant = SafeItemInfoInstant
Gear._SafeItemInfo = SafeItemInfo
Gear._AdjustWeaponEffectiveIlvl = AdjustWeaponEffectiveIlvl
Gear._FormatItemStats = FormatItemStats
Gear._SuggestedAHBudget = SuggestedAHBudget
Gear._GetBagNumSlots = GetBagNumSlots
Gear._GetBagItemLink = GetBagItemLink
Gear._IsItemUsableByPlayer = IsItemUsableByPlayer
Gear._EvaluateItemStatsForClass = EvaluateItemStatsForClass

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
