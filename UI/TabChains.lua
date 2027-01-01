local _, ns = ...

local Collector = ns.Collector
local DB = ns.DB
local UI = ns.UI

local CompareByDistance = UI.CompareByDistance
local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel
local GetClassBadge = UI.GetClassBadge

-- ============================================================================
-- Flik 4: Quest-serier över Azeroth
-- ============================================================================

local REC_SORTS = {
    { key = "chainXP",  label = "Kedje-XP" },
    { key = "distance", label = "Avstånd" },
    { key = "questXP",  label = "Enskild XP" },
    { key = "level",    label = "Level" },
}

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

UI.RegisterTab({
    id = 4,
    key = "chains",
    label = "4. Serier",
    sortOptions = REC_SORTS,
    prepareRows = PrepareRecRows,

    onSortClick = function(settings)
        settings.recSortBy = NextOption(REC_SORTS, settings.recSortBy).key
    end,

    onZoneFilterClick = function(settings)
        local cur = settings.recFilterMode or "chains"
        if cur == "chains" then
            settings.recFilterMode = "new_chains"
        elseif cur == "new_chains" then
            settings.recFilterMode = "all"
        else
            settings.recFilterMode = "chains"
        end
    end,

    updateControls = function(f, settings)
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

        f.levelRangeBtn.label:SetText(UI.GetLevelPresetLabel(settings))
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(REC_SORTS, settings.recSortBy))

        f.col1:SetText("Level")
        f.col2:SetText("Quest-serie / Quest")
        f.col3:SetText("NPC / Zon")
        f.col4:SetText("Avstånd")
        f.col5:SetText("Kedja")
        f.col6:SetText("Kedje-XP")
    end,

    getEmptyText = function()
        if DB.IsAvailable() then
            return "Inga quest-serier matchar filtret.\nTesta att klicka 'Filter: Bara serier' -> 'Alla quests' eller bredda level-intervallet."
        end
        return "QuestieDB är inte laddad ännu.\n\n" ..
            "Starta om WoW helt om du nyss installerade |cffffffffQuestieDB|r och kolla att den är aktiverad under AddOns,\n" ..
            "eller skriv |cffffffff/fqxp debug|r i chatten för felsökning."
    end,

    renderRow = function(row, data)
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
    end,

    showTooltip = function(data)
        UI.ShowQuestRecommendationTooltip(data)
    end,

    onRowClick = function(data, button, isShift)
        if button == "RightButton" then
            UI.HandleHideQuestRightClick(data)
            return
        end
        if button ~= "LeftButton" then return end
        local qTitle = data.title or data.name or ("Quest #" .. tostring(data.questID or 0))
        ns.API.OpenQuestOnMap(data.questID, qTitle, data.mapID, data.x, data.y, isShift)
    end,
})
