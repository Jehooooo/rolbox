--!strict
-- DefenseUpgradeService.luau
-- Server-authoritative Base Defense, Repair & 5-Tier Progressive Upgrade System.
-- Manages:
--   1. Four independent Zombie Entrance Log Barriers (North, South, East, West) — repairable & Lv.1..5
--   2. Connected 360-degree Circular Barricade Perimeter surrounding the Main Core — 20 seamlessly joined
--      curved wall segments, 24 vertex junction pillars, 4 arched cardinal gateways, dynamic height tied
--      to actual zombie standing height (60% -> 120%), anti-climb CollisionGroup, & BaseExpansion radius sync
--   3. Central Main Power Core — 5 visibly distinct tiers sharing the unified 5-tier color/material theme
--   4. Wave-gated progression (Wave 1-5), rich upgrade VFX/animations, server-locked transactions, & multiplayer sync.
-- Strictly uses native Roblox Studio Parts, Cylinders, Wedges, built-in Materials, Lights, Particles & Prompts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local DefenseUpgradeService = {}

export type DefenseCallbacks = {
	GetCurrentWave: () -> number,
	GetPlayerCoins: (player: Player) -> number,
	DeductPlayerCoins: (player: Player, amount: number) -> boolean,
	IsPlayerDowned: (player: Player) -> boolean,
	GetCoreHealth: () -> (number, number),
	SetCoreHealth: (newHP: number, newMaxHP: number) -> (),
	NotifyFeed: (text: string, color: Color3?) -> (),
	OnBaseUnderAttack: ((zone: string, hp: number, maxHp: number, breached: boolean) -> ())?,
	OnBarricadeUpgraded: ((newLevel: number) -> ())?,
	OnTurretUpgraded: ((newLevel: number) -> ())?,
}

type SideName = "North" | "South" | "East" | "West"

type EntranceState = {
	Side: SideName,
	Level: number,
	Health: number,
	MaxHealth: number,
	Breached: boolean,
	Model: Model,
	BarrierModel: Model,
	StationPart: Part,
	StatusLamp: Part,
	Prompt: ProximityPrompt,
	BillboardTitle: TextLabel,
	BillboardHP: TextLabel,
	BillboardFill: Frame,
	GateCF: CFrame,
}

type CircularStationRef = {
	Side: SideName,
	StationPart: Part,
	StatusLamp: Part,
	Prompt: ProximityPrompt,
	BillboardTitle: TextLabel,
	BillboardHP: TextLabel,
	BillboardFill: Frame,
}

type SegmentHitbox = {
	CF: CFrame,
	HalfLen: number,
	HalfThick: number,
}

type CircularBarricadeState = {
	Level: number,
	Health: number,
	MaxHealth: number,
	Breached: boolean,
	CurrentRadius: number,
	CurrentHeight: number,
	Model: Model,
	WallsModel: Model,
	PillarsModel: Model,
	ArchesModel: Model,
	LasersModel: Model,
	Stations: { [SideName]: CircularStationRef },
	SegmentHitboxes: { SegmentHitbox },
}

type GatewayLaserState = {
	Side: SideName,
	Level: number,
	Owner: Player?,
	Model: Model,
	GateCF: CFrame,
	Chord: number,
	BeamParts: { BasePart },
}

type CoreOrbitRingRef = {
	Parts: { BasePart },
	Radius: number,
	TiltX: number,
	TiltZ: number,
	Speed: number,
}

type CoreOrbitShardRef = {
	Part: BasePart,
	Radius: number,
	Phase: number,
	Speed: number,
	Inclination: number,
}

local SIDES: { SideName } = { "North", "South", "East", "West" }

local SIDE_OUT_DIR: { [SideName]: Vector3 } = {
	North = Vector3.new(0, 0, -1),
	South = Vector3.new(0, 0, 1),
	East = Vector3.new(1, 0, 0),
	West = Vector3.new(-1, 0, 0),
}

local GATEWAY_INDEX_TO_SIDE: { [number]: SideName } = {
	[1] = "North",
	[7] = "East",
	[13] = "South",
	[19] = "West",
}

local GATEWAY_VERTEX_SET: { [number]: boolean } = {
	[1] = true,
	[24] = true,
	[6] = true,
	[7] = true,
	[12] = true,
	[13] = true,
	[18] = true,
	[19] = true,
}

-- Authentic Roblox Studio industrial & timber material palette
local COL_WOOD_LIGHT = Color3.fromRGB(134, 96, 62)
local COL_WOOD_MED = Color3.fromRGB(110, 76, 48)
local COL_WOOD_DARK = Color3.fromRGB(82, 56, 36)
local COL_STEEL_DARK = Color3.fromRGB(52, 56, 64)
local COL_STEEL_MID = Color3.fromRGB(78, 84, 94)
local COL_STEEL_PLATE = Color3.fromRGB(96, 102, 112)
local COL_CONCRETE = Color3.fromRGB(108, 112, 118)
local COL_CONCRETE_DARK = Color3.fromRGB(68, 72, 80)
local COL_HAZARD_YELLOW = Color3.fromRGB(220, 174, 42)
local COL_CYAN = Color3.fromRGB(48, 218, 250)
local COL_GREEN = Color3.fromRGB(74, 218, 126)
local COL_AMBER = Color3.fromRGB(246, 186, 56)
local COL_RED = Color3.fromRGB(238, 72, 72)

local callbacks: DefenseCallbacks? = nil
local defenseStateRemote: RemoteEvent? = nil
local defenseActionRemote: RemoteFunction? = nil
local baseExpansionRef: any = nil
local zombieServiceRef: any = nil
local turretServiceRef: any = nil

local defensesFolder: Folder
local entrancesFolder: Folder
local barricadesFolder: Folder

local entrances: { [SideName]: EntranceState } = {}
local circularBarricade: CircularBarricadeState? = nil
local gatewayLasers: { [SideName]: GatewayLaserState } = {}
local topLaserBeamParts: { BasePart } = {}
local zombieLaserCooldowns: { [Model]: number } = {}
local zombieTopLaserCooldowns: { [Model]: number } = {}
local laserHeartbeatConn: RBXScriptConnection? = nil

local coreLevel = 1
local coreStructureModel: Model? = nil
local coreFXModel: Model? = nil
local coreOrbitRings: { CoreOrbitRingRef } = {}
local coreOrbitShards: { CoreOrbitShardRef } = {}
local coreSpirePart: BasePart? = nil
local coreOriginalSize: Vector3? = nil
local corePrompt: ProximityPrompt? = nil
local corePromptPart: BasePart? = nil

local pendingLocks: { [string]: boolean } = {}
local currentLayout: any = nil
local expansionToken = 0
local initialized = false

local function getTierTheme(level: number): any
	local themes = GameConfig.DefenseUpgrades.TierThemes
	local maxTheme = GameConfig.DefenseUpgrades.BarricadeMaxLevel or 7
	local clamped = math.clamp(level, 1, maxTheme)
	return (themes and themes[clamped]) or {
		Label = "Standard",
		PrimaryColor = COL_WOOD_MED,
		SecondaryColor = COL_WOOD_DARK,
		TrimColor = COL_STEEL_MID,
		AccentColor = COL_AMBER,
		WallMaterial = Enum.Material.WoodPlanks,
		SupportMaterial = Enum.Material.Wood,
		MetalMaterial = Enum.Material.Metal,
	}
end

-- Dynamically query the zombie rig's exact ground-to-head standing height
local function getZombieStandingHeight(): number
	if zombieServiceRef and typeof(zombieServiceRef.GetStandardStandingHeight) == "function" then
		local ok, h = pcall(zombieServiceRef.GetStandardStandingHeight, "Walker")
		if ok and typeof(h) == "number" and h > 1.0 then
			return h
		end
	end
	local cbCfg = GameConfig.DefenseUpgrades.CircularBarricade
	return (cbCfg and cbCfg.FallbackZombieHeight) or 5.21
end

local function getBarricadeDimensionsForLevel(level: number): (number, number, number, number)
	local cbCfg = GameConfig.DefenseUpgrades.CircularBarricade
	local maxBar = GameConfig.DefenseUpgrades.BarricadeMaxLevel or 7
	local clamped = math.clamp(level, 1, maxBar)
	local ratios = (cbCfg and cbCfg.HeightRatios) or { 0.60, 0.75, 0.90, 1.05, 1.20, 1.32, 1.45 }
	local thicknesses = (cbCfg and cbCfg.ThicknessByLevel) or { 1.45, 1.80, 2.15, 2.50, 2.90, 3.15, 3.40 }
	local zombieH = getZombieStandingHeight()
	local ratio = ratios[clamped] or 0.60
	local wallHeight = math.floor(zombieH * ratio * 100 + 0.5) / 100
	local wallThick = thicknesses[clamped] or 1.45
	return wallHeight, wallThick, ratio, zombieH
end

-- ============================ UTILITY HELPERS ============================

local function ensureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function ensureModel(parent: Instance, name: string): Model
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Model") then
		return existing
	end
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function makePart(
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean,
	parent: Instance,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	if shape then
		p.Shape = shape
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = canCollide
	p.CastShadow = true
	p.Parent = parent
	return p
end

local function makeWedge(
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean,
	parent: Instance
): WedgePart
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Size = size
	w.CFrame = cf
	w.Color = color
	w.Material = material
	w.Anchored = true
	w.CanCollide = canCollide
	w.CastShadow = true
	w.Parent = parent
	return w
end

local function getVfxParent(): Instance
	local existing = Workspace:FindFirstChild("VFX")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "VFX"
	folder.Parent = Workspace
	return folder
end

-- Play 3D spatial Roblox sound at a world position (reusing existing game audio assets)
local function playSpatialSound(pos: Vector3, soundKey: string)
	local cfg = GameConfig.DefenseUpgrades.Sounds[soundKey]
	if not cfg then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "DefenseAudioAnchor"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(pos)
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Parent = getVfxParent()

	local s = Instance.new("Sound")
	s.SoundId = cfg.SoundId
	s.Volume = cfg.Volume
	s.PlaybackSpeed = cfg.PlaybackSpeed
	s.RollOffMinDistance = 14
	s.RollOffMaxDistance = 120
	s.Parent = anchor
	s:Play()

	task.delay(1.8, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

-- Native Roblox ParticleEmitter construction / repair burst (zero external textures)
local function spawnConstructionBurst(pos: Vector3, color: Color3, count: number?)
	local emitterPart = Instance.new("Part")
	emitterPart.Name = "DefenseBurstVFX"
	emitterPart.Size = Vector3.new(1.5, 1.5, 1.5)
	emitterPart.CFrame = CFrame.new(pos)
	emitterPart.Anchored = true
	emitterPart.CanCollide = false
	emitterPart.CanQuery = false
	emitterPart.Transparency = 1
	emitterPart.Parent = getVfxParent()

	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(color, Color3.fromRGB(255, 255, 255))
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 0.05),
	})
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	pe.Lifetime = NumberRange.new(0.45, 0.85)
	pe.Speed = NumberRange.new(8, 18)
	pe.SpreadAngle = Vector2.new(65, 65)
	pe.Acceleration = Vector3.new(0, -24, 0)
	pe.Rate = 0
	pe.Parent = emitterPart

	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = 2.6
	light.Range = 22
	light.Parent = emitterPart

	pe:Emit(count or 22)
	TweenService:Create(light, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Brightness = 0,
	}):Play()

	task.delay(1.1, function()
		if emitterPart.Parent then
			emitterPart:Destroy()
		end
	end)
end

-- Native Roblox welding metal sparks & subtle construction dust burst along circular barricade upgrade points
local function spawnPerimeterUpgradeVFX(center: Vector3, radius: number, wallHeight: number, level: number, accentColor: Color3)
	local segCount = 24
	local stepRad = (math.pi * 2) / segCount
	local midR = radius * math.cos(stepRad * 0.5)
	local chord = 2 * radius * math.sin(stepRad * 0.5) + 0.4

	-- 1. Brief 360-degree illuminated energy pulse rising along the entire circular perimeter
	for i = 1, segCount do
		local theta = (i - 1) * stepRad
		local outDir = Vector3.new(math.sin(theta), 0, -math.cos(theta))
		local startPos = center + outDir * (midR + 0.2) + Vector3.new(0, 0.85, 0)
		local endPos = center + outDir * (midR + 0.2) + Vector3.new(0, wallHeight + 0.85, 0)
		local pulse = Instance.new("Part")
		pulse.Name = "UpgradePerimeterPulse"
		pulse.Size = Vector3.new(chord, 0.34, 0.36)
		pulse.CFrame = CFrame.lookAt(startPos, startPos + outDir)
		pulse.Color = accentColor
		pulse.Material = Enum.Material.Neon
		pulse.Transparency = 0.12
		pulse.Anchored = true
		pulse.CanCollide = false
		pulse.CanQuery = false
		pulse.CastShadow = false
		pulse.Parent = getVfxParent()

		local delayTime = ((i - 1) % 6) * 0.03
		task.delay(delayTime, function()
			if not pulse.Parent then
				return
			end
			TweenService:Create(pulse, TweenInfo.new(0.85, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out), {
				CFrame = CFrame.lookAt(endPos, endPos + outDir),
				Transparency = 1,
			}):Play()
		end)
		task.delay(1.1, function()
			if pulse.Parent then
				pulse:Destroy()
			end
		end)
	end

	-- 2. Welding metal sparks & subtle construction dust puffs at 8 evenly spaced junctions around the ring
	for k = 1, 8 do
		local phi = (k - 0.5) * (math.pi * 2 / 8)
		local outDir = Vector3.new(math.sin(phi), 0, -math.cos(phi))
		local basePos = center + outDir * radius + Vector3.new(0, 0.65, 0)

		local host = Instance.new("Part")
		host.Name = "CircularUpgradeVFXHost"
		host.Size = Vector3.new(1.2, 1.2, 1.2)
		host.CFrame = CFrame.new(basePos)
		host.Transparency = 1
		host.Anchored = true
		host.CanCollide = false
		host.CanQuery = false
		host.Parent = getVfxParent()

		-- Subtle construction dust puff near ground footing
		local dust = Instance.new("ParticleEmitter")
		dust.Color = ColorSequence.new(Color3.fromRGB(162, 152, 138), Color3.fromRGB(110, 108, 104))
		dust.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.7),
			NumberSequenceKeypoint.new(1, 2.2),
		})
		dust.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		dust.Lifetime = NumberRange.new(0.55, 0.95)
		dust.Speed = NumberRange.new(2.5, 6.0)
		dust.SpreadAngle = Vector2.new(80, 35)
		dust.Acceleration = Vector3.new(0, 1.8, 0)
		dust.Rate = 0
		dust.Parent = host
		dust:Emit(8)

		-- Welding metal sparks (bright orange-gold bursts, intensifying on Lv.2-Lv.5)
		local sparksHost = Instance.new("Part")
		sparksHost.Name = "WeldingSparksHost"
		sparksHost.Size = Vector3.new(0.8, 0.8, 0.8)
		sparksHost.CFrame = CFrame.new(center + outDir * radius + Vector3.new(0, wallHeight * 0.82, 0))
		sparksHost.Transparency = 1
		sparksHost.Anchored = true
		sparksHost.CanCollide = false
		sparksHost.CanQuery = false
		sparksHost.Parent = getVfxParent()

		local sparks = Instance.new("ParticleEmitter")
		sparks.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 240, 175)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 165, 45)),
			ColorSequenceKeypoint.new(1, accentColor),
		})
		sparks.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.24),
			NumberSequenceKeypoint.new(1, 0.03),
		})
		sparks.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.05),
			NumberSequenceKeypoint.new(1, 1),
		})
		sparks.LightEmission = 1
		sparks.Lifetime = NumberRange.new(0.35, 0.72)
		sparks.Speed = NumberRange.new(10, 22)
		sparks.SpreadAngle = Vector2.new(70, 70)
		sparks.Acceleration = Vector3.new(0, -34, 0)
		sparks.Rate = 0
		sparks.Parent = sparksHost
		sparks:Emit(10 + level * 4)

		local flash = Instance.new("PointLight")
		flash.Color = accentColor
		flash.Brightness = 2.4
		flash.Range = 22
		flash.Shadows = false
		flash.Parent = sparksHost
		TweenService:Create(flash, TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Brightness = 0,
		}):Play()

		task.delay(1.15, function()
			if host.Parent then
				host:Destroy()
			end
			if sparksHost.Parent then
				sparksHost:Destroy()
			end
		end)
	end
end

-- Smooth upward construction rise tween on newly built tier parts
local function animateModelBuildIn(model: Model, riseStuds: number)
	local tweenInfo = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			local targetCF = desc.CFrame
			desc.CFrame = targetCF - Vector3.new(0, riseStuds, 0)
			TweenService:Create(desc, tweenInfo, { CFrame = targetCF }):Play()
		end
	end
end

-- Create compact Roblox-native floating status billboard above an interactive defense post
local function attachStatusBillboard(adornee: BasePart, titleText: string): (TextLabel, TextLabel, Frame)
	local old = adornee:FindFirstChild("DefenseStatusBillboard")
	if old then
		old:Destroy()
	end

	local bb = Instance.new("BillboardGui")
	bb.Name = "DefenseStatusBillboard"
	bb.Adornee = adornee
	bb.Size = UDim2.fromOffset(172, 44)
	bb.StudsOffset = Vector3.new(0, 3.3, 0)
	bb.MaxDistance = 75
	bb.AlwaysOnTop = false
	bb.Parent = adornee

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(22, 24, 28)
	bg.BackgroundTransparency = 0.18
	bg.BorderSizePixel = 0
	bg.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = bg

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(70, 76, 86)
	stroke.Thickness = 1
	stroke.Parent = bg

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Size = UDim2.new(1, -8, 0, 16)
	titleLbl.Position = UDim2.fromOffset(4, 3)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.Text = titleText
	titleLbl.TextColor3 = Color3.fromRGB(240, 244, 248)
	titleLbl.TextSize = 11
	titleLbl.Parent = bg

	local hpLbl = Instance.new("TextLabel")
	hpLbl.Size = UDim2.new(1, -8, 0, 13)
	hpLbl.Position = UDim2.fromOffset(4, 18)
	hpLbl.BackgroundTransparency = 1
	hpLbl.Font = Enum.Font.GothamMedium
	hpLbl.Text = "HP"
	hpLbl.TextColor3 = Color3.fromRGB(185, 195, 206)
	hpLbl.TextSize = 10
	hpLbl.Parent = bg

	local barTrack = Instance.new("Frame")
	barTrack.Size = UDim2.new(1, -12, 0, 5)
	barTrack.Position = UDim2.new(0, 6, 1, -8)
	barTrack.BackgroundColor3 = Color3.fromRGB(38, 42, 48)
	barTrack.BorderSizePixel = 0
	barTrack.Parent = bg

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 3)
	barCorner.Parent = barTrack

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = COL_GREEN
	fill.BorderSizePixel = 0
	fill.Parent = barTrack

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 3)
	fillCorner.Parent = fill

	return titleLbl, hpLbl, fill
end

-- ============================ COST & ECONOMY HELPERS ============================

function DefenseUpgradeService.CalculateRepairCost(category: string, level: number, hp: number, maxHp: number): number
	if maxHp <= 0 or hp >= maxHp then
		return 0
	end
	local cfg = GameConfig.DefenseUpgrades
	local base = (cfg.RepairBaseCost and cfg.RepairBaseCost[category]) or 45
	local step = (cfg.RepairLevelStep and cfg.RepairLevelStep[category]) or 15
	local minCost = cfg.MinRepairCost or 20
	local missingFrac = math.clamp((maxHp - hp) / maxHp, 0, 1)
	local fullRepairCost = base + (math.max(1, level) - 1) * step
	return math.max(minCost, math.ceil(missingFrac * fullRepairCost))
end

local function getEffectiveLayout(): any
	if currentLayout then
		return currentLayout
	end
	if baseExpansionRef and typeof(baseExpansionRef.GetCurrentLayout) == "function" then
		currentLayout = baseExpansionRef.GetCurrentLayout()
		return currentLayout
	end
	return {
		Center = Vector3.zero,
		BaseHalf = 24,
		BarricadeHalf = 33.6,
		BarricadeLength = 10.56,
		BarricadeLateral = 15.78,
		CircularBarricadeRadius = 40.73,
		WallHalf = 78.0,
	}
end

-- ============================ 1. ZOMBIE ENTRANCE 5-TIER LOG BARRIERS ============================

local function computeGateCF(side: SideName, layout: any): CFrame
	local outDir = SIDE_OUT_DIR[side]
	local pos = layout.Center + outDir * layout.WallHalf
	return CFrame.lookAt(pos, pos + outDir)
end

-- Synchronize outer PerimeterWall gate posts & lintel colors/materials with the unified 5-tier theme
local function applyOuterGateTheme(side: SideName, level: number)
	local wallsFolder = Workspace:FindFirstChild("PerimeterWalls")
	if not wallsFolder then
		return
	end
	local theme = getTierTheme(level)
	for _, child in ipairs(wallsFolder:GetChildren()) do
		if not child:IsA("BasePart") then
			continue
		end
		local name = child.Name
		if string.find(name, "GatePost_" .. side, 1, true) then
			child.Color = theme.TrimColor
			child.Material = theme.MetalMaterial
		elseif name == ("GateLintel_" .. side) then
			child.Color = (level <= 2) and theme.SecondaryColor or theme.PrimaryColor
			child.Material = (level <= 2) and theme.SupportMaterial or theme.MetalMaterial
		end
	end
end

-- Build visibly distinct 5-tier Roblox-native log/steel barriers across the 22-stud gate opening.
-- Local space: X = across gate (-11..+11), Y = up from ground, -Z = outward (toward zombies), +Z = inward.
local function rebuildEntranceBarrierGeometry(ent: EntranceState, animate: boolean)
	ent.BarrierModel:ClearAllChildren()

	local gateCF = ent.GateCF
	local span = 22.0 -- spans cleanly into both metal GatePosts at +/-12.0 (0.00 stud gap)
	local level = ent.Level
	local theme = getTierTheme(level)
	local hpRatio = (ent.MaxHealth > 0) and math.clamp(ent.Health / ent.MaxHealth, 0, 1) or 0
	local isBreached = ent.Breached or ent.Health <= 0
	applyOuterGateTheme(ent.Side, level)

	-- When breached, show broken splintered side stubs with an open walk-through center so pathfinding never jams
	if isBreached then
		for _, sx in ipairs({ -1, 1 }) do
			makePart(
				"BrokenStub_" .. tostring(sx),
				Vector3.new(2.8, 1.0, 1.0),
				gateCF * CFrame.new(sx * 9.8, 1.4, 0) * CFrame.Angles(0, 0, math.rad(sx * -18)),
				COL_WOOD_DARK,
				Enum.Material.Wood,
				false,
				ent.BarrierModel,
				Enum.PartType.Cylinder
			)
			makePart(
				"BrokenStubLow_" .. tostring(sx),
				Vector3.new(2.2, 0.85, 0.85),
				gateCF * CFrame.new(sx * 10.1, 3.1, 0.2) * CFrame.Angles(0, 0, math.rad(sx * 14)),
				COL_WOOD_MED,
				Enum.Material.Wood,
				false,
				ent.BarrierModel,
				Enum.PartType.Cylinder
			)
		end
		return
	end

	-- Helper to hide upper layers smoothly when damaged (< 55% HP drops top rail, < 30% drops mid-upper rail)
	local showUpper = (hpRatio > 0.55)
	local showMidHigh = (hpRatio > 0.28)
	local logTint = (hpRatio < 0.45) and theme.SecondaryColor or theme.PrimaryColor

	if level == 1 then
		-- LEVEL 1: Basic Wooden Logs (3 horizontal round rough timber logs + 2 vertical wooden stakes)
		local ys = { 1.35, 3.05, 4.75 }
		for i, y in ipairs(ys) do
			if i == 3 and not showUpper then
				continue
			end
			if i == 2 and not showMidHigh then
				continue
			end
			makePart(
				"Log_" .. tostring(i),
				Vector3.new(span, 1.15, 1.15),
				gateCF * CFrame.new(0, y, 0),
				(i % 2 == 0) and COL_WOOD_LIGHT or logTint,
				Enum.Material.Wood,
				true,
				ent.BarrierModel,
				Enum.PartType.Cylinder
			)
		end
		for _, xPos in ipairs({ -5.8, 5.8 }) do
			makePart(
				"Stake_" .. tostring(xPos),
				Vector3.new(5.6, 0.9, 0.9),
				gateCF * CFrame.new(xPos, 2.8, 0.45) * CFrame.Angles(0, 0, math.rad(90)),
				COL_WOOD_DARK,
				Enum.Material.Wood,
				true,
				ent.BarrierModel,
				Enum.PartType.Cylinder
			)
		end

	elseif level == 2 then
		-- LEVEL 2: Double-Layer Wooden Logs (5 staggered thick front/back logs + 3 framing posts + top cap)
		local rows = {
			{ y = 1.05, z = -0.55, d = 1.30, req = 0 },
			{ y = 2.25, z = 0.55, d = 1.30, req = 0 },
			{ y = 3.45, z = -0.55, d = 1.28, req = 0.28 },
			{ y = 4.60, z = 0.50, d = 1.24, req = 0.55 },
			{ y = 5.65, z = -0.35, d = 1.16, req = 0.55 },
		}
		for i, r in ipairs(rows) do
			if hpRatio <= r.req then
				continue
			end
			makePart(
				"DoubleLog_" .. tostring(i),
				Vector3.new(span, r.d, r.d),
				gateCF * CFrame.new(0, r.y, r.z),
				(i % 2 == 1) and logTint or COL_WOOD_LIGHT,
				Enum.Material.Wood,
				true,
				ent.BarrierModel,
				Enum.PartType.Cylinder
			)
		end
		for _, xPos in ipairs({ -6.8, 0, 6.8 }) do
			makePart(
				"TimberPost_" .. tostring(xPos),
				Vector3.new(1.15, 6.3, 2.25),
				gateCF * CFrame.new(xPos, 3.15, 0),
				COL_WOOD_DARK,
				Enum.Material.WoodPlanks,
				true,
				ent.BarrierModel
			)
		end
		if showUpper then
			makePart(
				"TimberCap",
				Vector3.new(span, 0.55, 2.35),
				gateCF * CFrame.new(0, 6.35, 0),
				COL_WOOD_DARK,
				Enum.Material.WoodPlanks,
				true,
				ent.BarrierModel
			)
		end

	elseif level == 3 then
		-- LEVEL 3: Iron-Braced Logs (thick double logs + 3 vertical steel I-channels + bolted iron straps + steel top rail)
		for i, r in ipairs({
			{ y = 1.05, z = -0.55, req = 0 },
			{ y = 2.35, z = 0.50, req = 0 },
			{ y = 3.65, z = -0.55, req = 0.28 },
			{ y = 4.95, z = 0.45, req = 0.55 },
		}) do
			if hpRatio <= r.req then
				continue
			end
			makePart(
				"BracedLog_" .. tostring(i),
				Vector3.new(span, 1.38, 1.38),
				gateCF * CFrame.new(0, r.y, r.z),
				(i % 2 == 1) and logTint or COL_WOOD_LIGHT,
				Enum.Material.Wood,
				true,
				ent.BarrierModel,
				Enum.PartType.Cylinder
			)
		end
		for _, xPos in ipairs({ -7.4, 0, 7.4 }) do
			makePart(
				"SteelChannel_" .. tostring(xPos),
				Vector3.new(1.1, 6.2, 2.55),
				gateCF * CFrame.new(xPos, 3.1, 0),
				COL_STEEL_DARK,
				Enum.Material.Metal,
				true,
				ent.BarrierModel
			)
			for _, bandY in ipairs({ 1.6, 4.4 }) do
				makePart(
					"IronStrap_" .. tostring(xPos) .. "_" .. tostring(bandY),
					Vector3.new(1.45, 0.55, 2.75),
					gateCF * CFrame.new(xPos, bandY, 0),
					COL_STEEL_PLATE,
					Enum.Material.DiamondPlate,
					false,
					ent.BarrierModel
				)
			end
		end
		if showUpper then
			makePart(
				"SteelTopBeam",
				Vector3.new(span, 0.75, 2.65),
				gateCF * CFrame.new(0, 6.1, 0),
				COL_STEEL_MID,
				Enum.Material.Metal,
				true,
				ent.BarrierModel
			)
		end

	elseif level == 4 then
		-- LEVEL 4: Heavy Reinforced Timber Structure (stacked beams + DiamondPlate lower shield + steel diagonal X-bracing)
		makePart(
			"LowerBlastShield",
			Vector3.new(span, 2.8, 2.6),
			gateCF * CFrame.new(0, 1.4, -0.1),
			COL_STEEL_DARK,
			Enum.Material.DiamondPlate,
			true,
			ent.BarrierModel
		)
		makePart(
			"ShieldHazardStrip",
			Vector3.new(span - 0.6, 0.32, 2.74),
			gateCF * CFrame.new(0, 2.75, -0.1),
			COL_HAZARD_YELLOW,
			Enum.Material.SmoothPlastic,
			false,
			ent.BarrierModel
		)
		for i, y in ipairs({ 3.6, 4.85, 5.95 }) do
			if i == 3 and not showUpper then
				continue
			end
			if i == 2 and not showMidHigh then
				continue
			end
			makePart(
				"HeavyTimber_" .. tostring(i),
				Vector3.new(span, 1.2, 2.2),
				gateCF * CFrame.new(0, y, 0),
				(i % 2 == 0) and COL_WOOD_DARK or COL_WOOD_MED,
				Enum.Material.WoodPlanks,
				true,
				ent.BarrierModel
			)
		end
		for _, xPos in ipairs({ -8.0, -2.6, 2.6, 8.0 }) do
			makePart(
				"HeavyStanchion_" .. tostring(xPos),
				Vector3.new(1.05, 6.7, 2.85),
				gateCF * CFrame.new(xPos, 3.35, 0),
				COL_STEEL_MID,
				Enum.Material.Metal,
				true,
				ent.BarrierModel
			)
		end
		for _, segCenter in ipairs({ -5.3, 5.3 }) do
			makePart(
				"DiagBraceA_" .. tostring(segCenter),
				Vector3.new(6.8, 0.48, 0.45),
				gateCF * CFrame.new(segCenter, 4.5, -1.25) * CFrame.Angles(0, 0, math.rad(28)),
				COL_STEEL_PLATE,
				Enum.Material.Metal,
				false,
				ent.BarrierModel
			)
			makePart(
				"DiagBraceB_" .. tostring(segCenter),
				Vector3.new(6.8, 0.48, 0.45),
				gateCF * CFrame.new(segCenter, 4.5, -1.25) * CFrame.Angles(0, 0, math.rad(-28)),
				COL_STEEL_PLATE,
				Enum.Material.Metal,
				false,
				ent.BarrierModel
			)
		end

	else
		-- LEVEL 5: Advanced Fortified Blast Gate Defense
		makePart(
			"BulkheadLower",
			Vector3.new(span, 3.3, 3.0),
			gateCF * CFrame.new(0, 1.65, 0),
			COL_CONCRETE_DARK,
			Enum.Material.Concrete,
			true,
			ent.BarrierModel
		)
		makePart(
			"BulkheadArmorFace",
			Vector3.new(span - 0.4, 2.9, 0.45),
			gateCF * CFrame.new(0, 1.75, -1.65),
			COL_STEEL_MID,
			Enum.Material.DiamondPlate,
			true,
			ent.BarrierModel
		)
		for _, xPos in ipairs({ -6.8, 0, 6.8 }) do
			makeWedge(
				"RamDeflector_" .. tostring(xPos),
				Vector3.new(5.2, 2.4, 2.1),
				gateCF * CFrame.new(xPos, 1.2, -2.55),
				COL_STEEL_DARK,
				Enum.Material.DiamondPlate,
				true,
				ent.BarrierModel
			)
		end
		if showMidHigh then
			makePart(
				"FortifiedTimberCore",
				Vector3.new(span, 1.35, 2.45),
				gateCF * CFrame.new(0, 4.0, 0),
				COL_WOOD_DARK,
				Enum.Material.Wood,
				true,
				ent.BarrierModel
			)
		end
		if showUpper then
			makePart(
				"SteelCrestBeam",
				Vector3.new(span, 0.85, 2.85),
				gateCF * CFrame.new(0, 6.35, 0),
				COL_STEEL_DARK,
				Enum.Material.DiamondPlate,
				true,
				ent.BarrierModel
			)
			makePart(
				"CrestHazardLine",
				Vector3.new(span - 0.8, 0.28, 2.98),
				gateCF * CFrame.new(0, 6.35, 0),
				COL_HAZARD_YELLOW,
				Enum.Material.SmoothPlastic,
				false,
				ent.BarrierModel
			)
		end
		for _, xPos in ipairs({ -9.2, -4.6, 0, 4.6, 9.2 }) do
			makePart(
				"FortressPier_" .. tostring(xPos),
				Vector3.new(1.25, 6.9, 3.2),
				gateCF * CFrame.new(xPos, 3.45, 0),
				COL_STEEL_DARK,
				Enum.Material.Metal,
				true,
				ent.BarrierModel
			)
		end
		local beacon = makePart(
			"GateDefenseBeacon",
			Vector3.new(2.2, 0.38, 0.65),
			gateCF * CFrame.new(0, 6.95, 1.1),
			COL_CYAN,
			Enum.Material.Neon,
			false,
			ent.BarrierModel
		)
		local light = Instance.new("PointLight")
		light.Color = COL_CYAN
		light.Brightness = 1.3
		light.Range = 20
		light.Shadows = false
		light.Parent = beacon
	end

	if animate then
		animateModelBuildIn(ent.BarrierModel, 1.4)
	end
end

local function refreshEntranceUI(ent: EntranceState)
	local ratio = (ent.MaxHealth > 0) and math.clamp(ent.Health / ent.MaxHealth, 0, 1) or 0
	local statusColor = (ent.Breached or ratio <= 0) and COL_RED
		or (ratio < 0.45 and COL_AMBER)
		or COL_GREEN

	ent.StatusLamp.Color = statusColor
	ent.BillboardTitle.Text = string.format("%s GATE • LV.%d", string.upper(ent.Side), ent.Level)
	if ent.Breached then
		ent.BillboardHP.Text = string.format("BREACHED! (0 / %d)", ent.MaxHealth)
		ent.BillboardHP.TextColor3 = COL_RED
	else
		ent.BillboardHP.Text = string.format("%d / %d HP", math.ceil(ent.Health), ent.MaxHealth)
		ent.BillboardHP.TextColor3 = Color3.fromRGB(195, 206, 218)
	end
	ent.BillboardFill.Size = UDim2.fromScale(ratio, 1)
	ent.BillboardFill.BackgroundColor3 = statusColor

	local repairCost = DefenseUpgradeService.CalculateRepairCost("Entrance", ent.Level, ent.Health, ent.MaxHealth)
	if ent.Breached or repairCost > 0 then
		ent.Prompt.ActionText = string.format("Repair ($%d) / Upgrade", repairCost)
	elseif ent.Level < GameConfig.DefenseUpgrades.MaxLevel then
		local nextTier = GameConfig.DefenseUpgrades.EntranceLogs[ent.Level + 1]
		ent.Prompt.ActionText = string.format("Upgrade Logs ($%d)", nextTier.Cost)
	else
		ent.Prompt.ActionText = "Inspect Defense (MAX)"
	end
	ent.Prompt.ObjectText = string.format("%s Entrance — Lv.%d", ent.Side, ent.Level)
end

local function createEntranceStation(side: SideName, layout: any): EntranceState
	local model = ensureModel(entrancesFolder, "Entrance_" .. side)
	model:ClearAllChildren()

	local barrierModel = ensureModel(model, "LogBarrier")
	local gateCF = computeGateCF(side, layout)

	local stationCF = gateCF * CFrame.new(-9.6, 2.1, 4.2)
	local stationPart = makePart(
		"RepairStationPost",
		Vector3.new(1.5, 4.2, 1.5),
		stationCF,
		COL_STEEL_DARK,
		Enum.Material.Metal,
		true,
		model
	)
	local statusLamp = makePart(
		"StatusLamp",
		Vector3.new(1.65, 0.35, 1.65),
		stationCF * CFrame.new(0, 2.28, 0),
		COL_GREEN,
		Enum.Material.Neon,
		false,
		model
	)
	local lampLight = Instance.new("PointLight")
	lampLight.Color = COL_GREEN
	lampLight.Brightness = 1.0
	lampLight.Range = 14
	lampLight.Shadows = false
	lampLight.Parent = statusLamp

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DefensePrompt"
	prompt.ActionText = "Entrance Defenses"
	prompt.ObjectText = side .. " Entrance — Lv.1"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 19
	prompt.UIOffset = Vector2.new(0, -14)
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("DefenseTargetType", "Entrance")
	prompt:SetAttribute("DefenseTargetId", side)
	prompt.Parent = stationPart

	local titleLbl, hpLbl, fill = attachStatusBillboard(stationPart, string.upper(side) .. " GATE • LV.1")
	local lv1 = GameConfig.DefenseUpgrades.EntranceLogs[1]

	local ent: EntranceState = {
		Side = side,
		Level = 1,
		Health = lv1.MaxHealth,
		MaxHealth = lv1.MaxHealth,
		Breached = false,
		Model = model,
		BarrierModel = barrierModel,
		StationPart = stationPart,
		StatusLamp = statusLamp,
		Prompt = prompt,
		BillboardTitle = titleLbl,
		BillboardHP = hpLbl,
		BillboardFill = fill,
		GateCF = gateCF,
	}

	rebuildEntranceBarrierGeometry(ent, false)
	refreshEntranceUI(ent)
	return ent
end

-- ============================ 2. CONNECTED CIRCULAR BARRICADE PERIMETER (5-TIER + DYNAMIC HEIGHT) ============================

local function getCircularRadiusFromLayout(layout: any): number
	if layout and typeof(layout.CircularBarricadeRadius) == "number" and layout.CircularBarricadeRadius > 10 then
		return layout.CircularBarricadeRadius
	end
	local baseHalf = (layout and layout.BaseHalf) or 24
	local clearance = (layout and layout.ClearanceRatio) or 0.20
	return math.floor((baseHalf * math.sqrt(2) * (1 + clearance)) * 100 + 0.5) / 100
end

local function computeCircularGatewayStationCF(side: SideName, layout: any): CFrame
	local segCount = GameConfig.DefenseUpgrades.CircularBarricade.SegmentCount or 24
	local stepRad = (math.pi * 2) / segCount
	local radius = getCircularRadiusFromLayout(layout)
	local midR = radius * math.cos(stepRad * 0.5)
	local chord = 2 * radius * math.sin(stepRad * 0.5)
	local outDir = SIDE_OUT_DIR[side]
	local gatePos = layout.Center + outDir * midR + Vector3.new(0, 0.40, 0)
	local gateCF = CFrame.lookAt(gatePos, gatePos + outDir)
	-- Positioned cleanly on the safe base-facing interior beside the left gateway pillar (never blocks lane!)
	return gateCF * CFrame.new(-(chord * 0.5 + 1.15), 1.90, 2.85)
end

-- Build one connected curved wall segment (local X = tangent along circle, Y = up from ground, -Z = outward)
local function buildCircularSegmentGeometry(
	segModel: Model,
	segCF: CFrame,
	segLen: number,
	wallHeight: number,
	wallThick: number,
	level: number,
	hpRatio: number,
	isBreached: boolean,
	theme: any
)
	if isBreached then
		-- Breached rubble stubs (walk-through so zombies pour through until repaired/rebuilt)
		makePart(
			"RubbleFooting",
			Vector3.new(segLen * 0.88, 0.45, wallThick * 0.9),
			segCF * CFrame.new(0, 0.225, 0),
			theme.SecondaryColor,
			theme.WallMaterial,
			false,
			segModel
		)
		makePart(
			"BrokenDebris",
			Vector3.new(segLen * 0.46, 0.36, 0.65),
			segCF * CFrame.new(-segLen * 0.12, 0.52, 0.1) * CFrame.Angles(0, math.rad(14), math.rad(-10)),
			theme.PrimaryColor,
			theme.SupportMaterial,
			false,
			segModel
		)
		return
	end

	-- Invisible anti-climb collider extending +4.8 studs above wall top (blocks ONLY "Zombies" CollisionGroup!)
	local antiClimb = makePart(
		"AntiClimbCap",
		Vector3.new(segLen + 0.35, 4.8, wallThick + 0.65),
		segCF * CFrame.new(0, wallHeight + 2.4, 0),
		theme.TrimColor,
		Enum.Material.SmoothPlastic,
		true,
		segModel
	)
	antiClimb.Transparency = 1
	antiClimb.CanQuery = false
	antiClimb.CastShadow = false
	antiClimb.CollisionGroup = "BarricadeAntiClimb"

	local showTop = (hpRatio > 0.35)

	if level == 1 then
		-- LEVEL 1 (60% zombie height): Natural Wood & Basic Metal — 3 horizontal planks + rear angled props + center stake
		local boardCount = 3
		local boardH = (wallHeight - 0.30) / boardCount
		for b = 1, boardCount do
			if b == boardCount and not showTop then
				continue
			end
			local yCenter = 0.12 + (b - 0.5) * (boardH + 0.06)
			makePart(
				"WoodPlank_" .. tostring(b),
				Vector3.new(segLen, boardH, wallThick * 0.48),
				segCF * CFrame.new(0, yCenter, -wallThick * 0.14),
				(b % 2 == 1) and theme.PrimaryColor or theme.SecondaryColor,
				Enum.Material.WoodPlanks,
				true,
				segModel
			)
		end
		-- Continuous lower sill beam so zero ground gap exists
		makePart(
			"GroundTimberSill",
			Vector3.new(segLen, 0.42, wallThick * 0.72),
			segCF * CFrame.new(0, 0.21, 0),
			theme.SecondaryColor,
			Enum.Material.Wood,
			true,
			segModel
		)
		-- Mid-span vertical timber stake & interior bracing prop
		makePart(
			"MidStake",
			Vector3.new(0.62, wallHeight + 0.12, 0.62),
			segCF * CFrame.new(0, (wallHeight + 0.12) * 0.5, wallThick * 0.22),
			theme.SecondaryColor,
			Enum.Material.Wood,
			true,
			segModel
		)
		makePart(
			"MidIronBand",
			Vector3.new(0.72, 0.28, 0.72),
			segCF * CFrame.new(0, wallHeight * 0.72, wallThick * 0.22),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			segModel
		)
		for _, sx in ipairs({ -0.28, 0.28 }) do
			makePart(
				"RearProp_" .. tostring(sx),
				Vector3.new(0.36, wallHeight * 0.82, 0.36),
				segCF * CFrame.new(segLen * sx, wallHeight * 0.36, wallThick * 0.62) * CFrame.Angles(math.rad(-26), 0, 0),
				theme.SecondaryColor,
				Enum.Material.Wood,
				false,
				segModel
			)
		end

	elseif level == 2 then
		-- LEVEL 2 (75% zombie height): Dark Wood & Reinforced Steel — 4 double-layer staggered round logs + steel clamps + cap
		local logCount = 4
		local logDiam = math.max(0.88, (wallHeight / logCount) * 1.06)
		for i = 1, logCount do
			if i == logCount and not showTop then
				continue
			end
			local yCenter = (i - 0.5) * (wallHeight / logCount)
			local zOff = (i % 2 == 1) and (-wallThick * 0.18) or (wallThick * 0.18)
			makePart(
				"ReinforcedLog_" .. tostring(i),
				Vector3.new(segLen, logDiam, logDiam),
				segCF * CFrame.new(0, yCenter, zOff),
				(i % 2 == 1) and theme.PrimaryColor or theme.SecondaryColor,
				Enum.Material.Wood,
				true,
				segModel,
				Enum.PartType.Cylinder
			)
		end
		-- Continuous inner wood backing spine to keep wall 100% solid between staggered logs
		makePart(
			"TimberCoreWall",
			Vector3.new(segLen, wallHeight - 0.16, wallThick * 0.45),
			segCF * CFrame.new(0, (wallHeight - 0.16) * 0.5, 0),
			theme.SecondaryColor,
			Enum.Material.WoodPlanks,
			true,
			segModel
		)
		-- Paired vertical steel-strapped clamp ribs
		for idx, frac in ipairs({ -0.25, 0.25 }) do
			makePart(
				"SteelClampRib_" .. tostring(idx),
				Vector3.new(0.56, wallHeight + 0.14, wallThick + 0.14),
				segCF * CFrame.new(segLen * frac, (wallHeight + 0.14) * 0.5, 0),
				theme.TrimColor,
				Enum.Material.DiamondPlate,
				true,
				segModel
			)
		end
		if showTop then
			makePart(
				"TimberSteelCap",
				Vector3.new(segLen, 0.34, wallThick + 0.16),
				segCF * CFrame.new(0, wallHeight - 0.12, 0),
				theme.TrimColor,
				Enum.Material.Metal,
				true,
				segModel
			)
		end

	elseif level == 3 then
		-- LEVEL 3 (90% zombie height): Industrial Gray & Metallic Accents — concrete footing + timber core + steel I-ribs + X-bracing
		local footH = wallHeight * 0.44
		local upperH = wallHeight - footH
		makePart(
			"IndustrialConcreteBase",
			Vector3.new(segLen, footH, wallThick),
			segCF * CFrame.new(0, footH * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.Concrete,
			true,
			segModel
		)
		if showTop then
			makePart(
				"ArmoredTimberCore",
				Vector3.new(segLen, upperH, wallThick * 0.78),
				segCF * CFrame.new(0, footH + upperH * 0.5, 0),
				theme.SecondaryColor,
				Enum.Material.WoodPlanks,
				true,
				segModel
			)
		end
		-- Continuous heavy steel coping beam along top
		makePart(
			"IndustrialTopBeam",
			Vector3.new(segLen, 0.44, wallThick + 0.22),
			segCF * CFrame.new(0, wallHeight - 0.18, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		-- Vertical metallic ribs + outward diagonal steel cross-bracing
		for idx, frac in ipairs({ -0.26, 0.26 }) do
			makePart(
				"SteelIRib_" .. tostring(idx),
				Vector3.new(0.68, wallHeight + 0.12, wallThick + 0.28),
				segCF * CFrame.new(segLen * frac, (wallHeight + 0.12) * 0.5, 0),
				theme.TrimColor,
				Enum.Material.DiamondPlate,
				true,
				segModel
			)
		end
		local braceSpan = math.sqrt((segLen * 0.50) ^ 2 + (upperH * 0.85) ^ 2)
		local braceAngle = math.atan2(upperH * 0.85, segLen * 0.50)
		makePart(
			"CrossBraceA",
			Vector3.new(braceSpan, 0.34, 0.26),
			segCF * CFrame.new(0, footH + upperH * 0.48, -(wallThick * 0.44)) * CFrame.Angles(0, 0, braceAngle),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			segModel
		)
		makePart(
			"CrossBraceB",
			Vector3.new(braceSpan, 0.34, 0.26),
			segCF * CFrame.new(0, footH + upperH * 0.48, -(wallThick * 0.44)) * CFrame.Angles(0, 0, -braceAngle),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			segModel
		)
		-- Metallic accent trim line along concrete/timber seam
		makePart(
			"MetallicMidTrim",
			Vector3.new(segLen, 0.24, wallThick + 0.18),
			segCF * CFrame.new(0, footH, 0),
			theme.AccentColor,
			Enum.Material.SmoothPlastic,
			false,
			segModel
		)

	elseif level == 4 then
		-- LEVEL 4 (105% zombie height): Dark Steel & Reinforced Metal — towering steel wall + DiamondPlate face + outward glacis + anti-climb cornice
		makePart(
			"DarkSteelMainWall",
			Vector3.new(segLen, wallHeight, wallThick),
			segCF * CFrame.new(0, wallHeight * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		makePart(
			"DiamondArmorPlate",
			Vector3.new(segLen - 0.35, wallHeight * 0.78, 0.34),
			segCF * CFrame.new(0, wallHeight * 0.54, -(wallThick * 0.5 + 0.14)),
			theme.SecondaryColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		-- Continuous outward-facing sloped steel ram-deflector glacis
		local glacisH = math.min(1.85, wallHeight * 0.34)
		local glacisD = 1.45
		makeWedge(
			"SteelRamGlacis",
			Vector3.new(segLen - 0.2, glacisH, glacisD),
			segCF * CFrame.new(0, glacisH * 0.5, -(wallThick * 0.5 + glacisD * 0.5 - 0.08)),
			theme.TrimColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		-- Outward-angled anti-climb steel parapet cornice
		makePart(
			"AntiClimbCornice",
			Vector3.new(segLen + 0.1, 0.52, wallThick + 0.72),
			segCF * CFrame.new(0, wallHeight - 0.15, -0.18),
			theme.TrimColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		-- Bold industrial hazard band + vertical steel ribs
		makePart(
			"CautionBandL4",
			Vector3.new(segLen - 0.2, 0.30, wallThick + 0.44),
			segCF * CFrame.new(0, wallHeight * 0.84, -0.05),
			COL_HAZARD_YELLOW,
			Enum.Material.SmoothPlastic,
			false,
			segModel
		)
		for idx, frac in ipairs({ -0.26, 0.26 }) do
			makePart(
				"ArmorButtress_" .. tostring(idx),
				Vector3.new(0.84, wallHeight + 0.18, wallThick + 0.42),
				segCF * CFrame.new(segLen * frac, (wallHeight + 0.18) * 0.5, 0),
				theme.TrimColor,
				Enum.Material.Metal,
				true,
				segModel
			)
		end

	elseif level == 5 then
		-- LEVEL 5 (120% zombie height — +20% taller than standing zombie!): Heavy Fortified Metal & Accent Lighting
		makePart(
			"FortifiedCitadelCore",
			Vector3.new(segLen, wallHeight, wallThick),
			segCF * CFrame.new(0, wallHeight * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		-- Reinforced concrete interior bulkhead liner
		makePart(
			"InteriorConcreteLiner",
			Vector3.new(segLen - 0.2, wallHeight * 0.88, 0.48),
			segCF * CFrame.new(0, wallHeight * 0.44, wallThick * 0.5 - 0.12),
			theme.SecondaryColor,
			Enum.Material.Concrete,
			true,
			segModel
		)
		-- Heavy outward armored glacis deflector
		local glacisH = math.min(2.35, wallHeight * 0.38)
		local glacisD = 1.85
		makeWedge(
			"CitadelArmoredGlacis",
			Vector3.new(segLen - 0.15, glacisH, glacisD),
			segCF * CFrame.new(0, glacisH * 0.5, -(wallThick * 0.5 + glacisD * 0.5 - 0.10)),
			theme.SecondaryColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		-- Mid-height bolted armor belt
		makePart(
			"HeavyArmorBelt",
			Vector3.new(segLen, 0.82, wallThick + 0.46),
			segCF * CFrame.new(0, wallHeight * 0.54, -0.06),
			theme.TrimColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		-- Heavy overhanging fortress parapet crown
		makePart(
			"FortressParapetCrown",
			Vector3.new(segLen + 0.15, 0.68, wallThick + 0.88),
			segCF * CFrame.new(0, wallHeight - 0.10, -0.16),
			theme.PrimaryColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		-- Continuous 360-degree distinctive glowing accent light conduit bar
		makePart(
			"PerimeterAccentConduit",
			Vector3.new(segLen, 0.26, wallThick + 0.96),
			segCF * CFrame.new(0, wallHeight - 0.46, -0.12),
			theme.AccentColor,
			Enum.Material.Neon,
			false,
			segModel
		)
		-- Heavy outer vertical armor ribs
		for idx, frac in ipairs({ -0.28, 0, 0.28 }) do
			makePart(
				"CitadelRib_" .. tostring(idx),
				Vector3.new(0.88, wallHeight + 0.28, wallThick + 0.56),
				segCF * CFrame.new(segLen * frac, (wallHeight + 0.28) * 0.5, -0.05),
				theme.TrimColor,
				Enum.Material.DiamondPlate,
				true,
				segModel
			)
		end

	elseif level == 6 then
		-- LEVEL 6 (132% zombie height): Plasma-Reinforced Titanium Bastion (Obsidian-Titanium & Royal Violet Plasma)
		makePart(
			"TitaniumMainCore",
			Vector3.new(segLen, wallHeight, wallThick),
			segCF * CFrame.new(0, wallHeight * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		makePart(
			"TitaniumInnerBulkhead",
			Vector3.new(segLen - 0.2, wallHeight * 0.90, 0.52),
			segCF * CFrame.new(0, wallHeight * 0.45, wallThick * 0.5 - 0.10),
			theme.SecondaryColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		local glacisH = math.min(2.65, wallHeight * 0.39)
		local glacisD = 2.05
		makeWedge(
			"TitaniumGlacis",
			Vector3.new(segLen - 0.12, glacisH, glacisD),
			segCF * CFrame.new(0, glacisH * 0.5, -(wallThick * 0.5 + glacisD * 0.5 - 0.12)),
			theme.SecondaryColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		makePart(
			"TitaniumMidBelt",
			Vector3.new(segLen, 0.95, wallThick + 0.55),
			segCF * CFrame.new(0, wallHeight * 0.50, -0.08),
			theme.TrimColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		-- Dual Royal-Violet Plasma Conduit Strips
		makePart(
			"PlasmaConduitLower",
			Vector3.new(segLen, 0.24, wallThick + 0.66),
			segCF * CFrame.new(0, wallHeight * 0.50, -0.08),
			theme.AccentColor,
			Enum.Material.Neon,
			false,
			segModel
		)
		makePart(
			"TitaniumParapetCrown",
			Vector3.new(segLen + 0.2, 0.78, wallThick + 1.00),
			segCF * CFrame.new(0, wallHeight - 0.08, -0.18),
			theme.PrimaryColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		makePart(
			"PlasmaConduitUpper",
			Vector3.new(segLen, 0.28, wallThick + 1.08),
			segCF * CFrame.new(0, wallHeight - 0.48, -0.14),
			theme.AccentColor,
			Enum.Material.Neon,
			false,
			segModel
		)
		for idx, frac in ipairs({ -0.30, 0, 0.30 }) do
			makePart(
				"TitaniumArmorFin_" .. tostring(idx),
				Vector3.new(0.96, wallHeight + 0.42, wallThick + 0.72),
				segCF * CFrame.new(segLen * frac, (wallHeight + 0.42) * 0.5, -0.08),
				theme.TrimColor,
				Enum.Material.DiamondPlate,
				true,
				segModel
			)
		end

	else
		-- LEVEL 7 (145% zombie height): Obsidian-Gold Orbital Laser Citadel + LIVE 360-DEGREE TOP LASER RING!
		makePart(
			"OrbitalFortressCore",
			Vector3.new(segLen, wallHeight, wallThick),
			segCF * CFrame.new(0, wallHeight * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		makePart(
			"OrbitalInnerArmor",
			Vector3.new(segLen - 0.15, wallHeight * 0.92, 0.58),
			segCF * CFrame.new(0, wallHeight * 0.46, wallThick * 0.5 - 0.12),
			theme.SecondaryColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		local glacisH = math.min(2.95, wallHeight * 0.40)
		local glacisD = 2.25
		makeWedge(
			"OrbitalArmoredGlacis",
			Vector3.new(segLen - 0.1, glacisH, glacisD),
			segCF * CFrame.new(0, glacisH * 0.5, -(wallThick * 0.5 + glacisD * 0.5 - 0.12)),
			theme.SecondaryColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		-- Gold-trimmed heavy mid armor band & fortress parapet crown
		makePart(
			"OrbitalGoldArmorBelt",
			Vector3.new(segLen, 0.85, wallThick + 0.60),
			segCF * CFrame.new(0, wallHeight * 0.54, -0.08),
			theme.TrimColor,
			Enum.Material.Metal,
			true,
			segModel
		)
		makePart(
			"OrbitalParapetDeck",
			Vector3.new(segLen + 0.2, 0.82, wallThick + 1.12),
			segCF * CFrame.new(0, wallHeight - 0.06, -0.18),
			theme.PrimaryColor,
			Enum.Material.DiamondPlate,
			true,
			segModel
		)
		makePart(
			"OrbitalCrownGoldTrim",
			Vector3.new(segLen + 0.22, 0.24, wallThick + 1.18),
			segCF * CFrame.new(0, wallHeight + 0.36, -0.18),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			segModel
		)
		for idx, frac in ipairs({ -0.30, 0, 0.30 }) do
			makePart(
				"OrbitalRib_" .. tostring(idx),
				Vector3.new(1.02, wallHeight + 0.40, wallThick + 0.78),
				segCF * CFrame.new(segLen * frac, (wallHeight + 0.40) * 0.5, -0.08),
				theme.SecondaryColor,
				Enum.Material.DiamondPlate,
				true,
				segModel
			)
		end

		-- CONTINUOUS 360-DEGREE TOP LASER RING SURROUNDING THE BARRICADE!
		for beamIdx, yOff in ipairs({ 0.92, 1.56 }) do
			local outerBeam = makePart(
				"TopPerimeterLaser_" .. tostring(beamIdx),
				Vector3.new(segLen + 0.55, 0.34, 0.34),
				segCF * CFrame.new(0, wallHeight + yOff, -0.14),
				theme.AccentColor,
				Enum.Material.Neon,
				false,
				segModel
			)
			outerBeam.Transparency = 0.12
			outerBeam.CanQuery = false
			outerBeam.CastShadow = false
			table.insert(topLaserBeamParts, outerBeam)

			local innerCore = makePart(
				"TopPerimeterLaserCore_" .. tostring(beamIdx),
				Vector3.new(segLen + 0.55, 0.14, 0.14),
				segCF * CFrame.new(0, wallHeight + yOff, -0.14),
				Color3.fromRGB(255, 225, 232),
				Enum.Material.Neon,
				false,
				segModel
			)
			innerCore.CanQuery = false
			innerCore.CastShadow = false
		end
	end
end

-- Build a seamless Vertex Junction Pillar at every 15-degree corner so neighboring wall segments join with ZERO miter gaps!
local function buildCircularVertexPillar(
	pillarModel: Model,
	vertexCF: CFrame,
	wallHeight: number,
	wallThick: number,
	level: number,
	isGatewayPost: boolean,
	pillarIndex: number,
	isBreached: boolean,
	theme: any
)
	local diam = wallThick + (isGatewayPost and 1.15 or 0.88)
	local archClearY = math.max(wallHeight + 2.45, 7.6)
	local pillarH: number
	if isBreached then
		pillarH = isGatewayPost and (archClearY + 0.65) or math.max(1.6, wallHeight * 0.42)
	elseif isGatewayPost then
		pillarH = archClearY + 0.95
	else
		pillarH = wallHeight + ((level >= 5) and 1.25 or (level >= 4 and 0.72 or 0.45))
	end

	if level == 1 then
		-- Cylindrical rough timber junction post + basic metal collar
		makePart(
			"JunctionTimberPost",
			Vector3.new(pillarH, diam, diam),
			vertexCF * CFrame.new(0, pillarH * 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)),
			theme.SecondaryColor,
			Enum.Material.Wood,
			true,
			pillarModel,
			Enum.PartType.Cylinder
		)
		makePart(
			"PostMetalCollar",
			Vector3.new(0.32, diam + 0.16, diam + 0.16),
			vertexCF * CFrame.new(0, pillarH - 0.35, 0) * CFrame.Angles(0, 0, math.rad(90)),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel,
			Enum.PartType.Cylinder
		)
	elseif level == 2 then
		-- Square dark-timber & steel-banded junction post
		makePart(
			"ReinforcedJunctionPost",
			Vector3.new(diam, pillarH, diam),
			vertexCF * CFrame.new(0, pillarH * 0.5, 0),
			theme.SecondaryColor,
			Enum.Material.WoodPlanks,
			true,
			pillarModel
		)
		for _, bandFrac in ipairs({ 0.25, 0.75 }) do
			makePart(
				"SteelBand_" .. tostring(bandFrac),
				Vector3.new(diam + 0.22, 0.38, diam + 0.22),
				vertexCF * CFrame.new(0, pillarH * bandFrac, 0),
				theme.TrimColor,
				Enum.Material.DiamondPlate,
				false,
				pillarModel
			)
		end
		makePart(
			"PostSteelCap",
			Vector3.new(diam + 0.28, 0.30, diam + 0.28),
			vertexCF * CFrame.new(0, pillarH + 0.12, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel
		)
	elseif level == 3 then
		-- Industrial gray concrete & metal-capped pier
		makePart(
			"IndustrialPier",
			Vector3.new(diam, pillarH, diam),
			vertexCF * CFrame.new(0, pillarH * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.Concrete,
			true,
			pillarModel
		)
		makePart(
			"PierMetalSleeve",
			Vector3.new(diam + 0.24, pillarH * 0.34, diam + 0.24),
			vertexCF * CFrame.new(0, pillarH * 0.55, 0),
			theme.TrimColor,
			Enum.Material.DiamondPlate,
			false,
			pillarModel
		)
		makePart(
			"PierCapL3",
			Vector3.new(diam + 0.36, 0.42, diam + 0.36),
			vertexCF * CFrame.new(0, pillarH + 0.18, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel
		)
	elseif level == 4 then
		-- Heavy dark steel armored bastion pillar
		makePart(
			"ArmoredPillarL4",
			Vector3.new(diam, pillarH, diam),
			vertexCF * CFrame.new(0, pillarH * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.DiamondPlate,
			true,
			pillarModel
		)
		makePart(
			"PillarFootL4",
			Vector3.new(diam + 0.46, 0.85, diam + 0.46),
			vertexCF * CFrame.new(0, 0.425, 0),
			theme.SecondaryColor,
			Enum.Material.Metal,
			true,
			pillarModel
		)
		makePart(
			"PillarCollarL4",
			Vector3.new(diam + 0.34, 0.55, diam + 0.34),
			vertexCF * CFrame.new(0, pillarH - 0.55, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel
		)
		makePart(
			"PillarTrimL4",
			Vector3.new(diam + 0.26, 0.20, diam + 0.26),
			vertexCF * CFrame.new(0, pillarH + 0.12, 0),
			theme.AccentColor,
			Enum.Material.Neon,
			false,
			pillarModel
		)
	elseif level == 5 then
		-- Level 5: Towering armored circular citadel bastion with glowing accent lantern
		makePart(
			"CitadelBastionTower",
			Vector3.new(diam + 0.16, pillarH, diam + 0.16),
			vertexCF * CFrame.new(0, pillarH * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.DiamondPlate,
			true,
			pillarModel
		)
		makePart(
			"BastionBaseBlock",
			Vector3.new(diam + 0.62, 1.15, diam + 0.62),
			vertexCF * CFrame.new(0, 0.575, 0),
			theme.SecondaryColor,
			Enum.Material.Concrete,
			true,
			pillarModel
		)
		makePart(
			"BastionArmorCollar",
			Vector3.new(diam + 0.48, 0.68, diam + 0.48),
			vertexCF * CFrame.new(0, pillarH * 0.64, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel
		)
		makePart(
			"BastionCrownCap",
			Vector3.new(diam + 0.54, 0.46, diam + 0.54),
			vertexCF * CFrame.new(0, pillarH + 0.12, 0),
			theme.TrimColor,
			Enum.Material.DiamondPlate,
			false,
			pillarModel
		)
		local beacon = makePart(
			"BastionBeacon",
			Vector3.new(diam + 0.30, 0.36, diam + 0.30),
			vertexCF * CFrame.new(0, pillarH + 0.52, 0),
			isGatewayPost and COL_AMBER or theme.AccentColor,
			Enum.Material.Neon,
			false,
			pillarModel
		)
		-- Soft accent lighting on gateway bastions and every 3rd perimeter bastion (smooth performance)
		if isGatewayPost or (pillarIndex % 3 == 0) then
			local light = Instance.new("PointLight")
			light.Color = isGatewayPost and COL_AMBER or theme.AccentColor
			light.Brightness = 1.15
			light.Range = 20
			light.Shadows = false
			light.Parent = beacon
		end

	elseif level == 6 then
		-- Level 6: Obsidian-Titanium Bastion with Royal Violet Plasma Slits & Beacon
		local pH6 = isGatewayPost and pillarH or (wallHeight + 1.60)
		makePart(
			"TitaniumBastionTower",
			Vector3.new(diam + 0.24, pH6, diam + 0.24),
			vertexCF * CFrame.new(0, pH6 * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.DiamondPlate,
			true,
			pillarModel
		)
		makePart(
			"TitaniumBastionFoot",
			Vector3.new(diam + 0.72, 1.35, diam + 0.72),
			vertexCF * CFrame.new(0, 0.675, 0),
			theme.SecondaryColor,
			Enum.Material.Metal,
			true,
			pillarModel
		)
		makePart(
			"TitaniumBastionCollar",
			Vector3.new(diam + 0.58, 0.75, diam + 0.58),
			vertexCF * CFrame.new(0, pH6 * 0.62, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel
		)
		makePart(
			"TitaniumPlasmaCoreSlit",
			Vector3.new(0.45, pH6 * 0.68, diam + 0.36),
			vertexCF * CFrame.new(0, pH6 * 0.52, 0),
			theme.AccentColor,
			Enum.Material.Neon,
			false,
			pillarModel
		)
		local beacon = makePart(
			"TitaniumBastionBeacon",
			Vector3.new(diam + 0.36, 0.48, diam + 0.36),
			vertexCF * CFrame.new(0, pH6 + 0.26, 0),
			isGatewayPost and COL_AMBER or theme.AccentColor,
			Enum.Material.Neon,
			false,
			pillarModel
		)
		if isGatewayPost or (pillarIndex % 3 == 0) then
			local light = Instance.new("PointLight")
			light.Color = isGatewayPost and COL_AMBER or theme.AccentColor
			light.Brightness = 1.3
			light.Range = 22
			light.Shadows = false
			light.Parent = beacon
		end

	else
		-- Level 7: Obsidian-Gold Orbital Bastion crowned with TOP LASER EMITTER PYLON!
		local pH7 = isGatewayPost and (archClearY + 1.55) or (wallHeight + 1.95)
		makePart(
			"OrbitalBastionTower",
			Vector3.new(diam + 0.30, pH7, diam + 0.30),
			vertexCF * CFrame.new(0, pH7 * 0.5, 0),
			theme.PrimaryColor,
			Enum.Material.DiamondPlate,
			true,
			pillarModel
		)
		makePart(
			"OrbitalBastionFoot",
			Vector3.new(diam + 0.85, 1.45, diam + 0.85),
			vertexCF * CFrame.new(0, 0.725, 0),
			theme.SecondaryColor,
			Enum.Material.Metal,
			true,
			pillarModel
		)
		makePart(
			"OrbitalGoldCollarLow",
			Vector3.new(diam + 0.64, 0.55, diam + 0.64),
			vertexCF * CFrame.new(0, pH7 * 0.48, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel
		)
		makePart(
			"OrbitalGoldCrown",
			Vector3.new(diam + 0.70, 0.52, diam + 0.70),
			vertexCF * CFrame.new(0, pH7 - 0.24, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel
		)
		-- Sculpted Crimson Laser Emitter Pylon Orb linking the 360-degree Top Laser Ring!
		local emitterY = isGatewayPost and (archClearY + 1.45) or (wallHeight + 1.24)
		local emitterOrb = makePart(
			"LaserEmitterNode",
			Vector3.new(1.55, 1.55, 1.55),
			vertexCF * CFrame.new(0, emitterY, 0),
			theme.AccentColor,
			Enum.Material.Neon,
			false,
			pillarModel,
			Enum.PartType.Ball
		)
		makePart(
			"LaserEmitterCap",
			Vector3.new(diam * 0.52, 0.45, diam * 0.52),
			vertexCF * CFrame.new(0, pH7 + 0.38, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			pillarModel
		)
		if isGatewayPost or (pillarIndex % 2 == 0) then
			local light = Instance.new("PointLight")
			light.Color = theme.AccentColor
			light.Brightness = 1.45
			light.Range = 24
			light.Shadows = false
			light.Parent = emitterOrb
		end
	end
end

-- Build overhead Gateway Arch tying the two flanking Gateway Bastion Pillars cleanly across each cardinal opening
local function buildCardinalGatewayArch(
	archModel: Model,
	gateCF: CFrame,
	chord: number,
	wallHeight: number,
	wallThick: number,
	level: number,
	theme: any
)
	local archY = math.max(wallHeight + 2.45, 7.6)
	local span = chord + wallThick + 0.8
	local beamH = (level >= 4) and 1.25 or 0.92
	local beamD = wallThick + 0.45

	makePart(
		"GatewayArchBeam",
		Vector3.new(span, beamH, beamD),
		gateCF * CFrame.new(0, archY, 0),
		(level <= 2) and theme.SecondaryColor or theme.PrimaryColor,
		(level <= 2) and Enum.Material.WoodPlanks or theme.MetalMaterial,
		true,
		archModel
	)
	if level >= 3 then
		makePart(
			"GatewayArchTopPlate",
			Vector3.new(span + 0.4, 0.36, beamD + 0.32),
			gateCF * CFrame.new(0, archY + beamH * 0.5 + 0.18, 0),
			theme.TrimColor,
			Enum.Material.Metal,
			false,
			archModel
		)
	end
	if level >= 4 then
		makePart(
			"GatewayCautionBar",
			Vector3.new(span - 0.8, 0.24, beamD + 0.16),
			gateCF * CFrame.new(0, archY - beamH * 0.35, 0),
			COL_HAZARD_YELLOW,
			Enum.Material.SmoothPlastic,
			false,
			archModel
		)
	end
	if level >= 5 then
		makePart(
			"GatewayAccentStrip",
			Vector3.new(span - 1.2, 0.28, beamD + 0.28),
			gateCF * CFrame.new(0, archY + beamH * 0.15, 0),
			theme.AccentColor,
			Enum.Material.Neon,
			false,
			archModel
		)
	end
	if level >= 7 then
		-- Complete the 360-degree Top Laser Ring continuously over every cardinal gateway arch!
		for beamIdx, yOff in ipairs({ 0.92, 1.52 }) do
			local archLaser = makePart(
				"ArchTopLaser_" .. tostring(beamIdx),
				Vector3.new(span + 0.6, 0.34, 0.34),
				gateCF * CFrame.new(0, archY + beamH * 0.5 + yOff, 0),
				theme.AccentColor,
				Enum.Material.Neon,
				false,
				archModel
			)
			archLaser.Transparency = 0.12
			archLaser.CanQuery = false
			archLaser.CastShadow = false
			table.insert(topLaserBeamParts, archLaser)

			local archCore = makePart(
				"ArchTopLaserCore_" .. tostring(beamIdx),
				Vector3.new(span + 0.6, 0.14, 0.14),
				gateCF * CFrame.new(0, archY + beamH * 0.5 + yOff, 0),
				Color3.fromRGB(255, 225, 232),
				Enum.Material.Neon,
				false,
				archModel
			)
			archCore.CanQuery = false
			archCore.CastShadow = false
		end
	end
end

-- Build or rebuild an individual Circular Gateway Laser Gate (North/South/East/West)
local function rebuildGatewayLaserGeometry(gl: GatewayLaserState, layout: any, animate: boolean)
	gl.Model:ClearAllChildren()
	table.clear(gl.BeamParts)

	local segCount = GameConfig.DefenseUpgrades.CircularBarricade.SegmentCount or 24
	local stepRad = (math.pi * 2) / segCount
	local radius = getCircularRadiusFromLayout(layout)
	local center = layout.Center or Vector3.zero
	local midR = radius * math.cos(stepRad * 0.5)
	local chord = 2 * radius * math.sin(stepRad * 0.5)
	local outDir = SIDE_OUT_DIR[gl.Side]
	local gatePos = center + outDir * midR + Vector3.new(0, 0.40, 0)
	local gateCF = CFrame.lookAt(gatePos, gatePos + outDir)

	gl.GateCF = gateCF
	gl.Chord = chord

	if gl.Level <= 0 then
		return
	end

	local tier = GameConfig.DefenseUpgrades.GatewayLasers[gl.Level]
	if not tier then
		return
	end

	local halfSpan = chord * 0.5 - 0.15
	local beamSpan = math.max(4.0, chord - 0.30)

	-- Twin metallic laser emitter rails bolted onto the inner faces of the two Gateway Bastion Pillars
	for _, sx in ipairs({ -1, 1 }) do
		makePart(
			"LaserEmitterRail_" .. tostring(sx),
			Vector3.new(0.55, 6.2, 0.95),
			gateCF * CFrame.new(sx * halfSpan, 3.1, 0),
			COL_STEEL_DARK,
			Enum.Material.DiamondPlate,
			false,
			gl.Model
		)
		local strip = makePart(
			"LaserEmitterGlow_" .. tostring(sx),
			Vector3.new(0.24, 5.8, 0.36),
			gateCF * CFrame.new(sx * (halfSpan - 0.25), 3.1, 0),
			tier.BeamColor,
			Enum.Material.Neon,
			false,
			gl.Model
		)
		strip.CanQuery = false
	end

	-- Horizontal glowing plasma laser beams (CanCollide = false so players walk freely through!)
	local beamCount = tier.BeamCount or 3
	local minY, maxY = 1.15, 5.45
	for b = 1, beamCount do
		local frac = (beamCount == 1) and 0.5 or ((b - 1) / (beamCount - 1))
		local y = minY + frac * (maxY - minY)

		local beamOuter = makePart(
			"GatewayLaserBeam_" .. tostring(b),
			Vector3.new(beamSpan, 0.34, 0.34),
			gateCF * CFrame.new(0, y, 0),
			tier.BeamColor,
			Enum.Material.Neon,
			false,
			gl.Model
		)
		beamOuter.Transparency = 0.16
		beamOuter.CanQuery = false
		beamOuter.CastShadow = false
		table.insert(gl.BeamParts, beamOuter)

		local beamCore = makePart(
			"GatewayLaserCore_" .. tostring(b),
			Vector3.new(beamSpan, 0.12, 0.12),
			gateCF * CFrame.new(0, y, 0),
			tier.CoreColor,
			Enum.Material.Neon,
			false,
			gl.Model
		)
		beamCore.CanQuery = false
		beamCore.CastShadow = false
	end

	-- Level 3 Overcharged Grid adds crisscrossing diagonal plasma beams!
	if gl.Level >= 3 then
		local diagSpan = math.sqrt(beamSpan * beamSpan + 4.0 * 4.0)
		local diagAngle = math.atan2(4.0, beamSpan)
		for idx, ang in ipairs({ diagAngle, -diagAngle }) do
			local dBeam = makePart(
				"GatewayDiagLaser_" .. tostring(idx),
				Vector3.new(diagSpan, 0.22, 0.22),
				gateCF * CFrame.new(0, 3.3, 0) * CFrame.Angles(0, 0, ang),
				tier.BeamColor,
				Enum.Material.Neon,
				false,
				gl.Model
			)
			dBeam.Transparency = 0.22
			dBeam.CanQuery = false
			dBeam.CastShadow = false
			table.insert(gl.BeamParts, dBeam)
		end
	end

	-- Center laser gateway ambient glow
	local glowHost = makePart(
		"GatewayLaserLightHost",
		Vector3.new(0.4, 0.4, 0.4),
		gateCF * CFrame.new(0, 3.3, 0),
		tier.BeamColor,
		Enum.Material.Neon,
		false,
		gl.Model
	)
	glowHost.Transparency = 1
	glowHost.CanQuery = false
	glowHost.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = tier.BeamColor
	light.Brightness = 1.65
	light.Range = 18
	light.Shadows = false
	light.Parent = glowHost

	if animate then
		spawnConstructionBurst(gateCF * Vector3.new(0, 3.2, 0), tier.BeamColor, 26)
	end
end

local function rebuildAllGatewayLasers(layout: any)
	for _, side in ipairs(SIDES) do
		local gl = gatewayLasers[side]
		if gl then
			rebuildGatewayLaserGeometry(gl, layout, false)
		end
	end
end

-- Rebuild the entire 360-degree connected circular barricade around Main Core (zero gaps, synced to expansion radius)
local function rebuildCircularBarricade(cb: CircularBarricadeState, layout: any, animateMode: string?)
	cb.WallsModel:ClearAllChildren()
	cb.PillarsModel:ClearAllChildren()
	cb.ArchesModel:ClearAllChildren()
	table.clear(cb.SegmentHitboxes)
	table.clear(topLaserBeamParts)

	local segCount = GameConfig.DefenseUpgrades.CircularBarricade.SegmentCount or 24
	local stepRad = (math.pi * 2) / segCount
	local radius = getCircularRadiusFromLayout(layout)
	local center = layout.Center or Vector3.zero
	local groundY = 0.40

	local wallHeight, wallThick, heightRatio, zombieH = getBarricadeDimensionsForLevel(cb.Level)
	local theme = getTierTheme(cb.Level)
	local hpRatio = (cb.MaxHealth > 0) and math.clamp(cb.Health / cb.MaxHealth, 0, 1) or 0

	cb.CurrentRadius = radius
	cb.CurrentHeight = wallHeight

	Workspace:SetAttribute("CircularBarricadeLevel", cb.Level)
	Workspace:SetAttribute("CircularBarricadeHeight", wallHeight)
	Workspace:SetAttribute("CircularBarricadeHeightRatio", heightRatio)
	Workspace:SetAttribute("CircularBarricadeZombieHeight", math.floor(zombieH * 100 + 0.5) / 100)
	Workspace:SetAttribute("CircularBarricadeRadius", radius)

	local midR = radius * math.cos(stepRad * 0.5)
	local chord = 2 * radius * math.sin(stepRad * 0.5)
	local segLen = chord + wallThick * 0.42 -- overlaps smoothly inside shared vertex pillars (0.00 stud gap!)

	-- 1. Build all 20 solid connected wall segments & 4 cardinal gateway arches
	for i = 1, segCount do
		local theta = (i - 1) * stepRad
		local outDir = Vector3.new(math.sin(theta), 0, -math.cos(theta))
		local basePos = center + outDir * midR + Vector3.new(0, groundY, 0)
		local segCF = CFrame.lookAt(basePos, basePos + outDir)

		local gateSide = GATEWAY_INDEX_TO_SIDE[i]
		if gateSide then
			local archModel = Instance.new("Model")
			archModel.Name = "GatewayArch_" .. gateSide
			archModel.Parent = cb.ArchesModel
			buildCardinalGatewayArch(archModel, segCF, chord, wallHeight, wallThick, cb.Level, theme)
		else
			local segModel = Instance.new("Model")
			segModel.Name = string.format("WallSegment_%02d", i)
			segModel.Parent = cb.WallsModel
			buildCircularSegmentGeometry(segModel, segCF, segLen, wallHeight, wallThick, cb.Level, hpRatio, cb.Breached, theme)

			if not cb.Breached then
				table.insert(cb.SegmentHitboxes, {
					CF = segCF,
					HalfLen = segLen * 0.5,
					HalfThick = wallThick * 0.5 + 0.45,
				})
			end
		end
	end

	-- 2. Build all 24 Vertex Junction Pillars sealing every 15-degree miter connection seamlessly
	for k = 1, segCount do
		local phi = (k - 0.5) * stepRad
		local outDir = Vector3.new(math.sin(phi), 0, -math.cos(phi))
		local vPos = center + outDir * radius + Vector3.new(0, groundY, 0)
		local vertexCF = CFrame.lookAt(vPos, vPos + outDir)
		local isGatePost = (GATEWAY_VERTEX_SET[k] == true)

		local pModel = Instance.new("Model")
		pModel.Name = string.format("JunctionPillar_%02d", k)
		pModel.Parent = cb.PillarsModel
		buildCircularVertexPillar(pModel, vertexCF, wallHeight, wallThick, cb.Level, isGatePost, k, cb.Breached, theme)
	end

	-- 3. Reposition all 4 synchronized Cardinal Gateway Stations cleanly inside the ring & sync Gateway Lasers
	for _, side in ipairs(SIDES) do
		local st = cb.Stations[side]
		if st then
			local stCF = computeCircularGatewayStationCF(side, layout)
			st.StationPart.CFrame = stCF
			st.StatusLamp.CFrame = stCF * CFrame.new(0, 2.02, 0)
		end
	end
	rebuildAllGatewayLasers(layout)

	-- 4. Radial-wave rise animation & perimeter upgrade VFX when upgrading or rebuilding
	if animateMode == "Upgrade" or animateMode == "Repair" then
		local riseStuds = (animateMode == "Upgrade") and 1.85 or 1.15
		local tweenInfo = TweenInfo.new(0.56, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)

		local segOrder = 0
		for _, child in ipairs(cb.WallsModel:GetChildren()) do
			segOrder += 1
			local delaySec = (segOrder - 1) * 0.018
			for _, desc in ipairs(child:GetDescendants()) do
				if desc:IsA("BasePart") and desc.Name ~= "AntiClimbCap" then
					local targetCF = desc.CFrame
					desc.CFrame = targetCF - Vector3.new(0, riseStuds, 0)
					task.delay(delaySec, function()
						if desc.Parent then
							TweenService:Create(desc, tweenInfo, { CFrame = targetCF }):Play()
						end
					end)
				end
			end
		end

		local pillarOrder = 0
		for _, child in ipairs(cb.PillarsModel:GetChildren()) do
			pillarOrder += 1
			local delaySec = (pillarOrder - 1) * 0.015
			for _, desc in ipairs(child:GetDescendants()) do
				if desc:IsA("BasePart") then
					local targetCF = desc.CFrame
					desc.CFrame = targetCF - Vector3.new(0, riseStuds * 0.85, 0)
					task.delay(delaySec, function()
						if desc.Parent then
							TweenService:Create(desc, tweenInfo, { CFrame = targetCF }):Play()
						end
					end)
				end
			end
		end

		animateModelBuildIn(cb.ArchesModel, 1.0)

		if animateMode == "Upgrade" then
			spawnPerimeterUpgradeVFX(center, radius, wallHeight, cb.Level, theme.AccentColor)
		end
	end
end

local function refreshCircularBarricadeUI(cb: CircularBarricadeState)
	local ratio = (cb.MaxHealth > 0) and math.clamp(cb.Health / cb.MaxHealth, 0, 1) or 0
	local statusColor = (cb.Breached or ratio <= 0) and COL_RED
		or (ratio < 0.45 and COL_AMBER)
		or COL_GREEN

	local _, _, heightRatio = getBarricadeDimensionsForLevel(cb.Level)
	local heightPct = math.floor(heightRatio * 100 + 0.5)
	local repairCost = DefenseUpgradeService.CalculateRepairCost("Barricade", cb.Level, cb.Health, cb.MaxHealth)
	local barMaxLevel = GameConfig.DefenseUpgrades.BarricadeMaxLevel or 7

	for _, side in ipairs(SIDES) do
		local st = cb.Stations[side]
		if not st then
			continue
		end
		local gl = gatewayLasers[side]
		local glLv = gl and gl.Level or 0
		local laserTag = (glLv > 0) and string.format(" • LASER LV.%d", glLv) or ""

		st.StatusLamp.Color = statusColor
		if cb.Level >= 7 then
			st.BillboardTitle.Text = string.format("LASER WALL • LV.%d (%d%% H)%s", cb.Level, heightPct, laserTag)
		else
			st.BillboardTitle.Text = string.format("CIRCULAR WALL • LV.%d (%d%% H)%s", cb.Level, heightPct, laserTag)
		end
		if cb.Breached then
			st.BillboardHP.Text = string.format("BREACHED! (0 / %d)", cb.MaxHealth)
			st.BillboardHP.TextColor3 = COL_RED
		else
			st.BillboardHP.Text = string.format("%d / %d HP", math.ceil(cb.Health), cb.MaxHealth)
			st.BillboardHP.TextColor3 = Color3.fromRGB(195, 206, 218)
		end
		st.BillboardFill.Size = UDim2.fromScale(ratio, 1)
		st.BillboardFill.BackgroundColor3 = statusColor

		if cb.Breached or repairCost > 0 then
			st.Prompt.ActionText = string.format("Repair ($%d) / Upgrade & Laser", repairCost)
		elseif cb.Level < barMaxLevel then
			local nextTier = GameConfig.DefenseUpgrades.Barricades[cb.Level + 1]
			st.Prompt.ActionText = string.format("Upgrade Wall ($%d) / Laser Gate", nextTier.Cost)
		elseif glLv < (GameConfig.DefenseUpgrades.LaserGateMaxLevel or 3) then
			local nextGL = GameConfig.DefenseUpgrades.GatewayLasers[glLv + 1]
			st.Prompt.ActionText = string.format("%s Laser Gate ($%d)", (glLv == 0 and "Install" or "Upgrade"), nextGL.Cost)
		else
			st.Prompt.ActionText = "Inspect Laser Wall (MAX)"
		end
		st.Prompt.ObjectText = string.format("%s Gateway • Wall Lv.%d", side, cb.Level)
	end
end

local function createCircularBarricade(layout: any): CircularBarricadeState
	-- Remove any legacy per-side BarricadeSection_* models
	barricadesFolder:ClearAllChildren()

	local model = ensureModel(barricadesFolder, "CircularBarricade")
	local wallsModel = ensureModel(model, "WallSegments")
	local pillarsModel = ensureModel(model, "JunctionPillars")
	local archesModel = ensureModel(model, "GatewayArches")
	local lasersModel = ensureModel(model, "GatewayLasers")
	local stationsModel = ensureModel(model, "Stations")

	table.clear(gatewayLasers)
	local stations: { [SideName]: CircularStationRef } = {}
	for _, side in ipairs(SIDES) do
		local glModel = ensureModel(lasersModel, "GatewayLaser_" .. side)
		gatewayLasers[side] = {
			Side = side,
			Level = 0,
			Owner = nil,
			Model = glModel,
			GateCF = CFrame.new(),
			Chord = 10.6,
			BeamParts = {},
		}

		local stCF = computeCircularGatewayStationCF(side, layout)
		local stationPart = makePart(
			"CircularStation_" .. side,
			Vector3.new(1.35, 3.8, 1.35),
			stCF,
			COL_STEEL_DARK,
			Enum.Material.Metal,
			true,
			stationsModel
		)
		local statusLamp = makePart(
			"StatusLamp_" .. side,
			Vector3.new(1.48, 0.30, 1.48),
			stCF * CFrame.new(0, 2.02, 0),
			COL_GREEN,
			Enum.Material.Neon,
			false,
			stationsModel
		)

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "DefensePrompt"
		prompt.ActionText = "Circular Barricade & Laser Gate"
		prompt.ObjectText = side .. " Gateway • Wall Lv.1"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 16
		prompt.RequiresLineOfSight = false
		prompt:SetAttribute("DefenseTargetType", "Barricade")
		prompt:SetAttribute("DefenseTargetId", side)
		prompt.Parent = stationPart

		local titleLbl, hpLbl, fill = attachStatusBillboard(stationPart, "CIRCULAR WALL • LV.1")
		stations[side] = {
			Side = side,
			StationPart = stationPart,
			StatusLamp = statusLamp,
			Prompt = prompt,
			BillboardTitle = titleLbl,
			BillboardHP = hpLbl,
			BillboardFill = fill,
		}
	end

	local lv1 = GameConfig.DefenseUpgrades.Barricades[1]
	local cb: CircularBarricadeState = {
		Level = 1,
		Health = lv1.MaxHealth,
		MaxHealth = lv1.MaxHealth,
		Breached = false,
		CurrentRadius = getCircularRadiusFromLayout(layout),
		CurrentHeight = 3.12,
		Model = model,
		WallsModel = wallsModel,
		PillarsModel = pillarsModel,
		ArchesModel = archesModel,
		LasersModel = lasersModel,
		Stations = stations,
		SegmentHitboxes = {},
	}

	rebuildCircularBarricade(cb, layout, nil)
	refreshCircularBarricadeUI(cb)
	return cb
end

local function disableLegacyFlatBarricades()
	local containers: { Instance? } = {
		Workspace:FindFirstChild("CourtyardProps"),
		Workspace:FindFirstChild("BaseExpansions") and Workspace.BaseExpansions:FindFirstChild("BaseBarricades"),
	}
	for _, container in ipairs(containers) do
		if not container then
			continue
		end
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("BasePart") then
				local n = child.Name
				if string.sub(n, 1, 10) == "Barricade_" or string.sub(n, 1, 16) == "BarricadeStripe_" or string.sub(n, 1, 15) == "CornerBarricade" then
					child.Transparency = 1
					child.CanCollide = false
					child.CanQuery = false
					child.CastShadow = false
				end
			end
		end
	end
end

-- ============================ 3. MAIN POWER CORE 5-TIER COLORS, FX & ANIMATIONS ============================

function DefenseUpgradeService.GetCoreVisualTheme(levelOverride: number?): any
	local visuals = GameConfig.DefenseUpgrades.CoreVisuals
	local lv = math.clamp(levelOverride or coreLevel, 1, GameConfig.DefenseUpgrades.MaxLevel)
	return (visuals and visuals[lv]) or {
		Name = "Electric Cyan Reactor",
		CoreColor = COL_CYAN,
		SecondaryColor = Color3.fromRGB(140, 240, 255),
		Scale = 1.0,
		SpinSpeed = 0.85,
		BobSpeed = 2.1,
		BobAmp = 0.40,
		PulseAmp = 0.0,
		RingCount = 0,
		OrbiterCount = 0,
		HasSpire = false,
	}
end

-- Build live animated orbiting gyroscope rings, floating shards, and Lv.5 spire around the central CorePart
local function buildCoreOrbitFX(coreModel: Model, level: number)
	local fx = ensureModel(coreModel, "CoreFX")
	fx:ClearAllChildren()
	coreFXModel = fx
	table.clear(coreOrbitRings)
	table.clear(coreOrbitShards)
	coreSpirePart = nil

	local vis = DefenseUpgradeService.GetCoreVisualTheme(level)
	local corePart = coreModel:FindFirstChild("CorePart")
	local centerPos = (corePart and corePart:IsA("BasePart")) and corePart.Position or Vector3.new(0, 6.5, 0)

	if corePart and corePart:IsA("BasePart") then
		if not coreOriginalSize then
			coreOriginalSize = corePart.Size
		end
		corePart.Color = vis.CoreColor
		corePart.Size = coreOriginalSize * (vis.Scale or 1.0)
		local light = corePart:FindFirstChildOfClass("PointLight")
		if light then
			light.Color = vis.CoreColor
		end
	end

	-- Tint PedestalBase rim/top subtly if a PedestalGlow or similar exists, and add a glowing reactor ring on Pedestal
	local pedBase = coreModel:FindFirstChild("PedestalBase")
	if pedBase and pedBase:IsA("BasePart") then
		local pedRing = makePart(
			"CorePedestalGlow",
			Vector3.new(pedBase.Size.X + 0.35, 0.24, pedBase.Size.Z + 0.35),
			CFrame.new(pedBase.Position.X, pedBase.Position.Y + pedBase.Size.Y * 0.5 + 0.10, pedBase.Position.Z),
			vis.CoreColor,
			Enum.Material.Neon,
			false,
			fx
		)
		pedRing.CanQuery = false
		pedRing.CastShadow = false
	end

	-- 1. Gyroscope containment rings (Lv.2 = 1 ring, Lv.3 = 2 rings, Lv.4-5 = 3 intersecting 3D rings!)
	local ringSpecs = {
		{ Radius = 3.15, TiltX = math.rad(22), TiltZ = math.rad(14), Speed = 1.35, Col = vis.CoreColor },
		{ Radius = 3.85, TiltX = math.rad(-48), TiltZ = math.rad(32), Speed = -1.75, Col = vis.SecondaryColor },
		{ Radius = 4.55, TiltX = math.rad(68), TiltZ = math.rad(-42), Speed = 2.15, Col = vis.CoreColor },
	}
	local ringCount = vis.RingCount or 0
	for rIdx = 1, math.min(ringCount, #ringSpecs) do
		local spec = ringSpecs[rIdx]
		local segs = 12
		local step = (math.pi * 2) / segs
		local chordLen = 2 * spec.Radius * math.sin(step * 0.5) + 0.14
		local parts: { BasePart } = {}
		for s = 1, segs do
			local p = makePart(
				string.format("GyroRing_%d_%d", rIdx, s),
				Vector3.new(chordLen, 0.22, 0.22),
				CFrame.new(centerPos),
				spec.Col,
				Enum.Material.Neon,
				false,
				fx
			)
			p.Transparency = 0.14
			p.CanQuery = false
			p.CastShadow = false
			table.insert(parts, p)
		end
		table.insert(coreOrbitRings, {
			Parts = parts,
			Radius = spec.Radius,
			TiltX = spec.TiltX,
			TiltZ = spec.TiltZ,
			Speed = spec.Speed,
		})
	end

	-- 2. Orbiting glowing energy shards (Lv.3 = 2, Lv.4 = 4, Lv.5 = 6)
	local shardCount = vis.OrbiterCount or 0
	for sIdx = 1, shardCount do
		local phase = ((sIdx - 1) / math.max(1, shardCount)) * math.pi * 2
		local shard = makePart(
			"OrbitShard_" .. tostring(sIdx),
			Vector3.new(0.68, 0.68, 0.68),
			CFrame.new(centerPos),
			(sIdx % 2 == 1) and vis.SecondaryColor or vis.CoreColor,
			Enum.Material.Neon,
			false,
			fx
		)
		shard.CanQuery = false
		shard.CastShadow = false
		table.insert(coreOrbitShards, {
			Part = shard,
			Radius = 3.55 + (sIdx % 2) * 0.95,
			Phase = phase,
			Speed = (sIdx % 2 == 1) and 1.85 or -1.45,
			Inclination = ((sIdx % 3) - 1) * 0.55,
		})
	end

	-- 3. Lv.5 Supernova Energy Beam Spire shooting skyward through the core!
	if vis.HasSpire then
		local spire = makePart(
			"SupernovaSpire",
			Vector3.new(18.0, 1.15, 1.15),
			CFrame.new(centerPos + Vector3.new(0, 6.0, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			vis.SecondaryColor,
			Enum.Material.Neon,
			false,
			fx,
			Enum.PartType.Cylinder
		)
		spire.Transparency = 0.62
		spire.CanQuery = false
		spire.CastShadow = false
		coreSpirePart = spire
	end
end

-- Called every Heartbeat by GameManager to drive level-distinct Main Core colors, pulsing & orbiting animations
function DefenseUpgradeService.StepCoreAnimation(
	corePart: BasePart,
	coreLight: PointLight?,
	coreBaseY: number,
	t: number,
	coreFlashUntil: number,
	coreHP: number,
	coreMaxHP: number
): Color3
	local vis = DefenseUpgradeService.GetCoreVisualTheme(coreLevel)
	local ratio = coreHP / math.max(1, coreMaxHP)

	local activeColor: Color3
	local accentColor: Color3 = vis.SecondaryColor
	if t < coreFlashUntil then
		activeColor = Color3.fromRGB(255, 45, 45)
	elseif ratio <= 0.25 then
		local warnBlend = (math.sin(t * 9.0) + 1) * 0.5
		activeColor = Color3.fromRGB(255, 50, 45):Lerp(Color3.fromRGB(255, 165, 45), warnBlend)
	elseif coreLevel >= 5 then
		-- Level 5 Supernova smoothly pulses between blazing Crimson and Molten Gold!
		local blend = (math.sin(t * 3.0) + 1) * 0.5
		activeColor = vis.CoreColor:Lerp(vis.SecondaryColor, blend * 0.72)
		accentColor = vis.SecondaryColor:Lerp(vis.CoreColor, blend * 0.65)
	else
		activeColor = vis.CoreColor
	end

	-- Level-distinct levitation & rotation motion
	local hoverY = coreBaseY + math.sin(t * vis.BobSpeed) * vis.BobAmp
	local swayX = (coreLevel >= 3) and (math.sin(t * (vis.BobSpeed * 0.5)) * (0.12 * (coreLevel - 2))) or 0
	local swayZ = (coreLevel >= 4) and (math.cos(t * (vis.BobSpeed * 0.5)) * (0.12 * (coreLevel - 3))) or 0
	local rotX = math.sin(t * (1.2 + coreLevel * 0.35)) * (0.16 + coreLevel * 0.14)
	local rotY = t * vis.SpinSpeed
	local rotZ = math.cos(t * (1.0 + coreLevel * 0.30)) * (0.16 + coreLevel * 0.14)

	local coreCenter = Vector3.new(swayX, hoverY, swayZ)
	corePart.CFrame = CFrame.new(coreCenter) * CFrame.Angles(rotX, rotY, rotZ)
	corePart.Color = activeColor

	if not coreOriginalSize then
		coreOriginalSize = corePart.Size
	end
	local pulseMult = 1 + math.sin(t * (3.2 + coreLevel * 0.7)) * (vis.PulseAmp or 0)
	corePart.Size = coreOriginalSize * ((vis.Scale or 1.0) * pulseMult)

	if coreLight then
		coreLight.Color = activeColor
		local baseBright = 2.2 + coreLevel * 0.35
		coreLight.Brightness = (t < coreFlashUntil) and 4.5 or (baseBright + math.sin(t * 3.8) * 0.45)
		coreLight.Range = 22 + coreLevel * 4.5
	end

	-- Animate 3D spinning gyroscope containment rings around the live core center
	for rIdx, ring in ipairs(coreOrbitRings) do
		local segs = #ring.Parts
		local step = (math.pi * 2) / math.max(1, segs)
		local ringCF = CFrame.new(coreCenter)
			* CFrame.Angles(ring.TiltX + math.sin(t * 0.8 + rIdx) * 0.25, t * ring.Speed, ring.TiltZ + math.cos(t * 0.7 + rIdx) * 0.25)
		local midR = ring.Radius * math.cos(step * 0.5)
		for s, part in ipairs(ring.Parts) do
			if part.Parent then
				local ang = (s - 1) * step
				local localPos = Vector3.new(math.sin(ang) * midR, 0, -math.cos(ang) * midR)
				local localLook = CFrame.lookAt(localPos, localPos + Vector3.new(math.sin(ang), 0, -math.cos(ang)))
				part.CFrame = ringCF * localLook
				if coreLevel >= 5 then
					part.Color = (rIdx % 2 == 1) and activeColor or accentColor
				end
			end
		end
	end

	-- Animate orbiting energy shards
	for idx, shard in ipairs(coreOrbitShards) do
		if shard.Part.Parent then
			local a = t * shard.Speed + shard.Phase
			local ox = math.cos(a) * shard.Radius
			local oz = math.sin(a) * shard.Radius
			local oy = math.sin(a * 2.0 + idx) * (0.95 + math.abs(shard.Inclination) * 1.1)
			shard.Part.CFrame = CFrame.new(coreCenter + Vector3.new(ox, oy, oz))
				* CFrame.Angles(t * 2.4 + idx, t * 3.1, t * 1.9)
			if coreLevel >= 5 then
				shard.Part.Color = (idx % 2 == 1) and accentColor or activeColor
			end
		end
	end

	-- Animate Lv.5 Supernova Energy Spire
	if coreSpirePart and coreSpirePart.Parent then
		local spireDiam = 1.05 + math.sin(t * 5.0) * 0.28
		coreSpirePart.Size = Vector3.new(20.0, spireDiam, spireDiam)
		coreSpirePart.CFrame = CFrame.new(coreCenter + Vector3.new(0, 6.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
		coreSpirePart.Color = accentColor
		coreSpirePart.Transparency = 0.55 + math.sin(t * 4.2) * 0.14
	end

	return activeColor
end

local function rebuildMainCoreGeometry(level: number, animate: boolean)
	local coreModel = Workspace:FindFirstChild("PowerCore")
	if not coreModel or not coreModel:IsA("Model") then
		return
	end

	for _, child in ipairs(coreModel:GetChildren()) do
		if child:IsA("BasePart") and (child.Name == "CorePylon" or child.Name == "PylonCap") then
			child.Transparency = 1
			child.CanCollide = false
			child.CanQuery = false
			child.CastShadow = false
		end
	end

	local struct = ensureModel(coreModel, "CoreStructure")
	struct:ClearAllChildren()
	coreStructureModel = struct

	local theme = getTierTheme(level)
	local vis = DefenseUpgradeService.GetCoreVisualTheme(level)
	local coreGlow = vis.CoreColor
	local coreSec = vis.SecondaryColor
	local c = Vector3.new(0, 0, 0)
	local corners = {
		{ sx = -1, sz = -1 },
		{ sx = 1, sz = -1 },
		{ sx = -1, sz = 1 },
		{ sx = 1, sz = 1 },
	}
	local cardinals = {
		{ name = "N", dir = Vector3.new(0, 0, -1) },
		{ name = "S", dir = Vector3.new(0, 0, 1) },
		{ name = "E", dir = Vector3.new(1, 0, 0) },
		{ name = "W", dir = Vector3.new(-1, 0, 0) },
	}

	if level == 1 then
		-- LEVEL 1: Basic Industrial Core (Electric Cyan glow + Natural Wood & Metal pylons)
		for idx, q in ipairs(corners) do
			makePart("PylonL1_" .. tostring(idx), Vector3.new(1.25, 4.4, 1.25), CFrame.new(q.sx * 4.2, 3.05, q.sz * 4.2), theme.PrimaryColor, Enum.Material.Wood, true, struct)
			makePart("PylonCollarL1_" .. tostring(idx), Vector3.new(1.42, 0.55, 1.42), CFrame.new(q.sx * 4.2, 1.25, q.sz * 4.2), theme.TrimColor, Enum.Material.Metal, true, struct)
			makePart("PylonCapL1_" .. tostring(idx), Vector3.new(1.38, 0.35, 1.38), CFrame.new(q.sx * 4.2, 5.4, q.sz * 4.2), coreGlow, Enum.Material.Neon, false, struct)
		end

	elseif level == 2 then
		-- LEVEL 2: Emerald Overdrive Core (Emerald Green glow + Dark Wood & Reinforced Steel)
		makePart("TimberCollarL2", Vector3.new(11.0, 0.45, 11.0), CFrame.new(0, 1.05, 0), theme.PrimaryColor, Enum.Material.WoodPlanks, true, struct)
		makePart("DiamondCollarL2", Vector3.new(10.4, 0.55, 10.4), CFrame.new(0, 1.42, 0), theme.TrimColor, Enum.Material.DiamondPlate, true, struct)
		for idx, q in ipairs(corners) do
			local x, z = q.sx * 4.7, q.sz * 4.7
			makePart("ReinforcedCol_" .. tostring(idx), Vector3.new(1.75, 5.8, 1.75), CFrame.new(x, 3.75, z), Color3.fromRGB(36, 56, 48), Enum.Material.Metal, true, struct)
			makePart("ColSteelBand_" .. tostring(idx), Vector3.new(1.98, 0.72, 1.98), CFrame.new(x, 3.75, z), theme.TrimColor, Enum.Material.DiamondPlate, false, struct)
			makePart("ColFoot_" .. tostring(idx), Vector3.new(2.2, 0.75, 2.2), CFrame.new(x, 1.25, z), theme.TrimColor, Enum.Material.DiamondPlate, true, struct)
			local cap = makePart("ColCap_" .. tostring(idx), Vector3.new(1.9, 0.46, 1.9), CFrame.new(x, 6.85, z), coreGlow, Enum.Material.Neon, false, struct)
			local light = Instance.new("PointLight")
			light.Color = coreGlow
			light.Brightness = 1.0
			light.Range = 16
			light.Shadows = false
			light.Parent = cap
		end
		for _, zSign in ipairs({ -1, 1 }) do
			makePart("CrossTieZ_" .. tostring(zSign), Vector3.new(8.2, 0.55, 0.55), CFrame.new(0, 3.4, zSign * 4.7), theme.TrimColor, Enum.Material.Metal, true, struct)
		end
		for _, xSign in ipairs({ -1, 1 }) do
			makePart("CrossTieX_" .. tostring(xSign), Vector3.new(0.55, 0.55, 8.2), CFrame.new(xSign * 4.7, 3.4, 0), theme.TrimColor, Enum.Material.Metal, true, struct)
		end

	elseif level == 3 then
		-- LEVEL 3: Solar Gold Fusion Core (Blazing Solar Gold glow + Armored Industrial Plinth)
		makePart("ArmoredPlinthL3", Vector3.new(11.6, 1.15, 11.6), CFrame.new(0, 1.42, 0), Color3.fromRGB(76, 68, 56), Enum.Material.Concrete, true, struct)
		for _, side in ipairs(cardinals) do
			local cf = CFrame.lookAt(side.dir * 6.5 + Vector3.new(0, 1.55, 0), side.dir * 12 + Vector3.new(0, 1.55, 0))
			makeWedge("BlastApron_" .. side.name, Vector3.new(7.4, 1.5, 1.8), cf, Color3.fromRGB(108, 92, 62), Enum.Material.DiamondPlate, true, struct)
		end
		for idx, q in ipairs(corners) do
			local x, z = q.sx * 5.2, q.sz * 5.2
			makePart("ArmorPier_" .. tostring(idx), Vector3.new(2.1, 7.2, 2.1), CFrame.new(x, 4.45, z), Color3.fromRGB(68, 62, 54), Enum.Material.DiamondPlate, true, struct)
			makePart("ArmorBrace_" .. tostring(idx), Vector3.new(2.45, 0.85, 2.45), CFrame.new(x, 4.2, z), coreGlow, Enum.Material.Metal, false, struct)
			local cap = makePart("ArmorBeacon_" .. tostring(idx), Vector3.new(2.2, 0.48, 2.2), CFrame.new(x, 8.25, z), coreGlow, Enum.Material.Neon, false, struct)
			local light = Instance.new("PointLight")
			light.Color = coreGlow
			light.Brightness = 1.25
			light.Range = 20
			light.Shadows = false
			light.Parent = cap
		end
		for _, zSign in ipairs({ -1, 1 }) do
			makePart("RingBarZ_" .. tostring(zSign), Vector3.new(9.6, 0.72, 0.75), CFrame.new(0, 7.2, zSign * 5.2), Color3.fromRGB(156, 124, 52), Enum.Material.Metal, false, struct)
		end
		for _, xSign in ipairs({ -1, 1 }) do
			makePart("RingBarX_" .. tostring(xSign), Vector3.new(0.75, 0.72, 9.6), CFrame.new(xSign * 5.2, 7.2, 0), Color3.fromRGB(156, 124, 52), Enum.Material.Metal, false, struct)
		end

	elseif level == 4 then
		-- LEVEL 4: Quantum Violet Plasma Core (Electric Purple/Magenta glow + Dark Titanium Gantry)
		makePart("HeavyPlinthL4", Vector3.new(12.6, 1.35, 12.6), CFrame.new(0, 1.52, 0), Color3.fromRGB(40, 34, 56), Enum.Material.Metal, true, struct)
		makePart("DeckPlateL4", Vector3.new(11.4, 0.45, 11.4), CFrame.new(0, 2.38, 0), Color3.fromRGB(58, 44, 82), Enum.Material.DiamondPlate, true, struct)
		for _, side in ipairs(cardinals) do
			local cf = CFrame.lookAt(side.dir * 7.2 + Vector3.new(0, 1.75, 0), side.dir * 14 + Vector3.new(0, 1.75, 0))
			makeWedge("GantryApron_" .. side.name, Vector3.new(8.2, 1.9, 2.1), cf, Color3.fromRGB(68, 52, 96), Enum.Material.DiamondPlate, true, struct)
		end
		for idx, q in ipairs(corners) do
			local x, z = q.sx * 5.7, q.sz * 5.7
			makePart("GantryPier_" .. tostring(idx), Vector3.new(2.35, 9.2, 2.35), CFrame.new(x, 5.45, z), Color3.fromRGB(44, 34, 62), Enum.Material.DiamondPlate, true, struct)
			makePart("PierRibMid_" .. tostring(idx), Vector3.new(2.75, 0.85, 2.75), CFrame.new(x, 5.2, z), Color3.fromRGB(88, 66, 124), Enum.Material.Metal, false, struct)
			makePart("ConduitStrip_" .. tostring(idx), Vector3.new(0.48, 7.2, 0.48), CFrame.new(q.sx * 4.55, 5.5, q.sz * 4.55), coreGlow, Enum.Material.Neon, false, struct)
			local cap = makePart("GantryBeacon_" .. tostring(idx), Vector3.new(2.5, 0.54, 2.5), CFrame.new(x, 10.25, z), coreSec, Enum.Material.Neon, false, struct)
			local light = Instance.new("PointLight")
			light.Color = coreGlow
			light.Brightness = 1.4
			light.Range = 24
			light.Shadows = false
			light.Parent = cap
		end
		for _, zSign in ipairs({ -1, 1 }) do
			makePart("GantryBeamZ_" .. tostring(zSign), Vector3.new(11.6, 0.95, 0.95), CFrame.new(0, 9.8, zSign * 5.7), Color3.fromRGB(64, 48, 92), Enum.Material.Metal, false, struct)
		end
		for _, xSign in ipairs({ -1, 1 }) do
			makePart("GantryBeamX_" .. tostring(xSign), Vector3.new(0.95, 0.95, 11.6), CFrame.new(xSign * 5.7, 9.8, 0), Color3.fromRGB(64, 48, 92), Enum.Material.Metal, false, struct)
		end
		makePart("CrownArchA", Vector3.new(15.6, 0.72, 0.72), CFrame.new(0, 10.4, 0) * CFrame.Angles(0, math.rad(45), 0), Color3.fromRGB(92, 68, 130), Enum.Material.Metal, false, struct)
		makePart("CrownArchB", Vector3.new(15.6, 0.72, 0.72), CFrame.new(0, 10.4, 0) * CFrame.Angles(0, math.rad(-45), 0), Color3.fromRGB(92, 68, 130), Enum.Material.Metal, false, struct)

	else
		-- LEVEL 5: Supernova Crimson-Gold Citadel Core (Obsidian-Gold Fortress + Pulsing Crimson/Gold Energy!)
		makePart("CitadelBaseL5", Vector3.new(14.0, 1.55, 14.0), CFrame.new(0, 1.62, 0), Color3.fromRGB(36, 30, 34), Enum.Material.Concrete, true, struct)
		makePart("CitadelDeckL5", Vector3.new(12.4, 0.65, 12.4), CFrame.new(0, 2.68, 0), Color3.fromRGB(28, 26, 32), Enum.Material.DiamondPlate, true, struct)
		makePart("CitadelTrimL5", Vector3.new(12.6, 0.28, 12.6), CFrame.new(0, 3.04, 0), coreSec, Enum.Material.Neon, false, struct)
		for _, side in ipairs(cardinals) do
			local cf = CFrame.lookAt(side.dir * 7.9 + Vector3.new(0, 1.95, 0), side.dir * 16 + Vector3.new(0, 1.95, 0))
			makeWedge("CitadelRam_" .. side.name, Vector3.new(8.8, 2.3, 2.3), cf, Color3.fromRGB(62, 46, 42), Enum.Material.DiamondPlate, true, struct)
			local wallPos = side.dir * 6.2 + Vector3.new(0, 4.15, 0)
			local isNS = math.abs(side.dir.Z) > 0.5
			makePart("CitadelShield_" .. side.name, isNS and Vector3.new(7.0, 2.1, 0.95) or Vector3.new(0.95, 2.1, 7.0), CFrame.new(wallPos), Color3.fromRGB(34, 30, 36), Enum.Material.DiamondPlate, true, struct)
		end
		for idx, q in ipairs(corners) do
			local x, z = q.sx * 6.2, q.sz * 6.2
			makePart("CitadelTower_" .. tostring(idx), Vector3.new(2.8, 11.2, 2.8), CFrame.new(x, 6.45, z), Color3.fromRGB(28, 26, 32), Enum.Material.DiamondPlate, true, struct)
			makePart("TowerCollarLow_" .. tostring(idx), Vector3.new(3.25, 0.95, 3.25), CFrame.new(x, 4.5, z), Color3.fromRGB(218, 168, 46), Enum.Material.Metal, false, struct)
			makePart("TowerCollarHigh_" .. tostring(idx), Vector3.new(3.25, 0.95, 3.25), CFrame.new(x, 8.8, z), Color3.fromRGB(218, 168, 46), Enum.Material.Metal, false, struct)
			makePart("TowerConduit_" .. tostring(idx), Vector3.new(0.58, 9.4, 0.58), CFrame.new(q.sx * 4.85, 6.6, q.sz * 4.85), coreGlow, Enum.Material.Neon, false, struct)
			local lantern = makePart("CitadelBeacon_" .. tostring(idx), Vector3.new(2.95, 0.72, 2.95), CFrame.new(x, 12.35, z), coreGlow, Enum.Material.Neon, false, struct)
			local light = Instance.new("PointLight")
			light.Color = coreGlow
			light.Brightness = 1.75
			light.Range = 30
			light.Shadows = false
			light.Parent = lantern
		end
		for _, zSign in ipairs({ -1, 1 }) do
			makePart("CrownRingZ_" .. tostring(zSign), Vector3.new(12.8, 1.1, 1.15), CFrame.new(0, 11.4, zSign * 6.2), Color3.fromRGB(48, 38, 42), Enum.Material.DiamondPlate, false, struct)
		end
		for _, xSign in ipairs({ -1, 1 }) do
			makePart("CrownRingX_" .. tostring(xSign), Vector3.new(1.15, 1.1, 12.8), CFrame.new(xSign * 6.2, 11.4, 0), Color3.fromRGB(48, 38, 42), Enum.Material.DiamondPlate, false, struct)
		end
		makePart("CitadelArchA", Vector3.new(17.2, 0.95, 0.95), CFrame.new(0, 12.15, 0) * CFrame.Angles(0, math.rad(45), 0), Color3.fromRGB(218, 168, 46), Enum.Material.Metal, false, struct)
		makePart("CitadelArchB", Vector3.new(17.2, 0.95, 0.95), CFrame.new(0, 12.15, 0) * CFrame.Angles(0, math.rad(-45), 0), Color3.fromRGB(218, 168, 46), Enum.Material.Metal, false, struct)
		makePart("CitadelCrownHub", Vector3.new(3.2, 1.15, 3.2), CFrame.new(0, 12.35, 0), coreSec, Enum.Material.Neon, false, struct)

		local emitterHost = makePart("CitadelEmitter", Vector3.new(3.0, 0.2, 3.0), CFrame.new(c + Vector3.new(0, 3.4, 0)), coreGlow, Enum.Material.Neon, false, struct)
		emitterHost.Transparency = 1
		local pe = Instance.new("ParticleEmitter")
		pe.Color = ColorSequence.new(coreGlow, coreSec)
		pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.28), NumberSequenceKeypoint.new(1, 0.05) })
		pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
		pe.Lifetime = NumberRange.new(1.2, 1.8)
		pe.Speed = NumberRange.new(3.0, 5.5)
		pe.Rate = 14
		pe.Parent = emitterHost
	end

	buildCoreOrbitFX(coreModel, level)

	if corePrompt then
		if level < GameConfig.DefenseUpgrades.MaxLevel then
			local nextTier = GameConfig.DefenseUpgrades.Core[level + 1]
			corePrompt.ActionText = string.format("Upgrade Core ($%d)", nextTier.Cost)
		else
			corePrompt.ActionText = "Inspect Core (MAX)"
		end
		corePrompt.ObjectText = string.format("Main Power Core — Lv.%d", level)
	end

	if animate then
		animateModelBuildIn(struct, 1.8)
	end
end

local function ensureMainCorePrompt()
	local coreModel = Workspace:FindFirstChild("PowerCore")
	if not coreModel then
		return
	end
	local pedBase = coreModel:FindFirstChild("PedestalBase")
	if not pedBase or not pedBase:IsA("BasePart") then
		return
	end
	corePromptPart = pedBase
	local existing = pedBase:FindFirstChild("DefensePrompt")
	if existing and existing:IsA("ProximityPrompt") then
		corePrompt = existing
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DefensePrompt"
	prompt.ActionText = "Upgrade Main Core"
	prompt.ObjectText = "Main Power Core — Lv.1"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 15
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("DefenseTargetType", "Core")
	prompt:SetAttribute("DefenseTargetId", "MainCore")
	prompt.Parent = pedBase
	corePrompt = prompt
end

-- ============================ STATE SNAPSHOT & MULTIPLAYER SYNC ============================

function DefenseUpgradeService.BuildSnapshot(): any
	local coreHP, coreMaxHP = 1000, 1000
	if callbacks then
		coreHP, coreMaxHP = callbacks.GetCoreHealth()
	end
	local curWave = callbacks and callbacks.GetCurrentWave() or 1

	local entrancesSnap: { [string]: any } = {}
	for _, side in ipairs(SIDES) do
		local ent = entrances[side]
		if ent then
			entrancesSnap[side] = {
				Level = ent.Level,
				Health = math.ceil(ent.Health),
				MaxHealth = ent.MaxHealth,
				Breached = ent.Breached,
				RepairCost = DefenseUpgradeService.CalculateRepairCost("Entrance", ent.Level, ent.Health, ent.MaxHealth),
			}
		end
	end

	local cbSnap: any = nil
	local barricadesSnap: { [string]: any } = {}
	local cb = circularBarricade
	if cb then
		local wallH, _, heightRatio, zombieH = getBarricadeDimensionsForLevel(cb.Level)
		cbSnap = {
			Level = cb.Level,
			MaxLevel = GameConfig.DefenseUpgrades.BarricadeMaxLevel or 7,
			Health = math.ceil(cb.Health),
			MaxHealth = cb.MaxHealth,
			Breached = cb.Breached,
			RepairCost = DefenseUpgradeService.CalculateRepairCost("Barricade", cb.Level, cb.Health, cb.MaxHealth),
			HeightStuds = wallH,
			HeightPercent = math.floor(heightRatio * 100 + 0.5),
			ZombieHeight = math.floor(zombieH * 100 + 0.5) / 100,
			Radius = cb.CurrentRadius,
			HasTopLaser = (cb.Level >= (GameConfig.DefenseUpgrades.CircularBarricade.TopLaserLevel or 7)),
		}
		barricadesSnap["Perimeter"] = cbSnap
		for _, side in ipairs(SIDES) do
			barricadesSnap[side] = cbSnap
		end
	end

	local lasersSnap: { [string]: any } = {}
	for _, side in ipairs(SIDES) do
		local gl = gatewayLasers[side]
		lasersSnap[side] = {
			Level = gl and gl.Level or 0,
			MaxLevel = GameConfig.DefenseUpgrades.LaserGateMaxLevel or 3,
		}
	end

	local turretsSnap = (turretServiceRef and typeof(turretServiceRef.GetTurretSnapshot) == "function")
		and turretServiceRef.GetTurretSnapshot()
		or {}

	local coreVis = DefenseUpgradeService.GetCoreVisualTheme(coreLevel)

	return {
		CurrentWave = curWave,
		Core = {
			Level = coreLevel,
			Health = math.ceil(coreHP),
			MaxHealth = coreMaxHP,
			RepairCost = DefenseUpgradeService.CalculateRepairCost("Core", coreLevel, coreHP, coreMaxHP),
			VisualName = coreVis.Name,
		},
		Entrances = entrancesSnap,
		CircularBarricade = cbSnap,
		Barricades = barricadesSnap,
		GatewayLasers = lasersSnap,
		Turrets = turretsSnap,
	}
end

local function broadcastDefenseState()
	if defenseStateRemote then
		defenseStateRemote:FireAllClients(DefenseUpgradeService.BuildSnapshot())
	end
end

function DefenseUpgradeService.SetTurretService(turretService: any)
	turretServiceRef = turretService
	if initialized then
		broadcastDefenseState()
	end
end

function DefenseUpgradeService.OnTurretsChanged()
	if initialized then
		broadcastDefenseState()
	end
end

-- ============================ 4. REAL-TIME LASER COMBAT & BEAM SHIMMER ============================

local function spawnLaserZapVFX(targetPos: Vector3, color: Color3, isInstantKill: boolean, beamOrigin: Vector3?)
	playSpatialSound(targetPos, "LaserZap")
	spawnConstructionBurst(targetPos, color, isInstantKill and 24 or 12)

	if beamOrigin then
		local diff = targetPos - beamOrigin
		local dist = diff.Magnitude
		if dist > 0.4 then
			local strike = Instance.new("Part")
			strike.Name = "TopLaserStrikeBeam"
			strike.Size = Vector3.new(0.28, 0.28, dist)
			strike.CFrame = CFrame.lookAt(beamOrigin + diff * 0.5, targetPos)
			strike.Color = color
			strike.Material = Enum.Material.Neon
			strike.Transparency = 0.08
			strike.Anchored = true
			strike.CanCollide = false
			strike.CanQuery = false
			strike.CastShadow = false
			local vfxFolder = Workspace:FindFirstChild("VFX")
			strike.Parent = (vfxFolder and vfxFolder:IsA("Folder")) and vfxFolder or Workspace
			TweenService:Create(strike, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Transparency = 1,
				Size = Vector3.new(0.05, 0.05, dist),
			}):Play()
			task.delay(0.26, function()
				if strike.Parent then
					strike:Destroy()
				end
			end)
		end
	end
end

local lastLaserPruneAt = 0
local function stepLaserCombat(now: number)
	-- Periodically prune destroyed zombie references so cooldown maps never leak memory in Endless mode
	if now - lastLaserPruneAt >= 5.0 then
		lastLaserPruneAt = now
		for zModel, expAt in pairs(zombieLaserCooldowns) do
			if not zModel.Parent or now > expAt + 10 then
				zombieLaserCooldowns[zModel] = nil
			end
		end
		for zModel, expAt in pairs(zombieTopLaserCooldowns) do
			if not zModel.Parent or now > expAt + 10 then
				zombieTopLaserCooldowns[zModel] = nil
			end
		end
	end

	if not zombieServiceRef or typeof(zombieServiceRef.GetActiveModels) ~= "function" then
		return
	end
	local zombies: { Model } = zombieServiceRef.GetActiveModels()
	if #zombies == 0 then
		return
	end

	local cb = circularBarricade
	local cbCfg = GameConfig.DefenseUpgrades.CircularBarricade
	local layout = getEffectiveLayout()
	local center = layout.Center or Vector3.zero
	local topLaserActive = (cb ~= nil and cb.Level >= (cbCfg.TopLaserLevel or 7) and not cb.Breached and cb.Health > 0)

	for _, zModel in ipairs(zombies) do
		if not zModel.Parent then
			continue
		end
		local root = zModel:FindFirstChild("HumanoidRootPart")
		local hum = zModel:FindFirstChildOfClass("Humanoid")
		if not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
			continue
		end
		local zPos = root.Position
		local zTypeStr = tostring(zModel:GetAttribute("ZombieType") or "")
		local isBoss = (zModel:GetAttribute("IsBoss") == true) or (zTypeStr == "Boss") or (string.sub(zTypeStr, 1, 5) == "Boss_") or (string.find(zModel.Name, "Boss", 1, true) ~= nil)

		-- 1. Check active Circular Gateway Laser Gates (North/South/East/West)
		local zappedByGate = false
		if (zombieLaserCooldowns[zModel] or 0) <= now then
			for _, side in ipairs(SIDES) do
				local gl = gatewayLasers[side]
				if not gl or gl.Level <= 0 then
					continue
				end
				local lp = gl.GateCF:PointToObjectSpace(zPos)
				if math.abs(lp.X) <= (gl.Chord * 0.5 + 1.0) and math.abs(lp.Z) <= 2.85 then
					local tier = GameConfig.DefenseUpgrades.GatewayLasers[gl.Level]
					if tier then
						local curHP = hum.Health
						local maxHP = math.max(1, hum.MaxHealth)
						local dmg: number
						local isKill = false
						if (not isBoss) and (tier.InstantKillAllNonBoss or curHP <= tier.InstantKillMaxHP) then
							dmg = curHP + 150
							isKill = true
						elseif isBoss and curHP <= (maxHP * tier.HeavyDamageRatio) then
							dmg = curHP + 150
							isKill = true
						else
							dmg = math.max(120, math.ceil(maxHP * tier.HeavyDamageRatio))
						end

						zombieLaserCooldowns[zModel] = now + (tier.ZapCooldown or 0.95)
						local owner = (gl.Owner and gl.Owner.Parent == Players) and gl.Owner or nil
						zombieServiceRef.DamageZombie(zModel, dmg, owner, isKill)
						spawnLaserZapVFX(zPos + Vector3.new(0, 1.0, 0), tier.BeamColor, isKill, nil)
						zappedByGate = true
						break
					end
				end
			end
		end

		-- 2. Check Lv.7 Circular Barricade 360-degree Top Perimeter Laser Ring
		if not zappedByGate and topLaserActive and cb and (zombieTopLaserCooldowns[zModel] or 0) <= now then
			local relX = zPos.X - center.X
			local relZ = zPos.Z - center.Z
			local radialDist = math.sqrt(relX * relX + relZ * relZ)
			local inOpenGate = (math.abs(relX) < 6.0) or (math.abs(relZ) < 6.0)
			local laserRange = cbCfg.TopLaserRange or 6.2
			if not inOpenGate and radialDist > 2 and math.abs(radialDist - cb.CurrentRadius) <= laserRange then
				local curHP = hum.Health
				local maxHP = math.max(1, hum.MaxHealth)
				local instKillHP = cbCfg.TopLaserInstantKillHP or 180
				local ratio = cbCfg.TopLaserHealthDamageRatio or 0.30
				local dmg: number
				local isKill = false
				if (not isBoss) and curHP <= instKillHP then
					dmg = curHP + 150
					isKill = true
				else
					dmg = math.max(45, math.ceil(maxHP * ratio))
					isKill = (dmg >= curHP)
				end

				zombieTopLaserCooldowns[zModel] = now + (cbCfg.TopLaserCooldown or 0.85)
				local dir = Vector3.new(relX, 0, relZ).Unit
				local ringOrigin = center + dir * cb.CurrentRadius + Vector3.new(0, 0.40 + cb.CurrentHeight + 1.25, 0)
				zombieServiceRef.DamageZombie(zModel, dmg, nil, isKill)
				spawnLaserZapVFX(zPos + Vector3.new(0, 1.0, 0), Color3.fromRGB(255, 42, 72), isKill, ringOrigin)
			end
		end
	end
end

local function ensureLaserHeartbeat()
	if laserHeartbeatConn then
		return
	end
	local combatAccum = 0
	laserHeartbeatConn = RunService.Heartbeat:Connect(function(dt)
		local now = os.clock()
		-- Subtle live shimmer on all active Laser Gate beams & Lv.7 Top Perimeter Laser
		local shimmer = 0.14 + math.sin(now * 9.0) * 0.08
		for _, p in ipairs(topLaserBeamParts) do
			if p.Parent then
				p.Transparency = shimmer
			end
		end
		for _, side in ipairs(SIDES) do
			local gl = gatewayLasers[side]
			if gl and gl.Level > 0 then
				for _, bp in ipairs(gl.BeamParts) do
					if bp.Parent then
						bp.Transparency = shimmer
					end
				end
			end
		end

		combatAccum += dt
		if combatAccum >= 0.10 then
			combatAccum = 0
			stepLaserCombat(now)
		end
	end)
end

function DefenseUpgradeService.PushStateToPlayer(player: Player)
	if defenseStateRemote and player.Parent == Players then
		defenseStateRemote:FireClient(player, DefenseUpgradeService.BuildSnapshot())
	end
end

-- ============================ ZOMBIE COMBAT & DAMAGE HOOKS ============================

function DefenseUpgradeService.GetCoreDamageMultiplier(): number
	local tier = GameConfig.DefenseUpgrades.Core[coreLevel]
	local red = (tier and tier.DamageReduction) or 0
	return math.clamp(1 - red, 0.25, 1.0)
end

function DefenseUpgradeService.GetCoreBonusWaveRegen(): number
	local tier = GameConfig.DefenseUpgrades.Core[coreLevel]
	return (tier and tier.BonusWaveRegen) or 0
end

function DefenseUpgradeService.GetCoreLevel(): number
	return coreLevel
end

function DefenseUpgradeService.GetEntranceBarrierInfo(side: string): (boolean, Vector3?)
	local ent = entrances[side :: SideName]
	if not ent or ent.Breached or ent.Health <= 0 then
		return false, nil
	end
	return true, ent.GateCF.Position
end

function DefenseUpgradeService.DamageEntrance(side: string, rawDamage: number): boolean
	local ent = entrances[side :: SideName]
	if not ent or ent.Breached or ent.Health <= 0 or rawDamage <= 0 then
		return false
	end
	local tier = GameConfig.DefenseUpgrades.EntranceLogs[ent.Level]
	local reduction = (tier and tier.DamageReduction) or 0
	local actualDmg = math.max(1, rawDamage * (1 - reduction))

	local prevRatio = ent.Health / math.max(1, ent.MaxHealth)
	ent.Health = math.max(0, ent.Health - actualDmg)
	local newRatio = ent.Health / math.max(1, ent.MaxHealth)

	playSpatialSound(ent.GateCF.Position, (ent.Level >= 3) and "HitMetal" or "HitWood")

	if ent.Health <= 0 then
		ent.Breached = true
		rebuildEntranceBarrierGeometry(ent, false)
		playSpatialSound(ent.GateCF.Position, "Breach")
		spawnConstructionBurst(ent.GateCF.Position + Vector3.new(0, 3, 0), COL_RED, 24)
		if callbacks then
			callbacks.NotifyFeed(string.format("%s Entrance Barrier BREACHED! Repair it at the gate!", ent.Side), COL_RED)
			if callbacks.OnBaseUnderAttack then
				callbacks.OnBaseUnderAttack(ent.Side .. " Gate", 0, ent.MaxHealth, true)
			end
		end
	else
		if (prevRatio > 0.55 and newRatio <= 0.55) or (prevRatio > 0.28 and newRatio <= 0.28) then
			rebuildEntranceBarrierGeometry(ent, false)
		end
		if callbacks and callbacks.OnBaseUnderAttack then
			callbacks.OnBaseUnderAttack(ent.Side .. " Gate", ent.Health, ent.MaxHealth, false)
		end
	end

	refreshEntranceUI(ent)
	broadcastDefenseState()
	return true
end

function DefenseUpgradeService.GetCircularBarricadeInfo(): (number, number, number, number, number)
	local cb = circularBarricade
	local level = cb and cb.Level or 1
	local wallH, _, heightRatio, zombieH = getBarricadeDimensionsForLevel(level)
	local radius = cb and cb.CurrentRadius or getCircularRadiusFromLayout(getEffectiveLayout())
	return level, wallH, heightRatio, zombieH, radius
end

function DefenseUpgradeService.FindBlockingBarricadeNear(zombiePos: Vector3, maxRange: number): (string?, Vector3?)
	local cb = circularBarricade
	if not cb or cb.Breached or cb.Health <= 0 then
		return nil, nil
	end

	local layout = getEffectiveLayout()
	local center = layout.Center or Vector3.zero
	local radialDist = Vector3.new(zombiePos.X - center.X, 0, zombiePos.Z - center.Z).Magnitude
	-- O(1) radial early-out when zombie is not near the circular wall band
	if math.abs(radialDist - cb.CurrentRadius) > (maxRange + 5.5) then
		return nil, nil
	end

	local bestPos: Vector3? = nil
	local bestDist = maxRange

	for _, seg in ipairs(cb.SegmentHitboxes) do
		local lp = seg.CF:PointToObjectSpace(zombiePos)
		local cx = math.clamp(lp.X, -seg.HalfLen, seg.HalfLen)
		local cz = math.clamp(lp.Z, -seg.HalfThick, seg.HalfThick)
		local dx = lp.X - cx
		local dz = lp.Z - cz
		local d = math.sqrt(dx * dx + dz * dz)
		if d < bestDist then
			bestDist = d
			local worldHit = (seg.CF * CFrame.new(cx, 0, cz)).Position
			bestPos = Vector3.new(worldHit.X, zombiePos.Y, worldHit.Z)
		end
	end

	if bestPos then
		return "Perimeter", bestPos
	end
	return nil, nil
end

function DefenseUpgradeService.DamageBarricade(_targetId: string, rawDamage: number): boolean
	local cb = circularBarricade
	if not cb or cb.Breached or cb.Health <= 0 or rawDamage <= 0 then
		return false
	end
	local tier = GameConfig.DefenseUpgrades.Barricades[cb.Level]
	local reduction = (tier and tier.DamageReduction) or 0
	local actualDmg = math.max(1, rawDamage * (1 - reduction))

	local prevRatio = cb.Health / math.max(1, cb.MaxHealth)
	cb.Health = math.max(0, cb.Health - actualDmg)
	local newRatio = cb.Health / math.max(1, cb.MaxHealth)

	local soundPos = (cb.Stations.North and cb.Stations.North.StationPart.Position) or Vector3.new(0, 3, -cb.CurrentRadius)
	playSpatialSound(soundPos, (cb.Level >= 3) and "HitMetal" or "HitWood")

	if cb.Health <= 0 then
		cb.Breached = true
		rebuildCircularBarricade(cb, getEffectiveLayout(), nil)
		playSpatialSound(Vector3.new(0, 4, 0), "Breach")
		for _, side in ipairs(SIDES) do
			local st = cb.Stations[side]
			if st then
				spawnConstructionBurst(st.StationPart.Position + Vector3.new(0, 2, 0), COL_RED, 14)
			end
		end
		if callbacks then
			callbacks.NotifyFeed("CIRCULAR BARRICADE PERIMETER BREACHED! Repair at any gateway!", COL_RED)
			if callbacks.OnBaseUnderAttack then
				callbacks.OnBaseUnderAttack("Circular Barricade", 0, cb.MaxHealth, true)
			end
		end
	else
		if prevRatio > 0.35 and newRatio <= 0.35 then
			rebuildCircularBarricade(cb, getEffectiveLayout(), nil)
		end
		if callbacks and callbacks.OnBaseUnderAttack then
			callbacks.OnBaseUnderAttack("Circular Barricade", cb.Health, cb.MaxHealth, false)
		end
	end

	refreshCircularBarricadeUI(cb)
	broadcastDefenseState()
	return true
end

-- ============================ BASE EXPANSION INTEGRATION ============================

function DefenseUpgradeService.OnBaseExpanded(layout: any, duration: number)
	currentLayout = layout
	if not initialized then
		return
	end
	expansionToken += 1
	local myToken = expansionToken

	local tweenInfo = (duration > 0) and TweenInfo.new(duration, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out) or nil

	for _, side in ipairs(SIDES) do
		local ent = entrances[side]
		if ent then
			local newCF = computeGateCF(side, layout)
			ent.GateCF = newCF
			local newStationCF = newCF * CFrame.new(-9.6, 2.1, 4.2)
			local newLampCF = newStationCF * CFrame.new(0, 2.28, 0)
			if tweenInfo then
				local delta = newStationCF.Position - ent.StationPart.Position
				TweenService:Create(ent.StationPart, tweenInfo, { CFrame = newStationCF }):Play()
				TweenService:Create(ent.StatusLamp, tweenInfo, { CFrame = newLampCF }):Play()
				for _, desc in ipairs(ent.BarrierModel:GetDescendants()) do
					if desc:IsA("BasePart") then
						TweenService:Create(desc, tweenInfo, { CFrame = desc.CFrame + delta }):Play()
					end
				end
				task.delay(duration + 0.04, function()
					if expansionToken == myToken and ent.Model.Parent then
						ent.StationPart.CFrame = newStationCF
						ent.StatusLamp.CFrame = newLampCF
						rebuildEntranceBarrierGeometry(ent, false)
					end
				end)
			else
				ent.StationPart.CFrame = newStationCF
				ent.StatusLamp.CFrame = newLampCF
				rebuildEntranceBarrierGeometry(ent, false)
			end
		end
	end

	-- Recalculate circular barricade radius and expand every connected segment, pillar, arch & station smoothly
	local cb = circularBarricade
	if cb then
		if tweenInfo then
			local center = layout.Center or Vector3.zero
			local oldR = math.max(1, cb.CurrentRadius)
			local newR = getCircularRadiusFromLayout(layout)
			local scale = newR / oldR

			for _, desc in ipairs(cb.Model:GetDescendants()) do
				if desc:IsA("BasePart") then
					local rel = desc.Position - center
					local scaledPos = center + Vector3.new(rel.X * scale, rel.Y, rel.Z * scale)
					local targetCF = CFrame.new(scaledPos) * desc.CFrame.Rotation
					TweenService:Create(desc, tweenInfo, { CFrame = targetCF }):Play()
				end
			end

			task.delay(duration + 0.05, function()
				if expansionToken == myToken and cb.Model.Parent then
					rebuildCircularBarricade(cb, layout, nil)
					refreshCircularBarricadeUI(cb)
					broadcastDefenseState()
				end
			end)
		else
			rebuildCircularBarricade(cb, layout, nil)
			refreshCircularBarricadeUI(cb)
			broadcastDefenseState()
		end
	end
end

-- ============================ SERVER-AUTHORITATIVE TRANSACTIONS ============================

local function isPlayerNearPart(player: Player, targetPart: BasePart?): boolean
	if not targetPart then
		return false
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	return (root.Position - targetPart.Position).Magnitude <= 30
end

local function getClosestCircularStationPos(player: Player, cb: CircularBarricadeState): (boolean, Vector3)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local fallbackPos = (cb.Stations.North and cb.Stations.North.StationPart.Position) or Vector3.new(0, 3, -cb.CurrentRadius)
	if not root or not root:IsA("BasePart") then
		return false, fallbackPos
	end
	local bestPos = fallbackPos
	local bestDist = math.huge
	for _, side in ipairs(SIDES) do
		local st = cb.Stations[side]
		if st and st.StationPart.Parent then
			local d = (root.Position - st.StationPart.Position).Magnitude
			if d < bestDist then
				bestDist = d
				bestPos = st.StationPart.Position
			end
		end
	end
	if bestDist <= 32 then
		return true, bestPos
	end
	-- Also permit interaction if player is directly standing beside the circular perimeter wall
	local layout = getEffectiveLayout()
	local center = layout.Center or Vector3.zero
	local radialDist = Vector3.new(root.Position.X - center.X, 0, root.Position.Z - center.Z).Magnitude
	return math.abs(radialDist - cb.CurrentRadius) <= 18, bestPos
end

local function handleDefenseAction(player: Player, targetType: any, targetId: any, actionType: any)
	if typeof(targetType) ~= "string" or typeof(targetId) ~= "string" or typeof(actionType) ~= "string" then
		return { Success = false, Message = "Invalid defense request." }
	end
	if not callbacks then
		return { Success = false, Message = "Defense service unavailable." }
	end
	if callbacks.IsPlayerDowned(player) then
		return { Success = false, Message = "Cannot interact while downed!" }
	end

	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return { Success = false, Message = "Must be alive to repair or upgrade." }
	end

	local lockKey = (targetType == "Barricade") and "Barricade:Perimeter" or (targetType .. ":" .. targetId)
	if pendingLocks[lockKey] then
		return { Success = false, Message = "Another player is already upgrading this!" }
	end
	pendingLocks[lockKey] = true

	local function finish(ok: boolean, msg: string)
		pendingLocks[lockKey] = nil
		return {
			Success = ok,
			Message = msg,
			Snapshot = DefenseUpgradeService.BuildSnapshot(),
		}
	end

	local currentWave = math.max(1, callbacks.GetCurrentWave())
	local coins = callbacks.GetPlayerCoins(player)
	local maxLevel = GameConfig.DefenseUpgrades.MaxLevel

	if targetType == "Entrance" then
		local ent = entrances[targetId :: SideName]
		if not ent then
			return finish(false, "Entrance not found.")
		end
		if not isPlayerNearPart(player, ent.StationPart) then
			return finish(false, "Move closer to the entrance station.")
		end

		if actionType == "Repair" then
			if ent.Health >= ent.MaxHealth and not ent.Breached then
				return finish(false, ent.Side .. " Entrance is already at full health!")
			end
			local cost = DefenseUpgradeService.CalculateRepairCost("Entrance", ent.Level, ent.Health, ent.MaxHealth)
			if coins < cost then
				return finish(false, string.format("Need $%d to repair %s Entrance!", cost, ent.Side))
			end
			if not callbacks.DeductPlayerCoins(player, cost) then
				return finish(false, "Insufficient coins!")
			end

			ent.Health = ent.MaxHealth
			ent.Breached = false
			rebuildEntranceBarrierGeometry(ent, true)
			refreshEntranceUI(ent)
			playSpatialSound(ent.GateCF.Position, "Repair")
			spawnConstructionBurst(ent.GateCF.Position + Vector3.new(0, 3, 0), COL_GREEN, 24)
			callbacks.NotifyFeed(string.format("%s repaired %s Entrance ($%d)!", player.Name, ent.Side, cost), COL_GREEN)
			broadcastDefenseState()
			return finish(true, string.format("Repaired %s Entrance to 100%%!", ent.Side))

		elseif actionType == "Upgrade" then
			if ent.Level >= maxLevel then
				return finish(false, ent.Side .. " Entrance Logs are already MAX level!")
			end
			local nextLv = ent.Level + 1
			local tier = GameConfig.DefenseUpgrades.EntranceLogs[nextLv]
			if not tier then
				return finish(false, "Invalid upgrade tier.")
			end
			if currentWave < tier.RequiredWave then
				return finish(false, string.format("Unlocks on Wave %d!", tier.RequiredWave))
			end
			if coins < tier.Cost then
				return finish(false, string.format("Need $%d for Lv.%d Logs!", tier.Cost, nextLv))
			end
			if not callbacks.DeductPlayerCoins(player, tier.Cost) then
				return finish(false, "Insufficient coins!")
			end

			local oldMax = ent.MaxHealth
			local hpGain = math.max(0, tier.MaxHealth - oldMax)
			ent.Level = nextLv
			ent.MaxHealth = tier.MaxHealth
			if ent.Breached or ent.Health <= 0 then
				ent.Health = tier.MaxHealth
				ent.Breached = false
			else
				ent.Health = math.min(tier.MaxHealth, ent.Health + hpGain)
			end
			rebuildEntranceBarrierGeometry(ent, true)
			refreshEntranceUI(ent)
			playSpatialSound(ent.GateCF.Position, "Upgrade")
			spawnConstructionBurst(ent.GateCF.Position + Vector3.new(0, 3.5, 0), COL_CYAN, 28)
			callbacks.NotifyFeed(string.format("%s upgraded %s Entrance Logs to Lv.%d (%s)!", player.Name, ent.Side, nextLv, tier.Name), COL_CYAN)
			broadcastDefenseState()
			return finish(true, string.format("Upgraded %s Logs to Lv.%d!", ent.Side, nextLv))
		end

	elseif targetType == "Barricade" then
		local cb = circularBarricade
		if not cb then
			return finish(false, "Circular barricade not found.")
		end
		local isNear, stationPos = getClosestCircularStationPos(player, cb)
		if not isNear then
			return finish(false, "Move closer to the circular barricade.")
		end

		if actionType == "Repair" then
			if cb.Health >= cb.MaxHealth and not cb.Breached then
				return finish(false, "Circular Barricade is already at full health!")
			end
			local cost = DefenseUpgradeService.CalculateRepairCost("Barricade", cb.Level, cb.Health, cb.MaxHealth)
			if coins < cost then
				return finish(false, string.format("Need $%d to repair Circular Barricade!", cost))
			end
			if not callbacks.DeductPlayerCoins(player, cost) then
				return finish(false, "Insufficient coins!")
			end

			cb.Health = cb.MaxHealth
			cb.Breached = false
			rebuildCircularBarricade(cb, getEffectiveLayout(), "Repair")
			refreshCircularBarricadeUI(cb)
			playSpatialSound(stationPos, "Repair")
			spawnConstructionBurst(stationPos + Vector3.new(0, 2.4, 0), COL_GREEN, 24)
			callbacks.NotifyFeed(string.format("%s repaired the Circular Barricade ($%d)!", player.Name, cost), COL_GREEN)
			broadcastDefenseState()
			return finish(true, "Circular Barricade repaired to 100%!")

		elseif actionType == "Upgrade" then
			local barMaxLevel = GameConfig.DefenseUpgrades.BarricadeMaxLevel or 7
			if cb.Level >= barMaxLevel then
				return finish(false, "Circular Barricade is already MAX level!")
			end
			local nextLv = cb.Level + 1
			local tier = GameConfig.DefenseUpgrades.Barricades[nextLv]
			if not tier then
				return finish(false, "Invalid barricade tier.")
			end
			if currentWave < tier.RequiredWave then
				return finish(false, string.format("Unlocks on Wave %d!", tier.RequiredWave))
			end
			if coins < tier.Cost then
				return finish(false, string.format("Need $%d for Lv.%d Circular Barricade!", tier.Cost, nextLv))
			end
			if not callbacks.DeductPlayerCoins(player, tier.Cost) then
				return finish(false, "Insufficient coins!")
			end

			-- Preserve existing barricade integrity while adding the new tier's health bonus
			local oldMax = cb.MaxHealth
			local hpGain = math.max(0, tier.MaxHealth - oldMax)
			cb.Level = nextLv
			cb.MaxHealth = tier.MaxHealth
			if cb.Breached or cb.Health <= 0 then
				cb.Health = tier.MaxHealth
				cb.Breached = false
			else
				cb.Health = math.min(tier.MaxHealth, cb.Health + hpGain)
			end

			rebuildCircularBarricade(cb, getEffectiveLayout(), "Upgrade")
			refreshCircularBarricadeUI(cb)
			playSpatialSound(stationPos, "Upgrade")
			playSpatialSound(Vector3.new(0, 4, 0), "Upgrade")
			local _, _, heightRatio = getBarricadeDimensionsForLevel(cb.Level)
			local heightPct = math.floor(heightRatio * 100 + 0.5)
			local laserBonus = (nextLv >= 7) and " + 360° TOP LASER ACTIVE!" or ""
			callbacks.NotifyFeed(
				string.format("%s upgraded the Circular Barricade to Lv.%d (%s — %d%% Height%s)!", player.Name, nextLv, tier.Name, heightPct, laserBonus),
				getTierTheme(nextLv).AccentColor
			)
			if callbacks.OnBarricadeUpgraded then
				callbacks.OnBarricadeUpgraded(nextLv)
			end
			broadcastDefenseState()
			return finish(true, string.format("Circular Barricade upgraded to Lv.%d (%d%% Height)%s", nextLv, heightPct, laserBonus))
		end

	elseif targetType == "GatewayLaser" then
		local gl = gatewayLasers[targetId :: SideName]
		local cb = circularBarricade
		if not gl or not cb then
			return finish(false, "Gateway laser station not found.")
		end
		local st = cb.Stations[gl.Side]
		local isNear = (st and isPlayerNearPart(player, st.StationPart)) or select(1, getClosestCircularStationPos(player, cb))
		if not isNear then
			return finish(false, "Move closer to the " .. gl.Side .. " circular gateway.")
		end

		local maxLaserLv = GameConfig.DefenseUpgrades.LaserGateMaxLevel or 3
		if gl.Level >= maxLaserLv then
			return finish(false, gl.Side .. " Laser Gate is already MAX level!")
		end
		local nextLv = gl.Level + 1
		local tier = GameConfig.DefenseUpgrades.GatewayLasers[nextLv]
		if not tier then
			return finish(false, "Invalid laser gate tier.")
		end
		if currentWave < tier.RequiredWave then
			return finish(false, string.format("Unlocks on Wave %d!", tier.RequiredWave))
		end
		if coins < tier.Cost then
			return finish(false, string.format("Need $%d for %s!", tier.Cost, tier.Name))
		end
		if not callbacks.DeductPlayerCoins(player, tier.Cost) then
			return finish(false, "Insufficient coins!")
		end

		gl.Level = nextLv
		gl.Owner = player
		rebuildGatewayLaserGeometry(gl, getEffectiveLayout(), true)
		refreshCircularBarricadeUI(cb)
		playSpatialSound(gl.GateCF.Position, "Upgrade")
		playSpatialSound(gl.GateCF.Position, "LaserZap")
		local verb = (nextLv == 1) and "installed" or "upgraded"
		callbacks.NotifyFeed(
			string.format("%s %s %s Laser Gate (Lv.%d — %s)!", player.Name, verb, gl.Side, nextLv, tier.Name),
			tier.BeamColor
		)
		broadcastDefenseState()
		return finish(true, string.format("%s Laser Gate %s to Lv.%d!", gl.Side, verb, nextLv))

	elseif targetType == "Turret" then
		if not turretServiceRef then
			return finish(false, "Turret service unavailable.")
		end
		local tBase = turretServiceRef.GetTurretBasePart(targetId)
		if not tBase then
			return finish(false, "Sentry turret not found.")
		end
		if not isPlayerNearPart(player, tBase) then
			return finish(false, "Move closer to the Sentry Turret.")
		end
		local tInfo = turretServiceRef.GetTurretById(targetId)
		if not tInfo then
			return finish(false, "Sentry turret not found.")
		end
		local maxTurretLv = GameConfig.Turret.MaxLevel or 5
		if tInfo.Level >= maxTurretLv then
			return finish(false, "Sentry Turret is already MAX level!")
		end
		local nextLv = tInfo.Level + 1
		local tier = GameConfig.Turret.Levels[nextLv]
		if not tier then
			return finish(false, "Invalid turret tier.")
		end
		if currentWave < tier.RequiredWave then
			return finish(false, string.format("Unlocks on Wave %d!", tier.RequiredWave))
		end
		if coins < tier.Cost then
			return finish(false, string.format("Need $%d for Lv.%d Sentry Turret!", tier.Cost, nextLv))
		end
		if not callbacks.DeductPlayerCoins(player, tier.Cost) then
			return finish(false, "Insufficient coins!")
		end

		local okUp, newLv = turretServiceRef.UpgradeTurret(targetId)
		if not okUp then
			return finish(false, "Failed to upgrade turret.")
		end
		playSpatialSound(tBase.Position, "Upgrade")
		spawnConstructionBurst(tBase.Position + Vector3.new(0, 3.2, 0), tier.AccentColor, 26)
		callbacks.NotifyFeed(
			string.format("%s upgraded Sentry Turret to Lv.%d (%s — %d DMG)!", player.Name, newLv, tier.Name, tier.Damage),
			tier.AccentColor
		)
		if callbacks.OnTurretUpgraded then
			callbacks.OnTurretUpgraded(newLv)
		end
		broadcastDefenseState()
		return finish(true, string.format("Sentry Turret upgraded to Lv.%d (%s)!", newLv, tier.Name))

	elseif targetType == "Core" then
		if not isPlayerNearPart(player, corePromptPart) then
			return finish(false, "Move closer to the Main Power Core.")
		end
		local coreHP, coreMaxHP = callbacks.GetCoreHealth()

		if actionType == "Repair" then
			if coreHP >= coreMaxHP then
				return finish(false, "Main Core is already at 100% health!")
			end
			local cost = DefenseUpgradeService.CalculateRepairCost("Core", coreLevel, coreHP, coreMaxHP)
			if coins < cost then
				return finish(false, string.format("Need $%d to repair the Main Core!", cost))
			end
			if not callbacks.DeductPlayerCoins(player, cost) then
				return finish(false, "Insufficient coins!")
			end

			callbacks.SetCoreHealth(coreMaxHP, coreMaxHP)
			playSpatialSound(Vector3.new(0, 4, 0), "Repair")
			spawnConstructionBurst(Vector3.new(0, 6, 0), COL_GREEN, 28)
			callbacks.NotifyFeed(string.format("%s repaired the Main Power Core to 100%% ($%d)!", player.Name, cost), COL_GREEN)
			broadcastDefenseState()
			return finish(true, "Main Power Core restored to 100% HP!")

		elseif actionType == "Upgrade" then
			if coreLevel >= maxLevel then
				return finish(false, "Main Power Core is already MAX level!")
			end
			local nextLv = coreLevel + 1
			local tier = GameConfig.DefenseUpgrades.Core[nextLv]
			if not tier then
				return finish(false, "Invalid core tier.")
			end
			if currentWave < tier.RequiredWave then
				return finish(false, string.format("Unlocks on Wave %d!", tier.RequiredWave))
			end
			if coins < tier.Cost then
				return finish(false, string.format("Need $%d for Lv.%d Main Core!", tier.Cost, nextLv))
			end
			if not callbacks.DeductPlayerCoins(player, tier.Cost) then
				return finish(false, "Insufficient coins!")
			end

			-- Add only the tier-to-tier HP delta so Fortress Evolution & Roguelike Core MaxHP bonuses are preserved!
			local prevTier = GameConfig.DefenseUpgrades.Core[coreLevel]
			local prevTierMax = (prevTier and prevTier.MaxHealth) or GameConfig.Match.CoreMaxHP
			local tierDelta = math.max(0, tier.MaxHealth - prevTierMax)
			local targetMaxHP = math.max(tier.MaxHealth, coreMaxHP + tierDelta)
			coreLevel = nextLv
			local newHP = math.min(targetMaxHP, coreHP + tierDelta + 100)
			callbacks.SetCoreHealth(newHP, targetMaxHP)
			rebuildMainCoreGeometry(coreLevel, true)
			local newVis = DefenseUpgradeService.GetCoreVisualTheme(coreLevel)
			playSpatialSound(Vector3.new(0, 5, 0), "Upgrade")
			spawnConstructionBurst(Vector3.new(0, 6.5, 0), newVis.CoreColor, 38)
			callbacks.NotifyFeed(
				string.format("%s upgraded the Main Core to Lv.%d (%s — %d Max HP)!", player.Name, nextLv, newVis.Name, targetMaxHP),
				newVis.CoreColor
			)
			broadcastDefenseState()
			return finish(true, string.format("Main Core upgraded to Lv.%d (%s)!", nextLv, newVis.Name))
		end
	end

	return finish(false, "Unknown defense action.")
end

-- ============================ LIFECYCLE (INIT & RESET) ============================

function DefenseUpgradeService.Init(remotesFolder: Folder, baseExpansionService: any, zombieServiceOrCallbacks: any, cbs: DefenseCallbacks?)
	if cbs == nil and typeof(zombieServiceOrCallbacks) == "table" and zombieServiceOrCallbacks.GetCurrentWave then
		callbacks = zombieServiceOrCallbacks :: DefenseCallbacks
		zombieServiceRef = nil
	else
		zombieServiceRef = zombieServiceOrCallbacks
		callbacks = cbs
	end
	baseExpansionRef = baseExpansionService
	defenseStateRemote = remotesFolder:WaitForChild("DefenseStateUpdate") :: RemoteEvent
	defenseActionRemote = remotesFolder:WaitForChild("DefenseAction") :: RemoteFunction

	defensesFolder = ensureFolder(Workspace, "BaseDefenses")
	entrancesFolder = ensureFolder(defensesFolder, "Entrances")
	barricadesFolder = ensureFolder(defensesFolder, "Barricades")

	currentLayout = getEffectiveLayout()
	disableLegacyFlatBarricades()
	ensureMainCorePrompt()

	for _, side in ipairs(SIDES) do
		entrances[side] = createEntranceStation(side, currentLayout)
	end
	circularBarricade = createCircularBarricade(currentLayout)

	coreLevel = 1
	rebuildMainCoreGeometry(1, false)
	ensureLaserHeartbeat()
	initialized = true

	if defenseActionRemote then
		defenseActionRemote.OnServerInvoke = handleDefenseAction
	end

	broadcastDefenseState()
end

function DefenseUpgradeService.OnWaveChanged()
	if initialized then
		broadcastDefenseState()
	end
end

-- Smoothly opens/clears outer entrance log barriers when Wave 5 unlocks outer-world exploration
-- Players can walk freely out onto all 4 highways and can still repair/re-fortify before Endless Wave 6!
function DefenseUpgradeService.OpenEntrancesForExploration()
	if not initialized then
		return
	end
	for _, side in ipairs(SIDES) do
		local ent = entrances[side]
		if ent and ent.BarrierModel then
			ent.Breached = true
			for _, desc in ipairs(ent.BarrierModel:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.CanCollide = false
					desc.CanQuery = false
					TweenService:Create(desc, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Transparency = 1,
						CFrame = desc.CFrame * CFrame.new(0, -3.5, 0),
					}):Play()
				end
			end
			task.delay(0.7, function()
				if ent.BarrierModel and ent.BarrierModel.Parent then
					ent.BarrierModel:ClearAllChildren()
				end
			end)
			refreshEntranceUI(ent)
		end
	end
	broadcastDefenseState()
end

function DefenseUpgradeService.Reset()
	table.clear(pendingLocks)
	table.clear(zombieLaserCooldowns)
	table.clear(zombieTopLaserCooldowns)
	expansionToken += 1
	currentLayout = getEffectiveLayout()
	coreLevel = 1

	local lv1Core = GameConfig.DefenseUpgrades.Core[1]
	if callbacks then
		callbacks.SetCoreHealth(lv1Core.MaxHealth, lv1Core.MaxHealth)
	end
	rebuildMainCoreGeometry(1, false)

	local lv1Ent = GameConfig.DefenseUpgrades.EntranceLogs[1]
	local lv1Bar = GameConfig.DefenseUpgrades.Barricades[1]

	for _, side in ipairs(SIDES) do
		local ent = entrances[side]
		if ent then
			ent.Level = 1
			ent.MaxHealth = lv1Ent.MaxHealth
			ent.Health = lv1Ent.MaxHealth
			ent.Breached = false
			ent.GateCF = computeGateCF(side, currentLayout)
			local stationCF = ent.GateCF * CFrame.new(-9.6, 2.1, 4.2)
			ent.StationPart.CFrame = stationCF
			ent.StatusLamp.CFrame = stationCF * CFrame.new(0, 2.28, 0)
			rebuildEntranceBarrierGeometry(ent, false)
			refreshEntranceUI(ent)
		end

		local gl = gatewayLasers[side]
		if gl then
			gl.Level = 0
			gl.Owner = nil
			rebuildGatewayLaserGeometry(gl, currentLayout, false)
		end
	end

	local cb = circularBarricade
	if cb then
		cb.Level = 1
		cb.MaxHealth = lv1Bar.MaxHealth
		cb.Health = lv1Bar.MaxHealth
		cb.Breached = false
		rebuildCircularBarricade(cb, currentLayout, nil)
		refreshCircularBarricadeUI(cb)
	end

	broadcastDefenseState()
end

return DefenseUpgradeService

