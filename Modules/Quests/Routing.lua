local _, ns = ...

local API = ns.API
local DB = ns.DB
local Collector = ns.Collector

local ZERO_XP_MACHINE_QUESTS = ns.Data.Quests.ZERO_XP_MACHINE_QUESTS
local issecretvalue = issecretvalue or function() return false end

Collector.autoRoute = { stops = {}, totalXP = 0, builtAt = 0 }
Collector.dungeonPacks = {}

-- ============================================================================
-- Active Quest Clustering ("Gör ihop" inom 400 yd)
-- ============================================================================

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
-- Objective Overlap Analyzer ("Missade quests innan du beger dig ut!")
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

                local oDist = API.ComputeDistanceYards(playerPos, objLoc.mapID, objLoc.x, objLoc.y)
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
-- Best Zones Aggregator & Smart Coach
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
    local rawClassName = UnitClass and UnitClass("player") or nil
    local className = (rawClassName and not issecretvalue(rawClassName)) and rawClassName or "Klass"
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
-- Auto-Rutt (Kortaste väg-kedjan 1 -> 2 -> 3... för HUD & MCP)
-- ============================================================================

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
                local leg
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
-- Dungeon-paket ("Är en runda i den här dungeonen värd det nu?")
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
