#!/usr/bin/env lua5.1
-- ForeverQuestXP Level 2: Lua 5.1 Unit & Regression Test Suite

package.path = "tests/lua/?.lua;" .. package.path
local wow = require("wow_mock")

local junitPath = os.getenv("LUA_JUNIT_XML")
if type(arg) == "table" then
    local i = 1
    while i <= #arg do
        local a = arg[i]
        if a == "--junit-xml" and arg[i + 1] then
            junitPath = arg[i + 1]
            i = i + 2
        elseif type(a) == "string" and a:sub(1, 12) == "--junit-xml=" then
            junitPath = a:sub(13)
            i = i + 1
        else
            i = i + 1
        end
    end
end

local passed = 0
local failed = 0
local failures = {}
local results = {}
local suiteStartClock = os.clock()

local function xmlEscape(str)
    local s = tostring(str or "")
    s = s:gsub("&", "&amp;")
    s = s:gsub("<", "&lt;")
    s = s:gsub(">", "&gt;")
    s = s:gsub('"', "&quot;")
    s = s:gsub("'", "&apos;")
    -- Strip XML-illegal ASCII control chars except tab/LF/CR
    s = s:gsub("[%z\1-\8\11\12\14-\31]", "")
    return s
end

local function deriveClassname(testName)
    local prefix = tostring(testName or ""):match("^([^:]+):")
    if prefix and #prefix > 0 then
        local cleaned = prefix:gsub("[^%w_.-]+", ""):gsub("^%.+", ""):gsub("%.+$", "")
        if #cleaned > 0 then
            return "Lua." .. cleaned
        end
    end
    return "Lua.General"
end

local function writeJunitXml(path)
    local fh, err = io.open(path, "w")
    if not fh then
        io.stderr:write("Failed to open JUnit XML output path '" .. tostring(path) .. "': " .. tostring(err) .. "\n")
        return false
    end
    local totalTime = math.max(0, os.clock() - suiteStartClock)
    local totalTests = passed + failed
    fh:write('<?xml version="1.0" encoding="UTF-8"?>\n')
    fh:write(string.format(
        '<testsuites name="ForeverQuestXP Lua 5.1" tests="%d" failures="%d" errors="0" skipped="0" time="%.6f">\n',
        totalTests, failed, totalTime
    ))
    fh:write(string.format(
        '  <testsuite name="ForeverQuestXP Lua 5.1" tests="%d" failures="%d" errors="0" skipped="0" time="%.6f">\n',
        totalTests, failed, totalTime
    ))
    for _, res in ipairs(results) do
        local attrs = string.format(
            'classname="%s" name="%s" time="%.6f"',
            xmlEscape(res.classname),
            xmlEscape(res.name),
            res.duration
        )
        if res.ok then
            fh:write('    <testcase ' .. attrs .. ' />\n')
        else
            local errMsg = tostring(res.err or "Test failed")
            fh:write('    <testcase ' .. attrs .. '>\n')
            fh:write(string.format('      <failure message="%s">%s</failure>\n', xmlEscape(errMsg), xmlEscape(errMsg)))
            fh:write('    </testcase>\n')
        end
    end
    fh:write('  </testsuite>\n')
    fh:write('</testsuites>\n')
    fh:close()
    return true
end

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s (expected %s, got %s)", msg or "assertEq failed", tostring(expected), tostring(actual)), 2)
    end
end

local function assertNear(actual, expected, eps, msg)
    if type(actual) ~= "number" or math.abs(actual - expected) > (eps or 1e-6) then
        error(string.format("%s (expected ~%s, got %s)", msg or "assertNear failed", tostring(expected), tostring(actual)), 2)
    end
end

local function assertTrue(cond, msg)
    if not cond then
        error(msg or "expected truthy value", 2)
    end
end

local function test(name, fn)
    local t0 = os.clock()
    local ok, err = pcall(fn)
    local elapsed = math.max(0, os.clock() - t0)
    results[#results + 1] = {
        name = name,
        classname = deriveClassname(name),
        duration = elapsed,
        ok = ok,
        err = ok and nil or tostring(err),
    }
    if ok then
        passed = passed + 1
        io.write("  [PASS] " .. name .. "\n")
    else
        failed = failed + 1
        failures[#failures + 1] = { name = name, err = tostring(err) }
        io.write("  [FAIL] " .. name .. " -> " .. tostring(err) .. "\n")
    end
end

local ADDON_FILES = wow.parseToc("ForeverQuestXP.toc")

print("=== ForeverQuestXP Lua 5.1 Unit & Regression Tests ===")

test("TOC parser loads ordered addon Lua list from ForeverQuestXP.toc", function()
    assertTrue(#ADDON_FILES >= 7, "expected at least 7 Lua files in TOC")
    for _, rel in ipairs(ADDON_FILES) do
        assertTrue(rel:find("\\", 1, true) == nil, "TOC path normalized to forward slashes: " .. rel)
        assertTrue(rel:lower():match("%.lua$") ~= nil, "TOC entry is .lua: " .. rel)
    end
end)

test("All TOC Lua modules compile and load cleanly with mocked WoW API", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    assertEq(ns.ADDON_NAME, "ForeverQuestXP", "ADDON_NAME")
    assertTrue(type(ns.VERSION) == "string" and #ns.VERSION > 0, "VERSION non-empty")
    assertTrue(type(ns.API) == "table", "ns.API table")
    assertTrue(type(ns.DB) == "table", "ns.DB table")
    assertTrue(type(ns.Collector) == "table", "ns.Collector table")
    assertTrue(type(ns.Gear) == "table", "ns.Gear table")
    assertTrue(type(ns.Professions) == "table", "ns.Professions table")
    assertTrue(type(ns.Combat) == "table", "ns.Combat table")
    assertTrue(type(ns.HUD) == "table", "ns.HUD table")
    assertTrue(type(ns.UI) == "table", "ns.UI table")
    assertTrue(type(_G.SlashCmdList["FOREVERQUESTXP"]) == "function", "Slash command registered")
end)

test("Core: InitSavedVariables populates globalDB and charDB defaults safely", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    assertTrue(type(ns.globalDB) == "table", "globalDB initialized")
    assertTrue(type(ns.globalDB.questCache) == "table", "questCache table")
    assertTrue(type(ns.globalDB.settings) == "table", "settings table")
    assertTrue(type(ns.charDB) == "table", "charDB initialized")
    assertEq(ns.globalDB, _G.ForeverQuestXPDB, "globalDB points to ForeverQuestXPDB")
    assertEq(ns.charDB, _G.ForeverQuestXPCharDB, "charDB points to ForeverQuestXPCharDB")
end)

test("Core: FormatNumber formats Swedish thousand separators", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    assertEq(ns.FormatNumber(0), "0", "zero")
    assertEq(ns.FormatNumber(999), "999", "under 1000")
    assertEq(ns.FormatNumber(1250), "1 250", "thousands")
    assertEq(ns.FormatNumber(1234567), "1 234 567", "millions")
    assertEq(ns.FormatNumber(-42500), "-42 500", "negative")
    assertEq(ns.FormatNumber(nil), "0", "nil fallback")
end)

test("Core: GetXPDiffFactor follows Classic gray-quest decay curve", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    assertNear(ns.GetXPDiffFactor(20, 20), 1.0, 1e-6, "same level")
    assertNear(ns.GetXPDiffFactor(20, 25), 1.0, 1e-6, "diff +5 still 100%")
    assertNear(ns.GetXPDiffFactor(20, 26), 0.8, 1e-6, "diff +6 is 80%")
    assertNear(ns.GetXPDiffFactor(20, 27), 0.6, 1e-6, "diff +7 is 60%")
    assertNear(ns.GetXPDiffFactor(20, 28), 0.4, 1e-6, "diff +8 is 40%")
    assertNear(ns.GetXPDiffFactor(20, 29), 0.2, 1e-6, "diff +9 is 20%")
    assertNear(ns.GetXPDiffFactor(20, 35), 0.1, 1e-6, "deep gray is 10%")
end)

test("Core: GetXPDecayOnNextLevel detects decay cliff accurately", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)

    -- At playerLevel 25, questLevel 20 is diff=5 (100%); at level 26 it becomes diff=6 (80%)
    local willDecay, nextXP, xpLoss, curPct, nextPct = ns.GetXPDecayOnNextLevel(20, 25, 2000)
    assertTrue(willDecay, "should flag decay at diff 5 -> 6")
    assertEq(nextXP, 1600, "nextXP should be 80% of 2000")
    assertEq(xpLoss, 400, "xpLoss should be 400")
    assertEq(curPct, 100, "curPct")
    assertEq(nextPct, 80, "nextPct")

    -- Same level quest does not decay on next level
    local decaySame, _, lossSame = ns.GetXPDecayOnNextLevel(25, 25, 2000)
    assertTrue(not decaySame, "same-level quest should not decay")
    assertEq(lossSame, 0, "no loss")
end)

test("Core: ScaleQuestXP and EstimateQuestXP behave deterministically", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    assertEq(ns.ScaleQuestXP(1000, 20, 26), 800, "scaled 80%")
    assertEq(ns.ScaleQuestXP(0, 20, 20), 0, "zero xp")
    assertEq(ns.EstimateQuestXP(20, 20), 1550, "lv20 base xp")
    assertEq(ns.EstimateQuestXP(20, 26), 1240, "lv20 scaled at lv26")
    assertEq(ns.EstimateQuestXP(0, 20), 0, "invalid quest level")
end)

test("Core: GetDifficultyColor returns expected RGB tiers", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    local r, g, b = ns.GetDifficultyColor(30, 25) -- diff +5 -> red
    assertNear(r, 1.0, 1e-6, "red r")
    assertNear(g, 0.25, 1e-6, "red g")
    assertNear(b, 0.25, 1e-6, "red b")

    local gr, gg, gb = ns.GetDifficultyColor(10, 25) -- diff -15 -> gray
    assertNear(gr, 0.55, 1e-6, "gray r")
    assertNear(gg, 0.55, 1e-6, "gray g")
    assertNear(gb, 0.55, 1e-6, "gray b")
end)

test("Core: Travel speed, distance, and formatting helpers", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    assertTrue(ns.API.GetTravelSpeedYdsPerSec(20) < ns.API.GetTravelSpeedYdsPerSec(40), "mount speed at 40")
    assertTrue(ns.API.GetTravelSpeedYdsPerSec(40) < ns.API.GetTravelSpeedYdsPerSec(60), "epic mount speed at 60")

    local playerPos = ns.API.GetPlayerWorldPos()
    local dist, otherCont = ns.API.ComputeDistanceYards(playerPos, 1429, 0.8, 0.5)
    assertTrue(not otherCont, "same continent")
    assertNear(dist, 300, 1.0, "300 yards on synthetic 1000-yard map")

    assertTrue(type(ns.FormatDistance(350, false)) == "string", "FormatDistance returns string")
    assertTrue(type(ns.FormatTravelTime(125)) == "string", "FormatTravelTime returns string")
end)

test("Core: CacheQuestInfo & GetBestQuestName roundtrip", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.CacheQuestInfo(1234, "Test Quest Alpha", 22, "Duskwood", 1850, "test", 1431, 0.42, 0.61)
    assertEq(ns.GetBestQuestName(1234), "Test Quest Alpha", "cached quest title retrieved")
    assertEq(ns.globalDB.questCache[1234].xp, 1850, "cached quest xp stored")
end)

test("Gear: FormatMoney formats gold, silver, and copper tiers", function()
    wow.install()
    local ns = wow.loadAddon(ADDON_FILES)
    assertEq(ns.Gear.FormatMoney(123456), "12g 34s", "gold+silver format")
    assertEq(ns.Gear.FormatMoney(3456), "34s", "silver-only format")
    assertEq(ns.Gear.FormatMoney(56), "56c", "copper-only format")
    assertEq(ns.Gear.FormatMoney(0), "0c", "zero format")
end)

test("HUD: XP tracking records mob kills, quest turn-ins, reset, and undo", function()
    local st = wow.install({ level = 25, xp = 1000, xpMax = 20000, now = 1700000000, hiTime = 100.0 })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    ns.HUD.OnEnteringWorld()

    -- Mob kill: +250 XP
    st.now = st.now + 10
    st.hiTime = st.hiTime + 10.0
    st.xp = 1250
    ns.HUD.OnXPChanged()

    local m1 = ns.HUD.GetCurrentMetrics()
    assertEq(m1.totalXP, 250, "totalXP after mob kill")
    assertEq(m1.mobXP, 250, "mobXP after mob kill")
    assertEq(m1.mobKills, 1, "mobKills incremented")

    -- Quest turn-in where PLAYER_XP_UPDATE fires right before QUEST_TURNED_IN
    st.now = st.now + 20
    st.hiTime = st.hiTime + 20.0
    st.xp = 3250
    ns.HUD.OnXPChanged()
    st.hiTime = st.hiTime + 0.05
    ns.HUD.RecordQuestTurnInXP(2000)

    local m2 = ns.HUD.GetCurrentMetrics()
    assertEq(m2.totalXP, 2250, "totalXP after quest turn-in")
    assertEq(m2.questXP, 2000, "questXP reclassified from mobXP")
    assertEq(m2.mobXP, 250, "mobXP preserved")
    assertEq(m2.questsTurnedIn, 1, "questsTurnedIn incremented")

    -- Reset and undo
    ns.HUD.ResetSession()
    assertEq(ns.HUD.GetCurrentMetrics().totalXP, 0, "totalXP cleared after reset")
    assertTrue(ns.HUD.UndoReset(), "UndoReset succeeds")
    assertEq(ns.HUD.GetCurrentMetrics().totalXP, 2250, "totalXP restored after undo")
end)

test("HUD: Level-up rollover computes gained XP without negative drop", function()
    local st = wow.install({ level = 25, xp = 19500, xpMax = 20000, now = 1700000000, hiTime = 100.0 })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.HUD.OnEnteringWorld()

    -- Rollover before level updates (race condition guard -> must ignore drop)
    st.xp = 400
    ns.HUD.OnXPChanged()
    assertEq(ns.HUD.GetCurrentMetrics().totalXP, 0, "rollover race ignored until level updates")

    -- Now level increments to 26 -> gained = (20000 - 19500) + 400 = 900
    st.level = 26
    st.xpMax = 22000
    ns.HUD.OnXPChanged()
    assertEq(ns.HUD.GetCurrentMetrics().totalXP, 900, "level-up XP rollover computed accurately")
end)

test("Combat: SyncSecureButtons defers safely during InCombatLockdown", function()
    local st = wow.install({ inCombat = false, classEN = "PALADIN" })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.Combat.BuildFrame()
    assertTrue(ns.Combat.frame ~= nil and ns.Combat.frame.unitBtns ~= nil, "Combat frame & unitBtns built")

    st.inCombat = true
    ns.Combat._pendingSecureSync = false
    ns.Combat.SyncSecureButtons()
    assertTrue(ns.Combat._pendingSecureSync, "SyncSecureButtons flags _pendingSecureSync in combat")

    st.inCombat = false
    ns.Combat.SyncSecureButtons()
    assertTrue(not ns.Combat._pendingSecureSync, "SyncSecureButtons clears _pendingSecureSync out of combat")
end)

test("WoW Forever Secrets: Combat.EvaluateGroupAndState survives full secret restrictions & preserves prior selfState buffs", function()
    local st = wow.install({
        inCombat = false,
        inGroup = true,
        groupMembers = 2,
        classEN = "PALADIN",
        unitBuffs = {
            player = {
                { name = "Devotion Aura", duration = 0, expirationTime = 0, sourceUnit = "player", spellId = 465 },
                { name = "Righteous Fury", duration = 1800, expirationTime = 1900, sourceUnit = "player", spellId = 25780 },
                { name = "Seal of Righteousness", duration = 30, expirationTime = 130, sourceUnit = "player", spellId = 21084 },
            },
        },
    })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.Combat.knownSpells = {
        DEVOTION = { name = "Devotion Aura", spellID = 465 },
        RIGHTEOUS_FURY = { name = "Righteous Fury", spellID = 25780 },
        SOR = { name = "Seal of Righteousness", spellID = 21084 },
        EXORCISM = { name = "Exorcism", spellID = 879 },
        HOJ = { name = "Hammer of Justice", spellID = 853 },
        KINGS = { name = "Blessing of Kings", spellID = 20217 },
        MIGHT = { name = "Blessing of Might", spellID = 19740 },
    }

    -- Out of combat: reads player buffs cleanly
    ns.Combat.EvaluateGroupAndState()
    assertTrue(ns.Combat.selfState.hasAura, "selfState.hasAura detected out of combat")
    assertTrue(ns.Combat.selfState.hasRF, "selfState.hasRF detected out of combat")
    assertTrue(ns.Combat.selfState.hasSeal, "selfState.hasSeal detected out of combat")

    -- Enter restricted combat (simulates addonCombatRestrictionsForced=1 + secret identity/auras/cooldowns)
    st.inCombat = true
    st.hasTarget = true
    st.secretRestrictions = true
    st.secretIdentity = true
    st.secretAuraMode = "error"
    local rows1 = ns.Combat.EvaluateGroupAndState()
    assertEq(#rows1, 3, "EvaluateGroupAndState returns player + 2 party members under secret error mode")
    assertTrue(ns.Combat.selfState.hasAura, "selfState.hasAura preserved when auras are secret (error mode)")
    assertTrue(ns.Combat.selfState.hasRF, "selfState.hasRF preserved when auras are secret (error mode)")
    assertTrue(ns.Combat.selfState.hasSeal, "selfState.hasSeal preserved when auras are secret (error mode)")

    -- Also test when C_Secrets.ShouldAurasBeSecret returns false but C_UnitAuras returns a secret table
    st.secretRestrictions = false
    st.secretAuras = true
    st.secretAuraMode = "table"
    _G.C_Secrets.ShouldAurasBeSecret = function() return false end
    local rows2 = ns.Combat.EvaluateGroupAndState()
    assertEq(#rows2, 3, "EvaluateGroupAndState survives secret aura table return")
    assertTrue(ns.Combat.selfState.hasAura, "selfState.hasAura preserved on secret aura table")
end)

test("WoW Forever Secrets: Combat event callbacks survive secret unit/powerType/mana payloads", function()
    local st = wow.install({ inCombat = true, secretRestrictions = true, classEN = "PALADIN" })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.Combat.OnSpellCastSucceeded(wow.secretwrap("player"), nil, 19750)
    ns.Combat.OnUnitPowerUpdate(wow.secretwrap("player"), wow.secretwrap("MANA"))
    ns.Combat.OnUnitPowerUpdate("player", wow.secretwrap("MANA"))
    assertTrue(st.inCombat, "Combat event callbacks completed without throwing on secrets")
end)

test("WoW Forever Secrets: Gear.HandleLootMessage ignores secret CHAT_MSG_LOOT payloads safely", function()
    wow.install({ inCombat = true, secretRestrictions = true })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.Gear.HandleLootMessage(wow.secretwrap("You receive loot: |cff1eff00|Hitem:1234|h[Test Sword]|h|r."))
    assertTrue(true, "HandleLootMessage ignored secret chat string without throwing")
end)

test("WoW Forever Secrets: Collector.WriteMCPSnapshot & VerifyNpcDialog survive secret identity/GUID", function()
    wow.install({ inCombat = true, secretRestrictions = true, secretIdentity = true })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.Collector.WriteMCPSnapshot()
    assertTrue(type(ns.charDB.mcpSnapshotJSON) == "string" and #ns.charDB.mcpSnapshotJSON > 10, "MCP snapshot JSON written safely under secret restrictions")
    local verified = ns.Collector.VerifyNpcDialog("GOSSIP_SHOW")
    assertEq(verified, false, "VerifyNpcDialog returns false cleanly when NPC GUID is secret")
end)

test("WoW Forever Secrets: HUD & Gear helpers survive secret UnitClass/UnitRace", function()
    wow.install({ inCombat = true, secretRestrictions = true, secretIdentity = true })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.HUD.Update()
    ns.Gear.Scan()
    assertTrue(ns.Gear.summary ~= nil, "Gear.Scan completed cleanly under secret identity")
end)

test("Regression #7: Gear.OnAHResultsUpdate does not store Classic AH requiredLevel as itemLevel", function()
    wow.install({ level = 30, classEN = "PALADIN" })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    local requestedIDs = {}
    _G.C_Item = {
        RequestLoadItemDataByID = function(id)
            requestedIDs[id] = true
        end,
    }
    _G.GetItemInfoInstant = function(ref)
        local id = tonumber(ref) or tonumber(tostring(ref):match("item:(%d+)"))
        if id == 5001 or id == 5002 then
            return id, "Armor", "Mail", "INVTYPE_CHEST", 132624, 4, 3
        end
        return nil
    end
    _G.GetItemInfo = function()
        -- Simulerar ocachat föremål i Classic AH
        return nil
    end

    local origGetItemMeta = ns.DB.GetItemMeta
    ns.DB.GetItemMeta = function(id)
        if id == 5002 then
            return { ilvl = 31, reqLvl = 24, classID = 4, subClassID = 3 }
        end
        return nil
    end

    local listings = {
        -- 1:name, 2:tex, 3:count, 4:qual, 5:canUse, 6:level(reqLvl), 7..9:bid, 10:buyoutPrice, 11..16:meta, 17:itemId
        { "Uncached Mail Chest", nil, 1, 2, true, 25, nil, nil, nil, 5000, nil, nil, nil, nil, nil, nil, 5001 },
        { "Questie Meta Chest", nil, 1, 2, true, 24, nil, nil, nil, 4000, nil, nil, nil, nil, nil, nil, 5002 },
    }
    _G.GetNumAuctionItems = function() return #listings, #listings end
    _G.GetAuctionItemInfo = function(_, idx)
        local r = listings[idx]
        return r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[11], r[12], r[13], r[14], r[15], r[16], r[17]
    end
    _G.GetAuctionItemLink = function() return nil end

    ns.Gear.ahScan = {
        active = true,
        awaiting = true,
        index = 1,
        mode = "CLASSIC",
        queue = {
            {
                primarySlot = {
                    key = "CHEST",
                    label = "Bröst",
                    hasItem = false,
                    quality = 0,
                    effectiveIlvl = 0,
                    isArmor = true,
                    primaryArmor = 3,
                    equipLocs = { INVTYPE_CHEST = true },
                },
                slotKeys = { "CHEST" },
            },
        },
        resultsSummary = {},
    }

    ns.Gear.OnAHResultsUpdate("AUCTION_ITEM_LIST_UPDATE")
    ns.DB.GetItemMeta = origGetItemMeta

    local cache = ns.charDB.ahScanCache and ns.charDB.ahScanCache.CHEST
    assertTrue(cache ~= nil and type(cache.deals) == "table", "CHEST AH cache populated")

    local byID = {}
    for _, d in ipairs(cache.deals) do
        byID[d.itemID] = d
    end
    assertTrue(byID[5001] ~= nil, "uncached item stored in deals")
    assertEq(byID[5001].ilvl, 0, "requiredLevel (25) must never be stored as itemLevel")
    assertEq(byID[5001].minLvl, 25, "requiredLevel stored in minLvl")
    assertTrue(requestedIDs[5001] == true, "RequestLoadItemDataByID called for uncached item")

    assertTrue(byID[5002] ~= nil, "QuestieDB fallback item stored in deals")
    assertEq(byID[5002].ilvl, 31, "itemLevel populated from DB.GetItemMeta fallback")
    assertEq(byID[5002].minLvl, 24, "minLvl preserved from Classic AH level")
    assertTrue(not requestedIDs[5002], "RequestLoadItemDataByID skipped when DB.GetItemMeta provided ilvl")
end)

test("Regression #8 & #36: Combat strictly verifies player buff source and handles secret UnitIsUnit", function()
    local st = wow.install({
        inCombat = false,
        inGroup = false,
        classEN = "PALADIN",
        unitBuffs = {
            player = {
                { name = "Blessing of Might", duration = 300, expirationTime = 350, sourceUnit = nil, spellId = 19740 },
                { name = "Devotion Aura", duration = 0, expirationTime = 0, sourceUnit = nil, spellId = 465 },
            },
        },
    })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.Combat.knownSpells = {
        MIGHT = { name = "Blessing of Might", spellID = 19740 },
        KINGS = { name = "Blessing of Kings", spellID = 20217 },
        DEVOTION = { name = "Devotion Aura", spellID = 465 },
    }

    -- Solo med sourceUnit == nil (t.ex. buff från Paladin utanför gruppen) -> får aldrig antas vara egen
    local rowsNil = ns.Combat.EvaluateGroupAndState()
    assertEq(rowsNil[1].activeBlessingKey, nil, "nil sourceUnit blessing must not be treated as player's own")
    assertEq(ns.Combat.selfState.hasAura, false, "nil sourceUnit aura must not be treated as player's own")

    -- UnitIsUnit-alias som matchar 'player' -> räknas som egen buff
    _G.UnitIsUnit = function(a, b)
        return (a == "raid1" and b == "player") or (a == b)
    end
    st.unitBuffs.player = {
        { name = "Blessing of Kings", duration = 300, expirationTime = 350, sourceUnit = "raid1", spellId = 20217 },
        { name = "Devotion Aura", duration = 0, expirationTime = 0, sourceUnit = "raid1", spellId = 465 },
    }
    local rowsAlias = ns.Combat.EvaluateGroupAndState()
    assertEq(rowsAlias[1].activeBlessingKey, "KINGS", "UnitIsUnit alias matching player counts as own blessing")
    assertEq(ns.Combat.selfState.hasAura, true, "UnitIsUnit alias matching player counts as own aura")

    -- #36: UnitIsUnit returnerar conditionally secret boolean -> får ej kasta fel och ej antas vara egen
    _G.UnitIsUnit = function()
        return wow.secretwrap(true)
    end
    st.unitBuffs.player = {
        { name = "Blessing of Kings", duration = 300, expirationTime = 350, sourceUnit = "party1", spellId = 20217 },
        { name = "Devotion Aura", duration = 0, expirationTime = 0, sourceUnit = "party1", spellId = 465 },
    }
    local rowsSecret = ns.Combat.EvaluateGroupAndState()
    assertEq(rowsSecret[1].activeBlessingKey, nil, "secret UnitIsUnit return must not be treated as own blessing")
    assertEq(ns.Combat.selfState.hasAura, false, "secret UnitIsUnit return must not be treated as own aura")
end)

test("Regression #9: UI.ShareActiveDungeonQuests queues pushes with C_Timer.After and aborts safely in combat", function()
    local st = wow.install({ inGroup = true, groupMembers = 2, inCombat = false })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    local selectedQuest = 999
    local pushed = {}
    local setSelCalls = {}

    _G.C_QuestLog.IsPushableQuest = function(qid)
        return qid == 101 or qid == 102 or qid == 103
    end
    _G.C_QuestLog.GetSelectedQuest = function()
        return selectedQuest
    end
    _G.C_QuestLog.SetSelectedQuest = function(qid)
        selectedQuest = qid
        setSelCalls[#setSelCalls + 1] = qid
    end
    _G.QuestLogPushQuest = function()
        pushed[#pushed + 1] = selectedQuest
    end

    ns.Collector.activeList = {
        { questID = 101, title = "Deadmines 1", isDungeon = true },
        { questID = 102, title = "Deadmines 2", isDungeon = true },
        { questID = 200, title = "Non-Dungeon Quest", isDungeon = false },
        { questID = 103, title = "Deadmines 3", isDungeon = true },
    }

    -- Starta delning: bara första questen (101) ska pushas synkront
    ns.UI.ShareActiveDungeonQuests()
    assertEq(#pushed, 1, "only first dungeon quest pushed synchronously")
    assertEq(pushed[1], 101, "first quest pushed is 101")
    assertEq(#st.timers, 1, "next push scheduled via C_Timer.After")

    -- Re-entrancy-skydd: andra anropet medan delning pågår ska ignoreras
    ns.UI.ShareActiveDungeonQuests()
    assertEq(#pushed, 1, "re-entrant call must not push duplicate quest")
    assertEq(#st.timers, 1, "re-entrant call must not schedule extra timer")

    -- Kör köade callbacks tills alla 3 delats och ursprunglig markering återställts
    local idx = 1
    while idx <= #st.timers do
        local cb = st.timers[idx].fn
        idx = idx + 1
        cb()
    end
    assertEq(#pushed, 3, "all 3 dungeon quests pushed via queue")
    assertEq(pushed[2], 102, "second quest pushed is 102")
    assertEq(pushed[3], 103, "third quest pushed is 103")
    assertEq(selectedQuest, 999, "previous quest selection restored after finish")

    -- Testa avbrott vid strid mitt i kön
    pushed = {}
    st.timers = {}
    setSelCalls = {}
    selectedQuest = 888
    ns.Collector.activeList = {
        { questID = 101, title = "Deadmines 1", isDungeon = true },
        { questID = 102, title = "Deadmines 2", isDungeon = true },
    }

    ns.UI.ShareActiveDungeonQuests()
    assertEq(#pushed, 1, "first quest pushed before combat")
    st.inCombat = true
    local callsBeforeAbort = #setSelCalls
    st.timers[1].fn()
    assertEq(#pushed, 1, "second quest not pushed after entering combat")
    assertEq(#setSelCalls, callsBeforeAbort, "SetSelectedQuest not called during InCombatLockdown")

    -- Efter strid ska aktiv-flaggan vara återställd så ny delning fungerar
    st.inCombat = false
    st.timers = {}
    ns.UI.ShareActiveDungeonQuests()
    assertEq(#pushed, 2, "sharing works again after combat abort cleared active guard")
end)

test("Regression #10: HUD FIFO queues handle rapid double quest turn-ins in both event orders", function()
    -- Scenario A: Mob-kill + två snabba quest-inlämningar där PLAYER_XP_UPDATE anländer FÖRE QUEST_TURNED_IN
    local stA = wow.install({ level = 25, xp = 1000, xpMax = 20000, now = 1700000000, hiTime = 100.0 })
    local nsA = wow.loadAddon(ADDON_FILES)
    nsA.InitSavedVariables()
    nsA.HUD.OnEnteringWorld()

    -- Riktig mob-kill (+300 XP) strax före inlämningarna
    stA.hiTime = stA.hiTime + 0.1
    stA.xp = 1300
    nsA.HUD.OnXPChanged()

    -- Två snabba quest-XP-hopp (+1200, +1500) innan QUEST_TURNED_IN hinner trigga
    stA.hiTime = stA.hiTime + 0.1
    stA.xp = 2500
    nsA.HUD.OnXPChanged()
    stA.hiTime = stA.hiTime + 0.05
    stA.xp = 4000
    nsA.HUD.OnXPChanged()

    -- QUEST_TURNED_IN anländer (t.o.m. omvänd ordning: 1500 sen 1200 -> exakt-match skyddar mob-killen!)
    stA.hiTime = stA.hiTime + 0.05
    nsA.HUD.RecordQuestTurnInXP(1500)
    stA.hiTime = stA.hiTime + 0.05
    nsA.HUD.RecordQuestTurnInXP(1200)

    local mA = nsA.HUD.GetCurrentMetrics()
    assertEq(mA.totalXP, 3000, "Scenario A totalXP")
    assertEq(mA.mobXP, 300, "Scenario A real mob kill XP preserved")
    assertEq(mA.questXP, 2700, "Scenario A both quests reclassified to questXP")
    assertEq(mA.mobKills, 1, "Scenario A real mob kill count preserved")
    assertEq(mA.questsTurnedIn, 2, "Scenario A both quests counted")

    -- Scenario B: Två snabba QUEST_TURNED_IN FÖRE PLAYER_XP_UPDATE
    local stB = wow.install({ level = 25, xp = 1000, xpMax = 20000, now = 1700001000, hiTime = 200.0 })
    local nsB = wow.loadAddon(ADDON_FILES)
    nsB.InitSavedVariables()
    nsB.HUD.OnEnteringWorld()

    stB.hiTime = stB.hiTime + 0.1
    nsB.HUD.RecordQuestTurnInXP(1000)
    stB.hiTime = stB.hiTime + 0.05
    nsB.HUD.RecordQuestTurnInXP(1400)

    stB.hiTime = stB.hiTime + 0.05
    stB.xp = 2000
    nsB.HUD.OnXPChanged()
    stB.hiTime = stB.hiTime + 0.05
    stB.xp = 3400
    nsB.HUD.OnXPChanged()

    local mB = nsB.HUD.GetCurrentMetrics()
    assertEq(mB.totalXP, 2400, "Scenario B totalXP")
    assertEq(mB.questXP, 2400, "Scenario B both queued quest rewards attributed to questXP")
    assertEq(mB.mobXP, 0, "Scenario B zero mobXP")
    assertEq(mB.mobKills, 0, "Scenario B zero false mobKills")
    assertEq(mB.questsTurnedIn, 2, "Scenario B both quests counted")
end)

test("Regression #11: Gear.EquipBagUpgrade verifies sync, async, BoE popup, and failed equip outcomes", function()
    local st = wow.install({ level = 30, classEN = "PALADIN", inCombat = false, hiTime = 50.0 })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    local oldLink = "|cff1eff00|Hitem:1111::::::::25:::::|h[Old Helm]|h|r"
    local newLink = "|cff1eff00|Hitem:7777::::::::30:::::|h[Shiny Helm]|h|r"
    local equipped = { [1] = oldLink }
    local equipMode = "sync"
    local boePopupOpen = false

    _G.GetInventoryItemLink = function(_, slotID)
        return equipped[slotID]
    end
    _G.GetItemInfoInstant = function(ref)
        local id = tonumber(ref) or tonumber(tostring(ref):match("item:(%d+)"))
        return id
    end
    _G.C_Container.GetContainerNumSlots = function(bag)
        return (bag == 1) and 4 or 0
    end
    _G.C_Container.GetContainerItemLink = function(bag, slot)
        if bag == 1 and slot == 2 then return newLink end
        return nil
    end
    _G.C_Container.PickupContainerItem = function() end
    _G.ClearCursor = function() end
    _G.StaticPopup_Visible = function(key)
        return boePopupOpen and key == "EQUIP_BIND" or nil
    end
    _G.EquipCursorItem = function(slotID)
        if equipMode == "sync" then
            equipped[slotID] = newLink
        end
    end

    local function makeSlotRec()
        return {
            slotID = 1,
            label = "Huvud",
            bestBagUpgrade = {
                canEquipNow = true,
                bag = 1,
                bagSlot = 2,
                name = "Shiny Helm",
                link = newLink,
                itemID = 7777,
                qualityColor = "1eff00",
                ilvlGain = 6,
            },
        }
    end

    local function countMessages(needle)
        local n = 0
        for _, m in ipairs(st.messages) do
            if type(m) == "string" and string.find(m, needle, 1, true) then
                n = n + 1
            end
        end
        return n
    end

    -- 1. Synkront equip -> bekräftar direkt
    equipMode = "sync"
    equipped[1] = oldLink
    st.messages = {}
    st.timers = {}
    local okSync = ns.Gear.EquipBagUpgrade(makeSlotRec())
    assertTrue(okSync, "sync equip returns true")
    assertEq(ns.Gear._pendingEquip[1], nil, "sync equip clears pending entry")
    assertEq(countMessages("Utrustade:"), 1, "sync equip prints confirmation once")

    -- 2. Asynkront equip -> ingen falsk bekräftelse före PLAYER_EQUIPMENT_CHANGED
    equipMode = "async"
    equipped[1] = oldLink
    st.messages = {}
    st.timers = {}
    local okAsync = ns.Gear.EquipBagUpgrade(makeSlotRec())
    assertEq(okAsync, false, "async equip returns false until verified")
    assertEq(countMessages("Utrustade:"), 0, "no premature confirmation before slot updates")
    assertTrue(ns.Gear._pendingEquip[1] ~= nil, "pending equip tracked for slot 1")
    equipped[1] = newLink
    assertTrue(ns.Gear.OnEquipmentChanged(1), "OnEquipmentChanged confirms equipped item")
    assertEq(countMessages("Utrustade:"), 1, "confirmation printed on PLAYER_EQUIPMENT_CHANGED")
    -- Timer som löper ut senare får ej dubbel-skriva
    assertEq(#st.timers, 1, "verify timer scheduled")
    st.timers[1].fn()
    assertEq(countMessages("Utrustade:"), 1, "verify timer is no-op after confirmation")
    assertEq(countMessages("Kunde inte utrusta"), 0, "no false failure after confirmation")

    -- 3. Bind-on-Equip-dialog öppen -> timern avbryter inte väntan, och accepterad dialog bekräftas
    equipped[1] = oldLink
    boePopupOpen = true
    st.messages = {}
    st.timers = {}
    ns.Gear.EquipBagUpgrade(makeSlotRec())
    st.timers[1].fn()
    assertTrue(ns.Gear._pendingEquip[1] ~= nil, "pending equip preserved while BoE popup is visible")
    assertEq(countMessages("Kunde inte utrusta"), 0, "no failure printed while BoE popup is open")
    boePopupOpen = false
    equipped[1] = newLink
    assertTrue(ns.Gear.OnEquipmentChanged(1), "OnEquipmentChanged confirms after accepting BoE popup")
    assertEq(countMessages("Utrustade:"), 1, "confirmation printed after accepting BoE popup")

    -- 4. Misslyckat equip utan popup -> timern rensar och visar felmeddelande
    equipped[1] = oldLink
    boePopupOpen = false
    st.messages = {}
    st.timers = {}
    ns.Gear.EquipBagUpgrade(makeSlotRec())
    st.timers[1].fn()
    assertEq(ns.Gear._pendingEquip[1], nil, "pending equip cleared after timeout without popup")
    assertEq(countMessages("Utrustade:"), 0, "no false confirmation on failed equip")
    assertEq(countMessages("Kunde inte utrusta"), 1, "failure message printed when equip did not happen")
end)

test("Architecture #2 (Phase 1): Export.lua preserves Collector export API and exposes ns.Export", function()
    wow.install({ level = 30, classEN = "PALADIN" })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    assertTrue(type(ns.Export) == "table", "ns.Export table exists")
    assertEq(ns.Export.WriteMCPSnapshot, ns.Collector.WriteMCPSnapshot, "WriteMCPSnapshot alias matches")
    assertEq(ns.Export.BuildExportJSON, ns.Collector.BuildExportJSON, "BuildExportJSON alias matches")
    assertEq(ns.Export.BuildExportSummary, ns.Collector.BuildExportSummary, "BuildExportSummary alias matches")
    assertEq(ns.Export.StripColorCodes("|cff4cc9f0Test|r"), "Test", "StripColorCodes removes WoW color codes")
    assertEq(ns.Export.EscapeJSON('a"b\\c'), 'a\\"b\\\\c', "EscapeJSON escapes quotes and backslashes")

    local jsonOut = ns.Collector.BuildExportJSON()
    assertTrue(type(jsonOut) == "string" and jsonOut:find('"addon": "ForeverQuestXP"', 1, true) ~= nil, "BuildExportJSON valid")
    local summaryOut = ns.Collector.BuildExportSummary()
    assertTrue(type(summaryOut) == "string" and summaryOut:find("ForeverQuestXP Export", 1, true) ~= nil, "BuildExportSummary valid")
end)

test("Architecture #2 (Phase 1): Commands.lua and Events.lua bootstrap cleanly and preserve combat safety", function()
    local st = wow.install({ level = 30, classEN = "PALADIN", secretIdentity = true })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    assertEq(_G.SLASH_FOREVERQUESTXP1, "/fqxp", "primary slash command")
    assertEq(_G.SLASH_FOREVERQUESTXP2, "/foreverquestxp", "secondary slash command")
    assertTrue(type(_G.SlashCmdList["FOREVERQUESTXP"]) == "function", "slash handler registered")
    assertTrue(type(ns.UI.SyncEscapeKeyCapture) == "function", "UI.SyncEscapeKeyCapture exposed for Events.lua")
    assertTrue(type(ns.Events) == "table" and ns.Events.frame ~= nil, "ns.Events table & frame exposed")

    local evs = ns.Events.frame._events
    assertTrue(evs["ADDON_LOADED"], "ADDON_LOADED registered")
    assertTrue(evs["PLAYER_REGEN_ENABLED"], "PLAYER_REGEN_ENABLED registered")
    assertTrue(evs["PLAYER_LOGOUT"], "PLAYER_LOGOUT registered")
    assertTrue(evs["BAG_UPDATE_DELAYED"], "BAG_UPDATE_DELAYED registered")

    -- /fqxp debug must survive secret UnitRace safely
    st.messages = {}
    _G.SlashCmdList["FOREVERQUESTXP"]("debug")
    assertTrue(#st.messages >= 1, "/fqxp debug printed status safely under secret identity")

    -- OnEvent PLAYER_REGEN_ENABLED runs cleanly without throwing
    local onEvent = ns.Events.frame:GetScript("OnEvent")
    assertTrue(type(onEvent) == "function", "Events OnEvent script attached")
    onEvent(ns.Events.frame, "PLAYER_REGEN_ENABLED")
end)

test("Architecture #2 (Phase 2): UI/ Tab Registry registers all 9 tabs and renders cleanly with zero UISpecialFrames taint", function()
    wow.install({ level = 30, classEN = "PALADIN", secretIdentity = true })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    assertTrue(type(ns.UI.tabs) == "table", "UI.tabs registry exists")
    for id = 1, 9 do
        local tab = ns.UI.tabs[id]
        assertTrue(type(tab) == "table", "Tab #" .. id .. " registered")
        assertTrue(type(tab.label) == "string" and #tab.label > 0, "Tab #" .. id .. " has label")
        assertTrue(type(tab.prepareRows) == "function", "Tab #" .. id .. " has prepareRows")
        assertTrue(type(tab.updateControls) == "function", "Tab #" .. id .. " has updateControls")
        assertTrue(type(tab.renderRow) == "function", "Tab #" .. id .. " has renderRow")
        assertTrue(type(tab.getEmptyText) == "function", "Tab #" .. id .. " has getEmptyText")
        assertTrue(type(tab.showTooltip) == "function", "Tab #" .. id .. " has showTooltip")
        assertTrue(type(tab.onSortClick) == "function", "Tab #" .. id .. " has onSortClick")
    end

    local frame = ns.UI.BuildMainFrame()
    assertTrue(frame ~= nil and #frame.tabs == 9, "Main frame built with 9 tab buttons")
    for id = 1, 9 do
        ns.UI.SelectTab(id)
        assertEq(ns.UI.currentTab, id, "SelectTab switched to tab " .. id)
    end

    ns.UI.CreateMinimapButton()
    assertTrue(ns.UI.minimapBtn ~= nil, "Minimap button created")
    ns.UI.ShowExport("json")
    assertTrue(ns.UI.exportFrame ~= nil, "Export modal created")
    ns.UI.ShowShareDialog("Test Quest", "/way 50 50")
    assertTrue(ns.UI.shareFrame ~= nil, "Share modal created")
    assertEq(#_G.UISpecialFrames, 0, "Zero UISpecialFrames mutations (zero ESC taint)")
end)

test("Architecture #2 (Phase 3): Static Data/ modules load cleanly and serve Quests, Gear, Professions, Combat & HUD tables", function()
    wow.install({ level = 30, classEN = "PALADIN" })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    assertTrue(type(ns.Data) == "table", "ns.Data namespace exists")
    assertTrue(type(ns.Data.Quests) == "table" and ns.Data.Quests.SHORT_DUNGEON_NAMES["The Deadmines"] == "Deadmines", "Data/Quests loaded")
    assertEq(ns.ShortDungeonName("The Deadmines"), "Deadmines", "Core ShortDungeonName uses Data/Quests")
    assertTrue(type(ns.Data.Gear) == "table" and type(ns.Data.Gear.CLASS_PROFILES.PALADIN) == "table" and #ns.Data.Gear.SLOT_DEFS == 17, "Data/Gear loaded")
    assertTrue(type(ns.Data.Professions) == "table" and ns.Data.Professions.MAT_DB[2770] ~= nil and #ns.Data.Professions.ENG_ROADMAP > 10, "Data/Professions loaded")
    assertTrue(type(ns.Data.Combat) == "table" and ns.Data.Combat.SPELL_CATALOG.MIGHT ~= nil and #ns.Data.Combat.DUNGEON_TACTICS >= 10, "Data/Combat loaded")
    assertTrue(type(ns.Data.HUD) == "table" and ns.Data.HUD.MAJOR_HUBS["Stormwind City"] == true and #ns.Data.HUD.PALADIN_MILESTONES >= 5, "Data/HUD loaded")
end)

test("Architecture #2 (Phase 4a): Core/ and Modules/Quests/ preserve full API, 53-bit masks, chains, routing & refresh", function()
    wow.install({ level = 30, classEN = "PALADIN" })
    _G.C_QuestLog.GetAllCompletedQuestIDs = function() return { 10, 20 } end
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    assertEq(ADDON_FILES[1], "Core/Init.lua", "Core/Init.lua is first TOC entry")
    assertTrue(type(ns.VERSION) == "string" and #ns.VERSION > 0, "Core/Init exposes ns.VERSION")
    assertTrue(type(ns.API.GetQuestLogEntries) == "function" and type(ns.QueueQuestTitleLoad) == "function", "Core/WoWAPI loaded")
    assertTrue(type(ns.API.ClearAreaMapCache) == "function" and type(ns.API.OpenQuestOnMap) == "function", "Core/Map loaded")
    assertTrue(type(ns.DB.DetectBackend) == "function" and ns.DB.ResolveZoneName(-141) == "Paladin", "Core/QuestieAdapter loaded")
    ns.API.ClearAreaMapCache()

    -- Modules/Quests/Chains.lua: 53-bit Skyborne mask & breadcrumb checks
    assertTrue(ns.Collector.HasBitOverlap(77, 4294967296), "53-bit Skyborne Alliance legacy bitmask match")
    assertTrue(ns.Collector.HasBitOverlap(1, 1) and not ns.Collector.HasBitOverlap(2, 1), "53-bit standard bitmask overlap")
    assertTrue(ns.Collector.IsPureBreadcrumbQuest({
        questID = 9999,
        hasObjectives = false,
        startedBy = { { 100 } },
        finishedBy = { { 200 } },
    }), "Pure breadcrumb detected")

    -- Modules/Quests/Collector.lua & Routing.lua end-to-end RefreshAll
    ns.Collector.RefreshAll()
    assertEq(#ns.Collector.completedList, 2, "ScanCompleted populates completedList")
    assertTrue(type(ns.Collector.GetCoachTip) == "function" and type(ns.Collector.GetCoachTip()) == "string", "Routing GetCoachTip returns string")
    assertTrue(type(ns.Collector.autoRoute) == "table" and type(ns.Collector.dungeonPacks) == "table", "Routing builds autoRoute & dungeonPacks")
end)

test("Architecture #2 (Phase 4b): Modules/Gear, Professions, Combat & HUD preserve full API and UIParent combat isolation", function()
    wow.install({ level = 30, classEN = "PALADIN", xp = 5000, xpMax = 20000 })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    -- Modules/Gear/*
    assertTrue(type(ns.Gear.EnsureRewardIndex) == "function", "Modules/Gear/RewardIndex loaded")
    assertTrue(type(ns.Gear.Scan) == "function" and type(ns.Gear.EquipBagUpgrade) == "function", "Modules/Gear/Scanner loaded")
    assertTrue(type(ns.Gear.StartAHScan) == "function" and type(ns.Gear.TriggerAHSearch) == "function", "Modules/Gear/AHScanner loaded")
    assertTrue(type(ns.Gear.SaveEquipmentSet) == "function" and type(ns.Gear.HandleLootMessage) == "function", "Modules/Gear/SetsAndLoot loaded")
    local slots = ns.Gear.Scan()
    assertEq(#slots, 17, "Gear.Scan returns all 17 slots")

    -- Modules/Professions/*
    assertTrue(type(ns.Professions.Scan) == "function" and type(ns.Professions.SnapshotBank) == "function", "Modules/Professions/Planner loaded")
    assertTrue(type(ns.Professions.StartAHSellScan) == "function" and type(ns.Professions.OnAHSellResultsUpdate) == "function", "Modules/Professions/AHScanner loaded")
    assertTrue(type(ns.Professions.Scan()) == "table", "Professions.Scan returns rows table")

    -- Modules/Combat/*
    assertTrue(type(ns.Combat.EvaluateGroupAndState) == "function" and type(ns.Combat.ScanTalents) == "function", "Modules/Combat/Engine loaded")
    assertTrue(type(ns.Combat.BuildFrame) == "function" and type(ns.Combat.SyncSecureButtons) == "function", "Modules/Combat/HUD loaded")
    assertTrue(type(ns.Combat.BuildPlaybookRows) == "function", "Modules/Combat/Playbook loaded")
    local cFrame = ns.Combat.BuildFrame()
    assertEq(cFrame:GetParent(), _G.UIParent, "Combat HUD parented directly to UIParent (zero main-frame taint)")
    assertTrue(#ns.Combat.BuildPlaybookRows() >= 3, "Combat.BuildPlaybookRows populates playbook rows")

    -- Modules/HUD/*
    assertTrue(type(ns.HUD.GetCurrentMetrics) == "function" and type(ns.HUD.SyncXP) == "function", "Modules/HUD/Tracker loaded")
    assertTrue(type(ns.HUD.BuildFrame) == "function" and type(ns.HUD.Update) == "function", "Modules/HUD/Frame loaded")
    ns.HUD.Init()
    assertTrue(ns.HUD.frame ~= nil and ns.HUD.frame:IsShown(), "HUD.Init builds and shows floating HUD")
end)

test("Integration (Modules/Quests/*): Active log, clustering, routing, dungeon packs & MCP export roundtrip", function()
    local st = wow.install({ level = 22, xp = 5000, xpMax = 25000, zone = "Duskwood", mapID = 1431 })
    _G.C_QuestLog.GetAllCompletedQuestIDs = function() return { 101, 102 } end
    _G.GetNumQuestLogEntries = function() return 3, 2 end
    _G.GetQuestLogTitle = function(idx)
        if idx == 1 then return "Duskwood", 0, nil, true, false, nil, nil, 0 end
        if idx == 2 then return "The Legend of Stalvan", 24, nil, false, false, 1, nil, 66 end
        if idx == 3 then return "Look To The Stars", 21, nil, false, false, nil, nil, 174 end
        return nil
    end
    _G.GetQuestLogSelection = function() return 2 end
    _G.SelectQuestLogEntry = function() end
    _G.GetQuestLogRewardXP = function() return 2400 end
    _G.GetNumQuestLeaderBoards = function() return 1 end
    _G.GetQuestLogLeaderBoard = function() return "Clues found: 1/1", "item", true end

    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.CacheQuestInfo(66, "The Legend of Stalvan", 24, "Duskwood", 2400, "test", 1431, 0.45, 0.48)
    ns.CacheQuestInfo(174, "Look To The Stars", 21, "Duskwood", 1900, "test", 1431, 0.46, 0.49)

    ns.Collector.RefreshAll()
    assertEq(#ns.Collector.completedList, 2, "2 completed quests scanned")
    assertEq(#ns.Collector.activeList, 2, "2 active quests scanned from quest log")
    assertEq(ns.Collector.activeSummary.readyCount, 1, "1 ready quest counted")
    assertTrue(ns.Collector.activeSummary.totalLogXP > 0, "active log XP summed")

    -- Clustering & routing
    ns.Collector.BuildActiveClusters()
    ns.Collector.BuildZoneSummaries()
    ns.Collector.BuildAutoRoute(5)
    ns.Collector.BuildDungeonPacks()
    assertTrue(type(ns.Collector.autoRoute) == "table", "autoRoute built")
    assertTrue(type(ns.Collector.GetCoachTip()) == "string" and #ns.Collector.GetCoachTip() > 0, "coach tip non-empty")

    -- Record accepted & turn-in updates questCache + completedMeta
    ns.Collector.RecordAccepted(300)
    assertTrue(ns.globalDB.questCache[300] ~= nil and ns.globalDB.questCache[300].zone == "Duskwood", "RecordAccepted caches quest zone")
    ns.Collector.RecordTurnIn(66, 2400)
    assertTrue(ns.charDB.completedMeta[66] ~= nil, "RecordTurnIn persists completedMeta")
    assertEq(ns.charDB.completedMeta[66].xpEarned, 2400, "RecordTurnIn persists XP reward")

    -- Export snapshot written to SavedVariables
    ns.Export.WriteMCPSnapshot()
    assertTrue(type(ns.charDB.mcpSnapshotJSON) == "string" and #ns.charDB.mcpSnapshotJSON > 50, "MCP snapshot JSON written")
    assertTrue(ns.charDB.mcpSnapshotJSON:find("The Legend of Stalvan", 1, true) ~= nil, "active quest present in snapshot")
    st.messages = {}
end)

test("Integration (Modules/Quests/Chains): ArePrereqsMet, engaged NPCs & bypassed breadcrumb detection", function()
    wow.install({ level = 25, classEN = "PALADIN", faction = "Alliance" })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    local completedMap = { [100] = true }
    local activeMap = { [200] = true }
    local playerSkills = { [186] = 125 }

    -- Missing single prereq -> false; satisfied single prereq -> true (with obtainable NPC starter)
    assertEq(ns.Collector.ArePrereqsMet({ startedBy = { { 1001 } }, preQuestSingle = { 999 } }, completedMap, activeMap, playerSkills, "A"), false, "missing prereq blocked")
    assertEq(ns.Collector.ArePrereqsMet({ startedBy = { { 1001 } }, preQuestSingle = { 100 } }, completedMap, activeMap, playerSkills, "A"), true, "completed prereq passes")
    assertEq(ns.Collector.ArePrereqsMet({ startedBy = { { 1001 } }, requiredSkill = { 186, 150 } }, completedMap, activeMap, playerSkills, "A"), false, "insufficient skill blocked")
    assertEq(ns.Collector.ArePrereqsMet({ startedBy = { { 1001 } }, requiredSkill = { 186, 100 } }, completedMap, activeMap, playerSkills, "A"), true, "sufficient skill passes")
    assertEq(ns.Collector.ArePrereqsMet({ startedBy = { { 1001 } }, exclusiveTo = { 100 } }, completedMap, activeMap, playerSkills, "A"), false, "exclusiveTo completed quest blocked")

    -- Breadcrumb quest whose target NPC is already engaged -> bypassed
    local qdBreadcrumb = {
        questID = 555,
        hasObjectives = false,
        startedBy = { { 1001 } },
        finishedBy = { { 2002 } },
    }
    assertTrue(ns.Collector.IsPureBreadcrumbQuest(qdBreadcrumb), "pure breadcrumb recognized")
    local bypassed, targetNpcID, engagedQID = ns.Collector.CheckBypassedBreadcrumb(qdBreadcrumb, { [2002] = 777 })
    assertTrue(bypassed, "breadcrumb flagged as bypassed when target NPC already engaged")
    assertEq(targetNpcID, 2002, "bypassed breadcrumb returns target NPC ID")
    assertEq(engagedQID, 777, "bypassed breadcrumb returns engaged quest ID")
    local notBypassed = ns.Collector.CheckBypassedBreadcrumb(qdBreadcrumb, { [9999] = 888 })
    assertEq(notBypassed, false, "breadcrumb not bypassed when target NPC is unengaged")
end)

test("Integration (Modules/Gear/*): Equipment sets, loot alert filtering & AH scanner guards", function()
    local st = wow.install({ level = 35, classEN = "PALADIN", money = 500000 })
    local twoHandLink = "|cff0070dd|Hitem:6975::::::::35:::::::|h[Whirlwind Axe]|h|r"
    local oneHandLink = "|cff1eff00|Hitem:7717::::::::35:::::::|h[Ravager Sword]|h|r"
    local shieldLink = "|cff0070dd|Hitem:7726::::::::35:::::::|h[Aegis of the Scarlet Commander]|h|r"

    local equipped = { [16] = twoHandLink }
    local bags = { [0] = { [1] = oneHandLink, [2] = shieldLink } }
    _G.GetInventoryItemLink = function(_, slotID) return equipped[slotID] end
    _G.C_Container.GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end
    _G.C_Container.GetContainerItemLink = function(b, s) return bags[b] and bags[b][s] or nil end
    _G.C_Item = {
        GetItemInfoInstant = function(link)
            local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or tonumber(link)
            return id, "Weapon", "Two-Hand", "INVTYPE_2HWEAPON", 0, 2, 1
        end,
    }

    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    -- Save RET set and verify summary matches currently equipped weapon
    ns.Gear.SaveEquipmentSet("RET")
    local retSummary = ns.Gear.GetEquipmentSetSummary("RET")
    assertTrue(retSummary.exists, "RET equipment set saved")
    assertEq(retSummary.count, 1, "RET set saved 1 equipped slot")
    assertEq(retSummary.equippedMatch, 1, "RET set 100% matched on character")
    assertEq(retSummary.missingFromBags, 0, "RET set has 0 missing items")

    -- Swap equipped weapon to bag item -> RET item no longer equipped
    equipped[16] = oneHandLink
    equipped[17] = shieldLink
    ns.Gear.SaveEquipmentSet("TANK")
    local tankSummary = ns.Gear.GetEquipmentSetSummary("TANK")
    assertTrue(tankSummary.exists and tankSummary.count == 2, "TANK set saved 1H + shield")
    assertEq(tankSummary.equippedMatch, 2, "TANK set fully equipped")

    -- Loot alert ignores other players and respects lootAlert = false
    st.messages = {}
    ns.Gear.HandleLootMessage("OtherPlayer receives loot: " .. twoHandLink)
    assertEq(#st.messages, 0, "other player loot ignored")
    ns.globalDB.settings.lootAlert = false
    ns.Gear.HandleLootMessage("You receive loot: " .. twoHandLink)
    assertEq(#st.messages, 0, "lootAlert=false suppresses self loot alerts")

    -- AH scanner safely reports closed AH
    assertEq(ns.Gear.IsAHOpen(), false, "AH reported closed")
    assertEq(ns.Gear.StartAHScan(), false, "StartAHScan safely returns false when AH is closed")
end)

test("Integration (Modules/Professions/*): Skill scanning, bank snapshot & roadmap generation", function()
    wow.install({ level = 30, classEN = "PALADIN", now = 1700001234 })
    local skillRows = {
        { "Professions", true, false, 0, 0, 0, 0 },
        { "Mining", false, false, 140, 0, 0, 150 },
        { "Engineering", false, false, 125, 0, 0, 150 },
        { "First Aid", false, false, 150, 0, 0, 150 },
    }
    _G.GetNumSkillLines = function() return #skillRows end
    _G.GetSkillLineInfo = function(i)
        local r = skillRows[i]
        return r[1], r[2], r[3], r[4], r[5], r[6], r[7]
    end
    _G.BankFrame = { IsShown = function() return true end }
    _G.C_Container.GetContainerNumSlots = function(b) return b == -1 and 2 or 0 end
    _G.C_Container.GetContainerItemInfo = function(b, s)
        if b == -1 and s == 1 then
            return { itemID = 2770, stackCount = 20, hyperlink = "|cffffffff|Hitem:2770::::::::30:::::::|h[Copper Ore]|h|r" }
        elseif b == -1 and s == 2 then
            return { itemID = 2835, stackCount = 15, hyperlink = "|cffffffff|Hitem:2835::::::::30:::::::|h[Rough Stone]|h|r" }
        end
        return nil
    end

    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    local matCount = ns.Professions.SnapshotBank(true)
    assertEq(matCount, 2, "SnapshotBank indexed 2 known MAT_DB bank materials")
    assertTrue(ns.charDB.bankSnapshot ~= nil and ns.charDB.bankSnapshot.counts[2770] == 20, "Copper Ore count persisted in bankSnapshot")
    assertEq(ns.charDB.bankSnapshot.counts[2835], 15, "Rough Stone count persisted in bankSnapshot")

    local rows = ns.Professions.Scan()
    assertTrue(type(rows) == "table" and #rows > 0, "Professions.Scan produced roadmap & material rows")
    assertEq(ns.charDB.profSkillCache.miningRank, 140, "Mining rank cached in charDB")
    assertEq(ns.charDB.profSkillCache.engRank, 125, "Engineering rank cached in charDB")
    assertEq(ns.Professions.StartAHSellScan(), false, "StartAHSellScan safely returns false when AH is closed")
end)

test("Integration (Modules/Combat/*): Role cycling, talents, party blessings, secure buttons & playbook", function()
    local st = wow.install({ level = 42, classEN = "PALADIN", inGroup = true, groupMembers = 2 })
    st.hasTarget = true
    _G.GetTalentTabInfo = function(i)
        if i == 1 then return "Holy", "", 5, "PaladinHoly" end
        if i == 2 then return "Protection", "", 11, "PaladinProtection" end
        if i == 3 then return "Retribution", "", 17, "PaladinCombat" end
    end
    _G.IsSpellKnown = function() return true end
    _G.GetSpellInfo = function(id) return "Spell_" .. tostring(id), nil, 135987 end

    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.Combat.Init()

    -- Talent scanning
    local talents = ns.Combat.ScanTalents()
    assertEq(talents.primary, "Ret", "primary talent tree detected as Ret")
    assertEq(talents.total, 33, "total talent points summed")

    -- Role cycling RET -> TANK -> HEAL -> RET
    assertEq(ns.Combat.GetRole(), "RET", "default role is RET")
    ns.Combat.CycleRole()
    assertEq(ns.Combat.GetRole(), "TANK", "cycled to TANK")
    ns.Combat.CycleRole()
    assertEq(ns.Combat.GetRole(), "HEAL", "cycled to HEAL")
    ns.Combat.CycleRole()
    assertEq(ns.Combat.GetRole(), "RET", "cycled back to RET")

    -- Party evaluation & blessing override
    local groupRows = ns.Combat.EvaluateGroupAndState()
    assertTrue(type(groupRows) == "table" and #groupRows >= 3, "EvaluateGroupAndState returned player + 2 party rows")
    assertTrue(type(ns.Combat.activeAlert) == "table" and type(ns.Combat.activeAlert.text) == "string", "activeAlert populated")
    ns.Combat.CycleMemberBlessingOverride("Member_party1", "WISDOM")
    assertTrue(ns.charDB.blessingOverrides ~= nil, "blessing override persisted")

    -- Combat lockdown events & power updates run safely
    st.inCombat = true
    ns.Combat.OnRegenDisabled()
    ns.Combat.SyncSecureButtons()
    ns.Combat.OnUnitPowerUpdate("player", "MANA")
    st.inCombat = false
    ns.Combat.OnRegenEnabled()
    ns.Combat.UpdateHUD()

    local playbook = ns.Combat.BuildPlaybookRows()
    assertTrue(type(playbook) == "table" and #playbook >= 5, "Playbook generated structured combat rows")
end)

test("Integration (Modules/HUD/*): Level-up milestones, city/trainer alerts, toggle & frame update", function()
    local st = wow.install({ level = 19, xp = 19500, xpMax = 20000, now = 1700000000, hiTime = 100.0 })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.HUD.Init()
    ns.HUD.OnEnteringWorld()

    -- Level up 19 -> 20 triggers Paladin milestone alert & trainer flag + XP rollover
    st.level = 20
    st.xp = 200
    st.xpMax = 22000
    st.now = st.now + 30
    st.hiTime = st.hiTime + 30.0
    ns.HUD.OnXPChanged(20)
    ns.HUD.OnLevelUp(20)
    assertEq(ns.charDB.needsTrainerLevel, 20, "OnLevelUp flags trainer visit for even level 20")
    ns.HUD.OnCityEntered("Stormwind City")
    ns.HUD.OnTrainerOpened()
    assertEq(ns.charDB.needsTrainerLevel, 0, "OnTrainerOpened clears pending trainer reminder to 0")
    ns.HUD.Update()

    local m = ns.HUD.GetCurrentMetrics()
    assertTrue(m.totalXP >= 700, "level-up rollover XP recorded")

    ns.HUD.SetEnabled(false)
    assertEq(ns.HUD.frame:IsShown(), false, "HUD.SetEnabled(false) hides HUD frame")
    ns.HUD.Toggle()
    assertEq(ns.HUD.frame:IsShown(), true, "HUD.Toggle() re-shows HUD frame")
end)

test("Integration (UI/Tab*.lua): All 9 tabs prepare, sort, filter, render rows & tooltips cleanly", function()
    wow.install({ level = 30, classEN = "PALADIN", zone = "Duskwood", mapID = 1431 })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    -- Seed realistic domain datasets so every tab exercises real row rendering & tooltip paths
    ns.Collector.completedList = {
        { questID = 101, name = "Completed Alpha", hasName = true, level = 28, zone = "Duskwood", xpEarned = 2100, distanceYards = 120, otherContinent = false, completedAt = 1700000000 },
    }
    ns.Collector.activeList = {
        {
            questID = 201, title = "Active Alpha", level = 30, zone = "Duskwood", xp = 2600,
            isComplete = true, distYards = 120, clusterSize = 2, clusterTotalXP = 4800, npcName = "Commander Althea",
        },
        {
            questID = 202, title = "Active Beta", level = 29, zone = "Westfall", xp = 2200,
            isComplete = false, distYards = 450, clusterSize = 1, clusterTotalXP = 2200, npcName = "Gryan Stoutmantle",
        },
    }
    ns.Collector.activeSummary = { totalActive = 2, questCap = 40, readyCount = 1, readyXP = 2600, totalLogXP = 4800, pctLogOfLevel = 20, decayRiskCount = 0 }
    ns.Collector.nearbyList = {
        { questID = 301, title = "Nearby Gamma", name = "Nearby Gamma", level = 30, zone = "Duskwood", xp = 2400, distYards = 180, distanceYards = 180, isCurrentZone = true, npcName = "Clerk Daltry" },
    }
    ns.Collector.bestChains = {
        { id = 401, questID = 401, title = "Legend of Stalvan", name = "Legend of Stalvan", zone = "Duskwood", totalXP = 14500, remainingXP = 14500, steps = { { id = 401, title = "Part 1", xp = 2400 } }, stepCount = 5, remainingSteps = 5, minLevel = 24, maxLevel = 32, distYards = 220, distanceYards = 220 },
    }
    ns.Collector.bestZones = {
        { zone = "Duskwood", totalXP = 32000, available = 12, distYards = 150, distanceYards = 150, avgLevel = 28, inZone = true },
    }
    ns.Collector.dungeonPacks = {
        { name = "Scarlet Monastery", shortName = "SM", minLevel = 30, maxLevel = 40, totalXP = 28000, availableCount = 4, activeCount = 1, quests = {} },
    }
    ns.Gear.Scan()
    ns.Professions.Scan()
    ns.Combat.Init()
    ns.Combat.EvaluateGroupAndState()

    local frame = ns.UI.BuildMainFrame()
    frame:Show()

    for id = 1, 9 do
        local tab = ns.UI.GetTab(id)
        ns.UI.SelectTab(id)
        local rows = tab.prepareRows()
        assertTrue(type(rows) == "table", "Tab #" .. id .. " prepareRows returned table")
        tab.onSortClick(ns.globalDB.settings)
        ns.UI.RenderList()
        ns.UI.UpdateVisibleRows()
        if #rows > 0 then
            tab.showTooltip(rows[1])
        end
    end

    -- Verify search filtering works on TabActive
    ns.UI.SelectTab(2)
    ns.UI.searchText = "alpha"
    local filtered = ns.UI.GetTab(2).prepareRows()
    assertEq(#filtered, 1, "TabActive search filter narrowed 2 rows to 1 matching row")
    assertEq(filtered[1].questID, 201, "TabActive search matched Active Alpha")
    ns.UI.searchText = ""
    assertEq(#_G.UISpecialFrames, 0, "Zero UISpecialFrames mutations across all 9 tab renders")
end)

test("Regression (Commands.lua): /fqxp route and /fqxp loot toggles flip boolean settings cleanly", function()
    wow.install({ level = 30, classEN = "PALADIN" })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()

    -- Initially nil/true -> first toggle turns OFF (false), second toggle turns ON (true)
    ns.globalDB.settings.hudShowRoute = nil
    _G.SlashCmdList["FOREVERQUESTXP"]("route")
    assertEq(ns.globalDB.settings.hudShowRoute, false, "/fqxp route flips default-on to false")
    _G.SlashCmdList["FOREVERQUESTXP"]("route")
    assertEq(ns.globalDB.settings.hudShowRoute, true, "/fqxp route flips false back to true")

    ns.globalDB.settings.lootAlert = nil
    _G.SlashCmdList["FOREVERQUESTXP"]("loot")
    assertEq(ns.globalDB.settings.lootAlert, false, "/fqxp loot flips default-on to false")
    _G.SlashCmdList["FOREVERQUESTXP"]("loot")
    assertEq(ns.globalDB.settings.lootAlert, true, "/fqxp loot flips false back to true")
end)

test("Issue #3: Strict InCombatLockdown (ADDON_ACTION_BLOCKED) check for Combat HUD, SecureActionButtons & ESC handling", function()
    local st = wow.install({
        level = 40,
        classEN = "PALADIN",
        inCombat = false,
        inGroup = true,
        groupMembers = 2,
        strictCombatLockdown = true,
    })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.Combat.knownSpells = {
        DEVOTION = { name = "Devotion Aura", short = "Dev", color = "4cc9f0", spellID = 465 },
        MIGHT = { name = "Blessing of Might", short = "BoM", color = "ffaa44", spellID = 19740 },
        WISDOM = { name = "Blessing of Wisdom", short = "BoW", color = "4cc9f0", spellID = 19742 },
        CLEANSE = { name = "Cleanse", short = "Cln", color = "55ff99", spellID = 4987 },
    }
    ns.Combat.Init()
    local mainFrame = ns.UI.BuildMainFrame()
    mainFrame:Show()
    ns.UI.SyncEscapeKeyCapture(mainFrame)

    assertEq(ns.Combat.frame:GetParent(), _G.UIParent, "Combat HUD parented directly to UIParent")
    assertTrue(ns.Combat.frame._hasProtectedChild, "Combat HUD tracks SecureActionButtonTemplate children")
    assertTrue(not mainFrame._hasProtectedChild, "Main UI.frame has zero protected children")

    -- Start dragging out of combat, then enter combat mid-drag
    local onDragStart = ns.Combat.frame:GetScript("OnDragStart")
    local onDragStop = ns.Combat.frame:GetScript("OnDragStop")
    onDragStart(ns.Combat.frame)
    assertTrue(ns.Combat.frame._isMoving, "Combat HUD marked moving out of combat")

    st.inCombat = true
    onDragStop(ns.Combat.frame)
    assertTrue(ns.Combat._pendingStopMoving, "OnDragStop defers StopMovingOrSizing during InCombatLockdown")

    ns.Combat.OnRegenDisabled()
    ns.Combat.SyncSecureButtons()
    ns.Combat.SetEnabled(false)
    ns.Combat.UpdateHUD()

    -- Simulate addonCombatRestrictionsForced=1 where InCombatLockdown() stays true even on PLAYER_REGEN_ENABLED
    ns.Combat.OnRegenEnabled()
    assertTrue(ns.Combat._pendingStopMoving, "OnRegenEnabled keeps _pendingStopMoving deferred while InCombatLockdown is forced true")
    assertEq(ns.Combat._pendingShowState, false, "OnRegenEnabled keeps _pendingShowState deferred while InCombatLockdown is forced true")

    -- Main frame ESC handlers must not call protected SetPropagateKeyboardInput during combat
    local onShow = mainFrame:GetScript("OnShow")
    local onHide = mainFrame:GetScript("OnHide")
    local onKeyDown = mainFrame:GetScript("OnKeyDown")
    if onShow then onShow(mainFrame) end
    if onKeyDown then onKeyDown(mainFrame, "ESCAPE") end
    if onHide then onHide(mainFrame) end
    assertEq(#st.blockedActions, 0, "Zero ADDON_ACTION_BLOCKED violations during combat lockdown")

    -- Now exit combat lockdown and flush deferred actions
    st.inCombat = false
    ns.Combat.OnRegenEnabled()
    assertTrue(not ns.Combat._pendingStopMoving, "Deferred StopMovingOrSizing flushed out of combat")
    assertTrue(not ns.Combat.frame._isMoving, "Combat HUD no longer moving after combat ends")
    assertEq(ns.Combat._pendingShowState, nil, "Deferred SetEnabled state flushed out of combat")
    assertEq(ns.Combat.frame:IsShown(), false, "Deferred Hide applied cleanly out of combat")
    assertEq(#_G.UISpecialFrames, 0, "Zero UISpecialFrames mutations")
end)

test("Issue #3: Secret auras preserve party blessings and suppress false Aura/RF/Seal alarms on cold start", function()
    -- Scenario A: Cold start directly under addonCombatRestrictionsForced=1 (no prior selfState)
    local stA = wow.install({
        level = 42,
        classEN = "PALADIN",
        inCombat = true,
        inGroup = true,
        groupMembers = 2,
        secretRestrictions = true,
        secretIdentity = true,
        strictCombatLockdown = true,
    })
    local nsA = wow.loadAddon(ADDON_FILES)
    nsA.InitSavedVariables()
    nsA.charDB.paladinRole = "TANK"
    nsA.Combat.knownSpells = {
        DEVOTION = { name = "Devotion Aura", short = "Dev", color = "4cc9f0", spellID = 465 },
        RIGHTEOUS_FURY = { name = "Righteous Fury", short = "RF", color = "ff5555", spellID = 25780 },
        SOR = { name = "Seal of Righteousness", short = "SoR", color = "ffd166", spellID = 21084 },
        MIGHT = { name = "Blessing of Might", short = "BoM", color = "ffaa44", spellID = 19740 },
        WISDOM = { name = "Blessing of Wisdom", short = "BoW", color = "4cc9f0", spellID = 19742 },
    }
    nsA.Combat.EvaluateGroupAndState()
    assertTrue(nsA.Combat.selfState.buffsUnknown, "Cold-start secret auras marks selfState.buffsUnknown")
    assertEq(nsA.Combat.selfState.missingBlessingCount, 0, "Zero false missingBlessingCount under secret auras")
    local txtA = nsA.Combat.activeAlert and nsA.Combat.activeAlert.text or ""
    assertTrue(not string.find(txtA, "SAKNAR RIGHTEOUS FURY", 1, true), "No false SAKNAR RIGHTEOUS FURY alarm under secret restrictions")
    assertTrue(not string.find(txtA, "INGEN EGEN AURA", 1, true), "No false INGEN EGEN AURA alarm under secret restrictions")
    assertTrue(not string.find(txtA, "INGEN SEAL", 1, true), "No false INGEN SEAL alarm under secret restrictions")
    assertEq(#stA.blockedActions, 0, "Zero blocked actions on cold-start secret combat eval")

    -- Scenario B: Buffed out of combat, then entering secret restrictions (e.g. addonEncounterRestrictionsForced=1)
    local stB = wow.install({
        level = 42,
        classEN = "PALADIN",
        inCombat = false,
        inGroup = true,
        groupMembers = 1,
        hiTime = 200.0,
        unitBuffs = {
            player = {
                { name = "Devotion Aura", duration = 0, expirationTime = 0, sourceUnit = "player", spellId = 465 },
                { name = "Blessing of Might", duration = 300, expirationTime = 500, sourceUnit = "player", spellId = 19740 },
            },
            party1 = {
                { name = "Blessing of Wisdom", duration = 300, expirationTime = 500, sourceUnit = "player", spellId = 19742 },
            },
        },
    })
    local nsB = wow.loadAddon(ADDON_FILES)
    nsB.InitSavedVariables()
    nsB.Combat.knownSpells = {
        DEVOTION = { name = "Devotion Aura", short = "Dev", color = "4cc9f0", spellID = 465 },
        MIGHT = { name = "Blessing of Might", short = "BoM", color = "ffaa44", spellID = 19740 },
        WISDOM = { name = "Blessing of Wisdom", short = "BoW", color = "4cc9f0", spellID = 19742 },
    }
    nsB.Combat.Init()
    nsB.Combat.EvaluateGroupAndState()
    assertEq(nsB.Combat.partyRows[2].hasAssigned, true, "party1 blessing detected out of combat")

    -- Enable secret auras while out of combat (simulates addonEncounterRestrictionsForced=1)
    stB.secretRestrictions = true
    stB.hiTime = 210.0
    nsB.Combat.EvaluateGroupAndState()
    nsB.Combat.UpdateHUD()
    assertEq(nsB.Combat.partyRows[2].name, "Member_party1", "party1 name preserved under secret identity")
    assertEq(nsB.Combat.partyRows[2].classToken, "PRIEST", "party1 classToken preserved under secret identity")
    assertEq(nsB.Combat.partyRows[2].role, "HEAL", "party1 role preserved under secret identity")
    assertEq(nsB.Combat.partyRows[2].hasAssigned, true, "party1 blessing preserved under secret auras")
    assertEq(nsB.Combat.selfState.missingBlessingCount, 0, "Zero false missing blessings under secret auras")
    local txtB = nsB.Combat.activeAlert and nsB.Combat.activeAlert.text or ""
    assertTrue(not string.find(txtB, "grupp-blessing saknas", 1, true), "No false missing-blessing banner under secret auras")
end)

test("Issue #3: Full VERIFICATION.md Section 2B smoke checklist under all 4 restriction flags (combat, encounter, map, chat)", function()
    local st = wow.install({
        level = 35,
        classEN = "PALADIN",
        inCombat = false,
        inGroup = true,
        groupMembers = 2,
        strictCombatLockdown = true,
        itemCounts = { [6948] = 1, [4390] = 4 },
    })
    local ns = wow.loadAddon(ADDON_FILES)
    ns.InitSavedVariables()
    ns.HUD.Init()
    ns.Combat.Init()
    ns.UI.BuildMainFrame()

    -- Flip all 4 restriction modes ON (combat, encounter, map, chat)
    st.inCombat = true
    st.hasTarget = true
    st.secretRestrictions = true
    st.secretIdentity = true
    st.secretMap = true
    st.secretCooldowns = true

    -- 1. Open and close /fqxp
    _G.SlashCmdList["FOREVERQUESTXP"]("")
    assertTrue(ns.UI.frame:IsShown(), "/fqxp opens cleanly under all 4 restriction flags")

    -- 2. Switch across all 9 tabs and hover tooltips
    for tabId = 1, 9 do
        ns.UI.SelectTab(tabId)
        local tab = ns.UI.GetTab(tabId)
        if tab and tab.showTooltip and ns.UI.filteredRows and ns.UI.filteredRows[1] then
            tab.showTooltip(ns.UI.filteredRows[1])
        end
    end

    -- 3. Update Leveling HUD (exercises GetHearthstoneInfo & GetPlayerWorldPos) + Combat HUD
    local hs = ns.API.GetHearthstoneInfo()
    assertTrue(hs.hasItem, "GetHearthstoneInfo survives secret item cooldowns")
    local pos = ns.API.GetPlayerWorldPos()
    assertTrue(pos == nil or type(pos) == "table", "GetPlayerWorldPos survives secret map restrictions")
    ns.HUD.Update()
    ns.Combat.EvaluateGroupAndState()
    ns.Combat.SyncSecureButtons()
    ns.Combat.UpdateHUD()

    -- 4. Secret chat loot payload & /fqxp debug
    ns.Gear.HandleLootMessage(wow.secretwrap("You receive loot: |cff1eff00|Hitem:9999|h[Secret Item]|h|r."))
    _G.SlashCmdList["FOREVERQUESTXP"]("debug")

    -- Close /fqxp cleanly
    _G.SlashCmdList["FOREVERQUESTXP"]("")
    assertTrue(not ns.UI.frame:IsShown(), "/fqxp closes cleanly under all 4 restriction flags")
    assertEq(#st.blockedActions, 0, "Zero ADDON_ACTION_BLOCKED errors across entire VERIFICATION.md checklist")
    assertEq(#_G.UISpecialFrames, 0, "Zero UISpecialFrames mutations across entire VERIFICATION.md checklist")
end)

if junitPath and #junitPath > 0 then
    writeJunitXml(junitPath)
end

print(string.format("\nLua test summary: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
