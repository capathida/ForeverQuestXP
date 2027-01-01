local _, ns = ...

local UI = ns.UI

local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel

-- ============================================================================
-- Flik 9: Strid & Grupp (Paladin-spelbok, Gear-Sets, Blessings & Instans-taktik)
-- ============================================================================

local COMBAT_FILTERS = {
    { key = "all",      label = "Visa: Allt" },
    { key = "sets",     label = "Visa: Sets & Grupp" },
    { key = "guide",    label = "Visa: Roll-guide" },
    { key = "dungeons", label = "Visa: Instans-taktik" },
}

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

UI.RegisterTab({
    id = 9,
    key = "combat",
    label = "9. Strid",
    sortOptions = COMBAT_FILTERS,
    prepareRows = PrepareCombatRows,

    onSortClick = function(settings)
        settings.combatFilter = NextOption(COMBAT_FILTERS, settings.combatFilter or "all").key
    end,

    updateControls = function(f, settings)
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
    end,

    getEmptyText = function()
        return "Inga rader matchar valt filter under Strid & Grupp."
    end,

    renderRow = function(row, data)
        row.c1:SetText("|cff" .. (data.tagColor or "88aacc") .. (data.tag or "") .. "|r")
        row.c2:SetText(data.title or "")
        row.c2:SetTextColor(0.95, 0.95, 0.95)
        row.c3:SetText(data.detail or "")
        row.c4:SetText("")
        row.c5:SetText("|cffffffff" .. (data.countStr or "") .. "|r")
        row.c6:SetText("|cff" .. (data.actionColor or "ffffff") .. (data.action or "") .. "|r")
    end,

    showTooltip = function(data)
        GameTooltip:AddLine(string.format("|cff%s[%s]|r %s", data.tagColor or "4cc9f0", data.tag or "", data.title or ""), 0.95, 0.95, 0.95, true)
        if data.detail and data.detail ~= "" then
            GameTooltip:AddLine(data.detail, 0.9, 0.95, 0.88, true)
        end
        if data.tooltip and data.tooltip ~= "" then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(data.tooltip, 0.85, 0.92, 1.0, true)
        end
    end,

    onRowClick = function(data, button, isShift)
        if button ~= "LeftButton" then return end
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
    end,
})
