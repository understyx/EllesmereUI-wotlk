--------------------------------------------------------------------------------
--  EllesmereUI_Locale.lua
--  Central multi-language engine for the EllesmereUI options panel, unlock mode,
--  and custom popups/tooltips. Short in-game STATUS text is also in scope where a
--  locale provides it (raid frame DEAD/OFFLINE/AFK, nameplate "Interrupted",
--  auto-repair chat feedback) -- untranslated keys fall back to English silently.
--
--  Design: "translate the pixels, never the data." Translation is applied at the
--  render boundary (the :SetText call) inside the shared widget builders, so the
--  English identity fields used for search, page dispatch, and unlock-mode routing
--  keep byte-matching English for free. This file owns only the primitives.
--
--  TIMING: SavedVariables (EllesmereUIDB, which holds the manual language override)
--  are NOT available at file-scope -- they load at ADDON_LOADED. So locale files
--  populate their data unconditionally at load, and the engine resolves the
--  EFFECTIVE locale (client locale + override) and activates the matching catalog
--  at ADDON_LOADED. The options panel renders much later, so this is always in time.
--
--  Zero rendering impact on English: when the effective locale is enUS/enGB,
--  the active catalog is nil and L/Lf/EnKey return the input unchanged, so every
--  :SetText receives byte-identical text. (Locale tables still load into memory,
--  but they are never read on an English client.)
--------------------------------------------------------------------------------
local ADDON_NAME = ...

EllesmereUI = EllesmereUI or {}
local EllesmereUI = EllesmereUI

local type, tonumber, pairs, select = type, tonumber, pairs, select
local GetLocale = GetLocale
local CreateFrame = EllesmereUI.SafeCreateFrame

local SUPPORTED = {
    enUS = true, deDE = true, esES = true, esMX = true, frFR = true,
    itIT = true, ptBR = true, ruRU = true, koKR = true, zhCN = true, zhTW = true,
}

-- Per-locale translation tables, keyed by locale code. Filled at load by the
-- Locales/<code>.lua files via RegisterLocale(). The active one is selected later.
local localeData = {}

-- The currently active translation table (nil = English / identity), and the
-- reverse (translation -> English) map used by EnKey. Both are (re)assigned by
-- Activate(); L/EnKey close over these upvalues so they always see the latest.
local activeCatalog = nil
local reverse = {}

--------------------------------------------------------------------------------
--  Translation API
--------------------------------------------------------------------------------

-- The translator. Identity when no catalog is active (English, or before the
-- catalog is resolved). Otherwise looks up the English key; guards short-circuit
-- non-strings, empty, pure numbers, and letterless strings like hex/coords.
local function L(s)
    local cat = activeCatalog
    if not cat then return s end
    if type(s) ~= "string" or s == "" then return s end
    if tonumber(s) ~= nil then return s end
    if not s:find("%a") then return s end
    local v = cat[s]
    if type(v) == "string" then return v end
    return s   -- untranslated key -> silent English fallback
end
EllesmereUI.L = L

-- Format helper for the hard-case long tail. Uses WoW positional %1$s / %2$d
-- specifiers so translators can reorder placeholders for other word orders.
EllesmereUI.Lf = function(s, ...)
    local t = L(s)
    if type(t) ~= "string" or select("#", ...) == 0 then return t end
    return t:format(...)
end

-- Reverse-map identity primitive. Where code reads a rendered FontString back
-- and compares it to an English literal, EnKey maps the on-screen translation
-- back to English so the comparison still matches. Identity on English.
EllesmereUI.EnKey = function(s)
    if type(s) ~= "string" then return s end
    return reverse[s] or s
end

-- Entry point every Locales/<code>.lua file calls. Returns the per-locale table
-- to populate. Files load before the override is known, so EVERY locale file
-- populates its own table; the engine selects the active one at ADDON_LOADED.
EllesmereUI.RegisterLocale = function(code)
    local t = localeData[code]
    if not t then t = {}; localeData[code] = t end
    return t
end

--------------------------------------------------------------------------------
--  Resolve + activate the effective locale
--------------------------------------------------------------------------------
-- The client's own default font, captured before anything can overwrite the
-- global. Blizzard defines it per client locale, so on a native ruRU / koKR /
-- zhCN / zhTW client it is always a file that exists AND carries the glyphs.
local CLIENT_FONT = _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- Candidate glyph fonts per non-Latin locale, best first. File names differ
-- between client generations (3.3.5a ships FRIZQT__/ZYKai_T, retail ships
-- FRIZQT___CYR/ARKai_T), so every candidate is probed and only one that
-- actually loads is used. A missing file makes SetFont fail, which leaves a
-- fresh FontString without a font and every SetText on it errors "Font not set".
-- Simplified and Traditional Chinese stay separate so a Traditional reader
-- never gets Simplified glyph forms.
local GLYPH_CANDIDATES = {
    ruRU = { "Fonts\\FRIZQT___CYR.TTF" },
    koKR = { "Fonts\\2002.TTF", "Fonts\\2002B.TTF" },
    zhCN = { "Fonts\\ZYKai_T.ttf", "Fonts\\ARKai_T.ttf", "Fonts\\ZYHei.ttf" },
    zhTW = { "Fonts\\bLEI00D.ttf", "Fonts\\bHEI01B.ttf", "Fonts\\bHEI00M.ttf" },
}

local probeFS
local function FontLoads(path)
    if not probeFS then
        local f = CreateFrame("Frame")
        f:Hide()
        probeFS = f:CreateFontString(nil, "BACKGROUND")
    end
    -- Reset to a known-good face first so a failed SetFont is detectable via
    -- GetFont even if SetFont returns nothing on this client.
    probeFS:SetFont(CLIENT_FONT, 12, "")
    if path == CLIENT_FONT then return true end
    local ok = probeFS:SetFont(path, 12, "")
    return (ok and true) or probeFS:GetFont() == path
end
EllesmereUI._LocaleFontLoads = FontLoads

local function GlyphFont(locale)
    local list = GLYPH_CANDIDATES[locale]
    if not list then return nil end   -- Latin locale: bundled fonts are fine
    -- Native client for this language: Blizzard's own default font is right.
    if GetLocale() == locale then return CLIENT_FONT end
    -- Manual language override on a different client: try the known files.
    for i = 1, #list do
        if FontLoads(list[i]) then return list[i] end
    end
    -- Nothing glyph-capable installed. Still return a font that loads, so text
    -- shows (possibly as boxes) instead of erroring.
    return CLIENT_FONT
end

-- Safety net for every language: if any SetFont call leaves a FontString or
-- EditBox with no font at all (bad path, removed SharedMedia addon, invalid
-- size), give it a working font so the next SetText cannot error with
-- "Font not set". Only acts when GetFont() is nil, so a successful SetFont is
-- untouched. The fallback mirrors the locale choice above.
do
    local busy = false
    local function Rescue(self, _, size, flags)
        if busy or self:GetFont() then return end
        busy = true
        if type(size) ~= "number" or size <= 0 then size = 12 end
        local path = EllesmereUI._localeFont or CLIENT_FONT
        self:SetFont(path, size, flags or "")
        if not self:GetFont() then self:SetFont(CLIENT_FONT, size, "") end
        busy = false
    end
    local holder = CreateFrame("Frame")
    local fs = holder:CreateFontString()
    local eb = CreateFrame("EditBox", nil, holder)
    eb:SetAutoFocus(false)
    eb:Hide()
    for _, obj in ipairs({ fs, eb }) do
        local mt = getmetatable(obj)
        local index = mt and mt.__index
        if type(index) == "table" and type(index.SetFont) == "function" then
            hooksecurefunc(index, "SetFont", Rescue)
        end
    end
end

local function Activate()
    local client = GetLocale()
    if client == "enGB" then client = "enUS" end
    if not SUPPORTED[client] then client = "enUS" end

    -- Manual override (global saved var; nil/unavailable falls back to client).
    local override = EllesmereUIDB and EllesmereUIDB.displayLocale
    if override == "auto" or not SUPPORTED[override or ""] then override = nil end

    local locale = override or client
    EllesmereUI.LOCALE     = locale
    EllesmereUI.IS_ENGLISH = (locale == "enUS")
    EllesmereUI._localeFont = GlyphFont(locale)

    reverse = {}
    if locale == "enUS" then
        activeCatalog = nil
    else
        local src = localeData[locale]
        if src then
            -- Resolve the "= true" keep-English sentinel and build the reverse map.
            for k, v in pairs(src) do
                if v == true then src[k] = k; v = k end
                -- Prefer all-uppercase keys when two keys share a translation
                -- in some locales, so EnKey() resolves section headers correctly.
                if type(v) == "string" and type(k) == "string"
                    and (not reverse[v] or (k == k:upper() and reverse[v] ~= reverse[v]:upper())) then
                    reverse[v] = k
                end
            end
        end
        activeCatalog = src   -- nil if no locale file shipped for this code
    end
end

-- Preliminary pass at file-load: SavedVariables are not loaded yet, so this
-- resolves the CLIENT locale only and sets the glyph font for EllesmereUI.lua
-- (which reads EllesmereUI._localeFont at its own file-load). The active catalog
-- is filled at ADDON_LOADED below, once the locale files have populated and the
-- override is readable.
Activate()

-- Re-resolve once SavedVariables (the override) are available and every locale
-- file has populated. Nothing renders before this point.
local f = EllesmereUI.SafeCreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, _, loaded)
    if loaded == ADDON_NAME then
        self:UnregisterEvent("ADDON_LOADED")
        Activate()
    end
end)
