local ADDON_NAME, ns = ...

ns.ADDON_NAME = ADDON_NAME
ns.VERSION = "0.16.2"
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
-- Defensive WoW API Compatibility Layer (100% Taint-Free)
-- ============================================================================

local API = ns.API

function API.GetCompletedQuestIDs()
    local list = {}
    local map = {}

    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
        local ok, raw = pcall(C_QuestLog.GetAllCompletedQuestIDs)
        if ok and type(raw) == "table" then
            for _, questID in ipairs(raw) do
                if type(questID) == "number" and questID > 0 and not map[questID] then
                    map[questID] = true
                    list[#list + 1] = questID
                end
            end
            return list, map
        end
    end

    if GetQuestsCompleted then
        local ok, raw = pcall(GetQuestsCompleted)
        if ok and type(raw) == "table" then
            for questID, done in pairs(raw) do
                if done and type(questID) == "number" and questID > 0 and not map[questID] then
                    map[questID] = true
                    list[#list + 1] = questID
                end
            end
        end
    end

    return list, map
end

function API.IsQuestCompleted(questID)
    if not questID then return false end
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local ok, res = pcall(C_QuestLog.IsQuestFlaggedCompleted, questID)
        if ok then return res and true or false end
    end
    if IsQuestFlaggedCompleted then
        local ok, res = pcall(IsQuestFlaggedCompleted, questID)
        if ok then return res and true or false end
    end
    return false
end

function API.GetTitleForQuestID(questID)
    if not questID then return nil end
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questID)
        if ok and title and title ~= "" then
            return title
        end
    end
    if C_QuestLog and C_QuestLog.GetQuestInfo then
        local ok, title = pcall(C_QuestLog.GetQuestInfo, questID)
        if ok and title and title ~= "" then
            return title
        end
    end
    return nil
end

function API.RequestLoadQuestByID(questID)
    if not questID then return false end
    if C_QuestLog and C_QuestLog.RequestLoadQuestByID then
        local ok = pcall(C_QuestLog.RequestLoadQuestByID, questID)
        return ok
    end
    return false
end

function API.GetPlayerMapID()
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        if ok and mapID then return mapID end
    end
    return nil
end

function API.GetMapName(mapID)
    if not mapID then return nil end
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and info and info.name then
            return info.name
        end
    end
    return nil
end

function API.GetZoneNameByAreaID(areaID)
    if not areaID or areaID <= 0 then return nil end
    if C_Map and C_Map.GetAreaInfo then
        local ok, name = pcall(C_Map.GetAreaInfo, areaID)
        if ok and name and name ~= "" then
            return name
        end
    end
    return nil
end

-- ============================================================================
-- Map, Coordinates, Waypoints & Distance Helpers (100% Taint-Free)
-- ============================================================================

local zoneNameToUiMapID = nil
local areaIDToUiMapIDCache = {}

local function BuildZoneMapIndex()
    if zoneNameToUiMapID then return zoneNameToUiMapID end
    zoneNameToUiMapID = {}
    if not C_Map or not C_Map.GetMapChildrenInfo or not C_Map.GetMapInfo then
        return zoneNameToUiMapID
    end

    local roots = { 947, 946 }
    local curMap = API.GetPlayerMapID()
    if curMap then
        local m = curMap
        for _ = 1, 6 do
            local ok, info = pcall(C_Map.GetMapInfo, m)
            if not ok or not info then break end
            if info.name and info.mapType == 3 then
                zoneNameToUiMapID[info.name] = m
            end
            if not info.parentMapID or info.parentMapID == 0 or info.parentMapID == m then
                roots[#roots + 1] = m
                break
            end
            m = info.parentMapID
        end
    end

    local visited = {}
    for _, rootID in ipairs(roots) do
        if not visited[rootID] then
            visited[rootID] = true
            local ok, children = pcall(C_Map.GetMapChildrenInfo, rootID, nil, true)
            if ok and type(children) == "table" then
                for _, child in ipairs(children) do
                    if child.mapID and child.name then
                        if child.mapType == 3 or not zoneNameToUiMapID[child.name] then
                            zoneNameToUiMapID[child.name] = child.mapID
                        end
                    end
                end
            end
        end
    end

    return zoneNameToUiMapID
end

function API.GetUiMapIDByAreaID(areaID)
    areaID = tonumber(areaID) or 0
    if areaID <= 0 then return nil end
    if areaIDToUiMapIDCache[areaID] ~= nil then
        return areaIDToUiMapIDCache[areaID] or nil
    end

    -- 1. QuestieDB Support Forever areaIdToUiMapId (1100+ exakta mappningar!)
    local supportMap = ns.DB.GetAreaIdToUiMapIdTable and ns.DB.GetAreaIdToUiMapIdTable()
    if supportMap and type(supportMap[areaID]) == "number" and supportMap[areaID] > 0 then
        areaIDToUiMapIDCache[areaID] = supportMap[areaID]
        return supportMap[areaID]
    end

    -- 2. Questie ZoneDB om full Questie är laddad
    if ns.DB.zoneLookup and type(ns.DB.zoneLookup.GetUiMapIdByAreaId) == "function" then
        local ok, uiMapID = pcall(ns.DB.zoneLookup.GetUiMapIdByAreaId, ns.DB.zoneLookup, areaID)
        if ok and type(uiMapID) == "number" and uiMapID > 0 then
            areaIDToUiMapIDCache[areaID] = uiMapID
            return uiMapID
        end
    end

    -- 3. Blizzard zonnamn -> uiMapID fallback
    local areaName = API.GetZoneNameByAreaID(areaID)
    if areaName then
        local idx = BuildZoneMapIndex()
        local uiMapID = idx[areaName]
        if uiMapID then
            areaIDToUiMapIDCache[areaID] = uiMapID
            return uiMapID
        end
    end

    if ns.DB.backend ~= "none" then
        areaIDToUiMapIDCache[areaID] = false
    end
    return nil
end

function API.GetUiMapIDByZoneName(zoneName)
    if not zoneName or zoneName == "" then return nil end
    local idx = BuildZoneMapIndex()
    return idx[zoneName]
end

function API.GetPlayerWorldPos()
    local mapID = API.GetPlayerMapID()
    if not mapID or not C_Map or not C_Map.GetPlayerMapPosition then
        return API._lastValidPlayerPos
    end
    local okPos, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not okPos or not pos then
        return { mapID = mapID }
    end

    local result = {
        mapID = mapID,
        x = pos.x,
        y = pos.y,
        zoneName = (GetRealZoneText and GetRealZoneText()) or nil,
        subZoneName = (GetSubZoneText and GetSubZoneText()) or nil,
        continentID = nil,
        worldX = nil,
        worldY = nil,
    }

    if C_Map.GetWorldPosFromMapPos then
        local okW, contID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, mapID, pos)
        if okW and contID and worldPos then
            result.continentID = contID
            result.worldX = worldPos.x
            result.worldY = worldPos.y
        end
    end
    if (result.x and result.x > 0) or (result.y and result.y > 0) then
        API._lastValidPlayerPos = result
    end
    return result
end

function API.ComputeDistanceYards(playerPos, targetMapID, targetX, targetY)
    if not playerPos or not targetMapID then
        return nil, false
    end

    local tx = tonumber(targetX) or 0.5
    local ty = tonumber(targetY) or 0.5
    if tx > 1 or ty > 1 then
        tx = tx / 100
        ty = ty / 100
    end

    if playerPos.worldX and playerPos.worldY and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local okW, contID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, targetMapID, CreateVector2D(tx, ty))
        if okW and contID and worldPos then
            if playerPos.continentID and contID ~= playerPos.continentID then
                return nil, true
            end
            local dx = worldPos.x - playerPos.worldX
            local dy = worldPos.y - playerPos.worldY
            return math.sqrt(dx * dx + dy * dy), false
        end
    end

    if playerPos.mapID == targetMapID and playerPos.x and playerPos.y then
        local dx = (tx - playerPos.x) * 2500
        local dy = (ty - playerPos.y) * 1666
        return math.sqrt(dx * dx + dy * dy), false
    end

    return nil, false
end

function API.GetTravelSpeedYdsPerSec(playerLevel)
    local lvl = tonumber(playerLevel) or (UnitLevel and UnitLevel("player")) or 1
    if lvl >= 60 then
        return 14.0 -- 100% mount
    elseif lvl >= 40 then
        return 11.2 -- 60% mount (WoW Forever mount från Lv 40)
    else
        return 7.0 -- Till fots (< Lv 40)
    end
end

function API.EstimateTravelSeconds(distYards, otherContinent, playerLevel)
    if otherContinent or not distYards then return nil end
    local speed = API.GetTravelSpeedYdsPerSec(playerLevel)
    if speed <= 0 then speed = 7.0 end
    return math.floor((math.max(0, distYards) / speed) + 0.5)
end

function ns.FormatTravelTime(seconds)
    if not seconds then return "" end
    seconds = math.floor(seconds + 0.5)
    if seconds < 15 then
        return "<15s"
    elseif seconds < 60 then
        return string.format("~%ds", seconds)
    elseif seconds < 600 then
        local m = math.floor(seconds / 60)
        local s = seconds % 60
        if s < 10 then
            return string.format("~%dm", m)
        end
        return string.format("~%dm %ds", m, s)
    else
        return string.format("~%dm", math.floor(seconds / 60 + 0.5))
    end
end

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

function API.GetHearthstoneInfo()
    local bindLoc = (GetBindLocation and GetBindLocation()) or ""
    local bindZone = INN_BIND_TO_ZONE[string.lower(bindLoc)] or bindLoc
    local hasHS = false
    if GetItemCount then
        local okC, cnt = pcall(GetItemCount, 6948)
        if okC and (cnt or 0) > 0 then hasHS = true end
    end
    local cdLeft = 0
    local isReady = false
    if hasHS then
        local startT, dur = 0, 0
        if C_Container and C_Container.GetItemCooldown then
            local ok, s, d = pcall(C_Container.GetItemCooldown, 6948)
            if ok then startT, dur = tonumber(s) or 0, tonumber(d) or 0 end
        elseif GetItemCooldown then
            local ok, s, d = pcall(GetItemCooldown, 6948)
            if ok then startT, dur = tonumber(s) or 0, tonumber(d) or 0 end
        end
        if startT > 0 and dur > 1.5 and GetTime then
            cdLeft = math.max(0, math.floor((startT + dur) - GetTime() + 0.5))
        end
        isReady = (cdLeft <= 0)
    end
    return {
        bindLocation = bindLoc,
        bindZone = bindZone,
        hasItem = hasHS,
        isReady = isReady,
        cooldownLeft = cdLeft,
    }
end

function ns.FormatDistance(yards, otherContinent)
    if otherContinent then
        return "|cff888888Annan kont.|r"
    end
    if not yards then
        return "|cff666666-|r"
    end
    if yards < 350 then
        return string.format("|cff44dd66%d yd|r", math.floor(yards + 0.5))
    elseif yards < 1000 then
        return string.format("|cffeecc55%d yd|r", math.floor(yards + 0.5))
    elseif yards < 10000 then
        return string.format("|cffffffff%.1fk yd|r", yards / 1000)
    else
        return string.format("|cffaaaaaa%.0fk yd|r", yards / 1000)
    end
end

function API.GetActiveQuestMapLocation(questID)
    if not questID or questID <= 0 then return nil end

    if C_QuestLog and C_QuestLog.GetNextWaypoint then
        local ok, mapID, x, y = pcall(C_QuestLog.GetNextWaypoint, questID)
        if ok and mapID and mapID > 0 and x and y and (x > 0 or y > 0) then
            return { mapID = mapID, x = x, y = y, exact = true, source = "waypoint" }
        end
    end

    local uiMapID = nil
    if GetQuestUiMapID then
        local okM, m = pcall(GetQuestUiMapID, questID)
        if okM and type(m) == "number" and m > 0 then
            uiMapID = m
        end
    end

    if uiMapID and C_QuestLog and C_QuestLog.GetNextWaypointForMap then
        local ok, x, y = pcall(C_QuestLog.GetNextWaypointForMap, questID, uiMapID)
        if ok and x and y and (x > 0 or y > 0) then
            return { mapID = uiMapID, x = x, y = y, exact = true, source = "waypoint_map" }
        end
    end

    local playerMapID = API.GetPlayerMapID()
    if playerMapID and C_QuestLog and C_QuestLog.GetNextWaypointForMap then
        local ok, x, y = pcall(C_QuestLog.GetNextWaypointForMap, questID, playerMapID)
        if ok and x and y and (x > 0 or y > 0) then
            return { mapID = playerMapID, x = x, y = y, exact = true, source = "waypoint_player_map" }
        end
    end

    if uiMapID then
        return { mapID = uiMapID, x = 0.5, y = 0.5, exact = false, source = "quest_map" }
    end

    return nil
end

local function BuildWorldMapHyperlink(mapID, nx, ny, label, pinWasSet)
    if pinWasSet and C_Map and C_Map.GetUserWaypointHyperlink then
        local okL, link = pcall(C_Map.GetUserWaypointHyperlink)
        if okL and link and link ~= "" then
            return link
        end
    end
    if mapID and mapID > 0 and nx and ny then
        local xi = math.floor(nx * 10000 + 0.5)
        local yi = math.floor(ny * 10000 + 0.5)
        local text = label or string.format("Karta (%.1f, %.1f)", nx * 100, ny * 100)
        return string.format("|cffffff00|Hworldmap:%d:%d:%d|h[%s]|h|r", mapID, xi, yi, text)
    end
    return nil
end

function API.OpenQuestOnMap(questID, title, mapID, x, y, shareMode)
    local hasCoords = (mapID and mapID > 0 and x and y and (x > 0 or y > 0))
    local nx, ny = x, y
    if hasCoords and (nx > 1 or ny > 1) then
        nx = nx / 100
        ny = ny / 100
    end

    local zoneName = (mapID and API.GetMapName(mapID)) or "Okänd zon"
    local displayTitle = title or ("Quest #" .. tostring(questID or 0))
    local waypointLink = nil
    local pinWasSet = false

    -- 100% taint-fri: sätt Blizzard User Waypoint + tracking-pil
    if hasCoords and (not InCombatLockdown or not InCombatLockdown()) and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local canSet = true
        if C_Map.CanSetUserWaypointOnMap then
            local okCan, res = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
            if okCan then canSet = res and true or false end
        end
        if canSet then
            local point = UiMapPoint.CreateFromCoordinates(mapID, nx, ny)
            local okSet = pcall(C_Map.SetUserWaypoint, point)
            if okSet then
                pinWasSet = true
            end
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
        end
        waypointLink = BuildWorldMapHyperlink(mapID, nx, ny, string.format("%s (%.1f, %.1f)", zoneName, nx * 100, ny * 100), pinWasSet)
    elseif hasCoords then
        waypointLink = BuildWorldMapHyperlink(mapID, nx, ny, string.format("%s (%.1f, %.1f)", zoneName, nx * 100, ny * 100), false)
    end

    -- TomTom-stöd om spelaren har TomTom installerat
    if hasCoords and TomTom and type(TomTom.AddWaypoint) == "function" then
        pcall(TomTom.AddWaypoint, TomTom, mapID, nx, ny, {
            title = displayTitle,
            persistent = false,
            minimap = true,
            world = true,
        })
    end

    -- Shift+klick: dela plats helt utan ChatEdit_InsertLink (noll taint!)
    if shareMode then
        local shareText
        if hasCoords then
            shareText = string.format("%s - %s (%.1f, %.1f) | /way #%d %.1f %.1f %s",
                displayTitle, zoneName, nx * 100, ny * 100, mapID, nx * 100, ny * 100, displayTitle)
        else
            shareText = string.format("%s - %s (Quest #%s)", displayTitle, zoneName, tostring(questID or 0))
        end

        if waypointLink then
            ns.Print(string.format("Dela |cffffffff%s|r: %s (Shift-klicka länken i chatten eller kopiera i rutan)", displayTitle, waypointLink))
        else
            ns.Print("Dela: " .. shareText)
        end

        if ns.UI and ns.UI.ShowShareDialog then
            ns.UI.ShowShareDialog(displayTitle, shareText)
        end
        return true
    end

    -- Vanligt vänsterklick: sätt pin + öppna kartan taint-fritt via C_Map.OpenWorldMap!
    if mapID and mapID > 0 then
        if InCombatLockdown and InCombatLockdown() then
            ns.Print("Kan inte öppna kartan eller sätta nål i strid – klicka igen (eller klicka länken) efter striden!")
        elseif C_Map and C_Map.OpenWorldMap then
            pcall(C_Map.OpenWorldMap, mapID)
        elseif securecall and OpenWorldMap then
            pcall(securecall, OpenWorldMap, mapID)
        end

        if waypointLink then
            ns.Print(string.format("Öppnade karta med nål för |cffffffff%s|r (%s %.1f, %.1f): %s",
                displayTitle, zoneName, nx * 100, ny * 100, waypointLink))
        else
            ns.Print(string.format("Öppnade |cff4cc9f0%s|r för |cffffffff%s|r (inga exakta koordinater ännu).", zoneName, displayTitle))
        end
        return true
    else
        ns.Print("Hittade inga kartkoordinater för denna quest ännu.")
        return false
    end
end

function API.GetQuestRewardXP(questID)
    -- Anropa endast direkt med questID (ändra aldrig vald quest i questloggen -> noll taint!)
    if GetQuestLogRewardXP and questID and questID > 0 then
        local ok, val = pcall(GetQuestLogRewardXP, questID)
        if ok and type(val) == "number" and val > 0 then
            return val
        end
    end
    return 0
end

function API.GetQuestTagInfo(questID)
    if not questID or questID <= 0 then return nil end
    local tagID, tagName = nil, nil
    if C_QuestLog and C_QuestLog.GetQuestTagInfo then
        local ok, info = pcall(C_QuestLog.GetQuestTagInfo, questID)
        if ok and type(info) == "table" then
            tagID = info.tagID
            tagName = info.tagName
        end
    elseif GetQuestTagInfo then
        local ok, tid, tname = pcall(GetQuestTagInfo, questID)
        if ok then
            tagID = tid
            tagName = tname
        end
    end

    if not tagID and (not tagName or tagName == "") then
        return nil
    end

    local lower = string.lower(tostring(tagName or ""))
    local isDungeon = (tagID == 81 or tagID == 85 or tagID == 62 or tagID == 88 or tagID == 89)
        or (string.find(lower, "dungeon", 1, true) ~= nil)
        or (string.find(lower, "raid", 1, true) ~= nil)
        or (string.find(lower, "heroic", 1, true) ~= nil)
    local isGroup = isDungeon
        or (tagID == 1)
        or (string.find(lower, "group", 1, true) ~= nil)
        or (string.find(lower, "elite", 1, true) ~= nil)
    local isElite = (tagID == 1)
        or (string.find(lower, "elite", 1, true) ~= nil)
        or (string.find(lower, "group", 1, true) ~= nil)

    return {
        tagID = tagID or 0,
        tagName = tagName or "",
        isDungeon = isDungeon,
        isGroup = isGroup,
        isElite = isElite,
    }
end

function API.GetQuestLogEntries()
    local entries = {}
    local currentHeader = GetRealZoneText and GetRealZoneText() or "Övrigt"

    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local okCount, numEntries = pcall(C_QuestLog.GetNumQuestLogEntries)
        if okCount and type(numEntries) == "number" then
            for i = 1, numEntries do
                local okInfo, info = pcall(C_QuestLog.GetInfo, i)
                if okInfo and type(info) == "table" then
                    if info.isHeader then
                        currentHeader = info.title or currentHeader
                    elseif not info.isHidden and info.questID and info.questID > 0 then
                        local qid = info.questID
                        local isComplete = false
                        if C_QuestLog.IsComplete then
                            local okC, resC = pcall(C_QuestLog.IsComplete, qid)
                            if okC then isComplete = resC and true or false end
                        end

                        local objectives = {}
                        local numDone, numTotal = 0, 0
                        if C_QuestLog.GetQuestObjectives then
                            local okO, objs = pcall(C_QuestLog.GetQuestObjectives, qid)
                            if okO and type(objs) == "table" then
                                for _, o in ipairs(objs) do
                                    numTotal = numTotal + 1
                                    if o.finished then numDone = numDone + 1 end
                                    objectives[#objectives + 1] = {
                                        text = o.text or "",
                                        finished = o.finished and true or false,
                                        numFulfilled = o.numFulfilled or 0,
                                        numRequired = o.numRequired or 0,
                                    }
                                end
                            end
                        end

                        entries[#entries + 1] = {
                            index = i,
                            questID = qid,
                            title = info.title or ("Quest #" .. qid),
                            level = info.difficultyLevel or info.level or 0,
                            zone = currentHeader,
                            isComplete = isComplete,
                            isFailed = C_QuestLog.IsFailed and C_QuestLog.IsFailed(qid) or false,
                            suggestedGroup = info.suggestedGroup or 0,
                            objectives = objectives,
                            numDone = numDone,
                            numTotal = numTotal,
                        }
                    end
                end
            end
            return entries
        end
    end

    if GetNumQuestLogEntries and GetQuestLogTitle then
        local numEntries = GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local title, level, suggestedGroup, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
            if isHeader then
                currentHeader = title or currentHeader
            elseif questID and questID > 0 then
                local objs = {}
                local numDone, numTotal = 0, 0
                if C_QuestLog and C_QuestLog.GetQuestObjectives then
                    local okO, rawObjs = pcall(C_QuestLog.GetQuestObjectives, questID)
                    if okO and type(rawObjs) == "table" then
                        for _, o in ipairs(rawObjs) do
                            numTotal = numTotal + 1
                            if o.finished then numDone = numDone + 1 end
                            objs[#objs + 1] = {
                                text = o.text or "",
                                finished = o.finished and true or false,
                            }
                        end
                    end
                end
                entries[#entries + 1] = {
                    index = i,
                    questID = questID,
                    title = title or ("Quest #" .. questID),
                    level = level or 0,
                    zone = currentHeader,
                    isComplete = (isComplete == 1 or isComplete == true),
                    isFailed = (isComplete == -1),
                    suggestedGroup = tonumber(suggestedGroup) or 0,
                    objectives = objs,
                    numDone = numDone,
                    numTotal = numTotal,
                }
            end
        end
    end

    return entries
end

-- ============================================================================
-- Optional QuestieDB / LibQuestieDB Adapter (Zero hard dependency)
-- ============================================================================

local DB = ns.DB
DB.backend = "none"
DB.lib = nil
DB.questieDB = nil
DB.zoneLookup = nil
DB.questXPTable = nil
DB.areaIdToUiMapIdTable = nil
DB.dungeonAreaSet = nil
DB.chainChildren = nil

local function SafeLibField(questAPI, questID, fieldName)
    if type(questAPI[fieldName]) == "function" then
        local ok, val = pcall(questAPI[fieldName], questID)
        if ok then return val end
    elseif type(questAPI.Get) == "function" then
        local ok, val = pcall(questAPI.Get, questID, fieldName)
        if ok then return val end
    end
    return nil
end

local function AddChainEdge(graph, fromID, toID)
    if type(fromID) ~= "number" or type(toID) ~= "number" or fromID <= 0 or toID <= 0 or fromID == toID then
        return
    end
    local list = graph[fromID]
    if not list then
        graph[fromID] = { toID }
        return
    end
    for _, existing in ipairs(list) do
        if existing == toID then return end
    end
    list[#list + 1] = toID
end

function DB.GetChainChildren(questID)
    if not questID or not DB.IsAvailable() then return nil end
    if not DB.chainChildren then
        DB.BuildChainGraph()
    end
    return DB.chainChildren and DB.chainChildren[questID] or nil
end

function DB.BuildChainGraph()
    local graph = {}
    if not DB.IsAvailable() then
        return graph
    end

    local allIDs = DB.GetAllQuestIDs()
    if DB.backend == "libquestiedb" and DB.lib and DB.lib.Quest then
        local q = DB.lib.Quest
        for _, qid in ipairs(allIDs) do
            local nextID = SafeLibField(q, qid, "nextQuestInChain")
            if type(nextID) == "number" and nextID > 0 then
                AddChainEdge(graph, qid, nextID)
            end
            local bcTarget = SafeLibField(q, qid, "breadcrumbForQuestId")
            if type(bcTarget) == "number" and bcTarget > 0 then
                AddChainEdge(graph, qid, bcTarget)
            end
            local preSingle = SafeLibField(q, qid, "preQuestSingle")
            if type(preSingle) == "table" then
                for _, preID in ipairs(preSingle) do
                    AddChainEdge(graph, preID, qid)
                end
            end
            local preGroup = SafeLibField(q, qid, "preQuestGroup")
            if type(preGroup) == "table" then
                for _, preID in ipairs(preGroup) do
                    AddChainEdge(graph, preID, qid)
                end
            end
            local children = SafeLibField(q, qid, "childQuests")
            if type(children) == "table" then
                for _, childID in ipairs(children) do
                    AddChainEdge(graph, qid, childID)
                end
            end
        end
    elseif DB.backend == "questiedb" and DB.questieDB then
        for _, qid in ipairs(allIDs) do
            local qd = DB.GetQuestData(qid)
            if qd then
                if qd.nextQuestInChain then
                    for _, nextID in ipairs(qd.nextQuestInChain) do
                        AddChainEdge(graph, qid, nextID)
                    end
                end
                if qd.preQuestSingle then
                    for _, preID in ipairs(qd.preQuestSingle) do
                        AddChainEdge(graph, preID, qid)
                    end
                end
                if qd.preQuestGroup then
                    for _, preID in ipairs(qd.preQuestGroup) do
                        AddChainEdge(graph, preID, qid)
                    end
                end
            end
        end
    end

    DB.chainChildren = graph
    return graph
end

-- Snabb skalär förfiltrering för LibQuestieDB (undviker CBOR-avkodning för quests utanför level/ras/klass)
function DB.GetQuestScalars(questID)
    if not questID or not DB.IsAvailable() then return nil end
    if DB.backend == "libquestiedb" and DB.lib and DB.lib.Quest then
        local q = DB.lib.Quest
        local name = SafeLibField(q, questID, "name")
        if not name then return nil end
        return {
            questID = questID,
            name = name,
            questLevel = tonumber(SafeLibField(q, questID, "questLevel")) or 0,
            requiredLevel = tonumber(SafeLibField(q, questID, "requiredLevel")) or 0,
            requiredMaxLevel = tonumber(SafeLibField(q, questID, "requiredMaxLevel")) or 0,
            requiredRaces = tonumber(SafeLibField(q, questID, "requiredRaces")) or 0,
            requiredClasses = tonumber(SafeLibField(q, questID, "requiredClasses")) or 0,
            zoneOrSort = tonumber(SafeLibField(q, questID, "zoneOrSort")) or 0,
            specialFlags = tonumber(SafeLibField(q, questID, "specialFlags")) or 0,
            questFlags = tonumber(SafeLibField(q, questID, "questFlags")) or 0,
            xp = DB.GetExactQuestXP(questID),
        }
    end
    return DB.GetQuestData(questID)
end

local function LoadSupportTables()
    if not DB.lib or type(DB.lib.Support) ~= "table" or type(DB.lib.Support.Get) ~= "function" then
        return
    end

    -- 1. QuestXP-tabell (3500+ exakta quest XP-värden!)
    if not DB.questXPTable then
        local okXP, qxp = pcall(DB.lib.Support.Get, "QuestXP")
        if okXP and type(qxp) == "table" and type(qxp.db) == "table" then
            DB.questXPTable = qxp.db
        end
    end

    -- 2. ZoneDB areaIdToUiMapId (kompileras en gång från Lua-sträng)
    if not DB.areaIdToUiMapIdTable then
        local okZ, zdb = pcall(DB.lib.Support.Get, "ZoneDB")
        if okZ and type(zdb) == "table" and type(zdb.private) == "table" then
            local merged = {}
            local loader = loadstring or load
            local function MergeTableOrCode(src)
                if type(src) == "table" then
                    for k, v in pairs(src) do merged[k] = v end
                elseif type(src) == "string" and loader then
                    local fn = loader(src)
                    if type(fn) == "function" then
                        local okRun, tbl = pcall(fn)
                        if okRun and type(tbl) == "table" then
                            for k, v in pairs(tbl) do merged[k] = v end
                        end
                    end
                end
            end
            MergeTableOrCode(zdb.private.areaIdToUiMapId)
            MergeTableOrCode(zdb.private.areaIdToUiMapIdOverride)
            DB.areaIdToUiMapIdTable = merged
        end
    end

    -- 3. Dungeon/Raid-områden (från QuestieDB support/Forever/Zones/dungeons.lua)
    if not DB.dungeonAreaSet then
        local okZ, zdb = pcall(DB.lib.Support.Get, "ZoneDB")
        if okZ and type(zdb) == "table" and type(zdb.private) == "table" and type(zdb.private.dungeons) == "table" then
            local nonDungeon = { [2257] = true, [2917] = true, [2918] = true } -- Deeprun Tram, PvP halls
            local dset = {}
            for areaID, entry in pairs(zdb.private.dungeons) do
                if type(areaID) == "number" and not nonDungeon[areaID] then
                    dset[areaID] = (type(entry) == "table" and entry[1]) or true
                    if type(entry) == "table" and type(entry[2]) == "table" then
                        for _, altID in ipairs(entry[2]) do
                            if type(altID) == "number" then
                                dset[altID] = entry[1] or true
                            end
                        end
                    end
                end
            end
            DB.dungeonAreaSet = dset
        end
    end
end

function DB.IsDungeonArea(areaID)
    if not areaID or areaID <= 0 or not DB.IsAvailable() then return false end
    if not DB.dungeonAreaSet then
        LoadSupportTables()
    end
    return (DB.dungeonAreaSet and DB.dungeonAreaSet[areaID]) and true or false
end

function DB.GetDungeonName(areaID)
    if not areaID or areaID <= 0 or not DB.IsAvailable() then return nil end
    if not DB.dungeonAreaSet then
        LoadSupportTables()
    end
    local val = DB.dungeonAreaSet and DB.dungeonAreaSet[areaID]
    if type(val) == "string" and val ~= "" then
        return val
    end
    if val then
        local z = DB.ResolveZoneName(areaID)
        if z and z ~= "" and z ~= "Okänd zon" then
            return z
        end
    end
    return nil
end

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

function ns.ShortDungeonName(fullName)
    if not fullName or fullName == "" then return nil end
    if SHORT_DUNGEON_NAMES[fullName] then
        return SHORT_DUNGEON_NAMES[fullName]
    end
    local stripped = string.gsub(fullName, "^The ", "")
    if #stripped > 14 then
        return string.sub(stripped, 1, 13) .. "."
    end
    return stripped
end

function DB.GetAreaIdToUiMapIdTable()
    if DB.IsAvailable() and not DB.areaIdToUiMapIdTable then
        LoadSupportTables()
    end
    return DB.areaIdToUiMapIdTable
end

function DB.GetExactQuestXP(questID, playerLevel)
    if not questID or not DB.IsAvailable() then return 0 end
    if not DB.questXPTable then
        LoadSupportTables()
    end
    if DB.questXPTable and type(DB.questXPTable[questID]) == "table" then
        local entry = DB.questXPTable[questID]
        local qLvl = tonumber(entry[1]) or 0
        local baseXP = tonumber(entry[2]) or 0
        if baseXP > 0 then
            return ns.ScaleQuestXP(baseXP, qLvl, playerLevel)
        end
    end
    return 0
end

function DB.GetPlayerRaceMask(raceID)
    if DB.lib and DB.lib.Enum and type(DB.lib.Enum.raceMaskById) == "table" and raceID then
        local mask = DB.lib.Enum.raceMaskById[raceID]
        if type(mask) == "number" and mask > 0 then
            return mask
        end
    end
    return nil
end

local function NormalizeSignedIdList(val)
    if type(val) == "number" and val ~= 0 then
        return { val }
    elseif type(val) == "table" then
        local out = {}
        for _, v in ipairs(val) do
            if type(v) == "number" and v ~= 0 then
                out[#out + 1] = v
            end
        end
        if #out > 0 then return out end
    end
    return nil
end

local function NormalizeIdList(val)
    if type(val) == "number" and val > 0 then
        return { val }
    elseif type(val) == "table" then
        local out = {}
        for _, v in ipairs(val) do
            if type(v) == "number" and v > 0 then
                out[#out + 1] = v
            end
        end
        if #out > 0 then return out end
    end
    return nil
end

function DB.DetectBackend()
    local prevBackend = DB.backend
    if type(GetLibQuestieDB) == "function" then
        for contract = 5, 1, -1 do
            local ok, lib = pcall(GetLibQuestieDB, contract, ADDON_NAME)
            if ok and type(lib) == "table" and type(lib.Quest) == "table" then
                DB.backend = "libquestiedb"
                DB.lib = lib
                LoadSupportTables()
                if prevBackend == "none" then
                    areaIDToUiMapIDCache = {}
                    DB.chainChildren = nil
                end
                return DB.backend
            end
        end
    end

    if type(LibQuestieDB) == "table" and type(LibQuestieDB.Quest) == "table" then
        DB.backend = "libquestiedb"
        DB.lib = LibQuestieDB
        LoadSupportTables()
        if prevBackend == "none" then
            areaIDToUiMapIDCache = {}
            DB.chainChildren = nil
        end
        return DB.backend
    end

    if type(QuestieLoader) == "table" and type(QuestieLoader.ImportModule) == "function" then
        local ok, qdb = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieDB")
        if ok and type(qdb) == "table" and (qdb.GetQuest or qdb.QueryQuestSingle or qdb.QueryQuest) then
            DB.backend = "questiedb"
            DB.questieDB = qdb
            local okZ, zoneDB = pcall(QuestieLoader.ImportModule, QuestieLoader, "ZoneDB")
            if okZ and type(zoneDB) == "table" then
                DB.zoneLookup = zoneDB
            end
            if prevBackend == "none" then
                areaIDToUiMapIDCache = {}
                DB.chainChildren = nil
            end
            return DB.backend
        end
    end

    DB.backend = "none"
    return DB.backend
end

function DB.IsAvailable()
    if DB.backend == "none" then
        DB.DetectBackend()
    end
    return DB.backend ~= "none"
end

function DB.GetBackendLabel()
    if DB.backend == "libquestiedb" then
        return "QuestieDB"
    elseif DB.backend == "questiedb" then
        return "Questie"
    end
    return "Blizzard API"
end

local function HasAnyObjectiveEntries(objTable)
    if type(objTable) ~= "table" then return false end
    for i = 1, 6 do
        local grp = objTable[i]
        if type(grp) == "table" and next(grp) ~= nil then
            return true
        end
    end
    for k, v in pairs(objTable) do
        if type(k) == "string" and type(v) == "table" and next(v) ~= nil then
            return true
        end
    end
    return false
end

function DB.GetQuestData(questID)
    if not questID or not DB.IsAvailable() then
        return nil
    end

    if DB.backend == "libquestiedb" and DB.lib and DB.lib.Quest then
        local q = DB.lib.Quest
        local name = SafeLibField(q, questID, "name")
        if not name then return nil end

        local questLevel = SafeLibField(q, questID, "questLevel") or 0
        local requiredLevel = SafeLibField(q, questID, "requiredLevel") or 0
        local zoneOrSort = SafeLibField(q, questID, "zoneOrSort") or 0
        local nextQuest = SafeLibField(q, questID, "nextQuestInChain")
        local preSingle = SafeLibField(q, questID, "preQuestSingle")
        local preGroup = SafeLibField(q, questID, "preQuestGroup")
        local exclusiveTo = SafeLibField(q, questID, "exclusiveTo")
        local parentQuest = SafeLibField(q, questID, "parentQuest")
        local breadcrumbFor = SafeLibField(q, questID, "breadcrumbForQuestId")
        local availUntil = SafeLibField(q, questID, "availableUntilCompleted")
        local availFrom = SafeLibField(q, questID, "availableStartingWith")
        local disabledBy = SafeLibField(q, questID, "disabledByQuest")
        local requiredSkill = SafeLibField(q, questID, "requiredSkill")
        local requiredSpecialization = SafeLibField(q, questID, "requiredSpecialization")
        local requiredSpell = SafeLibField(q, questID, "requiredSpell")
        local requiredMinRep = SafeLibField(q, questID, "requiredMinRep")
        local requiredMaxRep = SafeLibField(q, questID, "requiredMaxRep")
        local requiredRaces = SafeLibField(q, questID, "requiredRaces") or 0
        local requiredClasses = SafeLibField(q, questID, "requiredClasses") or 0
        local sourceItemId = SafeLibField(q, questID, "sourceItemId")
        local objectives = SafeLibField(q, questID, "objectives")
        local triggerEnd = SafeLibField(q, questID, "triggerEnd")
        local extraObjectives = SafeLibField(q, questID, "extraObjectives")
        local hasObjectives = HasAnyObjectiveEntries(objectives)
            or (type(triggerEnd) == "table" and next(triggerEnd) ~= nil)
            or (type(extraObjectives) == "table" and next(extraObjectives) ~= nil)
        local xpReward = DB.GetExactQuestXP(questID)
        if xpReward <= 0 then
            xpReward = tonumber(SafeLibField(q, questID, "xp") or SafeLibField(q, questID, "rewardXP")) or 0
        end
        local startedBy = SafeLibField(q, questID, "startedBy")
        local finishedBy = SafeLibField(q, questID, "finishedBy")

        return {
            questID = questID,
            name = name,
            questLevel = tonumber(questLevel) or 0,
            requiredLevel = tonumber(requiredLevel) or 0,
            zoneOrSort = tonumber(zoneOrSort) or 0,
            nextQuestInChain = NormalizeIdList(nextQuest),
            preQuestSingle = NormalizeSignedIdList(preSingle),
            preQuestGroup = NormalizeSignedIdList(preGroup),
            exclusiveTo = NormalizeIdList(exclusiveTo),
            parentQuest = tonumber(parentQuest) or 0,
            breadcrumbForQuestId = tonumber(breadcrumbFor) or 0,
            availableUntilCompleted = tonumber(availUntil) or 0,
            availableStartingWith = tonumber(availFrom) or 0,
            disabledByQuest = tonumber(disabledBy) or 0,
            requiredSkill = (type(requiredSkill) == "table" and requiredSkill[1]) and requiredSkill or nil,
            requiredSpecialization = tonumber(requiredSpecialization) or 0,
            requiredSpell = tonumber(requiredSpell) or 0,
            requiredMinRep = (type(requiredMinRep) == "table" and requiredMinRep[1]) and requiredMinRep or nil,
            requiredMaxRep = (type(requiredMaxRep) == "table" and requiredMaxRep[1]) and requiredMaxRep or nil,
            requiredRaces = tonumber(requiredRaces) or 0,
            requiredClasses = tonumber(requiredClasses) or 0,
            sourceItemId = tonumber(sourceItemId) or 0,
            hasObjectives = hasObjectives,
            xp = tonumber(xpReward) or 0,
            startedBy = startedBy,
            finishedBy = finishedBy,
        }
    end

    if DB.backend == "questiedb" and DB.questieDB then
        local qdb = DB.questieDB
        if type(qdb.GetQuest) == "function" then
            local ok, q = pcall(qdb.GetQuest, questID)
            if ok and type(q) == "table" and q.name then
                local hasObjectives = HasAnyObjectiveEntries(q.objectives)
                    or (type(q.triggerEnd) == "table" and next(q.triggerEnd) ~= nil)
                    or (type(q.extraObjectives) == "table" and next(q.extraObjectives) ~= nil)
                return {
                    questID = questID,
                    name = q.name,
                    questLevel = tonumber(q.level or q.questLevel) or 0,
                    requiredLevel = tonumber(q.requiredLevel) or 0,
                    zoneOrSort = tonumber(q.zoneOrSort) or 0,
                    nextQuestInChain = NormalizeIdList(q.nextQuestInChain),
                    preQuestSingle = NormalizeIdList(q.preQuestSingle),
                    preQuestGroup = NormalizeIdList(q.preQuestGroup),
                    exclusiveTo = NormalizeIdList(q.exclusiveTo),
                    requiredRaces = tonumber(q.requiredRaces) or 0,
                    requiredClasses = tonumber(q.requiredClasses) or 0,
                    sourceItemId = tonumber(q.sourceItemId) or 0,
                    hasObjectives = hasObjectives,
                    xp = tonumber(q.xp or q.rewardXP) or 0,
                    startedBy = q.startedBy,
                    finishedBy = q.finishedBy,
                }
            end
        end
    end

    return nil
end

local function ExtractBestSpawn(spawns, preferredAreaID, playerPos)
    if type(spawns) ~= "table" then return nil end

    local best = nil
    local bestScore = nil

    local function ConsiderArea(areaID, coordsList)
        if type(coordsList) ~= "table" or #coordsList == 0 then return end
        local uiMapID = API.GetUiMapIDByAreaID(areaID)
        if not uiMapID then return end
        for _, pt in ipairs(coordsList) do
            if type(pt) == "table" and type(pt[1]) == "number" and type(pt[2]) == "number" and pt[1] >= 0 and pt[2] >= 0 then
                local nx = pt[1] / 100
                local ny = pt[2] / 100
                local dist, otherCont = nil, false
                if playerPos then
                    dist, otherCont = API.ComputeDistanceYards(playerPos, uiMapID, nx, ny)
                end

                -- Rankning: närmaste på samma kontinent vinner; föredra preferredAreaID om ingen avståndsinfo finns
                local score
                if dist then
                    score = dist
                elseif otherCont then
                    score = 500000 + ((areaID == preferredAreaID) and 0 or 1000)
                else
                    score = 100000 + ((areaID == preferredAreaID) and 0 or 1000)
                end

                if not best or score < bestScore then
                    bestScore = score
                    best = {
                        areaID = areaID,
                        mapID = uiMapID,
                        x = nx,
                        y = ny,
                        exact = true,
                        distanceYards = dist,
                        otherContinent = otherCont,
                    }
                end
            end
        end
    end

    for areaID, coordsList in pairs(spawns) do
        ConsiderArea(areaID, coordsList)
    end
    return best
end

function DB.IsNpcFriendlyToPlayer(npcID, playerFactionCode)
    if not npcID or not playerFactionCode or not DB.IsAvailable() then return true end
    if DB.backend == "libquestiedb" and DB.lib then
        local npcAPI = DB.lib.Npc or DB.lib.NPC
        if type(npcAPI) == "table" then
            local friendly = SafeLibField(npcAPI, npcID, "friendlyToFaction")
            if type(friendly) == "string" and friendly ~= "" then
                return string.find(friendly, playerFactionCode, 1, true) ~= nil
            end
        end
    end
    return true
end

function DB.GetNpcName(npcID)
    if not npcID or not DB.IsAvailable() then return nil end
    if DB.backend == "libquestiedb" and DB.lib then
        local npcAPI = DB.lib.Npc or DB.lib.NPC
        if type(npcAPI) == "table" then
            return SafeLibField(npcAPI, npcID, "name")
        end
    elseif DB.backend == "questiedb" and DB.questieDB and type(DB.questieDB.GetNPC) == "function" then
        local ok, npc = pcall(DB.questieDB.GetNPC, npcID)
        if ok and type(npc) == "table" then
            return npc.name
        end
    end
    return nil
end

function DB.GetItemMeta(itemID)
    if not itemID or itemID <= 0 or not DB.IsAvailable() then return nil end
    if DB.backend == "libquestiedb" and DB.lib and DB.lib.Item then
        local itemAPI = DB.lib.Item
        local name = SafeLibField(itemAPI, itemID, "name")
        if name and name ~= "" then
            return {
                name = name,
                ilvl = tonumber(SafeLibField(itemAPI, itemID, "itemLevel")) or 0,
                reqLvl = tonumber(SafeLibField(itemAPI, itemID, "requiredLevel")) or 0,
                classID = tonumber(SafeLibField(itemAPI, itemID, "class")) or 0,
                subClassID = tonumber(SafeLibField(itemAPI, itemID, "subClass")) or 0,
            }
        end
    elseif DB.backend == "questiedb" and DB.questieDB and type(DB.questieDB.GetItem) == "function" then
        local ok, it = pcall(DB.questieDB.GetItem, itemID)
        if ok and type(it) == "table" and it.name then
            return {
                name = it.name,
                ilvl = tonumber(it.itemLevel) or 0,
                reqLvl = tonumber(it.requiredLevel) or 0,
                classID = tonumber(it.class) or 0,
                subClassID = tonumber(it.subClass) or 0,
            }
        end
    end
    return nil
end

local starterNpcCache = {}
function DB.GetQuestStarterNpcIDs(questID)
    if not questID or not DB.IsAvailable() then return nil end
    local cached = starterNpcCache[questID]
    if cached ~= nil then
        return cached ~= false and cached or nil
    end

    local sb = nil
    if DB.backend == "libquestiedb" and DB.lib and DB.lib.Quest then
        sb = SafeLibField(DB.lib.Quest, questID, "startedBy")
    elseif DB.backend == "questiedb" and DB.questieDB and type(DB.questieDB.GetQuest) == "function" then
        local ok, q = pcall(DB.questieDB.GetQuest, questID)
        if ok and type(q) == "table" then
            sb = q.startedBy
        end
    end

    local npcList = (type(sb) == "table") and (sb[1] or sb.npcIds or sb.NPC) or nil
    if type(npcList) == "table" and #npcList > 0 then
        starterNpcCache[questID] = npcList
        return npcList
    end
    starterNpcCache[questID] = false
    return nil
end

local eliteInfoCache = {}
function DB.GetQuestEliteInfo(questID)
    if not questID or not DB.IsAvailable() then return nil end
    local cached = eliteInfoCache[questID]
    if cached ~= nil then
        return cached ~= false and cached or nil
    end

    if DB.backend == "libquestiedb" and DB.lib and DB.lib.Quest then
        local qAPI = DB.lib.Quest
        local npcAPI = DB.lib.Npc or DB.lib.NPC
        local itemAPI = DB.lib.Item
        if type(npcAPI) == "table" then
            local objs = SafeLibField(qAPI, questID, "objectives")
            if type(objs) == "table" then
                local function CheckNpcElite(npcID)
                    if type(npcID) ~= "number" or npcID <= 0 then return nil end
                    local rank = tonumber(SafeLibField(npcAPI, npcID, "rank")) or 0
                    -- rank 1 = Elite, 2 = Rare Elite, 3 = Boss (rank 4 = normal Rare)
                    if rank >= 1 and rank <= 3 then
                        local nName = SafeLibField(npcAPI, npcID, "name") or ("NPC #" .. npcID)
                        local minL = tonumber(SafeLibField(npcAPI, npcID, "minLevel")) or 0
                        local maxL = tonumber(SafeLibField(npcAPI, npcID, "maxLevel")) or minL
                        local lvlTxt = (minL > 0 and maxL > minL)
                            and string.format("Lv%d-%d", minL, maxL)
                            or ((maxL > 0) and ("Lv" .. maxL) or "")
                        local label = (lvlTxt ~= "") and string.format("%s (%s Elit)", nName, lvlTxt) or (nName .. " (Elit)")
                        return { isElite = true, npcID = npcID, target = label, maxLevel = maxL }
                    end
                    return nil
                end

                -- 1. Direkta creature-mål: objs[1]
                local creatures = objs[1]
                if type(creatures) == "table" then
                    for _, row in ipairs(creatures) do
                        local npcID = (type(row) == "table") and row[1] or row
                        local hit = CheckNpcElite(npcID)
                        if hit then
                            eliteInfoCache[questID] = hit
                            return hit
                        end
                    end
                end

                -- 2. Item-mål: objs[3] -> kräver att ALLA kontrollerade droppers för ett item-mål är Elite!
                local items = objs[3]
                if type(items) == "table" and type(itemAPI) == "table" then
                    for _, row in ipairs(items) do
                        local itemID = (type(row) == "table") and row[1] or row
                        if type(itemID) == "number" and itemID > 0 then
                            local npcDrops = SafeLibField(itemAPI, itemID, "npcDrops")
                            local objDrops = SafeLibField(itemAPI, itemID, "objectDrops")
                            if type(npcDrops) == "table" and #npcDrops > 0 and (type(objDrops) ~= "table" or #objDrops == 0) then
                                local allElite = true
                                local firstHit = nil
                                for i = 1, math.min(6, #npcDrops) do
                                    local hit = CheckNpcElite(npcDrops[i])
                                    if hit then
                                        if not firstHit then firstHit = hit end
                                    else
                                        allElite = false
                                        break
                                    end
                                end
                                if allElite and firstHit then
                                    eliteInfoCache[questID] = firstHit
                                    return firstHit
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    eliteInfoCache[questID] = false
    return nil
end

function DB.GetEntityLocation(entityType, entityID, preferredAreaID, playerPos)
    if not entityID or not DB.IsAvailable() then return nil end

    local spawns, entityName = nil, nil

    if DB.backend == "libquestiedb" and DB.lib then
        local tableAPI = (entityType == "object") and DB.lib.Object or (DB.lib.Npc or DB.lib.NPC)
        if type(tableAPI) == "table" then
            spawns = SafeLibField(tableAPI, entityID, "spawns")
            entityName = SafeLibField(tableAPI, entityID, "name")
        end
    elseif DB.backend == "questiedb" and DB.questieDB then
        local qdb = DB.questieDB
        if entityType == "object" and type(qdb.GetObject) == "function" then
            local ok, obj = pcall(qdb.GetObject, entityID)
            if ok and type(obj) == "table" then
                spawns = obj.spawns
                entityName = obj.name
            end
        elseif type(qdb.GetNPC) == "function" then
            local ok, npc = pcall(qdb.GetNPC, entityID)
            if ok and type(npc) == "table" then
                spawns = npc.spawns
                entityName = npc.name
            end
        end
    end

    local loc = ExtractBestSpawn(spawns, preferredAreaID, playerPos)
    if loc then
        loc.entityName = entityName
        loc.entityType = entityType
    end
    return loc
end

local function PickCloserLoc(best, cand)
    if not cand then return best end
    if not best then return cand end
    local dBest = best.distanceYards or (best.otherContinent and 500000 or 200000)
    local dCand = cand.distanceYards or (cand.otherContinent and 500000 or 200000)
    if dCand < dBest then
        return cand
    end
    return best
end

function DB.GetQuestLocationFromData(qd, useFinisher, playerPos)
    if not qd then return nil end
    local source = useFinisher and qd.finishedBy or qd.startedBy
    local best = nil
    if type(source) == "table" then
        local npcList = source[1] or source.npcIds or source.NPC
        local objList = source[2] or source.objectIds or source.Object

        if type(npcList) == "table" then
            for _, npcID in ipairs(npcList) do
                local loc = DB.GetEntityLocation("npc", npcID, qd.zoneOrSort, playerPos)
                best = PickCloserLoc(best, loc)
            end
        end
        if type(objList) == "table" then
            for _, objID in ipairs(objList) do
                local loc = DB.GetEntityLocation("object", objID, qd.zoneOrSort, playerPos)
                best = PickCloserLoc(best, loc)
            end
        end
    end

    if best then
        best.targetRole = useFinisher and "Lämna in hos" or "Plocka upp hos"
        return best
    end

    local fallbackMapID = API.GetUiMapIDByAreaID(qd.zoneOrSort)
    if fallbackMapID then
        return { mapID = fallbackMapID, x = 0.5, y = 0.5, exact = false, targetRole = useFinisher and "Lämna in" or "Zon" }
    end
    return nil
end

-- Hämtar närmaste målområde (mobs/objekt/item-drops/triggerEnd) för en PÅGÅENDE aktiv quest!
function DB.GetActiveObjectiveLocation(questID, preferredAreaID, playerPos, logObjectives)
    if not questID or not DB.IsAvailable() then return nil end
    if DB.backend ~= "libquestiedb" or not DB.lib or not DB.lib.Quest then
        return nil
    end

    local q = DB.lib.Quest
    local itemAPI = DB.lib.Item
    local best = nil
    local objData = SafeLibField(q, questID, "objectives")
    local trigger = SafeLibField(q, questID, "triggerEnd")

    -- Bygg en text-lookup av vilka logg-mål som redan är klara (så vi siktar på ej klara mål i första hand)
    local finishedTexts = {}
    if type(logObjectives) == "table" then
        for _, lo in ipairs(logObjectives) do
            if lo.finished and lo.text then
                finishedTexts[string.lower(lo.text)] = true
            end
        end
    end

    local function IsProbablyFinished(name)
        if not name or name == "" then return false end
        local lower = string.lower(name)
        for ft in pairs(finishedTexts) do
            if string.find(ft, lower, 1, true) then
                return true
            end
        end
        return false
    end

    local bestUnfinished = nil
    local bestAny = nil

    local function ConsiderLoc(loc, label, matchText)
        if not loc then return end
        loc.targetRole = "Målområde"
        loc.entityName = label or loc.entityName
        bestAny = PickCloserLoc(bestAny, loc)
        local checkName = matchText or loc.entityName
        if not IsProbablyFinished(checkName) then
            bestUnfinished = PickCloserLoc(bestUnfinished, loc)
        end
    end

    if type(objData) == "table" then
        -- 1. Creature objectives: { {npcID, text, ...}, ... }
        if type(objData[1]) == "table" then
            for _, entry in ipairs(objData[1]) do
                if type(entry) == "table" and type(entry[1]) == "number" then
                    local loc = DB.GetEntityLocation("npc", entry[1], preferredAreaID, playerPos)
                    ConsiderLoc(loc, entry[2] or (loc and loc.entityName))
                end
            end
        end

        -- 2. Object objectives: { {objectID, text, ...}, ... }
        if type(objData[2]) == "table" then
            for _, entry in ipairs(objData[2]) do
                if type(entry) == "table" and type(entry[1]) == "number" then
                    local loc = DB.GetEntityLocation("object", entry[1], preferredAreaID, playerPos)
                    ConsiderLoc(loc, entry[2] or (loc and loc.entityName))
                end
            end
        end

        -- 3. Item objectives: { {itemID, text, ...}, ... } -> slå upp npcDrops / objectDrops!
        if type(objData[3]) == "table" and type(itemAPI) == "table" then
            for _, entry in ipairs(objData[3]) do
                if type(entry) == "table" and type(entry[1]) == "number" then
                    local itemID = entry[1]
                    local itemName = entry[2] or SafeLibField(itemAPI, itemID, "name")
                    local itemDone = itemName and IsProbablyFinished(itemName) or false
                    local npcDrops = SafeLibField(itemAPI, itemID, "npcDrops")
                    if type(npcDrops) == "table" then
                        -- Begränsa till max 8 drop-källor per item för blixtsnabb scan
                        for i = 1, math.min(8, #npcDrops) do
                            local loc = DB.GetEntityLocation("npc", npcDrops[i], preferredAreaID, playerPos)
                            if loc then
                                local lbl = itemName and (itemName .. " (" .. (loc.entityName or "mob") .. ")") or loc.entityName
                                if itemDone then
                                    loc.targetRole = "Målområde"
                                    loc.entityName = lbl
                                    bestAny = PickCloserLoc(bestAny, loc)
                                else
                                    ConsiderLoc(loc, lbl, itemName or loc.entityName)
                                end
                            end
                        end
                    end
                    local objDrops = SafeLibField(itemAPI, itemID, "objectDrops")
                    if type(objDrops) == "table" then
                        for i = 1, math.min(6, #objDrops) do
                            local loc = DB.GetEntityLocation("object", objDrops[i], preferredAreaID, playerPos)
                            if loc then
                                local lbl = itemName and (itemName .. " (" .. (loc.entityName or "objekt") .. ")") or loc.entityName
                                if itemDone then
                                    loc.targetRole = "Målområde"
                                    loc.entityName = lbl
                                    bestAny = PickCloserLoc(bestAny, loc)
                                else
                                    ConsiderLoc(loc, lbl, itemName or loc.entityName)
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 5. Kill-credit objectives: { { {npcID1, ...}, rootNpcID, text }, ... }
        if type(objData[5]) == "table" then
            for _, entry in ipairs(objData[5]) do
                if type(entry) == "table" and type(entry[1]) == "table" then
                    for i = 1, math.min(6, #entry[1]) do
                        local loc = DB.GetEntityLocation("npc", entry[1][i], preferredAreaID, playerPos)
                        ConsiderLoc(loc, entry[3] or (loc and loc.entityName))
                    end
                end
            end
        end
    end

    -- TriggerEnd (t.ex. utforska område / event-punkt)
    if type(trigger) == "table" and type(trigger[2]) == "table" then
        local loc = ExtractBestSpawn(trigger[2], preferredAreaID, playerPos)
        if loc then
            ConsiderLoc(loc, trigger[1] or "Målområde")
        end
    end

    best = bestUnfinished or bestAny
    return best
end

function DB.GetAllQuestIDs()
    local ids = {}
    if not DB.IsAvailable() then
        return ids
    end

    if DB.backend == "libquestiedb" and DB.lib and DB.lib.Quest and type(DB.lib.Quest.GetAllIds) == "function" then
        -- false (default) returnerar den färdiga arrayen { id1, id2, ... } direkt!
        local ok, raw = pcall(DB.lib.Quest.GetAllIds, false)
        if ok and type(raw) == "table" then
            if type(raw[1]) == "number" then
                for i = 1, #raw do
                    local qid = raw[i]
                    if type(qid) == "number" then ids[#ids + 1] = qid end
                end
            else
                for qid, val in pairs(raw) do
                    if type(qid) == "number" and val then
                        ids[#ids + 1] = qid
                    end
                end
            end
            return ids
        end
    end

    if DB.backend == "questiedb" and DB.questieDB and type(DB.questieDB.QuestPointers) == "table" then
        for qid in pairs(DB.questieDB.QuestPointers) do
            if type(qid) == "number" then
                ids[#ids + 1] = qid
            end
        end
    end

    return ids
end

local SORT_CATEGORY_NAMES = {
    [-81] = "Warrior", [-141] = "Paladin", [-261] = "Hunter", [-162] = "Rogue",
    [-262] = "Priest", [-82] = "Shaman", [-161] = "Mage", [-61] = "Warlock",
    [-263] = "Druid", [-304] = "Cooking", [-324] = "First Aid", [-101] = "Fishing",
    [-181] = "Alchemy", [-121] = "Blacksmithing", [-201] = "Engineering",
    [-24] = "Herbalism", [-182] = "Leatherworking", [-264] = "Tailoring",
    [-367] = "Reputation", [-284] = "Special", [-221] = "Treasure Map",
    [-22] = "Seasonal", [-364] = "Darkmoon Faire", [-404] = "Winter Veil",
    [-21] = "Hallow's End", [-369] = "Midsummer", [-370] = "Brewfest",
    [-366] = "Lunar Festival", [-374] = "Noblegarden", [-376] = "Love is in the Air",
}

function DB.ResolveZoneName(zoneOrSort)
    zoneOrSort = tonumber(zoneOrSort) or 0
    if zoneOrSort == 0 then
        return "Okänd zon"
    end
    if zoneOrSort < 0 then
        return SORT_CATEGORY_NAMES[zoneOrSort] or ("Kategori #" .. tostring(-zoneOrSort))
    end
    if DB.zoneLookup and type(DB.zoneLookup.GetLocalizedZoneName) == "function" then
        local ok, name = pcall(DB.zoneLookup.GetLocalizedZoneName, zoneOrSort)
        if ok and name and name ~= "" then
            return name
        end
    end
    local apiName = API.GetZoneNameByAreaID(zoneOrSort)
    if apiName then
        return apiName
    end
    return "Zon #" .. tostring(zoneOrSort)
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

    if DB.IsAvailable() then
        local qd = DB.GetQuestData(questID)
        if qd and qd.name then
            local zoneName = DB.ResolveZoneName(qd.zoneOrSort)
            ns.CacheQuestInfo(questID, qd.name, qd.questLevel, zoneName, qd.xp, "questiedb")
            return qd.name, true
        end
    end

    local title = API.GetTitleForQuestID(questID)
    if title then
        ns.CacheQuestInfo(questID, title, nil, nil, nil, "blizzard")
        return title, true
    end

    return ("Quest #" .. tostring(questID)), false
end

-- ============================================================================
-- Asynchronous Title Request Queue (Throttled)
-- ============================================================================

ns.titleRequestQueue = {}
ns.titleRequestedSet = {}
local titleQueueRunning = false

function ns.QueueQuestTitleLoad(questID)
    if not questID or questID <= 0 then return end
    if ns.titleRequestedSet[questID] then return end
    ns.titleRequestedSet[questID] = true
    ns.titleRequestQueue[#ns.titleRequestQueue + 1] = questID

    if not titleQueueRunning and C_Timer and C_Timer.NewTicker then
        titleQueueRunning = true
        local ticker
        ticker = C_Timer.NewTicker(0.15, function()
            local batch = 0
            while batch < 4 and #ns.titleRequestQueue > 0 do
                local nextID = table.remove(ns.titleRequestQueue, 1)
                API.RequestLoadQuestByID(nextID)
                batch = batch + 1
            end
            if #ns.titleRequestQueue == 0 then
                titleQueueRunning = false
                if ticker then ticker:Cancel() end
            end
        end)
    end
end
