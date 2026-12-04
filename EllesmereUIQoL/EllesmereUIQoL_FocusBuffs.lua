-------------------------------------------------------------------------------
--  EllesmereUIQoL_FocusBuffs.lua
--  Power Infusion / Hysteria helper based on the "Focus Buffs" WeakAura.
--  Shows the major cooldowns and trinket procs currently active on your focus
--  target, so the external buff can be lined up with them. After a trinket
--  proc fades, a desaturated icon counts down until it can proc again.
--  Trinket procs and their internal cooldowns come from the Cooldown
--  Manager's equipment proc data (EUI_CDM_AuraTrackerTrinketData), watched
--  on the focus instead of the player.
-------------------------------------------------------------------------------

local UNLOCK_KEY = "EUI_FocusBuffs"

-- ids: spell IDs matched directly; the first one supplies the icon and the
-- localized name used for name matching (covers other ranks).
-- exact: match by spell ID only (Berserking shares its name with the weapon
-- enchant, Berserk with several NPC buffs).
-- icd: seconds from the aura being applied until it can be up again.
-- sound: play the proc sound when the aura appears on the focus.
local TRACKED = {
    { key = "bloodlust",        ids = { 2825, 32182 }, sound = true },
    { key = "power_infusion",   ids = { 10060 } },
    { key = "hysteria",         ids = { 49016 } },
    { key = "death_wish",       ids = { 12292 }, icd = 120 },
    { key = "berserking",       ids = { 26297 }, exact = true },
    { key = "berserk",          ids = { 50334 }, exact = true },
    { key = "tigers_fury",      ids = { 50213 }, sound = true },
    { key = "combustion",       ids = { 28682 } },
    { key = "call_of_the_wild", ids = { 53434 }, sound = true },
    { key = "rapid_fire",       ids = { 3045 } },
}

local defaults = {
    profile = {
        focusBuffs = {
            enabled       = false,
            showCooldowns = true,
            trackTrinkets = true,
            iconSize      = 35,
            iconZoom      = 30,
            textSize      = 14,
            spacing       = 2,
            growDirection = "RIGHT",
            soundKey      = "none",
            disabled      = {},
            pos           = nil,
        },
    },
}

local addon = { db = nil }
local function P()
    return addon.db and addon.db.profile and addon.db.profile.focusBuffs
end

local entryByID, entryByName = {}, {}
local trinketEntries = {}  -- proc spellID -> entry, built from the CDM data
local hasTrinketData = false
local frame
local icons = {}
local active = {}          -- entry -> aura snapshot on the current focus
local activeBuckets = {}
local wasActive = {}       -- entry -> true, for proc-sound edge detection
local readyAt = {}         -- guid -> { [entry] = GetTime() it can be up again }
local displayList = {}
local trinketList = {}
local focusGUID
local soundGUID            -- focus GUID wasActive was collected for

local function GrowthDirection(p)
    return p and p.growDirection == "LEFT" and "LEFT" or "RIGHT"
end

local function SetGrowEdge(pos, grow, width)
    if not pos or pos.point ~= "CENTER" or (pos.relPoint or pos.point) ~= "CENTER" then return end
    width = width or (frame and frame:GetWidth()) or 35
    pos.growEdge = {
        anchor = grow == "LEFT" and "RIGHT" or "LEFT",
        x = (pos.x or 0) + (grow == "LEFT" and width / 2 or -width / 2),
        y = pos.y or 0,
    }
end

local function LiveCenterPosition()
    if not (frame and frame:GetLeft() and frame:GetRight()
        and frame:GetTop() and frame:GetBottom()) then return nil end
    local uiScale = UIParent:GetEffectiveScale()
    local ratio = frame:GetEffectiveScale() / uiScale
    local cx = (frame:GetLeft() + frame:GetRight()) * ratio / 2 - UIParent:GetWidth() / 2
    local cy = (frame:GetTop() + frame:GetBottom()) * ratio / 2 - UIParent:GetHeight() / 2
    return cx, cy
end

local function CacheSpellInfo()
    wipe(entryByID)
    wipe(entryByName)
    for _, entry in ipairs(TRACKED) do
        entry.icon, entry.name = nil, nil
        for _, spellID in ipairs(entry.ids or {}) do
            entryByID[spellID] = entry
            local name, _, icon = GetSpellInfo(spellID)
            if name and not entry.name then entry.name, entry.icon = name, icon end
            if name and not entry.exact then entryByName[name] = entry end
        end
    end

    -- Every equipment proc the CDM knows about, matched by exact spell ID
    -- (normal and heroic versions are separate IDs in the data).
    wipe(trinketEntries)
    local data = EUI_CDM_AuraTrackerTrinketData
    hasTrinketData = type(data) == "table" and type(data.procToItems) == "table"
    if not hasTrinketData then return end
    local cooldowns = data.procCooldowns or {}
    local defaultICD = data.defaultInternalCooldown or 45
    for spellID in pairs(data.procToItems) do
        local icd = cooldowns[spellID]
        if icd == nil then icd = defaultICD end
        local _, _, icon = GetSpellInfo(spellID)
        local entry = {
            key = "trinket_" .. spellID, trinket = true, spellID = spellID,
            icon = icon, icd = icd > 0 and icd or nil, sound = true,
        }
        trinketEntries[spellID] = entry
        entryByID[spellID] = entryByID[spellID] or entry
    end
end

local function IsTracked(p, entry)
    if entry.trinket then return p.trackTrinkets ~= false end
    return not (p.disabled and p.disabled[entry.key])
end

local function SortTrinkets(a, b) return a.spellID < b.spellID end

local function FormatTime(remaining)
    if remaining >= 60 then return string.format("%dm", math.ceil(remaining / 60)) end
    if remaining < 3 then return string.format("%.1f", remaining) end
    return string.format("%d", math.ceil(remaining))
end

local function CreateIcon(index)
    local btn = EllesmereUI.SafeCreateFrame("Frame", nil, frame)
    btn:SetFrameLevel(frame:GetFrameLevel() + 1)

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()

    local cd = EllesmereUI.SafeCreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
    cd:SetAllPoints(btn)
    if cd.SetDrawEdge then cd:SetDrawEdge(false) end
    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
    cd.noCooldownCount = true

    -- Text sits above the swipe.
    local overlay = EllesmereUI.SafeCreateFrame("Frame", nil, btn)
    overlay:SetAllPoints(btn)
    overlay:SetFrameLevel(cd:GetFrameLevel() + 1)

    local timer = overlay:CreateFontString(nil, "OVERLAY")
    timer:SetPoint("CENTER", btn, "CENTER", 0, 0)
    timer:SetTextColor(1, 1, 1, 1)

    local count = overlay:CreateFontString(nil, "OVERLAY")
    count:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 1, 1)
    count:SetTextColor(1, 1, 1, 1)

    btn.icon = tex
    btn.cd = cd
    btn.timer = timer
    btn.count = count
    btn.border = EllesmereUI.MakeBorder(btn, 0, 0, 0, 1)
    icons[index] = btn
    return btn
end

local function ApplyPosition()
    if not frame then return end
    local anchor = EllesmereUIDB and EllesmereUIDB.unlockAnchors
        and EllesmereUIDB.unlockAnchors[UNLOCK_KEY]
    if anchor and anchor.target and EllesmereUI.ReapplyOwnAnchor then
        EllesmereUI.ReapplyOwnAnchor(UNLOCK_KEY)
        if frame:GetNumPoints() > 0 then return end
    end

    local p = P()
    local pos = p and p.pos
    frame:ClearAllPoints()
    if pos and pos.point then
        if pos.point == "CENTER" and (pos.relPoint or pos.point) == "CENTER" then
            if not pos.growEdge then SetGrowEdge(pos, GrowthDirection(p)) end
            local edge = pos.growEdge
            frame:SetPoint(edge.anchor or "LEFT", UIParent, "CENTER",
                edge.x or pos.x or 0, edge.y or pos.y or 0)
        else
            frame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
        end
    elseif GrowthDirection(p) == "LEFT" then
        frame:SetPoint("RIGHT", UIParent, "CENTER", -130, -125)
    else
        frame:SetPoint("LEFT", UIParent, "CENTER", -170, -125)
    end
end

local function EnsureFrame()
    if frame then return frame end
    frame = EllesmereUI.SafeCreateFrame("Frame", "EUI_FocusBuffsFrame", UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetSize(35, 35)
    frame:Hide()
    ApplyPosition()
    return frame
end

local function PlayProcSound(p)
    local key = p.soundKey
    if not key or key == "none" then return end
    local value = EllesmereUI._groupDeathSoundPaths and EllesmereUI._groupDeathSoundPaths[key]
    if value and EllesmereUI._PlayLSMSound then EllesmereUI._PlayLSMSound(value) end
end

local function CollectAuras(p)
    wipe(active)
    if not focusGUID then return end
    local ready = readyAt[focusGUID]
    for index = 1, 40 do
        local name, _, icon, count, _, duration, expires, _, _, _, spellID = UnitBuff("focus", index)
        if not name then break end
        local entry = (spellID and entryByID[spellID]) or entryByName[name]
        if entry and not active[entry] and IsTracked(p, entry) then
            local snap = activeBuckets[entry]
            if not snap then
                snap = {}
                activeBuckets[entry] = snap
            end
            snap.icon, snap.count = icon, count or 0
            snap.duration, snap.expires = duration or 0, expires or 0
            active[entry] = snap
            -- The cooldown runs from when the aura was applied, so the scan
            -- itself supplies the start time.
            if entry.icd and snap.duration > 0 and snap.expires > 0 then
                if not ready then
                    ready = {}
                    readyAt[focusGUID] = ready
                end
                ready[entry] = snap.expires - snap.duration + entry.icd
            end
        end
    end

    -- Sound only for auras that newly appeared on the same focus, not for
    -- everything already up when the focus changes.
    local sameFocus = soundGUID == focusGUID
    local playSound = false
    for entry in pairs(active) do
        if sameFocus and entry.sound and not wasActive[entry] then playSound = true end
    end
    wipe(wasActive)
    for entry in pairs(active) do wasActive[entry] = true end
    soundGUID = focusGUID
    if playSound then PlayProcSound(p) end
end

local function UpdateTimers(now)
    local p = P()
    local expired = false
    for i = 1, #displayList do
        local btn = icons[i]
        local endTime = btn._endTime
        if endTime and endTime > 0 then
            local remaining = endTime - now
            if remaining <= 0 then
                btn.timer:SetText("")
                if btn._isCooldown then expired = true end
            else
                btn.timer:SetText(FormatTime(remaining))
            end
        end
    end
    return expired and p and p.enabled
end

local Refresh

local elapsedSince = 0
local function OnTimerUpdate(_, elapsed)
    elapsedSince = elapsedSince + elapsed
    if elapsedSince < 0.1 then return end
    elapsedSince = 0
    if UpdateTimers(GetTime()) then Refresh() end
end

Refresh = function()
    EnsureFrame()
    local p = P()
    if not p or not p.enabled then
        frame:SetScript("OnUpdate", nil)
        frame:Hide()
        return
    end

    focusGUID = UnitExists("focus") and UnitGUID("focus") or nil
    CollectAuras(p)

    local now = GetTime()
    local ready = focusGUID and readyAt[focusGUID]
    if ready then
        for entry, readyTime in pairs(ready) do
            if readyTime <= now then ready[entry] = nil end
        end
    end
    wipe(displayList)
    for _, entry in ipairs(TRACKED) do
        if active[entry] or (p.showCooldowns and ready and ready[entry] and IsTracked(p, entry)) then
            displayList[#displayList + 1] = entry
        end
    end
    wipe(trinketList)
    for entry in pairs(active) do
        if entry.trinket then trinketList[#trinketList + 1] = entry end
    end
    if p.showCooldowns and ready then
        for entry in pairs(ready) do
            if entry.trinket and not active[entry] and IsTracked(p, entry) then
                trinketList[#trinketList + 1] = entry
            end
        end
    end
    table.sort(trinketList, SortTrinkets)
    for i = 1, #trinketList do displayList[#displayList + 1] = trinketList[i] end

    local size = math.max(16, tonumber(p.iconSize) or 35)
    local spacing = math.max(0, tonumber(p.spacing) or 2)
    local zoom = math.max(0, math.min(45, tonumber(p.iconZoom) or 30)) / 100
    local textSize = math.max(8, tonumber(p.textSize) or 14)
    local font = (EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("extras")) or STANDARD_TEXT_FONT
    local outline = (EllesmereUI.SlugFlag and EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE"
    local grow = GrowthDirection(p)

    for i, entry in ipairs(displayList) do
        local btn = icons[i] or CreateIcon(i)
        local offset = (i - 1) * (size + spacing)
        if btn._layoutSize ~= size or btn._layoutOffset ~= offset or btn._layoutGrow ~= grow
           or btn._layoutZoom ~= zoom or btn._layoutFont ~= font
           or btn._layoutTextSize ~= textSize or btn._layoutOutline ~= outline then
            btn:SetSize(size, size)
            btn:ClearAllPoints()
            if grow == "LEFT" then
                btn:SetPoint("RIGHT", frame, "RIGHT", -offset, 0)
            else
                btn:SetPoint("LEFT", frame, "LEFT", offset, 0)
            end
            btn.icon:SetTexCoord(zoom, 1 - zoom, zoom, 1 - zoom)
            btn.timer:SetFont(font, textSize, outline)
            btn.count:SetFont(font, math.max(8, math.floor(textSize * 0.8)), outline)
            btn._layoutSize, btn._layoutOffset, btn._layoutGrow = size, offset, grow
            btn._layoutZoom, btn._layoutFont = zoom, font
            btn._layoutTextSize, btn._layoutOutline = textSize, outline
        end

        local snap = active[entry]
        local texture, startTime, duration, endTime, count
        if snap then
            texture = snap.icon
            duration, endTime = snap.duration, snap.expires
            startTime = endTime - duration
            count = snap.count
        else
            texture = entry.icon
            endTime = ready[entry]
            duration = entry.icd
            startTime = endTime - duration
            count = 0
        end
        texture = texture or "Interface\\Icons\\INV_Misc_QuestionMark"
        if btn._texture ~= texture then
            btn._texture = texture
            btn.icon:SetTexture(texture)
        end

        -- Like the WeakAura: active buffs show only their remaining time,
        -- proc cooldowns are desaturated with a swipe.
        local isCooldown = not snap
        if btn._isCooldown ~= isCooldown then
            btn._isCooldown = isCooldown
            btn.icon:SetDesaturated(isCooldown)
            btn._startTime = nil
        end
        if btn._startTime ~= startTime or btn._duration ~= duration then
            btn._startTime, btn._duration = startTime, duration
            if isCooldown and duration and duration > 0 then
                btn.cd:SetCooldown(startTime, duration)
                btn.cd:Show()
            else
                btn.cd:Hide()
            end
        end
        btn._endTime = (duration and duration > 0) and endTime or nil
        if not btn._endTime then btn.timer:SetText("") end
        btn.count:SetText(count and count > 1 and count or "")
        btn:Show()
    end
    for i = #displayList + 1, #icons do
        icons[i]:Hide()
        icons[i]._endTime = nil
    end

    local n = #displayList
    local width = n > 0 and (n * size + (n - 1) * spacing) or size
    local oldW, oldH = frame:GetWidth(), frame:GetHeight()
    if oldW ~= width or oldH ~= size then frame:SetSize(width, size) end
    if n == 0 then
        frame:SetScript("OnUpdate", nil)
        frame:Hide()
        return
    end

    UpdateTimers(now)
    frame:SetScript("OnUpdate", OnTimerUpdate)
    frame:Show()
    if (oldW ~= frame:GetWidth() or oldH ~= frame:GetHeight())
        and EllesmereUI.NotifyElementResized then
        EllesmereUI.NotifyElementResized(UNLOCK_KEY)
    end
end

local eventFrame = EllesmereUI.SafeCreateFrame("Frame")
local refreshPending = false
local function FlushRefresh(self)
    self:SetScript("OnUpdate", nil)
    refreshPending = false
    Refresh()
end
local function QueueRefresh()
    if refreshPending then return end
    refreshPending = true
    eventFrame:SetScript("OnUpdate", FlushRefresh)
end

local function InvalidateLayouts()
    for i = 1, #icons do icons[i]._layoutSize = nil end
end

local function Apply()
    local p = P()
    eventFrame:UnregisterAllEvents()
    refreshPending = false
    eventFrame:SetScript("OnUpdate", nil)
    if p and p.enabled then
        eventFrame:RegisterUnitEvent("UNIT_AURA", "focus")
        eventFrame:RegisterEvent("PLAYER_FOCUS_CHANGED")
        eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    end
    InvalidateLayouts()
    Refresh()
    ApplyPosition()
end

eventFrame:SetScript("OnEvent", QueueRefresh)

local function RegisterUnlock()
    if not (EllesmereUI and EllesmereUI.RegisterUnlockElements and EllesmereUI.MakeUnlockElement) then return end
    local MK = EllesmereUI.MakeUnlockElement
    EllesmereUI:RegisterUnlockElements({
        MK({
            key = UNLOCK_KEY,
            label = "Focus Buffs",
            group = "Quality of Life",
            order = 736,
            noResize = true,
            noSizeMatchTarget = true,
            getGrowDirection = function() return GrowthDirection(P()) end,
            isHidden = function()
                local p = P()
                return not p or not p.enabled
            end,
            getFrame = function() return EnsureFrame() end,
            getSize = function()
                local p = P()
                local size = p and p.iconSize or 35
                return frame and frame:GetWidth() or size, frame and frame:GetHeight() or size
            end,
            savePos = function(_, point, relPoint, x, y)
                local p = P()
                if not p or not point then return end
                p.pos = { point = point, relPoint = relPoint, x = x, y = y }
                SetGrowEdge(p.pos, GrowthDirection(p))
                if not EllesmereUI._unlockActive then ApplyPosition() end
            end,
            loadPos = function()
                local p = P()
                return p and p.pos or nil
            end,
            clearPos = function()
                local p = P()
                if p then p.pos = nil end
                ApplyPosition()
            end,
            applyPos = ApplyPosition,
        }),
    }, "EllesmereUIQoL")
end

_G._EUI_FocusBuffs_DB = function() return addon.db end
_G._EUI_FocusBuffs_Tracked = TRACKED
_G._EUI_FocusBuffs_HasTrinketData = function() return hasTrinketData end
_G._EUI_FocusBuffs_Apply = Apply
_G._EUI_FocusBuffs_SetGrowth = function(value)
    local p = P()
    if not p then return end
    value = value == "LEFT" and "LEFT" or "RIGHT"
    if GrowthDirection(p) == value then return end

    -- Rebase from the live center so changing direction does not jump the
    -- display (same approach as Paladin Auras).
    EnsureFrame()
    local cx, cy = LiveCenterPosition()
    p.growDirection = value
    if cx and cy then
        p.pos = { point = "CENTER", relPoint = "CENTER", x = cx, y = cy }
    end
    InvalidateLayouts()
    Refresh()
    if p.pos then SetGrowEdge(p.pos, value) end
    ApplyPosition()
end
_G._EUI_FocusBuffs_Reset = function()
    local p = P()
    if not p then return end
    wipe(p)
    for key, value in pairs(defaults.profile.focusBuffs) do
        p[key] = type(value) == "table" and EllesmereUI.Lite.DeepCopy(value) or value
    end
    if EllesmereUIDB and EllesmereUIDB.unlockAnchors then
        EllesmereUIDB.unlockAnchors[UNLOCK_KEY] = nil
    end
    Apply()
end

local boot = EllesmereUI.SafeCreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    if not (EllesmereUI and EllesmereUI.Lite and EllesmereUI.Lite.NewDB) then return end
    addon.db = EllesmereUI.Lite.NewDB("EllesmereUIQoLDB", defaults, true)
    CacheSpellInfo()
    EnsureFrame()
    Apply()
    RegisterUnlock()
end)
