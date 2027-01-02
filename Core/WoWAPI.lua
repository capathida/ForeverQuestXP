local _, ns = ...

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
        if ok and mapID and not (issecretvalue and issecretvalue(mapID)) then
            return mapID
        end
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
