local _, ns = ...

local API = ns.API
local Collector = ns.Collector
local DB = ns.DB
local UI = ns.UI

local issecretvalue = issecretvalue or function() return false end

local COLORS = UI.COLORS
local VISIBLE_ROWS = UI.VISIBLE_ROWS
local ROW_HEIGHT = UI.ROW_HEIGHT
local SetFlatBackdrop = UI.SetFlatBackdrop
local CreateStyledButton = UI.CreateStyledButton
local SyncEscapeKeyCapture = UI.SyncEscapeKeyCapture
local LEVEL_PRESETS = UI.LEVEL_PRESETS

-- ============================================================================
-- UI State & Tab Registry
-- ============================================================================

UI.currentTab = 1
UI.searchText = ""
UI.scrollOffset = 0
UI.filteredRows = {}
UI.rows = {}
UI.tabs = UI.tabs or {}

local DEFAULT_TAB_LABELS = {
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

function UI.RegisterTab(tabDef)
    if type(tabDef) ~= "table" or type(tabDef.id) ~= "number" then return end
    UI.tabs[tabDef.id] = tabDef
end

function UI.GetTab(tabId)
    return UI.tabs[tabId or UI.currentTab]
end

local function ShowRowTooltip(rowBtn)
    local data = rowBtn.rowData
    if not data then return end
    local tab = UI.GetTab()
    if not tab or not tab.showTooltip then return end

    GameTooltip:SetOwner(rowBtn, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    tab.showTooltip(data)
    GameTooltip:Show()
end

-- ============================================================================
-- Main Frame Creation & Rendering
-- ============================================================================

function UI.BuildMainFrame()
    if UI.frame then return UI.frame end

    local f = CreateFrame("Frame", "ForeverQuestXPFrame", UIParent, UI.BACKDROP_TEMPLATE)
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

    local dbBadge = CreateFrame("Frame", nil, f, UI.BACKDROP_TEMPLATE)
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

    f.tabs = {}
    for i = 1, 9 do
        local tabDef = UI.tabs[i]
        local label = (tabDef and tabDef.label) or DEFAULT_TAB_LABELS[i]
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
    local coachBar = CreateFrame("Button", nil, f, UI.BACKDROP_TEMPLATE)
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

    local toolbar = CreateFrame("Frame", nil, f, UI.BACKDROP_TEMPLATE)
    toolbar:SetPoint("TOPLEFT", 14, -97)
    toolbar:SetPoint("TOPRIGHT", -14, -97)
    toolbar:SetHeight(34)
    SetFlatBackdrop(toolbar, COLORS.panel, COLORS.border)
    f.toolbar = toolbar

    local searchBox = CreateFrame("EditBox", nil, toolbar, UI.BACKDROP_TEMPLATE)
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
        local tab = UI.GetTab()
        if tab and tab.onSortClick then
            tab.onSortClick(settings)
        end
        UI.scrollOffset = 0
        UI.RenderList()
    end)
    sortBtn:SetPoint("RIGHT", -8, 0)
    f.sortBtn = sortBtn

    local zoneFilterBtn = CreateStyledButton(toolbar, 118, 22, "Denna zon", function()
        local settings = ns.globalDB.settings
        local tab = UI.GetTab()
        if tab and tab.onZoneFilterClick then
            tab.onZoneFilterClick(settings)
        end
        UI.scrollOffset = 0
        UI.RenderList()
    end)
    zoneFilterBtn:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
    f.zoneFilterBtn = zoneFilterBtn

    local modeBtn = CreateStyledButton(toolbar, 132, 22, "Läge: Ej tagna", function()
        local settings = ns.globalDB.settings
        local tab = UI.GetTab()
        if tab and tab.onModeClick then
            tab.onModeClick(settings)
        end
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
        if UI.ShareActiveDungeonQuests then
            UI.ShareActiveDungeonQuests()
        end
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

    local colHeader = CreateFrame("Frame", nil, f, UI.BACKDROP_TEMPLATE)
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

    local listBox = CreateFrame("Frame", nil, f, UI.BACKDROP_TEMPLATE)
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

    local slider = CreateFrame("Slider", nil, listBox, UI.BACKDROP_TEMPLATE)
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
            local tab = UI.GetTab()
            if tab and tab.onRowClick then
                tab.onRowClick(data, button, isShift)
                return
            end
            if button ~= "LeftButton" then return end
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
    local rawName = UnitName and UnitName("player") or nil
    local playerName = (rawName and not issecretvalue(rawName)) and rawName or ""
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

    local tab = UI.GetTab()
    if tab and tab.updateControls then
        tab.updateControls(f, settings, sum)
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

    local tab = UI.GetTab()
    if tab and tab.prepareRows then
        UI.filteredRows = tab.prepareRows() or {}
    else
        UI.filteredRows = {}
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

    local tab = UI.GetTab()
    local total = #UI.filteredRows
    if total == 0 then
        for i = 1, VISIBLE_ROWS do
            UI.rows[i]:Hide()
        end
        local settings = ns.globalDB and ns.globalDB.settings or {}
        local msg = (tab and tab.getEmptyText and tab.getEmptyText(settings)) or ""
        f.emptyText:SetText(msg)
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
            if tab and tab.renderRow then
                tab.renderRow(row, data, idx)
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
