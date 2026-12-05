--------------------------------------------------------------------------------
--  EllesmereUI_Kick.lua
--  Shared interrupt spell lookup and cast-bar tint helpers for nameplates
--  and unit frames.
--------------------------------------------------------------------------------

local kickSpellsByClass = {
    DEATHKNIGHT = { 47528 },
    WARRIOR = { 6552 },
    WARLOCK = { 19647, 89766, 119910, 1276467, 132409 },
    SHAMAN = { 57994 },
    ROGUE = { 1766 },
    PRIEST = { 15487 },
    PALADIN = { 31935, 96231 },
    MAGE = { 2139 },
    HUNTER = { 187707, 147362 },
    DRUID = { 38675, 78675, 106839 },
}

local activeKickSpell

local function RefreshKickAbility()
    local playerClass = UnitClassBase("player")
    local classKicks = kickSpellsByClass[playerClass]
    activeKickSpell = nil
    if not classKicks then return end
    for i = 1, #classKicks do
        local spellId = classKicks[i]
        if C_SpellBook and C_SpellBook.IsSpellKnownOrInSpellBook then
            local known = C_SpellBook.IsSpellKnownOrInSpellBook(spellId)
            local petKnown = Enum and Enum.SpellBookSpellBank
                and C_SpellBook.IsSpellKnownOrInSpellBook(spellId, Enum.SpellBookSpellBank.Pet)
            if known or petKnown then
                activeKickSpell = spellId
            end
        elseif IsSpellKnown and IsSpellKnown(spellId) then
            activeKickSpell = spellId
        end
    end
end

local function ComputeCastBarTint(_, baseTint)
    return baseTint.r, baseTint.g, baseTint.b
end

EllesmereUI = EllesmereUI or {}
EllesmereUI.GetActiveKickSpell = function()
    return activeKickSpell
end
EllesmereUI.RefreshKickAbility = RefreshKickAbility
EllesmereUI.ComputeCastBarTint = ComputeCastBarTint

-- Wrath's SecureUnitButtonTemplate handles action type "menu" by calling the
-- frame's `menu(frame, unit)` function. Retail replaced that path with the
-- built-in "togglemenu" action. oUF supplies its own callback for frames it
-- spawns, but EUI's custom raid/party buttons also need one.
local legacyMenuDropdown
local function InitializeLegacyUnitMenu(dropdown)
    local unit = dropdown.unit
    if not unit then return end

    local unitType = string.match(unit, "^([a-z]+)[0-9]+$") or unit
    local menu
    if unitType == "party" then
        menu = "PARTY"
    elseif unitType == "boss" then
        menu = "BOSS"
    elseif unitType == "focus" then
        menu = "FOCUS"
    elseif unitType == "arena" or unitType == "arenapet" then
        menu = "ARENAENEMY"
    elseif UnitIsUnit(unit, "player") then
        menu = "SELF"
    elseif UnitIsUnit(unit, "vehicle") then
        menu = "VEHICLE"
    elseif UnitIsUnit(unit, "pet") then
        menu = "PET"
    elseif UnitIsPlayer(unit) then
        if UnitInRaid(unit) then
            menu = "RAID_PLAYER"
        elseif UnitInParty(unit) then
            menu = "PARTY"
        else
            menu = "PLAYER"
        end
    elseif UnitIsUnit(unit, "target") then
        menu = "TARGET"
    end

    if menu then UnitPopup_ShowMenu(dropdown, menu, unit) end
end

local function ToggleLegacyUnitMenu(frame, unit)
    unit = unit or frame.unit or frame:GetAttribute("unit")
    if not unit then return end

    if not legacyMenuDropdown then
        legacyMenuDropdown = EllesmereUI.SafeCreateFrame(
            "Frame", "EllesmereUIUnitMenuDropdown", nil, "UIDropDownMenuTemplate")
        legacyMenuDropdown:SetID(1)
        table.insert(UnitPopupFrames, legacyMenuDropdown:GetName())
        UIDropDownMenu_Initialize(legacyMenuDropdown, InitializeLegacyUnitMenu, "MENU")
    end

    if legacyMenuDropdown.openedFor and legacyMenuDropdown.openedFor ~= frame then
        CloseDropDownMenus()
    end
    legacyMenuDropdown.unit = string.lower(unit)
    legacyMenuDropdown.openedFor = frame
    ToggleDropDownMenu(1, nil, legacyMenuDropdown, "cursor")
end

function EllesmereUI.AttachLegacyUnitMenu(frame)
    if not frame then return end
    if not frame.menu then frame.menu = ToggleLegacyUnitMenu end
    return "menu"
end
-- Give a unit button the native Wrath right-click context menu.
function EllesmereUI.AttachSecureUnitMenu(frame)
    if not frame then return end
    -- Wrath's canonical SecureUnitButton setup uses the "menu" action and
    -- invokes frame.menu(frame, unit). Keep the wildcard too so modifier
    -- fallbacks retain the native context menu.
    EllesmereUI.AttachLegacyUnitMenu(frame)
    frame:SetAttribute("type2", "menu")
    frame:SetAttribute("*type2", "menu")
    frame:SetAttribute("*clickbutton2", nil)
    frame:SetAttribute("*macrotext2", nil)
end

local kickFrame = EllesmereUI.SafeCreateFrame("Frame")
kickFrame:RegisterEvent("PLAYER_LOGIN")
kickFrame:RegisterEvent("SPELLS_CHANGED")
kickFrame:SetScript("OnEvent", function()
    RefreshKickAbility()
end)

if UnitGUID("player") then
    RefreshKickAbility()
end
