--!strict
-- BaseExpansionService.luau
-- Server-authoritative Dynamic Base Expansion System across Waves 1-5:
--   Wave 1 (Start)  -> 0%   (48 x 48 Base | 67.2 x 67.2 Barricades | 156 x 156 Outer Walls)
--   Wave 2 Complete -> 25%  (56 x 56 Base | 78.4 x 78.4 Barricades | 182 x 182 Outer Walls)
--   Wave 3 Complete -> 50%  (64 x 64 Base | 89.6 x 89.6 Barricades | 208 x 208 Outer Walls)
--   Wave 4 Complete -> 75%  (72 x 72 Base | 100.8 x 100.8 Barricades | 234 x 234 Outer Walls)
--   Wave 5 Complete -> 100% (80 x 80 Base | 112.0 x 112.0 Barricades | 260 x 260 Outer Walls)
--
-- Centralized dynamic dimension calculator ensures ALL surrounding structures expand in lockstep:
--   * Main base floor, inner slate platform, neon trim, thresholds, bollards, and perimeter parapets
--   * Corner TurretPads + any already-deployed Auto-Turrets (via TurretService.SyncTurretsToPads)
--   * Surrounding tactical barricades + connected L-corner barricades (dynamic +20% clearance)
--   * Outer perimeter walls (resized segments, never distorted), coping caps, 4 breach gates,
--     lintels, breach beacons, broken planks, and 4 tall corner bastions (+20% clearance ratio)
--   * Courtyard floor, approach lanes, outer ground, street lamps, crates, containers, ZombieSpawns

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local BaseExpansionService = {}

export type ExpansionLayout = {
	Stage: number,
	Percent: number,
	Center: Vector3,
	BaseSize: number,
	BaseHalf: number,
	InnerSize: number,
	InnerHalf: number,
	TurretCornerCoord: number,
	ThresholdOutward: number,
	BollardOutward: number,
	BollardLateral: number,
	ParapetOutward: number,
	ParapetLength: number,
	ParapetLateral: number,
	ClearanceRatio: number,
	ClearanceStuds: number,
	BarricadeHalf: number,
	BarricadeSize: number,
	BarricadeLength: number,
	BarricadeLateral: number,
	CornerBarricadeLength: number,
	CircularBarricadeRadius: number,
	WallHalf: number,
	WallSize: number,
	WallSegmentLength: number,
	WallSegmentCenter: number,
	CopingLength: number,
	OuterGroundSize: number,
	ZombieSpawnOutward: number,
	GateWaypointOutward: number,
	InnerLampCoord: number,
	OuterLampX: number,
	OuterLampZ: number,
	CrateCoord: number,
	ContainerX: number,
	ContainerZ: number,
}

type AxisPartRef = {
	Part: BasePart,
	IsNS: boolean,
	OutSign: number,
	LatSign: number,
	LatOffset: number,
	BaseY: number,
	RotCF: CFrame,
}

type QuadPartRef = {
	Part: BasePart,
	SX: number,
	SZ: number,
	BaseY: number,
}

type UnitPartOffset = {
	Part: BasePart,
	Offset: Vector3,
	RotCF: CFrame,
}

type PropUnitRef = {
	AnchorPos: Vector3,
	SX: number,
	SZ: number,
	IsInner: boolean,
	Parts: { UnitPartOffset },
}

type ParapetRef = {
	Wall: BasePart,
	Cap: BasePart,
	IsNS: boolean,
	OutSign: number,
	LatSign: number,
}

type CornerBarricadeRef = {
	SX: number,
	SZ: number,
	Post: BasePart,
	Cap: BasePart,
	ArmX: BasePart,
	StripeX: BasePart,
	ArmZ: BasePart,
	StripeZ: BasePart,
}

-- Palette consistent with existing arena & player base architecture
local COLOR_CONCRETE_BARRICADE = Color3.fromRGB(112, 114, 118)
local COLOR_HAZARD_YELLOW = Color3.fromRGB(215, 170, 42)
local COLOR_PARAPET = Color3.fromRGB(92, 96, 104)
local COLOR_METAL_DARK = Color3.fromRGB(54, 60, 70)
local COLOR_CAP_METAL = Color3.fromRGB(64, 70, 82)
local COLOR_CYAN = Color3.fromRGB(45, 210, 245)
local COLOR_AMBER = Color3.fromRGB(245, 185, 55)

local expansionsFolder: Folder
local basePerimeterModel: Model
local baseBarricadesModel: Model
local turretServiceRef: any = nil
local defenseServiceRef: any = nil
local explorationServiceRef: any = nil
local evolutionServiceRef: any = nil

local currentStage = 0
local currentPercent = 0
local unlockedStages: { [number]: boolean } = {}
local processedWaves: { [number]: boolean } = {}
local resetToken = 0
local activeTweens: { Tween } = {}
local initialized = false

-- Cached references to synchronized world structures (populated once at Init, never duplicated)
local centralPlazaBase: BasePart? = nil
local centralPlazaInner: BasePart? = nil
local courtyardFloor: BasePart? = nil
local outerGround: BasePart? = nil
local laneNS: BasePart? = nil
local laneEW: BasePart? = nil

local plazaTrims: { [string]: BasePart } = {}
local baseThresholds: { [string]: BasePart } = {}
local baseBollards: { AxisPartRef } = {}
local baseParapets: { ParapetRef } = {}
local turretPads: { QuadPartRef } = {}

local laneBarricades: { AxisPartRef } = {}
local laneBarricadeStripes: { AxisPartRef } = {}
local cornerBarricades: { CornerBarricadeRef } = {}

local perimeterWalls: { AxisPartRef } = {}
local perimeterCopings: { AxisPartRef } = {}
local gatePosts: { AxisPartRef } = {}
local gateLintels: { AxisPartRef } = {}
local breachBeacons: { AxisPartRef } = {}
local brokenPlanks: { AxisPartRef } = {}
local cornerBastions: { QuadPartRef } = {}
local bastionCaps: { QuadPartRef } = {}

local streetLamps: { PropUnitRef } = {}
local crateClusters: { PropUnitRef } = {}
local containers: { QuadPartRef } = {}
local zombieSpawns: { AxisPartRef } = {}

local function signNonZero(n: number): number
	return (n >= 0) and 1 or -1
end

-- Centralized dynamic base dimension calculator (driven entirely by GameConfig.BaseExpansion)
function BaseExpansionService.CalculateLayout(stage: number): ExpansionLayout
	local cfg = GameConfig.BaseExpansion
	local clampedStage = math.clamp(math.floor(stage + 0.5), 0, 4)
	local progress = clampedStage / 4
	local percent = clampedStage * 25

	local center: Vector3 = cfg.BaseCenter or Vector3.zero
	local initialBase: number = cfg.InitialBaseSize or 48
	local maxBase: number = cfg.MaxBaseSize or 80
	local clearanceRatio: number = cfg.ClearanceRatio or 0.20
	local wallSpanRatio: number = cfg.WallBaseSpanRatio or 2.7083333333
	local innerInset: number = cfg.InnerDeckInset or 5.0
	local turretInset: number = cfg.TurretCornerInset or 2.5
	local laneWidth: number = cfg.EntryLaneWidth or 18.0
	local gateHalf: number = cfg.GateOpeningHalfWidth or 12.0

	local baseSize = initialBase + (maxBase - initialBase) * progress
	local baseHalf = baseSize * 0.5
	local innerSize = baseSize - innerInset * 2
	local innerHalf = baseHalf - innerInset

	local turretCornerCoord = baseHalf - turretInset
	local thresholdOutward = baseHalf + 1.40
	local bollardOutward = baseHalf - 1.00
	local bollardLateral = laneWidth * 0.5 + 2.50 -- 11.5 studs flanking 18-stud lane

	-- Base perimeter protective parapets connect cleanly between entry bollards and corner turret pads
	local parapetOutward = baseHalf - 0.80
	local parapetInnerStart = bollardLateral + 1.10 -- 12.6 studs (flush beside bollard)
	local parapetOuterEnd = turretCornerCoord - 2.60 -- stops cleanly beside 4.8x4.8 turret pad
	local parapetLength = math.max(4.5, parapetOuterEnd - parapetInnerStart)
	local parapetLateral = parapetInnerStart + parapetLength * 0.5

	-- Dynamic 20% additional clearance relative to current base dimensions (never hardcoded studs)
	local clearanceStuds = baseSize * clearanceRatio
	local barricadeHalf = baseHalf + clearanceStuds
	local barricadeSize = barricadeHalf * 2

	local barricadeLenRatio: number = cfg.BarricadeLengthRatio or 0.22
	local cornerBarRatio: number = cfg.CornerBarricadeLengthRatio or 0.14
	local laneClearHalf = laneWidth * 0.5 + 1.50 -- 10.5 studs keeping 21-stud entrance clear
	local barricadeLength = math.floor(baseSize * barricadeLenRatio * 100 + 0.5) / 100
	local barricadeLateral = laneClearHalf + barricadeLength * 0.5
	local cornerBarricadeLength = math.floor(baseSize * cornerBarRatio * 100 + 0.5) / 100
	-- Dynamic circular barricade radius: base corner radius (baseHalf * sqrt(2)) + 20% clearance
	local circularBarricadeRadius = math.floor((baseHalf * math.sqrt(2) * (1 + clearanceRatio)) * 100 + 0.5) / 100

	-- Outer perimeter walls dynamically apply the same (1 + ClearanceRatio) multiplier
	local wallHalf = math.floor((baseHalf * wallSpanRatio * (1 + clearanceRatio)) * 100 + 0.5) / 100
	local wallSize = wallHalf * 2
	local wallJoinOffset = gateHalf - 1.0 -- 11.0 (overlaps cleanly inside metal GatePosts at +/-12)
	local wallSegmentLength = wallHalf - wallJoinOffset
	local wallSegmentCenter = wallJoinOffset + wallSegmentLength * 0.5
	local copingLength = wallSegmentLength + 0.5

	local outerGroundSize = wallSize + 124
	local zombieSpawnOutward = wallHalf + 12.0
	local gateWaypointOutward = wallHalf - 12.0

	-- Courtyard props positioned proportionally inside the clearance band between barricades & walls
	local outerBand = wallHalf - barricadeHalf
	local innerLampCoord = barricadeHalf + outerBand * 0.26
	local outerLampX = wallHalf - 16.0
	local outerLampZ = wallHalf * 0.42
	local crateCoord = barricadeHalf + outerBand * 0.48
	local containerX = wallHalf * 0.68
	local containerZ = wallHalf - 13.0

	return {
		Stage = clampedStage,
		Percent = percent,
		Center = center,
		BaseSize = baseSize,
		BaseHalf = baseHalf,
		InnerSize = innerSize,
		InnerHalf = innerHalf,
		TurretCornerCoord = turretCornerCoord,
		ThresholdOutward = thresholdOutward,
		BollardOutward = bollardOutward,
		BollardLateral = bollardLateral,
		ParapetOutward = parapetOutward,
		ParapetLength = parapetLength,
		ParapetLateral = parapetLateral,
		ClearanceRatio = clearanceRatio,
		ClearanceStuds = clearanceStuds,
		BarricadeHalf = barricadeHalf,
		BarricadeSize = barricadeSize,
		BarricadeLength = barricadeLength,
		BarricadeLateral = barricadeLateral,
		CornerBarricadeLength = cornerBarricadeLength,
		CircularBarricadeRadius = circularBarricadeRadius,
		WallHalf = wallHalf,
		WallSize = wallSize,
		WallSegmentLength = wallSegmentLength,
		WallSegmentCenter = wallSegmentCenter,
		CopingLength = copingLength,
		OuterGroundSize = outerGroundSize,
		ZombieSpawnOutward = zombieSpawnOutward,
		GateWaypointOutward = gateWaypointOutward,
		InnerLampCoord = innerLampCoord,
		OuterLampX = outerLampX,
		OuterLampZ = outerLampZ,
		CrateCoord = crateCoord,
		ContainerX = containerX,
		ContainerZ = containerZ,
	}
end

function BaseExpansionService.GetCurrentLayout(): ExpansionLayout
	return BaseExpansionService.CalculateLayout(currentStage)
end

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

local function makeAnchoredPart(
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean,
	parent: Instance
): Part
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Part") then
		return existing
	end
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = canCollide
	p.CastShadow = true
	p.Parent = parent
	return p
end

local function syncWorkspaceAttributes(layout: ExpansionLayout)
	Workspace:SetAttribute("BaseExpansionStage", layout.Stage)
	Workspace:SetAttribute("BaseExpansionPercent", layout.Percent)
	Workspace:SetAttribute("BaseCurrentSize", layout.BaseSize)
	Workspace:SetAttribute("BaseClearanceRatio", layout.ClearanceRatio)
	Workspace:SetAttribute("BaseClearanceStuds", layout.ClearanceStuds)
	Workspace:SetAttribute("BarricadePerimeterSize", layout.BarricadeSize)
	Workspace:SetAttribute("CircularBarricadeRadius", layout.CircularBarricadeRadius)
	Workspace:SetAttribute("WallPerimeterSize", layout.WallSize)
end

local function makeAxisPos(center: Vector3, isNS: boolean, outSign: number, outDist: number, latPos: number, y: number): Vector3
	if isNS then
		return center + Vector3.new(latPos, y, outSign * outDist)
	else
		return center + Vector3.new(outSign * outDist, y, latPos)
	end
end

local function makeAxisSize(isNS: boolean, latLen: number, h: number, thick: number): Vector3
	if isNS then
		return Vector3.new(latLen, h, thick)
	else
		return Vector3.new(thick, h, latLen)
	end
end

local function cancelActiveTweens()
	for _, tw in ipairs(activeTweens) do
		pcall(function()
			tw:Cancel()
		end)
	end
	table.clear(activeTweens)
end

local function updatePartTransform(part: BasePart, targetCF: CFrame, targetSize: Vector3?, tweenInfo: TweenInfo?)
	if tweenInfo then
		local props: { [string]: any } = { CFrame = targetCF }
		if targetSize then
			props.Size = targetSize
		end
		local tw = TweenService:Create(part, tweenInfo, props)
		table.insert(activeTweens, tw)
		tw:Play()
	else
		if targetSize then
			part.Size = targetSize
		end
		part.CFrame = targetCF
	end
end

-- Build or reuse the modular BasePerimeterWalls model group (8 defensive parapet walls + caps)
local function initBasePerimeterParapets()
	table.clear(baseParapets)
	local sides = {
		{ Name = "North", IsNS = true, OutSign = -1 },
		{ Name = "South", IsNS = true, OutSign = 1 },
		{ Name = "East", IsNS = false, OutSign = 1 },
		{ Name = "West", IsNS = false, OutSign = -1 },
	}

	for _, s in ipairs(sides) do
		for idx, latSign in ipairs({ -1, 1 }) do
			local tag = s.IsNS and ((idx == 1) and "W" or "E") or ((idx == 1) and "N" or "S")
			local wall = makeAnchoredPart(
				string.format("BaseParapet_%s_%s", s.Name, tag),
				Vector3.new(6, 2.4, 1.3),
				COLOR_PARAPET,
				Enum.Material.Concrete,
				true,
				basePerimeterModel
			)
			local cap = makeAnchoredPart(
				string.format("BaseParapetCap_%s_%s", s.Name, tag),
				Vector3.new(6.1, 0.24, 1.45),
				COLOR_CAP_METAL,
				Enum.Material.Metal,
				false,
				basePerimeterModel
			)
			table.insert(baseParapets, {
				Wall = wall,
				Cap = cap,
				IsNS = s.IsNS,
				OutSign = s.OutSign,
				LatSign = latSign,
			})
		end
	end
end

-- Remove any legacy square CornerBarricades (superseded by DefenseUpgradeService's connected Circular Barricade Perimeter)
local function initCornerBarricades()
	table.clear(cornerBarricades)
	for _, child in ipairs(baseBarricadesModel:GetChildren()) do
		if string.sub(child.Name, 1, 15) == "CornerBarricade" then
			child:Destroy()
		end
	end
end

-- Inspect & index all existing world structures once at Init (no model duplication)
local function indexWorldStructures()
	table.clear(plazaTrims)
	table.clear(baseThresholds)
	table.clear(baseBollards)
	table.clear(turretPads)
	table.clear(laneBarricades)
	table.clear(laneBarricadeStripes)
	table.clear(perimeterWalls)
	table.clear(perimeterCopings)
	table.clear(gatePosts)
	table.clear(gateLintels)
	table.clear(breachBeacons)
	table.clear(brokenPlanks)
	table.clear(cornerBastions)
	table.clear(bastionCaps)
	table.clear(streetLamps)
	table.clear(crateClusters)
	table.clear(containers)
	table.clear(zombieSpawns)

	-- 1. ArenaGround (main base floor, inner platform, trims, thresholds, bollards, courtyard & lanes)
	local arenaGround = Workspace:FindFirstChild("ArenaGround")
	if arenaGround then
		for _, child in ipairs(arenaGround:GetChildren()) do
			if not child:IsA("BasePart") then
				continue
			end
			local name = child.Name
			if name == "CentralPlazaBase" then
				centralPlazaBase = child
			elseif name == "CentralPlazaInner" then
				centralPlazaInner = child
			elseif name == "CourtyardFloor" then
				courtyardFloor = child
			elseif name == "OuterGround" then
				outerGround = child
			elseif name == "Lane_NS" then
				laneNS = child
			elseif name == "Lane_EW" then
				laneEW = child
			elseif string.sub(name, 1, 10) == "PlazaTrim_" then
				plazaTrims[name] = child
			elseif string.sub(name, 1, 14) == "BaseThreshold_" then
				baseThresholds[name] = child
			elseif string.sub(name, 1, 12) == "BaseBollard_" or string.sub(name, 1, 15) == "BaseBollardCap_" then
				local p = child.Position
				local isNS = math.abs(p.Z) > math.abs(p.X)
				table.insert(baseBollards, {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = signNonZero(isNS and p.X or p.Z),
					LatOffset = isNS and p.X or p.Z,
					BaseY = p.Y,
					RotCF = child.CFrame.Rotation,
				})
			end
		end
	end

	-- 2. TurretPads
	local padsFolder = Workspace:FindFirstChild("TurretPads")
	if padsFolder then
		for _, child in ipairs(padsFolder:GetChildren()) do
			if child:IsA("BasePart") then
				local p = child.Position
				table.insert(turretPads, {
					Part = child,
					SX = signNonZero(p.X),
					SZ = signNonZero(p.Z),
					BaseY = p.Y,
				})
			end
		end
	end

	-- 3. PerimeterWalls (48 children: walls, coping, gate posts, lintels, beacons, broken planks, bastions)
	local wallsFolder = Workspace:FindFirstChild("PerimeterWalls")
	if wallsFolder then
		for _, child in ipairs(wallsFolder:GetChildren()) do
			if not child:IsA("BasePart") then
				continue
			end
			local name = child.Name
			local p = child.Position
			local rotCF = child.CFrame.Rotation

			if name == "CornerBastion" then
				table.insert(cornerBastions, { Part = child, SX = signNonZero(p.X), SZ = signNonZero(p.Z), BaseY = p.Y })
			elseif name == "BastionCap" then
				table.insert(bastionCaps, { Part = child, SX = signNonZero(p.X), SZ = signNonZero(p.Z), BaseY = p.Y })
			elseif string.sub(name, 1, 5) == "Wall_" then
				local isNS = (string.find(name, "North") ~= nil or string.find(name, "South") ~= nil)
				table.insert(perimeterWalls, {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = signNonZero(isNS and p.X or p.Z),
					LatOffset = isNS and p.X or p.Z,
					BaseY = p.Y,
					RotCF = rotCF,
				})
			elseif string.sub(name, 1, 7) == "Coping_" then
				local isNS = (string.find(name, "North") ~= nil or string.find(name, "South") ~= nil)
				table.insert(perimeterCopings, {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = signNonZero(isNS and p.X or p.Z),
					LatOffset = isNS and p.X or p.Z,
					BaseY = p.Y,
					RotCF = rotCF,
				})
			elseif string.sub(name, 1, 9) == "GatePost_" then
				local isNS = (string.find(name, "North") ~= nil or string.find(name, "South") ~= nil)
				table.insert(gatePosts, {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = signNonZero(isNS and p.X or p.Z),
					LatOffset = isNS and p.X or p.Z,
					BaseY = p.Y,
					RotCF = rotCF,
				})
			elseif string.sub(name, 1, 11) == "GateLintel_" then
				local isNS = (string.find(name, "North") ~= nil or string.find(name, "South") ~= nil)
				table.insert(gateLintels, {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = 1,
					LatOffset = 0,
					BaseY = p.Y,
					RotCF = rotCF,
				})
			elseif string.sub(name, 1, 13) == "BreachBeacon_" then
				local isNS = (string.find(name, "North") ~= nil or string.find(name, "South") ~= nil)
				table.insert(breachBeacons, {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = 1,
					LatOffset = 0,
					BaseY = p.Y,
					RotCF = rotCF,
				})
			elseif string.sub(name, 1, 12) == "BrokenPlank_" then
				local isNS = (string.find(name, "North") ~= nil or string.find(name, "South") ~= nil)
				table.insert(brokenPlanks, {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = signNonZero(isNS and p.X or p.Z),
					LatOffset = isNS and p.X or p.Z,
					BaseY = p.Y,
					RotCF = rotCF,
				})
			end
		end
	end

	-- 4. Organize existing lane Barricades + Stripes cleanly into BaseBarricades model group
	local propsFolder = Workspace:FindFirstChild("CourtyardProps")
	local barricadeContainers: { Instance } = { baseBarricadesModel }
	if propsFolder then
		table.insert(barricadeContainers, propsFolder)
	end
	for _, container in ipairs(barricadeContainers) do
		for _, child in ipairs(container:GetChildren()) do
			if not child:IsA("BasePart") then
				continue
			end
			local name = child.Name
			if string.sub(name, 1, 10) == "Barricade_" or string.sub(name, 1, 16) == "BarricadeStripe_" then
				child.Parent = baseBarricadesModel
				local p = child.Position
				local isNS = math.abs(p.Z) > math.abs(p.X)
				local ref: AxisPartRef = {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = signNonZero(isNS and p.X or p.Z),
					LatOffset = isNS and p.X or p.Z,
					BaseY = p.Y,
					RotCF = child.CFrame.Rotation,
				}
				if string.sub(name, 1, 16) == "BarricadeStripe_" then
					table.insert(laneBarricadeStripes, ref)
				else
					table.insert(laneBarricades, ref)
				end
			end
		end
	end

	-- 5. CourtyardProps: Crate clusters (1..4) & Shipping Containers
	if propsFolder then
		for idx = 1, 4 do
			local prefix = "Crate_" .. tostring(idx) .. "_"
			local crateA = propsFolder:FindFirstChild(prefix .. "A")
			if crateA and crateA:IsA("BasePart") then
				local anchor = crateA.Position
				local unitParts: { UnitPartOffset } = {}
				for _, suffix in ipairs({ "A", "B", "Top" }) do
					local part = propsFolder:FindFirstChild(prefix .. suffix)
					if part and part:IsA("BasePart") then
						table.insert(unitParts, {
							Part = part,
							Offset = part.Position - anchor,
							RotCF = part.CFrame.Rotation,
						})
					end
				end
				table.insert(crateClusters, {
					AnchorPos = anchor,
					SX = signNonZero(anchor.X),
					SZ = signNonZero(anchor.Z),
					IsInner = false,
					Parts = unitParts,
				})
			end
		end

		for _, child in ipairs(propsFolder:GetChildren()) do
			if child:IsA("BasePart") and string.sub(child.Name, 1, 10) == "Container_" then
				local p = child.Position
				table.insert(containers, {
					Part = child,
					SX = signNonZero(p.X),
					SZ = signNonZero(p.Z),
					BaseY = p.Y,
				})
			end
		end
	end

	-- 6. StreetLamps (1..4 inner quad, 5..8 outer quad — each 4-part unit moves rigidly)
	local lampsFolder = Workspace:FindFirstChild("StreetLamps")
	if lampsFolder then
		for idx = 1, 8 do
			local base = lampsFolder:FindFirstChild("LampBase_" .. tostring(idx))
			if base and base:IsA("BasePart") then
				local anchor = base.Position
				local unitParts: { UnitPartOffset } = {}
				for _, partPrefix in ipairs({ "LampBase_", "LampPole_", "LampArm_", "LampBulb_" }) do
					local part = lampsFolder:FindFirstChild(partPrefix .. tostring(idx))
					if part and part:IsA("BasePart") then
						table.insert(unitParts, {
							Part = part,
							Offset = part.Position - anchor,
							RotCF = part.CFrame.Rotation,
						})
					end
				end
				table.insert(streetLamps, {
					AnchorPos = anchor,
					SX = signNonZero(anchor.X),
					SZ = signNonZero(anchor.Z),
					IsInner = (idx <= 4),
					Parts = unitParts,
				})
			end
		end
	end

	-- 7. ZombieSpawns
	local spawnsFolder = Workspace:FindFirstChild("ZombieSpawns")
	if spawnsFolder then
		for _, child in ipairs(spawnsFolder:GetChildren()) do
			if child:IsA("BasePart") then
				local p = child.Position
				local isNS = math.abs(p.Z) > math.abs(p.X)
				table.insert(zombieSpawns, {
					Part = child,
					IsNS = isNS,
					OutSign = signNonZero(isNS and p.Z or p.X),
					LatSign = 1,
					LatOffset = 0,
					BaseY = p.Y,
					RotCF = child.CFrame.Rotation,
				})
			end
		end
	end

	initBasePerimeterParapets()
	initCornerBarricades()
end

-- Gently push any player or zombie clear of expanding/repositioned solid obstacles so nobody gets trapped
local function ensureEntityClearOfBox(root: BasePart, boxPos: Vector3, boxSize: Vector3, margin: number)
	local rPos = root.Position
	local halfX = boxSize.X * 0.5 + margin
	local halfZ = boxSize.Z * 0.5 + margin
	local topY = boxPos.Y + boxSize.Y * 0.5
	local botY = boxPos.Y - boxSize.Y * 0.5

	if math.abs(rPos.X - boxPos.X) < halfX and math.abs(rPos.Z - boxPos.Z) < halfZ and rPos.Y >= botY - 1.0 and rPos.Y <= topY + 2.2 then
		local penX = halfX - math.abs(rPos.X - boxPos.X)
		local penZ = halfZ - math.abs(rPos.Z - boxPos.Z)
		local newX, newY, newZ = rPos.X, rPos.Y, rPos.Z
		if penX < penZ then
			local pushDir = (rPos.X >= boxPos.X) and 1 or -1
			newX = boxPos.X + pushDir * (halfX + 0.6)
		else
			local pushDir = (rPos.Z >= boxPos.Z) and 1 or -1
			newZ = boxPos.Z + pushDir * (halfZ + 0.6)
		end
		if newY < 3.4 then
			newY = 3.6
		end
		root.CFrame = CFrame.new(newX, newY, newZ) * root.CFrame.Rotation
	end
end

local function ensureAllEntitiesClear(layout: ExpansionLayout)
	local roots: { BasePart } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(roots, root)
		end
	end
	local zombiesFolder = Workspace:FindFirstChild("Zombies")
	if zombiesFolder then
		for _, z in ipairs(zombiesFolder:GetChildren()) do
			local root = z:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				table.insert(roots, root)
			end
		end
	end

	if #roots == 0 then
		return
	end

	local obstacles: { BasePart } = {}
	for _, pRef in ipairs(baseParapets) do
		table.insert(obstacles, pRef.Wall)
	end
	for _, bRef in ipairs(baseBollards) do
		if bRef.Part.CanCollide then
			table.insert(obstacles, bRef.Part)
		end
	end
	for _, barRef in ipairs(laneBarricades) do
		table.insert(obstacles, barRef.Part)
	end
	for _, cRef in ipairs(cornerBarricades) do
		table.insert(obstacles, cRef.Post)
		table.insert(obstacles, cRef.ArmX)
		table.insert(obstacles, cRef.ArmZ)
	end
	for _, cRef in ipairs(containers) do
		table.insert(obstacles, cRef.Part)
	end
	for _, cl in ipairs(crateClusters) do
		for _, u in ipairs(cl.Parts) do
			table.insert(obstacles, u.Part)
		end
	end
	for _, lamp in ipairs(streetLamps) do
		if lamp.Parts[1] then
			table.insert(obstacles, lamp.Parts[1].Part)
		end
	end

	local maxInnerCoord = layout.WallHalf - 3.6
	for _, root in ipairs(roots) do
		-- Keep entities safely inside perimeter walls if near the moving wall edge
		local pos = root.Position
		if math.abs(pos.X) > maxInnerCoord and math.abs(pos.X) < layout.WallHalf + 4.0 and math.abs(pos.Z) > 10.5 then
			local safeX = signNonZero(pos.X) * maxInnerCoord
			root.CFrame = CFrame.new(safeX, math.max(pos.Y, 3.6), pos.Z) * root.CFrame.Rotation
		end
		pos = root.Position
		if math.abs(pos.Z) > maxInnerCoord and math.abs(pos.Z) < layout.WallHalf + 4.0 and math.abs(pos.X) > 10.5 then
			local safeZ = signNonZero(pos.Z) * maxInnerCoord
			root.CFrame = CFrame.new(pos.X, math.max(pos.Y, 3.6), safeZ) * root.CFrame.Rotation
		end

		for _, obs in ipairs(obstacles) do
			if obs.Parent and obs.CanCollide then
				ensureEntityClearOfBox(root, obs.Position, obs.Size, 1.3)
			end
		end

		-- Also ensure entities aren't clipped inside the expanding circular barricade wall band (except cardinal gateways)
		local relX = root.Position.X - layout.Center.X
		local relZ = root.Position.Z - layout.Center.Z
		local radialDist = math.sqrt(relX * relX + relZ * relZ)
		local inCardinalGate = (math.abs(relX) < 7.0) or (math.abs(relZ) < 7.0)
		if not inCardinalGate and math.abs(radialDist - layout.CircularBarricadeRadius) < 3.0 and radialDist > 1 then
			local pushRadius = (radialDist < layout.CircularBarricadeRadius)
				and (layout.CircularBarricadeRadius - 3.6)
				or (layout.CircularBarricadeRadius + 3.6)
			local dir = Vector3.new(relX, 0, relZ).Unit
			local safePos = layout.Center + dir * pushRadius
			root.CFrame = CFrame.new(safePos.X, math.max(root.Position.Y, 3.6), safePos.Z) * root.CFrame.Rotation
		end
	end
end

-- Spawn coordinated perimeter energy pulse rings along the new base edge & circular barricade boundary
local function spawnExpansionPulses(layout: ExpansionLayout)
	-- Square cyan ring along the playable base rim
	local half = layout.BaseHalf
	local span = half * 2
	local sides = {
		{ Size = Vector3.new(span, 0.22, 0.45), Pos = layout.Center + Vector3.new(0, 0.85, -half) },
		{ Size = Vector3.new(span, 0.22, 0.45), Pos = layout.Center + Vector3.new(0, 0.85, half) },
		{ Size = Vector3.new(0.45, 0.22, span), Pos = layout.Center + Vector3.new(half, 0.85, 0) },
		{ Size = Vector3.new(0.45, 0.22, span), Pos = layout.Center + Vector3.new(-half, 0.85, 0) },
	}
	for _, s in ipairs(sides) do
		local pulse = Instance.new("Part")
		pulse.Name = "ExpansionPulse"
		pulse.Anchored = true
		pulse.CanCollide = false
		pulse.CanQuery = false
		pulse.CastShadow = false
		pulse.Material = Enum.Material.Neon
		pulse.Color = COLOR_CYAN
		pulse.Size = s.Size
		pulse.CFrame = CFrame.new(s.Pos)
		pulse.Transparency = 0.15
		pulse.Parent = expansionsFolder

		TweenService:Create(pulse, TweenInfo.new(1.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 1,
			Size = s.Size + Vector3.new(0, 0.45, 0),
		}):Play()

		task.delay(1.4, function()
			if pulse.Parent then
				pulse:Destroy()
			end
		end)
	end

	-- 24-segment circular amber pulse ring along the expanded circular barricade radius
	local segCount = 24
	local r = layout.CircularBarricadeRadius
	local stepRad = (math.pi * 2) / segCount
	local midR = r * math.cos(stepRad * 0.5)
	local chord = 2 * r * math.sin(stepRad * 0.5) + 0.35
	for i = 1, segCount do
		local theta = (i - 1) * stepRad
		local outDir = Vector3.new(math.sin(theta), 0, -math.cos(theta))
		local segPos = layout.Center + outDir * midR + Vector3.new(0, 0.65, 0)
		local pulse = Instance.new("Part")
		pulse.Name = "ExpansionCircularPulse_" .. tostring(i)
		pulse.Anchored = true
		pulse.CanCollide = false
		pulse.CanQuery = false
		pulse.CastShadow = false
		pulse.Material = Enum.Material.Neon
		pulse.Color = COLOR_AMBER
		pulse.Size = Vector3.new(chord, 0.28, 0.48)
		pulse.CFrame = CFrame.lookAt(segPos, segPos + outDir)
		pulse.Transparency = 0.15
		pulse.Parent = expansionsFolder

		TweenService:Create(pulse, TweenInfo.new(1.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 1,
			Size = Vector3.new(chord, 0.85, 0.48),
		}):Play()

		task.delay(1.4, function()
			if pulse.Parent then
				pulse:Destroy()
			end
		end)
	end
end

-- Synchronously apply every structural dimension and position for a given stage (0..4)
local function applyStageLayout(stage: number, animate: boolean)
	cancelActiveTweens()
	local layout = BaseExpansionService.CalculateLayout(stage)
	local cfg = GameConfig.BaseExpansion
	local duration = animate and (cfg.TweenDuration or 1.15) or 0
	local tweenInfo = (duration > 0) and TweenInfo.new(duration, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out) or nil
	local center = layout.Center
	local wallHeight = cfg.WallHeight or 14.0
	local wallThick = cfg.WallThickness or 3.5
	local barHeight = cfg.BarricadeHeight or 3.2
	local barThick = cfg.BarricadeThickness or 1.8

	-- 1. Main Base Floor, Raised Inner Platform, Neon Trims, Thresholds, Courtyard Floor & Lanes
	if centralPlazaBase then
		updatePartTransform(
			centralPlazaBase,
			CFrame.new(center + Vector3.new(0, 0.35, 0)),
			Vector3.new(layout.BaseSize, 0.70, layout.BaseSize),
			tweenInfo
		)
	end
	if centralPlazaInner then
		updatePartTransform(
			centralPlazaInner,
			CFrame.new(center + Vector3.new(0, 0.425, 0)),
			Vector3.new(layout.InnerSize, 0.85, layout.InnerSize),
			tweenInfo
		)
	end
	if courtyardFloor then
		updatePartTransform(
			courtyardFloor,
			CFrame.new(center + Vector3.new(0, 0.20, 0)),
			Vector3.new(layout.WallSize, 0.40, layout.WallSize),
			tweenInfo
		)
	end
	if outerGround then
		local expandedSize = math.max(1100, layout.OuterGroundSize)
		updatePartTransform(
			outerGround,
			CFrame.new(center + Vector3.new(0, -1.00, 0)),
			Vector3.new(expandedSize, 2.00, expandedSize),
			tweenInfo
		)
	end
	if laneNS then
		updatePartTransform(
			laneNS,
			CFrame.new(center + Vector3.new(0, 0.22, 0)),
			Vector3.new(cfg.EntryLaneWidth or 18.0, 0.44, layout.WallSize),
			tweenInfo
		)
	end
	if laneEW then
		updatePartTransform(
			laneEW,
			CFrame.new(center + Vector3.new(0, 0.22, 0)),
			Vector3.new(layout.WallSize, 0.44, cfg.EntryLaneWidth or 18.0),
			tweenInfo
		)
	end

	-- Inner slate neon trims
	local trimConfigs = {
		PlazaTrim_N = { CF = CFrame.new(center + Vector3.new(0, 0.89, -layout.InnerHalf)), Size = Vector3.new(layout.InnerSize, 0.14, 0.35) },
		PlazaTrim_S = { CF = CFrame.new(center + Vector3.new(0, 0.89, layout.InnerHalf)), Size = Vector3.new(layout.InnerSize, 0.14, 0.35) },
		PlazaTrim_E = { CF = CFrame.new(center + Vector3.new(layout.InnerHalf, 0.89, 0)), Size = Vector3.new(0.35, 0.14, layout.InnerSize) },
		PlazaTrim_W = { CF = CFrame.new(center + Vector3.new(-layout.InnerHalf, 0.89, 0)), Size = Vector3.new(0.35, 0.14, layout.InnerSize) },
	}
	for name, spec in pairs(trimConfigs) do
		local trimPart = plazaTrims[name]
		if trimPart then
			updatePartTransform(trimPart, spec.CF, spec.Size, tweenInfo)
		end
	end

	-- Base Entry Thresholds (flush against outer base edge)
	local threshConfigs = {
		BaseThreshold_N = CFrame.new(center + Vector3.new(0, 0.24, -layout.ThresholdOutward)),
		BaseThreshold_S = CFrame.new(center + Vector3.new(0, 0.24, layout.ThresholdOutward)),
		BaseThreshold_E = CFrame.new(center + Vector3.new(layout.ThresholdOutward, 0.24, 0)),
		BaseThreshold_W = CFrame.new(center + Vector3.new(-layout.ThresholdOutward, 0.24, 0)),
	}
	for name, cf in pairs(threshConfigs) do
		local tp = baseThresholds[name]
		if tp then
			updatePartTransform(tp, cf, nil, tweenInfo)
		end
	end

	-- 2. Base Perimeter Bollards + Defensive Parapet Walls (attached to playable base rim)
	for _, bRef in ipairs(baseBollards) do
		local targetPos = makeAxisPos(center, bRef.IsNS, bRef.OutSign, layout.BollardOutward, bRef.LatSign * layout.BollardLateral, bRef.BaseY)
		updatePartTransform(bRef.Part, CFrame.new(targetPos) * bRef.RotCF, nil, tweenInfo)
	end

	for _, pRef in ipairs(baseParapets) do
		local wallPos = makeAxisPos(center, pRef.IsNS, pRef.OutSign, layout.ParapetOutward, pRef.LatSign * layout.ParapetLateral, 1.90)
		local wallSize = makeAxisSize(pRef.IsNS, layout.ParapetLength, 2.40, 1.30)
		updatePartTransform(pRef.Wall, CFrame.new(wallPos), wallSize, tweenInfo)

		local capPos = makeAxisPos(center, pRef.IsNS, pRef.OutSign, layout.ParapetOutward, pRef.LatSign * layout.ParapetLateral, 3.22)
		local capSize = makeAxisSize(pRef.IsNS, layout.ParapetLength + 0.14, 0.24, 1.44)
		updatePartTransform(pRef.Cap, CFrame.new(capPos), capSize, tweenInfo)
	end

	-- 3. Corner TurretPads + Synchronized Auto-Turrets
	local padTargetCFs: { [BasePart]: CFrame } = {}
	for _, padRef in ipairs(turretPads) do
		local targetCF = CFrame.new(center + Vector3.new(padRef.SX * layout.TurretCornerCoord, padRef.BaseY, padRef.SZ * layout.TurretCornerCoord))
		padTargetCFs[padRef.Part] = targetCF
		updatePartTransform(padRef.Part, targetCF, nil, tweenInfo)
	end
	if turretServiceRef and typeof(turretServiceRef.SyncTurretsToPads) == "function" then
		turretServiceRef.SyncTurretsToPads(padTargetCFs, duration)
	end

	-- 4. Surrounding Exterior Barricades + Connected Corner L-Barricades (+20% Dynamic Clearance!)
	for _, barRef in ipairs(laneBarricades) do
		local pos = makeAxisPos(center, barRef.IsNS, barRef.OutSign, layout.BarricadeHalf, barRef.LatSign * layout.BarricadeLateral, 2.00)
		local sz = makeAxisSize(barRef.IsNS, layout.BarricadeLength, barHeight, barThick)
		updatePartTransform(barRef.Part, CFrame.new(pos), sz, tweenInfo)
	end
	for _, stRef in ipairs(laneBarricadeStripes) do
		local pos = makeAxisPos(center, stRef.IsNS, stRef.OutSign, layout.BarricadeHalf, stRef.LatSign * layout.BarricadeLateral, 3.34)
		local sz = makeAxisSize(stRef.IsNS, math.max(1.0, layout.BarricadeLength - 0.34), 0.30, barThick + 0.08)
		updatePartTransform(stRef.Part, CFrame.new(pos), sz, tweenInfo)
	end

	for _, cRef in ipairs(cornerBarricades) do
		local cx = cRef.SX * layout.BarricadeHalf
		local cz = cRef.SZ * layout.BarricadeHalf
		local armLen = layout.CornerBarricadeLength

		updatePartTransform(cRef.Post, CFrame.new(center + Vector3.new(cx, 2.30, cz)), nil, tweenInfo)
		updatePartTransform(cRef.Cap, CFrame.new(center + Vector3.new(cx, 4.34, cz)), nil, tweenInfo)

		-- X-arm extending inward from corner post (zero corner gap)
		local armXCenter = cRef.SX * (layout.BarricadeHalf - armLen * 0.5)
		updatePartTransform(cRef.ArmX, CFrame.new(center + Vector3.new(armXCenter, 2.00, cz)), Vector3.new(armLen, barHeight, barThick), tweenInfo)
		updatePartTransform(cRef.StripeX, CFrame.new(center + Vector3.new(armXCenter, 3.34, cz)), Vector3.new(math.max(1.0, armLen - 0.34), 0.30, barThick + 0.08), tweenInfo)

		-- Z-arm extending inward from corner post (zero corner gap)
		local armZCenter = cRef.SZ * (layout.BarricadeHalf - armLen * 0.5)
		updatePartTransform(cRef.ArmZ, CFrame.new(center + Vector3.new(cx, 2.00, armZCenter)), Vector3.new(barThick, barHeight, armLen), tweenInfo)
		updatePartTransform(cRef.StripeZ, CFrame.new(center + Vector3.new(cx, 3.34, armZCenter)), Vector3.new(barThick + 0.08, 0.30, math.max(1.0, armLen - 0.34)), tweenInfo)
	end

	-- 5. Outer Perimeter Walls (resized segments with constant height/thickness), Coping, Gates, Bastions
	for _, wRef in ipairs(perimeterWalls) do
		local pos = makeAxisPos(center, wRef.IsNS, wRef.OutSign, layout.WallHalf, wRef.LatSign * layout.WallSegmentCenter, wRef.BaseY)
		local sz = makeAxisSize(wRef.IsNS, layout.WallSegmentLength, wallHeight, wallThick)
		updatePartTransform(wRef.Part, CFrame.new(pos), sz, tweenInfo)
	end
	for _, cRef in ipairs(perimeterCopings) do
		local pos = makeAxisPos(center, cRef.IsNS, cRef.OutSign, layout.WallHalf, cRef.LatSign * layout.WallSegmentCenter, cRef.BaseY)
		local sz = makeAxisSize(cRef.IsNS, layout.CopingLength, 1.00, wallThick + 0.80)
		updatePartTransform(cRef.Part, CFrame.new(pos), sz, tweenInfo)
	end
	for _, gRef in ipairs(gatePosts) do
		local pos = makeAxisPos(center, gRef.IsNS, gRef.OutSign, layout.WallHalf, gRef.LatOffset, gRef.BaseY)
		updatePartTransform(gRef.Part, CFrame.new(pos) * gRef.RotCF, nil, tweenInfo)
	end
	for _, lRef in ipairs(gateLintels) do
		local pos = makeAxisPos(center, lRef.IsNS, lRef.OutSign, layout.WallHalf, 0, lRef.BaseY)
		updatePartTransform(lRef.Part, CFrame.new(pos) * lRef.RotCF, nil, tweenInfo)
	end
	for _, bRef in ipairs(breachBeacons) do
		local pos = makeAxisPos(center, bRef.IsNS, bRef.OutSign, layout.WallHalf - 2.30, 0, bRef.BaseY)
		updatePartTransform(bRef.Part, CFrame.new(pos) * bRef.RotCF, nil, tweenInfo)
	end
	for _, pRef in ipairs(brokenPlanks) do
		local pos = makeAxisPos(center, pRef.IsNS, pRef.OutSign, layout.WallHalf, pRef.LatOffset, pRef.BaseY)
		updatePartTransform(pRef.Part, CFrame.new(pos) * pRef.RotCF, nil, tweenInfo)
	end
	for _, cbRef in ipairs(cornerBastions) do
		local pos = center + Vector3.new(cbRef.SX * layout.WallHalf, cbRef.BaseY, cbRef.SZ * layout.WallHalf)
		updatePartTransform(cbRef.Part, CFrame.new(pos), nil, tweenInfo)
	end
	for _, bcRef in ipairs(bastionCaps) do
		local pos = center + Vector3.new(bcRef.SX * layout.WallHalf, bcRef.BaseY, bcRef.SZ * layout.WallHalf)
		updatePartTransform(bcRef.Part, CFrame.new(pos), nil, tweenInfo)
	end

	-- 6. Courtyard StreetLamps, Crates & Containers (repositioned cleanly inside outer band)
	for _, lamp in ipairs(streetLamps) do
		local newAnchor: Vector3
		if lamp.IsInner then
			newAnchor = center + Vector3.new(lamp.SX * layout.InnerLampCoord, lamp.AnchorPos.Y, lamp.SZ * layout.InnerLampCoord)
		else
			newAnchor = center + Vector3.new(lamp.SX * layout.OuterLampX, lamp.AnchorPos.Y, lamp.SZ * layout.OuterLampZ)
		end
		for _, u in ipairs(lamp.Parts) do
			updatePartTransform(u.Part, CFrame.new(newAnchor + u.Offset) * u.RotCF, nil, tweenInfo)
		end
	end

	for _, cluster in ipairs(crateClusters) do
		local newAnchor = center + Vector3.new(cluster.SX * layout.CrateCoord, cluster.AnchorPos.Y, cluster.SZ * layout.CrateCoord)
		for _, u in ipairs(cluster.Parts) do
			updatePartTransform(u.Part, CFrame.new(newAnchor + u.Offset) * u.RotCF, nil, tweenInfo)
		end
	end

	for _, cont in ipairs(containers) do
		local pos = center + Vector3.new(cont.SX * layout.ContainerX, cont.BaseY, cont.SZ * layout.ContainerZ)
		updatePartTransform(cont.Part, CFrame.new(pos), nil, tweenInfo)
	end

	-- 7. ZombieSpawns & GateWaypoints (always stay 12 studs outside moving breach gates)
	for _, zRef in ipairs(zombieSpawns) do
		local spawnPos = makeAxisPos(center, zRef.IsNS, zRef.OutSign, layout.ZombieSpawnOutward, 0, zRef.BaseY)
		local gateWp = makeAxisPos(center, zRef.IsNS, zRef.OutSign, layout.GateWaypointOutward, 0, 3.0)
		zRef.Part:SetAttribute("GateWaypoint", gateWp)
		updatePartTransform(zRef.Part, CFrame.new(spawnPos) * zRef.RotCF, nil, tweenInfo)
	end

	syncWorkspaceAttributes(layout)

	-- Notify DefenseUpgradeService so upgraded Entrance Log Barriers & Barricade Sections expand in lockstep
	if defenseServiceRef and typeof(defenseServiceRef.OnBaseExpanded) == "function" then
		defenseServiceRef.OnBaseExpanded(layout, duration)
	end
	if explorationServiceRef and typeof(explorationServiceRef.SyncBoundaryToLayout) == "function" then
		explorationServiceRef.SyncBoundaryToLayout(layout, duration)
	end
	if evolutionServiceRef and typeof(evolutionServiceRef.SyncToWallHalf) == "function" then
		evolutionServiceRef.SyncToWallHalf(layout.WallHalf or 78.0)
	end

	-- Visual pulses + anti-trapping sweep mid-tween & on completion
	local myToken = resetToken
	if animate then
		spawnExpansionPulses(layout)
		task.delay(duration * 0.55, function()
			if resetToken == myToken then
				ensureAllEntitiesClear(layout)
			end
		end)
		task.delay(duration + 0.06, function()
			if resetToken == myToken then
				ensureAllEntitiesClear(layout)
			end
		end)
	else
		ensureAllEntitiesClear(layout)
	end
end

local function getStageConfigForCompletedWave(completedWave: number): any
	for _, stageCfg in ipairs(GameConfig.BaseExpansion.Stages) do
		if stageCfg.UnlockAfterWave == completedWave then
			return stageCfg
		end
	end
	return nil
end

function BaseExpansionService.SetDefenseService(defenseService: any)
	defenseServiceRef = defenseService
end

function BaseExpansionService.SetExplorationService(explorationService: any)
	explorationServiceRef = explorationService
end

function BaseExpansionService.SetEvolutionService(evolutionService: any)
	evolutionServiceRef = evolutionService
end

function BaseExpansionService.Init(turretService: any?)
	turretServiceRef = turretService
	expansionsFolder = ensureFolder(Workspace, "BaseExpansions")
	basePerimeterModel = ensureModel(expansionsFolder, "BasePerimeterWalls")
	baseBarricadesModel = ensureModel(expansionsFolder, "BaseBarricades")

	if not initialized then
		indexWorldStructures()
		initialized = true
	end

	currentStage = 0
	currentPercent = 0
	applyStageLayout(0, false)
end

function BaseExpansionService.GetProgress(): (number, number)
	return currentStage, currentPercent
end

-- Called strictly when a wave is successfully completed.
-- Idempotent: triggers at most once per completed wave and expansion stage.
function BaseExpansionService.OnWaveCompleted(completedWave: number): (boolean, number, number, string?)
	if not initialized then
		BaseExpansionService.Init(turretServiceRef)
	end
	if processedWaves[completedWave] then
		return false, currentStage, currentPercent, nil
	end
	processedWaves[completedWave] = true

	local stageCfg = getStageConfigForCompletedWave(completedWave)
	if not stageCfg then
		return false, currentStage, currentPercent, nil
	end

	local stageNum: number = stageCfg.Stage
	if unlockedStages[stageNum] then
		return false, currentStage, currentPercent, nil
	end
	unlockedStages[stageNum] = true
	currentStage = stageNum
	currentPercent = stageCfg.Percent

	applyStageLayout(stageNum, true)

	return true, currentStage, currentPercent, stageCfg.Message
end

-- Called ONLY on full match restart after Game Over (never between waves)
function BaseExpansionService.Reset()
	resetToken += 1
	currentStage = 0
	currentPercent = 0
	table.clear(unlockedStages)
	table.clear(processedWaves)

	if initialized then
		applyStageLayout(0, false)
	end
end

return BaseExpansionService

