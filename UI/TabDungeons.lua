local _, ns = ...

local Collector = ns.Collector
local UI = ns.UI

local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel

-- ============================================================================
-- Flik 8: Dungeons (Dungeon-paket & C_Timer-köad gruppdelning)
-- ============================================================================

local DUNGEON_SORTS = {
    { key = "totalXP", label = "Mest Total XP" },
    { key = "quests",  label = "Flest Quests" },
    { key = "level",   label = "Närmast Level" },
}

local dungeonQuestShareActive = false
local DUNGEON_QUEST_SHARE_DELAY = 0.25

local function ShareActiveDungeonQuests()
    if dungeonQuestShareActive then
        ns.Print("Delar redan dungeon-quests – vänta ett ögonblick...")
        return
    end

    local dungQuests = {}
    for _, aq in ipairs(Collector.activeList or {}) do
        if aq.isDungeon and aq.questID then
            dungQuests[#dungQuests + 1] = aq
        end
    end
    if #dungQuests == 0 then
        ns.Print("Du har inga aktiva dungeon-quests i din quest-logg just nu.")
        return
    end

    local inGroup = (IsInGroup and IsInGroup()) or (((GetNumGroupMembers and GetNumGroupMembers()) or 0) > 1)
    if not inGroup then
        local titles = {}
        for _, dq in ipairs(dungQuests) do
            titles[#titles + 1] = string.format("%s (%s)", dq.title or "", dq.dungeonName or dq.zone or "")
        end
        ns.Print(string.format("Du är inte i en grupp än. Redo att dela när du går med (%d st): |cffffffff%s|r",
            #dungQuests, table.concat(titles, ", ")))
        return
    end

    if InCombatLockdown and InCombatLockdown() then
        ns.Print("Vänta tills striden är klar innan du delar quests.")
        return
    end

    local useModernPush = (C_QuestLog and C_QuestLog.IsPushableQuest and C_QuestLog.SetSelectedQuest and QuestLogPushQuest) and true or false
    local useClassicPush = (not useModernPush) and (GetNumQuestLogEntries and GetQuestLogTitle and SelectQuestLogEntry and QuestLogPushQuest) and true or false
    if not useModernPush and not useClassicPush then
        ns.Print("Quest-delning stöds inte i denna WoW-klient.")
        return
    end

    local queue = {}
    for _, dq in ipairs(dungQuests) do
        local qid = dq.questID
        if useModernPush then
            local okP, canPush = pcall(C_QuestLog.IsPushableQuest, qid)
            if okP and canPush then
                queue[#queue + 1] = { questID = qid, title = dq.title or ("#" .. qid) }
            end
        else
            queue[#queue + 1] = { questID = qid, title = dq.title or ("#" .. qid) }
        end
    end

    if #queue == 0 then
        ns.Print("Inga av dina aktiva dungeon-quests gick att dela (t.ex. kedjesteg som kräver föregående quest).")
        return
    end

    local prevSel = useModernPush
        and (C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest() or nil)
        or (GetQuestLogSelection and GetQuestLogSelection() or nil)

    local sharedNames = {}
    local idx = 1
    dungeonQuestShareActive = true

    local function RestoreSelection()
        if not prevSel then return end
        if InCombatLockdown and InCombatLockdown() then return end
        if useModernPush then
            pcall(C_QuestLog.SetSelectedQuest, prevSel)
        elseif SelectQuestLogEntry and type(prevSel) == "number" then
            pcall(SelectQuestLogEntry, prevSel)
        end
    end

    local function FinishShare(abortReason)
        dungeonQuestShareActive = false
        RestoreSelection()
        if #sharedNames > 0 then
            local suffix = abortReason and (" (" .. abortReason .. ")") or ""
            ns.Print(string.format("|cff44dd66Delade %d dungeon-quest(s) med gruppen:|r %s%s",
                #sharedNames, table.concat(sharedNames, ", "), suffix))
        elseif abortReason then
            ns.Print(abortReason)
        else
            ns.Print("Inga av dina aktiva dungeon-quests gick att dela (t.ex. kedjesteg som kräver föregående quest).")
        end
    end

    local function PushOne(item)
        local qid = item.questID
        if useModernPush then
            local okP, canPush = pcall(C_QuestLog.IsPushableQuest, qid)
            if okP and canPush then
                local okSel = pcall(C_QuestLog.SetSelectedQuest, qid)
                if okSel then
                    local okS = pcall(QuestLogPushQuest)
                    if okS then
                        sharedNames[#sharedNames + 1] = item.title
                    end
                end
            end
        elseif useClassicPush then
            local num = GetNumQuestLogEntries() or 0
            for logIdx = 1, num do
                local _, _, _, isHdr, _, _, _, logQid = GetQuestLogTitle(logIdx)
                if not isHdr and logQid == qid then
                    local okSel = pcall(SelectQuestLogEntry, logIdx)
                    local pushOk = okSel and ((not GetQuestLogPushable) or (GetQuestLogPushable() and true or false))
                    if pushOk then
                        local okS = pcall(QuestLogPushQuest)
                        if okS then
                            sharedNames[#sharedNames + 1] = item.title
                        end
                    end
                    break
                end
            end
        end
    end

    local function ProcessNext()
        local item = queue[idx]
        if not item then
            FinishShare(nil)
            return
        end

        if InCombatLockdown and InCombatLockdown() then
            FinishShare("avbröts p.g.a. strid")
            return
        end
        local stillInGroup = (IsInGroup and IsInGroup()) or (((GetNumGroupMembers and GetNumGroupMembers()) or 0) > 1)
        if not stillInGroup then
            FinishShare("avbröts – du är inte längre i grupp")
            return
        end

        idx = idx + 1
        PushOne(item)

        if C_Timer and C_Timer.After then
            C_Timer.After(DUNGEON_QUEST_SHARE_DELAY, ProcessNext)
        else
            ProcessNext()
        end
    end

    ProcessNext()
end
UI.ShareActiveDungeonQuests = ShareActiveDungeonQuests

local function PrepareDungeonRows()
    local settings = ns.globalDB.settings
    local packs = (Collector.BuildDungeonPacks and Collector.BuildDungeonPacks()) or (Collector.dungeonPacks or {})
    local out = {}
    for _, dp in ipairs(packs) do
        out[#out + 1] = dp
    end
    local sortBy = settings.dungeonSortBy or "totalXP"
    table.sort(out, function(a, b)
        if sortBy == "quests" then
            if (a.totalCount or 0) ~= (b.totalCount or 0) then
                return (a.totalCount or 0) > (b.totalCount or 0)
            end
        elseif sortBy == "level" then
            local da = math.abs(a.lvlDiff or 0)
            local db = math.abs(b.lvlDiff or 0)
            if da ~= db then return da < db end
        end
        if (a.priority or 0) ~= (b.priority or 0) then
            return (a.priority or 0) > (b.priority or 0)
        end
        return (a.totalXP or 0) > (b.totalXP or 0)
    end)
    return out
end

UI.RegisterTab({
    id = 8,
    key = "dungeons",
    label = "8. Dung.",
    sortOptions = DUNGEON_SORTS,
    prepareRows = PrepareDungeonRows,

    onSortClick = function(settings)
        settings.dungeonSortBy = NextOption(DUNGEON_SORTS, settings.dungeonSortBy or "totalXP").key
    end,

    updateControls = function(f, settings)
        f.searchBox:Hide()
        f.toolbarInfo:SetPoint("RIGHT", f.shareDungBtn or f.sortBtn, "LEFT", -8, 0)
        f.toolbarInfo:Show()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Hide()
        if f.shareDungBtn then f.shareDungBtn:Show() end

        local packs = Collector.dungeonPacks or {}
        local bestTxt = packs[1] and string.format("| Bäst nu: |cff%s%s|r (~%s XP)", packs[1].verdictColor or "44dd66", packs[1].shortName or packs[1].dungeonName or "", ns.FormatNumber(packs[1].totalXP or 0)) or ""
        f.toolbarInfo:SetText(string.format(
            "Dungeons nära din level: |cffffffff%d|r %s",
            #packs, bestTxt
        ))
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(DUNGEON_SORTS, settings.dungeonSortBy or "totalXP"))

        f.col1:SetText("Nivå")
        f.col2:SetText("Dungeon-paket (aktiva + att hämta)")
        f.col3:SetText("Quests att hämta")
        f.col4:SetText("Gear")
        f.col5:SetText("Total XP")
        f.col6:SetText("Råd")
    end,

    getEmptyText = function()
        return "Inga dungeons med tillgängliga quests hittades för din level just nu."
    end,

    renderRow = function(row, data)
        local lvlSpan = (data.minLevel and data.minLevel > 0)
            and ((data.minLevel == data.maxLevel) and ("Lv " .. data.minLevel) or string.format("Lv %d-%d", data.minLevel, data.maxLevel))
            or "-"
        row.c1:SetText("|cff88aacc" .. lvlSpan .. "|r")
        row.c2:SetText(string.format("|cffff8844%s|r  (%d st: |cff4cc9f0%d i logg|r, |cffffd166%d att hämta|r)",
            data.dungeonName or "", data.totalCount or 0, data.activeCount or 0, data.availableCount or 0))
        row.c2:SetTextColor(0.95, 0.95, 0.95)
        if data.availableCount and data.availableCount > 0 then
            local q1 = data.availableQuests[1]
            local more = (data.availableCount > 1) and string.format(" +%d", data.availableCount - 1) or ""
            row.c3:SetText(string.format("|cffffd166%s|r%s", q1 and q1.title or "", more))
        else
            row.c3:SetText("|cff44dd66Alla hämtade!|r")
        end
        if data.gearCount and data.gearCount > 0 then
            row.c4:SetText(string.format("|cff44dd66%d gear|r", data.gearCount))
        else
            row.c4:SetText("|cff666666-|r")
        end
        row.c5:SetText(string.format("|cff44dd66%s XP|r", ns.FormatNumber(data.totalXP or 0)))
        row.c6:SetText("|cff" .. (data.verdictColor or "ffffff") .. (data.verdict or "") .. "|r")
    end,

    showTooltip = function(data)
        GameTooltip:AddLine(string.format("|cffff8844%s|r  (|cff%s%s|r)", data.dungeonName or "", data.verdictColor or "ffffff", data.verdict or ""), 1, 0.85, 0.4, true)
        GameTooltip:AddDoubleLine("Quest-levels:", string.format("Lv %d - %d", data.minLevel or 0, data.maxLevel or 0), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Total möjlig XP:", string.format("%s XP (%.0f%% av din level!)", ns.FormatNumber(data.totalXP or 0), (data.levelsWorth or 0) * 100), 0.8, 0.8, 0.8, 0.3, 1, 0.4)

        if data.activeQuests and #data.activeQuests > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format("|cff4cc9f0I din quest-logg (%d st):|r", #data.activeQuests), 0.3, 0.78, 0.94)
            for _, aq in ipairs(data.activeQuests) do
                local st = aq.isComplete and "|cff44dd66[Klar]|r " or "|cff4cc9f0[Aktiv]|r "
                GameTooltip:AddDoubleLine("  " .. st .. (aq.title or ""), ns.FormatNumber(aq.xp or 0) .. " XP", 0.95, 0.95, 0.95, 0.4, 0.95, 0.5)
            end
        end

        if data.availableQuests and #data.availableQuests > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format("|cffffd166Att hämta FÖRE dungeonen (%d st):|r", #data.availableQuests), 1, 0.85, 0.3)
            for _, av in ipairs(data.availableQuests) do
                local locTxt = (av.npc and av.npc ~= "") and (av.npc .. " i " .. (av.zone or "")) or (av.zone or "")
                GameTooltip:AddDoubleLine("  • " .. (av.title or ""), string.format("%s (%s XP)", locTxt, ns.FormatNumber(av.xp or 0)), 0.95, 0.95, 0.95, 1, 0.85, 0.35)
            end
        end

        if data.gearUpgrades and #data.gearUpgrades > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff44dd66Gear-uppgraderingar för din klass:|r", 0.3, 1, 0.45)
            for _, gu in ipairs(data.gearUpgrades) do
                GameTooltip:AddDoubleLine(string.format("  • [%s] %s", gu.slotLabel or "", gu.itemName or ""), string.format("+%d iLvl (iLvl %d)", gu.gain or 0, gu.ilvl or 0), 0.95, 0.95, 0.95, 0.35, 1, 0.5)
            end
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Öppna karta till första questen att hämta/göra!", 0.85, 0.95, 1)
    end,

    onRowClick = function(data, button, isShift)
        if button ~= "LeftButton" then return end
        local pq = data.pinQuest
        if pq and pq.mapID then
            ns.API.OpenQuestOnMap(pq.questID, pq.title, pq.mapID, pq.x, pq.y, isShift)
        else
            ns.Print(string.format("|cffff8844[%s]|r %d quests (%s XP) – %s",
                data.dungeonName or "", data.totalCount or 0, ns.FormatNumber(data.totalXP or 0), data.verdict or ""))
        end
    end,
})
