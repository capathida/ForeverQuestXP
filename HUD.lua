local _, ns = ...

local Collector = ns.Collector
local API = ns.API
local HUD = ns.HUD

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

HUD.initializedWorld = false
HUD.pendingQuestXPQueue = {} -- FIFO-kö av { at = GetTime(), amount = N, counted = bool }
HUD.recentMobGains = {}      -- FIFO-kö av { at = GetTime(), amount = N, bucketTime = T, killCounted = bool } för exakt omklassning om PLAYER_XP_UPDATE kom före QUEST_TURNED_IN!
HUD.ticker = nil

local SESSION_SCHEMA_VERSION = 2
local SESSION_TIMEOUT_SECONDS = 3600 -- Behåll session över /reload / kort paus (1 timme)
local AFK_GAP_THRESHOLD = 300        -- Gap > 5 min utan XP räknas som AFK-paus (påverkar ej XP/h)
local QUEST_WINDOW_SECONDS = 3600    -- Rullande 60-minutersfönster för Quest-XP
local QUEST_MIN_DENOM_SECONDS = 600  -- Minst 10 min nämnare för Quest-XP (stoppar jojo-spikar efter inlämning!)
local MOB_WINDOW_SECONDS = 900       -- Rullande 15-minutersfönster för Monster-XP
local MOB_MIN_DENOM_SECONDS = 120    -- Minst 2 min nämnare för Monster-XP
local BUCKET_SIZE = 15               -- 15-sekunders buckets för kompakt lagring
local QUEST_XP_CORRELATION_WINDOW = 1.5 -- Kort tidsfönster (s) för att para ihop PLAYER_XP_UPDATE och QUEST_TURNED_IN
local QUEST_XP_QUEUE_MAX = 20

-- Viktiga Paladin-milstolpar för snabb levling
local PALADIN_MILESTONES = {
    { minLvl = 10, maxLvl = 16, checkDoneIDs = { 1644, 1648, 2998, 3000 }, text = "Lv 12: Tome of Divinity (Resurrection)" },
    { minLvl = 18, maxLvl = 27, checkDoneIDs = { 1654 },                   text = "Lv 20: Verigan's Fist (grym 2H-mace!)" },
    { minLvl = 38, maxLvl = 42, checkDoneIDs = { 1661 },                   text = "Lv 40: Summon Warhorse (gratis mount! + Plate!)" },
    { minLvl = 48, maxLvl = 55, checkDoneIDs = { 8418, 8420, 8421 },       text = "Lv 50: Paladin Sunken Temple-quest" },
    { minLvl = 58, maxLvl = 60, checkDoneIDs = { 7647 },                   text = "Lv 60: Charger (100% mount-kedjan)" },
}

local MAJOR_HUBS = {
    ["Stormwind City"] = true,
    ["Ironforge"] = true,
    ["Darnassus"] = true,
    ["Orgrimmar"] = true,
    ["Thunder Bluff"] = true,
    ["Undercity"] = true,
    ["Booty Bay"] = true,
}

local PALADIN_TRAINER_HIGHLIGHTS = {
    [10] = "Redemption-kedjan & nya ranks",
    [12] = "Purify & nya spell-ranks",
    [20] = "Flash of Light, Seal & Verigan's Fist!",
    [30] = "Divine Intervention & nya ranks",
    [32] = "Nya spell-ranks hos Paladin-tränare!",
    [34] = "Nya spell-ranks hos Paladin-tränare!",
    [36] = "Concentration Aura & nya ranks!",
    [38] = "Nya spell-ranks hos Paladin-tränare!",
    [40] = "GRATIS MOUNT (Warhorse) + PLATE-ARMOR!",
    [42] = "Cleanse & nya spell-ranks!",
    [50] = "Nya ranks + Sunken Temple klassquest!",
    [60] = "Charger (100% mount) & max ranks!",
}

local function GetTrainerHint(playerLevel)
    local classToken = UnitClass and select(2, UnitClass("player")) or nil
    if ns.charDB then
        local needLvl = tonumber(ns.charDB.needsTrainerLevel) or 0
        local checkedLvl = tonumber(ns.charDB.trainerCheckedLevel) or 0
        if playerLevel >= 4 and (playerLevel % 2 == 0) and checkedLvl < playerLevel and needLvl < playerLevel then
            ns.charDB.needsTrainerLevel = playerLevel
            needLvl = playerLevel
        end
        if needLvl >= 4 and checkedLvl < needLvl then
            if classToken == "PALADIN" and PALADIN_TRAINER_HIGHLIGHTS[needLvl] then
                return string.format("Lv %d: %s", needLvl, PALADIN_TRAINER_HIGHLIGHTS[needLvl])
            end
            return string.format("Lv %d: Besök klasstränare för nya spell-ranks!", needLvl)
        end
    end

    local ps = ns.Professions and ns.Professions.summary
    if ps then
        if (ps.miningRank or 0) > 0 and (ps.miningMax or 0) > 0 and ps.miningMax < 300 and ps.miningRank >= (ps.miningMax - 5) then
            return string.format("Mining %d/%d – träna nästa nivå!", ps.miningRank, ps.miningMax)
        end
        if (ps.engRank or 0) > 0 and (ps.engMax or 0) > 0 and ps.engMax < 300 and ps.engRank >= (ps.engMax - 5) then
            return string.format("Engineering %d/%d – träna nästa nivå!", ps.engRank, ps.engMax)
        end
        if (ps.faRank or 0) > 0 and (ps.faMax or 0) > 0 and ps.faMax < 300 and ps.faRank >= (ps.faMax - 5) then
            return string.format("First Aid %d/%d – uppgradera/köp bok!", ps.faRank, ps.faMax)
        end
    end
    return nil
end

local function GetFreeBagSlots()
    local free = 0
    local totalCap = 0
    local maxBag = NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local numSlots = 0
        if C_Container and C_Container.GetContainerNumSlots then
            local okS, s = pcall(C_Container.GetContainerNumSlots, bag)
            if okS then numSlots = tonumber(s) or 0 end
        elseif GetContainerNumSlots then
            local okS, s = pcall(GetContainerNumSlots, bag)
            if okS then numSlots = tonumber(s) or 0 end
        end
        local f, bType = nil, 0
        if C_Container and C_Container.GetContainerNumFreeSlots then
            local ok, n, t = pcall(C_Container.GetContainerNumFreeSlots, bag)
            if ok then f, bType = tonumber(n) or 0, tonumber(t) or 0 end
        elseif GetContainerNumFreeSlots then
            local ok, n, t = pcall(GetContainerNumFreeSlots, bag)
            if ok then f, bType = tonumber(n) or 0, tonumber(t) or 0 end
        end
        if f and bType == 0 and numSlots > 0 then
            totalCap = totalCap + numSlots
            free = free + f
        end
    end
    if totalCap == 0 then
        return 99 -- Väskor ej laddade ännu vid inloggning
    end
    return free
end

local function GetLowestDurabilityPct()
    if not GetInventoryItemDurability then return 100 end
    local lowest = 100
    for slot = 1, 18 do
        local ok, cur, maxD = pcall(GetInventoryItemDurability, slot)
        if ok and cur and maxD and maxD > 0 then
            local pct = math.floor((cur / maxD) * 100 + 0.5)
            if pct < lowest then lowest = pct end
        end
    end
    return lowest
end

local function GetTownCheckStrip(sum, dingReady)
    local parts = {}
    local totalActive = (sum and sum.totalActive) or 0
    local cap = (sum and sum.questCap) or ns.QUEST_LOG_CAP or 40
    if totalActive >= (cap - 2) then
        parts[#parts + 1] = string.format("|cffff4444Logg:%d/%d!|r", totalActive, cap)
    elseif totalActive >= (cap - 5) then
        parts[#parts + 1] = string.format("|cffffd166Logg:%d/%d|r", totalActive, cap)
    end

    local freeBags = GetFreeBagSlots()
    if freeBags <= 1 then
        parts[#parts + 1] = string.format("|cffff4444Väska:%d fri!|r", freeBags)
    elseif freeBags <= 4 then
        parts[#parts + 1] = string.format("|cffffd166Väska:%d fria|r", freeBags)
    end

    local durPct = GetLowestDurabilityPct()
    if durPct <= 15 then
        parts[#parts + 1] = string.format("|cffff4444Rep:%d%%!|r", durPct)
    elseif durPct <= 30 then
        parts[#parts + 1] = string.format("|cffffaa44Rep:%d%%|r", durPct)
    end

    if sum and (sum.readyDecayCount or 0) >= 1 then
        parts[#parts + 1] = string.format("|cffffaa44Decay:%dq|r", sum.readyDecayCount)
    end

    if (dingReady or (sum and (sum.readyCount or 0) >= 3)) and API and API.GetHearthstoneInfo then
        local hs = API.GetHearthstoneInfo()
        if hs and hs.isReady then
            local bz = (hs.bindZone and hs.bindZone ~= "") and (" " .. hs.bindZone) or ""
            parts[#parts + 1] = "|cff44dd66HS redo" .. bz .. "|r"
        end
    end

    if #parts > 0 then
        return "|cff88aacc[Stadscheck]|r " .. table.concat(parts, " | ")
    end
    return nil
end

local function ComputeLiveStopDistance(stop)
    if not stop then return nil end
    if stop.contID and stop.wx and stop.wy then
        local pPos = API and API.GetPlayerWorldPos and API.GetPlayerWorldPos() or nil
        if pPos and pPos.continentID and pPos.worldX and pPos.worldY then
            if pPos.continentID == stop.contID then
                local dx = stop.wx - pPos.worldX
                local dy = stop.wy - pPos.worldY
                return math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
            end
            return nil
        end
    end
    return stop.distFromPlayer
end

function HUD.OnLevelUp(newLevel)
    newLevel = tonumber(newLevel) or (UnitLevel and UnitLevel("player")) or 1
    local classToken = UnitClass and select(2, UnitClass("player")) or nil
    if ns.charDB and (newLevel % 2 == 0 or newLevel == 40) then
        ns.charDB.needsTrainerLevel = newLevel
    end

    local msg = nil
    if classToken == "PALADIN" and PALADIN_TRAINER_HIGHLIGHTS[newLevel] then
        msg = PALADIN_TRAINER_HIGHLIGHTS[newLevel]
    elseif (newLevel % 2 == 0) and newLevel >= 4 then
        msg = string.format("Nya spell-ranks finns att träna för Lv %d nästa gång du är i stan!", newLevel)
    end
    if msg then
        ns.Print(string.format("|cfff48cba[DING Lv %d!]|r %s", newLevel, msg))
    end

    local ps = ns.Professions and ns.Professions.summary
    if ps then
        if (ps.miningRank or 0) > 0 and (ps.miningMax or 0) > 0 and ps.miningMax < 300 and ps.miningRank >= (ps.miningMax - 10) then
            ns.Print(string.format("|cffffd166[Yrkes-tips]|r Mining %d/%d – passa på att uppgradera Mining hos tränaren!", ps.miningRank, ps.miningMax))
        end
        if (ps.engRank or 0) > 0 and (ps.engMax or 0) > 0 and ps.engMax < 300 and ps.engRank >= (ps.engMax - 10) then
            ns.Print(string.format("|cffffd166[Yrkes-tips]|r Engineering %d/%d – besök Engineering-tränaren!", ps.engRank, ps.engMax))
        end
    end
    HUD.Update()
end

function HUD.OnCityEntered(zoneName)
    if not zoneName or not MAJOR_HUBS[zoneName] then return end
    local lvl = UnitLevel and UnitLevel("player") or 1
    if HUD._lastCityRemindKey == (zoneName .. "_" .. lvl) then return end

    local hint = GetTrainerHint(lvl)
    if hint then
        HUD._lastCityRemindKey = zoneName .. "_" .. lvl
        ns.Print(string.format("|cff4cc9f0[Välkommen till %s]|r %s", zoneName, hint))
    end
end

function HUD.OnTrainerOpened()
    if IsTradeskillTrainer and IsTradeskillTrainer() then
        return
    end
    if ns.charDB then
        local lvl = UnitLevel and UnitLevel("player") or 1
        ns.charDB.trainerCheckedLevel = lvl
        ns.charDB.needsTrainerLevel = 0
    end
    HUD.Update()
end

local IsSecret = issecretvalue or function() return false end

local function GetActivePaladinMilestone(playerLevel)
    if not UnitClass then return nil end
    local _, classToken = UnitClass("player")
    if not classToken or IsSecret(classToken) then return nil end
    if classToken ~= "PALADIN" then return nil end

    for _, m in ipairs(PALADIN_MILESTONES) do
        if playerLevel >= m.minLvl and playerLevel <= m.maxLvl then
            local alreadyDone = false
            for _, qid in ipairs(m.checkDoneIDs) do
                if Collector.completedMap[qid] or API.IsQuestCompleted(qid) then
                    alreadyDone = true
                    break
                end
            end
            if not alreadyDone then
                return m.text
            end
        end
    end
    return nil
end

local function FormatDuration(seconds)
    if not seconds or seconds <= 0 or seconds > 360000 then
        return "--"
    end
    local mins = math.floor(seconds / 60 + 0.5)
    if mins < 1 then
        return "<1m"
    elseif mins < 60 then
        return string.format("%dm", mins)
    else
        local hrs = math.floor(mins / 60)
        local rem = mins % 60
        return string.format("%dh %02dm", hrs, rem)
    end
end

local function GetNow()
    return time and time() or 0
end

local function EnsureSession(forceReset)
    if not ns.charDB then ns.InitSavedVariables() end
    local now = GetNow()
    local curXP = UnitXP and UnitXP("player") or 0
    local curMax = UnitXPMax and UnitXPMax("player") or 1
    local curLvl = UnitLevel and UnitLevel("player") or 1
    if curMax <= 0 then curMax = 1 end

    local sess = ns.charDB.xpSession
    local expired = (not sess)
        or (type(sess) ~= "table")
        or (sess.schemaVersion ~= SESSION_SCHEMA_VERSION)
        or (not sess.startTime)
        or ((now - (sess.lastSeenTime or sess.startTime)) > SESSION_TIMEOUT_SECONDS)

    if forceReset or expired then
        sess = {
            schemaVersion = SESSION_SCHEMA_VERSION,
            startTime = now,
            lastSeenTime = now,
            lastActivityTime = now,
            afkSeconds = 0,
            totalXP = 0,
            questXP = 0,
            mobXP = 0,
            mobKills = 0,
            questsTurnedIn = 0,
            lastXP = curXP,
            lastMaxXP = curMax,
            lastLevel = curLvl,
            buckets = {}, -- { { t = bucketTs, q = questXP, m = mobXP, k = mobKills }, ... }
        }
        ns.charDB.xpSession = sess
    else
        sess.totalXP = sess.totalXP or 0
        sess.questXP = sess.questXP or 0
        sess.mobXP = sess.mobXP or 0
        sess.mobKills = sess.mobKills or 0
        sess.questsTurnedIn = sess.questsTurnedIn or 0
        sess.afkSeconds = sess.afkSeconds or 0
        sess.lastActivityTime = sess.lastActivityTime or sess.lastSeenTime or now
        if type(sess.buckets) ~= "table" then
            sess.buckets = {}
        end
        sess.lastSeenTime = now
        if sess.lastXP == nil or sess.lastLevel == nil then
            sess.lastXP = curXP
            sess.lastMaxXP = curMax
            sess.lastLevel = curLvl
        end
    end

    return sess
end

local function RecordBucket(sess, now, fromQuest, fromMob, mobKillInc)
    local bTime = math.floor(now / BUCKET_SIZE) * BUCKET_SIZE
    local buckets = sess.buckets
    local last = buckets[#buckets]
    if last and last.t == bTime then
        last.q = (last.q or 0) + fromQuest
        last.m = (last.m or 0) + fromMob
        last.k = (last.k or 0) + mobKillInc
    else
        buckets[#buckets + 1] = {
            t = bTime,
            q = fromQuest,
            m = fromMob,
            k = mobKillInc,
        }
    end

    -- Rensa buckets äldre än 65 min så SavedVariables alltid förblir pytteliten
    local cutoff = now - (QUEST_WINDOW_SECONDS + 300)
    while #buckets > 0 and (buckets[1].t or 0) < cutoff do
        table.remove(buckets, 1)
    end
end

-- Beräknar aktiv tid (exkl. AFK-pauser > 5 min) och rullande stabiliserade XP/h-värden!
local function ComputeMetrics(sess)
    local now = GetNow()
    local buckets = sess.buckets or {}

    -- Räkna total aktiv sessionstid (utan AFK-pauser)
    local rawElapsed = math.max(1, now - (sess.startTime or now))
    local trailingGap = math.max(0, now - (sess.lastActivityTime or now))
    local currentAfk = (trailingGap > AFK_GAP_THRESHOLD) and (trailingGap - AFK_GAP_THRESHOLD) or 0
    local activeSessionSecs = math.max(1, rawElapsed - (sess.afkSeconds or 0) - currentAfk)

    -- Räkna rullande Monster-XP (senaste 15 min) & rullande Quest-XP (senaste 60 min)
    local mobCutoff = now - MOB_WINDOW_SECONDS
    local questCutoff = now - QUEST_WINDOW_SECONDS
    local winMobXP, winMobKills = 0, 0
    local winQuestXP = 0

    -- Räkna även bort AFK-pauser inuti fönstren
    local function ActiveWindowSeconds(windowSecs)
        local winStart = math.max(sess.startTime or now, now - windowSecs)
        local span = math.max(1, now - winStart)
        local prevT = winStart
        local afkInWin = 0
        for _, b in ipairs(buckets) do
            local bt = b.t or 0
            if bt >= winStart then
                local gap = bt - prevT
                if gap > AFK_GAP_THRESHOLD then
                    afkInWin = afkInWin + (gap - AFK_GAP_THRESHOLD)
                end
                prevT = bt
            end
        end
        local endGap = now - prevT
        if endGap > AFK_GAP_THRESHOLD then
            afkInWin = afkInWin + (endGap - AFK_GAP_THRESHOLD)
        end
        return math.max(1, span - afkInWin)
    end

    for _, b in ipairs(buckets) do
        local bt = b.t or 0
        if bt >= questCutoff then
            winQuestXP = winQuestXP + (b.q or 0)
        end
        if bt >= mobCutoff then
            winMobXP = winMobXP + (b.m or 0)
            winMobKills = winMobKills + (b.k or 0)
        end
    end

    local activeQuestWinSecs = ActiveWindowSeconds(QUEST_WINDOW_SECONDS)
    local activeMobWinSecs = ActiveWindowSeconds(MOB_WINDOW_SECONDS)

    -- Dämpade nämnare så att en enskild quest-inlämning eller första mobben ALDRIG ger falska jojo-spikar!
    local questDenom = math.max(QUEST_MIN_DENOM_SECONDS, activeQuestWinSecs)
    local mobDenom = math.max(MOB_MIN_DENOM_SECONDS, activeMobWinSecs)

    local questXPH = (winQuestXP > 0) and math.floor((winQuestXP / questDenom) * 3600 + 0.5) or 0
    local mobXPH = (winMobXP > 0) and math.floor((winMobXP / mobDenom) * 3600 + 0.5) or 0
    local totalXPH = questXPH + mobXPH

    -- Fallback om spelaren har gammal session-XP utan buckets (t.ex. direkt efter uppgradering från v0.5.1)
    if totalXPH == 0 and (sess.totalXP or 0) > 0 then
        local qDen = math.max(QUEST_MIN_DENOM_SECONDS, activeSessionSecs)
        local mDen = math.max(MOB_MIN_DENOM_SECONDS, activeSessionSecs)
        questXPH = math.floor(((sess.questXP or 0) / qDen) * 3600 + 0.5)
        mobXPH = math.floor(((sess.mobXP or 0) / mDen) * 3600 + 0.5)
        totalXPH = questXPH + mobXPH
    end

    local isWarmingUp = (activeSessionSecs < 180) -- Under 3 min visar vi att prognosen stabiliseras
    local avgPerMob = ((sess.mobKills or 0) > 0) and math.floor((sess.mobXP or 0) / sess.mobKills + 0.5) or 0

    return {
        activeSessionSecs = activeSessionSecs,
        totalXPH = totalXPH,
        questXPH = questXPH,
        mobXPH = mobXPH,
        totalXP = sess.totalXP or 0,
        questXP = sess.questXP or 0,
        mobXP = sess.mobXP or 0,
        mobKills = sess.mobKills or 0,
        questsTurnedIn = sess.questsTurnedIn or 0,
        avgPerMob = avgPerMob,
        isWarmingUp = isWarmingUp,
    }
end

function HUD.GetCurrentMetrics()
    local sess = EnsureSession(false)
    return ComputeMetrics(sess)
end

function HUD.ResetSession()
    -- Spara kopia i minnet så användaren alltid kan ångra en oavsiktlig nollställning!
    if ns.charDB and type(ns.charDB.xpSession) == "table" and (ns.charDB.xpSession.totalXP or 0) > 0 then
        HUD.previousSession = ns.charDB.xpSession
    end
    HUD.pendingQuestXPQueue = {}
    HUD.recentMobGains = {}
    EnsureSession(true)
    HUD.Update()
end

function HUD.UndoReset()
    if not HUD.previousSession then
        ns.Print("Finns ingen tidigare XP-session att ångra.")
        return false
    end
    if not ns.charDB then ns.InitSavedVariables() end
    ns.charDB.xpSession = HUD.previousSession
    HUD.previousSession = nil
    ns.charDB.xpSession.lastSeenTime = GetNow()
    HUD.Update()
    ns.Print("Återställde din tidigare XP-session!")
    return true
end

function HUD.OnEnteringWorld()
    HUD.initializedWorld = true
    local sess = EnsureSession(false)
    local curXP = UnitXP and UnitXP("player") or 0
    local curMax = UnitXPMax and UnitXPMax("player") or 1
    local curLvl = UnitLevel and UnitLevel("player") or 1
    if curMax <= 0 then curMax = 1 end

    if sess.lastMaxXP == nil or sess.lastMaxXP <= 1 then
        sess.lastXP = curXP
        sess.lastMaxXP = curMax
        sess.lastLevel = curLvl
    end
    sess.lastSeenTime = GetNow()
    HUD.Update()
end

local function PruneXPQueue(queue, nowHi)
    if type(queue) ~= "table" then return end
    local writeIdx = 1
    for readIdx = 1, #queue do
        local entry = queue[readIdx]
        if entry and (entry.amount or 0) > 0 and (nowHi - (entry.at or 0)) <= QUEST_XP_CORRELATION_WINDOW then
            queue[writeIdx] = entry
            writeIdx = writeIdx + 1
        end
    end
    for i = writeIdx, #queue do
        queue[i] = nil
    end
end

local function PushXPQueue(queue, entry)
    if #queue >= QUEST_XP_QUEUE_MAX then
        table.remove(queue, 1)
    end
    queue[#queue + 1] = entry
end

local function ReclassifyBucket(sess, bucketTime, amount, decKill)
    if not sess or type(sess.buckets) ~= "table" or amount <= 0 then return end
    for i = #sess.buckets, 1, -1 do
        local b = sess.buckets[i]
        if b.t == bucketTime then
            local move = math.min(amount, b.m or 0)
            b.m = math.max(0, (b.m or 0) - move)
            b.q = (b.q or 0) + move
            if decKill and (b.k or 0) > 0 then
                b.k = b.k - 1
            end
            return
        end
    end
end

function HUD.RecordQuestTurnInXP(xpReward)
    xpReward = tonumber(xpReward) or 0
    if xpReward <= 0 then return end
    local nowHi = GetTime and GetTime() or GetNow()
    local sess = EnsureSession(false)

    HUD.recentMobGains = HUD.recentMobGains or {}
    HUD.pendingQuestXPQueue = HUD.pendingQuestXPQueue or {}
    PruneXPQueue(HUD.recentMobGains, nowHi)
    PruneXPQueue(HUD.pendingQuestXPQueue, nowHi)

    local remaining = xpReward
    local questCounted = false

    local function ConsumeMobGainAt(idx)
        local entry = HUD.recentMobGains[idx]
        if not entry or (entry.amount or 0) <= 0 or remaining <= 0 then return end
        local move = math.min(remaining, entry.amount)
        if move <= 0 then return end

        entry.amount = entry.amount - move
        remaining = remaining - move

        local decKill = false
        if entry.amount <= 0 then
            if entry.killCounted then
                decKill = true
                entry.killCounted = false
            end
            table.remove(HUD.recentMobGains, idx)
        end

        sess.mobXP = math.max(0, (sess.mobXP or 0) - move)
        sess.questXP = (sess.questXP or 0) + move
        if decKill and (sess.mobKills or 0) > 0 then
            sess.mobKills = sess.mobKills - 1
        end
        if not questCounted then
            sess.questsTurnedIn = (sess.questsTurnedIn or 0) + 1
            questCounted = true
        end
        ReclassifyBucket(sess, entry.bucketTime, move, decKill)
    end

    -- Fall 1 (vanligast i WoW!): PLAYER_XP_UPDATE triggade några ms FÖRE QUEST_TURNED_IN!
    -- Försök först hitta en exakt match i FIFO-kön (skyddar riktiga mob-kills strax innan inlämning),
    -- annars konsumera i FIFO-ordning och rensa förbrukade poster explicit.
    for i = 1, #HUD.recentMobGains do
        if HUD.recentMobGains[i].amount == remaining then
            ConsumeMobGainAt(i)
            break
        end
    end
    while remaining > 0 and #HUD.recentMobGains > 0 do
        ConsumeMobGainAt(1)
    end

    -- Fall 2: QUEST_TURNED_IN kom FÖRE PLAYER_XP_UPDATE -> köa resterande i kort FIFO-buffert
    if remaining > 0 then
        PushXPQueue(HUD.pendingQuestXPQueue, {
            at = nowHi,
            amount = remaining,
            counted = questCounted,
        })
        HUD.SyncXP(true)
        if C_Timer and C_Timer.After then
            C_Timer.After(0.2, function()
                HUD.SyncXP(false)
            end)
        end
    else
        HUD.Update()
    end
end

function HUD.SyncXP(isQuestEvent, overrideLevel)
    if not HUD.initializedWorld then return end
    local curXP = UnitXP and UnitXP("player") or 0
    local curMax = UnitXPMax and UnitXPMax("player") or 0
    local curLvl = tonumber(overrideLevel) or (UnitLevel and UnitLevel("player")) or 0
    if curMax <= 0 or curLvl <= 0 then return end

    local sess = EnsureSession(false)
    local now = GetNow()
    local nowHi = GetTime and GetTime() or now
    sess.lastSeenTime = now

    -- Undvik level-up race där UnitXP rullar över till 0 innan UnitLevel hinner ticka upp!
    if curLvl == (sess.lastLevel or curLvl) and curXP < (sess.lastXP or 0) then
        return
    end

    local gained = 0
    if curLvl > (sess.lastLevel or curLvl) then
        gained = math.max(0, (sess.lastMaxXP or curMax) - (sess.lastXP or 0)) + curXP
    elseif curXP > (sess.lastXP or 0) then
        gained = curXP - (sess.lastXP or 0)
    end

    if gained > 0 then
        local gap = now - (sess.lastActivityTime or now)
        if gap > AFK_GAP_THRESHOLD then
            sess.afkSeconds = (sess.afkSeconds or 0) + (gap - AFK_GAP_THRESHOLD)
        end
        sess.lastActivityTime = now

        HUD.pendingQuestXPQueue = HUD.pendingQuestXPQueue or {}
        HUD.recentMobGains = HUD.recentMobGains or {}
        PruneXPQueue(HUD.pendingQuestXPQueue, nowHi)
        PruneXPQueue(HUD.recentMobGains, nowHi)

        local fromQuest = 0
        local questInc = 0
        local leftToAllocate = gained

        local function ConsumePendingQuestAt(idx)
            local entry = HUD.pendingQuestXPQueue[idx]
            if not entry or (entry.amount or 0) <= 0 or leftToAllocate <= 0 then return end
            local take = math.min(leftToAllocate, entry.amount)
            if take <= 0 then return end
            entry.amount = entry.amount - take
            fromQuest = fromQuest + take
            leftToAllocate = leftToAllocate - take
            if not entry.counted then
                questInc = questInc + 1
                entry.counted = true
            end
            if entry.amount <= 0 then
                table.remove(HUD.pendingQuestXPQueue, idx)
            end
        end

        for i = 1, #HUD.pendingQuestXPQueue do
            if HUD.pendingQuestXPQueue[i].amount == leftToAllocate then
                ConsumePendingQuestAt(i)
                break
            end
        end
        while leftToAllocate > 0 and #HUD.pendingQuestXPQueue > 0 do
            ConsumePendingQuestAt(1)
        end

        local fromMob = gained - fromQuest
        local mobKillInc = (fromMob > 0) and 1 or 0

        sess.totalXP = (sess.totalXP or 0) + gained
        sess.questXP = (sess.questXP or 0) + fromQuest
        sess.mobXP = (sess.mobXP or 0) + fromMob
        sess.mobKills = (sess.mobKills or 0) + mobKillInc
        sess.questsTurnedIn = (sess.questsTurnedIn or 0) + questInc

        local bTime = math.floor(now / BUCKET_SIZE) * BUCKET_SIZE
        RecordBucket(sess, now, fromQuest, fromMob, mobKillInc)

        -- Köa färskt mob-hopp i kort FIFO ifall QUEST_TURNED_IN anländer millisekunden efter
        if fromMob > 0 then
            PushXPQueue(HUD.recentMobGains, {
                at = nowHi,
                amount = fromMob,
                bucketTime = bTime,
                killCounted = (mobKillInc > 0),
            })
        end
    elseif isQuestEvent then
        sess.lastActivityTime = now
    end

    sess.lastXP = curXP
    sess.lastMaxXP = curMax
    sess.lastLevel = curLvl

    HUD.Update()
end

function HUD.OnXPChanged(overrideLevel)
    HUD.SyncXP(false, overrideLevel)
end

function HUD.BuildFrame()
    if HUD.frame then return HUD.frame end

    local f = CreateFrame("Frame", "ForeverQuestXPHUD", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(324, 78)
    f:SetFrameStrata("LOW")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")

    local s = ns.globalDB and ns.globalDB.settings or {}
    f:SetPoint(s.hudPoint or "TOP", UIParent, s.hudPoint or "TOP", s.hudX or 0, s.hudY or -60)

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.06, 0.07, 0.10, 0.88)
        f:SetBackdropBorderColor(0.28, 0.36, 0.50, 0.90)
    end

    f:SetScript("OnDragStart", function(self)
        self._dragging = true
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self._dragging = false
        local point, _, _, x, y = self:GetPoint()
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.hudPoint = point or "TOP"
            ns.globalDB.settings.hudX = math.floor((x or 0) + 0.5)
            ns.globalDB.settings.hudY = math.floor((y or 0) + 0.5)
        end
    end)

    f:SetScript("OnMouseUp", function(self, button)
        if self._dragging then return end
        if button == "RightButton" then
            if IsShiftKeyDown and IsShiftKeyDown() then
                HUD.ResetSession()
                ns.Print("XP/timme-sessionen nollställd. (Råkade du? Skriv |cffffffff/fqxp undo|r för att ångra!)")
            else
                ns.Print("Håll in |cffffffffShift + högerklick|r på HUD:en (eller skriv |cffffffff/fqxp resetxp|r) för att nollställa sessionen.")
            end
        elseif button == "LeftButton" then
            local sum = Collector.activeSummary
            if sum and sum.readyXP and sum.playerXP and sum.playerMaxXP and (sum.playerXP + sum.readyXP) >= sum.playerMaxXP then
                ns.UI.Toggle(2)
            else
                ns.UI.Toggle()
            end
        end
    end)

    f:SetScript("OnEnter", function(self)
        local sess = EnsureSession(false)
        local m = ComputeMetrics(sess)
        local sum = Collector.activeSummary or {}
        local curXP = UnitXP and UnitXP("player") or (sum.playerXP or 0)
        local maxXP = UnitXPMax and UnitXPMax("player") or (sum.playerMaxXP or 1)
        if maxXP <= 0 then maxXP = 1 end
        local xpLeft = math.max(0, maxXP - curXP)
        local xpLeftAfterReady = math.max(0, xpLeft - (sum.readyXP or 0))

        local qPct = (m.totalXPH > 0) and math.floor((m.questXPH / m.totalXPH) * 100 + 0.5) or 0
        local mPct = (m.totalXPH > 0) and (100 - qPct) or 0

        local ttdTotal = (m.totalXPH > 0) and ("~" .. FormatDuration((xpLeft / m.totalXPH) * 3600)) or "--"
        local ttdAfterReady = (xpLeftAfterReady == 0) and "|cff44dd66DIREKT!|r"
            or ((m.totalXPH > 0) and ("~" .. FormatDuration((xpLeftAfterReady / m.totalXPH) * 3600)) or "--")
        local ttdMobOnly = (m.mobXPH > 0) and ("~" .. FormatDuration((xpLeft / m.mobXPH) * 3600)) or "--"

        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("|cff4cc9f0ForeverQuestXP - Stabiliserad XP-analys|r")
        GameTooltip:AddDoubleLine("Aktiv speltid (exkl. AFK):", FormatDuration(m.activeSessionSecs), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Tempo (Quests 60m-fönster | Monster 15m-fönster):", 0.30, 0.78, 0.94)
        GameTooltip:AddDoubleLine("  Totalt tempo:", ns.FormatNumber(m.totalXPH) .. " XP/h", 0.85, 0.85, 0.85, 1, 1, 1)
        GameTooltip:AddDoubleLine(
            string.format("  Quests (%d inlämnade):", m.questsTurnedIn),
            string.format("%s XP/h (%d%%) | %s XP", ns.FormatNumber(m.questXPH), qPct, ns.FormatNumber(m.questXP)),
            0.65, 0.95, 0.75, 0.3, 1, 0.5
        )
        local mobDetail = (m.mobKills > 0) and string.format("%d st, ~%d/mob", m.mobKills, m.avgPerMob) or "0 st"
        GameTooltip:AddDoubleLine(
            string.format("  Monster (%s):", mobDetail),
            string.format("%s XP/h (%d%%) | %s XP", ns.FormatNumber(m.mobXPH), mPct, ns.FormatNumber(m.mobXP)),
            1, 0.88, 0.55, 1, 0.82, 0.3
        )
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Beräknad tid till nästa level:", 0.30, 0.78, 0.94)
        GameTooltip:AddDoubleLine("  I nuvarande tempo (totalt):", ttdTotal, 0.85, 0.85, 0.85, 1, 0.9, 0.4)
        GameTooltip:AddDoubleLine(
            string.format("  Efter inlämning (+%s XP):", ns.FormatNumber(sum.readyXP or 0)),
            ttdAfterReady,
            0.85, 0.85, 0.85, 0.3, 1, 0.4
        )
        GameTooltip:AddDoubleLine("  Enbart monster (utan quests):", ttdMobOnly, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff6c5ce7■|r Nuvarande XP   |cff44dd66■|r Redo att lämna in   |cff4cc9f0■|r Aktiva quests", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("Sparas vid /reload. Pausar automatiskt vid >5m AFK.", 0.65, 0.65, 0.65)
        GameTooltip:AddLine("Vänsterklick: Öppna fönster | Shift+högerklick: Nollställ", 0.85, 0.95, 1)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local topLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    topLine:SetPoint("TOPLEFT", 8, -7)
    topLine:SetPoint("TOPRIGHT", -24, -7)
    topLine:SetJustifyH("LEFT")
    topLine:SetWordWrap(false)
    f.topLine = topLine

    local hideBtn = CreateFrame("Button", nil, f)
    hideBtn:SetSize(16, 16)
    hideBtn:SetPoint("TOPRIGHT", -4, -4)
    local hideTxt = hideBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hideTxt:SetPoint("CENTER")
    hideTxt:SetText("x")
    hideBtn:SetScript("OnEnter", function() hideTxt:SetText("|cffffffffx|r") end)
    hideBtn:SetScript("OnLeave", function() hideTxt:SetText("x") end)
    hideBtn:SetScript("OnClick", function()
        HUD.SetEnabled(false)
        ns.Print("Leveling HUD gömd. Skriv |cffffffff/fqxp hud|r eller klicka HUD-knappen för att visa den igen.")
    end)

    local barBg = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    barBg:SetPoint("TOPLEFT", 8, -24)
    barBg:SetPoint("TOPRIGHT", -8, -24)
    barBg:SetHeight(14)
    if barBg.SetBackdrop then
        barBg:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        barBg:SetBackdropColor(0.12, 0.14, 0.19, 1)
        barBg:SetBackdropBorderColor(0.25, 0.30, 0.40, 1)
    end
    f.barBg = barBg

    local curBar = barBg:CreateTexture(nil, "ARTWORK", nil, 1)
    curBar:SetPoint("TOPLEFT", 1, -1)
    curBar:SetPoint("BOTTOMLEFT", 1, 1)
    curBar:SetColorTexture(0.42, 0.36, 0.90, 0.95)
    f.curBar = curBar

    local readyBar = barBg:CreateTexture(nil, "ARTWORK", nil, 2)
    readyBar:SetPoint("TOPLEFT", curBar, "TOPRIGHT", 0, 0)
    readyBar:SetPoint("BOTTOMLEFT", curBar, "BOTTOMRIGHT", 0, 0)
    readyBar:SetColorTexture(0.20, 0.85, 0.42, 0.95)
    f.readyBar = readyBar

    local logBar = barBg:CreateTexture(nil, "ARTWORK", nil, 1)
    logBar:SetPoint("TOPLEFT", readyBar, "TOPRIGHT", 0, 0)
    logBar:SetPoint("BOTTOMLEFT", readyBar, "BOTTOMRIGHT", 0, 0)
    logBar:SetColorTexture(0.30, 0.78, 0.94, 0.55)
    f.logBar = logBar

    local barText = barBg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    barText:SetPoint("CENTER", 0, 0)
    f.barText = barText

    local subLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subLine:SetPoint("TOPLEFT", 8, -42)
    subLine:SetPoint("TOPRIGHT", -8, -42)
    subLine:SetJustifyH("LEFT")
    subLine:SetWordWrap(false)
    f.subLine = subLine

    -- Auto-Rutt "Nästa Stopp"-knapp (klickbar för karta/nål + full GPS-kedja i tooltip!)
    local routeBtn = CreateFrame("Button", nil, f)
    routeBtn:SetPoint("TOPLEFT", 8, -57)
    routeBtn:SetPoint("TOPRIGHT", -8, -57)
    routeBtn:SetHeight(16)
    routeBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local routeLine = routeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    routeLine:SetPoint("LEFT", 0, 0)
    routeLine:SetPoint("RIGHT", 0, 0)
    routeLine:SetJustifyH("LEFT")
    routeLine:SetWordWrap(false)
    f.routeBtn = routeBtn
    f.routeLine = routeLine

    routeBtn:SetScript("OnClick", function(_, button)
        local stops = Collector.autoRoute and Collector.autoRoute.stops or {}
        local st = stops[1]
        if button == "RightButton" then
            if st and st.questID and ns.charDB then
                ns.charDB.hiddenQuests = ns.charDB.hiddenQuests or {}
                ns.charDB.hiddenQuests[st.questID] = true
                Collector.ScanRecommendations()
                Collector.BuildAutoRoute(6)
                Collector.WriteMCPSnapshot()
                HUD.Update()
                if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then ns.UI.RenderList() end
                ns.Print(string.format("Dold från Auto-Rutt: |cffffffff%s|r (#%d) – skriver ut nästa stopp! (|cffffffff/fqxp unhide|r återställer)", st.title or "", st.questID))
            end
            return
        end
        if st and st.mapID then
            local isShift = IsShiftKeyDown and IsShiftKeyDown() or false
            ns.API.OpenQuestOnMap(st.questID, st.title, st.mapID, st.x, st.y, isShift)
        else
            ns.UI.Toggle(3)
        end
    end)

    routeBtn:SetScript("OnEnter", function(self)
        local stops = Collector.autoRoute and Collector.autoRoute.stops or {}
        if #stops == 0 then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        local totalSec = (Collector.autoRoute and Collector.autoRoute.totalTravelSec) or 0
        local totTimeTxt = (totalSec > 0 and ns.FormatTravelTime) and (" | restid " .. ns.FormatTravelTime(totalSec)) or ""
        GameTooltip:AddLine(string.format("|cff4cc9f0Auto-Rutt (Restid-optimerad, ~%s XP%s):|r",
            ns.FormatNumber((Collector.autoRoute and Collector.autoRoute.totalXP) or 0), totTimeTxt))
        local pLvl = (UnitLevel and UnitLevel("player")) or 1
        for idx, st in ipairs(stops) do
            local dLive = ComputeLiveStopDistance(st)
            local distVal = (idx == 1 and dLive) or st.legYards
            local dTxt = st.viaHearthstone and "|cff44dd66Hearthstone|r" or ns.FormatDistance(distVal, false)
            local tSec = (not st.viaHearthstone and idx == 1 and dLive and API.EstimateTravelSeconds) and API.EstimateTravelSeconds(dLive, false, pLvl) or st.travelSec
            local tTxt = (tSec and tSec > 0 and ns.FormatTravelTime) and (" " .. ns.FormatTravelTime(tSec)) or ""
            local xpTxt = (st.xp and st.xp > 0) and (ns.FormatNumber(st.xp) .. " XP") or "-"
            local npcPart = (st.targetName and st.targetName ~= "") and (" @ " .. st.targetName) or ""
            GameTooltip:AddDoubleLine(
                string.format("%d. |cff%s[%s]|r %s%s (%s)", idx, st.tagColor or "ffffff", st.tag or "", st.title or "", npcPart, st.zone or ""),
                string.format("%s%s | %s", dTxt, tTxt, xpTxt),
                0.95, 0.95, 0.95, 0.4, 0.95, 0.5
            )
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Sätt kartnål på Stopp #1 (Shift = /way i chatten)", 0.85, 0.95, 1)
        GameTooltip:AddLine("|cffaaaaaaHögerklick:|r Dölj/hoppa över Stopp #1 om questen saknas", 0.75, 0.75, 0.75)
        GameTooltip:Show()
    end)
    routeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local milestoneLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    milestoneLine:SetPoint("TOPLEFT", 8, -74)
    milestoneLine:SetPoint("TOPRIGHT", -8, -74)
    milestoneLine:SetJustifyH("LEFT")
    milestoneLine:SetWordWrap(false)
    f.milestoneLine = milestoneLine

    local townLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    townLine:SetPoint("TOPLEFT", 8, -90)
    townLine:SetPoint("TOPRIGHT", -8, -90)
    townLine:SetJustifyH("LEFT")
    townLine:SetWordWrap(false)
    townLine:Hide()
    f.townLine = townLine

    HUD.frame = f
    return f
end

function HUD.Update()
    local f = HUD.frame
    if not f or not f:IsShown() then return end

    local sess = EnsureSession(false)
    local m = ComputeMetrics(sess)
    local sum = Collector.activeSummary or {}
    local lvl = UnitLevel and UnitLevel("player") or (sum.playerLevel or 1)
    local curXP = UnitXP and UnitXP("player") or (sum.playerXP or 0)
    local maxXP = UnitXPMax and UnitXPMax("player") or (sum.playerMaxXP or 1)
    if maxXP <= 0 then maxXP = 1 end

    local readyXP = sum.readyXP or 0
    local readyCount = sum.readyCount or 0
    local totalLogXP = sum.totalLogXP or 0
    local pendingLogXP = math.max(0, totalLogXP - readyXP)

    local xpLeft = math.max(0, maxXP - curXP)
    local ttdText
    if m.totalXPH <= 0 then
        ttdText = "--"
    else
        ttdText = "~" .. FormatDuration((xpLeft / m.totalXPH) * 3600)
        if m.isWarmingUp then
            ttdText = ttdText .. "*"
        end
    end

    local dingReady = (readyXP > 0 and (curXP + readyXP) >= maxXP)

    if dingReady then
        f.topLine:SetText(string.format("|cff44dd66NY LEVEL REDO!|r  |  %s XP/h  |  Lv %d -> %d",
            ns.FormatNumber(m.totalXPH), lvl, lvl + 1))
        if f.SetBackdropBorderColor then
            f:SetBackdropBorderColor(0.25, 0.90, 0.45, 1.0)
        end
    else
        f.topLine:SetText(string.format("|cff4cc9f0Lv %d|r  |  |cffffffff%s|r XP/h  |  Nästa lvl: |cffffd166%s|r",
            lvl, ns.FormatNumber(m.totalXPH), ttdText))
        if f.SetBackdropBorderColor then
            f:SetBackdropBorderColor(0.28, 0.36, 0.50, 0.90)
        end
    end

    local barWidth = math.max(10, (f.barBg:GetWidth() or 308) - 2)
    local curFrac = math.min(1, curXP / maxXP)
    local readyFrac = math.min(1 - curFrac, readyXP / maxXP)
    local logFrac = math.min(1 - curFrac - readyFrac, pendingLogXP / maxXP)

    local curW = (curFrac > 0.001) and math.max(1, barWidth * curFrac) or 0.01
    local readyW = (readyFrac > 0.001) and (barWidth * readyFrac) or 0
    local logW = (logFrac > 0.001) and (barWidth * logFrac) or 0

    f.curBar:SetWidth(curW)
    f.curBar:SetShown(curFrac > 0.001)

    f.readyBar:SetWidth((readyW >= 1) and readyW or 0.01)
    f.readyBar:SetShown(readyW >= 1)

    f.logBar:SetWidth((logW >= 1) and logW or 0.01)
    f.logBar:SetShown(logW >= 1)

    if dingReady then
        f.barText:SetText(string.format("|cffffffffLämna in %d quests -> Lv %d!|r", readyCount, lvl + 1))
    else
        f.barText:SetText(string.format("%.1f%%  (+%.1f%% redo | +%.1f%% logg)",
            curFrac * 100, (readyXP / maxXP) * 100, (totalLogXP / maxXP) * 100))
    end

    local qPct = (m.totalXPH > 0) and math.floor((m.questXPH / m.totalXPH) * 100 + 0.5) or 0
    local mPct = (m.totalXPH > 0) and (100 - qPct) or 0
    f.subLine:SetText(string.format(
        "Quests: |cff44dd66%s/h|r (%d%%) | Monster: |cffffd166%s/h|r (%d%%)",
        ns.FormatNumber(m.questXPH), qPct, ns.FormatNumber(m.mobXPH), mPct
    ))

    local showRoute = true
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.hudShowRoute == false then
        showRoute = false
    end

    local stops = (showRoute and Collector.autoRoute and Collector.autoRoute.stops) or {}
    local hasRoute = (#stops > 0)
    local nextY = 58
    if hasRoute and f.routeBtn and f.routeLine then
        local st = stops[1]
        local dLive = ComputeLiveStopDistance(st)
        local distTxt
        if st.viaHearthstone then
            distTxt = "|cff44dd66HS!|r"
        elseif dLive then
            local tSec = API.EstimateTravelSeconds and API.EstimateTravelSeconds(dLive, false, lvl) or nil
            local tPart = (tSec and tSec >= 15 and ns.FormatTravelTime) and (" " .. ns.FormatTravelTime(tSec)) or ""
            distTxt = ns.FormatDistance(dLive, false) .. tPart
        else
            distTxt = st.zone or ""
        end
        local npcPart = (st.targetName and st.targetName ~= "") and (" @ " .. st.targetName) or ""
        local moreTxt = (#stops > 1) and string.format(" |cff88aacc(+%d)|r", #stops - 1) or ""
        f.routeLine:SetText(string.format("|cff4cc9f0Nästa:|r |cff%s[%s]|r %s%s |cffffd166(%s)|r%s",
            st.tagColor or "ffffff", st.tag or "", st.title or "", npcPart, distTxt, moreTxt))
        f.routeBtn:Show()
        nextY = 74
    elseif f.routeBtn then
        f.routeBtn:Hide()
    end

    local milestone = GetActivePaladinMilestone(lvl)
    local trainerHint = GetTrainerHint(lvl)
    local bottomText = nil
    if trainerHint then
        bottomText = "|cffffd166[Tränare]|r " .. trainerHint
    elseif milestone then
        bottomText = "|cfff48cba[Paladin]|r " .. milestone
    end

    if bottomText then
        f.milestoneLine:ClearAllPoints()
        f.milestoneLine:SetPoint("TOPLEFT", 8, -nextY)
        f.milestoneLine:SetPoint("TOPRIGHT", -8, -nextY)
        f.milestoneLine:SetText(bottomText)
        f.milestoneLine:Show()
        nextY = nextY + 16
    else
        f.milestoneLine:Hide()
    end

    local townText = GetTownCheckStrip(sum, dingReady)
    if townText and f.townLine then
        f.townLine:ClearAllPoints()
        f.townLine:SetPoint("TOPLEFT", 8, -nextY)
        f.townLine:SetPoint("TOPRIGHT", -8, -nextY)
        f.townLine:SetText(townText)
        f.townLine:Show()
        nextY = nextY + 16
    elseif f.townLine then
        f.townLine:Hide()
    end

    f:SetHeight(math.max(60, nextY + 4))
end

function HUD.SetEnabled(enabled)
    if ns.globalDB and ns.globalDB.settings then
        ns.globalDB.settings.hudEnabled = enabled and true or false
    end
    local f = HUD.BuildFrame()
    if enabled then
        f:Show()
        HUD.Update()
        if not HUD.ticker and C_Timer and C_Timer.NewTicker then
            HUD.ticker = C_Timer.NewTicker(2, function()
                if HUD.frame and HUD.frame:IsShown() then
                    HUD.SyncXP(false)
                end
            end)
        end
    else
        f:Hide()
    end
end

function HUD.Toggle()
    local isOn = HUD.frame and HUD.frame:IsShown()
    HUD.SetEnabled(not isOn)
end

function HUD.Init()
    local enabled = true
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.hudEnabled == false then
        enabled = false
    end
    HUD.SetEnabled(enabled)
end
