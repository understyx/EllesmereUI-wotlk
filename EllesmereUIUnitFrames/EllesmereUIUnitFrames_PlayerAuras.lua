-------------------------------------------------------------------------------
--  EllesmereUIUnitFrames_PlayerAuras.lua
--  Reskin and Unlock Mode positioning for Blizzard's standalone
--  BuffFrame / DebuffFrame icons. Blizzard still controls their aura layout;
--  EUI only owns the parent frame position after the user moves one.
-------------------------------------------------------------------------------
local addon, ns = ...

local GetFFD = EllesmereUI._GetFFD

local ICON_ZOOM = 0.055  -- fallback crop (same as totem bar); user values in profile
local BLIZZARD_AURA_ICON_SIZE = 30 -- visible icon inside the native 32px aura button

-------------------------------------------------------------------------------
--  Settings helper
-------------------------------------------------------------------------------
local function PA()
    local db = ns.db
    return db and db.profile and db.profile.playerAuras
end

-------------------------------------------------------------------------------
--  Skin generation
--
--  A button stamped with the current generation is already styled correctly and
--  is skipped. The settings that feed the skin are compared ONCE per refresh
--  rather than per button, so a change from any source -- options, a profile
--  switch, a font change -- bumps the generation and re-skins everything,
--  without paying for the comparison on every button.
-------------------------------------------------------------------------------
local skinGen = 1
local lastCfg = {}

local function NoteConfig(cfg)
    local font    = (EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames")) or ""
    local outline = (EllesmereUI.GetFontOutlineFlag and EllesmereUI.GetFontOutlineFlag("unitFrames")) or ""
    if  lastCfg.borderSize      == cfg.borderSize
    and lastCfg.borderBehind    == cfg.borderBehind
    and lastCfg.noBorderDebuffs == cfg.noBorderDebuffs
    and lastCfg.showText        == cfg.showText
    and lastCfg.textSize        == cfg.textSize
    and lastCfg.borderR         == cfg.borderR
    and lastCfg.borderG         == cfg.borderG
    and lastCfg.borderB         == cfg.borderB
    and lastCfg.borderA         == cfg.borderA
    and lastCfg.borderTexture   == cfg.borderTexture
    and lastCfg.offX            == cfg.borderTextureOffset
    and lastCfg.offY            == cfg.borderTextureOffsetY
    and lastCfg.shiftX          == cfg.borderTextureShiftX
    and lastCfg.shiftY          == cfg.borderTextureShiftY
    and lastCfg.buffZoom        == cfg.buffIconZoom
    and lastCfg.debuffZoom      == cfg.debuffIconZoom
    and lastCfg.font            == font
    and lastCfg.outline         == outline then
        return
    end
    lastCfg.borderSize, lastCfg.borderBehind    = cfg.borderSize, cfg.borderBehind
    lastCfg.noBorderDebuffs, lastCfg.showText   = cfg.noBorderDebuffs, cfg.showText
    lastCfg.textSize, lastCfg.borderTexture     = cfg.textSize, cfg.borderTexture
    lastCfg.borderR, lastCfg.borderG            = cfg.borderR, cfg.borderG
    lastCfg.borderB, lastCfg.borderA            = cfg.borderB, cfg.borderA
    lastCfg.offX, lastCfg.offY                  = cfg.borderTextureOffset, cfg.borderTextureOffsetY
    lastCfg.shiftX, lastCfg.shiftY              = cfg.borderTextureShiftX, cfg.borderTextureShiftY
    lastCfg.buffZoom, lastCfg.debuffZoom        = cfg.buffIconZoom, cfg.debuffIconZoom
    lastCfg.font, lastCfg.outline               = font, outline
    skinGen = skinGen + 1
end

local function FormatCompactDuration(timeLeft, style)
    if timeLeft >= 86400 then
        return string.format("%dd", math.floor(timeLeft / 86400 + 0.5))
    end
    if style == "colon" then
        if timeLeft >= 3600 then
            return string.format("%d:%02d",
                math.floor(timeLeft / 3600),
                math.floor((timeLeft % 3600) / 60))
        end
        if timeLeft >= 60 then
            return string.format("%d:%02d", math.floor(timeLeft / 60), math.floor(timeLeft % 60))
        end
        return string.format("%d", math.floor(timeLeft + 0.5))
    end
    if timeLeft >= 3600 then
        return string.format("%dh", math.floor(timeLeft / 3600 + 0.5))
    end
    if style == "seconds" then
        return string.format("%d", math.floor(timeLeft + 0.5))
    end
    if timeLeft >= 60 then
        return string.format("%dm", math.floor(timeLeft / 60 + 0.5))
    end
    return string.format("%d", math.floor(timeLeft + 0.5))
end

-------------------------------------------------------------------------------
--  Per-button skinning
-------------------------------------------------------------------------------
local function SkinAuraButton(btn, isDebuff)
    local cfg = PA()
    if not cfg then return end
    -- Skip layout anchors
    if btn.isAuraAnchor then return end

    local ffd = GetFFD(btn)
    if not ffd then return end

    -- Already styled at the current settings: nothing below would change a
    -- pixel. This is the read that _paSkinned was always missing.
    if ffd._paSkinned == skinGen and ffd._paSkinDebuff == isDebuff then return end

    -- Icon zoom crop (btn.Icon is a Frame in Midnight; find the Texture inside)
    local iconFrame = btn.Icon
    local iconTex
    if iconFrame then
        -- Try known child names first
        iconTex = iconFrame.Texture or iconFrame.texture
        -- Fallback: scan for the first Texture region
        if not iconTex and iconFrame.GetRegions then
            for i = 1, iconFrame:GetNumRegions() do
                local r = select(i, iconFrame:GetRegions())
                if r and r:IsObjectType("Texture") and r.SetTexCoord then
                    iconTex = r
                    break
                end
            end
        end
        -- iconFrame itself might be a Texture (pre-Midnight)
        if not iconTex and iconFrame.SetTexCoord then
            iconTex = iconFrame
        end
    end
    if iconTex and iconTex.SetTexCoord then
        local z
        if isDebuff then z = cfg.debuffIconZoom else z = cfg.buffIconZoom end
        z = z or ICON_ZOOM
        iconTex:SetTexCoord(z, 1 - z, z, 1 - z)
    end

    -- Hide Blizzard border (alpha, not Hide, to avoid taint)
    -- Keep it visible on debuffs when noBorderDebuffs is enabled (colored border)
    if btn.DebuffBorder then
        if isDebuff and cfg.noBorderDebuffs then
            btn.DebuffBorder:SetAlpha(1)
        else
            btn.DebuffBorder:SetAlpha(0)
        end
    end

    -- Duration text styling (btn.Duration may be a Frame containing a FontString)
    local durFS = btn.Duration
    if durFS and not durFS.SetFont and durFS.GetRegions then
        -- Duration is a Frame; find the FontString inside
        for i = 1, durFS:GetNumRegions() do
            local r = select(i, durFS:GetRegions())
            if r and r.SetFont then durFS = r; break end
        end
    end
    if durFS and durFS.SetFont and not ffd._paDurHooked
        and type(btn.UpdateDuration) == "function" then
        ffd._paDurHooked = true
        local fs = durFS
        hooksecurefunc(btn, "UpdateDuration", function(_, timeLeft)
            local pa = PA()
            local style = pa and pa.durationFormat
            if not style or style == "blizzard" then return end
            if type(timeLeft) ~= "number" then return end
            if timeLeft <= 0 then return end
            fs:SetText(FormatCompactDuration(timeLeft, style))
        end)
    end

    if durFS and durFS.SetFont then
        if cfg.showText then
            local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames") or STANDARD_TEXT_FONT
            local outline = EllesmereUI.GetFontOutlineFlag and EllesmereUI.GetFontOutlineFlag("unitFrames") or "OUTLINE, SLUG"
            if EllesmereUI and EllesmereUI.PrimeFontShadow then EllesmereUI.PrimeFontShadow(durFS, outline == "") end
            durFS:SetFont(fontPath, cfg.textSize or 11, outline)
            durFS:SetTextColor(1, 1, 1, 1)
        else
            durFS:SetTextColor(0, 0, 0, 0)
        end
    end

    -- Count text styling
    local countFS = btn.Count
    if countFS and not countFS.SetFont and countFS.GetRegions then
        for i = 1, countFS:GetNumRegions() do
            local r = select(i, countFS:GetRegions())
            if r and r.SetFont then countFS = r; break end
        end
    end
    if countFS and countFS.SetFont then
        local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames") or STANDARD_TEXT_FONT
        -- Stack count always uses a forced OUTLINE, SLUG flag (keeps the digits
        -- crisp regardless of the user's global font-outline setting).
        EllesmereUI.ApplyIconTextFont(countFS, fontPath, cfg.textSize or 11, "unitFrames")
    end

    -- The shared border-style engine requires a frame we own. Keep that frame
    -- anchored to the icon instead of applying a backdrop to Blizzard's button.
    local anchorFrame = iconFrame or btn
    local bs = cfg.borderSize or 1
    local skipBorder = isDebuff and cfg.noBorderDebuffs
    local border = ffd._paBorder
    if not border then
        border = EllesmereUI.SafeCreateFrame("Frame", nil, btn)
        border:EnableMouse(false)
        ffd._paBorder = border
    end
    border:SetFrameLevel(cfg.borderBehind and math.max(0, btn:GetFrameLevel() - 1) or (btn:GetFrameLevel() + 10))
    -- Use the visible icon bounds rather than the full native button bounds.
    border:ClearAllPoints()
    border:SetPoint("CENTER", anchorFrame, "CENTER", 0, 0)
    border:SetSize(BLIZZARD_AURA_ICON_SIZE, BLIZZARD_AURA_ICON_SIZE)
    EllesmereUI.ApplyBorderStyle(border,
        (bs > 0 and not skipBorder) and bs or 0,
        cfg.borderR or 0, cfg.borderG or 0, cfg.borderB or 0, cfg.borderA or 1,
        cfg.borderTexture or "solid",
        cfg.borderTextureOffset, cfg.borderTextureOffsetY,
        cfg.borderTextureShiftX, cfg.borderTextureShiftY,
        "unitframes", bs)

    ffd._paSkinned = skinGen
    ffd._paSkinDebuff = isDebuff
end

-------------------------------------------------------------------------------
--  Iterate and skin all visible aura buttons on a frame
-------------------------------------------------------------------------------
local function SkinAllButtons(frame, isDebuff)
    if not frame or not frame.auraFrames then return end
    for _, btn in pairs(frame.auraFrames) do
        if btn and btn.Icon and not btn.isAuraAnchor then
            SkinAuraButton(btn, isDebuff)
        end
    end
end

-------------------------------------------------------------------------------
--  Full refresh (called on setting change or UNIT_AURA)
-------------------------------------------------------------------------------
-------------------------------------------------------------------------------
--  3.3.5 aura buttons
--
--  Wrath has no BuffFrame.auraFrames / btn.Icon / btn.Duration: buttons are
--  globals named BuffButtonN / DebuffButtonN / TempEnchantN with their pieces
--  as named regions (BuffButton1Icon, BuffButton1Duration, ...). Blizzard
--  creates them lazily in AuraButton_Update, which is hooked below.
-------------------------------------------------------------------------------
local function SkinWotlkAuraButton(btn, isDebuff)
    if not btn then return end
    local cfg = PA()
    if not (cfg and cfg.enabled) then return end
    local ffd = GetFFD(btn)
    if not ffd then return end
    if ffd._paSkinned == skinGen and ffd._paSkinDebuff == isDebuff then return end

    local name = btn:GetName()
    local iconTex = name and _G[name .. "Icon"]
    if iconTex and iconTex.SetTexCoord then
        local z
        if isDebuff then z = cfg.debuffIconZoom else z = cfg.buffIconZoom end
        z = z or ICON_ZOOM
        iconTex:SetTexCoord(z, 1 - z, z, 1 - z)
    end

    -- Debuff type border (DebuffButtonNBorder) / weapon enchant border.
    local nativeBorder = name and _G[name .. "Border"]
    if nativeBorder and nativeBorder.SetAlpha then
        nativeBorder:SetAlpha((isDebuff and cfg.noBorderDebuffs) and 1 or 0)
    end

    local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames") or STANDARD_TEXT_FONT
    local durFS = name and _G[name .. "Duration"]
    if durFS and durFS.SetFont then
        if cfg.showText ~= false then
            local outline = EllesmereUI.GetFontOutlineFlag and EllesmereUI.GetFontOutlineFlag("unitFrames") or "OUTLINE"
            if EllesmereUI.PrimeFontShadow then EllesmereUI.PrimeFontShadow(durFS, outline == "") end
            durFS:SetFont(fontPath, cfg.textSize or 11, outline)
            durFS:SetAlpha(1)
        else
            -- Blizzard recolors the text on every tick; alpha survives that.
            durFS:SetAlpha(0)
        end
    end
    local countFS = name and _G[name .. "Count"]
    if countFS and countFS.SetFont then
        EllesmereUI.ApplyIconTextFont(countFS, fontPath, cfg.textSize or 11, "unitFrames")
    end

    local anchorFrame = iconTex or btn
    local bs = cfg.borderSize or 1
    local skipBorder = isDebuff and cfg.noBorderDebuffs
    local border = ffd._paBorder
    if not border then
        border = EllesmereUI.SafeCreateFrame("Frame", nil, btn)
        border:EnableMouse(false)
        ffd._paBorder = border
    end
    border:SetFrameLevel(cfg.borderBehind and math.max(0, btn:GetFrameLevel() - 1) or (btn:GetFrameLevel() + 10))
    border:ClearAllPoints()
    border:SetAllPoints(anchorFrame)
    EllesmereUI.ApplyBorderStyle(border,
        (bs > 0 and not skipBorder) and bs or 0,
        cfg.borderR or 0, cfg.borderG or 0, cfg.borderB or 0, cfg.borderA or 1,
        cfg.borderTexture or "solid",
        cfg.borderTextureOffset, cfg.borderTextureOffsetY,
        cfg.borderTextureShiftX, cfg.borderTextureShiftY,
        "unitframes", bs)

    ffd._paSkinned = skinGen
    ffd._paSkinDebuff = isDebuff
end

local function SkinWotlkButtons(prefix, maxCount, isDebuff)
    for i = 1, maxCount do
        local btn = _G[prefix .. i]
        if btn then SkinWotlkAuraButton(btn, isDebuff) end
    end
end

local wotlkHooked = false
local function EnsureWotlkHooks()
    if wotlkHooked then return end
    wotlkHooked = true
    if type(AuraButton_Update) == "function" then
        hooksecurefunc("AuraButton_Update", function(buttonName, index)
            local cfg = PA()
            if not (cfg and cfg.enabled) then return end
            SkinWotlkAuraButton(_G[buttonName .. index], buttonName == "DebuffButton")
        end)
    end
    if type(AuraButton_UpdateDuration) == "function" then
        hooksecurefunc("AuraButton_UpdateDuration", function(auraButton, timeLeft)
            local cfg = PA()
            if not (cfg and cfg.enabled) then return end
            local style = cfg.durationFormat
            if not style or style == "blizzard" then return end
            if type(timeLeft) ~= "number" or timeLeft <= 0 then return end
            local name = auraButton and auraButton:GetName()
            local durFS = name and _G[name .. "Duration"]
            if durFS and durFS:IsShown() then
                durFS:SetText(FormatCompactDuration(timeLeft, style))
            end
        end)
    end
end

local function RefreshAll()
    local cfg = PA()
    if not (cfg and cfg.enabled) then return end
    -- Once per refresh, not once per button.
    NoteConfig(cfg)
    if BuffFrame and BuffFrame.auraFrames then
        SkinAllButtons(BuffFrame, false)
        SkinAllButtons(DebuffFrame, true)
        return
    end
    EnsureWotlkHooks()
    SkinWotlkButtons("BuffButton", BUFF_MAX_DISPLAY or 32, false)
    SkinWotlkButtons("DebuffButton", DEBUFF_MAX_DISPLAY or 16, true)
    SkinWotlkButtons("TempEnchant", 2, false)
    -- Layout (size, grid, sort, filter, holder positions) lives below.
    if ns.PALayoutAll then ns.PALayoutAll() end
end
ns.RefreshPlayerAuras = RefreshAll

-- 3.3.5: nothing else drives the first skin pass, so run one at login.
do
    local paLogin = EllesmereUI.SafeCreateFrame("Frame")
    paLogin:RegisterEvent("PLAYER_ENTERING_WORLD")
    paLogin:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        RefreshAll()
    end)
end

-- UpdateGridLayout can fire several times within one frame; each fire used to
-- queue its own full refresh. Coalesced to one pass per tick. Named rather than
-- an inline closure so scheduling allocates nothing.
local refreshPending = false

local function DoPendingRefresh()
    refreshPending = false
    RefreshAll()
end

local function RequestRefresh()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0, DoPendingRefresh)
end

-------------------------------------------------------------------------------
--  Layout + Unlock Mode (3.3.5)
--
--  Wrath's BuffFrame has no Edit Mode system and no separate DebuffFrame:
--  FrameXML anchors every BuffButtonN / DebuffButtonN / TempEnchantN itself
--  (BuffFrame_UpdateAllBuffAnchors, DebuffButton_UpdateAnchors, the
--  TemporaryEnchantFrame XML). With "Enable Styled Buffs & Debuffs" on, EUI
--  re-anchors those buttons into three holder frames it owns (Buffs, Debuffs,
--  Weapon Enchants), each with its own Unlock Mode mover.
--
--  Blizzard keeps creating, filling and parenting the buttons; EUI only
--  re-anchors, resizes and hides them AFTER Blizzard's pass (post-hooks).
--  A button's ID (its UnitAura index) is never changed, so right-click cancel
--  (CancelUnitBuff(unit, self:GetID(), filter)) and tooltips stay correct no
--  matter how the icons are sorted. No Blizzard-read button field is written,
--  so the secure duration path (securecall AuraButton_UpdateDuration) stays
--  untainted.
-------------------------------------------------------------------------------
-- Blizzard's XML anchors: ConsolidatedBuffs (rightmost, also where weapon
-- enchants start and where debuffs align) and BuffFrame (first buff when
-- there is neither a consolidated icon nor an enchant).
local PA_RIGHT_X, PA_BUFF_X, PA_DEFAULT_Y = -180, -205, -13
local BLIZZ_ICON = 30                           -- AuraButtonTemplate size

-- The "enchants" holder also carries the consolidated-buffs icon, which
-- Blizzard draws to the right of the weapon enchants.
local HOLDER_DEFS = {
    enchants = { key = "EUF_PlayerEnchants", label = "Weapon Enchants", posKey = "enchantUnlockPos", order = 442 },
    buffs    = { key = "EUF_PlayerBuffs",    label = "Buffs",           posKey = "buffUnlockPos",    order = 440 },
    debuffs  = { key = "EUF_PlayerDebuffs",  label = "Debuffs",         posKey = "debuffUnlockPos",  order = 441 },
}
local holders = {}

-- Locked for the session on first read: the enable toggle asks for a reload,
-- and switching layouts mid-session (reload "Later") would leave Blizzard's
-- enchant anchors pointing at EUI holders.
local sessionEnabled
local function LayoutEnabled()
    if sessionEnabled == nil then
        local cfg = PA()
        if not cfg then return false end
        sessionEnabled = (cfg.enabled and not (BuffFrame and BuffFrame.auraFrames)) and true or false
    end
    return sessionEnabled
end

local function Holder(kind)
    local h = holders[kind]
    if not h then
        h = EllesmereUI.SafeCreateFrame("Frame", "EllesmereUIPlayer" .. HOLDER_DEFS[kind].label:gsub(" ", "") .. "Holder", UIParent)
        h:SetSize(BLIZZ_ICON, BLIZZ_ICON)
        h:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", PA_RIGHT_X, PA_DEFAULT_Y)
        h._contentW, h._contentH = 0, 0
        holders[kind] = h
    end
    return h
end

-- Icons start at this corner of their holder and grow away from it.
local function OriginPoint(cfg)
    local v = (cfg.growthY == "up") and "BOTTOM" or "TOP"
    local hz = (cfg.growthX == "right") and "LEFT" or "RIGHT"
    return v .. hz, v, hz
end

local function ResizeAuraButton(btn, size)
    btn:SetSize(size, size)
    local name = btn:GetName()
    local border = name and _G[name .. "Border"]
    -- Debuff (33x32) and weapon-enchant (32x32) overlays are fixed-size art
    -- around a 30px icon; keep their proportions at any icon size.
    if border and border.SetSize then
        local s = size / BLIZZ_ICON
        border:SetSize((name:find("^DebuffButton") and 33 or 32) * s, 32 * s)
    end
end

-- Place `count` buttons from `list` into `holder`; returns content w, h.
local function PlaceGrid(holder, list, count, cfg, perRow)
    local size = cfg.iconSize or 32
    local spX = cfg.spacingX or 5
    local spY = cfg.spacingY or 15
    local origin = OriginPoint(cfg)
    local dirX = (cfg.growthX == "right") and 1 or -1
    local dirY = (cfg.growthY == "up") and 1 or -1
    perRow = math.max(1, perRow or 8)
    for k = 1, count do
        local btn = list[k]
        local col = (k - 1) % perRow
        local row = math.floor((k - 1) / perRow)
        ResizeAuraButton(btn, size)
        btn:ClearAllPoints()
        btn:SetPoint(origin, holder, origin, dirX * col * (size + spX), dirY * row * (size + spY))
    end
    if count == 0 then return 0, 0 end
    local cols = math.min(count, perRow)
    local rows = math.ceil(count / perRow)
    return cols * size + (cols - 1) * spX, rows * size + (rows - 1) * spY
end

-- Sorting -------------------------------------------------------------------
local entryPool, entryCount = {}, 0
local sortList, placeList = {}, {}
local sortCfg, sortNow, sortIsBuff

local function AcquireEntry()
    entryCount = entryCount + 1
    local e = entryPool[entryCount]
    if not e then e = {}; entryPool[entryCount] = e end
    return e
end

local function Remaining(e)
    if not e.dur or e.dur <= 0 or not e.exp or e.exp <= 0 then return math.huge end
    return e.exp - sortNow
end

local function CompareEntries(a, b)
    -- "Your Buffs First" is a buff option; debuffs ignore it.
    if sortIsBuff and sortCfg.ownFirst and a.own ~= b.own then return a.own end
    local m = sortCfg.sortMethod
    if m == "timeDesc" or m == "timeAsc" then
        local ra, rb = Remaining(a), Remaining(b)
        if ra ~= rb then
            if m == "timeDesc" then return ra > rb end
            -- Shortest first; permanent (infinite) auras go last.
            return ra < rb
        end
    elseif m == "name" then
        if a.name ~= b.name then return (a.name or "") < (b.name or "") end
    end
    return a.idx < b.idx
end

local OWN_CASTERS = { player = true, pet = true, vehicle = true }

-- Collect, sort, filter and cap one aura family; returns placeList count.
local function BuildAuraList(prefix, maxIndex, filter, cfg, isBuff)
    local unit = (PlayerFrame and PlayerFrame.unit) or "player"
    wipe(sortList); wipe(placeList)
    entryCount = 0
    for i = 1, maxIndex do
        local btn = _G[prefix .. i]
        local name, _, _, _, _, duration, expirationTime, caster = UnitAura(unit, i, filter)
        if not name then break end
        if btn and not btn.consolidated then
            if isBuff and cfg.hidePermanent and (not duration or duration <= 0) then
                btn:Hide()
            else
                local e = AcquireEntry()
                e.btn, e.idx, e.name = btn, i, name
                e.dur, e.exp = duration, expirationTime
                e.own = (caster and OWN_CASTERS[caster]) and true or false
                sortList[#sortList + 1] = e
            end
        end
    end
    if (cfg.sortMethod and cfg.sortMethod ~= "index") or (isBuff and cfg.ownFirst) then
        sortCfg, sortNow, sortIsBuff = cfg, GetTime(), isBuff
        table.sort(sortList, CompareEntries)
    end
    local cap = isBuff and (cfg.maxBuffs or 32) or (cfg.maxDebuffs or 16)
    local n = 0
    for k = 1, #sortList do
        local btn = sortList[k].btn
        if k <= cap then
            n = n + 1
            placeList[n] = btn
            btn:Show()
        else
            btn:Hide()
        end
    end
    return n
end

-- Holder positions ------------------------------------------------------------
local function SavedPos(kind)
    local cfg = PA()
    return cfg and cfg[HOLDER_DEFS[kind].posKey]
end

-- Default placement pins the holder's growth-origin corner (like saved
-- positions do), so icons never slide as the holder grows. (xTR, yTR) is the
-- top-right corner of the first icon, relative to UIParent's TOPRIGHT.
local function SetDefaultOrigin(h, cfg, xTR, yTR)
    local origin, v, hz = OriginPoint(cfg)
    local size = cfg.iconSize or 32
    local x = (hz == "LEFT") and (xTR - size) or xTR
    local y = (v == "BOTTOM") and (yTR - size) or yTR
    h:SetPoint(origin, UIParent, "TOPRIGHT", x, y)
end

local function PositionHolder(kind, cfg)
    local h = Holder(kind)
    local pos = SavedPos(kind)
    h:ClearAllPoints()
    if pos and pos.point then
        h:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
        return
    end
    local spX, spY = cfg.spacingX or 5, cfg.spacingY or 15
    local origin, v, hz = OriginPoint(cfg)
    local dirX = (cfg.growthX == "right") and 1 or -1
    -- Defaults mirror Blizzard: consolidated icon + weapon enchants at the
    -- right edge, buffs continuing past them, debuffs below the buff rows.
    if kind == "enchants" then
        SetDefaultOrigin(h, cfg, PA_RIGHT_X, PA_DEFAULT_Y)
    elseif kind == "buffs" then
        local ench = Holder("enchants")
        if SavedPos("enchants") or ench._contentW > 0 then
            if ench._contentW > 0 then
                local farH = (hz == "LEFT") and "RIGHT" or "LEFT"
                h:SetPoint(origin, ench, v .. farH, dirX * spX, 0)
            else
                h:SetPoint(origin, ench, origin, 0, 0)
            end
        else
            SetDefaultOrigin(h, cfg, PA_BUFF_X, PA_DEFAULT_Y)
        end
    else -- debuffs
        local buffs = Holder("buffs")
        if SavedPos("buffs") then
            if v == "TOP" then
                h:SetPoint(origin, buffs, "BOTTOM" .. hz, 0, -spY)
            else
                h:SetPoint(origin, buffs, "TOP" .. hz, 0, spY)
            end
        else
            local aboveH = math.max(Holder("enchants")._contentH, buffs._contentH)
            SetDefaultOrigin(h, cfg, PA_RIGHT_X, PA_DEFAULT_Y - (aboveH > 0 and (aboveH + spY) or 0))
        end
    end
end

local function FinishHolder(h, w, hgt, cfg)
    h._contentW, h._contentH = w, hgt
    local size = cfg.iconSize or 32
    -- Keep a one-icon footprint while empty so the Unlock Mode mover and
    -- anything chained to this holder stay put.
    h:SetSize(math.max(w, size), math.max(hgt, size))
end

local enchantList = {}
local function LayoutEnchants(cfg)
    wipe(enchantList)
    -- Consolidated-buffs icon (CVar consolidateBuffs) is rightmost, as in
    -- Blizzard's layout.
    local cons = _G.ConsolidatedBuffs
    if cons and cons:IsShown() then enchantList[1] = cons end
    -- Count from numEnchants, not IsShown: TemporaryEnchantFrame_Hide runs
    -- BuffFrame_Update (and so this pass) BEFORE hiding the buttons.
    local numEnchants = (BuffFrame and BuffFrame.numEnchants) or 0
    for i = 1, math.min(numEnchants, 2) do
        local b = _G["TempEnchant" .. i]
        if b then enchantList[#enchantList + 1] = b end
    end
    local h = Holder("enchants")
    local w, hgt = PlaceGrid(h, enchantList, #enchantList, cfg, 3)
    FinishHolder(h, w, hgt, cfg)
end

local function LayoutBuffs(cfg)
    local n = BuildAuraList("BuffButton", BUFF_MAX_DISPLAY or 32, "HELPFUL", cfg, true)
    local h = Holder("buffs")
    local w, hgt = PlaceGrid(h, placeList, n, cfg, cfg.buffsPerRow or 8)
    FinishHolder(h, w, hgt, cfg)
end

local function LayoutDebuffs(cfg)
    local n = BuildAuraList("DebuffButton", DEBUFF_MAX_DISPLAY or 16, "HARMFUL", cfg, false)
    local h = Holder("debuffs")
    local w, hgt = PlaceGrid(h, placeList, n, cfg, cfg.debuffsPerRow or 8)
    FinishHolder(h, w, hgt, cfg)
end

local function LayoutAllInner(cfg)
    LayoutEnchants(cfg)
    LayoutBuffs(cfg)
    LayoutDebuffs(cfg)
    PositionHolder("enchants", cfg)
    PositionHolder("buffs", cfg)
    PositionHolder("debuffs", cfg)
end

local inLayout = false
local function LayoutAll()
    if inLayout or not LayoutEnabled() then return end
    inLayout = true
    local ok, err = pcall(LayoutAllInner, PA())
    inLayout = false
    if not ok then
        local handler = geterrorhandler and geterrorhandler()
        if handler then handler(err) end
    end
end
ns.PALayoutAll = LayoutAll

-- Post-hooks: every Blizzard layout pass is followed by ours. The globals are
-- FrameXML and exist before any addon loads.
if type(BuffFrame_Update) == "function" then
    hooksecurefunc("BuffFrame_Update", LayoutAll)
end
if type(BuffFrame_UpdateAllBuffAnchors) == "function" then
    hooksecurefunc("BuffFrame_UpdateAllBuffAnchors", LayoutAll)
end

-- Unlock Mode -------------------------------------------------------------------
local function HolderCorner(kind, cfg, cx, cy)
    -- Pin the growth-origin corner so the icons never slide when the holder's
    -- size changes as auras come and go.
    local h = Holder(kind)
    local corner = OriginPoint(cfg)
    local w, hgt = h:GetWidth() or BLIZZ_ICON, h:GetHeight() or BLIZZ_ICON
    local left, top = h:GetLeft(), h:GetTop()
    local x, y
    if left and top and not (cx and cy) then
        local scale = h:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local cxl = (left + w * 0.5) * scale - UIParent:GetWidth() * 0.5
        local cyl = (top - hgt * 0.5) * scale - UIParent:GetHeight() * 0.5
        cx, cy = cxl, cyl
    end
    cx, cy = cx or 0, cy or 0
    x = cx + ((corner:find("RIGHT") and 0.5) or -0.5) * w
    y = cy + ((corner:find("TOP") and 0.5) or -0.5) * hgt
    return { point = corner, relPoint = "CENTER", x = x, y = y }
end

local function RegisterPlayerAuraUnlockElements()
    if not (EllesmereUI.RegisterUnlockElements and EllesmereUI.MakeUnlockElement) then return end
    if BuffFrame and BuffFrame.auraFrames then return end
    local MK = EllesmereUI.MakeUnlockElement
    local elements = {}
    for _, kind in ipairs({ "buffs", "debuffs", "enchants" }) do
        local def = HOLDER_DEFS[kind]
        elements[#elements + 1] = MK({
            key = def.key,
            label = def.label,
            group = "Unit Frames",
            order = def.order,
            noResize = true,
            -- Holder bounds change as auras appear; keep them out of anchor and
            -- size-match graphs so dependent UI never shifts.
            noAnchorTarget = true,
            noAnchorTo = true,
            noSizeMatchTarget = true,
            getFrame = function() return Holder(kind) end,
            getSize = function()
                local h = Holder(kind)
                return h:GetWidth() or BLIZZ_ICON, h:GetHeight() or BLIZZ_ICON
            end,
            isHidden = function() return not LayoutEnabled() end,
            savePos = function(_, point, _relPoint, x, y)
                if not point then return end
                local cfg = PA()
                if not cfg then return end
                if point == "CENTER" then
                    cfg[def.posKey] = HolderCorner(kind, cfg, x, y)
                else
                    cfg[def.posKey] = HolderCorner(kind, cfg)
                end
                LayoutAll()
            end,
            loadPos = function()
                local pos = SavedPos(kind)
                if pos then
                    return { point = pos.point, relPoint = pos.relPoint or pos.point, x = pos.x or 0, y = pos.y or 0 }
                end
                return nil
            end,
            clearPos = function()
                local cfg = PA()
                if cfg then cfg[def.posKey] = nil end
                LayoutAll()
            end,
            applyPos = function() LayoutAll() end,
        })
    end
    EllesmereUI:RegisterUnlockElements(elements, "EllesmereUIUnitFrames")
end


-------------------------------------------------------------------------------
--  External Defensives Frame -- standalone EUI frame showing the external
--  defensive buffs currently on the player (Pain Suppression, Ironbark, ...),
--  matched by the engine's native EXTERNAL_DEFENSIVE aura filter. Cheap by
--  construction: the C side filters the enumeration (almost always zero
--  matches), the event is player-only UNIT_AURA, countdowns render through
--  the engine's Cooldown widget (no ticker, no OnUpdate), and nothing --
--  frames, font object, event registration -- exists until first enabled.
-------------------------------------------------------------------------------
local EDF_FILTER  = "HELPFUL|EXTERNAL_DEFENSIVE"
local EDF_SPACING = 4
local C_UA = C_UnitAuras
local EDF_GetAuraDuration = C_UA and C_UA.GetAuraDuration
local EDF_GetAppCount     = C_UA and C_UA.GetAuraApplicationDisplayCount
-- Classification tokens are NOT slot-fetch filters on 12.0 -- membership is
-- tested per aura instance, exactly like ns.EUIAuraFilter does for the unit
-- frame elements (fetch broad HELPFUL, then IsAuraFilteredOutByInstanceID).
local EDF_IsFilteredOut   = C_UA and C_UA.IsAuraFilteredOutByInstanceID

local edfRoot
local edfButtons = {}
local edfEvt
local edfFont
local edfIDs   = {}  -- ordered shown auraInstanceIDs
local edfIcons = {}  -- [auraInstanceID] = icon fileID

local function ED()
    local db = ns.db
    return db and db.profile and db.profile.externalDefensives
end

local function EDF_StyleButton(btn, cfg)
    local size = cfg.iconSize or 32
    btn:SetSize(size, size)
    btn:ClearAllPoints()
    -- Growth direction: the first icon pins to one edge of the frame and
    -- later icons extend toward the other.
    if (cfg.growDirection or "right") == "left" then
        btn:SetPoint("RIGHT", edfRoot, "RIGHT", -((btn._index - 1) * (size + EDF_SPACING)), 0)
    else
        btn:SetPoint("LEFT", edfRoot, "LEFT", (btn._index - 1) * (size + EDF_SPACING), 0)
    end

    local z = cfg.iconZoom or ICON_ZOOM
    btn._icon:SetTexCoord(z, 1 - z, z, 1 - z)

    local cd = btn._cd
    if cd.SetHideCountdownNumbers then
        cd:SetHideCountdownNumbers(cfg.showText == false)
    end
    -- SetCountdownFont takes the NAME of a named font object, not the object.
    if edfFont and cd.SetCountdownFont then cd:SetCountdownFont("EUI_EDF_CountdownFont") end
    if btn._count then
        local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames") or STANDARD_TEXT_FONT
        EllesmereUI.ApplyIconTextFont(btn._count, fontPath, cfg.textSize or 11, "unitFrames")
    end

    local bs = cfg.borderSize or 1
    local host = btn._borderHost
    host:SetFrameLevel(cfg.borderBehind and math.max(0, btn:GetFrameLevel() - 1) or (btn:GetFrameLevel() + 2))
    EllesmereUI.ApplyBorderStyle(host, bs,
        cfg.borderR or 0, cfg.borderG or 0, cfg.borderB or 0, cfg.borderA or 1,
        cfg.borderTexture or "solid",
        cfg.borderTextureOffset, cfg.borderTextureOffsetY,
        cfg.borderTextureShiftX, cfg.borderTextureShiftY,
        "unitframes", bs)
end

local function EDF_CreateButton(i)
    local btn = EllesmereUI.SafeCreateFrame("Frame", nil, edfRoot)
    btn._index = i
    btn:EnableMouse(false)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    btn._icon = icon

    local cd = EllesmereUI.SafeCreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
    cd:SetAllPoints()
    cd:SetReverse(true)
    if cd.SetDrawEdge then cd:SetDrawEdge(false) end
    btn._cd = cd

    local borderHost = EllesmereUI.SafeCreateFrame("Frame", nil, btn)
    borderHost:SetAllPoints(btn)
    borderHost:EnableMouse(false)
    btn._borderHost = borderHost

    -- Count + border live on a host above the cooldown, so the permanent-aura
    -- alpha mask on the cd (see EDF_Update) never takes them down with it.
    local txtHost = EllesmereUI.SafeCreateFrame("Frame", nil, btn)
    txtHost:SetAllPoints()
    txtHost:SetFrameLevel(cd:GetFrameLevel() + 1)
    local cnt = txtHost:CreateFontString(nil, "OVERLAY")
    -- Baseline font at creation: EDF_StyleButton re-points this at the user's
    -- configured font, but the button is already in edfButtons by then, so a
    -- styling pass that fails partway would otherwise leave a font-less
    -- FontString that throws "Font not set" on every later SetText.
    cnt:SetFont(EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames")
        or STANDARD_TEXT_FONT, 11, "")
    cnt:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    btn._count = cnt

    edfButtons[i] = btn
    local cfg = ED()
    if cfg then EDF_StyleButton(btn, cfg) end
    return btn
end

local function EDF_IsExternal(iid)
    return iid and EDF_IsFilteredOut
        and not EDF_IsFilteredOut("player", iid, EDF_FILTER)
end

-- Arm one button's engine-rendered pieces (duration swipe/countdown + count).
local function EDF_ArmButton(btn, iid)
    local cd = btn._cd
    if cd and EDF_GetAuraDuration then
        local durObj = EDF_GetAuraDuration("player", iid)
        if durObj and cd.SetCooldownFromDurationObject then
            cd:SetCooldownFromDurationObject(durObj)
            -- Permanent/no-duration auras return a degenerate (0,0) duration
            -- whose armed cooldown strobes; mask it with alpha.
            if durObj.IsZero and cd.SetAlphaFromBoolean then
                cd:SetAlphaFromBoolean(durObj:IsZero(), 0, 1)
            elseif cd.SetAlpha then
                cd:SetAlpha(1)
            end
        else
            cd:Clear()
        end
    end
    if btn._count then
        if EDF_GetAppCount then
            btn._count:SetText(EDF_GetAppCount("player", iid, 2, 1000) or "")
        else
            btn._count:SetText("")
        end
    end
end

local function EDF_Display()
    local n = #edfIDs
    for i = 1, n do
        local iid = edfIDs[i]
        local btn = edfButtons[i] or EDF_CreateButton(i)
        btn._icon:SetTexture(edfIcons[iid])
        EDF_ArmButton(btn, iid)
        btn:Show()
    end
    for i = n + 1, #edfButtons do edfButtons[i]:Hide() end
end

local function EDF_FullScan()
    wipe(edfIDs); wipe(edfIcons)
    if C_UA and C_UA.GetAuraSlots and C_UA.GetAuraDataBySlot then
        local slots = { C_UA.GetAuraSlots("player", "HELPFUL") }
        for i = 2, #slots do
            local aura = C_UA.GetAuraDataBySlot("player", slots[i])
            local iid = aura and aura.auraInstanceID
            if iid and EDF_IsExternal(iid) then
                edfIDs[#edfIDs + 1] = iid
                edfIcons[iid] = aura.icon
            end
        end
    end
end

-- Incremental UNIT_AURA processing: steady-state cost is proportional to the
-- CHANGE (usually one added/removed aura tested with one C call), never to
-- the player's full buff list. Full rescans only on login/full updates.
local function EDF_Update(_, _, _, updateInfo)
    local cfg = ED()
    if not (cfg and cfg.enabled and edfRoot) then return end

    if not updateInfo or updateInfo.isFullUpdate then
        EDF_FullScan()
        EDF_Display()
        return
    end

    local changed = false
    if updateInfo.addedAuras then
        for _, aura in ipairs(updateInfo.addedAuras) do
            local iid = aura.auraInstanceID
            if aura.isHelpful and iid and not edfIcons[iid] and EDF_IsExternal(iid) then
                edfIDs[#edfIDs + 1] = iid
                edfIcons[iid] = aura.icon
                changed = true
            end
        end
    end
    if updateInfo.removedAuraInstanceIDs then
        for _, iid in ipairs(updateInfo.removedAuraInstanceIDs) do
            if edfIcons[iid] then
                edfIcons[iid] = nil
                for i = #edfIDs, 1, -1 do
                    if edfIDs[i] == iid then table.remove(edfIDs, i); break end
                end
                changed = true
            end
        end
    end
    if changed then
        EDF_Display()
    elseif updateInfo.updatedAuraInstanceIDs then
        -- Refresh duration/stacks in place for tracked auras only.
        for _, iid in ipairs(updateInfo.updatedAuraInstanceIDs) do
            if edfIcons[iid] then
                for i = 1, #edfIDs do
                    if edfIDs[i] == iid then
                        local btn = edfButtons[i]
                        if btn then EDF_ArmButton(btn, iid) end
                        break
                    end
                end
            end
        end
    end
end

local function EDF_ApplyStyle()
    local cfg = ED()
    if not (cfg and edfRoot) then return end
    if edfFont then
        local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames") or STANDARD_TEXT_FONT
        -- Icon-text convention: forced "OUTLINE, SLUG" like every other unit
        -- frame icon text, with the global "Outline Icon Text" setting able
        -- to route this to the user's font + font outline instead.
        EllesmereUI.ApplyIconTextFont(edfFont, fontPath, cfg.textSize or 11, "unitFrames")
    end
    local size = cfg.iconSize or 32
    edfRoot:SetSize(4 * size + 3 * EDF_SPACING, size)
    for _, btn in ipairs(edfButtons) do EDF_StyleButton(btn, cfg) end
end

local function EDF_ApplyPosition()
    if not edfRoot then return end
    local cfg = ED()
    local pos = cfg and cfg.unlockPos
    edfRoot:ClearAllPoints()
    if pos and pos.point then
        edfRoot:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    else
        edfRoot:SetPoint("CENTER", UIParent, "CENTER", 0, -220)
    end
end

local function EDF_RegisterUnlock()
    if not (EllesmereUI.RegisterUnlockElements and EllesmereUI.MakeUnlockElement) then return end
    local MK = EllesmereUI.MakeUnlockElement
    EllesmereUI:RegisterUnlockElements({
        MK({
            key      = "EUF_ExternalDefensives",
            label    = "External Defensives",
            group    = "Unit Frames",
            order    = 450,
            noResize = true,
            getFrame = function() return edfRoot end,
            getSize  = function()
                local cfg = ED()
                local size = (cfg and cfg.iconSize) or 32
                return 4 * size + 3 * EDF_SPACING, size
            end,
            isHidden = function()
                local cfg = ED()
                return not (cfg and cfg.enabled)
            end,
            savePos = function(_, point, relPoint, x, y)
                if not point then return end
                local cfg = ED(); if not cfg then return end
                cfg.unlockPos = { point = point, relPoint = relPoint or point, x = x, y = y }
                if not EllesmereUI._unlockActive then EDF_ApplyPosition() end
            end,
            loadPos = function()
                local cfg = ED()
                local pos = cfg and cfg.unlockPos
                if not pos then return nil end
                return { point = pos.point, relPoint = pos.relPoint or pos.point, x = pos.x, y = pos.y }
            end,
            clearPos = function()
                local cfg = ED()
                if cfg then cfg.unlockPos = nil end
                EDF_ApplyPosition()
            end,
            applyPos = EDF_ApplyPosition,
        }),
    }, "EllesmereUIUnitFrames")
end

-- Live enable/disable + full restyle. Zero footprint while never enabled:
-- no frames, no font object, no event registration.
local function EDF_Setup()
    local cfg = ED()
    local enabled = cfg and cfg.enabled
    if enabled and not edfRoot then
        edfRoot = EllesmereUI.SafeCreateFrame("Frame", "EUF_ExternalDefensives", UIParent)
        edfRoot:EnableMouse(false)
        edfFont = CreateFont("EUI_EDF_CountdownFont")
        edfEvt = EllesmereUI.SafeCreateFrame("Frame")
        edfEvt:SetScript("OnEvent", EDF_Update)
        EDF_RegisterUnlock()
    end
    if not edfRoot then return end
    if enabled then
        edfEvt:RegisterUnitEvent("UNIT_AURA", "player")
        EDF_ApplyPosition()
        EDF_ApplyStyle()
        edfRoot:Show()
        EDF_Update()
    else
        edfEvt:UnregisterEvent("UNIT_AURA")
        edfRoot:Hide()
    end
end
ns.RefreshExternalDefensives = EDF_Setup

local edfInit = EllesmereUI.SafeCreateFrame("Frame")
edfInit:RegisterEvent("PLAYER_LOGIN")
edfInit:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    -- Same UF-db-init delay the skin below uses.
    C_Timer.After(1, EDF_Setup)
end)

-------------------------------------------------------------------------------
--  Initialization
-------------------------------------------------------------------------------
local initFrame = EllesmereUI.SafeCreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")

        -- Delay to let UF db initialize
        C_Timer.After(1, function()
            -- Movers are registered always; they hide themselves while the
            -- styled buffs & debuffs option is off (Blizzard layout then).
            RegisterPlayerAuraUnlockElements()

            local cfg = PA()
            if not cfg or not cfg.enabled then return end

            -- Initial skin pass
            RefreshAll()

        end)
    end
end)
