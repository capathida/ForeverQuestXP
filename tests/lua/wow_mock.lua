-- Lightweight World of Warcraft (Forever / Lua 5.1) API mock harness for unit tests & benchmarks.
local M = {}

local function makeWidget()
    local widget = {
        _shown = false,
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

    local mt
    mt = {
        __index = function(self, key)
            if key == "Show" then return function() self._shown = true end end
            if key == "Hide" then return function() self._shown = false end end
            if key == "IsShown" then return function() return self._shown end end
            if key == "SetShown" then return function(_, v) self._shown = not not v end end
            if key == "SetAttribute" then return function(_, k, v) self._attrs[k] = v end end
            if key == "GetAttribute" then return function(_, k) return self._attrs[k] end end
            if key == "SetScript" then return function(_, ev, fn) self._scripts[ev] = fn end end
            if key == "GetScript" then return function(_, ev) return self._scripts[ev] end end
            if key == "RegisterEvent" then return function(_, ev) self._events[ev] = true end end
            if key == "UnregisterEvent" then return function(_, ev) self._events[ev] = nil end end
            if key == "SetText" then return function(_, t) self._text = tostring(t or "") end end
            if key == "GetText" then return function() return self._text end end
            if key == "SetSize" then return function(_, w, h) self._width = w; self._height = h end end
            if key == "SetWidth" then return function(_, w) self._width = w end end
            if key == "SetHeight" then return function(_, h) self._height = h end end
            if key == "GetWidth" then return function() return self._width end end
            if key == "GetHeight" then return function() return self._height end end
            if key == "SetMinMaxValues" then return function(_, a, b) self._min = a; self._max = b end end
            if key == "SetValue" then return function(_, v) self._value = v end end
            if key == "GetValue" then return function() return self._value end end
            if key == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
            if key == "GetCenter" then return function() return 500, 500 end end
            if key == "GetEffectiveScale" then return function() return 1.0 end end
            if key == "GetNumLines" then return function() return 0 end end
            if key == "CreateFontString" or key == "CreateTexture" then
                return function() return makeWidget() end
            end
            return function() return nil end
        end,
    }
    setmetatable(widget, mt)
    return widget
end

function M.install(opts)
    opts = opts or {}
    local state = {
        now = opts.now or 1700000000,
        hiTime = opts.hiTime or 100.0,
        level = opts.level or 25,
        xp = opts.xp or 1000,
        xpMax = opts.xpMax or 20000,
        inCombat = opts.inCombat or false,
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

    _G.ForeverQuestXPDB = nil
    _G.ForeverQuestXPCharDB = nil
    _G.SlashCmdList = {}
    _G.UISpecialFrames = {}
    _G.BackdropTemplateMixin = {}
    _G.UIParent = makeWidget()
    _G.WorldFrame = makeWidget()
    _G.Minimap = makeWidget()
    _G.GameTooltip = makeWidget()
    _G.BOOKTYPE_SPELL = "spell"
    _G.NUM_BAG_SLOTS = 4
    _G.RAID_CLASS_COLORS = {
        PALADIN = { r = 0.96, g = 0.55, b = 0.73 },
        WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
        MAGE = { r = 0.41, g = 0.80, b = 0.94 },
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

    _G.CreateFrame = function()
        return makeWidget()
    end

    _G.time = function() return state.now end
    _G.date = os.date
    _G.GetTime = function() return state.hiTime end
    _G.InCombatLockdown = function() return state.inCombat end
    _G.UnitAffectingCombat = function() return state.inCombat end
    _G.UnitLevel = function() return state.level end
    _G.UnitXP = function() return state.xp end
    _G.UnitXPMax = function() return state.xpMax end
    _G.UnitName = function() return state.name end
    _G.GetRealmName = function() return state.realm end
    _G.UnitClass = function() return state.classEN, state.classEN, 2 end
    _G.UnitRace = function() return state.raceEN, state.raceEN, 1 end
    _G.UnitFactionGroup = function() return state.faction, state.faction end
    _G.UnitExists = function(u) return u == "player" end
    _G.UnitIsUnit = function(a, b) return a == b end
    _G.UnitHealth = function() return 1000 end
    _G.UnitHealthMax = function() return 1000 end
    _G.UnitPower = function() return 800 end
    _G.UnitPowerMax = function() return 1000 end
    _G.UnitPowerType = function() return 0, "MANA" end
    _G.UnitAttackSpeed = function() return 3.4, nil end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.UnitIsConnected = function() return true end
    _G.GetRealZoneText = function() return state.zone end
    _G.GetSubZoneText = function() return state.subZone end
    _G.GetBindLocation = function() return "Stormwind City" end
    _G.GetMoney = function() return state.money end
    _G.IsInGroup = function() return false end
    _G.GetNumGroupMembers = function() return 0 end
    _G.GetNumSubgroupMembers = function() return 0 end
    _G.GetNumQuestLogEntries = function() return 0, 0 end
    _G.GetQuestsCompleted = function() return {} end
    _G.IsQuestFlaggedCompleted = function() return false end
    _G.GetItemCount = function() return 0 end
    _G.GetContainerNumSlots = function() return 0 end
    _G.GetInventoryItemLink = function() return nil end
    _G.GetNumSkillLines = function() return 0 end
    _G.IsShiftKeyDown = function() return false end
    _G.IsAddOnLoaded = function() return false end
    _G.issecretvalue = function() return false end
    _G.securecall = function(fn, ...) return fn(...) end
    _G.StaticPopup_Visible = function() return nil end

    _G.C_Timer = {
        After = function(delay, fn)
            state.timers[#state.timers + 1] = { delay = delay, fn = fn }
        end,
        NewTicker = function(_, fn)
            return { Cancel = function() end, _fn = fn }
        end,
    }

    _G.C_Map = {
        GetBestMapForUnit = function() return state.mapID end,
        GetPlayerMapPosition = function()
            return {
                GetXY = function() return state.posX, state.posY end,
                x = state.posX,
                y = state.posY,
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
    }

    _G.C_AddOns = {
        IsAddOnLoaded = function() return false end,
    }

    return state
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

return M
