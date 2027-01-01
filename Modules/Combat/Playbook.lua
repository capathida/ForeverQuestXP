local _, ns = ...

local Gear = ns.Gear
local Professions = ns.Professions
local Combat = ns.Combat

local CData = ns.Data.Combat
local PALADIN_EVEN_MILESTONES = CData.PALADIN_EVEN_MILESTONES
local DUNGEON_TACTICS = CData.DUNGEON_TACTICS

local SN = Combat._SN
local FormatShortTimer = Combat._FormatShortTimer

-- ============================================================================
-- Flik 9 ("9. Strid"): Spelbok, Gear-Sets, Blessing-plan & Instans-guide
-- ============================================================================

function Combat.BuildPlaybookRows()
    -- Ingen spellbook-skanning här (dyrt) – sker vid SPELLS_CHANGED/inloggning. Utvärdera max 1 gång/sek.
    if not next(Combat.knownSpells) then Combat.ScanKnownSpells() end
    local nowT = (GetTime and GetTime()) or 0
    if not Combat._lastEvalAt or (nowT - Combat._lastEvalAt) > 1.0 or not Combat.partyRows or #Combat.partyRows == 0 then
        pcall(Combat.EvaluateGroupAndState)
    end

    local ks = Combat.knownSpells
    local myRole = Combat.GetRole()
    local playerLevel = (UnitLevel and UnitLevel("player")) or 1
    local pMats = (Professions and Professions.totalMats) or {}
    local rows = {}

    -- 1. GEAR-SETS (1-klicks byte + Shift-klick spara)
    for _, rKey in ipairs({ "RET", "TANK", "HEAL" }) do
        local gs = (Gear and Gear.GetEquipmentSetSummary and Gear.GetEquipmentSetSummary(rKey)) or { label = rKey, exists = false }
        local isCurrentRole = (rKey == myRole)
        rows[#rows + 1] = {
            rowType = "GEARSET",
            roleKey = rKey,
            tag = isCurrentRole and ("AKTIV: " .. rKey) or ("SET: " .. rKey),
            tagColor = isCurrentRole and "44dd66" or (gs.color or "88aacc"),
            title = string.format("%s", gs.label or rKey),
            detail = gs.weaponSummary or "",
            countStr = gs.exists and string.format("%d/%d på", gs.equippedMatch or 0, gs.count or 0) or "Ej sparat",
            action = gs.exists and (gs.isFullyEquipped and "UTRUSTAT" or "BYT SET!") or "SHIFT=SPARA",
            actionColor = gs.exists and (gs.isFullyEquipped and "4cc9f0" or "44dd66") or "ffd166",
            tooltip = string.format(
                "Vänsterklick: Byt aktiv stridsroll till %s%s.\nShift+vänsterklick: Spara din nuvarande utrustning som %s-set!",
                gs.label or rKey, gs.exists and " + ta på alla sparade plagg ur väskan" or "", gs.short or rKey
            ),
        }
    end

    -- 2. GRUPP & BLESSING-PLAN
    for _, pr in ipairs(Combat.partyRows or {}) do
        local sp = pr.assignedSpell
        local stStr = pr.hasAssigned and FormatShortTimer(pr.blessingLeft) or "SAKNAS"
        rows[#rows + 1] = {
            rowType = "PARTY",
            memberName = pr.name,
            assignedKey = pr.assignedKey,
            tag = "GRUPP " .. (pr.role or ""),
            tagColor = (sp and sp.color) or "4cc9f0",
            title = string.format("%s (%s)", pr.name or "", pr.className or ""),
            detail = sp and string.format("Rek. Blessing: %s (%s)%s",
                sp.name, pr.isOverride and "Låst" or "Auto",
                pr.dispellableType and (" | DEBUFF: " .. pr.dispellableType) or "")
                or "Ingen Blessing upplåst",
            countStr = stStr,
            action = sp and sp.short or "-",
            actionColor = pr.hasAssigned and "44dd66" or "ff6666",
            tooltip = "Klicka här (eller högerklicka på spelaren i Strids-HUD:en) för att växla Blessing för denna person.\nFör att kasta direkt med 1 klick i/ur strid: vänsterklicka på raden i den flytande Pally Coach-rutan!",
        }
    end

    -- 3. ROLL-SPECIFIK STRIDSGUIDE ANPASSAD EFTER DIN LEVEL, TALENTS & VAPEN (+ Jämn-level-trappa!)
    local sheepCnt = pMats[4384] or 0
    local dummyCnt = (pMats[4366] or 0) + (pMats[4392] or 0)
    local grenCnt = pMats[4390] or 0
    local engSummary = string.format("I väska/bank: %d Iron Grenade, %d Target Dummy, %d Explosive Sheep", grenCnt, dummyCnt, sheepCnt)
    local tal = Combat.ScanTalents()
    local wepSpeed = SN(UnitAttackSpeed and select(1, UnitAttackSpeed("player"))) or (Combat.swing and Combat.swing.speed) or 0
    local mhLink = GetInventoryItemLink and GetInventoryItemLink("player", 16) or nil
    local mhEquipLoc = nil
    if mhLink then
        local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if fn then
            local okI, _, _, _, eLoc = pcall(fn, mhLink)
            if okI then mhEquipLoc = eLoc end
        end
    end
    local is2H = (mhEquipLoc == "INVTYPE_2HWEAPON")
    local isSlow2H = is2H and (wepSpeed >= 3.25 or wepSpeed == 0)
    local wepDesc = (wepSpeed > 0) and string.format("%.2fs %s", wepSpeed, is2H and "2H" or "1H") or (is2H and "2H" or "1H")
    local specTag = (tal.total > 0) and ("Spec " .. tal.summary) or ("Lv " .. playerLevel)

    if myRole == "TANK" then
        local tankAura = ks.RETRIBUTION and "Retribution Aura" or "Devotion Aura"
        local tankBless = (ks.SANCTUARY and "Blessing of Sanctuary")
            or (ks.WISDOM and "Blessing of Wisdom")
            or (ks.KINGS and "Blessing of Kings")
            or "Blessing of Might"
        local rfPart = ks.RIGHTEOUS_FURY
            and "Righteous Fury (+60% Holy-threat!) + " .. tankAura .. " + Sköld"
            or (tankAura .. " + Sköld (Righteous Fury & Retribution Aura kommer vid Lv 16!)")
        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "TANK #1",
            tagColor = "ff5555",
            title = string.format("Setup (%s | %s): %s", specTag, wepDesc, ks.RIGHTEOUS_FURY and ("RF + " .. tankAura) or "Devotion + Sköld"),
            detail = string.format("%s. %s på dig%s.",
                rfPart, tankBless, ks.SALVATION and " + Salvation på DPS!" or (playerLevel < 26 and " (Salvation Lv 26)" or "")),
            countStr = ks.RIGHTEOUS_FURY and "RF Redo" or "Lv 16 RF",
            action = "SETUP",
            actionColor = "44dd66",
            tooltip = (ks.RIGHTEOUS_FURY
                and "Glöm ALDRIG Righteous Fury efter en död/res! Retribution Aura ger gratis AoE-threat på alla mobs som slår dig; byt till Devotion Aura på tunga fysiska bossar."
                or "Före Lv 16 saknar du Righteous Fury, så bygg aggro med Seal of Righteousness + Judgement på varje mob och be gruppen fokusera skalle.")
                .. (is2H and "\nOBS: Du har ett 2H-vapen på dig nu – byt till 1H + Sköld (eller klicka TANK-setet) innan du tankar!" or "")
                .. (ks.SANCTUARY and "\nBlessing of Sanctuary ger extra Holy-threat på varje block!" or ""),
        }

        local pullOpen = {}
        if ks.EXORCISM then pullOpen[#pullOpen + 1] = "Exorcism (Undead/Demon)" end
        if ks.JUDGEMENT then pullOpen[#pullOpen + 1] = "Judgement (SoR)" end
        if ks.CONSECRATION then pullOpen[#pullOpen + 1] = "1x Consecration" end
        if grenCnt > 0 then pullOpen[#pullOpen + 1] = "Iron Grenade" end
        if #pullOpen == 0 then pullOpen[1] = "Seal of Righteousness" end

        local tankLoop = ks.CONSECRATION
            and "Lägg EN Consecration på pack -> sluta kasta & Tab-slå med Seal of Righteousness (spara mana!)"
            or "Utan Consecration: Tab-slå varje mob med Seal of Righteousness" .. (ks.RETRIBUTION and " + Retribution Aura" or "")
        if ks.HOLY_SHIELD then
            tankLoop = tankLoop .. " + Holy Shield på CD!"
        end
        local manaNote = ks.SOW
            and "Boss: döm Seal of Wisdom och kör Seal of Wisdom/Righteousness + nedrankad Consecration för evig mana."
            or (playerLevel >= 20
                and "Mana-regel: spamma inte max-rank spells – låt auto-attack + SoR jobba i 5s så Spirit-regen kickar in (Seal of Wisdom vid Lv 38)."
                or "Mana-regel: spamma inte Judgement på varje mob – döm bara när någon drar aggro!")

        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "TANK #2",
            tagColor = "4cc9f0",
            title = string.format("Rotation (Lv %d): %s", playerLevel, table.concat(pullOpen, " -> ")),
            detail = tankLoop .. " " .. manaNote,
            countStr = ks.HOLY_SHIELD and "HolyShld" or (ks.CONSECRATION and "Consecr." or "Tab-SoR"),
            action = "AGGRO",
            actionColor = "4cc9f0",
            tooltip = "Classic Paladin-tanking bygger 100% på Holy-skada & mana-ekonomi.\n• Öppna: " .. table.concat(pullOpen, " -> ")
                .. "\n• " .. tankLoop .. "\n• " .. manaNote
                .. "\n• Undvik att heala dig själv mitt i pull (du kan inte blocka/dodga/parrya medan du kastar en heal!)"
                .. ((not ks.CONSECRATION and playerLevel >= 20) and "\n• Tips: Consecration (11p Holy) är enormt för AoE-tanking!" or ""),
        }

        local saveTools = {}
        if ks.BOP then saveTools[#saveTools + 1] = "BoP (Ctrl+klick på Healer/Caster = aggro-reset!)" end
        if ks.HOJ then saveTools[#saveTools + 1] = "Hammer of Justice (stun/interrupt)" end
        if ks.LAY_ON_HANDS then saveTools[#saveTools + 1] = "Lay on Hands (nödräddning)" end
        if dummyCnt > 0 then saveTools[#saveTools + 1] = "Target Dummy" end
        if #saveTools == 0 then saveTools[1] = "Fokusmål (skalle) – HoJ kommer Lv 8, BoP Lv 10" end

        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "TANK #3",
            tagColor = "ff66aa",
            title = "Paladinens 'Taunt' & Räddningar (dina upplåsta verktyg)",
            detail = table.concat(saveTools, " | "),
            countStr = ks.BOP and "BoP+HoJ" or (ks.HOJ and "HoJ" or "Lv 10 BoP"),
            action = "NÖDRÄDDN.",
            actionColor = "ff66aa",
            tooltip = "Classic-Paladin saknar vanlig Taunt.\n• " .. table.concat(saveTools, "\n• ") .. "\n\n" .. engSummary,
        }

    elseif myRole == "HEAL" then
        local healAura = ks.CONCENTRATION and "Concentration Aura (35% pushback-skydd!)"
            or "Devotion Aura (Concentration Aura kommer vid Lv 22)"
        local healBless = (ks.WISDOM and "Blessing of Wisdom på dig själv" or "Blessing of Might (Wisdom kommer vid Lv 14)")
            .. (ks.SALVATION and " + Salvation på alla DPS!" or (playerLevel < 26 and " (Salvation på DPS kommer vid Lv 26)" or ""))
        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "HEAL #1",
            tagColor = "44dd66",
            title = string.format("Setup (%s): %s", specTag, ks.CONCENTRATION and "Concentration Aura + Wisdom" or "Aura & Blessings"),
            detail = healAura .. " | " .. healBless,
            countStr = ks.CONCENTRATION and "Conc. JA" or "Lv 22 Conc",
            action = "SETUP",
            actionColor = "44dd66",
            tooltip = (ks.SALVATION
                and "Blessing of Salvation på alla DPS sparar mer mana än något annat i en dungeon eftersom bara tanken tar skada!"
                or "Håll Wisdom på dig själv & andra healers (från Lv 14) och Might/Kings på tanken tills du låser upp Salvation vid Lv 26."),
        }

        local healRot = ks.FLASH_OF_LIGHT
            and "Flash of Light för jämn skada + Holy Light (lägre/max rank) vid spikskada! Bunta heals och pausa 5s för full Spirit-regen."
            or "Använd Holy Light (gärna lägre rank vid lätt skada) och pausa 5s mellan heals! Flash of Light låses upp vid Lv 20."
        local bossSeal = (ks.SOW and "Döm Seal of Wisdom på bossar för gratis grupp-mana!")
            or (ks.SOL and "Döm Seal of Light på bossar för gratis grupp-healing (Seal of Wisdom vid Lv 38)!")
            or "Håll dig bakom gruppen och följ 5s-regeln i Pally Coach."
        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "HEAL #2",
            tagColor = "4cc9f0",
            title = string.format("Healing & Mana (Lv %d): %s", playerLevel, ks.FLASH_OF_LIGHT and "Flash of Light + 5s-regeln" or "Holy Light + 5s-regeln"),
            detail = healRot,
            countStr = ks.FLASH_OF_LIGHT and "FoL + HL" or "Holy Light",
            action = "SPARA MANA",
            actionColor = "4cc9f0",
            tooltip = healRot .. "\n\n" .. bossSeal
                .. (ks.DIVINE_FAVOR and "\n• Divine Favor redo: garanterad crit på nästa Holy Light / Flash of Light!" or ""),
        }

        local dispelTxt = ks.CLEANSE
            and "Cleanse tar bort Poison, Disease OCH Magic (Shift+klick i Pally Coach)!"
            or (ks.PURIFY
                and "Purify tar bort Poison & Disease (Shift+klick i Pally Coach! Cleanse vid Lv 42 tar även Magic)."
                or "Purify (Poison/Disease) låses upp vid Lv 8.")
        local utilTxt = {}
        if ks.BOP then utilTxt[#utilTxt + 1] = "Ctrl=BoP (ej på Tank!)" end
        if ks.FREEDOM then utilTxt[#utilTxt + 1] = "Alt=Freedom" end
        if ks.LAY_ON_HANDS then utilTxt[#utilTxt + 1] = "LoH på Tank i kris" end
        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "HEAL #3",
            tagColor = "55ff99",
            title = "Dispel & Räddningar (dina upplåsta verktyg)",
            detail = dispelTxt .. ((#utilTxt > 0) and (" | " .. table.concat(utilTxt, ", ")) or ""),
            countStr = ks.CLEANSE and "Cleanse" or (ks.PURIFY and "Purify" or "Lv 8 Purify"),
            action = "1-KLICK",
            actionColor = "55ff99",
            tooltip = "OBS: Lägg aldrig Blessing of Protection på Tanken mitt i en pull (då tappar tanken all melee-aggro)! Använd Lay on Hands på tanken och BoP på dig själv eller en caster som fått aggro.",
        }

    else -- RET
        local retAura = (ks.SANCTITY and "Sanctity Aura (+10% Holy!)")
            or (ks.RETRIBUTION and "Retribution Aura")
            or "Devotion Aura"
        local retGrpBless = ks.SALVATION and "Blessing of Salvation (så crits inte tar aggro!)"
            or (ks.KINGS and "Blessing of Kings" or "Blessing of Might (Salvation kommer vid Lv 26)")
        local retSoloBless = ks.MIGHT and "Blessing of Might (el. Wisdom vid låg mana)" or "Blessing of Might"
        local sealRec, sealWhy
        if ks.SOC and isSlow2H then
            sealRec = "Seal of Command"
            sealWhy = string.format("Ditt %s-vapen är långsamt -> Seal of Command ger högst burst & procs!", wepDesc)
        elseif ks.SOC and not isSlow2H then
            sealRec = "Seal of Righteousness"
            sealWhy = string.format("OBS: Ditt %s-vapen är snabbt (<3.25s el. 1H) -> Seal of Righteousness slår SoC tills du har långsamt 2H (>=3.3s)!", wepDesc)
        else
            sealRec = "Seal of Righteousness"
            sealWhy = (playerLevel >= 20)
                and "Du har inte Seal of Command (11p Ret) -> kör Seal of Righteousness!"
                or "Före Lv 20 är Seal of Righteousness alltid bäst (Seal of Command kommer vid 11p Ret på Lv 20)."
        end

        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "RET #1",
            tagColor = "f48cba",
            title = string.format("Setup (%s | %s): %s", specTag, wepDesc, retAura),
            detail = string.format("Solo: %s + %s. Grupp: %s.", retSoloBless, retAura, retGrpBless),
            countStr = ks.SALVATION and "Salv. JA" or (ks.RETRIBUTION and "Ret Aura" or "Devotion"),
            action = "SETUP",
            actionColor = "f48cba",
            tooltip = sealWhy .. "\n"
                .. (ks.SANCTITY and "• Sanctity Aura ger +10% på ALL Holy-skada (Seal, Judgement, Exorcism, Consecration)!"
                    or (playerLevel >= 30 and "• Tips: Sanctity Aura (21p Ret) ger +10% på all din Holy-skada!" or "")),
        }

        local rotSteps = {}
        if ks.SOTCR then
            rotSteps[#rotSteps + 1] = "Boss/Elit: döm Seal of the Crusader först"
        end
        if playerLevel <= 11 then
            rotSteps[#rotSteps + 1] = sealRec .. (ks.JUDGEMENT and " -> Judgement på CD (låg manakostnad Lv 1-11!)" or "")
        elseif playerLevel < 20 then
            rotSteps[#rotSteps + 1] = sealRec .. " + auto-attack (spamma INTE Judgement på lätta mobs -> sparar mana!)"
        else
            rotSteps[#rotSteps + 1] = sealRec .. " -> döm Judgement på halva HP / på tuffa mobs -> lägg direkt ny Seal"
        end
        if ks.EXORCISM then rotSteps[#rotSteps + 1] = "Exorcism (Undead/Demon)" end
        if ks.CONSECRATION then rotSteps[#rotSteps + 1] = "1x Consecration på 2-3+ mobs" end
        if ks.HAMMER_WRATH then rotSteps[#rotSteps + 1] = "Hammer of Wrath <20% HP" end

        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "RET #2",
            tagColor = "ffd166",
            title = string.format("Rotation (Lv %d): %s", playerLevel, sealRec),
            detail = table.concat(rotSteps, " | "),
            countStr = (sealRec == "Seal of Command") and "SoC (2H)" or "SoR",
            action = "DPS-ROT.",
            actionColor = "ffd166",
            tooltip = sealWhy .. "\n\nDin bästa rotation på Lv " .. playerLevel .. ":\n• " .. table.concat(rotSteps, "\n• ")
                .. ((sealRec == "Seal of Command" and ks.HOJ) and "\n• Combo: Hammer of Justice precis före Judgement av SoC -> DUBBEL Judgement-skada på stunnade mål!" or "")
                .. ((sealRec == "Seal of Command") and "\n• Mana-tips: Rank 1 Seal of Command ger samma 70% vapen-proc för mycket mindre mana; använd max rank när du tänker döma Judgement!" or "")
                .. "\n• Spara mana: lägg inte ny Seal/Judgement om mobben dör på nästa 1-2 slag!",
        }

        local supTools = {}
        if ks.HOJ then supTools[#supTools + 1] = "HoJ på runners/healers" end
        if grenCnt > 0 then supTools[#supTools + 1] = string.format("Iron Grenade (%d st)", grenCnt) end
        if ks.CLEANSE then supTools[#supTools + 1] = "Shift=Cleanse"
        elseif ks.PURIFY then supTools[#supTools + 1] = "Shift=Purify" end
        if ks.BOP then supTools[#supTools + 1] = "Ctrl=BoP på Healer" end
        if ks.FREEDOM then supTools[#supTools + 1] = "Alt=Freedom" end
        if #supTools == 0 then supTools[1] = "Off-heala med Holy Light vid kris (HoJ/Purify vid Lv 8, BoP vid Lv 10)" end

        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = "RET #3",
            tagColor = "66ddff",
            title = "Grupp-MVP: Interrupts, Runners, Dispels & Räddningar",
            detail = table.concat(supTools, " | "),
            countStr = (grenCnt > 0) and string.format("%d Gren.", grenCnt) or (ks.CLEANSE and "Cleanse" or (ks.PURIFY and "Purify" or "Support")),
            action = "SUPPORT",
            actionColor = "66ddff",
            tooltip = "En Ret Paladin som stoppar runners, rensar debuffs på tanken och räddar healern med BoP/off-heals är guld värd i varje grupp!\n" .. engSummary,
        }
    end

    -- 3B. JÄMN-LEVEL-TRAPPA (varannan level hos Paladin-trainern!)
    local curEven = math.max(2, math.min(60, math.floor(playerLevel / 2) * 2))
    local nextEven = (curEven < 60) and (curEven + 2) or nil
    local curMs = PALADIN_EVEN_MILESTONES[curEven]
    local nextMs = nextEven and PALADIN_EVEN_MILESTONES[nextEven] or nil
    if curMs then
        local msTitle = nextMs
            and string.format("Tränare Lv %d -> Nästa: Lv %d (%s)", curEven, nextEven, nextMs.spells)
            or string.format("Tränare Lv 60: %s", curMs.spells)
        local msDetail = string.format("Lv %d: %s", curEven, curMs.focus)
        local msTip = string.format("Nya spells kommer på varje JÄMN level!\n\n• Senaste jämna (Lv %d): %s\n  -> %s", curEven, curMs.spells, curMs.focus)
        if nextMs then
            msTip = msTip .. string.format("\n\n• Nästa jämna (Lv %d): %s\n  -> %s", nextEven, nextMs.spells, nextMs.focus)
        end
        rows[#rows + 1] = {
            rowType = "GUIDE",
            tag = nextEven and string.format("LV %d->%d", curEven, nextEven) or "LV 60",
            tagColor = "44dd66",
            title = msTitle,
            detail = msDetail,
            countStr = nextEven and ("Om " .. (nextEven - playerLevel) .. " lvl") or "MAX",
            action = "TRÄNARE",
            actionColor = "ffd166",
            tooltip = msTip,
        }
    end

    -- 4. AKTUELLA INSTANS-TAKTIKER NÄRA DIN LEVEL
    for _, dt in ipairs(DUNGEON_TACTICS) do
        if playerLevel >= (dt.minL - 3) and playerLevel <= (dt.maxL + 4) then
            rows[#rows + 1] = {
                rowType = "DUNGTIP",
                tag = string.format("LV %d-%d", dt.minL, dt.maxL),
                tagColor = "ff8844",
                title = string.format("Instans-taktik: %s (Aura: %s)", string.upper(string.sub(dt.match, 1, 1)) .. string.sub(dt.match, 2), dt.aura),
                detail = dt.dispel .. " | " .. dt.tips,
                countStr = dt.aura,
                action = "TAKTIK",
                actionColor = "ffd166",
                tooltip = string.format("Rekommenderad Aura: %s\nDispel-fokus: %s\n\nPaladin-knep:\n%s", dt.aura, dt.dispel, dt.tips),
            }
        end
    end

    return rows
end
