--!strict
-- TurretService.luau
-- Manages courtyard Auto-Turret placement on TurretPads, zombie targeting,
-- turret head tracking, line-of-sight checks, and automated tracer fire.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local TurretService = {}

type ActiveTurret = {
	Id: string,
	Level: number,
	Model: Model,
	BaseModel: Model,
	HeadModel: Model,
	PromptPart: Part,
	Prompt: ProximityPrompt,
	BadgeLabel: TextLabel,
	MuzzleOffset: CFrame,
	PivotPos: Vector3,
	Pad: BasePart,
	Owner: Player?,
	LastFireTime: number,
}

local turretsFolder: Folder
local activeTurrets: { ActiveTurret } = {}
local occupiedPads: { [BasePart]: boolean } = {}
local zombieServiceRef: any = nil
local fireWeaponRemote: RemoteEvent
local turretCounter = 0

local function ensureTurretsFolder(): Folder
	local existing = Workspace:FindFirstChild("Turrets")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "Turrets"
	folder.Parent = Workspace
	return folder
end

local function getAvailablePad(): BasePart?
	local padsFolder = Workspace:FindFirstChild("TurretPads")
	if not padsFolder then
		return nil
	end
	local pads = padsFolder:GetChildren()
	table.sort(pads, function(a, b)
		return a.Name < b.Name
	end)
	for _, child in ipairs(pads) do
		if child:IsA("BasePart") and not occupiedPads[child] then
			return child
		end
	end
	return nil
end

local function makeAnchoredPart(name: string, size: Vector3, color: Color3, material: Enum.Material, cframe: CFrame, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CFrame = cframe
	p.Parent = parent
	return p
end

local function getTurretTier(level: number): any
	local levels = GameConfig.Turret.Levels
	local maxLv = GameConfig.Turret.MaxLevel or 5
	local clamped = math.clamp(level, 1, maxLv)
	return (levels and levels[clamped]) or {
		Name = "Standard Tactical Sentry",
		Damage = GameConfig.Turret.Damage,
		FireRate = GameConfig.Turret.FireRate,
		Range = GameConfig.Turret.Range,
		BodyColor = Color3.fromRGB(58, 64, 74),
		AccentColor = Color3.fromRGB(235, 182, 46),
		VisorColor = Color3.fromRGB(90, 255, 145),
		TracerColor = GameConfig.Turret.TracerColor,
	}
end

local function refreshTurretPrompt(turret: ActiveTurret)
	local maxLv = GameConfig.Turret.MaxLevel or 5
	local tier = getTurretTier(turret.Level)
	turret.BadgeLabel.Text = string.format("SENTRY • LV.%d", turret.Level)
	turret.BadgeLabel.TextColor3 = tier.AccentColor
	turret.Prompt.ObjectText = string.format("%s — Lv.%d", tier.Name, turret.Level)
	if turret.Level < maxLv then
		local nextTier = getTurretTier(turret.Level + 1)
		turret.Prompt.ActionText = string.format("Upgrade Turret ($%d)", nextTier.Cost or 0)
	else
		turret.Prompt.ActionText = "Inspect Turret (MAX)"
	end
end

-- Rebuild turret pedestal & rotating head with visibly distinct Roblox parts & colors per level (Lv.1..5)
local function rebuildTurretVisuals(turret: ActiveTurret, animate: boolean)
	local level = turret.Level
	local tier = getTurretTier(level)
	local baseTop = turret.PivotPos - Vector3.new(0, 3.6, 0)
	local currentLookCF = (turret.HeadModel.PrimaryPart and turret.HeadModel.PrimaryPart.CFrame) or CFrame.new(turret.PivotPos)
	local headRot = currentLookCF.Rotation
	local originCF = CFrame.new(turret.PivotPos) * headRot

	-- Clear decorative base parts while keeping PromptPart intact
	for _, child in ipairs(turret.BaseModel:GetChildren()) do
		if child ~= turret.PromptPart then
			child:Destroy()
		end
	end
	turret.HeadModel:ClearAllChildren()

	-- Update main pedestal color/material & tier-specific armor stand
	turret.PromptPart.CFrame = CFrame.new(baseTop + Vector3.new(0, 1.2, 0))
	turret.PromptPart.Color = tier.BodyColor
	turret.PromptPart.Material = (level >= 2) and Enum.Material.DiamondPlate or Enum.Material.Metal

	if level == 1 then
		-- LV.1: Yellow & Charcoal Standard Sentry (twin matte barrels)
		makeAnchoredPart("Collar", Vector3.new(1.5, 0.7, 1.5), tier.AccentColor, Enum.Material.Metal, CFrame.new(baseTop + Vector3.new(0, 2.75, 0)), turret.BaseModel)

		local headCore = makeAnchoredPart("HeadCore", Vector3.new(1.7, 1.15, 2.0), tier.BodyColor, Enum.Material.Metal, originCF, turret.HeadModel)
		makeAnchoredPart("ArmorCap", Vector3.new(1.85, 0.25, 1.6), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(0, 0.62, 0.1), turret.HeadModel)
		makeAnchoredPart("BarrelLeft", Vector3.new(0.26, 0.26, 2.2), Color3.fromRGB(30, 32, 38), Enum.Material.Metal, originCF * CFrame.new(-0.42, 0, -1.5), turret.HeadModel)
		makeAnchoredPart("BarrelRight", Vector3.new(0.26, 0.26, 2.2), Color3.fromRGB(30, 32, 38), Enum.Material.Metal, originCF * CFrame.new(0.42, 0, -1.5), turret.HeadModel)
		local sensor = makeAnchoredPart("Sensor", Vector3.new(0.55, 0.28, 0.2), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(0, 0.3, -1.02), turret.HeadModel)
		local light = Instance.new("PointLight")
		light.Color = tier.VisorColor
		light.Brightness = 1.4
		light.Range = 12
		light.Parent = sensor
		turret.HeadModel.PrimaryPart = headCore
		turret.MuzzleOffset = CFrame.new(0, 0, -2.7)

	elseif level == 2 then
		-- LV.2: Emerald Striker Sentry (armored base skirt + extended heavy barrels + muzzle brakes)
		makeAnchoredPart("BaseSkirtL2", Vector3.new(2.75, 0.65, 2.75), tier.BodyColor, Enum.Material.DiamondPlate, CFrame.new(baseTop + Vector3.new(0, 0.325, 0)), turret.BaseModel)
		makeAnchoredPart("CollarL2", Vector3.new(1.75, 0.72, 1.75), tier.AccentColor, Enum.Material.DiamondPlate, CFrame.new(baseTop + Vector3.new(0, 2.75, 0)), turret.BaseModel)

		local headCore = makeAnchoredPart("HeadCore", Vector3.new(1.9, 1.25, 2.25), tier.BodyColor, Enum.Material.DiamondPlate, originCF, turret.HeadModel)
		makeAnchoredPart("EmeraldShroud", Vector3.new(2.1, 0.35, 1.95), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(0, 0.72, 0.1), turret.HeadModel)
		for _, sx in ipairs({ -0.48, 0.48 }) do
			makeAnchoredPart("HeavyBarrel_" .. tostring(sx), Vector3.new(0.32, 0.32, 2.65), Color3.fromRGB(32, 38, 36), Enum.Material.Metal, originCF * CFrame.new(sx, 0, -1.75), turret.HeadModel)
			makeAnchoredPart("MuzzleBrake_" .. tostring(sx), Vector3.new(0.42, 0.42, 0.38), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(sx, 0, -3.05), turret.HeadModel)
		end
		local sensor = makeAnchoredPart("Sensor", Vector3.new(0.85, 0.32, 0.22), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(0, 0.32, -1.16), turret.HeadModel)
		local light = Instance.new("PointLight")
		light.Color = tier.VisorColor
		light.Brightness = 1.6
		light.Range = 15
		light.Parent = sensor
		turret.HeadModel.PrimaryPart = headCore
		turret.MuzzleOffset = CFrame.new(0, 0, -3.2)

	elseif level == 3 then
		-- LV.3: Cobalt Tri-Barrel Gatling (3-barrel triangular rotary cluster + twin side ammo drums + cobalt hood)
		makeAnchoredPart("BaseSkirtL3", Vector3.new(3.0, 0.78, 3.0), tier.BodyColor, Enum.Material.DiamondPlate, CFrame.new(baseTop + Vector3.new(0, 0.39, 0)), turret.BaseModel)
		makeAnchoredPart("BaseTrimL3", Vector3.new(2.45, 0.24, 2.45), tier.AccentColor, Enum.Material.Neon, CFrame.new(baseTop + Vector3.new(0, 1.85, 0)), turret.BaseModel)
		makeAnchoredPart("CollarL3", Vector3.new(1.9, 0.75, 1.9), tier.AccentColor, Enum.Material.Metal, CFrame.new(baseTop + Vector3.new(0, 2.78, 0)), turret.BaseModel)

		local headCore = makeAnchoredPart("HeadCore", Vector3.new(2.1, 1.38, 2.45), tier.BodyColor, Enum.Material.DiamondPlate, originCF, turret.HeadModel)
		makeAnchoredPart("CobaltHood", Vector3.new(2.28, 0.42, 2.15), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(0, 0.82, 0.12), turret.HeadModel)
		-- Twin side ammo drum pods
		for _, sx in ipairs({ -1.35, 1.35 }) do
			makeAnchoredPart("AmmoDrum_" .. tostring(sx), Vector3.new(0.68, 0.95, 1.25), Color3.fromRGB(48, 56, 72), Enum.Material.Metal, originCF * CFrame.new(sx, -0.08, 0.15), turret.HeadModel)
			makeAnchoredPart("AmmoStripe_" .. tostring(sx), Vector3.new(0.72, 0.20, 1.10), tier.AccentColor, Enum.Material.SmoothPlastic, originCF * CFrame.new(sx, 0.12, 0.15), turret.HeadModel)
		end
		-- 3-barrel rotary gatling cluster
		local triOffsets = { Vector3.new(-0.36, -0.18, -1.95), Vector3.new(0.36, -0.18, -1.95), Vector3.new(0, 0.30, -1.95) }
		for i, off in ipairs(triOffsets) do
			makeAnchoredPart("GatlingBarrel_" .. tostring(i), Vector3.new(0.28, 0.28, 2.85), Color3.fromRGB(28, 34, 46), Enum.Material.Metal, originCF * CFrame.new(off), turret.HeadModel)
		end
		makeAnchoredPart("BarrelClampRing", Vector3.new(1.05, 0.85, 0.32), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(0, 0.02, -2.75), turret.HeadModel)
		local sensor = makeAnchoredPart("Sensor", Vector3.new(1.15, 0.32, 0.24), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(0, 0.48, -1.26), turret.HeadModel)
		local light = Instance.new("PointLight")
		light.Color = tier.VisorColor
		light.Brightness = 1.75
		light.Range = 17
		light.Parent = sensor
		turret.HeadModel.PrimaryPart = headCore
		turret.MuzzleOffset = CFrame.new(0, 0, -3.4)

	elseif level == 4 then
		-- LV.4: Quantum Violet Rail-Sentry (twin glowing railgun barrels + armored side wing shields)
		makeAnchoredPart("BaseSkirtL4", Vector3.new(3.25, 0.85, 3.25), tier.BodyColor, Enum.Material.DiamondPlate, CFrame.new(baseTop + Vector3.new(0, 0.425, 0)), turret.BaseModel)
		makeAnchoredPart("BaseEnergyRingL4", Vector3.new(2.55, 0.28, 2.55), tier.AccentColor, Enum.Material.Neon, CFrame.new(baseTop + Vector3.new(0, 1.9, 0)), turret.BaseModel)
		makeAnchoredPart("CollarL4", Vector3.new(2.05, 0.78, 2.05), Color3.fromRGB(72, 54, 104), Enum.Material.DiamondPlate, CFrame.new(baseTop + Vector3.new(0, 2.78, 0)), turret.BaseModel)

		local headCore = makeAnchoredPart("HeadCore", Vector3.new(2.25, 1.48, 2.65), tier.BodyColor, Enum.Material.DiamondPlate, originCF, turret.HeadModel)
		makeAnchoredPart("QuantumCap", Vector3.new(2.4, 0.44, 2.25), Color3.fromRGB(76, 52, 114), Enum.Material.Metal, originCF * CFrame.new(0, 0.88, 0.15), turret.HeadModel)
		-- Angled side wing shields
		for _, sx in ipairs({ -1.45, 1.45 }) do
			makeAnchoredPart("WingShield_" .. tostring(sx), Vector3.new(0.42, 1.35, 2.05), tier.BodyColor, Enum.Material.DiamondPlate, originCF * CFrame.new(sx, 0.05, -0.1) * CFrame.Angles(0, 0, math.rad(sx > 0 and -16 or 16)), turret.HeadModel)
			makeAnchoredPart("WingTrim_" .. tostring(sx), Vector3.new(0.48, 0.22, 1.95), tier.AccentColor, Enum.Material.Neon, originCF * CFrame.new(sx, 0.35, -0.1) * CFrame.Angles(0, 0, math.rad(sx > 0 and -16 or 16)), turret.HeadModel)
		end
		-- Twin electromagnetic railgun barrels with neon accelerator strips
		for _, sx in ipairs({ -0.52, 0.52 }) do
			makeAnchoredPart("RailBarrel_" .. tostring(sx), Vector3.new(0.40, 0.44, 3.25), Color3.fromRGB(30, 26, 42), Enum.Material.Metal, originCF * CFrame.new(sx, 0, -2.25), turret.HeadModel)
			makeAnchoredPart("RailCoil_" .. tostring(sx), Vector3.new(0.46, 0.16, 2.95), tier.AccentColor, Enum.Material.Neon, originCF * CFrame.new(sx, 0, -2.25), turret.HeadModel)
		end
		local sensor = makeAnchoredPart("Sensor", Vector3.new(1.35, 0.36, 0.26), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(0, 0.45, -1.38), turret.HeadModel)
		local light = Instance.new("PointLight")
		light.Color = tier.AccentColor
		light.Brightness = 1.95
		light.Range = 20
		light.Parent = sensor
		turret.HeadModel.PrimaryPart = headCore
		turret.MuzzleOffset = CFrame.new(0, 0, -3.9)

	elseif level == 5 then
		-- LV.5: Crimson-Gold Hyper-Laser Citadel Turret (QUAD plasma cannons + obsidian-gold armor + crimson reactor fins + crown!)
		makeAnchoredPart("BasePlinthL5", Vector3.new(3.55, 0.95, 3.55), tier.BodyColor, Enum.Material.DiamondPlate, CFrame.new(baseTop + Vector3.new(0, 0.475, 0)), turret.BaseModel)
		makeAnchoredPart("BaseGoldTrimL5", Vector3.new(3.65, 0.28, 3.65), tier.AccentColor, Enum.Material.Metal, CFrame.new(baseTop + Vector3.new(0, 0.96, 0)), turret.BaseModel)
		makeAnchoredPart("BaseCrimsonGlowL5", Vector3.new(2.65, 0.26, 2.65), tier.VisorColor, Enum.Material.Neon, CFrame.new(baseTop + Vector3.new(0, 1.98, 0)), turret.BaseModel)
		makeAnchoredPart("CollarGoldL5", Vector3.new(2.2, 0.80, 2.2), tier.AccentColor, Enum.Material.Metal, CFrame.new(baseTop + Vector3.new(0, 2.80, 0)), turret.BaseModel)

		local headCore = makeAnchoredPart("HeadCore", Vector3.new(2.45, 1.62, 2.85), tier.BodyColor, Enum.Material.DiamondPlate, originCF, turret.HeadModel)
		makeAnchoredPart("GoldCrownPlate", Vector3.new(2.65, 0.45, 2.55), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(0, 0.96, 0.12), turret.HeadModel)
		-- Overhead targeting crest beacon
		makeAnchoredPart("TargetingCrownRing", Vector3.new(1.35, 0.26, 1.35), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(0, 1.35, 0.15), turret.HeadModel)
		-- Armored obsidian-gold side cowlings + crimson rear reactor fins
		for _, sx in ipairs({ -1.55, 1.55 }) do
			makeAnchoredPart("CitadelSideWing_" .. tostring(sx), Vector3.new(0.54, 1.48, 2.35), tier.BodyColor, Enum.Material.DiamondPlate, originCF * CFrame.new(sx, 0.05, 0.05), turret.HeadModel)
			makeAnchoredPart("CitadelGoldEdge_" .. tostring(sx), Vector3.new(0.60, 0.24, 2.40), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(sx, 0.65, 0.05), turret.HeadModel)
			makeAnchoredPart("CrimsonReactorFin_" .. tostring(sx), Vector3.new(0.24, 1.15, 0.72), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(sx * 0.72, 0.15, 1.55), turret.HeadModel)
		end
		-- QUAD-BARREL heavy hyper-laser cannon array
		local quadOffsets = {
			Vector3.new(-0.56, 0.30, -2.45),
			Vector3.new(0.56, 0.30, -2.45),
			Vector3.new(-0.56, -0.30, -2.45),
			Vector3.new(0.56, -0.30, -2.45),
		}
		for i, off in ipairs(quadOffsets) do
			makeAnchoredPart("QuadCannon_" .. tostring(i), Vector3.new(0.34, 0.34, 3.45), Color3.fromRGB(24, 24, 30), Enum.Material.Metal, originCF * CFrame.new(off), turret.HeadModel)
			makeAnchoredPart("QuadGoldMuzzle_" .. tostring(i), Vector3.new(0.42, 0.42, 0.35), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(off.X, off.Y, -4.08), turret.HeadModel)
			makeAnchoredPart("QuadLaserStrip_" .. tostring(i), Vector3.new(0.14, 0.14, 3.10), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(off.X, off.Y + 0.18, -2.45), turret.HeadModel)
		end
		local sensor = makeAnchoredPart("Sensor", Vector3.new(1.55, 0.38, 0.28), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(0, 0.62, -1.48), turret.HeadModel)
		local light = Instance.new("PointLight")
		light.Color = tier.VisorColor
		light.Brightness = 2.2
		light.Range = 24
		light.Parent = sensor
		turret.HeadModel.PrimaryPart = headCore
		turret.MuzzleOffset = CFrame.new(0, 0, -4.25)

	else
		-- LV.6: Aegis Phalanx CIWS Autocannon (authentic naval haze-grey armored steel + brushed titanium radome + 6-barrel Vulcan cluster!)
		makeAnchoredPart("PhalanxPlinthL6", Vector3.new(3.75, 1.05, 3.75), Color3.fromRGB(54, 60, 68), Enum.Material.DiamondPlate, CFrame.new(baseTop + Vector3.new(0, 0.525, 0)), turret.BaseModel)
		makeAnchoredPart("PhalanxBrassRingL6", Vector3.new(3.82, 0.26, 3.82), tier.AccentColor, Enum.Material.Metal, CFrame.new(baseTop + Vector3.new(0, 1.06, 0)), turret.BaseModel)
		makeAnchoredPart("PhalanxCollarL6", Vector3.new(2.35, 0.86, 2.35), tier.BodyColor, Enum.Material.Metal, CFrame.new(baseTop + Vector3.new(0, 2.82, 0)), turret.BaseModel)

		local headCore = makeAnchoredPart("HeadCore", Vector3.new(2.60, 1.72, 3.05), tier.BodyColor, Enum.Material.DiamondPlate, originCF, turret.HeadModel)
		-- Iconic Phalanx cylindrical tracking radome dome on top
		local radomeBase = makeAnchoredPart("PhalanxRadomeBase", Vector3.new(1.68, 1.42, 1.68), Color3.fromRGB(168, 174, 180), Enum.Material.SmoothPlastic, originCF * CFrame.new(0, 1.52, 0.25), turret.HeadModel)
		local radomeCap = makeAnchoredPart("PhalanxRadomeCap", Vector3.new(1.68, 1.24, 1.68), Color3.fromRGB(178, 184, 190), Enum.Material.SmoothPlastic, originCF * CFrame.new(0, 2.24, 0.25), turret.HeadModel)
		radomeCap.Shape = Enum.PartType.Ball
		makeAnchoredPart("RadomeBand", Vector3.new(1.76, 0.22, 1.76), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(0, 1.12, 0.25), turret.HeadModel)
		-- Dual armored ammo feed boxes on flanks
		for _, sx in ipairs({ -1.64, 1.64 }) do
			makeAnchoredPart("CIWSFeedBox_" .. tostring(sx), Vector3.new(0.68, 1.38, 2.20), Color3.fromRGB(52, 58, 66), Enum.Material.DiamondPlate, originCF * CFrame.new(sx, -0.05, 0.15), turret.HeadModel)
			makeAnchoredPart("CIWSBrassTrim_" .. tostring(sx), Vector3.new(0.74, 0.22, 2.05), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(sx, 0.42, 0.15), turret.HeadModel)
		end
		-- 6-barrel circular M61 Vulcan rotary cluster + twin brushed brass clamps
		for i = 0, 5 do
			local ang = math.rad(i * 60)
			local bx = math.cos(ang) * 0.42
			local by = math.sin(ang) * 0.42
			makeAnchoredPart("CIWSBarrel_" .. tostring(i + 1), Vector3.new(0.24, 0.24, 3.85), Color3.fromRGB(32, 36, 40), Enum.Material.Metal, originCF * CFrame.new(bx, by, -2.85), turret.HeadModel)
		end
		for idx, zOff in ipairs({ -2.25, -4.15 }) do
			makeAnchoredPart("CIWSClamp_" .. tostring(idx), Vector3.new(1.18, 1.18, 0.28), tier.AccentColor, Enum.Material.Metal, originCF * CFrame.new(0, 0, zOff), turret.HeadModel)
		end
		local sensor = makeAnchoredPart("Sensor", Vector3.new(1.42, 0.34, 0.26), tier.VisorColor, Enum.Material.Neon, originCF * CFrame.new(0, 0.64, -1.58), turret.HeadModel)
		local light = Instance.new("PointLight")
		light.Color = tier.VisorColor
		light.Brightness = 1.9
		light.Range = 24
		light.Parent = sensor
		turret.HeadModel.PrimaryPart = headCore
		turret.MuzzleOffset = CFrame.new(0, 0, -4.85)
		local _ = radomeBase
	end

	turret.Model.PrimaryPart = turret.HeadModel.PrimaryPart

	-- Re-attach floating tier badge to the new HeadCore
	local badge = Instance.new("BillboardGui")
	badge.Name = "TurretBadge"
	badge.Size = UDim2.fromOffset(132, 24)
	badge.StudsOffset = Vector3.new(0, 2.35, 0)
	badge.MaxDistance = 70
	badge.Adornee = turret.HeadModel.PrimaryPart
	badge.Parent = turret.HeadModel.PrimaryPart

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.Text = string.format("SENTRY • LV.%d", level)
	label.TextColor3 = tier.AccentColor
	label.TextStrokeTransparency = 0.25
	label.TextSize = 11
	label.Parent = badge
	turret.BadgeLabel = label

	refreshTurretPrompt(turret)

	if animate then
		local twInfo = TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		for _, desc in ipairs(turret.HeadModel:GetDescendants()) do
			if desc:IsA("BasePart") then
				local targetCF = desc.CFrame
				desc.CFrame = targetCF - Vector3.new(0, 0.85, 0)
				TweenService:Create(desc, twInfo, { CFrame = targetCF }):Play()
			end
		end
	end
end

local function buildTurretOnPad(pad: BasePart, owner: Player?): ActiveTurret
	turretCounter += 1
	local turretId = "Turret_" .. tostring(turretCounter)
	local baseTop = pad.Position + Vector3.new(0, pad.Size.Y * 0.5, 0)
	local model = Instance.new("Model")
	model.Name = "AutoTurret_" .. turretId

	local baseModel = Instance.new("Model")
	baseModel.Name = "BaseStand"
	baseModel.Parent = model

	local pedestal = makeAnchoredPart(
		"Pedestal",
		Vector3.new(2.2, 2.4, 2.2),
		Color3.fromRGB(58, 64, 74),
		Enum.Material.Metal,
		CFrame.new(baseTop + Vector3.new(0, 1.2, 0)),
		baseModel
	)
	pedestal.CanCollide = true

	-- Interactive [E] Upgrade ProximityPrompt on every deployed Sentry Turret!
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DefensePrompt"
	prompt.ActionText = "Upgrade Turret"
	prompt.ObjectText = "Sentry Turret — Lv.1"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("DefenseTargetType", "Turret")
	prompt:SetAttribute("DefenseTargetId", turretId)
	prompt.Parent = pedestal

	local pivotPos = baseTop + Vector3.new(0, 3.6, 0)
	local headModel = Instance.new("Model")
	headModel.Name = "HeadPivot"
	headModel.Parent = model

	model.Parent = turretsFolder

	local dummyLbl = Instance.new("TextLabel")
	local turret: ActiveTurret = {
		Id = turretId,
		Level = 1,
		Model = model,
		BaseModel = baseModel,
		HeadModel = headModel,
		PromptPart = pedestal,
		Prompt = prompt,
		BadgeLabel = dummyLbl,
		MuzzleOffset = CFrame.new(0, 0, -2.7),
		PivotPos = pivotPos,
		Pad = pad,
		Owner = owner,
		LastFireTime = 0,
	}

	rebuildTurretVisuals(turret, false)
	return turret
end

local function hasClearShot(origin: Vector3, targetPart: BasePart, targetModel: Model): boolean
	local dir = targetPart.Position - origin
	local ignoreList: { Instance } = { turretsFolder }
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(ignoreList, p.Character)
		end
	end
	local vfx = Workspace:FindFirstChild("VFX")
	if vfx then
		table.insert(ignoreList, vfx)
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignoreList

	local hit = Workspace:Raycast(origin, dir, params)
	if not hit then
		return true
	end
	return hit.Instance:IsDescendantOf(targetModel)
end

local function findNearestZombie(origin: Vector3, maxRange: number): (Model?, BasePart?)
	if not zombieServiceRef then
		return nil, nil
	end
	local models: { Model } = zombieServiceRef.GetActiveModels()
	local bestModel: Model? = nil
	local bestPart: BasePart? = nil
	local bestDist = maxRange

	for _, zombie in ipairs(models) do
		local torso = zombie:FindFirstChild("Torso") or zombie:FindFirstChild("HumanoidRootPart")
		if torso and torso:IsA("BasePart") then
			local dist = (torso.Position - origin).Magnitude
			if dist < bestDist and hasClearShot(origin, torso, zombie) then
				bestDist = dist
				bestModel = zombie
				bestPart = torso
			end
		end
	end

	return bestModel, bestPart
end

local teamDmgMult = 1.0
local teamRangeMult = 1.0

function TurretService.SetTeamModifiers(dmgMult: number, rangeMult: number)
	teamDmgMult = math.max(0.5, dmgMult or 1.0)
	teamRangeMult = math.max(0.5, rangeMult or 1.0)
end

local function stepTurrets()
	local now = os.clock()
	local powerFailure = (Workspace:GetAttribute("PowerFailureActive") == true)
	local gridOverclock = (Workspace:GetAttribute("OverclockedGridActive") == true)
	for _, turret in ipairs(activeTurrets) do
		if not turret.Model.Parent then
			continue
		end

		local tier = getTurretTier(turret.Level)
		local range = (tier.Range or GameConfig.Turret.Range) * teamRangeMult
		local baseFireRate = tier.FireRate or GameConfig.Turret.FireRate
		local fireRate = powerFailure and (baseFireRate * 2.2) or (gridOverclock and (baseFireRate / 1.65) or baseFireRate)
		local dmg = math.floor((tier.Damage or GameConfig.Turret.Damage) * teamDmgMult * (gridOverclock and 1.35 or 1.0) + 0.5)
		local tracerCol = gridOverclock and Color3.fromRGB(82, 238, 255) or (tier.TracerColor or GameConfig.Turret.TracerColor)

		if turret.BadgeLabel and turret.BadgeLabel.Parent then
			if powerFailure then
				turret.BadgeLabel.Text = string.format("LOW POWER • LV.%d", turret.Level)
				turret.BadgeLabel.TextColor3 = (math.floor(now * 4) % 2 == 0) and Color3.fromRGB(255, 92, 58) or Color3.fromRGB(255, 206, 72)
			elseif gridOverclock then
				turret.BadgeLabel.Text = string.format("OVERCLOCKED • LV.%d", turret.Level)
				turret.BadgeLabel.TextColor3 = Color3.fromRGB(82, 238, 255)
			else
				local expected = string.format("SENTRY • LV.%d", turret.Level)
				if turret.BadgeLabel.Text ~= expected then
					turret.BadgeLabel.Text = expected
					turret.BadgeLabel.TextColor3 = tier.AccentColor
				end
			end
		end

		local targetModel, targetPart = findNearestZombie(turret.PivotPos, range)
		if targetModel and targetPart then
			local aimCF = CFrame.lookAt(turret.PivotPos, targetPart.Position)
			turret.HeadModel:PivotTo(aimCF)

			if now - turret.LastFireTime >= fireRate then
				turret.LastFireTime = now
				local muzzlePos = (aimCF * turret.MuzzleOffset).Position
				local hitPos = targetPart.Position + Vector3.new(0, 0.2, 0)
				local validOwner = (turret.Owner and turret.Owner.Parent == Players) and turret.Owner or nil
				local didHit = zombieServiceRef.DamageZombie(targetModel, dmg, validOwner)

				if fireWeaponRemote then
					fireWeaponRemote:FireAllClients({
						ShooterUserId = validOwner and validOwner.UserId or 0,
						WeaponId = "Turret",
						TracerColor = tracerCol,
						Pellets = {
							{
								StartPos = muzzlePos,
								EndPos = hitPos,
								HitNormal = (muzzlePos - hitPos).Unit,
								HitZombie = didHit,
								IsCrit = false,
								Damage = didHit and dmg or 0,
							},
						},
					})
				end
			end
		end
	end
end

function TurretService.Init(zombieService: any, remotesFolder: Folder)
	zombieServiceRef = zombieService
	turretsFolder = ensureTurretsFolder()
	fireWeaponRemote = remotesFolder:WaitForChild("FireWeapon") :: RemoteEvent

	local accum = 0
	RunService.Heartbeat:Connect(function(dt)
		accum += dt
		if accum >= 0.08 then
			accum = 0
			stepTurrets()
		end
	end)
end

function TurretService.GetCount(): number
	return #activeTurrets
end

function TurretService.GetTurretById(turretId: string): ActiveTurret?
	for _, turret in ipairs(activeTurrets) do
		if turret.Id == turretId and turret.Model.Parent then
			return turret
		end
	end
	return nil
end

function TurretService.GetTurretBasePart(turretId: string): BasePart?
	local turret = TurretService.GetTurretById(turretId)
	return turret and turret.PromptPart or nil
end

function TurretService.GetTurretSnapshot(): { [string]: any }
	local snap: { [string]: any } = {}
	for _, turret in ipairs(activeTurrets) do
		if turret.Model.Parent then
			local tier = getTurretTier(turret.Level)
			snap[turret.Id] = {
				Id = turret.Id,
				Level = turret.Level,
				MaxLevel = GameConfig.Turret.MaxLevel or 5,
				Name = tier.Name,
				Damage = tier.Damage,
				FireRate = tier.FireRate,
				Range = tier.Range,
				PadName = turret.Pad.Name,
			}
		end
	end
	return snap
end

function TurretService.UpgradeTurret(turretId: string): (boolean, number, any)
	local turret = TurretService.GetTurretById(turretId)
	local maxLv = GameConfig.Turret.MaxLevel or 5
	if not turret or turret.Level >= maxLv then
		return false, turret and turret.Level or 1, nil
	end
	turret.Level += 1
	rebuildTurretVisuals(turret, true)
	return true, turret.Level, getTurretTier(turret.Level)
end

-- Synchronously glide all deployed Auto-Turrets when TurretPads relocate during base expansion
function TurretService.SyncTurretsToPads(padTargetCFs: { [BasePart]: CFrame }, duration: number)
	for _, turret in ipairs(activeTurrets) do
		local pad = turret.Pad
		local targetCF = pad and padTargetCFs[pad]
		if not targetCF or not turret.Model.Parent then
			continue
		end

		local oldBaseTop = turret.PivotPos - Vector3.new(0, 3.6, 0)
		local newBaseTop = targetCF.Position + Vector3.new(0, pad.Size.Y * 0.5, 0)
		local delta = newBaseTop - oldBaseTop
		turret.PivotPos = newBaseTop + Vector3.new(0, 3.6, 0)

		if delta.Magnitude < 0.01 then
			continue
		end

		local tweenInfo = (duration > 0) and TweenInfo.new(duration, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out) or nil
		for _, desc in ipairs(turret.Model:GetDescendants()) do
			if desc:IsA("BasePart") then
				local destCF = desc.CFrame + delta
				if tweenInfo then
					TweenService:Create(desc, tweenInfo, { CFrame = destCF }):Play()
				else
					desc.CFrame = destCF
				end
			end
		end
	end
end

function TurretService.PlaceTurret(owner: Player?): (boolean, string)
	if #activeTurrets >= GameConfig.Match.MaxTurrets then
		return false, "All 4 turret pads are already active!"
	end
	local pad = getAvailablePad()
	if not pad then
		return false, "No open turret pads remaining!"
	end

	occupiedPads[pad] = true
	pad.Color = Color3.fromRGB(85, 225, 130)
	local turret = buildTurretOnPad(pad, owner)
	table.insert(activeTurrets, turret)
	return true, string.format("Auto-Turret deployed on %s! (%d/%d)", pad.Name, #activeTurrets, GameConfig.Match.MaxTurrets)
end

function TurretService.ClearAll()
	for _, turret in ipairs(activeTurrets) do
		if turret.Model.Parent then
			turret.Model:Destroy()
		end
		if turret.Pad and turret.Pad.Parent then
			turret.Pad.Color = Color3.fromRGB(230, 175, 45)
		end
	end
	table.clear(activeTurrets)
	table.clear(occupiedPads)
	turretCounter = 0
	if turretsFolder then
		turretsFolder:ClearAllChildren()
	end
end

return TurretService

