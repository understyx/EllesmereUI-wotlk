-------------------------------------------------------------------------------
--  Themed Inspect Sheet
--  Mirrors the Character Sheet skinning for inspected characters.
--  Shared helpers (EllesmereUI.GetEnchantText)
--  are exported by CharacterSheet and loaded before this file.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
-- This file loads before the toolkit (see the .toc), so this is nil at load
-- time; SkinInspectSheet re-resolves it before use.
local WSkin = _G.EllesmereUIBlizzardSkin or (ns and ns.WSkin)
local skinned = false

local function ApplySharedType(region, tier, alpha)
    local skin = _G.EllesmereUIBlizzardSkin or WSkin
    if skin and skin.ApplyRetailTypography then skin:ApplyRetailTypography(region, tier, alpha) end
end

local MAX_GLYPH_SOCKETS = 6
local GLYPH_TYPE_MAJOR = 1
local GLYPH_TYPE_MINOR = 2
local INSPECT_GLYPH_TYPES = {
    [1] = GLYPH_TYPE_MAJOR,
    [2] = GLYPH_TYPE_MINOR,
    [3] = GLYPH_TYPE_MINOR,
    [4] = GLYPH_TYPE_MAJOR,
    [5] = GLYPH_TYPE_MINOR,
    [6] = GLYPH_TYPE_MAJOR,
}
local LGT = LibStub and LibStub:GetLibrary("LibGroupTalents-1.0", true)
local GetInspectItemsFrame
local glyphUI = {
    active = false,
    hasData = false,
    rows = {},
}

local function GetInspectGlyphType(socket)
    if type(_G.GetGlyphSocketInfo) == "function" then
        local talentGroup = type(_G.GetActiveTalentGroup) == "function" and _G.GetActiveTalentGroup() or nil
        local _, glyphType = _G.GetGlyphSocketInfo(socket, talentGroup)
        if glyphType == GLYPH_TYPE_MAJOR or glyphType == GLYPH_TYPE_MINOR then
            return glyphType
        end
    end
    return INSPECT_GLYPH_TYPES[socket] or GLYPH_TYPE_MAJOR
end

local function GetInspectGlyphUnit()
    local frame = _G.InspectFrame
    local unit = frame and frame.unit
    if not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then return nil end
    return unit
end

local function CollectInspectGlyphs(unit)
    if not LGT or not unit then return nil end

    local spellIDs = { LGT:GetUnitGlyphs(unit) }
    local glyphs = {}
    local count = 0
    for socket = 1, MAX_GLYPH_SOCKETS do
        local spellID = spellIDs[socket]
        if type(spellID) == "number" and spellID > 0 then
            local spellName, _, icon = GetSpellInfo(spellID)
            local itemID = EllesmereUI and EllesmereUI.GetGlyphItemID and (EllesmereUI.GetGlyphItemID(spellID) or (spellName and EllesmereUI.GetGlyphItemID(spellName)))
            local glyphMeta = itemID and EllesmereUI and EllesmereUI.GetGlyphData and EllesmereUI.GetGlyphData(itemID)
            local glyphType
            if glyphMeta then
                if not spellName or spellName == "" then spellName = glyphMeta.name end
                -- Glyph spells use a generic cog icon; the glyph item icon is
                -- the recognisable major/minor glyph art.
                if glyphMeta.icon and glyphMeta.icon ~= "" then
                    icon = "Interface\\Icons\\" .. glyphMeta.icon
                end
                if glyphMeta.type == "minor" then
                    glyphType = GLYPH_TYPE_MINOR
                elseif glyphMeta.type == "major" then
                    glyphType = GLYPH_TYPE_MAJOR
                end
            end
            if itemID and type(_G.GetItemIcon) == "function" and not (glyphMeta and glyphMeta.icon) then
                icon = _G.GetItemIcon(itemID) or icon
            end
            glyphs[#glyphs + 1] = {
                spellID = spellID,
                itemID = itemID,
                glyphType = glyphType,
                name = spellName or EllesmereUI.Lf("Spell ID %d", spellID),
                icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark",
            }
            count = count + 1
        end
    end

    -- LibGroupTalents sends glyphs as a packed list without socket positions,
    -- so assign them to sockets by glyph type instead of list order.
    local bySocket, pending = {}, {}
    for _, glyph in ipairs(glyphs) do
        local placed = false
        if glyph.glyphType then
            for socket = 1, MAX_GLYPH_SOCKETS do
                if not bySocket[socket] and GetInspectGlyphType(socket) == glyph.glyphType then
                    bySocket[socket] = glyph
                    placed = true
                    break
                end
            end
        end
        if not placed then pending[#pending + 1] = glyph end
    end
    for _, glyph in ipairs(pending) do
        for socket = 1, MAX_GLYPH_SOCKETS do
            if not bySocket[socket] then
                bySocket[socket] = glyph
                break
            end
        end
    end
    return bySocket, count
end

local function HideNativeInspectPages()
    local paperDoll = GetInspectItemsFrame and GetInspectItemsFrame()
    if paperDoll then paperDoll:Hide() end
    if _G.InspectPVPFrame then _G.InspectPVPFrame:Hide() end
    if _G.InspectTalentFrame then _G.InspectTalentFrame:Hide() end
end

local function RestoreSelectedNativeInspectPage()
    local frame = _G.InspectFrame
    if not frame then return end
    local selected = frame.selectedTab or 1
    local paperDoll = GetInspectItemsFrame and GetInspectItemsFrame()
    if selected == 1 and paperDoll then paperDoll:Show() end
    if selected == 2 and _G.InspectPVPFrame then _G.InspectPVPFrame:Show() end
    if selected == 3 and _G.InspectTalentFrame then _G.InspectTalentFrame:Show() end

    local selectedTab = _G["InspectFrameTab" .. tostring(selected)]
    if selectedTab and selectedTab.Disable then selectedTab:Disable() end
end

local function ActivateInspectGlyphPage()
    local frame = _G.InspectFrame
    if not frame or not glyphUI.hasData or not glyphUI.panel then return end

    glyphUI.active = true
    -- The custom page does not change Blizzard's selectedTab value. Re-enable
    -- the previously selected native tab so it remains clickable as the way
    -- back from Glyphs even when Blizzard had disabled it as "selected".
    local selectedTab = _G["InspectFrameTab" .. tostring(frame.selectedTab or 1)]
    if selectedTab and selectedTab.Enable then selectedTab:Enable() end
    HideNativeInspectPages()
    glyphUI.panel:Show()

    if glyphUI.updateTabs then glyphUI.updateTabs() end
end

local function ReturnToInspectEquipment()
    glyphUI.active = false
    if glyphUI.panel then glyphUI.panel:Hide() end

    -- InspectPaperDollFrame's OnShow formats the unit's race and class without
    -- guarding nil. Target-change events can reach us before Blizzard closes
    -- or retargets InspectFrame, so never synthesize a tab click until all of
    -- the strings expected by that formatter are available.
    local unit = GetInspectGlyphUnit()
    local className = unit and UnitClass(unit)
    local raceName = unit and UnitRace(unit)
    if type(className) ~= "string" or className == ""
       or type(raceName) ~= "string" or raceName == "" then
        if glyphUI.updateTabs then glyphUI.updateTabs() end
        return
    end

    local tab = _G.InspectFrameTab1
    if tab and tab.Click then
        tab:Click()
        return
    end

    local frame = _G.InspectFrame
    if frame then frame.selectedTab = 1 end
    local paperDoll = GetInspectItemsFrame and GetInspectItemsFrame()
    if paperDoll then paperDoll:Show() end
    if glyphUI.updateTabs then glyphUI.updateTabs() end
end

local function RefreshInspectGlyphs(requestData)
    local frame = _G.InspectFrame
    if not frame or not frame:IsShown()
       or (EllesmereUIDB and EllesmereUIDB.themedInspectSheet == false)
       or (EllesmereUI and EllesmereUI.BlizzWindowSkinsKilled and EllesmereUI.BlizzWindowSkinsKilled()) then
        if glyphUI.active then RestoreSelectedNativeInspectPage() end
        glyphUI.hasData = false
        if glyphUI.tab then glyphUI.tab:Hide() end
        if glyphUI.panel then glyphUI.panel:Hide() end
        glyphUI.active = false
        return
    end

    local unit = GetInspectGlyphUnit()
    local glyphs, glyphCount = CollectInspectGlyphs(unit)
    glyphs = glyphs or {}
    glyphCount = glyphCount or 0
    if requestData and glyphCount == 0 and LGT and unit then
        -- LibGroupTalents supplies glyphs through addon communication. Asking
        -- for talents also requests glyphs from compatible group members.
        LGT:GetUnitTalents(unit, true)
        glyphs, glyphCount = CollectInspectGlyphs(unit)
        glyphs = glyphs or {}
        glyphCount = glyphCount or 0
    end

    glyphUI.hasData = glyphCount > 0

    if glyphUI.tab then
        if glyphUI.hasData then glyphUI.tab:Show() else glyphUI.tab:Hide() end
    end

    for i = 1, MAX_GLYPH_SOCKETS do
        local row = glyphUI.rows[i]
        local glyph = glyphs[i]
        if row then
            local minor = row.glyphType == GLYPH_TYPE_MINOR
            row.spellID = glyph and glyph.spellID or nil
            row.itemID = glyph and glyph.itemID or nil
            row.name:SetText(glyph and glyph.name or EllesmereUI.L("Empty slot"))
            row.name:SetTextColor(1, 1, 1, glyph and 0.92 or 0.58)
            if glyph then
                row.icon:SetTexture(glyph.icon)
                row.icon:Show()
                row.emptyMark:Hide()
            else
                row.icon:SetTexture(nil)
                row.icon:Hide()
                row.emptyMark:SetText("+")
                row.emptyMark:Show()
            end
            row.typeLabel:SetText(minor and EllesmereUI.L("MINOR GLYPH") or EllesmereUI.L("MAJOR GLYPH"))
            row:Show()
        end
    end

    if not glyphUI.hasData then
        if glyphUI.active then
            ReturnToInspectEquipment()
        elseif glyphUI.panel then
            glyphUI.panel:Hide()
        end
    elseif glyphUI.active and glyphUI.panel then
        HideNativeInspectPages()
        glyphUI.panel:Show()
    end

    if glyphUI.layoutTabs then glyphUI.layoutTabs() end
    if glyphUI.updateTabs then glyphUI.updateTabs() end
end

-- External weak-keyed lookup table for frame state (prevents tainting Blizzard frames)
local FFD = setmetatable({}, { __mode = "k" })
local function GetFFD(frame)
    local d = FFD[frame]
    if not d then d = {}; FFD[frame] = d end
    return d
end

-- Equipment slot lists
local EUI_ALL_SLOTS = {
    "InspectHeadSlot", "InspectNeckSlot", "InspectShoulderSlot", "InspectBackSlot",
    "InspectChestSlot", "InspectShirtSlot", "InspectTabardSlot", "InspectWristSlot",
    "InspectHandsSlot", "InspectWaistSlot", "InspectLegsSlot", "InspectFeetSlot",
    "InspectTrinket0Slot", "InspectTrinket1Slot", "InspectFinger0Slot", "InspectFinger1Slot",
    "InspectMainHandSlot", "InspectSecondaryHandSlot", "InspectRangedSlot",
}

-- Slot grid layout mapping
local slotGridMap = {
    InspectHeadSlot = {col = 0, row = 0},
    InspectNeckSlot = {col = 0, row = 1},
    InspectShoulderSlot = {col = 0, row = 2},
    InspectBackSlot = {col = 0, row = 3},
    InspectChestSlot = {col = 0, row = 4},
    InspectShirtSlot = {col = 0, row = 5},
    InspectTabardSlot = {col = 0, row = 6},
    InspectWristSlot = {col = 0, row = 7},
    InspectHandsSlot = {col = 1, row = 0},
    InspectWaistSlot = {col = 1, row = 1},
    InspectLegsSlot = {col = 1, row = 2},
    InspectFeetSlot = {col = 1, row = 3},
    InspectFinger0Slot = {col = 1, row = 4},
    InspectFinger1Slot = {col = 1, row = 5},
    InspectTrinket0Slot = {col = 1, row = 6},
    InspectTrinket1Slot = {col = 1, row = 7},
    InspectMainHandSlot = {slot = "MainHand"},
    InspectSecondaryHandSlot = {slot = "SecondaryHand"},
    InspectRangedSlot = {slot = "Ranged"},
}

-- Retail nests the equipment buttons in InspectPaperDollItemsFrame.  The
-- 3.3.5 Inspect UI uses InspectPaperDollFrame itself for the same job.
-- Keeping that difference behind one helper lets the themed layout and all
-- visibility refreshes work on both versions.
GetInspectItemsFrame = function()
    return _G.InspectPaperDollItemsFrame or _G.InspectPaperDollFrame
end

-- Slots that can have enchants in WotLK (mirrors CharacterSheet)
local INSPECT_ENCHANT_SLOTS = {
    [INVSLOT_HEAD or 1]         = true,
    [INVSLOT_SHOULDER or 3]     = true,
    [INVSLOT_BACK or 15]        = true,
    [INVSLOT_CHEST or 5]        = true,
    [INVSLOT_WRIST or 9]        = true,
    [INVSLOT_HAND or 10]        = true,
    [INVSLOT_LEGS or 7]         = true,
    [INVSLOT_FEET or 8]         = true,
    [INVSLOT_MAINHAND or 16]    = true,
}

local function EUI_UpdateSlotStyle(slotName, slotID, textOverlayFrame, isRightColumn)
    local slot = _G[slotName]
    if not slot or not textOverlayFrame then return end

    local skipLabels = (slotName == "InspectShirtSlot" or slotName == "InspectTabardSlot")

    local inspectUnit = InspectFrame and InspectFrame.unit
    if not inspectUnit then return end

    local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT
    local itemLink = GetInventoryItemLink(inspectUnit, slotID)
    GetFFD(slot).itemLink = itemLink

    local borderR, borderG, borderB = 0.4, 0.4, 0.4
    if itemLink then
        local rarity = C_Item.GetItemQualityByID(itemLink)
        if rarity then
            borderR, borderG, borderB = C_Item.GetItemQualityColor(rarity)
        end
    end

    if EllesmereUI and EllesmereUI.PanelPP then
        EllesmereUI.PanelPP.SetBorderColor(slot, borderR, borderG, borderB, 1)
    end
    GetFFD(slot).border = true

    -- Keep inspect item levels and readable enchant names on the same color
    -- path as the character sheet (custom override > item rarity > white).
    local ilvlColor
    if EllesmereUIDB and EllesmereUIDB.charSheetItemLevelUseColor and EllesmereUIDB.charSheetItemLevelColor then
        ilvlColor = EllesmereUIDB.charSheetItemLevelColor
    elseif itemLink and (not EllesmereUIDB or EllesmereUIDB.charSheetColorItemLevel ~= false) then
        local _, _, quality = GetItemInfo(itemLink)
        if quality then
            local r, g, b = GetItemQualityColor(quality)
            ilvlColor = { r = r, g = g, b = b }
        end
    end
    ilvlColor = ilvlColor or { r = 1, g = 1, b = 1 }

    -- Item level label (font size matches CharacterSheet). The label is
    -- created once and rewritten on every call: the same slot frames are reused
    -- for each inspected player, so a stale value must be cleared, not kept.
    local ilvl = itemLink and not skipLabels and select(4, GetItemInfo(itemLink))
    local ilvlText = GetFFD(slot).iLvlText
    if ilvl and ilvl > 0 then
        if not ilvlText then
            ilvlText = textOverlayFrame:CreateFontString(nil, "OVERLAY")
            ilvlText:SetJustifyH("CENTER")

            -- MH/OH stack above the slot (anchored at the end of this
            -- function); a side label on the OH would run over the ranged slot.
            if slotName == "InspectMainHandSlot" then
                ilvlText:SetJustifyH("RIGHT")
            elseif slotName == "InspectSecondaryHandSlot" then
                ilvlText:SetJustifyH("LEFT")
            elseif isRightColumn then
                ilvlText:SetPoint("CENTER", slot, "LEFT", -15, 10)
            else
                ilvlText:SetPoint("CENTER", slot, "RIGHT", 15, 10)
            end

            GetFFD(slot).iLvlText = ilvlText
        end

        local itemLevelSize = EllesmereUIDB and EllesmereUIDB.charSheetItemLevelSize or 11
        ilvlText:SetFont(fontPath, itemLevelSize, "")
        ilvlText:SetText(ilvl)
        ilvlText:SetTextColor(ilvlColor.r, ilvlColor.g, ilvlColor.b, 0.9)
        GetFFD(slot).hasIlvl = true
    elseif ilvlText then
        ilvlText:SetText("")
        ilvlText:Hide()
        GetFFD(slot).hasIlvl = false
    end

    -- Enchant label (font size matches CharacterSheet)
    local enchantLabel = GetFFD(slot).enchantText
    if itemLink and not skipLabels then
        local enchantSize = EllesmereUIDB and EllesmereUIDB.charSheetEnchantSize or 9
        local enchantText = EllesmereUI.GetEnchantText(slotID, inspectUnit)
        local canHaveEnchant = INSPECT_ENCHANT_SLOTS[slotID]
        local inspLvl = UnitLevel(inspectUnit)
        local atEnchantLevel = inspLvl and inspLvl >= 80 or false
        local isMissing = atEnchantLevel and canHaveEnchant and itemLink and (enchantText == "" or not enchantText)
        local hasEnchant = enchantText and enchantText ~= ""

        local iconOnly, tooltipText
        if isMissing then
            iconOnly    = "|TInterface\\Buttons\\UI-GroupLoot-Pass-Up:14:14:0:0|t"
            tooltipText = "Enchant missing"
        elseif hasEnchant then
            local icons = {}
            for atlas in enchantText:gmatch("|A:[^|]+|a") do
                icons[#icons + 1] = atlas
            end
            for tex in enchantText:gmatch("|T[^|]+|t") do
                icons[#icons + 1] = tex
            end
            iconOnly    = table.concat(icons, "")
            tooltipText = enchantText:gsub("|A:[^|]+|a", ""):gsub("|T[^|]+|t", ""):gsub("^%s+", ""):gsub("%s+$", "")
            tooltipText = tooltipText:gsub("^Enchant%s+[^-]+%s*-%s*", "")
        end

        local showEnchants = (not EllesmereUIDB) or (EllesmereUIDB.inspectShowEnchants ~= false)
        local showNames = (not EllesmereUIDB) or (EllesmereUIDB.charSheetEnchantNames ~= false)
        local useName = hasEnchant and tooltipText and tooltipText ~= "" and (showNames or not iconOnly or iconOnly == "")
        local labelText = useName and tooltipText or (iconOnly ~= "" and iconOnly or tooltipText)

        if showEnchants and labelText and labelText ~= "" then
            if not enchantLabel then
                enchantLabel = textOverlayFrame:CreateFontString(nil, "OVERLAY")
                if slotName == "InspectMainHandSlot" then
                    enchantLabel:SetPoint("BOTTOMRIGHT", slot, "TOPRIGHT", 0, 2)
                    enchantLabel:SetJustifyH("RIGHT")
                elseif slotName == "InspectSecondaryHandSlot" then
                    enchantLabel:SetPoint("BOTTOMLEFT", slot, "TOPLEFT", 0, 2)
                    enchantLabel:SetJustifyH("LEFT")
                elseif slotName == "InspectRangedSlot" then
                    enchantLabel:SetPoint("LEFT", slot, "RIGHT", 5, -5)
                    enchantLabel:SetJustifyH("LEFT")
                elseif isRightColumn then
                    enchantLabel:SetPoint("RIGHT", slot, "LEFT", -5, -5)
                    enchantLabel:SetJustifyH("RIGHT")
                else
                    enchantLabel:SetPoint("LEFT", slot, "RIGHT", 5, -5)
                    enchantLabel:SetJustifyH("LEFT")
                end
                GetFFD(slot).enchantText = enchantLabel
            end

            local outlineFlag = EllesmereUI.SlugFlag and EllesmereUI.SlugFlag("OUTLINE, SLUG") or "OUTLINE"
            enchantLabel:SetFont(fontPath, enchantSize, useName and outlineFlag or "")
            if useName then
                -- Tooltip enchant green (GREEN_FONT_COLOR), matches the character sheet.
                enchantLabel:SetTextColor(0.1, 1, 0.1, 0.9)
            else
                enchantLabel:SetTextColor(1, 1, 1, 0.8)
            end
            enchantLabel:SetText(labelText)
            enchantLabel:Show()

            local hoverFrame = GetFFD(slot).enchantHoverFrame
            if not hoverFrame then
                hoverFrame = EllesmereUI.SafeCreateFrame("Frame", nil, textOverlayFrame)
                hoverFrame:SetFrameLevel(textOverlayFrame:GetFrameLevel() + 20)
                if slotName == "InspectMainHandSlot" then
                    hoverFrame:SetPoint("BOTTOMRIGHT", enchantLabel, "BOTTOMRIGHT", 0, 0)
                elseif slotName == "InspectSecondaryHandSlot" then
                    hoverFrame:SetPoint("BOTTOMLEFT", enchantLabel, "BOTTOMLEFT", 0, 0)
                elseif slotName == "InspectRangedSlot" then
                    hoverFrame:SetPoint("LEFT", slot, "RIGHT", 5, -5)
                elseif isRightColumn then
                    hoverFrame:SetPoint("RIGHT", slot, "LEFT", -5, -5)
                else
                    hoverFrame:SetPoint("LEFT", slot, "RIGHT", 5, -5)
                end
                hoverFrame:EnableMouse(true)
                GetFFD(slot).enchantHoverFrame = hoverFrame
            end
            local strW = math.max(20, enchantLabel:GetStringWidth() or 20)
            hoverFrame:SetSize(strW, 16)
            hoverFrame:SetScript("OnEnter", function()
                if tooltipText and tooltipText ~= "" and EllesmereUI.ShowWidgetTooltip then
                    EllesmereUI.ShowWidgetTooltip(hoverFrame, tooltipText)
                end
            end)
            hoverFrame:SetScript("OnLeave", function()
                if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
            end)
            hoverFrame:Show()
        else
            if enchantLabel then enchantLabel:SetText(""); enchantLabel:Hide() end
            if GetFFD(slot).enchantHoverFrame then GetFFD(slot).enchantHoverFrame:Hide() end
        end
    else
        if enchantLabel then enchantLabel:SetText(""); enchantLabel:Hide() end
        if GetFFD(slot).enchantHoverFrame then GetFFD(slot).enchantHoverFrame:Hide() end
    end

    -- MH/OH: enchant sits on the slot, item level stacks on top of it (or on
    -- the slot when there is no visible enchant). Matches the character sheet.
    local ilvlText = GetFFD(slot).iLvlText
    if ilvlText and (slotName == "InspectMainHandSlot" or slotName == "InspectSecondaryHandSlot") then
        local pt = slotName == "InspectMainHandSlot" and "RIGHT" or "LEFT"
        local ench = GetFFD(slot).enchantText
        ilvlText:ClearAllPoints()
        if ench and ench:IsShown() then
            ilvlText:SetPoint("BOTTOM" .. pt, ench, "TOP" .. pt, 0, 1)
        else
            ilvlText:SetPoint("BOTTOM" .. pt, slot, "TOP" .. pt, 0, 2)
        end
    end
end

-- GearScore row under the weapon slots (EllesmereUIBlizzardSkin_GearScore).
local function InspectGearScoreEnabled()
    return EllesmereUI.GearScore and (not EllesmereUIDB or EllesmereUIDB.inspectShowGearScore ~= false)
end

local gsRetry = { guid = nil, count = 0, pending = false }
local GS_MAX_RETRIES = 6

local UpdateInspectGearScore
UpdateInspectGearScore = function()
    local frame = InspectFrame
    local fs = frame and GetFFD(frame).gsText
    if not fs then return end
    local unit = frame.unit
    if not InspectGearScoreEnabled() or not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then
        GetFFD(frame).hasGS = false
        fs:SetText("")
        fs:Hide()
        return
    end

    local GS = EllesmereUI.GearScore
    local score, complete = GS.GetUnitScore(unit)
    if score > 0 then
        fs:SetText(format("GS %d", score))
        fs:SetTextColor(GS.GetColor(score))
        GetFFD(frame).hasGS = true
    else
        fs:SetText("")
        GetFFD(frame).hasGS = false
    end
    local itemsFrame = GetInspectItemsFrame and GetInspectItemsFrame()
    if GetFFD(frame).hasGS and not glyphUI.active and itemsFrame and itemsFrame:IsShown() then
        fs:Show()
    else
        fs:Hide()
    end

    -- Inspected items the client has not cached yet score as missing; retry a
    -- few times for the same player while the window stays open.
    local guid = UnitGUID(unit)
    if gsRetry.guid ~= guid then gsRetry.guid = guid; gsRetry.count = 0 end
    if not complete and not gsRetry.pending and gsRetry.count < GS_MAX_RETRIES then
        gsRetry.pending = true
        gsRetry.count = gsRetry.count + 1
        C_Timer.After(0.5, function()
            gsRetry.pending = false
            if InspectFrame and InspectFrame:IsShown() then UpdateInspectGearScore() end
        end)
    end
end

-- Blizzard updates the slot buttons one by one; score once per batch.
local gsQueued = false
local function QueueInspectGearScore()
    if gsQueued then return end
    gsQueued = true
    C_Timer.After(0, function()
        gsQueued = false
        UpdateInspectGearScore()
    end)
end

-- Apply tab visibility: show labels only on Tab 1
-- Similar to ApplyTabVisibility in CharacterSheet.lua
-- Takes a boolean parameter: true = show labels (Tab 1), false = hide labels (Tab 2/3)
local function ApplyTabVisibility(showLabels)
    local frame = InspectFrame
    if not frame then return end

    -- Show/hide individual labels based on settings
    local showItemLevel = (not EllesmereUIDB) or (EllesmereUIDB.inspectShowItemLevel ~= false)

    local showEnchants = (not EllesmereUIDB) or (EllesmereUIDB.inspectShowEnchants ~= false)

    for slotName, _ in pairs(slotGridMap) do
        local slot = _G[slotName]
        if slot then
            -- Only show labels if on Tab 1 and settings allow
            if GetFFD(slot).iLvlText then
                if showLabels and showItemLevel and GetFFD(slot).hasIlvl then GetFFD(slot).iLvlText:Show() else GetFFD(slot).iLvlText:Hide() end
            end

            local enchantText = GetFFD(slot).enchantText
            if enchantText then
                local hasText = (enchantText:GetText() or "") ~= ""
                if showLabels and showEnchants and hasText then enchantText:Show() else enchantText:Hide() end
            end
        end
    end

    -- Hide/show average item level
    local frame = InspectFrame
    if frame then
        if GetFFD(frame).avgIlvlText then if showLabels and GetFFD(frame).hasAvgIlvl then GetFFD(frame).avgIlvlText:Show() else GetFFD(frame).avgIlvlText:Hide() end end
        if GetFFD(frame).gsText then
            if showLabels and GetFFD(frame).hasGS and InspectGearScoreEnabled() then GetFFD(frame).gsText:Show() else GetFFD(frame).gsText:Hide() end
        end
    end
end

-- Same level line as the character sheet, keeping the race until the spec is
-- known. Blizzard rewrites the line on every page change and unit update, which
-- runs this again through the hook.
local function RefreshInspectSpecLine()
    local levelText = _G.InspectLevelText
    local unit = InspectFrame and InspectFrame.unit
    if not levelText or not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then return end
    if EllesmereUIDB and (EllesmereUIDB.themedInspectSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then
        return
    end
    local level = UnitLevel(unit)
    local className, classToken = UnitClass(unit)
    if not level or not className then return end
    local prefix = EllesmereUI.Spec:GetPlayerSpecName(UnitGUID(unit), classToken) or UnitRace(unit)
    local label = prefix and (prefix .. " " .. className) or className
    levelText:SetText(EllesmereUI.FormatSheetLevelText(level, classToken, label))
end

-- Calculate average item level from inspected player
local function CalculateAverageItemLevel()
    if not InspectFrame or not InspectFrame.unit then
        return 0
    end

    local unit = InspectFrame.unit

    -- Use the proper WoW API for getting inspect item level
    if C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel then
        local ilvl = C_PaperDollInfo.GetInspectItemLevel(unit)
        if ilvl and ilvl > 0 then
            return ilvl
        end
    end

    return 0
end

local function SkinInspectSheet()
    WSkin = _G.EllesmereUIBlizzardSkin or WSkin
    if skinned then return end
    skinned = true

    local frame = InspectFrame
    if not frame then return end

    -- Keep Inspect distinctly smaller than CharacterFrame, but give the two
    -- equipment columns enough room to stay inside the shell.
    local INSPECT_WIDTH = 432
    frame:SetWidth(INSPECT_WIDTH)

    local isLegacyInspect = not _G.InspectPaperDollItemsFrame and _G.InspectPaperDollFrame ~= nil



    -- The 3.3.5 sheet builds its ornate frame from unnamed texture regions,
    -- rather than NineSlice/Background members.  Strip only direct texture
    -- regions from the chrome containers; equipment icons are children of the
    -- slot buttons and remain untouched.
    if isLegacyInspect and not GetFFD(frame)._legacyChromeStripped then
        GetFFD(frame)._legacyChromeStripped = true
        local function HideTextureRegions(owner)
            if not owner then return end
            for i = 1, owner:GetNumRegions() do
                local region = select(i, owner:GetRegions())
                if region and region.IsObjectType and region:IsObjectType("Texture") then
                    region:SetAlpha(0)
                end
            end
        end
        HideTextureRegions(frame)
        HideTextureRegions(_G.InspectPaperDollFrame)
        HideTextureRegions(_G.InspectModelFrame)

        for _, button in ipairs({ _G.InspectModelRotateLeftButton, _G.InspectModelRotateRightButton }) do
            if button then button:Hide() end
        end
    end


    -- Hide Blizzard backgrounds and borders
    for _, elem in ipairs({frame.NineSlice, frame.Background, frame.TitleBg,
                           frame.TopTileStreaks, frame.Portrait, frame.Bg,
                           InspectModelFrameBackgroundOverlay,
                           InspectModelFrameBorderRight, InspectModelFrameBorderLeft,
                           InspectModelFrameBorderBottom, InspectModelFrameBorderTop}) do
        if elem then elem:Hide() end
    end


    -- Hide Blizzard backgrounds; the shared retail shell replaces the native art.
    if InspectFrameBg then InspectFrameBg:SetAlpha(0) end
    if InspectFrameInset and InspectFrameInset.Bg then InspectFrameInset.Bg:SetAlpha(0) end



    -- Hide portrait (separate handling to ensure it's fully hidden)
    if InspectFramePortrait then
        InspectFramePortrait:Hide()
        InspectFramePortrait:SetAlpha(0)
    end

    -- Hide TopTileStreaks explicitly
    if frame.TopTileStreaks then
        frame.TopTileStreaks:Hide()
        frame.TopTileStreaks:SetAlpha(0)
    end

    -- Hide InspectModelScene ControlFrame (similar to CharacterModelScene in CharacterSheet)
    if InspectModelScene then
        if InspectModelScene.ControlFrame then
            InspectModelScene.ControlFrame:SetAlpha(0)
            InspectModelScene.ControlFrame:EnableMouse(false)
        end
    end

    -- Hide individual control buttons and textures
    local controlButtons = {
        "InspectModelFrameControlFrameZoomInButton",
        "InspectModelFrameControlFrameZoomOutButton",
        "InspectModelFrameControlFramePanButton",
        "InspectModelFrameControlFrameRotateLeftButton",
        "InspectModelFrameControlFrameRotateRightButton",
        "InspectModelFrameControlFrameRotateResetButton",
        "InspectModelFrameControlFrameLeft",
        "InspectModelFrameControlFrameMiddle",
        "InspectModelFrameControlFrameRight",
    }
    for _, buttonName in ipairs(controlButtons) do
        local btn = _G[buttonName]
        if btn then
            btn:SetAlpha(0)
            btn:EnableMouse(false)
        end
    end

    -- Hide InspectModelFrameBorder edges and corners explicitly
    for _, border in ipairs({InspectModelFrameBorderBottom, InspectModelFrameBorderLeft,
                             InspectModelFrameBorderTop, InspectModelFrameBorderRight,
                             InspectModelFrameBorderBottomRight, InspectModelFrameBorderBottomLeft,
                             InspectModelFrameBorderTopRight, InspectModelFrameBorderTopLeft,
                             InspectModelFrameBorderBottom2}) do
        if border then
            border:Hide()
            border:SetAlpha(0)
        end
    end

    -- Hide InspectModelFrameBackgroundOverlay explicitly
    if InspectModelFrameBackgroundOverlay then
        InspectModelFrameBackgroundOverlay:Hide()
        InspectModelFrameBackgroundOverlay:SetAlpha(0)
    end

    -- Hide InspectFrameInset.NineSlice (borders) but keep the frame for background
    if InspectFrameInset then
        if InspectFrameInset.NineSlice then
            InspectFrameInset.NineSlice:Hide()
            InspectFrameInset.NineSlice:SetAlpha(0)
        end
    end

    -- Hide InspectModelFrameBackground corners
    for _, corner in ipairs({InspectModelFrameBackgroundTopLeft, InspectModelFrameBackgroundTopRight,
                             InspectModelFrameBackgroundBotLeft, InspectModelFrameBackgroundBotRight}) do
        if corner then
            corner:Hide()
            corner:SetAlpha(0)
        end
    end

    if frame.PaperDollFrame and frame.PaperDollFrame.InnerBorder then
        for _, name in ipairs({"Top", "Bottom", "Left", "Right", "TopLeft", "TopRight", "BottomLeft", "BottomRight"}) do
            if frame.PaperDollFrame.InnerBorder[name] then
                frame.PaperDollFrame.InnerBorder[name]:Hide()
            end
        end
    end

    -- Hide PVP Frame background elements. Frames other addons parent in here
    -- are theirs to draw (see WSkin.IsForeignFrame).
    local IsForeign = ns.WSkin and ns.WSkin.IsForeignFrame
    if InspectPVPFrame then
        local numChildren = InspectPVPFrame:GetNumChildren()
        for i = 1, numChildren do
            local child = select(i, InspectPVPFrame:GetChildren())
            if child and not child:GetName()
               and child ~= GetFFD(InspectPVPFrame).statsCard
               and not (IsForeign and IsForeign(child, InspectPVPFrame)) then
                child:Hide()
            end
        end
    end

    -- Hide Guild Frame background elements
    if InspectGuildFrame then
        local numChildren = InspectGuildFrame:GetNumChildren()
        for i = 1, numChildren do
            local child = select(i, InspectGuildFrame:GetChildren())
            if child and not child:GetName()
               and not (IsForeign and IsForeign(child, InspectGuildFrame)) then
                child:Hide()
            end
        end
    end

    -- Hide unnamed decoration frames in main InspectFrame. The shared shell,
    -- model backing, and close button are applied after this native cleanup and
    -- remain excluded on later OnShow re-skins.
    local numChildren = frame:GetNumChildren()
    for i = 1, numChildren do
        local child = select(i, frame:GetChildren())
        if child and not child:GetName() and child:GetObjectType() == "Frame"
           and not (IsForeign and IsForeign(child, frame))
           and not (WSkin and WSkin.IsRetailShellChild and WSkin:IsRetailShellChild(frame, child))
           and child ~= GetFFD(frame).modelBgFrame then
            -- Only hide if it's not one of our known frames and not the TitleFrame or title parent
            local isTitleFrame = (frame.TitleFrame and child == frame.TitleFrame)
            local isTitleParent = (_G.inspectFrameTitleText and child == _G.inspectFrameTitleText:GetParent())
            if child ~= frame.PaperDollFrame and child ~= InspectPVPFrame and child ~= InspectGuildFrame
               and not isTitleFrame and not isTitleParent then
                child:Hide()
            end
        end
    end


    -- Apply the shell after native unnamed-child cleanup. The old shell was
    -- created before this sweep, which hid its pixel border and could hide its
    -- close button/model backing on this load-on-demand frame.
    local frameState = GetFFD(frame)
    if not frameState._inspectNativeTextures then
        frameState._inspectNativeTextures = {}
        for i = 1, select("#", frame:GetRegions()) do
            local region = select(i, frame:GetRegions())
            if region and region.IsObjectType and region:IsObjectType("Texture") then
                frameState._inspectNativeTextures[#frameState._inspectNativeTextures + 1] = region
            end
        end
    end
    -- The skin runs again on InspectFrame's later OnShow events. Capture only
    -- Blizzard's original regions once; otherwise this list would also catch
    -- the shell textures created by the first pass and hide the shell itself.
    local nativeTextures = frameState._inspectNativeTextures
    local function HideFrameTextures()
        for _, region in ipairs(nativeTextures) do region:SetAlpha(0) end
    end
    if WSkin and WSkin.SkinRetailWindow then
        WSkin:SkinRetailWindow(frame, {
            shellOnFrame = true,
            strip = false,
            pageSurface = false,
            headerBand = WSkin.Retail.geometry.twoLineHeaderHeight,
            titleRegion = _G.InspectNameText or _G.InspectFrameTitleText,
            titlePosition = { point = "TOP", y = -7 },
            closeButton = frame.CloseButton or _G.InspectFrameCloseButton,
            artRegions = {
                { object = frame, action = HideFrameTextures },
                frame.NineSlice, frame.Background, frame.TitleBg, frame.TopTileStreaks,
                frame.Portrait, frame.Bg, _G.InspectFramePortrait,
                _G.InspectFrameBg,
            },
            rehideOnShow = true,
        })
    end
    -- Create the same character-bg backing used by Character, once the
    -- load-on-demand model widget exists. Its anchors follow the legacy slots.
    local function TryCreateModelBg()
        if GetFFD(frame).modelBgFrame then return end
        local myModel = _G.InspectModelFrame
        if not myModel or not (WSkin and WSkin.CreateRetailModelBacking) then return end
        local headSlot = _G.InspectHeadSlot
        local handsSlot = _G.InspectHandsSlot
        local backing, texture = WSkin:CreateRetailModelBacking(frame, myModel, {
            leftAnchor = headSlot or myModel,
            leftPoint = "TOPLEFT",
            leftRelativePoint = "TOPLEFT",
            leftOffsetX = -8,
            leftOffsetY = 10,
            rightAnchor = handsSlot,
            rightPoint = "RIGHT",
            rightRelativePoint = "RIGHT",
            bottomAnchor = myModel,
            bottomPoint = "BOTTOM",
            bottomRelativePoint = "BOTTOM",
            bottomOffsetY = -18,
        })
        GetFFD(frame).modelBg = texture
        GetFFD(frame).modelBgFrame = backing
    end
    TryCreateModelBg()
    -- Retry on show in case Blizzard has not created the model widget yet.
    -- Staggered retries preserve the existing load-on-demand timing behavior.
    if not GetFFD(frame)._modelBgHooked then
        GetFFD(frame)._modelBgHooked = true
        frame:HookScript("OnShow", function()
            C_Timer.After(0, TryCreateModelBg)
            C_Timer.After(0.2, TryCreateModelBg)
            C_Timer.After(0.5, TryCreateModelBg)
        end)
    end

    local function SetInspectSurface(f)
        if not f or GetFFD(f)._euiSurface then return end
        local S = _G.EllesmereUIBlizzardSkin or (ns and ns.WSkin)
        if S and S.ApplyRetailSurface then
            S:ApplyRetailSurface(f, "card")
        end
        GetFFD(f)._euiSurface = true
    end

    local function SkinInspectPVP()
        local pvp = _G.InspectPVPFrame
        if not pvp then return end
        if GetFFD(pvp).statsCard then GetFFD(pvp).statsCard:Show() end
        if not GetFFD(pvp)._euiSkinned then
            GetFFD(pvp)._euiSkinned = true
            local S = _G.EllesmereUIBlizzardSkin or (ns and ns.WSkin)
            if S and S.StripTextures then S:StripTextures(pvp, true) end
            pvp:ClearAllPoints()
            pvp:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
            pvp:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)

            local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT

            -- Hide the unanchored "HONOR:" and "ARENA:" button overlays from Blizzard
            if _G.InspectPVPFrameHonor then _G.InspectPVPFrameHonor:Hide() end
            if _G.InspectPVPFrameArena then _G.InspectPVPFrameArena:Hide() end

            -- Top stats card (Today, Yesterday, Lifetime table). The stock
            -- 100px Honor frame is cramped vertically once its ornate artwork
            -- is removed, so give the content a taller themed surface.
            if not GetFFD(pvp).statsCard then
                local statsCard = CreateFrame("Frame", "EUI_InspectPVPStatsCard", pvp)
                statsCard:SetPoint("TOP", pvp, "TOP", 0, -45)
                statsCard:SetSize(384, 112)
                statsCard:SetFrameLevel(pvp:GetFrameLevel() + 1)
                SetInspectSurface(statsCard)
                GetFFD(pvp).statsCard = statsCard
            end

            local honor = _G.InspectPVPHonor
            if honor then
                honor:ClearAllPoints()
                honor:SetPoint("TOPLEFT", GetFFD(pvp).statsCard, "TOPLEFT", 12, -4)
                honor:SetSize(360, 104)
                honor:SetFrameLevel(GetFFD(pvp).statsCard:GetFrameLevel() + 1)

                -- Spread the stock labels across the taller card. Merely
                -- increasing InspectPVPHonor's height leaves every label packed
                -- into its original top half and produces a large empty area.
                local honorColumns = {
                    { "Today", -100 }, { "Yesterday", 0 }, { "Lifetime", 100 },
                }
                for _, column in ipairs(honorColumns) do
                    local prefix, x = column[1], column[2]
                    local heading = _G["InspectPVPHonor" .. prefix .. "Label"]
                    local kills = _G["InspectPVPHonor" .. prefix .. "Kills"]
                    local points = _G["InspectPVPHonor" .. prefix .. "Honor"]
                    if heading then
                        heading:ClearAllPoints()
                        heading:SetPoint("TOP", honor, "TOP", x, -12)
                    end
                    if kills then
                        kills:ClearAllPoints()
                        kills:SetPoint("TOP", honor, "TOP", x, -46)
                    end
                    if points then
                        points:ClearAllPoints()
                        points:SetPoint("TOP", honor, "TOP", x, -76)
                    end
                end
                if _G.InspectPVPHonorKillsLabel then
                    _G.InspectPVPHonorKillsLabel:ClearAllPoints()
                    _G.InspectPVPHonorKillsLabel:SetPoint("TOPLEFT", honor, "TOPLEFT", 8, -46)
                end
                if _G.InspectPVPHonorHonorLabel then
                    _G.InspectPVPHonorHonorLabel:ClearAllPoints()
                    _G.InspectPVPHonorHonorLabel:SetPoint("TOPLEFT", honor, "TOPLEFT", 8, -76)
                end
                if _G.InspectPVPFrameLine1 then
                    _G.InspectPVPFrameLine1:ClearAllPoints()
                    _G.InspectPVPFrameLine1:SetPoint("TOP", honor, "TOP", 0, -31)
                    _G.InspectPVPFrameLine1:SetWidth(250)
                end
            end

            -- Format stats fontstrings
            for _, statName in ipairs({
                "InspectPVPFrameHK_Today", "InspectPVPFrameHK_Yesterday", "InspectPVPFrameHK_Lifetime",
                "InspectPVPFrameHonor_Today", "InspectPVPFrameHonor_Yesterday", "InspectPVPFrameHonor_Lifetime",
                "InspectPVPHonorTodayLabel", "InspectPVPHonorTodayKills", "InspectPVPHonorTodayHonor",
                "InspectPVPHonorYesterdayLabel", "InspectPVPHonorYesterdayKills", "InspectPVPHonorYesterdayHonor",
                "InspectPVPHonorLifetimeLabel", "InspectPVPHonorLifetimeKills", "InspectPVPHonorLifetimeHonor",
                "InspectPVPHonorKillsLabel", "InspectPVPHonorHonorLabel",
            }) do
                local fs = _G[statName]
                if fs then
                    ApplySharedType(fs, "secondary")
                    fs:SetTextColor(1, 1, 1, 0.85)
                end
            end

            -- Style and position the 3 arena team cards
            for i = 1, 3 do
                local team = _G["InspectPVPTeam" .. i]
                if team then
                    if S and S.StripTextures then S:StripTextures(team) end
                    SetInspectSurface(team)
                    team:SetWidth(384)
                    team:SetHeight(80)
                    team:ClearAllPoints()
                    if i == 1 then
                        team:SetPoint("TOP", pvp, "TOP", 0, -169)
                    else
                        team:SetPoint("TOP", _G["InspectPVPTeam" .. (i - 1)], "BOTTOM", 0, -8)
                    end

                    -- The standard/emblem frames are siblings of the team
                    -- buttons, so moving the buttons alone leaves the emblems at
                    -- their old (too-low) coordinates. Re-anchor each emblem
                    -- inside its corresponding card and lift it slightly.
                    local standard = _G["InspectPVPTeam" .. i .. "Standard"]
                    if standard then
                        standard:ClearAllPoints()
                        standard:SetPoint("LEFT", team, "LEFT", 8, 6)
                        standard:SetFrameLevel(team:GetFrameLevel() + 2)
                    end

                    -- The arena data block is a child of the team button and
                    -- keeps the stock 300px layout. Moving only the outer card
                    -- leaves the name and season labels underneath the banner.
                    -- Reserve a fixed emblem column and constrain the rest of
                    -- the data to the card's interior.
                    local data = _G["InspectPVPTeam" .. i .. "Data"]
                    if data then
                        data:ClearAllPoints()
                        data:SetPoint("TOPLEFT", team, "TOPLEFT", 86, -6)
                        data:SetPoint("BOTTOMRIGHT", team, "BOTTOMRIGHT", -12, 6)
                        data:SetFrameLevel(team:GetFrameLevel() + 1)
                        for j = 1, select("#", data:GetRegions()) do
                            local region = select(j, data:GetRegions())
                            if region and region:IsObjectType("FontString") then
                                ApplySharedType(region, "secondary")
                            end
                        end
                    end
                    for j = 1, select("#", team:GetRegions()) do
                        local region = select(j, team:GetRegions())
                        if region and region:IsObjectType("FontString") then
                            ApplySharedType(region, "secondary")
                            region:SetTextColor(1, 1, 1, 0.85)
                        elseif region and region:IsObjectType("Texture") and region ~= team.backdrop then
                            region:SetAlpha(0)
                        end
                    end
                end
            end
        end
    end

    local function SkinInspectTalents()
        local tal = _G.InspectTalentFrame
        if not tal then return end
        if not GetFFD(tal)._euiSkinned then
            GetFFD(tal)._euiSkinned = true
            local S = _G.EllesmereUIBlizzardSkin or (ns and ns.WSkin)
            -- TalentFrame_Update writes the inspected class tree artwork into
            -- these four regions, so strip everything except them.
            local treeArt = {
                { _G.InspectTalentFrameBackgroundTopLeft, 0, 1, 0, 1 },
                { _G.InspectTalentFrameBackgroundTopRight, 0, 0.6875, 0, 1 },
                { _G.InspectTalentFrameBackgroundBottomLeft, 0, 1, 0, 0.5859375 },
                { _G.InspectTalentFrameBackgroundBottomRight, 0, 0.6875, 0, 0.5859375 },
            }
            local keepArt = {}
            for _, info in ipairs(treeArt) do
                if info[1] then keepArt[info[1]] = true end
            end
            for i = 1, tal:GetNumRegions() do
                local region = select(i, tal:GetRegions())
                if region and region:IsObjectType("Texture") and not keepArt[region] then
                    if S and S.Kill then S:Kill(region) else region:SetTexture(nil); region:Hide() end
                end
            end
            tal:ClearAllPoints()
            tal:SetAllPoints(frame)
            if tal.SetClipsChildren then tal:SetClipsChildren(true) end

            if _G.InspectTalentFrameCloseButton then _G.InspectTalentFrameCloseButton:Hide() end

            local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT

            -- Give the WotLK-only talent page the same deliberate body surface
            -- as the Inspect PvP page.  Keeping this inside the Inspect shell
            -- also prevents the tree and its scrollbar from bleeding into the
            -- footer tabs at unusual UI scales.
            local surface = EllesmereUI.SafeCreateFrame("Frame", nil, tal)
            surface:SetPoint("TOPLEFT", tal, "TOPLEFT", 16, -70)
            surface:SetPoint("BOTTOMRIGHT", tal, "BOTTOMRIGHT", -16, 39)
            surface:SetFrameLevel(math.max(0, tal:GetFrameLevel() - 1))
            surface:EnableMouse(false)
            SetInspectSurface(surface)
            GetFFD(tal).surface = surface

            -- Stretch the four art quadrants over the surface, keeping the
            -- native 256:44 x 256:75 split once the scrollbar gutter is cropped.
            local function LayoutTreeArt()
                local w, h = surface:GetWidth() - 2, surface:GetHeight() - 2
                if w <= 0 or h <= 0 then return end
                local leftW, topH = w * 256 / 300, h * 256 / 331
                for i, info in ipairs(treeArt) do
                    local tex = info[1]
                    if tex then
                        local right, bottom = (i == 2 or i == 4), (i >= 3)
                        tex:ClearAllPoints()
                        tex:SetPoint("TOPLEFT", surface, "TOPLEFT",
                            1 + (right and leftW or 0), -1 - (bottom and topH or 0))
                        tex:SetSize(right and (w - leftW) or leftW, bottom and (h - topH) or topH)
                        tex:SetTexCoord(info[2], info[3], info[4], info[5])
                        tex:SetDrawLayer("BACKGROUND", 1)
                        tex:SetAlpha(0.92)
                    end
                end
            end
            LayoutTreeArt()
            surface:SetScript("OnSizeChanged", LayoutTreeArt)

            local TALENT_TAB_W, TALENT_TAB_H = 124, 25
            local talentTabs = {}
            for i = 1, 3 do
                local tab = _G["InspectTalentFrameTab" .. i]
                if tab then
                    if S and S.StyleRetailTab then
                        S:StyleRetailTab(tab)
                    else
                        if S and S.StripTextures then S:StripTextures(tab) end
                        if S and S.HandleTab then S:HandleTab(tab) end
                    end
                    tab:SetSize(TALENT_TAB_W, TALENT_TAB_H)
                    local label = tab:GetFontString()
                    if label and not (S and S.StyleRetailTab) then
                        ApplySharedType(label, "secondary")
                        label:SetTextColor(1, 1, 1, 0.62)
                    end
                    talentTabs[#talentTabs + 1] = tab
                end
            end

            local sf = _G.InspectTalentFrameScrollFrame
            if sf then
                if S and S.StripTextures then S:StripTextures(sf) end
                sf:ClearAllPoints()
                sf:SetPoint("TOPLEFT", surface, "TOPLEFT", 18, -7)
                sf:SetPoint("BOTTOMRIGHT", surface, "BOTTOMRIGHT", -34, 31)
                if sf.SetClipsChildren then sf:SetClipsChildren(true) end

                -- Scale the entire scroll child so talent buttons, dependency
                -- arrows, and connector lines remain aligned as one unit.
                local scrollChild = sf.GetScrollChild and sf:GetScrollChild()
                if scrollChild and not GetFFD(scrollChild)._euiScaled then
                    GetFFD(scrollChild)._euiScaled = true
                    scrollChild:SetScale(1.06)
                end

                local sb = _G.InspectTalentFrameScrollFrameScrollBar
                if sb then
                    sb:ClearAllPoints()
                    sb:SetPoint("TOPLEFT", sf, "TOPRIGHT", 8, 0)
                    sb:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 8, 0)
                    if S and S.HandleRetailScrollBar then S:HandleRetailScrollBar(sb) end
                end
            end

            if _G.InspectTalentFramePointsBar then
                if S and S.StripTextures then S:StripTextures(_G.InspectTalentFramePointsBar) end
                _G.InspectTalentFramePointsBar:ClearAllPoints()
                _G.InspectTalentFramePointsBar:SetPoint("BOTTOM", surface, "BOTTOM", 0, 8)
                _G.InspectTalentFramePointsBar:SetWidth(350)
                for i = 1, select("#", _G.InspectTalentFramePointsBar:GetRegions()) do
                    local r = select(i, _G.InspectTalentFramePointsBar:GetRegions())
                    if r and r:IsObjectType("FontString") then
                        ApplySharedType(r, "secondary")
                        r:SetTextColor(1, 1, 1, 0.85)
                    end
                end
            end

            local function LayoutTalentTabs()
                local count = #talentTabs
                if count == 0 then return end
                local gap = 4
                local totalW = count * TALENT_TAB_W + (count - 1) * gap
                for i, tab in ipairs(talentTabs) do
                    tab:SetSize(TALENT_TAB_W, TALENT_TAB_H)
                    tab:ClearAllPoints()
                    if i == 1 then
                        tab:SetPoint("TOPLEFT", tal, "TOP", -totalW / 2, -37)
                    else
                        tab:SetPoint("LEFT", talentTabs[i - 1], "RIGHT", gap, 0)
                    end
                end
            end

            local function UpdateInspectTalentIcons()
                local curTal = _G.InspectTalentFrame
                if not curTal then return end
                local tabIndex = (_G.PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(curTal))
                    or curTal.selectedTab or 1

                LayoutTalentTabs()
                if S and S.UpdateRetailTab then
                    for i, tab in ipairs(talentTabs) do
                        S:UpdateRetailTab(tab, i == tabIndex)
                    end
                end

                for i = 1, (MAX_NUM_TALENTS or 40) do
                    local buttonName = "InspectTalentFrameTalent" .. i
                    local btn = _G[buttonName]
                    -- TalentFrame_Update writes the inspected spell texture
                    -- into this exact inherited ItemButtonTemplate region.
                    -- Preserve it instead of querying the talent API again or
                    -- drawing a second icon on top of the native one.
                    local icon = _G[buttonName .. "IconTexture"]
                        or (btn and (btn.icon or btn.Icon or btn.IconTexture))
                    local rank = _G[buttonName .. "Rank"]
                        or (btn and (btn.Rank or btn.rank))

                    if btn then
                        local bfd = GetFFD(btn)
                        if not bfd.euiSkinned then
                            -- Do not call StripTextures on a talent button: its
                            -- spell icon is one of the ordinary texture regions.
                            for j = 1, select("#", btn:GetRegions()) do
                                local region = select(j, btn:GetRegions())
                                if region and region:IsObjectType("Texture") and region ~= icon then
                                    region:SetTexture(nil)
                                end
                            end
                            -- Match the working player-talent skin and put the
                            -- template on the button itself.  A child backdrop
                            -- can share the button's frame level on this client
                            -- and cover BORDER-layer icon regions.
                            if S and S.SetTemplate then S:SetTemplate(btn, "Default") end
                            if S and S.StyleButton then S:StyleButton(btn) end
                            bfd.euiSkinned = true
                        end
                        btn:SetFrameLevel(btn:GetParent():GetFrameLevel() + 2)

                        if icon then
                            if S and S.SetInside then S:SetInside(icon, btn, 2, 2) end
                            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                            if icon.SetDrawLayer then icon:SetDrawLayer("ARTWORK", 1) end
                            icon:SetAlpha(1)
                            icon:Show()
                        end

                        if rank then
                            ApplySharedType(rank, "secondary")
                            if rank.SetDrawLayer then rank:SetDrawLayer("OVERLAY", 7) end
                            rank:ClearAllPoints()
                            rank:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
                            rank:SetShadowColor(0, 0, 0, 1)
                            rank:SetShadowOffset(1, -1)
                            rank:SetAlpha(1)
                        end
                    end
                end

            end


            LayoutTalentTabs()
            UpdateInspectTalentIcons()
            GetFFD(tal).updateTalents = UpdateInspectTalentIcons
            for _, tab in ipairs(talentTabs) do
                tab:HookScript("OnClick", function()
                    C_Timer.After(0, UpdateInspectTalentIcons)
                end)
            end
            if _G.InspectTalentFrame_Update then
                hooksecurefunc("InspectTalentFrame_Update", UpdateInspectTalentIcons)
            end
            -- Blizzard's tab handlers shrink these tabs to their label width,
            -- which leaves the centered row offset to the left.
            if _G.PanelTemplates_TabResize then
                local isTalentTab = {}
                for _, tab in ipairs(talentTabs) do isTalentTab[tab] = true end
                hooksecurefunc("PanelTemplates_TabResize", function(tab)
                    if isTalentTab[tab] then LayoutTalentTabs() end
                end)
            end
            -- Reassert the native icon's render layer after Blizzard changes
            -- its texture/desaturation while switching inspected talent tabs.
            if _G.TalentFrame_Update then
                hooksecurefunc("TalentFrame_Update", function(updatedFrame)
                    if updatedFrame == tal then
                        UpdateInspectTalentIcons()
                    end
                end)
            end
            tal:HookScript("OnShow", function()
                UpdateInspectTalentIcons()
                C_Timer.After(0, UpdateInspectTalentIcons)
            end)
        elseif GetFFD(tal).updateTalents then
            GetFFD(tal).updateTalents()
        end
    end

    -- Restyle Blizzard's Talents + View (dressing room) buttons in place.
    -- User clicks the actual Blizzard button so the secure handler fires
    -- natively with no addon taint in the call stack.
    do
        local SharedSkin = _G.EllesmereUIBlizzardSkin or (ns and ns.WSkin)
        local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT
        local BTN_W, BTN_H = 90, 21
        local BTN_Y = 8

        local function RestyleButton(btn, labelText, anchor, anchorPoint, xOff)
            if not btn then return end
            local ffd = GetFFD(btn)
            if ffd.restyled then return end
            ffd.restyled = true

            btn:ClearAllPoints()
            btn:SetPoint(anchor, frame, anchorPoint, xOff, BTN_Y)
            btn:SetSize(BTN_W, BTN_H)
            btn:SetFrameLevel(frame:GetFrameLevel() + 20)

            -- Shared primary-action treatment; the native button remains the
            -- clickable owner so its secure action continues to fire normally.
            if SharedSkin and SharedSkin.HandleRetailButton then
                SharedSkin:HandleRetailButton(btn, true)
            end

            -- Hide the native label (the View button is a dressing-room icon,
            -- not "Transmog") and draw our own, white like other skinned buttons.
            for _, region in ipairs({ btn:GetRegions() }) do
                if region.GetObjectType and region:GetObjectType() == "FontString" then
                    region:SetTextColor(0, 0, 0, 0)
                end
            end
            local label = btn:CreateFontString(nil, "OVERLAY")
            ApplySharedType(label, "secondary")
            label:SetPoint("CENTER", btn, "CENTER", 0, 0)
            label:SetJustifyH("CENTER")
            label:SetText(labelText)
            label:SetTextColor(1, 1, 1, 1)
            ffd.label = label

            btn:SetAlpha(1)
            btn:EnableMouse(true)
            btn:Show()
        end

        -- Suppress other unnamed buttons in InspectPaperDollItemsFrame.
        -- Never touch buttons other addons parent in here (theirs to run).
        local paperDollItemsFrame = GetInspectItemsFrame()
        if paperDollItemsFrame then
            local IsForeignBtn = ns.WSkin and ns.WSkin.IsForeignFrame
            local talentsBtn = paperDollItemsFrame.InspectTalents
            for i = 1, paperDollItemsFrame:GetNumChildren() do
                local child = select(i, paperDollItemsFrame:GetChildren())
                if child and child:GetObjectType() == "Button" and not child:GetName()
                   and child ~= talentsBtn
                   and not (IsForeignBtn and IsForeignBtn(child, paperDollItemsFrame)) then
                    child:SetAlpha(0)
                    child:EnableMouse(false)
                end
            end
            RestyleButton(talentsBtn, "Talents", "BOTTOMRIGHT", "BOTTOMRIGHT", -7)
        end

        local blizViewBtn = InspectPaperDollFrame and InspectPaperDollFrame.ViewButton
        RestyleButton(blizViewBtn, "Transmog", "BOTTOMLEFT", "BOTTOMLEFT", 10)
    end

    -- Hide slot wrapper frames
    for _, slotName in ipairs(EUI_ALL_SLOTS) do
        local frameName = slotName .. "Frame"
        if _G[frameName] then
            _G[frameName]:Hide()
        end
    end

    -- Show actual slot buttons and style them
    for _, slotName in ipairs(EUI_ALL_SLOTS) do
        local slot = _G[slotName]
        if slot then
            slot:Show()

            -- Hide ALL unnamed Texturen in den Slots (die Dekoration)
            local numRegions = slot:GetNumRegions()
            for i = 1, numRegions do
                local region = select(i, slot:GetRegions())
                if region and region:IsObjectType("Texture") then
                    local regionName = region:GetName()
                    -- Hide nur unnamed Texturen (nicht die Icon)
                    if not regionName or regionName ~= (slotName .. "IconTexture") then
                        region:SetAlpha(0)
                    end
                end
            end

            -- Hide Blizzard border and textures
            if slot.IconBorder then
                slot.IconBorder:Hide()
            end
            if slot.IconOverlay then
                slot.IconOverlay:Hide()
            end
            if slot.IconOverlay2 then
                slot.IconOverlay2:Hide()
            end

            -- Crop icon
            if slot.icon then
                local z = (EllesmereUIDB and EllesmereUIDB.charSheetIconZoom) or 0.07
                slot.icon:SetTexCoord(z, 1 - z, z, 1 - z)
            end

            local normalTexture = _G[slotName .. "NormalTexture"]
            if normalTexture then
                normalTexture:Hide()
            end

            -- Get item rarity for border color
            local itemLink = GetInventoryItemLink("inspect", slot:GetID())
            local borderR, borderG, borderB = 0.4, 0.4, 0.4  -- Default gray
            if itemLink then
                local _, _, rarity = GetItemInfo(itemLink)
                if rarity then
                    borderR, borderG, borderB = C_Item.GetItemQualityColor(rarity)
                end
            end

            -- Add rarity-colored border
            if EllesmereUI and EllesmereUI.PanelPP then
                EllesmereUI.PanelPP.CreateBorder(slot, borderR, borderG, borderB, 1,
                    EllesmereUI.Style.Tokens.border.width, "OVERLAY", 7)
            end

            local parent = slot:GetParent()
            if parent then
                parent:Show()
            end
        end
    end

    -- Grid layout: 2 columns, 8 rows
    local slotWidth = 40
    local cellWidth = isLegacyInspect and (INSPECT_WIDTH - 28 - slotWidth) or 280
    local cellHeight = 41
    local gridStartX = 14
    local gridStartY = -60

    -- Create overlay frame for text labels (above items, transparent, no mouse input)
    -- Reuse existing overlay to prevent frame multiplication on repeated reskins
    local textOverlayFrame = GetFFD(frame).textOverlayFrame
    if not textOverlayFrame then
        textOverlayFrame = EllesmereUI.SafeCreateFrame("Frame", "EUI_InspectSheet_TextOverlay", frame)
        textOverlayFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        textOverlayFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        textOverlayFrame:SetFrameLevel(frame:GetFrameLevel() + 10)
        textOverlayFrame:EnableMouse(false)
        GetFFD(frame).textOverlayFrame = textOverlayFrame
    end
    textOverlayFrame:SetAlpha(GetFFD(frame).textHidden and 0 or 1)
    textOverlayFrame:Show()

    -- Top-left eyeball toggle: temporarily hides all item slot text (item level,
    -- upgrade track, enchants) by alpha-ing the shared overlay. Session-only,
    -- matches the CharacterSheet eyeball. State lives in FFD so it survives the
    -- frequent inspect re-skins (the SetAlpha above re-applies it each pass).
    if not GetFFD(frame).textEyeBtn then
        local EYE_VISIBLE   = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-visible.tga"
        local EYE_INVISIBLE = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-invisible.tga"
        local eyeBtn = EllesmereUI.SafeCreateFrame("Button", "EUI_InspectSheet_TextEyeBtn", frame)
        eyeBtn:SetSize(20, 20)
        eyeBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -6)
        eyeBtn:SetFrameLevel(frame:GetFrameLevel() + 20)
        eyeBtn:SetAlpha(0.4)
        local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
        eyeTex:SetAllPoints()
        eyeTex:SetTexture(GetFFD(frame).textHidden and EYE_INVISIBLE or EYE_VISIBLE)
        eyeBtn:SetScript("OnClick", function()
            local hidden = not GetFFD(frame).textHidden
            GetFFD(frame).textHidden = hidden
            eyeTex:SetTexture(hidden and EYE_INVISIBLE or EYE_VISIBLE)
            if GetFFD(frame).textOverlayFrame then
                GetFFD(frame).textOverlayFrame:SetAlpha(hidden and 0 or 1)
            end
        end)
        eyeBtn:SetScript("OnEnter", function(self)
            self:SetAlpha(0.8)
            if EllesmereUI.ShowWidgetTooltip then
                EllesmereUI.ShowWidgetTooltip(self, GetFFD(frame).textHidden and "Show Item Text" or "Hide Item Text", { width = 135 })
            end
        end)
        eyeBtn:SetScript("OnLeave", function(self)
            self:SetAlpha(0.4)
            if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
        end)
        GetFFD(frame).textEyeBtn = eyeBtn
    end

    -- Position slots and style them
    local inspectItemsFrame = GetInspectItemsFrame()
    if inspectItemsFrame then
        for slotName, gridPos in pairs(slotGridMap) do
            local slot = _G[slotName]
            if slot then
                -- Skip weapon slots (they have no col/row, positioned separately)
                if not gridPos.col then
                    -- Still style them, but don't position
                    local isRightColumn = false
                    EUI_UpdateSlotStyle(slotName, slot:GetID(), textOverlayFrame, isRightColumn)
                else
                    slot:ClearAllPoints()
                    local xOffset = gridStartX + (gridPos.col * cellWidth)
                    local yOffset = gridStartY - (gridPos.row * cellHeight)
                    slot:SetPoint("TOPLEFT", inspectItemsFrame, "TOPLEFT", xOffset, yOffset)

                    -- Style the slot with borders, ilvl, enchants (right column = col 1)
                    local isRightColumn = gridPos.col == 1
                    EUI_UpdateSlotStyle(slotName, slot:GetID(), textOverlayFrame, isRightColumn)
                end
            end
        end
    end

    -- Use the full themed canvas on 3.3.5.  Its native paper-doll/model area is
    -- only about 330px wide, which is why widening the shell alone produced a
    -- large empty panel on the right.
    if isLegacyInspect and InspectModelFrame then
        InspectModelFrame:ClearAllPoints()
        InspectModelFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 55, -76)
        InspectModelFrame:SetSize(322, 352)
    end

    -- Position weapon slots at bottom (matches CharacterSheet pattern).
    if InspectMainHandSlot and InspectSecondaryHandSlot then
        InspectMainHandSlot:ClearAllPoints()
        -- Lift the weapon row to make room for the GearScore row beneath it.
        local weaponY = InspectGearScoreEnabled() and 30 or 18
        InspectMainHandSlot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", isLegacyInspect and 149 or 128, weaponY)
        InspectSecondaryHandSlot:ClearAllPoints()
        InspectSecondaryHandSlot:SetPoint("TOPLEFT", InspectMainHandSlot, "TOPRIGHT", 12, 0)
        if InspectRangedSlot then
            InspectRangedSlot:ClearAllPoints()
            InspectRangedSlot:SetPoint("TOPLEFT", InspectSecondaryHandSlot, "TOPRIGHT", 12, 0)
        end

        local gsText = GetFFD(frame).gsText
        if not gsText then
            gsText = textOverlayFrame:CreateFontString(nil, "OVERLAY")
            ApplySharedType(gsText, "value")
            gsText:SetJustifyH("CENTER")
            gsText:Hide()
            GetFFD(frame).gsText = gsText
        end
        gsText:ClearAllPoints()
        gsText:SetPoint("TOP", InspectSecondaryHandSlot, "BOTTOM", 0, -3)
        UpdateInspectGearScore()
    end

    -- Average item level, centered below the title/level text.
    -- Anchored to frame TOP so it sits below the character info header.
    do
        local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT

        -- Text overlay frame above model bg and fade
        if not GetFFD(frame).textOverlay then
            local txo = EllesmereUI.SafeCreateFrame("Frame", nil, frame)
            txo:SetAllPoints(frame)
            txo:SetFrameLevel((_G.InspectModelFrame and _G.InspectModelFrame:GetFrameLevel() or frame:GetFrameLevel()) + 5)
            txo:EnableMouse(false)
            GetFFD(frame).textOverlay = txo
        end
        local txo = GetFFD(frame).textOverlay
        txo:Show()

        if not GetFFD(frame).avgIlvlText then
            local ilvlFS = txo:CreateFontString(nil, "OVERLAY")
            ApplySharedType(ilvlFS, "title")
            if WSkin and WSkin.ApplyRetailAccent then WSkin:ApplyRetailAccent(ilvlFS) end
            ilvlFS:SetJustifyH("CENTER")
            ilvlFS:SetPoint("TOP", frame, "TOP", 0, -43)
            GetFFD(frame).avgIlvlText = ilvlFS
        end

        local avg = CalculateAverageItemLevel()
        if avg and avg > 0 then
            GetFFD(frame).avgIlvlText:SetFormattedText("%.2f", avg)
            GetFFD(frame).avgIlvlText:Show()
            GetFFD(frame).hasAvgIlvl = true
        else
            GetFFD(frame).avgIlvlText:SetText("")
            GetFFD(frame).avgIlvlText:Hide()
            GetFFD(frame).hasAvgIlvl = false
        end

    end

    -- Glyphs are an inspect page rather than a detached addon window. The tab
    -- is hidden unless LibGroupTalents has actual glyph spell IDs for this
    -- character, so an unavailable-data placeholder never occupies the UI.
    if not glyphUI.panel then
        local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT
        local panel = EllesmereUI.SafeCreateFrame("Frame", "EUI_InspectGlyphFrame", frame)
        panel:SetAllPoints(frame)
        panel:SetFrameLevel(frame:GetFrameLevel() + 2)
        panel:Hide()
        glyphUI.panel = panel

        local surface = EllesmereUI.SafeCreateFrame("Frame", nil, panel)
        surface:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -70)
        surface:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 39)
        surface:SetFrameLevel(panel:GetFrameLevel() + 1)
        glyphUI.surface = surface

        local ar, ag, ab = 0.05, 0.82, 0.62
        if WSkin and WSkin.GetRetailAccent then
            ar, ag, ab = WSkin:GetRetailAccent()
        end

        local majorHeader = surface:CreateFontString(nil, "OVERLAY")
        ApplySharedType(majorHeader, "section")
        majorHeader:SetTextColor(ar, ag, ab, 0.95)
        majorHeader:SetJustifyH("LEFT")
        majorHeader:SetPoint("TOPLEFT", surface, "TOPLEFT", 10, -6)
        majorHeader:SetWidth(184)
        majorHeader:SetText(EllesmereUI.L("MAJOR GLYPHS"))

        local minorHeader = surface:CreateFontString(nil, "OVERLAY")
        ApplySharedType(minorHeader, "section")
        minorHeader:SetTextColor(0.52, 0.70, 1.00, 0.90)
        minorHeader:SetJustifyH("LEFT")
        minorHeader:SetPoint("TOPLEFT", surface, "TOPLEFT", 204, -6)
        minorHeader:SetWidth(184)
        minorHeader:SetText(EllesmereUI.L("MINOR GLYPHS"))

        local majorRule = surface:CreateTexture(nil, "ARTWORK")
        majorRule:SetPoint("TOPLEFT", surface, "TOPLEFT", 10, -25)
        majorRule:SetSize(184, 1)
        majorRule:SetTexture(ar, ag, ab, 0.48)

        local minorRule = surface:CreateTexture(nil, "ARTWORK")
        minorRule:SetPoint("TOPLEFT", surface, "TOPLEFT", 204, -25)
        minorRule:SetSize(184, 1)
        minorRule:SetTexture(0.35, 0.58, 1.00, 0.42)

        local typeRows = { [GLYPH_TYPE_MAJOR] = 0, [GLYPH_TYPE_MINOR] = 0 }
        for socket = 1, MAX_GLYPH_SOCKETS do
            local glyphType = GetInspectGlyphType(socket)
            typeRows[glyphType] = typeRows[glyphType] + 1
            local minor = glyphType == GLYPH_TYPE_MINOR
            local row = EllesmereUI.SafeCreateFrame("Button", nil, surface)
            row:SetSize(184, 68)
            row:SetPoint("TOPLEFT", surface, "TOPLEFT", minor and 204 or 10,
                -38 - ((typeRows[glyphType] - 1) * 84))
            row:SetFrameLevel(surface:GetFrameLevel() + 2)
            if WSkin and WSkin.ApplyRetailSurface then
                WSkin:ApplyRetailSurface(row, "row")
            end
            row:SetBackdropBorderColor(minor and 0.35 or ar, minor and 0.58 or ag,
                minor and 1.00 or ab, minor and 0.42 or 0.55)

            local iconFrame = EllesmereUI.SafeCreateFrame("Frame", nil, row)
            iconFrame:SetSize(48, 48)
            iconFrame:SetPoint("LEFT", row, "LEFT", 11, 0)
            iconFrame:SetFrameLevel(row:GetFrameLevel() + 1)
            if WSkin and WSkin.ApplyRetailSurface then
                WSkin:ApplyRetailSurface(iconFrame, "input")
            end
            local icon = iconFrame:CreateTexture(nil, "ARTWORK")
            icon:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", 2, -2)
            icon:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -2, 2)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

            local emptyMark = iconFrame:CreateFontString(nil, "OVERLAY")
            ApplySharedType(emptyMark, "row")
            emptyMark:SetTextColor(minor and 0.52 or ar, minor and 0.70 or ag,
                minor and 1.00 or ab, 0.70)
            emptyMark:SetPoint("CENTER", iconFrame, "CENTER", 0, 0)

            local name = row:CreateFontString(nil, "OVERLAY")
            ApplySharedType(name, "secondary")
            name:SetTextColor(1, 1, 1, 0.88)
            name:SetJustifyH("LEFT")
            name:SetJustifyV("TOP")
            name:SetPoint("TOPLEFT", row, "TOPLEFT", 68, -13)
            name:SetSize(106, 27)

            local typeLabel = row:CreateFontString(nil, "OVERLAY")
            ApplySharedType(typeLabel, "secondary")
            typeLabel:SetTextColor(minor and 0.52 or ar, minor and 0.70 or ag,
                minor and 1.00 or ab, 0.90)
            typeLabel:SetJustifyH("LEFT")
            typeLabel:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 68, 12)
            typeLabel:SetSize(106, 12)

            row.glyphType = glyphType
            row.icon = icon
            row.emptyMark = emptyMark
            row.name = name
            row.typeLabel = typeLabel
            row:SetScript("OnEnter", function(self)
                if self.itemID then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetHyperlink("item:" .. tostring(self.itemID))
                    GameTooltip:Show()
                elseif self.spellID then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    if GameTooltip.SetSpellByID then
                        GameTooltip:SetSpellByID(self.spellID)
                    else
                        GameTooltip:SetHyperlink("spell:" .. tostring(self.spellID))
                    end
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnClick", function(self)
                if self.itemID and IsModifiedClick and IsModifiedClick("CHATLINK") then
                    local _, link = GetItemInfo(self.itemID)
                    if not link and EllesmereUI and EllesmereUI.GetGlyphData then
                        local meta = EllesmereUI.GetGlyphData(self.itemID)
                        if meta then
                            link = string.format("|cffffffff|Hitem:%d:0:0:0:0:0:0:0:80:0|h[%s]|h|r", self.itemID, meta.name)
                        end
                    end
                    if link and ChatEdit_InsertLink then
                        ChatEdit_InsertLink(link)
                    end
                end
            end)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
            row:Hide()
            glyphUI.rows[socket] = row
        end
    end

    if not glyphUI.tab then
        local fontPath = EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT
        local tab = EllesmereUI.SafeCreateFrame("Button", "EUI_InspectFrameGlyphTab", frame)
        tab:SetSize(108, 25)
        tab:SetFrameLevel(frame:GetFrameLevel() + 20)
        local label = tab:CreateFontString(nil, "OVERLAY")
        ApplySharedType(label, "secondary")
        label:SetPoint("CENTER")
        tab:SetFontString(label)
        tab:SetText(EllesmereUI.L("Glyphs"))
        tab:SetScript("OnClick", ActivateInspectGlyphPage)
        tab:Hide()
        glyphUI.tab = tab
    end

    -- Style Tabs (InspectFrameTab1, 2, 3 + conditional Glyphs)
    local S = _G.EllesmereUIBlizzardSkin or (ns and ns.WSkin)
    local inspTabs = {}
    for i = 1, 3 do
        local tab = _G["InspectFrameTab" .. i]
        if tab then
            inspTabs[#inspTabs + 1] = tab
            if S and S.StyleRetailTab then S:StyleRetailTab(tab) end
        end
    end
    inspTabs[#inspTabs + 1] = glyphUI.tab
    if S and S.StyleRetailTab then S:StyleRetailTab(glyphUI.tab) end
    if ns.WSkin and ns.WSkin.NormalizeTabRow then ns.WSkin.NormalizeTabRow(inspTabs) end

    local function LayoutInspectTabs()
        if not isLegacyInspect or not S or not S.LayoutRetailTabRow then return end
        S:LayoutRetailTabRow(inspTabs, frame)
    end
    glyphUI.layoutTabs = LayoutInspectTabs
    LayoutInspectTabs()

    -- Update tab visuals on show
    local function UpdateTabVisuals()
        local isGlyphs = glyphUI.active and glyphUI.hasData
        local isTab1 = not isGlyphs and (frame.selectedTab or 1) == 1
        local isTab2 = not isGlyphs and (frame.selectedTab or 1) == 2
        local isTab3 = not isGlyphs and (frame.selectedTab or 1) == 3

        if isTab2 then SkinInspectPVP() end
        if isTab3 then SkinInspectTalents() end
        if glyphUI.panel then
            if isGlyphs then
                HideNativeInspectPages()
                glyphUI.panel:Show()
            else
                glyphUI.panel:Hide()
            end
        end

        -- Show model background only on Tab 1
        if GetFFD(frame).modelBg then
            if isTab1 then GetFFD(frame).modelBg:Show() else GetFFD(frame).modelBg:Hide() end
        end
        if GetFFD(frame).modelBgGlow then
            if isTab1 then GetFFD(frame).modelBgGlow:Show() else GetFFD(frame).modelBgGlow:Hide() end
        end

        -- Show the Talents button only on Tab 1 (Character sheet)
        if GetFFD(frame).talentsBtn then
            if isTab1 then GetFFD(frame).talentsBtn:Show() else GetFFD(frame).talentsBtn:Hide() end
        end

        -- Update label visibility with ApplyTabVisibility - only show on Tab 1
        ApplyTabVisibility(isTab1)

        for i = 1, 3 do
            local tab = _G["InspectFrameTab" .. i]
            if tab then
                local isActive = not isGlyphs and (frame.selectedTab or 1) == i
                if S and S.UpdateRetailTab then S:UpdateRetailTab(tab, isActive) end
            end
        end
        if glyphUI.tab and S and S.UpdateRetailTab then
            S:UpdateRetailTab(glyphUI.tab, isGlyphs)
        end
    end
    glyphUI.updateTabs = UpdateTabVisuals

    -- Hook to update tabs when they change (once only)
    if frame.HookScript and not GetFFD(frame)._tabHooked then
        GetFFD(frame)._tabHooked = true
        frame:HookScript("OnShow", function()
            UpdateTabVisuals()
        end)

        for i = 1, 3 do
            local tab = _G["InspectFrameTab" .. i]
            if tab then
                tab:HookScript("OnClick", function()
                    glyphUI.active = false
                    if glyphUI.panel then glyphUI.panel:Hide() end
                    UpdateTabVisuals()
                    local isTab1 = (frame.selectedTab or 1) == 1
                    ApplyTabVisibility(isTab1)
                end)
            end
        end
    end

    RefreshInspectGlyphs(true)
    UpdateTabVisuals()

    -- Scale fully owned by Blizzard (SetScale on secure panels taints
    -- UIParentPanelManager execution context).
    frame:SetFrameStrata("HIGH")

    -- Center the title within the frame (406px wide).
    if frame.TitleContainer then
        frame.TitleContainer:Show()
        frame.TitleContainer:SetAlpha(1)
        frame.TitleContainer:SetFrameStrata("HIGH")
        frame.TitleContainer:SetFrameLevel(frame:GetFrameLevel() + 20)
        frame.TitleContainer:ClearAllPoints()
        frame.TitleContainer:SetWidth(330)
        frame.TitleContainer:SetPoint("TOP", frame, "TOP", 0, 0)

        for i = 1, frame.TitleContainer:GetNumChildren() do
            local child = select(i, frame.TitleContainer:GetChildren())
            if child and child:GetObjectType() == "FontString" then
                child:SetJustifyH("CENTER")
            end
        end
    end


    -- Legacy title widgets are not inside TitleContainer.
    if isLegacyInspect then
        local nameText = _G.InspectNameText or _G.InspectFrameTitleText
        local levelText = _G.InspectLevelText
        if nameText then
            nameText:ClearAllPoints()
            nameText:SetPoint("TOP", frame, "TOP", 0, -7)
            nameText:SetJustifyH("CENTER")
        end
        if levelText then
            levelText:ClearAllPoints()
            levelText:SetPoint("TOP", nameText or frame, nameText and "BOTTOM" or "TOP", 0, nameText and -5 or -28)
            levelText:SetJustifyH("CENTER")
            -- Blizzard's XML gives the two sheets different fonts here.
            local charLevel = _G.CharacterLevelText
            local font, size, flags
            if charLevel then font, size, flags = charLevel:GetFont() end
            if font then
                levelText:SetFont(font, size, flags)
                levelText:SetShadowOffset(charLevel:GetShadowOffset())
                levelText:SetShadowColor(charLevel:GetShadowColor())
            end
        end
    end

end

-- Replicates stock Blizzard's Inspect-docks-beside-Character layout, since
-- nothing here pairs the two otherwise and InspectFrame's live model bleeds
-- through CharacterFrame's when they overlap. Docking beside CharacterFrame
-- removes the overlap, so no strata/z-order fight is needed -- a strata write
-- on a protected frame is an insecure, tainting write, so we never do one.
local DOCK_MARGIN = 4

-- InspectFrame can be a protected frame, and a plain ClearAllPoints/SetPoint on
-- a protected frame taints its tree. Reposition through a SecureHandler
-- restricted-environment snippet instead: it executes securely and never
-- taints. The handler is parented to UIParent, so self:GetParent() inside the
-- snippet IS UIParent and the frame anchors relative to UIParent. Combat-gated,
-- since secure repositioning of a protected frame is blocked in combat.
local securePositioner = EllesmereUI.SafeCreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
local function SecureSetPoint(frame, point, relPoint, x, y)
    if InCombatLockdown() then return false end
    securePositioner:SetFrameRef("f", frame)
    securePositioner:SetAttribute("p", point)
    securePositioner:SetAttribute("rp", relPoint)
    securePositioner:SetAttribute("x", x)
    securePositioner:SetAttribute("y", y)
    securePositioner:Execute([[
        local f = self:GetFrameRef("f")
        if not f then return end
        f:ClearAllPoints()
        f:SetPoint(self:GetAttribute("p"), self:GetParent(), self:GetAttribute("rp"), self:GetAttribute("x"), self:GetAttribute("y"))
    ]])
    return true
end

local function ShifterPinned(name)
    return EllesmereUIDB and EllesmereUIDB.shifterPositions
        and EllesmereUIDB.shifterPositions[name] ~= nil
end

-- Reposition `mover` immediately beside `anchor`, on whichever side has screen
-- room. Room is compared in SCREEN-ABSOLUTE units (each frame's coords
-- normalized through ITS OWN effective scale), so a scaled or edge-pinned anchor
-- never shoves the mover off screen and back into an overlap. A protected mover
-- goes through SecureSetPoint (never a raw SetPoint -> taint); since that only
-- anchors to UIParent, the beside-anchor target is converted to a UIParent-
-- CENTER offset.
local function DockBeside(mover, anchor)
    if not mover or not anchor then return end
    local as  = anchor:GetEffectiveScale() or 1
    local ms  = mover:GetEffectiveScale() or 1
    local ues = UIParent:GetEffectiveScale() or 1
    local wAbs = (mover:GetWidth() or 0) * ms
    local leftRoom  = (anchor:GetLeft() or 0) * as
    local rightRoom = (GetScreenWidth() or 0) * ues - (anchor:GetRight() or 0) * as
    local dockLeft = leftRoom >= wAbs + DOCK_MARGIN * ms or leftRoom >= rightRoom

    if mover:IsProtected() then
        if InCombatLockdown() then return end
        local hAbs = (mover:GetHeight() or 0) * ms
        local absCenterX
        if dockLeft then
            absCenterX = leftRoom - DOCK_MARGIN * ms - wAbs / 2
        else
            absCenterX = (anchor:GetRight() or 0) * as + DOCK_MARGIN * ms + wAbs / 2
        end
        local absCenterY = (anchor:GetTop() or 0) * as - hAbs / 2
        local ucx, ucy = UIParent:GetCenter()
        if ucx and ms > 0 then
            SecureSetPoint(mover, "CENTER", "CENTER",
                (absCenterX - ucx * ues) / ms,
                (absCenterY - ucy * ues) / ms)
        end
    else
        mover:ClearAllPoints()
        if dockLeft then
            mover:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -DOCK_MARGIN, 0)
        else
            mover:SetPoint("TOPLEFT", anchor, "TOPRIGHT", DOCK_MARGIN, 0)
        end
    end
end

-- Each window's pre-dock anchor, captured the first time WE move it so it can be
-- put back once its partner is gone. Keyed in an external table (never written
-- onto the Blizzard frame -> no taint). _ignoreSP guards the SetPoint hooks
-- against our own repositioning.
local _savedPoint = {}
local _moved = {}
local _ignoreSP = false

local function CapturePoint(frame)
    if not frame or _savedPoint[frame] then return end
    local p, rel, rp, x, y = frame:GetPoint(1)
    if p then _savedPoint[frame] = { p, rel, rp, x, y } end
end

local function RestorePoint(frame)
    local p = _savedPoint[frame]
    if not p or not frame then return end
    if frame:IsProtected() then
        -- Secure restore reproduces the native anchor only when it was
        -- UIParent-relative (the usual case for a top-level panel; a nil
        -- relativeTo defaults to the parent, UIParent, inside the snippet).
        if p[2] == nil or p[2] == UIParent then
            SecureSetPoint(frame, p[1], p[3], p[4], p[5])
        end
    else
        frame:ClearAllPoints()
        frame:SetPoint(p[1], p[2], p[3], p[4], p[5])
    end
end

-- Keep the Inspect and Character windows from overlapping while both are open.
-- The INSPECT window is held still and the CHARACTER sheet is the one that docks
-- beside it. If the user has pinned the character sheet with the Shifter, that is
-- respected (it stays put) and the inspect window yields instead; if both are
-- pinned, neither moves.
local function RefreshDock()
    local insp, cf = InspectFrame, _G.CharacterFrame
    if not insp or not cf then return end
    if EllesmereUIDB and (EllesmereUIDB.themedInspectSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end

    if not (insp:IsShown() and cf:IsShown()) then
        _ignoreSP = true
        if _moved[cf]   then _moved[cf]   = nil; RestorePoint(cf);   _savedPoint[cf]   = nil end
        if _moved[insp] then _moved[insp] = nil; RestorePoint(insp); _savedPoint[insp] = nil end
        _ignoreSP = false
        return
    end

    local mover, anchor
    if not ShifterPinned("CharacterFrame") then
        mover, anchor = cf, insp
    elseif not ShifterPinned("InspectFrame") then
        mover, anchor = insp, cf
    else
        return
    end

    _ignoreSP = true
    CapturePoint(mover)
    _moved[mover] = true
    DockBeside(mover, anchor)
    _ignoreSP = false
end

-- Main function to apply themed inspect sheet
local function ApplyThemedInspectSheet()
    if EllesmereUIDB and (EllesmereUIDB.themedInspectSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then
        return
    end

    if InspectFrame then
        SkinInspectSheet()
        -- Show labels on Tab 1
        ApplyTabVisibility(not glyphUI.active and (InspectFrame.selectedTab or 1) == 1)
    end
end

-- Persistently hide NineSlice borders
local function EnsureInspectNineSliceHidden()
    if EllesmereUIDB and (EllesmereUIDB.themedInspectSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
    if not InspectFrame then return end

    local frame = InspectFrame

    -- Hide InspectFrame.NineSlice
    if frame.NineSlice then
        frame.NineSlice:Hide()
        frame.NineSlice:SetAlpha(0)
    end

    -- Hide InspectFrameInset.NineSlice (borders). The shared window shell and
    -- model backing remain visible through this native inset.
    if InspectFrameInset and InspectFrameInset.NineSlice then
        InspectFrameInset.NineSlice:Hide()
        InspectFrameInset.NineSlice:SetAlpha(0)
    end
end

-- Register with parent addon
if EllesmereUI then
    EllesmereUI.ApplyThemedInspectSheet = ApplyThemedInspectSheet
    -- GearScore option toggle: the weapon row moves with it, so re-run the layout.
    EllesmereUI._refreshInspectGearScore = function()
        if not InspectFrame or not InspectFrame:IsShown() then return end
        skinned = false
        ApplyThemedInspectSheet()
    end

    -- Register hooks when Blizzard_InspectUI loads (it's load-on-demand,
    -- so InspectFrame doesn't exist at PLAYER_LOGIN)
    local initFrame = EllesmereUI.SafeCreateFrame("Frame")
    local _inspHooked = false

    local function HookInspectFrame()
        if _inspHooked or not InspectFrame then return end
        _inspHooked = true

        InspectFrame:HookScript("OnShow", function()
            skinned = false
            ApplyThemedInspectSheet()
            RefreshDock()
            C_Timer.After(0.1, function()
                if not InspectFrame or not InspectFrame:IsShown() then return end
                if EllesmereUI._refreshInspectItemLevelVisibility then
                    EllesmereUI._refreshInspectItemLevelVisibility()
                end
                if EllesmereUI._refreshInspectUpgradeTrackVisibility then
                    EllesmereUI._refreshInspectUpgradeTrackVisibility()
                end
                if EllesmereUI._refreshInspectEnchantsVisibility then
                    EllesmereUI._refreshInspectEnchantsVisibility()
                end
            end)
        end)

        InspectFrame:HookScript("OnHide", function()
            skinned = false
            if glyphUI.active then RestoreSelectedNativeInspectPage() end
            glyphUI.active = false
            if glyphUI.panel then glyphUI.panel:Hide() end
            RefreshDock()
        end)

        -- Blizzard updates each slot button when the inspected unit changes and
        -- again as its inventory data arrives (UNIT_INVENTORY_CHANGED). 3.3.5 has
        -- no INSPECT_READY, so this is what keeps our labels in step with the
        -- currently inspected player instead of the previous one.
        if _G.InspectPaperDollItemSlotButton_Update then
            hooksecurefunc("InspectPaperDollItemSlotButton_Update", function(button)
                if not button or not InspectFrame or not InspectFrame:IsShown() then return end
                if EllesmereUIDB and (EllesmereUIDB.themedInspectSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
                local slotName = button:GetName()
                local gridPos = slotName and slotGridMap[slotName]
                local textOverlayFrame = GetFFD(InspectFrame).textOverlayFrame
                if not gridPos or not textOverlayFrame then return end
                EUI_UpdateSlotStyle(slotName, button:GetID(), textOverlayFrame, gridPos.col == 1)
                local inspectItemsFrame = GetInspectItemsFrame()
                ApplyTabVisibility(not glyphUI.active and inspectItemsFrame and inspectItemsFrame:IsShown())
                QueueInspectGearScore()
            end)
        end

        -- When the inspect window itself moves (Shifter drag, Blizzard relayout),
        -- the docked character sheet follows it, so re-pair on its SetPoint too.
        hooksecurefunc(InspectFrame, "SetPoint", function()
            if not _ignoreSP then RefreshDock() end
        end)

        -- CharacterFrame is core UI, already loaded here (unlike InspectFrame).
        -- OnShow/OnHide re-pair; the SetPoint hook catches Blizzard's own panel
        -- relayout (which otherwise blinks the sheet back to its default spot).
        if _G.CharacterFrame then
            _G.CharacterFrame:HookScript("OnShow", RefreshDock)
            _G.CharacterFrame:HookScript("OnHide", RefreshDock)
            hooksecurefunc(_G.CharacterFrame, "SetPoint", function()
                if not _ignoreSP then RefreshDock() end
            end)
        end

        local nineSliceHiddenFrame = EllesmereUI.SafeCreateFrame("Frame")
        nineSliceHiddenFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        nineSliceHiddenFrame:RegisterEvent("UNIT_INVENTORY_CHANGED")
        nineSliceHiddenFrame:SetScript("OnEvent", function(self, event, ...)
            if InspectFrame and InspectFrame:IsShown() then
                EnsureInspectNineSliceHidden()
            end
        end)

        InspectFrame:HookScript("OnShow", EnsureInspectNineSliceHidden)

        -- RefreshInspectSpecLine writes with SetText, so this cannot recurse.
        if _G.InspectLevelText then
            hooksecurefunc(_G.InspectLevelText, "SetFormattedText", RefreshInspectSpecLine)
            RefreshInspectSpecLine()
        end

        -- Some 3.3.5 clients show InspectFrame as part of loading
        -- Blizzard_InspectUI, before ADDON_LOADED listeners get their turn.
        -- Apply immediately as well as through the OnShow hook so the first
        -- inspection is never left with Blizzard's stock artwork.
        if InspectFrame:IsShown() then
            skinned = false
            ApplyThemedInspectSheet()
            EnsureInspectNineSliceHidden()
            RefreshDock()
        end
    end

    initFrame:RegisterEvent("PLAYER_LOGIN")
    initFrame:RegisterEvent("ADDON_LOADED")
    initFrame:SetScript("OnEvent", function(self, event, arg1)
        if event == "PLAYER_LOGIN" then
            HookInspectFrame()
        elseif event == "ADDON_LOADED" and arg1 == "Blizzard_InspectUI" then
            self:UnregisterEvent("ADDON_LOADED")
            HookInspectFrame()
        end
    end)

    -- Function to refresh all slot styles when inspect data changes
    local function RefreshSlotStyles()
        local inspectItemsFrame = GetInspectItemsFrame()
        if not inspectItemsFrame then return end
        if not InspectFrame then return end
        local textOverlayFrame = GetFFD(InspectFrame).textOverlayFrame
        if not textOverlayFrame then return end

        for slotName, gridPos in pairs(slotGridMap) do
            local slot = _G[slotName]
            if slot then
                -- EUI_UpdateSlotStyle rewrites or hides the existing labels.
                -- Font strings cannot be freed, so they are reused, not recreated.
                -- Clear old styling
                GetFFD(slot).border = false
                -- Re-style (right column = col 1)
                local isRightColumn = gridPos.col == 1
                EUI_UpdateSlotStyle(slotName, slot:GetID(), textOverlayFrame, isRightColumn)
            end
        end
        -- Update label visibility after all slots have been styled
        local frame = InspectFrame
        if frame then
            ApplyTabVisibility(inspectItemsFrame:IsShown())
        end
    end

    -- Also hook to INSPECT_READY to reskin when new inspection data arrives
    local inspectHook = EllesmereUI.SafeCreateFrame("Frame")
    inspectHook:RegisterEvent("INSPECT_READY")
    inspectHook:SetScript("OnEvent", function(self, event, guid)
        if not InspectFrame or not InspectFrame:IsShown() then return end
        skinned = false
        ApplyThemedInspectSheet()
        EnsureInspectNineSliceHidden()
        RefreshSlotStyles()
        local frame = InspectFrame
        if frame then
            local inspectItemsFrame = GetInspectItemsFrame()
            ApplyTabVisibility(inspectItemsFrame and inspectItemsFrame:IsShown())
            -- Apply visibility settings after styling
            if EllesmereUI._refreshInspectItemLevelVisibility then
                EllesmereUI._refreshInspectItemLevelVisibility()
            end
            if EllesmereUI._refreshInspectUpgradeTrackVisibility then
                EllesmereUI._refreshInspectUpgradeTrackVisibility()
            end
            if EllesmereUI._refreshInspectEnchantsVisibility then
                EllesmereUI._refreshInspectEnchantsVisibility()
            end
            if EllesmereUI._refreshInspectAverageItemLevelVisibility then
                EllesmereUI._refreshInspectAverageItemLevelVisibility()
            end
        end
        RefreshInspectGlyphs(true)
    end)

    -- Refresh immediately when a compatible group member shares glyph data.
    -- A roster/target refresh also retries the library request, covering the
    -- case where the inspect window opened before version discovery completed.
    if LGT then
        local glyphCallbacks = {}
        function glyphCallbacks:GlyphUpdate(_, guid)
            local unit = GetInspectGlyphUnit()
            if unit and (not guid or UnitGUID(unit) == guid) then
                RefreshInspectGlyphs(false)
            end
        end
        function glyphCallbacks:TalentUpdate(_, guid)
            local unit = GetInspectGlyphUnit()
            if unit and (not guid or UnitGUID(unit) == guid) then
                RefreshInspectGlyphs(true)
                RefreshInspectSpecLine()
            end
        end
        LGT.RegisterCallback(glyphCallbacks, "LibGroupTalents_GlyphUpdate", "GlyphUpdate")
        LGT.RegisterCallback(glyphCallbacks, "LibGroupTalents_Update", "TalentUpdate")
    end

    EllesmereUI.Spec:OnInspect(function(guid)
        local unit = InspectFrame and InspectFrame:IsShown() and InspectFrame.unit
        if unit and UnitGUID(unit) == guid then RefreshInspectSpecLine() end
    end)

    local glyphRefreshEvents = EllesmereUI.SafeCreateFrame("Frame")
    glyphRefreshEvents:RegisterEvent("PLAYER_TARGET_CHANGED")
    glyphRefreshEvents:RegisterEvent("PARTY_MEMBERS_CHANGED")
    glyphRefreshEvents:RegisterEvent("RAID_ROSTER_UPDATE")
    glyphRefreshEvents:SetScript("OnEvent", function()
        if InspectFrame and InspectFrame:IsShown() then
            RefreshInspectGlyphs(true)
        end
    end)

else
    -- EllesmereUI.Print not available here (EllesmereUI is nil)
    DEFAULT_CHAT_FRAME:AddMessage("|cffff0000Error:|r EllesmereUI not found! Themed Inspect Sheet requires EllesmereUI.")
end

-- Initialize defaults
do
    local defaultStamp = EllesmereUI.SafeCreateFrame("Frame")
    defaultStamp:RegisterEvent("ADDON_LOADED")
    defaultStamp:SetScript("OnEvent", function(self, _, addon)
        if addon ~= "EllesmereUI" then return end
        self:UnregisterAllEvents()
        if not EllesmereUIDB then EllesmereUIDB = {} end
        local defaults = {
            themedInspectSheet = true,
            inspectShowItemLevel = true,
            inspectShowUpgradeTrack = true,
            inspectShowEnchants = true,
        }
        for k, v in pairs(defaults) do
            if EllesmereUIDB[k] == nil then
                EllesmereUIDB[k] = v
            end
        end
    end)
end

-- Function to refresh item level visibility when toggle changes
function EllesmereUI._refreshInspectItemLevelVisibility()
    local inspectItemsFrame = GetInspectItemsFrame()
    if not InspectFrame or not inspectItemsFrame then return end

    local showItemLevel = (not EllesmereUIDB) or (EllesmereUIDB.inspectShowItemLevel ~= false)
    local isTab1 = inspectItemsFrame:IsShown()

    for slotName, _ in pairs(slotGridMap) do
        local slot = _G[slotName]
        if slot and GetFFD(slot).iLvlText then
            -- Only show if Tab 1 AND setting is enabled
            if isTab1 and showItemLevel then GetFFD(slot).iLvlText:Show() else GetFFD(slot).iLvlText:Hide() end
        end
    end
end

-- Function to refresh upgrade track visibility when toggle changes
function EllesmereUI._refreshInspectUpgradeTrackVisibility()
    local inspectItemsFrame = GetInspectItemsFrame()
    if not InspectFrame or not inspectItemsFrame then return end

    local showUpgradeTrack = (not EllesmereUIDB) or (EllesmereUIDB.inspectShowUpgradeTrack ~= false)
    local isTab1 = inspectItemsFrame:IsShown()

    for slotName, _ in pairs(slotGridMap) do
        local slot = _G[slotName]
        if slot and GetFFD(slot).upgradeText then
            -- Only show if Tab 1 AND setting is enabled
            if isTab1 and showUpgradeTrack then GetFFD(slot).upgradeText:Show() else GetFFD(slot).upgradeText:Hide() end
        end
    end
end

-- Function to refresh enchants visibility when toggle changes
function EllesmereUI._refreshInspectEnchantsVisibility()
    local inspectItemsFrame = GetInspectItemsFrame()
    if not InspectFrame or not inspectItemsFrame then return end

    local showEnchants = (not EllesmereUIDB) or (EllesmereUIDB.inspectShowEnchants ~= false)
    local isTab1 = inspectItemsFrame:IsShown()

    for slotName, _ in pairs(slotGridMap) do
        local slot = _G[slotName]
        if slot and GetFFD(slot).enchantText then
            -- Only show if Tab 1 AND setting is enabled
            if isTab1 and showEnchants then GetFFD(slot).enchantText:Show() else GetFFD(slot).enchantText:Hide() end
        end
    end
end
