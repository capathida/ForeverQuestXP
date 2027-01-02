local _, ns = ...

local Gear = ns.Gear
local Combat = ns.Combat

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local ROLE_META = ns.Data.Combat.ROLE_META

local issecretvalue = issecretvalue or function() return false end
local SN = Combat._SN
local FormatShortTimer = Combat._FormatShortTimer

-- ============================================================================
-- Taint-Free Floating Combat & Group Blessing Card
-- VIKTIGT: Eftersom kortet har SecureActionButtonTemplate-barn får Show/Hide/
-- SetHeight/StartMoving/SetAttribute ALDRIG anropas under InCombatLockdown()!
-- Under strid uppdaterar vi ENBART FontStrings, Textures och StatusBars (0 taint!).
-- ============================================================================

local UNIT_SLOTS = { "player", "party1", "party2", "party3", "party4" }

function Combat.SyncSecureButtons()
    local f = Combat.frame
    if not f or not f.unitBtns then return end
    if InCombatLockdown and InCombatLockdown() then
        Combat._pendingSecureSync = true
        return
    end
    Combat._pendingSecureSync = false

    local ks = Combat.knownSpells
    local dispelSpell = (ks.CLEANSE and ks.CLEANSE.name) or (ks.PURIFY and ks.PURIFY.name) or nil
    local bopSpell = ks.BOP and ks.BOP.name or nil
    local freeSpell = ks.FREEDOM and ks.FREEDOM.name or nil

    local rowByUnit = {}
    for _, r in ipairs(Combat.partyRows or {}) do
        rowByUnit[r.unit] = r
    end

    local visibleUnits = 0
    for i, uToken in ipairs(UNIT_SLOTS) do
        local btn = f.unitBtns[i]
        local r = rowByUnit[uToken]
        if btn then
            btn:SetAttribute("unit", uToken)
            local bSpellName = (r and r.assignedSpell and r.assignedSpell.name) or nil
            if bSpellName then
                btn:SetAttribute("type1", "spell")
                btn:SetAttribute("spell1", bSpellName)
            else
                btn:SetAttribute("type1", nil)
                btn:SetAttribute("spell1", nil)
            end

            if dispelSpell then
                btn:SetAttribute("shift-type1", "spell")
                btn:SetAttribute("shift-spell1", dispelSpell)
            else
                btn:SetAttribute("shift-type1", nil)
                btn:SetAttribute("shift-spell1", nil)
            end

            if bopSpell then
                btn:SetAttribute("ctrl-type1", "spell")
                btn:SetAttribute("ctrl-spell1", bopSpell)
            else
                btn:SetAttribute("ctrl-type1", nil)
                btn:SetAttribute("ctrl-spell1", nil)
            end

            if freeSpell then
                btn:SetAttribute("alt-type1", "spell")
                btn:SetAttribute("alt-spell1", freeSpell)
            else
                btn:SetAttribute("alt-type1", nil)
                btn:SetAttribute("alt-spell1", nil)
            end

            local shouldShow = (r ~= nil)
            if shouldShow then
                visibleUnits = visibleUnits + 1
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", 6, -68 - (visibleUnits - 1) * 19)
                btn:SetPoint("TOPRIGHT", -6, -68 - (visibleUnits - 1) * 19)
                btn:Show()
            else
                btn:Hide()
            end
        end
    end

    local targetH = 74 + math.max(1, visibleUnits) * 19
    f:SetHeight(targetH)
end

function Combat.BuildFrame()
    if Combat.frame then return Combat.frame end

    local f = CreateFrame("Frame", "ForeverQuestXPCombatHUD", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(286, 100)
    f:SetFrameStrata("LOW")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")

    local s = (ns.globalDB and ns.globalDB.settings) or {}
    f:SetPoint(s.combatPoint or "TOPLEFT", UIParent, s.combatPoint or "TOPLEFT", s.combatX or 22, s.combatY or -135)

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.06, 0.07, 0.10, 0.90)
        f:SetBackdropBorderColor(0.32, 0.40, 0.55, 0.92)
    end

    local function SaveCombatHUDPosition(frame)
        local point, _, _, x, y = frame:GetPoint()
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.combatPoint = point or "TOPLEFT"
            ns.globalDB.settings.combatX = math.floor((x or 0) + 0.5)
            ns.globalDB.settings.combatY = math.floor((y or 0) + 0.5)
        end
    end

    f:SetScript("OnDragStart", function(self)
        if InCombatLockdown and InCombatLockdown() then return end
        self._isMoving = true
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        if InCombatLockdown and InCombatLockdown() then
            Combat._pendingStopMoving = true
            return
        end
        if self._isMoving then
            self._isMoving = false
            self:StopMovingOrSizing()
            SaveCombatHUDPosition(self)
        end
    end)
    f._savePos = SaveCombatHUDPosition

    -- Header + Roll-knappar (RET | TANK | HEAL)
    local titleTxt = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleTxt:SetPoint("TOPLEFT", 7, -6)
    titleTxt:SetText("|cfff48cbaPally Coach|r")
    f.titleTxt = titleTxt

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(16, 16)
    closeBtn:SetPoint("TOPRIGHT", -3, -3)
    local closeLbl = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    closeLbl:SetPoint("CENTER")
    closeLbl:SetText("x")
    closeBtn:SetScript("OnEnter", function() closeLbl:SetText("|cffffffffx|r") end)
    closeBtn:SetScript("OnLeave", function() closeLbl:SetText("x") end)
    closeBtn:SetScript("OnClick", function()
        Combat.SetEnabled(false)
        ns.Print("Paladin Strids-HUD dold. Skriv |cffffffff/fqxp strid|r för att visa den igen (eller öppna Flik 9).")
    end)

    local guideBtn = CreateFrame("Button", nil, f)
    guideBtn:SetSize(18, 16)
    guideBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    local guideLbl = guideBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    guideLbl:SetPoint("CENTER")
    guideLbl:SetText("|cff4cc9f0?|r")
    guideBtn:SetScript("OnClick", function()
        if ns.UI and ns.UI.Toggle then ns.UI.Toggle(9) end
    end)
    guideBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cff4cc9f0Öppna Flik 9 (Strid & Instans-spelbok)|r")
        GameTooltip:Show()
    end)
    guideBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    f.roleBtns = {}
    local roleOrder = { "RET", "TANK", "HEAL" }
    for idx, rKey in ipairs(roleOrder) do
        local rm = ROLE_META[rKey]
        local rb = CreateFrame("Button", nil, f, BACKDROP_TEMPLATE)
        rb:SetSize(46, 15)
        rb:SetPoint("TOPLEFT", 76 + (idx - 1) * 49, -5)
        rb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        if rb.SetBackdrop then
            rb:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        end
        local lbl = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lbl:SetPoint("CENTER")
        lbl:SetText(rm.short)
        rb.label = lbl
        rb.roleKey = rKey

        rb:SetScript("OnClick", function(_, button)
            local isShift = IsShiftKeyDown and IsShiftKeyDown() or false
            if isShift or button == "RightButton" then
                Combat.SetRole(rKey, true)
                if Gear and Gear.SaveEquipmentSet then
                    Gear.SaveEquipmentSet(rKey)
                end
            else
                local setInfo = Gear and Gear.GetEquipmentSetSummary and Gear.GetEquipmentSetSummary(rKey) or nil
                if setInfo and setInfo.exists and not (InCombatLockdown and InCombatLockdown()) then
                    Gear.EquipEquipmentSet(rKey, true)
                else
                    Combat.SetRole(rKey, false)
                end
            end
        end)
        rb:SetScript("OnEnter", function(self)
            local setInfo = Gear and Gear.GetEquipmentSetSummary and Gear.GetEquipmentSetSummary(rKey) or nil
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(string.format("|cff%sRoll: %s|r", rm.color, rm.label))
            if setInfo and setInfo.exists then
                GameTooltip:AddLine(string.format("Sparat gear-set: |cffffffff%s|r (%d/%d på dig)",
                    setInfo.weaponSummary or "", setInfo.equippedMatch or 0, setInfo.count or 0), 0.4, 0.95, 0.5)
                GameTooltip:AddLine("Vänsterklick: Byt roll + ta på gear-set!", 0.85, 0.95, 1)
            else
                GameTooltip:AddLine("Inget sparat gear-set ännu för denna roll.", 0.75, 0.75, 0.75)
                GameTooltip:AddLine("Vänsterklick: Byt aktiv stridsroll", 0.85, 0.95, 1)
            end
            GameTooltip:AddLine("Shift+klick / Högerklick: Spara nuvarande gear som " .. rm.short .. "-set!", 1, 0.85, 0.35)
            GameTooltip:Show()
        end)
        rb:SetScript("OnLeave", function() GameTooltip:Hide() end)

        f.roleBtns[rKey] = rb
    end

    -- Taktisk live-larmrad
    local alertLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    alertLine:SetPoint("TOPLEFT", 7, -24)
    alertLine:SetPoint("TOPRIGHT", -7, -24)
    alertLine:SetJustifyH("LEFT")
    alertLine:SetWordWrap(false)
    f.alertLine = alertLine

    -- Swing-timer / 5-sekundersregel (FSR) mätare
    local timerBg = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    timerBg:SetPoint("TOPLEFT", 7, -41)
    timerBg:SetPoint("TOPRIGHT", -7, -41)
    timerBg:SetHeight(11)
    if timerBg.SetBackdrop then
        timerBg:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        timerBg:SetBackdropColor(0.11, 0.13, 0.18, 1)
        timerBg:SetBackdropBorderColor(0.24, 0.30, 0.40, 1)
    end
    local timerFill = timerBg:CreateTexture(nil, "ARTWORK")
    timerFill:SetPoint("TOPLEFT", 1, -1)
    timerFill:SetPoint("BOTTOMLEFT", 1, 1)
    timerFill:SetWidth(1)
    timerFill:SetColorTexture(0.95, 0.55, 0.73, 0.90)
    local timerTxt = timerBg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    timerTxt:SetPoint("CENTER", 0, 0)
    f.timerBg = timerBg
    f.timerFill = timerFill
    f.timerTxt = timerTxt

    local subHeader = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    subHeader:SetPoint("TOPLEFT", 7, -54)
    subHeader:SetPoint("TOPRIGHT", -7, -54)
    subHeader:SetJustifyH("LEFT")
    subHeader:SetText("Grupp & 1-klicks Blessings (Shift=Dispel | Ctrl=BoP | Alt=Free)")
    f.subHeader = subHeader

    -- 5 Förskapade SecureActionButton-rader (player + party1..4)
    f.unitBtns = {}
    for i = 1, #UNIT_SLOTS do
        local sb = CreateFrame("Button", "ForeverQuestXPPallyBtn" .. i, f, "SecureActionButtonTemplate")
        sb:SetHeight(17)
        sb:SetPoint("TOPLEFT", 6, -68 - (i - 1) * 19)
        sb:SetPoint("TOPRIGHT", -6, -68 - (i - 1) * 19)
        sb:RegisterForClicks("LeftButtonUp", "LeftButtonDown", "RightButtonUp")

        local bg = sb:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.12, 0.15, 0.22, 0.85)
        sb.bg = bg

        local uText = sb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        uText:SetPoint("LEFT", 4, 0)
        uText:SetWidth(132)
        uText:SetJustifyH("LEFT")
        uText:SetWordWrap(false)
        sb.uText = uText

        local bText = sb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        bText:SetPoint("RIGHT", -4, 0)
        bText:SetWidth(132)
        bText:SetJustifyH("RIGHT")
        bText:SetWordWrap(false)
        sb.bText = bText

        -- PostClick för högerklick -> byt tilldelad Blessing ur strid (rör aldrig vänsterklicks secure cast!)
        sb:SetScript("PostClick", function(self, button, down)
            if button == "RightButton" and not down then
                if InCombatLockdown and InCombatLockdown() then
                    ns.Print("Kan inte ändra Blessing-tilldelning mitt i strid – vänta tills striden är klar.")
                    return
                end
                local r = self._rowData
                if r and r.name then
                    Combat.CycleMemberBlessingOverride(r.name, r.assignedKey)
                end
            end
        end)

        sb:SetScript("OnEnter", function(self)
            local r = self._rowData
            if not r then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(string.format("%s (%s – %s)", r.name or "", r.className or "", r.role or ""))
            if r.assignedSpell then
                local modeLbl = r.isOverride and "Manuellt låst" or "Auto"
                GameTooltip:AddDoubleLine("Tilldelad Blessing (" .. modeLbl .. "):", r.assignedSpell.name, 0.8, 0.8, 0.8, 1, 0.85, 0.35)
            end
            if r.dispellableType then
                GameTooltip:AddLine(string.format("|cff55ff99Debuff: %s (%s) -> Shift+vänsterklicka för Dispel!|r",
                    r.dispellableName or "", r.dispellableType), 0.35, 1, 0.6)
            end
            if r.isSnared then
                GameTooltip:AddLine("|cffffbb44Snarad/Rotad -> Alt+vänsterklicka för Blessing of Freedom!|r", 1, 0.75, 0.3)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff44dd66Vänsterklick:|r Kasta Blessing direkt (fungerar även i strid!)", 0.85, 0.95, 1)
            GameTooltip:AddLine("|cff55ff99Shift+klick:|r Purify / Cleanse   |cffff66aaCtrl+klick:|r BoP   |cffffbb44Alt+klick:|r Freedom", 0.85, 0.9, 0.95)
            GameTooltip:AddLine("|cffffd166Högerklick (ur strid):|r Byt Blessing för denna spelare", 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        sb:SetScript("OnLeave", function() GameTooltip:Hide() end)

        f.unitBtns[i] = sb
    end

    -- Snabb 20 FPS timer-uppdatering ENBART för swing/FSR-baren när fönstret syns
    local accum = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        accum = accum + (elapsed or 0)
        if accum < 0.1 then return end
        accum = 0
        pcall(Combat.UpdateTimerBar)
    end)

    Combat.frame = f
    return f
end

function Combat.UpdateTimerBar()
    local f = Combat.frame
    if not f or not f:IsShown() or not f.timerBg then return end

    local now = (GetTime and GetTime()) or 0
    local myRole = Combat.GetRole()
    local maxW = math.max(10, (f.timerBg:GetWidth() or 270) - 2)

    if myRole == "HEAL" then
        -- 5-sekundersregeln (FSR) för mana-regen!
        local sinceSpend = now - (Combat.fsr.lastManaSpendAt or 0)
        local mCur = SN(UnitPower and UnitPower("player", 0))
        local mMax = SN(UnitPowerMax and UnitPowerMax("player", 0)) or 1
        local mPct = (mCur and mMax > 0) and math.floor((mCur / mMax) * 100 + 0.5) or nil
        local mTxt = mPct and (mPct .. "%") or "?"
        if sinceSpend < 5.0 then
            local frac = math.max(0.02, math.min(1, sinceSpend / 5.0))
            f.timerFill:SetWidth(maxW * frac)
            f.timerFill:SetColorTexture(0.30, 0.72, 0.95, 0.90)
            f.timerTxt:SetText(string.format("5s-regel: %.1fs kvar  |  Mana: %s", 5.0 - sinceSpend, mTxt))
        else
            f.timerFill:SetWidth(maxW)
            f.timerFill:SetColorTexture(0.22, 0.82, 0.48, 0.85)
            f.timerTxt:SetText(string.format("|cff88ffaaFull Mana-regen aktiv!|r  |  Mana: %s", mTxt))
        end
    else
        -- Seal-timer & Vapenhastighet (100% Blizzard-säker utan COMBAT_LOG_EVENT_UNFILTERED)
        local liveSpd = SN(UnitAttackSpeed and select(1, UnitAttackSpeed("player")))
        if liveSpd and liveSpd > 0 then
            Combat.swing.speed = liveSpd
        end
        local mainSpeed = (Combat.swing.speed and Combat.swing.speed > 0) and Combat.swing.speed or 3.2
        local mCur = SN(UnitPower and UnitPower("player", 0))
        local mMax = SN(UnitPowerMax and UnitPowerMax("player", 0)) or 1
        local mTxt = (mCur and mMax > 0) and (math.floor((mCur / mMax) * 100 + 0.5) .. "%") or "?"
        local st = Combat.selfState
        if st and st.hasSeal and (st.sealLeft or 0) > 0 then
            local left = math.max(0, (st.sealLeft or 0) - math.max(0, now - (Combat._lastEvalAt or now)))
            local frac = math.max(0.02, math.min(1, left / 30.0))
            f.timerFill:SetWidth(maxW * frac)
            if left <= 5.0 then
                f.timerFill:SetColorTexture(0.95, 0.72, 0.25, 0.92)
            else
                f.timerFill:SetColorTexture(0.95, 0.55, 0.73, 0.88)
            end
            local shortSeal = string.gsub(st.sealName or "Seal", "^Seal of ", "So")
            f.timerTxt:SetText(string.format("%s: %ds  |  Vapen: %.2fs  |  Mana: %s", shortSeal, math.floor(left + 0.5), mainSpeed, mTxt))
        else
            f.timerFill:SetWidth(0.01)
            f.timerTxt:SetText(string.format("Vapen: %.2fs  |  Mana: %s", mainSpeed, mTxt))
        end
    end
end

function Combat.UpdateHUD()
    local f = Combat.frame
    if not f or not f:IsShown() then return end

    local curRole = Combat.GetRole()
    for rKey, rb in pairs(f.roleBtns or {}) do
        local rm = ROLE_META[rKey]
        if rKey == curRole then
            rb:SetBackdropColor(0.22, 0.36, 0.52, 1.0)
            rb:SetBackdropBorderColor(0.35, 0.82, 0.98, 1.0)
            rb.label:SetText("|cff" .. rm.color .. rm.short .. "|r")
        else
            rb:SetBackdropColor(0.11, 0.13, 0.18, 0.95)
            rb:SetBackdropBorderColor(0.25, 0.30, 0.40, 0.90)
            rb.label:SetText("|cff999999" .. rm.short .. "|r")
        end
    end

    local al = Combat.activeAlert or { text = "Redo", color = "44dd66" }
    f.alertLine:SetText(string.format("|cff%s%s|r", al.color or "44dd66", al.text or ""))

    local rowByUnit = {}
    for _, r in ipairs(Combat.partyRows or {}) do
        rowByUnit[r.unit] = r
    end

    for i, uToken in ipairs(UNIT_SLOTS) do
        local sb = f.unitBtns[i]
        local r = rowByUnit[uToken]
        if sb then
            sb._rowData = r
            if r then
                local cHex = "ffffff"
                if RAID_CLASS_COLORS and RAID_CLASS_COLORS[r.classToken] then
                    local cc = RAID_CLASS_COLORS[r.classToken]
                    cHex = string.format("%02x%02x%02x", math.floor((cc.r or 1) * 255), math.floor((cc.g or 1) * 255), math.floor((cc.b or 1) * 255))
                end
                local roleTag = (r.role == "TANK" and "|cff4cc9f0[T]|r ")
                    or (r.role == "HEAL" and "|cff44dd66[H]|r ")
                    or ""
                local hpWarn = (not r.isDead and r.hpPct <= 35) and string.format(" |cffff4444%d%%|r", r.hpPct) or ""
                sb.uText:SetText(string.format("%s|cff%s%s|r%s", roleTag, cHex, r.name or uToken, hpWarn))

                -- Prioritera bakgrundsfärg & högertext efter akut status!
                if r.isDead then
                    sb.bg:SetColorTexture(0.18, 0.10, 0.10, 0.70)
                    sb.bText:SetText("|cff888888DÖD|r")
                elseif not r.isConnected then
                    sb.bg:SetColorTexture(0.14, 0.14, 0.14, 0.70)
                    sb.bText:SetText("|cff888888OFFLINE|r")
                elseif r.threatStatus >= 2 and (r.role == "HEAL" or r.role == "CASTER") then
                    sb.bg:SetColorTexture(0.45, 0.12, 0.30, 0.92)
                    sb.bText:SetText("|cffff77ccAGGRO! (Ctrl=BoP)|r")
                elseif r.dispellableType then
                    sb.bg:SetColorTexture(0.12, 0.38, 0.24, 0.92)
                    sb.bText:SetText(string.format("|cff66ffaa[%s! Shift]|r", string.upper(string.sub(r.dispellableType, 1, 4))))
                elseif r.isSnared then
                    sb.bg:SetColorTexture(0.38, 0.26, 0.08, 0.92)
                    sb.bText:SetText("|cffffcc55[FAST! Alt=Free]|r")
                elseif r.assignedSpell then
                    local sp = r.assignedSpell
                    if r.hasAssigned and r.blessingLeft >= 45 then
                        sb.bg:SetColorTexture(0.11, 0.18, 0.16, 0.85)
                        sb.bText:SetText(string.format("|cff%s%s|r |cff44dd66%s|r", sp.color, sp.short, FormatShortTimer(r.blessingLeft)))
                    elseif r.hasAssigned then
                        sb.bg:SetColorTexture(0.30, 0.24, 0.08, 0.90)
                        sb.bText:SetText(string.format("|cff%s%s|r |cffffd166%s!|r", sp.color, sp.short, FormatShortTimer(r.blessingLeft)))
                    elseif r.buffsSecret then
                        sb.bg:SetColorTexture(0.14, 0.16, 0.22, 0.85)
                        sb.bText:SetText(string.format("|cff%s%s|r |cff88aacc(strid)|r", sp.color, sp.short))
                    else
                        sb.bg:SetColorTexture(0.32, 0.12, 0.12, 0.90)
                        sb.bText:SetText(string.format("|cffff6666Klicka: %s!|r", sp.short))
                    end
                else
                    sb.bg:SetColorTexture(0.12, 0.15, 0.20, 0.80)
                    sb.bText:SetText("|cff888888-|r")
                end
            else
                sb.uText:SetText("|cff666666-|r")
                sb.bText:SetText("")
                sb.bg:SetColorTexture(0.08, 0.09, 0.12, 0.40)
            end
        end
    end

    Combat.UpdateTimerBar()
end

-- ============================================================================
-- Mana 5-Second-Rule (FSR) & Lifecycle Hooks
-- ============================================================================

function Combat.OnSpellCastSucceeded(unit)
    if issecretvalue(unit) or unit ~= "player" then return end
    local now = (GetTime and GetTime()) or 0
    Combat.fsr.lastCastAt = now
    -- I strid kan UnitPower vara secret -> för Healer-roll startar vi 5s-timern direkt på lyckad spellcast
    local curMana = SN(UnitPower and UnitPower("player", 0))
    if (now - (Combat.fsr.pendingManaDropAt or 0)) <= 0.35 or (not curMana and Combat.GetRole() == "HEAL") then
        Combat.fsr.lastManaSpendAt = now
        Combat.fsr.pendingManaDropAt = 0
    end
end

function Combat.OnUnitPowerUpdate(unit, powerType)
    if issecretvalue(unit) or unit ~= "player" then return end
    if powerType and (issecretvalue(powerType) or powerType ~= "MANA") then return end
    local curMana = SN(UnitPower and UnitPower("player", 0))
    if not curMana then return end -- hemligt värde i strid
    local now = (GetTime and GetTime()) or 0
    if Combat.fsr.lastManaVal and curMana < (Combat.fsr.lastManaVal - 2) then
        if (now - (Combat.fsr.lastCastAt or 0)) <= 0.35 then
            Combat.fsr.lastManaSpendAt = now
            Combat.fsr.pendingManaDropAt = 0
        else
            Combat.fsr.pendingManaDropAt = now
        end
    end
    Combat.fsr.lastManaVal = curMana
end

function Combat.OnRegenDisabled()
    local f = Combat.frame
    if f and f._isMoving then
        if not (InCombatLockdown and InCombatLockdown()) then
            f._isMoving = false
            f:StopMovingOrSizing()
            if f._savePos then f._savePos(f) end
        else
            Combat._pendingStopMoving = true
        end
    end
end

function Combat.OnRegenEnabled()
    local f = Combat.frame
    local locked = (InCombatLockdown and InCombatLockdown()) and true or false
    if not locked and (Combat._pendingStopMoving or (f and f._isMoving)) and f then
        Combat._pendingStopMoving = false
        f._isMoving = false
        f:StopMovingOrSizing()
        if f._savePos then f._savePos(f) end
    end
    if not locked and Combat._pendingShowState ~= nil then
        local want = Combat._pendingShowState
        Combat._pendingShowState = nil
        Combat.SetEnabled(want)
        return
    end
    Combat.EvaluateGroupAndState()
    Combat.SyncSecureButtons()
    Combat.UpdateHUD()
end

function Combat.SetEnabled(enabled)
    if ns.globalDB and ns.globalDB.settings then
        ns.globalDB.settings.combatHudEnabled = enabled and true or false
    end
    if InCombatLockdown and InCombatLockdown() then
        Combat._pendingShowState = enabled and true or false
        ns.Print("Ändrar visning av Strids-HUD så fort striden är slut.")
        return
    end
    local f = Combat.BuildFrame()
    if enabled then
        Combat.ScanKnownSpells()
        Combat.EvaluateGroupAndState()
        f:Show()
        Combat.SyncSecureButtons()
        Combat.UpdateHUD()
        if not Combat.ticker and C_Timer and C_Timer.NewTicker then
            Combat.ticker = C_Timer.NewTicker(1.0, function()
                if Combat.frame and Combat.frame:IsShown() then
                    pcall(Combat.EvaluateGroupAndState)
                    if not (InCombatLockdown and InCombatLockdown()) and Combat._pendingSecureSync then
                        Combat.SyncSecureButtons()
                    end
                    pcall(Combat.UpdateHUD)
                end
            end)
        end
    else
        f:Hide()
    end
end

function Combat.Toggle()
    local isOn = Combat.frame and Combat.frame:IsShown()
    Combat.SetEnabled(not isOn)
end

function Combat.Init()
    Combat.ScanKnownSpells()
    local enabled = Combat.IsPaladin()
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.combatHudEnabled == false then
        enabled = false
    end
    if enabled then
        Combat.SetEnabled(true)
    else
        Combat.EvaluateGroupAndState()
    end
end
