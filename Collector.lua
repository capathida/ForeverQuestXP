local _, ns = ...

local API = ns.API
local DB = ns.DB
local Collector = ns.Collector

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
Collector.skippedBreadcrumbs = {}
Collector._notifiedBreadcrumbs = {}
Collector._lastDialog = { npcID = nil, time = 0 }

-- ============================================================================
-- 53-bit Safe Bitmask Helpers (Stödjer Forever-raser på bit 32/33 som Skyborne!)
-- ============================================================================

local function HasBitOverlap(mask, playerBit)
    if not mask or mask == 0 or not playerBit or playerBit == 0 then
        return true
    end
    -- Stöd för Skyborne på legacy Classic-quests utan uppdaterad bit 32/33
    if playerBit == 4294967296 and mask == 77 then return true end
    if playerBit == 8589934592 and mask == 178 then return true end

    -- Ren 53-bitars Lua-kontroll (undviker 32-bitars trunkering i bit.band!)
    local a, b = mask, playerBit
    if a < 0 or b < 0 then
        return true
    end
    while a > 0 and b > 0 do
        if (a % 2 == 1) and (b % 2 == 1) then
            return true
        end
        a = math.floor(a / 2)
        b = math.floor(b / 2)
    end
    return false
end

local IsSecret = issecretvalue or function() return false end

local function GetPlayerRaceAndClassBits()
    local raceBit, classBit = 0, 0
    if UnitRace then
        local _, _, raceID = UnitRace("player")
        if raceID and not IsSecret(raceID) and type(raceID) == "number" and raceID >= 1 then
            raceBit = (DB.GetPlayerRaceMask and DB.GetPlayerRaceMask(raceID))
                or (2 ^ (raceID - 1))
        end
    end
    if UnitClass then
        local _, _, classID = UnitClass("player")
        if classID and not IsSecret(classID) and type(classID) == "number" and classID >= 1 and classID <= 31 then
            classBit = (bit and bit.lshift) and bit.lshift(1, classID - 1) or (2 ^ (classID - 1))
        end
    end
    return raceBit, classBit
end

local CLASS_SORT_IDS = {
    [-81] = true, [-141] = true, [-261] = true, [-162] = true,
    [-262] = true, [-82] = true, [-161] = true, [-61] = true, [-263] = true,
}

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

-- 0-XP / maskin-varianter som inte är riktiga XP-quests (t.ex. Sparklematic 5200 i Gnomeregan)
local ZERO_XP_MACHINE_QUESTS = {
    [2951] = true, [2952] = true, [2953] = true,
    [4601] = true, [4602] = true, [4603] = true, [4604] = true, [4605] = true, [4606] = true,
}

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
-- Chain Tracer Helper (QuestieDB)
-- ============================================================================

Collector.reverseChainIndex = nil

function Collector.EnsureReverseChainIndex(raceBit, classBit, playerFactionCode)
    if Collector.reverseChainIndex then return Collector.reverseChainIndex end
    local rev = {}
    if not DB.IsAvailable() or not DB.lib or not DB.lib.Quest then
        return rev
    end
    local allIDs = DB.GetAllQuestIDs()
    local q = DB.lib.Quest
    local function SafeQField(fn, qid)
        if type(fn) ~= "function" then return nil end
        local ok, v = pcall(fn, qid)
        return ok and v or nil
    end
    for _, qid in ipairs(allIDs) do
        local qs = DB.GetQuestScalars(qid)
        if qs and HasBitOverlap(qs.requiredRaces, raceBit) and HasBitOverlap(qs.requiredClasses, classBit) then
            local nq = SafeQField(q.nextQuestInChain, qid)
            local bcFor = SafeQField(q.breadcrumbForQuestId, qid) or 0
            if nq and (bcFor or 0) == 0 then
                local sb = SafeQField(q.startedBy, qid)
                local npcList = (type(sb) == "table") and (sb[1] or sb.npcIds or sb.NPC) or nil
                local objList = (type(sb) == "table") and (sb[2] or sb.objectIds or sb.Object) or nil
                local friendly = (type(objList) == "table" and #objList > 0)
                if not friendly and type(npcList) == "table" and #npcList > 0 then
                    for _, nid in ipairs(npcList) do
                        if DB.IsNpcFriendlyToPlayer(nid, playerFactionCode) then
                            friendly = true
                            break
                        end
                    end
                end
                if friendly then
                    local nextList = (type(nq) == "table") and nq or { nq }
                    for _, nxt in ipairs(nextList) do
                        if type(nxt) == "number" and nxt > 0 and nxt ~= qid then
                            rev[nxt] = rev[nxt] or {}
                            rev[nxt][#rev[nxt] + 1] = qid
                        end
                    end
                end
            end
        end
    end
    Collector.reverseChainIndex = rev
    return rev
end

local CUSTOM_PREREQ_FIXES = {
    [88757] = { 87318 }, -- Accessories of the Lost kräver Hearts of the Lost
    [88758] = { 88757 }, -- Sentiments of the Lost kräver Accessories of the Lost
}

local TRICKY_REACH_QUESTS = {
    [647] = { minMountLevel = 40, reason = "Kräver mount (Lv40), Swiftness Potion eller Slow Fall för att hoppa ner till Foggy MacKreel under Thandol Span!" },
}

local function TraceChain(currentQuestID, playerLevel, completedMap, activeMap, raceBit, classBit)
    local chain = {}
    local remainingXP = 0
    local remainingSteps = 0
    local currentStepIndex = 1
    local visited = {}

    local function BuildStepRecord(qid, isCurrent)
        local qs = DB.GetQuestScalars and DB.GetQuestScalars(qid) or DB.GetQuestData(qid)
        if not qs then return nil end

        local cached = ns.globalDB and ns.globalDB.questCache[qid]
        local xp = 0
        local isEst = true
        if qs.xp and qs.xp > 0 then
            xp = qs.xp
            isEst = false
        elseif cached and cached.xp and cached.xp > 0 then
            xp = cached.xp
            isEst = false
        else
            xp = ns.EstimateQuestXP(qs.questLevel > 0 and qs.questLevel or qs.requiredLevel, playerLevel)
            isEst = true
        end

        local isDone = completedMap[qid] and true or false
        return {
            questID = qid,
            name = qs.name or ("Quest #" .. qid),
            level = qs.questLevel,
            xp = xp,
            isEstimated = isEst,
            isCompleted = isDone,
            isActive = activeMap[qid] and true or false,
            isComplete = Collector.activeCompleteMap[qid] and true or false,
            isCurrent = isCurrent and true or false,
        }
    end

    -- 1. Gå bakåt till början av quest-serien (via preQuestSingle / preQuestGroup)
    local ancestors = {}
    local visitedBack = { [currentQuestID] = true }
    local cursor = currentQuestID
    for _ = 1, 15 do
        local qd = DB.GetQuestData(cursor)
        if not qd then break end

        local prevID = nil
        local function PickPrev(idList)
            if type(idList) ~= "table" then return nil end
            local fallback = nil
            for _, pid in ipairs(idList) do
                if type(pid) == "number" and pid > 0 and not visitedBack[pid] then
                    local pScalars = DB.GetQuestScalars and DB.GetQuestScalars(pid) or DB.GetQuestData(pid)
                    if pScalars
                        and HasBitOverlap(pScalars.requiredRaces, raceBit)
                        and HasBitOverlap(pScalars.requiredClasses, classBit)
                    then
                        if completedMap[pid] then
                            return pid -- Föredra exakt den väg spelaren har gjort!
                        elseif not fallback then
                            fallback = pid
                        end
                    end
                end
            end
            return fallback
        end

        prevID = PickPrev(qd.preQuestSingle) or PickPrev(qd.preQuestGroup)
        if not prevID and CUSTOM_PREREQ_FIXES[cursor] then
            prevID = PickPrev(CUSTOM_PREREQ_FIXES[cursor])
        end
        if not prevID and Collector.reverseChainIndex and Collector.reverseChainIndex[cursor] then
            prevID = PickPrev(Collector.reverseChainIndex[cursor])
        end
        if not prevID then break end

        visitedBack[prevID] = true
        table.insert(ancestors, 1, prevID)
        cursor = prevID
    end

    -- Lägg in alla tidigare steg i kronologisk ordning
    for _, aid in ipairs(ancestors) do
        visited[aid] = true
        local rec = BuildStepRecord(aid, false)
        if rec then
            chain[#chain + 1] = rec
            if not rec.isCompleted then
                remainingXP = remainingXP + rec.xp
                remainingSteps = remainingSteps + 1
            end
        end
    end

    -- 2. Gå framåt från nuvarande quest till slutet av serien
    local function StepForward(qid, depth, isCurrent)
        if not qid or qid <= 0 or depth > 20 or visited[qid] then
            return
        end
        visited[qid] = true

        local rec = BuildStepRecord(qid, isCurrent)
        if not rec then return end

        chain[#chain + 1] = rec
        if isCurrent then
            currentStepIndex = #chain
        end
        if not rec.isCompleted then
            remainingXP = remainingXP + rec.xp
            remainingSteps = remainingSteps + 1
        end

        local nextCandidates = DB.GetChainChildren and DB.GetChainChildren(qid) or nil
        if nextCandidates and #nextCandidates > 0 then
            local bestNext = nil
            local bestScore = -1
            for _, nextID in ipairs(nextCandidates) do
                if not visited[nextID] then
                    local nsData = DB.GetQuestScalars and DB.GetQuestScalars(nextID) or DB.GetQuestData(nextID)
                    if nsData
                        and HasBitOverlap(nsData.requiredRaces, raceBit)
                        and HasBitOverlap(nsData.requiredClasses, classBit)
                        and ((nsData.specialFlags or 0) % 2 == 0)
                    then
                        local score = (nsData.xp and nsData.xp > 0) and nsData.xp or ns.EstimateQuestXP(nsData.questLevel, playerLevel)
                        if not completedMap[nextID] then
                            score = score + 100000 -- Föredra ogjorda fortsättningar
                        end
                        if score > bestScore then
                            bestScore = score
                            bestNext = nextID
                        end
                    end
                end
            end
            if bestNext then
                StepForward(bestNext, depth + 1, false)
            end
        end
    end

    StepForward(currentQuestID, 1, true)
    return chain, remainingXP, currentStepIndex, remainingSteps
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
            or (qs and qs.questFlags and qs.questFlags > 0 and HasBitOverlap(qs.questFlags, 64))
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
            or (qs and qs.questFlags and qs.questFlags > 0 and HasBitOverlap(qs.questFlags, 32))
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
            local chain, cXP, curIdx, remSteps = TraceChain(qid, playerLevel, Collector.completedMap, activeMap, raceBit, classBit)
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

        local progressText = ""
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

-- Grupperar aktiva quests vars mål/inlämning ligger inom 400 yd från varandra ("Gör ihop"!)
function Collector.BuildActiveClusters()
    local list = Collector.activeList or {}
    local worldCoords = {}

    for i, q in ipairs(list) do
        if q.hasExactCoords and q.mapID and q.x and q.y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
            local nx = (q.x > 1) and (q.x / 100) or q.x
            local ny = (q.y > 1) and (q.y / 100) or q.y
            local okW, contID, wp = pcall(C_Map.GetWorldPosFromMapPos, q.mapID, CreateVector2D(nx, ny))
            if okW and contID and wp then
                worldCoords[i] = { contID = contID, x = wp.x, y = wp.y }
            end
        end
    end

    local CLUSTER_RADIUS = 400
    local bestCluster = nil

    for i, q1 in ipairs(list) do
        local wc1 = worldCoords[i]
        if wc1 then
            local peers = {}
            local totalXP = q1.xp or 0
            local unfinishedInCluster = q1.isComplete and 0 or 1
            for j, q2 in ipairs(list) do
                if i ~= j and worldCoords[j] and worldCoords[j].contID == wc1.contID then
                    local dx = worldCoords[j].x - wc1.x
                    local dy = worldCoords[j].y - wc1.y
                    local dist = math.sqrt(dx * dx + dy * dy)
                    if dist <= CLUSTER_RADIUS then
                        peers[#peers + 1] = {
                            questID = q2.questID,
                            title = q2.title,
                            xp = q2.xp or 0,
                            isComplete = q2.isComplete,
                            distYards = math.floor(dist + 0.5),
                        }
                        totalXP = totalXP + (q2.xp or 0)
                        if not q2.isComplete then
                            unfinishedInCluster = unfinishedInCluster + 1
                        end
                    end
                end
            end

            if #peers > 0 then
                table.sort(peers, function(a, b) return a.distYards < b.distYards end)
                q1.clusterSize = 1 + #peers
                q1.clusterTotalXP = totalXP
                q1.clusterPeers = peers

                if unfinishedInCluster >= 2 then
                    if not bestCluster or totalXP > bestCluster.totalXP then
                        bestCluster = {
                            count = 1 + #peers,
                            zone = q1.zone,
                            totalXP = totalXP,
                            leadTitle = q1.title,
                        }
                    end
                end
            end
        end
    end

    Collector.bestActiveCluster = bestCluster
end

-- ============================================================================
-- 3. Recommended Next Quests & Quest Chains
-- ============================================================================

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

local function BuildPlayerSkillsMap()
    local skills = {}
    if GetProfessions and GetProfessionInfo then
        local ok, p1, p2, arch, fish, cook, fa = pcall(GetProfessions)
        if ok then
            local rawSlots = { p1, p2, arch, fish, cook, fa }
            for i = 1, 6 do
                local idx = rawSlots[i]
                if type(idx) == "number" then
                    local okI, _, _, rank, _, _, _, skillLine = pcall(GetProfessionInfo, idx)
                    if okI and type(skillLine) == "number" and skillLine > 0 then
                        skills[skillLine] = tonumber(rank) or 1
                    end
                end
            end
        end
    end
    return skills
end

local function PlayerKnowsSpell(spellID)
    if not spellID or spellID <= 0 then return false end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, res = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok then return res and true or false end
    end
    if IsPlayerSpell then
        local ok, res = pcall(IsPlayerSpell, spellID)
        if ok and res then return true end
    end
    if IsSpellKnown then
        local ok, res = pcall(IsSpellKnown, spellID)
        if ok and res then return true end
    end
    return false
end

local function GetPlayerFactionStanding(factionID)
    if not factionID or factionID <= 0 then return nil end
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local ok, data = pcall(C_Reputation.GetFactionDataByID, factionID)
        if ok and type(data) == "table" and type(data.currentStanding) == "number" then
            return data.currentStanding
        end
    end
    if GetFactionInfoByID then
        local ok, _, _, _, _, _, earnedValue = pcall(GetFactionInfoByID, factionID)
        if ok and type(earnedValue) == "number" then
            return earnedValue
        end
    end
    return nil
end

local function PlayerHasItem(itemID)
    if not itemID or itemID <= 0 then return false end
    if C_Item and C_Item.GetItemCount then
        local ok, cnt = pcall(C_Item.GetItemCount, itemID)
        if ok and type(cnt) == "number" then return cnt > 0 end
    end
    if GetItemCount then
        local ok, cnt = pcall(GetItemCount, itemID)
        if ok and type(cnt) == "number" then return cnt > 0 end
    end
    return false
end

local function HasObtainableStarter(qd, playerFactionCode)
    local sb = qd.startedBy
    if type(sb) ~= "table" then
        return false
    end

    local npcList = sb[1] or sb.npcIds or sb.NPC
    local objList = sb[2] or sb.objectIds or sb.Object
    local itemList = sb[3] or sb.itemIds or sb.Item

    local hasNpc = (type(npcList) == "table" and #npcList > 0)
    local hasObj = (type(objList) == "table" and #objList > 0)
    local hasItem = (type(itemList) == "table" and #itemList > 0)

    if not hasNpc and not hasObj and not hasItem then
        return false
    end

    -- Om questen har NPC-startare, måste minst en NPC vara vänlig mot spelarens fraktion!
    if hasNpc then
        local anyFriendly = false
        for _, npcID in ipairs(npcList) do
            if DB.IsNpcFriendlyToPlayer(npcID, playerFactionCode) then
                anyFriendly = true
                break
            end
        end
        if anyFriendly then
            return true
        end
    end

    if hasObj then
        return true
    end

    -- Om questen ENDAST startas av ett droppat item: visa bara om spelaren faktiskt har itemet i väskan!
    if hasItem then
        for _, itemID in ipairs(itemList) do
            if PlayerHasItem(itemID) then
                return true
            end
        end
    end

    return false
end

local function ArePrereqsMet(qd, completedMap, activeMap, playerSkills, playerFactionCode)
    activeMap = activeMap or {}

    if not HasObtainableStarter(qd, playerFactionCode) then
        return false
    end

    if qd.exclusiveTo then
        for _, exID in ipairs(qd.exclusiveTo) do
            if completedMap[exID] or activeMap[exID] then
                return false
            end
        end
    end

    -- nextQuestInChain: gör denna quest otillgänglig om nästa steg redan är aktivt eller klart
    if qd.nextQuestInChain then
        for _, nextID in ipairs(qd.nextQuestInChain) do
            if completedMap[nextID] or activeMap[nextID] then
                return false
            end
        end
    end

    -- Breadcrumb vars målquest redan är aktivt eller avklarat går inte att ta upp
    if qd.breadcrumbForQuestId and qd.breadcrumbForQuestId > 0 then
        if completedMap[qd.breadcrumbForQuestId] or activeMap[qd.breadcrumbForQuestId] then
            return false
        end
    end

    -- availableUntilCompleted: slutar erbjudas när den angivna questen är klar
    if qd.availableUntilCompleted and qd.availableUntilCompleted > 0 then
        if completedMap[qd.availableUntilCompleted] then
            return false
        end
    end

    -- availableStartingWith: kräver att angiven quest är aktiv eller klar
    if qd.availableStartingWith and qd.availableStartingWith > 0 then
        if not completedMap[qd.availableStartingWith] and not activeMap[qd.availableStartingWith] then
            return false
        end
    end

    -- disabledByQuest: tillfälligt inaktiverad medan angiven quest är aktiv
    if qd.disabledByQuest and qd.disabledByQuest > 0 then
        if activeMap[qd.disabledByQuest] then
            return false
        end
    end

    -- parentQuest: måste vara aktiv i questloggen
    if qd.parentQuest and qd.parentQuest > 0 then
        if not activeMap[qd.parentQuest] then
            return false
        end
    end

    -- Yrkeskrav (t.ex. Alchemy, Blacksmithing, Leatherworking, Fishing...)
    if qd.requiredSkill and type(qd.requiredSkill) == "table" and qd.requiredSkill[1] then
        local reqSkillID = qd.requiredSkill[1]
        local reqSkillRank = tonumber(qd.requiredSkill[2]) or 1
        local myRank = playerSkills and playerSkills[reqSkillID] or 0
        if myRank < reqSkillRank then
            return false
        end
    end

    if qd.requiredSpecialization and qd.requiredSpecialization > 0 then
        if not PlayerKnowsSpell(qd.requiredSpecialization) then
            return false
        end
    end

    -- Spell-krav (positivt = måste kunna spell, negativt = får EJ kunna spell)
    if qd.requiredSpell and qd.requiredSpell ~= 0 then
        if qd.requiredSpell > 0 then
            if not PlayerKnowsSpell(qd.requiredSpell) then
                return false
            end
        else
            if PlayerKnowsSpell(-qd.requiredSpell) then
                return false
            end
        end
    end

    -- Reputation-krav
    if qd.requiredMinRep and type(qd.requiredMinRep) == "table" and qd.requiredMinRep[1] then
        local standing = GetPlayerFactionStanding(qd.requiredMinRep[1])
        if not standing or standing < (tonumber(qd.requiredMinRep[2]) or 0) then
            return false
        end
    end
    if qd.requiredMaxRep and type(qd.requiredMaxRep) == "table" and qd.requiredMaxRep[1] then
        local standing = GetPlayerFactionStanding(qd.requiredMaxRep[1])
        if standing and standing >= (tonumber(qd.requiredMaxRep[2]) or 0) then
            return false
        end
    end

    if qd.preQuestSingle and #qd.preQuestSingle > 0 then
        local anyDone = false
        for _, preID in ipairs(qd.preQuestSingle) do
            if preID > 0 then
                if completedMap[preID] then anyDone = true; break end
            else
                local absID = -preID
                if completedMap[absID] or activeMap[absID] then anyDone = true; break end
            end
        end
        if not anyDone then
            return false
        end
    end

    if CUSTOM_PREREQ_FIXES[qd.questID] then
        for _, reqPreID in ipairs(CUSTOM_PREREQ_FIXES[qd.questID]) do
            if not completedMap[reqPreID] then
                return false
            end
        end
    end

    if qd.preQuestGroup and #qd.preQuestGroup > 0 then
        for _, preID in ipairs(qd.preQuestGroup) do
            if preID > 0 then
                if not completedMap[preID] then return false end
            else
                local absID = -preID
                if not completedMap[absID] and not activeMap[absID] then return false end
            end
        end
    elseif (not qd.preQuestSingle or #qd.preQuestSingle == 0) and Collector.reverseChainIndex and Collector.reverseChainIndex[qd.questID] then
        -- Bakåtlänkad kedjekontroll: om en tidigare quest (ej breadcrumb) pekar framåt via nextQuestInChain
        local revList = Collector.reverseChainIndex[qd.questID]
        local anyRevDone = false
        local hasBlockingRev = false
        for _, revPreID in ipairs(revList) do
            local revQd = DB.GetQuestData(revPreID)
            if revQd and not Collector.IsPureBreadcrumbQuest(revQd) then
                hasBlockingRev = true
                if completedMap[revPreID] then
                    anyRevDone = true
                    break
                end
            end
        end
        if hasBlockingRev and not anyRevDone then
            return false
        end
    end

    return true
end

-- ============================================================================
-- Breadcrumb-detektering & Live NPC-verifiering (döljer ej tillgängliga quests)
-- ============================================================================

local function ExtractNpcList(entityTable)
    if type(entityTable) ~= "table" then return nil end
    local list = entityTable[1] or entityTable.npcIds or entityTable.NPC
    if type(list) == "table" and #list > 0 then
        return list
    end
    return nil
end

local function HasNonNpcStarter(startedBy)
    if type(startedBy) ~= "table" then return false end
    local objList = startedBy[2] or startedBy.objectIds or startedBy.Object
    local itemList = startedBy[3] or startedBy.itemIds or startedBy.Item
    if type(objList) == "table" and #objList > 0 then return true end
    if type(itemList) == "table" and #itemList > 0 then return true end
    return false
end

function Collector.IsPureBreadcrumbQuest(qd)
    if not qd then return false end
    if qd.hasObjectives then return false end
    if (qd.sourceItemId or 0) > 0 then return false end
    if qd.preQuestSingle and #qd.preQuestSingle > 0 then return false end
    if CUSTOM_PREREQ_FIXES[qd.questID] then return false end

    if qd.preQuestGroup and #qd.preQuestGroup > 0 then return false end
    if HasNonNpcStarter(qd.startedBy) then return false end

    local startNpcs = ExtractNpcList(qd.startedBy)
    local finishNpcs = ExtractNpcList(qd.finishedBy)
    if not startNpcs or not finishNpcs then return false end

    local startSet = {}
    for _, nid in ipairs(startNpcs) do
        startSet[nid] = true
    end
    for _, nid in ipairs(finishNpcs) do
        if startSet[nid] then
            return false
        end
    end
    return true
end

local function BuildEngagedNpcMap(completedMap, activeMap)
    local engaged = {}
    if not DB.GetQuestStarterNpcIDs then return engaged end

    -- Prioritera aktiva quests (ger tydligast referens-ID i notiser)
    for qid in pairs(activeMap or {}) do
        local npcs = DB.GetQuestStarterNpcIDs(qid)
        if npcs then
            for _, nid in ipairs(npcs) do
                if not engaged[nid] then
                    engaged[nid] = qid
                end
            end
        end
    end
    for qid in pairs(completedMap or {}) do
        local npcs = DB.GetQuestStarterNpcIDs(qid)
        if npcs then
            for _, nid in ipairs(npcs) do
                if not engaged[nid] then
                    engaged[nid] = qid
                end
            end
        end
    end
    return engaged
end

local function CheckBypassedBreadcrumb(qd, engagedNpcMap)
    if not Collector.IsPureBreadcrumbQuest(qd) or not engagedNpcMap then
        return false, nil, nil
    end
    local finishNpcs = ExtractNpcList(qd.finishedBy)
    if not finishNpcs then return false, nil, nil end
    for _, targetNpcID in ipairs(finishNpcs) do
        local engagedQID = engagedNpcMap[targetNpcID]
        if engagedQID then
            return true, targetNpcID, engagedQID
        end
    end
    return false, nil, nil
end

function Collector.GetAutoFilteredCount()
    local count = 0
    if ns.charDB and type(ns.charDB.unavailableQuests) == "table" then
        for _ in pairs(ns.charDB.unavailableQuests) do
            count = count + 1
        end
    end
    for _, sb in pairs(Collector.skippedBreadcrumbs or {}) do
        if sb.isInCurrentZone then
            count = count + 1
        end
    end
    return count
end

local function ExtractNpcIdFromUnit(unit)
    if not UnitGUID then return nil end
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or not guid or (issecretvalue and issecretvalue(guid)) or type(guid) ~= "string" then return nil end
    local npcID = string.match(guid, "^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    return npcID and tonumber(npcID) or nil
end

local function NormalizeTitle(str)
    if type(str) ~= "string" then return "" end
    local cleaned = string.gsub(str, "|c%x%x%x%x%x%x%x%x", "")
    cleaned = string.gsub(cleaned, "|r", "")
    cleaned = string.match(cleaned, "^%s*(.-)%s*$") or ""
    return string.lower(cleaned)
end

function Collector.VerifyNpcDialog(eventType)
    if not ns.charDB then return false end
    local npcID = ExtractNpcIdFromUnit("npc")
    if not npcID then return false end

    local npcName = (UnitName and UnitName("npc")) or (DB.GetNpcName and DB.GetNpcName(npcID)) or ("NPC #" .. npcID)
    local now = (GetTime and GetTime()) or 0
    local offeredIDs = {}
    local offeredTitles = {}
    local isCompleteList = false

    if eventType == "GOSSIP_SHOW" then
        isCompleteList = true
        Collector._lastDialog = { npcID = npcID, time = now }
        if C_GossipInfo and C_GossipInfo.GetAvailableQuests then
            local ok, list = pcall(C_GossipInfo.GetAvailableQuests)
            if ok and type(list) == "table" then
                for _, q in ipairs(list) do
                    if q.questID and q.questID > 0 then
                        offeredIDs[q.questID] = true
                    end
                    if q.title and q.title ~= "" then
                        offeredTitles[NormalizeTitle(q.title)] = true
                    end
                end
            end
        elseif GetGossipAvailableQuests then
            local ok, raw = pcall(function() return { GetGossipAvailableQuests() } end)
            if ok and type(raw) == "table" then
                for i = 1, #raw, 7 do
                    if type(raw[i]) == "string" and raw[i] ~= "" then
                        offeredTitles[NormalizeTitle(raw[i])] = true
                    end
                end
            end
        end
    elseif eventType == "QUEST_GREETING" then
        isCompleteList = true
        Collector._lastDialog = { npcID = npcID, time = now }
        local numAvail = (GetNumAvailableQuests and GetNumAvailableQuests()) or 0
        for i = 1, numAvail do
            if GetAvailableTitle then
                local okT, title = pcall(GetAvailableTitle, i)
                if okT and type(title) == "string" and title ~= "" then
                    offeredTitles[NormalizeTitle(title)] = true
                end
            end
            if GetAvailableQuestInfo then
                local okQ, _, _, _, _, qid = pcall(GetAvailableQuestInfo, i)
                if okQ and type(qid) == "number" and qid > 0 then
                    offeredIDs[qid] = true
                end
            end
        end
    elseif eventType == "QUEST_DETAIL" then
        local qid = (GetQuestID and GetQuestID()) or 0
        local title = (GetTitleText and GetTitleText()) or ""
        if qid and qid > 0 then
            offeredIDs[qid] = true
        end
        if title ~= "" then
            offeredTitles[NormalizeTitle(title)] = true
        end
        -- Bara komplett lista om WoW hoppade direkt till QUEST_DETAIL (dvs. inte öppnad via GOSSIP/GREETING från samma NPC)
        local fromSameDialog = (Collector._lastDialog.npcID == npcID)
            and ((GossipFrame and GossipFrame:IsShown()) or (now - (Collector._lastDialog.time or 0)) <= 30.0)
        if not fromSameDialog then
            isCompleteList = true
        end
    end

    ns.charDB.unavailableQuests = ns.charDB.unavailableQuests or {}
    local unavailMap = ns.charDB.unavailableQuests
    local changed = false

    -- 1. Om NPC:n nu erbjuder en tidigare dold quest -> återställ den automatiskt!
    for qid, meta in pairs(unavailMap) do
        local matched = offeredIDs[qid]
            or (type(meta) == "table" and meta.name and offeredTitles[NormalizeTitle(meta.name)])
        if matched then
            local qName = (type(meta) == "table" and meta.name) or ("Quest #" .. qid)
            unavailMap[qid] = nil
            changed = true
            ns.Print(string.format(
                "|cff44dd66Notis:|r |cffffd166%s|r erbjuder nu |cffffffff%s|r (#%d) igen – återställd i dina tips!",
                npcName, qName, qid
            ))
        end
    end

    -- 2. Jämför vad ForeverQuestXP trodde denna NPC skulle erbjuda mot vad servern faktiskt erbjöd
    if isCompleteList and #(Collector.recommendations or {}) > 0 then
        local newlyHidden = {}
        for _, rec in ipairs(Collector.recommendations) do
            if not rec.isActive and not rec.isComplete and not rec.tooHighRequiredLevel
                and rec.singleStarterNpcID == npcID
                and not unavailMap[rec.questID]
            then
                local offered = offeredIDs[rec.questID] or offeredTitles[NormalizeTitle(rec.name)]
                if not offered then
                    unavailMap[rec.questID] = {
                        name = rec.name or ("Quest #" .. rec.questID),
                        npcID = npcID,
                        npcName = npcName,
                        zone = rec.zone or "",
                        reason = "npc_not_offered",
                        detectedAt = time and time() or 0,
                    }
                    newlyHidden[#newlyHidden + 1] = rec
                    changed = true
                end
            end
        end

        for _, rec in ipairs(newlyHidden) do
            ns.Print(string.format(
                "|cffffbb44Notis:|r |cffffd166%s|r erbjuder inte |cffffffff%s|r (#%d) just nu (troligen redan passerad hänvisningsquest eller ouppfyllt serverkrav) – dold automatiskt från tips & listor! (|cffffffff/fqxp unhide|r för att återställa)",
                npcName, rec.name or ("Quest #" .. rec.questID), rec.questID
            ))
        end
    end

    if changed then
        Collector.ScanRecommendations()
        if Collector.BuildAutoRoute then
            Collector.BuildAutoRoute(6)
        end
        Collector.WriteMCPSnapshot()
    end
    return changed
end

function Collector.ScanRecommendations()
    local recs = {}
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    local playerPos = API.GetPlayerWorldPos()
    local settings = ns.globalDB and ns.globalDB.settings or {}
    local minOffset = settings.recMinLevelOffset or -5
    local maxOffset = settings.recMaxLevelOffset or 3
    local ignoreLevelFilter = settings.recIgnoreLevelFilter and true or false
    local currentZoneOnly = settings.recCurrentZoneOnly and true or false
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
        local engagedNpcMap = BuildEngagedNpcMap(completedMap, activeMap)
        local playerSkills = BuildPlayerSkillsMap()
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
                        if HasBitOverlap(qs.requiredRaces, raceBit) and HasBitOverlap(qs.requiredClasses, classBit) then
                            stats.raceClassOk = stats.raceClassOk + 1
                            local qd = DB.GetQuestData(qid)
                            if qd and (isActiveQuest or ArePrereqsMet(qd, completedMap, activeMap, playerSkills, playerFactionCode)) then
                                stats.prereqOk = stats.prereqOk + 1
                                local zoneName = DB.ResolveZoneName(qs.zoneOrSort)
                                local tagInfo = API.GetQuestTagInfo and API.GetQuestTagInfo(qid) or nil
                                local eliteInfo = DB.GetQuestEliteInfo and DB.GetQuestEliteInfo(qid) or nil
                                local isDungeon = DB.IsDungeonArea(qs.zoneOrSort)
                                    or (qs.questFlags and qs.questFlags > 0 and HasBitOverlap(qs.questFlags, 64))
                                    or (tagInfo and tagInfo.isDungeon)
                                    or false
                                local dungeonName = isDungeon and (DB.GetDungeonName(qs.zoneOrSort) or zoneName) or nil
                                local isElite = (not isDungeon) and ((tagInfo and tagInfo.isElite) or (eliteInfo and eliteInfo.isElite) or false)
                                local isGroup = isDungeon or isElite
                                    or (tagInfo and tagInfo.isGroup)
                                    or (qs.questFlags and qs.questFlags > 0 and HasBitOverlap(qs.questFlags, 32))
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
                                    isBypassedBc, targetNpcID, engagedQID = CheckBypassedBreadcrumb(qd, engagedNpcMap)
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
                                    local startNpcs = ExtractNpcList(qd.startedBy)
                                    local singleStarterNpcID = (startNpcs and #startNpcs == 1 and not HasNonNpcStarter(qd.startedBy))
                                        and startNpcs[1] or nil

                                    local chain, chainTotalXP, curStepIdx, remSteps = TraceChain(qid, playerLevel, completedMap, activeMap, raceBit, classBit)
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
-- 3b. Objective Overlap Analyzer ("Missade quests innan du beger dig ut!")
-- ============================================================================

function Collector.AnalyzeObjectiveOverlaps(playerPos)
    local activeList = Collector.activeList or {}
    local recs = Collector.recommendations or {}
    local playerMapID = (playerPos and playerPos.mapID) or API.GetPlayerMapID()

    -- Samla världskoordinater för alla pågående aktiva quests + vilka kartor de ligger på
    local activePoints = {}
    local relevantMapIDs = {}
    if playerMapID then
        relevantMapIDs[playerMapID] = true
    end

    for _, aq in ipairs(activeList) do
        if aq.mapID then
            relevantMapIDs[aq.mapID] = true
        end
        if not aq.isComplete and aq.hasExactCoords and aq.mapID and aq.x and aq.y
            and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D
        then
            local nx = (aq.x > 1) and (aq.x / 100) or aq.x
            local ny = (aq.y > 1) and (aq.y / 100) or aq.y
            local okW, contID, wp = pcall(C_Map.GetWorldPosFromMapPos, aq.mapID, CreateVector2D(nx, ny))
            if okW and contID and wp then
                activePoints[#activePoints + 1] = {
                    questID = aq.questID,
                    title = aq.title,
                    mapID = aq.mapID,
                    contID = contID,
                    x = wp.x,
                    y = wp.y,
                }
            end
        end
    end

    local OVERLAP_RADIUS = 500
    local missedOverlapCount = 0
    local missedOverlapXP = 0

    for _, rec in ipairs(recs) do
        rec.overlapsActive = false
        rec.overlapActiveList = nil
        rec.objDistanceYards = nil
        rec.effectiveDistanceYards = rec.distanceYards

        -- Räkna bara ut målområde för quests i spelarens nuvarande zon eller samma zon som aktiva quests (snabbt!)
        if not rec.isActive and DB.IsAvailable() and rec.mapID and relevantMapIDs[rec.mapID] then
            local objLoc = DB.GetActiveObjectiveLocation(rec.questID, nil, playerPos, nil)
            if objLoc and objLoc.exact and objLoc.mapID and objLoc.x and objLoc.y then
                rec.objMapID = objLoc.mapID
                rec.objX = objLoc.x
                rec.objY = objLoc.y
                rec.objName = objLoc.entityName

                local oDist, oOtherCont = API.ComputeDistanceYards(playerPos, objLoc.mapID, objLoc.x, objLoc.y)
                rec.objDistanceYards = oDist
                if oDist and (not rec.effectiveDistanceYards or oDist < rec.effectiveDistanceYards) then
                    rec.effectiveDistanceYards = oDist
                end
                if playerMapID and objLoc.mapID == playerMapID then
                    rec.isInCurrentZone = true
                end

                -- Kolla om detta ej tagna quests målområde överlappar någon aktiv quests målområde inom 500 yd!
                if #activePoints > 0 and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
                    local nx = (objLoc.x > 1) and (objLoc.x / 100) or objLoc.x
                    local ny = (objLoc.y > 1) and (objLoc.y / 100) or objLoc.y
                    local okW, contID, wp = pcall(C_Map.GetWorldPosFromMapPos, objLoc.mapID, CreateVector2D(nx, ny))
                    if okW and contID and wp then
                        local matches = {}
                        for _, ap in ipairs(activePoints) do
                            if ap.contID == contID then
                                local dx = wp.x - ap.x
                                local dy = wp.y - ap.y
                                local d = math.sqrt(dx * dx + dy * dy)
                                if d <= OVERLAP_RADIUS then
                                    matches[#matches + 1] = {
                                        title = ap.title,
                                        distYards = math.floor(d + 0.5),
                                    }
                                end
                            end
                        end
                        if #matches > 0 then
                            table.sort(matches, function(a, b) return a.distYards < b.distYards end)
                            rec.overlapsActive = true
                            rec.overlapActiveList = matches
                            local pLvl = (UnitLevel and UnitLevel("player")) or 1
                            if not rec.tooHighRequiredLevel and not rec.isBreadcrumb and not rec.requiresSpeedJump
                                and ((rec.level or 0) <= (pLvl + 3))
                                and not Collector.IsHiddenBySoloMode(rec) then
                                missedOverlapCount = missedOverlapCount + 1
                                missedOverlapXP = missedOverlapXP + (rec.questXP or 0)
                            end
                        end
                    end
                end
            end
        end
    end

    Collector.missedOverlapSummary = {
        count = missedOverlapCount,
        totalXP = missedOverlapXP,
    }
end

-- ============================================================================
-- 4. Best Zones Aggregator & Smart Coach
-- ============================================================================

function Collector.GetSoloMode()
    local s = ns.globalDB and ns.globalDB.settings
    if not s then return "all" end
    if s.soloMode == "solo_only" or s.soloMode == "no_dungeons" or s.soloMode == "all" then
        return s.soloMode
    end
    return s.hideDungeons and "no_dungeons" or "all"
end

function Collector.IsHiddenBySoloMode(item)
    if not item then return false end
    local mode = Collector.GetSoloMode()
    if mode == "no_dungeons" then
        return item.isDungeon and true or false
    elseif mode == "solo_only" then
        return (item.isDungeon or item.isGroup or item.isElite) and true or false
    end
    return false
end

function Collector.BuildZoneSummaries()
    local byZone = {}
    local playerMaxXP = (Collector.activeSummary and Collector.activeSummary.playerMaxXP) or (UnitXPMax and UnitXPMax("player")) or 1
    if playerMaxXP <= 0 then playerMaxXP = 1 end

    -- Räkna aktiva quests per zon
    local activePerZone = {}
    for _, aq in ipairs(Collector.activeList) do
        local z = aq.zone or "Okänd zon"
        activePerZone[z] = (activePerZone[z] or 0) + 1
    end

    for _, rec in ipairs(Collector.recommendations) do
        local z = rec.zone or "Okänd zon"
        if z ~= "" and z ~= "Okänd zon" and not Collector.IsHiddenBySoloMode(rec) then
            local bucket = byZone[z]
            if not bucket then
                bucket = {
                    zone = z,
                    mapID = rec.mapID,
                    x = rec.x,
                    y = rec.y,
                    questCount = 0,
                    availableCount = 0,
                    activeCount = activePerZone[z] or 0,
                    chainCount = 0,
                    classQuestCount = 0,
                    totalQuestXP = 0,
                    totalChainXP = 0,
                    minLevel = 999,
                    maxLevel = 0,
                    minDistance = nil,
                    otherContinent = rec.otherContinent,
                    isCurrentZone = rec.isInCurrentZone and true or false,
                    topQuests = {},
                    _seenInChain = {},
                }
                byZone[z] = bucket
            end

            bucket.questCount = bucket.questCount + 1
            if not rec.isActive then
                bucket.availableCount = bucket.availableCount + 1
            end
            if rec.chainLength and rec.chainLength >= 2 then
                bucket.chainCount = bucket.chainCount + 1
            end
            if rec.isClassQuest then
                bucket.classQuestCount = bucket.classQuestCount + 1
            end
            if rec.isInCurrentZone then
                bucket.isCurrentZone = true
            end

            -- Undvik att dubbelräkna samma quest-ID i zonens totalsumma
            if not bucket._seenInChain[rec.questID] then
                bucket._seenInChain[rec.questID] = true
                bucket.totalQuestXP = bucket.totalQuestXP + (rec.questXP or 0)
            end
            if rec.chain and #rec.chain > 0 then
                for _, step in ipairs(rec.chain) do
                    if not step.isCompleted and not bucket._seenInChain["c_" .. tostring(step.questID)] then
                        bucket._seenInChain["c_" .. tostring(step.questID)] = true
                        bucket.totalChainXP = bucket.totalChainXP + (step.xp or 0)
                    end
                end
            else
                bucket.totalChainXP = bucket.totalChainXP + (rec.questXP or 0)
            end

            if rec.level and rec.level > 0 then
                if rec.level < bucket.minLevel then bucket.minLevel = rec.level end
                if rec.level > bucket.maxLevel then bucket.maxLevel = rec.level end
            end

            if rec.distanceYards then
                if not bucket.minDistance or rec.distanceYards < bucket.minDistance then
                    bucket.minDistance = rec.distanceYards
                    bucket.otherContinent = false
                    if rec.mapID and rec.hasExactCoords then
                        bucket.mapID = rec.mapID
                        bucket.x = rec.x
                        bucket.y = rec.y
                    end
                end
            end

            bucket.topQuests[#bucket.topQuests + 1] = rec
        end
    end

    local list = {}
    local playerLevel = (UnitLevel and UnitLevel("player")) or 1
    for _, bucket in pairs(byZone) do
        table.sort(bucket.topQuests, function(a, b)
            return (a.chainTotalXP or 0) > (b.chainTotalXP or 0)
        end)
        -- Behåll topp 6 för snabb tooltip
        while #bucket.topQuests > 6 do
            table.remove(bucket.topQuests)
        end
        bucket._seenInChain = nil
        bucket.levelsWorth = bucket.totalChainXP / playerMaxXP
        bucket.distanceYards = bucket.minDistance
        bucket.estTravelSec = API.EstimateTravelSeconds and API.EstimateTravelSeconds(bucket.minDistance, bucket.otherContinent, playerLevel) or nil
        if bucket.minLevel == 999 then bucket.minLevel = 0 end
        list[#list + 1] = bucket
    end

    table.sort(list, function(a, b)
        if a.totalChainXP ~= b.totalChainXP then
            return a.totalChainXP > b.totalChainXP
        end
        return a.questCount > b.questCount
    end)

    Collector.zoneSummaries = list
    return list
end

function Collector.GetCoachTip()
    local sum = Collector.activeSummary
    local playerXP = sum.playerXP or 0
    local playerMaxXP = sum.playerMaxXP or 1
    local readyXP = sum.readyXP or 0
    local totalLogXP = sum.totalLogXP or 0
    local totalActive = sum.totalActive or 0
    local questCap = sum.questCap or ns.QUEST_LOG_CAP or 40

    -- 1. Högsta prioritet: kan dinga direkt!
    if readyXP > 0 and (playerXP + readyXP) >= playerMaxXP then
        local decayNote = ((sum.readyDecayCount or 0) > 0)
            and string.format(" (lämna in %d XP-decay-quests FÖRST -> sparar +%s XP!)", sum.readyDecayCount, ns.FormatNumber(sum.readyDecayLossXP or 0))
            or ""
        return string.format(
            "|cff44dd66DING REDO!|r Lämna in dina |cffffffff%d klara quests|r (+%s XP) -> Lv %d!%s",
            sum.readyCount or 0, ns.FormatNumber(readyXP), (sum.playerLevel or 1) + 1, decayNote
        ), { tab = 2, sortBy = "ready" }
    end

    -- 1b. Quest-loggen nästan full (38+/40) med säkra att droppa
    if totalActive >= (questCap - 2) then
        local dropTxt = ((sum.safeDropCount or 0) > 0)
            and string.format(" – %d säkra att slänga [Släng?]!", sum.safeDropCount)
            or " – lämna in eller rensa före nästa hub!"
        return string.format(
            "|cffff5555QUEST-LOGG FULL (%d/%d)!|r%s (klicka -> '2. Aktiva')",
            totalActive, questCap, dropTxt
        ), { tab = 2 }
    end

    -- 1c. Nära ding + klara quests som tappar XP vid nästa level!
    if (sum.readyDecayCount or 0) >= 1 and (playerXP + readyXP) >= (playerMaxXP * 0.70) then
        return string.format(
            "|cffffaa44LÄMNA IN FÖRE DING!|r |cffffffff%d klara quests|r tappar |cffff6644-%s XP|r vid Lv %d – se '2. Aktiva'!",
            sum.readyDecayCount, ns.FormatNumber(sum.readyDecayLossXP or 0), (sum.playerLevel or 1) + 1
        ), { tab = 2, sortBy = "ready" }
    end

    -- 2. Missade quests som överlappar dina aktiva quests' målområde (hämta innan du drar ut!)
    if Collector.missedOverlapSummary and Collector.missedOverlapSummary.count >= 1 then
        local mo = Collector.missedOverlapSummary
        return string.format(
            "|cff44dd66Hämta innan du drar ut!|r |cffffffff%d ej tagna quests|r delar målområde med dina aktiva (+%s XP) – klicka för '3. Ta upp här'!",
            mo.count, ns.FormatNumber(mo.totalXP)
        ), { tab = 3, nearbyMode = "overlap_active" }
    end

    -- 3. Aktivt "Gör ihop"-kluster (2+ pågående quests inom 400 yd från varandra!)
    if Collector.bestActiveCluster and Collector.bestActiveCluster.count >= 2 then
        local bc = Collector.bestActiveCluster
        return string.format(
            "|cffc77dffGör ihop!|r |cffffffff%d aktiva quests|r överlappar i %s (+%s XP i en sväng) – klicka för '2. Aktiva'!",
            bc.count, bc.zone or "samma område", ns.FormatNumber(bc.totalXP)
        ), { tab = 2, sortBy = "cluster" }
    end

    -- 3b. Kolla om det finns en klassquest i närheten / tillgänglig
    local className = UnitClass and UnitClass("player") or "Klass"
    for _, rec in ipairs(Collector.recommendations) do
        if rec.isClassQuest and not rec.isActive and not rec.tooHighRequiredLevel
            and not Collector.IsHiddenBySoloMode(rec)
            and rec.distanceYards and rec.distanceYards <= 2500 then
            return string.format(
                "|cfff48cba[%s-quest nära!]|r |cffffffff%s|r i %s (%s) – klicka för kartnål!",
                className, rec.name, rec.zone or "", ns.FormatDistance(rec.distanceYards, false)
            ), { tab = 3, questID = rec.questID, title = rec.name, mapID = rec.mapID, x = rec.x, y = rec.y }
        end
    end

    -- 3c. Quests precis i närheten (< 650 yd)
    local veryCloseCount, veryCloseXP = 0, 0
    for _, rec in ipairs(Collector.recommendations) do
        if not rec.isActive and not rec.tooHighRequiredLevel
            and not Collector.IsHiddenBySoloMode(rec)
            and rec.distanceYards and rec.distanceYards <= 650 then
            veryCloseCount = veryCloseCount + 1
            veryCloseXP = veryCloseXP + (rec.questXP or 0)
        end
    end

    local topZone = Collector.zoneSummaries[1]
    if veryCloseCount >= 2 then
        local extra = topZone and string.format(" | Bästa zon: |cff4cc9f0%s|r (~%s XP)", topZone.zone, ns.FormatNumber(topZone.totalChainXP)) or ""
        return string.format(
            "|cffffd166Plocka upp här:|r |cffffffff%d quests|r inom 650 yd (~%s XP)!%s",
            veryCloseCount, ns.FormatNumber(veryCloseXP), extra
        ), { tab = 3 }
    end

    -- 4. Loggen räcker till ding!
    if totalLogXP > 0 and (playerXP + totalLogXP) >= playerMaxXP then
        return string.format(
            "|cff4cc9f0Fokusera på loggen:|r Dina |cffffffff%d aktiva quests|r (+%s XP) räcker för att dinga till Lv %d!",
            totalActive, ns.FormatNumber(totalLogXP), (sum.playerLevel or 1) + 1
        ), { tab = 2 }
    end

    -- 5. Bästa zonen att åka till
    if topZone then
        return string.format(
            "|cff4cc9f0Bästa zon just nu:|r |cffffffff%s|r (%d quests, ~%s XP = %.2f levels) – klicka för att se quests!",
            topZone.zone, topZone.availableCount, ns.FormatNumber(topZone.totalChainXP), topZone.levelsWorth or 0
        ), { tab = 4, zone = topZone.zone }
    end

    return "Klicka på en quest för att sätta nål & öppna kartan, eller använd flikarna ovan.", nil
end

-- ============================================================================
-- 5. Auto-Rutt (Kortaste väg-kedjan 1 -> 2 -> 3... för HUD & MCP)
-- ============================================================================

Collector.autoRoute = { stops = {}, totalXP = 0, builtAt = 0 }
Collector.dungeonPacks = {}

function Collector.BuildAutoRoute(maxStops)
    maxStops = maxStops or 6
    local playerPos = API.GetPlayerWorldPos()
    local pCont, pWX, pWY = nil, nil, nil
    if playerPos and playerPos.continentID and playerPos.worldX and playerPos.worldY then
        pCont, pWX, pWY = playerPos.continentID, playerPos.worldX, playerPos.worldY
    elseif playerPos and playerPos.mapID and playerPos.x and playerPos.y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local okW, cID, wp = pcall(C_Map.GetWorldPosFromMapPos, playerPos.mapID, CreateVector2D(playerPos.x, playerPos.y))
        if okW and cID and wp then
            pCont, pWX, pWY = cID, wp.x, wp.y
        end
    end

    local hiddenMap = (ns.charDB and ns.charDB.hiddenQuests) or {}
    local candidates = {}
    local seenQuest = {}

    local function ToWorldPos(mapID, x, y)
        if not mapID or not x or not y or not C_Map or not C_Map.GetWorldPosFromMapPos or not CreateVector2D then
            return nil, nil, nil
        end
        local nx = (x > 1) and (x / 100) or x
        local ny = (y > 1) and (y / 100) or y
        local okW, cID, wp = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(nx, ny))
        if okW and cID and wp then
            return cID, wp.x, wp.y
        end
        return nil, nil, nil
    end

    local playerLevel = (UnitLevel and UnitLevel("player")) or 1
    local speedYps = API.GetTravelSpeedYdsPerSec and API.GetTravelSpeedYdsPerSec(playerLevel) or 7.0
    local hsInfo = API.GetHearthstoneInfo and API.GetHearthstoneInfo() or { bindZone = "", bindLocation = "", isReady = false }
    local bindZoneLow = string.lower(hsInfo.bindZone or "")
    local bindLocLow = string.lower(hsInfo.bindLocation or "")

    -- 1. Aktiva quests (klara inlämningar först + solo-mål; extra prio om de tappar XP vid ding, straffa röda +4/+5 mobs!)
    for _, aq in ipairs(Collector.activeList or {}) do
        if aq.questID and not seenQuest[aq.questID] and not hiddenMap[aq.questID] and aq.hasExactCoords and aq.mapID then
            local skip = (not aq.isComplete) and (aq.isDungeon or Collector.IsHiddenBySoloMode(aq))
            if not skip then
                local cID, wx, wy = ToWorldPos(aq.mapID, aq.x, aq.y)
                if wx and wy then
                    seenQuest[aq.questID] = true
                    local isTurnIn = aq.isComplete and true or false
                    local prioBonus = isTurnIn and -350 or (aq.isGroup and 6000 or 0)
                    if isTurnIn and aq.willDecayOnDing then
                        prioBonus = prioBonus - 220
                    elseif not isTurnIn and (aq.level or 0) >= (playerLevel + 4) then
                        prioBonus = prioBonus + 2500
                    end
                    candidates[#candidates + 1] = {
                        kind = isTurnIn and "TURNIN" or "DO",
                        tag = isTurnIn and (aq.willDecayOnDing and "LÄMNA FÖRST" or "LÄMNA IN") or (aq.isGroup and "ELIT" or "GÖR"),
                        tagColor = isTurnIn and (aq.willDecayOnDing and "ffaa44" or "44dd66") or (aq.isGroup and "ff6644" or "4cc9f0"),
                        questID = aq.questID,
                        title = aq.title or ("Quest #" .. aq.questID),
                        zone = aq.zone or "",
                        level = aq.level or 0,
                        xp = aq.xp or 0,
                        willDecayOnDing = aq.willDecayOnDing and true or false,
                        targetName = aq.npcName or aq.targetName or "",
                        mapID = aq.mapID,
                        x = aq.x,
                        y = aq.y,
                        contID = cID,
                        wx = wx,
                        wy = wy,
                        distanceYards = aq.distanceYards,
                        isGroup = aq.isGroup and true or false,
                        isTurnIn = isTurnIn,
                        prioBonus = prioBonus,
                    }
                end
            end
        end
    end

    -- 2. Ej tagna solo-quests (prioritera nära + överlappande; aldrig röda quests > Lv+2 eller hopp-quests utan mount!)
    for _, rec in ipairs(Collector.recommendations or {}) do
        if rec.questID and not seenQuest[rec.questID] and not hiddenMap[rec.questID] and not rec.isActive and not rec.isBreadcrumb
            and not rec.requiresSpeedJump
            and ((rec.level or 0) <= (playerLevel + 2))
            and not rec.tooHighRequiredLevel and not rec.isDungeon and not rec.isGroup
            and rec.hasExactCoords and rec.mapID and not Collector.IsHiddenBySoloMode(rec) then
            local distOk = rec.isInCurrentZone or rec.overlapsActive or (rec.distanceYards and rec.distanceYards <= 3200)
            if distOk then
                local cID, wx, wy = ToWorldPos(rec.mapID, rec.x, rec.y)
                if wx and wy then
                    seenQuest[rec.questID] = true
                    local prioBonus = 0
                    if rec.overlapsActive then prioBonus = prioBonus - 380 end
                    if rec.isClassQuest then prioBonus = prioBonus - 180 end
                    if rec.isInCurrentZone then prioBonus = prioBonus - 120 end
                    candidates[#candidates + 1] = {
                        kind = "PICKUP",
                        tag = "PLOCKA",
                        tagColor = "ffd166",
                        questID = rec.questID,
                        title = rec.name or ("Quest #" .. rec.questID),
                        zone = rec.zone or "",
                        level = rec.level or 0,
                        xp = rec.questXP or 0,
                        targetName = rec.npcName or "",
                        mapID = rec.mapID,
                        x = rec.x,
                        y = rec.y,
                        contID = cID,
                        wx = wx,
                        wy = wy,
                        distanceYards = rec.distanceYards,
                        isGroup = false,
                        isTurnIn = false,
                        overlapsActive = rec.overlapsActive and true or false,
                        prioBonus = prioBonus,
                    }
                end
            end
        end
    end

    -- Greedy Nearest-Neighbor viktat med verklig restid (gång <Lv40 vs mount >=Lv40) + Hearthstone-genväg!
    local stops = {}
    local used = {}
    local curCont, curX, curY = pCont, pWX, pWY
    local totalXP = 0
    local totalTravelSec = 0
    local hsUsedInRoute = false

    for _ = 1, maxStops do
        local bestIdx, bestScore, bestLeg, bestTravelSec, bestViaHS = nil, 99999999, nil, 0, false
        for idx, cand in ipairs(candidates) do
            if not used[idx] then
                local leg = 0
                if curCont and curX and curY and cand.contID then
                    if curCont == cand.contID then
                        local dx = cand.wx - curX
                        local dy = cand.wy - curY
                        leg = math.sqrt(dx * dx + dy * dy)
                    else
                        leg = 25000
                    end
                elseif cand.distanceYards then
                    leg = cand.distanceYards
                else
                    leg = 20000
                end
                local travelSec = leg / speedYps
                local viaHS = false
                if hsInfo.isReady and not hsUsedInRoute and leg >= 1600 and (bindZoneLow ~= "" or bindLocLow ~= "") then
                    local cz = string.lower(cand.zone or "")
                    if cz ~= "" and (cz == bindZoneLow or cz == bindLocLow
                        or (bindZoneLow ~= "" and string.find(cz, bindZoneLow, 1, true))) then
                        viaHS = true
                        travelSec = 25
                    end
                end
                -- Pre-40 fotgång straffar långa omvägar för små-XP-pickups hårdare än med mount
                local xpPull = math.min(260, (cand.xp or 0) * 0.04)
                local score = (travelSec * 7.5) + (cand.prioBonus or 0) - xpPull
                if score < bestScore then
                    bestScore = score
                    bestIdx = idx
                    bestLeg = leg
                    bestTravelSec = travelSec
                    bestViaHS = viaHS
                end
            end
        end

        if not bestIdx then break end
        used[bestIdx] = true
        local chosen = candidates[bestIdx]
        if bestViaHS then hsUsedInRoute = true end
        local playerDist = nil
        if pCont and pWX and pWY and chosen.contID then
            if pCont == chosen.contID then
                local dx = chosen.wx - pWX
                local dy = chosen.wy - pWY
                playerDist = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
            end
        end
        chosen.stepNum = #stops + 1
        chosen.legYards = math.floor((bestLeg or 0) + 0.5)
        chosen.travelSec = math.floor((bestTravelSec or 0) + 0.5)
        chosen.viaHearthstone = bestViaHS
        chosen.distFromPlayer = playerDist
        stops[#stops + 1] = chosen
        totalXP = totalXP + (chosen.xp or 0)
        totalTravelSec = totalTravelSec + chosen.travelSec

        curCont, curX, curY = chosen.contID, chosen.wx, chosen.wy
    end

    Collector.autoRoute = {
        stops = stops,
        totalXP = totalXP,
        totalTravelSec = totalTravelSec,
        speedYps = speedYps,
        builtAt = time and time() or 0,
    }
    return Collector.autoRoute
end

-- ============================================================================
-- 6. Dungeon-paket ("Är en runda i den här dungeonen värd det nu?")
-- ============================================================================

function Collector.BuildDungeonPacks()
    local playerLevel = (UnitLevel and UnitLevel("player")) or 1
    local playerMaxXP = (UnitXPMax and UnitXPMax("player")) or 1
    if playerMaxXP <= 0 then playerMaxXP = 1 end

    local byDung = {}
    local seenQuest = {}

    local function EnsurePack(dungName)
        local key = dungName
        if not byDung[key] then
            byDung[key] = {
                dungeonName = dungName,
                shortName = (ns.ShortDungeonName and ns.ShortDungeonName(dungName)) or dungName,
                quests = {},
                activeQuests = {},
                availableQuests = {},
                gearUpgrades = {},
                activeCount = 0,
                readyCount = 0,
                availableCount = 0,
                totalXP = 0,
                activeXP = 0,
                availableXP = 0,
                minLevel = 999,
                maxLevel = 0,
                pinQuest = nil,
            }
        end
        return byDung[key]
    end

    local function AddDungeonQuest(q, isActive)
        local qid = q.questID
        if not qid or seenQuest[qid] then return end
        local dName = (q.dungeonName and q.dungeonName ~= "") and q.dungeonName or q.zone
        if not dName or dName == "" then return end
        if ZERO_XP_MACHINE_QUESTS[qid] then return end
        local qTitle = q.title or q.name or ("Quest #" .. qid)
        local titleKey = dName .. "::" .. string.lower(qTitle)
        if not isActive and seenQuest[titleKey] then return end
        seenQuest[qid] = true
        seenQuest[titleKey] = true

        local pack = EnsurePack(dName)
        local qLvl = q.level or 0
        local qXP = q.xp or q.questXP or 0
        local rec = {
            questID = qid,
            title = q.title or q.name or ("Quest #" .. qid),
            level = qLvl,
            xp = qXP,
            zone = q.zone or "",
            npc = q.npcName or q.targetName or "",
            isActive = isActive and true or false,
            isComplete = q.isComplete and true or false,
            mapID = q.mapID,
            x = q.x,
            y = q.y,
            hasExactCoords = q.hasExactCoords,
            distYards = q.distanceYards,
        }
        pack.quests[#pack.quests + 1] = rec
        pack.totalXP = pack.totalXP + qXP
        if qLvl > 0 then
            if qLvl < pack.minLevel then pack.minLevel = qLvl end
            if qLvl > pack.maxLevel then pack.maxLevel = qLvl end
        end

        if isActive then
            pack.activeQuests[#pack.activeQuests + 1] = rec
            pack.activeCount = pack.activeCount + 1
            pack.activeXP = pack.activeXP + qXP
            if rec.isComplete then
                pack.readyCount = pack.readyCount + 1
            end
        else
            pack.availableQuests[#pack.availableQuests + 1] = rec
            pack.availableCount = pack.availableCount + 1
            pack.availableXP = pack.availableXP + qXP
            if not pack.pinQuest and rec.mapID then
                pack.pinQuest = rec
            end
        end
        if not pack.pinQuest and rec.mapID then
            pack.pinQuest = rec
        end
    end

    for _, aq in ipairs(Collector.activeList or {}) do
        if aq.isDungeon then
            AddDungeonQuest(aq, true)
        end
    end
    for _, rq in ipairs(Collector.recommendations or {}) do
        if rq.isDungeon and not rq.isBreadcrumb and not rq.tooHighRequiredLevel then
            AddDungeonQuest(rq, rq.isActive)
        end
    end

    -- Bifoga class-passande Gear-uppgraderingar från Gear.lua
    local gearSeen = {}
    for _, sl in ipairs((ns.Gear and ns.Gear.slots) or {}) do
        for _, u in ipairs(sl.groupUpgrades or {}) do
            if u.isDungeon and u.dungeonName and u.dungeonName ~= "" then
                local pack = byDung[u.dungeonName]
                if pack then
                    local gk = u.dungeonName .. "_" .. tostring(u.itemID)
                    if not gearSeen[gk] then
                        gearSeen[gk] = true
                        pack.gearUpgrades[#pack.gearUpgrades + 1] = {
                            slotLabel = sl.label or "",
                            itemName = u.itemName or "",
                            ilvl = u.itemLevel or 0,
                            gain = u.ilvlGain or 0,
                            stats = u.itemStats or "",
                            questName = u.questName or "",
                        }
                    end
                end
            end
        end
    end

    local packs = {}
    for _, pack in pairs(byDung) do
        if pack.minLevel == 999 then pack.minLevel = 0 end
        pack.totalCount = #pack.quests
        pack.levelsWorth = pack.totalXP / playerMaxXP
        pack.gearCount = #pack.gearUpgrades

        -- Bedömning om dungeonen är värd att köra just nu
        local avgLvl = (pack.minLevel > 0) and math.floor((pack.minLevel + pack.maxLevel) / 2 + 0.5) or playerLevel
        local lvlDiff = avgLvl - playerLevel
        if pack.maxLevel > playerLevel + 5 then
            pack.verdict = "FÖR HÖG"
            pack.verdictColor = "ff6644"
            pack.priority = 1
        elseif pack.maxLevel > 0 and pack.maxLevel < playerLevel - 7 then
            pack.verdict = "FÖR LÅG"
            pack.verdictColor = "888888"
            pack.priority = 0
        elseif (pack.totalCount >= 3 and pack.levelsWorth >= 0.14) or pack.levelsWorth >= 0.22 then
            pack.verdict = "VÄRD NU!"
            pack.verdictColor = "44dd66"
            pack.priority = 4
        elseif pack.totalCount >= 2 or pack.gearCount >= 1 then
            pack.verdict = "OK RUN"
            pack.verdictColor = "ffd166"
            pack.priority = 3
        else
            pack.verdict = "FÅ QUESTS"
            pack.verdictColor = "88aacc"
            pack.priority = 2
        end
        pack.avgLevel = avgLvl
        pack.lvlDiff = lvlDiff

        table.sort(pack.availableQuests, function(a, b) return (a.xp or 0) > (b.xp or 0) end)
        table.sort(pack.activeQuests, function(a, b) return (a.xp or 0) > (b.xp or 0) end)
        packs[#packs + 1] = pack
    end

    table.sort(packs, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        if a.totalXP ~= b.totalXP then return a.totalXP > b.totalXP end
        return a.totalCount > b.totalCount
    end)

    Collector.dungeonPacks = packs
    return packs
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

local function StripColorCodes(str)
    str = tostring(str or "")
    str = string.gsub(str, "|c%x%x%x%x%x%x%x%x", "")
    str = string.gsub(str, "|r", "")
    return str
end

local function EscapeJSON(str)
    if str == nil or (issecretvalue and issecretvalue(str)) then return "" end
    str = tostring(str)
    str = string.gsub(str, "\\", "\\\\")
    str = string.gsub(str, '"', '\\"')
    str = string.gsub(str, "\n", "\\n")
    str = string.gsub(str, "\r", "")
    str = string.gsub(str, "\t", "\\t")
    return str
end

-- Skriver en komplett, ren JSON-snapshot till ForeverQuestXPCharDB.mcpSnapshotJSON
-- som automatiskt sparas på disk av WoW vid /reload eller utloggning och läses av MCP-servern!
function Collector.WriteMCPSnapshot()
    if not ns.charDB then return end

    local rawName = UnitName and UnitName("player") or nil
    local name = (rawName and not (issecretvalue and issecretvalue(rawName))) and rawName or "Unknown"
    local liveRealm = GetRealmName and GetRealmName() or ""
    if liveRealm ~= "" then
        API._lastRealmName = liveRealm
    end
    local realm = (liveRealm ~= "" and liveRealm) or API._lastRealmName or "Forever"
    local className, classToken = "Unknown", "UNKNOWN"
    if UnitClass then
        local cn, ct = UnitClass("player")
        if cn and not (issecretvalue and issecretvalue(cn)) then className = cn end
        if ct and not (issecretvalue and issecretvalue(ct)) then classToken = ct end
    end
    local rawRace = UnitRace and UnitRace("player") or nil
    local race = (rawRace and not (issecretvalue and issecretvalue(rawRace))) and rawRace or "Unknown"
    local rawFaction = UnitFactionGroup and UnitFactionGroup("player") or nil
    local faction = (rawFaction and not (issecretvalue and issecretvalue(rawFaction))) and rawFaction or "Neutral"
    local pPos = API.GetPlayerWorldPos() or API._lastValidPlayerPos or {}
    local zone = (GetRealZoneText and GetRealZoneText()) or ""
    if zone == "" and pPos.zoneName then zone = pPos.zoneName end
    local subZone = (GetSubZoneText and GetSubZoneText()) or ""
    if subZone == "" and pPos.subZoneName then subZone = pPos.subZoneName end
    local px = pPos.x and (pPos.x * 100) or 0
    local py = pPos.y and (pPos.y * 100) or 0
    local sum = Collector.activeSummary or {}
    local hm = (ns.HUD and ns.HUD.GetCurrentMetrics) and ns.HUD.GetCurrentMetrics() or {}
    local coachTip = StripColorCodes(Collector.GetCoachTip())

    local p = {}
    p[#p + 1] = "{"
    p[#p + 1] = string.format('"addon":"ForeverQuestXP","version":"%s","exportedAt":%d,"dbBackend":"%s",',
        EscapeJSON(ns.VERSION), time and time() or 0, EscapeJSON(DB.GetBackendLabel()))

    p[#p + 1] = string.format(
        '"character":{"name":"%s","realm":"%s","class":"%s","classToken":"%s","race":"%s","faction":"%s","level":%d,"xp":%d,"maxXP":%d,"zone":"%s","subZone":"%s","mapID":%d,"x":%.1f,"y":%.1f},',
        EscapeJSON(name), EscapeJSON(realm), EscapeJSON(className), EscapeJSON(classToken), EscapeJSON(race), EscapeJSON(faction),
        sum.playerLevel or 1, sum.playerXP or 0, sum.playerMaxXP or 1,
        EscapeJSON(zone), EscapeJSON(subZone), pPos.mapID or 0, px, py
    )

    p[#p + 1] = string.format(
        '"hud":{"activeSessionSecs":%d,"totalXPH":%d,"questXPH":%d,"mobXPH":%d,"totalXP":%d,"questXP":%d,"mobXP":%d,"mobKills":%d,"avgPerMob":%d,"questsTurnedIn":%d,"coachTip":"%s"},',
        hm.activeSessionSecs or 0, hm.totalXPH or 0, hm.questXPH or 0, hm.mobXPH or 0,
        hm.totalXP or 0, hm.questXP or 0, hm.mobXP or 0, hm.mobKills or 0, hm.avgPerMob or 0,
        hm.questsTurnedIn or 0, EscapeJSON(coachTip)
    )

    p[#p + 1] = string.format(
        '"activeSummary":{"totalActive":%d,"questCap":%d,"readyCount":%d,"totalLogXP":%d,"readyXP":%d,"xpRemaining":%d,"decayRiskCount":%d,"decayRiskLossXP":%d,"safeDropCount":%d},',
        sum.totalActive or 0, sum.questCap or ns.QUEST_LOG_CAP or 40, sum.readyCount or 0,
        sum.totalLogXP or 0, sum.readyXP or 0, sum.xpRemaining or 0,
        sum.decayRiskCount or 0, sum.decayRiskLossXP or 0, sum.safeDropCount or 0
    )

    -- Aktiva quests
    p[#p + 1] = '"activeQuests":['
    for i, q in ipairs(Collector.activeList or {}) do
        if i > 1 then p[#p + 1] = "," end
        local qx = q.x and ((q.x > 1) and q.x or (q.x * 100)) or 0
        local qy = q.y and ((q.y > 1) and q.y or (q.y * 100)) or 0
        local objs = {}
        for _, o in ipairs(q.objectives or {}) do
            objs[#objs + 1] = '"' .. EscapeJSON((o.finished and "[Klar] " or "") .. (o.text or "")) .. '"'
        end
        local peers = {}
        for _, pr in ipairs(q.clusterPeers or {}) do
            peers[#peers + 1] = '"' .. EscapeJSON(pr.title or "") .. '"'
        end
        p[#p + 1] = string.format(
            '{"id":%d,"title":"%s","level":%d,"zone":"%s","xp":%d,"estimated":%s,"willDecayOnDing":%s,"decayXPLoss":%d,"safeToDrop":%s,"dropReason":"%s","complete":%s,"progress":"%s","targetRole":"%s","targetName":"%s","x":%.1f,"y":%.1f,"distYards":%s,"isDungeon":%s,"dungeonName":"%s","isGroup":%s,"isElite":%s,"questTag":"%s","suggestedGroup":%d,"eliteTarget":"%s","clusterSize":%d,"clusterTotalXP":%d,"clusterPeers":[%s],"objectives":[%s]}',
            q.questID or 0, EscapeJSON(q.title), q.level or 0, EscapeJSON(q.zone), q.xp or 0,
            q.xpEstimated and "true" or "false",
            q.willDecayOnDing and "true" or "false", q.decayXPLoss or 0,
            q.safeToDrop and "true" or "false", EscapeJSON(q.dropReason or ""),
            q.isComplete and "true" or "false",
            EscapeJSON(q.progressText), EscapeJSON(q.targetRole or ""), EscapeJSON(q.npcName or ""),
            qx, qy, q.distanceYards and tostring(math.floor(q.distanceYards + 0.5)) or "null",
            q.isDungeon and "true" or "false", EscapeJSON(q.dungeonName or ""),
            q.isGroup and "true" or "false", q.isElite and "true" or "false",
            EscapeJSON(q.questTag or ""), q.suggestedGroup or 0, EscapeJSON(q.eliteTarget or ""),
            q.clusterSize or 1, q.clusterTotalXP or (q.xp or 0),
            table.concat(peers, ","), table.concat(objs, ",")
        )
    end
    p[#p + 1] = "],"

    -- Närmaste / överlappande ej tagna quests (topp 50)
    local nearCand = {}
    for _, r in ipairs(Collector.recommendations or {}) do
        if not r.isActive then
            nearCand[#nearCand + 1] = r
        end
    end
    table.sort(nearCand, function(a, b)
        local oa, ob = a.overlapsActive and 1 or 0, b.overlapsActive and 1 or 0
        if oa ~= ob then return oa > ob end
        local da = a.effectiveDistanceYards or a.distanceYards or 999999
        local db = b.effectiveDistanceYards or b.distanceYards or 999999
        if da ~= db then return da < db end
        return (a.chainTotalXP or 0) > (b.chainTotalXP or 0)
    end)

    p[#p + 1] = '"nearbyQuests":['
    local maxNear = math.min(50, #nearCand)
    for i = 1, maxNear do
        local r = nearCand[i]
        if i > 1 then p[#p + 1] = "," end
        local rx = r.x and ((r.x > 1) and r.x or (r.x * 100)) or 0
        local ry = r.y and ((r.y > 1) and r.y or (r.y * 100)) or 0
        local ovs = {}
        for _, ov in ipairs(r.overlapActiveList or {}) do
            ovs[#ovs + 1] = '"' .. EscapeJSON(ov.title or "") .. '"'
        end
        p[#p + 1] = string.format(
            '{"id":%d,"name":"%s","level":%d,"reqLevel":%d,"zone":"%s","npc":"%s","x":%.1f,"y":%.1f,"distYards":%s,"xp":%d,"chainLen":%d,"chainXP":%d,"isClassQuest":%s,"isDungeon":%s,"dungeonName":"%s","isGroup":%s,"isElite":%s,"questTag":"%s","eliteTarget":"%s","isBreadcrumb":%s,"hasPrereq":%s,"isCurrentZone":%s,"overlapsActive":%s,"overlapList":[%s],"objName":"%s"}',
            r.questID or 0, EscapeJSON(r.name), r.level or 0, r.requiredLevel or 0,
            EscapeJSON(r.zone), EscapeJSON(r.npcName or ""), rx, ry,
            r.distanceYards and tostring(math.floor(r.distanceYards + 0.5)) or "null",
            r.questXP or 0, r.chainLength or 1, r.chainTotalXP or 0,
            r.isClassQuest and "true" or "false", r.isDungeon and "true" or "false",
            EscapeJSON(r.dungeonName or ""),
            r.isGroup and "true" or "false", r.isElite and "true" or "false",
            EscapeJSON(r.questTag or ""), EscapeJSON(r.eliteTarget or ""),
            r.isBreadcrumb and "true" or "false",
            r.hasPrereq and "true" or "false", r.isInCurrentZone and "true" or "false",
            r.overlapsActive and "true" or "false", table.concat(ovs, ","), EscapeJSON(r.objName or "")
        )
    end
    p[#p + 1] = "],"

    -- Notiser om automatiskt bortfiltrerade quests (passerade breadcrumbs & ej erbjudna av NPC)
    local notices = {}
    if ns.charDB and type(ns.charDB.unavailableQuests) == "table" then
        for qid, meta in pairs(ns.charDB.unavailableQuests) do
            notices[#notices + 1] = string.format(
                '{"id":%d,"name":"%s","npc":"%s","zone":"%s","reason":"%s"}',
                qid,
                EscapeJSON((type(meta) == "table" and meta.name) or ("Quest #" .. qid)),
                EscapeJSON((type(meta) == "table" and meta.npcName) or ""),
                EscapeJSON((type(meta) == "table" and meta.zone) or ""),
                EscapeJSON((type(meta) == "table" and meta.reason) or "npc_not_offered")
            )
        end
    end
    for qid, sb in pairs(Collector.skippedBreadcrumbs or {}) do
        if sb.isInCurrentZone then
            notices[#notices + 1] = string.format(
                '{"id":%d,"name":"%s","npc":"%s","targetNpc":"%s","zone":"%s","reason":"bypassed_breadcrumb"}',
                qid,
                EscapeJSON(sb.name or ""),
                EscapeJSON(sb.npcName or ""),
                EscapeJSON(sb.targetNpcName or ""),
                EscapeJSON(sb.zone or "")
            )
        end
    end
    p[#p + 1] = '"filteredNotices":[' .. table.concat(notices, ",") .. "],"

    -- Bästa quest-serier (topp 40)
    local chainCand = {}
    for _, r in ipairs(Collector.recommendations or {}) do
        if r.chainLength and r.chainLength >= 2 then
            chainCand[#chainCand + 1] = r
        end
    end
    table.sort(chainCand, function(a, b)
        if (a.chainTotalXP or 0) ~= (b.chainTotalXP or 0) then
            return (a.chainTotalXP or 0) > (b.chainTotalXP or 0)
        end
        return (a.chainLength or 0) > (b.chainLength or 0)
    end)

    p[#p + 1] = '"bestChains":['
    local maxChains = math.min(40, #chainCand)
    for i = 1, maxChains do
        local r = chainCand[i]
        if i > 1 then p[#p + 1] = "," end
        local steps = {}
        for _, st in ipairs(r.chain or {}) do
            local stStatus = st.isCompleted and "done" or (st.isComplete and "ready" or (st.isActive and "active" or (st.isCurrent and "next" or "upcoming")))
            steps[#steps + 1] = string.format(
                '{"id":%d,"name":"%s","lvl":%d,"xp":%d,"status":"%s"}',
                st.questID or 0, EscapeJSON(st.name), st.level or 0, st.xp or 0, stStatus
            )
        end
        p[#p + 1] = string.format(
            '{"id":%d,"name":"%s","level":%d,"zone":"%s","npc":"%s","distYards":%s,"chainLen":%d,"stepIdx":%d,"chainXP":%d,"isActive":%s,"isComplete":%s,"isDungeon":%s,"isGroup":%s,"isElite":%s,"isClassQuest":%s,"steps":[%s]}',
            r.questID or 0, EscapeJSON(r.name), r.level or 0, EscapeJSON(r.zone), EscapeJSON(r.npcName or ""),
            r.distanceYards and tostring(math.floor(r.distanceYards + 0.5)) or "null",
            r.chainLength or 1, r.chainStepIndex or 1, r.chainTotalXP or 0,
            r.isActive and "true" or "false", r.isComplete and "true" or "false",
            r.isDungeon and "true" or "false", r.isGroup and "true" or "false", r.isElite and "true" or "false",
            r.isClassQuest and "true" or "false",
            table.concat(steps, ",")
        )
    end
    p[#p + 1] = "],"

    -- Bästa zoner (topp 25)
    p[#p + 1] = '"bestZones":['
    local maxZones = math.min(25, #(Collector.zoneSummaries or {}))
    for i = 1, maxZones do
        local z = Collector.zoneSummaries[i]
        if i > 1 then p[#p + 1] = "," end
        local topNames = {}
        for _, tq in ipairs(z.topQuests or {}) do
            topNames[#topNames + 1] = '"' .. EscapeJSON(tq.name or "") .. '"'
        end
        p[#p + 1] = string.format(
            '{"zone":"%s","available":%d,"chains":%d,"active":%d,"classQuests":%d,"distYards":%s,"levelsWorth":%.2f,"totalXP":%d,"minLvl":%d,"maxLvl":%d,"isCurrent":%s,"topQuests":[%s]}',
            EscapeJSON(z.zone), z.availableCount or 0, z.chainCount or 0, z.activeCount or 0, z.classQuestCount or 0,
            z.distanceYards and tostring(math.floor(z.distanceYards + 0.5)) or "null",
            z.levelsWorth or 0, z.totalChainXP or 0, z.minLevel or 0, z.maxLevel or 0,
            z.isCurrentZone and "true" or "false", table.concat(topNames, ",")
        )
    end
    p[#p + 1] = "],"

    -- Utrustning, Quest-uppgraderingar & AH-inköpslista
    if ns.Gear and ns.Gear.slots then
        local gs = ns.Gear.summary or {}
        local slotParts = {}
        for _, sl in ipairs(ns.Gear.slots or {}) do
            local ups = {}
            for _, u in ipairs(sl.questUpgrades or {}) do
                ups[#ups + 1] = string.format(
                    '{"questId":%d,"questName":"%s","zone":"%s","questLevel":%d,"isActive":%s,"isSolo":%s,"isGroup":%s,"isDungeon":%s,"itemId":%d,"itemName":"%s","ilvl":%d,"gain":%d,"stats":"%s"}',
                    u.questID or 0, EscapeJSON(u.questName), EscapeJSON(u.zone), u.questLevel or 0,
                    u.isActive and "true" or "false", u.isSolo and "true" or "false",
                    u.isGroup and "true" or "false", u.isDungeon and "true" or "false",
                    u.itemID or 0, EscapeJSON(u.itemName), u.itemLevel or 0, u.ilvlGain or 0,
                    EscapeJSON(u.itemStats or "")
                )
            end
            local deals = {}
            for _, dl in ipairs(sl.ahDeals or {}) do
                deals[#deals + 1] = string.format(
                    '{"itemId":%d,"name":"%s","ilvl":%d,"quality":%d,"buyoutCopper":%d,"buyout":"%s","stats":"%s"}',
                    dl.itemID or 0, EscapeJSON(dl.name), dl.ilvl or 0, dl.quality or 2,
                    dl.buyoutCopper or 0, EscapeJSON(ns.Gear.FormatMoney(dl.buyoutCopper or 0)),
                    EscapeJSON(dl.statsStr or "")
                )
            end
            local bagUps = {}
            for _, bu in ipairs(sl.bagUpgrades or {}) do
                bagUps[#bagUps + 1] = string.format(
                    '{"itemId":%d,"name":"%s","ilvl":%d,"quality":%d,"gain":%d,"stats":"%s","canEquipNow":%s,"reqLvl":%d}',
                    bu.itemID or 0, EscapeJSON(bu.name), bu.ilvl or 0, bu.quality or 2,
                    bu.ilvlGain or 0, EscapeJSON(bu.statsStr or ""),
                    bu.canEquipNow and "true" or "false", bu.reqLvl or 0
                )
            end
            slotParts[#slotParts + 1] = string.format(
                '{"slot":"%s","label":"%s","hasItem":%s,"notApplicable":%s,"itemId":%d,"name":"%s","quality":%d,"ilvl":%d,"effectiveIlvl":%d,"subType":"%s","wrongArmor":%s,"stats":"%s","urgency":%d,"status":"%s","ahCategory":"%s","ahMinLvl":%d,"ahMaxLvl":%d,"ahBudget":"%s","ahSuffix":"%s","ahScannedAt":%d,"bagUpgrades":[%s],"ahDeals":[%s],"questUpgrades":[%s]}',
                EscapeJSON(sl.key), EscapeJSON(sl.label),
                sl.hasItem and "true" or "false", sl.notApplicable and "true" or "false",
                sl.itemID or 0, EscapeJSON(sl.name), sl.quality or 0, sl.ilvl or 0, sl.effectiveIlvl or 0,
                EscapeJSON(sl.subType or ""), sl.wrongArmor and "true" or "false", EscapeJSON(sl.statsStr or ""),
                sl.urgency or 0, EscapeJSON(sl.statusLabel or ""),
                EscapeJSON(sl.ahCategory or ""), sl.ahMinLvl or 1, sl.ahMaxLvl or 60,
                EscapeJSON(sl.ahBudget or ""), EscapeJSON(sl.ahQuerySuffix or ""),
                sl.ahScannedAt or 0, table.concat(bagUps, ","), table.concat(deals, ","), table.concat(ups, ",")
            )
        end

        local ahParts = {}
        for _, a in ipairs(ns.Gear.ahShoppingList or {}) do
            ahParts[#ahParts + 1] = string.format(
                '{"slot":"%s","label":"%s","currentName":"%s","currentIlvl":%d,"urgency":%d,"status":"%s","ahCategory":"%s","ahMinLvl":%d,"ahMaxLvl":%d,"ahBudget":"%s","ahSuffixHint":"%s","hasSoloQuestUpgrade":%s,"bestQuestName":"%s"}',
                EscapeJSON(a.slotKey), EscapeJSON(a.slotLabel), EscapeJSON(a.currentName), a.currentIlvl or 0,
                a.urgency or 0, EscapeJSON(a.statusLabel), EscapeJSON(a.ahCategory),
                a.ahMinLvl or 1, a.ahMaxLvl or 60, EscapeJSON(a.ahBudget), EscapeJSON(a.ahSuffixHint),
                a.hasSoloQuestUpgrade and "true" or "false", EscapeJSON(a.bestQuestName or "")
            )
        end

        p[#p + 1] = string.format(
            '"gear":{"avgIlvl":%.1f,"weakCount":%d,"urgentCount":%d,"bagUpgradeCount":%d,"moneyCopper":%d,"primaryArmor":"%s","bestSuffixes":"%s","statHint":"%s","slots":[%s],"ahShoppingList":[%s]},',
            gs.avgIlvl or 0, gs.weakCount or 0, gs.urgentCount or 0, gs.bagUpgradeCount or 0, gs.moneyCopper or 0,
            EscapeJSON(gs.primaryArmorName or ""), EscapeJSON(gs.bestSuffixes or ""), EscapeJSON(gs.statHint or ""),
            table.concat(slotParts, ","), table.concat(ahParts, ",")
        )
    end

    -- Yrken (Mining & Engineering), Bag + Bank-material & Craft/Vinst-plan
    if ns.Professions and ns.Professions.summary then
        local ps = ns.Professions.summary
        local matParts = {}
        for _, m in ipairs(ns.Professions.matInventory or {}) do
            matParts[#matParts + 1] = string.format(
                '{"itemId":%d,"name":"%s","category":"%s","inBag":%d,"inBank":%d,"total":%d,"verdict":"%s","reason":"%s","ahUnitCopper":%d,"ahEstTotalCopper":%d}',
                m.itemID or 0, EscapeJSON(m.name), EscapeJSON(m.category),
                m.inBag or 0, m.inBank or 0, m.total or 0,
                EscapeJSON(m.verdict), EscapeJSON(m.reason),
                m.ahUnitCopper or 0, m.ahEstTotalCopper or 0
            )
        end
        local recParts = {}
        for _, r in ipairs(ns.Professions.rows or {}) do
            if r.rowType == "MINING" or r.rowType == "CRAFT" or r.rowType == "SMELT" or r.rowType == "TRAINER" or r.rowType == "GATHER" or r.rowType == "FIRSTAID" then
                recParts[#recParts + 1] = string.format(
                    '{"type":"%s","tag":"%s","title":"%s","detail":"%s","count":"%s","action":"%s","canCraft":%d,"isProfit":%s,"netProfitCopper":%s}',
                    EscapeJSON(r.rowType), EscapeJSON(r.tag), EscapeJSON(r.title), EscapeJSON(r.detail),
                    EscapeJSON(r.countStr), EscapeJSON(r.action), r.canCraft or 0,
                    r.isProfit and "true" or "false",
                    r.netProfitCopper and tostring(math.floor(r.netProfitCopper + 0.5)) or "null"
                )
            end
        end
        -- Exportera även alla övriga bank-items så MCP kan se hela banken vid behov
        local bankOther = {}
        local bSnap = ns.charDB and ns.charDB.bankSnapshot
        if type(bSnap) == "table" and type(bSnap.counts) == "table" then
            local bNames = bSnap.names or {}
            local bList = {}
            for iid, cnt in pairs(bSnap.counts) do
                if cnt > 0 then
                    bList[#bList + 1] = { id = iid, count = cnt, name = bNames[iid] or ("Item #" .. iid) }
                end
            end
            table.sort(bList, function(a, b) return a.count > b.count end)
            for i = 1, math.min(80, #bList) do
                local bi = bList[i]
                bankOther[#bankOther + 1] = string.format('{"itemId":%d,"name":"%s","count":%d}',
                    bi.id, EscapeJSON(bi.name), bi.count)
            end
        end
        p[#p + 1] = string.format(
            '"professions":{"miningRank":%d,"miningMax":%d,"engRank":%d,"engMax":%d,"firstAidRank":%d,"firstAidMax":%d,"bankSyncedAt":%d,"miningZones":"%s","craftableNow":%d,"sellableCount":%d,"totalSellCopper":%d,"materials":[%s],"recommendations":[%s],"bankItems":[%s]},',
            ps.miningRank or 0, ps.miningMax or 0, ps.engRank or 0, ps.engMax or 0,
            ps.faRank or 0, ps.faMax or 0,
            ps.bankSyncedAt or 0, EscapeJSON(ps.miningZones or ""),
            ps.craftableNowCount or 0, ps.sellableCount or 0, ps.totalSellCopper or 0,
            table.concat(matParts, ","), table.concat(recParts, ","), table.concat(bankOther, ",")
        )
    end

    -- Auto-Rutt (nästa steg-kedja) & Dungeon-paket
    local routeParts = {}
    for _, st in ipairs((Collector.autoRoute and Collector.autoRoute.stops) or {}) do
        routeParts[#routeParts + 1] = string.format(
            '{"step":%d,"kind":"%s","tag":"%s","questId":%d,"title":"%s","zone":"%s","level":%d,"xp":%d,"npc":"%s","x":%.1f,"y":%.1f,"legYards":%d,"travelSec":%d,"viaHearthstone":%s,"distYards":%s}',
            st.stepNum or 0, EscapeJSON(st.kind), EscapeJSON(st.tag), st.questID or 0,
            EscapeJSON(st.title), EscapeJSON(st.zone), st.level or 0, st.xp or 0,
            EscapeJSON(st.targetName),
            ((st.x or 0) > 1 and (st.x or 0) or (st.x or 0) * 100),
            ((st.y or 0) > 1 and (st.y or 0) or (st.y or 0) * 100),
            st.legYards or 0, st.travelSec or 0,
            st.viaHearthstone and "true" or "false",
            st.distFromPlayer and tostring(st.distFromPlayer) or "null"
        )
    end
    p[#p + 1] = string.format('"autoRoute":{"totalXP":%d,"stops":[%s]},',
        (Collector.autoRoute and Collector.autoRoute.totalXP) or 0, table.concat(routeParts, ","))

    local dungParts = {}
    for _, dp in ipairs(Collector.dungeonPacks or {}) do
        local avParts = {}
        for _, aq in ipairs(dp.availableQuests or {}) do
            avParts[#avParts + 1] = string.format('{"id":%d,"title":"%s","xp":%d,"npc":"%s","zone":"%s","x":%.1f,"y":%.1f}',
                aq.questID or 0, EscapeJSON(aq.title), aq.xp or 0, EscapeJSON(aq.npc), EscapeJSON(aq.zone),
                ((aq.x or 0) > 1 and (aq.x or 0) or (aq.x or 0) * 100),
                ((aq.y or 0) > 1 and (aq.y or 0) or (aq.y or 0) * 100))
        end
        local actParts = {}
        for _, aq in ipairs(dp.activeQuests or {}) do
            actParts[#actParts + 1] = string.format('{"id":%d,"title":"%s","xp":%d,"complete":%s}',
                aq.questID or 0, EscapeJSON(aq.title), aq.xp or 0, aq.isComplete and "true" or "false")
        end
        local gParts = {}
        for _, gu in ipairs(dp.gearUpgrades or {}) do
            gParts[#gParts + 1] = string.format('{"slot":"%s","item":"%s","ilvl":%d,"gain":%d}',
                EscapeJSON(gu.slotLabel), EscapeJSON(gu.itemName), gu.ilvl or 0, gu.gain or 0)
        end
        dungParts[#dungParts + 1] = string.format(
            '{"name":"%s","short":"%s","minLevel":%d,"maxLevel":%d,"verdict":"%s","totalCount":%d,"activeCount":%d,"availableCount":%d,"totalXP":%d,"levelsWorth":%.2f,"activeQuests":[%s],"availableQuests":[%s],"gearUpgrades":[%s]}',
            EscapeJSON(dp.dungeonName), EscapeJSON(dp.shortName), dp.minLevel or 0, dp.maxLevel or 0,
            EscapeJSON(dp.verdict), dp.totalCount or 0, dp.activeCount or 0, dp.availableCount or 0,
            dp.totalXP or 0, dp.levelsWorth or 0,
            table.concat(actParts, ","), table.concat(avParts, ","), table.concat(gParts, ",")
        )
    end
    p[#p + 1] = string.format('"dungeonPacks":[%s],', table.concat(dungParts, ","))

    -- Strid, Paladin-roll & Sparade Gear-Sets
    if ns.Combat and ns.Combat.GetRole then
        local rKey = ns.Combat.GetRole()
        local setParts = {}
        for _, sk in ipairs({ "RET", "TANK", "HEAL" }) do
            local si = ns.Gear and ns.Gear.GetEquipmentSetSummary and ns.Gear.GetEquipmentSetSummary(sk) or nil
            if si then
                setParts[#setParts + 1] = string.format(
                    '{"role":"%s","exists":%s,"count":%d,"equippedMatch":%d,"weapons":"%s"}',
                    EscapeJSON(sk), si.exists and "true" or "false",
                    si.count or 0, si.equippedMatch or 0, EscapeJSON(si.weaponSummary or "")
                )
            end
        end
        p[#p + 1] = string.format('"combat":{"role":"%s","gearSets":[%s]},',
            EscapeJSON(rKey), table.concat(setParts, ","))
    end

    -- Gjorda quests (ID-lista + senast inlämnade med namn)
    local sortedIDs = {}
    local recentNamed = {}
    for _, q in ipairs(Collector.completedList or {}) do
        sortedIDs[#sortedIDs + 1] = q.questID
        if q.completedAt and q.completedAt > 0 then
            recentNamed[#recentNamed + 1] = q
        end
    end
    table.sort(sortedIDs)
    table.sort(recentNamed, function(a, b) return (a.completedAt or 0) > (b.completedAt or 0) end)

    p[#p + 1] = string.format('"completedCount":%d,"recentCompleted":[', #sortedIDs)
    for i = 1, math.min(30, #recentNamed) do
        local q = recentNamed[i]
        if i > 1 then p[#p + 1] = "," end
        p[#p + 1] = string.format('{"id":%d,"name":"%s","xp":%d,"at":%d}',
            q.questID or 0, EscapeJSON(q.name), q.xpEarned or 0, q.completedAt or 0)
    end
    p[#p + 1] = '],"completedQuestIDs":['
    local idStrs = {}
    for i, qid in ipairs(sortedIDs) do idStrs[i] = tostring(qid) end
    p[#p + 1] = table.concat(idStrs, ",")
    p[#p + 1] = "]}"

    ns.charDB.mcpSnapshotJSON = table.concat(p)
    ns.charDB.mcpSnapshotTime = time and time() or 0
end

-- ============================================================================
-- JSON / Text Export
-- ============================================================================

function Collector.BuildExportJSON()
    Collector.ScanCompleted()
    Collector.ScanActive()

    local name = UnitName and UnitName("player") or "Unknown"
    local realm = GetRealmName and GetRealmName() or "Unknown"
    local classToken = "UNKNOWN"
    if UnitClass then
        local _, token = UnitClass("player")
        if token then classToken = token end
    end
    local race = UnitRace and UnitRace("player") or "Unknown"
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Neutral"
    local zone = GetRealZoneText and GetRealZoneText() or ""
    local mapID = API.GetPlayerMapID() or 0
    local sum = Collector.activeSummary

    local parts = {}
    parts[#parts + 1] = "{\n"
    parts[#parts + 1] = string.format('  "addon": "ForeverQuestXP",\n  "version": "%s",\n  "exportedAt": %d,\n', ns.VERSION, time and time() or 0)
    parts[#parts + 1] = string.format(
        '  "character": {"name": "%s", "realm": "%s", "class": "%s", "race": "%s", "faction": "%s", "level": %d, "xp": %d, "maxXP": %d, "zone": "%s", "mapID": %d},\n',
        EscapeJSON(name), EscapeJSON(realm), EscapeJSON(classToken), EscapeJSON(race), EscapeJSON(faction),
        sum.playerLevel, sum.playerXP, sum.playerMaxXP, EscapeJSON(zone), mapID
    )

    parts[#parts + 1] = '  "activeQuests": [\n'
    for i, q in ipairs(Collector.activeList) do
        local comma = (i < #Collector.activeList) and "," or ""
        parts[#parts + 1] = string.format(
            '    {"id": %d, "title": "%s", "level": %d, "zone": "%s", "xp": %d, "estimated": %s, "complete": %s, "progress": "%s"}%s\n',
            q.questID, EscapeJSON(q.title), q.level, EscapeJSON(q.zone), q.xp,
            q.xpEstimated and "true" or "false", q.isComplete and "true" or "false",
            EscapeJSON(q.progressText), comma
        )
    end
    parts[#parts + 1] = "  ],\n"

    local sortedIDs = {}
    for _, q in ipairs(Collector.completedList) do
        sortedIDs[#sortedIDs + 1] = q.questID
    end
    table.sort(sortedIDs)

    parts[#parts + 1] = string.format('  "completedCount": %d,\n', #sortedIDs)
    local idStrings = {}
    for i, qid in ipairs(sortedIDs) do
        idStrings[i] = tostring(qid)
    end
    parts[#parts + 1] = '  "completedQuestIDs": [' .. table.concat(idStrings, ",") .. "]\n"
    parts[#parts + 1] = "}"

    return table.concat(parts)
end

function Collector.BuildExportSummary()
    Collector.ScanCompleted()
    Collector.ScanActive()

    local name = UnitName and UnitName("player") or "Unknown"
    local realm = GetRealmName and GetRealmName() or "Unknown"
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Neutral"
    local zone = GetRealZoneText and GetRealZoneText() or ""
    local sum = Collector.activeSummary

    local lines = {}
    lines[#lines + 1] = string.format("=== ForeverQuestXP Export: %s-%s (%s) ===", name, realm, faction)
    lines[#lines + 1] = string.format("Level %d | XP: %s / %s (kvar: %s) | Zon: %s",
        sum.playerLevel, ns.FormatNumber(sum.playerXP), ns.FormatNumber(sum.playerMaxXP), ns.FormatNumber(sum.xpRemaining), zone)
    lines[#lines + 1] = string.format("Aktiva quests: %d (Total XP: %s | Redo att lämna in: %s)",
        sum.totalActive, ns.FormatNumber(sum.totalLogXP), ns.FormatNumber(sum.readyXP))
    lines[#lines + 1] = ""
    lines[#lines + 1] = "-- AKTIVA QUESTS (sorterade på XP) --"

    local sortedActive = {}
    for i, q in ipairs(Collector.activeList) do sortedActive[i] = q end
    table.sort(sortedActive, function(a, b) return a.xp > b.xp end)

    for _, q in ipairs(sortedActive) do
        local est = q.xpEstimated and "~" or ""
        lines[#lines + 1] = string.format("[%d] (Lv%d) %s | %s | %s%s XP | %s",
            q.questID, q.level, q.title, q.zone, est, ns.FormatNumber(q.xp), q.progressText)
    end

    lines[#lines + 1] = ""
    lines[#lines + 1] = string.format("-- GJORDA QUESTS (%d st) --", #Collector.completedList)
    local sortedDone = {}
    for i, q in ipairs(Collector.completedList) do sortedDone[i] = q end
    table.sort(sortedDone, function(a, b) return a.questID < b.questID end)

    for _, q in ipairs(sortedDone) do
        if q.hasName then
            lines[#lines + 1] = string.format("[%d] %s", q.questID, q.name)
        else
            lines[#lines + 1] = string.format("[%d]", q.questID)
        end
    end

    return table.concat(lines, "\n")
end
