local _, ns = ...

-- ===========================================================================
--  EllesmereUI CDM -- Proc Aura glow (3.3.5)
-- ===========================================================================
-- The 3.3.5 client has no spell activation overlay, so Blizzard never tells
-- us a spell "procced". The per-spell "Proc Aura" setting (procAuraIDs, a
-- comma-separated list of buff spell IDs) names the buffs that mean "this
-- spell is lit": while any of them is on the player, the icon shows its Proc
-- Glow (style / colour from the same per-spell settings as every proc glow).
--
-- Works for built-in and custom-injected icons alike: both resolve per-spell
-- settings through ns.ResolveSpellSettings.
--
-- ZERO-COST: re-armed on every CDM full rebuild and on settings changes. With
-- no Proc Aura configured nothing is tracked, UNIT_AURA stays unregistered and
-- the restyle hook returns on one boolean read.
-- ===========================================================================

local GetPlayerAuraBySpellID = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
local pairs, ipairs, next, type, wipe, tonumber = pairs, ipairs, next, type, wipe, tonumber

local _tracked = setmetatable({}, { __mode = "k" })  -- icon -> { auraID, ... }
local _parsed  = {}                                  -- procAuraIDs string -> list
local _any     = false                               -- any Proc Aura configured
local _events

-- "59578, 53489" -> { 59578, 53489 } (cached per distinct string).
local function ParseIDs(str)
    if type(str) ~= "string" or str == "" then return nil end
    local list = _parsed[str]
    if list == nil then
        list = {}
        for num in str:gmatch("%d+") do
            local id = tonumber(num)
            if id and id > 0 then list[#list + 1] = id end
        end
        if #list == 0 then list = false end
        _parsed[str] = list
    end
    return list or nil
end
ns.CdmParseProcAuraIDs = ParseIDs

local function IconAuraIDs(icon)
    local fc = ns._ecmeFC and ns._ecmeFC[icon]
    local sid, bk = fc and fc.spellID, fc and fc.barKey
    if not sid or not bk or not ns.ResolveSpellSettings then return nil end
    local sd = ns.GetBarSpellData and ns.GetBarSpellData(bk)
    local ss = ns.ResolveSpellSettings(icon, sid, sd, bk)
    return ss and ParseIDs(ss.procAuraIDs)
end

local function AnyAuraActive(ids)
    for i = 1, #ids do
        if GetPlayerAuraBySpellID(ids[i]) then return true end
    end
    return false
end

-- Drive one icon's glow to match its auras. Only stops a glow this engine
-- started, so the Drain Soul execute glow is left alone.
local function Evaluate(icon, ids)
    local fd = ns._hookFrameData and ns._hookFrameData[icon]
    if not fd then return end
    local on = ids ~= nil and AnyAuraActive(ids)
    if on then
        if not fd.procGlowActive and ns.ShowProcGlow then ns.ShowProcGlow(icon) end
        fd._procAuraGlow = true
    elseif fd._procAuraGlow then
        fd._procAuraGlow = nil
        if fd.procGlowActive and ns.StopProcGlow then ns.StopProcGlow(icon) end
    end
end

local function EvaluateAll()
    for icon, ids in pairs(_tracked) do Evaluate(icon, ids) end
end

local function UpdateListener()
    if next(_tracked) then
        if not _events then
            _events = EllesmereUI.SafeCreateFrame("Frame")
            _events:SetScript("OnEvent", EvaluateAll)
        end
        _events:RegisterUnitEvent("UNIT_AURA", "player")
    elseif _events then
        _events:UnregisterEvent("UNIT_AURA")
    end
end

function ns.CdmProcAura_Rearm()
    -- Drop glows from the outgoing set (setting cleared / icon gone).
    for icon in pairs(_tracked) do Evaluate(icon, nil) end
    wipe(_tracked)
    _any = false
    if GetPlayerAuraBySpellID and ns.cdmBarIcons then
        for bk, icons in pairs(ns.cdmBarIcons) do
            if bk ~= "buffs" then
                for _, icon in ipairs(icons) do
                    local ids = IconAuraIDs(icon)
                    if ids then _tracked[icon] = ids; _any = true end
                end
            end
        end
    end
    UpdateListener()
    EvaluateAll()
end

-- Called per icon from the appearance refresh: picks up icons created or
-- re-keyed by a reanchor between full rebuilds.
function ns.CdmProcAura_OnIconRestyled(icon)
    if not _any then return end
    local ids = IconAuraIDs(icon)
    if ids then
        _tracked[icon] = ids
        Evaluate(icon, ids)
    elseif _tracked[icon] then
        _tracked[icon] = nil
        Evaluate(icon, nil)
    end
    UpdateListener()
end

-- Re-arm on every CDM full rebuild, and once more after login when the
-- preset frames may not exist yet at the first rebuild.
local _origFullCDMRebuild = ns.FullCDMRebuild
ns.FullCDMRebuild = function(reason)
    if _origFullCDMRebuild then _origFullCDMRebuild(reason) end
    ns.CdmProcAura_Rearm()
end
if C_Timer then
    local f = EllesmereUI.SafeCreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function()
        C_Timer.After(3, ns.CdmProcAura_Rearm)
    end)
end
