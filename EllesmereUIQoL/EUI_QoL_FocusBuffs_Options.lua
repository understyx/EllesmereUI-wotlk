-------------------------------------------------------------------------------
--  EUI_QoL_FocusBuffs_Options.lua
--  Options section for the Focus Buffs (Power Infusion / Hysteria) helper.
--  Rendered below Paladin Auras on the Group Auras page.
-------------------------------------------------------------------------------

local function P()
    local fn = _G._EUI_FocusBuffs_DB
    local db = fn and fn()
    return db and db.profile and db.profile.focusBuffs
end

local function Cfg(key, fallback)
    local p = P()
    if not p or p[key] == nil then return fallback end
    return p[key]
end

local function Set(key, value)
    local p = P()
    if p then p[key] = value end
end

local function Refresh()
    if _G._EUI_FocusBuffs_Apply then _G._EUI_FocusBuffs_Apply() end
end

local function SetGrowth(value)
    if _G._EUI_FocusBuffs_SetGrowth then
        _G._EUI_FocusBuffs_SetGrowth(value)
    else
        Set("growDirection", value)
        Refresh()
    end
end

-- Same shared sound list the Movement Alerts page uses.
local function SoundDropdownValues()
    local paths = EllesmereUI._groupDeathSoundPaths or {}
    local names = EllesmereUI._groupDeathSoundNames or { none = "None" }
    local order = EllesmereUI._groupDeathSoundOrder or { "none" }
    local values = {}
    for k, v in pairs(names) do values[k] = v end
    values._menuOpts = {
        itemHeight = 26,
        maxTextWidthPct = 0.8,
        searchable = true,
        iconAtlas = function(key)
            if key == "none" or not paths[key] then return nil end
            return "common-icon-sound"
        end,
        iconPressedAtlas = function(key)
            if key == "none" or not paths[key] then return nil end
            return "common-icon-sound-pressed"
        end,
        iconOnClick = function(key)
            if EllesmereUI._PlayLSMSound then EllesmereUI._PlayLSMSound(paths[key]) end
        end,
        iconTooltip = function() return "Preview Sound" end,
    }
    return values, order
end

local function EntryLabel(entry)
    local firstID = entry.ids and entry.ids[1]
    local name, _, icon
    if firstID then name, _, icon = GetSpellInfo(firstID) end
    name = name or entry.key
    if icon then return "|T" .. icon .. ":16:16:0:0:64:64:4:60:4:60|t " .. name end
    return name
end

local function IsTracked(key)
    local p = P()
    return not (p and p.disabled and p.disabled[key])
end

local function SetTracked(key, value)
    local p = P()
    if not p then return end
    if type(p.disabled) ~= "table" then p.disabled = {} end
    p.disabled[key] = (not value) or nil
    Refresh()
end

local function BuildFocusBuffsSection(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    _, h = W:SectionHeader(parent, "FOCUS BUFFS", y); y = y - h

    local function Off() return not Cfg("enabled", false) end

    _, h = W:DualRow(parent, y,
        { type="toggle", text="Enable Focus Buffs",
          tooltip="Shows the major cooldowns and trinket procs active on your focus target, so Power Infusion or Hysteria can be lined up with them. Use Unlock Mode to reposition the display.",
          getValue=function() return Cfg("enabled", false) end,
          setValue=function(v) Set("enabled", v); Refresh(); EllesmereUI:RefreshPage() end },
        { type="toggle", text="Show Proc Cooldowns",
          tooltip="After a trinket proc or Death Wish fades from your focus, shows a desaturated icon counting down until it can be up again.",
          disabled=Off, disabledTooltip="Enable Focus Buffs",
          getValue=function() return Cfg("showCooldowns", true) end,
          setValue=function(v) Set("showCooldowns", v); Refresh() end }
    ); y = y - h

    _, h = W:DualRow(parent, y,
        { type="slider", text="Icon Size",
          disabled=Off, disabledTooltip="Enable Focus Buffs",
          min=16, max=64, step=1, isPercent=false,
          getValue=function() return Cfg("iconSize", 35) end,
          setValue=function(v) Set("iconSize", v); Refresh() end },
        { type="slider", text="Timer Size",
          disabled=Off, disabledTooltip="Enable Focus Buffs",
          min=8, max=30, step=1, isPercent=false,
          getValue=function() return Cfg("textSize", 14) end,
          setValue=function(v) Set("textSize", v); Refresh() end }
    ); y = y - h

    _, h = W:DualRow(parent, y,
        { type="slider", text="Icon Zoom (%)",
          disabled=Off, disabledTooltip="Enable Focus Buffs",
          min=0, max=45, step=1, isPercent=false,
          getValue=function() return Cfg("iconZoom", 30) end,
          setValue=function(v) Set("iconZoom", v); Refresh() end },
        { type="slider", text="Icon Spacing",
          disabled=Off, disabledTooltip="Enable Focus Buffs",
          min=0, max=20, step=1, isPercent=false,
          getValue=function() return Cfg("spacing", 2) end,
          setValue=function(v) Set("spacing", v); Refresh() end }
    ); y = y - h

    local soundValues, soundOrder = SoundDropdownValues()
    _, h = W:DualRow(parent, y,
        { type="dropdown", text="Growth Direction",
          disabled=Off, disabledTooltip="Enable Focus Buffs",
          values={ RIGHT="Right", LEFT="Left" }, order={ "RIGHT", "LEFT" },
          getValue=function() return Cfg("growDirection", "RIGHT") end,
          setValue=SetGrowth },
        { type="dropdown", text="Proc Sound",
          tooltip="Played when Bloodlust, Tiger's Fury, Call of the Wild or a trinket proc appears on your focus.",
          disabled=Off, disabledTooltip="Enable Focus Buffs",
          values=soundValues, order=soundOrder,
          getValue=function() return Cfg("soundKey", "none") end,
          setValue=function(v) Set("soundKey", v) end }
    ); y = y - h

    _, h = W:Spacer(parent, y, 12); y = y - h
    _, h = W:SectionHeader(parent, "TRACKED FOCUS BUFFS", y); y = y - h

    local function NoTrinketData()
        return Off() or not (_G._EUI_FocusBuffs_HasTrinketData and _G._EUI_FocusBuffs_HasTrinketData())
    end
    _, h = W:DualRow(parent, y,
        { type="toggle", text="Trinket Procs",
          tooltip="Shows trinket and other equipment procs on your focus, using the Cooldown Manager's proc list and internal cooldowns.",
          disabled=NoTrinketData,
          disabledTooltip=Off() and "Enable Focus Buffs" or "Requires the Cooldown Manager module",
          getValue=function() return Cfg("trackTrinkets", true) end,
          setValue=function(v) Set("trackTrinkets", v); Refresh() end },
        { type="label", text="" }
    ); y = y - h

    local tracked = _G._EUI_FocusBuffs_Tracked or {}
    local function EntryToggle(entry)
        if not entry then return { type="label", text="" } end
        return {
            type="toggle", text=EntryLabel(entry),
            tooltip=entry.icd and EllesmereUI.Lf("Cooldown of %d seconds, counted from when it was applied.", entry.icd) or nil,
            disabled=Off, disabledTooltip="Enable Focus Buffs",
            getValue=function() return IsTracked(entry.key) end,
            setValue=function(v) SetTracked(entry.key, v) end,
        }
    end
    for i = 1, #tracked, 2 do
        _, h = W:DualRow(parent, y, EntryToggle(tracked[i]), EntryToggle(tracked[i + 1])); y = y - h
    end

    _, h = W:Spacer(parent, y, 20); y = y - h
    return math.abs(y - yOffset)
end

_G._EUI_BuildFocusBuffsSection = BuildFocusBuffsSection
