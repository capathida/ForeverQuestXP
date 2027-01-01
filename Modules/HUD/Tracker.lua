local _, ns = ...

local Collector = ns.Collector
local API = ns.API
local HUD = ns.HUD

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

local HData = ns.Data.HUD
local PALADIN_MILESTONES = HData.PALADIN_MILESTONES
local MAJOR_HUBS = HData.MAJOR_HUBS
local PALADIN_TRAINER_HIGHLIGHTS = HData.PALADIN_TRAINER_HIGHLIGHTS

local issecretvalue = issecretvalue or function() return false end

-- ============================================================================
-- Town Check, Trainer, Milestone & Distance Helpers
-- ============================================================================

local function GetTrainerHint(playerLevel)
    local classToken = UnitClass and select(2, UnitClass("player")) or nil
    if classToken and issecretvalue(classToken) then classToken = nil end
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
    if classToken and issecretvalue(classToken) then classToken = nil end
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

local function GetActivePaladinMilestone(playerLevel)
    if not UnitClass then return nil end
    local _, classToken = UnitClass("player")
    if not classToken or issecretvalue(classToken) then return nil end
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

-- ============================================================================
-- Rolling XP/h Session Engine & FIFO Quest/Mob Attribution
-- ============================================================================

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

HUD._EnsureSession = EnsureSession
HUD._ComputeMetrics = ComputeMetrics
HUD._FormatDuration = FormatDuration
HUD._ComputeLiveStopDistance = ComputeLiveStopDistance
HUD._GetActivePaladinMilestone = GetActivePaladinMilestone
HUD._GetTrainerHint = GetTrainerHint
HUD._GetTownCheckStrip = GetTownCheckStrip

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
