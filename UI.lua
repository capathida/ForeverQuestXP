local ADDON_NAME, ns = ...

local API = ns.API
local Collector = ns.Collector
local DB = ns.DB
local UI = ns.UI

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local VISIBLE_ROWS = 15
local ROW_HEIGHT = 23

local COLORS = {
    bg = { 0.07, 0.08, 0.11, 0.96 },
    panel = { 0.11, 0.13, 0.18, 0.95 },
    border = { 0.28, 0.34, 0.45, 0.9 },
    accent = { 0.30, 0.78, 0.94, 1.0 },
    btnBg = { 0.15, 0.18, 0.25, 1.0 },
    btnHover = { 0.22, 0.28, 0.38, 1.0 },
    tabActive = { 0.18, 0.34, 0.48, 1.0 },
    tabIdle = { 0.12, 0.14, 0.19, 1.0 },
    rowEven = { 0.10, 0.12, 0.16, 0.75 },
    rowOdd = { 0.13, 0.15, 0.20, 0.75 },
    rowHover = { 0.20, 0.30, 0.42, 0.85 },
}

local function SetFlatBackdrop(frame, bgColor, borderColor)
    if not frame or not frame.SetBackdrop then return end
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    local bg = bgColor or COLORS.bg
    local bd = borderColor or COLORS.border
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
    frame:SetBackdropBorderColor(bd[1], bd[2], bd[3], bd[4])
end

local function CreateStyledButton(parent, width, height, text, onClick)
    local btn = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    btn:SetSize(width, height)
    SetFlatBackdrop(btn, COLORS.btnBg, COLORS.border)

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("CENTER")
    label:SetText(text or "")
    btn.label = label

    btn:SetScript("OnEnter", function(self)
        if not self._activeTab then
            SetFlatBackdrop(self, COLORS.btnHover, COLORS.accent)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if self._activeTab then
            SetFlatBackdrop(self, COLORS.tabActive, COLORS.accent)
        else
            SetFlatBackdrop(self, self._idleBg or COLORS.btnBg, COLORS.border)
        end
    end)
    if onClick then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

-- ============================================================================
-- UI State & Sort Options
-- ============================================================================

UI.currentTab = 1
UI.searchText = ""
UI.scrollOffset = 0
UI.filteredRows = {}
UI.rows = {}

local DONE_SORTS = {
    { key = "recent",   label = "Senast gjord" },
    { key = "id_desc",  label = "ID (högst)" },
    { key = "id_asc",   label = "ID (lägst)" },
    { key = "name",     label = "Namn (A-Ö)" },
    { key = "distance", label = "Avstånd" },
}

local ACTIVE_SORTS = {
    { key = "xp",       label = "Högst XP" },
    { key = "cluster",  label = "Gör ihop" },
    { key = "distance", label = "Avstånd" },
    { key = "ready",    label = "Redo först" },
    { key = "zone",     label = "Zon" },
    { key = "level",    label = "Level" },
}

local NEARBY_SORTS = {
    { key = "distance", label = "Avstånd" },
    { key = "overlap",  label = "Samma mål" },
    { key = "chainXP",  label = "Kedje-XP" },
    { key = "questXP",  label = "Enskild XP" },
    { key = "level",    label = "Level" },
}

local NEARBY_RADII = {
    { val = 0,    label = "Denna zon" },
    { val = 500,  label = "< 500 yd" },
    { val = 1000, label = "< 1 000 yd" },
    { val = 1500, label = "< 1 500 yd" },
    { val = 2500, label = "< 2 500 yd" },
}

local NEARBY_MODES = {
    { key = "unpicked",       label = "Läge: Ej tagna" },
    { key = "all_here",       label = "Läge: Alla (+logg)" },
    { key = "overlap_active", label = "Läge: För aktiva" },
}

local REC_SORTS = {
    { key = "chainXP",  label = "Kedje-XP" },
    { key = "distance", label = "Avstånd" },
    { key = "questXP",  label = "Enskild XP" },
    { key = "level",    label = "Level" },
}

local ZONE_SORTS = {
    { key = "totalXP",  label = "Total XP" },
    { key = "distance", label = "Avstånd" },
    { key = "count",    label = "Flest quests" },
    { key = "chains",   label = "Flest serier" },
}

local GEAR_SORTS = {
    { key = "urgency",  label = "Svagast först" },
    { key = "upgrade",  label = "Bästa quest-uppgr." },
    { key = "ilvl",     label = "Lägst iLvl" },
    { key = "slot",     label = "Slot-ordning" },
}

local PROF_FILTERS = {
    { key = "plan",   label = "Visa: Levla NU" },
    { key = "mats",   label = "Visa: Spara / Sälj" },
    { key = "gather", label = "Visa: Mina / Samla" },
    { key = "use",    label = "Visa: Nytta + Vinst" },
    { key = "all",    label = "Visa: Allt" },
}

local DUNGEON_SORTS = {
    { key = "totalXP", label = "Mest Total XP" },
    { key = "quests",  label = "Flest Quests" },
    { key = "level",   label = "Närmast Level" },
}

local COMBAT_FILTERS = {
    { key = "all",      label = "Visa: Allt" },
    { key = "sets",     label = "Visa: Sets & Grupp" },
    { key = "guide",    label = "Visa: Roll-guide" },
    { key = "dungeons", label = "Visa: Instans-taktik" },
}

local function SyncEscapeKeyCapture(frame)
    if not frame then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if frame:IsShown() then
        pcall(frame.EnableKeyboard, frame, true)
        if frame.SetPropagateKeyboardInput then
            pcall(frame.SetPropagateKeyboardInput, frame, true)
        end
    else
        pcall(frame.EnableKeyboard, frame, false)
    end
end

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

local IsSecret = issecretvalue or function() return false end

local function GetClassBadge()
    local className, classToken = "Klass", "PALADIN"
    if UnitClass then
        local name, token = UnitClass("player")
        if name and not IsSecret(name) then className = name end
        if token and not IsSecret(token) then classToken = token end
    end
    local hex = "f48cba"
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
        local c = RAID_CLASS_COLORS[classToken]
        hex = string.format("%02x%02x%02x", math.floor((c.r or 1) * 255), math.floor((c.g or 1) * 255), math.floor((c.b or 1) * 255))
    end
    return string.format("|cff%s[%s]|r ", hex, className)
end

local LEVEL_PRESETS = {
    { min = -5,  max = 3,  ignore = false, label = "Lv -5..+3" },
    { min = -3,  max = 2,  ignore = false, label = "Lv -3..+2" },
    { min = -8,  max = 5,  ignore = false, label = "Lv -8..+5" },
    { min = -60, max = 5,  ignore = false, label = "Alla <= +5" },
    { min = -99, max = 99, ignore = true,  label = "ALLA levels" },
}

local function DistanceSortRank(item)
    if item.distanceYards then
        return 1, item.distanceYards
    elseif item.otherContinent then
        return 2, 999999
    else
        return 3, 9999999
    end
end

local function CompareByDistance(a, b)
    local ra, da = DistanceSortRank(a)
    local rb, db = DistanceSortRank(b)
    if ra ~= rb then return ra < rb end
    if da ~= db then return da < db end
    return (a.questID or 0) < (b.questID or 0)
end

local function NextOption(list, currentKey)
    for i, item in ipairs(list) do
        if item.key == currentKey then
            return list[(i % #list) + 1]
        end
    end
    return list[1]
end

local function FindOptionLabel(list, currentKey)
    for _, item in ipairs(list) do
        if item.key == currentKey then
            return item.label
        end
    end
    return list[1].label
end

-- ============================================================================
-- Export & Share Modals (Zero UISpecialFrames mutation -> Zero Taint)
-- ============================================================================

function UI.EnsureExportFrame()
    if UI.exportFrame then return UI.exportFrame end

    local f = CreateFrame("Frame", "ForeverQuestXPExportFrame", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(620, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    SetFlatBackdrop(f, COLORS.bg, COLORS.accent)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("|cff4cc9f0ForeverQuestXP|r - Exportera quest-data (Ctrl+C för att kopiera)")

    local closeBtn = CreateStyledButton(f, 24, 22, "X", function() f:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -10, -8)

    local btnJSON = CreateStyledButton(f, 110, 22, "JSON-format", function()
        UI.ShowExport("json")
    end)
    btnJSON:SetPoint("TOPLEFT", 14, -36)

    local btnText = CreateStyledButton(f, 140, 22, "Textsammanfattning", function()
        UI.ShowExport("summary")
    end)
    btnText:SetPoint("LEFT", btnJSON, "RIGHT", 8, 0)

    local btnSelectAll = CreateStyledButton(f, 100, 22, "Markera allt", function()
        f.editBox:SetFocus()
        f.editBox:HighlightText()
    end)
    btnSelectAll:SetPoint("TOPRIGHT", -14, -36)

    local boxContainer = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    boxContainer:SetPoint("TOPLEFT", 14, -66)
    boxContainer:SetPoint("BOTTOMRIGHT", -14, 14)
    SetFlatBackdrop(boxContainer, COLORS.panel, COLORS.border)

    local scroll = CreateFrame("ScrollFrame", nil, boxContainer)
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -8, 8)
    scroll:EnableMouseWheel(true)

    local editBox = CreateFrame("EditBox", nil, scroll)
    editBox:SetMultiLine(true)
    editBox:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    editBox:SetWidth(570)
    editBox:SetAutoFocus(false)
    editBox:SetScript("OnEscapePressed", function() f:Hide() end)
    scroll:SetScrollChild(editBox)

    scroll:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        local nextVal = math.max(0, math.min(maxScroll, cur - delta * 40))
        self:SetVerticalScroll(nextVal)
    end)

    f.editBox = editBox
    f.scroll = scroll
    f:Hide()
    UI.exportFrame = f
    return f
end

function UI.ShowExport(mode)
    local f = UI.EnsureExportFrame()
    local text = (mode == "summary") and Collector.BuildExportSummary() or Collector.BuildExportJSON()
    f.editBox:SetText(text)
    f.scroll:SetVerticalScroll(0)
    f:Show()
    f.editBox:SetFocus()
    f.editBox:HighlightText()
end

function UI.ShowShareDialog(questTitle, shareText)
    if not UI.shareFrame then
        local sf = CreateFrame("Frame", "ForeverQuestXPShareFrame", UIParent, BACKDROP_TEMPLATE)
        sf:SetSize(480, 108)
        sf:SetPoint("CENTER")
        sf:SetFrameStrata("DIALOG")
        sf:SetMovable(true)
        sf:EnableMouse(true)
        sf:SetClampedToScreen(true)
        sf:RegisterForDrag("LeftButton")
        sf:SetScript("OnDragStart", sf.StartMoving)
        sf:SetScript("OnDragStop", sf.StopMovingOrSizing)
        SetFlatBackdrop(sf, COLORS.bg, COLORS.accent)

        local title = sf:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetWidth(420)
        title:SetJustifyH("LEFT")
        sf.title = title

        local closeBtn = CreateStyledButton(sf, 22, 20, "X", function() sf:Hide() end)
        closeBtn:SetPoint("TOPRIGHT", -8, -8)

        local hint = sf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", 12, -30)
        hint:SetText("|cffaaaaaaTryck Ctrl+C för att kopiera (eller Shift-klicka länken i chatten):|r")

        local eb = CreateFrame("EditBox", nil, sf, BACKDROP_TEMPLATE)
        eb:SetPoint("TOPLEFT", 12, -50)
        eb:SetPoint("TOPRIGHT", -12, -50)
        eb:SetHeight(26)
        eb:SetFontObject(GameFontHighlightSmall)
        eb:SetTextInsets(6, 6, 0, 0)
        eb:SetAutoFocus(false)
        SetFlatBackdrop(eb, COLORS.panel, COLORS.border)
        eb:SetScript("OnEscapePressed", function() sf:Hide() end)
        eb:SetScript("OnEnterPressed", function() sf:Hide() end)
        sf.editBox = eb

        sf:Hide()
        UI.shareFrame = sf
    end

    UI.shareFrame.title:SetText("|cff4cc9f0Dela plats:|r " .. tostring(questTitle or "Quest"))
    UI.shareFrame.editBox:SetText(shareText or "")
    UI.shareFrame:Show()
    UI.shareFrame.editBox:SetFocus()
    UI.shareFrame.editBox:HighlightText()
end

-- ============================================================================
-- Data Preparation & Sorting per Tab
-- ============================================================================

local function PrepareDoneRows()
    local query = string.lower(UI.searchText or "")
    local settings = ns.globalDB.settings
    local out = {}

    for _, item in ipairs(Collector.completedList) do
        local matched = true
        if query ~= "" then
            local nameLower = string.lower(item.name or "")
            local idStr = tostring(item.questID)
            local zoneLower = string.lower(item.zone or "")
            if not string.find(nameLower, query, 1, true)
                and not string.find(idStr, query, 1, true)
                and not string.find(zoneLower, query, 1, true)
            then
                matched = false
            end
        end
        if matched then
            out[#out + 1] = item
        end
    end

    local sortKey = settings.doneSortBy or "recent"
    table.sort(out, function(a, b)
        if sortKey == "distance" then
            return CompareByDistance(a, b)
        elseif sortKey == "recent" then
            if a.completedAt ~= b.completedAt then
                return a.completedAt > b.completedAt
            end
            return a.questID > b.questID
        elseif sortKey == "id_asc" then
            return a.questID < b.questID
        elseif sortKey == "name" then
            if a.hasName ~= b.hasName then
                return a.hasName
            end
            local na, nb = string.lower(a.name or ""), string.lower(b.name or "")
            if na ~= nb then return na < nb end
            return a.questID < b.questID
        else
            return a.questID > b.questID
        end
    end)

    return out
end

local function PrepareActiveRows()
    local settings = ns.globalDB.settings
    local query = string.lower(UI.searchText or "")
    local out = {}
    for _, item in ipairs(Collector.activeList) do
        if not Collector.IsHiddenBySoloMode(item) then
            local matched = true
            if query ~= "" then
                local titleLower = string.lower(item.title or "")
                local zoneLower = string.lower(item.zone or "")
                local targetLower = string.lower(item.npcName or item.targetName or "")
                local idStr = tostring(item.questID or "")
                if not string.find(titleLower, query, 1, true)
                    and not string.find(zoneLower, query, 1, true)
                    and not string.find(targetLower, query, 1, true)
                    and not string.find(idStr, query, 1, true)
                then
                    matched = false
                end
            end
            if matched then
                out[#out + 1] = item
            end
        end
    end

    local sortKey = settings.activeSortBy or "xp"
    table.sort(out, function(a, b)
        if sortKey == "cluster" then
            if (a.clusterSize or 1) ~= (b.clusterSize or 1) then
                return (a.clusterSize or 1) > (b.clusterSize or 1)
            end
            if (a.clusterTotalXP or 0) ~= (b.clusterTotalXP or 0) then
                return (a.clusterTotalXP or 0) > (b.clusterTotalXP or 0)
            end
            return CompareByDistance(a, b)
        elseif sortKey == "distance" then
            return CompareByDistance(a, b)
        elseif sortKey == "ready" then
            if a.isComplete ~= b.isComplete then return a.isComplete end
            if a.xp ~= b.xp then return a.xp > b.xp end
            return a.questID < b.questID
        elseif sortKey == "zone" then
            if a.zone ~= b.zone then return (a.zone or "") < (b.zone or "") end
            return a.xp > b.xp
        elseif sortKey == "level" then
            if a.level ~= b.level then return a.level > b.level end
            return a.xp > b.xp
        else
            if a.xp ~= b.xp then return a.xp > b.xp end
            return a.questID < b.questID
        end
    end)

    return out
end

local function PrepareNearbyRows()
    local settings = ns.globalDB.settings
    local query = string.lower(UI.searchText or "")
    local radius = settings.nearbyRadius or 0
    local mode = settings.nearbyMode or "unpicked"
    local out = {}

    for _, item in ipairs(Collector.recommendations) do
        local passDungeon = not Collector.IsHiddenBySoloMode(item)
        local passMode = false
        local distCheck = item.effectiveDistanceYards or item.distanceYards

        if mode == "overlap_active" then
            passMode = (not item.isActive) and (item.overlapsActive == true)
        elseif mode == "all_here" then
            local inArea = (radius == 0 and item.isInCurrentZone)
                or (radius > 0 and distCheck ~= nil and distCheck <= radius)
            passMode = inArea
        else -- "unpicked"
            local inArea = (radius == 0 and item.isInCurrentZone)
                or (radius > 0 and distCheck ~= nil and distCheck <= radius)
            passMode = (not item.isActive) and inArea
        end

        if passDungeon and passMode then
            local matched = true
            if query ~= "" then
                local nameLower = string.lower(item.name or "")
                local npcLower = string.lower(item.npcName or "")
                local zoneLower = string.lower(item.zone or "")
                local idStr = tostring(item.questID or "")
                if not string.find(nameLower, query, 1, true)
                    and not string.find(npcLower, query, 1, true)
                    and not string.find(zoneLower, query, 1, true)
                    and not string.find(idStr, query, 1, true)
                then
                    matched = false
                end
            end
            if matched then
                out[#out + 1] = item
            end
        end
    end

    local sortKey = settings.nearbySortBy or "distance"
    table.sort(out, function(a, b)
        if sortKey == "overlap" then
            local oa = a.overlapsActive and 1 or 0
            local ob = b.overlapsActive and 1 or 0
            if oa ~= ob then return oa > ob end
            return CompareByDistance(a, b)
        elseif sortKey == "chainXP" then
            if a.chainTotalXP ~= b.chainTotalXP then return a.chainTotalXP > b.chainTotalXP end
            return CompareByDistance(a, b)
        elseif sortKey == "questXP" then
            if a.questXP ~= b.questXP then return a.questXP > b.questXP end
            return CompareByDistance(a, b)
        elseif sortKey == "level" then
            if a.level ~= b.level then return a.level > b.level end
            return CompareByDistance(a, b)
        else
            return CompareByDistance(a, b)
        end
    end)

    return out
end

local function PrepareRecRows()
    local settings = ns.globalDB.settings
    local query = string.lower(UI.searchText or "")
    local filterMode = settings.recFilterMode or (settings.recChainsOnly and "chains" or "all")
    local currentZoneOnly = settings.recCurrentZoneOnly and true or false
    local out = {}

    for _, item in ipairs(Collector.recommendations) do
        local passMode = true
        if filterMode == "chains" then
            passMode = (item.chainLength and item.chainLength >= 2)
        elseif filterMode == "new_chains" then
            passMode = (not item.isActive) and (item.chainLength and item.chainLength >= 2)
        end
        local passZone = (not currentZoneOnly) or item.isInCurrentZone
        local passDungeon = not Collector.IsHiddenBySoloMode(item)
        if passMode and passZone and passDungeon then
            local matched = true
            if query ~= "" then
                local nameLower = string.lower(item.name or "")
                local zoneLower = string.lower(item.zone or "")
                local npcLower = string.lower(item.npcName or "")
                local idStr = tostring(item.questID or "")
                if not string.find(nameLower, query, 1, true)
                    and not string.find(zoneLower, query, 1, true)
                    and not string.find(npcLower, query, 1, true)
                    and not string.find(idStr, query, 1, true)
                then
                    matched = false
                end
            end
            if matched then
                out[#out + 1] = item
            end
        end
    end

    local sortKey = settings.recSortBy or "chainXP"
    table.sort(out, function(a, b)
        if sortKey == "distance" then
            return CompareByDistance(a, b)
        elseif sortKey == "questXP" then
            if a.questXP ~= b.questXP then return a.questXP > b.questXP end
            return a.chainTotalXP > b.chainTotalXP
        elseif sortKey == "level" then
            if a.level ~= b.level then return a.level > b.level end
            return a.chainTotalXP > b.chainTotalXP
        else
            if a.chainTotalXP ~= b.chainTotalXP then return a.chainTotalXP > b.chainTotalXP end
            if a.chainLength ~= b.chainLength then return a.chainLength > b.chainLength end
            return a.questID < b.questID
        end
    end)

    return out
end

local function PrepareZoneRows()
    local settings = ns.globalDB.settings
    local query = string.lower(UI.searchText or "")
    local out = {}

    for _, z in ipairs(Collector.zoneSummaries or {}) do
        local matched = true
        if query ~= "" then
            if not string.find(string.lower(z.zone or ""), query, 1, true) then
                matched = false
            end
        end
        if matched then
            out[#out + 1] = z
        end
    end

    local sortKey = settings.zoneSortBy or "totalXP"
    table.sort(out, function(a, b)
        if sortKey == "distance" then
            return CompareByDistance(a, b)
        elseif sortKey == "count" then
            if a.availableCount ~= b.availableCount then return a.availableCount > b.availableCount end
            return a.totalChainXP > b.totalChainXP
        elseif sortKey == "chains" then
            if a.chainCount ~= b.chainCount then return a.chainCount > b.chainCount end
            return a.totalChainXP > b.totalChainXP
        else
            if a.totalChainXP ~= b.totalChainXP then return a.totalChainXP > b.totalChainXP end
            return a.availableCount > b.availableCount
        end
    end)

    return out
end

local function PrepareGearRows()
    local settings = ns.globalDB.settings
    if ns.Gear and ns.Gear.Scan and (not ns.Gear.slots or #ns.Gear.slots == 0) then
        ns.Gear.Scan()
    end
    local out = {}
    for idx, sl in ipairs((ns.Gear and ns.Gear.slots) or {}) do
        sl._orderIdx = idx
        out[#out + 1] = sl
    end

    local sortKey = settings.gearSortBy or "urgency"
    table.sort(out, function(a, b)
        if sortKey == "slot" then
            return (a._orderIdx or 0) < (b._orderIdx or 0)
        elseif sortKey == "ilvl" then
            if a.notApplicable ~= b.notApplicable then return not a.notApplicable end
            if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) < (b.ilvl or 0) end
            return (a._orderIdx or 0) < (b._orderIdx or 0)
        elseif sortKey == "upgrade" then
            local ga = a.bestUpgrade and a.bestUpgrade.ilvlGain or -999
            local gb = b.bestUpgrade and b.bestUpgrade.ilvlGain or -999
            if ga ~= gb then return ga > gb end
            if a.urgency ~= b.urgency then return a.urgency > b.urgency end
            return (a._orderIdx or 0) < (b._orderIdx or 0)
        else
            -- urgency (uppgradering i bag först, sen svagast / tom!)
            local ba, bb = a.hasReadyBagUpgrade and 1 or 0, b.hasReadyBagUpgrade and 1 or 0
            if ba ~= bb then return ba > bb end
            if a.urgency ~= b.urgency then return a.urgency > b.urgency end
            if (a.deficit or 0) ~= (b.deficit or 0) then return (a.deficit or 0) > (b.deficit or 0) end
            return (a._orderIdx or 0) < (b._orderIdx or 0)
        end
    end)

    return out
end

local function PrepareProfRows()
    local settings = ns.globalDB.settings
    if ns.Professions and ns.Professions.Scan and (not ns.Professions.rows or #ns.Professions.rows == 0) then
        ns.Professions.Scan()
    end
    local fKey = settings.profFilter or "plan"
    local out = {}
    for _, r in ipairs((ns.Professions and ns.Professions.rows) or {}) do
        local keep = true
        if fKey == "plan" then
            keep = (r.rowType == "TRAINER" or r.rowType == "MINING" or r.rowType == "SMELT" or r.rowType == "CRAFT" or r.rowType == "GATHER" or r.rowType == "FIRSTAID")
        elseif fKey == "mats" or fKey == "sell" then
            keep = (r.rowType == "MAT")
        elseif fKey == "gather" then
            keep = (r.rowType == "TRAINER" or r.rowType == "MINING" or r.rowType == "SMELT" or r.rowType == "GATHER")
        elseif fKey == "use" then
            keep = ((r.rowType == "CRAFT" and (r.isProfit or r.isUseful)) or r.rowType == "FIRSTAID")
        end
        if keep then
            out[#out + 1] = r
        end
    end
    return out
end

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

local function PrepareCombatRows()
    local settings = ns.globalDB.settings
    local fKey = settings.combatFilter or "all"
    local raw = (ns.Combat and ns.Combat.BuildPlaybookRows and ns.Combat.BuildPlaybookRows()) or {}
    local out = {}
    for _, r in ipairs(raw) do
        local keep = true
        if fKey == "sets" then
            keep = (r.rowType == "GEARSET" or r.rowType == "PARTY")
        elseif fKey == "guide" then
            keep = (r.rowType == "GUIDE")
        elseif fKey == "dungeons" then
            keep = (r.rowType == "DUNGTIP")
        end
        if keep then
            out[#out + 1] = r
        end
    end
    return out
end

-- ============================================================================
-- Row Tooltip Rendering
-- ============================================================================

local function ShowRowTooltip(rowBtn)
    local data = rowBtn.rowData
    if not data then return end

    GameTooltip:SetOwner(rowBtn, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()

    if UI.currentTab == 1 then
        GameTooltip:AddLine(data.name or ("Quest #" .. data.questID), 0.30, 0.78, 0.94, true)
        GameTooltip:AddDoubleLine("Quest ID:", tostring(data.questID), 0.8, 0.8, 0.8, 1, 1, 1)
        if data.level and data.level > 0 then
            GameTooltip:AddDoubleLine("Level:", tostring(data.level), 0.8, 0.8, 0.8, 1, 1, 1)
        end
        if data.zone and data.zone ~= "" then
            GameTooltip:AddDoubleLine("Zon:", data.zone, 0.8, 0.8, 0.8, 1, 1, 1)
        end
        if data.xpEarned and data.xpEarned > 0 then
            GameTooltip:AddDoubleLine("Loggad XP:", ns.FormatNumber(data.xpEarned) .. " XP", 0.8, 0.8, 0.8, 0.3, 1, 0.4)
        end
        if data.completedAt and data.completedAt > 0 and date then
            GameTooltip:AddDoubleLine("Inlämnad:", date("%Y-%m-%d %H:%M", data.completedAt), 0.8, 0.8, 0.8, 1, 1, 1)
        end
        if not data.hasName then
            GameTooltip:AddLine("Hämtar quest-namn från servern...", 0.7, 0.7, 0.7)
        end
    elseif UI.currentTab == 2 then
        local r, g, b = ns.GetDifficultyColor(data.level)
        local lvlPlus = (data.isGroup or data.isElite) and "+" or ""
        GameTooltip:AddLine(string.format("[%d%s] %s", data.level or 0, lvlPlus, data.title or ""), r, g, b, true)
        GameTooltip:AddDoubleLine("Quest ID:", tostring(data.questID), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Zon:", data.zone or "Okänd", 0.8, 0.8, 0.8, 1, 1, 1)
        if data.isDungeon then
            local dLbl = (data.dungeonName and data.dungeonName ~= "") and ("Dungeon: " .. data.dungeonName) or "Dungeon / Raid-quest"
            GameTooltip:AddLine("|cffff8844[" .. dLbl .. " – kräver grupp]|r", 1, 0.55, 0.25)
        elseif data.isGroup or data.isElite then
            local extra = (data.eliteTarget and data.eliteTarget ~= "") and (" (" .. data.eliteTarget .. ")") or ""
            GameTooltip:AddLine("|cffff5555[Grupp / Elit-quest – kräver troligen grupp!]|r" .. extra, 1, 0.35, 0.35, true)
        end
        if data.npcName and data.npcName ~= "" then
            local roleLbl = (data.targetRole or (data.isComplete and "Lämna in hos" or "Målområde")) .. ":"
            local tr, tg, tb = data.isComplete and 0.3 or 1.0, data.isComplete and 1.0 or 0.85, data.isComplete and 0.45 or 0.4
            GameTooltip:AddDoubleLine(roleLbl, data.npcName, 0.8, 0.8, 0.8, tr, tg, tb)
        end
        local xpLabel = (data.xpEstimated and "~" or "") .. ns.FormatNumber(data.xp) .. " XP"
        GameTooltip:AddDoubleLine("Belöning:", string.format("%s (%.1f%% av level)", xpLabel, data.pctOfLevel or 0), 0.8, 0.8, 0.8, 0.3, 1, 0.4)
        if data.estTravelSec and data.estTravelSec > 0 and ns.FormatTravelTime then
            local spdMode = ((UnitLevel and UnitLevel("player") or 1) >= 40) and "med mount" or "till fots"
            GameTooltip:AddDoubleLine("Restid:", string.format("%s (%s)", ns.FormatTravelTime(data.estTravelSec), spdMode), 0.8, 0.8, 0.8, 0.9, 0.9, 0.9)
        end
        if data.willDecayOnDing and (data.decayXPLoss or 0) > 0 then
            GameTooltip:AddLine(string.format(
                "|cffffaa44[XP-DECAY VID DING!]|r Tappar |cffff5555-%s XP|r (%d%% -> %d%%) om du dingar innan inlämning!",
                ns.FormatNumber(data.decayXPLoss), data.decayCurPct or 100, data.decayNextPct or 80
            ), 1, 0.72, 0.25, true)
        end
        if data.safeToDrop and data.dropReason and data.dropReason ~= "" then
            GameTooltip:AddLine("|cffccaa88[Säker att droppa vid full logg]:|r " .. data.dropReason, 0.85, 0.72, 0.55, true)
        end

        if data.clusterPeers and #data.clusterPeers > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format("|cffc77dffGör ihop i samma område (%d quests, totalt +%s XP):|r",
                data.clusterSize or (#data.clusterPeers + 1), ns.FormatNumber(data.clusterTotalXP or data.xp)), 0.85, 0.65, 1)
            for _, peer in ipairs(data.clusterPeers) do
                local statusStr = peer.isComplete and "|cff44dd66[Klar]|r " or ""
                GameTooltip:AddDoubleLine(
                    string.format("  • %s%s (%d yd bort)", statusStr, peer.title or "", peer.distYards or 0),
                    "+" .. ns.FormatNumber(peer.xp) .. " XP",
                    0.9, 0.85, 1.0, 0.4, 0.95, 0.5
                )
            end
        end

        if data.objectives and #data.objectives > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Mål:", 1, 0.82, 0)
            for _, obj in ipairs(data.objectives) do
                if obj.finished then
                    GameTooltip:AddLine("  |cff44dd66[Klar]|r " .. (obj.text or ""), 0.75, 0.95, 0.75, true)
                else
                    GameTooltip:AddLine("  - " .. (obj.text or ""), 0.9, 0.9, 0.9, true)
                end
            end
        end

        if data.chainPreview and #data.chainPreview > 1 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format("Quest-serie: Steg %d av %d (kvarvarande XP: %s)",
                data.chainStepIndex or 1, #data.chainPreview, ns.FormatNumber(data.chainTotalXP)), 0.30, 0.78, 0.94)
            for idx, step in ipairs(data.chainPreview) do
                local prefix = step.isCurrent and "|cffffd166->|r " or "   "
                local mark = ""
                if step.isCompleted then
                    mark = "|cff44dd66[Gjord]|r "
                elseif step.isCurrent and step.isComplete then
                    mark = "|cff44dd66[KLAR - DU ÄR HÄR]|r "
                elseif step.isCurrent then
                    mark = "|cff4cc9f0[DU ÄR HÄR]|r "
                elseif step.isActive then
                    mark = "|cff4cc9f0[Aktiv]|r "
                end
                local lr, lg, lb = 0.85, 0.85, 0.85
                if step.isCurrent then lr, lg, lb = 1.0, 0.95, 0.65
                elseif step.isCompleted then lr, lg, lb = 0.55, 0.75, 0.55 end
                GameTooltip:AddDoubleLine(
                    string.format("%s%d. %s%s (Lv%d)", prefix, idx, mark, step.name, step.level or 0),
                    (step.isEstimated and "~" or "") .. ns.FormatNumber(step.xp) .. " XP",
                    lr, lg, lb,
                    step.isCompleted and 0.45 or 0.4, step.isCompleted and 0.65 or 0.95, step.isCompleted and 0.45 or 0.5
                )
            end
        end
    elseif UI.currentTab == 3 or UI.currentTab == 4 then
        local r, g, b = ns.GetDifficultyColor(data.level)
        local lvlPlus = (data.isGroup or data.isElite) and "+" or ""
        GameTooltip:AddLine(string.format("[%d%s] %s", data.level or 0, lvlPlus, data.name or ""), r, g, b, true)
        GameTooltip:AddDoubleLine("Start Quest ID:", tostring(data.questID or 0), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Zon:", data.zone or "Okänd", 0.8, 0.8, 0.8, 1, 1, 1)
        if data.isDungeon then
            local dLbl = (data.dungeonName and data.dungeonName ~= "") and ("Dungeon: " .. data.dungeonName) or "Dungeon / Raid-quest"
            GameTooltip:AddLine("|cffff8844[" .. dLbl .. " – kräver grupp]|r", 1, 0.55, 0.25)
        elseif data.isGroup or data.isElite then
            local extra = (data.eliteTarget and data.eliteTarget ~= "") and (" (" .. data.eliteTarget .. ")") or ""
            GameTooltip:AddLine("|cffff5555[Grupp / Elit-quest – kräver troligen grupp!]|r" .. extra, 1, 0.35, 0.35, true)
        end
        if data.isBreadcrumb then
            GameTooltip:AddLine("|cffffd166[Hänvisningsquest]|r Prata-med-NPC-quest (~låg XP; kan bli otillgänglig om du redan tagit quests hos mål-NPC:n).", 1, 0.85, 0.45, true)
        end
        if data.requiresSpeedJump and data.trickyReason then
            GameTooltip:AddLine("|cffff8844[Kräver hopp/mount!]|r " .. data.trickyReason, 1, 0.55, 0.25, true)
        end
        if data.npcName and data.npcName ~= "" then
            local roleLbl = (data.targetRole or (data.isComplete and "Lämna in hos" or "Plocka upp hos")) .. ":"
            GameTooltip:AddDoubleLine(roleLbl, data.npcName, 0.8, 0.8, 0.8, 1, 0.9, 0.5)
        end
        if data.objName and data.objName ~= "" and not data.isActive then
            local oDistTxt = data.objDistanceYards and (" (" .. ns.FormatDistance(data.objDistanceYards, false) .. ")") or ""
            GameTooltip:AddDoubleLine("Görs vid:", data.objName .. oDistTxt, 0.8, 0.8, 0.8, 0.5, 0.9, 1)
        end
        if data.overlapsActive and data.overlapActiveList and #data.overlapActiveList > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff44dd66Delar målområde med dina aktiva quests (hämta innan du drar ut!):|r", 0.3, 1, 0.45, true)
            for _, ov in ipairs(data.overlapActiveList) do
                GameTooltip:AddLine(string.format("  • %s (%d yd från målet)", ov.title or "", ov.distYards or 0), 0.85, 1, 0.85)
            end
        end
        if data.isComplete then
            GameTooltip:AddLine("|cff44dd66Du har redan denna quest KLAR att lämna in!|r", 0.3, 1, 0.4)
        elseif data.isActive then
            GameTooltip:AddLine("|cff4cc9f0Du har redan denna quest i din quest log!|r", 0.3, 0.8, 1)
        elseif data.hasPrereq then
            GameTooltip:AddLine("|cffffd166Upplåst nästa steg i serien – hämta upp den hos NPC:n!|r", 1, 0.82, 0.4)
        end
        if data.tooHighRequiredLevel and data.requiredLevel and data.requiredLevel > 0 then
            GameTooltip:AddLine(string.format("|cffff4444Kräver level %d för att kunna tas upp!|r", data.requiredLevel), 1, 0.3, 0.3)
        end
        if data.requiredLevel and data.requiredLevel > 0 then
            GameTooltip:AddDoubleLine("Min level:", tostring(data.requiredLevel), 0.8, 0.8, 0.8, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine("Enskild XP:", (data.xpEstimated and "~" or "") .. ns.FormatNumber(data.questXP) .. " XP", 0.8, 0.8, 0.8, 0.9, 0.9, 0.5)
        GameTooltip:AddDoubleLine("Total kedje-XP:", (data.xpEstimated and "~" or "") .. ns.FormatNumber(data.chainTotalXP) .. " XP", 0.8, 0.8, 0.8, 0.3, 1, 0.4)

        if data.chain and #data.chain > 0 then
            GameTooltip:AddLine(" ")
            local totalSteps = #data.chain
            local curIdx = data.chainStepIndex or 1
            local doneSteps = 0
            for _, st in ipairs(data.chain) do
                if st.isCompleted then doneSteps = doneSteps + 1 end
            end
            GameTooltip:AddLine(string.format("Hela quest-serien (Steg %d av %d  |  %d gjorda, %d kvar):",
                curIdx, totalSteps, doneSteps, totalSteps - doneSteps), 0.30, 0.78, 0.94)
            for idx, step in ipairs(data.chain) do
                local prefix = step.isCurrent and "|cffffd166->|r " or "   "
                local mark = ""
                if step.isCompleted then
                    mark = "|cff44dd66[Gjord]|r "
                elseif step.isCurrent and step.isComplete then
                    mark = "|cff44dd66[KLAR - DU ÄR HÄR]|r "
                elseif step.isCurrent and step.isActive then
                    mark = "|cff4cc9f0[AKTIV - DU ÄR HÄR]|r "
                elseif step.isCurrent then
                    mark = "|cffffd166[NÄSTA - DU ÄR HÄR]|r "
                elseif step.isComplete then
                    mark = "|cff44dd66[Klar]|r "
                elseif step.isActive then
                    mark = "|cff4cc9f0[Aktiv]|r "
                end
                local lr, lg, lb = 0.85, 0.85, 0.85
                if step.isCurrent then
                    lr, lg, lb = 1.0, 0.95, 0.65
                elseif step.isCompleted then
                    lr, lg, lb = 0.55, 0.75, 0.55
                end
                GameTooltip:AddDoubleLine(
                    string.format("%s%d. %s%s (Lv%d)", prefix, idx, mark, step.name, step.level or 0),
                    (step.isEstimated and "~" or "") .. ns.FormatNumber(step.xp) .. " XP",
                    lr, lg, lb,
                    step.isCompleted and 0.45 or 0.4, step.isCompleted and 0.65 or 0.95, step.isCompleted and 0.45 or 0.5
                )
            end
        end
    elseif UI.currentTab == 5 then
        GameTooltip:AddLine(data.zone or "Okänd zon", 0.30, 0.78, 0.94, true)
        GameTooltip:AddDoubleLine("Total tillgänglig XP:", "~" .. ns.FormatNumber(data.totalChainXP) .. " XP", 0.8, 0.8, 0.8, 0.3, 1, 0.4)
        GameTooltip:AddDoubleLine("Motsvarar:", string.format("%.2f levels (%.0f%%)", data.levelsWorth or 0, (data.levelsWorth or 0) * 100), 0.8, 0.8, 0.8, 1, 0.85, 0.3)
        GameTooltip:AddDoubleLine("Quests att plocka upp:", tostring(data.availableCount or 0), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Quest-serier:", tostring(data.chainCount or 0), 0.8, 0.8, 0.8, 0.30, 0.78, 0.94)
        if data.activeCount and data.activeCount > 0 then
            GameTooltip:AddDoubleLine("Redan aktiva i zonen:", tostring(data.activeCount), 0.8, 0.8, 0.8, 0.4, 0.95, 0.5)
        end
        if data.classQuestCount and data.classQuestCount > 0 then
            GameTooltip:AddDoubleLine("Klass-quests här:", tostring(data.classQuestCount), 0.8, 0.8, 0.8, 0.96, 0.55, 0.73)
        end
        if data.distanceYards or data.otherContinent then
            local tNote = ""
            if data.estTravelSec and data.estTravelSec > 0 and ns.FormatTravelTime then
                local spdMode = ((UnitLevel and UnitLevel("player") or 1) >= 40) and "mount" or "till fots"
                tNote = string.format(" (%s %s)", ns.FormatTravelTime(data.estTravelSec), spdMode)
            end
            GameTooltip:AddDoubleLine("Avstånd till närmaste quest:", ns.FormatDistance(data.distanceYards, data.otherContinent) .. tNote, 0.8, 0.8, 0.8, 1, 1, 1)
        end

        if data.topQuests and #data.topQuests > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Bästa quests/serier i " .. (data.zone or "zonen") .. ":", 0.30, 0.78, 0.94)
            for idx, q in ipairs(data.topQuests) do
                local st = (q.chainLength and q.chainLength > 1) and string.format(" [%d steg]", q.chainLength) or ""
                GameTooltip:AddDoubleLine(
                    string.format("%d. %s (Lv%d)%s", idx, q.name or "", q.level or 0, st),
                    ns.FormatNumber(q.chainTotalXP or q.questXP or 0) .. " XP",
                    0.9, 0.9, 0.9, 0.4, 0.95, 0.5
                )
            end
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Visa alla quests i denna zon", 0.85, 0.95, 1)
        GameTooltip:AddLine("|cff4cc9f0Shift + klick:|r Öppna kartan med nål till zonen", 0.85, 0.95, 1)
        GameTooltip:Show()
        return
    elseif UI.currentTab == 6 then
        local qc = data.qualityColor or "ffffff"
        GameTooltip:AddLine(string.format("%s: |cff%s%s|r", data.label or "", qc, data.name or ""), 0.30, 0.78, 0.94, true)
        if data.hasItem then
            GameTooltip:AddDoubleLine("Item Level:", string.format("iLvl %d (effektiv %d vs mål %d)", data.ilvl or 0, data.effectiveIlvl or 0, data.targetIlvl or 0), 0.8, 0.8, 0.8, 1, 1, 1)
            if data.subType and data.subType ~= "" then
                local warn = data.wrongArmor and " |cffff6644(Lägre rustningstyp!)|r" or ""
                GameTooltip:AddDoubleLine("Typ:", data.subType .. warn, 0.8, 0.8, 0.8, 1, 0.9, 0.6)
            end
            if data.statsStr and data.statsStr ~= "" then
                GameTooltip:AddDoubleLine("Stats:", data.statsStr, 0.8, 0.8, 0.8, 0.3, 1, 0.45)
            end
        elseif data.notApplicable then
            GameTooltip:AddLine(data.naReason or "Ej aktuell på denna level", 0.7, 0.7, 0.7)
        else
            GameTooltip:AddLine("|cffff4444Tom slot – stor uppgraderingspotential!|r", 1, 0.3, 0.3)
        end

        if data.bagUpgrades and #data.bagUpgrades > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff44dd66Bättre gear redan i din BAG!|r", 0.3, 1, 0.45)
            for idx, bu in ipairs(data.bagUpgrades) do
                local reqTxt = bu.canEquipNow and "|cff44dd66[REDO NU!]|r " or string.format("|cffffd166[Kräver Lv%d]|r ", bu.reqLvl or 0)
                local gainTxt = data.hasItem
                    and string.format("+%d iLvl (-> iLvl %d)", bu.ilvlGain or 0, bu.ilvl or 0)
                    or string.format("NY! iLvl %d", bu.ilvl or 0)
                GameTooltip:AddDoubleLine(
                    string.format("%d. %s|cff%s%s|r", idx, reqTxt, bu.qualityColor or "1eff00", bu.name or ""),
                    gainTxt,
                    0.95, 0.95, 0.95, 0.35, 1, 0.5
                )
                if bu.statsStr and bu.statsStr ~= "" then
                    GameTooltip:AddLine("     Stats: |cffcccccc" .. bu.statsStr .. "|r", 0.75, 0.85, 0.95)
                end
            end
        end

        if data.soloUpgrades and #data.soloUpgrades > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff44dd66Solo-quests med bättre gear (ingen dungeon!):|r", 0.3, 1, 0.45)
            for idx, u in ipairs(data.soloUpgrades) do
                local qTag = u.isActive and "|cff4cc9f0[Aktiv]|r " or "|cff44dd66[Solo]|r "
                local gainTxt = data.hasItem
                    and string.format("+%d iLvl (-> iLvl %d)", u.ilvlGain or 0, u.itemLevel or 0)
                    or string.format("NY! iLvl %d", u.itemLevel or 0)
                GameTooltip:AddDoubleLine(
                    string.format("%d. %s%s (%s, Lv%d)", idx, qTag, u.questName or "", u.zone or "", u.questLevel or 0),
                    string.format("%s | %s", u.itemName or "", gainTxt),
                    0.95, 0.95, 0.95, 0.35, 1, 0.5
                )
                if u.itemStats and u.itemStats ~= "" then
                    GameTooltip:AddLine("     Stats: |cffcccccc" .. u.itemStats .. "|r", 0.75, 0.85, 0.95)
                end
            end
        elseif not data.notApplicable then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffaaaaaaIngen solo-quest-uppgradering nära din level – kolla AH!|r", 0.75, 0.75, 0.75, true)
        end

        if data.groupUpgrades and #data.groupUpgrades > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffff8844Dungeon / Grupp-quests (valfritt):|r", 1, 0.55, 0.25)
            for idx, u in ipairs(data.groupUpgrades) do
                local dShort = (u.dungeonName and ns.ShortDungeonName) and ns.ShortDungeonName(u.dungeonName) or nil
                local qTag = u.isDungeon
                    and (dShort and ("|cffff8844[" .. dShort .. "]|r ") or "|cffff8844[Dung.]|r ")
                    or "|cffff5555[Grupp]|r "
                GameTooltip:AddDoubleLine(
                    string.format("  • %s%s (%s, Lv%d)", qTag, u.questName or "", u.zone or "", u.questLevel or 0),
                    string.format("%s (+%d iLvl)", u.itemName or "", u.ilvlGain or 0),
                    0.85, 0.8, 0.8, 1, 0.7, 0.4
                )
            end
        end

        if not data.notApplicable then
            GameTooltip:AddLine(" ")
            if data.ahDeals and #data.ahDeals > 0 then
                local timeStr = (data.ahScannedAt and data.ahScannedAt > 0 and date) and date("%H:%M", data.ahScannedAt) or "nyss"
                GameTooltip:AddLine(string.format("|cff44dd66Live AH-fynd (skannat %s):|r", timeStr), 0.3, 1, 0.45)
                for idx, dl in ipairs(data.ahDeals) do
                    local priceTxt = (ns.Gear and ns.Gear.FormatMoney) and ns.Gear.FormatMoney(dl.buyoutCopper) or "?"
                    local stTxt = (dl.statsStr and dl.statsStr ~= "") and (" | " .. dl.statsStr) or ""
                    GameTooltip:AddDoubleLine(
                        string.format("%d. %s (iLvl %d)%s", idx, dl.name or "", dl.ilvl or 0, stTxt),
                        priceTxt .. " Buyout",
                        0.95, 0.95, 0.95, 1, 0.85, 0.3
                    )
                end
                GameTooltip:AddLine(" ")
            end
            GameTooltip:AddLine("|cffffd166Auction House (sökguide):|r", 1, 0.85, 0.3)
            GameTooltip:AddDoubleLine("Kategori:", data.ahCategory or "", 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine("Level-intervall:", string.format("Lv %d - %d (Grön+)", data.ahMinLvl or 1, data.ahMaxLvl or 60), 0.8, 0.8, 0.8, 0.3, 1, 0.45)
            GameTooltip:AddDoubleLine("Bästa suffix:", data.ahSuffixHint or "", 0.8, 0.8, 0.8, 0.4, 0.85, 1)
            GameTooltip:AddDoubleLine("Rek. maxbudget:", data.ahBudget or "", 0.8, 0.8, 0.8, 1, 0.9, 0.4)
        end

        GameTooltip:AddLine(" ")
        if data.hasReadyBagUpgrade and data.bestBagUpgrade then
            GameTooltip:AddLine("|cff44dd66Vänsterklick:|r Utrusta " .. (data.bestBagUpgrade.name or "föremålet") .. " direkt från din bag!", 0.4, 1, 0.5)
        elseif data.bestUpgrade and data.bestUpgrade.mapID then
            GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Öppna kartan för bästa quest-uppgradering", 0.85, 0.95, 1)
        end
        GameTooltip:AddLine("|cff4cc9f0Shift + klick:|r Sök direkt på AH / visa AH-guide i chatten", 0.85, 0.95, 1)
        GameTooltip:Show()
        return
    elseif UI.currentTab == 7 then
        GameTooltip:AddLine(string.format("|cff%s[%s]|r %s", data.tagColor or "4cc9f0", data.tag or "", data.title or ""), 0.95, 0.95, 0.95, true)
        if data.fullNote and data.fullNote ~= "" then
            GameTooltip:AddLine(data.fullNote, 0.92, 0.95, 0.85, true)
        elseif data.detail and data.detail ~= "" then
            GameTooltip:AddLine(data.detail, 0.92, 0.92, 0.92, true)
        end
        if data.matLines and #data.matLines > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format("Material för ~%d st (Bag + Bank):", data.estNeed or 15), 0.30, 0.78, 0.94)
            for _, ml in ipairs(data.matLines) do
                local orePart = (ml.haveOre and ml.haveOre > 0) and string.format(" +%d malm", ml.haveOre) or ""
                local rightTxt = (ml.missing > 0)
                    and string.format("|cffffd166Saknar %d|r (har %d%s)", ml.missing, ml.haveBag + ml.haveBank, orePart)
                    or string.format("|cff44dd66OK!|r (har %d%s)", ml.haveBag + ml.haveBank, orePart)
                GameTooltip:AddDoubleLine(
                    string.format("  • %dx %s (tot %d)", ml.perCraft, ml.name, ml.needTotal),
                    rightTxt,
                    0.9, 0.9, 0.9, 1, 1, 1
                )
                if ml.missing > 0 and ml.zones and ml.zones ~= "" then
                    GameTooltip:AddLine("      Var: |cffaaaaaa" .. ml.zones .. "|r", 0.7, 0.7, 0.7)
                end
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Status / Antal:", data.countStr or "-", 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Åtgärd:", "|cff" .. (data.actionColor or "ffffff") .. (data.action or "") .. "|r", 0.8, 0.8, 0.8, 1, 1, 1)
        local ps = ns.Professions and ns.Professions.summary
        if ps and (ps.bankSyncedAt or 0) == 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffffd166Tips: Öppna din Bank en gång i stan så inkluderas allt bank-material!|r", 1, 0.85, 0.4, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Skriv ut steg/info i chatten", 0.85, 0.95, 1)
        GameTooltip:Show()
        return
    elseif UI.currentTab == 8 then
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
        GameTooltip:Show()
        return
    elseif UI.currentTab == 9 then
        GameTooltip:AddLine(string.format("|cff%s[%s]|r %s", data.tagColor or "4cc9f0", data.tag or "", data.title or ""), 0.95, 0.95, 0.95, true)
        if data.detail and data.detail ~= "" then
            GameTooltip:AddLine(data.detail, 0.9, 0.95, 0.88, true)
        end
        if data.tooltip and data.tooltip ~= "" then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(data.tooltip, 0.85, 0.92, 1.0, true)
        end
        GameTooltip:Show()
        return
    end

    if data.hasExactCoords and data.x and data.y then
        local px = (data.x > 1) and data.x or (data.x * 100)
        local py = (data.y > 1) and data.y or (data.y * 100)
        GameTooltip:AddDoubleLine("Koordinater:", string.format("%.1f, %.1f", px, py), 0.8, 0.8, 0.8, 0.30, 0.78, 0.94)
    end
    if data.distanceYards or data.otherContinent then
        GameTooltip:AddDoubleLine("Avstånd:", ns.FormatDistance(data.distanceYards, data.otherContinent), 0.8, 0.8, 0.8, 1, 1, 1)
    end

    GameTooltip:AddLine(" ")
    if data.mapID or UI.currentTab == 2 then
        GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Öppna kartan med nål", 0.85, 0.95, 1)
        GameTooltip:AddLine("|cff4cc9f0Shift + klick:|r Dela plats (kopiera /way & koordinater)", 0.85, 0.95, 1)
        if (UI.currentTab == 3 or UI.currentTab == 4) and not data.isActive then
            GameTooltip:AddLine("|cffaaaaaaHögerklick:|r Dölj quest (om den ej går att ta upp)", 0.75, 0.75, 0.75)
        end
    else
        GameTooltip:AddLine("|cff888888Inga sparade koordinater för denna quest ännu.|r", 0.7, 0.7, 0.7)
        if (UI.currentTab == 3 or UI.currentTab == 4) and not data.isActive then
            GameTooltip:AddLine("|cffaaaaaaHögerklick:|r Dölj quest", 0.75, 0.75, 0.75)
        end
    end

    GameTooltip:Show()
end

-- ============================================================================
-- Main Frame Creation & Rendering
-- ============================================================================

function UI.BuildMainFrame()
    if UI.frame then return UI.frame end

    local f = CreateFrame("Frame", "ForeverQuestXPFrame", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(780, 550)
    local s = (ns.globalDB and ns.globalDB.settings) or {}
    f:SetPoint(s.mainPoint or "CENTER", UIParent, s.mainPoint or "CENTER", s.mainX or 0, s.mainY or 0)
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, _, mx, my = self:GetPoint()
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.mainPoint = pt or "CENTER"
            ns.globalDB.settings.mainX = math.floor((mx or 0) + 0.5)
            ns.globalDB.settings.mainY = math.floor((my or 0) + 0.5)
        end
    end)
    f:SetScript("OnShow", function(self)
        SyncEscapeKeyCapture(self)
    end)
    f:SetScript("OnHide", function(self)
        if not (InCombatLockdown and InCombatLockdown()) then
            pcall(self.EnableKeyboard, self, false)
        end
    end)
    f:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown and InCombatLockdown() then return end
        if key == "ESCAPE" then
            local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() or nil
            if focus then
                if self.SetPropagateKeyboardInput then
                    pcall(self.SetPropagateKeyboardInput, self, true)
                end
                return
            end
            if self.SetPropagateKeyboardInput then
                pcall(self.SetPropagateKeyboardInput, self, false)
            end
            if UI.shareFrame and UI.shareFrame:IsShown() then
                UI.shareFrame:Hide()
            elseif UI.exportFrame and UI.exportFrame:IsShown() then
                UI.exportFrame:Hide()
            else
                self:Hide()
            end
        elseif self.SetPropagateKeyboardInput then
            pcall(self.SetPropagateKeyboardInput, self, true)
        end
    end)
    SetFlatBackdrop(f, COLORS.bg, COLORS.border)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText("|cff4cc9f0ForeverQuestXP|r")

    local closeBtn = CreateStyledButton(f, 24, 22, "X", function() f:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -10, -10)

    local dbBadge = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    dbBadge:SetSize(165, 22)
    dbBadge:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
    dbBadge:EnableMouse(true)
    SetFlatBackdrop(dbBadge, COLORS.panel, COLORS.border)

    local dbBadgeText = dbBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dbBadgeText:SetPoint("CENTER")
    dbBadge.label = dbBadgeText

    dbBadge:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine("Quest-databas: " .. DB.GetBackendLabel(), 0.30, 0.78, 0.94)
        if DB.IsAvailable() then
            GameTooltip:AddLine("QuestieDB är aktivt! Fullt stöd för alla zoner, quest-kedjor, NPC-koordinater och avstånd.", 0.4, 0.95, 0.5, true)
        else
            GameTooltip:AddLine("Ingen QuestieDB hittad. Addonet använder Blizzards inbyggda API (gjorda quests, aktiva quests, waypoints & lokala quest-linjer).", 1, 0.82, 0.3, true)
            GameTooltip:AddLine("Installera Questie / QuestieDB för WoW Forever om du vill få rekommendationer över hela världen.", 0.85, 0.85, 0.85, true)
        end
        GameTooltip:Show()
    end)
    dbBadge:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.dbBadge = dbBadge

    local charSummary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    charSummary:SetPoint("LEFT", title, "RIGHT", 12, -1)
    charSummary:SetPoint("RIGHT", dbBadge, "LEFT", -10, 0)
    charSummary:SetJustifyH("LEFT")
    charSummary:SetWordWrap(false)
    f.charSummary = charSummary

    local tabNames = {
        "1. Gjorda",
        "2. Aktiva",
        "3. Ta upp",
        "4. Serier",
        "5. Zoner",
        "6. Gear",
        "7. Yrken",
        "8. Dung.",
        "9. Strid",
    }
    f.tabs = {}
    for i, label in ipairs(tabNames) do
        local tab = CreateStyledButton(f, 80, 26, label, function()
            UI.SelectTab(i)
        end)
        tab._idleBg = COLORS.tabIdle
        if i == 1 then
            tab:SetPoint("TOPLEFT", 14, -40)
        else
            tab:SetPoint("LEFT", f.tabs[i - 1], "RIGHT", 4, 0)
        end
        f.tabs[i] = tab
    end

    -- Smart Coach Banner (klickbar -> hoppar direkt till rätt flik/quest!)
    local coachBar = CreateFrame("Button", nil, f, BACKDROP_TEMPLATE)
    coachBar:SetPoint("TOPLEFT", 14, -71)
    coachBar:SetPoint("TOPRIGHT", -14, -71)
    coachBar:SetHeight(22)
    coachBar:RegisterForClicks("LeftButtonUp")
    SetFlatBackdrop(coachBar, { 0.09, 0.14, 0.21, 0.95 }, { 0.25, 0.50, 0.70, 0.85 })
    local coachText = coachBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    coachText:SetPoint("LEFT", 8, 0)
    coachText:SetPoint("RIGHT", -8, 0)
    coachText:SetJustifyH("LEFT")
    coachText:SetWordWrap(false)
    f.coachBar = coachBar
    f.coachText = coachText

    coachBar:SetScript("OnEnter", function(self)
        if UI._coachAction then
            SetFlatBackdrop(self, { 0.13, 0.21, 0.31, 0.98 }, COLORS.accent)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("|cff4cc9f0Klicka för att hoppa direkt till detta tips!|r", 0.85, 0.95, 1)
            GameTooltip:Show()
        end
    end)
    coachBar:SetScript("OnLeave", function(self)
        SetFlatBackdrop(self, { 0.09, 0.14, 0.21, 0.95 }, { 0.25, 0.50, 0.70, 0.85 })
        GameTooltip:Hide()
    end)
    coachBar:SetScript("OnClick", function()
        local act = UI._coachAction
        if not act then return end
        local settings = ns.globalDB and ns.globalDB.settings
        if act.questID and act.mapID then
            local isShift = IsShiftKeyDown and IsShiftKeyDown() or false
            ns.API.OpenQuestOnMap(act.questID, act.title or "", act.mapID, act.x, act.y, isShift)
        end
        if act.sortBy and settings then
            if act.tab == 2 then settings.activeSortBy = act.sortBy end
        end
        if act.nearbyMode and settings then
            settings.nearbyMode = act.nearbyMode
        end
        local nextSearch = act.zone or ""
        if act.tab then
            UI.currentTab = act.tab
        end
        if act.zone and settings then
            settings.recFilterMode = "all"
        end
        UI.searchText = nextSearch
        if f.searchBox and (f.searchBox:GetText() or "") ~= nextSearch then
            f.searchBox:SetText(nextSearch)
        end
        if act.tab then
            UI.SelectTab(act.tab)
        end
    end)

    local toolbar = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    toolbar:SetPoint("TOPLEFT", 14, -97)
    toolbar:SetPoint("TOPRIGHT", -14, -97)
    toolbar:SetHeight(34)
    SetFlatBackdrop(toolbar, COLORS.panel, COLORS.border)
    f.toolbar = toolbar

    local searchBox = CreateFrame("EditBox", nil, toolbar, BACKDROP_TEMPLATE)
    searchBox:SetSize(220, 22)
    searchBox:SetPoint("LEFT", 8, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetFontObject(GameFontHighlightSmall)
    searchBox:SetTextInsets(6, 20, 0, 0)
    SetFlatBackdrop(searchBox, COLORS.bg, COLORS.border)

    local searchPlaceholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPlaceholder:SetPoint("LEFT", 8, 0)
    searchPlaceholder:SetText("Sök namn, zon eller ID...")
    searchBox.placeholder = searchPlaceholder

    local clearSearchBtn = CreateFrame("Button", nil, searchBox)
    clearSearchBtn:SetSize(18, 18)
    clearSearchBtn:SetPoint("RIGHT", -2, 0)
    local clearLbl = clearSearchBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    clearLbl:SetPoint("CENTER", 0, 0)
    clearLbl:SetText("|cffaaaaaa×|r")
    clearSearchBtn:SetScript("OnEnter", function() clearLbl:SetText("|cffffffff×|r") end)
    clearSearchBtn:SetScript("OnLeave", function() clearLbl:SetText("|cffaaaaaa×|r") end)
    clearSearchBtn:SetScript("OnClick", function()
        searchBox:SetText("")
        searchBox:ClearFocus()
    end)
    clearSearchBtn:Hide()
    searchBox.clearBtn = clearSearchBtn

    searchBox:SetScript("OnTextChanged", function(self)
        local txt = self:GetText() or ""
        self.placeholder:SetShown(txt == "")
        if self.clearBtn then self.clearBtn:SetShown(txt ~= "") end
        UI.searchText = txt
        UI.scrollOffset = 0
        UI.RenderList()
    end)
    searchBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    f.searchBox = searchBox

    local toolbarInfo = toolbar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    toolbarInfo:SetPoint("LEFT", 10, 0)
    toolbarInfo:SetJustifyH("LEFT")
    toolbarInfo:SetWordWrap(false)
    f.toolbarInfo = toolbarInfo

    local sortBtn = CreateStyledButton(toolbar, 134, 22, "Sortera", function()
        local settings = ns.globalDB.settings
        if UI.currentTab == 1 then
            settings.doneSortBy = NextOption(DONE_SORTS, settings.doneSortBy).key
        elseif UI.currentTab == 2 then
            settings.activeSortBy = NextOption(ACTIVE_SORTS, settings.activeSortBy).key
        elseif UI.currentTab == 3 then
            settings.nearbySortBy = NextOption(NEARBY_SORTS, settings.nearbySortBy).key
        elseif UI.currentTab == 4 then
            settings.recSortBy = NextOption(REC_SORTS, settings.recSortBy).key
        elseif UI.currentTab == 5 then
            settings.zoneSortBy = NextOption(ZONE_SORTS, settings.zoneSortBy).key
        elseif UI.currentTab == 6 then
            settings.gearSortBy = NextOption(GEAR_SORTS, settings.gearSortBy).key
        elseif UI.currentTab == 7 then
            settings.profFilter = NextOption(PROF_FILTERS, settings.profFilter or "plan").key
        elseif UI.currentTab == 8 then
            settings.dungeonSortBy = NextOption(DUNGEON_SORTS, settings.dungeonSortBy or "totalXP").key
        else
            settings.combatFilter = NextOption(COMBAT_FILTERS, settings.combatFilter or "all").key
        end
        UI.scrollOffset = 0
        UI.RenderList()
    end)
    sortBtn:SetPoint("RIGHT", -8, 0)
    f.sortBtn = sortBtn

    local zoneFilterBtn = CreateStyledButton(toolbar, 118, 22, "Denna zon", function()
        local settings = ns.globalDB.settings
        if UI.currentTab == 3 then
            local curR = settings.nearbyRadius or 0
            local nextIdx = 1
            for i, r in ipairs(NEARBY_RADII) do
                if r.val == curR then
                    nextIdx = (i % #NEARBY_RADII) + 1
                    break
                end
            end
            settings.nearbyRadius = NEARBY_RADII[nextIdx].val
        else
            local cur = settings.recFilterMode or "chains"
            if cur == "chains" then
                settings.recFilterMode = "new_chains"
            elseif cur == "new_chains" then
                settings.recFilterMode = "all"
            else
                settings.recFilterMode = "chains"
            end
        end
        UI.scrollOffset = 0
        UI.RenderList()
    end)
    zoneFilterBtn:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
    f.zoneFilterBtn = zoneFilterBtn

    local modeBtn = CreateStyledButton(toolbar, 132, 22, "Läge: Ej tagna", function()
        local settings = ns.globalDB.settings
        settings.nearbyMode = NextOption(NEARBY_MODES, settings.nearbyMode or "unpicked").key
        UI.scrollOffset = 0
        UI.RenderList()
    end)
    modeBtn:SetPoint("RIGHT", zoneFilterBtn, "LEFT", -6, 0)
    modeBtn:Hide()
    f.modeBtn = modeBtn

    local levelRangeBtn = CreateStyledButton(toolbar, 96, 22, "Lv -5..+3", function()
        local settings = ns.globalDB.settings
        local curIgnore = settings.recIgnoreLevelFilter and true or false
        local nextIdx = 1
        for i, p in ipairs(LEVEL_PRESETS) do
            if p.ignore == curIgnore and (p.ignore or (p.min == settings.recMinLevelOffset and p.max == settings.recMaxLevelOffset)) then
                nextIdx = (i % #LEVEL_PRESETS) + 1
                break
            end
        end
        local chosen = LEVEL_PRESETS[nextIdx]
        settings.recMinLevelOffset = chosen.min
        settings.recMaxLevelOffset = chosen.max
        settings.recIgnoreLevelFilter = chosen.ignore and true or false
        Collector.ScanRecommendations()
        UI.scrollOffset = 0
        UI.RenderList()
    end)
    levelRangeBtn:SetPoint("RIGHT", zoneFilterBtn, "LEFT", -6, 0)
    f.levelRangeBtn = levelRangeBtn

    local ahScanBtn = CreateStyledButton(toolbar, 114, 22, "Skanna AH", function()
        if ns.Gear and ns.Gear.StartAHScan then
            ns.Gear.StartAHScan()
        end
    end)
    ahScanBtn:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
    ahScanBtn:Hide()
    f.ahScanBtn = ahScanBtn

    local profAhBtn = CreateStyledButton(toolbar, 126, 22, "Kolla Säljpriser", function()
        if ns.Professions and ns.Professions.StartAHSellScan then
            ns.Professions.StartAHSellScan()
        end
    end)
    profAhBtn:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
    profAhBtn:Hide()
    f.profAhBtn = profAhBtn

    local shareDungBtn = CreateStyledButton(toolbar, 124, 22, "Dela med grupp", function()
        ShareActiveDungeonQuests()
    end)
    shareDungBtn:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
    shareDungBtn:Hide()
    f.shareDungBtn = shareDungBtn

    local combatHudBtn = CreateStyledButton(toolbar, 108, 22, "Pally HUD: PÅ", function()
        if ns.Combat and ns.Combat.Toggle then
            ns.Combat.Toggle()
            UI.UpdateHeaderAndControls()
        end
    end)
    combatHudBtn:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
    combatHudBtn:Hide()
    f.combatHudBtn = combatHudBtn

    local saveSetBtn = CreateStyledButton(toolbar, 96, 22, "Spara Set", function()
        local rKey = (ns.Combat and ns.Combat.GetRole and ns.Combat.GetRole()) or "RET"
        if ns.Gear and ns.Gear.SaveEquipmentSet then
            ns.Gear.SaveEquipmentSet(rKey)
            UI.RenderList()
        end
    end)
    saveSetBtn:SetPoint("RIGHT", combatHudBtn, "LEFT", -6, 0)
    saveSetBtn:Hide()
    f.saveSetBtn = saveSetBtn

    local pallyRoleBtn = CreateStyledButton(toolbar, 104, 22, "Roll: RET", function()
        if ns.Combat and ns.Combat.CycleRole then
            ns.Combat.CycleRole()
            UI.RenderList()
        end
    end)
    pallyRoleBtn:SetPoint("RIGHT", saveSetBtn, "LEFT", -6, 0)
    pallyRoleBtn:Hide()
    f.pallyRoleBtn = pallyRoleBtn

    local colHeader = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    colHeader:SetPoint("TOPLEFT", 14, -135)
    colHeader:SetPoint("TOPRIGHT", -14, -135)
    colHeader:SetHeight(22)
    SetFlatBackdrop(colHeader, { 0.14, 0.17, 0.23, 1.0 }, COLORS.border)

    local function MakeColText(x, width, justify)
        local fs = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(width)
        fs:SetJustifyH(justify or "LEFT")
        return fs
    end
    f.col1 = MakeColText(8, 54, "LEFT")
    f.col2 = MakeColText(66, 265, "LEFT")
    f.col3 = MakeColText(335, 130, "LEFT")
    f.col4 = MakeColText(469, 76, "RIGHT")
    f.col5 = MakeColText(549, 82, "CENTER")
    f.col6 = MakeColText(635, 92, "RIGHT")

    local listBox = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    listBox:SetPoint("TOPLEFT", 14, -157)
    listBox:SetPoint("BOTTOMRIGHT", -14, 46)
    SetFlatBackdrop(listBox, COLORS.panel, COLORS.border)
    listBox:EnableMouseWheel(true)
    listBox:SetScript("OnMouseWheel", function(_, delta)
        local maxOffset = math.max(0, #UI.filteredRows - VISIBLE_ROWS)
        UI.scrollOffset = math.max(0, math.min(maxOffset, UI.scrollOffset - delta * 3))
        if f.slider then
            f.slider:SetValue(UI.scrollOffset)
        end
        UI.UpdateVisibleRows()
    end)
    f.listBox = listBox

    local emptyText = listBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyText:SetPoint("CENTER", 0, 10)
    emptyText:SetWidth(600)
    emptyText:SetJustifyH("CENTER")
    emptyText:Hide()
    f.emptyText = emptyText

    local slider = CreateFrame("Slider", nil, listBox, BACKDROP_TEMPLATE)
    slider:SetOrientation("VERTICAL")
    slider:SetWidth(14)
    slider:SetPoint("TOPRIGHT", -3, -4)
    slider:SetPoint("BOTTOMRIGHT", -3, 4)
    slider:SetMinMaxValues(0, 0)
    slider:SetValueStep(1)
    slider:SetValue(0)
    SetFlatBackdrop(slider, { 0.08, 0.09, 0.12, 1.0 }, COLORS.border)

    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(0.30, 0.78, 0.94, 0.85)
    thumb:SetSize(10, 32)
    slider:SetThumbTexture(thumb)

    slider:SetScript("OnValueChanged", function(_, value)
        local nextOffset = math.floor(value + 0.5)
        if nextOffset ~= UI.scrollOffset then
            UI.scrollOffset = nextOffset
            UI.UpdateVisibleRows()
        end
    end)
    f.slider = slider

    UI.rows = {}
    for i = 1, VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, listBox)
        row:SetHeight(ROW_HEIGHT)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetPoint("TOPLEFT", 2, -2 - (i - 1) * ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", -20, -2 - (i - 1) * ROW_HEIGHT)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        row.bg = bg
        row._baseColor = (i % 2 == 0) and COLORS.rowEven or COLORS.rowOdd
        bg:SetColorTexture(row._baseColor[1], row._baseColor[2], row._baseColor[3], row._baseColor[4])

        local function MakeCell(x, width, justify)
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", x, 0)
            fs:SetWidth(width)
            fs:SetJustifyH(justify or "LEFT")
            fs:SetWordWrap(false)
            return fs
        end

        row.c1 = MakeCell(6, 54, "LEFT")
        row.c2 = MakeCell(64, 265, "LEFT")
        row.c3 = MakeCell(333, 130, "LEFT")
        row.c4 = MakeCell(467, 76, "RIGHT")
        row.c5 = MakeCell(547, 82, "CENTER")
        row.c6 = MakeCell(633, 92, "RIGHT")

        row:SetScript("OnClick", function(self, button)
            local data = self.rowData
            if not data then return end
            local isShift = IsShiftKeyDown and IsShiftKeyDown() or false

            -- Högerklick på Flik 3 eller 4: dölj ej tagen quest som inte går att ta upp
            if button == "RightButton" and (UI.currentTab == 3 or UI.currentTab == 4) and not data.isActive and data.questID then
                if ns.charDB then
                    ns.charDB.hiddenQuests = ns.charDB.hiddenQuests or {}
                    ns.charDB.hiddenQuests[data.questID] = true
                end
                GameTooltip:Hide()
                ns.Print(string.format("Dold: |cffffffff%s|r (#%d). Skriv |cffffffff/fqxp unhide|r för att visa dolda quests igen.",
                    data.name or ("Quest #" .. data.questID), data.questID))
                Collector.ScanRecommendations()
                if Collector.BuildAutoRoute then Collector.BuildAutoRoute(6) end
                if ns.HUD and ns.HUD.Update then ns.HUD.Update() end
                Collector.WriteMCPSnapshot()
                UI.RenderList()
                return
            end

            if button ~= "LeftButton" then return end

            if UI.currentTab == 5 then
                if isShift then
                    ns.API.OpenQuestOnMap(0, data.zone or "Zon", data.mapID, data.x, data.y, false)
                else
                    ns.globalDB.settings.recFilterMode = "all"
                    UI.searchText = data.zone or ""
                    if UI.frame and UI.frame.searchBox then
                        UI.frame.searchBox:SetText(UI.searchText)
                    end
                    UI.SelectTab(4)
                end
                return
            end

            if UI.currentTab == 6 then
                if isShift then
                    if ns.Gear and ns.Gear.TriggerAHSearch then
                        ns.Gear.TriggerAHSearch(data)
                    end
                elseif data.hasReadyBagUpgrade and ns.Gear and ns.Gear.EquipBagUpgrade then
                    ns.Gear.EquipBagUpgrade(data)
                elseif data.bestUpgrade and data.bestUpgrade.mapID then
                    local u = data.bestUpgrade
                    ns.API.OpenQuestOnMap(u.questID or 0, u.questName or data.label, u.mapID, u.x, u.y, false)
                elseif ns.Gear and ns.Gear.TriggerAHSearch then
                    ns.Gear.TriggerAHSearch(data)
                end
                return
            end

            if UI.currentTab == 7 then
                ns.Print(string.format("|cff%s[%s]|r |cffffffff%s|r – %s",
                    data.actionColor or "ffffff", data.action or "", data.title or "", data.detail or ""))
                return
            end

            if UI.currentTab == 8 then
                local pq = data.pinQuest
                if pq and pq.mapID then
                    ns.API.OpenQuestOnMap(pq.questID, pq.title, pq.mapID, pq.x, pq.y, isShift)
                else
                    ns.Print(string.format("|cffff8844[%s]|r %d quests (%s XP) – %s",
                        data.dungeonName or "", data.totalCount or 0, ns.FormatNumber(data.totalXP or 0), data.verdict or ""))
                end
                return
            end

            if UI.currentTab == 9 then
                if data.rowType == "GEARSET" and data.roleKey then
                    if isShift then
                        if ns.Combat and ns.Combat.SetRole then ns.Combat.SetRole(data.roleKey, true) end
                        if ns.Gear and ns.Gear.SaveEquipmentSet then ns.Gear.SaveEquipmentSet(data.roleKey) end
                    else
                        local setInfo = ns.Gear and ns.Gear.GetEquipmentSetSummary and ns.Gear.GetEquipmentSetSummary(data.roleKey) or nil
                        if setInfo and setInfo.exists then
                            ns.Gear.EquipEquipmentSet(data.roleKey, true)
                        elseif ns.Combat and ns.Combat.SetRole then
                            ns.Combat.SetRole(data.roleKey, false)
                        end
                    end
                    UI.RenderList()
                elseif data.rowType == "PARTY" and data.memberName and ns.Combat and ns.Combat.CycleMemberBlessingOverride then
                    ns.Combat.CycleMemberBlessingOverride(data.memberName, data.assignedKey)
                    UI.RenderList()
                else
                    ns.Print(string.format("|cff%s[%s]|r |cffffffff%s|r – %s",
                        data.tagColor or "4cc9f0", data.tag or "", data.title or "", data.detail or ""))
                end
                return
            end

            local qTitle = data.title or data.name or ("Quest #" .. tostring(data.questID or 0))
            ns.API.OpenQuestOnMap(data.questID, qTitle, data.mapID, data.x, data.y, isShift)
        end)

        row:SetScript("OnEnter", function(self)
            self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], COLORS.rowHover[4])
            ShowRowTooltip(self)
        end)
        row:SetScript("OnLeave", function(self)
            local c = self._baseColor
            self.bg:SetColorTexture(c[1], c[2], c[3], c[4])
            GameTooltip:Hide()
        end)

        row:Hide()
        UI.rows[i] = row
    end

    local refreshBtn = CreateStyledButton(f, 84, 24, "Uppdatera", function()
        Collector.RefreshAll()
        UI.RenderList()
        ns.Print(string.format("Uppdaterad: %d gjorda quests, %d aktiva quests.", #Collector.completedList, #Collector.activeList))
    end)
    refreshBtn:SetPoint("BOTTOMLEFT", 14, 12)

    local exportJSONBtn = CreateStyledButton(f, 76, 24, "JSON", function()
        UI.ShowExport("json")
    end)
    exportJSONBtn:SetPoint("LEFT", refreshBtn, "RIGHT", 6, 0)

    local exportTextBtn = CreateStyledButton(f, 76, 24, "Text", function()
        UI.ShowExport("summary")
    end)
    exportTextBtn:SetPoint("LEFT", exportJSONBtn, "RIGHT", 6, 0)

    local hudBtn = CreateStyledButton(f, 78, 24, "HUD: PÅ", function()
        if ns.HUD and ns.HUD.Toggle then
            ns.HUD.Toggle()
            UI.UpdateHeaderAndControls()
        end
    end)
    hudBtn:SetPoint("LEFT", exportTextBtn, "RIGHT", 6, 0)
    f.hudBtn = hudBtn

    local soloBtn = CreateStyledButton(f, 118, 24, "Alla quests", function()
        local cur = Collector.GetSoloMode and Collector.GetSoloMode() or "all"
        local nxt = (cur == "all") and "no_dungeons" or ((cur == "no_dungeons") and "solo_only" or "all")
        ns.globalDB.settings.soloMode = nxt
        ns.globalDB.settings.hideDungeons = (nxt ~= "all")
        Collector.AnalyzeObjectiveOverlaps(API.GetPlayerWorldPos())
        Collector.BuildZoneSummaries()
        if Collector.BuildAutoRoute then Collector.BuildAutoRoute(6) end
        if ns.HUD and ns.HUD.Update then ns.HUD.Update() end
        UI.scrollOffset = 0
        UI.RenderList()
    end)
    soloBtn:SetPoint("LEFT", hudBtn, "RIGHT", 6, 0)
    f.soloBtn = soloBtn

    local statusText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("LEFT", soloBtn, "RIGHT", 10, 0)
    statusText:SetPoint("RIGHT", f, "BOTTOMRIGHT", -16, 24)
    statusText:SetJustifyH("RIGHT")
    statusText:SetWordWrap(false)
    f.statusText = statusText

    f:Hide()
    UI.frame = f
    return f
end

function UI.SelectTab(tabIndex)
    UI.currentTab = tabIndex or 1
    if ns.globalDB and ns.globalDB.settings then
        ns.globalDB.settings.lastTab = UI.currentTab
    end
    UI.scrollOffset = 0
    if not UI.frame then UI.BuildMainFrame() end

    for i, tab in ipairs(UI.frame.tabs) do
        tab._activeTab = (i == UI.currentTab)
        if tab._activeTab then
            SetFlatBackdrop(tab, COLORS.tabActive, COLORS.accent)
        else
            SetFlatBackdrop(tab, COLORS.tabIdle, COLORS.border)
        end
    end

    UI.RenderList()
end

function UI.UpdateHeaderAndControls()
    local f = UI.frame
    if not f then return end

    local sum = Collector.activeSummary
    local playerName = UnitName and UnitName("player") or ""
    f.charSummary:SetText(string.format(
        "%s (Lv %d) | XP: %s/%s | |cff44dd66Redo: +%s XP|r",
        playerName,
        sum.playerLevel or 1,
        ns.FormatNumber(sum.playerXP),
        ns.FormatNumber(sum.playerMaxXP),
        ns.FormatNumber(sum.readyXP)
    ))

    if f.dbBadge then
        if DB.IsAvailable() then
            SetFlatBackdrop(f.dbBadge, { 0.08, 0.22, 0.14, 0.95 }, { 0.25, 0.85, 0.45, 0.95 })
            f.dbBadge.label:SetText("|cff44dd66DB: " .. DB.GetBackendLabel() .. "|r")
        else
            SetFlatBackdrop(f.dbBadge, { 0.24, 0.16, 0.06, 0.95 }, { 0.95, 0.65, 0.20, 0.95 })
            f.dbBadge.label:SetText("|cffffbb44DB: Blizzard API|r")
        end
    end

    if f.coachText then
        local tipTxt, tipAct = Collector.GetCoachTip()
        f.coachText:SetText(tipTxt or "")
        UI._coachAction = tipAct
    end

    if f.hudBtn then
        local hudOn = ns.HUD and ns.HUD.frame and ns.HUD.frame:IsShown()
        f.hudBtn.label:SetText(hudOn and "|cff44dd66HUD: PÅ|r" or "|cffaaaaaaHUD: AV|r")
    end

    if f.soloBtn then
        local mode = Collector.GetSoloMode and Collector.GetSoloMode() or "all"
        if mode == "solo_only" then
            f.soloBtn.label:SetText("|cff4cc9f0Endast Solo|r")
        elseif mode == "no_dungeons" then
            f.soloBtn.label:SetText("|cffff8844Ej Dungeons|r")
        else
            f.soloBtn.label:SetText("|cff44dd66Alla quests|r")
        end
    end

    local settings = ns.globalDB.settings
    if f.ahScanBtn then f.ahScanBtn:Hide() end
    if f.profAhBtn then f.profAhBtn:Hide() end
    if f.shareDungBtn then f.shareDungBtn:Hide() end
    if f.combatHudBtn then f.combatHudBtn:Hide() end
    if f.saveSetBtn then f.saveSetBtn:Hide() end
    if f.pallyRoleBtn then f.pallyRoleBtn:Hide() end
    f.toolbarInfo:ClearAllPoints()
    f.toolbarInfo:SetPoint("LEFT", 10, 0)

    if UI.currentTab == 1 then
        f.searchBox:SetWidth(220)
        f.searchBox:Show()
        f.toolbarInfo:Hide()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Hide()
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(DONE_SORTS, settings.doneSortBy))

        f.col1:SetText("Quest ID")
        f.col2:SetText("Namn")
        f.col3:SetText("Zon")
        f.col4:SetText("Avstånd")
        f.col5:SetText("Level")
        f.col6:SetText("XP")

    elseif UI.currentTab == 2 then
        f.searchBox:SetWidth(190)
        f.searchBox:Show()
        f.toolbarInfo:ClearAllPoints()
        f.toolbarInfo:SetPoint("LEFT", f.searchBox, "RIGHT", 10, 0)
        f.toolbarInfo:SetPoint("RIGHT", f.sortBtn, "LEFT", -8, 0)
        f.toolbarInfo:Show()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Hide()
        local cap = sum.questCap or ns.QUEST_LOG_CAP or 40
        local actCount = sum.totalActive or 0
        local capCol = (actCount >= (cap - 2)) and "ff4444" or ((actCount >= (cap - 5)) and "ffd166" or "ffffff")
        local decayPart = ((sum.decayRiskCount or 0) > 0)
            and string.format(" | |cffffaa44Decay:%d|r", sum.decayRiskCount)
            or ""
        f.toolbarInfo:SetText(string.format(
            "Aktiva: |cff%s%d/%d|r | Logg: |cff4cc9f0%s|r (%.0f%%) | Redo (%d): |cff44dd66+%s|r%s",
            capCol, actCount, cap,
            ns.FormatNumber(sum.totalLogXP),
            sum.pctLogOfLevel or 0,
            sum.readyCount,
            ns.FormatNumber(sum.readyXP),
            decayPart
        ))
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(ACTIVE_SORTS, settings.activeSortBy))

        f.col1:SetText("Level")
        f.col2:SetText("Aktiv Quest")
        f.col3:SetText("NPC / Mål")
        f.col4:SetText("Avstånd")
        f.col5:SetText("Status")
        f.col6:SetText("XP")

    elseif UI.currentTab == 3 then
        f.searchBox:SetWidth(168)
        f.searchBox:Show()
        f.toolbarInfo:Hide()
        f.zoneFilterBtn:Show()
        if f.modeBtn then
            f.modeBtn:Show()
            f.modeBtn.label:SetText(FindOptionLabel(NEARBY_MODES, settings.nearbyMode or "unpicked"))
        end
        f.levelRangeBtn:Show()
        f.levelRangeBtn:ClearAllPoints()
        f.levelRangeBtn:SetPoint("RIGHT", f.modeBtn or f.zoneFilterBtn, "LEFT", -6, 0)

        local radLabel = "Denna zon"
        for _, r in ipairs(NEARBY_RADII) do
            if r.val == (settings.nearbyRadius or 0) then
                radLabel = r.label
                break
            end
        end
        f.zoneFilterBtn.label:SetText("Avst: " .. radLabel)

        local presetLabel = settings.recIgnoreLevelFilter and "|cffffd166ALLA levels|r"
            or string.format("Lv %d..+%d", settings.recMinLevelOffset or -5, settings.recMaxLevelOffset or 3)
        if not settings.recIgnoreLevelFilter then
            for _, p in ipairs(LEVEL_PRESETS) do
                if not p.ignore and p.min == settings.recMinLevelOffset and p.max == settings.recMaxLevelOffset then
                    presetLabel = p.label
                    break
                end
            end
        end
        f.levelRangeBtn.label:SetText(presetLabel)
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(NEARBY_SORTS, settings.nearbySortBy))

        f.col1:SetText("Level")
        f.col2:SetText("Quest i området")
        f.col3:SetText("Start-NPC / Zon")
        f.col4:SetText("Avstånd")
        f.col5:SetText("Kedja")
        f.col6:SetText("XP (Kedja)")

    elseif UI.currentTab == 4 then
        f.searchBox:SetWidth(220)
        f.searchBox:Show()
        f.toolbarInfo:Hide()
        f.zoneFilterBtn:Show()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Show()
        f.levelRangeBtn:ClearAllPoints()
        f.levelRangeBtn:SetPoint("RIGHT", f.zoneFilterBtn, "LEFT", -6, 0)
        local fm = settings.recFilterMode or "chains"
        if fm == "new_chains" then
            f.zoneFilterBtn.label:SetText("Filter: Nya serier")
        elseif fm == "all" then
            f.zoneFilterBtn.label:SetText("Filter: Alla quests")
        else
            f.zoneFilterBtn.label:SetText("Filter: Bara serier")
        end

        local presetLabel = settings.recIgnoreLevelFilter and "|cffffd166ALLA levels|r"
            or string.format("Lv %d..+%d", settings.recMinLevelOffset or -5, settings.recMaxLevelOffset or 3)
        if not settings.recIgnoreLevelFilter then
            for _, p in ipairs(LEVEL_PRESETS) do
                if not p.ignore and p.min == settings.recMinLevelOffset and p.max == settings.recMaxLevelOffset then
                    presetLabel = p.label
                    break
                end
            end
        end
        f.levelRangeBtn.label:SetText(presetLabel)
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(REC_SORTS, settings.recSortBy))

        f.col1:SetText("Level")
        f.col2:SetText("Quest-serie / Quest")
        f.col3:SetText("NPC / Zon")
        f.col4:SetText("Avstånd")
        f.col5:SetText("Kedja")
        f.col6:SetText("Kedje-XP")

    elseif UI.currentTab == 5 then
        f.searchBox:SetWidth(220)
        f.searchBox:Show()
        f.toolbarInfo:Hide()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Show()
        f.levelRangeBtn:ClearAllPoints()
        f.levelRangeBtn:SetPoint("RIGHT", f.sortBtn, "LEFT", -6, 0)

        local presetLabel = settings.recIgnoreLevelFilter and "|cffffd166ALLA levels|r"
            or string.format("Lv %d..+%d", settings.recMinLevelOffset or -5, settings.recMaxLevelOffset or 3)
        if not settings.recIgnoreLevelFilter then
            for _, p in ipairs(LEVEL_PRESETS) do
                if not p.ignore and p.min == settings.recMinLevelOffset and p.max == settings.recMaxLevelOffset then
                    presetLabel = p.label
                    break
                end
            end
        end
        f.levelRangeBtn.label:SetText(presetLabel)
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(ZONE_SORTS, settings.zoneSortBy))

        f.col1:SetText("Rank")
        f.col2:SetText("Zon (klicka för att visa quests)")
        f.col3:SetText("Quests / Serier")
        f.col4:SetText("Avstånd")
        f.col5:SetText("Levels")
        f.col6:SetText("Total XP")

    elseif UI.currentTab == 6 then
        f.searchBox:Hide()
        f.toolbarInfo:SetPoint("RIGHT", f.ahScanBtn or f.sortBtn, "LEFT", -8, 0)
        f.toolbarInfo:Show()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Hide()
        local gs = (ns.Gear and ns.Gear.summary) or {}
        local moneyTxt = (ns.Gear and ns.Gear.FormatMoney) and ns.Gear.FormatMoney(gs.moneyCopper or 0) or "0g"
        local bagPart = ((gs.bagUpgradeCount or 0) > 0)
            and string.format("  |  |cff44dd66I bag: %d uppgr.!|r", gs.bagUpgradeCount)
            or ""
        f.toolbarInfo:SetText(string.format(
            "Snitt iLvl: |cffffffff%.1f|r  |  Svaga: |cffff6644%d|r%s  |  Guld: |cffffd166%s|r",
            gs.avgIlvl or 0, gs.weakCount or 0, bagPart, moneyTxt
        ))
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(GEAR_SORTS, settings.gearSortBy))
        if f.ahScanBtn then
            f.ahScanBtn:Show()
            local st = ns.Gear and ns.Gear.ahScan
            if st and st.active then
                f.ahScanBtn.label:SetText(string.format("|cffffd166Skannar %d/%d|r", math.min(st.index or 1, #(st.queue or {})), #(st.queue or {})))
            elseif ns.Gear and ns.Gear.IsAHOpen and ns.Gear.IsAHOpen() then
                f.ahScanBtn.label:SetText("|cff44dd66Skanna AH|r")
            else
                f.ahScanBtn.label:SetText("|cffaaaaaaSkanna AH|r")
            end
        end

        f.col1:SetText("Slot")
        f.col2:SetText("Nuvarande utrustning")
        f.col3:SetText("Solo-quest uppgr.")
        f.col4:SetText("iLvl")
        f.col5:SetText("AH-pris/tips")
        f.col6:SetText("Status")

    elseif UI.currentTab == 7 then
        f.searchBox:Hide()
        f.toolbarInfo:SetPoint("RIGHT", f.profAhBtn or f.sortBtn, "LEFT", -8, 0)
        f.toolbarInfo:Show()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Hide()
        local ps = (ns.Professions and ns.Professions.summary) or {}
        local bankTxt = ((ps.bankSyncedAt or 0) > 0 and date)
            and ("|cff44dd66Bank " .. date("%H:%M", ps.bankSyncedAt) .. "|r")
            or "|cffffd166Öppna banken!|r"
        local sellTotTxt = ""
        if (ps.totalSellCopper or 0) > 0 and ns.Gear and ns.Gear.FormatMoney then
            sellTotTxt = " (~" .. ns.Gear.FormatMoney(ps.totalSellCopper) .. ")"
        end
        local faTxt = ((ps.faRank or 0) > 0)
            and string.format(" | FA: |cff55ddaa%d/%d|r", ps.faRank, ps.faMax or 0)
            or ""
        f.toolbarInfo:SetText(string.format(
            "Min: |cffffffff%d/%d|r | Eng: |cff4cc9f0%d/%d|r%s | Mina: |cffffd166%d|r | Sälj: |cff44dd66%d%s|r | %s",
            ps.miningRank or 0, ps.miningMax or 0, ps.engRank or 0, ps.engMax or 0, faTxt,
            ps.gatherGoalCount or 0, ps.sellableCount or 0, sellTotTxt, bankTxt
        ))
        f.sortBtn.label:SetText(FindOptionLabel(PROF_FILTERS, settings.profFilter or "plan"))
        if f.profAhBtn then
            f.profAhBtn:Show()
            local pst = ns.Professions and ns.Professions.ahScan
            if pst and pst.active then
                f.profAhBtn.label:SetText(string.format("|cffffd166Kollar %d/%d|r", math.min(pst.index or 1, #(pst.queue or {})), #(pst.queue or {})))
            elseif ns.Gear and ns.Gear.IsAHOpen and ns.Gear.IsAHOpen() then
                f.profAhBtn.label:SetText("|cff44dd66Kolla Säljpriser|r")
            else
                f.profAhBtn.label:SetText("|cffaaaaaaKolla Säljpriser|r")
            end
        end

        f.col1:SetText("Typ")
        f.col2:SetText("Recept / Material att mina")
        f.col3:SetText("Vad saknas / Var")
        f.col4:SetText("")
        f.col5:SetText("Har / Mål")
        f.col6:SetText("Gör nu")

    elseif UI.currentTab == 8 then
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

    else
        f.searchBox:Hide()
        f.toolbarInfo:SetPoint("RIGHT", f.pallyRoleBtn or f.sortBtn, "LEFT", -8, 0)
        f.toolbarInfo:Show()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Hide()
        local rKey, rMeta = "RET", { label = "Retribution", short = "RET", color = "f48cba" }
        if ns.Combat and ns.Combat.GetRole then
            rKey, rMeta = ns.Combat.GetRole()
        end
        if f.combatHudBtn then
            f.combatHudBtn:Show()
            local cOn = ns.Combat and ns.Combat.frame and ns.Combat.frame:IsShown()
            f.combatHudBtn.label:SetText(cOn and "|cff44dd66Pally HUD: PÅ|r" or "|cffaaaaaaPally HUD: AV|r")
        end
        if f.saveSetBtn then
            f.saveSetBtn:Show()
            f.saveSetBtn.label:SetText("|cffffd166Spara " .. (rMeta.short or rKey) .. "-set|r")
        end
        if f.pallyRoleBtn then
            f.pallyRoleBtn:Show()
            f.pallyRoleBtn.label:SetText("|cff" .. (rMeta.color or "f48cba") .. "Roll: " .. (rMeta.short or rKey) .. "|r")
        end
        local al = (ns.Combat and ns.Combat.activeAlert) or { text = "Redo", color = "44dd66" }
        f.toolbarInfo:SetText(string.format("|cff%s%s|r", al.color or "44dd66", al.text or ""))
        f.sortBtn.label:SetText(FindOptionLabel(COMBAT_FILTERS, settings.combatFilter or "all"))

        f.col1:SetText("Roll/Typ")
        f.col2:SetText("Gear-Set / Grupp / Taktik")
        f.col3:SetText("Detaljer & Paladin-tips")
        f.col4:SetText("")
        f.col5:SetText("Status")
        f.col6:SetText("Åtgärd")
    end

    local autoFilt = Collector.GetAutoFilteredCount and Collector.GetAutoFilteredCount() or 0
    local filtPart = (autoFilt > 0) and string.format("  |  |cffffbb44Ej tillg. dolda:|r %d", autoFilt) or ""
    f.statusText:SetText(string.format(
        "|cffaaaaaaGjorda:|r %d  |  |cffaaaaaaAktiva:|r %d%s  |  |cff4cc9f0Klick = Pin/Länk|r",
        #Collector.completedList,
        #Collector.activeList,
        filtPart
    ))
end

function UI.RenderList()
    if not UI.frame then return end
    if not ns.globalDB then ns.InitSavedVariables() end

    if UI.currentTab == 1 then
        UI.filteredRows = PrepareDoneRows()
    elseif UI.currentTab == 2 then
        UI.filteredRows = PrepareActiveRows()
    elseif UI.currentTab == 3 then
        UI.filteredRows = PrepareNearbyRows()
    elseif UI.currentTab == 4 then
        UI.filteredRows = PrepareRecRows()
    elseif UI.currentTab == 5 then
        UI.filteredRows = PrepareZoneRows()
    elseif UI.currentTab == 6 then
        UI.filteredRows = PrepareGearRows()
    elseif UI.currentTab == 7 then
        UI.filteredRows = PrepareProfRows()
    elseif UI.currentTab == 8 then
        UI.filteredRows = PrepareDungeonRows()
    else
        UI.filteredRows = PrepareCombatRows()
    end

    UI.UpdateHeaderAndControls()

    local maxOffset = math.max(0, #UI.filteredRows - VISIBLE_ROWS)
    if UI.scrollOffset > maxOffset then
        UI.scrollOffset = maxOffset
    end

    UI.frame.slider:SetMinMaxValues(0, maxOffset)
    UI.frame.slider:SetValue(UI.scrollOffset)
    UI.frame.slider:SetShown(maxOffset > 0)

    UI.UpdateVisibleRows()
end

function UI.UpdateVisibleRows()
    local f = UI.frame
    if not f then return end

    local total = #UI.filteredRows
    if total == 0 then
        for i = 1, VISIBLE_ROWS do
            UI.rows[i]:Hide()
        end
        if UI.currentTab == 1 then
            f.emptyText:SetText("Inga gjorda quests hittades (eller matchar din sökning).")
        elseif UI.currentTab == 2 then
            f.emptyText:SetText("Du har inga aktiva quests i din quest log just nu.")
        elseif UI.currentTab == 3 then
            if DB.IsAvailable() then
                local mode = ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.nearbyMode or "unpicked"
                if mode == "overlap_active" then
                    f.emptyText:SetText("Inga ej tagna quests hittades som delar målområde (inom 500 yd) med dina nuvarande aktiva quests.\nTesta 'Läge: Ej tagna' eller 'Läge: Alla (+logg)' för att se alla quests runt dig!")
                else
                    f.emptyText:SetText("Inga quests hittades med nuvarande filter.\nTesta att öka 'Avst:' (t.ex. < 1 500 yd) eller ändra level-knappen till 'ALLA levels'!")
                end
            else
                f.emptyText:SetText("QuestieDB är inte laddad ännu.\nOm du nyss installerade QuestieDB: starta om WoW helt och kontrollera att QuestieDB är ibockad under AddOns.")
            end
        elseif UI.currentTab == 4 then
            if DB.IsAvailable() then
                f.emptyText:SetText("Inga quest-serier matchar filtret.\nTesta att klicka 'Filter: Bara serier' -> 'Alla quests' eller bredda level-intervallet.")
            else
                f.emptyText:SetText(
                    "QuestieDB är inte laddad ännu.\n\n" ..
                    "Starta om WoW helt om du nyss installerade |cffffffffQuestieDB|r och kolla att den är aktiverad under AddOns,\n" ..
                    "eller skriv |cffffffff/fqxp debug|r i chatten för felsökning."
                )
            end
        elseif UI.currentTab == 5 then
            f.emptyText:SetText("Inga zoner matchar din sökning eller level-intervall.\nTesta att rensa sökrutan eller bredda level-intervallet (Lv -8..+5).")
        elseif UI.currentTab == 6 then
            f.emptyText:SetText("Ingen utrustningsdata skannad ännu – klicka på 'Uppdatera' längst ner.")
        elseif UI.currentTab == 7 then
            f.emptyText:SetText("Inga yrkesrader matchar valt filter.\nTesta 'Visa: Alla' eller synka banken/öppna yrkesfönstret.")
        elseif UI.currentTab == 8 then
            f.emptyText:SetText("Inga dungeons med tillgängliga quests hittades för din level just nu.")
        else
            f.emptyText:SetText("Inga rader matchar valt filter under Strid & Grupp.")
        end
        f.emptyText:Show()
        return
    end

    f.emptyText:Hide()

    for i = 1, VISIBLE_ROWS do
        local idx = UI.scrollOffset + i
        local data = UI.filteredRows[idx]
        local row = UI.rows[i]

        if data then
            row.rowData = data
            if UI.currentTab == 1 then
                row.c1:SetText("|cff88aacc#" .. tostring(data.questID) .. "|r")
                if data.hasName then
                    row.c2:SetText(data.name)
                    row.c2:SetTextColor(0.95, 0.95, 0.95)
                else
                    row.c2:SetText(data.name .. " |cff777777(laddar...)|r")
                    row.c2:SetTextColor(0.65, 0.65, 0.65)
                    ns.QueueQuestTitleLoad(data.questID)
                end
                row.c3:SetText(data.zone ~= "" and data.zone or "|cff666666-|r")
                row.c4:SetText(ns.FormatDistance(data.distanceYards, data.otherContinent))
                row.c5:SetText(data.level > 0 and ("Lv " .. data.level) or "|cff666666-|r")
                row.c6:SetText(data.xpEarned > 0 and ("|cff44dd66" .. ns.FormatNumber(data.xpEarned) .. "|r") or "|cff666666-|r")

            elseif UI.currentTab == 2 then
                local r, g, b = ns.GetDifficultyColor(data.level)
                local plus = (data.isGroup or data.isElite) and "+" or ""
                row.c1:SetText(string.format("|cff%02x%02x%02xLv %d%s|r", r * 255, g * 255, b * 255, data.level or 0, plus))
                local prefixTag = ""
                if data.isDungeon then
                    local dShort = (data.dungeonName and ns.ShortDungeonName) and ns.ShortDungeonName(data.dungeonName) or nil
                    prefixTag = dShort and ("|cffff8844[" .. dShort .. "]|r ") or "|cffff8844[Dung.]|r "
                elseif data.isGroup or data.isElite then
                    prefixTag = "|cffff5555[Grupp]|r "
                end
                local decayTag = (data.willDecayOnDing and (data.decayXPLoss or 0) > 0)
                    and string.format(" |cffffaa44[-%d%% vid ding]|r", math.max(1, (data.decayCurPct or 100) - (data.decayNextPct or 80)))
                    or ""
                local dropTag = (data.safeToDrop and ((Collector.activeSummary and Collector.activeSummary.totalActive or 0) >= 33))
                    and " |cffccaa88[Släng?]|r"
                    or ""
                local clusterTag = (data.clusterSize and data.clusterSize >= 2)
                    and string.format(" |cffc77dff[%dq ihop]|r", data.clusterSize)
                    or ""
                local chainSuffix = (data.chainStepsLeft and data.chainStepsLeft > 1)
                    and string.format(" |cff4cc9f0[+%d steg]|r", data.chainStepsLeft - 1)
                    or ""
                row.c2:SetText(prefixTag .. (data.title or "") .. decayTag .. dropTag .. clusterTag .. chainSuffix)
                row.c2:SetTextColor(0.95, 0.95, 0.95)
                local npcCol = data.npcName or data.targetName
                local col3Txt = (npcCol and npcCol ~= "") and npcCol or (data.zone or "")
                row.c3:SetText(col3Txt)
                row.c4:SetText(ns.FormatDistance(data.distanceYards, data.otherContinent))
                if data.isComplete then
                    row.c5:SetText("|cff44dd66KLAR|r")
                elseif data.isFailed then
                    row.c5:SetText("|cffff4444MISSL.|r")
                else
                    row.c5:SetText("|cffeecc66" .. (data.progressText or "Pågår") .. "|r")
                end
                local xpPrefix = data.xpEstimated and "~" or ""
                row.c6:SetText("|cff44dd66" .. xpPrefix .. ns.FormatNumber(data.xp) .. " XP|r")

            elseif UI.currentTab == 3 then
                local r, g, b = ns.GetDifficultyColor(data.level)
                local plus = (data.isGroup or data.isElite) and "+" or ""
                row.c1:SetText(string.format("|cff%02x%02x%02xLv %d%s|r", r * 255, g * 255, b * 255, data.level or 0, plus))
                local tag = ""
                if data.tooHighRequiredLevel and data.requiredLevel then
                    tag = string.format("|cffff4444[Kräver Lv%d]|r ", data.requiredLevel)
                end
                if data.isComplete then
                    tag = tag .. "|cff44dd66[Klar!]|r "
                elseif data.isActive then
                    tag = tag .. "|cff4cc9f0[I loggen]|r "
                elseif data.overlapsActive then
                    tag = tag .. "|cff44dd66[Samma mål!]|r "
                elseif (ns.globalDB.settings.nearbyMode == "all_here") then
                    tag = tag .. "|cffffd166[Saknas]|r "
                end
                if data.isClassQuest then tag = tag .. GetClassBadge() end
                if data.isDungeon then
                    local dShort = (data.dungeonName and ns.ShortDungeonName) and ns.ShortDungeonName(data.dungeonName) or nil
                    tag = tag .. (dShort and ("|cffff8844[" .. dShort .. "]|r ") or "|cffff8844[Dung.]|r ")
                elseif data.isGroup or data.isElite then
                    tag = tag .. "|cffff5555[Grupp]|r "
                end
                if data.isBreadcrumb and not data.isActive then tag = tag .. "|cffbbbbbb[Hänvisning]|r " end
                if data.requiresSpeedJump then tag = tag .. "|cffff8844[Kräver hopp/mount!]|r " end
                if (not data.isActive) and (not data.overlapsActive) and data.hasPrereq then
                    tag = tag .. "|cffffd166[Hämta]|r "
                end
                row.c2:SetText(tag .. (data.name or ""))
                row.c2:SetTextColor(0.95, 0.95, 0.95)
                row.c3:SetText((data.npcName and data.npcName ~= "") and data.npcName or (data.zone or ""))
                row.c4:SetText(ns.FormatDistance(data.distanceYards, data.otherContinent))
                if data.chainLength and data.chainLength > 1 then
                    if data.chainStepIndex and data.chainStepIndex > 1 then
                        row.c5:SetText(string.format("|cff4cc9f0%d/%d steg|r", data.chainStepIndex, data.chainLength))
                    else
                        row.c5:SetText(string.format("|cff4cc9f0%d steg|r", data.chainLength))
                    end
                else
                    row.c5:SetText("|cff9999991 steg|r")
                end
                local xpPrefix = data.xpEstimated and "~" or ""
                row.c6:SetText("|cff44dd66" .. xpPrefix .. ns.FormatNumber(data.chainTotalXP) .. " XP|r")

            elseif UI.currentTab == 4 then
                local r, g, b = ns.GetDifficultyColor(data.level)
                local plus = (data.isGroup or data.isElite) and "+" or ""
                row.c1:SetText(string.format("|cff%02x%02x%02xLv %d%s|r", r * 255, g * 255, b * 255, data.level or 0, plus))
                local tag = ""
                if data.tooHighRequiredLevel and data.requiredLevel then
                    tag = string.format("|cffff4444[Kräver Lv%d]|r ", data.requiredLevel)
                end
                if data.isClassQuest then tag = tag .. GetClassBadge() end
                if data.isDungeon then
                    local dShort = (data.dungeonName and ns.ShortDungeonName) and ns.ShortDungeonName(data.dungeonName) or nil
                    tag = tag .. (dShort and ("|cffff8844[" .. dShort .. "]|r ") or "|cffff8844[Dung.]|r ")
                elseif data.isGroup or data.isElite then
                    tag = tag .. "|cffff5555[Grupp]|r "
                end
                if data.isComplete then
                    tag = tag .. "|cff44dd66[Klar!]|r "
                elseif data.isActive then
                    tag = tag .. "|cff4cc9f0[I loggen]|r "
                elseif data.hasPrereq then
                    tag = tag .. "|cffffd166[Hämta]|r "
                end
                if data.requiresSpeedJump then tag = tag .. "|cffff8844[Kräver hopp/mount!]|r " end
                row.c2:SetText(tag .. (data.name or ""))
                row.c2:SetTextColor(0.95, 0.95, 0.95)
                local recLocTxt = (data.npcName and data.npcName ~= "")
                    and (data.npcName .. ((data.zone and data.zone ~= "") and (" (" .. data.zone .. ")") or ""))
                    or (data.zone or "")
                row.c3:SetText(recLocTxt)
                row.c4:SetText(ns.FormatDistance(data.distanceYards, data.otherContinent))
                if data.chainLength and data.chainLength > 1 then
                    if data.chainStepIndex and data.chainStepIndex > 1 then
                        row.c5:SetText(string.format("|cff4cc9f0%d/%d steg|r", data.chainStepIndex, data.chainLength))
                    else
                        row.c5:SetText(string.format("|cff4cc9f0%d steg|r", data.chainLength))
                    end
                else
                    row.c5:SetText("|cff9999991 steg|r")
                end
                local xpPrefix = data.xpEstimated and "~" or ""
                row.c6:SetText("|cff44dd66" .. xpPrefix .. ns.FormatNumber(data.chainTotalXP) .. " XP|r")

            elseif UI.currentTab == 5 then
                local rankColor = (idx == 1) and "|cff44dd66" or ((idx <= 3) and "|cffffd166" or "|cff88aacc")
                row.c1:SetText(rankColor .. "#" .. tostring(idx) .. "|r")
                local zTag = ""
                if data.isCurrentZone then zTag = "|cff4cc9f0[Här]|r " end
                if data.classQuestCount and data.classQuestCount > 0 then zTag = zTag .. GetClassBadge() end
                row.c2:SetText(zTag .. (data.zone or ""))
                row.c2:SetTextColor(0.95, 0.95, 0.95)
                row.c3:SetText(string.format("%d q |cff4cc9f0(%d serier)|r", data.availableCount or 0, data.chainCount or 0))
                row.c4:SetText(ns.FormatDistance(data.distanceYards, data.otherContinent))
                row.c5:SetText(string.format("|cffffd166%.2f lvl|r", data.levelsWorth or 0))
                row.c6:SetText("|cff44dd66~" .. ns.FormatNumber(data.totalChainXP) .. " XP|r")

            elseif UI.currentTab == 6 then
                -- Tab 6: Utrustning, Quest-uppgraderingar & AH-tips
                row.c1:SetText("|cff88aacc" .. (data.label or "") .. "|r")
                if data.hasItem then
                    local qc = data.qualityColor or "ffffff"
                    local wTag = data.wrongArmor and "|cffff6644[Fel typ]|r " or ""
                    row.c2:SetText(wTag .. "|cff" .. qc .. (data.name or "") .. "|r")
                elseif data.notApplicable then
                    row.c2:SetText("|cff777777" .. (data.naReason or "-") .. "|r")
                else
                    row.c2:SetText("|cffff4444[TOM SLOT]|r")
                end
                row.c2:SetTextColor(0.95, 0.95, 0.95)

                local bBag = data.bestBagUpgrade
                local bu = data.bestSoloUpgrade or data.bestUpgrade
                if bBag and bBag.canEquipNow then
                    row.c3:SetText(string.format("|cff44dd66[I BAG! +%d]|r %s", bBag.ilvlGain or 0, bBag.name or ""))
                elseif bBag then
                    row.c3:SetText(string.format("|cffffd166[Bag Lv%d]|r %s", bBag.reqLvl or 0, bBag.name or ""))
                elseif bu then
                    if bu.isSolo then
                        local uTag = bu.isActive and "|cff4cc9f0*|r" or ""
                        local gStr = data.hasItem and ("+" .. tostring(bu.ilvlGain or 0)) or ("iLvl " .. tostring(bu.itemLevel or 0))
                        row.c3:SetText(string.format("%s|cff44dd66%s|r (%s)", uTag, bu.itemName or "", gStr))
                    else
                        row.c3:SetText(string.format("|cffff8844[Grp]|r %s (+%d)", bu.itemName or "", bu.ilvlGain or 0))
                    end
                elseif data.notApplicable then
                    row.c3:SetText("|cff666666-|r")
                elseif data.urgency >= 1 then
                    row.c3:SetText("|cffffd166Bara AH ->|r")
                else
                    row.c3:SetText("|cff666666-|r")
                end

                if data.hasItem then
                    row.c4:SetText(string.format("iLvl %d", data.ilvl or 0))
                else
                    row.c4:SetText("|cff666666-|r")
                end

                if data.bestAHDeal and data.bestAHDeal.buyoutCopper and data.bestAHDeal.buyoutCopper > 0 then
                    local pStr = (ns.Gear and ns.Gear.FormatMoney) and ns.Gear.FormatMoney(data.bestAHDeal.buyoutCopper) or "AH"
                    row.c5:SetText("|cff44dd66" .. pStr .. "|r")
                elseif data.urgency >= 1 and not data.notApplicable then
                    row.c5:SetText("|cffffd166" .. (data.ahShort or "AH") .. "|r")
                else
                    row.c5:SetText("|cff666666-|r")
                end

                if data.hasReadyBagUpgrade then
                    row.c6:SetText("|cff44dd66I BAG!|r")
                else
                    row.c6:SetText("|cff" .. (data.statusColor or "ffffff") .. (data.statusLabel or "") .. "|r")
                end

            elseif UI.currentTab == 7 then
                -- Tab 7: Yrken (Mining & Engineering, Bag + Bank)
                row.c1:SetText("|cff" .. (data.tagColor or "88aacc") .. (data.tag or "") .. "|r")
                row.c2:SetText(data.title or "")
                row.c2:SetTextColor(0.95, 0.95, 0.95)
                row.c3:SetText(data.detail or "")
                row.c4:SetText("")
                row.c5:SetText("|cffffffff" .. (data.countStr or "") .. "|r")
                row.c6:SetText("|cff" .. (data.actionColor or "ffffff") .. (data.action or "") .. "|r")

            elseif UI.currentTab == 8 then
                -- Tab 8: Dungeon-paket ("Är en runda värd det?")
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

            else
                -- Tab 9: Strid, Grupp, Blessings, Gear-Sets & Instans-taktik
                row.c1:SetText("|cff" .. (data.tagColor or "88aacc") .. (data.tag or "") .. "|r")
                row.c2:SetText(data.title or "")
                row.c2:SetTextColor(0.95, 0.95, 0.95)
                row.c3:SetText(data.detail or "")
                row.c4:SetText("")
                row.c5:SetText("|cffffffff" .. (data.countStr or "") .. "|r")
                row.c6:SetText("|cff" .. (data.actionColor or "ffffff") .. (data.action or "") .. "|r")
            end

            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

function UI.Toggle(tabIndex)
    local f = UI.BuildMainFrame()
    if tabIndex then
        Collector.RefreshAll()
        UI.SelectTab(tabIndex)
        f:Show()
        return
    end
    if f:IsShown() then
        f:Hide()
    else
        Collector.RefreshAll()
        local savedTab = (ns.globalDB and ns.globalDB.settings and tonumber(ns.globalDB.settings.lastTab)) or UI.currentTab or 1
        if savedTab < 1 or savedTab > 9 then savedTab = 1 end
        UI.SelectTab(savedTab)
        f:Show()
    end
end

-- ============================================================================
-- Draggable Minimap Button
-- ============================================================================

function UI.CreateMinimapButton()
    if UI.minimapBtn or not Minimap then return end

    local btn = CreateFrame("Button", "ForeverQuestXPMinimapButton", Minimap, BACKDROP_TEMPLATE)
    btn:SetSize(30, 30)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    SetFlatBackdrop(btn, { 0.10, 0.14, 0.22, 0.95 }, COLORS.accent)

    local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    txt:SetPoint("CENTER", 0, 0)
    txt:SetText("|cff4cc9f0XP|r")

    local function UpdatePosition(angleDeg)
        local rad = math.rad(angleDeg or 225)
        local radius = 80
        btn:ClearAllPoints()
        btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
    end

    UpdatePosition(ns.globalDB.settings.minimapAngle or 225)

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            local atan2Fn = math.atan2 or math.atan
            local angle = math.deg(atan2Fn((cy / scale) - my, (cx / scale) - mx))
            ns.globalDB.settings.minimapAngle = angle
            UpdatePosition(angle)
        end)
    end)

    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            UI.ShowExport("json")
        else
            UI.Toggle()
        end
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("|cff4cc9f0ForeverQuestXP|r")
        GameTooltip:AddLine("Vänsterklick: Öppna/stäng fönster", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Högerklick: Exportera JSON", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Dra: Flytta runt minimap", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    UI.minimapBtn = btn
end

-- ============================================================================
-- Slash Commands & Event Bootstrap
-- ============================================================================

SLASH_FOREVERQUESTXP1 = "/fqxp"
SLASH_FOREVERQUESTXP2 = "/foreverquestxp"

SlashCmdList["FOREVERQUESTXP"] = function(msg)
    local cmd = string.lower(string.match(msg or "", "^%s*(%S*)") or "")
    if cmd == "" then
        UI.Toggle()
    elseif cmd == "done" or cmd == "gjorda" then
        UI.Toggle(1)
    elseif cmd == "active" or cmd == "aktiva" or cmd == "xp" then
        UI.Toggle(2)
    elseif cmd == "here" or cmd == "har" or cmd == "nearby" then
        UI.Toggle(3)
    elseif cmd == "rec" or cmd == "serier" or cmd == "next" then
        UI.Toggle(4)
    elseif cmd == "zones" or cmd == "zoner" then
        UI.Toggle(5)
    elseif cmd == "gear" or cmd == "utrustning" or cmd == "ah" then
        UI.Toggle(6)
    elseif cmd == "prof" or cmd == "yrken" or cmd == "mining" or cmd == "eng" then
        UI.Toggle(7)
    elseif cmd == "dung" or cmd == "dungeons" or cmd == "dungeon" then
        UI.Toggle(8)
    elseif cmd == "strid" or cmd == "combat" or cmd == "pally" or cmd == "grupp" then
        UI.Toggle(9)
    elseif cmd == "pallyhud" or cmd == "combathud" then
        if ns.Combat and ns.Combat.Toggle then
            ns.Combat.Toggle()
            if UI.frame and UI.frame:IsShown() then UI.UpdateHeaderAndControls() end
        end
    elseif cmd == "ret" or cmd == "tank" or cmd == "heal" then
        local rKey = string.upper(cmd)
        if ns.Gear and ns.Gear.GetEquipmentSetSummary then
            local si = ns.Gear.GetEquipmentSetSummary(rKey)
            if si and si.exists then
                ns.Gear.EquipEquipmentSet(rKey, true)
            elseif ns.Combat and ns.Combat.SetRole then
                ns.Combat.SetRole(rKey, false)
            end
        elseif ns.Combat and ns.Combat.SetRole then
            ns.Combat.SetRole(rKey, false)
        end
    elseif cmd == "route" or cmd == "rutt" then
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.hudShowRoute = not (ns.globalDB.settings.hudShowRoute ~= false)
            if ns.HUD and ns.HUD.Update then ns.HUD.Update() end
            ns.Print("Auto-Rutt på HUD: " .. (ns.globalDB.settings.hudShowRoute and "|cff44dd66PÅ|r" or "|cffaaaaaaAV|r"))
        end
    elseif cmd == "loot" then
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.lootAlert = not (ns.globalDB.settings.lootAlert ~= false)
            ns.Print("BoE & Recept Loot-larm: " .. (ns.globalDB.settings.lootAlert and "|cff44dd66PÅ|r" or "|cffaaaaaaAV|r"))
        end
    elseif cmd == "hud" then
        if ns.HUD and ns.HUD.Toggle then
            ns.HUD.Toggle()
            if UI.frame and UI.frame:IsShown() then UI.UpdateHeaderAndControls() end
        end
    elseif cmd == "resetxp" then
        if ns.HUD and ns.HUD.ResetSession then
            ns.HUD.ResetSession()
            ns.Print("XP/timme-sessionen nollställd. Skriv |cffffffff/fqxp undo|r för att ångra.")
        end
    elseif cmd == "undo" or cmd == "angra" or cmd == "ångra" or cmd == "undoreset" then
        if ns.HUD and ns.HUD.UndoReset then
            ns.HUD.UndoReset()
        end
    elseif cmd == "unhide" then
        if ns.charDB then
            local manualCount, autoCount = 0, 0
            if type(ns.charDB.hiddenQuests) == "table" then
                for _ in pairs(ns.charDB.hiddenQuests) do manualCount = manualCount + 1 end
            end
            if type(ns.charDB.unavailableQuests) == "table" then
                for _ in pairs(ns.charDB.unavailableQuests) do autoCount = autoCount + 1 end
            end
            ns.charDB.hiddenQuests = {}
            ns.charDB.unavailableQuests = {}
            Collector.ScanRecommendations()
            Collector.WriteMCPSnapshot()
            if UI.frame and UI.frame:IsShown() then UI.RenderList() end
            if ns.HUD and ns.HUD.Update then ns.HUD.Update() end
            ns.Print(string.format("Återställde %d manuellt dolda och %d automatiskt dolda (ej erbjudna av NPC) quests.", manualCount, autoCount))
        end
    elseif cmd == "export" or cmd == "json" then
        UI.ShowExport("json")
    elseif cmd == "text" or cmd == "summary" then
        UI.ShowExport("summary")
    elseif cmd == "stats" then
        Collector.RefreshAll()
        local sum = Collector.activeSummary
        ns.Print(string.format(
            "Gjorda quests: %d | Aktiva: %d (Logg-XP: %s, Redo: +%s XP) | Databas: %s",
            #Collector.completedList,
            sum.totalActive,
            ns.FormatNumber(sum.totalLogXP),
            ns.FormatNumber(sum.readyXP),
            DB.GetBackendLabel()
        ))
    elseif cmd == "sync" then
        Collector.RefreshAll()
        ns.Print("MCP-snapshot uppdaterad i minnet! Kör |cffffffff/reload|r för att spara den till disk så MCP-servern ser den direkt.")
    elseif cmd == "why" then
        local qidStr = string.match(msg or "", "^%s*%S+%s+(%d+)")
        local qid = tonumber(qidStr)
        if not qid then
            ns.Print("Användning: /fqxp why <questID> (t.ex. /fqxp why 98230)")
        else
            local qd = DB.GetQuestData(qid)
            local qs = DB.GetQuestScalars(qid)
            if not qd then
                ns.Print("Hittade inte Quest #" .. qid .. " i QuestieDB.")
            else
                ns.Print(string.format("Quest #%d '%s' | Lv=%d MinLv=%d Zone=%d Flags=%d Special=%d",
                    qid, qd.name or "?", qd.questLevel or 0, qd.requiredLevel or 0, qd.zoneOrSort or 0,
                    qs and qs.questFlags or 0, qs and qs.specialFlags or 0))
                ns.Print(string.format("  Races=%s Classes=%s PreSingle=%s PreGroup=%s Breadcrumb=%d AvailUntil=%d AvailFrom=%d",
                    tostring(qd.requiredRaces), tostring(qd.requiredClasses),
                    qd.preQuestSingle and table.concat(qd.preQuestSingle, ",") or "-",
                    qd.preQuestGroup and table.concat(qd.preQuestGroup, ",") or "-",
                    qd.breadcrumbForQuestId or 0, qd.availableUntilCompleted or 0, qd.availableStartingWith or 0))
                ns.Print(string.format("  Skill=%s Spell=%d MinRep=%s MaxRep=%s",
                    qd.requiredSkill and (qd.requiredSkill[1] .. ":" .. (qd.requiredSkill[2] or 0)) or "-",
                    qd.requiredSpell or 0,
                    qd.requiredMinRep and (qd.requiredMinRep[1] .. ":" .. (qd.requiredMinRep[2] or 0)) or "-",
                    qd.requiredMaxRep and (qd.requiredMaxRep[1] .. ":" .. (qd.requiredMaxRep[2] or 0)) or "-"))
                local tagInf = API.GetQuestTagInfo and API.GetQuestTagInfo(qid) or nil
                local elInf = DB.GetQuestEliteInfo and DB.GetQuestEliteInfo(qid) or nil
                ns.Print(string.format("  HasObj=%s SrcItem=%d PureBreadcrumb=%s Tag=%s EliteTarget=%s",
                    tostring(qd.hasObjectives), qd.sourceItemId or 0,
                    tostring(Collector.IsPureBreadcrumbQuest and Collector.IsPureBreadcrumbQuest(qd) or false),
                    (tagInf and tagInf.tagName ~= "") and tagInf.tagName or "-",
                    (elInf and elInf.target) or "-"))
                if ns.charDB and ns.charDB.hiddenQuests and ns.charDB.hiddenQuests[qid] then
                    ns.Print("  |cffffbb44Status: Manuellt dold via högerklick (/fqxp unhide för att återställa).|r")
                elseif ns.charDB and ns.charDB.unavailableQuests and ns.charDB.unavailableQuests[qid] then
                    local u = ns.charDB.unavailableQuests[qid]
                    ns.Print(string.format("  |cffffbb44Status: Automatiskt dold (NPC %s erbjöd inte questen).|r", (type(u) == "table" and u.npcName) or "?"))
                elseif Collector.skippedBreadcrumbs and Collector.skippedBreadcrumbs[qid] then
                    local sb = Collector.skippedBreadcrumbs[qid]
                    ns.Print(string.format("  |cffffbb44Status: Auto-filtrerad passerad hänvisningsquest (mål-NPC %s redan påbörjad via #%d).|r",
                        sb.targetNpcName or "?", sb.engagedQuestID or 0))
                end
            end
        end
    elseif cmd == "debug" then
        DB.DetectBackend()
        Collector.RefreshAll()
        local hasGlobal = (type(LibQuestieDB) == "table")
        local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("QuestieDB"))
            or (IsAddOnLoaded and IsAddOnLoaded("QuestieDB")) or false
        local raceID = 0
        if UnitRace then
            local _, _, rid = UnitRace("player")
            if rid and not IsSecret(rid) then
                raceID = rid
            end
        end
        ns.Print(string.format("Debug v%s | QuestieDB laddad=%s | _G.LibQuestieDB=%s | Backend=%s | raceID=%s",
            ns.VERSION, tostring(loaded), tostring(hasGlobal), DB.GetBackendLabel(), tostring(raceID)))
        if Collector.lastRecStats then
            local st = Collector.lastRecStats
            ns.Print(string.format("Scan: total=%d | levelOk=%d | raceClassOk=%d | prereqOk=%d | serier=%d | nära=%d",
                st.total or 0, st.levelOk or 0, st.raceClassOk or 0, st.prereqOk or 0, st.chainsFound or 0, st.nearbyFound or 0))
        else
            ns.Print("Rekommendationer hittade (fallback): " .. tostring(#Collector.recommendations))
        end
    else
        ns.Print("Kommandon:")
        ns.Print("  /fqxp - Öppna/stäng fönstret")
        ns.Print("  /fqxp gjorda - Lista på gjorda quests")
        ns.Print("  /fqxp aktiva - Aktiva quests sorterade efter XP")
        ns.Print("  /fqxp har - Quests att plocka upp här / i närheten")
        ns.Print("  /fqxp serier - Bästa quest-serierna över hela Azeroth")
        ns.Print("  /fqxp zoner - Bästa zoner just nu rankade på XP")
        ns.Print("  /fqxp hud - Visa/göm Leveling HUD (XP/timme & Ding)")
        ns.Print("  /fqxp resetxp - Nollställ XP/timme-timern")
        ns.Print("  /fqxp export - Exportera all data som JSON (eller /fqxp text)")
        ns.Print("  /fqxp stats - Snabb sammanfattning i chatten")
        ns.Print("  /fqxp debug - Felsökning för QuestieDB & scan")
    end
end

local eventFrame = CreateFrame("Frame")
local pendingRefresh = false
local pendingBagScan = false
local pendingBagWriteSnap = false
local pendingQuestLogScan = false
local pendingCombatSync = false
local ScheduleRefresh

local function ScheduleCombatStateSync(syncSecure)
    if syncSecure and ns.Combat then
        ns.Combat._pendingSecureSync = true
    end
    if pendingCombatSync then return end
    pendingCombatSync = true
    local function DoCSync()
        pendingCombatSync = false
        if ns.Combat then
            pcall(ns.Combat.EvaluateGroupAndState)
            if ns.Combat._pendingSecureSync and not (InCombatLockdown and InCombatLockdown()) then
                ns.Combat.SyncSecureButtons()
            end
            pcall(ns.Combat.UpdateHUD)
        end
        if UI.frame and UI.frame:IsShown() and UI.currentTab == 9 then
            local nowT = (GetTime and GetTime()) or 0
            if nowT - (UI._lastCombatTabRender or 0) >= 1.0 then
                UI._lastCombatTabRender = nowT
                UI.RenderList()
            end
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, DoCSync)
    else
        DoCSync()
    end
end

local function ScheduleBagAndProfScan(writeSnap)
    if writeSnap then
        pendingBagWriteSnap = true
    end
    if pendingBagScan then return end
    pendingBagScan = true
    local function DoScan()
        pendingBagScan = false
        local doWrite = pendingBagWriteSnap
        pendingBagWriteSnap = false
        if ns.Gear and ns.Gear.Scan then
            ns.Gear.Scan()
        end
        if ns.Professions then
            if BankFrame and BankFrame:IsShown() and ns.Professions.SnapshotBank then
                ns.Professions.SnapshotBank(true)
            elseif ns.Professions.Scan then
                ns.Professions.Scan()
            end
        end
        if doWrite then
            Collector.WriteMCPSnapshot()
        end
        if UI.frame and UI.frame:IsShown() and (UI.currentTab == 6 or UI.currentTab == 7 or UI.currentTab == 9) then
            UI.RenderList()
        end
        if ns.Combat and ns.Combat.UpdateHUD then
            ns.Combat.UpdateHUD()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.35, DoScan)
    else
        DoScan()
    end
end

local function ScheduleQuestLogScan()
    if pendingQuestLogScan then return end
    pendingQuestLogScan = true
    local function DoQScan()
        pendingQuestLogScan = false
        Collector.ScanActive()
        if Collector.BuildAutoRoute then
            Collector.BuildAutoRoute(6)
        end
        if ns.HUD and ns.HUD.Update then
            ns.HUD.Update()
        end
        if UI.frame and UI.frame:IsShown() then
            ScheduleRefresh(0.4)
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.25, DoQScan)
    else
        DoQScan()
    end
end

ScheduleRefresh = function(delay)
    if pendingRefresh then return end
    pendingRefresh = true
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or 0.4, function()
            pendingRefresh = false
            Collector.RefreshAll()
            if UI.frame and UI.frame:IsShown() then
                UI.RenderList()
            end
            if ns.HUD and ns.HUD.Update then
                ns.HUD.Update()
            end
        end)
    else
        pendingRefresh = false
        Collector.RefreshAll()
        if UI.frame and UI.frame:IsShown() then
            UI.RenderList()
        end
        if ns.HUD and ns.HUD.Update then
            ns.HUD.Update()
        end
    end
end

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("QUEST_ACCEPTED")
eventFrame:RegisterEvent("QUEST_TURNED_IN")
eventFrame:RegisterEvent("PLAYER_XP_UPDATE")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("QUEST_DATA_LOAD_RESULT")
eventFrame:RegisterEvent("GOSSIP_SHOW")
eventFrame:RegisterEvent("GOSSIP_CLOSED")
eventFrame:RegisterEvent("QUEST_GREETING")
eventFrame:RegisterEvent("QUEST_DETAIL")
eventFrame:RegisterEvent("QUEST_FINISHED")
eventFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
eventFrame:RegisterEvent("BANKFRAME_OPENED")
eventFrame:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
eventFrame:RegisterEvent("SKILL_LINES_CHANGED")
pcall(function() eventFrame:RegisterEvent("TRADE_SKILL_SHOW") end)
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
eventFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
eventFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
eventFrame:RegisterEvent("CHAT_MSG_LOOT")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
eventFrame:RegisterEvent("UNIT_AURA")
pcall(function() eventFrame:RegisterEvent("UNIT_POWER_UPDATE") end)
pcall(function() eventFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED") end)
pcall(function() eventFrame:RegisterEvent("SPELLS_CHANGED") end)
pcall(function() eventFrame:RegisterEvent("TRAINER_SHOW") end)
pcall(function() eventFrame:RegisterEvent("AUCTION_ITEM_LIST_UPDATE") end)
pcall(function() eventFrame:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
eventFrame:RegisterEvent("PLAYER_LOGOUT")

eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        ns.InitSavedVariables()
        DB.DetectBackend()
        UI.CreateMinimapButton()
        if ns.HUD and ns.HUD.Init then
            ns.HUD.Init()
        end
        if ns.Combat and ns.Combat.Init then
            ns.Combat.Init()
        end
        ns.Print("Laddad v" .. ns.VERSION .. " (" .. DB.GetBackendLabel() .. "). Skriv |cffffffff/fqxp|r för att öppna.")

    elseif event == "PLAYER_ENTERING_WORLD" then
        DB.DetectBackend()
        if ns.HUD and ns.HUD.OnEnteringWorld then
            ns.HUD.OnEnteringWorld()
        end
        if ns.Combat then
            ns.Combat.ScanKnownSpells()
            ns.Combat.EvaluateGroupAndState()
            ns.Combat.SyncSecureButtons()
            ns.Combat.UpdateHUD()
        end
        ScheduleRefresh(1.2)

    elseif event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" or event == "CHAT_MSG_COMBAT_XP_GAIN" then
        if ns.HUD and ns.HUD.OnXPChanged then
            ns.HUD.OnXPChanged(event == "PLAYER_LEVEL_UP" and arg1 or nil)
        end
        if event == "PLAYER_LEVEL_UP" and ns.HUD and ns.HUD.OnLevelUp then
            ns.HUD.OnLevelUp(arg1)
        end
        if event ~= "CHAT_MSG_COMBAT_XP_GAIN" then
            ScheduleRefresh(0.4)
        end

    elseif event == "QUEST_ACCEPTED" then
        local qid = (type(arg2) == "number" and arg2 > 0) and arg2 or arg1
        Collector.RecordAccepted(qid)
        ScheduleRefresh(0.5)

    elseif event == "QUEST_TURNED_IN" then
        Collector.RecordTurnIn(arg1, arg2)
        if ns.HUD and ns.HUD.RecordQuestTurnInXP then
            ns.HUD.RecordQuestTurnInXP(arg2)
        end
        ScheduleRefresh(0.5)

    elseif event == "QUEST_DATA_LOAD_RESULT" then
        local questID, success = arg1, arg2
        if success and questID then
            local title = ns.API.GetTitleForQuestID(questID)
            if title then
                ns.CacheQuestInfo(questID, title, nil, nil, nil, "blizzard")
                for _, item in ipairs(Collector.completedList) do
                    if item.questID == questID then
                        item.name = title
                        item.hasName = true
                        break
                    end
                end
                if UI.frame and UI.frame:IsShown() and UI.currentTab == 1 then
                    UI.UpdateVisibleRows()
                end
            end
        end

    elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" or event == "QUEST_DETAIL" then
        if Collector.VerifyNpcDialog and Collector.VerifyNpcDialog(event) then
            if UI.frame and UI.frame:IsShown() then
                UI.RenderList()
            end
            if ns.HUD and ns.HUD.Update then
                ns.HUD.Update()
            end
        end

    elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" then
        if Collector._lastDialog then
            Collector._lastDialog.npcID = nil
            Collector._lastDialog.time = 0
        end

    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "BAG_UPDATE_DELAYED" then
        if event == "PLAYER_EQUIPMENT_CHANGED" and ns.Gear and ns.Gear.OnEquipmentChanged then
            ns.Gear.OnEquipmentChanged(arg1, arg2)
        end
        ScheduleBagAndProfScan(event == "PLAYER_EQUIPMENT_CHANGED")

    elseif event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
        if ns.Professions and ns.Professions.SnapshotBank then
            ns.Professions.SnapshotBank(event ~= "BANKFRAME_OPENED")
        end
        if UI.frame and UI.frame:IsShown() and UI.currentTab == 7 then
            UI.RenderList()
        end

    elseif event == "SKILL_LINES_CHANGED" or event == "TRADE_SKILL_SHOW" then
        if ns.Professions then
            if BankFrame and BankFrame:IsShown() and ns.Professions.SnapshotBank then
                ns.Professions.SnapshotBank(true)
            elseif ns.Professions.Scan then
                ns.Professions.Scan()
            end
        end
        if UI.frame and UI.frame:IsShown() and UI.currentTab == 7 then
            UI.RenderList()
        end

    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if ns.Gear and ns.Gear.OnItemInfoReceived and ns.Gear.OnItemInfoReceived(arg1, arg2) then
            if UI.frame and UI.frame:IsShown() and UI.currentTab == 6 then
                UI.UpdateVisibleRows()
            end
        end

    elseif event == "AUCTION_HOUSE_SHOW" then
        if ns.Gear then
            ns.Gear.isAHOpen = true
            if ns.Gear.Scan then ns.Gear.Scan() end
            local weak = ns.Gear.summary and ns.Gear.summary.weakCount or 0
            if weak > 0 then
                ns.Print(string.format(
                    "Auction House öppet! Du har |cffffd166%d svag(a) gear-slot(s)|r – öppna |cffffffff/fqxp gear|r och klicka |cff44dd66Skanna AH|r för billigaste uppgraderingarna just nu!",
                    weak
                ))
            end
        end
        if UI.frame and UI.frame:IsShown() and (UI.currentTab == 6 or UI.currentTab == 7) then
            UI.UpdateHeaderAndControls()
        end

    elseif event == "AUCTION_HOUSE_CLOSED" then
        if ns.Gear then
            ns.Gear.isAHOpen = false
        end
        if UI.frame and UI.frame:IsShown() and (UI.currentTab == 6 or UI.currentTab == 7) then
            UI.UpdateHeaderAndControls()
        end

    elseif event == "AUCTION_ITEM_LIST_UPDATE" or event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        if ns.Professions and ns.Professions.ahScan and ns.Professions.ahScan.active and ns.Professions.OnAHSellResultsUpdate then
            ns.Professions.OnAHSellResultsUpdate(event)
        elseif ns.Gear and ns.Gear.OnAHResultsUpdate then
            ns.Gear.OnAHResultsUpdate(event)
        end

    elseif event == "CHAT_MSG_LOOT" then
        if arg1 and not (issecretvalue and issecretvalue(arg1)) and ns.Gear and ns.Gear.HandleLootMessage then
            ns.Gear.HandleLootMessage(arg1)
        end

    elseif event == "TRAINER_SHOW" then
        if ns.HUD and ns.HUD.OnTrainerOpened then
            ns.HUD.OnTrainerOpened()
        end

    elseif event == "GROUP_ROSTER_UPDATE" or event == "SPELLS_CHANGED" then
        if event == "SPELLS_CHANGED" and ns.Combat and ns.Combat.ScanKnownSpells then
            ns.Combat.ScanKnownSpells()
        end
        ScheduleCombatStateSync(true)

    elseif event == "UNIT_AURA" then
        if arg1 and not (issecretvalue and issecretvalue(arg1)) and (arg1 == "player" or (type(arg1) == "string" and string.find(arg1, "^party%d$"))) then
            ScheduleCombatStateSync(false)
        end

    elseif event == "PLAYER_TARGET_CHANGED" then
        ScheduleCombatStateSync(false)

    elseif event == "UNIT_POWER_UPDATE" then
        if ns.Combat and ns.Combat.OnUnitPowerUpdate then
            pcall(ns.Combat.OnUnitPowerUpdate, arg1, arg2)
        end

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if ns.Combat and ns.Combat.OnSpellCastSucceeded then
            pcall(ns.Combat.OnSpellCastSucceeded, arg1, arg2, arg3)
        end

    elseif event == "PLAYER_REGEN_DISABLED" then
        if UI.frame then
            pcall(UI.frame.EnableKeyboard, UI.frame, false)
        end
        if ns.Combat and ns.Combat.OnRegenDisabled then
            ns.Combat.OnRegenDisabled()
        end
        ScheduleCombatStateSync(false)

    elseif event == "PLAYER_REGEN_ENABLED" then
        if UI.frame and UI.frame:IsShown() then
            SyncEscapeKeyCapture(UI.frame)
        end
        if ns.Combat and ns.Combat.OnRegenEnabled then
            ns.Combat.OnRegenEnabled()
        end

    elseif event == "PLAYER_LOGOUT" then
        Collector.WriteMCPSnapshot()

    elseif event == "QUEST_LOG_UPDATE" then
        ScheduleQuestLogScan()

    elseif event == "ZONE_CHANGED_NEW_AREA" then
        if ns.HUD and ns.HUD.OnCityEntered then
            local zn = GetRealZoneText and GetRealZoneText() or ""
            ns.HUD.OnCityEntered(zn)
        end
        ScheduleRefresh(0.6)
    end
end)
