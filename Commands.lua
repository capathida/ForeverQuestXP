local _, ns = ...

local API = ns.API
local Collector = ns.Collector
local DB = ns.DB
local UI = ns.UI

local issecretvalue = issecretvalue or function() return false end

-- ============================================================================
-- Slash Commands (/fqxp & /foreverquestxp)
-- ============================================================================

SLASH_FOREVERQUESTXP1 = "/fqxp"
SLASH_FOREVERQUESTXP2 = "/foreverquestxp"

SlashCmdList["FOREVERQUESTXP"] = function(msg)
    local cmd = string.lower(string.match(msg or "", "^%s*(%S*)") or "")
    if cmd == "" then
        UI.Toggle()
    elseif cmd == "done" or cmd == "gjorda" then
        UI.Toggle(1)
    elseif cmd == "active" or cmd == "aktiva" or cmd == "xp" then
        UI.Toggle(2)
    elseif cmd == "here" or cmd == "har" or cmd == "nearby" then
        UI.Toggle(3)
    elseif cmd == "rec" or cmd == "serier" or cmd == "next" then
        UI.Toggle(4)
    elseif cmd == "zones" or cmd == "zoner" then
        UI.Toggle(5)
    elseif cmd == "gear" or cmd == "utrustning" or cmd == "ah" then
        UI.Toggle(6)
    elseif cmd == "prof" or cmd == "yrken" or cmd == "mining" or cmd == "eng" then
        UI.Toggle(7)
    elseif cmd == "dung" or cmd == "dungeons" or cmd == "dungeon" then
        UI.Toggle(8)
    elseif cmd == "strid" or cmd == "combat" or cmd == "pally" or cmd == "grupp" then
        UI.Toggle(9)
    elseif cmd == "pallyhud" or cmd == "combathud" then
        if ns.Combat and ns.Combat.Toggle then
            ns.Combat.Toggle()
            if UI.frame and UI.frame:IsShown() then UI.UpdateHeaderAndControls() end
        end
    elseif cmd == "ret" or cmd == "tank" or cmd == "heal" then
        local rKey = string.upper(cmd)
        if ns.Gear and ns.Gear.GetEquipmentSetSummary then
            local si = ns.Gear.GetEquipmentSetSummary(rKey)
            if si and si.exists then
                ns.Gear.EquipEquipmentSet(rKey, true)
            elseif ns.Combat and ns.Combat.SetRole then
                ns.Combat.SetRole(rKey, false)
            end
        elseif ns.Combat and ns.Combat.SetRole then
            ns.Combat.SetRole(rKey, false)
        end
    elseif cmd == "route" or cmd == "rutt" then
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.hudShowRoute = not (ns.globalDB.settings.hudShowRoute ~= false)
            if ns.HUD and ns.HUD.Update then ns.HUD.Update() end
            ns.Print("Auto-Rutt på HUD: " .. (ns.globalDB.settings.hudShowRoute and "|cff44dd66PÅ|r" or "|cffaaaaaaAV|r"))
        end
    elseif cmd == "loot" then
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.lootAlert = not (ns.globalDB.settings.lootAlert ~= false)
            ns.Print("BoE & Recept Loot-larm: " .. (ns.globalDB.settings.lootAlert and "|cff44dd66PÅ|r" or "|cffaaaaaaAV|r"))
        end
    elseif cmd == "hud" then
        if ns.HUD and ns.HUD.Toggle then
            ns.HUD.Toggle()
            if UI.frame and UI.frame:IsShown() then UI.UpdateHeaderAndControls() end
        end
    elseif cmd == "resetxp" then
        if ns.HUD and ns.HUD.ResetSession then
            ns.HUD.ResetSession()
            ns.Print("XP/timme-sessionen nollställd. Skriv |cffffffff/fqxp undo|r för att ångra.")
        end
    elseif cmd == "undo" or cmd == "angra" or cmd == "ångra" or cmd == "undoreset" then
        if ns.HUD and ns.HUD.UndoReset then
            ns.HUD.UndoReset()
        end
    elseif cmd == "unhide" then
        if ns.charDB then
            local manualCount, autoCount = 0, 0
            if type(ns.charDB.hiddenQuests) == "table" then
                for _ in pairs(ns.charDB.hiddenQuests) do manualCount = manualCount + 1 end
            end
            if type(ns.charDB.unavailableQuests) == "table" then
                for _ in pairs(ns.charDB.unavailableQuests) do autoCount = autoCount + 1 end
            end
            ns.charDB.hiddenQuests = {}
            ns.charDB.unavailableQuests = {}
            Collector.ScanRecommendations()
            Collector.WriteMCPSnapshot()
            if UI.frame and UI.frame:IsShown() then UI.RenderList() end
            if ns.HUD and ns.HUD.Update then ns.HUD.Update() end
            ns.Print(string.format("Återställde %d manuellt dolda och %d automatiskt dolda (ej erbjudna av NPC) quests.", manualCount, autoCount))
        end
    elseif cmd == "export" or cmd == "json" then
        UI.ShowExport("json")
    elseif cmd == "text" or cmd == "summary" then
        UI.ShowExport("summary")
    elseif cmd == "stats" then
        Collector.RefreshAll()
        local sum = Collector.activeSummary
        ns.Print(string.format(
            "Gjorda quests: %d | Aktiva: %d (Logg-XP: %s, Redo: +%s XP) | Databas: %s",
            #Collector.completedList,
            sum.totalActive,
            ns.FormatNumber(sum.totalLogXP),
            ns.FormatNumber(sum.readyXP),
            DB.GetBackendLabel()
        ))
    elseif cmd == "sync" then
        Collector.RefreshAll()
        ns.Print("MCP-snapshot uppdaterad i minnet! Kör |cffffffff/reload|r för att spara den till disk så MCP-servern ser den direkt.")
    elseif cmd == "why" then
        local qidStr = string.match(msg or "", "^%s*%S+%s+(%d+)")
        local qid = tonumber(qidStr)
        if not qid then
            ns.Print("Användning: /fqxp why <questID> (t.ex. /fqxp why 98230)")
        else
            local qd = DB.GetQuestData(qid)
            local qs = DB.GetQuestScalars(qid)
            if not qd then
                ns.Print("Hittade inte Quest #" .. qid .. " i QuestieDB.")
            else
                ns.Print(string.format("Quest #%d '%s' | Lv=%d MinLv=%d Zone=%d Flags=%d Special=%d",
                    qid, qd.name or "?", qd.questLevel or 0, qd.requiredLevel or 0, qd.zoneOrSort or 0,
                    qs and qs.questFlags or 0, qs and qs.specialFlags or 0))
                ns.Print(string.format("  Races=%s Classes=%s PreSingle=%s PreGroup=%s Breadcrumb=%d AvailUntil=%d AvailFrom=%d",
                    tostring(qd.requiredRaces), tostring(qd.requiredClasses),
                    qd.preQuestSingle and table.concat(qd.preQuestSingle, ",") or "-",
                    qd.preQuestGroup and table.concat(qd.preQuestGroup, ",") or "-",
                    qd.breadcrumbForQuestId or 0, qd.availableUntilCompleted or 0, qd.availableStartingWith or 0))
                ns.Print(string.format("  Skill=%s Spell=%d MinRep=%s MaxRep=%s",
                    qd.requiredSkill and (qd.requiredSkill[1] .. ":" .. (qd.requiredSkill[2] or 0)) or "-",
                    qd.requiredSpell or 0,
                    qd.requiredMinRep and (qd.requiredMinRep[1] .. ":" .. (qd.requiredMinRep[2] or 0)) or "-",
                    qd.requiredMaxRep and (qd.requiredMaxRep[1] .. ":" .. (qd.requiredMaxRep[2] or 0)) or "-"))
                local tagInf = API.GetQuestTagInfo and API.GetQuestTagInfo(qid) or nil
                local elInf = DB.GetQuestEliteInfo and DB.GetQuestEliteInfo(qid) or nil
                ns.Print(string.format("  HasObj=%s SrcItem=%d PureBreadcrumb=%s Tag=%s EliteTarget=%s",
                    tostring(qd.hasObjectives), qd.sourceItemId or 0,
                    tostring(Collector.IsPureBreadcrumbQuest and Collector.IsPureBreadcrumbQuest(qd) or false),
                    (tagInf and tagInf.tagName ~= "") and tagInf.tagName or "-",
                    (elInf and elInf.target) or "-"))
                if ns.charDB and ns.charDB.hiddenQuests and ns.charDB.hiddenQuests[qid] then
                    ns.Print("  |cffffbb44Status: Manuellt dold via högerklick (/fqxp unhide för att återställa).|r")
                elseif ns.charDB and ns.charDB.unavailableQuests and ns.charDB.unavailableQuests[qid] then
                    local u = ns.charDB.unavailableQuests[qid]
                    ns.Print(string.format("  |cffffbb44Status: Automatiskt dold (NPC %s erbjöd inte questen).|r", (type(u) == "table" and u.npcName) or "?"))
                elseif Collector.skippedBreadcrumbs and Collector.skippedBreadcrumbs[qid] then
                    local sb = Collector.skippedBreadcrumbs[qid]
                    ns.Print(string.format("  |cffffbb44Status: Auto-filtrerad passerad hänvisningsquest (mål-NPC %s redan påbörjad via #%d).|r",
                        sb.targetNpcName or "?", sb.engagedQuestID or 0))
                end
            end
        end
    elseif cmd == "debug" then
        DB.DetectBackend()
        Collector.RefreshAll()
        local hasGlobal = (type(LibQuestieDB) == "table")
        local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("QuestieDB"))
            or (IsAddOnLoaded and IsAddOnLoaded("QuestieDB")) or false
        local raceID = 0
        if UnitRace then
            local _, _, rid = UnitRace("player")
            if rid and not issecretvalue(rid) then
                raceID = rid
            end
        end
        ns.Print(string.format("Debug v%s | QuestieDB laddad=%s | _G.LibQuestieDB=%s | Backend=%s | raceID=%s",
            ns.VERSION, tostring(loaded), tostring(hasGlobal), DB.GetBackendLabel(), tostring(raceID)))
        if Collector.lastRecStats then
            local st = Collector.lastRecStats
            ns.Print(string.format("Scan: total=%d | levelOk=%d | raceClassOk=%d | prereqOk=%d | serier=%d | nära=%d",
                st.total or 0, st.levelOk or 0, st.raceClassOk or 0, st.prereqOk or 0, st.chainsFound or 0, st.nearbyFound or 0))
        else
            ns.Print("Rekommendationer hittade (fallback): " .. tostring(#Collector.recommendations))
        end
    else
        ns.Print("Kommandon:")
        ns.Print("  /fqxp - Öppna/stäng fönstret")
        ns.Print("  /fqxp gjorda - Lista på gjorda quests")
        ns.Print("  /fqxp aktiva - Aktiva quests sorterade efter XP")
        ns.Print("  /fqxp har - Quests att plocka upp här / i närheten")
        ns.Print("  /fqxp serier - Bästa quest-serierna över hela Azeroth")
        ns.Print("  /fqxp zoner - Bästa zoner just nu rankade på XP")
        ns.Print("  /fqxp hud - Visa/göm Leveling HUD (XP/timme & Ding)")
        ns.Print("  /fqxp resetxp - Nollställ XP/timme-timern")
        ns.Print("  /fqxp export - Exportera all data som JSON (eller /fqxp text)")
        ns.Print("  /fqxp stats - Snabb sammanfattning i chatten")
        ns.Print("  /fqxp debug - Felsökning för QuestieDB & scan")
    end
end
