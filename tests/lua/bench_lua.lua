#!/usr/bin/env lua5.1
-- ForeverQuestXP Level 5: Lua 5.1 Performance & GC Memory Micro-Benchmarks

package.path = "tests/lua/?.lua;" .. package.path
local wow = require("wow_mock")

local st = wow.install({ level = 25, xp = 1000, xpMax = 20000, now = 1700000000, hiTime = 100.0 })
local ns = wow.loadAddon({
    "Core.lua",
    "Collector.lua",
    "Gear.lua",
    "Professions.lua",
    "Combat.lua",
    "HUD.lua",
})
ns.InitSavedVariables()
ns.HUD.OnEnteringWorld()

local failed = 0

local function bench(name, iterations, maxMs, maxKb, fn)
    collectgarbage("collect")
    collectgarbage("collect")
    local memBefore = collectgarbage("count")
    local t0 = os.clock()
    for i = 1, iterations do
        fn(i)
    end
    local elapsedMs = (os.clock() - t0) * 1000.0
    collectgarbage("collect")
    local memAfter = collectgarbage("count")
    local memDeltaKb = math.max(0, memAfter - memBefore)

    local okTime = elapsedMs <= maxMs
    local okMem = memDeltaKb <= maxKb
    local status = (okTime and okMem) and "PASS" or "FAIL"
    if status == "FAIL" then
        failed = failed + 1
    end
    io.write(string.format(
        "  [%s] %-42s %7.2f ms (budget <= %4d ms) | retained mem: %6.1f KB (budget <= %4d KB)\n",
        status, name, elapsedMs, maxMs, memDeltaKb, maxKb
    ))
end

print("=== ForeverQuestXP Lua 5.1 Performance & Memory Benchmarks ===")

bench("Core XP scaling & decay (50k ops)", 50000, 500, 128, function(i)
    local qlvl = (i % 60) + 1
    local plvl = ((i + 5) % 60) + 1
    ns.ScaleQuestXP(1550, qlvl, plvl)
    ns.GetXPDecayOnNextLevel(qlvl, plvl, 1550)
    ns.EstimateQuestXP(qlvl, plvl)
end)

local playerPos = ns.API.GetPlayerWorldPos()
bench("Core distance & travel formatting (50k ops)", 50000, 800, 128, function(i)
    local x = ((i % 100) / 100.0)
    local y = (((i * 7) % 100) / 100.0)
    local d, other = ns.API.ComputeDistanceYards(playerPos, 1429, x, y)
    ns.FormatDistance(d, other)
    ns.FormatTravelTime(ns.API.EstimateTravelSeconds(d, other, 40))
end)

bench("HUD XP sync & rolling buckets (5k ops)", 5000, 800, 256, function(i)
    st.now = st.now + 2
    st.hiTime = st.hiTime + 2.0
    st.xp = st.xp + 50
    if st.xp >= st.xpMax then
        st.xp = 100
        st.level = st.level + 1
        st.xpMax = st.xpMax + 2000
    end
    ns.HUD.OnXPChanged()
    if i % 10 == 0 then
        ns.HUD.GetCurrentMetrics()
    end
end)

if failed > 0 then
    print(string.format("\nLua performance benchmarks FAILED (%d over budget)", failed))
    os.exit(1)
else
    print("\nLua performance benchmarks PASSED")
end
