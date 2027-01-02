local _, ns = ...

local Collector = ns.Collector
local Professions = ns.Professions

local PData = ns.Data.Professions
local MAT_DB = PData.MAT_DB
local ENG_ROADMAP = PData.ENG_ROADMAP

-- ============================================================================
-- Live AH Säljpris-skanner för Sälj-listan & Vinst-recept
-- ============================================================================

Professions.ahScan = {
    active = false,
    mode = nil,
    queue = {},
    index = 0,
    awaiting = false,
    sentAt = 0,
    totalCopper = 0,
}

local function NotifyProfUI()
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.currentTab == 7 then
        ns.UI.RenderList()
    end
end

local function FinishProfAHScan(aborted)
    local st = Professions.ahScan
    local scanned = math.max(0, (st.index or 1) - 1)
    st.active = false
    st.awaiting = false
    Professions.Scan()
    if Collector.WriteMCPSnapshot then Collector.WriteMCPSnapshot() end
    NotifyProfUI()
    local fmt = (ns.Gear and ns.Gear.FormatMoney) or function(cp) return string.format("%dg", math.floor((cp or 0) / 10000)) end
    local tot = (Professions.summary and Professions.summary.totalSellCopper) or 0
    if aborted then
        ns.Print("AH säljpris-skanning avbruten.")
    elseif tot > 0 then
        ns.Print(string.format("|cff44dd66AH säljpriser klara!|r Skannade %d varor – beräknat värde att sälja: |cffffd166~%s|r!", scanned, fmt(tot)))
    else
        ns.Print(string.format("AH säljpris-skanning klar (%d varor kontrollerade).", scanned))
    end
end

local function SendNextProfAHQuery()
    local st = Professions.ahScan
    if not st.active then return end
    if ns.Gear and ns.Gear.IsAHOpen and not ns.Gear.IsAHOpen() then
        FinishProfAHScan(true)
        return
    end
    if st.index > #st.queue then
        FinishProfAHScan(false)
        return
    end
    local now = GetTime and GetTime() or 0
    if st.awaiting then
        if (now - (st.sentAt or 0)) < 4.0 then return end
        st.index = st.index + 1
        st.awaiting = false
        if st.index > #st.queue then
            FinishProfAHScan(false)
            return
        end
    end

    local job = st.queue[st.index]
    if not job then FinishProfAHScan(false) return end

    if st.mode == "modern" and C_AuctionHouse and C_AuctionHouse.SendBrowseQuery then
        if (now - (st.sentAt or 0)) < 0.7 then
            return
        end
        local sorts = {}
        if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
            sorts[1] = { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false }
        end
        st.awaiting = true
        st.sentAt = now
        NotifyProfUI()
        pcall(C_AuctionHouse.SendBrowseQuery, {
            searchString = job.name,
            sorts = sorts,
            filters = {},
        })
        return
    end

    if QueryAuctionItems then
        local canQuery = true
        if CanSendAuctionQuery then
            local okC, cq = pcall(CanSendAuctionQuery)
            if okC then canQuery = cq and true or false end
        end
        if not canQuery then return end
        if SortAuctionSetSort then
            pcall(SortAuctionSetSort, "list", "buyout", false)
        end
        st.awaiting = true
        st.sentAt = now
        NotifyProfUI()
        pcall(QueryAuctionItems, job.name, nil, nil, 0, false, 0, false, true, nil)
    else
        FinishProfAHScan(true)
    end
end

local function ScheduleProfAHPump()
    if not Professions.ahScan.active then return end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.45, function()
            if Professions.ahScan.active then
                SendNextProfAHQuery()
                if Professions.ahScan.active then
                    ScheduleProfAHPump()
                end
            end
        end)
    end
end

function Professions.OnAHSellResultsUpdate(eventType)
    local st = Professions.ahScan
    if not st.active or not st.awaiting then return false end
    local job = st.queue[st.index]
    if not job then return false end

    local bestCopper = nil
    local countFound = 0
    local targetLow = string.lower(job.name or "")

    if eventType == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" and C_AuctionHouse and C_AuctionHouse.GetBrowseResults then
        if C_AuctionHouse.HasFullBrowseResults then
            local okFull, isFull = pcall(C_AuctionHouse.HasFullBrowseResults)
            local now = GetTime and GetTime() or 0
            if okFull and not isFull and (now - (st.sentAt or 0)) < 2.5 then
                return false
            end
        end
        local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
        if ok and type(results) == "table" then
            for _, res in ipairs(results) do
                local iid = res.itemKey and res.itemKey.itemID or nil
                local minP = tonumber(res.minPrice) or 0
                if iid == job.itemID and minP > 0 then
                    countFound = countFound + (tonumber(res.totalQuantity) or 1)
                    if not bestCopper or minP < bestCopper then
                        bestCopper = minP
                    end
                end
            end
        end
    elseif eventType == "AUCTION_ITEM_LIST_UPDATE" and GetNumAuctionItems and GetAuctionItemInfo then
        local okNum, numBatch = pcall(GetNumAuctionItems, "list")
        numBatch = (okNum and tonumber(numBatch)) or 0
        for i = 1, numBatch do
            local okI, name, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemId = pcall(GetAuctionItemInfo, "list", i)
            if okI and (buyoutPrice or 0) > 0 then
                if itemId == job.itemID or (name and string.lower(name) == targetLow) then
                    local unitP = (count and count > 1) and math.floor(buyoutPrice / count) or buyoutPrice
                    countFound = countFound + (count or 1)
                    if unitP > 0 and (not bestCopper or unitP < bestCopper) then
                        bestCopper = unitP
                    end
                end
            end
        end
    end

    if ns.charDB then
        ns.charDB.ahSellCache = ns.charDB.ahSellCache or {}
        if bestCopper and bestCopper > 0 then
            ns.charDB.ahSellCache[job.itemID] = {
                scannedAt = time and time() or 0,
                unitCopper = bestCopper,
                numResults = countFound,
                name = job.name,
            }
        else
            ns.charDB.ahSellCache[job.itemID] = nil
        end
    end

    st.awaiting = false
    st.index = st.index + 1
    NotifyProfUI()
    if st.index > #st.queue then
        FinishProfAHScan(false)
    elseif not (C_Timer and C_Timer.After) then
        SendNextProfAHQuery()
    end
    return true
end

function Professions.StartAHSellScan()
    if Professions.ahScan.active then
        ns.Print("AH säljpris-skanning pågår redan...")
        return false
    end
    if ns.Gear and ns.Gear.ahScan and ns.Gear.ahScan.active then
        ns.Print("Vänta tills gear-skanningen är klar först.")
        return false
    end
    if not (ns.Gear and ns.Gear.IsAHOpen and ns.Gear.IsAHOpen()) then
        ns.Print("|cffffd166Öppna Auction House först|r och klicka sen på |cffffffffKolla Säljpriser|r i 7. Yrken!")
        return false
    end

    Professions.Scan()
    local queue = {}
    local seen = {}
    local function AddScanItem(iid, nm)
        if iid and nm and nm ~= "" and not seen[iid] then
            seen[iid] = true
            queue[#queue + 1] = { itemID = iid, name = nm }
        end
    end

    -- 1. Alla säljbara material du har
    for _, r in ipairs(Professions.rows or {}) do
        if r.rowType == "MAT" and r.isSellable and r.itemID then
            AddScanItem(r.itemID, r.itemName or r.title)
        end
    end
    -- 2. Aktuella vinst-/nytta-crafts + deras råvaror (inkl. under-delar & råsten!) för exakt vinstkalkyl!
    local subRecipeByOut = {}
    for _, rec in ipairs(ENG_ROADMAP) do
        if rec.outputItemID then
            subRecipeByOut[rec.outputItemID] = rec
        end
    end
    local function QueueMatTree(iid, depth)
        if not iid or depth > 2 then return end
        local mMeta = MAT_DB[iid]
        if mMeta and mMeta.name then
            AddScanItem(iid, mMeta.name)
            if mMeta.rawStoneID and MAT_DB[mMeta.rawStoneID] then
                AddScanItem(mMeta.rawStoneID, MAT_DB[mMeta.rawStoneID].name)
            end
        end
        local sub = subRecipeByOut[iid]
        if sub and depth < 2 then
            for _, sm in ipairs(sub.mats or {}) do
                QueueMatTree(sm[1], depth + 1)
            end
        end
    end
    for _, r in ipairs(Professions.rows or {}) do
        if r.rowType == "CRAFT" and r.outputItemID and (r.isProfit or r.isUseful) then
            local oMeta = MAT_DB[r.outputItemID]
            AddScanItem(r.outputItemID, (oMeta and oMeta.name) or r.recipeName)
            for _, mr in ipairs(r.recipeMats or {}) do
                QueueMatTree(mr[1], 0)
            end
        end
    end

    if #queue == 0 then
        ns.Print("Hittade inga säljbara material eller vinst-recept att priskolla just nu.")
        return false
    end

    local mode = (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and AuctionHouseFrame and AuctionHouseFrame:IsShown())
        and "modern" or "classic"

    Professions.ahScan = {
        active = true,
        mode = mode,
        queue = queue,
        index = 1,
        awaiting = false,
        sentAt = 0,
    }
    ns.Print(string.format("|cff4cc9f0Kollar AH-priser|r för |cffffffff%d material & vinst-crafts|r (ger exakt Craft-vs-Råvara vinstkalkyl!)...", #queue))
    NotifyProfUI()
    SendNextProfAHQuery()
    ScheduleProfAHPump()
    return true
end
