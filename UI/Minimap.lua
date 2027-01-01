local _, ns = ...

local UI = ns.UI
local COLORS = UI.COLORS
local SetFlatBackdrop = UI.SetFlatBackdrop

-- ============================================================================
-- Draggable Minimap Button
-- ============================================================================

function UI.CreateMinimapButton()
    if UI.minimapBtn or not Minimap then return end

    local btn = CreateFrame("Button", "ForeverQuestXPMinimapButton", Minimap, UI.BACKDROP_TEMPLATE)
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
