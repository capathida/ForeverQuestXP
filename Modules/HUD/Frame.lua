local _, ns = ...

local Collector = ns.Collector
local API = ns.API
local HUD = ns.HUD

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

local EnsureSession = HUD._EnsureSession
local ComputeMetrics = HUD._ComputeMetrics
local FormatDuration = HUD._FormatDuration
local ComputeLiveStopDistance = HUD._ComputeLiveStopDistance
local GetActivePaladinMilestone = HUD._GetActivePaladinMilestone
local GetTrainerHint = HUD._GetTrainerHint
local GetTownCheckStrip = HUD._GetTownCheckStrip

-- ============================================================================
-- Leveling HUD Frame Construction, Live Rendering & Lifecycle
-- ============================================================================

function HUD.BuildFrame()
    if HUD.frame then return HUD.frame end

    local f = CreateFrame("Frame", "ForeverQuestXPHUD", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(324, 78)
    f:SetFrameStrata("LOW")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")

    local s = ns.globalDB and ns.globalDB.settings or {}
    f:SetPoint(s.hudPoint or "TOP", UIParent, s.hudPoint or "TOP", s.hudX or 0, s.hudY or -60)

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.06, 0.07, 0.10, 0.88)
        f:SetBackdropBorderColor(0.28, 0.36, 0.50, 0.90)
    end

    f:SetScript("OnDragStart", function(self)
        self._dragging = true
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self._dragging = false
        local point, _, _, x, y = self:GetPoint()
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.hudPoint = point or "TOP"
            ns.globalDB.settings.hudX = math.floor((x or 0) + 0.5)
            ns.globalDB.settings.hudY = math.floor((y or 0) + 0.5)
        end
    end)

    f:SetScript("OnMouseUp", function(self, button)
        if self._dragging then return end
        if button == "RightButton" then
            if IsShiftKeyDown and IsShiftKeyDown() then
                HUD.ResetSession()
                ns.Print("XP/timme-sessionen nollställd. (Råkade du? Skriv |cffffffff/fqxp undo|r för att ångra!)")
            else
                ns.Print("Håll in |cffffffffShift + högerklick|r på HUD:en (eller skriv |cffffffff/fqxp resetxp|r) för att nollställa sessionen.")
            end
        elseif button == "LeftButton" then
            local sum = Collector.activeSummary
            if sum and sum.readyXP and sum.playerXP and sum.playerMaxXP and (sum.playerXP + sum.readyXP) >= sum.playerMaxXP then
                ns.UI.Toggle(2)
            else
                ns.UI.Toggle()
            end
        end
    end)

    f:SetScript("OnEnter", function(self)
        local sess = EnsureSession(false)
        local m = ComputeMetrics(sess)
        local sum = Collector.activeSummary or {}
        local curXP = UnitXP and UnitXP("player") or (sum.playerXP or 0)
        local maxXP = UnitXPMax and UnitXPMax("player") or (sum.playerMaxXP or 1)
        if maxXP <= 0 then maxXP = 1 end
        local xpLeft = math.max(0, maxXP - curXP)
        local xpLeftAfterReady = math.max(0, xpLeft - (sum.readyXP or 0))

        local qPct = (m.totalXPH > 0) and math.floor((m.questXPH / m.totalXPH) * 100 + 0.5) or 0
        local mPct = (m.totalXPH > 0) and (100 - qPct) or 0

        local ttdTotal = (m.totalXPH > 0) and ("~" .. FormatDuration((xpLeft / m.totalXPH) * 3600)) or "--"
        local ttdAfterReady = (xpLeftAfterReady == 0) and "|cff44dd66DIREKT!|r"
            or ((m.totalXPH > 0) and ("~" .. FormatDuration((xpLeftAfterReady / m.totalXPH) * 3600)) or "--")
        local ttdMobOnly = (m.mobXPH > 0) and ("~" .. FormatDuration((xpLeft / m.mobXPH) * 3600)) or "--"

        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("|cff4cc9f0ForeverQuestXP - Stabiliserad XP-analys|r")
        GameTooltip:AddDoubleLine("Aktiv speltid (exkl. AFK):", FormatDuration(m.activeSessionSecs), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Tempo (Quests 60m-fönster | Monster 15m-fönster):", 0.30, 0.78, 0.94)
        GameTooltip:AddDoubleLine("  Totalt tempo:", ns.FormatNumber(m.totalXPH) .. " XP/h", 0.85, 0.85, 0.85, 1, 1, 1)
        GameTooltip:AddDoubleLine(
            string.format("  Quests (%d inlämnade):", m.questsTurnedIn),
            string.format("%s XP/h (%d%%) | %s XP", ns.FormatNumber(m.questXPH), qPct, ns.FormatNumber(m.questXP)),
            0.65, 0.95, 0.75, 0.3, 1, 0.5
        )
        local mobDetail = (m.mobKills > 0) and string.format("%d st, ~%d/mob", m.mobKills, m.avgPerMob) or "0 st"
        GameTooltip:AddDoubleLine(
            string.format("  Monster (%s):", mobDetail),
            string.format("%s XP/h (%d%%) | %s XP", ns.FormatNumber(m.mobXPH), mPct, ns.FormatNumber(m.mobXP)),
            1, 0.88, 0.55, 1, 0.82, 0.3
        )
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Beräknad tid till nästa level:", 0.30, 0.78, 0.94)
        GameTooltip:AddDoubleLine("  I nuvarande tempo (totalt):", ttdTotal, 0.85, 0.85, 0.85, 1, 0.9, 0.4)
        GameTooltip:AddDoubleLine(
            string.format("  Efter inlämning (+%s XP):", ns.FormatNumber(sum.readyXP or 0)),
            ttdAfterReady,
            0.85, 0.85, 0.85, 0.3, 1, 0.4
        )
        GameTooltip:AddDoubleLine("  Enbart monster (utan quests):", ttdMobOnly, 0.85, 0.85, 0.85, 0.85, 0.85, 0.85)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff6c5ce7■|r Nuvarande XP   |cff44dd66■|r Redo att lämna in   |cff4cc9f0■|r Aktiva quests", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("Sparas vid /reload. Pausar automatiskt vid >5m AFK.", 0.65, 0.65, 0.65)
        GameTooltip:AddLine("Vänsterklick: Öppna fönster | Shift+högerklick: Nollställ", 0.85, 0.95, 1)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local topLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    topLine:SetPoint("TOPLEFT", 8, -7)
    topLine:SetPoint("TOPRIGHT", -24, -7)
    topLine:SetJustifyH("LEFT")
    topLine:SetWordWrap(false)
    f.topLine = topLine

    local hideBtn = CreateFrame("Button", nil, f)
    hideBtn:SetSize(16, 16)
    hideBtn:SetPoint("TOPRIGHT", -4, -4)
    local hideTxt = hideBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hideTxt:SetPoint("CENTER")
    hideTxt:SetText("x")
    hideBtn:SetScript("OnEnter", function() hideTxt:SetText("|cffffffffx|r") end)
    hideBtn:SetScript("OnLeave", function() hideTxt:SetText("x") end)
    hideBtn:SetScript("OnClick", function()
        HUD.SetEnabled(false)
        ns.Print("Leveling HUD gömd. Skriv |cffffffff/fqxp hud|r eller klicka HUD-knappen för att visa den igen.")
    end)

    local barBg = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    barBg:SetPoint("TOPLEFT", 8, -24)
    barBg:SetPoint("TOPRIGHT", -8, -24)
    barBg:SetHeight(14)
    if barBg.SetBackdrop then
        barBg:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        barBg:SetBackdropColor(0.12, 0.14, 0.19, 1)
        barBg:SetBackdropBorderColor(0.25, 0.30, 0.40, 1)
    end
    f.barBg = barBg

    local curBar = barBg:CreateTexture(nil, "ARTWORK", nil, 1)
    curBar:SetPoint("TOPLEFT", 1, -1)
    curBar:SetPoint("BOTTOMLEFT", 1, 1)
    curBar:SetColorTexture(0.42, 0.36, 0.90, 0.95)
    f.curBar = curBar

    local readyBar = barBg:CreateTexture(nil, "ARTWORK", nil, 2)
    readyBar:SetPoint("TOPLEFT", curBar, "TOPRIGHT", 0, 0)
    readyBar:SetPoint("BOTTOMLEFT", curBar, "BOTTOMRIGHT", 0, 0)
    readyBar:SetColorTexture(0.20, 0.85, 0.42, 0.95)
    f.readyBar = readyBar

    local logBar = barBg:CreateTexture(nil, "ARTWORK", nil, 1)
    logBar:SetPoint("TOPLEFT", readyBar, "TOPRIGHT", 0, 0)
    logBar:SetPoint("BOTTOMLEFT", readyBar, "BOTTOMRIGHT", 0, 0)
    logBar:SetColorTexture(0.30, 0.78, 0.94, 0.55)
    f.logBar = logBar

    local barText = barBg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    barText:SetPoint("CENTER", 0, 0)
    f.barText = barText

    local subLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subLine:SetPoint("TOPLEFT", 8, -42)
    subLine:SetPoint("TOPRIGHT", -8, -42)
    subLine:SetJustifyH("LEFT")
    subLine:SetWordWrap(false)
    f.subLine = subLine

    -- Auto-Rutt "Nästa Stopp"-knapp (klickbar för karta/nål + full GPS-kedja i tooltip!)
    local routeBtn = CreateFrame("Button", nil, f)
    routeBtn:SetPoint("TOPLEFT", 8, -57)
    routeBtn:SetPoint("TOPRIGHT", -8, -57)
    routeBtn:SetHeight(16)
    routeBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local routeLine = routeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    routeLine:SetPoint("LEFT", 0, 0)
    routeLine:SetPoint("RIGHT", 0, 0)
    routeLine:SetJustifyH("LEFT")
    routeLine:SetWordWrap(false)
    f.routeBtn = routeBtn
    f.routeLine = routeLine

    routeBtn:SetScript("OnClick", function(_, button)
        local stops = Collector.autoRoute and Collector.autoRoute.stops or {}
        local st = stops[1]
        if button == "RightButton" then
            if st and st.questID and ns.charDB then
                ns.charDB.hiddenQuests = ns.charDB.hiddenQuests or {}
                ns.charDB.hiddenQuests[st.questID] = true
                Collector.ScanRecommendations()
                Collector.BuildAutoRoute(6)
                Collector.WriteMCPSnapshot()
                HUD.Update()
                if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then ns.UI.RenderList() end
                ns.Print(string.format("Dold från Auto-Rutt: |cffffffff%s|r (#%d) – skriver ut nästa stopp! (|cffffffff/fqxp unhide|r återställer)", st.title or "", st.questID))
            end
            return
        end
        if st and st.mapID then
            local isShift = IsShiftKeyDown and IsShiftKeyDown() or false
            ns.API.OpenQuestOnMap(st.questID, st.title, st.mapID, st.x, st.y, isShift)
        else
            ns.UI.Toggle(3)
        end
    end)

    routeBtn:SetScript("OnEnter", function(self)
        local stops = Collector.autoRoute and Collector.autoRoute.stops or {}
        if #stops == 0 then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        local totalSec = (Collector.autoRoute and Collector.autoRoute.totalTravelSec) or 0
        local totTimeTxt = (totalSec > 0 and ns.FormatTravelTime) and (" | restid " .. ns.FormatTravelTime(totalSec)) or ""
        GameTooltip:AddLine(string.format("|cff4cc9f0Auto-Rutt (Restid-optimerad, ~%s XP%s):|r",
            ns.FormatNumber((Collector.autoRoute and Collector.autoRoute.totalXP) or 0), totTimeTxt))
        local pLvl = (UnitLevel and UnitLevel("player")) or 1
        for idx, st in ipairs(stops) do
            local dLive = ComputeLiveStopDistance(st)
            local distVal = (idx == 1 and dLive) or st.legYards
            local dTxt = st.viaHearthstone and "|cff44dd66Hearthstone|r" or ns.FormatDistance(distVal, false)
            local tSec = (not st.viaHearthstone and idx == 1 and dLive and API.EstimateTravelSeconds) and API.EstimateTravelSeconds(dLive, false, pLvl) or st.travelSec
            local tTxt = (tSec and tSec > 0 and ns.FormatTravelTime) and (" " .. ns.FormatTravelTime(tSec)) or ""
            local xpTxt = (st.xp and st.xp > 0) and (ns.FormatNumber(st.xp) .. " XP") or "-"
            local npcPart = (st.targetName and st.targetName ~= "") and (" @ " .. st.targetName) or ""
            GameTooltip:AddDoubleLine(
                string.format("%d. |cff%s[%s]|r %s%s (%s)", idx, st.tagColor or "ffffff", st.tag or "", st.title or "", npcPart, st.zone or ""),
                string.format("%s%s | %s", dTxt, tTxt, xpTxt),
                0.95, 0.95, 0.95, 0.4, 0.95, 0.5
            )
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Sätt kartnål på Stopp #1 (Shift = /way i chatten)", 0.85, 0.95, 1)
        GameTooltip:AddLine("|cffaaaaaaHögerklick:|r Dölj/hoppa över Stopp #1 om questen saknas", 0.75, 0.75, 0.75)
        GameTooltip:Show()
    end)
    routeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local milestoneLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    milestoneLine:SetPoint("TOPLEFT", 8, -74)
    milestoneLine:SetPoint("TOPRIGHT", -8, -74)
    milestoneLine:SetJustifyH("LEFT")
    milestoneLine:SetWordWrap(false)
    f.milestoneLine = milestoneLine

    local townLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    townLine:SetPoint("TOPLEFT", 8, -90)
    townLine:SetPoint("TOPRIGHT", -8, -90)
    townLine:SetJustifyH("LEFT")
    townLine:SetWordWrap(false)
    townLine:Hide()
    f.townLine = townLine

    HUD.frame = f
    return f
end

function HUD.Update()
    local f = HUD.frame
    if not f or not f:IsShown() then return end

    local sess = EnsureSession(false)
    local m = ComputeMetrics(sess)
    local sum = Collector.activeSummary or {}
    local lvl = UnitLevel and UnitLevel("player") or (sum.playerLevel or 1)
    local curXP = UnitXP and UnitXP("player") or (sum.playerXP or 0)
    local maxXP = UnitXPMax and UnitXPMax("player") or (sum.playerMaxXP or 1)
    if maxXP <= 0 then maxXP = 1 end

    local readyXP = sum.readyXP or 0
    local readyCount = sum.readyCount or 0
    local totalLogXP = sum.totalLogXP or 0
    local pendingLogXP = math.max(0, totalLogXP - readyXP)

    local xpLeft = math.max(0, maxXP - curXP)
    local ttdText
    if m.totalXPH <= 0 then
        ttdText = "--"
    else
        ttdText = "~" .. FormatDuration((xpLeft / m.totalXPH) * 3600)
        if m.isWarmingUp then
            ttdText = ttdText .. "*"
        end
    end

    local dingReady = (readyXP > 0 and (curXP + readyXP) >= maxXP)

    if dingReady then
        f.topLine:SetText(string.format("|cff44dd66NY LEVEL REDO!|r  |  %s XP/h  |  Lv %d -> %d",
            ns.FormatNumber(m.totalXPH), lvl, lvl + 1))
        if f.SetBackdropBorderColor then
            f:SetBackdropBorderColor(0.25, 0.90, 0.45, 1.0)
        end
    else
        f.topLine:SetText(string.format("|cff4cc9f0Lv %d|r  |  |cffffffff%s|r XP/h  |  Nästa lvl: |cffffd166%s|r",
            lvl, ns.FormatNumber(m.totalXPH), ttdText))
        if f.SetBackdropBorderColor then
            f:SetBackdropBorderColor(0.28, 0.36, 0.50, 0.90)
        end
    end

    local barWidth = math.max(10, (f.barBg:GetWidth() or 308) - 2)
    local curFrac = math.min(1, curXP / maxXP)
    local readyFrac = math.min(1 - curFrac, readyXP / maxXP)
    local logFrac = math.min(1 - curFrac - readyFrac, pendingLogXP / maxXP)

    local curW = (curFrac > 0.001) and math.max(1, barWidth * curFrac) or 0.01
    local readyW = (readyFrac > 0.001) and (barWidth * readyFrac) or 0
    local logW = (logFrac > 0.001) and (barWidth * logFrac) or 0

    f.curBar:SetWidth(curW)
    f.curBar:SetShown(curFrac > 0.001)

    f.readyBar:SetWidth((readyW >= 1) and readyW or 0.01)
    f.readyBar:SetShown(readyW >= 1)

    f.logBar:SetWidth((logW >= 1) and logW or 0.01)
    f.logBar:SetShown(logW >= 1)

    if dingReady then
        f.barText:SetText(string.format("|cffffffffLämna in %d quests -> Lv %d!|r", readyCount, lvl + 1))
    else
        f.barText:SetText(string.format("%.1f%%  (+%.1f%% redo | +%.1f%% logg)",
            curFrac * 100, (readyXP / maxXP) * 100, (totalLogXP / maxXP) * 100))
    end

    local qPct = (m.totalXPH > 0) and math.floor((m.questXPH / m.totalXPH) * 100 + 0.5) or 0
    local mPct = (m.totalXPH > 0) and (100 - qPct) or 0
    f.subLine:SetText(string.format(
        "Quests: |cff44dd66%s/h|r (%d%%) | Monster: |cffffd166%s/h|r (%d%%)",
        ns.FormatNumber(m.questXPH), qPct, ns.FormatNumber(m.mobXPH), mPct
    ))

    local showRoute = true
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.hudShowRoute == false then
        showRoute = false
    end

    local stops = (showRoute and Collector.autoRoute and Collector.autoRoute.stops) or {}
    local hasRoute = (#stops > 0)
    local nextY = 58
    if hasRoute and f.routeBtn and f.routeLine then
        local st = stops[1]
        local dLive = ComputeLiveStopDistance(st)
        local distTxt
        if st.viaHearthstone then
            distTxt = "|cff44dd66HS!|r"
        elseif dLive then
            local tSec = API.EstimateTravelSeconds and API.EstimateTravelSeconds(dLive, false, lvl) or nil
            local tPart = (tSec and tSec >= 15 and ns.FormatTravelTime) and (" " .. ns.FormatTravelTime(tSec)) or ""
            distTxt = ns.FormatDistance(dLive, false) .. tPart
        else
            distTxt = st.zone or ""
        end
        local npcPart = (st.targetName and st.targetName ~= "") and (" @ " .. st.targetName) or ""
        local moreTxt = (#stops > 1) and string.format(" |cff88aacc(+%d)|r", #stops - 1) or ""
        f.routeLine:SetText(string.format("|cff4cc9f0Nästa:|r |cff%s[%s]|r %s%s |cffffd166(%s)|r%s",
            st.tagColor or "ffffff", st.tag or "", st.title or "", npcPart, distTxt, moreTxt))
        f.routeBtn:Show()
        nextY = 74
    elseif f.routeBtn then
        f.routeBtn:Hide()
    end

    local milestone = GetActivePaladinMilestone(lvl)
    local trainerHint = GetTrainerHint(lvl)
    local bottomText = nil
    if trainerHint then
        bottomText = "|cffffd166[Tränare]|r " .. trainerHint
    elseif milestone then
        bottomText = "|cfff48cba[Paladin]|r " .. milestone
    end

    if bottomText then
        f.milestoneLine:ClearAllPoints()
        f.milestoneLine:SetPoint("TOPLEFT", 8, -nextY)
        f.milestoneLine:SetPoint("TOPRIGHT", -8, -nextY)
        f.milestoneLine:SetText(bottomText)
        f.milestoneLine:Show()
        nextY = nextY + 16
    else
        f.milestoneLine:Hide()
    end

    local townText = GetTownCheckStrip(sum, dingReady)
    if townText and f.townLine then
        f.townLine:ClearAllPoints()
        f.townLine:SetPoint("TOPLEFT", 8, -nextY)
        f.townLine:SetPoint("TOPRIGHT", -8, -nextY)
        f.townLine:SetText(townText)
        f.townLine:Show()
        nextY = nextY + 16
    elseif f.townLine then
        f.townLine:Hide()
    end

    f:SetHeight(math.max(60, nextY + 4))
end

function HUD.SetEnabled(enabled)
    if ns.globalDB and ns.globalDB.settings then
        ns.globalDB.settings.hudEnabled = enabled and true or false
    end
    local f = HUD.BuildFrame()
    if enabled then
        f:Show()
        HUD.Update()
        if not HUD.ticker and C_Timer and C_Timer.NewTicker then
            HUD.ticker = C_Timer.NewTicker(2, function()
                if HUD.frame and HUD.frame:IsShown() then
                    HUD.SyncXP(false)
                end
            end)
        end
    else
        f:Hide()
    end
end

function HUD.Toggle()
    local isOn = HUD.frame and HUD.frame:IsShown()
    HUD.SetEnabled(not isOn)
end

function HUD.Init()
    local enabled = true
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.hudEnabled == false then
        enabled = false
    end
    HUD.SetEnabled(enabled)
end
