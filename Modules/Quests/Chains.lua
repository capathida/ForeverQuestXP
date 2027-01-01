local _, ns = ...

local DB = ns.DB
local Collector = ns.Collector

local QData = ns.Data.Quests
local CUSTOM_PREREQ_FIXES = QData.CUSTOM_PREREQ_FIXES

local issecretvalue = issecretvalue or function() return false end

Collector.reverseChainIndex = nil
Collector.skippedBreadcrumbs = {}
Collector._notifiedBreadcrumbs = {}
Collector._lastDialog = { npcID = nil, time = 0 }

-- ============================================================================
-- 53-bit Safe Bitmask Helper (Stödjer Forever-raser på bit 32/33 som Skyborne!)
-- ============================================================================

function Collector.HasBitOverlap(mask, playerBit)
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

-- ============================================================================
-- Chain Tracer & Reverse Chain Index (QuestieDB)
-- ============================================================================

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
        if qs and Collector.HasBitOverlap(qs.requiredRaces, raceBit) and Collector.HasBitOverlap(qs.requiredClasses, classBit) then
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

function Collector.TraceChain(currentQuestID, playerLevel, completedMap, activeMap, raceBit, classBit)
    local chain = {}
    local remainingXP = 0
    local remainingSteps = 0
    local currentStepIndex = 1
    local visited = {}

    local function BuildStepRecord(qid, isCurrent)
        local qs = DB.GetQuestScalars and DB.GetQuestScalars(qid) or DB.GetQuestData(qid)
        if not qs then return nil end

        local cached = ns.globalDB and ns.globalDB.questCache[qid]
        local xp, isEst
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

        local function PickPrev(idList)
            if type(idList) ~= "table" then return nil end
            local fallback = nil
            for _, pid in ipairs(idList) do
                if type(pid) == "number" and pid > 0 and not visitedBack[pid] then
                    local pScalars = DB.GetQuestScalars and DB.GetQuestScalars(pid) or DB.GetQuestData(pid)
                    if pScalars
                        and Collector.HasBitOverlap(pScalars.requiredRaces, raceBit)
                        and Collector.HasBitOverlap(pScalars.requiredClasses, classBit)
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

        local prevID = PickPrev(qd.preQuestSingle) or PickPrev(qd.preQuestGroup)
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
                        and Collector.HasBitOverlap(nsData.requiredRaces, raceBit)
                        and Collector.HasBitOverlap(nsData.requiredClasses, classBit)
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
-- Prerequisite & Availability Evaluation
-- ============================================================================

function Collector.BuildPlayerSkillsMap()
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

function Collector.ArePrereqsMet(qd, completedMap, activeMap, playerSkills, playerFactionCode)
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

function Collector.ExtractNpcList(entityTable)
    if type(entityTable) ~= "table" then return nil end
    local list = entityTable[1] or entityTable.npcIds or entityTable.NPC
    if type(list) == "table" and #list > 0 then
        return list
    end
    return nil
end

function Collector.HasNonNpcStarter(startedBy)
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
    if Collector.HasNonNpcStarter(qd.startedBy) then return false end

    local startNpcs = Collector.ExtractNpcList(qd.startedBy)
    local finishNpcs = Collector.ExtractNpcList(qd.finishedBy)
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

function Collector.BuildEngagedNpcMap(completedMap, activeMap)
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

function Collector.CheckBypassedBreadcrumb(qd, engagedNpcMap)
    if not Collector.IsPureBreadcrumbQuest(qd) or not engagedNpcMap then
        return false, nil, nil
    end
    local finishNpcs = Collector.ExtractNpcList(qd.finishedBy)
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
    if not ok or not guid or issecretvalue(guid) or type(guid) ~= "string" then return nil end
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

    local rawNpcName = UnitName and UnitName("npc")
    if rawNpcName and issecretvalue(rawNpcName) then
        rawNpcName = nil
    end
    local npcName = rawNpcName or (DB.GetNpcName and DB.GetNpcName(npcID)) or ("NPC #" .. npcID)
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
