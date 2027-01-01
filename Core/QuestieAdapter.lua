local ADDON_NAME, ns = ...

local API = ns.API
local DB = ns.DB

-- ============================================================================
-- Optional QuestieDB / LibQuestieDB Adapter (Zero hard dependency)
-- ============================================================================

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
                    if API.ClearAreaMapCache then API.ClearAreaMapCache() end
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
            if API.ClearAreaMapCache then API.ClearAreaMapCache() end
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
                if API.ClearAreaMapCache then API.ClearAreaMapCache() end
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

    return bestUnfinished or bestAny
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
