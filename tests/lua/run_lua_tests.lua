#!/usr/bin/env lua5.1
-- ForeverQuestXP Level 2: Lua 5.1 Unit & Regression Test Suite

package.path = "tests/lua/?.lua;" .. package.path
local wow = require("wow_mock")

local passed = 0
local failed = 0
local failures = {}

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
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        io.write("  [PASS] " .. name .. "\n")
    else
        failed = failed + 1
        failures[#failures + 1] = { name = name, err = tostring(err) }
        io.write("  [FAIL] " .. name .. " -> " .. tostring(err) .. "\n")
    end
end

local ADDON_FILES = {
    "Core.lua",
    "Collector.lua",
    "Gear.lua",
    "Professions.lua",
    "Combat.lua",
    "HUD.lua",
    "UI.lua",
}

print("=== ForeverQuestXP Lua 5.1 Unit & Regression Tests ===")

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
    local ns = wow.loadAddon({ "Core.lua" })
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
    local ns = wow.loadAddon({ "Core.lua" })
    assertEq(ns.FormatNumber(0), "0", "zero")
    assertEq(ns.FormatNumber(999), "999", "under 1000")
    assertEq(ns.FormatNumber(1250), "1 250", "thousands")
    assertEq(ns.FormatNumber(1234567), "1 234 567", "millions")
    assertEq(ns.FormatNumber(-42500), "-42 500", "negative")
    assertEq(ns.FormatNumber(nil), "0", "nil fallback")
end)

test("Core: GetXPDiffFactor follows Classic gray-quest decay curve", function()
    wow.install()
    local ns = wow.loadAddon({ "Core.lua" })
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
    local ns = wow.loadAddon({ "Core.lua" })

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
    local ns = wow.loadAddon({ "Core.lua" })
    assertEq(ns.ScaleQuestXP(1000, 20, 26), 800, "scaled 80%")
    assertEq(ns.ScaleQuestXP(0, 20, 20), 0, "zero xp")
    assertEq(ns.EstimateQuestXP(20, 20), 1550, "lv20 base xp")
    assertEq(ns.EstimateQuestXP(20, 26), 1240, "lv20 scaled at lv26")
    assertEq(ns.EstimateQuestXP(0, 20), 0, "invalid quest level")
end)

test("Core: GetDifficultyColor returns expected RGB tiers", function()
    wow.install()
    local ns = wow.loadAddon({ "Core.lua" })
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
    local ns = wow.loadAddon({ "Core.lua" })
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
    local ns = wow.loadAddon({ "Core.lua" })
    ns.InitSavedVariables()
    ns.CacheQuestInfo(1234, "Test Quest Alpha", 22, "Duskwood", 1850, "test", 1431, 0.42, 0.61)
    assertEq(ns.GetBestQuestName(1234), "Test Quest Alpha", "cached quest title retrieved")
    assertEq(ns.globalDB.questCache[1234].xp, 1850, "cached quest xp stored")
end)

test("Gear: FormatMoney formats gold, silver, and copper tiers", function()
    wow.install()
    local ns = wow.loadAddon({ "Core.lua", "Collector.lua", "Gear.lua" })
    assertEq(ns.Gear.FormatMoney(123456), "12g 34s", "gold+silver format")
    assertEq(ns.Gear.FormatMoney(3456), "34s", "silver-only format")
    assertEq(ns.Gear.FormatMoney(56), "56c", "copper-only format")
    assertEq(ns.Gear.FormatMoney(0), "0c", "zero format")
end)

test("HUD: XP tracking records mob kills, quest turn-ins, reset, and undo", function()
    local st = wow.install({ level = 25, xp = 1000, xpMax = 20000, now = 1700000000, hiTime = 100.0 })
    local ns = wow.loadAddon({ "Core.lua", "Collector.lua", "HUD.lua" })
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
    local ns = wow.loadAddon({ "Core.lua", "Collector.lua", "HUD.lua" })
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
    local ns = wow.loadAddon({ "Core.lua", "Collector.lua", "Gear.lua", "Professions.lua", "Combat.lua" })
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
    local ns = wow.loadAddon({ "Core.lua", "Collector.lua", "Gear.lua", "Professions.lua", "Combat.lua" })
    ns.InitSavedVariables()
    ns.Combat.OnSpellCastSucceeded(wow.secretwrap("player"), nil, 19750)
    ns.Combat.OnUnitPowerUpdate(wow.secretwrap("player"), wow.secretwrap("MANA"))
    ns.Combat.OnUnitPowerUpdate("player", wow.secretwrap("MANA"))
    assertTrue(st.inCombat, "Combat event callbacks completed without throwing on secrets")
end)

test("WoW Forever Secrets: Gear.HandleLootMessage ignores secret CHAT_MSG_LOOT payloads safely", function()
    wow.install({ inCombat = true, secretRestrictions = true })
    local ns = wow.loadAddon({ "Core.lua", "Collector.lua", "Gear.lua" })
    ns.InitSavedVariables()
    ns.Gear.HandleLootMessage(wow.secretwrap("You receive loot: |cff1eff00|Hitem:1234|h[Test Sword]|h|r."))
    assertTrue(true, "HandleLootMessage ignored secret chat string without throwing")
end)

test("WoW Forever Secrets: Collector.WriteMCPSnapshot & VerifyNpcDialog survive secret identity/GUID", function()
    wow.install({ inCombat = true, secretRestrictions = true, secretIdentity = true })
    local ns = wow.loadAddon({ "Core.lua", "Collector.lua", "HUD.lua" })
    ns.InitSavedVariables()
    ns.Collector.WriteMCPSnapshot()
    assertTrue(type(ns.charDB.mcpSnapshotJSON) == "string" and #ns.charDB.mcpSnapshotJSON > 10, "MCP snapshot JSON written safely under secret restrictions")
    local verified = ns.Collector.VerifyNpcDialog("GOSSIP_SHOW")
    assertEq(verified, false, "VerifyNpcDialog returns false cleanly when NPC GUID is secret")
end)

test("WoW Forever Secrets: HUD & Gear helpers survive secret UnitClass/UnitRace", function()
    wow.install({ inCombat = true, secretRestrictions = true, secretIdentity = true })
    local ns = wow.loadAddon({ "Core.lua", "Collector.lua", "Gear.lua", "HUD.lua" })
    ns.InitSavedVariables()
    ns.HUD.Update()
    ns.Gear.Scan()
    assertTrue(ns.Gear.summary ~= nil, "Gear.Scan completed cleanly under secret identity")
end)

print(string.format("\nLua test summary: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
