local _, ns = ...

local Collector = ns.Collector
local UI = ns.UI

local CompareByDistance = UI.CompareByDistance
local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel
local GetClassBadge = UI.GetClassBadge

-- ============================================================================
-- Flik 5: Bästa zoner (tillgänglig XP, antal serier & restid)
-- ============================================================================

local ZONE_SORTS = {
    { key = "totalXP",  label = "Total XP" },
    { key = "distance", label = "Avstånd" },
    { key = "count",    label = "Flest quests" },
    { key = "chains",   label = "Flest serier" },
}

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

UI.RegisterTab({
    id = 5,
    key = "zones",
    label = "5. Zoner",
    sortOptions = ZONE_SORTS,
    prepareRows = PrepareZoneRows,

    onSortClick = function(settings)
        settings.zoneSortBy = NextOption(ZONE_SORTS, settings.zoneSortBy).key
    end,

    updateControls = function(f, settings)
        f.searchBox:SetWidth(220)
        f.searchBox:Show()
        f.toolbarInfo:Hide()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Show()
        f.levelRangeBtn:ClearAllPoints()
        f.levelRangeBtn:SetPoint("RIGHT", f.sortBtn, "LEFT", -6, 0)

        f.levelRangeBtn.label:SetText(UI.GetLevelPresetLabel(settings))
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(ZONE_SORTS, settings.zoneSortBy))

        f.col1:SetText("Rank")
        f.col2:SetText("Zon (klicka för att visa quests)")
        f.col3:SetText("Quests / Serier")
        f.col4:SetText("Avstånd")
        f.col5:SetText("Levels")
        f.col6:SetText("Total XP")
    end,

    getEmptyText = function()
        return "Inga zoner matchar din sökning eller level-intervall.\nTesta att rensa sökrutan eller bredda level-intervallet (Lv -8..+5)."
    end,

    renderRow = function(row, data, idx)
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
    end,

    showTooltip = function(data)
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
    end,

    onRowClick = function(data, button, isShift)
        if button ~= "LeftButton" then return end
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
    end,
})
