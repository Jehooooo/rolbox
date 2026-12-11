--!strict
-- TacticalUIKit.luau
-- Realistic AAA Military Hardware UI Kit (100% native Roblox UI, zero neon-slop styling).
-- Builds machined anodized steel plates, recessed 3D bevel borders, corner hex-rivets,
-- stamped MIL-STD serial stencils, segmented recessed progress gauges, and physical push-switches.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local TacticalUIKit = {}

export type UITheme = {
	Id: string,
	Name: string,
	Rarity: string,
	Surface: Color3,
	SurfaceDark: Color3,
	Border: Color3,
	Accent: Color3,
	TextPrimary: Color3,
}

export type ChassisOptions = {
	Rivets: boolean?,
	Diode: boolean?,
	EtchLines: boolean?,
	Stencil: string?,
	AccentTrim: boolean?,
	CornerRadius: number?,
}

export type ChassisHandle = {
	Panel: GuiObject,
	Stroke: UIStroke?,
	TopAccent: Frame?,
	DiodeCore: Frame?,
	StencilLabel: TextLabel?,
	Rivets: { Frame },
	InnerStroke: UIStroke?,
	ApplyTheme: (self: ChassisHandle, theme: UITheme) -> (),
}

local DEFAULT_THEME: UITheme = {
	Id = "TacticalCharcoal",
	Name = "Milled Gunmetal Steel",
	Rarity = "Common",
	Surface = Color3.fromRGB(26, 29, 33),
	SurfaceDark = Color3.fromRGB(18, 20, 23),
	Border = Color3.fromRGB(84, 91, 100),
	Accent = Color3.fromRGB(204, 168, 92),
	TextPrimary = Color3.fromRGB(232, 236, 240),
}

function TacticalUIKit.GetTheme(themeId: string?): UITheme
	if typeof(themeId) == "string" and themeId ~= "" then
		for _, t in ipairs(GameConfig.UIThemes or {}) do
			if t.Id == themeId then
				return t
			end
		end
	end
	if GameConfig.UIThemes and GameConfig.UIThemes[1] then
		return GameConfig.UIThemes[1]
	end
	return DEFAULT_THEME
end

local function lerpColor(a: Color3, b: Color3, t: number): Color3
	return a:Lerp(b, math.clamp(t, 0, 1))
end

-- Ensures brushed directional metallic sheen on any panel (never flat solid color!)
function TacticalUIKit.ApplyBrushedMetal(inst: GuiObject, strength: number?)
	local existing = inst:FindFirstChild("TacticalMetalGrad")
	if existing and existing:IsA("UIGradient") then
		existing:Destroy()
	end
	local s = strength or 1.0
	local hi = Color3.fromRGB(255, 255, 255)
	local mid = Color3.fromRGB(math.floor(236 - 10 * s), math.floor(239 - 10 * s), math.floor(243 - 10 * s))
	local lo = Color3.fromRGB(math.floor(194 - 16 * s), math.floor(198 - 16 * s), math.floor(204 - 16 * s))

	local grad = Instance.new("UIGradient")
	grad.Name = "TacticalMetalGrad"
	grad.Rotation = 90
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, hi),
		ColorSequenceKeypoint.new(0.42, mid),
		ColorSequenceKeypoint.new(1.0, lo),
	})
	grad.Parent = inst
end

-- Adds machined 3D anodized steel chassis with recessed bevel, corner hex-rivets,
-- etched panel seam, muted metallic accent inlay, and optional MIL-STD stencil + diode.
function TacticalUIKit.ApplyChassis(panel: GuiObject, opts: ChassisOptions?): ChassisHandle
	local cfg: ChassisOptions = opts or {}
	local radius = cfg.CornerRadius or 5
	local baseZ = math.max(1, panel.ZIndex)

	-- Clean any legacy neon brackets or old accents
	for _, oldName in ipairs({ "HardwareTopAccent", "TelemetryLED", "TacticalInnerBevel", "TacticalTopCatchlight", "TacticalStencil" }) do
		local old = panel:FindFirstChild(oldName)
		if old then old:Destroy() end
	end
	for i = 1, 4 do
		local oh = panel:FindFirstChild("TacBracketH_" .. tostring(i))
		if oh then oh:Destroy() end
		local ov = panel:FindFirstChild("TacBracketV_" .. tostring(i))
		if ov then ov:Destroy() end
		local orv = panel:FindFirstChild("TacticalRivet_" .. tostring(i))
		if orv then orv:Destroy() end
	end

	-- 1. Directional brushed gunmetal gradient
	TacticalUIKit.ApplyBrushedMetal(panel, 1.0)

	-- 2. Primary machined outer border
	local outerStroke = panel:FindFirstChildOfClass("UIStroke")
	if not outerStroke then
		outerStroke = Instance.new("UIStroke")
		outerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		outerStroke.Parent = panel
	end
	outerStroke.Thickness = 1.2
	outerStroke.Transparency = 0.14

	-- 3. Recessed 3D Inner Bevel (top highlight fading into bottom milled shadow!)
	local innerBevel = Instance.new("Frame")
	innerBevel.Name = "TacticalInnerBevel"
	innerBevel.Position = UDim2.fromOffset(1, 1)
	innerBevel.Size = UDim2.new(1, -2, 1, -2)
	innerBevel.BackgroundTransparency = 1
	innerBevel.BorderSizePixel = 0
	innerBevel.ZIndex = baseZ + 2
	innerBevel.Parent = panel
	local ibCorner = Instance.new("UICorner")
	ibCorner.CornerRadius = UDim.new(0, math.max(2, radius - 1))
	ibCorner.Parent = innerBevel

	local innerStroke = Instance.new("UIStroke")
	innerStroke.Name = "BevelStroke"
	innerStroke.Color = Color3.fromRGB(220, 226, 234)
	innerStroke.Thickness = 1
	innerStroke.Transparency = 0.78
	innerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	innerStroke.Parent = innerBevel

	local bevelGrad = Instance.new("UIGradient")
	bevelGrad.Rotation = 90
	bevelGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(110, 116, 124)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(14, 16, 20)),
	})
	bevelGrad.Parent = innerStroke

	-- 4. Subtle top edge catchlight (physical aluminum edge reflection)
	local catchlight = Instance.new("Frame")
	catchlight.Name = "TacticalTopCatchlight"
	catchlight.Position = UDim2.new(0, 6, 0, 0)
	catchlight.Size = UDim2.new(1, -12, 0, 1)
	catchlight.BackgroundColor3 = Color3.fromRGB(238, 242, 248)
	catchlight.BackgroundTransparency = 0.80
	catchlight.BorderSizePixel = 0
	catchlight.ZIndex = baseZ + 3
	catchlight.Parent = panel

	-- 5. Muted metallic top inlay trim (replaces bright neon strip with subtle matte anodized band!)
	local topAccent: Frame? = nil
	if cfg.AccentTrim ~= false then
		local bar = Instance.new("Frame")
		bar.Name = "HardwareTopAccent"
		bar.Position = UDim2.new(0, 12, 0, 1)
		bar.Size = UDim2.new(1, -24, 0, 2)
		bar.BackgroundColor3 = DEFAULT_THEME.Accent
		bar.BackgroundTransparency = 0.30
		bar.BorderSizePixel = 0
		bar.ZIndex = baseZ + 4
		bar.Parent = panel
		local barGrad = Instance.new("UIGradient")
		barGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.85),
			NumberSequenceKeypoint.new(0.18, 0.10),
			NumberSequenceKeypoint.new(0.82, 0.10),
			NumberSequenceKeypoint.new(1, 0.85),
		})
		barGrad.Parent = bar
		topAccent = bar
	end

	-- 6. Machined 4-Corner Hex-Screws / Steel Rivets (tactile military hardware, NOT neon brackets!)
	local rivets: { Frame } = {}
	if cfg.Rivets then
		local corners = {
			{ ax = 0, ay = 0, x = 0, ox = 4, y = 0, oy = 4 },
			{ ax = 1, ay = 0, x = 1, ox = -4, y = 0, oy = 4 },
			{ ax = 0, ay = 1, x = 0, ox = 4, y = 1, oy = -4 },
			{ ax = 1, ay = 1, x = 1, ox = -4, y = 1, oy = -4 },
		}
		for idx, c in ipairs(corners) do
			local sock = Instance.new("Frame")
			sock.Name = "TacticalRivet_" .. tostring(idx)
			sock.AnchorPoint = Vector2.new(c.ax, c.ay)
			sock.Position = UDim2.new(c.x, c.ox, c.y, c.oy)
			sock.Size = UDim2.fromOffset(4, 4)
			sock.BackgroundColor3 = Color3.fromRGB(14, 16, 19)
			sock.BackgroundTransparency = 0.15
			sock.BorderSizePixel = 0
			sock.ZIndex = baseZ + 6
			sock.Parent = panel
			local sc = Instance.new("UICorner")
			sc.CornerRadius = UDim.new(1, 0)
			sc.Parent = sock

			local head = Instance.new("Frame")
			head.Name = "RivetHead"
			head.AnchorPoint = Vector2.new(0.5, 0.5)
			head.Position = UDim2.fromScale(0.5, 0.5)
			head.Size = UDim2.fromOffset(2, 2)
			head.BackgroundColor3 = Color3.fromRGB(118, 126, 136)
			head.BackgroundTransparency = 0.25
			head.BorderSizePixel = 0
			head.ZIndex = baseZ + 7
			head.Parent = sock
			local hc = Instance.new("UICorner")
			hc.CornerRadius = UDim.new(1, 0)
			hc.Parent = head

			table.insert(rivets, head)
		end
	end

	-- 7. Subtle Etched Steel Seam Hairlines (micro hardware paneling)
	if cfg.EtchLines then
		for idx, yScale in ipairs({ 0.34, 0.68 }) do
			local seam = Instance.new("Frame")
			seam.Name = "PlateSeam_" .. tostring(idx)
			seam.Position = UDim2.new(0, 8, yScale, 0)
			seam.Size = UDim2.new(1, -16, 0, 1)
			seam.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
			seam.BackgroundTransparency = 0.93
			seam.BorderSizePixel = 0
			seam.ZIndex = baseZ + 1
			seam.Parent = panel
		end
	end

	-- 8. Recessed Physical Status Diode (muted realistic hardware LED inside dark bezel)
	local diodeCore: Frame? = nil
	if cfg.Diode then
		local housing = Instance.new("Frame")
		housing.Name = "TelemetryLED"
		housing.AnchorPoint = Vector2.new(1, 0)
		housing.Position = UDim2.new(1, -12, 0, 5)
		housing.Size = UDim2.fromOffset(7, 7)
		housing.BackgroundColor3 = Color3.fromRGB(12, 14, 16)
		housing.BorderSizePixel = 0
		housing.ZIndex = baseZ + 7
		housing.Parent = panel
		local hCor = Instance.new("UICorner")
		hCor.CornerRadius = UDim.new(1, 0)
		hCor.Parent = housing
		local hStr = Instance.new("UIStroke")
		hStr.Color = Color3.fromRGB(82, 88, 96)
		hStr.Thickness = 1
		hStr.Transparency = 0.45
		hStr.Parent = housing

		local core = Instance.new("Frame")
		core.Name = "DiodeCore"
		core.AnchorPoint = Vector2.new(0.5, 0.5)
		core.Position = UDim2.fromScale(0.5, 0.5)
		core.Size = UDim2.fromOffset(3, 3)
		core.BackgroundColor3 = DEFAULT_THEME.Accent
		core.BackgroundTransparency = 0.15
		core.BorderSizePixel = 0
		core.ZIndex = baseZ + 8
		core.Parent = housing
		local cCor = Instance.new("UICorner")
		cCor.CornerRadius = UDim.new(1, 0)
		cCor.Parent = core
		diodeCore = core
	end

	-- 9. Optional Stamped Military Serial Code (e.g. "MIL-STD-810G // TAC-CMD")
	local stencilLbl: TextLabel? = nil
	if cfg.Stencil and cfg.Stencil ~= "" then
		local lbl = Instance.new("TextLabel")
		lbl.Name = "TacticalStencil"
		lbl.AnchorPoint = Vector2.new(1, 1)
		lbl.Position = UDim2.new(1, -10, 1, -2)
		lbl.Size = UDim2.fromOffset(140, 10)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.Code
		lbl.Text = cfg.Stencil
		lbl.TextColor3 = Color3.fromRGB(156, 164, 174)
		lbl.TextTransparency = 0.48
		lbl.TextSize = 8
		lbl.TextXAlignment = Enum.TextXAlignment.Right
		lbl.ZIndex = baseZ + 6
		lbl.Parent = panel
		stencilLbl = lbl
	end

	local handle: ChassisHandle
	handle = {
		Panel = panel,
		Stroke = outerStroke,
		TopAccent = topAccent,
		DiodeCore = diodeCore,
		StencilLabel = stencilLbl,
		Rivets = rivets,
		InnerStroke = innerStroke,
		ApplyTheme = function(self: ChassisHandle, theme: UITheme)
			if self.Panel and self.Panel.Parent then
				self.Panel.BackgroundColor3 = theme.Surface
			end
			if self.Stroke and self.Stroke.Parent then
				self.Stroke.Color = theme.Border
			end
			if self.TopAccent and self.TopAccent.Parent then
				self.TopAccent.BackgroundColor3 = theme.Accent
			end
			if self.DiodeCore and self.DiodeCore.Parent then
				self.DiodeCore.BackgroundColor3 = theme.Accent
			end
			if self.StencilLabel and self.StencilLabel.Parent then
				self.StencilLabel.TextColor3 = lerpColor(theme.TextPrimary, theme.Border, 0.55)
			end
			local rivetCol = lerpColor(theme.Border, Color3.fromRGB(190, 196, 204), 0.35)
			for _, r in ipairs(self.Rivets) do
				if r.Parent then
					r.BackgroundColor3 = rivetCol
				end
			end
		end,
	}

	return handle
end

-- Turns any flat progress bar into a recessed milled military gauge with segment tick-marks!
function TacticalUIKit.ApplyRecessedBar(barBg: GuiObject, barFill: GuiObject?, tickCount: number?)
	local baseZ = math.max(1, barBg.ZIndex)
	local s = barBg:FindFirstChildOfClass("UIStroke")
	if not s then
		s = Instance.new("UIStroke")
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.Parent = barBg
	end
	s.Color = Color3.fromRGB(10, 12, 14)
	s.Thickness = 1.2
	s.Transparency = 0.25

	-- Recessed top inner shadow inside gauge trough
	if not barBg:FindFirstChild("RecessedTopShadow") then
		local sh = Instance.new("Frame")
		sh.Name = "RecessedTopShadow"
		sh.Position = UDim2.new(0, 0, 0, 0)
		sh.Size = UDim2.new(1, 0, 0, 2)
		sh.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
		sh.BackgroundTransparency = 0.65
		sh.BorderSizePixel = 0
		sh.ZIndex = baseZ + 3
		sh.Parent = barBg
	end

	-- Subtle metallic vertical sheen on fill bar
	if barFill and not barFill:FindFirstChild("GaugeFillGrad") then
		local fg = Instance.new("UIGradient")
		fg.Name = "GaugeFillGrad"
		fg.Rotation = 90
		fg.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(224, 228, 232)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(168, 174, 180)),
		})
		fg.Parent = barFill
	end

	-- Milled segment divider ticks (e.g., 3 ticks -> 25% / 50% / 75% markings)
	local ticks = tickCount or 3
	if ticks > 0 then
		for i = 1, ticks do
			local tickName = "GaugeTick_" .. tostring(i)
			if not barBg:FindFirstChild(tickName) then
				local tk = Instance.new("Frame")
				tk.Name = tickName
				tk.AnchorPoint = Vector2.new(0.5, 0)
				tk.Position = UDim2.fromScale(i / (ticks + 1), 0)
				tk.Size = UDim2.new(0, 1, 1, 0)
				tk.BackgroundColor3 = Color3.fromRGB(10, 12, 15)
				tk.BackgroundTransparency = 0.52
				tk.BorderSizePixel = 0
				tk.ZIndex = baseZ + 4
				tk.Parent = barBg
			end
		end
	end
end

-- Turns a flat Roblox TextButton into a physical machined military push-switch!
function TacticalUIKit.ApplyTacticalButton(btn: GuiObject, borderCol: Color3?)
	local baseZ = math.max(1, btn.ZIndex)
	TacticalUIKit.ApplyBrushedMetal(btn, 0.85)

	local stroke = btn:FindFirstChildOfClass("UIStroke")
	if not stroke then
		stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = btn
	end
	stroke.Color = borderCol or Color3.fromRGB(92, 100, 110)
	stroke.Thickness = 1
	stroke.Transparency = 0.25

	if not btn:FindFirstChild("BtnTopRim") then
		local topRim = Instance.new("Frame")
		topRim.Name = "BtnTopRim"
		topRim.Position = UDim2.new(0, 3, 0, 0)
		topRim.Size = UDim2.new(1, -6, 0, 1)
		topRim.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		topRim.BackgroundTransparency = 0.78
		topRim.BorderSizePixel = 0
		topRim.ZIndex = baseZ + 2
		topRim.Parent = btn
	end

	if not btn:FindFirstChild("BtnBottomLip") then
		local botLip = Instance.new("Frame")
		botLip.Name = "BtnBottomLip"
		botLip.AnchorPoint = Vector2.new(0, 1)
		botLip.Position = UDim2.new(0, 2, 1, 0)
		botLip.Size = UDim2.new(1, -4, 0, 2)
		botLip.BackgroundColor3 = Color3.fromRGB(8, 10, 12)
		botLip.BackgroundTransparency = 0.45
		botLip.BorderSizePixel = 0
		botLip.ZIndex = baseZ + 2
		botLip.Parent = btn
	end
end

-- Tactile beveled plate finish for inventory/shop/draft item cards
function TacticalUIKit.ApplyCardPlate(card: GuiObject, accentCol: Color3?)
	local baseZ = math.max(1, card.ZIndex)
	TacticalUIKit.ApplyBrushedMetal(card, 0.75)

	if not card:FindFirstChild("CardTopBevel") then
		local top = Instance.new("Frame")
		top.Name = "CardTopBevel"
		top.Position = UDim2.new(0, 5, 0, 0)
		top.Size = UDim2.new(1, -10, 0, 1)
		top.BackgroundColor3 = accentCol and lerpColor(accentCol, Color3.fromRGB(220, 224, 230), 0.55) or Color3.fromRGB(210, 216, 224)
		top.BackgroundTransparency = 0.72
		top.BorderSizePixel = 0
		top.ZIndex = baseZ + 2
		top.Parent = card
	end
end

return TacticalUIKit
