local _, ns = ...

local DB = ns.DB
local Collector = ns.Collector
local Gear = ns.Gear

local QUALITY_COLORS = ns.Data.Gear.QUALITY_COLORS

local GetPlayerClassProfile = Gear._GetPlayerClassProfile
local SafeItemInfoInstant = Gear._SafeItemInfoInstant
local SafeItemInfo = Gear._SafeItemInfo
local AdjustWeaponEffectiveIlvl = Gear._AdjustWeaponEffectiveIlvl
local FormatItemStats = Gear._FormatItemStats
local IsItemUsableByPlayer = Gear._IsItemUsableByPlayer
local EvaluateItemStatsForClass = Gear._EvaluateItemStatsForClass

-- ============================================================================
-- Live Auction House Skanner (stöder både Classic AH och modern C_AuctionHouse)
-- ============================================================================

function Gear.IsAHOpen()
    if Gear.isAHOpen then return true end
    if AuctionFrame and AuctionFrame:IsShown() then return true end
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then return true end
    return false
end

local function ResolveInventoryType(slotRec)
    if not slotRec then return nil end
    if slotRec.invEnum and Enum and Enum.InventoryType and Enum.InventoryType[slotRec.invEnum] then
        return Enum.InventoryType[slotRec.invEnum]
    end
    return slotRec.invType
end

local function NotifyUIRefresh()
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then
        ns.UI.RenderList()
    end
end

local function FinishAHScan(aborted)
    local st = Gear.ahScan
    st.active = false
    st.awaiting = false

    Gear.Scan()
    if Collector.WriteMCPSnapshot then
        Collector.WriteMCPSnapshot()
    end
    NotifyUIRefresh()

    if aborted then
        ns.Print("AH-skanning avbruten (Auction House stängdes).")
        return
    end

    if #st.resultsSummary > 0 then
        ns.Print(string.format("|cff44dd66AH-skanning klar!|r Hittade billiga uppgraderingar för %d slot(s):", #st.resultsSummary))
        for _, line in ipairs(st.resultsSummary) do
            ns.Print("  • " .. line)
        end
        ns.Print("Se alla detaljer i |cffffffff6. Utrustning|r (Shift+klick fyller i namnet direkt i AH!).")
    else
        ns.Print("|cffffd166AH-skanning klar:|r Hittade inga billiga uppgraderingar med Buyout på AH just nu för dina skannade slots.")
    end
end

local function SendNextAHQuery()
    local st = Gear.ahScan
    if not st.active then return end
    if not Gear.IsAHOpen() then
        FinishAHScan(true)
        return
    end

    local now = GetTime and GetTime() or 0
    if st.awaiting then
        if (now - (st.sentAt or 0)) < 5.5 then
            return
        end
        -- Timeout på denna slot -> gå vidare
        st.awaiting = false
        st.index = st.index + 1
    end

    local job = st.queue[st.index]
    if not job then
        FinishAHScan(false)
        return
    end

    local sl = job.primarySlot
    local invType = ResolveInventoryType(sl)
    local classID = sl.isWeapon and 2 or 4
    local subClassID = sl.isArmor and sl.primaryArmor or nil

    if st.mode == "modern" and C_AuctionHouse and C_AuctionHouse.SendBrowseQuery then
        if (now - (st.sentAt or 0)) < 0.7 then
            return
        end
        local filters = {}
        if Enum and Enum.AuctionHouseFilter then
            if Enum.AuctionHouseFilter.UsableOnly then filters[#filters + 1] = Enum.AuctionHouseFilter.UsableOnly end
            if Enum.AuctionHouseFilter.UncommonQuality then filters[#filters + 1] = Enum.AuctionHouseFilter.UncommonQuality end
            if Enum.AuctionHouseFilter.RareQuality then filters[#filters + 1] = Enum.AuctionHouseFilter.RareQuality end
        end
        local sorts = {}
        if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
            sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
        end
        local classFilters = {}
        if invType then
            classFilters[1] = { classID = classID, subClassID = subClassID, inventoryType = invType }
        elseif classID then
            classFilters[1] = { classID = classID, subClassID = subClassID }
        end

        st.awaiting = true
        st.sentAt = now
        NotifyUIRefresh()
        pcall(C_AuctionHouse.SendBrowseQuery, {
            searchString = "",
            sorts = sorts,
            filters = filters,
            minLevel = sl.ahMinLvl or 1,
            maxLevel = sl.ahMaxLvl or 60,
            itemClassFilters = classFilters,
        })
        return
    end

    -- Classic AH API
    if QueryAuctionItems then
        local canQuery = true
        if CanSendAuctionQuery then
            local okC, cq = pcall(CanSendAuctionQuery)
            if okC then canQuery = cq and true or false end
        end
        if not canQuery then
            return
        end

        -- Sortera billigast Buyout först om möjligt
        if SortAuctionSetSort then
            pcall(SortAuctionSetSort, "list", "buyout", false)
        end

        local filterData
        if invType then
            filterData = { { classID = classID, subClassID = subClassID, inventoryType = invType } }
        else
            filterData = { { classID = classID, subClassID = subClassID } }
        end

        st.awaiting = true
        st.sentAt = now
        NotifyUIRefresh()
        local okQ = pcall(QueryAuctionItems, "", sl.ahMinLvl or 1, sl.ahMaxLvl or 60, 0, true, 2, false, false, filterData)
        if not okQ then
            -- Fallback utan filterData om äldre klient
            pcall(QueryAuctionItems, sl.ahQuerySuffix or "", sl.ahMinLvl or 1, sl.ahMaxLvl or 60, 0, true, 2, false, false)
        end
    else
        FinishAHScan(true)
    end
end

local function ScheduleAHPump()
    if not Gear.ahScan.active then return end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.35, function()
            if Gear.ahScan.active then
                SendNextAHQuery()
                if Gear.ahScan.active then
                    ScheduleAHPump()
                end
            end
        end)
    end
end

local function EvaluateCandidateStats(cand, profile)
    return EvaluateItemStatsForClass(cand.name, cand.statsTable, profile)
end

local function CollectAndStoreDeals(job, rawCandidates)
    local sl = job.primarySlot
    local profile, classToken = GetPlayerClassProfile()
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    local valid = {}
    local seenByName = {}
    local filteredBadStats = 0

    for _, cand in ipairs(rawCandidates) do
        local buyout = tonumber(cand.buyoutCopper) or 0
        if buyout > 0 and (cand.quality or 0) >= 2 then
            local equipLoc = cand.equipLoc or ""
            local matchesSlot = (equipLoc ~= "" and sl.equipLocs and sl.equipLocs[equipLoc]) and true or false
            if matchesSlot and (sl.isOffhand and (equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONOFFHAND") and not profile.canDualWield) then
                matchesSlot = false
            end
            if matchesSlot then
                local usable = IsItemUsableByPlayer({
                    classID = cand.classID,
                    subClassID = cand.subClassID,
                    equipLoc = equipLoc,
                    reqLvl = cand.minLvl or 0,
                }, profile, playerLevel)
                -- För rustnings-slots: kräv rätt primär rustningstyp (t.ex. Mail för Lv 30 Paladin)
                local armorOk = usable
                if armorOk and sl.isArmor and cand.classID == 4 and cand.subClassID and cand.subClassID > 0 and cand.subClassID < (sl.primaryArmor or 1) then
                    armorOk = false
                end
                if armorOk then
                    local effIlvl = cand.ilvl or 0
                    if cand.quality == 3 then effIlvl = effIlvl + 5
                    elseif cand.quality >= 4 then effIlvl = effIlvl + 10 end
                    if cand.classID == 2 then
                        effIlvl = AdjustWeaponEffectiveIlvl(effIlvl, equipLoc, cand.statsTable, classToken)
                    end

                    local isUpgrade = (not sl.hasItem)
                        or sl.wrongArmor
                        or (sl.quality <= 1)
                        or (effIlvl >= (sl.effectiveIlvl or 0) + 1)
                    if isUpgrade then
                        local statsOk, isGoodMatch = EvaluateCandidateStats(cand, profile)
                        if not statsOk then
                            filteredBadStats = filteredBadStats + 1
                        else
                            cand.isGoodMatch = isGoodMatch
                            local key = string.lower(cand.name or "")
                            local prev = seenByName[key]
                            if not prev or buyout < prev.buyoutCopper then
                                seenByName[key] = cand
                            end
                        end
                    end
                end
            end
        end
    end

    for _, c in pairs(seenByName) do
        valid[#valid + 1] = c
    end
    table.sort(valid, function(a, b)
        -- Prioritera träffar med bekräftat bra stats för klassen, därefter billigast Buyout!
        local ga, gb = a.isGoodMatch and 1 or 0, b.isGoodMatch and 1 or 0
        if ga ~= gb then
            return ga > gb
        end
        if a.buyoutCopper ~= b.buyoutCopper then
            return a.buyoutCopper < b.buyoutCopper
        end
        return (a.ilvl or 0) > (b.ilvl or 0)
    end)

    local top3 = {}
    for i = 1, math.min(3, #valid) do
        top3[i] = valid[i]
    end

    if ns.charDB then
        ns.charDB.ahScanCache = ns.charDB.ahScanCache or {}
        local nowUnix = time and time() or 0
        for _, targetKey in ipairs(job.slotKeys) do
            ns.charDB.ahScanCache[targetKey] = {
                scannedAt = nowUnix,
                deals = top3,
                filteredBadStats = filteredBadStats,
            }
        end
    end

    if top3[1] then
        local best = top3[1]
        local statPart = (best.statsStr and best.statsStr ~= "") and (" (" .. best.statsStr .. ")") or ""
        local skipNote = (filteredBadStats > 0) and string.format(" |cffaaaaaa(%d fel-stat bortfiltrerade)|r", filteredBadStats) or ""
        Gear.ahScan.resultsSummary[#Gear.ahScan.resultsSummary + 1] = string.format(
            "|cff88aacc%s:|r |cff%s%s|r iLvl %d%s – |cff44dd66%s|r%s",
            sl.label or "", QUALITY_COLORS[best.quality or 2] or "1eff00",
            best.name or "", best.ilvl or 0, statPart, Gear.FormatMoney(best.buyoutCopper), skipNote
        )
    end
end

function Gear.OnAHResultsUpdate(eventType)
    local st = Gear.ahScan
    if not st.active or not st.awaiting then return end
    local job = st.queue[st.index]
    if not job then return end

    local candidates = {}

    if eventType == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" and C_AuctionHouse and C_AuctionHouse.GetBrowseResults then
        if C_AuctionHouse.HasFullBrowseResults then
            local okFull, isFull = pcall(C_AuctionHouse.HasFullBrowseResults)
            local now = GetTime and GetTime() or 0
            if okFull and not isFull and (now - (st.sentAt or 0)) < 2.5 then
                return
            end
        end
        local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
        if ok and type(results) == "table" then
            for _, res in ipairs(results) do
                local iid = res.itemKey and res.itemKey.itemID or nil
                local buyout = tonumber(res.minPrice) or 0
                if iid and buyout > 0 then
                    local _, _, _, eLoc, _, cID, scID = SafeItemInfoInstant(iid)
                    local iName, qual = nil, nil
                    -- 1. Hämta namn/kvalitet från C_AuctionHouse.GetItemKeyInfo FÖRST så random suffixes ("of the Bear"/"of the Owl") bevaras!
                    if C_AuctionHouse.GetItemKeyInfo and res.itemKey then
                        local okK, kInfo = pcall(C_AuctionHouse.GetItemKeyInfo, res.itemKey)
                        if okK and type(kInfo) == "table" then
                            if kInfo.itemName and kInfo.itemName ~= "" then
                                iName = kInfo.itemName
                            end
                            if kInfo.quality then
                                qual = kInfo.quality
                            end
                        end
                    end
                    local gName, gLink, gQual, gIlvl, gMinLvl = SafeItemInfo(iid)
                    if not iName or iName == "" then iName = gName end
                    local iLink = gLink
                    qual = qual or gQual
                    local ilvl = gIlvl
                    local minLvl = gMinLvl
                    -- 2. Synkron fallback via QuestieDB (ger alltid riktigt namn + iLvl direkt!)
                    local qMeta = DB.GetItemMeta and DB.GetItemMeta(iid) or nil
                    if (not iName or iName == "") and qMeta and qMeta.name then
                        iName = qMeta.name
                    end
                    if (not ilvl or ilvl == 0) then
                        ilvl = (res.itemKey and res.itemKey.itemLevel) or (qMeta and qMeta.ilvl) or 0
                    end
                    if (not minLvl or minLvl == 0) and qMeta and qMeta.reqLvl then
                        minLvl = qMeta.reqLvl
                    end
                    if not iLink and C_Item and C_Item.RequestLoadItemDataByID then
                        pcall(C_Item.RequestLoadItemDataByID, iid)
                    end
                    local statsStr, statsTable = "", nil
                    if iLink then
                        statsStr, statsTable = FormatItemStats(iLink)
                    end
                    candidates[#candidates + 1] = {
                        itemID = iid,
                        name = iName or ("Item #" .. iid),
                        link = iLink,
                        quality = qual or 2,
                        ilvl = ilvl or 0,
                        minLvl = minLvl or 0,
                        classID = cID or (qMeta and qMeta.classID) or 0,
                        subClassID = scID or (qMeta and qMeta.subClassID) or 0,
                        equipLoc = eLoc or "",
                        buyoutCopper = buyout,
                        statsStr = statsStr,
                        statsTable = statsTable,
                    }
                end
            end
        end
    elseif eventType == "AUCTION_ITEM_LIST_UPDATE" and GetNumAuctionItems and GetAuctionItemInfo then
        local okNum, numBatch = pcall(GetNumAuctionItems, "list")
        numBatch = (okNum and tonumber(numBatch)) or 0
        for i = 1, numBatch do
            local okI, name, _, count, quality, canUse, level, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = pcall(GetAuctionItemInfo, "list", i)
            if okI and name and (buyoutPrice or 0) > 0 and (canUse ~= false) then
                local link = GetAuctionItemLink and GetAuctionItemLink("list", i) or nil
                local ref = link or itemId
                if ref then
                    local iid, _, _, eLoc, _, cID, scID = SafeItemInfoInstant(ref)
                    local resolvedID = iid or itemId
                    local _, _, gQual, ilvl, minLvl = SafeItemInfo(ref)
                    if link and GetDetailedItemLevelInfo then
                        local okD, dIlvl = pcall(GetDetailedItemLevelInfo, link)
                        if okD and type(dIlvl) == "number" and dIlvl > 0 then ilvl = dIlvl end
                    end
                    local qMeta = (resolvedID and DB.GetItemMeta) and DB.GetItemMeta(resolvedID) or nil
                    if (not ilvl or ilvl == 0) and qMeta and qMeta.ilvl and qMeta.ilvl > 0 then
                        ilvl = qMeta.ilvl
                    end
                    if not minLvl or minLvl == 0 then
                        minLvl = (level and level > 0 and level) or (qMeta and qMeta.reqLvl) or 0
                    end
                    if (not ilvl or ilvl == 0) and resolvedID and C_Item and C_Item.RequestLoadItemDataByID then
                        pcall(C_Item.RequestLoadItemDataByID, resolvedID)
                    end
                    local statsStr, statsTable = "", nil
                    if link then
                        statsStr, statsTable = FormatItemStats(link)
                    end
                    local unitBuyout = (count and count > 1) and math.floor(buyoutPrice / count) or buyoutPrice
                    candidates[#candidates + 1] = {
                        itemID = resolvedID or 0,
                        name = name,
                        link = link,
                        quality = quality or gQual or 2,
                        ilvl = ilvl or 0,
                        minLvl = minLvl or 0,
                        classID = cID or (qMeta and qMeta.classID) or 0,
                        subClassID = scID or (qMeta and qMeta.subClassID) or 0,
                        equipLoc = eLoc or "",
                        buyoutCopper = unitBuyout,
                        statsStr = statsStr,
                        statsTable = statsTable,
                    }
                end
            end
        end
    end

    CollectAndStoreDeals(job, candidates)
    st.awaiting = false
    st.index = st.index + 1
    NotifyUIRefresh()
    SendNextAHQuery()
end

function Gear.StartAHScan()
    if Gear.ahScan.active then
        ns.Print("AH-skanning pågår redan...")
        return false
    end
    if ns.Professions and ns.Professions.ahScan and ns.Professions.ahScan.active then
        ns.Print("Vänta tills yrkes-skanningen på AH är klar först.")
        return false
    end
    if not Gear.IsAHOpen() then
        ns.Print("|cffffd166Öppna Auction House först|r (t.ex. i Ironforge eller Stormwind) och klicka sen på |cffffffffSkanna AH|r!")
        return false
    end

    Gear.Scan()
    local queue = {}
    local seenAhSlot = {}

    -- 1. Prioritera alla svaga/tomma slots (urgency >= 1)
    local sortedSlots = {}
    for _, sl in ipairs(Gear.slots or {}) do
        if not sl.notApplicable and (sl.invType or sl.isWeapon) then
            sortedSlots[#sortedSlots + 1] = sl
        end
    end
    table.sort(sortedSlots, function(a, b)
        if a.urgency ~= b.urgency then return a.urgency > b.urgency end
        return (a.deficit or 0) > (b.deficit or 0)
    end)

    for _, sl in ipairs(sortedSlots) do
        if sl.urgency >= 1 then
            local bucket = seenAhSlot[sl.ahSlot]
            if bucket then
                bucket.slotKeys[#bucket.slotKeys + 1] = sl.key
            else
                local job = { primarySlot = sl, slotKeys = { sl.key } }
                seenAhSlot[sl.ahSlot] = job
                queue[#queue + 1] = job
            end
        end
    end

    -- Om inga slots är markerade som svaga -> skanna de 3 lägsta iLvl-slotsen ändå!
    if #queue == 0 then
        for i = 1, math.min(3, #sortedSlots) do
            local sl = sortedSlots[i]
            queue[#queue + 1] = { primarySlot = sl, slotKeys = { sl.key } }
        end
    end

    local mode = (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and AuctionHouseFrame and AuctionHouseFrame:IsShown())
        and "modern" or "classic"

    Gear.ahScan = {
        active = true,
        mode = mode,
        queue = queue,
        index = 1,
        awaiting = false,
        sentAt = 0,
        resultsSummary = {},
    }

    ns.Print(string.format("|cff4cc9f0Skannar Auction House|r efter billiga uppgraderingar för |cffffffff%d slot(s)|r...", #queue))
    NotifyUIRefresh()
    SendNextAHQuery()
    ScheduleAHPump()
    return true
end

-- ============================================================================
-- Auction House Snabbsökning / Kopierbar guide
-- ============================================================================

function Gear.TriggerAHSearch(slotRec)
    if not slotRec then return end
    local bestDeal = slotRec.bestAHDeal
    local dealName = bestDeal and bestDeal.name or nil
    if bestDeal and bestDeal.itemID and (not dealName or dealName == "" or string.find(dealName, "^Item #")) then
        local gName = SafeItemInfo(bestDeal.itemID)
        local qm = (not gName and DB.GetItemMeta) and DB.GetItemMeta(bestDeal.itemID) or nil
        dealName = gName or (qm and qm.name) or nil
        if dealName then
            bestDeal.name = dealName
        end
    end
    local hasRealDealName = (dealName ~= nil and dealName ~= "" and not string.find(dealName, "^Item #"))
    local searchText = hasRealDealName and dealName or (slotRec.ahQuerySuffix or "")

    -- Classic Auction House (AuctionFrame)
    if AuctionFrame and AuctionFrame:IsShown() then
        if BrowseName and BrowseName.SetText then
            BrowseName:SetText(searchText)
        end
        if BrowseMinLevel and BrowseMinLevel.SetText then
            BrowseMinLevel:SetText(hasRealDealName and "" or tostring(slotRec.ahMinLvl or 1))
        end
        if BrowseMaxLevel and BrowseMaxLevel.SetText then
            BrowseMaxLevel:SetText(hasRealDealName and "" or tostring(slotRec.ahMaxLvl or 60))
        end
        if hasRealDealName and bestDeal then
            ns.Print(string.format(
                "|cff44dd66AH ifyllt för %s:|r '|cffffffff%s|r' (senast sedd för |cff44dd66%s|r Buyout) – klicka Search på AH!",
                slotRec.label or "", dealName, Gear.FormatMoney(bestDeal.buyoutCopper)
            ))
        else
            ns.Print(string.format(
                "|cff44dd66AH ifyllt för %s:|r Söktext '|cffffffff%s|r' (Lv %d-%d). Välj kategori |cffffd166%s|r + Grön (Uncommon) (%s)!",
                slotRec.label or "", searchText, slotRec.ahMinLvl or 1, slotRec.ahMaxLvl or 60,
                slotRec.ahCategory or "", slotRec.ahBudget or ""
            ))
        end
        return
    end

    -- Modern Auction House (AuctionHouseFrame) -> fyll i sökrutan OCH kör sökningen direkt!
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        if AuctionHouseFrame.SearchBar and AuctionHouseFrame.SearchBar.SearchBox and AuctionHouseFrame.SearchBar.SearchBox.SetText then
            AuctionHouseFrame.SearchBar.SearchBox:SetText(searchText)
        end
        if C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and hasRealDealName then
            local sorts = {}
            if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
                sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
            end
            pcall(C_AuctionHouse.SendBrowseQuery, {
                searchString = searchText,
                sorts = sorts,
                filters = {},
            })
            ns.Print(string.format(
                "|cff44dd66Söker direkt på AH efter %s:|r '|cffffffff%s|r' (från |cff44dd66%s|r Buyout)!",
                slotRec.label or "", searchText, Gear.FormatMoney(bestDeal and bestDeal.buyoutCopper or 0)
            ))
        else
            ns.Print(string.format(
                "|cff44dd66AH-sök ifylld för %s:|r '|cffffffff%s|r' | Kategori: |cffffd166%s|r | Lv %d-%d | Budget: %s",
                slotRec.label or "", searchText, slotRec.ahCategory or "",
                slotRec.ahMinLvl or 1, slotRec.ahMaxLvl or 60, slotRec.ahBudget or ""
            ))
        end
        return
    end

    -- AH ej öppet -> skriv ut tydlig inköpsguide i chatten
    if hasRealDealName and bestDeal then
        ns.Print(string.format(
            "|cffffd166Senaste AH-fynd för %s:|r |cffffffff%s|r (iLvl %d%s) – |cff44dd66%s|r Buyout!",
            slotRec.label or "", dealName, bestDeal.ilvl or 0,
            (bestDeal.statsStr and bestDeal.statsStr ~= "") and (", " .. bestDeal.statsStr) or "",
            Gear.FormatMoney(bestDeal.buyoutCopper)
        ))
    else
        ns.Print(string.format(
            "|cffffd166AH-tips för %s (%s):|r Kategori |cffffffff%s|r | Lv |cffffffff%d-%d|r | Sök suffix: |cff4cc9f0%s|r | Budget: |cff44dd66%s|r",
            slotRec.label or "", slotRec.statusLabel or "",
            slotRec.ahCategory or "", slotRec.ahMinLvl or 1, slotRec.ahMaxLvl or 60,
            slotRec.ahSuffixHint or searchText, slotRec.ahBudget or ""
        ))
    end
end
