local ADDON_NAME, ns = ...

local Collector = ns.Collector
local DB = ns.DB
local UI = ns.UI

-- ============================================================================
-- Central Event Dispatcher & Debounced Schedulers
-- ============================================================================

local eventFrame = CreateFrame("Frame")
local pendingRefresh = false
local pendingBagScan = false
local pendingBagWriteSnap = false
local pendingQuestLogScan = false
local pendingCombatSync = false
local ScheduleRefresh

local function ScheduleCombatStateSync(syncSecure)
    if syncSecure and ns.Combat then
        ns.Combat._pendingSecureSync = true
    end
    if pendingCombatSync then return end
    pendingCombatSync = true
    local function DoCSync()
        pendingCombatSync = false
        if ns.Combat then
            pcall(ns.Combat.EvaluateGroupAndState)
            if ns.Combat._pendingSecureSync and not (InCombatLockdown and InCombatLockdown()) then
                ns.Combat.SyncSecureButtons()
            end
            pcall(ns.Combat.UpdateHUD)
        end
        if UI.frame and UI.frame:IsShown() and UI.currentTab == 9 then
            local nowT = (GetTime and GetTime()) or 0
            if nowT - (UI._lastCombatTabRender or 0) >= 1.0 then
                UI._lastCombatTabRender = nowT
                UI.RenderList()
            end
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, DoCSync)
    else
        DoCSync()
    end
end

local function ScheduleBagAndProfScan(writeSnap)
    if writeSnap then
        pendingBagWriteSnap = true
    end
    if pendingBagScan then return end
    pendingBagScan = true
    local function DoScan()
        pendingBagScan = false
        local doWrite = pendingBagWriteSnap
        pendingBagWriteSnap = false
        if ns.Gear and ns.Gear.Scan then
            ns.Gear.Scan()
        end
        if ns.Professions then
            if BankFrame and BankFrame:IsShown() and ns.Professions.SnapshotBank then
                ns.Professions.SnapshotBank(true)
            elseif ns.Professions.Scan then
                ns.Professions.Scan()
            end
        end
        if doWrite then
            Collector.WriteMCPSnapshot()
        end
        if UI.frame and UI.frame:IsShown() and (UI.currentTab == 6 or UI.currentTab == 7 or UI.currentTab == 9) then
            UI.RenderList()
        end
        if ns.Combat and ns.Combat.UpdateHUD then
            ns.Combat.UpdateHUD()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.35, DoScan)
    else
        DoScan()
    end
end

local function ScheduleQuestLogScan()
    if pendingQuestLogScan then return end
    pendingQuestLogScan = true
    local function DoQScan()
        pendingQuestLogScan = false
        Collector.ScanActive()
        if Collector.BuildAutoRoute then
            Collector.BuildAutoRoute(6)
        end
        if ns.HUD and ns.HUD.Update then
            ns.HUD.Update()
        end
        if UI.frame and UI.frame:IsShown() then
            ScheduleRefresh(0.4)
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.25, DoQScan)
    else
        DoQScan()
    end
end

ScheduleRefresh = function(delay)
    if pendingRefresh then return end
    pendingRefresh = true
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or 0.4, function()
            pendingRefresh = false
            Collector.RefreshAll()
            if UI.frame and UI.frame:IsShown() then
                UI.RenderList()
            end
            if ns.HUD and ns.HUD.Update then
                ns.HUD.Update()
            end
        end)
    else
        pendingRefresh = false
        Collector.RefreshAll()
        if UI.frame and UI.frame:IsShown() then
            UI.RenderList()
        end
        if ns.HUD and ns.HUD.Update then
            ns.HUD.Update()
        end
    end
end

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("QUEST_ACCEPTED")
eventFrame:RegisterEvent("QUEST_TURNED_IN")
eventFrame:RegisterEvent("PLAYER_XP_UPDATE")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("QUEST_DATA_LOAD_RESULT")
eventFrame:RegisterEvent("GOSSIP_SHOW")
eventFrame:RegisterEvent("GOSSIP_CLOSED")
eventFrame:RegisterEvent("QUEST_GREETING")
eventFrame:RegisterEvent("QUEST_DETAIL")
eventFrame:RegisterEvent("QUEST_FINISHED")
eventFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
eventFrame:RegisterEvent("BANKFRAME_OPENED")
eventFrame:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
eventFrame:RegisterEvent("SKILL_LINES_CHANGED")
pcall(function() eventFrame:RegisterEvent("TRADE_SKILL_SHOW") end)
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
eventFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
eventFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
eventFrame:RegisterEvent("CHAT_MSG_LOOT")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
eventFrame:RegisterEvent("UNIT_AURA")
pcall(function() eventFrame:RegisterEvent("UNIT_POWER_UPDATE") end)
pcall(function() eventFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED") end)
pcall(function() eventFrame:RegisterEvent("SPELLS_CHANGED") end)
pcall(function() eventFrame:RegisterEvent("TRAINER_SHOW") end)
pcall(function() eventFrame:RegisterEvent("AUCTION_ITEM_LIST_UPDATE") end)
pcall(function() eventFrame:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
eventFrame:RegisterEvent("PLAYER_LOGOUT")

eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        ns.InitSavedVariables()
        DB.DetectBackend()
        UI.CreateMinimapButton()
        if ns.HUD and ns.HUD.Init then
            ns.HUD.Init()
        end
        if ns.Combat and ns.Combat.Init then
            ns.Combat.Init()
        end
        ns.Print("Laddad v" .. ns.VERSION .. " (" .. DB.GetBackendLabel() .. "). Skriv |cffffffff/fqxp|r för att öppna.")

    elseif event == "PLAYER_ENTERING_WORLD" then
        DB.DetectBackend()
        if ns.HUD and ns.HUD.OnEnteringWorld then
            ns.HUD.OnEnteringWorld()
        end
        if ns.Combat then
            ns.Combat.ScanKnownSpells()
            ns.Combat.EvaluateGroupAndState()
            ns.Combat.SyncSecureButtons()
            ns.Combat.UpdateHUD()
        end
        ScheduleRefresh(1.2)

    elseif event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" or event == "CHAT_MSG_COMBAT_XP_GAIN" then
        if ns.HUD and ns.HUD.OnXPChanged then
            ns.HUD.OnXPChanged(event == "PLAYER_LEVEL_UP" and arg1 or nil)
        end
        if event == "PLAYER_LEVEL_UP" and ns.HUD and ns.HUD.OnLevelUp then
            ns.HUD.OnLevelUp(arg1)
        end
        if event ~= "CHAT_MSG_COMBAT_XP_GAIN" then
            ScheduleRefresh(0.4)
        end

    elseif event == "QUEST_ACCEPTED" then
        local qid = (type(arg2) == "number" and arg2 > 0) and arg2 or arg1
        Collector.RecordAccepted(qid)
        ScheduleRefresh(0.5)

    elseif event == "QUEST_TURNED_IN" then
        Collector.RecordTurnIn(arg1, arg2)
        if ns.HUD and ns.HUD.RecordQuestTurnInXP then
            ns.HUD.RecordQuestTurnInXP(arg2)
        end
        ScheduleRefresh(0.5)

    elseif event == "QUEST_DATA_LOAD_RESULT" then
        local questID, success = arg1, arg2
        if success and questID then
            local title = ns.API.GetTitleForQuestID(questID)
            if title then
                ns.CacheQuestInfo(questID, title, nil, nil, nil, "blizzard")
                for _, item in ipairs(Collector.completedList) do
                    if item.questID == questID then
                        item.name = title
                        item.hasName = true
                        break
                    end
                end
                if UI.frame and UI.frame:IsShown() and UI.currentTab == 1 then
                    UI.UpdateVisibleRows()
                end
            end
        end

    elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" or event == "QUEST_DETAIL" then
        if Collector.VerifyNpcDialog and Collector.VerifyNpcDialog(event) then
            if UI.frame and UI.frame:IsShown() then
                UI.RenderList()
            end
            if ns.HUD and ns.HUD.Update then
                ns.HUD.Update()
            end
        end

    elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" then
        if Collector._lastDialog then
            Collector._lastDialog.npcID = nil
            Collector._lastDialog.time = 0
        end

    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "BAG_UPDATE_DELAYED" then
        if event == "PLAYER_EQUIPMENT_CHANGED" and ns.Gear and ns.Gear.OnEquipmentChanged then
            ns.Gear.OnEquipmentChanged(arg1, arg2)
        end
        ScheduleBagAndProfScan(event == "PLAYER_EQUIPMENT_CHANGED")

    elseif event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
        if ns.Professions and ns.Professions.SnapshotBank then
            ns.Professions.SnapshotBank(event ~= "BANKFRAME_OPENED")
        end
        if UI.frame and UI.frame:IsShown() and UI.currentTab == 7 then
            UI.RenderList()
        end

    elseif event == "SKILL_LINES_CHANGED" or event == "TRADE_SKILL_SHOW" then
        if ns.Professions then
            if BankFrame and BankFrame:IsShown() and ns.Professions.SnapshotBank then
                ns.Professions.SnapshotBank(true)
            elseif ns.Professions.Scan then
                ns.Professions.Scan()
            end
        end
        if UI.frame and UI.frame:IsShown() and UI.currentTab == 7 then
            UI.RenderList()
        end

    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if ns.Gear and ns.Gear.OnItemInfoReceived and ns.Gear.OnItemInfoReceived(arg1, arg2) then
            if UI.frame and UI.frame:IsShown() and UI.currentTab == 6 then
                UI.UpdateVisibleRows()
            end
        end

    elseif event == "AUCTION_HOUSE_SHOW" then
        if ns.Gear then
            ns.Gear.isAHOpen = true
            if ns.Gear.Scan then ns.Gear.Scan() end
            local weak = ns.Gear.summary and ns.Gear.summary.weakCount or 0
            if weak > 0 then
                ns.Print(string.format(
                    "Auction House öppet! Du har |cffffd166%d svag(a) gear-slot(s)|r – öppna |cffffffff/fqxp gear|r och klicka |cff44dd66Skanna AH|r för billigaste uppgraderingarna just nu!",
                    weak
                ))
            end
        end
        if UI.frame and UI.frame:IsShown() and (UI.currentTab == 6 or UI.currentTab == 7) then
            UI.UpdateHeaderAndControls()
        end

    elseif event == "AUCTION_HOUSE_CLOSED" then
        if ns.Gear then
            ns.Gear.isAHOpen = false
        end
        if UI.frame and UI.frame:IsShown() and (UI.currentTab == 6 or UI.currentTab == 7) then
            UI.UpdateHeaderAndControls()
        end

    elseif event == "AUCTION_ITEM_LIST_UPDATE" or event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        if ns.Professions and ns.Professions.ahScan and ns.Professions.ahScan.active and ns.Professions.OnAHSellResultsUpdate then
            ns.Professions.OnAHSellResultsUpdate(event)
        elseif ns.Gear and ns.Gear.OnAHResultsUpdate then
            ns.Gear.OnAHResultsUpdate(event)
        end

    elseif event == "CHAT_MSG_LOOT" then
        if arg1 and not (issecretvalue and issecretvalue(arg1)) and ns.Gear and ns.Gear.HandleLootMessage then
            ns.Gear.HandleLootMessage(arg1)
        end

    elseif event == "TRAINER_SHOW" then
        if ns.HUD and ns.HUD.OnTrainerOpened then
            ns.HUD.OnTrainerOpened()
        end

    elseif event == "GROUP_ROSTER_UPDATE" or event == "SPELLS_CHANGED" then
        if event == "SPELLS_CHANGED" and ns.Combat and ns.Combat.ScanKnownSpells then
            ns.Combat.ScanKnownSpells()
        end
        ScheduleCombatStateSync(true)

    elseif event == "UNIT_AURA" then
        if arg1 and not (issecretvalue and issecretvalue(arg1)) and (arg1 == "player" or (type(arg1) == "string" and string.find(arg1, "^party%d$"))) then
            ScheduleCombatStateSync(false)
        end

    elseif event == "PLAYER_TARGET_CHANGED" then
        ScheduleCombatStateSync(false)

    elseif event == "UNIT_POWER_UPDATE" then
        if ns.Combat and ns.Combat.OnUnitPowerUpdate then
            pcall(ns.Combat.OnUnitPowerUpdate, arg1, arg2)
        end

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if ns.Combat and ns.Combat.OnSpellCastSucceeded then
            pcall(ns.Combat.OnSpellCastSucceeded, arg1, arg2, arg3)
        end

    elseif event == "PLAYER_REGEN_DISABLED" then
        if UI.frame then
            pcall(UI.frame.EnableKeyboard, UI.frame, false)
        end
        if ns.Combat and ns.Combat.OnRegenDisabled then
            ns.Combat.OnRegenDisabled()
        end
        ScheduleCombatStateSync(false)

    elseif event == "PLAYER_REGEN_ENABLED" then
        if UI.frame and UI.frame:IsShown() then
            if UI.SyncEscapeKeyCapture then UI.SyncEscapeKeyCapture(UI.frame) end
        end
        if ns.Combat and ns.Combat.OnRegenEnabled then
            ns.Combat.OnRegenEnabled()
        end

    elseif event == "PLAYER_LOGOUT" then
        Collector.WriteMCPSnapshot()

    elseif event == "QUEST_LOG_UPDATE" then
        ScheduleQuestLogScan()

    elseif event == "ZONE_CHANGED_NEW_AREA" then
        if ns.HUD and ns.HUD.OnCityEntered then
            local zn = GetRealZoneText and GetRealZoneText() or ""
            ns.HUD.OnCityEntered(zn)
        end
        ScheduleRefresh(0.6)
    end
end)

ns.Events = {
    frame = eventFrame,
    ScheduleRefresh = ScheduleRefresh,
    ScheduleBagAndProfScan = ScheduleBagAndProfScan,
    ScheduleQuestLogScan = ScheduleQuestLogScan,
    ScheduleCombatStateSync = ScheduleCombatStateSync,
}
