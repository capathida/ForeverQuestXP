-- Lightweight World of Warcraft (Forever / Lua 5.1) API mock harness for unit tests & benchmarks.
local M = {}

local PROTECTED_METHODS = {
    Show = true,
    Hide = true,
    SetShown = true,
    SetAttribute = true,
    SetSize = true,
    SetWidth = true,
    SetHeight = true,
    ClearAllPoints = true,
    SetPoint = true,
    StartMoving = true,
    StopMovingOrSizing = true,
}

local function makeWidget(parent, state, template, name)
    local isProtected = (type(template) == "string" and string.find(template, "SecureActionButtonTemplate", 1, true) ~= nil)
    local widget = {
        _name = name,
        _shown = false,
        _parent = parent,
        _isProtected = isProtected,
        _hasProtectedChild = false,
        _attrs = {},
        _scripts = {},
        _events = {},
        _text = "",
        _width = 100,
        _height = 100,
        _value = 0,
        _min = 0,
        _max = 100,
        _points = {},
    }

    if isProtected then
        local anc = parent
        while anc and anc ~= _G.UIParent and anc ~= _G.WorldFrame do
            anc._hasProtectedChild = true
            anc = anc._parent
        end
    end

    local function checkLockdown(self, method)
        if not state or not state.inCombat then return end
        local blocked = (PROTECTED_METHODS[method] and (self._isProtected or self._hasProtectedChild))
            or (method == "SetPropagateKeyboardInput")
        if blocked then
            state.blockedActions[#state.blockedActions + 1] = {
                method = method,
                name = self._name or "<anon>",
            }
            if state.strictCombatLockdown then
                error("ADDON_ACTION_BLOCKED: " .. tostring(method) .. " on " .. tostring(self._name or "<anon>") .. " during InCombatLockdown", 3)
            end
        end
    end

    local mt
    mt = {
        __index = function(self, key)
            if key == "Show" then return function(w) checkLockdown(w, "Show"); w._shown = true end end
            if key == "Hide" then return function(w) checkLockdown(w, "Hide"); w._shown = false end end
            if key == "IsShown" then return function(w) return w._shown end end
            if key == "GetParent" then return function(w) return w._parent end end
            if key == "SetShown" then return function(w, v) checkLockdown(w, "SetShown"); w._shown = not not v end end
            if key == "SetAttribute" then return function(w, k, v) checkLockdown(w, "SetAttribute"); w._attrs[k] = v end end
            if key == "GetAttribute" then return function(w, k) return w._attrs[k] end end
            if key == "SetScript" then return function(w, ev, fn) w._scripts[ev] = fn end end
            if key == "GetScript" then return function(w, ev) return w._scripts[ev] end end
            if key == "RegisterEvent" then return function(w, ev) w._events[ev] = true end end
            if key == "UnregisterEvent" then return function(w, ev) w._events[ev] = nil end end
            if key == "SetText" then return function(w, t) w._text = tostring(t or "") end end
            if key == "GetText" then return function(w) return w._text end end
            if key == "SetSize" then return function(w, width, height) checkLockdown(w, "SetSize"); w._width = width; w._height = height end end
            if key == "SetWidth" then return function(w, width) checkLockdown(w, "SetWidth"); w._width = width end end
            if key == "SetHeight" then return function(w, height) checkLockdown(w, "SetHeight"); w._height = height end end
            if key == "GetWidth" then return function(w) return w._width end end
            if key == "GetHeight" then return function(w) return w._height end end
            if key == "ClearAllPoints" then return function(w) checkLockdown(w, "ClearAllPoints"); w._points = {} end end
            if key == "SetPoint" then return function(w, ...) checkLockdown(w, "SetPoint"); w._points[#w._points + 1] = { ... } end end
            if key == "StartMoving" then return function(w) checkLockdown(w, "StartMoving") end end
            if key == "StopMovingOrSizing" then return function(w) checkLockdown(w, "StopMovingOrSizing") end end
            if key == "SetPropagateKeyboardInput" then return function(w, v) checkLockdown(w, "SetPropagateKeyboardInput"); w._propagateKey = v end end
            if key == "EnableKeyboard" then return function(w, v) w._keyboardEnabled = v end end
            if key == "SetMinMaxValues" then return function(w, a, b) w._min = a; w._max = b end end
            if key == "SetValue" then return function(w, v) w._value = v end end
            if key == "GetValue" then return function(w) return w._value end end
            if key == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
            if key == "GetCenter" then return function() return 500, 500 end end
            if key == "GetEffectiveScale" then return function() return 1.0 end end
            if key == "GetNumLines" then return function() return 0 end end
            if key == "CreateFontString" or key == "CreateTexture" then
                return function() return makeWidget(nil, state) end
            end
            return function() return nil end
        end,
    }
    setmetatable(widget, mt)
    return widget
end

local SECRET_SENTINEL = {}

local function makeSecret(val)
    local box = { [SECRET_SENTINEL] = true, _raw = val }
    local function forbid(op)
        return function()
            error("attempt to perform " .. op .. " on a secret value (WoW Forever 1.60.1 mock)", 2)
        end
    end
    setmetatable(box, {
        __add = forbid("arithmetic (+)"),
        __sub = forbid("arithmetic (-)"),
        __mul = forbid("arithmetic (*)"),
        __div = forbid("arithmetic (/)"),
        __mod = forbid("arithmetic (%)"),
        __pow = forbid("arithmetic (^)"),
        __unm = forbid("unary minus"),
        __lt = forbid("comparison (<)"),
        __le = forbid("comparison (<=)"),
        __eq = forbid("equality (==)"),
        __index = forbid("index access"),
        __newindex = forbid("index assignment"),
        __call = forbid("call"),
        __tostring = function() return "<secret:" .. tostring(val) .. ">" end,
        __concat = function(a, b) return makeSecret(tostring(a) .. tostring(b)) end,
    })
    return box
end

local function isSecret(v)
    return type(v) == "table" and rawget(v, SECRET_SENTINEL) == true
end

M.secretwrap = makeSecret
M.issecretvalue = isSecret

function M.install(opts)
    opts = opts or {}
    local state = {
        now = opts.now or 1700000000,
        hiTime = opts.hiTime or 100.0,
        level = opts.level or 25,
        xp = opts.xp or 1000,
        xpMax = opts.xpMax or 20000,
        inCombat = opts.inCombat or false,
        strictCombatLockdown = opts.strictCombatLockdown or false,
        blockedActions = {},
        inGroup = opts.inGroup or false,
        groupMembers = opts.groupMembers or 0,
        secretRestrictions = opts.secretRestrictions or false,
        secretAuras = opts.secretAuras or false,
        secretCooldowns = opts.secretCooldowns or false,
        secretIdentity = opts.secretIdentity or false,
        secretMap = opts.secretMap or false,
        secretAuraMode = opts.secretAuraMode or "error", -- "error" | "table"
        unitBuffs = opts.unitBuffs or {},
        itemCounts = opts.itemCounts or {},
        mapID = opts.mapID or 1429,
        posX = opts.posX or 0.5,
        posY = opts.posY or 0.5,
        zone = opts.zone or "Elwynn Forest",
        subZone = opts.subZone or "Goldshire",
        classEN = opts.classEN or "PALADIN",
        raceEN = opts.raceEN or "Human",
        faction = opts.faction or "Alliance",
        name = opts.name or "Testpaladin",
        realm = opts.realm or "Forever",
        money = opts.money or 123456,
        messages = {},
        timers = {},
    }

    local function maybeSecret(v, flag)
        if state.secretRestrictions or flag then
            return makeSecret(v)
        end
        return v
    end

    _G.ForeverQuestXPDB = nil
    _G.ForeverQuestXPCharDB = nil
    _G.SlashCmdList = {}
    _G.UISpecialFrames = {}
    _G.BackdropTemplateMixin = {}
    _G.UIParent = makeWidget(nil, state, nil, "UIParent")
    _G.WorldFrame = makeWidget(nil, state, nil, "WorldFrame")
    _G.Minimap = makeWidget(nil, state, nil, "Minimap")
    _G.GameTooltip = makeWidget(nil, state, nil, "GameTooltip")
    _G.BOOKTYPE_SPELL = "spell"
    _G.NUM_BAG_SLOTS = 4
    _G.WOW_PROJECT_MAINLINE = 1
    _G.WOW_PROJECT_ID = 1
    _G.RAID_CLASS_COLORS = {
        PALADIN = { r = 0.96, g = 0.55, b = 0.73 },
        WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
        MAGE = { r = 0.41, g = 0.80, b = 0.94 },
        PRIEST = { r = 1.00, g = 1.00, b = 1.00 },
    }
    _G.Enum = {
        ItemClass = { Weapon = 2, Armor = 4 },
        ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4 },
    }

    _G.DEFAULT_CHAT_FRAME = {
        AddMessage = function(_, msg)
            state.messages[#state.messages + 1] = msg
        end,
    }

    _G.CreateFrame = function(_, name, parent, template)
        return makeWidget(parent, state, template, name)
    end

    _G.GetBuildInfo = function()
        return "1.60.1", "70338", "Nov 4 2026", 16001
    end
    _G.time = function() return state.now end
    _G.date = os.date
    _G.GetTime = function() return state.hiTime end
    _G.InCombatLockdown = function() return state.inCombat end
    _G.UnitAffectingCombat = function() return state.inCombat end
    _G.UnitLevel = function() return state.level end
    _G.UnitXP = function() return state.xp end
    _G.UnitXPMax = function() return state.xpMax end
    _G.UnitName = function(unit)
        local n = (unit == "player" or not unit) and state.name or ("Member_" .. tostring(unit))
        return maybeSecret(n, state.secretIdentity)
    end
    _G.GetRealmName = function() return state.realm end
    _G.UnitClass = function(unit)
        local c = (unit == "player" or not unit) and state.classEN or "PRIEST"
        return maybeSecret(c, state.secretIdentity), maybeSecret(c, state.secretIdentity), maybeSecret(2, state.secretIdentity)
    end
    _G.UnitRace = function()
        return maybeSecret(state.raceEN, state.secretIdentity), maybeSecret(state.raceEN, state.secretIdentity), maybeSecret(1, state.secretIdentity)
    end
    _G.UnitFactionGroup = function()
        return maybeSecret(state.faction, state.secretIdentity), maybeSecret(state.faction, state.secretIdentity)
    end
    _G.UnitGUID = function(unit)
        local g = (unit == "npc") and "Creature-0-1234-0-56-12345-0000123456" or "Player-1234-00000001"
        return maybeSecret(g, state.secretIdentity)
    end
    _G.UnitGroupRolesAssigned = function()
        return maybeSecret("HEALER", state.secretIdentity)
    end
    _G.UnitCreatureType = function()
        return maybeSecret("Undead", state.secretIdentity)
    end
    _G.UnitExists = function(u)
        if u == "player" then return true end
        if u == "target" and state.hasTarget then return true end
        if state.inGroup and type(u) == "string" and string.find(u, "^party%d$") then
            local idx = tonumber(string.match(u, "%d")) or 99
            return idx <= state.groupMembers
        end
        return false
    end
    _G.UnitCanAttack = function() return state.hasTarget and true or false end
    _G.UnitIsUnit = function(a, b) return a == b end
    _G.UnitHealth = function() return maybeSecret(1000, false) end
    _G.UnitHealthMax = function() return maybeSecret(1000, false) end
    _G.UnitPower = function() return maybeSecret(800, false) end
    _G.UnitPowerMax = function() return maybeSecret(1000, false) end
    _G.UnitPowerType = function() return maybeSecret(0, false), maybeSecret("MANA", false) end
    _G.UnitThreatSituation = function() return maybeSecret(2, false) end
    _G.UnitAttackSpeed = function() return maybeSecret(3.4, false), nil end
    _G.UnitCastingInfo = function()
        if not state.hasTarget then return nil end
        return maybeSecret("Shadow Bolt", state.secretIdentity), nil, nil, nil, nil, nil, nil, maybeSecret(false, state.secretIdentity)
    end
    _G.UnitChannelInfo = function() return nil end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.UnitIsConnected = function() return true end
    _G.GetRealZoneText = function() return state.zone end
    _G.GetSubZoneText = function() return state.subZone end
    _G.GetBindLocation = function() return "Stormwind City" end
    _G.GetMoney = function() return state.money end
    _G.IsInGroup = function() return state.inGroup end
    _G.GetNumGroupMembers = function() return state.inGroup and (state.groupMembers + 1) or 0 end
    _G.GetNumSubgroupMembers = function() return state.inGroup and state.groupMembers or 0 end
    _G.GetNumQuestLogEntries = function() return 0, 0 end
    _G.GetQuestsCompleted = function() return {} end
    _G.IsQuestFlaggedCompleted = function() return false end
    _G.GetItemCount = function(itemID) return state.itemCounts[itemID] or 0 end
    _G.GetContainerNumSlots = function() return 0 end
    _G.GetInventoryItemLink = function() return nil end
    _G.GetNumSkillLines = function() return 0 end
    _G.IsShiftKeyDown = function() return false end
    _G.IsAddOnLoaded = function() return false end
    _G.issecretvalue = isSecret
    _G.issecrettable = function(v) return type(v) == "table" and isSecret(v) end
    _G.canaccessvalue = function(v) return not isSecret(v) end
    _G.secretwrap = makeSecret
    _G.securecall = function(fn, ...) return fn(...) end
    _G.StaticPopup_Visible = function() return nil end

    _G.C_Secrets = {
        HasSecretRestrictions = function() return state.secretRestrictions end,
        ShouldAurasBeSecret = function() return state.secretAuras or state.secretRestrictions end,
        ShouldCooldownsBeSecret = function() return state.secretCooldowns or state.secretRestrictions end,
        ShouldUnitIdentityBeSecret = function() return state.secretIdentity or state.secretRestrictions end,
    }

    _G.C_UnitAuras = {
        GetBuffDataByIndex = function(unit, index)
            if state.secretAuras or state.secretRestrictions then
                if state.secretAuraMode == "table" then
                    return makeSecret({ name = "Secret Buff" })
                end
                error("Attempted to access secret aura data (WoW Forever 1.60.1 mock)")
            end
            local list = state.unitBuffs[unit]
            return list and list[index] or nil
        end,
        GetDebuffDataByIndex = function()
            if state.secretAuras or state.secretRestrictions then
                if state.secretAuraMode == "table" then
                    return makeSecret({ name = "Secret Debuff" })
                end
                error("Attempted to access secret aura data (WoW Forever 1.60.1 mock)")
            end
            return nil
        end,
    }

    _G.C_Spell = {
        GetSpellCooldown = function()
            if state.secretCooldowns or state.secretRestrictions then
                return { startTime = makeSecret(state.hiTime - 2), duration = makeSecret(10), isEnabled = true }
            end
            return { startTime = 0, duration = 0, isEnabled = true }
        end,
    }

    _G.C_Timer = {
        After = function(delay, fn)
            state.timers[#state.timers + 1] = { delay = delay, fn = fn }
        end,
        NewTicker = function(_, fn)
            return { Cancel = function() end, _fn = fn }
        end,
    }

    _G.C_Map = {
        GetBestMapForUnit = function()
            return state.secretMapID and makeSecret(state.mapID) or state.mapID
        end,
        GetPlayerMapPosition = function()
            local px = state.secretMap and makeSecret(state.posX) or state.posX
            local py = state.secretMap and makeSecret(state.posY) or state.posY
            return {
                GetXY = function() return px, py end,
                x = px,
                y = py,
            }
        end,
        GetMapInfo = function(id)
            return { mapID = id, name = state.zone }
        end,
        GetWorldPosFromMapPos = function(mapID, vec)
            -- Deterministic synthetic world coordinates (1000x1000 yard map)
            local x = (vec and vec.x or 0.5) * 1000
            local y = (vec and vec.y or 0.5) * 1000
            return 0, { x = x, y = y, GetXY = function() return x, y end }
        end,
    }

    _G.CreateVector2D = function(x, y)
        return { x = x, y = y, GetXY = function() return x, y end }
    end

    _G.C_QuestLog = {
        GetAllCompletedQuestIDs = function() return {} end,
        IsQuestFlaggedCompleted = function() return false end,
        GetTitleForQuestID = function() return nil end,
        RequestLoadQuestByID = function() end,
    }

    _G.C_Container = {
        GetContainerNumSlots = function() return 0 end,
        GetContainerItemInfo = function() return nil end,
        GetContainerItemLink = function() return nil end,
        GetItemCooldown = function()
            if state.secretCooldowns or state.secretRestrictions then
                return makeSecret(state.hiTime - 5), makeSecret(1800), 1
            end
            return 0, 0, 1
        end,
    }

    _G.C_AddOns = {
        IsAddOnLoaded = function() return false end,
    }

    return state
end

function M.parseToc(tocPath)
    local path = tocPath or "ForeverQuestXP.toc"
    local fh, err = io.open(path, "r")
    if not fh then
        error("Failed to open TOC file '" .. tostring(path) .. "': " .. tostring(err))
    end
    local files = {}
    for raw in fh:lines() do
        local line = raw:gsub("\r$", ""):match("^%s*(.-)%s*$")
        if line ~= "" and line:sub(1, 1) ~= "#" then
            local normalized = line:gsub("\\", "/")
            if normalized:lower():match("%.lua$") then
                files[#files + 1] = normalized
            end
        end
    end
    fh:close()
    return files
end

function M.loadAddon(files)
    local ns = {}
    for _, path in ipairs(files) do
        local chunk, err = loadfile(path)
        if not chunk then
            error("Failed to compile " .. path .. ": " .. tostring(err))
        end
        chunk("ForeverQuestXP", ns)
    end
    return ns
end

function M.loadAddonFromToc(tocPath)
    return M.loadAddon(M.parseToc(tocPath))
end

return M
