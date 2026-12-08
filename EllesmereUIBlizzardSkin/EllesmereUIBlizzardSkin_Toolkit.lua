local WSkin = {}
_G.EllesmereUIBlizzardSkin = WSkin
WSkin.TexCoords = { 0.08, 0.92, 0.08, 0.92 }

local _G = _G
local unpack, type, select, getmetatable = unpack, type, select, getmetatable
local floor, format = math.floor, string.format
local CreateFrame = CreateFrame

-- Texture references
local blankTex = "Interface\\Buttons\\WHITE8X8"
local closeTex = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.tga"

local function Scale(x, relativeTo)
	if type(x) ~= "number" then return x end
	local pixel = EllesmereUI and EllesmereUI.PP
	if pixel and pixel.SnapForES and relativeTo and relativeTo.GetEffectiveScale then
		local ok, effectiveScale = pcall(relativeTo.GetEffectiveScale, relativeTo)
		if ok and effectiveScale and effectiveScale > 0 and pixel.perfect then
			return pixel.SnapForES(x, effectiveScale)
		end
	end
	if pixel and pixel.Scale then return pixel.Scale(x) end
	pixel = EllesmereUI and EllesmereUI.PanelPP
	if pixel and pixel.Scale then return pixel.Scale(x) end
	return x
end

local function PixelSize(frame, pixels)
	local pixel = EllesmereUI and EllesmereUI.PP
	if pixel and pixel.perfect and frame and frame.GetEffectiveScale then
		local ok, effectiveScale = pcall(frame.GetEffectiveScale, frame)
		if ok and effectiveScale and effectiveScale > 0 then
			return pixel.SnapForES(pixels * pixel.perfect / effectiveScale, effectiveScale)
		end
	end
	return Scale(pixels, frame)
end

local function Size(frame, width, height)
	frame:SetSize(Scale(width, frame), Scale(height or width, frame))
end

local function Width(frame, width)
	frame:SetWidth(Scale(width, frame))
end

local function Height(frame, height)
	frame:SetHeight(Scale(height, frame))
end

local function Point(obj, arg1, arg2, arg3, arg4, arg5)
	if type(arg5) == "number" then
		arg5 = Scale(arg5, obj)
		arg4 = Scale(arg4, obj)
	elseif type(arg4) == "number" then
		arg4 = Scale(arg4, obj)
		arg3 = Scale(arg3, obj)
	elseif type(arg3) == "number" then
		arg3 = Scale(arg3, obj)
		arg2 = Scale(arg2, obj)
	end
	obj:SetPoint(arg1, arg2 or obj:GetParent(), arg3, arg4, arg5)
end

local function SetOutside(obj, anchor, xOffset, yOffset, anchor2)
	if type(anchor) == "number" then
		anchor2 = yOffset
		yOffset = xOffset
		xOffset = anchor
		anchor = nil
	end
	anchor = (type(anchor) == "table" or type(anchor) == "userdata") and anchor or (obj.GetParent and obj:GetParent())
	xOffset = type(xOffset) == "number" and xOffset or PixelSize(obj, 1)
	yOffset = type(yOffset) == "number" and yOffset or PixelSize(obj, 1)
	anchor2 = (type(anchor2) == "table" or type(anchor2) == "userdata") and anchor2 or nil

	if obj:GetPoint() then obj:ClearAllPoints() end
	Point(obj, "TOPLEFT", anchor, "TOPLEFT", -xOffset, yOffset)
	Point(obj, "BOTTOMRIGHT", anchor2 or anchor, "BOTTOMRIGHT", xOffset, -yOffset)
end

local function SetInside(obj, anchor, xOffset, yOffset, anchor2)
	if type(anchor) == "number" then
		anchor2 = yOffset
		yOffset = xOffset
		xOffset = anchor
		anchor = nil
	end
	anchor = (type(anchor) == "table" or type(anchor) == "userdata") and anchor or (obj.GetParent and obj:GetParent())
	xOffset = type(xOffset) == "number" and xOffset or PixelSize(obj, 1)
	yOffset = type(yOffset) == "number" and yOffset or PixelSize(obj, 1)
	anchor2 = (type(anchor2) == "table" or type(anchor2) == "userdata") and anchor2 or nil

	if obj:GetPoint() then obj:ClearAllPoints() end
	Point(obj, "TOPLEFT", anchor, "TOPLEFT", xOffset, -yOffset)
	Point(obj, "BOTTOMRIGHT", anchor2 or anchor, "BOTTOMRIGHT", -xOffset, yOffset)
end

local function SetTemplate(frame, template, glossTex, ignoreUpdates, forcePixelMode, isUnitFrameElement)
	local objectType = type(frame)
	if (objectType ~= "table" and objectType ~= "userdata")
		or not frame.SetBackdrop or not frame.SetBackdropColor or not frame.SetBackdropBorderColor then
		return
	end

	local tokens = WSkin.Retail
	-- Legacy backdrops back buttons, edit boxes and status bars, so they stay
	-- opaque; "Transparent" ones back whole windows.
	local surface = template == "Transparent" and tokens.colors.panel or tokens.colors.input
	local border = tokens.colors.border

	frame:SetBackdrop({
		bgFile = blankTex,
		edgeFile = blankTex,
		tile = false, tileSize = 0, edgeSize = PixelSize(frame, tokens.border.width),
		insets = {left = 0, right = 0, top = 0, bottom = 0}
	})
	frame:SetBackdropColor(unpack(surface))
	frame:SetBackdropBorderColor(unpack(border))
end

local function CreateBackdrop(frame, template, glossTex, ignoreUpdates, forcePixelMode, isUnitFrameElement)
	if not template then template = "Default" end
	local parent = (frame.IsObjectType and frame:IsObjectType("Texture") and frame:GetParent()) or frame
	local backdrop = frame.backdrop or CreateFrame("Frame", nil, parent)
	if not frame.backdrop then frame.backdrop = backdrop end

	SetOutside(backdrop, frame)
	SetTemplate(backdrop, template)

	local frameLevel = parent.GetFrameLevel and parent:GetFrameLevel()
	local frameLevelMinusOne = frameLevel and (frameLevel - 1)
	if frameLevelMinusOne and (frameLevelMinusOne >= 0) then
		backdrop:SetFrameLevel(frameLevelMinusOne)
	else
		backdrop:SetFrameLevel(0)
	end
end

local function Kill(object)
	if not object then return end
	if type(object) == "string" then object = _G[object] end
	if not object then return end
	if object.UnregisterAllEvents then
		object:UnregisterAllEvents()
		object:SetParent(CreateFrame("Frame"))
	else
		object.Show = function() end
	end
	if object.Hide then object:Hide() end
end

local function StripTextures(object, kill, alpha)
	if not object then return end
	if type(object) == "string" then object = _G[object] end
	if not object then return end
	if object.IsObjectType and object:IsObjectType("Texture") then
		if kill then
			Kill(object)
		elseif alpha then
			object:SetAlpha(0)
		else
			object:SetTexture()
		end
	else
		if object.GetNumRegions then
			for i = 1, object:GetNumRegions() do
				local region = select(i, object:GetRegions())
				if region and region.IsObjectType and region:IsObjectType("Texture") then
					if kill then
						Kill(region)
					elseif alpha then
						region:SetAlpha(0)
					else
						region:SetTexture()
					end
				end
			end
		end
	end
end

local styleButtonState = setmetatable({}, { __mode = "k" })
local function StyleButton(button, noHover, noPushed, noChecked)
	local state = button and styleButtonState and styleButtonState[button]
	if button and not state then
		state = {}
		styleButtonState[button] = state
	end
	if not button then return end
	if button.SetHighlightTexture and not state.hover and not noHover then
		local hover = button:CreateTexture()
		SetInside(hover)
		hover:SetTexture(1, 1, 1, 0.3)
		button:SetHighlightTexture(hover)
		state.hover = hover
	end
	if button.SetPushedTexture and not state.pushed and not noPushed then
		local pushed = button:CreateTexture()
		SetInside(pushed)
		pushed:SetTexture(0.9, 0.8, 0.1, 0.3)
		button:SetPushedTexture(pushed)
		state.pushed = pushed
	end
	if button.SetCheckedTexture and not state.checked and not noChecked then
		local checked = button:CreateTexture()
		SetInside(checked)
		checked:SetTexture(1, 1, 1, 0.3)
		button:SetCheckedTexture(checked)
		state.checked = checked
	end
	local name = button.GetName and button:GetName()
	local cooldown = name and _G[name.."Cooldown"]
	if cooldown then
		cooldown:ClearAllPoints()
		SetInside(cooldown)
	end
end

local CreateCloseButton
do
	local CloseButtonOnClick = function(btn) btn:GetParent():Hide() end
	local CloseButtonOnEnter = function(btn) if btn.Texture then btn.Texture:SetVertexColor(1, 1, 1, 1) end end
	local CloseButtonOnLeave = function(btn) if btn.Texture then btn.Texture:SetVertexColor(1, 1, 1, 0.75) end end
	CreateCloseButton = function(frame, size, offset, texture, backdrop)
		if frame.CloseButton then return end
		local CloseButton = CreateFrame("Button", nil, frame)
		Size(CloseButton, size or 16)
		Point(CloseButton, "TOPRIGHT", offset or -6, offset or -6)
		if backdrop then CreateBackdrop(CloseButton, nil, true) end
		CloseButton.Texture = CloseButton:CreateTexture(nil, "OVERLAY")
		Point(CloseButton.Texture, "CENTER", 0, 0)
		Size(CloseButton.Texture, WSkin.Retail.geometry.closeIcon, WSkin.Retail.geometry.closeIcon)
		CloseButton.Texture:SetTexture(texture or closeTex)
		CloseButton.Texture:SetVertexColor(1, 1, 1, 0.75)
		CloseButton:SetScript("OnClick", CloseButtonOnClick)
		CloseButton:SetScript("OnEnter", CloseButtonOnEnter)
		CloseButton:SetScript("OnLeave", CloseButtonOnLeave)
		frame.CloseButton = CloseButton
	end
end

local function FontTemplate(fs, font, fontSize, fontStyle)
	if not fs or not fs.SetFont then return end
	font = font or (EllesmereUI and EllesmereUI.GetFontPath and EllesmereUI.GetFontPath()) or "Fonts\\FRIZQT__.TTF"
	fontSize = fontSize or 12
	fontStyle = fontStyle or ""

	fs:SetFont(font, fontSize, fontStyle)

	if fontStyle == "NONE" or fontStyle == "" then
		fs:SetShadowOffset(1, -1)
		fs:SetShadowColor(0, 0, 0, 1)
	else
		fs:SetShadowOffset(0, 0)
		fs:SetShadowColor(0, 0, 0, 0)
	end
end

-- Expose methods directly on WSkin to accept self (WSkin) as first argument
WSkin.Size = function(self, frame, ...) return Size(frame, ...) end
WSkin.Width = function(self, frame, ...) return Width(frame, ...) end
WSkin.Height = function(self, frame, ...) return Height(frame, ...) end
WSkin.Point = function(self, frame, ...) return Point(frame, ...) end
WSkin.SetOutside = function(self, frame, ...) return SetOutside(frame, ...) end
WSkin.SetInside = function(self, frame, ...) return SetInside(frame, ...) end
WSkin.SetTemplate = function(self, frame, ...) return SetTemplate(frame, ...) end
WSkin.CreateBackdrop = function(self, frame, ...) return CreateBackdrop(frame, ...) end
WSkin.Kill = function(self, frame, ...) return Kill(frame, ...) end
WSkin.StripTextures = function(self, frame, ...) return StripTextures(frame, ...) end
WSkin.StyleButton = function(self, frame, ...) return StyleButton(frame, ...) end
WSkin.CreateCloseButton = function(self, frame, ...) return CreateCloseButton(frame, ...) end
WSkin.FontTemplate = function(self, frame, ...)
	if type(self) == "table" and self == WSkin then
		return FontTemplate(frame, ...)
	else
		return FontTemplate(self, frame, ...)
	end
end

-------------------------------------------------------------------------------
-- Shared visual tokens and 3.3.5 visual primitives
--
-- These helpers deliberately use only APIs available on the 3.3.5 client.
-- Keep their state outside Blizzard-owned frames so applying a visual style
-- does not add fields to protected UI objects.
-------------------------------------------------------------------------------
local style = EllesmereUI and EllesmereUI.Style
local tokens = style and style.Tokens
WSkin.Retail = tokens

local retailState = setmetatable({}, { __mode = "k" })
local function RetailState(object)
	local state = retailState[object]
	if not state then
		state = {}
		retailState[object] = state
	end
	return state
end

local function ApplyWindowArt(frame, artRegions)
	if not artRegions then return end
	-- Descriptors often reference optional globals. Use pairs so a missing
	-- NineSlice or portrait does not stop later native regions being stripped.
	for _, entry in pairs(artRegions) do
		local object, action
		if type(entry) == "table" and entry.object then
			object, action = entry.object, entry.action
		else
			object, action = entry, "strip"
		end
		if type(object) == "string" then object = _G[object] end
		if object then
			if type(action) == "function" then
				action(object, frame)
			elseif action == "hide" then
				if object.Hide then object:Hide() end
			elseif action == "fade" then
				if object.SetAlpha then object:SetAlpha(0)
				else StripTextures(object, false, true) end
			elseif action == "kill" then
				Kill(object)
			else
				StripTextures(object, action == "stripKill", action == "stripFade")
			end
		end
	end
end

local function RetailAccent()
	if style and style.GetAccent then return style.GetAccent() end
	local accent = EllesmereUI and EllesmereUI.ELLESMERE_GREEN
	return (accent and accent.r) or 0.05,
		(accent and accent.g) or 0.82,
		(accent and accent.b) or 0.62
end

local function RetailColor(kind)
	return WSkin.Retail.colors[kind] or WSkin.Retail.colors.card
end

local function SetTextureColor(texture, color)
	if texture and color then texture:SetTexture(unpack(color)) end
end

function WSkin:GetRetailAccent()
	return RetailAccent()
end

function WSkin:ApplyRetailTypography(fontString, tier, alpha)
	if not fontString or not fontString.SetFont then return end
	local style = WSkin.Retail.type[tier or "row"] or WSkin.Retail.type.row
	local font = (EllesmereUI and EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin"))
		or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
	fontString:SetFont(font, style.size, "")
	fontString:SetTextColor(1, 1, 1, alpha or style.alpha)
	if fontString.SetShadowOffset then fontString:SetShadowOffset(1, -1) end
	if fontString.SetShadowColor then fontString:SetShadowColor(0, 0, 0, 0.75) end
end

function WSkin:ApplyRetailAccent(fontString, alpha)
	if not fontString or not fontString.SetTextColor then return end
	local function SetAccent(r, g, b)
		fontString:SetTextColor(r, g, b, alpha or 1)
	end
	SetAccent(RetailAccent())
	if EllesmereUI and EllesmereUI.RegAccent then
		EllesmereUI.RegAccent({ type = "callback", obj = fontString, fn = SetAccent })
	end
end

function WSkin:ApplyRetailRegionTypography(frame, tier, alpha)
	if not frame or not frame.GetRegions then return end
	for i = 1, select("#", frame:GetRegions()) do
		local region = select(i, frame:GetRegions())
		if region and region.IsObjectType and region:IsObjectType("FontString") then
			self:ApplyRetailTypography(region, tier, alpha)
		end
	end
end

function WSkin:ApplyRetailSurface(frame, kind, r, g, b, a)
	if not frame or not frame.SetBackdrop then return end
	local color = RetailColor(kind or "card")
	local border = WSkin.Retail.colors.border
	frame:SetBackdrop({
		bgFile = blankTex,
		edgeFile = blankTex,
		tile = false,
		tileSize = 0,
		edgeSize = PixelSize(frame, WSkin.Retail.border.width),
		insets = { left = 0, right = 0, top = 0, bottom = 0 },
	})
	frame:SetBackdropColor(r or color[1], g or color[2], b or color[3], a or color[4])
	frame:SetBackdropBorderColor(unpack(border))
	RetailState(frame).surface = true
	return frame
end

-- Skin the 3.3.5 UIDropDownMenu shape without storing helper fields on the
-- Blizzard-owned dropdown or arrow button. All style state stays in RetailState.
function WSkin:HandleRetailDropDown(frame, width, direction)
	if not frame then return end
	local state = RetailState(frame)
	local frameName = frame.GetName and frame:GetName()
	local button = frameName and _G[frameName .. "Button"]
	local text = frameName and _G[frameName .. "Text"]
	if not state.retailDropDown then
		StripTextures(frame)
		self:ApplyRetailSurface(frame, "input")
		state.retailDropDown = true
		if button then StripTextures(button) end
	end
	if width then Width(frame, width) end
	if text then
		text:ClearAllPoints()
		if button then Point(text, "RIGHT", button, "LEFT", -2, 0)
		else Point(text, "RIGHT", frame, "RIGHT", -8, 0) end
	end
	local arrowParent = button or frame
	if not state.dropDownArrow then
		state.dropDownArrow = arrowParent:CreateTexture(nil, "OVERLAY")
	end
	local arrow = state.dropDownArrow
	arrow:ClearAllPoints()
	Point(arrow, "CENTER", arrowParent, "CENTER", 0, 0)
	Size(arrow, 10, 10)
	local arrowNames = {
		up = "eui-arrow-up3.tga",
		down = "eui-arrow-down3.tga",
		left = "eui-arrow-left.tga",
		right = "eui-arrow-right.tga",
	}
	arrow:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\" .. (arrowNames[direction or "down"] or arrowNames.down))
	arrow:SetVertexColor(1, 1, 1, 0.72)
	return frame
end

function WSkin:CreateRetailPageSurface(pane, top, bottom, inset)
	if not pane or not pane.CreateTexture then return end
	local state = RetailState(pane)
	local surface = state.pageSurface
	if not surface then
		surface = pane:CreateTexture(nil, "BACKGROUND", nil, -6)
		state.pageSurface = surface
		state.pageBorders = {}
		for i = 1, 4 do
			state.pageBorders[i] = pane:CreateTexture(nil, "BACKGROUND", nil, -5)
			SetTextureColor(state.pageBorders[i], WSkin.Retail.colors.border)
			if EllesmereUI and EllesmereUI.PP and EllesmereUI.PP.DisablePixelSnap then
				EllesmereUI.PP.DisablePixelSnap(state.pageBorders[i])
			end
		end
	end
	local geometry = WSkin.Retail.geometry
	inset = inset or geometry.bodyInset
	surface:ClearAllPoints()
	Point(surface, "TOPLEFT", pane, "TOPLEFT", inset, -(top or geometry.headerHeight))
	Point(surface, "BOTTOMRIGHT", pane, "BOTTOMRIGHT", -inset, bottom or geometry.footerHeight)
	SetTextureColor(surface, WSkin.Retail.colors.body)
	surface:Show()
	local borders = state.pageBorders
	if borders then
		for i = 1, 4 do borders[i]:ClearAllPoints() end
		local edge = PixelSize(pane, WSkin.Retail.border.width)
		Height(borders[1], edge)
		Point(borders[1], "TOPLEFT", surface, "TOPLEFT", 0, 0)
		Point(borders[1], "TOPRIGHT", surface, "TOPRIGHT", 0, 0)
		Height(borders[2], edge)
		Point(borders[2], "BOTTOMLEFT", surface, "BOTTOMLEFT", 0, 0)
		Point(borders[2], "BOTTOMRIGHT", surface, "BOTTOMRIGHT", 0, 0)
		Width(borders[3], edge)
		Point(borders[3], "TOPLEFT", surface, "TOPLEFT", 0, 0)
		Point(borders[3], "BOTTOMLEFT", surface, "BOTTOMLEFT", 0, 0)
		Width(borders[4], edge)
		Point(borders[4], "TOPRIGHT", surface, "TOPRIGHT", 0, 0)
		Point(borders[4], "BOTTOMRIGHT", surface, "BOTTOMRIGHT", 0, 0)
		for i = 1, 4 do borders[i]:Show() end
	end
	return surface
end

-- Splits a window's black shade overlay into retail's lifted header band and
-- darker body. headerHeight defaults to a single title line; windows with a
-- second header line (Character, Inspect) pass a taller band.
function WSkin:ApplyRetailShellShade(frame, overlay, headerHeight)
	if not frame or not overlay or not frame.CreateTexture then return end
	local geometry = WSkin.Retail.geometry
	headerHeight = headerHeight or geometry.headerBand
	local state = RetailState(frame)
	overlay:ClearAllPoints()
	Point(overlay, "TOPLEFT", frame, "TOPLEFT", 0, -headerHeight)
	Point(overlay, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	overlay:SetTexture(0, 0, 0, geometry.bodyShade)
	if not state.headerShade then
		state.headerShade = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
	end
	local header = state.headerShade
	header:ClearAllPoints()
	Point(header, "TOPLEFT", frame, "TOPLEFT", 0, 0)
	Point(header, "BOTTOMRIGHT", frame, "TOPRIGHT", 0, -headerHeight)
	header:SetTexture(0, 0, 0, geometry.headerShade)
	header:Show()
	return header
end

-- Shared backing for the character model region. Keep it as a sibling of the
-- PlayerModel so the client can continue drawing the model above the artwork.
-- Anchors and offsets are passed by the owner because Character and Inspect
-- expose different native slot rectangles; all geometry still goes through
-- the same pixel-snapped Point helper.
function WSkin:CreateRetailModelBacking(owner, model, options)
	if not owner or not model or not owner.CreateTexture then return end
	options = options or {}
	local state = RetailState(owner)
	local backing = state.modelBacking
	if not backing then
		backing = CreateFrame("Frame", nil, owner)
		state.modelBacking = backing
		state.modelBackingTexture = backing:CreateTexture(nil, "BACKGROUND")
		state.modelBackingShade = backing:CreateTexture(nil, "ARTWORK")
		state.modelBackingTexture:SetAllPoints(backing)
		state.modelBackingTexture:SetTexture("Interface\\AddOns\\EllesmereUIBlizzardSkin\\Media\\character-bg.tga")
		state.modelBackingShade:SetAllPoints(backing)
		state.modelBackingShade:SetTexture(0, 0, 0, options.shade or 0.12)
	end

	backing:SetFrameLevel(math.max(1, model:GetFrameLevel() - 1))
	backing:ClearAllPoints()
	local left = options.leftAnchor or model
	local leftPoint = options.leftPoint or "TOPLEFT"
	local leftRelativePoint = options.leftRelativePoint or leftPoint
	Point(backing, leftPoint, left, leftRelativePoint,
		options.leftOffsetX or -WSkin.Retail.spacing.sm,
		options.leftOffsetY or WSkin.Retail.spacing.sm)
	if options.rightAnchor then
		Point(backing, options.rightPoint or "RIGHT", options.rightAnchor,
			options.rightRelativePoint or options.rightPoint or "RIGHT",
			options.rightOffsetX or 0, options.rightOffsetY or 0)
	else
		Point(backing, "RIGHT", model, "RIGHT", options.rightOffsetX or 0, options.rightOffsetY or 0)
	end
	Point(backing, options.bottomPoint or "BOTTOM", options.bottomAnchor or model,
		options.bottomRelativePoint or options.bottomPoint or "BOTTOM",
		options.bottomOffsetX or 0, options.bottomOffsetY or -18)
	backing:Show()
	return backing, state.modelBackingTexture, state.modelBackingShade
end

-- Shared outer shell for the older 3.3.5 Blizzard panels.  A number of the
-- original skins only replaced Blizzard's artwork with an ElvUI-style black
-- rectangle; using the same shell here as the newer Character, Inspect, LFG,
-- and Achievement work keeps every window in one visual family.
function WSkin:CreateRetailWindowShell(frame, title, titleRegion, closeButton, options)
	if not frame or not frame.CreateTexture then return end
	options = options or {}
	local state = RetailState(frame)

	if frame.SetBackdrop then frame:SetBackdrop(nil) end
	if not state.windowBackground then
		local background = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
		background:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.tga")
		background:SetAllPoints(frame)
		state.windowBackground = background

		local overlay = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
		state.windowOverlay = overlay
		self:ApplyRetailShellShade(frame, overlay, options.headerBand)

		-- The atlas is a square sheet containing the 561x433 window crop in its
		-- upper-right three quarters.  Cover-fit it without stretching when a
		-- native window changes size (the world map does this frequently).
		local baseLeft, baseRight, baseTop, baseBottom = 0.25, 1, 0, 0.75
		local baseWidth, baseHeight = baseRight - baseLeft, baseBottom - baseTop
		local imageAspect = 561 / 433
		local function UpdateTexCoords()
			local width, height = frame:GetSize()
			if not width or not height or width == 0 or height == 0 then return end
			local frameAspect = width / height
			if frameAspect > imageAspect then
				local visibleHeight = baseHeight * (imageAspect / frameAspect)
				local trim = (baseHeight - visibleHeight) / 2
				background:SetTexCoord(baseLeft, baseRight, baseTop + trim, baseBottom - trim)
			else
				local visibleWidth = baseWidth * (frameAspect / imageAspect)
				local trim = (baseWidth - visibleWidth) / 2
				background:SetTexCoord(baseLeft + trim, baseRight - trim, baseTop, baseBottom)
			end
		end
		state.updateWindowTexCoords = UpdateTexCoords
		if hooksecurefunc then
			hooksecurefunc(frame, "SetSize", UpdateTexCoords)
			hooksecurefunc(frame, "SetWidth", UpdateTexCoords)
			hooksecurefunc(frame, "SetHeight", UpdateTexCoords)
		end
		-- Shells built on an anchored backdrop are sized by their points, not
		-- by SetSize, so also follow the resolved rect.
		if frame.HookScript then frame:HookScript("OnSizeChanged", UpdateTexCoords) end
		UpdateTexCoords()

		local pixel = EllesmereUI and (EllesmereUI.PanelPP or EllesmereUI.PP)
		if options.border ~= false and pixel and pixel.CreateBorder then
			local color = WSkin.Retail.colors.border
			state.windowBorder = pixel.CreateBorder(frame, color[1], color[2], color[3], color[4], WSkin.Retail.border.width, "OVERLAY", 7)
		end
	end

	state.windowBackground:Show()
	state.windowOverlay:Show()
	if state.headerShade then state.headerShade:Show() end

	if options.content ~= false then
		self:CreateRetailPageSurface(
			frame,
			options.contentTop or WSkin.Retail.geometry.headerHeight,
			options.contentBottom or WSkin.Retail.geometry.footerHeight,
			options.contentInset or WSkin.Retail.geometry.bodyInset
		)
	end
	self:SetRetailPageTitle(frame, title, titleRegion)
	-- Callers pass globals by name; skip ones that are missing or are not
	-- frames on the 3.3.5 client.
	local closeType = type(closeButton)
	if (closeType == "table" or closeType == "userdata") and closeButton.ClearAllPoints and closeButton.SetSize then
		self:HandleCloseButton(closeButton)
		closeButton:ClearAllPoints()
		local geometry = WSkin.Retail.geometry
		Point(closeButton, "TOPRIGHT", frame, "TOPRIGHT", -geometry.closeOffset, -geometry.closeOffset)
		Size(closeButton, geometry.closeTarget, geometry.closeTarget)
		state.windowCloseButton = closeButton
	end
	state.windowShell = true
	return state
end

-- Some legacy windows sweep unnamed child frames to remove native chrome.
-- Keep shell-owned border/model/close children out of those sweeps.
function WSkin:IsRetailShellChild(frame, child)
	if not frame or not child then return false end
	local state = RetailState(frame)
	return child == state.windowBorder or child == state.modelBacking
		or child == (state.windowShell and state.windowCloseButton)
end

-- Own the repeated 3.3.5 window setup in one place. Shells can sit on the
-- native frame or on the smaller visible art rectangle exposed by a backdrop.
function WSkin:SkinRetailWindow(frame, desc)
	if type(frame) == "string" then frame = _G[frame] end
	if not frame then return end
	desc = desc or {}
	local ownerState = RetailState(frame)
	local wrapper = ownerState.retailWindow
	local shell
	local createdBackdrop = false

	if not wrapper then
		if desc.strip ~= false then self:StripTextures(frame, desc.killTextures ~= false) end
		shell = desc.shellFrame
		if type(shell) == "string" then shell = _G[shell] end
		if not shell then
			if desc.shellOnFrame then
				shell = frame
			elseif desc.createBackdrop ~= false then
				self:CreateBackdrop(frame, desc.template or "Transparent")
				shell = frame.backdrop
				createdBackdrop = true
			else
				shell = frame.backdrop or frame
			end
		end
		if not shell then return end
		wrapper = { shell = shell, createdBackdrop = createdBackdrop, desc = desc }
		ownerState.retailWindow = wrapper
	else
		shell = wrapper.shell
		createdBackdrop = wrapper.createdBackdrop
		desc = wrapper.desc
	end

	local insets = desc.insets
	if insets == nil and createdBackdrop then
		insets = WSkin.Retail.geometry.windowInsets
	end
	if insets and shell ~= frame then
		shell:ClearAllPoints()
		Point(shell, "TOPLEFT", frame, "TOPLEFT", insets.left, insets.top)
		Point(shell, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", insets.right, insets.bottom)
	end

	ApplyWindowArt(frame, desc.artRegions)
	if not wrapper.artHooksInstalled then
		wrapper.artHooksInstalled = true
		if desc.rehideOnShow and frame.HookScript then
			frame:HookScript("OnShow", function()
				ApplyWindowArt(frame, desc.artRegions)
			end)
		end
		if desc.rehideHooks and hooksecurefunc then
			for _, hookName in ipairs(desc.rehideHooks) do
				if type(hookName) == "string" and type(_G[hookName]) == "function" then
					hooksecurefunc(hookName, function()
						ApplyWindowArt(frame, desc.artRegions)
					end)
				end
			end
		end
	end

	local pageSurface = desc.pageSurface
	local shellOptions = {
		content = pageSurface and true or false,
		border = desc.border,
		headerBand = desc.headerBand,
	}
	if type(pageSurface) == "table" then
		shellOptions.contentTop = pageSurface.top
		shellOptions.contentBottom = pageSurface.bottom
		shellOptions.contentInset = pageSurface.inset
	end
	local titleRegion = desc.titleRegion
	local closeButton = desc.closeButton
	if type(titleRegion) == "string" then titleRegion = _G[titleRegion] end
	if type(closeButton) == "string" then closeButton = _G[closeButton] end
	local shellState = self:CreateRetailWindowShell(shell, desc.title, titleRegion, closeButton, shellOptions)
	if desc.titleRegions then
		for _, region in ipairs(desc.titleRegions) do
			if type(region) == "string" then region = _G[region] end
			if region and region ~= titleRegion then self:SetRetailPageTitle(shell, desc.title, region) end
		end
	end
	if desc.titlePosition and titleRegion then
		local position = desc.titlePosition
		titleRegion:ClearAllPoints()
		Point(titleRegion, position.point or "TOP", shell, position.relativePoint or position.point or "TOP",
			position.x or 0, position.y or -WSkin.Retail.geometry.titleOffset)
		if position.justify then titleRegion:SetJustifyH(position.justify) end
	end

	local hitRect = desc.hitRect
	if hitRect == "full" then
		if frame.SetHitRectInsets then frame:SetHitRectInsets(0, 0, 0, 0) end
	elseif hitRect ~= false and shell ~= frame then
		local hitFrame, hitBackdrop, clampRect = frame, shell, false
		if type(hitRect) == "table" then
			hitFrame = hitRect.frame or hitFrame
			hitBackdrop = hitRect.backdrop or hitBackdrop
			clampRect = hitRect.clamp and true or false
		end
		self:SetBackdropHitRect(hitFrame, hitBackdrop, clampRect)
	end
	if desc.extraHitRects then
		for _, hit in ipairs(desc.extraHitRects) do
			local hitFrame = type(hit.frame) == "string" and _G[hit.frame] or hit.frame
			local hitBackdrop = type(hit.backdrop) == "string" and _G[hit.backdrop] or hit.backdrop
			if hitFrame then self:SetBackdropHitRect(hitFrame, hitBackdrop or shell, hit.clamp and true or false) end
		end
	end
	return shell, shellState
end

function WSkin:SetRetailPageTitle(frame, title, titleRegion)
	if not frame then return end
	titleRegion = titleRegion or frame.TitleText
	local frameName = frame.GetName and frame:GetName()
	if not titleRegion and frameName then titleRegion = _G[frameName .. "TitleText"] end
	if not titleRegion or type(titleRegion) == "string" or not titleRegion.SetText or not titleRegion.ClearAllPoints then return end
	if title ~= nil then titleRegion:SetText(title) end
	titleRegion:ClearAllPoints()
	Point(titleRegion, "TOP", frame, "TOP", 0, -WSkin.Retail.geometry.titleOffset)
	titleRegion:SetJustifyH("CENTER")
	self:ApplyRetailTypography(titleRegion, "title")
	return titleRegion
end

function WSkin:UpdateRetailRow(frame, selected, isHeader, alternate)
	if not frame or not frame.SetBackdrop then return end
	local kind = isHeader and "header" or (alternate and "rowAlt" or "row")
	self:ApplyRetailSurface(frame, kind)
	local state = RetailState(frame)
	if not state.selectionEdge and frame.CreateTexture then
		state.selectionEdge = frame:CreateTexture(nil, "OVERLAY")
		Width(state.selectionEdge, PixelSize(frame, WSkin.Retail.geometry.selectionEdgeWidth))
		Point(state.selectionEdge, "TOPLEFT", frame, "TOPLEFT", 0, 0)
		Point(state.selectionEdge, "BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
		if EllesmereUI and EllesmereUI.RegAccent then
			EllesmereUI.RegAccent({ type = "solid", obj = state.selectionEdge, a = 1 })
		end
	end
	if state.selectionEdge then
		local ar, ag, ab = RetailAccent()
		state.selectionEdge:SetTexture(ar, ag, ab, 1)
		state.selectionEdge:SetShown(selected and true or false)
	end
	if selected then
		local ar, ag, ab = RetailAccent()
		frame:SetBackdropColor(ar * 0.18, ag * 0.18, ab * 0.18, 0.92)
		frame:SetBackdropBorderColor(ar, ag, ab, 0.55)
	else
		frame:SetBackdropBorderColor(1, 1, 1, isHeader and 0.14 or 0.06)
	end
end

function WSkin:UpdateRetailAccordionHeader(frame, glyph, expanded)
	if not frame then return end
	self:UpdateRetailRow(frame, false, true)
	if glyph then
		self:ApplyRetailTypography(glyph, "section")
		local ar, ag, ab = RetailAccent()
		glyph:SetTextColor(ar, ag, ab, 1)
		glyph:SetText(expanded and "-" or "+")
		glyph:Show()
	end
end

function WSkin:ApplyRetailIcon(icon, parent, size)
	if not icon then return end
	if size and icon.SetSize then Size(icon, size, size) end
	if icon.SetTexCoord then icon:SetTexCoord(unpack(WSkin.TexCoords)) end
	parent = parent or (icon.GetParent and icon:GetParent())
	if not parent or not parent.CreateTexture then return end
	local state = RetailState(icon)
	if not state.border then
		state.border = parent:CreateTexture(nil, "BACKGROUND", nil, 2)
		Point(state.border, "TOPLEFT", icon, "TOPLEFT", -PixelSize(parent, WSkin.Retail.border.width), PixelSize(parent, WSkin.Retail.border.width))
		Point(state.border, "BOTTOMRIGHT", icon, "BOTTOMRIGHT", PixelSize(parent, WSkin.Retail.border.width), -PixelSize(parent, WSkin.Retail.border.width))
	end
	SetTextureColor(state.border, WSkin.Retail.colors.border)
	state.border:Show()
	return state.border
end

function WSkin:SetRetailIconShown(icon, shown)
	if not icon then return end
	icon:SetShown(shown and true or false)
	local state = RetailState(icon)
	if state.border then state.border:SetShown(shown and true or false) end
end

function WSkin:HandleRetailScrollBar(frame, horizontal)
	if not frame or not frame.CreateTexture or not frame.GetRegions then return end
	local state = RetailState(frame)
	local frameName = frame.GetName and frame:GetName()
	local parent = frame.GetParent and frame:GetParent()
	local thumb = (frame.GetThumbTexture and frame:GetThumbTexture())
		or frame.thumbTexture
		or (frameName and _G[frameName .. "ThumbTexture"])

	StripTextures(frame)
	if horizontal then Height(frame, WSkin.Retail.geometry.scrollbarWidth)
	else Width(frame, WSkin.Retail.geometry.scrollbarWidth) end

	if not state.track then
		state.track = frame:CreateTexture(nil, "BACKGROUND")
		if horizontal then
			Height(state.track, WSkin.Retail.geometry.scrollbarTrackWidth)
			Point(state.track, "LEFT", frame, "LEFT", 0, 0)
			Point(state.track, "RIGHT", frame, "RIGHT", 0, 0)
		else
			Width(state.track, WSkin.Retail.geometry.scrollbarTrackWidth)
			Point(state.track, "TOP", frame, "TOP", 0, 0)
			Point(state.track, "BOTTOM", frame, "BOTTOM", 0, 0)
		end
	end
	SetTextureColor(state.track, WSkin.Retail.colors.track)
	state.track:Show()

	if thumb then
		if horizontal then
			Size(thumb, WSkin.Retail.geometry.scrollbarThumbLength, WSkin.Retail.geometry.scrollbarThumbThickness)
		else
			Size(thumb, WSkin.Retail.geometry.scrollbarThumbThickness, WSkin.Retail.geometry.scrollbarThumbLength)
		end
		SetTextureColor(thumb, WSkin.Retail.colors.thumb)
		thumb:Show()
		state.thumb = thumb
	end

	if not horizontal and frameName then
		local function HideArrow(arrow)
			if not arrow then return end
			arrow:SetAlpha(0)
			arrow:EnableMouse(false)
		end
		HideArrow(parent and parent.scrollUp)
		HideArrow(parent and parent.scrollDown)
		HideArrow(_G[frameName .. "ScrollUpButton"])
		HideArrow(_G[frameName .. "ScrollDownButton"])
		HideArrow(_G[frameName .. "UpButton"])
		HideArrow(_G[frameName .. "DownButton"])
		HideArrow(_G[frameName .. "ScrollUp"])
		HideArrow(_G[frameName .. "ScrollDown"])
	end
	state.retailScrollBar = true
	return frame
end

local function UpdateRetailButtonVisual(button)
	if not button then return end
	local state = RetailState(button)
	local enabled = true
	if button.IsEnabled then
		local value = button:IsEnabled()
		enabled = value == true or value == 1
	end
	local ar, ag, ab = RetailAccent()
	if state.primary and enabled then
		button:SetBackdropBorderColor(ar, ag, ab, state.hovered and 0.95 or 0.62)
	elseif enabled then
		button:SetBackdropBorderColor(1, 1, 1, state.hovered and 0.26 or 0.12)
	else
		button:SetBackdropBorderColor(1, 1, 1, 0.05)
	end
	local label = button.GetFontString and button:GetFontString()
	if label then
		if state.primary and enabled then
			label:SetTextColor(ar, ag, ab, 1)
		else
			label:SetTextColor(1, 1, 1, enabled and 0.88 or 0.32)
		end
	end
end

function WSkin:HandleRetailButton(button, primary)
	-- Callers resolve globals by name; on 3.3.5 a few of those names are
	-- regions or are absent, so skip anything that is not a real frame.
	local objectType = type(button)
	if (objectType ~= "table" and objectType ~= "userdata") or not button.HookScript or not button.SetBackdrop then
		return
	end
	local state = RetailState(button)
	state.primary = primary and true or false
	if button.SetNormalTexture then button:SetNormalTexture("") end
	if button.SetHighlightTexture then button:SetHighlightTexture("") end
	if button.SetPushedTexture then button:SetPushedTexture("") end
	if button.SetDisabledTexture then button:SetDisabledTexture("") end
	StripTextures(button)
	-- 3.3.5 UIPanelButtonTemplate re-applies its Left/Middle/Right art from
	-- OnMouseDown/OnMouseUp/OnShow/OnEnable/OnDisable (UIPanelButton_*), which
	-- undid the SetTexture() strip above the first time the button was clicked
	-- (e.g. Find Group turning into a stock red "Leave Queue" button). Zero
	-- their alpha too: Blizzard only swaps the texture file, never the alpha.
	do
		local name = button.GetName and button:GetName()
		for _, key in ipairs({ "Left", "Middle", "Right" }) do
			local region = button[key] or (name and _G[name .. key])
			if region and region.SetAlpha and region.IsObjectType and region:IsObjectType("Texture") then
				region:SetAlpha(0)
			end
		end
	end
	self:ApplyRetailSurface(button, "button")
	self:ApplyRetailTypography(button.GetFontString and button:GetFontString(), "button")
	if not state.buttonHooks then
		state.buttonHooks = true
		button:HookScript("OnEnter", function(self)
			RetailState(self).hovered = true
			UpdateRetailButtonVisual(self)
		end)
		button:HookScript("OnLeave", function(self)
			RetailState(self).hovered = false
			UpdateRetailButtonVisual(self)
		end)
		button:HookScript("OnEnable", UpdateRetailButtonVisual)
		button:HookScript("OnDisable", UpdateRetailButtonVisual)
	end
	UpdateRetailButtonVisual(button)
	return button
end

function WSkin:StyleRetailTab(tab)
	if not tab or not tab.GetRegions or not tab.CreateTexture then return end
	local state = RetailState(tab)
	for i = 1, select("#", tab:GetRegions()) do
		local region = select(i, tab:GetRegions())
		if region and region.IsObjectType and region:IsObjectType("Texture")
			and region ~= state.background and region ~= state.activeFill and region ~= state.underline then
			region:SetTexture("")
		end
	end
	for _, key in ipairs({ "Left", "Middle", "Right", "LeftDisabled", "MiddleDisabled", "RightDisabled" }) do
		if tab[key] then tab[key]:SetTexture("") end
	end
	if tab.SetHighlightTexture then tab:SetHighlightTexture("") end

	if not state.background then
		state.background = tab:CreateTexture(nil, "BACKGROUND")
		state.background:SetAllPoints(tab)
	end
	SetTextureColor(state.background, WSkin.Retail.colors.tab)
	state.background:Show()

	if not state.activeFill then
		state.activeFill = tab:CreateTexture(nil, "ARTWORK", nil, -6)
		state.activeFill:SetAllPoints(tab)
		state.activeFill:SetBlendMode("ADD")
	end
	state.activeFill:SetTexture(1, 1, 1, 0.025)

	local nativeLabel = tab.GetFontString and tab:GetFontString()
	local labelText = nativeLabel and nativeLabel:GetText()
	if nativeLabel then nativeLabel:SetTextColor(0, 0, 0, 0) end
	if tab.SetPushedTextOffset then tab:SetPushedTextOffset(0, 0) end
	if not state.label then
		state.label = tab:CreateFontString(nil, "OVERLAY")
		Point(state.label, "CENTER", tab, "CENTER", 0, 0)
		state.label:SetJustifyH("CENTER")
		-- Unlike newer clients, 3.3.5 raises "Font not set" when SetText is
		-- called on an untemplated FontString before its first SetFont call.
		self:ApplyRetailTypography(state.label, "tab")
		state.label:SetText(labelText or "")
		if hooksecurefunc and tab.SetText then
			hooksecurefunc(tab, "SetText", function(_, text)
				if text then state.label:SetText(text) end
			end)
		end
	end
	self:ApplyRetailTypography(state.label, "tab")

	if not state.underline then
		state.underline = tab:CreateTexture(nil, "OVERLAY", nil, 6)
		Point(state.underline, "BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
		Point(state.underline, "BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
		if EllesmereUI and EllesmereUI.PP and EllesmereUI.PP.DisablePixelSnap then
			EllesmereUI.PP.DisablePixelSnap(state.underline)
		end
		Height(state.underline, PixelSize(tab, WSkin.Retail.border.width))
		if EllesmereUI and EllesmereUI.RegAccent then
			EllesmereUI.RegAccent({ type = "solid", obj = state.underline, a = 1 })
		end
	end
	local ar, ag, ab = RetailAccent()
	state.underline:SetTexture(ar, ag, ab, 1)
	self:UpdateRetailTab(tab, state.active)
	return tab
end

-- Lays out a window's bottom tab row the retail way: each tab sized to its
-- label (with a minimum), left-aligned under the owner and joined by a
-- one-pixel seam. Hidden tabs are skipped so rows never keep holes.
function WSkin:LayoutRetailTabRow(tabs, owner)
	if not tabs or not owner then return 0 end
	local geometry = WSkin.Retail.geometry
	local previous, count = nil, 0
	for _, tab in ipairs(tabs) do
		if tab and (not tab.IsShown or tab:IsShown()) then
			local label = RetailState(tab).label or (tab.GetFontString and tab:GetFontString())
			local textWidth = label and label.GetStringWidth and label:GetStringWidth() or 0
			tab:ClearAllPoints()
			Size(tab, math.max(geometry.tabMinWidth, textWidth + geometry.tabPadding), geometry.tabHeight)
			if previous then
				Point(tab, "LEFT", previous, "RIGHT", geometry.tabGap, 0)
			else
				Point(tab, "TOPLEFT", owner, "BOTTOMLEFT", geometry.tabInset, 0)
			end
			previous = tab
			count = count + 1
		end
	end
	return count
end

function WSkin:UpdateRetailTab(tab, active, showAccent)
	if not tab then return end
	local state = RetailState(tab)
	state.active = active and true or false
	if showAccent ~= nil then state.showAccent = showAccent and true or false end
	if state.background then state.background:Show() end
	if state.activeFill then state.activeFill:SetShown(state.active) end
	if state.underline then state.underline:SetShown(state.active and state.showAccent ~= false) end
	if state.label then state.label:SetTextColor(1, 1, 1, state.active and 1 or 0.50) end
end

local fontString = CreateFrame("Frame"):CreateFontString()
local fontStringMt = getmetatable(fontString) and getmetatable(fontString).__index
if fontStringMt and not fontStringMt.FontTemplate then
	fontStringMt.FontTemplate = FontTemplate
end

-- Skins
function WSkin:SetModifiedBackdrop()
	if self.backdrop then self = self.backdrop end
	self:SetBackdropBorderColor(1, 0.82, 0)
end

function WSkin:SetOriginalBackdrop()
	if self.backdrop then self = self.backdrop end
	self:SetBackdropBorderColor(unpack(WSkin.Retail.colors.border))
end

function WSkin:HandleButton(button, strip, isDeclineButton, useCreateBackdrop, noSetTemplate)
	local objectType = type(button)
	if (objectType ~= "table" and objectType ~= "userdata") or not button.HookScript then return end
	if (not noSetTemplate and not useCreateBackdrop) and not button.SetBackdrop then return end
	if RetailState(button).legacyButton then return end

	local buttonName = button.GetName and button:GetName()
	if buttonName then
		local left = _G[buttonName .. "Left"]
		local middle = _G[buttonName .. "Middle"] or _G[buttonName .. "Mid"]
		local right = _G[buttonName .. "Right"]
		if left then left:SetAlpha(0) end
		if middle then middle:SetAlpha(0) end
		if right then right:SetAlpha(0) end
	end

	if button.Left then button.Left:SetAlpha(0) end
	if button.Middle then button.Middle:SetAlpha(0) end
	if button.Right then button.Right:SetAlpha(0) end

	if button.SetNormalTexture then button:SetNormalTexture("") end
	if button.SetHighlightTexture then button:SetHighlightTexture("") end
	if button.SetPushedTexture then button:SetPushedTexture("") end
	if button.SetDisabledTexture then button:SetDisabledTexture("") end

	if strip then StripTextures(button) end

	if useCreateBackdrop then
		CreateBackdrop(button, nil, true)
	elseif not noSetTemplate then
		SetTemplate(button, nil, true)
	end

	button:HookScript("OnEnter", WSkin.SetModifiedBackdrop)
	button:HookScript("OnLeave", WSkin.SetOriginalBackdrop)

	RetailState(button).legacyButton = true
end

function WSkin:HandleCloseButton(f, point)
	local objectType = type(f)
	if (objectType ~= "table" and objectType ~= "userdata") or not f.CreateTexture or not f.HookScript then return end
	local state = RetailState(f)
	StripTextures(f)

	if f.SetNormalTexture then f:SetNormalTexture("") end
	if f.SetPushedTexture then f:SetPushedTexture("") end
	if f.SetHighlightTexture then f:SetHighlightTexture("") end
	if f.SetDisabledTexture then f:SetDisabledTexture("") end

	if f.GetRegions then
		for i = 1, select("#", f:GetRegions()) do
			local region = select(i, f:GetRegions())
			if region and region.IsObjectType and region:IsObjectType("Texture") and region ~= state.closeTexture then
				region:SetAlpha(0)
			end
		end
	end

	if not state.closeTexture then
		state.closeTexture = f:CreateTexture(nil, "OVERLAY")
		Point(state.closeTexture, "CENTER", 0, 0)
		f:HookScript("OnEnter", function(btn)
			local texture = RetailState(btn).closeTexture
			if texture then texture:SetVertexColor(1, 1, 1, 1) end
		end)
		f:HookScript("OnLeave", function(btn)
			local texture = RetailState(btn).closeTexture
			if texture then texture:SetVertexColor(1, 1, 1, 0.75) end
		end)
		if f.SetHitRectInsets then f:SetHitRectInsets(4, 4, 4, 4) end
	end
	state.closeTexture:SetTexture(closeTex)
	state.closeTexture:SetAlpha(1)
	state.closeTexture:SetVertexColor(1, 1, 1, 0.75)
	Size(state.closeTexture, 14, 14)

	if point and f.SetPoint then
		Point(f, "TOPRIGHT", point, "TOPRIGHT", 2, 3)
	end
end

function WSkin:HandleCheckBox(frame, noBackdrop, noReplaceTextures)
	if not frame or RetailState(frame).legacyCheckBox then return end
	StripTextures(frame)

	if noBackdrop then
		SetTemplate(frame)
		Size(frame, 16)
	else
		CreateBackdrop(frame)
		SetInside(frame.backdrop, nil, 4, 4)
	end

	if not noReplaceTextures then
		if frame.SetCheckedTexture then
			frame:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
			if noBackdrop then SetInside(frame:GetCheckedTexture(), nil, -4, -4) end
		end
		if frame.SetDisabledCheckedTexture then
			frame:SetDisabledCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check-Disabled")
			if noBackdrop then SetInside(frame:GetDisabledCheckedTexture(), nil, -4, -4) end
		end
		if frame.SetDisabledTexture then
			frame:SetDisabledTexture("Interface\\Buttons\\UI-CheckBox-Check-Disabled")
			if noBackdrop then SetInside(frame:GetDisabledTexture(), nil, -4, -4) end
		end

		frame:HookScript("OnDisable", function(checkbox)
			if not checkbox.SetDisabledTexture then return end
			if checkbox:GetChecked() then
				checkbox:SetDisabledTexture("Interface\\Buttons\\UI-CheckBox-Check-Disabled")
			else
				checkbox:SetDisabledTexture("")
			end
		end)

		hooksecurefunc(frame, "SetNormalTexture", function(checkbox, texPath)
			if texPath ~= "" then checkbox:SetNormalTexture("") end
		end)
		hooksecurefunc(frame, "SetPushedTexture", function(checkbox, texPath)
			if texPath ~= "" then checkbox:SetPushedTexture("") end
		end)
		hooksecurefunc(frame, "SetHighlightTexture", function(checkbox, texPath)
			if texPath ~= "" then checkbox:SetHighlightTexture("") end
		end)
	end
	RetailState(frame).legacyCheckBox = true
end

local tabs = {"LeftDisabled","MiddleDisabled","RightDisabled","Left","Middle","Right"}
function WSkin:HandleTab(tab, noBackdrop)
	if not tab or (RetailState(tab).legacyTab and not noBackdrop) then return end
	for _, object in ipairs(tabs) do
		local tex = _G[tab:GetName()..object]
		if tex then tex:SetTexture() end
	end
	local highlightTex = tab.GetHighlightTexture and tab:GetHighlightTexture()
	if highlightTex then highlightTex:SetTexture() else StripTextures(tab) end

	if not noBackdrop then
		CreateBackdrop(tab)
		Point(tab.backdrop, "TOPLEFT", 10, -3)
		Point(tab.backdrop, "BOTTOMRIGHT", -10, 3)
		tab:SetHitRectInsets(10, 10, 3, 3)
	end
	RetailState(tab).legacyTab = true
end

WSkin.ArrowRotation = {
	["up"] = 0,
	["down"] = 3.14,
	["left"] = 1.57,
	["right"] = -1.57,
}

function WSkin:HandleNextPrevButton(btn, arrowDir, color, noBackdrop, stipTexts)
	if not btn or RetailState(btn).legacyArrow then return end

	if not arrowDir then
		arrowDir = "down"
		local name = btn:GetName() and string.lower(btn:GetName())
		if name then
			if string.find(name, "left") or string.find(name, "prev") or string.find(name, "decrement") then arrowDir = "left"
			elseif string.find(name, "right") or string.find(name, "next") or string.find(name, "increment") then arrowDir = "right"
			elseif string.find(name, "scrollup") or string.find(name, "upbutton") or string.find(name, "top") or string.find(name, "promote") then arrowDir = "up"
			end
		end
	end

	StripTextures(btn)
	if not noBackdrop then WSkin:HandleButton(btn) end
	if stipTexts and btn.GetRegions then
		for i = 1, select("#", btn:GetRegions()) do
			local region = select(i, btn:GetRegions())
			if region and region.IsObjectType and region:IsObjectType("FontString") then
				region:SetText("")
			end
		end
	end

	local arrowTextures = {
		up = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-up3.tga",
		down = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-down3.tga",
		left = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-left.tga",
		right = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-right.tga",
	}
	local arrowTexture = arrowTextures[arrowDir] or arrowTextures.down
	btn:SetNormalTexture(arrowTexture)
	btn:SetPushedTexture(arrowTexture)
	btn:SetDisabledTexture(arrowTexture)

	if noBackdrop then
		Size(btn, 20, 20)
	else
		Size(btn, 18, 18)
	end
	
	local Normal = btn:GetNormalTexture()
	local Pushed = btn:GetPushedTexture()
	local Disabled = btn:GetDisabledTexture()
	if Normal then SetInside(Normal) end
	if Pushed then SetInside(Pushed) end
	if Disabled then SetInside(Disabled) end
	local r, g, b = unpack(color or { 1, 1, 1 })
	if Normal then Normal:SetVertexColor(r, g, b, 1) end
	if Pushed then Pushed:SetVertexColor(r, g, b, 0.8) end
	if Disabled then Disabled:SetVertexColor(0.35, 0.35, 0.35, 0.8) end

	RetailState(btn).legacyArrow = true
end

function WSkin:HandleScrollBar(frame, horizontal)
	if not frame or RetailState(frame).legacyScrollBar then return end

	local parent = frame:GetParent()
	local frameName = frame:GetName()

	local scrollUpButton, scrollDownButton
	local thumb = frame.thumbTexture or frame.GetThumbTexture and frame:GetThumbTexture()
		or (frameName and _G[format("%s%s", frameName, "ThumbTexture")])

	if frameName then
		if not horizontal then
			scrollUpButton = parent.scrollUp or _G[format("%s%s", frameName, "ScrollUpButton")] or _G[format("%s%s", frameName, "UpButton")] or _G[format("%s%s", frameName, "ScrollUp")]
			scrollDownButton = parent.scrollDown or _G[format("%s%s", frameName, "ScrollDownButton")] or _G[format("%s%s", frameName, "DownButton")] or _G[format("%s%s", frameName, "ScrollDown")]
		else
			scrollUpButton = _G[format("%s%s", frameName, "ScrollLeftButton")] or _G[format("%s%s", frameName, "LeftButton")] or _G[format("%s%s", frameName, "ScrollLeft")]
			scrollDownButton = _G[format("%s%s", frameName, "ScrollRightButton")] or _G[format("%s%s", frameName, "RightButton")] or _G[format("%s%s", frameName, "ScrollRight")]
		end
	end

	if not horizontal then Width(frame, 18) else Height(frame, 18) end

	local frameLevel = frame:GetFrameLevel()
	StripTextures(frame)
	CreateBackdrop(frame)
	frame.backdrop:SetAllPoints()
	frame.backdrop:SetFrameLevel(frameLevel)

	if scrollUpButton then
		if not horizontal then
			Point(scrollUpButton, "BOTTOM", frame, "TOP", 0, 1)
			WSkin:HandleNextPrevButton(scrollUpButton, "up")
		else
			Point(scrollUpButton, "RIGHT", frame, "LEFT", -1, 0)
			WSkin:HandleNextPrevButton(scrollUpButton, "left")
		end
	end

	if scrollDownButton then
		if not horizontal then
			Point(scrollDownButton, "TOP", frame, "BOTTOM", 0, -1)
			WSkin:HandleNextPrevButton(scrollDownButton, "down")
		else
			Point(scrollDownButton, "LEFT", frame, "RIGHT", 1, 0)
			WSkin:HandleNextPrevButton(scrollDownButton, "right")
		end
	end

	if thumb and not thumb.backdrop then
		if not horizontal then Size(thumb, 18, 22) else Size(thumb, 22, 18) end
		thumb:SetTexture()
		CreateBackdrop(thumb, nil, true, true)
		thumb.backdrop:SetFrameLevel(frameLevel + 1)
		thumb.backdrop:SetBackdropColor(0.6, 0.6, 0.6)
		Point(thumb.backdrop, "TOPLEFT", thumb, "TOPLEFT", 2, -2)
		Point(thumb.backdrop, "BOTTOMRIGHT", thumb, "BOTTOMRIGHT", -2, 2)
		if not frame.thumbTexture then frame.thumbTexture = thumb end
	end
	RetailState(frame).legacyScrollBar = true
end

local uiPanelQueue = setmetatable({}, { __mode = "k" })
local hitRectQueue = setmetatable({}, { __mode = "k" })
local queueFrame = CreateFrame("Frame")

local function CanChangeFrame(frame)
	return not frame.CanChangeAttribute or frame:CanChangeAttribute()
end

local function ApplyUIPanelInfo(frame, attribute, value, skipUpdate)
	frame:SetAttribute(attribute, value)
	if not skipUpdate and frame:IsShown() and UpdateUIPanelPositions then
		UpdateUIPanelPositions(frame)
	end
end

queueFrame:SetScript("OnEvent", function(self)
	for frame, info in pairs(uiPanelQueue) do
		if CanChangeFrame(frame) then
			ApplyUIPanelInfo(frame, info[1], info[2], info[3])
			uiPanelQueue[frame] = nil
		end
	end
	for frame, info in pairs(hitRectQueue) do
		if CanChangeFrame(frame) then
			frame:SetHitRectInsets(info[1], info[2], info[3], info[4])
			if info[5] then frame:SetClampRectInsets(info[1], -info[2], -info[3], info[4]) end
			hitRectQueue[frame] = nil
		end
	end
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
end)

function WSkin:SetUIPanelWindowInfo(frame, prop, val, offset, skipUpdate, anyPanel)
	local frameName = frame and frame.GetName and frame:GetName()
	if not frameName or (not anyPanel and (not UIPanelWindows or not UIPanelWindows[frameName])) then return end

	local attribute = "UIPanelLayout-" .. prop
	if prop == "width" then
		local source = val or (frame.backdrop and frame.backdrop:GetWidth()) or frame:GetWidth()
		if not source or source <= 0 then return end
		val = floor(source + 0.5) + (offset or 0) + 7
	end
	if frame:GetAttribute(attribute) == val then return end

	if CanChangeFrame(frame) then
		ApplyUIPanelInfo(frame, attribute, val, skipUpdate)
	else
		uiPanelQueue[frame] = { attribute, val, skipUpdate }
		queueFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	end
end

function WSkin:SetBackdropHitRect(frame, backdrop, clampRect, attempt)
	if not frame then return end
	if not backdrop then backdrop = frame.backdrop end
	if not backdrop then return end

	local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
	local bleft, bright, btop, bbottom = backdrop:GetLeft(), backdrop:GetRight(), backdrop:GetTop(), backdrop:GetBottom()
	if not (left and right and top and bottom and bleft and bright and btop and bbottom) then
		if (attempt or 0) < 10 and C_Timer and C_Timer.After then
			C_Timer.After(0.1, function()
				WSkin:SetBackdropHitRect(frame, backdrop, clampRect, (attempt or 0) + 1)
			end)
		end
		return
	end

	left = floor(bleft + 0.5) - floor(left + 0.5)
	right = floor(right + 0.5) - floor(bright + 0.5)
	top = floor(top + 0.5) - floor(btop + 0.5)
	bottom = floor(bbottom + 0.5) - floor(bottom + 0.5)
	if CanChangeFrame(frame) then
		frame:SetHitRectInsets(left, right, top, bottom)
		if clampRect then frame:SetClampRectInsets(left, -right, -top, bottom) end
	else
		hitRectQueue[frame] = { left, right, top, bottom, clampRect }
		queueFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	end
end

function WSkin:HandleDropDownBox(frame, width, direction)
	if not frame or frame.backdrop then return end

	local FrameName = frame.GetName and frame:GetName()
	local button = FrameName and _G[FrameName.."Button"]
	local text = FrameName and _G[FrameName.."Text"]

	StripTextures(frame)
	CreateBackdrop(frame)
	frame.backdrop:SetFrameLevel(frame:GetFrameLevel())
	Point(frame.backdrop, "TOPLEFT", 20, -3)
	Point(frame.backdrop, "BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -2)

	if not width then width = 155 end
	Width(frame, width)

	if text then
		text:ClearAllPoints()
		Point(text, "RIGHT", button, "LEFT", -2, 0)
	end

	if button then
		WSkin:HandleNextPrevButton(button, direction or "down")
		button:ClearAllPoints()
		Point(button, "RIGHT", frame, "RIGHT", -10, 3)
		Size(button, 16, 16)
	end
end

function WSkin:HandleRotateButton(btn)
	if not btn or RetailState(btn).legacyRotate then return end

	SetTemplate(btn)
	Size(btn, btn:GetWidth() - 14, btn:GetHeight() - 14)

	local normTex = btn:GetNormalTexture()
	local pushTex = btn:GetPushedTexture()
	local highlightTex = btn:GetHighlightTexture()

	if normTex then
		SetInside(normTex)
		normTex:SetTexCoord(0.3, 0.29, 0.3, 0.65, 0.69, 0.29, 0.69, 0.65)
	end

	if pushTex then
		pushTex:SetAllPoints(normTex)
		pushTex:SetTexCoord(0.3, 0.29, 0.3, 0.65, 0.69, 0.29, 0.69, 0.65)
	end

	if highlightTex then
		highlightTex:SetAllPoints(normTex)
		highlightTex:SetTexture(1, 1, 1, 0.3)
	end

	RetailState(btn).legacyRotate = true
end

function WSkin:HandleCollapseExpandButton(button, defaultState, useFontString, xOffset, yOffset)
	if not button or RetailState(button).legacyCollapse then return end
	local state = RetailState(button)
	state.legacyCollapse = true
	state.collapseUpdating = false
	state.collapseText = button:CreateFontString(nil, "OVERLAY")
	FontTemplate(state.collapseText, nil, 16, "")
	Point(state.collapseText, "LEFT", xOffset or 5, yOffset or 0)

	local function SetGlyph(texture)
		if type(texture) == "string" then
			if string.find(texture, "MinusButton", 1, true) or string.find(texture, "ZoomOutButton", 1, true) then
				state.collapseText:SetText("-")
				return
			elseif string.find(texture, "PlusButton", 1, true) or string.find(texture, "ZoomInButton", 1, true) then
				state.collapseText:SetText("+")
				return
			end
		end
		if texture == "+" or texture == "-" then state.collapseText:SetText(texture) end
	end

	local normal = button.GetNormalTexture and button:GetNormalTexture()
	local initialTexture = normal and normal.GetTexture and normal:GetTexture()
	SetGlyph(defaultState == "auto" and initialTexture or defaultState)
	if state.collapseText:GetText() == "" and initialTexture then SetGlyph(initialTexture) end

	button:SetNormalTexture("")
	button:SetPushedTexture("")
	button:SetHighlightTexture("")
	button:SetDisabledTexture("")
	if hooksecurefunc then
		hooksecurefunc(button, "SetNormalTexture", function(self, texture)
			if state.collapseUpdating then return end
			SetGlyph(texture)
			if texture and texture ~= "" then
				state.collapseUpdating = true
				self:SetNormalTexture("")
				state.collapseUpdating = false
			end
		end)
	end
end

function WSkin:HandleEditBox(frame)
	if not frame or frame.backdrop then return end

	CreateBackdrop(frame)
	frame.backdrop:SetFrameLevel(frame:GetFrameLevel())

	local EditBoxName = frame.GetName and frame:GetName()
	if EditBoxName then
		if _G[EditBoxName.."Left"] then _G[EditBoxName.."Left"]:SetAlpha(0) end
		if _G[EditBoxName.."Middle"] then _G[EditBoxName.."Middle"]:SetAlpha(0) end
		if _G[EditBoxName.."Right"] then _G[EditBoxName.."Right"]:SetAlpha(0) end
		if _G[EditBoxName.."Mid"] then _G[EditBoxName.."Mid"]:SetAlpha(0) end
	end
end

function WSkin:HandleIcon(icon, parent)
	if not icon then return end

	parent = parent or (icon.GetParent and icon:GetParent())

	if icon.SetTexCoord then
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end

	if parent then
		if not parent.backdrop then
			CreateBackdrop(parent, "Default")
		end
		if parent.backdrop then
			icon:SetParent(parent.backdrop)
			SetOutside(parent.backdrop, icon)
		end
	end
end

function WSkin:HandleItemButton(button, shrinkIcon)
	if not button or RetailState(button).legacyItemButton then return end

	local name = button.GetName and button:GetName()
	local icon = button.icon or button.IconTexture or button.iconTexture
	if name and _G[name .. "IconTexture"] then
		icon = _G[name .. "IconTexture"]
	elseif name and _G[name .. "Icon"] then
		icon = _G[name .. "Icon"]
	end
	local texture = icon and icon.GetTexture and icon:GetTexture()

	StripTextures(button)
	CreateBackdrop(button, "Default", nil, nil, true)
	StyleButton(button)
	if icon then
		icon:SetTexCoord(unpack(WSkin.TexCoords))
		if shrinkIcon then
			button.backdrop:SetAllPoints(button)
			SetInside(icon, button)
		else
			SetOutside(button.backdrop, icon)
		end
		icon:SetParent(button.backdrop)
		if texture then icon:SetTexture(texture) end
	end
	RetailState(button).legacyItemButton = true
	return icon
end

function WSkin:HandleStatusBar(frame, color)
	if not frame or RetailState(frame).legacyStatusBar then return end
	frame:SetFrameLevel(frame:GetFrameLevel() + 1)
	StripTextures(frame)
	CreateBackdrop(frame, "Transparent")
	frame:SetStatusBarTexture(blankTex)
	frame:SetStatusBarColor(unpack(color or { 0.01, 0.39, 0.10 }))
	RetailState(frame).legacyStatusBar = true
end

function WSkin:HandleSliderFrame(frame)
	if not frame or RetailState(frame).legacySlider then return end
	local orientation = frame.GetOrientation and frame:GetOrientation()
	StripTextures(frame)
	SetTemplate(frame)
	frame:SetThumbTexture(blankTex)
	local thumb = frame:GetThumbTexture()
	if thumb then
		thumb:SetVertexColor(1, 0.82, 0, 0.8)
		Size(thumb, 10)
	end
	frame:HookScript("OnDisable", function(self)
		local texture = self:GetThumbTexture()
		if texture then texture:SetVertexColor(0.6, 0.6, 0.6, 0.8) end
	end)
	frame:HookScript("OnEnable", function(self)
		local texture = self:GetThumbTexture()
		if texture then texture:SetVertexColor(1, 0.82, 0, 0.8) end
	end)
	if orientation == "VERTICAL" then Width(frame, 12) else Height(frame, 12) end
	RetailState(frame).legacySlider = true
end

function WSkin:HandleColorSwatch(frame, size)
	if not frame or RetailState(frame).legacyColorSwatch then return end
	local texture = frame.GetNormalTexture and frame:GetNormalTexture()
	StripTextures(frame)
	CreateBackdrop(frame, "Default")
	frame.backdrop:SetFrameLevel(frame:GetFrameLevel())
	if size then Size(frame, size) end
	if texture then
		texture:SetTexture(blankTex)
		SetInside(texture, frame.backdrop)
		texture:SetAlpha(1)
	end
	RetailState(frame).legacyColorSwatch = true
end

function WSkin:HandleIconSelectionFrame(frame, numIcons, buttonNameTemplate, frameNameOverride)
	if not frame or RetailState(frame).legacyIconSelection then return end
	local frameName = frameNameOverride or (frame.GetName and frame:GetName())
	if not frameName then return end
	local scrollFrame = _G[frameName .. "ScrollFrame"]
	local editBox = _G[frameName .. "EditBox"]
	local okayButton = _G[frameName .. "OkayButton"] or _G[frameName .. "Okay"]
	local cancelButton = _G[frameName .. "CancelButton"] or _G[frameName .. "Cancel"]

	StripTextures(frame)
	if scrollFrame then StripTextures(scrollFrame) end
	if editBox and editBox.DisableDrawLayer then editBox:DisableDrawLayer("BACKGROUND") end
	CreateBackdrop(frame, "Transparent")
	Point(frame.backdrop, "TOPLEFT", frame, "TOPLEFT", 10, -12)
	if cancelButton then Point(frame.backdrop, "BOTTOMRIGHT", cancelButton, "BOTTOMRIGHT", 8, -8) end
	self:HandleButton(okayButton)
	self:HandleButton(cancelButton)
	self:HandleEditBox(editBox)

	for i = 1, (numIcons or 0) do
		local button = _G[buttonNameTemplate .. i]
		local iconName = button and button.GetName and button:GetName()
		local icon = iconName and _G[iconName .. "Icon"]
		if button then
			StripTextures(button)
			SetTemplate(button, "Default")
			StyleButton(button, nil, true)
			if icon then
				SetInside(icon)
				icon:SetTexCoord(unpack(WSkin.TexCoords))
			end
		end
	end
	RetailState(frame).legacyIconSelection = true
end

function WSkin:HandleButtonHighlight(frame, r, g, b, a)
	if not frame then return end
	if not r then r = 0.9 end
	if not g then g = 0.9 end
	if not b then b = 0.9 end
	if not a then a = 0.35 end

	local highlightTexture

	if frame.SetHighlightTexture then
		highlightTexture = frame:GetHighlightTexture()
		if not highlightTexture then
			highlightTexture = frame:CreateTexture(nil, "HIGHLIGHT")
			frame:SetHighlightTexture(highlightTexture)
		end
		highlightTexture:SetAllPoints(frame)
	elseif frame.SetTexture then
		highlightTexture = frame
		if frame.GetParent and frame:GetParent() then
			frame:SetAllPoints(frame:GetParent())
		end
	elseif frame.HighlightTexture then
		highlightTexture = frame.HighlightTexture
	else
		highlightTexture = frame:CreateTexture(nil, "HIGHLIGHT")
		highlightTexture:SetAllPoints(frame)
		frame.HighlightTexture = highlightTexture
	end

	if highlightTexture then
		highlightTexture:SetTexture(1, 1, 1, a)
		highlightTexture:SetVertexColor(r, g, b, a)
	end
end
