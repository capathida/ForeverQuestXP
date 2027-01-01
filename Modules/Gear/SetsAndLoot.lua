local _, ns = ...

local Collector = ns.Collector
local Gear = ns.Gear

local GetPlayerClassProfile = Gear._GetPlayerClassProfile
local SafeItemInfoInstant = Gear._SafeItemInfoInstant
local SafeItemInfo = Gear._SafeItemInfo
local AdjustWeaponEffectiveIlvl = Gear._AdjustWeaponEffectiveIlvl
local FormatItemStats = Gear._FormatItemStats
local GetBagNumSlots = Gear._GetBagNumSlots
local GetBagItemLink = Gear._GetBagItemLink
local IsItemUsableByPlayer = Gear._IsItemUsableByPlayer
local EvaluateItemStatsForClass = Gear._EvaluateItemStatsForClass

local issecretvalue = issecretvalue or function() return false end

-- ============================================================================
-- Async Item Info Hydration & Loot-Alert (BoE Gear, Uppgraderingar & Recept)
-- ============================================================================

Gear._pendingLootItems = {}
Gear._recentLootAlerted = {}

function Gear.OnItemInfoReceived(itemID, success)
    if not success or not itemID then return false end
    if Gear._pendingLootItems and Gear._pendingLootItems[itemID] then
        local lnk = Gear._pendingLootItems[itemID]
        Gear._pendingLootItems[itemID] = nil
        Gear.EvaluateLootItem(itemID, type(lnk) == "string" and lnk or nil)
    end
    if not ns.charDB or type(ns.charDB.ahScanCache) ~= "table" then return false end
    local updated = false
    for _, entry in pairs(ns.charDB.ahScanCache) do
        if type(entry) == "table" and type(entry.deals) == "table" then
            for _, dl in ipairs(entry.deals) do
                if dl.itemID == itemID then
                    local gName, gLink, gQual, gIlvl = SafeItemInfo(itemID)
                    if gName and gName ~= "" then
                        if not dl.name or dl.name == "" or string.find(dl.name, "^Item #") then
                            dl.name = gName
                        end
                        if gQual and gQual > 0 then dl.quality = gQual end
                        if gIlvl and gIlvl > 0 then dl.ilvl = gIlvl end
                        if gLink then
                            dl.statsStr = select(1, FormatItemStats(gLink)) or dl.statsStr or ""
                        end
                        updated = true
                    end
                end
            end
        end
    end
    return updated
end

function Gear.EvaluateLootItem(itemID, itemLink)
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.lootAlert == false then
        return
    end
    local ref = (type(itemLink) == "string" and itemLink ~= "") and itemLink or itemID
    if not ref then return end
    local name, link, quality, ilvl, reqLvl, _, _, equipLoc, classID, subClassID, sellPrice, bindType = SafeItemInfo(ref)
    if not name or not link then
        if itemID and C_Item and C_Item.RequestLoadItemDataByID then
            Gear._pendingLootItems[itemID] = (type(itemLink) == "string" and itemLink ~= "") and itemLink or true
            pcall(C_Item.RequestLoadItemDataByID, itemID)
        end
        return
    end

    local now = GetTime and GetTime() or 0
    local dedupKey = tostring(itemID)
    if (now - (Gear._recentLootAlerted[dedupKey] or 0)) < 5 then
        return
    end

    -- 1. Recept / Plans / Schematics (classID == 9)
    if classID == 9 and (quality or 0) >= 2 then
        Gear._recentLootAlerted[dedupKey] = now
        ns.Print(string.format("|cffffd166[Loot: Recept!]|r %s – kolla AH innan du säljer till vendor!", link))
        return
    end

    -- 2. BoE-rustning/vapen (bindType == 2 eller Enum.ItemBind.OnEquip) av Grön+ (quality >= 2)
    local isBoE = (bindType == 2) or (Enum and Enum.ItemBind and Enum.ItemBind.OnEquip and bindType == Enum.ItemBind.OnEquip)
    if (quality or 0) >= 2 and isBoE and equipLoc and equipLoc ~= "" then
        Gear._recentLootAlerted[dedupKey] = now
        -- Kolla om den är en direkt uppgradering för någon av våra slots!
        local matchedUpgradeSlot = nil
        local bestGain = 0
        local profile, classToken = GetPlayerClassProfile()
        local playerLevel = UnitLevel and UnitLevel("player") or 1
        local eff = ilvl or 0
        if quality == 3 then eff = eff + 5 elseif quality >= 4 then eff = eff + 10 end
        local _, lootStats = FormatItemStats(link)
        if classID == 2 then
            eff = AdjustWeaponEffectiveIlvl(eff, equipLoc, lootStats, classToken)
        end

        local itemStub = {
            classID = classID,
            subClassID = subClassID,
            equipLoc = equipLoc,
            reqLvl = reqLvl or 0,
        }
        if IsItemUsableByPlayer(itemStub, profile, playerLevel) then
            local statsOk = EvaluateItemStatsForClass(name, lootStats, profile)
            for _, sl in ipairs(Gear.slots or {}) do
                if not sl.notApplicable and sl.equipLocs and sl.equipLocs[equipLoc] then
                    if not (sl.isOffhand and (equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONOFFHAND") and not profile.canDualWield) then
                        local armorOk = true
                        if sl.isArmor and classID == 4 and subClassID and subClassID > 0 and subClassID < (sl.primaryArmor or 1) then
                            armorOk = false
                        end
                        if armorOk and statsOk then
                            local gain = eff - (sl.effectiveIlvl or 0)
                            if (not sl.hasItem or sl.wrongArmor or gain >= 2) and gain > bestGain then
                                bestGain = gain
                                matchedUpgradeSlot = sl
                            end
                        end
                    end
                end
            end
        end

        if matchedUpgradeSlot then
            ns.Print(string.format(
                "|cff44dd66[Loot: UPPGRADERING!]|r %s till |cffffffff%s|r (+%d iLvl) – öppna |cffffffff/fqxp gear|r för 1-klick!",
                link, matchedUpgradeSlot.label or "", bestGain
            ))
        elseif quality >= 3 or (ilvl or 0) >= 25 then
            local vTxt = (sellPrice and sellPrice > 0) and (" |cffaaaaaa(Vendor " .. Gear.FormatMoney(sellPrice) .. ")|r") or ""
            ns.Print(string.format(
                "|cffffd166[Loot: BoE till AH!]|r %s (iLvl %d)%s – kolla AH innan du säljer till vendor!",
                link, ilvl or 0, vTxt
            ))
        end
    end
end

function Gear.HandleLootMessage(msg)
    if msg == nil or issecretvalue(msg) or type(msg) ~= "string" then return end
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.lootAlert == false then
        return
    end
    -- Bara egen loot ("You receive loot:" / aldrig annans "Player receives loot:")
    local isSelf = string.find(msg, "^You receive loot:") or string.find(msg, "^You create:")
    if not isSelf then return end

    local itemLink = string.match(msg, "(|c%x+|Hitem:.-|h%[.-%]|h|r)") or string.match(msg, "(|Hitem:.-|h%[.-%]|h)")
    if not itemLink then return end
    local itemID = tonumber(string.match(itemLink, "item:(%d+)"))
    if itemID then
        Gear.EvaluateLootItem(itemID, itemLink)
    end
end

-- ============================================================================
-- Gear-Set Manager (Retribution 2H / Tank 1H+Sköld / Healer Int+Spirit)
-- ============================================================================

Gear.ROLE_SETS = {
    RET  = { key = "RET",  label = "Retribution (2H DPS)",    short = "Ret (2H)",      color = "f48cba" },
    TANK = { key = "TANK", label = "Tank (1H + Sköld)",       short = "Tank (Sköld)",  color = "4cc9f0" },
    HEAL = { key = "HEAL", label = "Healer (Holy / Int)",     short = "Healer (Int)",  color = "44dd66" },
}

local EQUIP_SLOT_ORDER = { 16, 17, 18, 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14 }

-- Normaliserar item-länk till level-oberoende identitet (itemID + enchant + gems + suffixID),
-- så level-up aldrig bryter matchning medan random-suffix ("of the Bear" vs "of the Owl") hålls isär!
local function GetItemIdentityKey(link, fallbackItemID)
    if type(link) == "string" and link ~= "" then
        -- Endast itemID + suffixID (6:e fältet efter ID) -> enchants/gems/level påverkar aldrig identiteten
        local iid, suffix = string.match(link, "item:(%d+):%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:(%-?%d*)")
        if iid then
            if suffix == nil or suffix == "" then suffix = "0" end
            return "item:" .. iid .. ":" .. suffix
        end
        local idFromLink = string.match(link, "item:(%d+)")
        if idFromLink then return "item:" .. idFromLink end
    end
    if fallbackItemID then
        return "item:" .. tostring(fallbackItemID)
    end
    return nil
end

local function GetPairedAltSlot(slotID)
    if slotID == 11 then return 12
    elseif slotID == 12 then return 11
    elseif slotID == 13 then return 14
    elseif slotID == 14 then return 13
    end
    return nil
end

local function SavedEntryMatchesLink(it, curLink)
    if not it or not curLink then return false end
    local savedKey = GetItemIdentityKey(it.link, it.itemID)
    local curKey = GetItemIdentityKey(curLink)
    if it.link and string.find(savedKey or "", "^item:%d+:") then
        return curKey == savedKey
    end
    local curID = SafeItemInfoInstant(curLink)
    return curID ~= nil and curID == it.itemID
end

function Gear.GetEquipmentSetSummary(roleKey)
    roleKey = string.upper(tostring(roleKey or "RET"))
    local meta = Gear.ROLE_SETS[roleKey] or Gear.ROLE_SETS.RET
    local saved = ns.charDB and ns.charDB.gearSets and ns.charDB.gearSets[roleKey] or nil
    if not saved or type(saved.items) ~= "table" or (saved.count or 0) == 0 then
        return {
            key = roleKey,
            label = meta.label,
            short = meta.short,
            color = meta.color,
            exists = false,
            count = 0,
            equippedMatch = 0,
            missingFromBags = 0,
            weaponSummary = "Ej sparat ännu (Shift+klicka för att spara nuvarande gear)",
        }
    end

    -- Räkna hur många sparade delar som sitter på nu resp. finns i bags
    local bagCountsByKey = {}
    local bagCountsByID = {}
    local maxBag = NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local num = GetBagNumSlots(bag)
        for slot = 1, num do
            local lnk = GetBagItemLink(bag, slot)
            if lnk then
                local k = GetItemIdentityKey(lnk)
                if k then bagCountsByKey[k] = (bagCountsByKey[k] or 0) + 1 end
                local iid = SafeItemInfoInstant(lnk)
                if iid then bagCountsByID[iid] = (bagCountsByID[iid] or 0) + 1 end
            end
        end
    end

    local equippedMatch = 0
    local missing = 0
    local total = 0
    local slotSatisfied = {}
    local invConsumed = {}

    -- Pass 1: Exakt slot-matchning
    for _, slotID in ipairs(EQUIP_SLOT_ORDER) do
        local it = saved.items[slotID]
        if type(it) == "table" and it.itemID then
            total = total + 1
            local curLink = GetInventoryItemLink and GetInventoryItemLink("player", slotID) or nil
            if curLink and SavedEntryMatchesLink(it, curLink) then
                equippedMatch = equippedMatch + 1
                slotSatisfied[slotID] = true
                invConsumed[slotID] = true
            end
        end
    end

    -- Pass 2: Kors-slot (Ring 1<->2, Trinket 1<->2) eller i väskan
    for _, slotID in ipairs(EQUIP_SLOT_ORDER) do
        local it = saved.items[slotID]
        if type(it) == "table" and it.itemID and not slotSatisfied[slotID] then
            local altSlot = GetPairedAltSlot(slotID)
            local altLink = (altSlot and not invConsumed[altSlot] and GetInventoryItemLink) and GetInventoryItemLink("player", altSlot) or nil
            if altLink and SavedEntryMatchesLink(it, altLink) then
                equippedMatch = equippedMatch + 1
                invConsumed[altSlot] = true
            else
                local savedKey = GetItemIdentityKey(it.link, it.itemID)
                local hasFullKey = (it.link ~= nil and string.find(savedKey or "", "^item:%d+:") ~= nil)
                if savedKey and (bagCountsByKey[savedKey] or 0) > 0 then
                    bagCountsByKey[savedKey] = bagCountsByKey[savedKey] - 1
                    bagCountsByID[it.itemID] = math.max(0, (bagCountsByID[it.itemID] or 1) - 1)
                elseif not hasFullKey and (bagCountsByID[it.itemID] or 0) > 0 then
                    bagCountsByID[it.itemID] = bagCountsByID[it.itemID] - 1
                else
                    missing = missing + 1
                end
            end
        end
    end

    local mh = saved.items[16] and saved.items[16].name or nil
    local oh = saved.items[17] and saved.items[17].name or nil
    local wepTxt = mh and (oh and (mh .. " + " .. oh) or mh) or string.format("%d delar", total)

    return {
        key = roleKey,
        label = meta.label,
        short = meta.short,
        color = meta.color,
        exists = true,
        savedAt = saved.savedAt or 0,
        count = total,
        equippedMatch = equippedMatch,
        isFullyEquipped = (total > 0 and equippedMatch == total),
        missingFromBags = missing,
        weaponSummary = wepTxt,
    }
end

function Gear.SaveEquipmentSet(roleKey)
    if not ns.charDB then return false end
    roleKey = string.upper(tostring(roleKey or "RET"))
    local meta = Gear.ROLE_SETS[roleKey]
    if not meta then return false end

    ns.charDB.gearSets = ns.charDB.gearSets or {}
    local items = {}
    local count = 0

    for _, slotID in ipairs(EQUIP_SLOT_ORDER) do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slotID) or nil
        if link then
            local iid = SafeItemInfoInstant(link)
            local nm = SafeItemInfo(link) or string.match(link, "%[(.-)%]") or ("Item #" .. tostring(iid or 0))
            if iid and iid > 0 then
                items[slotID] = {
                    itemID = iid,
                    name = nm,
                    link = link,
                }
                count = count + 1
            end
        end
    end

    if count == 0 then
        ns.Print("Hittade ingen utrustad gear att spara.")
        return false
    end

    ns.charDB.gearSets[roleKey] = {
        savedAt = time and time() or 0,
        count = count,
        items = items,
    }

    local mh = items[16] and items[16].name or "-"
    local oh = items[17] and (" + " .. items[17].name) or ""
    ns.Print(string.format("|cff44dd66Gear-set sparat:|r |cff%s[%s]|r (%d delar, %s%s)!",
        meta.color, meta.label, count, mh, oh))
    if Collector.WriteMCPSnapshot then
        Collector.WriteMCPSnapshot()
    end
    return true
end

function Gear.EquipEquipmentSet(roleKey, alsoSwitchRole)
    roleKey = string.upper(tostring(roleKey or "RET"))
    local meta = Gear.ROLE_SETS[roleKey] or Gear.ROLE_SETS.RET
    local saved = ns.charDB and ns.charDB.gearSets and ns.charDB.gearSets[roleKey] or nil

    if alsoSwitchRole ~= false and ns.Combat and ns.Combat.SetRole then
        ns.Combat.SetRole(roleKey, true)
    end

    if not saved or type(saved.items) ~= "table" or (saved.count or 0) == 0 then
        ns.Print(string.format("Inget sparat |cff%s%s|r-set ännu. Ta på rätt utrustning och |cffffffffShift+klicka|r på rollen för att spara setet!",
            meta.color, meta.short))
        return false
    end

    if InCombatLockdown and InCombatLockdown() then
        ns.Print(string.format("|cffffaa44Strid pågår:|r Rollen byttes till |cff%s%s|r, men rustning kan bara bytas ur strid!",
            meta.color, meta.short))
        return false
    end

    local swapped = 0
    local missingNames = {}
    local pickupFn = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem

    local function FindItemInBags(savedEntry)
        local savedKey = GetItemIdentityKey(savedEntry.link, savedEntry.itemID)
        local hasFullKey = (savedEntry.link ~= nil and string.find(savedKey or "", "^item:%d+:") ~= nil)
        local maxBag = NUM_BAG_SLOTS or 4
        local fallbackBag, fallbackSlot = nil, nil
        for bag = 0, maxBag do
            local num = GetBagNumSlots(bag)
            for slot = 1, num do
                local lnk = GetBagItemLink(bag, slot)
                if lnk then
                    if savedKey and GetItemIdentityKey(lnk) == savedKey then
                        return bag, slot
                    end
                    if not hasFullKey and not fallbackBag then
                        local iid = SafeItemInfoInstant(lnk)
                        if iid == savedEntry.itemID then
                            fallbackBag, fallbackSlot = bag, slot
                        end
                    end
                end
            end
        end
        return fallbackBag, fallbackSlot
    end

    if ClearCursor then pcall(ClearCursor) end

    -- EQUIP_SLOT_ORDER lägger Slot 16 (MainHand) FÖRE Slot 17 (OffHand/Sköld) så 2H -> 1H+Sköld alltid fungerar direkt!
    for _, slotID in ipairs(EQUIP_SLOT_ORDER) do
        local it = saved.items[slotID]
        if type(it) == "table" and it.itemID then
            local curLink = GetInventoryItemLink and GetInventoryItemLink("player", slotID) or nil
            if not (curLink and SavedEntryMatchesLink(it, curLink)) then
                local bag, bagSlot = FindItemInBags(it)
                if bag and bagSlot and pickupFn and EquipCursorItem then
                    local okP = pcall(pickupFn, bag, bagSlot)
                    if okP then
                        local okE = pcall(EquipCursorItem, slotID)
                        if okE then
                            swapped = swapped + 1
                        end
                    end
                    if ClearCursor then pcall(ClearCursor) end
                else
                    -- Kolla om föremålet sitter i par-sloten (Ring 1<->2 eller Trinket 1<->2)
                    local altSlot = GetPairedAltSlot(slotID)
                    local altLink = (altSlot and GetInventoryItemLink) and GetInventoryItemLink("player", altSlot) or nil
                    local altSaved = altSlot and saved.items[altSlot] or nil
                    local altNeedsItsCurrent = (altSaved and altLink and SavedEntryMatchesLink(altSaved, altLink))
                    if altSlot and altLink and SavedEntryMatchesLink(it, altLink) and not altNeedsItsCurrent then
                        if PickupInventoryItem and EquipCursorItem then
                            local okP = pcall(PickupInventoryItem, altSlot)
                            if okP then
                                local okE = pcall(EquipCursorItem, slotID)
                                if okE then
                                    swapped = swapped + 1
                                end
                                -- Den undanträngda ringen/trinketen ligger nu på markören -> lägg den i den lediga par-sloten
                                if CursorHasItem and CursorHasItem() then
                                    pcall(PickupInventoryItem, altSlot)
                                end
                            end
                            if ClearCursor then pcall(ClearCursor) end
                        end
                    else
                        missingNames[#missingNames + 1] = it.name or ("Item #" .. it.itemID)
                    end
                end
            end
        end
    end

    if swapped > 0 then
        ns.Print(string.format("|cff44dd66Bytte till %s:|r Utrustade %d del(ar)%s!",
            meta.label, swapped,
            (#missingNames > 0) and string.format(" |cffffaa44(saknade i väska: %s)|r", table.concat(missingNames, ", ")) or ""))
    elseif #missingNames > 0 then
        ns.Print(string.format("|cffffaa44%s:|r Saknar i väskan: %s", meta.label, table.concat(missingNames, ", ")))
    else
        ns.Print(string.format("|cff4cc9f0%s|r är redan på dig!", meta.label))
    end
    return true
end
