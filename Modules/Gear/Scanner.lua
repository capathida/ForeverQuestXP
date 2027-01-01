local _, ns = ...

local DB = ns.DB
local Collector = ns.Collector
local Gear = ns.Gear

local GData = ns.Data.Gear
local ARMOR_SUBCLASS_NAMES = GData.ARMOR_SUBCLASS_NAMES
local ARMOR_SUBCLASS_SV = GData.ARMOR_SUBCLASS_SV
local SLOT_DEFS = GData.SLOT_DEFS
local QUALITY_COLORS = GData.QUALITY_COLORS

local GetPlayerClassProfile = Gear._GetPlayerClassProfile
local SafeItemInfoInstant = Gear._SafeItemInfoInstant
local SafeItemInfo = Gear._SafeItemInfo
local AdjustWeaponEffectiveIlvl = Gear._AdjustWeaponEffectiveIlvl
local FormatItemStats = Gear._FormatItemStats
local SuggestedAHBudget = Gear._SuggestedAHBudget
local GetBagNumSlots = Gear._GetBagNumSlots
local GetBagItemLink = Gear._GetBagItemLink
local IsItemUsableByPlayer = Gear._IsItemUsableByPlayer
local EvaluateItemStatsForClass = Gear._EvaluateItemStatsForClass

local issecretvalue = issecretvalue or function() return false end

-- ============================================================================
-- Bag Upgrade Scanner & Safe Equip Verification
-- ============================================================================

local function ScanBagsForUpgrades(slots, profile, playerLevel, primaryArmor, classToken)
    if issecretvalue(classToken) then classToken = nil end
    for _, sl in ipairs(slots) do
        sl.bagUpgrades = {}
        sl.bestBagUpgrade = nil
        sl.hasReadyBagUpgrade = false
    end

    local maxBag = NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local numSlots = GetBagNumSlots(bag)
        for bagSlot = 1, numSlots do
            local link = GetBagItemLink(bag, bagSlot)
            if link then
                local iid, _, _, equipLoc, _, classID, subClassID = SafeItemInfoInstant(link)
                if iid and (classID == 2 or classID == 4) and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG" then
                    local name, _, quality, ilvl, minLvl, _, _, gEquipLoc, gCls, gSubCls = SafeItemInfo(link)
                    if name then
                        quality = quality or 1
                        ilvl = ilvl or 0
                        minLvl = minLvl or 0
                        equipLoc = gEquipLoc or equipLoc
                        classID = gCls or classID
                        subClassID = gSubCls or subClassID

                        if GetDetailedItemLevelInfo then
                            local okDet, detIlvl = pcall(GetDetailedItemLevelInfo, link)
                            if okDet and type(detIlvl) == "number" and detIlvl > 0 then
                                ilvl = detIlvl
                            end
                        end

                        local itemStub = {
                            classID = classID,
                            subClassID = subClassID,
                            equipLoc = equipLoc,
                            reqLvl = minLvl,
                        }
                        if quality >= 1 and minLvl <= (playerLevel + 2) and IsItemUsableByPlayer(itemStub, profile, playerLevel) then
                            local statsStr, statsTable = FormatItemStats(link)
                            local statsOk, isGoodMatch = EvaluateItemStatsForClass(name, statsTable, profile)
                            if statsOk then
                                -- Hitta matchande slot(s); för Ring/Trinket -> jämför mot svagaste
                                local matched = {}
                                for _, sl in ipairs(slots) do
                                    if not sl.notApplicable and sl.equipLocs and sl.equipLocs[equipLoc] then
                                        if not (sl.isOffhand and (equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONOFFHAND") and not profile.canDualWield) then
                                            matched[#matched + 1] = sl
                                        end
                                    end
                                end
                                if #matched > 1 then
                                    table.sort(matched, function(a, b)
                                        if a.urgency ~= b.urgency then return a.urgency > b.urgency end
                                        return (a.effectiveIlvl or 0) < (b.effectiveIlvl or 0)
                                    end)
                                    matched = { matched[1] }
                                end

                                for _, sl in ipairs(matched) do
                                    local itemWrongArmor = sl.isArmor and classID == 4 and subClassID > 0 and subClassID < primaryArmor and playerLevel >= 12
                                    -- Föreslå inte sämre rustningstyp eller grått/vitt skräp över grön+ utrustning
                                    local skipWeak = (itemWrongArmor and sl.hasItem and not sl.wrongArmor)
                                        or (quality <= 1 and sl.hasItem and (sl.quality or 0) >= 2)
                                    if not skipWeak then
                                        local bagEff = ilvl
                                        if quality == 1 then bagEff = math.max(1, ilvl - 6)
                                        elseif quality == 3 then bagEff = ilvl + 5
                                        elseif quality >= 4 then bagEff = ilvl + 10 end
                                        if itemWrongArmor then bagEff = math.max(1, bagEff - 5) end
                                        if classID == 2 then
                                            bagEff = AdjustWeaponEffectiveIlvl(bagEff, equipLoc, statsTable, classToken)
                                        end

                                        -- Liten stat-bonus om föremålet i bagen har bra klass-stats
                                        local eqOk, eqGood = true, false
                                        if sl.hasItem then
                                            eqOk, eqGood = EvaluateItemStatsForClass(sl.name, sl.stats, profile)
                                        end
                                        local bagScore = bagEff + (isGoodMatch and 2 or 0)
                                        local eqScore = sl.hasItem and ((sl.effectiveIlvl or 0) + (eqGood and 2 or (not eqOk and -5 or 0))) or 0
                                        local gain = sl.hasItem and (bagEff - (sl.effectiveIlvl or 0)) or ilvl

                                        if (not sl.hasItem and (quality >= 2 or ilvl >= math.max(5, playerLevel - 10)))
                                            or (sl.hasItem and (bagScore >= eqScore + 2 or (sl.wrongArmor and not itemWrongArmor and bagEff >= (sl.effectiveIlvl or 0))))
                                        then
                                            local canEquipNow = (minLvl <= playerLevel)
                                            sl.bagUpgrades[#sl.bagUpgrades + 1] = {
                                                bag = bag,
                                                bagSlot = bagSlot,
                                                itemID = iid,
                                                name = name,
                                                link = link,
                                                quality = quality,
                                                qualityColor = QUALITY_COLORS[quality] or "1eff00",
                                                ilvl = ilvl,
                                                effectiveIlvl = bagEff,
                                                ilvlGain = math.max(1, gain),
                                                score = bagScore + (canEquipNow and 50 or 0),
                                                statsStr = statsStr,
                                                canEquipNow = canEquipNow,
                                                reqLvl = minLvl,
                                            }
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local readyBagCount = 0
    for _, sl in ipairs(slots) do
        if #sl.bagUpgrades > 0 then
            table.sort(sl.bagUpgrades, function(a, b) return a.score > b.score end)
            while #sl.bagUpgrades > 3 do
                table.remove(sl.bagUpgrades)
            end
            sl.bestBagUpgrade = sl.bagUpgrades[1]
            if sl.bestBagUpgrade and sl.bestBagUpgrade.canEquipNow then
                sl.hasReadyBagUpgrade = true
                readyBagCount = readyBagCount + 1
            end
        end
    end
    return readyBagCount
end

Gear._pendingEquip = {}
local PENDING_EQUIP_TIMEOUT = 20
local EQUIP_VERIFY_DELAY = 1.5

local function HasBindConfirmPopupVisible()
    if not StaticPopup_Visible then return false end
    local popups = { "EQUIP_BIND", "EQUIP_BIND_TRADEABLE", "EQUIP_BIND_REFUNDABLE" }
    for _, key in ipairs(popups) do
        local ok, shown = pcall(StaticPopup_Visible, key)
        if ok and shown then
            return true
        end
    end
    return false
end

local function IsExpectedItemEquipped(slotID, expectedLink, expectedItemID, prevLink)
    if not slotID or not GetInventoryItemLink then return false end
    local ok, eqLink = pcall(GetInventoryItemLink, "player", slotID)
    if not ok or not eqLink then return false end
    if prevLink and eqLink == prevLink then
        return false
    end
    if expectedLink and eqLink == expectedLink then
        return true
    end
    if expectedItemID then
        local eqID = SafeItemInfoInstant(eqLink)
        if eqID and eqID == expectedItemID then
            return true
        end
    end
    return false
end

local function PrintEquippedConfirmation(pending)
    ns.Print(string.format("|cff44dd66Utrustade:|r |cff%s%s|r i |cffffffff%s|r (+%d iLvl)!",
        pending.qualityColor or "1eff00", pending.name or "", pending.label or "", pending.ilvlGain or 0))
end

function Gear.OnEquipmentChanged(slotID)
    if type(Gear._pendingEquip) ~= "table" then return false end
    local now = (GetTime and GetTime()) or 0

    -- Rensa utgångna väntande byten (t.ex. avbruten Bind-on-Equip-dialog)
    for sid, rec in pairs(Gear._pendingEquip) do
        if not rec or (now - (rec.requestedAt or 0)) > PENDING_EQUIP_TIMEOUT then
            Gear._pendingEquip[sid] = nil
        end
    end

    local function VerifySlot(sid)
        local pending = Gear._pendingEquip[sid]
        if not pending then return false end
        if IsExpectedItemEquipped(sid, pending.link, pending.itemID, pending.prevLink) then
            Gear._pendingEquip[sid] = nil
            PrintEquippedConfirmation(pending)
            return true
        end
        return false
    end

    if slotID then
        return VerifySlot(slotID)
    end
    local confirmed = false
    for sid in pairs(Gear._pendingEquip) do
        if VerifySlot(sid) then
            confirmed = true
        end
    end
    return confirmed
end

function Gear.EquipBagUpgrade(slotRec)
    if not slotRec or not slotRec.bestBagUpgrade then return false end
    local u = slotRec.bestBagUpgrade
    if not u.canEquipNow then
        ns.Print(string.format("|cffffd166%s|r i din bag kräver |cffffffffLevel %d|r innan du kan ta på dig den.", u.name or "", u.reqLvl or 0))
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("|cffff6644Kan inte byta utrustning i strid!|r Prova igen så fort striden är slut.")
        return false
    end

    local pickupFn = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
    local targetBag, targetSlot = u.bag, u.bagSlot
    if targetBag and targetSlot then
        local curBagLink = GetBagItemLink(targetBag, targetSlot)
        if not curBagLink or (u.link and curBagLink ~= u.link) then
            targetBag, targetSlot = nil, nil
        end
    end
    if not targetBag then
        local maxBag = NUM_BAG_SLOTS or 4
        for bag = 0, maxBag do
            local num = GetBagNumSlots(bag)
            for slot = 1, num do
                local lnk = GetBagItemLink(bag, slot)
                if lnk and ((u.link and lnk == u.link) or (not u.link and SafeItemInfoInstant(lnk) == u.itemID)) then
                    targetBag, targetSlot = bag, slot
                    break
                end
            end
            if targetBag then break end
        end
    end

    if not targetBag or not targetSlot then
        ns.Print(string.format("|cffffaa44Kunde inte hitta %s i väskan – uppdaterar utrustningslistan.|r", u.name or "föremålet"))
        return false
    end

    local prevLink = nil
    if slotRec.slotID and GetInventoryItemLink then
        local okPrev, lnk = pcall(GetInventoryItemLink, "player", slotRec.slotID)
        if okPrev then prevLink = lnk end
    end

    local pending = {
        slotID = slotRec.slotID,
        label = slotRec.label,
        name = u.name,
        link = u.link,
        itemID = u.itemID,
        prevLink = prevLink,
        qualityColor = u.qualityColor,
        ilvlGain = u.ilvlGain,
        requestedAt = (GetTime and GetTime()) or 0,
    }
    -- Registrera före equip-anropet så även synkront triggat PLAYER_EQUIPMENT_CHANGED fångas upp!
    Gear._pendingEquip = Gear._pendingEquip or {}
    if slotRec.slotID then
        Gear._pendingEquip[slotRec.slotID] = pending
    end

    local attempted = false
    if ClearCursor then pcall(ClearCursor) end
    if pickupFn and EquipCursorItem then
        local okP = pcall(pickupFn, targetBag, targetSlot)
        if okP then
            attempted = pcall(EquipCursorItem, slotRec.slotID)
        end
        if ClearCursor then pcall(ClearCursor) end
    elseif EquipItemByName then
        attempted = pcall(EquipItemByName, u.link or u.itemID, slotRec.slotID)
    end

    if not attempted then
        if slotRec.slotID and Gear._pendingEquip[slotRec.slotID] == pending then
            Gear._pendingEquip[slotRec.slotID] = nil
        end
        ns.Print(string.format("|cffffaa44Kunde inte utrusta %s i %s.|r", u.name or "föremålet", slotRec.label or ""))
        return false
    end

    -- Om PLAYER_EQUIPMENT_CHANGED redan bekräftade synkront under equip-anropet -> klart!
    if slotRec.slotID and Gear._pendingEquip[slotRec.slotID] ~= pending then
        return true
    end

    -- Verifiera direkt mot GetInventoryItemLink ifall bytet slog igenom direkt
    if IsExpectedItemEquipped(slotRec.slotID, u.link, u.itemID, prevLink) then
        if slotRec.slotID then
            Gear._pendingEquip[slotRec.slotID] = nil
        end
        PrintEquippedConfirmation(pending)
        return true
    end

    -- Annars avvakta PLAYER_EQUIPMENT_CHANGED (server-svar eller Bind-on-Equip-dialog)
    if C_Timer and C_Timer.After and slotRec.slotID then
        local sid = slotRec.slotID
        C_Timer.After(EQUIP_VERIFY_DELAY, function()
            if Gear._pendingEquip[sid] ~= pending then return end
            if IsExpectedItemEquipped(sid, pending.link, pending.itemID, pending.prevLink) then
                Gear._pendingEquip[sid] = nil
                PrintEquippedConfirmation(pending)
            elseif not HasBindConfirmPopupVisible() then
                Gear._pendingEquip[sid] = nil
                ns.Print(string.format("|cffffaa44Kunde inte utrusta %s i %s|r (kräver bekräftelse eller kan inte användas i den platsen).",
                    pending.name or "föremålet", pending.label or ""))
            end
        end)
    end
    return false
end

-- ============================================================================
-- Full Gear Scan + Upgrade Matching + AH Shopping List
-- ============================================================================

function Gear.Scan()
    local playerLevel = UnitLevel and UnitLevel("player") or 1
    local profile, classToken = GetPlayerClassProfile()
    local primaryArmor = profile.armorAt(playerLevel)
    local primaryArmorName = ARMOR_SUBCLASS_NAMES[primaryArmor] or "Armor"
    local moneyCopper = GetMoney and GetMoney() or 0

    -- Kolla om spelaren har ett 2H-vapen utrustat i Main Hand
    local mainHandLink = GetInventoryItemLink and GetInventoryItemLink("player", 16) or nil
    local hasTwoHand = false
    if mainHandLink then
        local _, _, _, mhEquipLoc = SafeItemInfoInstant(mainHandLink)
        if mhEquipLoc == "INVTYPE_2HWEAPON" then
            hasTwoHand = true
        end
    end

    local slots = {}
    local ilvlSum, ilvlCount = 0, 0
    local weakCount, urgentCount = 0, 0

    for _, def in ipairs(SLOT_DEFS) do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", def.slotID) or nil
        local itemID, name, quality, ilvl, minLvl, subType, equipLoc, classID, subClassID = nil, nil, 0, 0, 0, "", "", 0, 0
        local statsStr, statsTable = "", {}

        if link then
            local iid, _, iSubType, eLoc, _, cID, scID = SafeItemInfoInstant(link)
            itemID = iid
            subType = iSubType or ""
            equipLoc = eLoc or ""
            classID = cID or 0
            subClassID = scID or 0

            local gName, _, gQual, gIlvl, gMinLvl, _, gSubType, gEquipLoc, gCls, gSubCls = SafeItemInfo(link)
            if gName then
                name = gName
                quality = gQual or 1
                ilvl = gIlvl or 0
                minLvl = gMinLvl or 0
                subType = gSubType or subType
                equipLoc = gEquipLoc or equipLoc
                classID = gCls or classID
                subClassID = gSubCls or subClassID
            else
                name = string.match(link, "%[(.-)%]") or ("Item #" .. tostring(itemID or 0))
                quality = 1
            end

            if GetDetailedItemLevelInfo then
                local okDet, detIlvl = pcall(GetDetailedItemLevelInfo, link)
                if okDet and type(detIlvl) == "number" and detIlvl > 0 then
                    ilvl = detIlvl
                end
            end
            statsStr, statsTable = FormatItemStats(link)
        end

        local effectiveMinLvl = def.minLvl
        if def.isRelic and profile.isRelicClass then
            effectiveMinLvl = 48
        end

        local notApplicable = false
        local naReason = nil
        if not link then
            if def.isOffhand and hasTwoHand then
                notApplicable = true
                naReason = "2H-vapen utrustat"
            elseif playerLevel < effectiveMinLvl then
                notApplicable = true
                naReason = "Från ~Lv " .. effectiveMinLvl .. "+"
            end
        end

        local wrongArmor = false
        if link and def.isArmor and classID == 4 and subClassID > 0 and subClassID < primaryArmor and playerLevel >= 12 then
            wrongArmor = true
        end

        -- Kvalitetsjusterad effektiv iLvl
        local effectiveIlvl = ilvl
        if link then
            if quality == 0 then
                effectiveIlvl = math.max(1, ilvl - 10)
            elseif quality == 1 then
                effectiveIlvl = math.max(1, ilvl - 6)
            elseif quality == 3 then
                effectiveIlvl = ilvl + 5
            elseif quality >= 4 then
                effectiveIlvl = ilvl + 10
            end
            if wrongArmor then
                effectiveIlvl = math.max(1, effectiveIlvl - 5)
            end
            if classID == 2 then
                effectiveIlvl = AdjustWeaponEffectiveIlvl(effectiveIlvl, equipLoc, statsTable, classToken)
            end
        end

        local targetIlvl = playerLevel
        local deficit = link and (targetIlvl - effectiveIlvl) or (notApplicable and 0 or targetIlvl)

        local urgency = 0
        local statusLabel = "OK"
        local statusColor = "44dd66"

        if notApplicable then
            urgency = -1
            statusLabel = naReason or "-"
            statusColor = "888888"
        elseif not link then
            urgency = 3
            statusLabel = "TOM!"
            statusColor = "ff4444"
            weakCount = weakCount + 1
            urgentCount = urgentCount + 1
        elseif (quality <= 1 and playerLevel >= 14) or deficit >= 9 then
            urgency = 2
            statusLabel = "BYT UT!"
            statusColor = "ff6644"
            weakCount = weakCount + 1
            urgentCount = urgentCount + 1
        elseif deficit >= 6 or wrongArmor then
            urgency = 1
            statusLabel = wrongArmor and "Fel typ" or "Svag"
            statusColor = "ffd166"
            weakCount = weakCount + 1
        elseif effectiveIlvl >= playerLevel + 3 then
            urgency = 0
            statusLabel = "Stark"
            statusColor = "4cc9f0"
        end

        if link and not notApplicable then
            ilvlSum = ilvlSum + ilvl
            ilvlCount = ilvlCount + 1
        end

        -- Bygg konkret AH-sökguide för denna slot
        local ahMinLvl = math.max(1, playerLevel - 5)
        local ahMaxLvl = playerLevel
        local ahCategory = def.isArmor and ("Armor -> " .. primaryArmorName .. " -> " .. def.ahSlot)
            or (def.isWeapon and "Weapon (2H el. 1H)" or ("Armor -> " .. def.ahSlot))
        local ahShort = def.isArmor and string.format("%s %d-%d", primaryArmorName, ahMinLvl, ahMaxLvl)
            or string.format("%s %d-%d", def.ahSlot, ahMinLvl, ahMaxLvl)
        local ahBudget = SuggestedAHBudget(playerLevel, def.isWeapon)
        local ahQuerySuffix = profile.suffixes[1] or "of the Bear"

        -- Bifoga ev. cachade live AH-fynd för denna slot (och läk ev. gamla "Item #123"-namn via QuestieDB/GetItemInfo!)
        local cachedAH = ns.charDB and ns.charDB.ahScanCache and ns.charDB.ahScanCache[def.key] or nil
        local ahDeals = (type(cachedAH) == "table" and type(cachedAH.deals) == "table") and cachedAH.deals or {}
        local ahScannedAt = (type(cachedAH) == "table" and tonumber(cachedAH.scannedAt)) or 0
        for _, dl in ipairs(ahDeals) do
            if dl.itemID and dl.itemID > 0 and (not dl.name or dl.name == "" or string.find(dl.name, "^Item #")) then
                local gName, gLink, gQual, gIlvl = SafeItemInfo(dl.itemID)
                if gName then
                    dl.name = gName
                    if gQual and gQual > 0 then dl.quality = gQual end
                    if gIlvl and gIlvl > 0 then dl.ilvl = gIlvl end
                    if gLink and (not dl.statsStr or dl.statsStr == "") then
                        dl.statsStr = select(1, FormatItemStats(gLink)) or ""
                    end
                else
                    local qm = DB.GetItemMeta and DB.GetItemMeta(dl.itemID) or nil
                    if qm and qm.name then
                        dl.name = qm.name
                        if (dl.ilvl or 0) == 0 and qm.ilvl > 0 then dl.ilvl = qm.ilvl end
                    end
                    if C_Item and C_Item.RequestLoadItemDataByID then
                        pcall(C_Item.RequestLoadItemDataByID, dl.itemID)
                    end
                end
            end
        end

        local rec = {
            slotID = def.slotID,
            key = def.key,
            label = def.label,
            ahSlot = def.ahSlot,
            invType = def.invType,
            invEnum = def.invEnum,
            primaryArmor = primaryArmor,
            isArmor = def.isArmor and true or false,
            isWeapon = def.isWeapon and true or false,
            isOffhand = def.isOffhand and true or false,
            equipLocs = def.equipLocs,
            hasItem = link ~= nil,
            notApplicable = notApplicable,
            naReason = naReason,
            itemID = itemID,
            name = name or (notApplicable and naReason or "Tom slot"),
            link = link,
            quality = quality,
            qualityColor = QUALITY_COLORS[quality] or "ffffff",
            ilvl = ilvl,
            minLvl = minLvl,
            effectiveIlvl = effectiveIlvl,
            targetIlvl = targetIlvl,
            deficit = deficit,
            subType = subType,
            equipLoc = equipLoc,
            wrongArmor = wrongArmor,
            statsStr = statsStr,
            stats = statsTable,
            urgency = urgency,
            statusLabel = statusLabel,
            statusColor = statusColor,
            ahCategory = ahCategory,
            ahShort = ahShort,
            ahMinLvl = ahMinLvl,
            ahMaxLvl = ahMaxLvl,
            ahBudget = ahBudget,
            ahQuerySuffix = ahQuerySuffix,
            ahSuffixHint = profile.suffixHint,
            ahDeals = ahDeals,
            ahScannedAt = ahScannedAt,
            bestAHDeal = ahDeals[1],
            questUpgrades = {},
        }

        slots[#slots + 1] = rec
    end

    -- Matcha quest-belöningar från aktiva & tillgängliga quests mot spelarens slots!
    local rewardMap = Gear.EnsureRewardIndex()
    local candidateQuests = {}
    local seenQ = {}

    for _, aq in ipairs(Collector.activeList or {}) do
        if aq.questID and not seenQ[aq.questID] and not Collector.IsHiddenBySoloMode(aq) then
            seenQ[aq.questID] = true
            candidateQuests[#candidateQuests + 1] = {
                questID = aq.questID,
                name = aq.title,
                zone = aq.zone,
                level = aq.level,
                isActive = true,
                isComplete = aq.isComplete and true or false,
                isDungeon = aq.isDungeon and true or false,
                dungeonName = aq.dungeonName,
                isGroup = aq.isGroup and true or false,
                isElite = aq.isElite and true or false,
                mapID = aq.mapID,
                x = aq.x,
                y = aq.y,
                distYards = aq.distanceYards,
            }
        end
    end

    for _, rq in ipairs(Collector.recommendations or {}) do
        if rq.questID and not seenQ[rq.questID] and not rq.tooHighRequiredLevel and not Collector.IsHiddenBySoloMode(rq) then
            seenQ[rq.questID] = true
            candidateQuests[#candidateQuests + 1] = {
                questID = rq.questID,
                name = rq.name,
                zone = rq.zone,
                level = rq.level,
                isActive = rq.isActive and true or false,
                isComplete = rq.isComplete and true or false,
                isDungeon = rq.isDungeon and true or false,
                dungeonName = rq.dungeonName,
                isGroup = rq.isGroup and true or false,
                isElite = rq.isElite and true or false,
                mapID = rq.mapID,
                x = rq.x,
                y = rq.y,
                distYards = rq.distanceYards,
            }
        end
    end

    local allUpgrades = {}

    for _, cq in ipairs(candidateQuests) do
        local rewards = rewardMap[cq.questID]
        if rewards then
            for _, item in ipairs(rewards) do
                if IsItemUsableByPlayer(item, profile, playerLevel) then
                    -- Hitta vilka slots detta item passar i (för Ring/Trinket -> välj den svagaste av de två!)
                    local matchedSlots = {}
                    for _, sl in ipairs(slots) do
                        if not sl.notApplicable and sl.equipLocs[item.equipLoc] then
                            if not (sl.isOffhand and (item.equipLoc == "INVTYPE_WEAPON" or item.equipLoc == "INVTYPE_WEAPONOFFHAND") and not profile.canDualWield) then
                                matchedSlots[#matchedSlots + 1] = sl
                            end
                        end
                    end

                    -- Om 2 matchande slots (t.ex. Ring 1 + Ring 2), knyt bara till den svagaste
                    if #matchedSlots > 1 then
                        table.sort(matchedSlots, function(a, b)
                            if a.urgency ~= b.urgency then return a.urgency > b.urgency end
                            return (a.effectiveIlvl or 0) < (b.effectiveIlvl or 0)
                        end)
                        matchedSlots = { matchedSlots[1] }
                    end

                    for _, sl in ipairs(matchedSlots) do
                        -- Undvik att rekommendera lägre rustningstyp (t.ex. Cloth) till en Mail/Plate-slot om spelaren redan har rätt typ
                        local itemWrongArmor = sl.isArmor and item.classID == 4 and item.subClassID > 0 and item.subClassID < primaryArmor
                        if not (itemWrongArmor and not sl.wrongArmor and sl.hasItem) then
                            local effectiveRewardIlvl = item.ilvl
                            if itemWrongArmor then
                                effectiveRewardIlvl = effectiveRewardIlvl - 5
                            end
                            local rewStatsStr = ""
                            local _, rewLink, rewQual = SafeItemInfo(item.itemID)
                            if rewQual == 3 then effectiveRewardIlvl = effectiveRewardIlvl + 5
                            elseif rewQual and rewQual >= 4 then effectiveRewardIlvl = effectiveRewardIlvl + 10 end
                            if rewLink then
                                local sStr, rewStatsTbl = FormatItemStats(rewLink)
                                rewStatsStr = sStr
                                if item.classID == 2 then
                                    effectiveRewardIlvl = AdjustWeaponEffectiveIlvl(effectiveRewardIlvl, item.equipLoc, rewStatsTbl, classToken)
                                end
                            elseif C_Item and C_Item.RequestLoadItemDataByID then
                                pcall(C_Item.RequestLoadItemDataByID, item.itemID)
                            end
                            local gain = sl.hasItem and (effectiveRewardIlvl - sl.effectiveIlvl) or effectiveRewardIlvl
                            if (not sl.hasItem and item.ilvl >= math.max(10, playerLevel - 8)) or gain >= 2 then
                                local isSoloQuest = (not cq.isDungeon) and (not cq.isGroup) and (not cq.isElite)
                                local score = gain * 10
                                    + (cq.isActive and 40 or 0)
                                    + (isSoloQuest and 80 or -40)
                                    + (sl.urgency * 20)
                                    - ((cq.distYards and cq.distYards < 2000) and 0 or 10)

                                local up = {
                                    slotKey = sl.key,
                                    slotLabel = sl.label,
                                    questID = cq.questID,
                                    questName = cq.name,
                                    zone = cq.zone,
                                    questLevel = cq.level,
                                    isActive = cq.isActive,
                                    isComplete = cq.isComplete,
                                    isDungeon = cq.isDungeon,
                                    dungeonName = cq.dungeonName,
                                    isGroup = cq.isGroup,
                                    isElite = cq.isElite,
                                    isSolo = isSoloQuest,
                                    mapID = cq.mapID,
                                    x = cq.x,
                                    y = cq.y,
                                    distYards = cq.distYards,
                                    itemID = item.itemID,
                                    itemName = item.name,
                                    itemLevel = item.ilvl,
                                    itemStats = rewStatsStr,
                                    subType = item.subType,
                                    ilvlGain = gain,
                                    score = score,
                                }
                                sl.questUpgrades[#sl.questUpgrades + 1] = up
                                allUpgrades[#allUpgrades + 1] = up
                            end
                        end
                    end
                end
            end
        end
    end

    -- Sortera uppgraderingar per slot (behåll topp solo-quests först!) och bygg AH-inköpslista
    local ahList = {}
    for _, sl in ipairs(slots) do
        table.sort(sl.questUpgrades, function(a, b) return a.score > b.score end)
        local soloUps, groupUps = {}, {}
        for _, u in ipairs(sl.questUpgrades) do
            if u.isSolo then
                if #soloUps < 3 then soloUps[#soloUps + 1] = u end
            else
                if #groupUps < 2 then groupUps[#groupUps + 1] = u end
            end
        end
        sl.soloUpgrades = soloUps
        sl.groupUpgrades = groupUps
        sl.bestSoloUpgrade = soloUps[1]
        sl.bestUpgrade = soloUps[1] or groupUps[1]
        -- Kombinerad lista med solo först (max 4)
        local merged = {}
        for _, u in ipairs(soloUps) do merged[#merged + 1] = u end
        for _, u in ipairs(groupUps) do
            if #merged < 4 then merged[#merged + 1] = u end
        end
        sl.questUpgrades = merged

        if sl.urgency >= 1 and not sl.notApplicable then
            local hasSoloQuest = (#soloUps > 0)
            ahList[#ahList + 1] = {
                slotKey = sl.key,
                slotLabel = sl.label,
                currentName = sl.name,
                currentIlvl = sl.ilvl,
                urgency = sl.urgency,
                statusLabel = sl.statusLabel,
                ahCategory = sl.ahCategory,
                ahMinLvl = sl.ahMinLvl,
                ahMaxLvl = sl.ahMaxLvl,
                ahBudget = sl.ahBudget,
                ahQuerySuffix = sl.ahQuerySuffix,
                ahSuffixHint = sl.ahSuffixHint,
                hasSoloQuestUpgrade = hasSoloQuest,
                bestQuestName = sl.bestSoloUpgrade and sl.bestSoloUpgrade.questName or (sl.bestUpgrade and sl.bestUpgrade.questName or nil),
            }
        end
    end

    table.sort(ahList, function(a, b)
        if a.urgency ~= b.urgency then return a.urgency > b.urgency end
        if a.hasSoloQuestUpgrade ~= b.hasSoloQuestUpgrade then return not a.hasSoloQuestUpgrade end
        return (a.currentIlvl or 0) < (b.currentIlvl or 0)
    end)

    table.sort(allUpgrades, function(a, b) return a.score > b.score end)
    local topUp = {}
    for i = 1, math.min(15, #allUpgrades) do
        topUp[i] = allUpgrades[i]
    end

    -- Skanna spelarens bags (0..4) efter uppgraderingar som redan ligger i väskan!
    local bagUpgradeCount = ScanBagsForUpgrades(slots, profile, playerLevel, primaryArmor, classToken)

    Gear.slots = slots
    Gear.topQuestUpgrades = topUp
    Gear.ahShoppingList = ahList
    Gear.summary = {
        avgIlvl = (ilvlCount > 0) and (math.floor((ilvlSum / ilvlCount) * 10 + 0.5) / 10) or 0,
        weakCount = weakCount,
        urgentCount = urgentCount,
        bagUpgradeCount = bagUpgradeCount,
        moneyCopper = moneyCopper,
        primaryArmorName = ARMOR_SUBCLASS_SV[primaryArmor] or primaryArmorName,
        bestSuffixes = profile.suffixHint,
        statHint = profile.statHint,
        classToken = classToken,
    }
    return slots
end
