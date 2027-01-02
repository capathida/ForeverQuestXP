local _, ns = ...

local API = ns.API
local issecretvalue = issecretvalue or function() return false end

-- ============================================================================
-- Map, Coordinates, Waypoints & Distance Helpers (100% Taint-Free)
-- ============================================================================

local zoneNameToUiMapID = nil
local areaIDToUiMapIDCache = {}

function API.ClearAreaMapCache()
    areaIDToUiMapIDCache = {}
end

local function BuildZoneMapIndex()
    if zoneNameToUiMapID then return zoneNameToUiMapID end
    zoneNameToUiMapID = {}
    if not C_Map or not C_Map.GetMapChildrenInfo or not C_Map.GetMapInfo then
        return zoneNameToUiMapID
    end

    local roots = { 947, 946 }
    local curMap = API.GetPlayerMapID()
    if curMap then
        local m = curMap
        for _ = 1, 6 do
            local ok, info = pcall(C_Map.GetMapInfo, m)
            if not ok or not info then break end
            if info.name and info.mapType == 3 then
                zoneNameToUiMapID[info.name] = m
            end
            if not info.parentMapID or info.parentMapID == 0 or info.parentMapID == m then
                roots[#roots + 1] = m
                break
            end
            m = info.parentMapID
        end
    end

    local visited = {}
    for _, rootID in ipairs(roots) do
        if not visited[rootID] then
            visited[rootID] = true
            local ok, children = pcall(C_Map.GetMapChildrenInfo, rootID, nil, true)
            if ok and type(children) == "table" then
                for _, child in ipairs(children) do
                    if child.mapID and child.name then
                        if child.mapType == 3 or not zoneNameToUiMapID[child.name] then
                            zoneNameToUiMapID[child.name] = child.mapID
                        end
                    end
                end
            end
        end
    end

    return zoneNameToUiMapID
end

function API.GetUiMapIDByAreaID(areaID)
    areaID = tonumber(areaID) or 0
    if areaID <= 0 then return nil end
    if areaIDToUiMapIDCache[areaID] ~= nil then
        return areaIDToUiMapIDCache[areaID] or nil
    end

    -- 1. QuestieDB Support Forever areaIdToUiMapId (1100+ exakta mappningar!)
    local supportMap = ns.DB.GetAreaIdToUiMapIdTable and ns.DB.GetAreaIdToUiMapIdTable()
    if supportMap and type(supportMap[areaID]) == "number" and supportMap[areaID] > 0 then
        areaIDToUiMapIDCache[areaID] = supportMap[areaID]
        return supportMap[areaID]
    end

    -- 2. Questie ZoneDB om full Questie är laddad
    if ns.DB.zoneLookup and type(ns.DB.zoneLookup.GetUiMapIdByAreaId) == "function" then
        local ok, uiMapID = pcall(ns.DB.zoneLookup.GetUiMapIdByAreaId, ns.DB.zoneLookup, areaID)
        if ok and type(uiMapID) == "number" and uiMapID > 0 then
            areaIDToUiMapIDCache[areaID] = uiMapID
            return uiMapID
        end
    end

    -- 3. Blizzard zonnamn -> uiMapID fallback
    local areaName = API.GetZoneNameByAreaID(areaID)
    if areaName then
        local idx = BuildZoneMapIndex()
        local uiMapID = idx[areaName]
        if uiMapID then
            areaIDToUiMapIDCache[areaID] = uiMapID
            return uiMapID
        end
    end

    if ns.DB.backend ~= "none" then
        areaIDToUiMapIDCache[areaID] = false
    end
    return nil
end

function API.GetUiMapIDByZoneName(zoneName)
    if not zoneName or zoneName == "" then return nil end
    local idx = BuildZoneMapIndex()
    return idx[zoneName]
end

function API.GetPlayerWorldPos()
    local mapID = API.GetPlayerMapID()
    if not mapID or not C_Map or not C_Map.GetPlayerMapPosition then
        return API._lastValidPlayerPos
    end
    local okPos, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not okPos or not pos or issecretvalue(pos) then
        return { mapID = mapID }
    end

    local px = (not issecretvalue(pos.x)) and tonumber(pos.x) or nil
    local py = (not issecretvalue(pos.y)) and tonumber(pos.y) or nil
    local rawZone = GetRealZoneText and GetRealZoneText() or nil
    local rawSubZone = GetSubZoneText and GetSubZoneText() or nil
    local result = {
        mapID = mapID,
        x = px,
        y = py,
        zoneName = (rawZone and not issecretvalue(rawZone)) and rawZone or nil,
        subZoneName = (rawSubZone and not issecretvalue(rawSubZone)) and rawSubZone or nil,
        continentID = nil,
        worldX = nil,
        worldY = nil,
    }

    if px and py and C_Map.GetWorldPosFromMapPos then
        local okW, contID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, mapID, pos)
        if okW and contID and not issecretvalue(contID) and worldPos and not issecretvalue(worldPos) then
            local wx = (not issecretvalue(worldPos.x)) and tonumber(worldPos.x) or nil
            local wy = (not issecretvalue(worldPos.y)) and tonumber(worldPos.y) or nil
            if wx and wy then
                result.continentID = contID
                result.worldX = wx
                result.worldY = wy
            end
        end
    end
    if (result.x and result.x > 0) or (result.y and result.y > 0) then
        API._lastValidPlayerPos = result
    end
    return result
end

function API.ComputeDistanceYards(playerPos, targetMapID, targetX, targetY)
    if not playerPos or not targetMapID then
        return nil, false
    end

    local tx = tonumber(targetX) or 0.5
    local ty = tonumber(targetY) or 0.5
    if tx > 1 or ty > 1 then
        tx = tx / 100
        ty = ty / 100
    end

    if playerPos.worldX and playerPos.worldY and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local okW, contID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, targetMapID, CreateVector2D(tx, ty))
        if okW and contID and worldPos then
            if playerPos.continentID and contID ~= playerPos.continentID then
                return nil, true
            end
            local dx = worldPos.x - playerPos.worldX
            local dy = worldPos.y - playerPos.worldY
            return math.sqrt(dx * dx + dy * dy), false
        end
    end

    if playerPos.mapID == targetMapID and playerPos.x and playerPos.y then
        local dx = (tx - playerPos.x) * 2500
        local dy = (ty - playerPos.y) * 1666
        return math.sqrt(dx * dx + dy * dy), false
    end

    return nil, false
end

function API.GetTravelSpeedYdsPerSec(playerLevel)
    local lvl = tonumber(playerLevel) or (UnitLevel and UnitLevel("player")) or 1
    if lvl >= 60 then
        return 14.0 -- 100% mount
    elseif lvl >= 40 then
        return 11.2 -- 60% mount (WoW Forever mount från Lv 40)
    else
        return 7.0 -- Till fots (< Lv 40)
    end
end

function API.EstimateTravelSeconds(distYards, otherContinent, playerLevel)
    if otherContinent or not distYards then return nil end
    local speed = API.GetTravelSpeedYdsPerSec(playerLevel)
    if speed <= 0 then speed = 7.0 end
    return math.floor((math.max(0, distYards) / speed) + 0.5)
end

function ns.FormatTravelTime(seconds)
    if not seconds then return "" end
    seconds = math.floor(seconds + 0.5)
    if seconds < 15 then
        return "<15s"
    elseif seconds < 60 then
        return string.format("~%ds", seconds)
    elseif seconds < 600 then
        local m = math.floor(seconds / 60)
        local s = seconds % 60
        if s < 10 then
            return string.format("~%dm", m)
        end
        return string.format("~%dm %ds", m, s)
    else
        return string.format("~%dm", math.floor(seconds / 60 + 0.5))
    end
end

function API.GetHearthstoneInfo()
    local rawBind = (GetBindLocation and GetBindLocation()) or ""
    local bindLoc = (not issecretvalue(rawBind)) and rawBind or ""
    local innMap = ns.Data and ns.Data.Quests and ns.Data.Quests.INN_BIND_TO_ZONE
    local bindZone = (innMap and innMap[string.lower(bindLoc)]) or bindLoc
    local hasHS = false
    if GetItemCount then
        local okC, cnt = pcall(GetItemCount, 6948)
        if okC and cnt and not issecretvalue(cnt) and (tonumber(cnt) or 0) > 0 then
            hasHS = true
        end
    end
    local cdLeft = 0
    local isReady = false
    if hasHS then
        local cooldownSecret = C_Secrets and C_Secrets.ShouldCooldownsBeSecret and C_Secrets.ShouldCooldownsBeSecret()
        local startT, dur = 0, 0
        if not cooldownSecret then
            if C_Container and C_Container.GetItemCooldown then
                local ok, s, d = pcall(C_Container.GetItemCooldown, 6948)
                if ok and not (issecretvalue(s) or issecretvalue(d)) then
                    startT, dur = tonumber(s) or 0, tonumber(d) or 0
                end
            elseif GetItemCooldown then
                local ok, s, d = pcall(GetItemCooldown, 6948)
                if ok and not (issecretvalue(s) or issecretvalue(d)) then
                    startT, dur = tonumber(s) or 0, tonumber(d) or 0
                end
            end
        end
        if startT > 0 and dur > 1.5 and GetTime then
            cdLeft = math.max(0, math.floor((startT + dur) - GetTime() + 0.5))
        end
        isReady = (cdLeft <= 0)
    end
    return {
        bindLocation = bindLoc,
        bindZone = bindZone,
        hasItem = hasHS,
        isReady = isReady,
        cooldownLeft = cdLeft,
    }
end

function ns.FormatDistance(yards, otherContinent)
    if otherContinent then
        return "|cff888888Annan kont.|r"
    end
    if not yards then
        return "|cff666666-|r"
    end
    if yards < 350 then
        return string.format("|cff44dd66%d yd|r", math.floor(yards + 0.5))
    elseif yards < 1000 then
        return string.format("|cffeecc55%d yd|r", math.floor(yards + 0.5))
    elseif yards < 10000 then
        return string.format("|cffffffff%.1fk yd|r", yards / 1000)
    else
        return string.format("|cffaaaaaa%.0fk yd|r", yards / 1000)
    end
end

function API.GetActiveQuestMapLocation(questID)
    if not questID or questID <= 0 then return nil end

    if C_QuestLog and C_QuestLog.GetNextWaypoint then
        local ok, mapID, x, y = pcall(C_QuestLog.GetNextWaypoint, questID)
        if ok and mapID and mapID > 0 and x and y and (x > 0 or y > 0) then
            return { mapID = mapID, x = x, y = y, exact = true, source = "waypoint" }
        end
    end

    local uiMapID = nil
    if GetQuestUiMapID then
        local okM, m = pcall(GetQuestUiMapID, questID)
        if okM and type(m) == "number" and m > 0 then
            uiMapID = m
        end
    end

    if uiMapID and C_QuestLog and C_QuestLog.GetNextWaypointForMap then
        local ok, x, y = pcall(C_QuestLog.GetNextWaypointForMap, questID, uiMapID)
        if ok and x and y and (x > 0 or y > 0) then
            return { mapID = uiMapID, x = x, y = y, exact = true, source = "waypoint_map" }
        end
    end

    local playerMapID = API.GetPlayerMapID()
    if playerMapID and C_QuestLog and C_QuestLog.GetNextWaypointForMap then
        local ok, x, y = pcall(C_QuestLog.GetNextWaypointForMap, questID, playerMapID)
        if ok and x and y and (x > 0 or y > 0) then
            return { mapID = playerMapID, x = x, y = y, exact = true, source = "waypoint_player_map" }
        end
    end

    if uiMapID then
        return { mapID = uiMapID, x = 0.5, y = 0.5, exact = false, source = "quest_map" }
    end

    return nil
end

local function BuildWorldMapHyperlink(mapID, nx, ny, label, pinWasSet)
    if pinWasSet and C_Map and C_Map.GetUserWaypointHyperlink then
        local okL, link = pcall(C_Map.GetUserWaypointHyperlink)
        if okL and link and link ~= "" then
            return link
        end
    end
    if mapID and mapID > 0 and nx and ny then
        local xi = math.floor(nx * 10000 + 0.5)
        local yi = math.floor(ny * 10000 + 0.5)
        local text = label or string.format("Karta (%.1f, %.1f)", nx * 100, ny * 100)
        return string.format("|cffffff00|Hworldmap:%d:%d:%d|h[%s]|h|r", mapID, xi, yi, text)
    end
    return nil
end

function API.OpenQuestOnMap(questID, title, mapID, x, y, shareMode)
    local hasCoords = (mapID and mapID > 0 and x and y and (x > 0 or y > 0))
    local nx, ny = x, y
    if hasCoords and (nx > 1 or ny > 1) then
        nx = nx / 100
        ny = ny / 100
    end

    local zoneName = (mapID and API.GetMapName(mapID)) or "Okänd zon"
    local displayTitle = title or ("Quest #" .. tostring(questID or 0))
    local waypointLink = nil
    local pinWasSet = false

    -- 100% taint-fri: sätt Blizzard User Waypoint + tracking-pil
    if hasCoords and (not InCombatLockdown or not InCombatLockdown()) and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local canSet = true
        if C_Map.CanSetUserWaypointOnMap then
            local okCan, res = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
            if okCan then canSet = res and true or false end
        end
        if canSet then
            local point = UiMapPoint.CreateFromCoordinates(mapID, nx, ny)
            local okSet = pcall(C_Map.SetUserWaypoint, point)
            if okSet then
                pinWasSet = true
            end
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
        end
        waypointLink = BuildWorldMapHyperlink(mapID, nx, ny, string.format("%s (%.1f, %.1f)", zoneName, nx * 100, ny * 100), pinWasSet)
    elseif hasCoords then
        waypointLink = BuildWorldMapHyperlink(mapID, nx, ny, string.format("%s (%.1f, %.1f)", zoneName, nx * 100, ny * 100), false)
    end

    -- TomTom-stöd om spelaren har TomTom installerat
    if hasCoords and TomTom and type(TomTom.AddWaypoint) == "function" then
        pcall(TomTom.AddWaypoint, TomTom, mapID, nx, ny, {
            title = displayTitle,
            persistent = false,
            minimap = true,
            world = true,
        })
    end

    -- Shift+klick: dela plats helt utan ChatEdit_InsertLink (noll taint!)
    if shareMode then
        local shareText
        if hasCoords then
            shareText = string.format("%s - %s (%.1f, %.1f) | /way #%d %.1f %.1f %s",
                displayTitle, zoneName, nx * 100, ny * 100, mapID, nx * 100, ny * 100, displayTitle)
        else
            shareText = string.format("%s - %s (Quest #%s)", displayTitle, zoneName, tostring(questID or 0))
        end

        if waypointLink then
            ns.Print(string.format("Dela |cffffffff%s|r: %s (Shift-klicka länken i chatten eller kopiera i rutan)", displayTitle, waypointLink))
        else
            ns.Print("Dela: " .. shareText)
        end

        if ns.UI and ns.UI.ShowShareDialog then
            ns.UI.ShowShareDialog(displayTitle, shareText)
        end
        return true
    end

    -- Vanligt vänsterklick: sätt pin + öppna kartan taint-fritt via C_Map.OpenWorldMap!
    if mapID and mapID > 0 then
        if InCombatLockdown and InCombatLockdown() then
            ns.Print("Kan inte öppna kartan eller sätta nål i strid – klicka igen (eller klicka länken) efter striden!")
        elseif C_Map and C_Map.OpenWorldMap then
            pcall(C_Map.OpenWorldMap, mapID)
        elseif securecall and OpenWorldMap then
            pcall(securecall, OpenWorldMap, mapID)
        end

        if waypointLink then
            ns.Print(string.format("Öppnade karta med nål för |cffffffff%s|r (%s %.1f, %.1f): %s",
                displayTitle, zoneName, nx * 100, ny * 100, waypointLink))
        else
            ns.Print(string.format("Öppnade |cff4cc9f0%s|r för |cffffffff%s|r (inga exakta koordinater ännu).", zoneName, displayTitle))
        end
        return true
    else
        ns.Print("Hittade inga kartkoordinater för denna quest ännu.")
        return false
    end
end
