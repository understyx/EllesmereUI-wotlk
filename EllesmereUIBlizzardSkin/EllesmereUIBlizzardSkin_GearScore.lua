-------------------------------------------------------------------------------
--  EllesmereUIBlizzardSkin_GearScore.lua
--  GearScore for the character and inspect sheets.
--
--  A port of the GearScoreLite 3x04 algorithm (Mirrikat45), the version most
--  3.3.5 players run, so the numbers shown here match what other people see in
--  their tooltips: same slot weights, quality formulas, hunter and Titan's
--  Grip weapon scaling, and the unenchanted-item penalty. Colours do NOT use
--  GearScoreLite's tiers: item level and GearScore share one gradient (white
--  at ilvl 187 through green, blue, purple at 270 to orange at 280+).
--
--  API:
--    EllesmereUI.GearScore.GetUnitScore(unit) -> score, complete
--      score    integer GearScore (0 when nothing scores)
--      complete false when an equipped item is not in the client cache yet;
--               the score is then partial and the caller should retry
--    EllesmereUI.GearScore.GetColor(score) -> r, g, b
--    EllesmereUI.GearScore.GetItemLevelColor(avgIlvl) -> r, g, b
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end

local floor = math.floor
local GetInventoryItemLink = GetInventoryItemLink
local GetItemInfo = GetItemInfo

-- Per equip location: slot weight and whether the slot can take an enchant.
local ITEM_TYPES = {
    INVTYPE_RELIC          = { mod = 0.3164, enchantable = false },
    INVTYPE_TRINKET        = { mod = 0.5625, enchantable = false },
    INVTYPE_2HWEAPON       = { mod = 2.0000, enchantable = true  },
    INVTYPE_WEAPONMAINHAND = { mod = 1.0000, enchantable = true  },
    INVTYPE_WEAPONOFFHAND  = { mod = 1.0000, enchantable = true  },
    INVTYPE_RANGED         = { mod = 0.3164, enchantable = true  },
    INVTYPE_THROWN         = { mod = 0.3164, enchantable = false },
    INVTYPE_RANGEDRIGHT    = { mod = 0.3164, enchantable = false },
    INVTYPE_SHIELD         = { mod = 1.0000, enchantable = true  },
    INVTYPE_WEAPON         = { mod = 1.0000, enchantable = true  },
    INVTYPE_HOLDABLE       = { mod = 1.0000, enchantable = false },
    INVTYPE_HEAD           = { mod = 1.0000, enchantable = true  },
    INVTYPE_NECK           = { mod = 0.5625, enchantable = false },
    INVTYPE_SHOULDER       = { mod = 0.7500, enchantable = true  },
    INVTYPE_CHEST          = { mod = 1.0000, enchantable = true  },
    INVTYPE_ROBE           = { mod = 1.0000, enchantable = true  },
    INVTYPE_WAIST          = { mod = 0.7500, enchantable = false },
    INVTYPE_LEGS           = { mod = 1.0000, enchantable = true  },
    INVTYPE_FEET           = { mod = 0.7500, enchantable = true  },
    INVTYPE_WRIST          = { mod = 0.5625, enchantable = true  },
    INVTYPE_HAND           = { mod = 0.7500, enchantable = true  },
    INVTYPE_FINGER         = { mod = 0.5625, enchantable = false },
    INVTYPE_CLOAK          = { mod = 0.5625, enchantable = true  },
    INVTYPE_BODY           = { mod = 0,      enchantable = false },
}

-- Item level -> score curves per (normalised) quality: A above ilvl 120, B below.
local FORMULA_A = {
    [4] = { a = 91.4500, b = 0.6500 },
    [3] = { a = 81.3750, b = 0.8125 },
    [2] = { a = 73.0000, b = 1.0000 },
}
local FORMULA_B = {
    [4] = { a = 26.0000, b = 1.2000 },
    [3] = { a = 0.7500,  b = 1.8000 },
    [2] = { a = 8.0000,  b = 2.0000 },
}

local SCALE = 1.8618
local HUNTER_MELEE = 0.3164
local HUNTER_RANGED = 5.3224

-- Score of one item link, or nil when its info is not cached. Items GearScore
-- does not know score -1, exactly as GearScoreLite does.
local function GetItemScore(link)
    local _, _, rarity, ilvl, _, _, _, _, equipLoc = GetItemInfo(link)
    if not rarity or not ilvl then return nil end

    local qualityScale = 1
    if rarity == 5 then
        qualityScale = 1.3; rarity = 4
    elseif rarity == 1 or rarity == 0 then
        qualityScale = 0.005; rarity = 2
    elseif rarity == 7 then
        rarity = 3; ilvl = 187.05 -- heirlooms score as a fixed blue
    end

    local itemType = ITEM_TYPES[equipLoc]
    if not itemType or rarity < 2 or rarity > 4 then return -1 end

    local curve = (ilvl > 120 and FORMULA_A or FORMULA_B)[rarity]
    local score = floor(((ilvl - curve.a) / curve.b) * itemType.mod * SCALE * qualityScale)
    if score < 0 then score = 0 end

    -- Unenchanted enchantable items lose 2% per unit of slot weight.
    if itemType.enchantable then
        local enchant = link:match("item:%-?%d+:(%-?%d+)")
        if enchant == "0" then
            local percent = floor(-2 * itemType.mod * 100) / 100
            score = floor(score * (1 + percent / 100))
        end
    end
    return score
end

local function GetUnitScore(unit)
    if not unit or not UnitIsPlayer(unit) then return 0, true end

    local _, classToken = UnitClass(unit)
    local isHunter = classToken == "HUNTER"
    local complete = true
    local total = 0

    -- Two two-handers (Titan's Grip) score at half each.
    local titanGrip = 1
    local mainLink = GetInventoryItemLink(unit, 16)
    local offLink = GetInventoryItemLink(unit, 17)
    if mainLink and offLink then
        local equipLoc = select(9, GetItemInfo(mainLink))
        if equipLoc == "INVTYPE_2HWEAPON" then titanGrip = 0.5 end
    end
    if offLink then
        local equipLoc = select(9, GetItemInfo(offLink))
        if equipLoc == "INVTYPE_2HWEAPON" then titanGrip = 0.5 end
    end

    -- Slots 1-18 without the shirt (4); the tabard (19) never counts.
    for slot = 1, 18 do
        if slot ~= 4 then
            local link = GetInventoryItemLink(unit, slot)
            if link then
                local score = GetItemScore(link)
                if score then
                    if isHunter and (slot == 16 or slot == 17) then score = score * HUNTER_MELEE end
                    if isHunter and slot == 18 then score = score * HUNTER_RANGED end
                    if slot == 16 or slot == 17 then score = score * titanGrip end
                    total = total + score
                else
                    complete = false
                end
            end
        end
    end

    if total < 0 then total = 0 end
    return floor(total), complete
end

-- Shared colour gradient for item level and GearScore, keyed on average item
-- level: white at 187 (entry heroics), green at 200 (Naxxramas), blue around
-- Trial of the Crusader, purple at 270 and orange at 280. 280 is the practical
-- ceiling: Fury warrior BiS with 284 neck/wrist/feet/ring/trinket/weapons
-- (Ruby Sanctum heroic, Shadowmourne, heroic Lich King) and 277 elsewhere
-- averages 280.3 (8x284 + 9x277) and scores ~6780 GS.
local ILVL_STOPS = {
    { 187, 0.85, 0.85, 0.85 },
    { 200, 0.12, 1.00, 0.00 },
    { 232, 0.00, 0.55, 1.00 },
    { 270, 0.64, 0.21, 0.93 },
    { 280, 1.00, 0.50, 0.00 },
}

local function Gradient(ilvl)
    local first, last = ILVL_STOPS[1], ILVL_STOPS[#ILVL_STOPS]
    if not ilvl or ilvl <= first[1] then return first[2], first[3], first[4] end
    if ilvl >= last[1] then return last[2], last[3], last[4] end
    for i = 2, #ILVL_STOPS do
        local hi = ILVL_STOPS[i]
        if ilvl <= hi[1] then
            local lo = ILVL_STOPS[i - 1]
            local t = (ilvl - lo[1]) / (hi[1] - lo[1])
            return lo[2] + (hi[2] - lo[2]) * t,
                   lo[3] + (hi[3] - lo[3]) * t,
                   lo[4] + (hi[4] - lo[4]) * t
        end
    end
    return last[2], last[3], last[4]
end

-- GearScore of a full, enchanted epic set (slot weights sum to ~12.254 with a
-- two-hander) is linear in item level above 120, so invert that to put a score
-- on the same gradient: 187 ~ 3350, 200 ~ 3810, 270 ~ 6270, 280 ~ 6620.
local FULL_SET_PER_ILVL = SCALE * 12.2539 / FORMULA_A[4].b

local function GetItemLevelColor(ilvl)
    return Gradient(ilvl)
end

local function GetColor(score)
    if not score or score <= 0 then return Gradient(nil) end
    return Gradient(FORMULA_A[4].a + score / FULL_SET_PER_ILVL)
end

EllesmereUI.GearScore = {
    GetUnitScore = GetUnitScore,
    GetItemScore = GetItemScore,
    GetColor     = GetColor,
    GetItemLevelColor = GetItemLevelColor,
}
