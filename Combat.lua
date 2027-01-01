local _, ns = ...

local API = ns.API
local Collector = ns.Collector
local Gear = ns.Gear
local Professions = ns.Professions
local Combat = ns.Combat

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

-- Klienten (Midnight-API) kan returnera "secret"-värden för liv/mana/cooldowns/attackhastighet i strid.
-- Dessa får inte användas i aritmetik/jämförelser av taintad kod -> returnera ett vanligt tal eller nil.
local issecretvalue = issecretvalue or function() return false end
local IsSecret = issecretvalue

local function SN(v)
    if v == nil then return nil end
    if IsSecret(v) then return nil end
    return tonumber(v)
end

Combat.knownSpells = {}      -- [key] = { name = localizedName, spellID = id }
Combat.partyRows = {}        -- Live analyserad gruppmatris (player + party1..4)
Combat.activeAlert = nil     -- { text, color, severity }
Combat.swing = {
    speed = 0,
    lastSwingAt = 0,
    inMelee = false,
}
Combat.fsr = {
    lastManaSpendAt = 0,
    lastManaVal = nil,
    lastCastAt = 0,
    pendingManaDropAt = 0,
}
Combat._pendingSecureSync = false
Combat._pendingLayoutSync = false
Combat._pendingShowState = nil
Combat._pendingStopMoving = false

-- ============================================================================
-- Paladin Spell Definitions (Classic / WoW Forever – alla ranks)
-- ============================================================================

local SPELL_CATALOG = {
    -- Blessings (5m + Greater 15m)
    MIGHT          = { en = "Blessing of Might",       short = "Might",     col = "ff8844", ids = { 25291, 19838, 19837, 19836, 19835, 19834, 19740 } },
    WISDOM         = { en = "Blessing of Wisdom",      short = "Wisdom",    col = "4cc9f0", ids = { 25290, 19854, 19853, 19852, 19850, 19742 } },
    SALVATION      = { en = "Blessing of Salvation",   short = "Salvation", col = "c77dff", ids = { 1038 } },
    KINGS          = { en = "Blessing of Kings",       short = "Kings",     col = "ffd166", ids = { 20217 } },
    SANCTUARY      = { en = "Blessing of Sanctuary",   short = "Sanctuary", col = "55ddaa", ids = { 20914, 20913, 20912, 20911 } },
    LIGHT          = { en = "Blessing of Light",       short = "Light",     col = "ffee88", ids = { 19979, 19978, 19977 } },
    -- Utility Blessings
    BOP            = { en = "Blessing of Protection",  short = "BoP",       col = "ff66aa", ids = { 10278, 5599, 1022 } },
    FREEDOM        = { en = "Blessing of Freedom",     short = "Freedom",   col = "ffbb44", ids = { 1044 } },
    SACRIFICE      = { en = "Blessing of Sacrifice",   short = "Sacrifice", col = "ff5555", ids = { 20729, 6940 } },
    -- Auras
    DEVOTION       = { en = "Devotion Aura",           short = "Devotion",  col = "4cc9f0", ids = { 10293, 10292, 1032, 10291, 643, 10290, 465 } },
    RETRIBUTION    = { en = "Retribution Aura",        short = "Ret Aura",  col = "ff7744", ids = { 10301, 10300, 10299, 10298, 7294 } },
    CONCENTRATION  = { en = "Concentration Aura",      short = "Conc Aura", col = "66ddff", ids = { 19746 } },
    SHADOW_RES     = { en = "Shadow Resistance Aura",  short = "ShadowRes", col = "aa77ff", ids = { 19896, 19895, 19876 } },
    FROST_RES      = { en = "Frost Resistance Aura",   short = "FrostRes",  col = "77ddff", ids = { 19898, 19897, 19888 } },
    FIRE_RES       = { en = "Fire Resistance Aura",    short = "FireRes",   col = "ff6633", ids = { 19900, 19899, 19891 } },
    SANCTITY       = { en = "Sanctity Aura",           short = "Sanctity",  col = "ffd166", ids = { 20218 } },
    -- Tank / Seals / Judgements / Support
    RIGHTEOUS_FURY = { en = "Righteous Fury",          short = "RF",        col = "ff5555", ids = { 25780 } },
    SOC            = { en = "Seal of Command",         short = "SoC",       col = "f48cba", ids = { 20920, 20919, 20918, 20915, 20375 } },
    SOR            = { en = "Seal of Righteousness",   short = "SoR",       col = "ffd166", ids = { 20293, 20292, 20291, 20290, 20289, 20288, 20287, 20154, 21084 } },
    SOW            = { en = "Seal of Wisdom",          short = "SoW",       col = "4cc9f0", ids = { 20357, 20356, 20166 } },
    SOL            = { en = "Seal of Light",           short = "SoL",       col = "44dd66", ids = { 20349, 20348, 20347, 20165 } },
    SOTCR          = { en = "Seal of the Crusader",    short = "SotCr",     col = "ffee66", ids = { 20308, 20307, 20306, 20305, 20162, 21082 } },
    JUDGEMENT      = { en = "Judgement",               short = "Judge",     col = "ffd166", ids = { 20271 } },
    CONSECRATION   = { en = "Consecration",            short = "Consecr.",  col = "ffaa44", ids = { 20924, 20923, 20922, 20116, 26573 } },
    HOLY_SHIELD    = { en = "Holy Shield",             short = "HolyShld",  col = "4cc9f0", ids = { 20928, 20927, 20925 } },
    PURIFY         = { en = "Purify",                  short = "Purify",    col = "55ddaa", ids = { 1152 } },
    CLEANSE        = { en = "Cleanse",                 short = "Cleanse",   col = "44ff88", ids = { 4987 } },
    HOJ            = { en = "Hammer of Justice",       short = "HoJ",       col = "66bbff", ids = { 10308, 5589, 5588, 853 } },
    EXORCISM       = { en = "Exorcism",                short = "Exorcism",  col = "ffd166", ids = { 10314, 10313, 10312, 5615, 5614, 879 } },
    HOLY_WRATH     = { en = "Holy Wrath",              short = "HolyWrath", col = "ffee88", ids = { 10318, 2812 } },
    LAY_ON_HANDS   = { en = "Lay on Hands",            short = "LoH",       col = "44dd66", ids = { 10310, 2800, 633 } },
    DIVINE_SHIELD  = { en = "Divine Shield",           short = "Bubble",    col = "ffffff", ids = { 1020, 642, 5573, 498 } },
    HAMMER_WRATH   = { en = "Hammer of Wrath",         short = "HoW",       col = "ff6644", ids = { 24239, 24274, 24275 } },
    FLASH_OF_LIGHT = { en = "Flash of Light",          short = "FoL",       col = "ffee88", ids = { 19943, 19942, 19941, 19940, 19939, 19750 } },
    HOLY_LIGHT     = { en = "Holy Light",              short = "HL",        col = "ffd166", ids = { 25292, 10329, 10328, 3472, 1042, 1026, 647, 639, 635 } },
    DIVINE_FAVOR   = { en = "Divine Favor",            short = "DivFavor",  col = "ffee55", ids = { 20216 } },
}

local BLESSING_CYCLE_ORDER = { "SALVATION", "MIGHT", "WISDOM", "KINGS", "SANCTUARY", "LIGHT" }

local PALADIN_AURA_KEYS = { "DEVOTION", "RETRIBUTION", "CONCENTRATION", "SHADOW_RES", "FROST_RES", "FIRE_RES", "SANCTITY" }
local PALADIN_AURA_SPELL_TO_KEY = {}
local PALADIN_AURA_EN_TO_KEY = {}
for _, aKey in ipairs(PALADIN_AURA_KEYS) do
    local def = SPELL_CATALOG[aKey]
    if def then
        PALADIN_AURA_EN_TO_KEY[string.lower(def.en)] = aKey
        for _, sid in ipairs(def.ids) do
            PALADIN_AURA_SPELL_TO_KEY[sid] = aKey
        end
    end
end

local BLESSING_NAME_TO_KEY = {
    ["blessing of might"] = "MIGHT",
    ["greater blessing of might"] = "MIGHT",
    ["blessing of wisdom"] = "WISDOM",
    ["greater blessing of wisdom"] = "WISDOM",
    ["blessing of salvation"] = "SALVATION",
    ["greater blessing of salvation"] = "SALVATION",
    ["blessing of kings"] = "KINGS",
    ["greater blessing of kings"] = "KINGS",
    ["blessing of sanctuary"] = "SANCTUARY",
    ["greater blessing of sanctuary"] = "SANCTUARY",
    ["blessing of light"] = "LIGHT",
    ["greater blessing of light"] = "LIGHT",
}

local SNARE_KEYWORDS = {
    "frost nova", "frostbite", "entangling", "immobiliz", "hamstring",
    "crippling", "web", "net", "frostbolt", "cone of cold", "earthbind",
    "chains of ice", "wing clip", "concussive", "dazed", "slow",
}

local ROLE_META = {
    RET  = { key = "RET",  label = "Retribution (2H)", short = "RET",  color = "f48cba" },
    TANK = { key = "TANK", label = "Tank (Sköld)",     short = "TANK", color = "4cc9f0" },
    HEAL = { key = "HEAL", label = "Healer (Holy)",    short = "HEAL", color = "44dd66" },
}

-- Classic / WoW Forever Paladin: nya spells & viktiga ranks på VARJE JÄMN LEVEL (2–60)
local PALADIN_EVEN_MILESTONES = {
    [2]  = { spells = "Blessing of Might R1", focus = "Håll Blessing of Might + Devotion Aura + Seal of Righteousness aktivt!" },
    [4]  = { spells = "Judgement", focus = "Öppna med Seal of Righteousness -> Judgement (låg manakostnad på Lv 4–11!)." },
    [6]  = { spells = "Seal of the Crusader R1, Divine Protection R1, Holy Light R2", focus = "Döm Seal of the Crusader först på tuffa mobs, byt sen till Seal of Righteousness." },
    [8]  = { spells = "Hammer of Justice R1, Purify", focus = "Stuna casters/runners med HoJ & rensa Poison/Disease med Purify!" },
    [10] = { spells = "Lay on Hands R1, Blessing of Protection R1, SoR R2, Devotion R2 (+ 1:a Talent!)", focus = "BoP räddar dig/casters; börja lägga talents (Ret: Benediction -> Imp. Judgement -> Seal of Command)." },
    [12] = { spells = "Redemption R1, Blessing of Might R2, SotCr R2", focus = "Mana-regel Lv 12–19: spamma inte Judgement på svaga trash-mobs – låt auto-attack + SoR jobba!" },
    [14] = { spells = "Blessing of Wisdom R1, Holy Light R3", focus = "Wisdom ger grym mana-regen för Healer/Tank (och solo om du dricker ofta)." },
    [16] = { spells = "Righteous Fury, Retribution Aura R1", focus = "TANK-milstolpe! Righteous Fury (+60% Holy-threat) + Retribution Aura är nu obligatoriskt för Tank." },
    [18] = { spells = "Blessing of Freedom, SoR R3, Divine Protection R2", focus = "Alt+klick i Pally Coach ger Freedom mot Frost Nova / rötter / slows!" },
    [20] = { spells = "Flash of Light R1, Exorcism R1 (+ 11p Talent: SoC / Consecration / Kings!)", focus = "STORT KLIV! Ret: Seal of Command + långsamt 2H (>=3.3s). Tank: Consecration (11p Holy). Heal: Flash of Light!" },
    [22] = { spells = "Concentration Aura, Blessing of Might R3, SotCr R3, Holy Light R4", focus = "Concentration Aura ger 35% pushback-skydd för Healer & casters i dungeons!" },
    [24] = { spells = "Blessing of Wisdom R2, BoP R2, Hammer of Justice R2, Turn Undead R1", focus = "Längre stun på HoJ R2 – perfekt för runners i Stockade/BFD/Gnomeregan!" },
    [26] = { spells = "Blessing of Salvation, Flash of Light R2, Retribution Aura R2, SoR R4", focus = "DUNGEON-VÄNDPUNKT! Salvation (-30% threat) på alla DPS gör varje instans mycket smidigare." },
    [28] = { spells = "Shadow Resistance Aura R1, Exorcism R2", focus = "Uppgradera Exorcism mot Undead/Demons (Duskwood/SM Graveyard!)." },
    [30] = { spells = "Seal of Light R1, Lay on Hands R2, Holy Light R5 (+ 21p Talent: Sanctity / DivFavor / Sanctuary!)", focus = "Ny 21p-talent! Ret: Sanctity Aura (+10% Holy). Heal: Divine Favor. Prot: Blessing of Sanctuary." },
    [32] = { spells = "Frost Resistance Aura R1, Blessing of Might R4, SotCr R4", focus = "Starkare Might & Crusader – bra inför Scarlet Monastery / Razorfen." },
    [34] = { spells = "Divine Shield R1 (Bubble!), Flash of Light R3, Wisdom R3, SoR R5", focus = "Divine Shield låter dig överleva allt & heala fullt i kris (akta aggro-dropp som Tank!)." },
    [36] = { spells = "Fire Resistance Aura R1, Retribution Aura R3, Exorcism R3", focus = "Exorcism R3 smäller hårt i SM Graveyard & Razorfen Downs!" },
    [38] = { spells = "Seal of Wisdom R1, BoP R3, Holy Light R6", focus = "MANA-REVOLUTION! Döm Seal of Wisdom på bossar så Tank/Heal/grupp får gratis mana tillbaka!" },
    [40] = { spells = "Blessing of Light R1, Warhorse (Mount!), HoJ R3 (+ 31p Talent: Holy Shield / Holy Shock / Repentance!)", focus = "Plate-rustning + klass-mount + 31p slut-talent! Tank: Holy Shield i rotationen på CD." },
    [42] = { spells = "Cleanse (Magic!), Flash of Light R4, Might R5, SoR R6", focus = "Cleanse ersätter Purify – nu kan du dispella även Magic (Polymorph/Hex/Frost Nova) med Shift+klick!" },
    [44] = { spells = "Hammer of Wrath R1, Blessing of Wisdom R4, Exorcism R4", focus = "Ny execute! Kasta Hammer of Wrath på allt under 20% HP (stoppar även runners!)." },
    [46] = { spells = "Blessing of Sacrifice R1, Retribution Aura R4, Holy Light R7", focus = "Sacrifice på Tank minskar spikskada och bryter CC (Polymorph/Sap) på dig i PvP/dungeons." },
    [48] = { spells = "Seal of Wisdom R2, Shadow Resistance Aura R2", focus = "Starkare Seal of Wisdom & Shadow Res inför Sunken Temple / Maraudon." },
    [50] = { spells = "Holy Wrath R1, Flash of Light R5, LoH R3, Divine Shield R2, SoR R7", focus = "Holy Wrath (AoE mot Undead/Demons) + Paladin Lv 50 klassquest!" },
    [52] = { spells = "Blessing of Might R6, Hammer of Wrath R2, Exorcism R5", focus = "Högre burst med HoW R2 & Exorcism R5 i BRD/Plaguelands." },
    [54] = { spells = "Blessing of Wisdom R5, Hammer of Justice R4, Holy Light R8", focus = "6 sekunders stun på HoJ R4 – guld i BRD/LBRS/Stratholme!" },
    [56] = { spells = "Retribution Aura R5, Fire/Frost Res Aura R2", focus = "Fire Res R2 i BRD/UBRS/MC; Ret Aura R5 för max AoE-threat." },
    [58] = { spells = "Flash of Light R6, SoR R8, Seal of Wisdom R3", focus = "Sista ranks för FoL & Seal of Wisdom inför Stratholme/Scholomance." },
    [60] = { spells = "Epic Mount-quest, Blessing of Light R3, HoW R3, Exorcism R6, Holy Wrath R2", focus = "Max-level kit redo för Strat/Scholo/UBRS & raids (Rank 1 Consecration/FoL för mana-ekonomi!)." },
}

-- Instans-specifika Paladin-guider för Classic / WoW Forever
local DUNGEON_TACTICS = {
    { match = "deadmines",   minL = 16, maxL = 26, aura = "Devotion / Retribution Aura", dispel = "Purify (Poison från Goblin/Smite)", tips = "Interrupta Defias Wizards! Spara HoJ till Mr. Smite stun-faser & Edwin VanCleef adds." },
    { match = "stockade",    minL = 21, maxL = 31, aura = "Retribution / Devotion Aura", dispel = "Purify (Poison)", tips = "Många runners som drar extra rum! Spara Hammer of Justice + Iron Grenade när mobs springer på låg HP!" },
    { match = "blackfathom", minL = 20, maxL = 30, aura = "Frost / Shadow / Conc Aura",  dispel = "Purify (Poison) / Cleanse", tips = "Interrupta Naga-healers & Aku'mai poison-stacks med Purify!" },
    { match = "gnomeregan",  minL = 25, maxL = 36, aura = "Retribution / Conc Aura",     dispel = "Purify (Disease! Rad-sick & Dark Iron mines!)", tips = "VIKTIGAST: Ta bort Disease (strålning/pest) direkt med Purify! Vakna på Dark Iron Land Mines & runners i korridorerna!" },
    { match = "razorfen kraul", minL = 27, maxL = 37, aura = "Devotion / Conc Aura",     dispel = "Purify (Poison/Disease)", tips = "Stuna/interrupta Quilboar healers & Earthcallers (totems!). BoP på healer vid fladdermus-pulls." },
    { match = "scarlet",     minL = 28, maxL = 44, aura = "Retribution / Fire Res / Conc", dispel = "Purify / Cleanse (Magic på Lv42+)", tips = "Graveyard har Undead -> Exorcism! Cathedral/Armory: runners överallt (HoJ vid 15% HP!) och interrupta Scarlet Monks/Mages & Whitemanes heal!" },
    { match = "excavation",  minL = 26, maxL = 36, aura = "Retribution / Devotion Aura", dispel = "Purify (Poison/Disease)", tips = "Håll koll på patruller och stuna casters med Hammer of Justice / Iron Grenade." },
    { match = "razorfen downs", minL = 35, maxL = 46, aura = "Frost / Shadow Res Aura",  dispel = "Purify (Disease!) & Cleanse", tips = "UNDEAD-PARADIS FÖR PALADIN! Exorcism, Holy Wrath & Turn Undead briljerar här! Frost Res Aura på Amnennar the Coldbringer!" },
    { match = "uldaman",     minL = 38, maxL = 50, aura = "Devotion / Retribution Aura", dispel = "Purify / Cleanse (Slime/Scorpids)", tips = "Troggs drar hela rum – dra tillbaka runt hörn (LoS)! BoP räddar casters på Archaedas adds." },
    { match = "zul'farrak",  minL = 42, maxL = 52, aura = "Shadow Res / Retribution Aura", dispel = "Cleanse (Hex/Shadow/Disease!)", tips = "Zombies/Graves är Undead -> Exorcism & Holy Wrath! Slå sönder Witch Doctor totems direkt & spara BoP till trapp-eventet!" },
    { match = "maraudon",    minL = 45, maxL = 55, aura = "Nature/Devotion / Conc Aura", dispel = "Purify ( MYCKET Poison/Disease!)", tips = "Purify/Cleanse lyser konstant här (giftsvampar/slimes). På Princess Theradras: Blessing of Freedom & var beredd på Fear/AoE!" },
    { match = "atal'hakkar", minL = 48, maxL = 57, aura = "Shadow Res / Devotion Aura",  dispel = "Cleanse (Hex/Deep Slumber/Poison!)", tips = "Drakar slår knockback – tanka med ryggen mot vägg. Glöm inte Paladin Lv 50 klassquest!" },
    { match = "blackrock depths", minL = 50, maxL = 60, aura = "Fire Res / Retribution Aura", dispel = "Cleanse (Magic/Disease!)", tips = "Fire Resistance Aura gör underverk! Interrupta Fireguards & Shadowforge Mages med HoJ + Iron Grenades." },
    { match = "stratholme",  minL = 56, maxL = 60, aura = "Shadow Res / Retribution Aura", dispel = "Cleanse (Disease + Magic konstant!)", tips = "100% UNDEAD -> Exorcism + Holy Wrath i varje pull! Cleanse räddar hela gruppen från pest-sjukdomar." },
    { match = "scholomance", minL = 56, maxL = 60, aura = "Shadow Res / Conc Aura",      dispel = "Cleanse (Magic/Disease)", tips = "100% UNDEAD -> Exorcism + Holy Wrath! Dra alltid casters runt hörn (LoS)." },
}

-- ============================================================================
-- Helpers: Spell Lookup, Cooldowns & Unit Aura Inspection
-- ============================================================================

function Combat.IsPaladin()
    local ct = UnitClass and select(2, UnitClass("player")) or nil
    return ct == "PALADIN"
end

local function SafeGetSpellName(spellID)
    if C_Spell and C_Spell.GetSpellName then
        local ok, nm = pcall(C_Spell.GetSpellName, spellID)
        if ok and type(nm) == "string" and nm ~= "" then return nm end
    end
    if GetSpellInfo then
        local ok, nm = pcall(GetSpellInfo, spellID)
        if ok and type(nm) == "string" and nm ~= "" then return nm end
    end
    return nil
end

local function SafeIsSpellKnown(spellID)
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, res = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and res then return true end
    end
    if IsPlayerSpell then
        local ok, res = pcall(IsPlayerSpell, spellID)
        if ok and res then return true end
    end
    if IsSpellKnown then
        local ok, res = pcall(IsSpellKnown, spellID)
        if ok and res then return true end
    end
    return false
end

local function GetSpellCooldownLeft(spellIDOrName)
    if not spellIDOrName then return 999 end
    if C_Secrets and C_Secrets.ShouldCooldownsBeSecret and C_Secrets.ShouldCooldownsBeSecret() then
        return 0
    end
    local startT, dur = 0, 0
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellIDOrName)
        if ok and type(info) == "table" and not (issecretvalue and issecretvalue(info)) then
            local rawStart, rawDur = info.startTime, info.duration
            if not (issecretvalue and (issecretvalue(rawStart) or issecretvalue(rawDur))) then
                startT = tonumber(rawStart) or 0
                dur = tonumber(rawDur) or 0
            end
        end
    elseif GetSpellCooldown then
        local ok, s, d = pcall(GetSpellCooldown, spellIDOrName)
        if ok and not (issecretvalue and (issecretvalue(s) or issecretvalue(d))) then
            startT = tonumber(s) or 0
            dur = tonumber(d) or 0
        end
    end
    if startT > 0 and dur > 1.6 and GetTime then
        return math.max(0, (startT + dur) - GetTime())
    end
    return 0
end

local function GetItemCooldownLeft(itemID)
    if not itemID then return 999 end
    local cnt = 0
    if GetItemCount then
        local okC, c = pcall(GetItemCount, itemID)
        if okC then cnt = tonumber(c) or 0 end
    end
    if cnt <= 0 then return 999, 0 end
    local startT, dur = 0, 0
    if C_Container and C_Container.GetItemCooldown then
        local ok, s, d = pcall(C_Container.GetItemCooldown, itemID)
        if ok then startT, dur = SN(s) or 0, SN(d) or 0 end
    elseif GetItemCooldown then
        local ok, s, d = pcall(GetItemCooldown, itemID)
        if ok then startT, dur = SN(s) or 0, SN(d) or 0 end
    end
    if startT > 0 and dur > 1.6 and GetTime then
        return math.max(0, (startT + dur) - GetTime()), cnt
    end
    return 0, cnt
end

function Combat.ScanKnownSpells()
    local known = {}
    -- 1. Matcha alla spell-ID:n (högsta rank först)
    for key, def in pairs(SPELL_CATALOG) do
        for _, sid in ipairs(def.ids) do
            if SafeIsSpellKnown(sid) then
                local locName = SafeGetSpellName(sid) or def.en
                known[key] = {
                    key = key,
                    name = locName,
                    en = def.en,
                    short = def.short,
                    color = def.col,
                    spellID = sid,
                }
                break
            end
        end
    end

    -- 2. Fallback: skanna spellboken efter engelska namn (fångar ev. custom WoW Forever spell-ID:n!)
    local byEnLower = {}
    for key, def in pairs(SPELL_CATALOG) do
        if not known[key] then
            byEnLower[string.lower(def.en)] = { key = key, def = def }
        end
    end
    if next(byEnLower) ~= nil then
        if C_SpellBook and C_SpellBook.GetSpellBookItemName and Enum and Enum.SpellBookSpellBank then
            local bank = Enum.SpellBookSpellBank.Player
            local spellType = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell or nil
            for i = 1, 300 do
                local ok, nm = pcall(C_SpellBook.GetSpellBookItemName, i, bank)
                if not ok or not nm or nm == "" then break end
                local hit = byEnLower[string.lower(nm)]
                if hit then
                    local isValid = true
                    local foundID = nil
                    if C_SpellBook.GetSpellBookItemInfo then
                        local okInfo, info = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
                        if okInfo and type(info) == "table" then
                            if spellType and info.itemType and info.itemType ~= spellType then
                                isValid = false
                            end
                            if info.isOffSpec then
                                isValid = false
                            end
                            if type(info.spellID) == "number" and info.spellID > 0 then
                                foundID = info.spellID
                            end
                        end
                    end
                    if isValid then
                        known[hit.key] = {
                            key = hit.key,
                            name = nm,
                            en = hit.def.en,
                            short = hit.def.short,
                            color = hit.def.col,
                            spellID = foundID or hit.def.ids[1],
                        }
                    end
                end
            end
        elseif GetSpellBookItemName then
            local book = BOOKTYPE_SPELL or "spell"
            for i = 1, 300 do
                local ok, nm = pcall(GetSpellBookItemName, i, book)
                if not ok or not nm or nm == "" then break end
                local hit = byEnLower[string.lower(nm)]
                if hit then
                    local isValid = true
                    local foundID = nil
                    if GetSpellBookItemInfo then
                        local okInfo, skillType, sbID = pcall(GetSpellBookItemInfo, i, book)
                        if okInfo then
                            if skillType and skillType ~= "SPELL" then
                                isValid = false
                            end
                            if type(sbID) == "number" and sbID > 0 then
                                foundID = sbID
                            end
                        end
                    end
                    if isValid then
                        known[hit.key] = {
                            key = hit.key,
                            name = nm,
                            en = hit.def.en,
                            short = hit.def.short,
                            color = hit.def.col,
                            spellID = foundID or hit.def.ids[1],
                        }
                    end
                end
            end
        end
    end

    Combat.knownSpells = known
    return known
end

local function ReadBuff(unit, index)
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
        return nil, nil, nil, nil, nil, true
    end
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
        local ok, data = pcall(C_UnitAuras.GetBuffDataByIndex, unit, index)
        if not ok then
            return nil, nil, nil, nil, nil, true
        end
        if type(data) == "table" then
            if IsSecret(data) or IsSecret(data.name) then
                return nil, nil, nil, nil, nil, true
            end
            if data.name then
                return data.name, data.duration or 0, data.expirationTime or 0, data.sourceUnit, data.spellId, false
            end
        end
        return nil, nil, nil, nil, nil, false
    end
    if UnitBuff then
        local ok, name, _, _, _, duration, expTime, source, _, _, spellId = pcall(UnitBuff, unit, index)
        if not ok then
            return nil, nil, nil, nil, nil, true
        end
        if name then
            if IsSecret(name) then
                return nil, nil, nil, nil, nil, true
            end
            return name, duration or 0, expTime or 0, source, spellId, false
        end
    end
    return nil, nil, nil, nil, nil, false
end

local function IsPlayerBuffSource(bSource)
    if bSource == "player" then
        return true
    end
    if bSource and UnitIsUnit then
        local ok, same = pcall(UnitIsUnit, bSource, "player")
        if not ok or issecretvalue(same) then
            return false
        end
        if same then
            return true
        end
    end
    return false
end

local function ReadDebuff(unit, index)
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
        return nil, nil, nil, true
    end
    if C_UnitAuras and C_UnitAuras.GetDebuffDataByIndex then
        local ok, data = pcall(C_UnitAuras.GetDebuffDataByIndex, unit, index)
        if not ok then
            return nil, nil, nil, true
        end
        if type(data) == "table" then
            if IsSecret(data) or IsSecret(data.name) then
                return nil, nil, nil, true
            end
            if data.name then
                return data.name, data.dispelName, data.expirationTime or 0, false
            end
        end
        return nil, nil, nil, false
    end
    if UnitDebuff then
        local ok, name, _, _, debuffType, _, expTime = pcall(UnitDebuff, unit, index)
        if not ok then
            return nil, nil, nil, true
        end
        if name then
            if IsSecret(name) then
                return nil, nil, nil, true
            end
            return name, debuffType, expTime or 0, false
        end
    end
    return nil, nil, nil, false
end

function Combat.ScanTalents()
    local holy, prot, ret = 0, 0, 0
    if GetTalentTabInfo then
        for i = 1, 3 do
            local ok, a1, a2, a3, a4, a5 = pcall(GetTalentTabInfo, i)
            if ok then
                -- Classic Era: name, texture, pointsSpent, fileName (arg 3)
                -- Nyare klienter kan ha id, name, desc, icon, pointsSpent (arg 5)
                local pts = (type(a3) == "number" and a3) or (type(a5) == "number" and a5) or 0
                if i == 1 then holy = pts
                elseif i == 2 then prot = pts
                elseif i == 3 then ret = pts end
            end
        end
    end
    local total = holy + prot + ret
    local primary = "Hybrid"
    if total == 0 then
        primary = "Ej speccad"
    elseif ret >= holy and ret >= prot then
        primary = "Ret"
    elseif prot >= holy and prot >= ret then
        primary = "Prot"
    else
        primary = "Holy"
    end
    return {
        holy = holy,
        prot = prot,
        ret = ret,
        total = total,
        primary = primary,
        summary = string.format("%d/%d/%d (%s)", holy, prot, ret, primary),
    }
end

function Combat.GetRole()
    local r = ns.charDB and ns.charDB.paladinRole or "RET"
    if not ROLE_META[r] then r = "RET" end
    return r, ROLE_META[r]
end

function Combat.SetRole(roleKey, silent)
    roleKey = string.upper(tostring(roleKey or "RET"))
    if not ROLE_META[roleKey] then roleKey = "RET" end
    if ns.charDB then
        ns.charDB.paladinRole = roleKey
    end
    Combat.EvaluateGroupAndState()
    Combat.SyncSecureButtons()
    Combat.UpdateHUD()
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.currentTab == 9 then
        ns.UI.RenderList()
    end
    if not silent then
        local m = ROLE_META[roleKey]
        ns.Print(string.format("Paladin-roll satt till |cff%s[%s]|r! (Shift+klicka rollknappen för att spara ditt nuvarande gear-set)", m.color, m.label))
    end
end

function Combat.CycleRole()
    local cur = Combat.GetRole()
    local nxt = (cur == "RET") and "TANK" or ((cur == "TANK") and "HEAL" or "RET")
    Combat.SetRole(nxt, false)
end

-- ============================================================================
-- Smart Role Detection & Blessing Assignment Engine
-- ============================================================================

local function InferMemberRole(unit, isSelf, classToken, hasRighteousFury, hasBearForm, hasDefStance)
    if isSelf then
        return Combat.GetRole()
    end
    if IsSecret(classToken) then
        classToken = nil
    end
    if UnitGroupRolesAssigned then
        local ok, gr = pcall(UnitGroupRolesAssigned, unit)
        if ok and gr and not IsSecret(gr) then
            if gr == "TANK" then return "TANK"
            elseif gr == "HEALER" then return "HEAL" end
        end
    end
    if hasRighteousFury or hasBearForm or hasDefStance then
        return "TANK"
    end
    if classToken == "PRIEST" then
        return "HEAL"
    elseif classToken == "MAGE" or classToken == "WARLOCK" then
        return "CASTER"
    elseif classToken == "ROGUE" then
        return "MELEE"
    elseif classToken == "HUNTER" then
        return "HUNTER"
    elseif classToken == "WARRIOR" then
        local maxHP = SN(UnitHealthMax and UnitHealthMax(unit)) or 1
        local selfHP = SN(UnitHealthMax and UnitHealthMax("player")) or 1
        if Combat.GetRole() ~= "TANK" and maxHP >= (selfHP * 0.92) then
            return "TANK"
        end
        return "MELEE"
    elseif classToken == "DRUID" or classToken == "SHAMAN" or classToken == "PALADIN" then
        local pType = SN(UnitPowerType and UnitPowerType(unit)) or 0
        if pType == 1 then return "TANK"
        elseif pType == 3 then return "MELEE" end
        return (Combat.GetRole() == "HEAL") and "CASTER" or "HEAL"
    end
    return "MELEE"
end

local function ChooseBestBlessing(memberRole, classToken, isSelf, inGroup, otherPallyBlessings)
    if issecretvalue and issecretvalue(classToken) then
        classToken = nil
    end
    local ks = Combat.knownSpells
    local blocked = otherPallyBlessings or {}

    local function PickFirst(prefList)
        for _, bKey in ipairs(prefList) do
            if ks[bKey] and not blocked[bKey] then
                return bKey
            end
        end
        for _, bKey in ipairs(prefList) do
            if ks[bKey] then return bKey end
        end
        return nil
    end

    if isSelf then
        local myRole = Combat.GetRole()
        if myRole == "TANK" then
            return PickFirst({ "SANCTUARY", "WISDOM", "KINGS", "MIGHT", "LIGHT" })
        elseif myRole == "HEAL" then
            return PickFirst({ "WISDOM", "KINGS", "SALVATION", "LIGHT", "MIGHT" })
        else -- RET
            if inGroup then
                return PickFirst({ "SALVATION", "KINGS", "MIGHT", "WISDOM" })
            else
                return PickFirst({ "MIGHT", "KINGS", "WISDOM" })
            end
        end
    end

    -- ALDRIG Salvation på en Tank!
    if memberRole == "TANK" then
        if classToken == "PALADIN" or classToken == "DRUID" then
            return PickFirst({ "KINGS", "SANCTUARY", "MIGHT", "WISDOM", "LIGHT" })
        end
        return PickFirst({ "KINGS", "MIGHT", "SANCTUARY", "LIGHT" })
    elseif memberRole == "HEAL" then
        return PickFirst({ "WISDOM", "KINGS", "SALVATION", "LIGHT" })
    elseif memberRole == "CASTER" then
        return PickFirst({ "SALVATION", "WISDOM", "KINGS", "LIGHT" })
    elseif memberRole == "HUNTER" then
        return PickFirst({ "WISDOM", "MIGHT", "KINGS", "SALVATION" })
    else -- MELEE DPS
        return PickFirst({ "SALVATION", "MIGHT", "KINGS", "LIGHT" })
    end
end

function Combat.CycleMemberBlessingOverride(memberName, currentAssignedKey)
    if not memberName or memberName == "" or not ns.charDB then return end
    ns.charDB.blessingOverrides = ns.charDB.blessingOverrides or {}
    local avail = {}
    for _, k in ipairs(BLESSING_CYCLE_ORDER) do
        if Combat.knownSpells[k] then
            avail[#avail + 1] = k
        end
    end
    if #avail == 0 then return end

    local cur = ns.charDB.blessingOverrides[memberName] or currentAssignedKey
    local nextKey = avail[1]
    for i, k in ipairs(avail) do
        if k == cur then
            if i == #avail and ns.charDB.blessingOverrides[memberName] then
                -- Sista steget nollställer tillbaka till Auto!
                ns.charDB.blessingOverrides[memberName] = nil
                ns.Print(string.format("Blessing för |cffffffff%s|r återställd till |cff44dd66Auto|r.", memberName))
                Combat.EvaluateGroupAndState()
                Combat.SyncSecureButtons()
                Combat.UpdateHUD()
                return
            end
            nextKey = avail[(i % #avail) + 1]
            break
        end
    end

    ns.charDB.blessingOverrides[memberName] = nextKey
    local sp = Combat.knownSpells[nextKey]
    ns.Print(string.format("Blessing för |cffffffff%s|r låst till |cff%s%s|r (högerklicka för att byta / Auto).",
        memberName, (sp and sp.color) or "ffd166", (sp and sp.name) or nextKey))
    Combat.EvaluateGroupAndState()
    Combat.SyncSecureButtons()
    Combat.UpdateHUD()
end

-- ============================================================================
-- Full Group, Buff, Debuff & Tactical Combat State Analyzer
-- ============================================================================

function Combat.EvaluateGroupAndState()
    Combat._lastEvalAt = (GetTime and GetTime()) or 0
    if not next(Combat.knownSpells) then
        Combat.ScanKnownSpells()
    end

    local ks = Combat.knownSpells
    local now = (GetTime and GetTime()) or 0
    local myRole = Combat.GetRole()
    local canCleanseMagic = (ks.CLEANSE ~= nil)
    local canPurify = (ks.CLEANSE ~= nil or ks.PURIFY ~= nil)

    local units = { "player" }
    local numSub = (GetNumSubgroupMembers and GetNumSubgroupMembers()) or 0
    for i = 1, math.min(4, numSub) do
        local u = "party" .. i
        if UnitExists and UnitExists(u) then
            units[#units + 1] = u
        end
    end
    local inGroup = (#units > 1)
    local inCombat = (UnitAffectingCombat and UnitAffectingCombat("player")) or (InCombatLockdown and InCombatLockdown()) or false

    local selfHasAura = false
    local selfAuraName = nil
    local otherPallyAuras = {}
    local selfHasRF = false
    local selfHasSeal = false
    local selfSealName = nil
    local selfSealLeft = 0
    local playerBuffsSecret = false
    local partyHasOtherTank = false
    local healerLowManaPct = nil
    local healerLowManaName = nil
    local aggroVictim = nil
    local criticalLowMember = nil
    local dispelTarget = nil
    local snareTarget = nil
    local missingBlessingCount = 0

    local rows = {}
    local overrides = (ns.charDB and ns.charDB.blessingOverrides) or {}

    -- Bygg en gång per körning: lokaliserat blessing-namn -> key (istället för att loopa katalogen per buff!)
    local blessingByLocalName = {}
    for k, def in pairs(SPELL_CATALOG) do
        if BLESSING_NAME_TO_KEY[string.lower(def.en)] and ks[k] and ks[k].name then
            blessingByLocalName[string.lower(ks[k].name)] = k
        end
    end

    for _, unit in ipairs(units) do
        local isSelf = (unit == "player")
        local uName = unit
        if UnitName then
            local rawName = UnitName(unit)
            if rawName and not IsSecret(rawName) then uName = rawName end
        end
        local className, classToken = "Okänd", "WARRIOR"
        if UnitClass then
            local cn, ct = UnitClass(unit)
            if cn and not IsSecret(cn) then className = cn end
            if ct and not IsSecret(ct) then classToken = ct end
        end
        local isDead = (UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit)) and true or false
        local isConnected = (not UnitIsConnected) or UnitIsConnected(unit)
        local hpCur = SN(UnitHealth and UnitHealth(unit))
        local hpMax = SN(UnitHealthMax and UnitHealthMax(unit)) or 1
        -- hpCur == nil => värdet är hemligt i strid: anta 100% så vi aldrig ger falsk kris-varning
        local hpPct = (hpCur and hpMax > 0) and math.floor((hpCur / hpMax) * 100 + 0.5) or 100

        local pType = SN(UnitPowerType and UnitPowerType(unit)) or 0
        local manaPct = nil
        if pType == 0 and UnitPower and UnitPowerMax then
            local mCur = SN(UnitPower(unit, 0))
            local mMax = SN(UnitPowerMax(unit, 0)) or 0
            if mCur and mMax > 0 then
                manaPct = math.floor((mCur / mMax) * 100 + 0.5)
            end
        end

        -- Skanna alla buffs på denna medlem
        local myBlessingKey = nil
        local myBlessingLeft = 0
        local otherPallyBlessings = {}
        local unitHasRF = false
        local unitHasBear = false
        local unitHasDef = false

        for bi = 1, 40 do
            local bName, bDur, bExp, bSource, bSpellId, isSecretBuff = ReadBuff(unit, bi)
            if isSecretBuff then
                if isSelf then playerBuffsSecret = true end
                break
            end
            if not bName then break end
            -- Aura-data kan vara hemlig i strid -> hoppa över hela buff-skanningen för denna enhet
            if issecretvalue and (issecretvalue(bName) or issecretvalue(bExp) or issecretvalue(bDur) or issecretvalue(bSource) or issecretvalue(bSpellId)) then
                if isSelf then playerBuffsSecret = true end
                break
            end
            local low = string.lower(bName)

            local bKey = BLESSING_NAME_TO_KEY[low]
            if not bKey then
                bKey = blessingByLocalName[low]
            end

            if bKey then
                local rem = (bExp and bExp > now) and (bExp - now) or ((bDur and bDur == 0) and 999 or 0)
                if IsPlayerBuffSource(bSource) then
                    myBlessingKey = bKey
                    myBlessingLeft = rem
                else
                    -- När bSource är en annan spelare eller nil (t.ex. buff från en Paladin
                    -- utanför gruppen eller saknad API-källa): anta aldrig eget ägarskap.
                    otherPallyBlessings[bKey] = true
                end
            end

            if string.find(low, "righteous fury", 1, true) or (ks.RIGHTEOUS_FURY and low == string.lower(ks.RIGHTEOUS_FURY.name)) then
                unitHasRF = true
                if isSelf then selfHasRF = true end
            end
            if string.find(low, "bear form", 1, true) then unitHasBear = true end
            if string.find(low, "defensive stance", 1, true) then unitHasDef = true end

            if isSelf then
                local auraKey = (bSpellId and PALADIN_AURA_SPELL_TO_KEY[bSpellId]) or PALADIN_AURA_EN_TO_KEY[low]
                if not auraKey then
                    for _, ak in ipairs(PALADIN_AURA_KEYS) do
                        if ks[ak] and string.lower(ks[ak].name) == low then
                            auraKey = ak
                            break
                        end
                    end
                end
                if auraKey then
                    if IsPlayerBuffSource(bSource) then
                        selfHasAura = true
                        selfAuraName = bName
                    else
                        otherPallyAuras[auraKey] = true
                    end
                end
                if string.find(low, "^seal of ") or string.find(low, "sigill", 1, true) then
                    selfHasSeal = true
                    selfSealName = bName
                    selfSealLeft = (bExp and bExp > now) and (bExp - now) or 30
                end
            end
        end

        local mRole = InferMemberRole(unit, isSelf, classToken, unitHasRF, unitHasBear, unitHasDef)
        if not isSelf and mRole == "TANK" then
            partyHasOtherTank = true
        end
        if mRole == "HEAL" and not isDead and isConnected and manaPct and manaPct < 35 then
            if not healerLowManaPct or manaPct < healerLowManaPct then
                healerLowManaPct = manaPct
                healerLowManaName = uName
            end
        end

        -- Skanna debuffs (Dispel & Root/Snare)
        local dispellableType = nil
        local dispellableName = nil
        local isSnared = false
        if not isDead and isConnected then
            for di = 1, 40 do
                local dName, dType, _, isSecretDebuff = ReadDebuff(unit, di)
                if isSecretDebuff or not dName then break end
                if issecretvalue and (issecretvalue(dName) or issecretvalue(dType)) then break end
                if not dispellableType and dType then
                    if (dType == "Poison" or dType == "Disease") and canPurify then
                        dispellableType = dType
                        dispellableName = dName
                    elseif dType == "Magic" and canCleanseMagic then
                        dispellableType = "Magic"
                        dispellableName = dName
                    end
                end
                if not isSnared and ks.FREEDOM then
                    local dLow = string.lower(dName)
                    for _, kw in ipairs(SNARE_KEYWORDS) do
                        if string.find(dLow, kw, 1, true) then
                            isSnared = true
                            break
                        end
                    end
                end
            end
        end

        if dispellableType and not dispelTarget then
            dispelTarget = { unit = unit, name = uName, dtype = dispellableType, dname = dispellableName }
        end
        if isSnared and (mRole == "TANK" or mRole == "MELEE" or isSelf) and not snareTarget then
            snareTarget = { unit = unit, name = uName }
        end

        -- Aggro / Threat & kritiskt låg HP i strid
        local threatStatus = 0
        if inCombat and not isDead and UnitThreatSituation then
            local okT, ts = pcall(UnitThreatSituation, unit)
            if okT and SN(ts) then threatStatus = SN(ts) end
        end
        if inCombat and not isDead and (mRole == "HEAL" or mRole == "CASTER") and threatStatus >= 2 and not aggroVictim then
            aggroVictim = { unit = unit, name = uName, role = mRole }
        end
        if inCombat and not isDead and hpPct <= 22 and not criticalLowMember then
            criticalLowMember = { unit = unit, name = uName, hpPct = hpPct, role = mRole }
        end

        -- Välj bästa Blessing (eller manuell override om vi kan spellen!)
        local assignedKey = overrides[uName]
        if not assignedKey or not ks[assignedKey] then
            assignedKey = ChooseBestBlessing(mRole, classToken, isSelf, inGroup, otherPallyBlessings)
        end

        local hasAssigned = (assignedKey ~= nil) and (myBlessingKey == assignedKey) and (myBlessingLeft > 0)
        if not isDead and isConnected and assignedKey and (not hasAssigned or myBlessingLeft < 40) then
            missingBlessingCount = missingBlessingCount + 1
        end

        rows[#rows + 1] = {
            unit = unit,
            isSelf = isSelf,
            name = uName,
            className = className,
            classToken = classToken,
            role = mRole,
            isDead = isDead,
            isConnected = isConnected,
            hpPct = hpPct,
            manaPct = manaPct,
            assignedKey = assignedKey,
            assignedSpell = assignedKey and ks[assignedKey] or nil,
            isOverride = (overrides[uName] ~= nil and ks[overrides[uName]] ~= nil),
            activeBlessingKey = myBlessingKey,
            blessingLeft = hasAssigned and myBlessingLeft or 0,
            hasAssigned = hasAssigned,
            dispellableType = dispellableType,
            dispellableName = dispellableName,
            isSnared = isSnared,
            threatStatus = threatStatus,
        }
    end

    if playerBuffsSecret and Combat.selfState then
        selfHasAura = Combat.selfState.hasAura
        selfAuraName = Combat.selfState.auraName
        selfHasRF = Combat.selfState.hasRF
        selfHasSeal = Combat.selfState.hasSeal
        selfSealName = Combat.selfState.sealName
        selfSealLeft = Combat.selfState.sealLeft or 0
    end

    Combat.partyRows = rows
    Combat.selfState = {
        hasAura = selfHasAura,
        auraName = selfAuraName,
        hasRF = selfHasRF,
        hasSeal = selfHasSeal,
        sealName = selfSealName,
        sealLeft = selfSealLeft,
        inGroup = inGroup,
        inCombat = inCombat,
        missingBlessingCount = missingBlessingCount,
    }

    -- Prioriterad Taktisk Strids- & Grupp-Coach (högst allvarlighetsgrad vinner!)
    local alertTxt, alertCol = nil, "4cc9f0"

    -- 1. Interrupt-koll på nuvarande fiende-target!
    local interruptSpell = nil
    if inCombat and UnitExists and UnitExists("target") and UnitCanAttack and UnitCanAttack("player", "target") then
        local cName, notInterruptible = nil, false
        if UnitCastingInfo then
            local okC, nm, _, _, _, _, _, _, r8, r9 = pcall(UnitCastingInfo, "target")
            if okC and nm and not (issecretvalue and (issecretvalue(nm) or issecretvalue(r8) or issecretvalue(r9))) then
                cName = nm
                if type(r8) == "boolean" then
                    notInterruptible = r8
                elseif type(r9) == "boolean" then
                    notInterruptible = r9
                end
            end
        end
        if not cName and UnitChannelInfo then
            local okCh, nm, _, _, _, _, _, r7, r8 = pcall(UnitChannelInfo, "target")
            if okCh and nm and not (issecretvalue and (issecretvalue(nm) or issecretvalue(r7) or issecretvalue(r8))) then
                cName = nm
                if type(r7) == "boolean" then
                    notInterruptible = r7
                elseif type(r8) == "boolean" then
                    notInterruptible = r8
                end
            end
        end
        if cName and not notInterruptible then
            local hojCD = ks.HOJ and GetSpellCooldownLeft(ks.HOJ.spellID) or 999
            local grenCD, grenCnt = GetItemCooldownLeft(4390) -- Iron Grenade
            if hojCD <= 0 then
                interruptSpell = string.format("INTERRUPT '%s' -> Hammer of Justice NU!", cName)
            elseif grenCD <= 0 and grenCnt > 0 then
                interruptSpell = string.format("INTERRUPT '%s' -> Kasta Iron Grenade (%d st)!", cName, grenCnt)
            end
        end
    end

    if myRole == "TANK" and ks.RIGHTEOUS_FURY and not selfHasRF then
        alertTxt = "SAKNAR RIGHTEOUS FURY! Slå på direkt för +60% Holy-threat!"
        alertCol = "ff4444"
    elseif not selfHasAura and (ks.RETRIBUTION or ks.DEVOTION or ks.CONCENTRATION or ks.SANCTITY) then
        local auraPref = (myRole == "HEAL") and { "CONCENTRATION", "DEVOTION", "RETRIBUTION", "SHADOW_RES", "FIRE_RES", "FROST_RES" }
            or ((myRole == "TANK") and { "RETRIBUTION", "DEVOTION", "CONCENTRATION", "FIRE_RES", "SHADOW_RES", "FROST_RES" }
            or { "SANCTITY", "RETRIBUTION", "DEVOTION", "CONCENTRATION", "SHADOW_RES", "FIRE_RES", "FROST_RES" })
        local recA = nil
        for _, ak in ipairs(auraPref) do
            if ks[ak] and not otherPallyAuras[ak] then
                recA = ks[ak].name
                break
            end
        end
        if not recA then
            for _, ak in ipairs(auraPref) do
                if ks[ak] then recA = ks[ak].name; break end
            end
        end
        alertTxt = string.format("INGEN EGEN AURA AKTIV! Slå på %s!", recA or "Aura")
        alertCol = "ff5555"
    elseif criticalLowMember then
        local lohReady = ks.LAY_ON_HANDS and (GetSpellCooldownLeft(ks.LAY_ON_HANDS.spellID) <= 0)
        local bopReady = ks.BOP and (GetSpellCooldownLeft(ks.BOP.spellID) <= 0) and (criticalLowMember.role ~= "TANK")
        local tool = lohReady and "Lay on Hands" or (bopReady and "Ctrl+klick = BoP" or "Snabb Heal / Stun")
        alertTxt = string.format("KRIS: %s %d%% HP! -> %s!", criticalLowMember.name, criticalLowMember.hpPct, tool)
        alertCol = "ff4444"
    elseif aggroVictim then
        local bopReady = ks.BOP and (GetSpellCooldownLeft(ks.BOP.spellID) <= 0)
        alertTxt = bopReady
            and string.format("AGGRO PÅ %s! -> Ctrl+klicka raden för BoP!", aggroVictim.name)
            or string.format("AGGRO PÅ %s! -> Stuna med Hammer of Justice / Target Dummy!", aggroVictim.name)
        alertCol = "ff66aa"
    elseif interruptSpell then
        alertTxt = interruptSpell
        alertCol = "66ddff"
    elseif dispelTarget then
        alertTxt = string.format("DISPEL %s (%s) -> Shift+klicka raden!", dispelTarget.name, dispelTarget.dtype)
        alertCol = "55ff99"
    elseif snareTarget and ks.FREEDOM and GetSpellCooldownLeft(ks.FREEDOM.spellID) <= 0 then
        alertTxt = string.format("%s sitter fast! -> Alt+klicka för Freedom!", snareTarget.name)
        alertCol = "ffbb44"
    elseif inCombat and (myRole == "RET" or myRole == "TANK") and not selfHasSeal then
        local recS = (myRole == "TANK")
            and (ks.SOW and "Seal of Righteousness / Wisdom" or "Seal of Righteousness")
            or (ks.SOC and "Seal of Command" or "Seal of Righteousness")
        alertTxt = "INGEN SEAL AKTIV! Lägg på " .. recS .. "!"
        alertCol = "ffd166"
    elseif not inCombat and inGroup and healerLowManaPct then
        alertTxt = string.format("VÄNTA PULL! Healer (%s) har %d%% mana!", healerLowManaName or "Healer", healerLowManaPct)
        alertCol = "ffaa44"
    elseif not inCombat and missingBlessingCount > 0 then
        alertTxt = string.format("%d grupp-blessing saknas/går ut – klicka i listan nedan!", missingBlessingCount)
        alertCol = "ffd166"
    elseif inCombat and ks.EXORCISM and GetSpellCooldownLeft(ks.EXORCISM.spellID) <= 0 and UnitCreatureType then
        local okCT, cType = pcall(UnitCreatureType, "target")
        if okCT and cType and not IsSecret(cType) and (cType == "Undead" or cType == "Demon") then
            alertTxt = string.format("%s-mål -> Exorcism redo!", cType)
            alertCol = "ffee77"
        end
    else
        local auraShort = selfAuraName and string.gsub(selfAuraName, " Aura$", "") or "Aura OK"
        local sealShort = selfHasSeal and string.format(" | %s (%ds)", string.gsub(selfSealName or "Seal", "^Seal of ", "So"), math.floor(selfSealLeft + 0.5)) or ""
        alertTxt = string.format("Redo (%s)%s", auraShort, sealShort)
        alertCol = "44dd66"
    end

    Combat.activeAlert = { text = alertTxt, color = alertCol }
    return rows
end

-- ============================================================================
-- Taint-Free Floating Combat & Group Blessing Card
-- VIKTIGT: Eftersom kortet har SecureActionButtonTemplate-barn får Show/Hide/
-- SetHeight/StartMoving/SetAttribute ALDRIG anropas under InCombatLockdown()!
-- Under strid uppdaterar vi ENBART FontStrings, Textures och StatusBars (0 taint!).
-- ============================================================================

local UNIT_SLOTS = { "player", "party1", "party2", "party3", "party4" }

function Combat.SyncSecureButtons()
    local f = Combat.frame
    if not f or not f.unitBtns then return end
    if InCombatLockdown and InCombatLockdown() then
        Combat._pendingSecureSync = true
        return
    end
    Combat._pendingSecureSync = false

    local ks = Combat.knownSpells
    local dispelSpell = (ks.CLEANSE and ks.CLEANSE.name) or (ks.PURIFY and ks.PURIFY.name) or nil
    local bopSpell = ks.BOP and ks.BOP.name or nil
    local freeSpell = ks.FREEDOM and ks.FREEDOM.name or nil

    local rowByUnit = {}
    for _, r in ipairs(Combat.partyRows or {}) do
        rowByUnit[r.unit] = r
    end

    local visibleUnits = 0
    for i, uToken in ipairs(UNIT_SLOTS) do
        local btn = f.unitBtns[i]
        local r = rowByUnit[uToken]
        if btn then
            btn:SetAttribute("unit", uToken)
            local bSpellName = (r and r.assignedSpell and r.assignedSpell.name) or nil
            if bSpellName then
                btn:SetAttribute("type1", "spell")
                btn:SetAttribute("spell1", bSpellName)
            else
                btn:SetAttribute("type1", nil)
                btn:SetAttribute("spell1", nil)
            end

            if dispelSpell then
                btn:SetAttribute("shift-type1", "spell")
                btn:SetAttribute("shift-spell1", dispelSpell)
            else
                btn:SetAttribute("shift-type1", nil)
                btn:SetAttribute("shift-spell1", nil)
            end

            if bopSpell then
                btn:SetAttribute("ctrl-type1", "spell")
                btn:SetAttribute("ctrl-spell1", bopSpell)
            else
                btn:SetAttribute("ctrl-type1", nil)
                btn:SetAttribute("ctrl-spell1", nil)
            end

            if freeSpell then
                btn:SetAttribute("alt-type1", "spell")
                btn:SetAttribute("alt-spell1", freeSpell)
            else
                btn:SetAttribute("alt-type1", nil)
                btn:SetAttribute("alt-spell1", nil)
            end

            local shouldShow = (r ~= nil)
            if shouldShow then
                visibleUnits = visibleUnits + 1
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", 6, -68 - (visibleUnits - 1) * 19)
                btn:SetPoint("TOPRIGHT", -6, -68 - (visibleUnits - 1) * 19)
                btn:Show()
            else
                btn:Hide()
            end
        end
    end

    local targetH = 74 + math.max(1, visibleUnits) * 19
    f:SetHeight(targetH)
end

local function FormatShortTimer(sec)
    if not sec or sec <= 0 then return "SAKNAS" end
    if sec >= 60 then
        return string.format("%d:%02d", math.floor(sec / 60), math.floor(sec % 60))
    end
    return string.format("%ds", math.floor(sec + 0.5))
end

function Combat.BuildFrame()
    if Combat.frame then return Combat.frame end

    local f = CreateFrame("Frame", "ForeverQuestXPCombatHUD", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(286, 100)
    f:SetFrameStrata("LOW")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")

    local s = (ns.globalDB and ns.globalDB.settings) or {}
    f:SetPoint(s.combatPoint or "TOPLEFT", UIParent, s.combatPoint or "TOPLEFT", s.combatX or 22, s.combatY or -135)

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.06, 0.07, 0.10, 0.90)
        f:SetBackdropBorderColor(0.32, 0.40, 0.55, 0.92)
    end

    local function SaveCombatHUDPosition(frame)
        local point, _, _, x, y = frame:GetPoint()
        if ns.globalDB and ns.globalDB.settings then
            ns.globalDB.settings.combatPoint = point or "TOPLEFT"
            ns.globalDB.settings.combatX = math.floor((x or 0) + 0.5)
            ns.globalDB.settings.combatY = math.floor((y or 0) + 0.5)
        end
    end

    f:SetScript("OnDragStart", function(self)
        if InCombatLockdown and InCombatLockdown() then return end
        self._isMoving = true
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        if InCombatLockdown and InCombatLockdown() then
            Combat._pendingStopMoving = true
            return
        end
        if self._isMoving then
            self._isMoving = false
            self:StopMovingOrSizing()
            SaveCombatHUDPosition(self)
        end
    end)
    f._savePos = SaveCombatHUDPosition

    -- Header + Roll-knappar (RET | TANK | HEAL)
    local titleTxt = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleTxt:SetPoint("TOPLEFT", 7, -6)
    titleTxt:SetText("|cfff48cbaPally Coach|r")
    f.titleTxt = titleTxt

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(16, 16)
    closeBtn:SetPoint("TOPRIGHT", -3, -3)
    local closeLbl = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    closeLbl:SetPoint("CENTER")
    closeLbl:SetText("x")
    closeBtn:SetScript("OnEnter", function() closeLbl:SetText("|cffffffffx|r") end)
    closeBtn:SetScript("OnLeave", function() closeLbl:SetText("x") end)
    closeBtn:SetScript("OnClick", function()
        Combat.SetEnabled(false)
        ns.Print("Paladin Strids-HUD dold. Skriv |cffffffff/fqxp strid|r för att visa den igen (eller öppna Flik 9).")
    end)

    local guideBtn = CreateFrame("Button", nil, f)
    guideBtn:SetSize(18, 16)
    guideBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    local guideLbl = guideBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    guideLbl:SetPoint("CENTER")
    guideLbl:SetText("|cff4cc9f0?|r")
    guideBtn:SetScript("OnClick", function()
        if ns.UI and ns.UI.Toggle then ns.UI.Toggle(9) end
    end)
    guideBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cff4cc9f0Öppna Flik 9 (Strid & Instans-spelbok)|r")
        GameTooltip:Show()
    end)
    guideBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    f.roleBtns = {}
    local roleOrder = { "RET", "TANK", "HEAL" }
    for idx, rKey in ipairs(roleOrder) do
        local rm = ROLE_META[rKey]
        local rb = CreateFrame("Button", nil, f, BACKDROP_TEMPLATE)
        rb:SetSize(46, 15)
        rb:SetPoint("TOPLEFT", 76 + (idx - 1) * 49, -5)
        rb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        if rb.SetBackdrop then
            rb:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        end
        local lbl = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lbl:SetPoint("CENTER")
        lbl:SetText(rm.short)
        rb.label = lbl
        rb.roleKey = rKey

        rb:SetScript("OnClick", function(_, button)
            local isShift = IsShiftKeyDown and IsShiftKeyDown() or false
            if isShift or button == "RightButton" then
                Combat.SetRole(rKey, true)
                if Gear and Gear.SaveEquipmentSet then
                    Gear.SaveEquipmentSet(rKey)
                end
            else
                local setInfo = Gear and Gear.GetEquipmentSetSummary and Gear.GetEquipmentSetSummary(rKey) or nil
                if setInfo and setInfo.exists and not (InCombatLockdown and InCombatLockdown()) then
                    Gear.EquipEquipmentSet(rKey, true)
                else
                    Combat.SetRole(rKey, false)
                end
            end
        end)
        rb:SetScript("OnEnter", function(self)
            local setInfo = Gear and Gear.GetEquipmentSetSummary and Gear.GetEquipmentSetSummary(rKey) or nil
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(string.format("|cff%sRoll: %s|r", rm.color, rm.label))
            if setInfo and setInfo.exists then
                GameTooltip:AddLine(string.format("Sparat gear-set: |cffffffff%s|r (%d/%d på dig)",
                    setInfo.weaponSummary or "", setInfo.equippedMatch or 0, setInfo.count or 0), 0.4, 0.95, 0.5)
                GameTooltip:AddLine("Vänsterklick: Byt roll + ta på gear-set!", 0.85, 0.95, 1)
            else
                GameTooltip:AddLine("Inget sparat gear-set ännu för denna roll.", 0.75, 0.75, 0.75)
                GameTooltip:AddLine("Vänsterklick: Byt aktiv stridsroll", 0.85, 0.95, 1)
            end
            GameTooltip:AddLine("Shift+klick / Högerklick: Spara nuvarande gear som " .. rm.short .. "-set!", 1, 0.85, 0.35)
            GameTooltip:Show()
        end)
        rb:SetScript("OnLeave", function() GameTooltip:Hide() end)

        f.roleBtns[rKey] = rb
    end

    -- Taktisk live-larmrad
    local alertLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    alertLine:SetPoint("TOPLEFT", 7, -24)
    alertLine:SetPoint("TOPRIGHT", -7, -24)
    alertLine:SetJustifyH("LEFT")
    alertLine:SetWordWrap(false)
    f.alertLine = alertLine

    -- Swing-timer / 5-sekundersregel (FSR) mätare
    local timerBg = CreateFrame("Frame", nil, f, BACKDROP_TEMPLATE)
    timerBg:SetPoint("TOPLEFT", 7, -41)
    timerBg:SetPoint("TOPRIGHT", -7, -41)
    timerBg:SetHeight(11)
    if timerBg.SetBackdrop then
        timerBg:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        timerBg:SetBackdropColor(0.11, 0.13, 0.18, 1)
        timerBg:SetBackdropBorderColor(0.24, 0.30, 0.40, 1)
    end
    local timerFill = timerBg:CreateTexture(nil, "ARTWORK")
    timerFill:SetPoint("TOPLEFT", 1, -1)
    timerFill:SetPoint("BOTTOMLEFT", 1, 1)
    timerFill:SetWidth(1)
    timerFill:SetColorTexture(0.95, 0.55, 0.73, 0.90)
    local timerTxt = timerBg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    timerTxt:SetPoint("CENTER", 0, 0)
    f.timerBg = timerBg
    f.timerFill = timerFill
    f.timerTxt = timerTxt

    local subHeader = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    subHeader:SetPoint("TOPLEFT", 7, -54)
    subHeader:SetPoint("TOPRIGHT", -7, -54)
    subHeader:SetJustifyH("LEFT")
    subHeader:SetText("Grupp & 1-klicks Blessings (Shift=Dispel | Ctrl=BoP | Alt=Free)")
    f.subHeader = subHeader

    -- 5 Förskapade SecureActionButton-rader (player + party1..4)
    f.unitBtns = {}
    for i, uToken in ipairs(UNIT_SLOTS) do
        local sb = CreateFrame("Button", "ForeverQuestXPPallyBtn" .. i, f, "SecureActionButtonTemplate")
        sb:SetHeight(17)
        sb:SetPoint("TOPLEFT", 6, -68 - (i - 1) * 19)
        sb:SetPoint("TOPRIGHT", -6, -68 - (i - 1) * 19)
        sb:RegisterForClicks("LeftButtonUp", "LeftButtonDown", "RightButtonUp")

        local bg = sb:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.12, 0.15, 0.22, 0.85)
        sb.bg = bg

        local uText = sb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        uText:SetPoint("LEFT", 4, 0)
        uText:SetWidth(132)
        uText:SetJustifyH("LEFT")
        uText:SetWordWrap(false)
        sb.uText = uText

        local bText = sb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        bText:SetPoint("RIGHT", -4, 0)
        bText:SetWidth(132)
        bText:SetJustifyH("RIGHT")
        bText:SetWordWrap(false)
        sb.bText = bText

        -- PostClick för högerklick -> byt tilldelad Blessing ur strid (rör aldrig vänsterklicks secure cast!)
        sb:SetScript("PostClick", function(self, button, down)
            if button == "RightButton" and not down then
                if InCombatLockdown and InCombatLockdown() then
                    ns.Print("Kan inte ändra Blessing-tilldelning mitt i strid – vänta tills striden är klar.")
                    return
                end
                local r = self._rowData
                if r and r.name then
                    Combat.CycleMemberBlessingOverride(r.name, r.assignedKey)
                end
            end
        end)

        sb:SetScript("OnEnter", function(self)
            local r = self._rowData
            if not r then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(string.format("%s (%s – %s)", r.name or "", r.className or "", r.role or ""))
            if r.assignedSpell then
                local modeLbl = r.isOverride and "Manuellt låst" or "Auto"
                GameTooltip:AddDoubleLine("Tilldelad Blessing (" .. modeLbl .. "):", r.assignedSpell.name, 0.8, 0.8, 0.8, 1, 0.85, 0.35)
            end
            if r.dispellableType then
                GameTooltip:AddLine(string.format("|cff55ff99Debuff: %s (%s) -> Shift+vänsterklicka för Dispel!|r",
                    r.dispellableName or "", r.dispellableType), 0.35, 1, 0.6)
            end
            if r.isSnared then
                GameTooltip:AddLine("|cffffbb44Snarad/Rotad -> Alt+vänsterklicka för Blessing of Freedom!|r", 1, 0.75, 0.3)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff44dd66Vänsterklick:|r Kasta Blessing direkt (fungerar även i strid!)", 0.85, 0.95, 1)
            GameTooltip:AddLine("|cff55ff99Shift+klick:|r Purify / Cleanse   |cffff66aaCtrl+klick:|r BoP   |cffffbb44Alt+klick:|r Freedom", 0.85, 0.9, 0.95)
            GameTooltip:AddLine("|cffffd166Högerklick (ur strid):|r Byt Blessing för denna spelare", 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        sb:SetScript("OnLeave", function() GameTooltip:Hide() end)

        f.unitBtns[i] = sb
    end

    -- Snabb 20 FPS timer-uppdatering ENBART för swing/FSR-baren när fönstret syns
    local accum = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        accum = accum + (elapsed or 0)
        if accum < 0.1 then return end
        accum = 0
        pcall(Combat.UpdateTimerBar)
    end)

    Combat.frame = f
    return f
end

function Combat.UpdateTimerBar()
    local f = Combat.frame
    if not f or not f:IsShown() or not f.timerBg then return end

    local now = (GetTime and GetTime()) or 0
    local myRole = Combat.GetRole()
    local maxW = math.max(10, (f.timerBg:GetWidth() or 270) - 2)

    if myRole == "HEAL" then
        -- 5-sekundersregeln (FSR) för mana-regen!
        local sinceSpend = now - (Combat.fsr.lastManaSpendAt or 0)
        local mCur = SN(UnitPower and UnitPower("player", 0))
        local mMax = SN(UnitPowerMax and UnitPowerMax("player", 0)) or 1
        local mPct = (mCur and mMax > 0) and math.floor((mCur / mMax) * 100 + 0.5) or nil
        local mTxt = mPct and (mPct .. "%") or "?"
        if sinceSpend < 5.0 then
            local frac = math.max(0.02, math.min(1, sinceSpend / 5.0))
            f.timerFill:SetWidth(maxW * frac)
            f.timerFill:SetColorTexture(0.30, 0.72, 0.95, 0.90)
            f.timerTxt:SetText(string.format("5s-regel: %.1fs kvar  |  Mana: %s", 5.0 - sinceSpend, mTxt))
        else
            f.timerFill:SetWidth(maxW)
            f.timerFill:SetColorTexture(0.22, 0.82, 0.48, 0.85)
            f.timerTxt:SetText(string.format("|cff88ffaaFull Mana-regen aktiv!|r  |  Mana: %s", mTxt))
        end
    else
        -- Seal-timer & Vapenhastighet (100% Blizzard-säker utan COMBAT_LOG_EVENT_UNFILTERED)
        local liveSpd = SN(UnitAttackSpeed and select(1, UnitAttackSpeed("player")))
        if liveSpd and liveSpd > 0 then
            Combat.swing.speed = liveSpd
        end
        local mainSpeed = (Combat.swing.speed and Combat.swing.speed > 0) and Combat.swing.speed or 3.2
        local mCur = SN(UnitPower and UnitPower("player", 0))
        local mMax = SN(UnitPowerMax and UnitPowerMax("player", 0)) or 1
        local mTxt = (mCur and mMax > 0) and (math.floor((mCur / mMax) * 100 + 0.5) .. "%") or "?"
        local st = Combat.selfState
        if st and st.hasSeal and (st.sealLeft or 0) > 0 then
            local left = math.max(0, (st.sealLeft or 0) - math.max(0, now - (Combat._lastEvalAt or now)))
            local frac = math.max(0.02, math.min(1, left / 30.0))
            f.timerFill:SetWidth(maxW * frac)
            if left <= 5.0 then
                f.timerFill:SetColorTexture(0.95, 0.72, 0.25, 0.92)
            else
                f.timerFill:SetColorTexture(0.95, 0.55, 0.73, 0.88)
            end
            local shortSeal = string.gsub(st.sealName or "Seal", "^Seal of ", "So")
            f.timerTxt:SetText(string.format("%s: %ds  |  Vapen: %.2fs  |  Mana: %s", shortSeal, math.floor(left + 0.5), mainSpeed, mTxt))
        else
            f.timerFill:SetWidth(0.01)
            f.timerTxt:SetText(string.format("Vapen: %.2fs  |  Mana: %s", mainSpeed, mTxt))
        end
    end
end

function Combat.UpdateHUD()
    local f = Combat.frame
    if not f or not f:IsShown() then return end

    local curRole = Combat.GetRole()
    for rKey, rb in pairs(f.roleBtns or {}) do
        local rm = ROLE_META[rKey]
        if rKey == curRole then
            rb:SetBackdropColor(0.22, 0.36, 0.52, 1.0)
            rb:SetBackdropBorderColor(0.35, 0.82, 0.98, 1.0)
            rb.label:SetText("|cff" .. rm.color .. rm.short .. "|r")
        else
            rb:SetBackdropColor(0.11, 0.13, 0.18, 0.95)
            rb:SetBackdropBorderColor(0.25, 0.30, 0.40, 0.90)
            rb.label:SetText("|cff999999" .. rm.short .. "|r")
        end
    end

    local al = Combat.activeAlert or { text = "Redo", color = "44dd66" }
    f.alertLine:SetText(string.format("|cff%s%s|r", al.color or "44dd66", al.text or ""))

    local rowByUnit = {}
    for _, r in ipairs(Combat.partyRows or {}) do
        rowByUnit[r.unit] = r
    end

    for i, uToken in ipairs(UNIT_SLOTS) do
        local sb = f.unitBtns[i]
        local r = rowByUnit[uToken]
        if sb then
            sb._rowData = r
            if r then
                local cHex = "ffffff"
                if RAID_CLASS_COLORS and RAID_CLASS_COLORS[r.classToken] then
                    local cc = RAID_CLASS_COLORS[r.classToken]
                    cHex = string.format("%02x%02x%02x", math.floor((cc.r or 1) * 255), math.floor((cc.g or 1) * 255), math.floor((cc.b or 1) * 255))
                end
                local roleTag = (r.role == "TANK" and "|cff4cc9f0[T]|r ")
                    or (r.role == "HEAL" and "|cff44dd66[H]|r ")
                    or ""
                local hpWarn = (not r.isDead and r.hpPct <= 35) and string.format(" |cffff4444%d%%|r", r.hpPct) or ""
                sb.uText:SetText(string.format("%s|cff%s%s|r%s", roleTag, cHex, r.name or uToken, hpWarn))

                -- Prioritera bakgrundsfärg & högertext efter akut status!
                if r.isDead then
                    sb.bg:SetColorTexture(0.18, 0.10, 0.10, 0.70)
                    sb.bText:SetText("|cff888888DÖD|r")
                elseif not r.isConnected then
                    sb.bg:SetColorTexture(0.14, 0.14, 0.14, 0.70)
                    sb.bText:SetText("|cff888888OFFLINE|r")
                elseif r.threatStatus >= 2 and (r.role == "HEAL" or r.role == "CASTER") then
                    sb.bg:SetColorTexture(0.45, 0.12, 0.30, 0.92)
                    sb.bText:SetText("|cffff77ccAGGRO! (Ctrl=BoP)|r")
                elseif r.dispellableType then
                    sb.bg:SetColorTexture(0.12, 0.38, 0.24, 0.92)
                    sb.bText:SetText(string.format("|cff66ffaa[%s! Shift]|r", string.upper(string.sub(r.dispellableType, 1, 4))))
                elseif r.isSnared then
                    sb.bg:SetColorTexture(0.38, 0.26, 0.08, 0.92)
                    sb.bText:SetText("|cffffcc55[FAST! Alt=Free]|r")
                elseif r.assignedSpell then
                    local sp = r.assignedSpell
                    if r.hasAssigned and r.blessingLeft >= 45 then
                        sb.bg:SetColorTexture(0.11, 0.18, 0.16, 0.85)
                        sb.bText:SetText(string.format("|cff%s%s|r |cff44dd66%s|r", sp.color, sp.short, FormatShortTimer(r.blessingLeft)))
                    elseif r.hasAssigned then
                        sb.bg:SetColorTexture(0.30, 0.24, 0.08, 0.90)
                        sb.bText:SetText(string.format("|cff%s%s|r |cffffd166%s!|r", sp.color, sp.short, FormatShortTimer(r.blessingLeft)))
                    else
                        sb.bg:SetColorTexture(0.32, 0.12, 0.12, 0.90)
                        sb.bText:SetText(string.format("|cffff6666Klicka: %s!|r", sp.short))
                    end
                else
                    sb.bg:SetColorTexture(0.12, 0.15, 0.20, 0.80)
                    sb.bText:SetText("|cff888888-|r")
                end
            else
                sb.uText:SetText("|cff666666-|r")
                sb.bText:SetText("")
                sb.bg:SetColorTexture(0.08, 0.09, 0.12, 0.40)
            end
        end
    end

    Combat.UpdateTimerBar()
end

-- ============================================================================
-- Mana 5-Second-Rule (FSR) & Lifecycle Hooks
-- ============================================================================

function Combat.OnSpellCastSucceeded(unit, _, spellID)
    if (issecretvalue and issecretvalue(unit)) or unit ~= "player" then return end
    local now = (GetTime and GetTime()) or 0
    Combat.fsr.lastCastAt = now
    -- I strid kan UnitPower vara secret -> för Healer-roll startar vi 5s-timern direkt på lyckad spellcast
    local curMana = SN(UnitPower and UnitPower("player", 0))
    if (now - (Combat.fsr.pendingManaDropAt or 0)) <= 0.35 or (not curMana and Combat.GetRole() == "HEAL") then
        Combat.fsr.lastManaSpendAt = now
        Combat.fsr.pendingManaDropAt = 0
    end
end

function Combat.OnUnitPowerUpdate(unit, powerType)
    if (issecretvalue and issecretvalue(unit)) or unit ~= "player" then return end
    if powerType and ((issecretvalue and issecretvalue(powerType)) or powerType ~= "MANA") then return end
    local curMana = SN(UnitPower and UnitPower("player", 0))
    if not curMana then return end -- hemligt värde i strid
    local now = (GetTime and GetTime()) or 0
    if Combat.fsr.lastManaVal and curMana < (Combat.fsr.lastManaVal - 2) then
        if (now - (Combat.fsr.lastCastAt or 0)) <= 0.35 then
            Combat.fsr.lastManaSpendAt = now
            Combat.fsr.pendingManaDropAt = 0
        else
            Combat.fsr.pendingManaDropAt = now
        end
    end
    Combat.fsr.lastManaVal = curMana
end

function Combat.OnRegenDisabled()
    local f = Combat.frame
    if f and f._isMoving then
        if not (InCombatLockdown and InCombatLockdown()) then
            f._isMoving = false
            f:StopMovingOrSizing()
            if f._savePos then f._savePos(f) end
        else
            Combat._pendingStopMoving = true
        end
    end
end

function Combat.OnRegenEnabled()
    local f = Combat.frame
    if (Combat._pendingStopMoving or (f and f._isMoving)) and f then
        Combat._pendingStopMoving = false
        f._isMoving = false
        f:StopMovingOrSizing()
        if f._savePos then f._savePos(f) end
    end
    if Combat._pendingShowState ~= nil then
        local want = Combat._pendingShowState
        Combat._pendingShowState = nil
        Combat.SetEnabled(want)
        return
    end
    Combat.EvaluateGroupAndState()
    Combat.SyncSecureButtons()
    Combat.UpdateHUD()
end

function Combat.SetEnabled(enabled)
    if ns.globalDB and ns.globalDB.settings then
        ns.globalDB.settings.combatHudEnabled = enabled and true or false
    end
    if InCombatLockdown and InCombatLockdown() then
        Combat._pendingShowState = enabled and true or false
        ns.Print("Ändrar visning av Strids-HUD så fort striden är slut.")
        return
    end
    local f = Combat.BuildFrame()
    if enabled then
        Combat.ScanKnownSpells()
        Combat.EvaluateGroupAndState()
        f:Show()
        Combat.SyncSecureButtons()
        Combat.UpdateHUD()
        if not Combat.ticker and C_Timer and C_Timer.NewTicker then
            Combat.ticker = C_Timer.NewTicker(1.0, function()
                if Combat.frame and Combat.frame:IsShown() then
                    pcall(Combat.EvaluateGroupAndState)
                    if not (InCombatLockdown and InCombatLockdown()) and Combat._pendingSecureSync then
                        Combat.SyncSecureButtons()
                    end
                    pcall(Combat.UpdateHUD)
                end
            end)
        end
    else
        f:Hide()
    end
end

function Combat.Toggle()
    local isOn = Combat.frame and Combat.frame:IsShown()
    Combat.SetEnabled(not isOn)
end

function Combat.Init()
    Combat.ScanKnownSpells()
    local enabled = Combat.IsPaladin()
    if ns.globalDB and ns.globalDB.settings and ns.globalDB.settings.combatHudEnabled == false then
        enabled = false
    end
    if enabled then
        Combat.SetEnabled(true)
    else
        Combat.EvaluateGroupAndState()
    end
end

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
    local myRole, roleMeta = Combat.GetRole()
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
