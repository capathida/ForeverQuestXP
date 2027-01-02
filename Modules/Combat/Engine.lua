local _, ns = ...

local Combat = ns.Combat

-- Klienten (Midnight-API) kan returnera "secret"-värden för liv/mana/cooldowns/attackhastighet i strid.
-- Dessa får inte användas i aritmetik/jämförelser av taintad kod -> returnera ett vanligt tal eller nil.
local issecretvalue = issecretvalue or function() return false end
local IsSecret = issecretvalue

local function SN(v)
    if v == nil then return nil end
    if IsSecret(v) then return nil end
    return tonumber(v)
end
Combat._SN = SN

local function FormatShortTimer(sec)
    if not sec or sec <= 0 then return "SAKNAS" end
    if sec >= 60 then
        return string.format("%d:%02d", math.floor(sec / 60), math.floor(sec % 60))
    end
    return string.format("%ds", math.floor(sec + 0.5))
end
Combat._FormatShortTimer = FormatShortTimer

Combat.knownSpells = {}      -- [key] = { name = localizedName, spellID = id }
Combat.partyRows = {}        -- Live analyserad gruppmatris (player + party1..4)
Combat.activeAlert = nil     -- { text, color, severity }
Combat.swing = {
    speed = 0,
    lastSwingAt = 0,
    inMelee = false,
}
Combat.fsr = {
    lastManaSpendAt = 0,
    lastManaVal = nil,
    lastCastAt = 0,
    pendingManaDropAt = 0,
}
Combat._pendingSecureSync = false
Combat._pendingLayoutSync = false
Combat._pendingShowState = nil
Combat._pendingStopMoving = false

local CData = ns.Data.Combat
local SPELL_CATALOG = CData.SPELL_CATALOG
local BLESSING_CYCLE_ORDER = CData.BLESSING_CYCLE_ORDER
local PALADIN_AURA_KEYS = CData.PALADIN_AURA_KEYS
local PALADIN_AURA_SPELL_TO_KEY = CData.PALADIN_AURA_SPELL_TO_KEY
local PALADIN_AURA_EN_TO_KEY = CData.PALADIN_AURA_EN_TO_KEY
local BLESSING_NAME_TO_KEY = CData.BLESSING_NAME_TO_KEY
local SNARE_KEYWORDS = CData.SNARE_KEYWORDS
local ROLE_META = CData.ROLE_META

-- ============================================================================
-- Helpers: Spell Lookup, Cooldowns & Unit Aura Inspection
-- ============================================================================

function Combat.IsPaladin()
    local ct = UnitClass and select(2, UnitClass("player")) or nil
    return ct == "PALADIN"
end

local function SafeGetSpellName(spellID)
    if C_Spell and C_Spell.GetSpellName then
        local ok, nm = pcall(C_Spell.GetSpellName, spellID)
        if ok and type(nm) == "string" and nm ~= "" then return nm end
    end
    if GetSpellInfo then
        local ok, nm = pcall(GetSpellInfo, spellID)
        if ok and type(nm) == "string" and nm ~= "" then return nm end
    end
    return nil
end

local function SafeIsSpellKnown(spellID)
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, res = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and res then return true end
    end
    if IsPlayerSpell then
        local ok, res = pcall(IsPlayerSpell, spellID)
        if ok and res then return true end
    end
    if IsSpellKnown then
        local ok, res = pcall(IsSpellKnown, spellID)
        if ok and res then return true end
    end
    return false
end

local function GetSpellCooldownLeft(spellIDOrName)
    if not spellIDOrName then return 999 end
    if C_Secrets and C_Secrets.ShouldCooldownsBeSecret and C_Secrets.ShouldCooldownsBeSecret() then
        return 0
    end
    local startT, dur = 0, 0
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellIDOrName)
        if ok and type(info) == "table" and not issecretvalue(info) then
            local rawStart, rawDur = info.startTime, info.duration
            if not (issecretvalue(rawStart) or issecretvalue(rawDur)) then
                startT = tonumber(rawStart) or 0
                dur = tonumber(rawDur) or 0
            end
        end
    elseif GetSpellCooldown then
        local ok, s, d = pcall(GetSpellCooldown, spellIDOrName)
        if ok and not (issecretvalue(s) or issecretvalue(d)) then
            startT = tonumber(s) or 0
            dur = tonumber(d) or 0
        end
    end
    if startT > 0 and dur > 1.6 and GetTime then
        return math.max(0, (startT + dur) - GetTime())
    end
    return 0
end

local function GetItemCooldownLeft(itemID)
    if not itemID then return 999 end
    local cnt = 0
    if GetItemCount then
        local okC, c = pcall(GetItemCount, itemID)
        if okC then cnt = SN(c) or 0 end
    end
    if cnt <= 0 then return 999, 0 end
    if C_Secrets and C_Secrets.ShouldCooldownsBeSecret and C_Secrets.ShouldCooldownsBeSecret() then
        return 0, cnt
    end
    local startT, dur = 0, 0
    if C_Container and C_Container.GetItemCooldown then
        local ok, s, d = pcall(C_Container.GetItemCooldown, itemID)
        if ok then startT, dur = SN(s) or 0, SN(d) or 0 end
    elseif GetItemCooldown then
        local ok, s, d = pcall(GetItemCooldown, itemID)
        if ok then startT, dur = SN(s) or 0, SN(d) or 0 end
    end
    if startT > 0 and dur > 1.6 and GetTime then
        return math.max(0, (startT + dur) - GetTime()), cnt
    end
    return 0, cnt
end

function Combat.ScanKnownSpells()
    local known = {}
    -- 1. Matcha alla spell-ID:n (högsta rank först)
    for key, def in pairs(SPELL_CATALOG) do
        for _, sid in ipairs(def.ids) do
            if SafeIsSpellKnown(sid) then
                local locName = SafeGetSpellName(sid) or def.en
                known[key] = {
                    key = key,
                    name = locName,
                    en = def.en,
                    short = def.short,
                    color = def.col,
                    spellID = sid,
                }
                break
            end
        end
    end

    -- 2. Fallback: skanna spellboken efter engelska namn (fångar ev. custom WoW Forever spell-ID:n!)
    local byEnLower = {}
    for key, def in pairs(SPELL_CATALOG) do
        if not known[key] then
            byEnLower[string.lower(def.en)] = { key = key, def = def }
        end
    end
    if next(byEnLower) ~= nil then
        if C_SpellBook and C_SpellBook.GetSpellBookItemName and Enum and Enum.SpellBookSpellBank then
            local bank = Enum.SpellBookSpellBank.Player
            local spellType = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell or nil
            for i = 1, 300 do
                local ok, nm = pcall(C_SpellBook.GetSpellBookItemName, i, bank)
                if not ok or not nm or nm == "" then break end
                local hit = byEnLower[string.lower(nm)]
                if hit then
                    local isValid = true
                    local foundID = nil
                    if C_SpellBook.GetSpellBookItemInfo then
                        local okInfo, info = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
                        if okInfo and type(info) == "table" then
                            if spellType and info.itemType and info.itemType ~= spellType then
                                isValid = false
                            end
                            if info.isOffSpec then
                                isValid = false
                            end
                            if type(info.spellID) == "number" and info.spellID > 0 then
                                foundID = info.spellID
                            end
                        end
                    end
                    if isValid then
                        known[hit.key] = {
                            key = hit.key,
                            name = nm,
                            en = hit.def.en,
                            short = hit.def.short,
                            color = hit.def.col,
                            spellID = foundID or hit.def.ids[1],
                        }
                    end
                end
            end
        elseif GetSpellBookItemName then
            local book = BOOKTYPE_SPELL or "spell"
            for i = 1, 300 do
                local ok, nm = pcall(GetSpellBookItemName, i, book)
                if not ok or not nm or nm == "" then break end
                local hit = byEnLower[string.lower(nm)]
                if hit then
                    local isValid = true
                    local foundID = nil
                    if GetSpellBookItemInfo then
                        local okInfo, skillType, sbID = pcall(GetSpellBookItemInfo, i, book)
                        if okInfo then
                            if skillType and skillType ~= "SPELL" then
                                isValid = false
                            end
                            if type(sbID) == "number" and sbID > 0 then
                                foundID = sbID
                            end
                        end
                    end
                    if isValid then
                        known[hit.key] = {
                            key = hit.key,
                            name = nm,
                            en = hit.def.en,
                            short = hit.def.short,
                            color = hit.def.col,
                            spellID = foundID or hit.def.ids[1],
                        }
                    end
                end
            end
        end
    end

    Combat.knownSpells = known
    return known
end

local function ReadBuff(unit, index)
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
        return nil, nil, nil, nil, nil, true
    end
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
        local ok, data = pcall(C_UnitAuras.GetBuffDataByIndex, unit, index)
        if not ok then
            return nil, nil, nil, nil, nil, true
        end
        if type(data) == "table" then
            if IsSecret(data) or IsSecret(data.name) then
                return nil, nil, nil, nil, nil, true
            end
            if data.name then
                return data.name, data.duration or 0, data.expirationTime or 0, data.sourceUnit, data.spellId, false
            end
        end
        return nil, nil, nil, nil, nil, false
    end
    if UnitBuff then
        local ok, name, _, _, _, duration, expTime, source, _, _, spellId = pcall(UnitBuff, unit, index)
        if not ok then
            return nil, nil, nil, nil, nil, true
        end
        if name then
            if IsSecret(name) then
                return nil, nil, nil, nil, nil, true
            end
            return name, duration or 0, expTime or 0, source, spellId, false
        end
    end
    return nil, nil, nil, nil, nil, false
end

local function IsPlayerBuffSource(bSource)
    if bSource == "player" then
        return true
    end
    if bSource and UnitIsUnit then
        local ok, same = pcall(UnitIsUnit, bSource, "player")
        if not ok or issecretvalue(same) then
            return false
        end
        if same then
            return true
        end
    end
    return false
end

local function ReadDebuff(unit, index)
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
        return nil, nil, nil, true
    end
    if C_UnitAuras and C_UnitAuras.GetDebuffDataByIndex then
        local ok, data = pcall(C_UnitAuras.GetDebuffDataByIndex, unit, index)
        if not ok then
            return nil, nil, nil, true
        end
        if type(data) == "table" then
            if IsSecret(data) or IsSecret(data.name) then
                return nil, nil, nil, true
            end
            if data.name then
                return data.name, data.dispelName, data.expirationTime or 0, false
            end
        end
        return nil, nil, nil, false
    end
    if UnitDebuff then
        local ok, name, _, _, debuffType, _, expTime = pcall(UnitDebuff, unit, index)
        if not ok then
            return nil, nil, nil, true
        end
        if name then
            if IsSecret(name) then
                return nil, nil, nil, true
            end
            return name, debuffType, expTime or 0, false
        end
    end
    return nil, nil, nil, false
end

function Combat.ScanTalents()
    local holy, prot, ret = 0, 0, 0
    if GetTalentTabInfo then
        for i = 1, 3 do
            local ok, _, _, a3, _, a5 = pcall(GetTalentTabInfo, i)
            if ok then
                -- Classic Era: name, texture, pointsSpent, fileName (arg 3)
                -- Nyare klienter kan ha id, name, desc, icon, pointsSpent (arg 5)
                local pts = (type(a3) == "number" and a3) or (type(a5) == "number" and a5) or 0
                if i == 1 then holy = pts
                elseif i == 2 then prot = pts
                elseif i == 3 then ret = pts end
            end
        end
    end
    local total = holy + prot + ret
    local primary
    if total == 0 then
        primary = "Ej speccad"
    elseif ret >= holy and ret >= prot then
        primary = "Ret"
    elseif prot >= holy and prot >= ret then
        primary = "Prot"
    else
        primary = "Holy"
    end
    return {
        holy = holy,
        prot = prot,
        ret = ret,
        total = total,
        primary = primary,
        summary = string.format("%d/%d/%d (%s)", holy, prot, ret, primary),
    }
end

function Combat.GetRole()
    local r = ns.charDB and ns.charDB.paladinRole or "RET"
    if not ROLE_META[r] then r = "RET" end
    return r, ROLE_META[r]
end

function Combat.SetRole(roleKey, silent)
    roleKey = string.upper(tostring(roleKey or "RET"))
    if not ROLE_META[roleKey] then roleKey = "RET" end
    if ns.charDB then
        ns.charDB.paladinRole = roleKey
    end
    Combat.EvaluateGroupAndState()
    Combat.SyncSecureButtons()
    Combat.UpdateHUD()
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.currentTab == 9 then
        ns.UI.RenderList()
    end
    if not silent then
        local m = ROLE_META[roleKey]
        ns.Print(string.format("Paladin-roll satt till |cff%s[%s]|r! (Shift+klicka rollknappen för att spara ditt nuvarande gear-set)", m.color, m.label))
    end
end

function Combat.CycleRole()
    local cur = Combat.GetRole()
    local nxt = (cur == "RET") and "TANK" or ((cur == "TANK") and "HEAL" or "RET")
    Combat.SetRole(nxt, false)
end

-- ============================================================================
-- Smart Role Detection & Blessing Assignment Engine
-- ============================================================================

local function InferMemberRole(unit, isSelf, classToken, hasRighteousFury, hasBearForm, hasDefStance)
    if isSelf then
        return Combat.GetRole()
    end
    if IsSecret(classToken) then
        classToken = nil
    end
    if UnitGroupRolesAssigned then
        local ok, gr = pcall(UnitGroupRolesAssigned, unit)
        if ok and gr and not IsSecret(gr) then
            if gr == "TANK" then return "TANK"
            elseif gr == "HEALER" then return "HEAL" end
        end
    end
    if hasRighteousFury or hasBearForm or hasDefStance then
        return "TANK"
    end
    if classToken == "PRIEST" then
        return "HEAL"
    elseif classToken == "MAGE" or classToken == "WARLOCK" then
        return "CASTER"
    elseif classToken == "ROGUE" then
        return "MELEE"
    elseif classToken == "HUNTER" then
        return "HUNTER"
    elseif classToken == "WARRIOR" then
        local maxHP = SN(UnitHealthMax and UnitHealthMax(unit)) or 1
        local selfHP = SN(UnitHealthMax and UnitHealthMax("player")) or 1
        if Combat.GetRole() ~= "TANK" and maxHP >= (selfHP * 0.92) then
            return "TANK"
        end
        return "MELEE"
    elseif classToken == "DRUID" or classToken == "SHAMAN" or classToken == "PALADIN" then
        local pType = SN(UnitPowerType and UnitPowerType(unit)) or 0
        if pType == 1 then return "TANK"
        elseif pType == 3 then return "MELEE" end
        return (Combat.GetRole() == "HEAL") and "CASTER" or "HEAL"
    end
    return "MELEE"
end

local function ChooseBestBlessing(memberRole, classToken, isSelf, inGroup, otherPallyBlessings)
    if issecretvalue(classToken) then
        classToken = nil
    end
    local ks = Combat.knownSpells
    local blocked = otherPallyBlessings or {}

    local function PickFirst(prefList)
        for _, bKey in ipairs(prefList) do
            if ks[bKey] and not blocked[bKey] then
                return bKey
            end
        end
        for _, bKey in ipairs(prefList) do
            if ks[bKey] then return bKey end
        end
        return nil
    end

    if isSelf then
        local myRole = Combat.GetRole()
        if myRole == "TANK" then
            return PickFirst({ "SANCTUARY", "WISDOM", "KINGS", "MIGHT", "LIGHT" })
        elseif myRole == "HEAL" then
            return PickFirst({ "WISDOM", "KINGS", "SALVATION", "LIGHT", "MIGHT" })
        else -- RET
            if inGroup then
                return PickFirst({ "SALVATION", "KINGS", "MIGHT", "WISDOM" })
            else
                return PickFirst({ "MIGHT", "KINGS", "WISDOM" })
            end
        end
    end

    -- ALDRIG Salvation på en Tank!
    if memberRole == "TANK" then
        if classToken == "PALADIN" or classToken == "DRUID" then
            return PickFirst({ "KINGS", "SANCTUARY", "MIGHT", "WISDOM", "LIGHT" })
        end
        return PickFirst({ "KINGS", "MIGHT", "SANCTUARY", "LIGHT" })
    elseif memberRole == "HEAL" then
        return PickFirst({ "WISDOM", "KINGS", "SALVATION", "LIGHT" })
    elseif memberRole == "CASTER" then
        return PickFirst({ "SALVATION", "WISDOM", "KINGS", "LIGHT" })
    elseif memberRole == "HUNTER" then
        return PickFirst({ "WISDOM", "MIGHT", "KINGS", "SALVATION" })
    else -- MELEE DPS
        return PickFirst({ "SALVATION", "MIGHT", "KINGS", "LIGHT" })
    end
end

function Combat.CycleMemberBlessingOverride(memberName, currentAssignedKey)
    if not memberName or memberName == "" or not ns.charDB then return end
    ns.charDB.blessingOverrides = ns.charDB.blessingOverrides or {}
    local avail = {}
    for _, k in ipairs(BLESSING_CYCLE_ORDER) do
        if Combat.knownSpells[k] then
            avail[#avail + 1] = k
        end
    end
    if #avail == 0 then return end

    local cur = ns.charDB.blessingOverrides[memberName] or currentAssignedKey
    local nextKey = avail[1]
    for i, k in ipairs(avail) do
        if k == cur then
            if i == #avail and ns.charDB.blessingOverrides[memberName] then
                -- Sista steget nollställer tillbaka till Auto!
                ns.charDB.blessingOverrides[memberName] = nil
                ns.Print(string.format("Blessing för |cffffffff%s|r återställd till |cff44dd66Auto|r.", memberName))
                Combat.EvaluateGroupAndState()
                Combat.SyncSecureButtons()
                Combat.UpdateHUD()
                return
            end
            nextKey = avail[(i % #avail) + 1]
            break
        end
    end

    ns.charDB.blessingOverrides[memberName] = nextKey
    local sp = Combat.knownSpells[nextKey]
    ns.Print(string.format("Blessing för |cffffffff%s|r låst till |cff%s%s|r (högerklicka för att byta / Auto).",
        memberName, (sp and sp.color) or "ffd166", (sp and sp.name) or nextKey))
    Combat.EvaluateGroupAndState()
    Combat.SyncSecureButtons()
    Combat.UpdateHUD()
end

-- ============================================================================
-- Full Group, Buff, Debuff & Tactical Combat State Analyzer
-- ============================================================================

function Combat.EvaluateGroupAndState()
    local now = (GetTime and GetTime()) or 0
    local prevEvalAt = Combat._lastEvalAt or now
    local elapsedSincePrev = math.max(0, now - prevEvalAt)
    Combat._lastEvalAt = now
    if not next(Combat.knownSpells) then
        Combat.ScanKnownSpells()
    end

    local prevRowByUnit = {}
    for _, pr in ipairs(Combat.partyRows or {}) do
        if pr.unit then
            prevRowByUnit[pr.unit] = pr
        end
    end

    local ks = Combat.knownSpells
    local myRole = Combat.GetRole()
    local canCleanseMagic = (ks.CLEANSE ~= nil)
    local canPurify = (ks.CLEANSE ~= nil or ks.PURIFY ~= nil)

    local units = { "player" }
    local numSub = (GetNumSubgroupMembers and GetNumSubgroupMembers()) or 0
    for i = 1, math.min(4, numSub) do
        local u = "party" .. i
        if UnitExists and UnitExists(u) then
            units[#units + 1] = u
        end
    end
    local inGroup = (#units > 1)
    local inCombat = (UnitAffectingCombat and UnitAffectingCombat("player")) or (InCombatLockdown and InCombatLockdown()) or false

    local selfHasAura = false
    local selfAuraName = nil
    local otherPallyAuras = {}
    local selfHasRF = false
    local selfHasSeal = false
    local selfSealName = nil
    local selfSealLeft = 0
    local playerBuffsSecret = false
    local healerLowManaPct = nil
    local healerLowManaName = nil
    local aggroVictim = nil
    local criticalLowMember = nil
    local dispelTarget = nil
    local snareTarget = nil
    local missingBlessingCount = 0

    local rows = {}
    local overrides = (ns.charDB and ns.charDB.blessingOverrides) or {}

    -- Bygg en gång per körning: lokaliserat blessing-namn -> key (istället för att loopa katalogen per buff!)
    local blessingByLocalName = {}
    for k, def in pairs(SPELL_CATALOG) do
        if BLESSING_NAME_TO_KEY[string.lower(def.en)] and ks[k] and ks[k].name then
            blessingByLocalName[string.lower(ks[k].name)] = k
        end
    end

    for _, unit in ipairs(units) do
        local isSelf = (unit == "player")
        local prevRow = prevRowByUnit[unit]
        local identitySecret = false
        local uName = (prevRow and prevRow.name) or unit
        if UnitName then
            local rawName = UnitName(unit)
            if rawName and not IsSecret(rawName) then
                uName = rawName
            elseif rawName and IsSecret(rawName) then
                identitySecret = true
            end
        end
        local className = (prevRow and prevRow.className) or "Okänd"
        local classToken = (prevRow and prevRow.classToken) or "WARRIOR"
        if UnitClass then
            local cn, ct = UnitClass(unit)
            if cn and not IsSecret(cn) then
                className = cn
            elseif cn and IsSecret(cn) then
                identitySecret = true
            end
            if ct and not IsSecret(ct) then
                classToken = ct
            elseif ct and IsSecret(ct) then
                identitySecret = true
            end
        end
        local isDead = (UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit)) and true or false
        local isConnected = (not UnitIsConnected) or UnitIsConnected(unit)
        local hpCur = SN(UnitHealth and UnitHealth(unit))
        local hpMax = SN(UnitHealthMax and UnitHealthMax(unit)) or 1
        -- hpCur == nil => värdet är hemligt i strid: anta 100% så vi aldrig ger falsk kris-varning
        local hpPct = (hpCur and hpMax > 0) and math.floor((hpCur / hpMax) * 100 + 0.5) or 100

        local pType = SN(UnitPowerType and UnitPowerType(unit)) or 0
        local manaPct = nil
        if pType == 0 and UnitPower and UnitPowerMax then
            local mCur = SN(UnitPower(unit, 0))
            local mMax = SN(UnitPowerMax(unit, 0)) or 0
            if mCur and mMax > 0 then
                manaPct = math.floor((mCur / mMax) * 100 + 0.5)
            end
        end

        -- Skanna alla buffs på denna medlem
        local myBlessingKey = nil
        local myBlessingLeft = 0
        local otherPallyBlessings = {}
        local unitHasRF = false
        local unitHasBear = false
        local unitHasDef = false
        local unitBuffsSecret = false

        for bi = 1, 40 do
            local bName, bDur, bExp, bSource, bSpellId, isSecretBuff = ReadBuff(unit, bi)
            if isSecretBuff then
                unitBuffsSecret = true
                if isSelf then playerBuffsSecret = true end
                break
            end
            if not bName then break end
            -- Aura-data kan vara hemlig i strid -> hoppa över hela buff-skanningen för denna enhet
            if issecretvalue(bName) or issecretvalue(bExp) or issecretvalue(bDur) or issecretvalue(bSource) or issecretvalue(bSpellId) then
                unitBuffsSecret = true
                if isSelf then playerBuffsSecret = true end
                break
            end
            local low = string.lower(bName)

            local bKey = BLESSING_NAME_TO_KEY[low]
            if not bKey then
                bKey = blessingByLocalName[low]
            end

            if bKey then
                local rem = (bExp and bExp > now) and (bExp - now) or ((bDur and bDur == 0) and 999 or 0)
                if IsPlayerBuffSource(bSource) then
                    myBlessingKey = bKey
                    myBlessingLeft = rem
                else
                    -- När bSource är en annan spelare eller nil (t.ex. buff från en Paladin
                    -- utanför gruppen eller saknad API-källa): anta aldrig eget ägarskap.
                    otherPallyBlessings[bKey] = true
                end
            end

            if string.find(low, "righteous fury", 1, true) or (ks.RIGHTEOUS_FURY and low == string.lower(ks.RIGHTEOUS_FURY.name)) then
                unitHasRF = true
                if isSelf then selfHasRF = true end
            end
            if string.find(low, "bear form", 1, true) then unitHasBear = true end
            if string.find(low, "defensive stance", 1, true) then unitHasDef = true end

            if isSelf then
                local auraKey = (bSpellId and PALADIN_AURA_SPELL_TO_KEY[bSpellId]) or PALADIN_AURA_EN_TO_KEY[low]
                if not auraKey then
                    for _, ak in ipairs(PALADIN_AURA_KEYS) do
                        if ks[ak] and string.lower(ks[ak].name) == low then
                            auraKey = ak
                            break
                        end
                    end
                end
                if auraKey then
                    if IsPlayerBuffSource(bSource) then
                        selfHasAura = true
                        selfAuraName = bName
                    else
                        otherPallyAuras[auraKey] = true
                    end
                end
                if string.find(low, "^seal of ") or string.find(low, "sigill", 1, true) then
                    selfHasSeal = true
                    selfSealName = bName
                    selfSealLeft = (bExp and bExp > now) and (bExp - now) or 30
                end
            end
        end

        -- Om buffs är hemliga i strid/restriktionsläge: bevara senast kända blessing-status
        if unitBuffsSecret and prevRow and prevRow.activeBlessingKey and (prevRow.blessingLeft or 0) > 0 then
            myBlessingKey = prevRow.activeBlessingKey
            myBlessingLeft = math.max(1, (prevRow.blessingLeft or 0) - elapsedSincePrev)
        end

        local mRole
        if not isSelf and (identitySecret or unitBuffsSecret) and prevRow and prevRow.role then
            mRole = prevRow.role
        else
            mRole = InferMemberRole(unit, isSelf, classToken, unitHasRF, unitHasBear, unitHasDef)
        end
        if mRole == "HEAL" and not isDead and isConnected and manaPct and manaPct < 35 then
            if not healerLowManaPct or manaPct < healerLowManaPct then
                healerLowManaPct = manaPct
                healerLowManaName = uName
            end
        end

        -- Skanna debuffs (Dispel & Root/Snare)
        local dispellableType = nil
        local dispellableName = nil
        local isSnared = false
        if not isDead and isConnected then
            for di = 1, 40 do
                local dName, dType, _, isSecretDebuff = ReadDebuff(unit, di)
                if isSecretDebuff or not dName then break end
                if issecretvalue(dName) or issecretvalue(dType) then break end
                if not dispellableType and dType then
                    if (dType == "Poison" or dType == "Disease") and canPurify then
                        dispellableType = dType
                        dispellableName = dName
                    elseif dType == "Magic" and canCleanseMagic then
                        dispellableType = "Magic"
                        dispellableName = dName
                    end
                end
                if not isSnared and ks.FREEDOM then
                    local dLow = string.lower(dName)
                    for _, kw in ipairs(SNARE_KEYWORDS) do
                        if string.find(dLow, kw, 1, true) then
                            isSnared = true
                            break
                        end
                    end
                end
            end
        end

        if dispellableType and not dispelTarget then
            dispelTarget = { unit = unit, name = uName, dtype = dispellableType, dname = dispellableName }
        end
        if isSnared and (mRole == "TANK" or mRole == "MELEE" or isSelf) and not snareTarget then
            snareTarget = { unit = unit, name = uName }
        end

        -- Aggro / Threat & kritiskt låg HP i strid
        local threatStatus = 0
        if inCombat and not isDead and UnitThreatSituation then
            local okT, ts = pcall(UnitThreatSituation, unit)
            if okT and SN(ts) then threatStatus = SN(ts) end
        end
        if inCombat and not isDead and (mRole == "HEAL" or mRole == "CASTER") and threatStatus >= 2 and not aggroVictim then
            aggroVictim = { unit = unit, name = uName, role = mRole }
        end
        if inCombat and not isDead and hpPct <= 22 and not criticalLowMember then
            criticalLowMember = { unit = unit, name = uName, hpPct = hpPct, role = mRole }
        end

        -- Välj bästa Blessing (eller manuell override om vi kan spellen!)
        local assignedKey = overrides[uName]
        if not assignedKey or not ks[assignedKey] then
            assignedKey = ChooseBestBlessing(mRole, classToken, isSelf, inGroup, otherPallyBlessings)
        end

        local hasAssigned = (assignedKey ~= nil) and (myBlessingKey == assignedKey) and (myBlessingLeft > 0)
        if not unitBuffsSecret and not isDead and isConnected and assignedKey and (not hasAssigned or myBlessingLeft < 40) then
            missingBlessingCount = missingBlessingCount + 1
        end

        rows[#rows + 1] = {
            unit = unit,
            isSelf = isSelf,
            name = uName,
            className = className,
            classToken = classToken,
            role = mRole,
            isDead = isDead,
            isConnected = isConnected,
            hpPct = hpPct,
            manaPct = manaPct,
            assignedKey = assignedKey,
            assignedSpell = assignedKey and ks[assignedKey] or nil,
            isOverride = (overrides[uName] ~= nil and ks[overrides[uName]] ~= nil),
            activeBlessingKey = myBlessingKey,
            blessingLeft = hasAssigned and myBlessingLeft or 0,
            hasAssigned = hasAssigned,
            buffsSecret = unitBuffsSecret,
            dispellableType = dispellableType,
            dispellableName = dispellableName,
            isSnared = isSnared,
            threatStatus = threatStatus,
        }
    end

    local selfBuffsUnknown = false
    if playerBuffsSecret then
        if Combat.selfState and not Combat.selfState.buffsUnknown then
            selfHasAura = Combat.selfState.hasAura
            selfAuraName = Combat.selfState.auraName
            selfHasRF = Combat.selfState.hasRF
            selfHasSeal = Combat.selfState.hasSeal
            selfSealName = Combat.selfState.sealName
            selfSealLeft = Combat.selfState.sealLeft or 0
        else
            selfBuffsUnknown = true
        end
    end

    Combat.partyRows = rows
    Combat.selfState = {
        hasAura = selfHasAura,
        auraName = selfAuraName,
        hasRF = selfHasRF,
        hasSeal = selfHasSeal,
        sealName = selfSealName,
        sealLeft = selfSealLeft,
        buffsSecret = playerBuffsSecret,
        buffsUnknown = selfBuffsUnknown,
        inGroup = inGroup,
        inCombat = inCombat,
        missingBlessingCount = missingBlessingCount,
    }

    -- Prioriterad Taktisk Strids- & Grupp-Coach (högst allvarlighetsgrad vinner!)
    local alertTxt, alertCol = nil, "4cc9f0"

    -- 1. Interrupt-koll på nuvarande fiende-target!
    local interruptSpell = nil
    if inCombat and UnitExists and UnitExists("target") and UnitCanAttack and UnitCanAttack("player", "target") then
        local cName, notInterruptible = nil, false
        if UnitCastingInfo then
            local okC, nm, _, _, _, _, _, _, r8, r9 = pcall(UnitCastingInfo, "target")
            if okC and nm and not (issecretvalue(nm) or issecretvalue(r8) or issecretvalue(r9)) then
                cName = nm
                if type(r8) == "boolean" then
                    notInterruptible = r8
                elseif type(r9) == "boolean" then
                    notInterruptible = r9
                end
            end
        end
        if not cName and UnitChannelInfo then
            local okCh, nm, _, _, _, _, _, r7, r8 = pcall(UnitChannelInfo, "target")
            if okCh and nm and not (issecretvalue(nm) or issecretvalue(r7) or issecretvalue(r8)) then
                cName = nm
                if type(r7) == "boolean" then
                    notInterruptible = r7
                elseif type(r8) == "boolean" then
                    notInterruptible = r8
                end
            end
        end
        if cName and not notInterruptible then
            local hojCD = ks.HOJ and GetSpellCooldownLeft(ks.HOJ.spellID) or 999
            local grenCD, grenCnt = GetItemCooldownLeft(4390) -- Iron Grenade
            if hojCD <= 0 then
                interruptSpell = string.format("INTERRUPT '%s' -> Hammer of Justice NU!", cName)
            elseif grenCD <= 0 and grenCnt > 0 then
                interruptSpell = string.format("INTERRUPT '%s' -> Kasta Iron Grenade (%d st)!", cName, grenCnt)
            end
        end
    end

    if not selfBuffsUnknown and myRole == "TANK" and ks.RIGHTEOUS_FURY and not selfHasRF then
        alertTxt = "SAKNAR RIGHTEOUS FURY! Slå på direkt för +60% Holy-threat!"
        alertCol = "ff4444"
    elseif not selfBuffsUnknown and not selfHasAura and (ks.RETRIBUTION or ks.DEVOTION or ks.CONCENTRATION or ks.SANCTITY) then
        local auraPref = (myRole == "HEAL") and { "CONCENTRATION", "DEVOTION", "RETRIBUTION", "SHADOW_RES", "FIRE_RES", "FROST_RES" }
            or ((myRole == "TANK") and { "RETRIBUTION", "DEVOTION", "CONCENTRATION", "FIRE_RES", "SHADOW_RES", "FROST_RES" }
            or { "SANCTITY", "RETRIBUTION", "DEVOTION", "CONCENTRATION", "SHADOW_RES", "FIRE_RES", "FROST_RES" })
        local recA = nil
        for _, ak in ipairs(auraPref) do
            if ks[ak] and not otherPallyAuras[ak] then
                recA = ks[ak].name
                break
            end
        end
        if not recA then
            for _, ak in ipairs(auraPref) do
                if ks[ak] then recA = ks[ak].name; break end
            end
        end
        alertTxt = string.format("INGEN EGEN AURA AKTIV! Slå på %s!", recA or "Aura")
        alertCol = "ff5555"
    elseif criticalLowMember then
        local lohReady = ks.LAY_ON_HANDS and (GetSpellCooldownLeft(ks.LAY_ON_HANDS.spellID) <= 0)
        local bopReady = ks.BOP and (GetSpellCooldownLeft(ks.BOP.spellID) <= 0) and (criticalLowMember.role ~= "TANK")
        local tool = lohReady and "Lay on Hands" or (bopReady and "Ctrl+klick = BoP" or "Snabb Heal / Stun")
        alertTxt = string.format("KRIS: %s %d%% HP! -> %s!", criticalLowMember.name, criticalLowMember.hpPct, tool)
        alertCol = "ff4444"
    elseif aggroVictim then
        local bopReady = ks.BOP and (GetSpellCooldownLeft(ks.BOP.spellID) <= 0)
        alertTxt = bopReady
            and string.format("AGGRO PÅ %s! -> Ctrl+klicka raden för BoP!", aggroVictim.name)
            or string.format("AGGRO PÅ %s! -> Stuna med Hammer of Justice / Target Dummy!", aggroVictim.name)
        alertCol = "ff66aa"
    elseif interruptSpell then
        alertTxt = interruptSpell
        alertCol = "66ddff"
    elseif dispelTarget then
        alertTxt = string.format("DISPEL %s (%s) -> Shift+klicka raden!", dispelTarget.name, dispelTarget.dtype)
        alertCol = "55ff99"
    elseif snareTarget and ks.FREEDOM and GetSpellCooldownLeft(ks.FREEDOM.spellID) <= 0 then
        alertTxt = string.format("%s sitter fast! -> Alt+klicka för Freedom!", snareTarget.name)
        alertCol = "ffbb44"
    elseif not selfBuffsUnknown and inCombat and (myRole == "RET" or myRole == "TANK") and not selfHasSeal then
        local recS = (myRole == "TANK")
            and (ks.SOW and "Seal of Righteousness / Wisdom" or "Seal of Righteousness")
            or (ks.SOC and "Seal of Command" or "Seal of Righteousness")
        alertTxt = "INGEN SEAL AKTIV! Lägg på " .. recS .. "!"
        alertCol = "ffd166"
    elseif not inCombat and inGroup and healerLowManaPct then
        alertTxt = string.format("VÄNTA PULL! Healer (%s) har %d%% mana!", healerLowManaName or "Healer", healerLowManaPct)
        alertCol = "ffaa44"
    elseif not inCombat and missingBlessingCount > 0 then
        alertTxt = string.format("%d grupp-blessing saknas/går ut – klicka i listan nedan!", missingBlessingCount)
        alertCol = "ffd166"
    elseif inCombat and ks.EXORCISM and GetSpellCooldownLeft(ks.EXORCISM.spellID) <= 0 and UnitCreatureType then
        local okCT, cType = pcall(UnitCreatureType, "target")
        if okCT and cType and not IsSecret(cType) and (cType == "Undead" or cType == "Demon") then
            alertTxt = string.format("%s-mål -> Exorcism redo!", cType)
            alertCol = "ffee77"
        end
    end

    if not alertTxt then
        local auraShort = selfBuffsUnknown and "Strid" or (selfAuraName and string.gsub(selfAuraName, " Aura$", "") or "Aura OK")
        local sealShort = selfHasSeal and string.format(" | %s (%ds)", string.gsub(selfSealName or "Seal", "^Seal of ", "So"), math.floor(selfSealLeft + 0.5)) or ""
        alertTxt = string.format("Redo (%s)%s", auraShort, sealShort)
        alertCol = "44dd66"
    end

    Combat.activeAlert = { text = alertTxt, color = alertCol }
    return rows
end
