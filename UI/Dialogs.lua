local _, ns = ...

local Collector = ns.Collector
local UI = ns.UI
local COLORS = UI.COLORS
local SetFlatBackdrop = UI.SetFlatBackdrop
local CreateStyledButton = UI.CreateStyledButton

-- ============================================================================
-- Export & Share Modals (Zero UISpecialFrames mutation -> Zero Taint)
-- ============================================================================

function UI.EnsureExportFrame()
    if UI.exportFrame then return UI.exportFrame end

    local f = CreateFrame("Frame", "ForeverQuestXPExportFrame", UIParent, UI.BACKDROP_TEMPLATE)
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

    local boxContainer = CreateFrame("Frame", nil, f, UI.BACKDROP_TEMPLATE)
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
        local sf = CreateFrame("Frame", "ForeverQuestXPShareFrame", UIParent, UI.BACKDROP_TEMPLATE)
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

        local eb = CreateFrame("EditBox", nil, sf, UI.BACKDROP_TEMPLATE)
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
