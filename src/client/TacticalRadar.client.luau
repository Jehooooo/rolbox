--!strict
-- TacticalRadar.client.luau
-- Zero-allocation 10 Hz Top-Right Tactical Minimap Radar ([M] toggle).
-- Features:
--   * Camera-relative rotation ("UP" is always where you aim) + N/S/E/W compass ring
--   * Pooled 28 hostiles, pulsing Campaign Boss diamond, Power Core diamond,
--     Black Market Hatch marker, and active World Event beacon
--   * Automatic 210-stud wide-sweep boost whenever [V] Tactical Scanner pulses

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(shared:WaitForChild("GameConfig"))
local TacticalUIKit = require(shared:WaitForChild("TacticalUIKit"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local scannerPulseRemote = remotes:WaitForChild("TacticalScannerPulse") :: RemoteEvent

local MODAL_ATTRIBUTES = { "ShopOpen", "DefenseUIOpen", "BlackMarketOpen", "UpgradeDraftOpen", "LoadoutOpen", "NoteOpen", "ZombieCodexOpen", "RewardsHubOpen" }
local function isAnyModalOpen(): boolean
	for _, attr in ipairs(MODAL_ATTRIBUTES) do
		if localPlayer:GetAttribute(attr) == true then
			return true
		end
	end
	return false
end

local RADAR_SIZE = 142
local RADAR_RADIUS = 62 -- usable pixel radius inside the circular scope
local BASE_RANGE_STUDS = 95
local SCANNER_RANGE_STUDS = 210
local MAX_ZOMBIE_DOTS = 28

local radarVisible = true
local scannerBoostUntil = 0
localPlayer:SetAttribute("RadarVisible", true)

local gui = Instance.new("ScreenGui")
gui.Name = "TacticalRadarGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 16
gui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = gui

local function updateResponsiveScale()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then return end
	uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.72, 1.06)
end
updateResponsiveScale()
task.spawn(function()
	local cam = Workspace.CurrentCamera
	if cam then cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale) end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local nc = Workspace.CurrentCamera
		if nc then
			updateResponsiveScale()
			nc:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
		end
	end)
end)

-- Container frame in Top-Right corner
local rootFrame = Instance.new("Frame")
rootFrame.Name = "RadarContainer"
rootFrame.AnchorPoint = Vector2.new(1, 0)
rootFrame.Position = UDim2.new(1, -16, 0, 14)
rootFrame.Size = UDim2.fromOffset(RADAR_SIZE, RADAR_SIZE + 22)
rootFrame.BackgroundTransparency = 1
rootFrame.Parent = gui

-- Circular matte military radar scope housing (anodized steel bezel, zero neon!)
local scope = Instance.new("Frame")
scope.Name = "RadarScope"
scope.Size = UDim2.fromOffset(RADAR_SIZE, RADAR_SIZE)
scope.BackgroundColor3 = Color3.fromRGB(16, 19, 21)
scope.BackgroundTransparency = 0.08
scope.BorderSizePixel = 0
scope.ClipsDescendants = true
scope.Parent = rootFrame
TacticalUIKit.ApplyBrushedMetal(scope, 0.7)
local scopeCorner = Instance.new("UICorner")
scopeCorner.CornerRadius = UDim.new(1, 0)
scopeCorner.Parent = scope
local scopeStroke = Instance.new("UIStroke")
scopeStroke.Color = Color3.fromRGB(84, 91, 100)
scopeStroke.Thickness = 2.0
scopeStroke.Transparency = 0.12
scopeStroke.Parent = scope

-- Subtle recessed inner ring bezel
local innerRing = Instance.new("Frame")
innerRing.Name = "RadarInnerBezel"
innerRing.AnchorPoint = Vector2.new(0.5, 0.5)
innerRing.Position = UDim2.fromScale(0.5, 0.5)
innerRing.Size = UDim2.new(1, -6, 1, -6)
innerRing.BackgroundTransparency = 1
innerRing.Parent = scope
local irc = Instance.new("UICorner"); irc.CornerRadius = UDim.new(1, 0); irc.Parent = innerRing
local irs = Instance.new("UIStroke"); irs.Color = Color3.fromRGB(190, 198, 206); irs.Thickness = 1; irs.Transparency = 0.82; irs.Parent = innerRing

-- Subtle concentric range rings + crosshairs (muted etched reticle lines)
local rangeRingStrokes: { UIStroke } = {}
for _, frac in ipairs({ 0.36, 0.70 }) do
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(frac, frac)
	ring.BackgroundTransparency = 1
	ring.Parent = scope
	local rc = Instance.new("UICorner")
	rc.CornerRadius = UDim.new(1, 0)
	rc.Parent = ring
	local rs = Instance.new("UIStroke")
	rs.Color = Color3.fromRGB(96, 108, 114)
	rs.Thickness = 1
	rs.Transparency = 0.62
	rs.Parent = ring
	table.insert(rangeRingStrokes, rs)
end

local crossH = Instance.new("Frame")
crossH.AnchorPoint = Vector2.new(0.5, 0.5)
crossH.Position = UDim2.fromScale(0.5, 0.5)
crossH.Size = UDim2.new(0.92, 0, 0, 1)
crossH.BackgroundColor3 = Color3.fromRGB(96, 108, 114)
crossH.BackgroundTransparency = 0.68
crossH.BorderSizePixel = 0
crossH.Parent = scope

local crossV = Instance.new("Frame")
crossV.AnchorPoint = Vector2.new(0.5, 0.5)
crossV.Position = UDim2.fromScale(0.5, 0.5)
crossV.Size = UDim2.new(0, 1, 0.92, 0)
crossV.BackgroundColor3 = Color3.fromRGB(96, 108, 114)
crossV.BackgroundTransparency = 0.68
crossV.BorderSizePixel = 0
crossV.Parent = scope

-- Rotating radar sweep arm
local sweepPivot = Instance.new("Frame")
sweepPivot.Name = "SweepPivot"
sweepPivot.AnchorPoint = Vector2.new(0.5, 0.5)
sweepPivot.Position = UDim2.fromScale(0.5, 0.5)
sweepPivot.Size = UDim2.fromScale(1, 1)
sweepPivot.BackgroundTransparency = 1
sweepPivot.ZIndex = 2
sweepPivot.Parent = scope

local sweepLine = Instance.new("Frame")
sweepLine.AnchorPoint = Vector2.new(0.5, 1)
sweepLine.Position = UDim2.fromScale(0.5, 0.5)
sweepLine.Size = UDim2.new(0, 2, 0.48, 0)
sweepLine.BackgroundColor3 = Color3.fromRGB(204, 168, 92)
sweepLine.BackgroundTransparency = 0.58
sweepLine.BorderSizePixel = 0
sweepLine.Parent = sweepPivot

-- Compass labels (N / S / E / W) rotating with camera yaw
local compassDefs = {
	{ Key = "N", Dir = Vector3.new(0, 0, -1), Col = Color3.fromRGB(255, 126, 118) },
	{ Key = "S", Dir = Vector3.new(0, 0, 1), Col = Color3.fromRGB(168, 186, 196) },
	{ Key = "E", Dir = Vector3.new(1, 0, 0), Col = Color3.fromRGB(168, 186, 196) },
	{ Key = "W", Dir = Vector3.new(-1, 0, 0), Col = Color3.fromRGB(168, 186, 196) },
}
local compassLabels: { { Label: TextLabel, Dir: Vector3 } } = {}
for _, cd in ipairs(compassDefs) do
	local lbl = Instance.new("TextLabel")
	lbl.AnchorPoint = Vector2.new(0.5, 0.5)
	lbl.Size = UDim2.fromOffset(14, 14)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = cd.Key
	lbl.TextColor3 = cd.Col
	lbl.TextSize = 9
	lbl.ZIndex = 6
	lbl.Parent = scope
	table.insert(compassLabels, { Label = lbl, Dir = cd.Dir })
end

-- Helper to create pooled blips
local function makeBlip(name: string, sizePx: number, color: Color3, round: boolean, zIdx: number, rotDeg: number?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	f.Size = UDim2.fromOffset(sizePx, sizePx)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Rotation = rotDeg or 0
	f.Visible = false
	f.ZIndex = zIdx
	f.Parent = scope
	if round then
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(1, 0)
		c.Parent = f
	end
	return f
end

-- Pre-allocated static objective blips
local coreBlip = makeBlip("CoreBlip", 8, Color3.fromRGB(64, 232, 255), false, 5, 45)
local coreStroke = Instance.new("UIStroke")
coreStroke.Color = Color3.fromRGB(220, 252, 255)
coreStroke.Thickness = 1
coreStroke.Parent = coreBlip

local hatchBlip = makeBlip("BlackMarketBlip", 7, Color3.fromRGB(204, 86, 255), false, 5, 45)
local eventBlip = makeBlip("WorldEventBlip", 9, Color3.fromRGB(255, 208, 62), false, 6, 45)
local eventStroke = Instance.new("UIStroke")
eventStroke.Color = Color3.fromRGB(255, 250, 220)
eventStroke.Thickness = 1.2
eventStroke.Parent = eventBlip

local bossBlip = makeBlip("BossBlip", 11, Color3.fromRGB(255, 68, 108), false, 7, 45)
local bossStroke = Instance.new("UIStroke")
bossStroke.Color = Color3.fromRGB(255, 222, 86)
bossStroke.Thickness = 1.5
bossStroke.Parent = bossBlip

-- Pre-allocated pool of 28 hostile dots (zero runtime allocations!)
local zombieBlips: { Frame } = {}
for i = 1, MAX_ZOMBIE_DOTS do
	table.insert(zombieBlips, makeBlip("Z_" .. tostring(i), 5, Color3.fromRGB(255, 76, 76), true, 4, 0))
end

-- Pre-allocated pool of up to 8 teammate dots
local allyBlips: { Frame } = {}
for i = 1, 8 do
	table.insert(allyBlips, makeBlip("Ally_" .. tostring(i), 6, Color3.fromRGB(82, 242, 152), true, 5, 0))
end

-- Pre-allocated pool of up to 5 Field Power-Up drop stars
local powerupBlips: { Frame } = {}
for i = 1, 5 do
	local pb = makeBlip("PU_" .. tostring(i), 7, Color3.fromRGB(255, 224, 76), false, 6, 45)
	table.insert(powerupBlips, pb)
end

local themeBorderColor = Color3.fromRGB(84, 91, 100)
local themeAccentColor = Color3.fromRGB(204, 168, 92)

-- Center player chevron (pointing UP = camera look direction)
local playerDot = makeBlip("PlayerCenter", 7, Color3.fromRGB(236, 240, 244), false, 8, 45)
playerDot.Visible = true
local playerStroke = Instance.new("UIStroke")
playerStroke.Color = Color3.fromRGB(204, 168, 92)
playerStroke.Thickness = 1.2
playerStroke.Parent = playerDot

-- Bottom compact machined footer strip
local footerBtn = Instance.new("TextButton")
footerBtn.Name = "RadarFooter"
footerBtn.AnchorPoint = Vector2.new(0.5, 1)
footerBtn.Position = UDim2.new(0.5, 0, 1, 0)
footerBtn.Size = UDim2.fromOffset(RADAR_SIZE - 8, 18)
footerBtn.BackgroundColor3 = Color3.fromRGB(26, 29, 33)
footerBtn.BackgroundTransparency = 0.08
footerBtn.BorderSizePixel = 0
footerBtn.Font = Enum.Font.Code
footerBtn.Text = "RADAR 95m • [M]"
footerBtn.TextColor3 = Color3.fromRGB(204, 168, 92)
footerBtn.TextSize = 10
footerBtn.AutoButtonColor = false
footerBtn.Parent = rootFrame
local footerCorner = Instance.new("UICorner")
footerCorner.CornerRadius = UDim.new(0, 4)
footerCorner.Parent = footerBtn
TacticalUIKit.ApplyTacticalButton(footerBtn, Color3.fromRGB(84, 91, 100))
local footerStroke = footerBtn:FindFirstChildOfClass("UIStroke") :: UIStroke

-- Mini restore pill shown only when radar is collapsed via [M]
local collapsedBtn = Instance.new("TextButton")
collapsedBtn.Name = "RadarCollapsedPill"
collapsedBtn.AnchorPoint = Vector2.new(1, 0)
collapsedBtn.Position = UDim2.new(1, -16, 0, 14)
collapsedBtn.Size = UDim2.fromOffset(92, 22)
collapsedBtn.BackgroundColor3 = Color3.fromRGB(26, 29, 33)
collapsedBtn.BackgroundTransparency = 0.08
collapsedBtn.BorderSizePixel = 0
collapsedBtn.Font = Enum.Font.Code
collapsedBtn.Text = "RADAR [M]"
collapsedBtn.TextColor3 = Color3.fromRGB(204, 168, 92)
collapsedBtn.TextSize = 10
collapsedBtn.Visible = false
collapsedBtn.Parent = gui
local colCorner = Instance.new("UICorner")
colCorner.CornerRadius = UDim.new(0, 4)
colCorner.Parent = collapsedBtn
TacticalUIKit.ApplyTacticalButton(collapsedBtn, Color3.fromRGB(84, 91, 100))
local colStroke = collapsedBtn:FindFirstChildOfClass("UIStroke") :: UIStroke

local function applyRadarTheme(themeId: string)
	local t = TacticalUIKit.GetTheme(themeId)
	scope.BackgroundColor3 = t.SurfaceDark
	themeBorderColor = t.Border
	themeAccentColor = t.Accent
	scopeStroke.Color = t.Border
	sweepLine.BackgroundColor3 = t.Accent
	playerStroke.Color = t.Accent
	crossH.BackgroundColor3 = t.Border
	crossV.BackgroundColor3 = t.Border
	for _, rs in ipairs(rangeRingStrokes) do
		rs.Color = t.Border
	end
	footerBtn.BackgroundColor3 = t.Surface
	footerBtn.TextColor3 = t.Accent
	if footerStroke then footerStroke.Color = t.Border end
	collapsedBtn.BackgroundColor3 = t.Surface
	collapsedBtn.TextColor3 = t.Accent
	if colStroke then colStroke.Color = t.Border end
end
localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then applyRadarTheme(tid) end
end)
local initRadarTheme = localPlayer:GetAttribute("EquippedUITheme")
if typeof(initRadarTheme) == "string" and initRadarTheme ~= "" then
	applyRadarTheme(initRadarTheme)
else
	applyRadarTheme("EmeraldArcade")
end

local function setRadarVisible(vis: boolean)
	radarVisible = vis
	rootFrame.Visible = vis
	collapsedBtn.Visible = not vis
	localPlayer:SetAttribute("RadarVisible", vis)
end

footerBtn.MouseButton1Click:Connect(function()
	setRadarVisible(false)
end)
collapsedBtn.MouseButton1Click:Connect(function()
	setRadarVisible(true)
end)

UserInputService.InputBegan:Connect(function(input, gp)
	if gp or isAnyModalOpen() then
		return
	end
	if input.KeyCode == Enum.KeyCode.M then
		setRadarVisible(not radarVisible)
	end
end)

-- Boost radar range when [V] Tactical Scanner activates!
scannerPulseRemote.OnClientEvent:Connect(function(payload)
	local dur = (typeof(payload) == "table" and tonumber(payload.Duration)) or 12
	scannerBoostUntil = math.max(scannerBoostUntil, os.clock() + dur)
	scopeStroke.Color = Color3.fromRGB(255, 212, 68)
	TweenService:Create(scopeStroke, TweenInfo.new(0.4), { Thickness = 2.6 }):Play()
end)

-- Project world offset onto camera-relative radar pixels (clamped to rim for objectives)
local function projectToRadar(worldPos: Vector3, origin: Vector3, rightVec: Vector3, fwdVec: Vector3, maxRange: number, clampEdge: boolean): (boolean, number, number)
	local delta = worldPos - origin
	local dx = delta.X * rightVec.X + delta.Z * rightVec.Z
	local dz = delta.X * fwdVec.X + delta.Z * fwdVec.Z
	local dist = math.sqrt(dx * dx + dz * dz)
	if dist > maxRange then
		if not clampEdge then
			return false, 0, 0
		end
		local scale = RADAR_RADIUS / dist
		return true, dx * scale, -dz * scale
	end
	local pxScale = RADAR_RADIUS / maxRange
	return true, dx * pxScale, -dz * pxScale
end

local function findWorldEventPosition(): Vector3?
	local evFolder = Workspace:FindFirstChild("WorldEvents")
	if not evFolder then
		return nil
	end
	for _, child in ipairs(evFolder:GetChildren()) do
		if child:IsA("Model") then
			local ok, pivot = pcall(function() return child:GetPivot() end)
			if ok and pivot then
				return pivot.Position
			end
		elseif child:IsA("BasePart") then
			return child.Position
		end
	end
	return nil
end

local accum = 0
local sweepAngle = 0
RunService.Heartbeat:Connect(function(dt)
	if not radarVisible then
		return
	end
	-- Smooth radar sweep rotation every frame (cheap single property write)
	sweepAngle = (sweepAngle + dt * 115) % 360
	sweepPivot.Rotation = sweepAngle

	accum += dt
	if accum < 0.10 then
		return
	end
	accum = 0

	local char = localPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local cam = Workspace.CurrentCamera
	if not root or not root:IsA("BasePart") or not cam then
		return
	end

	local now = os.clock()
	local isScannerBoost = now < scannerBoostUntil
	local maxRange = isScannerBoost and SCANNER_RANGE_STUDS or BASE_RANGE_STUDS
	if isScannerBoost then
		footerBtn.Text = string.format("SCANNER %dm • [M]", maxRange)
		footerBtn.TextColor3 = Color3.fromRGB(255, 224, 96)
	else
		if scopeStroke.Thickness > 2.0 then
			scopeStroke.Color = themeBorderColor
			scopeStroke.Thickness = 1.8
		end
		footerBtn.Text = string.format("RADAR %dm • [M]", maxRange)
		footerBtn.TextColor3 = themeAccentColor
	end

	-- Horizontal camera forward/right basis
	local look = cam.CFrame.LookVector
	local flatFwd = Vector3.new(look.X, 0, look.Z)
	if flatFwd.Magnitude < 0.01 then
		flatFwd = Vector3.new(0, 0, -1)
	else
		flatFwd = flatFwd.Unit
	end
	local flatRight = Vector3.new(-flatFwd.Z, 0, flatFwd.X)
	local origin = root.Position

	-- Update N/S/E/W compass labels around perimeter
	local compassR = RADAR_RADIUS - 3
	for _, entry in ipairs(compassLabels) do
		local d = entry.Dir
		local rx = d.X * flatRight.X + d.Z * flatRight.Z
		local ry = d.X * flatFwd.X + d.Z * flatFwd.Z
		entry.Label.Position = UDim2.new(0.5, math.floor(rx * compassR + 0.5), 0.5, math.floor(-ry * compassR + 0.5))
	end

	-- Power Core diamond (clamped to rim so player always knows direction home!)
	local coreModel = Workspace:FindFirstChild("PowerCore")
	local corePart = coreModel and coreModel:FindFirstChild("CorePart")
	if corePart and corePart:IsA("BasePart") then
		local vis, px, py = projectToRadar(corePart.Position, origin, flatRight, flatFwd, maxRange, true)
		coreBlip.Visible = vis
		coreBlip.Position = UDim2.new(0.5, math.floor(px + 0.5), 0.5, math.floor(py + 0.5))
	else
		coreBlip.Visible = false
	end

	-- Black Market Hatch marker (dynamically locates CourtyardBlackMarketHatch!)
	local hatchVisible = (Workspace:GetAttribute("BlackMarketUnlocked") == true)
		or ((tonumber(Workspace:GetAttribute("BaseEvolutionLevel")) or 1) >= 4)
	if hatchVisible then
		local bunker = Workspace:FindFirstChild("BlackMarketBunker")
		local hatchPart = bunker and bunker:FindFirstChild("CourtyardBlackMarketHatch")
		local hatchPos = (hatchPart and hatchPart:IsA("BasePart")) and hatchPart.Position or Vector3.new(0, 0.38, 29)
		local vis, px, py = projectToRadar(hatchPos, origin, flatRight, flatFwd, maxRange, true)
		hatchBlip.Visible = vis
		hatchBlip.Position = UDim2.new(0.5, math.floor(px + 0.5), 0.5, math.floor(py + 0.5))
	else
		hatchBlip.Visible = false
	end

	-- World Event golden star
	local evPos = findWorldEventPosition()
	if evPos then
		local vis, px, py = projectToRadar(evPos, origin, flatRight, flatFwd, maxRange, true)
		eventBlip.Visible = vis
		eventBlip.Position = UDim2.new(0.5, math.floor(px + 0.5), 0.5, math.floor(py + 0.5))
	else
		eventBlip.Visible = false
	end

	-- Teammate dots
	local allyIdx = 0
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= localPlayer and p.Character then
			local aRoot = p.Character:FindFirstChild("HumanoidRootPart")
			if aRoot and aRoot:IsA("BasePart") then
				allyIdx += 1
				if allyIdx <= #allyBlips then
					local vis, px, py = projectToRadar(aRoot.Position, origin, flatRight, flatFwd, maxRange, true)
					allyBlips[allyIdx].Visible = vis
					allyBlips[allyIdx].Position = UDim2.new(0.5, math.floor(px + 0.5), 0.5, math.floor(py + 0.5))
				end
			end
		end
	end
	for i = allyIdx + 1, #allyBlips do
		allyBlips[i].Visible = false
	end

	-- Active Field Power-Up orbs on radar
	local puFolder = Workspace:FindFirstChild("PowerupDrops")
	local puIdx = 0
	if puFolder then
		for _, dm in ipairs(puFolder:GetChildren()) do
			local orb = dm:FindFirstChild("CoreOrb")
			if orb and orb:IsA("BasePart") then
				local vis, px, py = projectToRadar(orb.Position, origin, flatRight, flatFwd, maxRange, false)
				if vis and puIdx < #powerupBlips then
					puIdx += 1
					powerupBlips[puIdx].Visible = true
					powerupBlips[puIdx].BackgroundColor3 = orb.Color
					powerupBlips[puIdx].Position = UDim2.new(0.5, math.floor(px + 0.5), 0.5, math.floor(py + 0.5))
				end
			end
		end
	end
	for i = puIdx + 1, #powerupBlips do
		powerupBlips[i].Visible = false
	end

	-- Hostiles & Campaign Boss tracking
	local zFolder = Workspace:FindFirstChild("Zombies")
	local dotIdx = 0
	local bossFound = false
	if zFolder then
		for _, zm in ipairs(zFolder:GetChildren()) do
			if zm:IsA("Model") then
				local zRoot = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
				local zHum = zm:FindFirstChildOfClass("Humanoid")
				if zRoot and zRoot:IsA("BasePart") and zHum and zHum.Health > 0 then
					local isBoss = (zm:GetAttribute("IsBoss") == true)
					if isBoss and not bossFound then
						bossFound = true
						local vis, px, py = projectToRadar(zRoot.Position, origin, flatRight, flatFwd, maxRange, true)
						bossBlip.Visible = vis
						bossBlip.Position = UDim2.new(0.5, math.floor(px + 0.5), 0.5, math.floor(py + 0.5))
						local pulse = 10 + math.floor(math.sin(now * 8) * 2 + 0.5)
						bossBlip.Size = UDim2.fromOffset(pulse, pulse)
					else
						local vis, px, py = projectToRadar(zRoot.Position, origin, flatRight, flatFwd, maxRange, false)
						if vis and dotIdx < MAX_ZOMBIE_DOTS then
							dotIdx += 1
							local blip = zombieBlips[dotIdx]
							blip.Visible = true
							blip.Position = UDim2.new(0.5, math.floor(px + 0.5), 0.5, math.floor(py + 0.5))
							local zType = tostring(zm:GetAttribute("ZombieType") or "")
							if zType == "Elite" or zType == "Mutant" then
								blip.BackgroundColor3 = Color3.fromRGB(255, 168, 52)
								blip.Size = UDim2.fromOffset(6, 6)
							elseif zType == "Explosive" or zType == "Toxic" then
								blip.BackgroundColor3 = Color3.fromRGB(162, 248, 72)
								blip.Size = UDim2.fromOffset(6, 6)
							else
								blip.BackgroundColor3 = Color3.fromRGB(255, 74, 82)
								blip.Size = UDim2.fromOffset(5, 5)
							end
						end
					end
				end
			end
		end
	end
	if not bossFound then
		bossBlip.Visible = false
	end
	for i = dotIdx + 1, MAX_ZOMBIE_DOTS do
		zombieBlips[i].Visible = false
	end
end)
