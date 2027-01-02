local ADDON_NAME, ns = ...

ns.ADDON_NAME = ADDON_NAME
ns.VERSION = "0.17.0"
ns.QUEST_LOG_CAP = 40
ns.API = {}
ns.DB = {}
ns.Collector = {}
ns.Gear = {}
ns.Professions = {}
ns.Combat = {}
ns.UI = {}
ns.HUD = {}

-- ============================================================================
-- SavedVariables & Defaults
-- ============================================================================

local DEFAULT_GLOBAL_DB = {
    questCache = {}, -- [questID] = { name = "...", level = 12, zone = "...", xp = 1250, source = "...", mapID = 0, x = 0, y = 0 }
    settings = {
        minimapAngle = 225,
        showMinimapButton = true,
        recMinLevelOffset = -5,
        recMaxLevelOffset = 3,
        recIgnoreLevelFilter = false,
        recCurrentZoneOnly = false,
        recChainsOnly = true,
        recFilterMode = "chains", -- "chains" | "new_chains" | "all"
        hideDungeons = false,
        soloMode = "all", -- "all" | "no_dungeons" | "solo_only"
        recSortBy = "chainXP", -- "chainXP" | "distance" | "questXP" | "level"
        nearbySortBy = "distance", -- "distance" | "chainXP" | "questXP" | "level"
        nearbyRadius = 0, -- 0 = nuvarande zon-karta, 500/1000/1500/2500 = yards från mig
        nearbyMode = "unpicked", -- "unpicked" | "all_here" | "overlap_active"
        zoneSortBy = "totalXP", -- "totalXP" | "distance" | "count" | "chains"
        gearSortBy = "urgency", -- "urgency" | "slot" | "ilvl" | "upgrade"
        profFilter = "plan",    -- "plan" | "mats" | "gather" | "use" | "all"
        dungeonSortBy = "totalXP", -- "totalXP" | "quests" | "level"
        activeSortBy = "xp",   -- "xp" | "distance" | "ready" | "zone" | "level"
        doneSortBy = "recent", -- "recent" | "id_desc" | "id_asc" | "name" | "distance"
        hudEnabled = true,
        hudShowRoute = true,
        lootAlert = true,
        hudPoint = "TOP",
        hudX = 0,
        hudY = -60,
        mainPoint = "CENTER",
        mainX = 0,
        mainY = 0,
        lastTab = 1,
        combatHudEnabled = true,
        combatShowSolo = true,
        combatPoint = "TOPLEFT",
        combatX = 22,
        combatY = -135,
    },
}

local DEFAULT_CHAR_DB = {
    completedMeta = {},     -- [questID] = { completedAt = unixTime, xpEarned = 0, levelAtTurnIn = 0 }
    hiddenQuests = {},      -- [questID] = true (manuellt dolda via högerklick)
    unavailableQuests = {}, -- [questID] = { name = "...", npcID = 0, npcName = "...", reason = "npc_not_offered", detectedAt = 0 }
    ahScanCache = {},       -- [slotKey] = { scannedAt = unixTime, deals = { { itemID, name, ilvl, quality, buyoutCopper, statsStr }, ... } }
    ahSellCache = {},       -- [itemID] = { scannedAt = unixTime, unitCopper = 0, numResults = 0, name = "..." }
    bankSnapshot = nil,     -- { scannedAt = unixTime, counts = { [itemID] = count }, names = { [itemID] = name } }
    profSkillCache = nil,   -- { miningRank, miningMax, engRank, engMax } (bevaras över logout!)
    trainerCheckedLevel = 0,
    needsTrainerLevel = 0,
    paladinRole = "RET",    -- "RET" | "TANK" | "HEAL"
    blessingOverrides = {}, -- [memberName] = blessingKey
    gearSets = {},          -- [roleKey] = { savedAt = unixTime, count = N, items = { [slotID] = { itemID, name, link } } }
    lastScan = 0,
    lastKnownCompletedCount = 0,
    xpSession = nil,
}

local function ApplyDefaults(target, defaults)
    if type(target) ~= "table" then
        target = {}
    end
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            target[k] = ApplyDefaults(target[k], v)
        elseif target[k] == nil then
            target[k] = v
        end
    end
    return target
end

function ns.InitSavedVariables()
    ForeverQuestXPDB = ApplyDefaults(ForeverQuestXPDB, DEFAULT_GLOBAL_DB)
    ForeverQuestXPCharDB = ApplyDefaults(ForeverQuestXPCharDB, DEFAULT_CHAR_DB)
    ns.globalDB = ForeverQuestXPDB
    ns.charDB = ForeverQuestXPCharDB
end

-- ============================================================================
-- Utility Helpers
-- ============================================================================

function ns.Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff4cc9f0[ForeverQuestXP]|r " .. tostring(msg))
    end
end

function ns.FormatNumber(n)
    n = math.floor(tonumber(n) or 0)
    local formatted = tostring(n)
    while true do
        local nextVal, count = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1 %2")
        formatted = nextVal
        if count == 0 then
            break
        end
    end
    return formatted
end

function ns.ShortDungeonName(fullName)
    if not fullName or fullName == "" then return nil end
    local shortNames = ns.Data and ns.Data.Quests and ns.Data.Quests.SHORT_DUNGEON_NAMES
    if shortNames and shortNames[fullName] then
        return shortNames[fullName]
    end
    local stripped = string.gsub(fullName, "^The ", "")
    if #stripped > 14 then
        return string.sub(stripped, 1, 13) .. "."
    end
    return stripped
end

function ns.GetDifficultyColor(questLevel, playerLevel)
    questLevel = tonumber(questLevel) or 0
    playerLevel = tonumber(playerLevel) or (UnitLevel and UnitLevel("player")) or 1
    if questLevel <= 0 then
        return 0.78, 0.78, 0.78
    end
    local diff = questLevel - playerLevel
    if diff >= 5 then
        return 1.0, 0.25, 0.25 -- Röd
    elseif diff >= 3 then
        return 1.0, 0.55, 0.15 -- Orange
    elseif diff >= -2 then
        return 1.0, 0.85, 0.15 -- Gul
    elseif diff >= -7 then
        return 0.25, 0.85, 0.25 -- Grön
    else
        return 0.55, 0.55, 0.55 -- Grå
    end
end

local BASE_XP_BY_LEVEL = {
    [1] = 40,   [2] = 90,   [3] = 170,  [4] = 250,  [5] = 340,
    [6] = 450,  [7] = 550,  [8] = 650,  [9] = 760,  [10] = 840,
    [11] = 880, [12] = 900, [13] = 940, [14] = 980, [15] = 1050,
    [16] = 1150,[17] = 1250,[18] = 1350,[19] = 1450,[20] = 1550,
    [21] = 1650,[22] = 1750,[23] = 1850,[24] = 1950,[25] = 2050,
    [26] = 2150,[27] = 2250,[28] = 2350,[29] = 2450,[30] = 2550,
    [31] = 2650,[32] = 2750,[33] = 2850,[34] = 2950,[35] = 3050,
    [36] = 3150,[37] = 3250,[38] = 3350,[39] = 3450,[40] = 3550,
    [41] = 3650,[42] = 3750,[43] = 3850,[44] = 3950,[45] = 4050,
    [46] = 4200,[47] = 4350,[48] = 4500,[49] = 4700,[50] = 4900,
    [51] = 5100,[52] = 5300,[53] = 5500,[54] = 5700,[55] = 5900,
    [56] = 6100,[57] = 6300,[58] = 6500,[59] = 6750,[60] = 7000,
}

function ns.GetXPDiffFactor(questLevel, playerLevel)
    questLevel = math.floor(tonumber(questLevel) or 0)
    playerLevel = math.floor(tonumber(playerLevel) or (UnitLevel and UnitLevel("player")) or 1)
    if questLevel <= 0 then return 1.0 end
    local diff = playerLevel - questLevel
    if diff <= 5 then
        return 1.0
    elseif diff == 6 then
        return 0.8
    elseif diff == 7 then
        return 0.6
    elseif diff == 8 then
        return 0.4
    elseif diff == 9 then
        return 0.2
    else
        return 0.1
    end
end

function ns.GetXPDecayOnNextLevel(questLevel, playerLevel, currentXP)
    currentXP = tonumber(currentXP) or 0
    questLevel = math.floor(tonumber(questLevel) or 0)
    playerLevel = math.floor(tonumber(playerLevel) or (UnitLevel and UnitLevel("player")) or 1)
    if currentXP <= 0 or questLevel <= 0 then
        return false, currentXP, 0, 100, 100
    end
    local curMult = ns.GetXPDiffFactor(questLevel, playerLevel)
    local nextMult = ns.GetXPDiffFactor(questLevel, playerLevel + 1)
    local curPct = math.floor(curMult * 100 + 0.5)
    local nextPct = math.floor(nextMult * 100 + 0.5)
    if nextMult < curMult and curMult > 0 then
        local nextXP = math.floor(currentXP * (nextMult / curMult) + 0.5)
        local xpLoss = math.max(0, currentXP - nextXP)
        if xpLoss >= 50 then
            return true, nextXP, xpLoss, curPct, nextPct
        end
    end
    return false, currentXP, 0, curPct, nextPct
end

function ns.ScaleQuestXP(baseXP, questLevel, playerLevel)
    baseXP = tonumber(baseXP) or 0
    if baseXP <= 0 then return 0 end
    local mult = ns.GetXPDiffFactor(questLevel, playerLevel)
    return math.floor(baseXP * mult + 0.5)
end

function ns.EstimateQuestXP(questLevel, playerLevel)
    questLevel = math.floor(tonumber(questLevel) or 0)
    if questLevel <= 0 then
        return 0
    end
    local baseXP = BASE_XP_BY_LEVEL[questLevel]
    if not baseXP then
        if questLevel > 60 then
            baseXP = 7000 + (questLevel - 60) * 350
        else
            baseXP = 40
        end
    end
    return ns.ScaleQuestXP(baseXP, questLevel, playerLevel)
end

-- ============================================================================
-- Quest Cache Helper
-- ============================================================================

function ns.CacheQuestInfo(questID, name, level, zone, xp, source, mapID, x, y)
    if not questID or questID <= 0 or not ns.globalDB then return end
    local cache = ns.globalDB.questCache
    local entry = cache[questID]
    if not entry then
        entry = {}
        cache[questID] = entry
    end
    if name and name ~= "" and not string.find(name, "^Quest #") then
        entry.name = name
    end
    if level and level > 0 then
        entry.level = level
    end
    if zone and zone ~= "" and zone ~= "Okänd zon" then
        entry.zone = zone
    end
    if xp and xp > 0 then
        entry.xp = xp
        entry.xpPlayerLevel = (UnitLevel and UnitLevel("player")) or nil
        entry.xpSource = source or entry.xpSource or "api"
    end
    if mapID and mapID > 0 then
        entry.mapID = mapID
        if x and y and (x > 0 or y > 0) then
            entry.x = x
            entry.y = y
        end
    end
end

function ns.GetBestQuestName(questID)
    if not questID then return "Okänd quest" end

    local cached = ns.globalDB and ns.globalDB.questCache[questID]
    if cached and cached.name then
        return cached.name, true
    end

    if ns.DB and ns.DB.IsAvailable and ns.DB.IsAvailable() then
        local qd = ns.DB.GetQuestData(questID)
        if qd and qd.name then
            local zoneName = ns.DB.ResolveZoneName(qd.zoneOrSort)
            ns.CacheQuestInfo(questID, qd.name, qd.questLevel, zoneName, qd.xp, "questiedb")
            return qd.name, true
        end
    end

    local title = ns.API and ns.API.GetTitleForQuestID and ns.API.GetTitleForQuestID(questID)
    if title then
        ns.CacheQuestInfo(questID, title, nil, nil, nil, "blizzard")
        return title, true
    end

    return ("Quest #" .. tostring(questID)), false
end
