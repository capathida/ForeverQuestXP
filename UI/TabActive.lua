local _, ns = ...

local Collector = ns.Collector
local UI = ns.UI

local CompareByDistance = UI.CompareByDistance
local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel

-- ============================================================================
-- Flik 2: Aktiva quests (XP, kluster, XP-decay & [Släng?]-rådgivare)
-- ============================================================================

local ACTIVE_SORTS = {
    { key = "xp",       label = "Högst XP" },
    { key = "cluster",  label = "Gör ihop" },
    { key = "distance", label = "Avstånd" },
    { key = "ready",    label = "Redo först" },
    { key = "zone",     label = "Zon" },
    { key = "level",    label = "Level" },
}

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

UI.RegisterTab({
    id = 2,
    key = "active",
    label = "2. Aktiva",
    sortOptions = ACTIVE_SORTS,
    prepareRows = PrepareActiveRows,

    onSortClick = function(settings)
        settings.activeSortBy = NextOption(ACTIVE_SORTS, settings.activeSortBy).key
    end,

    updateControls = function(f, settings, sum)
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
    end,

    getEmptyText = function()
        return "Du har inga aktiva quests i din quest log just nu."
    end,

    renderRow = function(row, data)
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
    end,

    showTooltip = function(data)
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

        UI.AddQuestTooltipFooter(data, { alwaysAllowPin = true })
    end,
})
