-------------------------------------------------------------------------------
--  EllesmereUIBlizzardSkin_Professions.lua
--  Ground-up replacement for the 3.3.5 TradeSkillFrame (crafting and
--  enchanting share it on WotLK). Blizzard's frame is never reskinned: it stays
--  loaded (other addons may read its globals) but TradeSkillFrame_Show is
--  redirected so only this window opens.
--
--  Layout: header + title, skill rank bar with Link button, left recipe list
--  (search, filter menu, collapsible categories, favorites) and a right detail
--  pane (result, tools, cooldown, description, reagents, optional AH pricing,
--  create footer).
--
--  Performance: the recipe list is virtual. Only the rows that fit are created
--  and they are rebound on scroll; the entry list is two reused integer
--  arrays. Reagent cards are a fixed pool of MAX_TRADE_SKILL_REAGENTS. Bursty
--  events (BAG_UPDATE / TRADE_SKILL_UPDATE while crafting) are coalesced into
--  one rebuild per frame, and events are registered only while visible.
-------------------------------------------------------------------------------
local WSkin = _G.EllesmereUIBlizzardSkin
if not WSkin then return end
local EllesmereUI = _G.EllesmereUI

local _G = _G
local floor, max, min = math.floor, math.max, math.min
local format, tostring, select = string.format, tostring, select
local GameTooltip = GameTooltip

local TOKENS = EllesmereUI and EllesmereUI.Style and EllesmereUI.Style.Tokens
local COLORS = TOKENS and TOKENS.colors or {}
local WHITE = "Interface\\Buttons\\WHITE8X8"
local ICON_DIR = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"
local STAR_TEX = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local TEXCOORD = WSkin.TexCoords

-- Geometry
local WIN_W, WIN_H = 760, 560
local PAD = 14
local HEADER_H = 30
local RANK_TOP, RANK_H = 40, 18
local BODY_TOP = 70
local LIST_W = 310
local SEARCH_H = 22
local ROW_H = 20
local SCROLL_W = 8
local FOOTER_H = 26
local REAGENT_W, REAGENT_H = 186, 36
local MAX_REAGENTS = _G.MAX_TRADE_SKILL_REAGENTS or 8

-- Blizzard's TradeSkillTypeColor, duplicated so the window does not depend
-- on Blizzard_TradeSkillUI having loaded first.
local DIFFICULTY = {
	optimal = { 1.00, 0.50, 0.25 },
	medium  = { 1.00, 1.00, 0.00 },
	easy    = { 0.25, 0.75, 0.25 },
	trivial = { 0.50, 0.50, 0.50 },
	header  = { 1.00, 0.82, 0.00 },
}

-- Entry kinds in the flattened list
local K_HEADER, K_RECIPE, K_FAVHEADER, K_FAVRECIPE = 1, 2, 3, 4

-------------------------------------------------------------------------------
--  Saved state (account-wide; favorites keyed by profession then recipe name)
-------------------------------------------------------------------------------
local function DB()
	local db = _G.EllesmereUIBlizzardSkinDB
	if type(db) ~= "table" then db = {}; _G.EllesmereUIBlizzardSkinDB = db end
	local p = db.professions
	if type(p) ~= "table" then p = {}; db.professions = p end
	if type(p.favorites) ~= "table" then p.favorites = {} end
	return p
end

local function FavoritesFor(profession, create)
	if not profession then return nil end
	local favs = DB().favorites
	local set = favs[profession]
	if not set and create then set = {}; favs[profession] = set end
	return set
end

-------------------------------------------------------------------------------
--  Small helpers
-------------------------------------------------------------------------------
local function Accent()
	return WSkin:GetRetailAccent()
end

local function FontPath()
	return (EllesmereUI and EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin"))
		or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

local function Text(parent, size, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	fs:SetFont(FontPath(), size or 11, "")
	fs:SetShadowOffset(1, -1)
	fs:SetShadowColor(0, 0, 0, 0.75)
	fs:SetJustifyH("LEFT")
	fs:SetTextColor(1, 1, 1, 0.9)
	return fs
end

local function Solid(parent, layer, color, sub)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
	if color then t:SetTexture(color[1], color[2], color[3], color[4] or 1) end
	return t
end

local function Surface(frame, kind)
	WSkin:ApplyRetailSurface(frame, kind)
	return frame
end

local function IconWithBorder(parent, size)
	local icon = parent:CreateTexture(nil, "ARTWORK")
	icon:SetSize(size, size)
	icon:SetTexCoord(TEXCOORD[1], TEXCOORD[2], TEXCOORD[3], TEXCOORD[4])
	WSkin:ApplyRetailIcon(icon, parent)
	return icon
end

local function MakeButton(parent, label, primary, width)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width or 90, FOOTER_H)
	local fs = Text(b, 11)
	fs:SetJustifyH("CENTER")
	fs:SetPoint("CENTER")
	b:SetFontString(fs)
	b:SetText(label)
	WSkin:HandleRetailButton(b, primary)
	return b
end

local function InsertLink(link)
	if not link then return end
	if ChatEdit_InsertLink and ChatEdit_InsertLink(link) then return true end
	if ChatFrame_OpenChat then ChatFrame_OpenChat(link) end
end

local function ModifiedClick(link)
	if not link then return false end
	if IsShiftKeyDown() then
		InsertLink(link); return true
	end
	if IsControlKeyDown() and DressUpItemLink then
		DressUpItemLink(link); return true
	end
	return false
end

local function Money(copper)
	if not copper then return "" end
	local neg = copper < 0
	if neg then copper = -copper end
	local s = GetCoinTextureString and GetCoinTextureString(copper, 10)
		or format("%dg %ds %dc", floor(copper / 10000), floor(copper / 100) % 100, copper % 100)
	return neg and ("-" .. s) or s
end

-- GetTradeSkillTools returns name1, has1, name2, has2, ...
local toolsBuf = {}
local function ToolsString(...)
	local n = 0
	for i = 1, select("#", ...), 2 do
		local name, has = select(i, ...)
		if name then
			n = n + 1
			toolsBuf[n] = (has and has ~= 0) and name or ("|cffff2020" .. name .. "|r")
		end
	end
	for i = n + 1, #toolsBuf do toolsBuf[i] = nil end
	if n == 0 then return nil end
	return table.concat(toolsBuf, ", ", 1, n)
end

-------------------------------------------------------------------------------
--  State
-------------------------------------------------------------------------------
local Frame               -- main window (built lazily on first open)
local rows = {}           -- pooled list rows (visible count only)
local reagents = {}       -- pooled reagent cards
local entryIndex, entryKind = {}, {}
local numEntries = 0
local scrollOffset = 0
local visibleRows = 0
local selectedIndex, selectedName
local currentProfession
local favCollapsed = false
local hideTrivial = false
local dirty = false
local Rebuild, Render, UpdateDetail, MarkDirty

local driver = CreateFrame("Frame")

-------------------------------------------------------------------------------
--  List data
-------------------------------------------------------------------------------
local function Push(kind, index)
	numEntries = numEntries + 1
	entryKind[numEntries] = kind
	entryIndex[numEntries] = index
end

-- favorites are gathered into a reused scratch array so the list is built in
-- one API pass
local favScratch = {}

Rebuild = function()
	numEntries = 0
	local total = GetNumTradeSkills() or 0
	local favs = FavoritesFor(currentProfession)
	local nFav = 0
	local firstRecipe, foundSelected

	-- Favorites pass first so the block can lead the list.
	for i = 1, total do
		local name, kind = GetTradeSkillInfo(i)
		if kind ~= "header" and name then
			if favs and favs[name] and not (hideTrivial and kind == "trivial") then
				nFav = nFav + 1
				favScratch[nFav] = i
			end
		end
	end
	if nFav > 0 then
		Push(K_FAVHEADER, 0)
		if not favCollapsed then
			for f = 1, nFav do Push(K_FAVRECIPE, favScratch[f]) end
		end
	end

	local headerSlot, headerChildren, headerExpanded = nil, 0, false
	for i = 1, total do
		local name, kind, _, expanded = GetTradeSkillInfo(i)
		if kind == "header" then
			-- Drop an expanded category whose recipes were all filtered away.
			if headerSlot and headerExpanded and headerChildren == 0 and hideTrivial then
				numEntries = headerSlot - 1
			end
			Push(K_HEADER, i)
			headerSlot, headerChildren, headerExpanded = numEntries, 0, expanded and true or false
		elseif name and not (hideTrivial and kind == "trivial") then
			Push(K_RECIPE, i)
			headerChildren = headerChildren + 1
			firstRecipe = firstRecipe or i
			if name == selectedName then foundSelected = i end
		end
	end
	if headerSlot and headerExpanded and headerChildren == 0 and hideTrivial then
		numEntries = headerSlot - 1
	end
	for i = numEntries + 1, #entryKind do entryKind[i] = nil; entryIndex[i] = nil end

	-- Selection follows the recipe name, since indices shift on collapse/filter.
	local newSel = foundSelected or firstRecipe
	if newSel ~= selectedIndex then
		selectedIndex = newSel
		if newSel then
			selectedName = GetTradeSkillInfo(newSel)
			SelectTradeSkill(newSel)
		end
	end

	local maxOffset = max(0, numEntries - visibleRows)
	if scrollOffset > maxOffset then scrollOffset = maxOffset end
	if Frame then
		Frame.scroll:SetMinMaxValues(0, maxOffset)
		Frame.scroll:SetValue(scrollOffset)
		if maxOffset > 0 then Frame.scroll:Show() else Frame.scroll:Hide() end
	end
end

local function EnsureSelectedVisible()
	if not selectedIndex then return end
	for e = 1, numEntries do
		if entryIndex[e] == selectedIndex and entryKind[e] == K_RECIPE then
			if e <= scrollOffset then
				scrollOffset = e - 1
			elseif e > scrollOffset + visibleRows then
				scrollOffset = e - visibleRows
			end
			break
		end
	end
	Frame.scroll:SetValue(scrollOffset)
end

-------------------------------------------------------------------------------
--  List rendering (binds pooled rows to entries)
-------------------------------------------------------------------------------
local function RenderRow(row, e)
	local kind, index = entryKind[e], entryIndex[e]
	row.entry = e
	local ar, ag, ab = Accent()
	if kind == K_HEADER or kind == K_FAVHEADER then
		local name, expanded
		if kind == K_FAVHEADER then
			name, expanded = (FAVORITES or "Favorites"), not favCollapsed
		else
			local _, _, _, isExpanded = GetTradeSkillInfo(index)
			name, expanded = (GetTradeSkillInfo(index)), isExpanded
		end
		row.bg:SetTexture(ar * 0.16, ag * 0.16, ab * 0.16, 0.85)
		row.edge:Hide()
		row.icon:Hide(); row.iconBorder:Hide()
		row.count:Hide()
		row.glyph:SetText(expanded and "-" or "+")
		row.glyph:SetTextColor(ar, ag, ab, 1)
		row.glyph:Show()
		row.name:ClearAllPoints()
		row.name:SetPoint("LEFT", row, "LEFT", 8, 0)
		row.name:SetPoint("RIGHT", row.glyph, "LEFT", -4, 0)
		row.name:SetText(name)
		row.name:SetTextColor(ar, ag, ab, 1)
	else
		local name, diff, num = GetTradeSkillInfo(index)
		local c = DIFFICULTY[diff] or DIFFICULTY.trivial
		local selected = index == selectedIndex
		if selected then
			row.bg:SetTexture(ar * 0.22, ag * 0.22, ab * 0.22, 0.95)
			row.edge:SetTexture(ar, ag, ab, 1)
			row.edge:Show()
		else
			local base = (e % 2 == 0) and COLORS.rowAlt or COLORS.row
			row.bg:SetTexture(base[1], base[2], base[3], base[4])
			row.edge:Hide()
		end
		row.glyph:Hide()
		row.count:SetText((num and num > 0) and num or "")
		row.count:Show()
		row.icon:SetTexture(GetTradeSkillIcon(index))
		row.icon:Show(); row.iconBorder:Show()
		row.name:ClearAllPoints()
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.name:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		row.name:SetText(name)
		row.name:SetTextColor(c[1], c[2], c[3], 1)
	end
	row:Show()
end

Render = function()
	if not Frame then return end
	for r = 1, visibleRows do
		local row = rows[r]
		local e = scrollOffset + r
		if e <= numEntries then RenderRow(row, e) else row.entry = nil; row:Hide() end
	end
end

-------------------------------------------------------------------------------
--  Detail pane
-------------------------------------------------------------------------------
local function SetCount(n)
	n = floor(tonumber(n) or 1)
	if n < 1 then n = 1 elseif n > 999 then n = 999 end
	Frame.countBox:SetText(n)
	return n
end

local function GetCount()
	return SetCount(Frame.countBox:GetText())
end

local function Price(link)
	if not link or type(_G.GetAuctionBuyout) ~= "function" then return nil end
	local ok, v = pcall(_G.GetAuctionBuyout, link)
	return ok and tonumber(v) or nil
end

UpdateDetail = function()
	if not Frame then return end
	local d = Frame.detail
	local index = selectedIndex
	local linked, linkedName = false, nil
	if IsTradeSkillLinked then linked, linkedName = IsTradeSkillLinked() end
	linked = linked and true or false

	if not index then
		d.content:Hide()
		d.empty:Show()
		Frame.create:Disable(); Frame.createAll:Disable()
		return
	end
	d.empty:Hide()
	d.content:Show()

	local name, diff, numAvailable, _, altVerb = GetTradeSkillInfo(index)
	local c = DIFFICULTY[diff] or DIFFICULTY.trivial
	d.icon:SetTexture(GetTradeSkillIcon(index))
	local minMade, maxMade = GetTradeSkillNumMade(index)
	minMade, maxMade = minMade or 1, maxMade or 1
	if maxMade > 1 then
		d.made:SetText(minMade == maxMade and minMade or (minMade .. "-" .. maxMade))
		d.made:Show()
	else
		d.made:Hide()
	end
	d.name:SetText(name)
	d.name:SetTextColor(c[1], c[2], c[3], 1)

	local favs = FavoritesFor(currentProfession)
	if favs and favs[name] then
		d.star.tex:SetDesaturated(false); d.star.tex:SetAlpha(1)
	else
		d.star.tex:SetDesaturated(true); d.star.tex:SetAlpha(0.35)
	end

	local tools = ToolsString(GetTradeSkillTools(index))
	local ar, ag, ab = Accent()
	local accentHex = format("|cff%02x%02x%02x", ar * 255, ag * 255, ab * 255)
	d.tools:SetText(tools and (accentHex .. (REQUIRES_LABEL or "Requires:") .. "|r " .. tools) or "")

	local cd = GetTradeSkillCooldown(index)
	if cd and cd > 0 then
		d.cooldown:SetText((COOLDOWN_REMAINING or "Cooldown remaining:") .. " " .. SecondsToTime(cd))
		d.cooldown:Show()
	else
		d.cooldown:SetText("")
		d.cooldown:Hide()
	end
	d.desc:SetText(GetTradeSkillDescription(index) or "")

	-- Reagents (pooled cards, two columns)
	local nReagents = GetTradeSkillNumReagents(index) or 0
	local cost, costKnown = 0, type(_G.GetAuctionBuyout) == "function"
	for r = 1, MAX_REAGENTS do
		local card = reagents[r]
		if r <= nReagents then
			local rName, rTex, need, have = GetTradeSkillReagentInfo(index, r)
			card.icon:SetTexture(rTex)
			card.name:SetText(rName or "")
			card.count:SetText((have or 0) .. " / " .. (need or 0))
			if (have or 0) < (need or 0) then
				card.count:SetTextColor(1, 0.25, 0.25, 1)
				card.name:SetTextColor(1, 1, 1, 0.5)
				card.icon:SetVertexColor(0.5, 0.5, 0.5)
			else
				card.count:SetTextColor(1, 1, 1, 0.75)
				card.name:SetTextColor(1, 1, 1, 0.92)
				card.icon:SetVertexColor(1, 1, 1)
			end
			card.reagent = r
			card:Show()
			if costKnown then
				local p = Price(GetTradeSkillReagentItemLink(index, r))
				if p then cost = cost + p * (need or 0) else costKnown = false end
			end
		else
			card.reagent = nil
			card:Hide()
		end
	end

	-- Optional AH pricing, only when an auction addon provides GetAuctionBuyout.
	if costKnown and nReagents > 0 then
		local value = Price(GetTradeSkillItemLink(index))
		local lines = (COSTS_LABEL or "Cost:") .. " " .. Money(cost)
		if value then
			local made = (minMade + maxMade) / 2
			local profit = floor(value * made * 0.95 - cost)
			lines = lines .. "\n" .. (SELL_PRICE or "Value") .. ": " .. Money(floor(value * made))
				.. "\nProfit: " .. (profit < 0 and "|cffff4040" or "|cff40ff40") .. Money(profit) .. "|r"
		end
		d.price:SetText(lines)
		d.price:Show()
	else
		d.price:Hide()
	end

	-- Footer
	local verb = altVerb or CREATE or "Create"
	Frame.create:SetText(verb)
	Frame.createAll:SetText(format("%s [%d]", CREATE_ALL or "Create All", numAvailable or 0))
	local craftable = not linked and (numAvailable or 0) > 0 and not (cd and cd > 0)
	if craftable then Frame.create:Enable() else Frame.create:Disable() end
	-- Enchants are applied one at a time, matching Blizzard (no Create All).
	if altVerb or linked then
		Frame.createAll:Hide()
	else
		Frame.createAll:Show()
		if craftable then Frame.createAll:Enable() else Frame.createAll:Disable() end
	end
	if linked or altVerb then
		Frame.countBox:Hide(); Frame.dec:Hide(); Frame.inc:Hide()
	else
		Frame.countBox:Show(); Frame.dec:Show(); Frame.inc:Show()
	end
	if linked then Frame.create:Hide() else Frame.create:Show() end
end

local function UpdateHeader()
	local name, rank, maxRank, modifier = GetTradeSkillLine()
	currentProfession = name
	local linked, linkedName = false, nil
	if IsTradeSkillLinked then linked, linkedName = IsTradeSkillLinked() end
	if linked and linkedName then
		Frame.title:SetText(format("%s - %s", linkedName, name or ""))
		Frame.link:Hide()
	else
		Frame.title:SetText(name or "")
		Frame.link:Show()
	end
	rank, maxRank = rank or 0, maxRank or 1
	Frame.rank:SetMinMaxValues(0, max(1, maxRank))
	Frame.rank:SetValue(rank)
	local ar, ag, ab = Accent()
	Frame.rank:SetStatusBarColor(ar, ag, ab, 0.85)
	if modifier and modifier > 0 then
		Frame.rankText:SetText(format("%s %d |cff20ff20(+%d)|r / %d", name or "", rank, modifier, maxRank))
	else
		Frame.rankText:SetText(format("%s %d / %d", name or "", rank, maxRank))
	end
end

local function Refresh()
	dirty = false
	driver:SetScript("OnUpdate", nil)
	if not Frame or not Frame:IsShown() then return end
	UpdateHeader()
	Rebuild()
	Render()
	UpdateDetail()
end

local function FlushOnUpdate() Refresh() end
MarkDirty = function()
	if dirty then return end
	dirty = true
	driver:SetScript("OnUpdate", FlushOnUpdate)
end

local function Select(index)
	if not index then return end
	selectedIndex = index
	selectedName = GetTradeSkillInfo(index)
	SelectTradeSkill(index)
	SetCount(1)
	Render()
	UpdateDetail()
end

-------------------------------------------------------------------------------
--  Filter menu (UIDropDownMenu; the EUI menu reskin styles it)
-------------------------------------------------------------------------------
local menuFrame
local function ToggleFilterMenu(anchor)
	if not menuFrame then
		menuFrame = CreateFrame("Frame", "EllesmereUITradeSkillFilterMenu", UIParent, "UIDropDownMenuTemplate")
	end
	local menu = {}
	menu[#menu + 1] = {
		text = CRAFT_IS_MAKEABLE or "Have Materials",
		checked = Frame.makeable,
		keepShownOnClick = true,
		func = function()
			Frame.makeable = not Frame.makeable
			TradeSkillOnlyShowMakeable(Frame.makeable)
			MarkDirty()
		end,
	}
	menu[#menu + 1] = {
		text = "Hide Gray Recipes",
		checked = hideTrivial,
		keepShownOnClick = true,
		func = function() hideTrivial = not hideTrivial; DB().hideTrivial = hideTrivial; MarkDirty() end,
	}
	local subs = { GetTradeSkillSubClasses() }
	if #subs > 0 then
		local list = {
			{ text = ALL_SUBCLASSES or "All Subclasses", checked = GetTradeSkillSubClassFilter(0) and true or false,
			  func = function() SetTradeSkillSubClassFilter(0, 1, 1); MarkDirty() end },
		}
		for i, sub in ipairs(subs) do
			list[#list + 1] = {
				text = sub,
				checked = (not GetTradeSkillSubClassFilter(0)) and GetTradeSkillSubClassFilter(i) and true or false,
				func = function() SetTradeSkillSubClassFilter(i, 1, 1); MarkDirty() end,
			}
		end
		menu[#menu + 1] = { text = SUBCLASS or "Category", hasArrow = true, notCheckable = true, menuList = list }
	end
	local slots = { GetTradeSkillInvSlots() }
	if #slots > 0 then
		local list = {
			{ text = ALL_INVENTORY_SLOTS or "All Slots", checked = GetTradeSkillInvSlotFilter(0) and true or false,
			  func = function() SetTradeSkillInvSlotFilter(0, 1, 1); MarkDirty() end },
		}
		for i, slot in ipairs(slots) do
			list[#list + 1] = {
				text = slot,
				checked = (not GetTradeSkillInvSlotFilter(0)) and GetTradeSkillInvSlotFilter(i) and true or false,
				func = function() SetTradeSkillInvSlotFilter(i, 1, 1); MarkDirty() end,
			}
		end
		menu[#menu + 1] = { text = SLOT_ABBR or "Slot", hasArrow = true, notCheckable = true, menuList = list }
	end
	menu[#menu + 1] = { text = EXPAND_ALL or "Expand All", notCheckable = true,
		func = function() ExpandTradeSkillSubClass(0); favCollapsed = false; MarkDirty() end }
	menu[#menu + 1] = { text = COLLAPSE_ALL or "Collapse All", notCheckable = true,
		func = function() CollapseTradeSkillSubClass(0); MarkDirty() end }
	menu[#menu + 1] = { text = RESET or "Reset", notCheckable = true,
		func = function()
			Frame.makeable = false
			TradeSkillOnlyShowMakeable(false)
			SetTradeSkillSubClassFilter(0, 1, 1)
			SetTradeSkillInvSlotFilter(0, 1, 1)
			hideTrivial = false; DB().hideTrivial = false
			Frame.search:SetText("")
			MarkDirty()
		end }
	EasyMenu(menu, menuFrame, anchor, 0, 0, "MENU")
end

-------------------------------------------------------------------------------
--  Construction
-------------------------------------------------------------------------------
local function RowOnClick(self, button)
	local e = self.entry
	if not e then return end
	local kind, index = entryKind[e], entryIndex[e]
	if kind == K_FAVHEADER then
		favCollapsed = not favCollapsed
		MarkDirty()
	elseif kind == K_HEADER then
		local _, _, _, expanded = GetTradeSkillInfo(index)
		if IsShiftKeyDown() then index = 0 end
		if expanded then CollapseTradeSkillSubClass(index) else ExpandTradeSkillSubClass(index) end
		MarkDirty()
	else
		if IsShiftKeyDown() then
			InsertLink(GetTradeSkillRecipeLink(index))
			return
		end
		Select(index)
	end
end

local function RowOnEnter(self)
	local e = self.entry
	if not e then return end
	local kind = entryKind[e]
	if kind == K_RECIPE or kind == K_FAVRECIPE then
		self.hover:Show()
		GameTooltip:SetOwner(Frame, "ANCHOR_NONE")
		GameTooltip:SetPoint("TOPLEFT", Frame, "TOPRIGHT", 4, 0)
		GameTooltip:SetTradeSkillItem(entryIndex[e])
		GameTooltip:Show()
	else
		self.hover:Show()
	end
end

local function RowOnLeave(self)
	self.hover:Hide()
	GameTooltip:Hide()
end

local function CreateRow(parent, i)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_H - 1)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(i - 1) * ROW_H)
	row:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
	row:RegisterForClicks("LeftButtonUp")
	row.bg = Solid(row, "BACKGROUND")
	row.bg:SetAllPoints()
	row.hover = Solid(row, "BORDER", { 1, 1, 1, 0.06 })
	row.hover:SetAllPoints()
	row.hover:Hide()
	row.edge = Solid(row, "ARTWORK")
	row.edge:SetWidth(2)
	row.edge:SetPoint("TOPLEFT"); row.edge:SetPoint("BOTTOMLEFT")
	row.count = Text(row, 10)
	row.count:SetJustifyH("RIGHT")
	row.count:SetWidth(22)
	row.count:SetPoint("LEFT", row, "LEFT", 2, 0)
	row.count:SetTextColor(1, 1, 1, 0.85)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(ROW_H - 5, ROW_H - 5)
	row.icon:SetPoint("LEFT", row.count, "RIGHT", 5, 0)
	row.icon:SetTexCoord(TEXCOORD[1], TEXCOORD[2], TEXCOORD[3], TEXCOORD[4])
	row.iconBorder = WSkin:ApplyRetailIcon(row.icon, row)
	row.glyph = Text(row, 14)
	row.glyph:SetJustifyH("CENTER")
	row.glyph:SetWidth(16)
	row.glyph:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	row.name = Text(row, 11)
	row.name:SetHeight(ROW_H)
	row:SetScript("OnClick", RowOnClick)
	row:SetScript("OnEnter", RowOnEnter)
	row:SetScript("OnLeave", RowOnLeave)
	return row
end

local function ReagentOnEnter(self)
	if not self.reagent or not selectedIndex then return end
	GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
	GameTooltip:SetTradeSkillItem(selectedIndex, self.reagent)
	GameTooltip:Show()
end

local function ReagentOnClick(self)
	if not self.reagent or not selectedIndex then return end
	ModifiedClick(GetTradeSkillReagentItemLink(selectedIndex, self.reagent))
end

local function CreateReagent(parent, r)
	local card = CreateFrame("Button", nil, parent)
	card:SetSize(REAGENT_W, REAGENT_H)
	local col, line = (r - 1) % 2, floor((r - 1) / 2)
	card:SetPoint("TOPLEFT", parent, "TOPLEFT", col * (REAGENT_W + 8), -line * (REAGENT_H + 6))
	Surface(card, "input")
	card.icon = IconWithBorder(card, REAGENT_H - 8)
	card.icon:SetPoint("LEFT", card, "LEFT", 4, 0)
	card.name = Text(card, 11)
	card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 7, -1)
	card.name:SetPoint("RIGHT", card, "RIGHT", -4, 0)
	card.name:SetHeight(14)
	card.count = Text(card, 10)
	card.count:SetPoint("BOTTOMLEFT", card.icon, "BOTTOMRIGHT", 7, 1)
	card:SetScript("OnEnter", ReagentOnEnter)
	card:SetScript("OnLeave", function() GameTooltip:Hide() end)
	card:SetScript("OnClick", ReagentOnClick)
	return card
end

local function SavePosition(f)
	local point, _, relPoint, x, y = f:GetPoint(1)
	DB().point = { point, relPoint, x, y }
end

local function RestorePosition(f)
	f:ClearAllPoints()
	local p = DB().point
	if p and p[1] then
		f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 24, -110)
	end
end

local function Build()
	local f = CreateFrame("Frame", "EllesmereUITradeSkillFrame", UIParent)
	Frame = f
	f:SetSize(WIN_W, WIN_H)
	f:SetFrameStrata("MEDIUM")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:Hide()
	RestorePosition(f)
	tinsert(UISpecialFrames, "EllesmereUITradeSkillFrame")

	local close = CreateFrame("Button", nil, f)
	close:SetScript("OnClick", function() f:Hide() end)
	f.title = Text(f, 16)
	WSkin:CreateRetailWindowShell(f, nil, f.title, close, { content = false })

	-- Drag by the header band
	local drag = CreateFrame("Frame", nil, f)
	drag:SetPoint("TOPLEFT"); drag:SetPoint("TOPRIGHT", -32, 0)
	drag:SetHeight(HEADER_H)
	drag:EnableMouse(true)
	drag:RegisterForDrag("LeftButton")
	drag:SetScript("OnDragStart", function() f:StartMoving() end)
	drag:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePosition(f) end)

	-- Rank bar + Link
	f.link = MakeButton(f, "Link", false, 60)
	f.link:SetHeight(RANK_H + 4)
	f.link:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(RANK_TOP - 2))
	f.link:SetScript("OnClick", function() InsertLink(GetTradeSkillListLink and GetTradeSkillListLink()) end)

	local rankBack = Surface(CreateFrame("Frame", nil, f), "input")
	rankBack:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -RANK_TOP)
	rankBack:SetPoint("RIGHT", f.link, "LEFT", -8, 0)
	rankBack:SetHeight(RANK_H)
	f.rank = CreateFrame("StatusBar", nil, rankBack)
	f.rank:SetPoint("TOPLEFT", 1, -1); f.rank:SetPoint("BOTTOMRIGHT", -1, 1)
	f.rank:SetStatusBarTexture(WHITE)
	f.rankText = Text(f.rank, 11)
	f.rankText:SetPoint("CENTER")
	f.rankText:SetJustifyH("CENTER")

	-- Left pane: search + filter + list
	local left = CreateFrame("Frame", nil, f)
	left:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -BODY_TOP)
	left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, PAD)
	left:SetWidth(LIST_W)

	f.filter = MakeButton(left, FILTER or "Filter", false, 74)
	f.filter:SetHeight(SEARCH_H)
	f.filter:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, 0)
	local arrow = f.filter:CreateTexture(nil, "OVERLAY")
	arrow:SetTexture(ICON_DIR .. "eui-arrow-down3.tga")
	arrow:SetSize(9, 9)
	arrow:SetPoint("RIGHT", -7, 0)
	arrow:SetVertexColor(1, 1, 1, 0.7)
	f.filter:GetFontString():ClearAllPoints()
	f.filter:GetFontString():SetPoint("CENTER", -6, 0)
	f.filter:SetScript("OnClick", function(self) ToggleFilterMenu(self) end)

	local search = CreateFrame("EditBox", nil, left)
	f.search = search
	search:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
	search:SetPoint("RIGHT", f.filter, "LEFT", -6, 0)
	search:SetHeight(SEARCH_H)
	search:SetAutoFocus(false)
	search:SetFont(FontPath(), 11, "")
	search:SetTextInsets(8, 8, 0, 0)
	search:SetTextColor(1, 1, 1, 0.95)
	Surface(search, "input")
	local hint = Text(search, 11)
	hint:SetPoint("LEFT", 8, 0)
	hint:SetText(SEARCH or "Search")
	hint:SetTextColor(1, 1, 1, 0.35)
	search:SetScript("OnEscapePressed", search.ClearFocus)
	search:SetScript("OnEnterPressed", search.ClearFocus)
	search:SetScript("OnEditFocusGained", function() hint:Hide() end)
	search:SetScript("OnEditFocusLost", function(self) if self:GetText() == "" then hint:Show() end end)
	search:SetScript("OnTextChanged", function(self)
		local text = self:GetText()
		if text ~= "" then hint:Hide() elseif not self:HasFocus() then hint:Show() end
		SetTradeSkillItemNameFilter(text)
		scrollOffset = 0
		MarkDirty()
	end)

	local list = CreateFrame("Frame", nil, left)
	f.list = list
	list:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -(SEARCH_H + 6))
	list:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -(SCROLL_W + 4), 0)
	list:EnableMouseWheel(true)

	local listHeight = WIN_H - BODY_TOP - PAD - SEARCH_H - 6
	visibleRows = floor(listHeight / ROW_H)
	for i = 1, visibleRows do rows[i] = CreateRow(list, i) end

	local scroll = CreateFrame("Slider", nil, left)
	f.scroll = scroll
	scroll:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, -(SEARCH_H + 6))
	scroll:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)
	scroll:SetWidth(SCROLL_W)
	scroll:SetOrientation("VERTICAL")
	scroll:SetValueStep(1)
	scroll:SetMinMaxValues(0, 0)
	local track = Solid(scroll, "BACKGROUND", COLORS.track or { 1, 1, 1, 0.04 })
	track:SetWidth(2)
	track:SetPoint("TOP"); track:SetPoint("BOTTOM")
	local thumb = Solid(scroll, "OVERLAY", COLORS.thumb or { 1, 1, 1, 0.42 })
	thumb:SetSize(4, 36)
	scroll:SetThumbTexture(thumb)
	scroll:SetScript("OnValueChanged", function(_, value)
		local v = floor(value + 0.5)
		if v ~= scrollOffset then scrollOffset = v; Render() end
	end)
	list:SetScript("OnMouseWheel", function(_, delta)
		local _, hi = scroll:GetMinMaxValues()
		scroll:SetValue(min(hi, max(0, scrollOffset - delta * 3)))
	end)

	-- Right pane: detail card
	local right = Surface(CreateFrame("Frame", nil, f), "card")
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
	right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
	local d = {}
	f.detail = d
	d.empty = Text(right, 12)
	d.empty:SetPoint("CENTER")
	d.empty:SetText("No recipe selected")
	d.empty:SetTextColor(1, 1, 1, 0.4)

	local content = CreateFrame("Frame", nil, right)
	d.content = content
	content:SetPoint("TOPLEFT", 14, -14)
	content:SetPoint("BOTTOMRIGHT", -14, FOOTER_H + 20)

	local result = CreateFrame("Button", nil, content)
	result:SetSize(44, 44)
	result:SetPoint("TOPLEFT")
	d.icon = IconWithBorder(result, 44)
	d.icon:SetAllPoints()
	d.made = Text(result, 12)
	d.made:SetPoint("BOTTOMRIGHT", -2, 2)
	d.made:SetJustifyH("RIGHT")
	result:SetScript("OnEnter", function(self)
		if not selectedIndex then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetTradeSkillItem(selectedIndex)
		GameTooltip:Show()
	end)
	result:SetScript("OnLeave", function() GameTooltip:Hide() end)
	result:SetScript("OnClick", function()
		if selectedIndex then ModifiedClick(GetTradeSkillItemLink(selectedIndex)) end
	end)

	local star = CreateFrame("Button", nil, content)
	d.star = star
	star:SetSize(18, 18)
	star:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, 0)
	star.tex = star:CreateTexture(nil, "ARTWORK")
	star.tex:SetAllPoints()
	star.tex:SetTexture(STAR_TEX)
	star:SetScript("OnClick", function()
		if not selectedIndex or not currentProfession then return end
		local name = GetTradeSkillInfo(selectedIndex)
		local set = FavoritesFor(currentProfession, true)
		set[name] = (not set[name]) and true or nil
		MarkDirty()
	end)
	star:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Toggle favorite")
		GameTooltip:Show()
	end)
	star:SetScript("OnLeave", function() GameTooltip:Hide() end)

	d.name = Text(content, 15)
	d.name:SetPoint("TOPLEFT", result, "TOPRIGHT", 10, -2)
	d.name:SetPoint("RIGHT", star, "LEFT", -6, 0)
	d.name:SetHeight(18)
	d.tools = Text(content, 11)
	d.tools:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -4)
	d.tools:SetPoint("RIGHT", content, "RIGHT", 0, 0)
	d.cooldown = Text(content, 11)
	d.cooldown:SetPoint("TOPLEFT", result, "BOTTOMLEFT", 0, -10)
	d.cooldown:SetTextColor(1, 0.3, 0.3, 1)

	d.desc = Text(content, 11)
	d.desc:SetPoint("TOPLEFT", d.cooldown, "BOTTOMLEFT", 0, -4)
	d.desc:SetPoint("RIGHT", content, "RIGHT", 0, 0)
	d.desc:SetJustifyV("TOP")
	d.desc:SetTextColor(1, 1, 1, 0.78)

	local label = Text(content, 12)
	label:SetPoint("TOPLEFT", d.desc, "BOTTOMLEFT", 0, -16)
	label:SetText(SPELL_REAGENTS or "Reagents:")
	WSkin:ApplyRetailAccent(label)

	local grid = CreateFrame("Frame", nil, content)
	grid:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -6)
	grid:SetSize(REAGENT_W * 2 + 8, (REAGENT_H + 6) * (MAX_REAGENTS / 2))
	for r = 1, MAX_REAGENTS do reagents[r] = CreateReagent(grid, r) end

	d.price = Text(content, 11)
	d.price:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 0, 0)
	d.price:SetJustifyV("BOTTOM")

	-- Footer: Create All | - [n] + | Create
	f.create = MakeButton(right, CREATE or "Create", true, 110)
	f.create:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -10, 10)
	f.create:SetScript("OnClick", function()
		if not selectedIndex then return end
		DoTradeSkill(selectedIndex, GetCount())
		Frame.countBox:ClearFocus()
	end)

	f.inc = MakeButton(right, "+", false, FOOTER_H)
	f.inc:SetPoint("RIGHT", f.create, "LEFT", -10, 0)
	f.inc:SetScript("OnClick", function() SetCount(GetCount() + 1) end)

	local box = CreateFrame("EditBox", nil, right)
	f.countBox = box
	box:SetSize(42, FOOTER_H)
	box:SetPoint("RIGHT", f.inc, "LEFT", -4, 0)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetMaxLetters(3)
	box:SetJustifyH("CENTER")
	box:SetFont(FontPath(), 12, "")
	box:SetTextColor(1, 1, 1, 1)
	Surface(box, "input")
	box:SetText("1")
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnEnterPressed", box.ClearFocus)
	box:SetScript("OnEditFocusLost", function() GetCount() end)

	f.dec = MakeButton(right, "-", false, FOOTER_H)
	f.dec:SetPoint("RIGHT", box, "LEFT", -4, 0)
	f.dec:SetScript("OnClick", function() SetCount(GetCount() - 1) end)

	f.createAll = MakeButton(right, CREATE_ALL or "Create All", false, 120)
	f.createAll:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 10, 10)
	f.createAll:SetScript("OnClick", function()
		if not selectedIndex then return end
		local _, _, numAvailable = GetTradeSkillInfo(selectedIndex)
		if (numAvailable or 0) < 1 then return end
		SetCount(numAvailable)
		DoTradeSkill(selectedIndex, numAvailable)
	end)

	-- Lifecycle
	f:SetScript("OnShow", function(self)
		self:RegisterEvent("TRADE_SKILL_UPDATE")
		self:RegisterEvent("TRADE_SKILL_FILTER_UPDATE")
		self:RegisterEvent("UPDATE_TRADESKILL_RECAST")
		self:RegisterEvent("BAG_UPDATE")
		self:RegisterEvent("SKILL_LINES_CHANGED")
		PlaySound("igCharacterInfoOpen")
	end)
	f:SetScript("OnHide", function(self)
		self:UnregisterAllEvents()
		dirty = false
		driver:SetScript("OnUpdate", nil)
		GameTooltip:Hide()
		CloseDropDownMenus()
		PlaySound("igCharacterInfoClose")
		CloseTradeSkill()
	end)
	f:SetScript("OnEvent", function(_, event)
		if event == "UPDATE_TRADESKILL_RECAST" then
			SetCount(GetTradeskillRepeatCount())
		else
			MarkDirty()
		end
	end)

	hideTrivial = DB().hideTrivial and true or false
end

-------------------------------------------------------------------------------
--  Open / close
-------------------------------------------------------------------------------
local function Open()
	if not Frame then Build() end
	local name = GetTradeSkillLine()
	if name ~= currentProfession then
		-- New profession: reset the session filters and position.
		currentProfession = name
		selectedIndex, selectedName = nil, nil
		scrollOffset = 0
		Frame.search:SetText("")
		Frame.makeable = false
		TradeSkillOnlyShowMakeable(false)
		SetTradeSkillSubClassFilter(0, 1, 1)
		SetTradeSkillInvSlotFilter(0, 1, 1)
	end
	SetCount(1)
	Frame:Show()
	Refresh()
	EnsureSelectedVisible()
	Render()
end

local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event)
	if event == "TRADE_SKILL_SHOW" then
		Open()
	elseif event == "TRADE_SKILL_CLOSE" then
		if Frame and Frame:IsShown() then Frame:Hide() end
	end
end)

local function Install()
	if not WSkin:IsSkinEnabled("professions") then return end
	eventFrame:RegisterEvent("TRADE_SKILL_SHOW")
	eventFrame:RegisterEvent("TRADE_SKILL_CLOSE")
end

-- UIParent loads Blizzard_TradeSkillUI on TRADE_SKILL_SHOW and then calls
-- TradeSkillFrame_Show(). ADDON_LOADED runs inside that load, so swapping the
-- global here keeps Blizzard's frame from ever opening.
local function SuppressBlizzard()
	if not WSkin:IsSkinEnabled("professions") then return end
	_G.TradeSkillFrame_Show = Open
end

WSkin:AddCallback("Skin_Professions", Install, "professions")
WSkin:AddCallbackForAddon("Blizzard_TradeSkillUI", "Skin_ProfessionsSuppress", SuppressBlizzard, "professions")
