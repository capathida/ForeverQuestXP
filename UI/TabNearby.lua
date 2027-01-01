local _, ns = ...

local Collector = ns.Collector
local DB = ns.DB
local UI = ns.UI

local CompareByDistance = UI.CompareByDistance
local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel
local GetClassBadge = UI.GetClassBadge

-- ============================================================================
-- Flik 3: Ta upp (ej tagna quests i närheten / överlapp med aktiva)
-- ============================================================================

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

local function PrepareNearbyRows()
    local settings = ns.globalDB.settings
    local query = string.lower(UI.searchText or "")
    local radius = settings.nearbyRadius or 0
    local mode = settings.nearbyMode or "unpicked"
    local out = {}

    for _, item in ipairs(Collector.recommendations) do
        local passDungeon = not Collector.IsHiddenBySoloMode(item)
        local passMode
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

UI.RegisterTab({
    id = 3,
    key = "nearby",
    label = "3. Ta upp",
    sortOptions = NEARBY_SORTS,
    prepareRows = PrepareNearbyRows,

    onSortClick = function(settings)
        settings.nearbySortBy = NextOption(NEARBY_SORTS, settings.nearbySortBy).key
    end,

    onZoneFilterClick = function(settings)
        local curR = settings.nearbyRadius or 0
        local nextIdx = 1
        for i, r in ipairs(NEARBY_RADII) do
            if r.val == curR then
                nextIdx = (i % #NEARBY_RADII) + 1
                break
            end
        end
        settings.nearbyRadius = NEARBY_RADII[nextIdx].val
    end,

    onModeClick = function(settings)
        settings.nearbyMode = NextOption(NEARBY_MODES, settings.nearbyMode or "unpicked").key
    end,

    updateControls = function(f, settings)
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
        f.levelRangeBtn.label:SetText(UI.GetLevelPresetLabel(settings))
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(NEARBY_SORTS, settings.nearbySortBy))

        f.col1:SetText("Level")
        f.col2:SetText("Quest i området")
        f.col3:SetText("Start-NPC / Zon")
        f.col4:SetText("Avstånd")
        f.col5:SetText("Kedja")
        f.col6:SetText("XP (Kedja)")
    end,

    getEmptyText = function(settings)
        if DB.IsAvailable() then
            local mode = settings and settings.nearbyMode or "unpicked"
            if mode == "overlap_active" then
                return "Inga ej tagna quests hittades som delar målområde (inom 500 yd) med dina nuvarande aktiva quests.\nTesta 'Läge: Ej tagna' eller 'Läge: Alla (+logg)' för att se alla quests runt dig!"
            end
            return "Inga quests hittades med nuvarande filter.\nTesta att öka 'Avst:' (t.ex. < 1 500 yd) eller ändra level-knappen till 'ALLA levels'!"
        end
        return "QuestieDB är inte laddad ännu.\nOm du nyss installerade QuestieDB: starta om WoW helt och kontrollera att QuestieDB är ibockad under AddOns."
    end,

    renderRow = function(row, data)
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
