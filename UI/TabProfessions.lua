local _, ns = ...

local UI = ns.UI

local NextOption = UI.NextOption
local FindOptionLabel = UI.FindOptionLabel

-- ============================================================================
-- Flik 7: Yrken (Mining, Engineering & First Aid — Bag + Bank + Live AH)
-- ============================================================================

local PROF_FILTERS = {
    { key = "plan",   label = "Visa: Levla NU" },
    { key = "mats",   label = "Visa: Spara / Sälj" },
    { key = "gather", label = "Visa: Mina / Samla" },
    { key = "use",    label = "Visa: Nytta + Vinst" },
    { key = "all",    label = "Visa: Allt" },
}

local function PrepareProfRows()
    local settings = ns.globalDB.settings
    if ns.Professions and ns.Professions.Scan and (not ns.Professions.rows or #ns.Professions.rows == 0) then
        ns.Professions.Scan()
    end
    local fKey = settings.profFilter or "plan"
    local out = {}
    for _, r in ipairs((ns.Professions and ns.Professions.rows) or {}) do
        local keep = true
        if fKey == "plan" then
            keep = (r.rowType == "TRAINER" or r.rowType == "MINING" or r.rowType == "SMELT" or r.rowType == "CRAFT" or r.rowType == "GATHER" or r.rowType == "FIRSTAID")
        elseif fKey == "mats" or fKey == "sell" then
            keep = (r.rowType == "MAT")
        elseif fKey == "gather" then
            keep = (r.rowType == "TRAINER" or r.rowType == "MINING" or r.rowType == "SMELT" or r.rowType == "GATHER")
        elseif fKey == "use" then
            keep = ((r.rowType == "CRAFT" and (r.isProfit or r.isUseful)) or r.rowType == "FIRSTAID")
        end
        if keep then
            out[#out + 1] = r
        end
    end
    return out
end

UI.RegisterTab({
    id = 7,
    key = "professions",
    label = "7. Yrken",
    sortOptions = PROF_FILTERS,
    prepareRows = PrepareProfRows,

    onSortClick = function(settings)
        settings.profFilter = NextOption(PROF_FILTERS, settings.profFilter or "plan").key
    end,

    updateControls = function(f, settings)
        f.searchBox:Hide()
        f.toolbarInfo:SetPoint("RIGHT", f.profAhBtn or f.sortBtn, "LEFT", -8, 0)
        f.toolbarInfo:Show()
        f.zoneFilterBtn:Hide()
        if f.modeBtn then f.modeBtn:Hide() end
        f.levelRangeBtn:Hide()

        local ps = (ns.Professions and ns.Professions.summary) or {}
        local bankTxt = ((ps.bankSyncedAt or 0) > 0 and date)
            and ("|cff44dd66Bank " .. date("%H:%M", ps.bankSyncedAt) .. "|r")
            or "|cffffd166Öppna banken!|r"
        local sellTotTxt = ""
        if (ps.totalSellCopper or 0) > 0 and ns.Gear and ns.Gear.FormatMoney then
            sellTotTxt = " (~" .. ns.Gear.FormatMoney(ps.totalSellCopper) .. ")"
        end
        local faTxt = ((ps.faRank or 0) > 0)
            and string.format(" | FA: |cff55ddaa%d/%d|r", ps.faRank, ps.faMax or 0)
            or ""
        f.toolbarInfo:SetText(string.format(
            "Min: |cffffffff%d/%d|r | Eng: |cff4cc9f0%d/%d|r%s | Mina: |cffffd166%d|r | Sälj: |cff44dd66%d%s|r | %s",
            ps.miningRank or 0, ps.miningMax or 0, ps.engRank or 0, ps.engMax or 0, faTxt,
            ps.gatherGoalCount or 0, ps.sellableCount or 0, sellTotTxt, bankTxt
        ))
        f.sortBtn.label:SetText(FindOptionLabel(PROF_FILTERS, settings.profFilter or "plan"))

        if f.profAhBtn then
            f.profAhBtn:Show()
            local pst = ns.Professions and ns.Professions.ahScan
            if pst and pst.active then
                f.profAhBtn.label:SetText(string.format("|cffffd166Kollar %d/%d|r", math.min(pst.index or 1, #(pst.queue or {})), #(pst.queue or {})))
            elseif ns.Gear and ns.Gear.IsAHOpen and ns.Gear.IsAHOpen() then
                f.profAhBtn.label:SetText("|cff44dd66Kolla Säljpriser|r")
            else
                f.profAhBtn.label:SetText("|cffaaaaaaKolla Säljpriser|r")
            end
        end

        f.col1:SetText("Typ")
        f.col2:SetText("Recept / Material att mina")
        f.col3:SetText("Vad saknas / Var")
        f.col4:SetText("")
        f.col5:SetText("Har / Mål")
        f.col6:SetText("Gör nu")
    end,

    getEmptyText = function()
        return "Inga yrkesrader matchar valt filter.\nTesta 'Visa: Alla' eller synka banken/öppna yrkesfönstret."
    end,

    renderRow = function(row, data)
        row.c1:SetText("|cff" .. (data.tagColor or "88aacc") .. (data.tag or "") .. "|r")
        row.c2:SetText(data.title or "")
        row.c2:SetTextColor(0.95, 0.95, 0.95)
        row.c3:SetText(data.detail or "")
        row.c4:SetText("")
        row.c5:SetText("|cffffffff" .. (data.countStr or "") .. "|r")
        row.c6:SetText("|cff" .. (data.actionColor or "ffffff") .. (data.action or "") .. "|r")
    end,

    showTooltip = function(data)
        GameTooltip:AddLine(string.format("|cff%s[%s]|r %s", data.tagColor or "4cc9f0", data.tag or "", data.title or ""), 0.95, 0.95, 0.95, true)
        if data.fullNote and data.fullNote ~= "" then
            GameTooltip:AddLine(data.fullNote, 0.92, 0.95, 0.85, true)
        elseif data.detail and data.detail ~= "" then
            GameTooltip:AddLine(data.detail, 0.92, 0.92, 0.92, true)
        end
        if data.matLines and #data.matLines > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format("Material för ~%d st (Bag + Bank):", data.estNeed or 15), 0.30, 0.78, 0.94)
            for _, ml in ipairs(data.matLines) do
                local orePart = (ml.haveOre and ml.haveOre > 0) and string.format(" +%d malm", ml.haveOre) or ""
                local rightTxt = (ml.missing > 0)
                    and string.format("|cffffd166Saknar %d|r (har %d%s)", ml.missing, ml.haveBag + ml.haveBank, orePart)
                    or string.format("|cff44dd66OK!|r (har %d%s)", ml.haveBag + ml.haveBank, orePart)
                GameTooltip:AddDoubleLine(
                    string.format("  • %dx %s (tot %d)", ml.perCraft, ml.name, ml.needTotal),
                    rightTxt,
                    0.9, 0.9, 0.9, 1, 1, 1
                )
                if ml.missing > 0 and ml.zones and ml.zones ~= "" then
                    GameTooltip:AddLine("      Var: |cffaaaaaa" .. ml.zones .. "|r", 0.7, 0.7, 0.7)
                end
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Status / Antal:", data.countStr or "-", 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Åtgärd:", "|cff" .. (data.actionColor or "ffffff") .. (data.action or "") .. "|r", 0.8, 0.8, 0.8, 1, 1, 1)
        local ps = ns.Professions and ns.Professions.summary
        if ps and (ps.bankSyncedAt or 0) == 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffffd166Tips: Öppna din Bank en gång i stan så inkluderas allt bank-material!|r", 1, 0.85, 0.4, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff4cc9f0Vänsterklick:|r Skriv ut steg/info i chatten", 0.85, 0.95, 1)
    end,

    onRowClick = function(data, button)
        if button ~= "LeftButton" then return end
        ns.Print(string.format("|cff%s[%s]|r |cffffffff%s|r – %s",
            data.actionColor or "ffffff", data.action or "", data.title or "", data.detail or ""))
    end,
})
