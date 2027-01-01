local _, ns = ...

local UI = ns.UI

local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel

-- ============================================================================
-- Flik 6: Gear (Utrustning, Bag-/Quest-uppgraderingar & Live AH-skanner)
-- ============================================================================

local GEAR_SORTS = {
    { key = "urgency",  label = "Svagast först" },
    { key = "upgrade",  label = "Bästa quest-uppgr." },
    { key = "ilvl",     label = "Lägst iLvl" },
    { key = "slot",     label = "Slot-ordning" },
}

local function PrepareGearRows()
    local settings = ns.globalDB.settings
    if ns.Gear and ns.Gear.Scan and (not ns.Gear.slots or #ns.Gear.slots == 0) then
        ns.Gear.Scan()
    end
    local out = {}
    for idx, sl in ipairs((ns.Gear and ns.Gear.slots) or {}) do
        sl._orderIdx = idx
        out[#out + 1] = sl
    end

    local sortKey = settings.gearSortBy or "urgency"
    table.sort(out, function(a, b)
        if sortKey == "slot" then
            return (a._orderIdx or 0) < (b._orderIdx or 0)
        elseif sortKey == "ilvl" then
            if a.notApplicable ~= b.notApplicable then return not a.notApplicable end
            if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) < (b.ilvl or 0) end
            return (a._orderIdx or 0) < (b._orderIdx or 0)
        elseif sortKey == "upgrade" then
            local ga = a.bestUpgrade and a.bestUpgrade.ilvlGain or -999
            local gb = b.bestUpgrade and b.bestUpgrade.ilvlGain or -999
            if ga ~= gb then return ga > gb end
            if a.urgency ~= b.urgency then return a.urgency > b.urgency end
            return (a._orderIdx or 0) < (b._orderIdx or 0)
        else
            -- urgency (uppgradering i bag först, sen svagast / tom!)
            local ba, bb = a.hasReadyBagUpgrade and 1 or 0, b.hasReadyBagUpgrade and 1 or 0
            if ba ~= bb then return ba > bb end
            if a.urgency ~= b.urgency then return a.urgency > b.urgency end
            if (a.deficit or 0) ~= (b.deficit or 0) then return (a.deficit or 0) > (b.deficit or 0) end
            return (a._orderIdx or 0) < (b._orderIdx or 0)
        end
    end)

    return out
end

UI.RegisterTab({
    id = 6,
    key = "gear",
    label = "6. Gear",
    sortOptions = GEAR_SORTS,
    prepareRows = PrepareGearRows,

    onSortClick = function(settings)
        settings.gearSortBy = NextOption(GEAR_SORTS, settings.gearSortBy).key
    end,

    updateControls = function(f, settings)
        f.searchBox:Hide()
        f.toolbarInfo:SetPoint("RIGHT", f.ahScanBtn or f.sortBtn, "LEFT", -8, 0)
        f.toolbarInfo:Show()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Hide()

        local gs = (ns.Gear and ns.Gear.summary) or {}
        local moneyTxt = (ns.Gear and ns.Gear.FormatMoney) and ns.Gear.FormatMoney(gs.moneyCopper or 0) or "0g"
        local bagPart = ((gs.bagUpgradeCount or 0) > 0)
            and string.format("  |  |cff44dd66I bag: %d uppgr.!|r", gs.bagUpgradeCount)
            or ""
        f.toolbarInfo:SetText(string.format(
            "Snitt iLvl: |cffffffff%.1f|r  |  Svaga: |cffff6644%d|r%s  |  Guld: |cffffd166%s|r",
            gs.avgIlvl or 0, gs.weakCount or 0, bagPart, moneyTxt
        ))
        f.sortBtn.label:SetText("Sortera: " .. FindOptionLabel(GEAR_SORTS, settings.gearSortBy))

        if f.ahScanBtn then
            f.ahScanBtn:Show()
            local st = ns.Gear and ns.Gear.ahScan
            if st and st.active then
                f.ahScanBtn.label:SetText(string.format("|cffffd166Skannar %d/%d|r", math.min(st.index or 1, #(st.queue or {})), #(st.queue or {})))
            elseif ns.Gear and ns.Gear.IsAHOpen and ns.Gear.IsAHOpen() then
                f.ahScanBtn.label:SetText("|cff44dd66Skanna AH|r")
            else
                f.ahScanBtn.label:SetText("|cffaaaaaaSkanna AH|r")
            end
        end

        f.col1:SetText("Slot")
        f.col2:SetText("Nuvarande utrustning")
        f.col3:SetText("Solo-quest uppgr.")
        f.col4:SetText("iLvl")
        f.col5:SetText("AH-pris/tips")
        f.col6:SetText("Status")
    end,

    getEmptyText = function()
        return "Ingen utrustningsdata skannad ännu – klicka på 'Uppdatera' längst ner."
    end,

    renderRow = function(row, data)
        row.c1:SetText("|cff88aacc" .. (data.label or "") .. "|r")
        if data.hasItem then
            local qc = data.qualityColor or "ffffff"
            local wTag = data.wrongArmor and "|cffff6644[Fel typ]|r " or ""
            row.c2:SetText(wTag .. "|cff" .. qc .. (data.name or "") .. "|r")
        elseif data.notApplicable then
            row.c2:SetText("|cff777777" .. (data.naReason or "-") .. "|r")
        else
            row.c2:SetText("|cffff4444[TOM SLOT]|r")
        end
        row.c2:SetTextColor(0.95, 0.95, 0.95)

        local bBag = data.bestBagUpgrade
        local bu = data.bestSoloUpgrade or data.bestUpgrade
        if bBag and bBag.canEquipNow then
            row.c3:SetText(string.format("|cff44dd66[I BAG! +%d]|r %s", bBag.ilvlGain or 0, bBag.name or ""))
        elseif bBag then
            row.c3:SetText(string.format("|cffffd166[Bag Lv%d]|r %s", bBag.reqLvl or 0, bBag.name or ""))
        elseif bu then
            if bu.isSolo then
                local uTag = bu.isActive and "|cff4cc9f0*|r" or ""
                local gStr = data.hasItem and ("+" .. tostring(bu.ilvlGain or 0)) or ("iLvl " .. tostring(bu.itemLevel or 0))
                row.c3:SetText(string.format("%s|cff44dd66%s|r (%s)", uTag, bu.itemName or "", gStr))
            else
                row.c3:SetText(string.format("|cffff8844[Grp]|r %s (+%d)", bu.itemName or "", bu.ilvlGain or 0))
            end
        elseif data.notApplicable then
            row.c3:SetText("|cff666666-|r")
        elseif data.urgency >= 1 then
            row.c3:SetText("|cffffd166Bara AH ->|r")
        else
            row.c3:SetText("|cff666666-|r")
        end

        if data.hasItem then
            row.c4:SetText(string.format("iLvl %d", data.ilvl or 0))
        else
            row.c4:SetText("|cff666666-|r")
        end

        if data.bestAHDeal and data.bestAHDeal.buyoutCopper and data.bestAHDeal.buyoutCopper > 0 then
            local pStr = (ns.Gear and ns.Gear.FormatMoney) and ns.Gear.FormatMoney(data.bestAHDeal.buyoutCopper) or "AH"
            row.c5:SetText("|cff44dd66" .. pStr .. "|r")
        elseif data.urgency >= 1 and not data.notApplicable then
            row.c5:SetText("|cffffd166" .. (data.ahShort or "AH") .. "|r")
        else
            row.c5:SetText("|cff666666-|r")
        end

        if data.hasReadyBagUpgrade then
            row.c6:SetText("|cff44dd66I BAG!|r")
        else
            row.c6:SetText("|cff" .. (data.statusColor or "ffffff") .. (data.statusLabel or "") .. "|r")
        end
    end,

    showTooltip = function(data)
        local qc = data.qualityColor or "ffffff"
        GameTooltip:AddLine(string.format("%s: |cff%s%s|r", data.label or "", qc, data.name or ""), 0.30, 0.78, 0.94, true)
        if data.hasItem then
            GameTooltip:AddDoubleLine("Item Level:", string.format("iLvl %d (effektiv %d vs mål %d)", data.ilvl or 0, data.effectiveIlvl or 0, data.targetIlvl or 0), 0.8, 0.8, 0.8, 1, 1, 1)
            if data.subType and data.subType ~= "" then
                local warn = data.wrongArmor and " |cffff6644(Lägre rustningstyp!)|r" or ""
                GameTooltip:AddDoubleLine("Typ:", data.subType .. warn, 0.8, 0.8, 0.8, 1, 0.9, 0.6)
            end
            if data.statsStr and data.statsStr ~= "" then
                GameTooltip:AddDoubleLine("Stats:", data.statsStr, 0.8, 0.8, 0.8, 0.3, 1, 0.45)
            end
        elseif data.notApplicable then
            GameTooltip:AddLine(data.naReason or "Ej aktuell på denna level", 0.7, 0.7, 0.7)
        else
            GameTooltip:AddLine("|cffff4444Tom slot – stor uppgraderingspotential!|r", 1, 0.3, 0.3)
        end

        if data.bagUpgrades and #data.bagUpgrades > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff44dd66Bättre gear redan i din BAG!|r", 0.3, 1, 0.45)
            for idx, bu in ipairs(data.bagUpgrades) do
                local reqTxt = bu.canEquipNow and "|cff44dd66[REDO NU!]|r " or string.format("|cffffd166[Kräver Lv%d]|r ", bu.reqLvl or 0)
                local gainTxt = data.hasItem
                    and string.format("+%d iLvl (-> iLvl %d)", bu.ilvlGain or 0, bu.ilvl or 0)
                    or string.format("NY! iLvl %d", bu.ilvl or 0)
                GameTooltip:AddDoubleLine(
                    string.format("%d. %s|cff%s%s|r", idx, reqTxt, bu.qualityColor or "1eff00", bu.name or ""),
                    gainTxt,
                    0.95, 0.95, 0.95, 0.35, 1, 0.5
                )
                if bu.statsStr and bu.statsStr ~= "" then
                    GameTooltip:AddLine("     Stats: |cffcccccc" .. bu.statsStr .. "|r", 0.75, 0.85, 0.95)
                end
            end
        end

        if data.soloUpgrades and #data.soloUpgrades > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff44dd66Solo-quests med bättre gear (ingen dungeon!):|r", 0.3, 1, 0.45)
            for idx, u in ipairs(data.soloUpgrades) do
                local qTag = u.isActive and "|cff4cc9f0[Aktiv]|r " or "|cff44dd66[Solo]|r "
                local gainTxt = data.hasItem
                    and string.format("+%d iLvl (-> iLvl %d)", u.ilvlGain or 0, u.itemLevel or 0)
                    or string.format("NY! iLvl %d", u.itemLevel or 0)
                GameTooltip:AddDoubleLine(
                    string.format("%d. %s%s (%s, Lv%d)", idx, qTag, u.questName or "", u.zone or "", u.questLevel or 0),
                    string.format("%s | %s", u.itemName or "", gainTxt),
                    0.95, 0.95, 0.95, 0.35, 1, 0.5
                )
                if u.itemStats and u.itemStats ~= "" then
                    GameTooltip:AddLine("     Stats: |cffcccccc" .. u.itemStats .. "|r", 0.75, 0.85, 0.95)
                end
            end
        elseif not data.notApplicable then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffaaaaaaIngen solo-quest-uppgradering nära din level – kolla AH!|r", 0.75, 0.75, 0.75, true)
        end

        if data.groupUpgrades and #data.groupUpgrades > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffff8844Dungeon / Grupp-quests (valfritt):|r", 1, 0.55, 0.25)
            for _, u in ipairs(data.groupUpgrades) do
                local dShort = (u.dungeonName and ns.ShortDungeonName) and ns.ShortDungeonName(u.dungeonName) or nil
                local qTag = u.isDungeon
                    and (dShort and ("|cffff8844[" .. dShort .. "]|r ") or "|cffff8844[Dung.]|r ")
                    or "|cffff5555[Grupp]|r "
                GameTooltip:AddDoubleLine(
                    string.format("  • %s%s (%s, Lv%d)", qTag, u.questName or "", u.zone or "", u.questLevel or 0),
                    string.format("%s (+%d iLvl)", u.itemName or "", u.ilvlGain or 0),
                    0.85, 0.8, 0.8, 1, 0.7, 0.4
                )
            end
        end

        if not data.notApplicable then
            GameTooltip:AddLine(" ")
            if data.ahDeals and #data.ahDeals > 0 then
                local timeStr = (data.ahScannedAt and data.ahScannedAt > 0 and date) and date("%H:%M", data.ahScannedAt) or "nyss"
                GameTooltip:AddLine(string.format("|cff44dd66Live AH-fynd (skannat %s):|r", timeStr), 0.3, 1, 0.45)
                for idx, dl in ipairs(data.ahDeals) do
                    local priceTxt = (ns.Gear and ns.Gear.FormatMoney) and ns.Gear.FormatMoney(dl.buyoutCopper) or "?"
                    local stTxt = (dl.statsStr and dl.statsStr ~= "") and (" | " .. dl.statsStr) or ""
                    GameTooltip:AddDoubleLine(
                        string.format("%d. %s (iLvl %d)%s", idx, dl.name or "", dl.ilvl or 0, stTxt),
                        priceTxt .. " Buyout",
                        0.95, 0.95, 0.95, 1, 0.85, 0.3
                    )
                end
                GameTooltip:AddLine(" ")
            end
            GameTooltip:AddLine("|cffffd166Auction House (sökguide):|r", 1, 0.85, 0.3)
            GameTooltip:AddDoubleLine("Kategori:", data.ahCategory or "", 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine("Level-intervall:", string.format("Lv %d - %d (Grön+)", data.ahMinLvl or 1, data.ahMaxLvl or 60), 0.8, 0.8, 0.8, 0.3, 1, 0.45)
            GameTooltip:AddDoubleLine("Bästa suffix:", data.ahSuffixHint or "", 0.8, 0.8, 0.8, 0.4, 0.85, 1)
            GameTooltip:AddDoubleLine("Rek. maxbudget:", data.ahBudget or "", 0.8, 0.8, 0.8, 1, 0.9, 0.4)
        end

        GameTooltip:AddLine(" ")
        if data.hasReadyBagUpgrade and data.bestBagUpgrade then
            GameTooltip:AddLine("|cff44dd66Vänsterklick:|r Utrusta " .. (data.bestBagUpgrade.name or "föremålet") .. " direkt från din bag!", 0.4, 1, 0.5)
        elseif data.bestUpgrade and data.bestUpgrade.mapID then
            GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Öppna kartan för bästa quest-uppgradering", 0.85, 0.95, 1)
        end
        GameTooltip:AddLine("|cff4cc9f0Shift + klick:|r Sök direkt på AH / visa AH-guide i chatten", 0.85, 0.95, 1)
    end,

    onRowClick = function(data, button, isShift)
        if button ~= "LeftButton" then return end
        if isShift then
            if ns.Gear and ns.Gear.TriggerAHSearch then
                ns.Gear.TriggerAHSearch(data)
            end
        elseif data.hasReadyBagUpgrade and ns.Gear and ns.Gear.EquipBagUpgrade then
            ns.Gear.EquipBagUpgrade(data)
        elseif data.bestUpgrade and data.bestUpgrade.mapID then
            local u = data.bestUpgrade
            ns.API.OpenQuestOnMap(u.questID or 0, u.questName or data.label, u.mapID, u.x, u.y, false)
        elseif ns.Gear and ns.Gear.TriggerAHSearch then
            ns.Gear.TriggerAHSearch(data)
        end
    end,
})
