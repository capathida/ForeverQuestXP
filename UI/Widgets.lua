local _, ns = ...

local Collector = ns.Collector
local UI = ns.UI

local issecretvalue = issecretvalue or function() return false end

UI.BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
UI.VISIBLE_ROWS = 15
UI.ROW_HEIGHT = 23

UI.COLORS = {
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

UI.LEVEL_PRESETS = {
    { min = -5,  max = 3,  ignore = false, label = "Lv -5..+3" },
    { min = -3,  max = 2,  ignore = false, label = "Lv -3..+2" },
    { min = -8,  max = 5,  ignore = false, label = "Lv -8..+5" },
    { min = -60, max = 5,  ignore = false, label = "Alla <= +5" },
    { min = -99, max = 99, ignore = true,  label = "ALLA levels" },
}

local COLORS = UI.COLORS

function UI.SetFlatBackdrop(frame, bgColor, borderColor)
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

function UI.CreateStyledButton(parent, width, height, text, onClick)
    local btn = CreateFrame("Button", nil, parent, UI.BACKDROP_TEMPLATE)
    btn:SetSize(width, height)
    UI.SetFlatBackdrop(btn, COLORS.btnBg, COLORS.border)

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("CENTER")
    label:SetText(text or "")
    btn.label = label

    btn:SetScript("OnEnter", function(self)
        if not self._activeTab then
            UI.SetFlatBackdrop(self, COLORS.btnHover, COLORS.accent)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if self._activeTab then
            UI.SetFlatBackdrop(self, COLORS.tabActive, COLORS.accent)
        else
            UI.SetFlatBackdrop(self, self._idleBg or COLORS.btnBg, COLORS.border)
        end
    end)
    if onClick then
        btn:SetScript("OnClick", onClick)
    end
    return btn
end

function UI.SyncEscapeKeyCapture(frame)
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

function UI.GetClassBadge()
    local className, classToken = "Klass", "PALADIN"
    if UnitClass then
        local name, token = UnitClass("player")
        if name and not issecretvalue(name) then className = name end
        if token and not issecretvalue(token) then classToken = token end
    end
    local hex = "f48cba"
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
        local c = RAID_CLASS_COLORS[classToken]
        hex = string.format("%02x%02x%02x", math.floor((c.r or 1) * 255), math.floor((c.g or 1) * 255), math.floor((c.b or 1) * 255))
    end
    return string.format("|cff%s[%s]|r ", hex, className)
end

function UI.DistanceSortRank(item)
    if item.distanceYards then
        return 1, item.distanceYards
    elseif item.otherContinent then
        return 2, 999999
    else
        return 3, 9999999
    end
end

function UI.CompareByDistance(a, b)
    local ra, da = UI.DistanceSortRank(a)
    local rb, db = UI.DistanceSortRank(b)
    if ra ~= rb then return ra < rb end
    if da ~= db then return da < db end
    return (a.questID or 0) < (b.questID or 0)
end

function UI.NextOption(list, currentKey)
    for i, item in ipairs(list) do
        if item.key == currentKey then
            return list[(i % #list) + 1]
        end
    end
    return list[1]
end

function UI.FindOptionLabel(list, currentKey)
    for _, item in ipairs(list) do
        if item.key == currentKey then
            return item.label
        end
    end
    return list[1].label
end

function UI.GetLevelPresetLabel(settings)
    local presetLabel = settings.recIgnoreLevelFilter and "|cffffd166ALLA levels|r"
        or string.format("Lv %d..+%d", settings.recMinLevelOffset or -5, settings.recMaxLevelOffset or 3)
    if not settings.recIgnoreLevelFilter then
        for _, p in ipairs(UI.LEVEL_PRESETS) do
            if not p.ignore and p.min == settings.recMinLevelOffset and p.max == settings.recMaxLevelOffset then
                presetLabel = p.label
                break
            end
        end
    end
    return presetLabel
end

-- Delad tooltip-fot för quest-flikar (koordinater, avstånd & klick-tips)
function UI.AddQuestTooltipFooter(data, opts)
    opts = opts or {}
    if data.hasExactCoords and data.x and data.y then
        local px = (data.x > 1) and data.x or (data.x * 100)
        local py = (data.y > 1) and data.y or (data.y * 100)
        GameTooltip:AddDoubleLine("Koordinater:", string.format("%.1f, %.1f", px, py), 0.8, 0.8, 0.8, 0.30, 0.78, 0.94)
    end
    if data.distanceYards or data.otherContinent then
        GameTooltip:AddDoubleLine("Avstånd:", ns.FormatDistance(data.distanceYards, data.otherContinent), 0.8, 0.8, 0.8, 1, 1, 1)
    end

    GameTooltip:AddLine(" ")
    if data.mapID or opts.alwaysAllowPin then
        GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Öppna kartan med nål", 0.85, 0.95, 1)
        GameTooltip:AddLine("|cff4cc9f0Shift + klick:|r Dela plats (kopiera /way & koordinater)", 0.85, 0.95, 1)
        if opts.allowHide and not data.isActive then
            GameTooltip:AddLine("|cffaaaaaaHögerklick:|r Dölj quest (om den ej går att ta upp)", 0.75, 0.75, 0.75)
        end
    else
        GameTooltip:AddLine("|cff888888Inga sparade koordinater för denna quest ännu.|r", 0.7, 0.7, 0.7)
        if opts.allowHide and not data.isActive then
            GameTooltip:AddLine("|cffaaaaaaHögerklick:|r Dölj quest", 0.75, 0.75, 0.75)
        end
    end
end

-- Delad tooltip för rekommendations- och kedjeflikarna (Flik 3 & 4)
function UI.ShowQuestRecommendationTooltip(data)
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

    UI.AddQuestTooltipFooter(data, { allowHide = true })
end

-- Högerklick på Flik 3 eller 4: dölj ej tagen quest som inte går att ta upp
function UI.HandleHideQuestRightClick(data)
    if not data or data.isActive or not data.questID then return false end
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
    return true
end
