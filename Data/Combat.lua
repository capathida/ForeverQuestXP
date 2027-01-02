local _, ns = ...

ns.Data = ns.Data or {}
local CombatData = {}
ns.Data.Combat = CombatData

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

CombatData.SPELL_CATALOG = SPELL_CATALOG
CombatData.BLESSING_CYCLE_ORDER = BLESSING_CYCLE_ORDER
CombatData.PALADIN_AURA_KEYS = PALADIN_AURA_KEYS
CombatData.PALADIN_AURA_SPELL_TO_KEY = PALADIN_AURA_SPELL_TO_KEY
CombatData.PALADIN_AURA_EN_TO_KEY = PALADIN_AURA_EN_TO_KEY
CombatData.BLESSING_NAME_TO_KEY = BLESSING_NAME_TO_KEY
CombatData.SNARE_KEYWORDS = SNARE_KEYWORDS
CombatData.ROLE_META = ROLE_META
CombatData.PALADIN_EVEN_MILESTONES = PALADIN_EVEN_MILESTONES
CombatData.DUNGEON_TACTICS = DUNGEON_TACTICS
