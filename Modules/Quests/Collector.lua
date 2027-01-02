local _, ns = ...

local API = ns.API
local DB = ns.DB
local Collector = ns.Collector

local QData = ns.Data.Quests
local CLASS_SORT_IDS = QData.CLASS_SORT_IDS
local ZERO_XP_MACHINE_QUESTS = QData.ZERO_XP_MACHINE_QUESTS
local TRICKY_REACH_QUESTS = QData.TRICKY_REACH_QUESTS
local EVENT_OR_HOLIDAY_SORTS = QData.EVENT_OR_HOLIDAY_SORTS

Collector.completedList = {}
Collector.completedMap = {}
Collector.activeList = {}
Collector.activeMap = {}
Collector.activeCompleteMap = {}
Collector.activeSummary = {
    totalActive = 0,
    readyCount = 0,
    totalLogXP = 0,
    readyXP = 0,
    playerLevel = 1,
    playerXP = 0,
    playerMaxXP = 1,
    xpRemaining = 0,
}
Collector.recommendations = {}
Collector.recommendationSource = "none"
Collector.zoneSummaries = {}

local issecretvalue = issecretvalue or function() return false end

-- ============================================================================
-- Player Race/Class Helpers
-- ============================================================================

local function GetPlayerRaceAndClassBits()
    local raceBit, classBit = 0, 0
    if UnitRace then
        local _, _, raceID = UnitRace("player")
        if raceID and not issecretvalue(raceID) and type(raceID) == "number" and raceID >= 1 then
            raceBit = (DB.GetPlayerRaceMask and DB.GetPlayerRaceMask(raceID))
                or (2 ^ (raceID - 1))
        end
    end
    if UnitClass then
        local _, _, classID = UnitClass("player")
        if classID and not issecretvalue(classID) and type(classID) == "number" and classID >= 1 and classID <= 31 then
            classBit = (bit and bit.lshift) and bit.lshift(1, classID - 1) or (2 ^ (classID - 1))
        end
    end
    return raceBit, classBit
end

local function IsSingleClassQuest(requiredClasses, zoneOrSort, classBit)
    if zoneOrSort and CLASS_SORT_IDS[zoneOrSort] then
        return true
    end
    local rc = tonumber(requiredClasses) or 0
    if rc <= 0 then return false end
    if classBit and classBit > 0 and rc == classBit then
        return true
    end
    -- Kontrollera om exakt 1 bit är satt (2^k)
    local v = math.floor(rc)
    while v > 1 and (v % 2 == 0) do
        v = math.floor(v / 2)
    end
    return v == 1
end

-- ============================================================================
-- 1. Completed Quests Scanner
-- ============================================================================

function Collector.ScanCompleted()
    local ids, idMap = API.GetCompletedQuestIDs()
    local list = {}
    local charMeta = ns.charDB and ns.charDB.completedMeta or {}
    local questCache = ns.globalDB and ns.globalDB.questCache or {}
    local playerPos = API.GetPlayerWorldPos()

    for _, questID in ipairs(ids) do
        local name, hasName = ns.GetBestQuestName(questID)
        local cached = questCache[questID]
        local meta = charMeta[questID]

        local mapID = cached and cached.mapID or nil
        local x = cached and cached.x or nil
        local y = cached and cached.y or nil
        local zone = (cached and cached.zone) or ""
        if not mapID and zone ~= "" then
            mapID = API.GetUiMapIDByZoneName(zone)
        end

        local distYards, otherCont = nil, false
        if mapID then
            distYards, otherCont = API.ComputeDistanceYards(playerPos, mapID, x, y)
        end

        list[#list + 1] = {
            questID = questID,
            name = name,
            hasName = hasName,
            level = (cached and cached.level) or 0,
            zone = zone,
            completedAt = (meta and meta.completedAt) or 0,
            xpEarned = (meta and meta.xpEarned) or (cached and cached.xp) or 0,
            mapID = mapID,
            x = x,
            y = y,
            hasExactCoords = (mapID ~= nil and x ~= nil and y ~= nil and (x > 0 or y > 0)),
            distanceYards = distYards,
            otherContinent = otherCont,
        }
    end

    Collector.completedList = list
    Collector.completedMap = idMap

    if ns.charDB then
        ns.charDB.lastScan = time and time() or 0
        ns.charDB.lastKnownCompletedCount = #list
    end

    return list
end

function Collector.RecordTurnIn(questID, xpReward)
    if not questID or questID <= 0 then return end
    local name = ns.GetBestQuestName(questID)
    local level = UnitLevel and UnitLevel("player") or 0
    local zone = GetRealZoneText and GetRealZoneText() or ""
    local pPos = API.GetPlayerWorldPos()
    xpReward = tonumber(xpReward) or 0

    ns.CacheQuestInfo(
        questID, name, nil, zone,
        xpReward > 0 and xpReward or nil, "turnin",
        pPos and pPos.mapID or nil, pPos and pPos.x or nil, pPos and pPos.y or nil
    )

    if ns.charDB then
        ns.charDB.completedMeta[questID] = {
            completedAt = time and time() or 0,
            xpEarned = xpReward,
            levelAtTurnIn = level,
        }
    end
end

function Collector.RecordAccepted(questID)
    if not questID or questID <= 0 then return end
    local name = ns.GetBestQuestName(questID)
    local zone = GetRealZoneText and GetRealZoneText() or ""
    local pPos = API.GetPlayerWorldPos()
    ns.CacheQuestInfo(
        questID, name, nil, zone, nil, "accepted",
        pPos and pPos.mapID or nil, pPos and pPos.x or nil, pPos and pPos.y or nil
    )
end

-- ============================================================================
-- 2. Active Quests & XP Analyzer
-- ============================================================================

function Collector.ScanActive()
    local rawEntries = API.GetQuestLogEntries()
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    local playerXP = UnitXP and UnitXP("player") or 0
    local playerMaxXP = UnitXPMax and UnitXPMax("player") or 1
    if playerMaxXP <= 0 then playerMaxXP = 1 end
    local playerPos = API.GetPlayerWorldPos()

    local list = {}
    local activeMap = {}
    local activeCompleteMap = {}
    local totalLogXP = 0
    local readyXP = 0
    local readyCount = 0
    local decayRiskCount = 0
    local decayRiskLossXP = 0
    local readyDecayCount = 0
    local readyDecayLossXP = 0
    local safeDropCount = 0

    -- För-pass: bygg komplett activeMap + activeCompleteMap innan TraceChain körs
    for _, entry in ipairs(rawEntries) do
        if entry.questID then
            activeMap[entry.questID] = true
            if entry.isComplete then
                activeCompleteMap[entry.questID] = true
            end
        end
    end
    Collector.activeMap = activeMap
    Collector.activeCompleteMap = activeCompleteMap

    for _, entry in ipairs(rawEntries) do
        local qid = entry.questID

        local exactXP = API.GetQuestRewardXP(qid)
        if exactXP <= 0 and DB.IsAvailable() and DB.GetExactQuestXP then
            exactXP = DB.GetExactQuestXP(qid, playerLevel) or 0
        end
        local xp = exactXP
        local xpEstimated = false

        if xp <= 0 then
            local cached = ns.globalDB and ns.globalDB.questCache[qid]
            if cached and cached.xp and cached.xp > 0 then
                if cached.xpPlayerLevel and cached.xpPlayerLevel ~= playerLevel and (entry.level or 0) > 0 and ns.GetXPDiffFactor then
                    local oldF = ns.GetXPDiffFactor(entry.level, cached.xpPlayerLevel)
                    local newF = ns.GetXPDiffFactor(entry.level, playerLevel)
                    xp = (oldF > 0) and math.floor(cached.xp * (newF / oldF) + 0.5) or cached.xp
                else
                    xp = cached.xp
                end
                xpEstimated = (cached.xpSource == "estimated")
            else
                xp = ns.EstimateQuestXP(entry.level, playerLevel)
                xpEstimated = true
            end
        end

        -- Hitta bästa kartposition:
        -- * KLAR quest -> Inlämnings-NPC (finishedBy) först!
        -- * PÅGÅENDE quest -> Närmaste ej klara målområde (objectives/itemDrops/triggerEnd) först!
        local loc = nil
        local targetName = nil
        local targetRole = nil
        local qd = DB.IsAvailable() and DB.GetQuestData(qid) or nil
        local qs = DB.IsAvailable() and DB.GetQuestScalars(qid) or nil

        if entry.isComplete then
            if qd then
                loc = DB.GetQuestLocationFromData(qd, true, playerPos)
            end
            if not loc or not loc.exact then
                local blizzLoc = API.GetActiveQuestMapLocation(qid)
                if blizzLoc then
                    loc = blizzLoc
                    loc.targetRole = "Lämna in"
                end
            end
        else
            if DB.IsAvailable() then
                loc = DB.GetActiveObjectiveLocation(qid, qd and qd.zoneOrSort or nil, playerPos, entry.objectives)
            end
            if not loc or not loc.exact then
                local blizzLoc = API.GetActiveQuestMapLocation(qid)
                if blizzLoc and blizzLoc.exact then
                    loc = blizzLoc
                    loc.targetRole = "Målområde"
                end
            end
            if not loc and qd then
                loc = DB.GetQuestLocationFromData(qd, false, playerPos)
            end
        end

        if not loc then
            local cached = ns.globalDB and ns.globalDB.questCache[qid]
            if cached and cached.mapID then
                loc = { mapID = cached.mapID, x = cached.x, y = cached.y, exact = (cached.x ~= nil and cached.y ~= nil) }
            else
                local zMapID = API.GetUiMapIDByZoneName(entry.zone)
                if zMapID then
                    loc = { mapID = zMapID, x = 0.5, y = 0.5, exact = false }
                end
            end
        end

        if loc then
            targetName = loc.entityName
            targetRole = loc.targetRole or (entry.isComplete and "Lämna in hos" or "Målområde")
        end

        local tagInfo = API.GetQuestTagInfo and API.GetQuestTagInfo(qid) or nil
        local eliteInfo = DB.GetQuestEliteInfo and DB.GetQuestEliteInfo(qid) or nil
        local isDungeon = (qd and DB.IsDungeonArea(qd.zoneOrSort))
            or (qs and qs.questFlags and qs.questFlags > 0 and Collector.HasBitOverlap(qs.questFlags, 64))
            or (tagInfo and tagInfo.isDungeon)
            or false
        local dungeonName = nil
        if isDungeon then
            dungeonName = (qd and DB.GetDungeonName(qd.zoneOrSort))
                or (qs and DB.GetDungeonName(qs.zoneOrSort))
                or (entry.zone and entry.zone ~= "" and entry.zone)
                or nil
        end
        local isElite = (not isDungeon) and ((tagInfo and tagInfo.isElite) or (eliteInfo and eliteInfo.isElite) or false)
        local isGroup = isDungeon or isElite or ((entry.suggestedGroup or 0) > 1)
            or (tagInfo and tagInfo.isGroup)
            or (qs and qs.questFlags and qs.questFlags > 0 and Collector.HasBitOverlap(qs.questFlags, 32))
            or false
        local questTag = (tagInfo and tagInfo.tagName and tagInfo.tagName ~= "") and tagInfo.tagName
            or (isDungeon and "Dungeon" or (isElite and "Elite" or (isGroup and "Group" or "")))
        local eliteTarget = eliteInfo and eliteInfo.target or nil

        local mapID = loc and loc.mapID or nil
        local lx = loc and loc.x or nil
        local ly = loc and loc.y or nil
        local distYards, otherCont = nil, false
        if mapID then
            distYards, otherCont = API.ComputeDistanceYards(playerPos, mapID, lx, ly)
        end

        ns.CacheQuestInfo(
            qid, entry.title, entry.level, entry.zone,
            not xpEstimated and xp or nil, "questlog",
            mapID, (loc and loc.exact) and lx or nil, (loc and loc.exact) and ly or nil
        )

        local chainStepsLeft = 1
        local chainTotalXP = xp
        local chainPreview = nil
        local chainStepIndex = 1
        local chainTotalSteps = 1
        if DB.IsAvailable() then
            local raceBit, classBit = GetPlayerRaceAndClassBits()
            local chain, cXP, curIdx, remSteps = Collector.TraceChain(qid, playerLevel, Collector.completedMap, activeMap, raceBit, classBit)
            if #chain > 1 then
                chainStepsLeft = remSteps or #chain
                chainTotalXP = cXP
                chainPreview = chain
                chainStepIndex = curIdx or 1
                chainTotalSteps = #chain
            end
        end

        totalLogXP = totalLogXP + xp
        if entry.isComplete then
            readyXP = readyXP + xp
            readyCount = readyCount + 1
        end

        local progressText
        if entry.isComplete then
            progressText = "KLAR"
        elseif entry.isFailed then
            progressText = "MISSLYCKAD"
        elseif entry.numTotal > 0 then
            progressText = string.format("%d/%d mål", entry.numDone, entry.numTotal)
        else
            progressText = "Pågår"
        end

        local willDecay, decayNextXP, decayXPLoss, decayCurPct, decayNextPct = false, xp, 0, 100, 100
        if ns.GetXPDecayOnNextLevel and xp > 0 and (entry.level or 0) > 0 then
            willDecay, decayNextXP, decayXPLoss, decayCurPct, decayNextPct = ns.GetXPDecayOnNextLevel(entry.level, playerLevel, xp)
        end
        if willDecay and decayXPLoss > 0 then
            decayRiskCount = decayRiskCount + 1
            decayRiskLossXP = decayRiskLossXP + decayXPLoss
            if entry.isComplete then
                readyDecayCount = readyDecayCount + 1
                readyDecayLossXP = readyDecayLossXP + decayXPLoss
            end
        end

        local _, playerClassBit = GetPlayerRaceAndClassBits()
        local isClassQuest = qd and IsSingleClassQuest(qd.requiredClasses, qd.zoneOrSort, playerClassBit) or false
        local safeToDrop = false
        local dropScore = 0
        local dropReason = ""
        if not entry.isComplete and not isClassQuest and chainStepsLeft <= 1 and (entry.numDone or 0) == 0 then
            local reasons = {}
            local lvlDiff = playerLevel - (entry.level or playerLevel)
            if otherCont then
                dropScore = dropScore + 40
                reasons[#reasons + 1] = "Annan kontinent"
            end
            if lvlDiff >= 8 then
                dropScore = dropScore + 45
                reasons[#reasons + 1] = string.format("Grå/låg (Lv %d)", entry.level or 0)
            elseif lvlDiff >= 6 then
                dropScore = dropScore + 20
                reasons[#reasons + 1] = "Reducerad XP"
            end
            if (isDungeon or isGroup) and Collector.GetSoloMode and Collector.GetSoloMode() ~= "all" then
                dropScore = dropScore + 35
                reasons[#reasons + 1] = isDungeon and "Dungeon (solo-läge)" or "Grupp-quest"
            elseif isDungeon then
                dropScore = dropScore + 20
                reasons[#reasons + 1] = "Dungeon-quest"
            end
            if distYards and distYards >= 4500 then
                dropScore = dropScore + 25
                reasons[#reasons + 1] = string.format("Långt bort (%.1fk yd)", distYards / 1000)
            end
            if xp > 0 and xp < (playerMaxXP * 0.025) then
                dropScore = dropScore + 20
                reasons[#reasons + 1] = "Låg XP (<2.5% lvl)"
            end
            if dropScore >= 40 then
                safeToDrop = true
                dropReason = table.concat(reasons, " + ")
                safeDropCount = safeDropCount + 1
            end
        end

        list[#list + 1] = {
            questID = qid,
            title = entry.title,
            level = entry.level,
            zone = entry.zone,
            xp = xp,
            xpEstimated = xpEstimated,
            pctOfLevel = (xp / playerMaxXP) * 100,
            willDecayOnDing = willDecay,
            decayNextXP = decayNextXP,
            decayXPLoss = decayXPLoss,
            decayCurPct = decayCurPct,
            decayNextPct = decayNextPct,
            isClassQuest = isClassQuest,
            safeToDrop = safeToDrop,
            dropScore = dropScore,
            dropReason = dropReason,
            isComplete = entry.isComplete,
            isFailed = entry.isFailed,
            progressText = progressText,
            objectives = entry.objectives,
            chainStepsLeft = chainStepsLeft,
            chainTotalSteps = chainTotalSteps,
            chainStepIndex = chainStepIndex,
            chainTotalXP = chainTotalXP,
            chainPreview = chainPreview,
            mapID = mapID,
            x = lx,
            y = ly,
            hasExactCoords = (loc and loc.exact) and true or false,
            npcName = targetName,
            targetName = targetName,
            targetRole = targetRole,
            isDungeon = isDungeon,
            dungeonName = dungeonName,
            isGroup = isGroup,
            isElite = isElite,
            questTag = questTag,
            suggestedGroup = entry.suggestedGroup or 0,
            eliteTarget = eliteTarget,
            distanceYards = distYards,
            estTravelSec = API.EstimateTravelSeconds and API.EstimateTravelSeconds(distYards, otherCont, playerLevel) or nil,
            otherContinent = otherCont,
            clusterSize = 1,
            clusterTotalXP = xp,
            clusterPeers = nil,
        }
    end

    Collector.activeList = list
    Collector.activeMap = activeMap
    Collector.activeCompleteMap = activeCompleteMap
    Collector.BuildActiveClusters()
    Collector.activeSummary = {
        totalActive = #list,
        questCap = ns.QUEST_LOG_CAP or 40,
        readyCount = readyCount,
        totalLogXP = totalLogXP,
        readyXP = readyXP,
        decayRiskCount = decayRiskCount,
        decayRiskLossXP = decayRiskLossXP,
        readyDecayCount = readyDecayCount,
        readyDecayLossXP = readyDecayLossXP,
        safeDropCount = safeDropCount,
        playerLevel = playerLevel,
        playerXP = playerXP,
        playerMaxXP = playerMaxXP,
        xpRemaining = math.max(0, playerMaxXP - playerXP),
        pctLogOfLevel = (totalLogXP / playerMaxXP) * 100,
        pctReadyOfLevel = (readyXP / playerMaxXP) * 100,
    }

    return list, Collector.activeSummary
end

-- ============================================================================
-- 3. Recommended Next Quests & Quest Chains
-- ============================================================================

function Collector.ScanRecommendations()
    local recs = {}
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    local playerPos = API.GetPlayerWorldPos()
    local settings = ns.globalDB and ns.globalDB.settings or {}
    local minOffset = settings.recMinLevelOffset or -5
    local maxOffset = settings.recMaxLevelOffset or 3
    local ignoreLevelFilter = settings.recIgnoreLevelFilter and true or false
    local currentZoneName = GetRealZoneText and GetRealZoneText() or ""

    local minLevel = math.max(1, playerLevel + minOffset)
    local maxLevel = playerLevel + maxOffset

    if DB.IsAvailable() then
        Collector.recommendationSource = DB.GetBackendLabel()
        local allIDs = DB.GetAllQuestIDs()
        local raceBit, classBit = GetPlayerRaceAndClassBits()
        local completedMap = Collector.completedMap
        local activeMap = Collector.activeMap
        local hiddenMap = (ns.charDB and ns.charDB.hiddenQuests) or {}
        local unavailMap = (ns.charDB and ns.charDB.unavailableQuests) or {}
        local engagedNpcMap = Collector.BuildEngagedNpcMap(completedMap, activeMap)
        local playerSkills = Collector.BuildPlayerSkillsMap()
        local factionGroup = UnitFactionGroup and UnitFactionGroup("player") or nil
        local playerFactionCode = (factionGroup == "Alliance") and "A" or ((factionGroup == "Horde") and "H" or nil)
        Collector.EnsureReverseChainIndex(raceBit, classBit, playerFactionCode)
        local playerMapID = playerPos and playerPos.mapID or API.GetPlayerMapID()
        local stats = { total = #allIDs, levelOk = 0, raceClassOk = 0, prereqOk = 0, chainsFound = 0, nearbyFound = 0, bypassedBreadcrumbs = 0 }

        Collector.skippedBreadcrumbs = {}
        local newlyNotifiedInZone = {}

        for _, qid in ipairs(allIDs) do
            local isActiveQuest = activeMap[qid] and true or false
            if isActiveQuest and unavailMap[qid] then
                unavailMap[qid] = nil
            end
            if not completedMap[qid] and not hiddenMap[qid] and (isActiveQuest or not unavailMap[qid]) then
                local isActiveComplete = Collector.activeCompleteMap[qid] and true or false
                local qs = DB.GetQuestScalars(qid)
                if qs and qs.name and not ZERO_XP_MACHINE_QUESTS[qid] then
                    local isSpecialBlocked = (qs.specialFlags and qs.specialFlags > 0)
                    local isHolidayOrEvent = (qs.zoneOrSort and EVENT_OR_HOLIDAY_SORTS[qs.zoneOrSort]) and true or false
                    local reqLvl = qs.requiredLevel or 0
                    local maxReqLvl = qs.requiredMaxLevel or 0
                    local qLvl = qs.questLevel or 0
                    if qLvl == -1 then
                        qLvl = playerLevel
                    elseif qLvl <= 0 then
                        qLvl = (reqLvl > 0) and reqLvl or playerLevel
                    end

                    local levelPass = ignoreLevelFilter
                        or (reqLvl <= playerLevel
                            and (maxReqLvl == 0 or playerLevel <= maxReqLvl)
                            and qLvl >= minLevel and qLvl <= maxLevel)

                    if (isActiveQuest or ((not isSpecialBlocked) and (not isHolidayOrEvent))) and levelPass then
                        stats.levelOk = stats.levelOk + 1
                        if Collector.HasBitOverlap(qs.requiredRaces, raceBit) and Collector.HasBitOverlap(qs.requiredClasses, classBit) then
                            stats.raceClassOk = stats.raceClassOk + 1
                            local qd = DB.GetQuestData(qid)
                            if qd and (isActiveQuest or Collector.ArePrereqsMet(qd, completedMap, activeMap, playerSkills, playerFactionCode)) then
                                stats.prereqOk = stats.prereqOk + 1
                                local zoneName = DB.ResolveZoneName(qs.zoneOrSort)
                                local tagInfo = API.GetQuestTagInfo and API.GetQuestTagInfo(qid) or nil
                                local eliteInfo = DB.GetQuestEliteInfo and DB.GetQuestEliteInfo(qid) or nil
                                local isDungeon = DB.IsDungeonArea(qs.zoneOrSort)
                                    or (qs.questFlags and qs.questFlags > 0 and Collector.HasBitOverlap(qs.questFlags, 64))
                                    or (tagInfo and tagInfo.isDungeon)
                                    or false
                                local dungeonName = isDungeon and (DB.GetDungeonName(qs.zoneOrSort) or zoneName) or nil
                                local isElite = (not isDungeon) and ((tagInfo and tagInfo.isElite) or (eliteInfo and eliteInfo.isElite) or false)
                                local isGroup = isDungeon or isElite
                                    or (tagInfo and tagInfo.isGroup)
                                    or (qs.questFlags and qs.questFlags > 0 and Collector.HasBitOverlap(qs.questFlags, 32))
                                    or false
                                local questTag = (tagInfo and tagInfo.tagName and tagInfo.tagName ~= "") and tagInfo.tagName
                                    or (isDungeon and "Dungeon" or (isElite and "Elite" or (isGroup and "Group" or "")))
                                local eliteTarget = eliteInfo and eliteInfo.target or nil

                                local loc = nil
                                if isActiveQuest and not isActiveComplete then
                                    loc = DB.GetActiveObjectiveLocation(qid, qs.zoneOrSort, playerPos, nil)
                                end
                                if not loc then
                                    loc = DB.GetQuestLocationFromData(qd, isActiveComplete, playerPos)
                                end
                                local mapID = loc and loc.mapID or nil
                                local lx = loc and loc.x or nil
                                local ly = loc and loc.y or nil
                                local distYards, otherCont = nil, false
                                if mapID then
                                    distYards, otherCont = API.ComputeDistanceYards(playerPos, mapID, lx, ly)
                                end

                                local isInCurrentZone = (playerMapID ~= nil and mapID == playerMapID)
                                    or (currentZoneName ~= "" and zoneName == currentZoneName)
                                local isNearby = isInCurrentZone or (distYards ~= nil and distYards <= 1500)

                                local isBypassedBc, targetNpcID, engagedQID = false, nil, nil
                                if not isActiveQuest then
                                    isBypassedBc, targetNpcID, engagedQID = Collector.CheckBypassedBreadcrumb(qd, engagedNpcMap)
                                end

                                if isBypassedBc then
                                    stats.bypassedBreadcrumbs = stats.bypassedBreadcrumbs + 1
                                    local targetNpcName = (DB.GetNpcName and DB.GetNpcName(targetNpcID)) or ("NPC #" .. tostring(targetNpcID or 0))
                                    local skippedRec = {
                                        questID = qid,
                                        name = qd.name,
                                        npcName = (loc and loc.entityName) or "",
                                        targetNpcName = targetNpcName,
                                        zone = (mapID and API.GetMapName(mapID)) or zoneName,
                                        isInCurrentZone = isInCurrentZone,
                                        engagedQuestID = engagedQID,
                                        reason = "bypassed_breadcrumb",
                                    }
                                    Collector.skippedBreadcrumbs[qid] = skippedRec
                                    if isInCurrentZone and not Collector._notifiedBreadcrumbs[qid] then
                                        Collector._notifiedBreadcrumbs[qid] = true
                                        newlyNotifiedInZone[#newlyNotifiedInZone + 1] = skippedRec
                                    end
                                else
                                    local isPureBc = (not isActiveQuest) and Collector.IsPureBreadcrumbQuest(qd) or false
                                    local startNpcs = Collector.ExtractNpcList(qd.startedBy)
                                    local singleStarterNpcID = (startNpcs and #startNpcs == 1 and not Collector.HasNonNpcStarter(qd.startedBy))
                                        and startNpcs[1] or nil

                                    local chain, chainTotalXP, curStepIdx, remSteps = Collector.TraceChain(qid, playerLevel, completedMap, activeMap, raceBit, classBit)
                                    local curStepRec = chain[curStepIdx] or chain[1]
                                    local singleXP = curStepRec and curStepRec.xp or ns.EstimateQuestXP(qLvl, playerLevel)
                                    local isEst = (curStepRec == nil) or (curStepRec.isEstimated and true or false)

                                    if isPureBc and isEst and singleXP > 0 then
                                        local bcXP = math.max(10, math.floor((singleXP * 0.10) / 5 + 0.5) * 5)
                                        local delta = singleXP - bcXP
                                        singleXP = bcXP
                                        if curStepRec then
                                            curStepRec.xp = bcXP
                                        end
                                        chainTotalXP = math.max(bcXP, (chainTotalXP or bcXP) - delta)
                                    end

                                    if #chain > 1 then
                                        stats.chainsFound = stats.chainsFound + 1
                                    end
                                    if isNearby and not isActiveQuest then
                                        stats.nearbyFound = stats.nearbyFound + 1
                                    end

                                    local trickyInfo = TRICKY_REACH_QUESTS[qid]
                                    local needsSpeedJump = (not isActiveQuest) and trickyInfo and (playerLevel < (trickyInfo.minMountLevel or 40)) or false

                                    recs[#recs + 1] = {
                                        questID = qid,
                                        name = qd.name,
                                        level = qLvl,
                                        requiredLevel = reqLvl,
                                        zone = (mapID and API.GetMapName(mapID)) or zoneName,
                                        questXP = singleXP,
                                        xpEstimated = isEst,
                                        chainLength = #chain,
                                        chainStepIndex = curStepIdx or 1,
                                        chainStepsLeft = remSteps or #chain,
                                        chainTotalXP = chainTotalXP,
                                        chain = chain,
                                        hasPrereq = (qd.preQuestSingle ~= nil or qd.preQuestGroup ~= nil),
                                        isBreadcrumb = isPureBc,
                                        requiresSpeedJump = needsSpeedJump,
                                        trickyReason = trickyInfo and trickyInfo.reason or nil,
                                        singleStarterNpcID = singleStarterNpcID,
                                        isClassQuest = IsSingleClassQuest(qs.requiredClasses, qs.zoneOrSort, classBit),
                                        isDungeon = isDungeon,
                                        dungeonName = dungeonName,
                                        isGroup = isGroup,
                                        isElite = isElite,
                                        questTag = questTag,
                                        eliteTarget = eliteTarget,
                                        isActive = isActiveQuest,
                                        isComplete = isActiveComplete,
                                        tooHighRequiredLevel = (reqLvl > playerLevel) and true or false,
                                        mapID = mapID,
                                        x = lx,
                                        y = ly,
                                        hasExactCoords = (loc and loc.exact) and true or false,
                                        npcName = loc and loc.entityName or nil,
                                        targetRole = loc and loc.targetRole or nil,
                                        distanceYards = distYards,
                                        otherContinent = otherCont,
                                        isInCurrentZone = isInCurrentZone,
                                        isNearby = isNearby,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end

        Collector.lastRecStats = stats
        Collector.recommendations = recs
        Collector.AnalyzeObjectiveOverlaps(playerPos)
        Collector.BuildZoneSummaries()

        if #newlyNotifiedInZone > 0 then
            local names = {}
            for _, sb in ipairs(newlyNotifiedInZone) do
                names[#names + 1] = string.format("|cffffffff%s|r (#%d -> %s)", sb.name or "?", sb.questID or 0, sb.targetNpcName or "mål-NPC")
            end
            ns.Print(string.format(
                "|cffffbb44Notis:|r Döljer %d redan passerad%s hänvisningsquest i %s (du har redan tagit/gjort quests hos mål-NPC:n): %s",
                #newlyNotifiedInZone,
                (#newlyNotifiedInZone == 1) and "" or "e",
                currentZoneName ~= "" and currentZoneName or "din zon",
                table.concat(names, ", ")
            ))
        end

        return recs, Collector.recommendationSource
    end

    Collector.recommendationSource = "Blizzard C_QuestLine"
    if C_QuestLine and C_QuestLine.GetAvailableQuestLines then
        local mapID = API.GetPlayerMapID()
        if mapID then
            local zoneName = API.GetMapName(mapID) or currentZoneName or "Nuvarande zon"
            local ok, lines = pcall(C_QuestLine.GetAvailableQuestLines, mapID)
            if ok and type(lines) == "table" then
                for _, line in ipairs(lines) do
                    local qlID = line.questLineID
                    local firstQID = line.questID
                    local lineName = line.questLineName or line.questName or ("Quest-serie #" .. tostring(qlID or firstQID or 0))
                    local chain = {}
                    local remainingCount = 0
                    local doneCount = 0

                    if qlID and C_QuestLine.GetQuestLineQuests then
                        local okQ, qids = pcall(C_QuestLine.GetQuestLineQuests, qlID)
                        if okQ and type(qids) == "table" then
                            for _, qid in ipairs(qids) do
                                local isDone = Collector.completedMap[qid] or API.IsQuestCompleted(qid)
                                local qName = ns.GetBestQuestName(qid)
                                local estXP = ns.EstimateQuestXP(playerLevel, playerLevel)
                                chain[#chain + 1] = {
                                    questID = qid,
                                    name = qName,
                                    level = playerLevel,
                                    xp = estXP,
                                    isEstimated = true,
                                    isCompleted = isDone,
                                }
                                if isDone then
                                    doneCount = doneCount + 1
                                else
                                    remainingCount = remainingCount + 1
                                end
                            end
                        end
                    end

                    if remainingCount == 0 and firstQID and not Collector.completedMap[firstQID] then
                        remainingCount = 1
                        chain[1] = {
                            questID = firstQID,
                            name = line.questName or ns.GetBestQuestName(firstQID),
                            level = playerLevel,
                            xp = ns.EstimateQuestXP(playerLevel, playerLevel),
                            isEstimated = true,
                            isCompleted = false,
                        }
                    end

                    if remainingCount > 0 then
                        local estSingle = ns.EstimateQuestXP(playerLevel, playerLevel)
                        local lx = line.x
                        local ly = line.y
                        local hasExact = (type(lx) == "number" and type(ly) == "number" and (lx > 0 or ly > 0))
                        local distYards, otherCont = API.ComputeDistanceYards(playerPos, mapID, hasExact and lx or 0.5, hasExact and ly or 0.5)

                        recs[#recs + 1] = {
                            questID = firstQID or (chain[1] and chain[1].questID) or 0,
                            name = lineName,
                            level = playerLevel,
                            requiredLevel = 0,
                            zone = zoneName,
                            questXP = estSingle,
                            xpEstimated = true,
                            chainLength = remainingCount,
                            chainTotalXP = estSingle * remainingCount,
                            chain = chain,
                            doneInLine = doneCount,
                            mapID = mapID,
                            x = hasExact and lx or 0.5,
                            y = hasExact and ly or 0.5,
                            hasExactCoords = hasExact,
                            distanceYards = distYards,
                            otherContinent = otherCont,
                            isInCurrentZone = true,
                            isNearby = true,
                        }
                    end
                end
            end
        end
    end

    Collector.recommendations = recs
    Collector.AnalyzeObjectiveOverlaps(playerPos)
    Collector.BuildZoneSummaries()
    return recs, Collector.recommendationSource
end

-- ============================================================================
-- Full Refresh
-- ============================================================================

function Collector.RefreshAll()
    Collector.ScanCompleted()
    Collector.ScanActive()
    Collector.ScanRecommendations()
    if ns.Gear and ns.Gear.Scan then
        ns.Gear.Scan()
    end
    if ns.Professions and ns.Professions.Scan then
        ns.Professions.Scan()
    end
    Collector.BuildAutoRoute(6)
    Collector.BuildDungeonPacks()
    Collector.WriteMCPSnapshot()
end
