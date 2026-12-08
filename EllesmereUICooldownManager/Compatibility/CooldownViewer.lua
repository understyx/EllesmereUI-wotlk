local addonName, ns = ...

-- This file globally polyfills the Retail C_CooldownViewer API for WotLK 3.3.5a.
-- We do this to decouple the data layer from EllesmereUI's internal namespaces,
-- allowing standard Retail renderer code to work unchanged on older clients
-- and making this Cooldown logic reusable for other addons.
-- Note: Runtime behavior requires in-client verification.

_G.C_CooldownViewer = _G.C_CooldownViewer or {}

-------------------------------------------------------------------------------
-- CDM-wide event dispatcher
--
-- This file loads first in the child addon's TOC, so the dispatcher is created
-- early enough for the compatibility catalog's login initialization.  The
-- event-indexed subscriber lists let the compatibility layer, main CDM, and
-- Snapshot Tracker share one native registration without using the Lite event
-- API, whose event table currently supports only one handler per event.
-------------------------------------------------------------------------------
local eventDispatcher = EllesmereUI.SafeCreateFrame("Frame")
local eventCallbacks = {}
local eventSubscribers = {}
local dispatcherRegistrations = {}

ns.CDMEventDispatcher = eventDispatcher
ns.CDMEventCallbacks = eventCallbacks

local function ReportCDMEventError(err)
    local handler = geterrorhandler and geterrorhandler()
    if handler then pcall(handler, err) end
end

local function CopyUnitFilter(units)
    if not units then return nil, nil end
    local filter, ordered = {}, {}
    for i = 1, #units do
        local unit = units[i]
        if type(unit) ~= "string" then
            error("CDM unit-event filters must be unit-token strings", 3)
        end
        if not filter[unit] then
            filter[unit] = true
            ordered[#ordered + 1] = unit
        end
    end
    if #ordered == 0 then
        error("CDM unit-event filters cannot be empty", 3)
    end
    return filter, ordered
end

local function EnsureDispatcherRegistration(event, units)
    local registration = dispatcherRegistrations[event]
    if not registration then
        if units then
            local filter, ordered = CopyUnitFilter(units)
            registration = { unitFiltered = true, units = filter, orderedUnits = ordered }
            eventDispatcher:RegisterUnitEvent(event, unpack(ordered))
        else
            registration = { unitFiltered = false }
            eventDispatcher:RegisterEvent(event)
        end
        dispatcherRegistrations[event] = registration
        return
    end

    -- A broad listener upgrades the shared native registration to broad. Each
    -- unit-filtered subscriber still applies its own filter during fan-out.
    if not units then
        if registration.unitFiltered then
            registration.unitFiltered = false
            registration.units = nil
            registration.orderedUnits = nil
            eventDispatcher:RegisterEvent(event)
        end
        return
    end
    if not registration.unitFiltered then return end

    -- Merge unit tokens when future subscribers need different filters. Wrath's
    -- compatibility RegisterUnitEvent accepts two tokens, so fall back to one
    -- broad native wakeup if the union grows larger; callback filtering below
    -- still preserves each subscriber's requested units.
    local changed = false
    for i = 1, #units do
        local unit = units[i]
        if type(unit) ~= "string" then
            error("CDM unit-event filters must be unit-token strings", 3)
        end
        if not registration.units[unit] then
            registration.units[unit] = true
            registration.orderedUnits[#registration.orderedUnits + 1] = unit
            changed = true
        end
    end
    if changed then
        if #registration.orderedUnits <= 2 then
            eventDispatcher:RegisterUnitEvent(event, unpack(registration.orderedUnits))
        else
            registration.unitFiltered = false
            registration.units = nil
            registration.orderedUnits = nil
            eventDispatcher:RegisterEvent(event)
        end
    end
end

-- Register one logical subscriber for a set of broad and/or unit-filtered
-- events. The callback is exposed by owner key for diagnostics and late-loaded
-- CDM integrations, while fan-out remains event-specific on the hot path.
function ns.RegisterCDMEventCallback(owner, callback, events, unitEvents)
    if type(owner) ~= "string" or type(callback) ~= "function" then
        error("Usage: RegisterCDMEventCallback(\"owner\", callback [, events [, unitEvents]])", 2)
    end
    if eventCallbacks[owner] then
        error("CDM event callback already registered for " .. owner, 2)
    end
    eventCallbacks[owner] = callback

    local subscribed = {}
    local function Subscribe(event, units)
        if type(event) ~= "string" then
            error("CDM event names must be strings", 3)
        end
        if subscribed[event] then
            error("Duplicate CDM event subscription for " .. owner .. ": " .. event, 3)
        end
        subscribed[event] = true

        local unitFilter = CopyUnitFilter(units)
        EnsureDispatcherRegistration(event, units)

        local listeners = eventSubscribers[event]
        if not listeners then
            listeners = {}
            eventSubscribers[event] = listeners
        end
        listeners[#listeners + 1] = { owner = owner, units = unitFilter }
    end

    for i = 1, #(events or {}) do Subscribe(events[i]) end
    for event, units in pairs(unitEvents or {}) do Subscribe(event, units) end
end

-- Dynamic consumers (such as Raid Cooldowns) can leave the shared bus
-- completely when disabled. Static CDM subscribers never call this path.
function ns.UnregisterCDMEventCallback(owner)
    if type(owner) ~= "string" or not eventCallbacks[owner] then return end
    eventCallbacks[owner] = nil
    local emptyEvents = {}
    for event, listeners in pairs(eventSubscribers) do
        for i = #listeners, 1, -1 do
            if listeners[i].owner == owner then table.remove(listeners, i) end
        end
        if #listeners == 0 then
            emptyEvents[#emptyEvents + 1] = event
        end
    end
    for i = 1, #emptyEvents do
        local event = emptyEvents[i]
        eventSubscribers[event] = nil
        dispatcherRegistrations[event] = nil
        eventDispatcher:UnregisterEvent(event)
    end
end

-- Cross-module facade. Keeping the dispatcher itself private prevents callers
-- from bypassing its filtering and fault isolation.
EllesmereUI.RegisterCDMEventCallback = ns.RegisterCDMEventCallback
EllesmereUI.UnregisterCDMEventCallback = ns.UnregisterCDMEventCallback

eventDispatcher:SetScript("OnEvent", function(self, event, ...)
    local listeners = eventSubscribers[event]
    if not listeners then return end
    local unit = ...
    for i = 1, #listeners do
        local subscription = listeners[i]
        if not subscription.units or subscription.units[unit] then
            local callback = eventCallbacks[subscription.owner]
            if callback then
                -- Separate frames isolated these handlers before consolidation;
                -- preserve that fault boundary so one subsystem cannot starve
                -- the remaining subscribers for the same event.
                local ok, err = pcall(callback, self, event, ...)
                if not ok then ReportCDMEventError(err) end
            end
        end
    end
end)

-- Internal Data Models
local definitions = {}      -- cooldownID -> definition schema
local availability = {}     -- cooldownID -> { isKnown = boolean, activeSpellID = number, activeAuraSpellID = number }
local runtimeState = {}     -- cooldownID -> cooldown state plus matched aura identity/duration/stacks
local categories = {}       -- categoryID -> array of cooldownIDs
local executeCooldownIDs = {} -- compact list for health/resource-only visual refreshes
local cooldownIDsByKey = {} -- definition key -> cooldownID (curated spec defaults)
local canonicalRankByID = {} -- any listed rank -> highest listed rank of the same spell

-- Saved assignments hold whichever rank was known when they were made, while
-- routing compares against the currently learned rank. Group each
-- definition's ranks by spell name (a list may mix spells, e.g. cat and bear
-- Mangle) and map every rank to the highest one. The first definition to list
-- an ID owns its mapping, so class files take precedence over shared catalogs.
local function IndexRankFamily(def)
    local ids = def.spellIDs
    if type(ids) ~= "table" or #ids < 2 or not GetSpellInfo then return end
    local canonicalByName = {}
    for i = #ids, 1, -1 do
        local id = ids[i]
        local name = GetSpellInfo(id)
        if name then
            canonicalByName[name] = canonicalByName[name] or id
            if canonicalRankByID[id] == nil then
                canonicalRankByID[id] = canonicalByName[name]
            end
        end
    end
end

-- 3.3.5 has no override spells, so the retail "base spell" relation maps onto
-- spell ranks. The CDM variant helpers, icon ordering and per-spell settings
-- already treat a spell and its base as one identity through this API.
if C_Spell and not C_Spell.GetBaseSpell then
    C_Spell.GetBaseSpell = function(spellID)
        return canonicalRankByID[spellID] or spellID
    end
end

-- Stable definition keys survive cooldownID renumbering, so curated defaults
-- name entries by key and resolve the numeric handle (plus its category) here.
function ns.GetCooldownIDForDefinitionKey(key)
    local cdID = cooldownIDsByKey[key]
    local def = cdID and definitions[cdID]
    if not def then return nil end
    return cdID, def.category
end

-- Resolve a selected multi-aura row even when its adapter is currently
-- inactive and therefore absent from the live viewer pool. Used by the CDM
-- per-icon menu to edit the aura that is active when a group row is clicked.
function ns.GetCooldownIDForMultiAuraSpellID(spellID)
    if type(spellID) ~= "number" then return nil end
    for cdID, def in pairs(definitions) do
        local auraIDs = def.auraSpellIDs
        if def.spellID == spellID and auraIDs and #auraIDs > 1 then
            return cdID
        end
    end
end

-- Proc rows saved in assignedSpells (including the default "procs" bar) do
-- not carry parallel cooldownID preview metadata. Resolve their definition
-- only when a per-icon menu is opened.
function ns.GetCooldownIDForProcAuraSpellID(spellID)
    if type(spellID) ~= "number" then return nil end
    for cdID, def in pairs(definitions) do
        if def.category == CDM_CATEGORY_BUFF_ICON
           and (def.isEquipmentProc or def.isItemSetProc or def.isTalentProc or def.procSource)
           and (def.auraSpellID == spellID or def.spellID == spellID) then
            return cdID
        end
    end
end

-- Raid Cooldowns is a separate optional addon and usually loads after CDM.
-- Let its catalog merge the definitions that were already registered here.
function EllesmereUI.MergeCDMRaidCooldownCatalog(catalog)
    if not catalog or not catalog.MergeCDMDefinition then return end
    for _, def in pairs(definitions) do
        catalog:MergeCDMDefinition(def)
    end
end
local adapters = {}         -- cooldownID -> native adapter frame
-- cooldownID -> { [barKey] = mirror adapter frame }. A spell placed on more
-- than one CDM bar renders its primary adapter on the highest-priority bar and
-- one mirror adapter per additional bar. Mirrors share the cooldownID's
-- runtime state and are repainted with the primary, but are never yielded by
-- pool enumeration: only the reanchor pass acquires them, per bar.
local mirrors = {}
local internalCooldownIDsByAura = {} -- proc aura spellID -> array of cooldownIDs
local auraTagsBySpellID = {} -- aura spellID -> normalized tag set

-- The renderer expects the objects returned by itemFramePool to be real,
-- anchorable frames.  A Lua table can expose GetSpellID/cooldownInfo, but it
-- cannot own textures or be placed on a CDM bar, so catalog entries would be
-- discovered without ever producing pixels on screen.
local viewerNamesByCategory = {
    [1] = "EssentialCooldownViewer",
    [2] = "UtilityCooldownViewer",
    [3] = "BuffIconCooldownViewer",
    [4] = "BuffBarCooldownViewer",
    [5] = "DebuffIconCooldownViewer",
}

-- Caching
local cachedPlayerAuras = {}
-- Player auras by localized name, for definitions that set matchAuraByName.
-- Catalog entries built from other sources (WeakAuras packs match by name) may
-- carry a rank or talent ID instead of the live aura's own ID.
local cachedPlayerAurasByName = {}
local cachedTargetDebuffs = {}
local cachedTargetDebuffsAnySource = {}
local cachedTargetDebuffsAnySourceByName = {}
-- Helpful auras whose definition opts into auraUnit="smartGroup" are cached
-- separately from player auras.  These are deliberately definition-driven:
-- the UI never exposes a generic unit-scope switch, and only curated spells
-- such as Beacon of Light / Earth Shield pay the group scanning cost.
local smartGroupAuraSpellIDs = {}
local smartGroupAuraClasses = {}
local cachedSmartGroupAuras = {}
local smartGroupAurasByGUID = {}
local smartGroupGUIDByUnit = {}
local smartGroupDirtyUnits = {}
local smartGroupUnitOrder = {}
local cachedAuraTime = 0

-- Retail accepts a spell ID through C_Spell.IsSpellUsable. On legacy clients,
-- the equivalent IsUsableSpell call is safest with the learned spell name:
-- some 3.3.5 implementations interpret a numeric argument as a spellbook slot,
-- which makes execute abilities answer unusable forever. Normalize the legacy
-- 1/nil results to booleans while preserving nil when no usability API exists.
local function QuerySpellUsable(spellID)
    if C_Spell and C_Spell.IsSpellUsable then
        local usable = C_Spell.IsSpellUsable(spellID)
        return usable == true or usable == 1
    end
    if not IsUsableSpell then return nil end

    local query = spellID
    if type(spellID) == "number" and GetSpellInfo then
        query = GetSpellInfo(spellID) or spellID
    end
    local usable = IsUsableSpell(query)
    return usable == true or usable == 1
end

-- Some 3.3.5 cores intermittently lose UnitAura's caster token (and may also
-- return an empty HARMFUL|PLAYER view), notably after the player is
-- resurrected.  Keep the authoritative ownership edge from CLEU so the
-- unfiltered target scan can still identify the player's copy of a debuff.
-- Entries are keyed by destination GUID because the same spell can be active
-- on several targets at once.
local playerDebuffsByGUID = {}
local learnedPlayerDebuffDurations = {}
local PLAYER_DEBUFF_EXPIRY_SLOP = 0.5
local cachedPlayerGUID = UnitGUID and UnitGUID("player")

local function IsPlayerOrPetGUID(guid)
    if not guid then return false end
    if cachedPlayerGUID and guid == cachedPlayerGUID then return true end
    local petGUID = UnitGUID and UnitGUID("pet")
    return petGUID and guid == petGUID or false
end

local function GetPlayerDebuffEntry(destinationGUID, spellID)
    local bySpell = destinationGUID and playerDebuffsByGUID[destinationGUID]
    local entry = bySpell and bySpell[spellID]
    if not entry then return nil end

    local expirationTime = entry.expirationTime or 0
    if expirationTime > 0 and GetTime() > expirationTime + PLAYER_DEBUFF_EXPIRY_SLOP then
        bySpell[spellID] = nil
        if not next(bySpell) then playerDebuffsByGUID[destinationGUID] = nil end
        return nil
    end
    return entry
end

local function RememberPlayerDebuff(destinationGUID, spellID, spellName, refreshDuration)
    if not destinationGUID or not spellID then return end
    local bySpell = playerDebuffsByGUID[destinationGUID]
    if not bySpell then
        bySpell = {}
        playerDebuffsByGUID[destinationGUID] = bySpell
    end

    local entry = bySpell[spellID]
    if not entry then
        entry = {}
        bySpell[spellID] = entry
    end
    entry.spellName = spellName or entry.spellName
    if refreshDuration or entry.preferNewest == nil then
        entry.preferNewest = true
    end

    if refreshDuration then
        local duration = learnedPlayerDebuffDurations[spellID]
        if duration and duration > 0 then
            entry.duration = duration
            entry.expirationTime = GetTime() + duration
        else
            entry.expirationTime = nil
        end
    end
end

local function ForgetPlayerDebuff(destinationGUID, spellID)
    local bySpell = destinationGUID and playerDebuffsByGUID[destinationGUID]
    if not bySpell then return end
    bySpell[spellID] = nil
    if not next(bySpell) then playerDebuffsByGUID[destinationGUID] = nil end
end

local function LearnPlayerDebuffAura(destinationGUID, spellID, aura)
    if not destinationGUID or not spellID or not aura then return end
    local duration = aura.duration or 0
    if duration > 0 then learnedPlayerDebuffDurations[spellID] = duration end

    local bySpell = playerDebuffsByGUID[destinationGUID]
    if not bySpell then
        bySpell = {}
        playerDebuffsByGUID[destinationGUID] = bySpell
    end
    local entry = bySpell[spellID]
    if not entry then
        entry = {}
        bySpell[spellID] = entry
    end
    entry.duration = duration
    entry.expirationTime = aura.expirationTime or 0
    entry.spellName = aura.name or entry.spellName
    entry.preferNewest = false
end

local function SelectOwnedAuraCandidate(candidates, entry)
    if not candidates or #candidates == 0 then return nil end
    if #candidates == 1 then return candidates[1] end

    local selected = candidates[1]
    if entry and not entry.preferNewest and (entry.expirationTime or 0) > 0 then
        -- Preserve the previously selected copy when another player refreshes
        -- the same spell.  This matters in raids with multiple players of the
        -- same class, where several identical spell IDs may coexist.
        local wanted = entry.expirationTime
        local bestDelta = math.abs((selected.expirationTime or 0) - wanted)
        for i = 2, #candidates do
            local candidate = candidates[i]
            local delta = math.abs((candidate.expirationTime or 0) - wanted)
            if delta < bestDelta then
                selected = candidate
                bestDelta = delta
            end
        end
    else
        -- A fresh CLEU application/refresh belongs to the newest matching aura.
        for i = 2, #candidates do
            local candidate = candidates[i]
            if (candidate.expirationTime or 0) > (selected.expirationTime or 0) then
                selected = candidate
            end
        end
    end
    return selected
end

local function ValidateDefinition(def)
    if not def.key then return false, "Missing key" end
    if not def.cooldownID then return false, "Missing cooldownID" end
    if definitions[def.cooldownID] then return false, "Duplicate cooldownID" end

    local keyExists = false
    for _, existing in pairs(definitions) do
        if existing.key == def.key then
            keyExists = true
            break
        end
    end
    if keyExists then return false, "Duplicate key" end

    if not def.category then return false, "Missing category" end
    if not def.trackingType then return false, "Missing trackingType" end
    if def.internalCooldown ~= nil
        and (type(def.internalCooldown) ~= "number" or def.internalCooldown < 0) then
        return false, "internalCooldown must be a non-negative number"
    end
    if def.auraTags ~= nil and type(def.auraTags) ~= "table" then
        return false, "auraTags must be a table"
    end
    if def.auraUnit == "smartGroup" and def.auraOwnOnly ~= true then
        return false, "smartGroup auras must set auraOwnOnly=true"
    end
    if def.auraUnit == "smartGroup"
        and def.trackingType ~= "aura"
        and def.trackingType ~= "cooldown_and_aura" then
        return false, "smartGroup is only supported for helpful auras"
    end

    if def.trackingType == "cooldown" and not def.spellID then return false, "Tracking type cooldown requires spellID" end
    if (def.trackingType == "aura" or def.trackingType == "debuff")
        and not (def.spellID or def.auraSpellID or def.auraSpellIDs) then
        return false, "Aura tracking requires spellID or auraSpellID"
    end

    return true
end

local function NormalizeAuraTags(tags)
    local normalized = {}
    for key, value in pairs(tags or {}) do
        local tag
        if type(key) == "number" then
            tag = value
        elseif value then
            tag = key
        end
        if type(tag) == "string" then
            normalized[string.lower(tag)] = true
        end
    end
    return normalized
end

local function AddTaggedSpellID(spellID, tags)
    if type(spellID) ~= "number" then return end
    local indexed = auraTagsBySpellID[spellID]
    if not indexed then
        indexed = {}
        auraTagsBySpellID[spellID] = indexed
    end
    for tag in pairs(tags) do indexed[tag] = true end
end

local function IndexDefinitionAuraTags(def)
    local tags = NormalizeAuraTags(def.auraTags)
    if not next(tags) then return end

    -- A unit aura can use the cast spell, a dedicated aura spell, a lower
    -- rank, or an equivalent effect ID. Index every identity carried by the
    -- CDM definition so the frame filters and CDM always share one catalog.
    AddTaggedSpellID(def.spellID, tags)
    AddTaggedSpellID(def.auraSpellID, tags)
    if def.spellIDs then
        for _, spellID in ipairs(def.spellIDs) do AddTaggedSpellID(spellID, tags) end
    end
    if def.auraSpellIDs then
        for _, spellID in ipairs(def.auraSpellIDs) do AddTaggedSpellID(spellID, tags) end
    end
    def.auraTags = tags
end

local function IndexSmartGroupDefinition(def)
    if def.auraUnit ~= "smartGroup" then return end

    -- Smart-group tracking is intentionally narrow and own-cast only. Index
    -- every equivalent aura identity once so one unit scan can serve both the
    -- Buff Icon and Buff Bar definitions for the same spell.
    local function Add(spellID)
        if type(spellID) == "number" and spellID > 0 then
            smartGroupAuraSpellIDs[spellID] = true
        end
    end
    Add(def.auraSpellID or def.spellID)
    if def.auraSpellIDs then
        for _, spellID in ipairs(def.auraSpellIDs) do Add(spellID) end
    end
    if def.class then smartGroupAuraClasses[def.class] = true end
end

-- Adapter Prototype
local AdapterMixin = {}
function AdapterMixin:GetSpellID()
    local avail = availability[self.cooldownID]
    local def = definitions[self.cooldownID]
    if avail and avail.activeSpellID then return avail.activeSpellID end
    if def then return def.overrideSpellID or def.spellID end
    return nil
end

function AdapterMixin:GetAuraSpellID()
    local state = runtimeState[self.cooldownID]
    if state and state.auraActive and state.matchedAuraSpellID then
        return state.matchedAuraSpellID
    end
    local avail = availability[self.cooldownID]
    local def = definitions[self.cooldownID]
    if avail and avail.activeAuraSpellID then return avail.activeAuraSpellID end
    if def then return def.auraSpellID or def.spellID end
    return nil
end

function AdapterMixin:IsShown()
    return self._isShown ~= false
end

function AdapterMixin:IsVisible()
    return self:IsShown()
end

function AdapterMixin:Show()
    self._isShown = true
end

function AdapterMixin:Hide()
    self._isShown = false
end

function AdapterMixin:SetShown(show)
    self._isShown = show and true or false
end

function AdapterMixin:SetAlpha(a)
    self._alpha = a
end

function AdapterMixin:GetAlpha()
    return self._alpha or 1
end

function AdapterMixin:ClearAllPoints() end
function AdapterMixin:SetPoint() end
function AdapterMixin:GetScale()
    return 1
end

function AdapterMixin:GetObjectType()
    return "Frame"
end

function AdapterMixin:IsObjectType(t)
    return t == "Frame"
end

local DummyRegionMixin = {}
function DummyRegionMixin:SetTexture() end
function DummyRegionMixin:SetColorTexture() end
function DummyRegionMixin:SetVertexColor() end
function DummyRegionMixin:SetAlpha(a) self._alpha = a end
function DummyRegionMixin:GetAlpha() return self._alpha or 1 end
function DummyRegionMixin:SetAllPoints() end
function DummyRegionMixin:SetPoint() end
function DummyRegionMixin:ClearAllPoints() end
function DummyRegionMixin:Show() self._shown = true end
function DummyRegionMixin:Hide() self._shown = false end
function DummyRegionMixin:IsShown() return self._shown ~= false end
function DummyRegionMixin:SetShown(s) self._shown = s and true or false end
function DummyRegionMixin:SetDrawLayer() end
function DummyRegionMixin:SetDesaturated() end
function DummyRegionMixin:IsDesaturated() return false end
function DummyRegionMixin:SetFont() end
function DummyRegionMixin:SetText() end
function DummyRegionMixin:GetText() return "" end
function DummyRegionMixin:SetTextColor() end
function DummyRegionMixin:SetFrameLevel() end
function DummyRegionMixin:GetFrameLevel() return 1 end

local function CreateDummyRegion()
    local r = {}
    setmetatable(r, { __index = DummyRegionMixin })
    return r
end

function AdapterMixin:GetFrameLevel()
    return self._frameLevel or 1
end

function AdapterMixin:SetFrameLevel(lvl)
    self._frameLevel = lvl
end

function AdapterMixin:GetFrameStrata()
    return self._frameStrata or "MEDIUM"
end

function AdapterMixin:SetFrameStrata(strata)
    self._frameStrata = strata
end

function AdapterMixin:CreateTexture()
    return CreateDummyRegion()
end

function AdapterMixin:CreateFontString()
    return CreateDummyRegion()
end

function AdapterMixin:GetParent()
    return self._parent or UIParent
end

function AdapterMixin:SetParent(p)
    self._parent = p
end

function AdapterMixin:GetWidth()
    return self._width or 32
end

function AdapterMixin:GetHeight()
    return self._height or 32
end

function AdapterMixin:SetWidth(w)
    self._width = w
end

function AdapterMixin:SetHeight(h)
    self._height = h
end

function AdapterMixin:SetSize(w, h)
    self._width = w
    self._height = h
end

function AdapterMixin:GetName()
    return self._name or nil
end

function AdapterMixin:GetScript()
    return nil
end

function AdapterMixin:SetScript() end
function AdapterMixin:HookScript() end

function AdapterMixin:UpdateInfo()
    self.cooldownInfo = C_CooldownViewer.GetCooldownViewerCooldownInfo(self.cooldownID)
end

function AdapterMixin:GetCooldownInfo()
    return self.cooldownInfo
end

-- EllesmereUICdmHooks hooks this method on buff viewer children and queues a
-- re-layout after it runs. The compatibility event callback calls it whenever
-- an aura-backed adapter changes active state.
function AdapterMixin:OnActiveStateChanged() end

local function CopyAdapterMethod(frame, method)
    frame[method] = AdapterMixin[method]
end

local function CreateAdapterFrame(cdID)
    local def = definitions[cdID]
    local viewer = def and _G[viewerNamesByCategory[def.category]] or UIParent
    local frame = CreateFrame("Button", nil, viewer or UIParent)
    if EUI and EUI.API and EUI.API.ApplyFrameCompat then
        EUI.API.ApplyFrameCompat(frame)
    end

    frame:SetSize(32, 32)
    frame:EnableMouse(false)
    frame.cooldownID = cdID
    frame.viewerFrame = viewer
    frame.layoutIndex = (def and def.order) or cdID
    frame._isCooldownViewerAdapter = true

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(frame)
    frame.Icon = icon
    frame._tex = icon

    local cooldown = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
    if EUI and EUI.API and EUI.API.ApplyFrameCompat then
        EUI.API.ApplyFrameCompat(cooldown)
    end
    cooldown:SetAllPoints(frame)
    cooldown:EnableMouse(false)
    frame.Cooldown = cooldown
    frame._cooldown = cooldown

    -- Native buff/debuff frames expose an Applications child containing the
    -- aura stack FontString. Provide the same shape on compatibility adapters
    -- so the shared CDM appearance pass can style it normally.
    local applications = CreateFrame("Frame", nil, frame)
    if EUI and EUI.API and EUI.API.ApplyFrameCompat then
        EUI.API.ApplyFrameCompat(applications)
    end
    applications:SetAllPoints(frame)
    applications:EnableMouse(false)
    local applicationsText = applications:CreateFontString(nil, "OVERLAY")
    -- Wrath FontStrings cannot receive SetText before a font is assigned.
    -- The shared CDM appearance pass restyles this immediately once claimed.
    applicationsText:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 11, "OUTLINE")
    applicationsText:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 2)
    applications.Applications = applicationsText
    applications:Hide()
    frame.Applications = applications

    -- Only the data/notification methods need to override native frame
    -- behavior.  Show/Hide/SetPoint/etc. must remain the engine methods.
    CopyAdapterMethod(frame, "GetSpellID")
    CopyAdapterMethod(frame, "GetAuraSpellID")
    CopyAdapterMethod(frame, "GetCooldownInfo")
    CopyAdapterMethod(frame, "UpdateInfo")
    CopyAdapterMethod(frame, "OnActiveStateChanged")

    frame:Hide()
    return frame
end

local function TargetAtOrBelowHealthPct(pct)
    if not UnitExists("target") or UnitIsDeadOrGhost("target") then return false end
    if UnitCanAttack and not UnitCanAttack("player", "target") then return false end
    local maxHealth = UnitHealthMax("target") or 0
    if maxHealth <= 0 then return false end
    return (UnitHealth("target") or 0) * 100 <= maxHealth * pct
end

-- Spell IDs whose cooldown-tracked rows should also show the spell's own
-- buff on the player (CDM per-spell "Buff Duration"). nil when unused, so the
-- checks below cost one table read.
local cooldownAuraSpells

-- Returns false, or the spell's tracking mode: true, or "noswipe" when the
-- buff window should show its countdown without the swipe.
local function TracksCooldownAura(def)
    if not cooldownAuraSpells or def.trackingType ~= "cooldown" then return false end
    local mode = def.spellID and cooldownAuraSpells[def.spellID]
    if mode then return mode end
    local ids = def.spellIDs
    if ids then
        for i = 1, #ids do
            mode = cooldownAuraSpells[ids[i]]
            if mode then return mode end
        end
    end
    return false
end

-- Retail CDM code reads a cooldown icon's active state from
-- frame.cooldownSwipeColor (red channel ~= 0 = active) and drives Active State
-- Glow / Active Border from the Cooldown:SetSwipeColor hook. The 3.3.5 shim
-- never had an active state; for "Buff Duration" icons the buff window IS it.
local function MakeSwipeColor(r)
    return { GetRGBA = function() return r, 0, 0, 1 end }
end
local SWIPE_COLOR_ACTIVE = MakeSwipeColor(1)
local SWIPE_COLOR_INACTIVE = MakeSwipeColor(0)

local function RefreshAdapterVisual(frame)
    if not frame then return end
    local cdID = frame.cooldownID
    local def = definitions[cdID]
    local avail = availability[cdID]
    local state = runtimeState[cdID]
    if not def then return end
    local trackCdAura = TracksCooldownAura(def)
    local wasShown = frame:IsShown()

    frame:UpdateInfo()

    local spellID = (avail and avail.activeSpellID)
        or def.iconSpellID or def.spellID or def.auraSpellID
    local matchedAuraID = state and state.auraActive and state.matchedAuraSpellID
    local iconSpellID = matchedAuraID or def.iconSpellID or spellID
    if frame.Icon then
        local texture
        if matchedAuraID and GetSpellInfo then
            local _, _, auraTexture = GetSpellInfo(matchedAuraID)
            texture = auraTexture
        end
        texture = texture or (state and state.auraActive and state.matchedAuraIcon)
        if not texture and iconSpellID and GetSpellInfo then
            local _, _, staticTexture = GetSpellInfo(iconSpellID)
            texture = staticTexture
        end
        -- Group rows can switch from one active aura to another without
        -- becoming inactive. Keep the texture tied to the matched aura and
        -- clear it if a recycled adapter has no resolvable icon.
        if texture ~= frame._lastIconTexture then
            frame.Icon:SetTexture(texture)
            frame._lastIconTexture = texture
        end
    end

    if frame.Applications and frame.Applications.Applications then
        local count = state and state.auraActive and state.auraStacks or 0
        if count and count > 1 then
            frame.Applications.Applications:SetText(tostring(count))
            frame.Applications:Show()
        else
            frame.Applications.Applications:SetText("")
            frame.Applications:Hide()
        end
    end

    -- Target-health indicators (Drain Soul) have no usability gate of their
    -- own: the icon is lit and glowing only while the hostile target sits at
    -- or below the threshold, and desaturated otherwise.
    if frame.Icon and def.executeHealthPct then
        local inRange = TargetAtOrBelowHealthPct(def.executeHealthPct)
        frame.Icon:SetDesaturated(not inRange)
        -- Re-asserted every pass (show/stop are idempotent) so an icon that a
        -- rebuild re-decorated picks the glow back up on the next health edge.
        if ns.SetCompatAdapterGlow then ns.SetCompatAdapterGlow(frame, inRange) end
    end

    -- Usability includes the normal execute threshold and proc-based exceptions
    -- such as Sudden Death. A real cooldown always wins, while a GCD-only state
    -- does not grey the icon. This runs only from coalesced state/execute events,
    -- never from a permanent ticker.
    if frame.Icon and def.execute and spellID then
        local now = GetTime()
        local start = state and state.cooldownStart or 0
        local duration = state and state.cooldownDuration or 0
        local onRealCooldown = start > 0 and duration > 1.6
            and now < start + duration
        local usable
        if not onRealCooldown then usable = QuerySpellUsable(spellID) end
        frame.Icon:SetDesaturated(onRealCooldown or usable == false)
    end

    local isKnown = avail and avail.isKnown or false
    local isAura = def.trackingType == "aura"
        or def.trackingType == "debuff"
        or def.trackingType == "cooldown_and_aura"
        or def.trackingType == "cooldown_and_debuff"
    -- Buff-viewer adapters represent aura presence only.  A trinket's ICD is
    -- still retained as cooldown metadata, but it must not keep the tracked-
    -- buff icon visible after the proc aura fades (or make the ICD swipe
    -- replace the buff-duration swipe).
    local isActive = isKnown and (not isAura or (state and state.auraActive))
    local wasActive = frame._adapterActive == true
    local previousAuraSpellID = frame._activeAuraSpellID
    frame._adapterActive = isActive and true or false
    local wasFromAura = frame.wasSetFromAura == true
    frame.wasSetFromAura = (isAura or trackCdAura) and state and state.auraActive or false
    -- Icon switched between showing an aura duration and a cooldown; recolor
    -- after CooldownFrame_Set below, which may create the countdown text.
    -- ApplyCdTextStateColor no-ops for icons without a separate buff color.
    local recolorCdText = wasFromAura ~= (frame.wasSetFromAura == true)
    -- "Buff Duration" icons: the buff window is the icon's active state.
    local buffActive = trackCdAura and frame.wasSetFromAura == true
    local activeFlip = false
    if trackCdAura then
        local want = buffActive and SWIPE_COLOR_ACTIVE or SWIPE_COLOR_INACTIVE
        activeFlip = frame.cooldownSwipeColor ~= want
        frame.cooldownSwipeColor = want
    elseif frame.cooldownSwipeColor then
        -- Option turned off mid-window: drop back to inactive once.
        activeFlip = frame.cooldownSwipeColor == SWIPE_COLOR_ACTIVE
        frame.cooldownSwipeColor = nil
    end
    -- "Buff Duration (No Swipe)": hide the swipe for the buff window only;
    -- the countdown text stays (see SetSuppressSwipe in Compatibility/Frame.lua).
    if frame.Cooldown and frame.Cooldown.SetSuppressSwipe then
        frame.Cooldown:SetSuppressSwipe(buffActive and trackCdAura == "noswipe")
    end
    local activeAuraSpellID = isAura and state and state.auraActive
        and state.matchedAuraSpellID or nil
    frame._activeAuraSpellID = activeAuraSpellID

    if isActive then frame:Show() else frame:Hide() end

    if frame.Cooldown then
        local start, duration = 0, 0
        if (isAura or trackCdAura) and state and state.auraActive then
            duration = state.auraDuration or 0
            local expiration = state.auraExpiration or 0
            if duration > 0 and expiration > 0 then start = expiration - duration end
        elseif state then
            start = state.cooldownStart or 0
            duration = state.cooldownDuration or 0
        end
        CooldownFrame_Set(frame.Cooldown, start, duration,
            isActive and duration > 0 and 1 or 0)
    end
    if recolorCdText and ns.ApplyCdTextStateColor then ns.ApplyCdTextStateColor(frame) end
    -- Cooldown State Effects (hide / lower alpha / ready glow) are driven by a
    -- SetDesaturated hook on retail, where Blizzard repaints the icon at every
    -- cooldown transition. This adapter never does that for plain cooldowns, so
    -- signal the start/end edges explicitly. GCDs (<= 1.6s) are not edges. 3.3.5
    -- fires no event when a cooldown expires, so a timer covers the end edge.
    if ns.CdmEvalCdState and def.trackingType ~= "aura" and def.trackingType ~= "debuff" then
        local cdStart = state and state.cooldownStart or 0
        local cdDur = state and state.cooldownDuration or 0
        local cdEnd = (cdStart > 0 and cdDur > 1.6) and (cdStart + cdDur) or 0
        local now = GetTime()
        if cdEnd <= now then cdEnd = 0 end
        if cdEnd ~= (frame._cdStateEdgeEnd or 0) then
            frame._cdStateEdgeEnd = cdEnd
            ns.CdmEvalCdState(frame)
            if cdEnd > 0 and C_Timer and C_Timer.After then
                C_Timer.After(cdEnd - now + 0.05, function()
                    if frame._cdStateEdgeEnd == cdEnd then
                        frame._cdStateEdgeEnd = 0
                        ns.CdmEvalCdState(frame)
                    end
                end)
            end
        end
    end
    -- Fire the CDM's SetSwipeColor hook so Active State Glow / Border follow
    -- the buff window. Only on a flip, never per update.
    if activeFlip and frame.Cooldown and frame.Cooldown.SetSwipeColor then
        frame.Cooldown:SetSwipeColor(0, 0, 0, 0.7)
    end

    if isAura and (wasActive ~= (isActive and true or false)
        or (isActive and not wasShown)
        or activeAuraSpellID ~= previousAuraSpellID) then
        -- Notify the viewer's pool so the hooks layer installs
        -- OnActiveStateChanged hooks on newly created adapters and queues a
        -- reanchor for layout. Fires on gain/fade, and also repairs an active
        -- adapter that another pool/layout pass unexpectedly hid, so a missed
        -- lifecycle callback cannot leave debuff tracking visually stopped.
        -- The bar re-lays out (closing gaps / adding the new icon) even if the hook
        -- was never installed on this particular adapter.
        local viewer = frame.viewerFrame
        if viewer and viewer.itemFramePool and viewer.itemFramePool.Acquire then
            viewer.itemFramePool.Acquire()
        end
        frame:OnActiveStateChanged(isActive)
    end
end

local function CompatibilityTraceback(err)
    local message = tostring(err)
    if debugstack then return message .. "\n" .. debugstack(3, 18, 18) end
    return message
end

local function ReportCompatibilityError(scope, err)
    local reporter = _G._ECME_RecordDiagnostic
    if reporter then
        reporter(scope, err)
        return
    end
    local handler = geterrorhandler and geterrorhandler()
    if handler then pcall(handler, "EllesmereUI CDM [" .. scope .. "]\n" .. tostring(err)) end
end

-- A single malformed/transient adapter must not abort the remaining cooldown
-- definitions in ReevaluateState. The state loop is the only live visual writer
-- now that pool enumeration is read-only.
local function SafeRefreshAdapter(frame, scope)
    -- pcall accepts function arguments on Lua 5.1 and avoids allocating one
    -- closure per adapter on high-frequency cooldown events.
    local ok, err = pcall(RefreshAdapterVisual, frame)
    if not ok then ReportCompatibilityError(scope or "RefreshAdapterVisual", err) end
    return ok
end

-- Repaint a cooldownID's primary adapter and every mirror the reanchor pass
-- currently wants. Mirrors released by the last pass stay hidden.
local function RefreshAdapterAndMirrors(cdID, scope)
    local frame = adapters[cdID]
    if not frame then return end
    SafeRefreshAdapter(frame, scope)
    local set = mirrors[cdID]
    if set then
        for _, mirror in pairs(set) do
            if mirror._mirrorWanted then SafeRefreshAdapter(mirror, scope) end
        end
    end
end

-- Target health and player power can change execute usability without changing
-- any cooldown/aura state. Refresh only the small class-scoped execute set for
-- those edges instead of walking and repainting the complete CDM catalog.
local function RefreshExecuteAdapters()
    for i = 1, #executeCooldownIDs do
        local cdID = executeCooldownIDs[i]
        local avail = availability[cdID]
        local frame = adapters[cdID]
        if frame and avail and avail.isKnown then
            RefreshAdapterAndMirrors(cdID, "ExecuteRefresh:" .. tostring(cdID))
        end
    end
end

local function IsInternalCooldownActive(state, now)
    return state
        and state.internalCooldownExpiration
        and state.internalCooldownExpiration > now
end

local function StartInternalCooldown(cdID, startTime)
    local def = definitions[cdID]
    local duration = def and def.internalCooldown or 0
    if duration <= 0 then return end

    local state = runtimeState[cdID] or {}
    local start = startTime or GetTime()
    local expiration = start + duration
    state.cooldownStart = start
    state.cooldownDuration = duration
    state.cooldownEnabled = true
    state.internalCooldownExpiration = expiration
    runtimeState[cdID] = state

    RefreshAdapterAndMirrors(cdID, "InternalCooldownStart")

    if C_Timer and C_Timer.After then
        local delay = expiration - GetTime()
        if delay < 0 then delay = 0 end
        C_Timer.After(delay, function()
            local current = runtimeState[cdID]
            -- A refreshed proc replaces the expiration.  Its older timer must
            -- not clear the newer internal cooldown.
            if current and current.internalCooldownExpiration == expiration then
                current.cooldownStart = 0
                current.cooldownDuration = 0
                current.cooldownEnabled = false
                current.internalCooldownExpiration = nil
                RefreshAdapterAndMirrors(cdID, "InternalCooldownEnd")
            end
        end)
    end
end

-- Registers a logical ability definition into the system.
-- The cooldownID MUST be globally unique across ALL classes and items.
-- It acts as a stable handle for UI components (like drag-and-drop or saves).
function C_CooldownViewer.RegisterDefinition(def)
    local ok, err = ValidateDefinition(def)
    if not ok then
        print("|cffff5555[CDM Polyfill Error]|r Definition rejected: " .. err .. " (" .. tostring(def.key) .. ")")
        return
    end

    -- When the tracked aura is the cast spell itself, every rank in spellIDs
    -- is an equivalent aura identity. Without this a character still on a
    -- lower rank (or buffed by someone who is) never matches the aura.
    local tracksAura = def.trackingType == "aura" or def.trackingType == "debuff"
        or def.trackingType == "cooldown_and_aura"
        or def.trackingType == "cooldown_and_debuff"
    if tracksAura and def.spellIDs
        and (def.auraSpellID == nil or def.auraSpellID == def.spellID) then
        local merged, seen = {}, {}
        for _, list in ipairs({ def.auraSpellIDs or {}, def.spellIDs }) do
            for _, id in ipairs(list) do
                if not seen[id] then
                    seen[id] = true
                    merged[#merged + 1] = id
                end
            end
        end
        def.auraSpellIDs = merged
    end

    local raidCatalog = EllesmereUI and EllesmereUI.RaidCooldownCatalog
    if raidCatalog and raidCatalog.MergeCDMDefinition then
        raidCatalog:MergeCDMDefinition(def)
    end

    definitions[def.cooldownID] = def
    cooldownIDsByKey[def.key] = def.cooldownID
    IndexRankFamily(def)
    if def.execute or def.executeHealthPct then
        executeCooldownIDs[#executeCooldownIDs + 1] = def.cooldownID
    end
    IndexDefinitionAuraTags(def)
    IndexSmartGroupDefinition(def)

    if (def.internalCooldown or 0) > 0 then
        local auraSpellID = def.auraSpellID or def.spellID
        internalCooldownIDsByAura[auraSpellID] = internalCooldownIDsByAura[auraSpellID] or {}
        table.insert(internalCooldownIDsByAura[auraSpellID], def.cooldownID)
    end

    categories[def.category] = categories[def.category] or {}
    table.insert(categories[def.category], def.cooldownID)

    -- Ensure deterministic sorting using order, then cooldownID as tie-breaker
    table.sort(categories[def.category], function(a, b)
        local dA = definitions[a]
        local dB = definitions[b]
        local oA = dA and dA.order or 999
        local oB = dB and dB.order or 999
        if oA == oB then
            return a < b
        end
        return oA < oB
    end)

    -- The legacy data files distinguish short/proc buffs (BuffIcon, category
    -- 3) from persistent tracked buffs (BuffBar, category 4). EUI's icon-bar
    -- picker is intentionally broader: it is a catalogue of every buff that is
    -- relevant to the current class. Mirror each category-4 definition into
    -- the icon viewer unless that class already registered the same spell as a
    -- native icon definition. The reserved 9xxxxx range keeps these synthetic
    -- cooldown IDs stable without colliding with the class/item schemas.
    if def.category == 4 and def.mirrorToBuffIcon ~= false then
        local alreadyMirrored = false
        for _, iconCooldownID in ipairs(categories[3] or {}) do
            local iconDef = definitions[iconCooldownID]
            if iconDef and iconDef.class == def.class
               and iconDef.spellID == def.spellID then
                alreadyMirrored = true
                break
            end
        end
        if not alreadyMirrored then
            local mirror = {}
            for key, value in pairs(def) do mirror[key] = value end
            mirror.key = def.key .. ".buff_icon_catalog"
            mirror.cooldownID = 700000 + def.cooldownID
            mirror.category = 3
            mirror.catalogMirror = true
            C_CooldownViewer.RegisterDefinition(mirror)
        end
    end
end

-- Buff-catalog row for the self-buff a cooldown applies (Death Wish,
-- Icy Veins, Barkskin, ...). Class files register the cooldown once and call
-- this for the abilities whose buff is worth tracking on its own. The row
-- inherits the cooldown's class, ranks and talent gate, so it is learned
-- exactly when the ability is. auraSpellIDs is only needed when the buff's ID
-- differs from the cast (Bloodrage casts 2687 and applies 29131). The
-- 2000000 offset keeps these cooldownIDs stable and clear of the
-- 700000-offset category-4 mirrors above.
function C_CooldownViewer.RegisterSelfBuff(sourceKey, auraSpellIDs)
    local sourceID = cooldownIDsByKey[sourceKey]
    local source = sourceID and definitions[sourceID]
    if not source then
        print("|cffff5555[CDM Polyfill Error]|r Self-buff source missing: " .. tostring(sourceKey))
        return
    end
    C_CooldownViewer.RegisterDefinition({
        key = sourceKey .. ".self_buff",
        cooldownID = 2000000 + sourceID,
        category = 3,
        order = 500 + (source.order or 0),

        spellID = source.spellID,
        spellIDs = source.spellIDs,
        auraSpellID = auraSpellIDs and auraSpellIDs[1] or nil,
        auraSpellIDs = auraSpellIDs or source.auraSpellIDs,
        linkedSpellIDs = auraSpellIDs,
        iconSpellID = source.iconSpellID,
        displayName = source.displayName,

        trackingType = "aura",
        hasAura = true,
        selfAura = true,
        class = source.class,
        resolvers = source.resolvers,
        selfBuffOf = sourceKey,
    })
end

-- Shared classification API used by the WotLK unit-frame and raid-frame aura
-- filter polyfill. Tags live on CDM definitions so adding or correcting a
-- spell in the catalog automatically updates every consumer.
function C_CooldownViewer.IsAuraSpellTagged(spellID, tag)
    if type(tag) ~= "string" then return false end
    local tags = auraTagsBySpellID[spellID]
    return tags and tags[string.lower(tag)] == true or false
end

function C_CooldownViewer.GetAuraSpellTags(spellID)
    return auraTagsBySpellID[spellID]
end

-- Spells offered by the raid frames' custom defensive picker: every tagged
-- defensive/external plus the recipient-side utility externals (Freedom,
-- Power Infusion, ...). Definitions sharing an aura identity merge, so a
-- spell registered by both its class file and the recipient catalogue shows
-- once. Each entry lists every spellID UnitAura may report for it.
function C_CooldownViewer.GetDefensivePickerEntries()
    local cdIDs = {}
    for cdID, def in pairs(definitions) do
        local tags = def.auraTags
        local tagged = type(tags) == "table" and (tags.defensive or tags.external)
        local utility = def.externalBuff and def.buffCatalogSection == "external"
        if not def.pickerHidden and (tagged or utility) then cdIDs[#cdIDs + 1] = cdID end
    end
    table.sort(cdIDs)

    local entries, entryByID = {}, {}
    for _, cdID in ipairs(cdIDs) do
        local def = definitions[cdID]
        local ids = { def.spellID, def.auraSpellID }
        for _, list in ipairs({ def.spellIDs or {}, def.auraSpellIDs or {} }) do
            for _, id in ipairs(list) do ids[#ids + 1] = id end
        end
        local entry
        for _, id in pairs(ids) do
            if entryByID[id] then entry = entryByID[id]; break end
        end
        if not entry then
            entry = {
                key = def.key,
                class = def.providerClass or def.class,
                spellID = def.spellID,
                iconSpellID = def.iconSpellID or def.spellID,
                displayName = def.displayName,
                spellIDs = {},
            }
            entries[#entries + 1] = entry
        end
        for _, id in pairs(ids) do
            if type(id) == "number" and not entryByID[id] then
                entryByID[id] = entry
                entry.spellIDs[#entry.spellIDs + 1] = id
            end
        end
    end
    return entries
end

function C_CooldownViewer.GetCooldownViewerCategorySet(category, includeUnknown)
    local results = {}
    local catIDs = categories[category] or {}

    for _, cdID in ipairs(catIDs) do
        local avail = availability[cdID]
        local isKnown = avail and avail.isKnown or false
        if includeUnknown or isKnown then
            table.insert(results, cdID)
        end
    end

    return results
end

function C_CooldownViewer.GetCooldownViewerCooldownInfo(cooldownID)
    local def = definitions[cooldownID]
    local avail = availability[cooldownID]
    local state = runtimeState[cooldownID]

    if not def then return nil end

    local activeSpellID = avail and avail.activeSpellID or def.spellID

    return {
        cooldownID = cooldownID,
        spellID = activeSpellID,
        overrideSpellID = def.overrideSpellID,
        linkedSpellIDs = def.linkedSpellIDs,
        displayName = def.displayName,
        pickerHidden = def.pickerHidden,
        iconSpellID = def.iconSpellID,
        auraSpellID = (state and state.auraActive and state.matchedAuraSpellID)
            or (avail and avail.activeAuraSpellID) or def.auraSpellID,
        matchedAuraSpellID = state and state.matchedAuraSpellID,
        matchedAuraIcon = state and state.matchedAuraIcon,
        matchedAuraName = state and state.matchedAuraName,
        matchedAuraUnit = state and state.matchedAuraUnit,
        matchedAuraUnitGUID = state and state.matchedAuraUnitGUID,
        auraSpellIDs = def.auraSpellIDs,
        anySourceDebuff = def.anySourceDebuff,
        debuffScope = def.debuffScope,
        hasAura = def.hasAura,
        selfAura = def.selfAura,
        auraUnit = def.auraUnit,
        auraOwnOnly = def.auraOwnOnly,
        execute = def.execute,
        class = def.class,
        providerClass = def.providerClass,
        recipientClasses = def.recipientClasses,
        externalBuff = def.externalBuff == true,
        buffCatalogSection = def.buffCatalogSection,
        catalogMirror = def.catalogMirror == true,
        isEquipmentProc = def.isEquipmentProc == true,
        isEquipmentProcGroup = def.isEquipmentProcGroup == true,
        isTrinketProc = def.isTrinketProc,
        isItemSetProc = def.isItemSetProc == true,
        isTalentProc = def.isTalentProc == true,
        procSource = def.procSource,
        auraTags = def.auraTags,
        isDefensive = def.auraTags and def.auraTags.defensive == true or false,
        isExternal = def.auraTags and def.auraTags.external == true or false,
        raidCooldown = def.raidCooldown,

        -- Runtime state fields expected by EllesmereUI adapters
        cooldownStart = state and state.cooldownStart or 0,
        cooldownDuration = state and state.cooldownDuration or 0,
        cooldownEnabled = state and state.cooldownEnabled or false,
        auraActive = state and state.auraActive or false,
        auraDuration = state and state.auraDuration or 0,
        auraExpiration = state and state.auraExpiration or 0,
        auraStacks = state and state.auraStacks or 0,
        internalCooldownDuration = def.internalCooldown,
    }
end

-- Aura Caching
local function PlayerUsesSmartGroupAuras()
    local _, playerClass = UnitClass("player")
    return playerClass and smartGroupAuraClasses[playerClass] == true
end

local function IsSmartGroupUnitToken(unit)
    if type(unit) ~= "string" then return false end
    if unit == "player" then return true end
    return string.match(unit, "^party%d+$") ~= nil
        or string.match(unit, "^raid%d+$") ~= nil
end

local function BuildSmartGroupUnitOrder()
    wipe(smartGroupUnitOrder)

    local raidCount = GetNumRaidMembers and GetNumRaidMembers() or 0
    if raidCount > 0 or UnitExists("raid1") then
        for i = 1, 40 do
            local unit = "raid" .. i
            if UnitExists(unit) then
                smartGroupUnitOrder[#smartGroupUnitOrder + 1] = unit
            end
        end
    else
        -- WeakAuras-style Smart Group includes the player in a party and uses
        -- only the player while solo.
        smartGroupUnitOrder[1] = "player"
        for i = 1, 4 do
            local unit = "party" .. i
            if UnitExists(unit) then
                smartGroupUnitOrder[#smartGroupUnitOrder + 1] = unit
            end
        end
    end
end

local function AuraSourceIsPlayer(source)
    if source == "player" or source == "pet" then return true end
    if source and UnitIsUnit then
        return UnitIsUnit(source, "player") or UnitIsUnit(source, "pet")
    end
    return false
end

local function CacheSmartGroupAura(bySpell, unit, name, icon, count, duration,
    expirationTime, source, spellID, playerFiltered)
    if not spellID or not smartGroupAuraSpellIDs[spellID] then return false end

    -- HELPFUL|PLAYER is authoritative when the legacy core omits caster data.
    -- If the core ignores PLAYER but does return a caster, reject other
    -- players explicitly so their Beacon/Earth Shield never becomes ours.
    if not AuraSourceIsPlayer(source) and not (playerFiltered and source == nil) then
        return false
    end

    bySpell[spellID] = {
        duration = duration or 0,
        expirationTime = expirationTime or 0,
        count = count or 0,
        spellID = spellID,
        icon = icon,
        name = name,
        unit = unit,
        unitGUID = UnitGUID and UnitGUID(unit),
    }
    return true
end

local function ScanSmartGroupUnit(unit)
    local previousGUID = smartGroupGUIDByUnit[unit]
    local guid = UnitExists(unit) and UnitGUID and UnitGUID(unit)
    if previousGUID and previousGUID ~= guid then
        smartGroupAurasByGUID[previousGUID] = nil
    end
    smartGroupGUIDByUnit[unit] = guid
    if not guid then return end

    local bySpell = {}
    smartGroupAurasByGUID[guid] = bySpell

    -- Prefer the server's own-cast filter. Most 3.3.5 cores implement it and
    -- it remains usable even when the unfiltered aura omits sourceUnit.
    for i = 1, 40 do
        local name, _, icon, count, _, duration, expirationTime, source, _, _, spellID =
            UnitAura(unit, i, "HELPFUL|PLAYER")
        if not name then break end
        CacheSmartGroupAura(bySpell, unit, name, icon, count, duration,
            expirationTime, source, spellID, true)
    end

    -- Compatibility fallback for cores with a broken PLAYER filter. Explicit
    -- caster identity is required here, so this can never claim another
    -- paladin's Beacon or shaman's Earth Shield.
    for i = 1, 40 do
        local name, _, icon, count, _, duration, expirationTime, source, _, _, spellID =
            UnitAura(unit, i, "HELPFUL")
        if not name then break end
        if spellID and smartGroupAuraSpellIDs[spellID] and not bySpell[spellID]
            and AuraSourceIsPlayer(source) then
            CacheSmartGroupAura(bySpell, unit, name, icon, count, duration,
                expirationTime, source, spellID, false)
        end
    end
end

local function RebuildSmartGroupSelections()
    local previous = cachedSmartGroupAuras
    local selected = {}

    -- Iterate in stable roster order. If an impossible/transient duplicate is
    -- observed, retain the previously matched unit until its aura disappears.
    for spellID in pairs(smartGroupAuraSpellIDs) do
        local oldGUID = previous[spellID] and previous[spellID].unitGUID
        local fallback
        for i = 1, #smartGroupUnitOrder do
            local unit = smartGroupUnitOrder[i]
            local guid = smartGroupGUIDByUnit[unit]
                or (UnitGUID and UnitGUID(unit))
            local aura = guid and smartGroupAurasByGUID[guid]
                and smartGroupAurasByGUID[guid][spellID]
            if aura then
                fallback = fallback or aura
                if oldGUID and guid == oldGUID then
                    selected[spellID] = aura
                    break
                end
            end
        end
        selected[spellID] = selected[spellID] or fallback
    end
    cachedSmartGroupAuras = selected
end

local function RefreshSmartGroupAuraCache(fullRefresh)
    if not PlayerUsesSmartGroupAuras() then
        wipe(cachedSmartGroupAuras)
        wipe(smartGroupDirtyUnits)
        return
    end

    BuildSmartGroupUnitOrder()
    if fullRefresh then
        wipe(smartGroupAurasByGUID)
        wipe(smartGroupGUIDByUnit)
        for i = 1, #smartGroupUnitOrder do
            ScanSmartGroupUnit(smartGroupUnitOrder[i])
        end
    else
        for unit in pairs(smartGroupDirtyUnits) do
            ScanSmartGroupUnit(unit)
        end
    end
    wipe(smartGroupDirtyUnits)
    RebuildSmartGroupSelections()
end

-- The player/target caches are rebuilt on every coalesced aura change, which
-- on a raid boss is 30-40 debuffs plus the player's buffs several times a
-- second. Consumers copy fields out of these records immediately (state
-- refresh, LearnPlayerDebuffAura) and never keep them, so the records and
-- candidate lists are pooled across rebuilds instead of reallocated.
local auraRecordPool, auraRecordCount = {}, 0
local function AcquireAuraRecord(duration, expirationTime, count, spellID, icon, name)
    auraRecordCount = auraRecordCount + 1
    local record = auraRecordPool[auraRecordCount]
    if not record then
        record = {}
        auraRecordPool[auraRecordCount] = record
    end
    record.duration = duration
    record.expirationTime = expirationTime
    record.count = count
    record.spellID = spellID
    record.icon = icon
    record.name = name
    return record
end

local targetDebuffCandidates = {}
local candidateListPool, candidateListCount = {}, 0
local explicitlyOwned = {}

local function UpdateAuraCache(fullSmartGroupRefresh)
    wipe(cachedPlayerAuras)
    wipe(cachedPlayerAurasByName)
    wipe(cachedTargetDebuffs)
    wipe(cachedTargetDebuffsAnySource)
    wipe(cachedTargetDebuffsAnySourceByName)
    auraRecordCount = 0
    for i = 1, candidateListCount do wipe(candidateListPool[i]) end
    candidateListCount = 0
    wipe(targetDebuffCandidates)
    wipe(explicitlyOwned)
    for i = 1, 40 do
        local name, rank, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellID = UnitAura("player", i, "HELPFUL")
        if not name then break end
        local aura = AcquireAuraRecord(duration or 0, expirationTime or 0,
            count or 0, spellID, icon, name)
        if spellID then cachedPlayerAuras[spellID] = aura end
        cachedPlayerAurasByName[name] = aura
    end
    for i = 1, 40 do
        local name, rank, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellID = UnitAura("player", i, "HARMFUL")
        if not name then break end
        local aura = AcquireAuraRecord(duration or 0, expirationTime or 0,
            count or 0, spellID, icon, name)
        if spellID then cachedPlayerAuras[spellID] = aura end
        if not cachedPlayerAurasByName[name] then cachedPlayerAurasByName[name] = aura end
    end
    if UnitExists("target") then
        local targetGUID = UnitGUID and UnitGUID("target")
        -- Raid-category cache: every harmful aura, regardless of caster.
        for i = 1, 40 do
            local name, rank, icon, count, debuffType, duration, expirationTime,
                source, isStealable, nameplateShowPersonal, spellID =
                UnitAura("target", i, "HARMFUL")
            if not name then break end
            if spellID or name then
                local aura = AcquireAuraRecord(duration or 0, expirationTime or 0,
                    count or 0, spellID, icon, name)
                if spellID then
                    cachedTargetDebuffsAnySource[spellID] = aura
                    local candidates = targetDebuffCandidates[spellID]
                    if not candidates then
                        candidateListCount = candidateListCount + 1
                        candidates = candidateListPool[candidateListCount]
                        if not candidates then
                            candidates = {}
                            candidateListPool[candidateListCount] = candidates
                        end
                        targetDebuffCandidates[spellID] = candidates
                    end
                    candidates[#candidates + 1] = aura
                end
                -- PLAYER-filtered UnitAura is unreliable on some 3.3.5 server
                -- cores. Trust an explicit player/pet caster from the complete
                -- scan, then merge the filtered scan below as a compatibility
                -- fallback for cores that omit caster tokens.
                local fromPlayer = source == "player" or source == "pet"
                    or (source and UnitIsUnit
                        and (UnitIsUnit(source, "player") or UnitIsUnit(source, "pet")))
                if spellID and fromPlayer then
                    cachedTargetDebuffs[spellID] = aura
                    explicitlyOwned[spellID] = true
                    LearnPlayerDebuffAura(targetGUID, spellID, aura)
                end
                -- Some 3.3.5 servers expose a server-specific spellID for an
                -- otherwise standard aura. Raid equivalence groups also index
                -- localized spell names so Sunder/Expose-style effects still
                -- match without weakening Personal debuff ownership rules.
                if name then cachedTargetDebuffsAnySourceByName[name] = aura end
            end
        end
        -- Merge the server's PLAYER-filtered view. This remains useful when a
        -- core supplies nil caster tokens in the unfiltered result.
        for i = 1, 40 do
            local name, rank, icon, count, debuffType, duration, expirationTime,
                source, isStealable, nameplateShowPersonal, spellID =
                UnitAura("target", i, "HARMFUL|PLAYER")
            if not name then break end
            if spellID and not explicitlyOwned[spellID] then
                local aura = AcquireAuraRecord(duration or 0, expirationTime or 0,
                    count or 0, spellID, icon, name)
                cachedTargetDebuffs[spellID] = aura
                LearnPlayerDebuffAura(targetGUID, spellID, aura)
            end
        end

        -- If both UnitAura ownership mechanisms failed, correlate the
        -- unfiltered aura with the player's CLEU application.  CLEU identifies
        -- ownership by GUID and remains reliable across death/resurrection on
        -- cores that temporarily lose UnitAura's caster token.
        local ownedBySpell = targetGUID and playerDebuffsByGUID[targetGUID]
        if ownedBySpell then
            for spellID in pairs(ownedBySpell) do
                local entry = GetPlayerDebuffEntry(targetGUID, spellID)
                if entry and not cachedTargetDebuffs[spellID] then
                    local aura = SelectOwnedAuraCandidate(targetDebuffCandidates[spellID], entry)
                    if aura then
                        cachedTargetDebuffs[spellID] = aura
                        LearnPlayerDebuffAura(targetGUID, spellID, aura)
                    elseif entry.duration and entry.duration > 0
                        and (entry.expirationTime or 0) > GetTime() then
                        -- The target's unfiltered list can briefly lag the CLEU
                        -- event (or be capped). Keep the known timer alive until
                        -- a later scan supplies authoritative aura fields.
                        cachedTargetDebuffs[spellID] = AcquireAuraRecord(
                            entry.duration, entry.expirationTime, 0, spellID,
                            GetSpellTexture and GetSpellTexture(spellID),
                            entry.spellName or (GetSpellInfo and GetSpellInfo(spellID)))
                    end
                end
            end
        end
    end
    RefreshSmartGroupAuraCache(fullSmartGroupRefresh)
    cachedAuraTime = GetTime()
end

local function GetCachedAura(spellID, unit, anySource, byName)
    if not spellID then return nil end
    -- Fallback safety if accessed outside of normal flow
    if GetTime() > cachedAuraTime + 0.5 then
        UpdateAuraCache()
    end
    if unit == "smartGroup" then
        return cachedSmartGroupAuras[spellID]
    elseif unit == "target" then
        local cache = anySource and cachedTargetDebuffsAnySource or cachedTargetDebuffs
        local aura = cache[spellID]
        if not aura and byName and not anySource then
            -- Opt-in: the player's own debuff under any ID with this name.
            local name = GetSpellInfo and GetSpellInfo(spellID)
            if name then
                for _, candidate in pairs(cache) do
                    if candidate.name == name then aura = candidate; break end
                end
            end
        end
        if not aura and anySource then
            local name
            if GetSpellInfo then name = GetSpellInfo(spellID) end
            if not name and C_Spell and C_Spell.GetSpellName then
                name = C_Spell.GetSpellName(spellID)
            end
            if name then aura = cachedTargetDebuffsAnySourceByName[name] end
        end
        return aura
    end
    local aura = cachedPlayerAuras[spellID]
    if not aura and byName and unit ~= "smartGroup" then
        local name = GetSpellInfo and GetSpellInfo(spellID)
        if name then aura = cachedPlayerAurasByName[name] end
    end
    return aura
end

-- Refresh logic
-- Some 3.3.5 clients/cores do not reliably answer IsSpellKnown(spellID) for
-- abilities granted by talents (Bloodthirst is a common example), even while
-- the ability is present in the player's spellbook. Build an exact spell-ID
-- index from spellbook links on each availability refresh, with a name/rank
-- fallback only for clients that cannot expose an ID for a slot. This preserves
-- correct rank selection while definitions walk spellIDs newest-to-oldest below.
local function BuildLearnedSpellbookIndex()
    local learnedIDs, fallbackKeys, learnedTalentNames, learnedTalentRanks = {}, {}, {}, {}
    if GetNumSpellTabs and GetSpellTabInfo then
        local bookType = BOOKTYPE_SPELL or "spell"
        for tab = 1, (GetNumSpellTabs() or 0) do
            local _, _, offset, count = GetSpellTabInfo(tab)
            offset = offset or 0
            count = count or 0
            for slot = offset + 1, offset + count do
                local name, rank
                if GetSpellBookItemName then
                    name, rank = GetSpellBookItemName(slot, bookType)
                end
                -- Some legacy clients expose a non-functional modern stub.
                -- Fall through to the native Wrath API when it returns nil.
                if not name and GetSpellName then
                    name, rank = GetSpellName(slot, bookType)
                end
                if name then
                    local link
                    if GetSpellLink then
                        local ok, result = pcall(GetSpellLink, slot, bookType)
                        if ok then link = result end
                    end
                    local learnedID = type(link) == "string"
                        and tonumber(link:match("|Hspell:(%d+)"))
                    if learnedID then
                        learnedIDs[learnedID] = true
                    else
                        local fallbackKey = rank and (name .. "\31" .. rank) or name
                        fallbackKeys[fallbackKey] = true
                    end
                end
            end
        end
    end

    -- Final legacy fallback for talent-granted active abilities. Certain
    -- private-server clients omit those abilities from every numeric
    -- spellbook query even though GetTalentInfo reports the learned talent.
    -- This is intentionally only a name fallback; ordinary trained ranks keep
    -- using the exact spellbook IDs above.
    if GetNumTalentTabs and GetNumTalents and GetTalentInfo then
        for tab = 1, (GetNumTalentTabs() or 0) do
            for talent = 1, (GetNumTalents(tab) or 0) do
                local name, _, _, _, rank = GetTalentInfo(tab, talent)
                if name and (rank or 0) > 0 then
                    learnedTalentNames[name] = true
                    learnedTalentRanks[name] = rank
                end
            end
        end
    end

    return learnedIDs, fallbackKeys, learnedTalentNames, learnedTalentRanks
end

-- Learned talent names from the latest availability pass. Definition
-- requirements run inside that pass, so they read this set instead of
-- rescanning the talent tree per definition.
local currentTalentNames, currentTalentRanks

local function EnsureTalentCache()
    if not currentTalentNames then
        local _, _, names, ranks = BuildLearnedSpellbookIndex()
        currentTalentNames, currentTalentRanks = names, ranks
    end
end

-- True when the player has at least one rank in the talent named like
-- spellID. GetTalentInfo indices are not stable across 3.3.5 clients, so
-- talents are matched by localized name: pass the talent's own spell ID (or
-- any spell sharing its exact name), never a proc aura with a different name.
function ns.CDM_HasTalent(spellID)
    local name = GetSpellInfo and GetSpellInfo(spellID)
    if not name then return false end
    EnsureTalentCache()
    return currentTalentNames[name] == true
end

-- Points spent in the talent named like spellID (0 when unlearned). Same
-- name-matching contract as ns.CDM_HasTalent.
function ns.CDM_GetTalentRank(spellID)
    local name = GetSpellInfo and GetSpellInfo(spellID)
    if not name then return 0 end
    EnsureTalentCache()
    return currentTalentRanks[name] or 0
end

local function IsDefinitionSpellKnown(spellID, learnedIDs, fallbackKeys, learnedTalentNames, strict)
    if IsSpellKnown and IsSpellKnown(spellID) then return true end
    if learnedIDs[spellID] then return true end
    local name, rank
    if GetSpellInfo then name, rank = GetSpellInfo(spellID) end
    if not name then return false end
    local key = rank and (name .. "\31" .. rank) or name
    if fallbackKeys[key] == true then return true end
    -- Name-only matches cannot tell ranks apart; rank walks skip them on
    -- their first (strict) pass.
    if strict then return false end
    return fallbackKeys[name] == true or learnedTalentNames[name] == true
end

-- Highest learned rank in a newest-last spellIDs list. The strict pass picks
-- the exact rank; the loose pass keeps talent-only clients working.
local function FindHighestKnownRank(spellIDs, learnedIDs, fallbackKeys, learnedTalentNames)
    for _, strict in ipairs({ true, false }) do
        for i = #spellIDs, 1, -1 do
            local sID = spellIDs[i]
            if IsDefinitionSpellKnown(sID, learnedIDs, fallbackKeys, learnedTalentNames, strict) then
                return sID
            end
        end
    end
    return nil
end

local function ReevaluateAvailability()
    local _, playerClass = UnitClass("player")
    local learnedIDs, fallbackKeys, learnedTalentNames, learnedTalentRanks = BuildLearnedSpellbookIndex()
    currentTalentNames, currentTalentRanks = learnedTalentNames, learnedTalentRanks

    for cdID, def in pairs(definitions) do
        local allowed = true
        if def.class and def.class ~= playerClass then allowed = false end

        -- Resolvers support
        if allowed and def.resolvers and def.resolvers.requirements then
            allowed = def.resolvers.requirements(def)
        end

        local activeSpellID = nil
        local isKnown = false

        if allowed then
            if def.resolvers and def.resolvers.resolveSpellID then
                local resolved = def.resolvers.resolveSpellID(def)
                if resolved then
                    isKnown = true
                    activeSpellID = resolved
                    -- Resolvers gate on the talent but return a fixed (max)
                    -- rank. Prefer the highest rank actually learned so
                    -- characters below max level track the spell they cast.
                    if def.spellIDs then
                        activeSpellID = FindHighestKnownRank(def.spellIDs,
                            learnedIDs, fallbackKeys, learnedTalentNames) or resolved
                    end
                end
            elseif def.spellIDs then
                local sID = FindHighestKnownRank(def.spellIDs,
                    learnedIDs, fallbackKeys, learnedTalentNames)
                if sID then
                    isKnown = true
                    activeSpellID = sID
                end
            elseif def.spellID then
                if IsDefinitionSpellKnown(def.spellID, learnedIDs, fallbackKeys, learnedTalentNames) then
                    isKnown = true
                    activeSpellID = def.spellID
                end
            end
        end

        availability[cdID] = {
            isKnown = isKnown,
            activeSpellID = activeSpellID or def.spellID,
            activeAuraSpellID = def.auraSpellID or activeSpellID or def.spellID
        }
    end
end

local function ReevaluateState()
    for cdID, def in pairs(definitions) do
        local avail = availability[cdID]
        local state = runtimeState[cdID] or {}

        if avail and avail.isKnown then
            local spellID = avail.activeSpellID
            if (def.trackingType == "cooldown" or def.trackingType == "cooldown_and_aura"
                or def.trackingType == "cooldown_and_debuff")
                and not def.internalCooldown then
                if spellID then
                    local start, duration, enabled = GetSpellCooldown(spellID)
                    state.cooldownStart = start or 0
                    state.cooldownDuration = duration or 0
                    state.cooldownEnabled = (enabled == 1)
                end
            end

            if def.internalCooldown and not IsInternalCooldownActive(state, GetTime()) then
                state.cooldownStart = 0
                state.cooldownDuration = 0
                state.cooldownEnabled = false
                state.internalCooldownExpiration = nil
            end

            local trackCdAura = TracksCooldownAura(def)
            if def.trackingType == "aura" or def.trackingType == "debuff"
                or def.trackingType == "cooldown_and_aura"
                or def.trackingType == "cooldown_and_debuff"
                or trackCdAura then
                local auraIDs = def.auraSpellIDs
                local auraID = avail.activeAuraSpellID
                if trackCdAura then
                    -- The cast spell's own buff: every rank is the same aura.
                    auraIDs = def.spellIDs
                    auraID = auraID or spellID or def.spellID
                end
                if auraID or auraIDs then
                    local wasAuraActive = state.auraActive == true
                    local auraUnit = (def.trackingType == "debuff"
                        or def.trackingType == "cooldown_and_debuff")
                        and "target" or (def.auraUnit or "player")
                    local byName = def.matchAuraByName
                    local aura = auraID and GetCachedAura(auraID, auraUnit, def.anySourceDebuff, byName)
                    if not aura and auraIDs then
                        if def.pickLatestAura then
                            -- Group rows (Trinket Procs): several listed auras
                            -- can be up at once. Show the newest proc instead
                            -- of whichever has the lowest spellID, and let the
                            -- definition drop auras (e.g. procs from items not
                            -- in a trinket slot) via auraFilter.
                            local filter = def.auraFilter
                            for _, equivalentID in ipairs(auraIDs) do
                                if not filter or filter(equivalentID) then
                                    local candidate = GetCachedAura(equivalentID, auraUnit, def.anySourceDebuff, byName)
                                    if candidate and (not aura
                                        or (candidate.expirationTime or 0) > (aura.expirationTime or 0)) then
                                        aura = candidate
                                    end
                                end
                            end
                        else
                            for _, equivalentID in ipairs(auraIDs) do
                                aura = GetCachedAura(equivalentID, auraUnit, def.anySourceDebuff, byName)
                                if aura then break end
                            end
                        end
                    end
                    if aura then
                        state.auraActive = true
                        state.auraDuration = aura.duration
                        state.auraExpiration = aura.expirationTime
                        state.auraStacks = aura.count
                        state.matchedAuraSpellID = aura.spellID
                        state.matchedAuraIcon = aura.icon
                        state.matchedAuraName = aura.name
                        state.matchedAuraUnit = aura.unit
                        state.matchedAuraUnitGUID = aura.unitGUID
                        -- CLEU normally starts ICDs at the exact proc event.
                        -- This fallback recovers a proc already active at login
                        -- or after an event gap, using the aura's start time.
                        if def.internalCooldown and def.internalCooldown > 0
                            and not wasAuraActive
                            and not IsInternalCooldownActive(state, GetTime()) then
                            local auraStart = GetTime()
                            if aura.duration > 0 and aura.expirationTime > 0 then
                                auraStart = aura.expirationTime - aura.duration
                            end
                            StartInternalCooldown(cdID, auraStart)
                        end
                    else
                        state.auraActive = false
                        state.auraDuration = 0
                        state.auraExpiration = 0
                        state.auraStacks = 0
                        state.matchedAuraSpellID = nil
                        state.matchedAuraIcon = nil
                        state.matchedAuraName = nil
                        state.matchedAuraUnit = nil
                        state.matchedAuraUnitGUID = nil
                    end
                end
            elseif def.trackingType == "cooldown" and state.auraActive then
                -- "Buff Duration" was switched off while the buff was up.
                state.auraActive = false
                state.auraDuration = 0
                state.auraExpiration = 0
                state.auraStacks = 0
                state.matchedAuraSpellID = nil
                state.matchedAuraIcon = nil
                state.matchedAuraName = nil
            end
        else
            -- Unknown or inactive
            state.cooldownStart = 0
            state.cooldownDuration = 0
            state.cooldownEnabled = false
            state.auraActive = false
            state.auraStacks = 0
            state.matchedAuraSpellID = nil
            state.matchedAuraIcon = nil
            state.matchedAuraName = nil
            state.matchedAuraUnit = nil
            state.matchedAuraUnitGUID = nil
            state.internalCooldownExpiration = nil
        end

        runtimeState[cdID] = state

        -- Materialize known adapters here, in the state-writer path, rather
        -- than from EnumerateActive. This preserves lazy per-class allocation
        -- while keeping pool enumeration strictly read-only.
        if avail and avail.isKnown and not adapters[cdID] then
            adapters[cdID] = CreateAdapterFrame(cdID)
        end

        -- Update persistent adapter
        if adapters[cdID] then
            RefreshAdapterAndMirrors(cdID, "ReevaluateAdapter:" .. tostring(cdID))
        end
    end
end

-- The parent framework's PLAYER_LOGIN frame is created before this child
-- addon loads.  Once the compatibility layer moved into the child addon, that
-- framework frame could run the CDM's OnEnable before this dispatcher's own
-- PLAYER_LOGIN callback, leaving the first bar build with an empty availability
-- map.  Expose an explicit synchronous refresh so CDM initialization and
-- equipment rebuilds never depend on event-frame dispatch order.
-- CDM per-spell "Buff Duration": set of spell IDs (or nil) whose cooldown
-- rows also show their own buff on the player. Re-evaluates only on change.
function ns.SetCooldownAuraTracking(set)
    if set and not next(set) then set = nil end
    local old = cooldownAuraSpells
    if old == set then return end
    if old and set then
        local same = true
        for k, v in pairs(old) do if set[k] ~= v then same = false; break end end
        if same then for k in pairs(set) do if not old[k] then same = false; break end end end
        if same then return end
    end
    cooldownAuraSpells = set
    local ok, err = pcall(ReevaluateState)
    if not ok then ReportCompatibilityError("SetCooldownAuraTracking", err) end
end

function ns.RefreshCooldownViewerCompatibility()
    local ok, err = xpcall(function()
        UpdateAuraCache(true)
        ReevaluateAvailability()
        ReevaluateState()
    end, CompatibilityTraceback)
    if not ok then
        ReportCompatibilityError("RefreshCooldownViewerCompatibility", err)
        return false
    end
    return true
end

-- Coalesce UNIT_AURA and combat-log notifications into one refresh on the next
-- rendered frame. Some private-server cores occasionally omit a target
-- UNIT_AURA; the combat-log path below supplies a second authoritative wakeup
-- without adding a permanent polling ticker.
local auraRefreshQueued = false
local standardAuraRefreshQueued = false
local stateRefreshQueued = false
local executeRefreshQueued = false
local auraRefreshRetryAt = 0
local auraRefreshFailureCount = 0
local auraRefreshFrame = CreateFrame("Frame")
auraRefreshFrame:Hide()
auraRefreshFrame:SetScript("OnUpdate", function(self)
    if not stateRefreshQueued and not executeRefreshQueued then self:Hide(); return end
    local now = GetTime()
    if now < auraRefreshRetryAt then return end
    -- Consume the generation before work starts so a callback raised during
    -- the refresh can mark a newer generation dirty without being overwritten
    -- by the successful completion of this one.
    local refreshAuras = auraRefreshQueued
    local refreshStandardAuras = standardAuraRefreshQueued
    local refreshAllState = stateRefreshQueued
    local refreshExecuteOnly = executeRefreshQueued and not refreshAllState
    auraRefreshQueued = false
    standardAuraRefreshQueued = false
    stateRefreshQueued = false
    executeRefreshQueued = false
    local ok, err = xpcall(function()
        if refreshExecuteOnly then
            RefreshExecuteAdapters()
        else
            if refreshAuras then
                if refreshStandardAuras then
                    UpdateAuraCache()
                else
                    -- A party/raid member changed, but neither player nor
                    -- target did. Refresh only that member's two curated
                    -- Smart Group candidates instead of rescanning the normal
                    -- player/target caches on every raid UNIT_AURA event.
                    RefreshSmartGroupAuraCache(false)
                    cachedAuraTime = GetTime()
                end
            end
            ReevaluateState()
        end
    end, CompatibilityTraceback)
    if ok then
        auraRefreshFailureCount = 0
        auraRefreshRetryAt = 0
        if not stateRefreshQueued and not executeRefreshQueued then self:Hide() end
    else
        -- Keep the request armed. Exponential backoff prevents a persistent bad
        -- payload from becoming a refresh/error storm while still self-healing.
        auraRefreshFailureCount = auraRefreshFailureCount + 1
        local retryDelay = math.min(10, 2 ^ math.min(auraRefreshFailureCount - 1, 4))
        -- Preserve both the failed generation and any newer aura request
        -- raised synchronously while ReevaluateState was running.
        auraRefreshQueued = auraRefreshQueued or refreshAuras
        standardAuraRefreshQueued = standardAuraRefreshQueued or refreshStandardAuras
        stateRefreshQueued = stateRefreshQueued or refreshAllState
        executeRefreshQueued = executeRefreshQueued or refreshExecuteOnly
        auraRefreshRetryAt = now + retryDelay
        ReportCompatibilityError(refreshAuras and "AuraRefresh"
            or (refreshExecuteOnly and "ExecuteRefresh" or "StateRefresh"), err)
    end
end)

local function QueueAuraRefresh(unit)
    if PlayerUsesSmartGroupAuras() and IsSmartGroupUnitToken(unit) then
        smartGroupDirtyUnits[unit] = true
    end
    if not unit or unit == "player" or unit == "target"
        or (UnitIsUnit and (UnitIsUnit(unit, "player") or UnitIsUnit(unit, "target"))) then
        standardAuraRefreshQueued = true
    end
    auraRefreshQueued = true
    stateRefreshQueued = true
    auraRefreshFrame:Show()
end

local function QueueStateRefresh()
    stateRefreshQueued = true
    auraRefreshFrame:Show()
end

local function QueueExecuteRefresh()
    executeRefreshQueued = true
    auraRefreshFrame:Show()
end

local function IsAuraCombatLogEvent(subEvent)
    return subEvent == "SPELL_AURA_APPLIED"
        or subEvent == "SPELL_AURA_REMOVED"
        or subEvent == "SPELL_AURA_REFRESH"
        or subEvent == "SPELL_AURA_APPLIED_DOSE"
        or subEvent == "SPELL_AURA_REMOVED_DOSE"
        or subEvent == "SPELL_AURA_BROKEN"
        or subEvent == "SPELL_AURA_BROKEN_SPELL"
end

-- Event Handling. Register first so shared-event callback order remains
-- compatibility -> main CDM -> Snapshot Tracker, matching TOC initialization.
local function CooldownViewerCompatibilityOnEvent(self, event, ...)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        cachedPlayerGUID = UnitGUID and UnitGUID("player")
    end
    if event == "PLAYER_LOGIN" or event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "PLAYER_EQUIPMENT_CHANGED" then
        ns.RefreshCooldownViewerCompatibility()
    elseif event == "PLAYER_ENTERING_WORLD" then
        wipe(playerDebuffsByGUID)
        ns.RefreshCooldownViewerCompatibility()
    elseif event == "GROUP_ROSTER_UPDATE" or event == "RAID_ROSTER_UPDATE"
        or event == "PARTY_MEMBERS_CHANGED" then
        ns.RefreshCooldownViewerCompatibility()
    elseif event == "UNIT_AURA" then
        local unit = ...
        if not unit or unit == "player" or unit == "target"
            or (PlayerUsesSmartGroupAuras() and IsSmartGroupUnitToken(unit))
            or (UnitIsUnit and (UnitIsUnit(unit, "player") or UnitIsUnit(unit, "target"))) then
            QueueAuraRefresh(unit)
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        QueueAuraRefresh("target")
    elseif event == "UNIT_HEALTH" then
        local unit = ...
        if unit == "target" or (unit and UnitIsUnit and UnitIsUnit(unit, "target")) then
            QueueExecuteRefresh()
        end
    elseif event == "SPELL_UPDATE_COOLDOWN" then
        -- Cooldown changes affect the whole catalog. Coalesce them with any
        -- same-frame aura or execute notification into one state pass.
        QueueStateRefresh()
    elseif event == "SPELL_UPDATE_USABLE" or event == "ACTIONBAR_UPDATE_USABLE" then
        -- Resource/usability changes only affect execute desaturation here.
        -- ACTIONBAR_UPDATE_USABLE is the native 3.3.5 event; keep the spell
        -- event as well for clients that expose the newer notification.
        QueueExecuteRefresh()
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        local _, subEvent = ...
        local isAuraEvent = IsAuraCombatLogEvent(subEvent)
        if subEvent ~= "UNIT_DIED" and not isAuraEvent then return end

        local _, _, sourceGUID, _, _, destinationGUID, _, _, spellID, spellName = ...
        if subEvent == "UNIT_DIED" then
            if destinationGUID then playerDebuffsByGUID[destinationGUID] = nil end
        else
            local auraType = select(subEvent == "SPELL_AURA_BROKEN_SPELL" and 15 or 12, ...)
            if auraType == "DEBUFF" and IsPlayerOrPetGUID(sourceGUID) then
                if subEvent == "SPELL_AURA_APPLIED" or subEvent == "SPELL_AURA_REFRESH" then
                    RememberPlayerDebuff(destinationGUID, spellID, spellName, true)
                elseif subEvent == "SPELL_AURA_APPLIED_DOSE" or subEvent == "SPELL_AURA_REMOVED_DOSE" then
                    RememberPlayerDebuff(destinationGUID, spellID, spellName, false)
                elseif subEvent == "SPELL_AURA_REMOVED" or subEvent == "SPELL_AURA_BROKEN"
                    or subEvent == "SPELL_AURA_BROKEN_SPELL" then
                    ForgetPlayerDebuff(destinationGUID, spellID)
                end
            end
            local targetGUID = UnitGUID("target")
            if targetGUID and destinationGUID == targetGUID then
                QueueAuraRefresh("target")
            end
            if destinationGUID == cachedPlayerGUID
               and (subEvent == "SPELL_AURA_APPLIED" or subEvent == "SPELL_AURA_REFRESH") then
                local cooldownIDs = internalCooldownIDsByAura[spellID]
                if cooldownIDs then
                    local now = GetTime()
                    for _, cooldownID in ipairs(cooldownIDs) do
                        local avail = availability[cooldownID]
                        if avail and avail.isKnown then
                            StartInternalCooldown(cooldownID, now)
                        end
                    end
                    QueueAuraRefresh("player")
                end
            end
        end
    end
end

ns.RegisterCDMEventCallback("cooldownViewerCompatibility", CooldownViewerCompatibilityOnEvent, {
    "PLAYER_LOGIN",
    "SPELLS_CHANGED",
    "PLAYER_TALENT_UPDATE",
    "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_ENTERING_WORLD",
    "GROUP_ROSTER_UPDATE",
    "RAID_ROSTER_UPDATE",
    "PARTY_MEMBERS_CHANGED",
    "UNIT_AURA",
    "SPELL_UPDATE_COOLDOWN",
    "SPELL_UPDATE_USABLE",
    "ACTIONBAR_UPDATE_USABLE",
    "PLAYER_TARGET_CHANGED",
    "COMBAT_LOG_EVENT_UNFILTERED",
}, {
    UNIT_HEALTH = { "target" },
})

-------------------------------------------------------------------------------
-- Multi-bar mirrors
--
-- The reanchor pass brackets its viewer walk with Begin/EndMirrorPass and
-- acquires one mirror per extra bar a cooldownID is placed on. Mirrors not
-- acquired during a pass (spell removed from that bar, bar disabled, spec
-- swap) are released: hidden, unanchored, and skipped by state repaints until
-- acquired again. Frames are kept for reuse, so toggling a placement never
-- leaks adapters.
-------------------------------------------------------------------------------
local mirrorPassActive = false

function ns.CompatBeginMirrorPass()
    mirrorPassActive = true
    for _, set in pairs(mirrors) do
        for _, mirror in pairs(set) do mirror._mirrorSeen = false end
    end
end

function ns.CompatAcquireMirror(cdID, barKey)
    if type(cdID) ~= "number" or type(barKey) ~= "string" then return nil end
    local primary = adapters[cdID]
    if not primary then return nil end
    local set = mirrors[cdID]
    if not set then
        set = {}
        mirrors[cdID] = set
    end
    local mirror = set[barKey]
    if not mirror then
        mirror = CreateAdapterFrame(cdID)
        mirror._mirrorBarKey = barKey
        mirror._mirrorOf = primary
        set[barKey] = mirror
    end
    mirror.layoutIndex = primary.layoutIndex
    mirror._mirrorSeen = true
    if not mirror._mirrorWanted then
        mirror._mirrorWanted = true
        SafeRefreshAdapter(mirror, "MirrorAcquire:" .. tostring(cdID))
    end
    return mirror
end

function ns.CompatEndMirrorPass()
    if not mirrorPassActive then return end
    mirrorPassActive = false
    for _, set in pairs(mirrors) do
        for _, mirror in pairs(set) do
            if mirror._mirrorWanted and not mirror._mirrorSeen then
                mirror._mirrorWanted = false
                local hfd = ns._hookFrameData and ns._hookFrameData[mirror]
                if hfd then hfd._cdmAnchor = nil end
                mirror:Hide()
                mirror:ClearAllPoints()
                if mirror.Cooldown and mirror.Cooldown.SetDrawSwipe then
                    mirror.Cooldown:SetDrawSwipe(false)
                end
            end
        end
    end
end

function ns.CompatForEachMirror(fn)
    for cdID, set in pairs(mirrors) do
        for barKey, mirror in pairs(set) do fn(mirror, cdID, barKey) end
    end
end

-- Global Viewer Pools (Mocking Retail UI Frames)
local function CreateMockPool(categoryID)
    return {
        EnumerateActive = function()
            -- A Retail itemFramePool contains frames for displayed/known
            -- abilities, not every definition for every class.  Unknown entries
            -- remain available through GetCooldownViewerCategorySet(..., true)
            -- for pickers and reconciliation.
            --
            -- On Retail, aura-only entries (equipment procs) only acquire a pool
            -- frame while the proc aura is active.  Returning inactive aura
            -- adapters here caused the hooks layer to process hidden frames,
            -- producing empty layout slots and icon overlaps when procs fired
            -- or faded.  Filter them out so only genuinely active adapters
            -- enter the collection/layout pass.
            local entries = C_CooldownViewer.GetCooldownViewerCategorySet(categoryID, false)
            local i = 0
            return function()
                while true do
                    i = i + 1
                    local cdID = entries[i]
                    if not cdID then return nil end
                    local adapter = adapters[cdID]
                    -- Skip aura-only adapters whose proc is not currently active.
                    -- Their frame is hidden by RefreshAdapterVisual and should not
                    -- participate in the bar layout.
                    -- Exception: If the aura is explicitly tracked by a bar that might
                    -- want to show an inactive placeholder (Always Show Buffs / hosted
                    -- on a CD bar), we must yield it so the hooks layer can inject one.
                    -- Debuff definitions are a small, class-scoped catalog and
                    -- must remain enumerable while their aura is missing.  The
                    -- hooks layer decides whether an entry was explicitly picked
                    -- and whether to draw its desaturated/hidden placeholder.
                    -- Do not gate this on _divertedSpellsDebuff[sid]: grouped Raid
                    -- debuffs can be picked under one rank/effect while the
                    -- definition's canonical spellID is another, which made the
                    -- inactive adapter disappear before Visibility When Missing
                    -- could be applied.
                    local forceYield = (categoryID == 5)
                    if adapter and adapter._adapterActive == false then
                        local def = definitions[cdID]
                        if def then
                            local sid = def.spellID or def.auraSpellID or def.iconSpellID
                            if categoryID == 3 or categoryID == 4 then
                                if ns._divertedSpellsBuff and ns._divertedSpellsBuff[sid] then
                                    forceYield = true
                                end
                                if ns._divertedBuffCdIDs and ns._divertedBuffCdIDs[cdID] then
                                    forceYield = true
                                end
                            end
                        end
                    end
                    if adapter and (adapter._adapterActive ~= false or forceYield) then
                        return adapter
                    end
                end
            end
        end,
        Acquire = function() end,
        Release = function() end,
        ReleaseAll = function() end,
    }
end

local function InitMockViewer(globalName, categoryID)
    local frame = _G[globalName]
    if not frame then
        if CreateFrame then
            frame = CreateFrame("Frame", globalName, UIParent)
        else
            frame = {}
            _G[globalName] = frame
        end
    end
    if not frame.SetAlpha then frame.SetAlpha = function(self, a) self._alpha = a end end
    if not frame.GetAlpha then frame.GetAlpha = function(self) return self._alpha or 1 end end
    if not frame.ClearAllPoints then frame.ClearAllPoints = function() end end
    if not frame.SetPoint then frame.SetPoint = function() end end
    if not frame.GetScale then frame.GetScale = function() return 1 end end
    if not frame.Layout then frame.Layout = function() end end
    frame.itemFramePool = CreateMockPool(categoryID)
    return frame
end

InitMockViewer("EssentialCooldownViewer", 1)
InitMockViewer("UtilityCooldownViewer", 2)
InitMockViewer("BuffIconCooldownViewer", 3)
InitMockViewer("BuffBarCooldownViewer", 4)
InitMockViewer("DebuffIconCooldownViewer", 5)
