local _, ns = ...

local API = ns.API
local DB = ns.DB
local Collector = ns.Collector

local Export = ns.Export or {}
ns.Export = Export

-- ============================================================================
-- MCP Snapshot & JSON / Text Export
-- ============================================================================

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

Export.StripColorCodes = StripColorCodes
Export.EscapeJSON = EscapeJSON
Export.WriteMCPSnapshot = Collector.WriteMCPSnapshot
Export.BuildExportJSON = Collector.BuildExportJSON
Export.BuildExportSummary = Collector.BuildExportSummary
