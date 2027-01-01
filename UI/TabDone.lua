local _, ns = ...

local Collector = ns.Collector
local UI = ns.UI

local CompareByDistance = UI.CompareByDistance
local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel

-- ============================================================================
-- Flik 1: Gjorda quests
-- ============================================================================

local DONE_SORTS = {
    { key = "recent",   label = "Senast gjord" },
    { key = "id_desc",  label = "ID (högst)" },
    { key = "id_asc",   label = "ID (lägst)" },
    { key = "name",     label = "Namn (A-Ö)" },
    { key = "distance", label = "Avstånd" },
}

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

UI.RegisterTab({
    id = 1,
    key = "done",
    label = "1. Gjorda",
    sortOptions = DONE_SORTS,
    prepareRows = PrepareDoneRows,

    onSortClick = function(settings)
        settings.doneSortBy = NextOption(DONE_SORTS, settings.doneSortBy).key
    end,

    updateControls = function(f, settings)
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
    end,

    getEmptyText = function()
        return "Inga gjorda quests hittades (eller matchar din sökning)."
    end,

    renderRow = function(row, data)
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
    end,

    showTooltip = function(data)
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
        UI.AddQuestTooltipFooter(data)
    end,
})
