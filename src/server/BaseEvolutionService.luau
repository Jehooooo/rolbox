--!strict
-- BaseEvolutionService.luau
-- Physically & Architecturally Evolving 5-Level Base Fortress (Workspace.BaseEvolution):
--   Lv.1 Abandoned Safehouse       -> Wood planks, rusted corrugated sheets, boarded windows, pallets, dim work-lamps
--   Lv.2 Reinforced Outpost        -> Bolted steel plating, 1 Climbable Watchtower (NE), sandbags, floodlights, functional Barbed Wire
--   Lv.3 Military Defense Base     -> Sloped concrete bunkers, armored blast gates, 2 Guard Towers (NE/SW), containers, comms tower
--   Lv.4 Advanced Survival Facility-> Riveted steel compound, 4 Corner Towers, Security Archways, Medical & Ammo Stations, Black Market Hatch
--   Lv.5 Apocalypse Fortress       -> Obsidian-gold citadel walls, 4 Bastion Towers w/ rotating Searchlights, Warning Sirens, Radar & Electric Wire!
-- Includes a 6-Step Animated Construction Sequence (horn -> recede -> staggered rise -> weld sparks -> lights on -> banner).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local BaseEvolutionService = {}

export type EvolutionCallbacks = {
	GetPlayerCoins: (player: Player) -> number,
	SpendPlayerCoins: (player: Player, amount: number) -> boolean,
	GetCurrentWave: () -> number,
	BoostCoreMaxHP: (bonusHP: number) -> (),
	HealPlayer: (player: Player, amount: number) -> (),
	RefillPlayerAmmo: (player: Player, fraction: number) -> number,
	NotifyFeed: (text: string, color: Color3?) -> (),
	OnFortressEvolved: ((newLevel: number) -> ())?,
}

local evolutionFolder: Folder
local structureModel: Model? = nil
local terminalPart: Part? = nil
local terminalPrompt: ProximityPrompt? = nil
local terminalSignLabel: TextLabel? = nil
local evolutionRemote: RemoteEvent? = nil

local zombieServiceRef: any = nil
local callbacks: EvolutionCallbacks? = nil

local currentLevel = 1
local currentWallHalf = 78.0
local isConstructing = false
local isBossAlert = false
local wave20CrownActive = false

local searchlightPivots: { { Part: BasePart, BaseCF: CFrame, Speed: number, Phase: number } } = {}
local sirenBeacons: { { Part: BasePart, Light: PointLight, Phase: number } } = {}
local radarDishes: { { Part: BasePart, BaseCF: CFrame, Speed: number } } = {}
local barbedWireStrips: { { Pos: Vector3, IsNS: boolean, HalfSpan: number, Electrified: boolean } } = {}

local medStationCd: { [Player]: number } = {}
local ammoStationCd: { [Player]: number } = {}
local animLoopStarted = false
local wireDamageAccum = 0

local function ensureFolder(): Folder
	local existing = Workspace:FindFirstChild("BaseEvolution")
	if existing and existing:IsA("Folder") then
		existing:ClearAllChildren()
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "BaseEvolution"
	f.Parent = Workspace
	return f
end

local function makePart(name: string, size: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, parent: Instance, canCollide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = col
	p.Material = mat
	p.Anchored = true
	p.CanCollide = (canCollide ~= false)
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function addSign(part: BasePart, face: Enum.NormalId, text: string, textCol: Color3, bgCol: Color3?)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 36
	sg.Parent = part
	local tl = Instance.new("TextLabel")
	tl.Size = UDim2.fromScale(1, 1)
	tl.BackgroundColor3 = bgCol or Color3.fromRGB(16, 18, 22)
	tl.BackgroundTransparency = bgCol and 0.1 or 1
	tl.BorderSizePixel = 0
	tl.Font = Enum.Font.GothamBlack
	tl.Text = text
	tl.TextColor3 = textCol
	tl.TextScaled = true
	tl.Parent = sg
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

local function playSiteSound(pos: Vector3, soundId: string, vol: number, speed: number)
	local a = Instance.new("Part")
	a.Name = "ConstructionSFX"
	a.Anchored = true
	a.CanCollide = false
	a.CanQuery = false
	a.Transparency = 1
	a.Size = Vector3.new(0.2, 0.2, 0.2)
	a.CFrame = CFrame.new(pos)
	a.Parent = getVfxParent()
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = vol
	s.PlaybackSpeed = speed
	s.RollOffMaxDistance = 180
	s.Parent = a
	s:Play()
	task.delay(3.5, function()
		if a.Parent then a:Destroy() end
	end)
end

local function spawnConstructionParticles(pos: Vector3, col1: Color3, col2: Color3, count: number)
	local a = Instance.new("Part")
	a.Name = "ConstructionVFX"
	a.Anchored = true
	a.CanCollide = false
	a.CanQuery = false
	a.Transparency = 1
	a.Size = Vector3.new(4, 2, 4)
	a.CFrame = CFrame.new(pos)
	a.Parent = getVfxParent()
	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(col1, col2)
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(0.55, 1.15)
	pe.Speed = NumberRange.new(6, 18)
	pe.SpreadAngle = Vector2.new(75, 75)
	pe.Enabled = false
	pe.Parent = a
	pe:Emit(count)
	task.delay(1.4, function()
		if a.Parent then a:Destroy() end
	end)
end

-- Helper: Climbable Defensive Watchtower at a specific corner (distinct per Level 2 / 3 / 4 / 5!)
local function buildWatchtower(parent: Instance, cornerX: number, cornerZ: number, level: number, idx: number)
	local towerModel = Instance.new("Model")
	towerModel.Name = string.format("Watchtower_Lv%d_%d", level, idx)
	towerModel.Parent = parent

	local dirToCenter = Vector3.new(-cornerX, 0, -cornerZ).Unit
	local towerH = (level == 2 and 16) or (level == 3 and 20) or (level == 4 and 24) or 29
	local deckW = (level >= 4) and 13 or 11
	local legCol = (level == 2 and Color3.fromRGB(68, 72, 78))
		or (level == 3 and Color3.fromRGB(84, 90, 76))
		or (level == 4 and Color3.fromRGB(52, 60, 72))
		or Color3.fromRGB(28, 30, 38)
	local legMat = (level == 3) and Enum.Material.Concrete or Enum.Material.DiamondPlate
	local accentCol = (level == 2 and Color3.fromRGB(242, 184, 64))
		or (level == 3 and Color3.fromRGB(118, 212, 134))
		or (level == 4 and Color3.fromRGB(72, 218, 255))
		or Color3.fromRGB(255, 78, 96)

	-- 4 heavy vertical support legs
	local legOff = deckW * 0.42
	for _, ox in ipairs({ -legOff, legOff }) do
		for _, oz in ipairs({ -legOff, legOff }) do
			makePart("TowerLeg", Vector3.new(1.5, towerH, 1.5), CFrame.new(cornerX + ox, towerH * 0.5, cornerZ + oz), legCol, legMat, towerModel)
		end
	end

	-- Elevated Floor Deck
	makePart("TowerDeck", Vector3.new(deckW, 1.0, deckW), CFrame.new(cornerX, towerH + 0.5, cornerZ), legCol, Enum.Material.DiamondPlate, towerModel)

	-- Climbable Roblox TrussPart Ladder facing inward toward courtyard so players can climb up & snipe!
	local ladder = Instance.new("TrussPart")
	ladder.Name = "TowerLadder"
	ladder.Size = Vector3.new(2, towerH + 1.2, 2)
	ladder.CFrame = CFrame.new(cornerX + dirToCenter.X * (deckW * 0.52), (towerH + 1.2) * 0.5, cornerZ + dirToCenter.Z * (deckW * 0.52))
	ladder.Color = Color3.fromRGB(142, 148, 156)
	ladder.Material = Enum.Material.Metal
	ladder.Anchored = true
	ladder.Parent = towerModel

	-- Protective Parapet Walls around deck (leaving gap at ladder entry!)
	local wallH = (level >= 4) and 4.2 or 3.4
	local sides = {
		{ Pos = Vector3.new(0, 0, -deckW * 0.46), Sz = Vector3.new(deckW, wallH, 0.8), Skip = (dirToCenter.Z < -0.5) },
		{ Pos = Vector3.new(0, 0, deckW * 0.46), Sz = Vector3.new(deckW, wallH, 0.8), Skip = (dirToCenter.Z > 0.5) },
		{ Pos = Vector3.new(-deckW * 0.46, 0, 0), Sz = Vector3.new(0.8, wallH, deckW), Skip = (dirToCenter.X < -0.5) },
		{ Pos = Vector3.new(deckW * 0.46, 0, 0), Sz = Vector3.new(0.8, wallH, deckW), Skip = (dirToCenter.X > 0.5) },
	}
	for _, s in ipairs(sides) do
		if not s.Skip then
			makePart("Parapet", s.Sz, CFrame.new(cornerX + s.Pos.X, towerH + 1.0 + wallH * 0.5, cornerZ + s.Pos.Z), legCol, legMat, towerModel)
		end
	end

	-- Canopy Roof & Glowing Trim (Levels 3–5)
	if level >= 3 then
		local roofY = towerH + 9.2
		for _, ox in ipairs({ -legOff, legOff }) do
			for _, oz in ipairs({ -legOff, legOff }) do
				makePart("RoofPillar", Vector3.new(0.9, 8.2, 0.9), CFrame.new(cornerX + ox, towerH + 5.1, cornerZ + oz), legCol, Enum.Material.Metal, towerModel)
			end
		end
		makePart("TowerRoof", Vector3.new(deckW + 1.6, 0.9, deckW + 1.6), CFrame.new(cornerX, roofY, cornerZ), legCol, Enum.Material.DiamondPlate, towerModel)
		makePart("RoofAccentTrim", Vector3.new(deckW + 1.8, 0.32, deckW + 1.8), CFrame.new(cornerX, roofY + 0.55, cornerZ), accentCol, Enum.Material.Neon, towerModel, false)

		-- Level 5 Bastion Towers: Rotating Volumetric Searchlight + Radar Array!
		if level >= 5 then
			local outYaw = math.atan2(cornerX, cornerZ)
			local baseCF = CFrame.new(cornerX, roofY + 2.2, cornerZ) * CFrame.Angles(0, outYaw, 0)
			local pivot = makePart("SearchlightHead", Vector3.new(2.0, 1.6, 2.6), baseCF, Color3.fromRGB(24, 26, 32), Enum.Material.Metal, towerModel, false)
			local lens = makePart("SearchlightLens", Vector3.new(1.5, 1.1, 0.25), baseCF * CFrame.new(0, 0, -1.35), Color3.fromRGB(255, 246, 205), Enum.Material.Neon, towerModel, false)
			local sl = Instance.new("SpotLight")
			sl.Color = Color3.fromRGB(255, 244, 210)
			sl.Brightness = 4.5
			sl.Range = 60
			sl.Angle = 52
			sl.Face = Enum.NormalId.Front
			sl.Parent = lens
			local w = Instance.new("WeldConstraint")
			w.Part0 = pivot
			w.Part1 = lens
			w.Parent = lens

			-- Translucent sweeping volumetric searchlight beam cone!
			local beam = makePart("SearchlightBeam", Vector3.new(5.2, 5.2, 46), baseCF * CFrame.new(0, -5.5, -24) * CFrame.Angles(math.rad(-14), 0, 0), Color3.fromRGB(255, 244, 200), Enum.Material.ForceField, towerModel, false)
			beam.Transparency = 0.84
			beam.CastShadow = false
			local bw = Instance.new("WeldConstraint")
			bw.Part0 = pivot
			bw.Part1 = beam
			bw.Parent = beam
			table.insert(searchlightPivots, { Part = pivot, BaseCF = baseCF, Speed = 0.55 + idx * 0.12, Phase = idx * 1.4 })

			-- Spinning Roof Radar Dish on alternating towers
			if idx % 2 == 1 then
				local rCF = CFrame.new(cornerX, roofY + 4.8, cornerZ)
				local dish = makePart("RadarDish", Vector3.new(5.8, 2.2, 0.5), rCF, Color3.fromRGB(238, 186, 54), Enum.Material.Metal, towerModel, false)
				table.insert(radarDishes, { Part = dish, BaseCF = rCF, Speed = 1.65 })
			end
		end
	end

	-- Bright Exterior Floodlight illuminating courtyard + outer approach
	local flood = makePart("TowerFloodlight", Vector3.new(2.2, 0.7, 0.9), CFrame.new(cornerX, towerH + 3.8, cornerZ), Color3.fromRGB(255, 245, 218), Enum.Material.Neon, towerModel, false)
	local pl = Instance.new("PointLight")
	pl.Color = (level >= 4) and Color3.fromRGB(215, 240, 255) or Color3.fromRGB(255, 232, 188)
	pl.Brightness = (level >= 4) and 2.6 or 1.9
	pl.Range = 54
	pl.Parent = flood
end

-- Build Interactive Stations unlocked at Level 4+ (Medical Station, Ammo Station, Black Market Hatch)
local function buildLevel4Stations(parent: Instance, level: number)
	-- 1. Functional Interactive MEDICAL STATION at (-28, 0, 26)
	local medModel = Instance.new("Model")
	medModel.Name = "MedicalStation"
	medModel.Parent = parent
	local mPos = Vector3.new(-28, 0, 26)
	makePart("MedBase", Vector3.new(9.5, 0.8, 7.5), CFrame.new(mPos + Vector3.new(0, 0.4, 0)), Color3.fromRGB(210, 216, 224), Enum.Material.Concrete, medModel)
	local medCab = makePart("MedCabinet", Vector3.new(7.4, 6.2, 2.2), CFrame.new(mPos + Vector3.new(0, 3.8, 2.2)), Color3.fromRGB(232, 238, 244), Enum.Material.SmoothPlastic, medModel)
	makePart("MedRoof", Vector3.new(9.8, 0.7, 7.8), CFrame.new(mPos + Vector3.new(0, 7.4, 0)), Color3.fromRGB(48, 56, 66), Enum.Material.DiamondPlate, medModel)
	makePart("MedCrossV", Vector3.new(0.65, 2.2, 0.2), CFrame.new(mPos + Vector3.new(0, 4.4, 1.0)), Color3.fromRGB(235, 58, 68), Enum.Material.Neon, medModel, false)
	makePart("MedCrossH", Vector3.new(2.2, 0.65, 0.2), CFrame.new(mPos + Vector3.new(0, 4.4, 1.0)), Color3.fromRGB(235, 58, 68), Enum.Material.Neon, medModel, false)
	local medLight = Instance.new("PointLight")
	medLight.Color = Color3.fromRGB(115, 255, 195)
	medLight.Brightness = 1.8
	medLight.Range = 22
	medLight.Parent = medCab
	addSign(medCab, Enum.NormalId.Front, "MED STATION", Color3.fromRGB(72, 245, 168))

	local medPrompt = Instance.new("ProximityPrompt")
	medPrompt.Name = "MedStationPrompt"
	medPrompt.ObjectText = "Facility Medical Station"
	medPrompt.ActionText = "Heal +65 HP (18s CD)"
	medPrompt.KeyboardKeyCode = Enum.KeyCode.E
	medPrompt.HoldDuration = 0.25
	medPrompt.MaxActivationDistance = 12
	medPrompt.RequiresLineOfSight = false
	medPrompt.Parent = medCab
	medPrompt.Triggered:Connect(function(player)
		local now = os.clock()
		local readyAt = medStationCd[player] or 0
		if now < readyAt then
			if callbacks then
				callbacks.NotifyFeed(string.format("Med Station recharging (%ds)...", math.ceil(readyAt - now)), Color3.fromRGB(242, 186, 62))
			end
			return
		end
		medStationCd[player] = now + 18
		if callbacks then
			callbacks.HealPlayer(player, 65)
			callbacks.NotifyFeed(player.Name .. " healed at the Facility Medical Station (+65 HP)!", Color3.fromRGB(72, 245, 168))
		end
		playSiteSound(mPos, "rbxassetid://4604186785", 0.7, 1.35)
	end)

	-- 2. Functional Interactive AMMO STATION at (28, 0, 26)
	local ammoModel = Instance.new("Model")
	ammoModel.Name = "AmmoStation"
	ammoModel.Parent = parent
	local aPos = Vector3.new(28, 0, 26)
	makePart("AmmoBase", Vector3.new(9.5, 0.8, 7.5), CFrame.new(aPos + Vector3.new(0, 0.4, 0)), Color3.fromRGB(58, 64, 54), Enum.Material.DiamondPlate, ammoModel)
	local ammoBench = makePart("AmmoLocker", Vector3.new(7.4, 5.8, 2.4), CFrame.new(aPos + Vector3.new(0, 3.6, 2.2)), Color3.fromRGB(64, 76, 56), Enum.Material.Metal, ammoModel)
	makePart("AmmoRoof", Vector3.new(9.8, 0.7, 7.8), CFrame.new(aPos + Vector3.new(0, 7.2, 0)), Color3.fromRGB(42, 46, 52), Enum.Material.DiamondPlate, ammoModel)
	makePart("AmmoTrim", Vector3.new(7.6, 0.35, 2.6), CFrame.new(aPos + Vector3.new(0, 6.2, 2.2)), Color3.fromRGB(242, 186, 58), Enum.Material.Neon, ammoModel, false)
	local ammoLight = Instance.new("PointLight")
	ammoLight.Color = Color3.fromRGB(255, 206, 86)
	ammoLight.Brightness = 1.8
	ammoLight.Range = 22
	ammoLight.Parent = ammoBench
	addSign(ammoBench, Enum.NormalId.Front, "AMMO DEPOT", Color3.fromRGB(255, 206, 72))

	local ammoPrompt = Instance.new("ProximityPrompt")
	ammoPrompt.Name = "AmmoStationPrompt"
	ammoPrompt.ObjectText = "Facility Ammo Depot"
	ammoPrompt.ActionText = "Resupply 60% Ammo (18s CD)"
	ammoPrompt.KeyboardKeyCode = Enum.KeyCode.E
	ammoPrompt.HoldDuration = 0.25
	ammoPrompt.MaxActivationDistance = 12
	ammoPrompt.RequiresLineOfSight = false
	ammoPrompt.Parent = ammoBench
	ammoPrompt.Triggered:Connect(function(player)
		local now = os.clock()
		local readyAt = ammoStationCd[player] or 0
		if now < readyAt then
			if callbacks then
				callbacks.NotifyFeed(string.format("Ammo Depot restocking (%ds)...", math.ceil(readyAt - now)), Color3.fromRGB(242, 186, 62))
			end
			return
		end
		ammoStationCd[player] = now + 18
		local added = callbacks and callbacks.RefillPlayerAmmo(player, 0.60) or 0
		if callbacks then
			callbacks.NotifyFeed(string.format("%s resupplied +%d rounds at the Ammo Depot!", player.Name, added), Color3.fromRGB(255, 206, 72))
		end
		playSiteSound(aPos, "rbxassetid://4604186785", 0.72, 1.05)
	end)

	-- 3. Illuminated Perimeter Security Gantry framing the persistent Underground Black Market Hatch at (0, 0, 29)
	--    (cleanly surrounds CourtyardBlackMarketHatch without overlapping or burying its center hatch plate!)
	local hatchModel = Instance.new("Model")
	hatchModel.Name = "BlackMarketHatchGantry"
	hatchModel.Parent = parent
	local hPos = Vector3.new(0, 0, 29)
	local neonCol = (level >= 5) and Color3.fromRGB(255, 58, 92) or Color3.fromRGB(186, 72, 255)
	for _, sx in ipairs({ -5.4, 5.4 }) do
		makePart("GantryPillar", Vector3.new(1.1, 8.8, 1.1), CFrame.new(hPos + Vector3.new(sx, 4.4, 0)), Color3.fromRGB(32, 34, 42), Enum.Material.DiamondPlate, hatchModel)
		makePart("GantryRail", Vector3.new(0.45, 2.6, 8.6), CFrame.new(hPos + Vector3.new(sx, 1.3, 0)), Color3.fromRGB(48, 44, 58), Enum.Material.Metal, hatchModel)
	end
	local archSign = makePart("GantryHeader", Vector3.new(12.2, 2.2, 1.4), CFrame.new(hPos + Vector3.new(0, 8.6, 0)), Color3.fromRGB(26, 22, 34), Enum.Material.DiamondPlate, hatchModel, false)
	local archStrip = makePart("GantryNeonStrip", Vector3.new(12.4, 0.32, 1.6), CFrame.new(hPos + Vector3.new(0, 7.35, 0)), neonCol, Enum.Material.Neon, hatchModel, false)
	local hLight = Instance.new("PointLight")
	hLight.Color = neonCol
	hLight.Brightness = 2.1
	hLight.Range = 22
	hLight.Parent = archStrip
	addSign(archSign, Enum.NormalId.Front, "BLACK MARKET BUNKER", Color3.fromRGB(255, 118, 224), Color3.fromRGB(22, 16, 28))
	addSign(archSign, Enum.NormalId.Back, "BLACK MARKET BUNKER", Color3.fromRGB(255, 118, 224), Color3.fromRGB(22, 16, 28))
end

-- Build the entire architectural identity for the given Level (1..5) cleanly synced to WallHalf!
local function buildArchitectureForLevel(level: number, wallHalf: number, animateRise: boolean)
	table.clear(searchlightPivots)
	table.clear(sirenBeacons)
	table.clear(radarDishes)
	table.clear(barbedWireStrips)

	if structureModel and structureModel.Parent then
		structureModel:Destroy()
	end

	local m = Instance.new("Model")
	m.Name = string.format("Fortress_Level_%d", level)
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	structureModel = m

	local gateHalf = (GameConfig.BaseExpansion and GameConfig.BaseExpansion.GateOpeningHalfWidth) or 12.0
	local wallInner = wallHalf - 2.2
	local wallOuter = wallHalf + 3.2
	local cornerIn = wallHalf - 11.5

	local sides = {
		{ Name = "North", IsNS = true, Sign = -1 },
		{ Name = "South", IsNS = true, Sign = 1 },
		{ Name = "East", IsNS = false, Sign = 1 },
		{ Name = "West", IsNS = false, Sign = -1 },
	}

	local function sideCF(isNS: boolean, sign: number, along: number, y: number, dist: number): CFrame
		if isNS then
			return CFrame.new(along, y, sign * dist)
		else
			return CFrame.new(sign * dist, y, along) * CFrame.Angles(0, math.rad(90), 0)
		end
	end

	-- === LEVEL 1: ABANDONED SAFEHOUSE ===
	if level == 1 then
		local wood = Color3.fromRGB(122, 86, 54)
		local darkWood = Color3.fromRGB(88, 60, 38)
		local rust = Color3.fromRGB(116, 72, 52)
		local lampAmber = Color3.fromRGB(255, 198, 108)

		for _, s in ipairs(sides) do
			for _, sideMul in ipairs({ -1, 1 }) do
				local segCenter = sideMul * (gateHalf + (wallHalf - gateHalf) * 0.45)
				local segLen = math.max(18, (wallHalf - gateHalf) - 10)
				-- Patchwork wooden wall cladding + rusted corrugated metal sheets
				makePart("SafehouseWoodPlank", Vector3.new(segLen, 8.5, 0.6), sideCF(s.IsNS, s.Sign, segCenter, 4.5, wallInner), wood, Enum.Material.WoodPlanks, m, false)
				makePart("RustMetalPatch", Vector3.new(12, 5.2, 0.7), sideCF(s.IsNS, s.Sign, segCenter - sideMul * 6, 3.8, wallInner - 0.35), rust, Enum.Material.CorrodedMetal, m, false)
				-- Boarded broken window frame with crooked timber planks
				makePart("BrokenWindowFrame", Vector3.new(6.8, 4.6, 0.9), sideCF(s.IsNS, s.Sign, segCenter + sideMul * 7, 6.2, wallInner - 0.3), darkWood, Enum.Material.Wood, m, false)
				makePart("BoardSlat1", Vector3.new(7.4, 0.9, 0.4), sideCF(s.IsNS, s.Sign, segCenter + sideMul * 7, 5.6, wallInner - 0.8) * CFrame.Angles(0, 0, math.rad(9)), wood, Enum.Material.WoodPlanks, m, false)
				makePart("BoardSlat2", Vector3.new(7.4, 0.9, 0.4), sideCF(s.IsNS, s.Sign, segCenter + sideMul * 7, 6.9, wallInner - 0.8) * CFrame.Angles(0, 0, math.rad(-11)), wood, Enum.Material.WoodPlanks, m, false)
			end
			-- Dim salvaged work-lamp hanging over each entrance
			local lamp = makePart("WorkLamp", Vector3.new(3.6, 0.6, 0.9), sideCF(s.IsNS, s.Sign, 0, 12.2, wallInner - 1.2), lampAmber, Enum.Material.Neon, m, false)
			local pl = Instance.new("PointLight")
			pl.Color = lampAmber
			pl.Brightness = 1.15
			pl.Range = 28
			pl.Parent = lamp
		end
		-- Makeshift corner timber lean-to roofs & stacked wooden crates/pallets
		for _, cx in ipairs({ -cornerIn, cornerIn }) do
			for _, cz in ipairs({ -cornerIn, cornerIn }) do
				makePart("ScrapRoof", Vector3.new(14, 0.6, 14), CFrame.new(cx, 11.2, cz) * CFrame.Angles(math.rad(6), 0, math.rad(cx > 0 and 6 or -6)), rust, Enum.Material.CorrodedMetal, m, false)
				makePart("ScrapCrate", Vector3.new(4.2, 3.2, 4.2), CFrame.new(cx, 1.6, cz), darkWood, Enum.Material.WoodPlanks, m)
			end
		end

	-- === LEVEL 2: REINFORCED OUTPOST ===
	elseif level == 2 then
		local steel = Color3.fromRGB(64, 70, 78)
		local darkSteel = Color3.fromRGB(44, 48, 56)
		local sandbag = Color3.fromRGB(168, 152, 118)
		local wireCol = Color3.fromRGB(142, 148, 154)

		for _, s in ipairs(sides) do
			for _, sideMul in ipairs({ -1, 1 }) do
				local segCenter = sideMul * (gateHalf + (wallHalf - gateHalf) * 0.46)
				local segLen = math.max(20, (wallHalf - gateHalf) - 8)
				-- Bolted metal wall armor + vertical steel I-beams
				makePart("OutpostSteelPlate", Vector3.new(segLen, 11.5, 0.9), sideCF(s.IsNS, s.Sign, segCenter, 6.0, wallInner), steel, Enum.Material.DiamondPlate, m, false)
				makePart("SteelIBeam", Vector3.new(1.4, 13.0, 1.6), sideCF(s.IsNS, s.Sign, segCenter, 6.5, wallInner - 0.6), darkSteel, Enum.Material.Metal, m)
				-- Sandbag defensive gun-nests flanking each gate
				makePart("SandbagNest", Vector3.new(7.5, 3.2, 2.8), sideCF(s.IsNS, s.Sign, sideMul * (gateHalf + 5.5), 1.6, wallInner - 2.6), sandbag, Enum.Material.Fabric, m)
				-- FUNCTIONAL BARBED-WIRE FENCING outside the walls!
				makePart("BarbedWireCoil", Vector3.new(segLen, 2.2, 2.4), sideCF(s.IsNS, s.Sign, segCenter, 1.2, wallOuter + 1.8), wireCol, Enum.Material.CorrodedMetal, m, false)
				table.insert(barbedWireStrips, {
					Pos = sideCF(s.IsNS, s.Sign, segCenter, 1.2, wallOuter + 1.8).Position,
					IsNS = s.IsNS,
					HalfSpan = segLen * 0.5,
					Electrified = false,
				})
			end
			-- Heavy steel gate frame arch + amber security floodlight
			makePart("OutpostGateLintel", Vector3.new(gateHalf * 2 + 5, 2.8, 3.2), sideCF(s.IsNS, s.Sign, 0, 13.5, wallHalf), darkSteel, Enum.Material.Metal, m)
			local fl = makePart("OutpostFlood", Vector3.new(5.2, 0.7, 1.0), sideCF(s.IsNS, s.Sign, 0, 15.2, wallInner - 0.8), Color3.fromRGB(255, 232, 178), Enum.Material.Neon, m, false)
			local pl = Instance.new("PointLight")
			pl.Color = Color3.fromRGB(255, 232, 178)
			pl.Brightness = 1.8
			pl.Range = 42
			pl.Parent = fl
		end
		-- 1 Climbable Corner Watchtower (NE Corner!)
		buildWatchtower(m, cornerIn, -cornerIn, 2, 1)

	-- === LEVEL 3: MILITARY DEFENSE BASE ===
	elseif level == 3 then
		local concrete = Color3.fromRGB(108, 114, 106)
		local olive = Color3.fromRGB(72, 86, 62)
		local darkMetal = Color3.fromRGB(46, 50, 54)
		local accent = Color3.fromRGB(118, 212, 134)

		for _, s in ipairs(sides) do
			for _, sideMul in ipairs({ -1, 1 }) do
				local segCenter = sideMul * (gateHalf + (wallHalf - gateHalf) * 0.46)
				local segLen = math.max(20, (wallHalf - gateHalf) - 7)
				-- Thick sloped concrete bunker walls + olive camo trim
				makePart("BunkerConcreteWall", Vector3.new(segLen, 14.2, 2.0), sideCF(s.IsNS, s.Sign, segCenter, 7.1, wallInner - 0.4), concrete, Enum.Material.Concrete, m, false)
				makePart("CamoTrimBand", Vector3.new(segLen, 1.4, 2.3), sideCF(s.IsNS, s.Sign, segCenter, 12.8, wallInner - 0.4), olive, Enum.Material.Metal, m, false)
				-- Concrete buttresses
				makePart("BunkerButtress", Vector3.new(2.4, 13.5, 3.6), sideCF(s.IsNS, s.Sign, segCenter, 6.75, wallInner - 1.8), concrete, Enum.Material.Concrete, m)
				-- Upgraded Barbed-Wire + Concrete Jersey Barriers outside
				makePart("MilBarbedWire", Vector3.new(segLen, 2.4, 2.6), sideCF(s.IsNS, s.Sign, segCenter, 1.3, wallOuter + 2.0), Color3.fromRGB(132, 138, 144), Enum.Material.CorrodedMetal, m, false)
				table.insert(barbedWireStrips, {
					Pos = sideCF(s.IsNS, s.Sign, segCenter, 1.3, wallOuter + 2.0).Position,
					IsNS = s.IsNS,
					HalfSpan = segLen * 0.5,
					Electrified = false,
				})
			end
			-- Armored Blast Gate Superstructure + Military Sign
			local header = makePart("MilitaryBlastGate", Vector3.new(gateHalf * 2 + 7, 4.2, 4.4), sideCF(s.IsNS, s.Sign, 0, 15.2, wallHalf), darkMetal, Enum.Material.DiamondPlate, m)
			addSign(header, (s.Sign < 0) and Enum.NormalId.Back or Enum.NormalId.Front, "MILITARY BASE • GATE " .. string.upper(s.Name), accent, darkMetal)
			local fl = makePart("MilFlood", Vector3.new(7.4, 0.8, 1.0), sideCF(s.IsNS, s.Sign, 0, 17.6, wallInner - 0.8), Color3.fromRGB(232, 245, 255), Enum.Material.Neon, m, false)
			local pl = Instance.new("PointLight")
			pl.Color = Color3.fromRGB(232, 245, 255)
			pl.Brightness = 2.2
			pl.Range = 50
			pl.Parent = fl
		end
		-- 2 Opposing Climbable Guard Towers (NE & SW!)
		buildWatchtower(m, cornerIn, -cornerIn, 3, 1)
		buildWatchtower(m, -cornerIn, cornerIn, 3, 2)
		-- Military Supply Containers & Comms Mast in remaining corners (NW & SE)
		makePart("MilContainerNW", Vector3.new(16, 8.5, 7.5), CFrame.new(-cornerIn + 4, 4.25, -cornerIn + 2), olive, Enum.Material.Metal, m)
		makePart("MilContainerSE", Vector3.new(16, 8.5, 7.5), CFrame.new(cornerIn - 4, 4.25, cornerIn - 2), Color3.fromRGB(64, 72, 68), Enum.Material.Metal, m)
		makePart("CommsMast", Vector3.new(1.0, 26, 1.0), CFrame.new(-cornerIn + 2, 13, -cornerIn - 2), darkMetal, Enum.Material.Metal, m)
		makePart("CommsBeacon", Vector3.new(1.4, 1.4, 1.4), CFrame.new(-cornerIn + 2, 26.5, -cornerIn - 2), accent, Enum.Material.Neon, m, false)

	-- === LEVEL 4: ADVANCED SURVIVAL FACILITY ===
	elseif level == 4 then
		local steel = Color3.fromRGB(48, 56, 68)
		local trim = Color3.fromRGB(72, 84, 100)
		local cyan = Color3.fromRGB(72, 218, 255)

		for _, s in ipairs(sides) do
			for _, sideMul in ipairs({ -1, 1 }) do
				local segCenter = sideMul * (gateHalf + (wallHalf - gateHalf) * 0.46)
				local segLen = math.max(20, (wallHalf - gateHalf) - 7)
				-- Riveted steel industrial compound walls + glowing cyan security conduit + upper catwalk trim
				makePart("FacilitySteelWall", Vector3.new(segLen, 16.5, 2.2), sideCF(s.IsNS, s.Sign, segCenter, 8.25, wallInner - 0.5), steel, Enum.Material.DiamondPlate, m, false)
				makePart("FacilityConduit", Vector3.new(segLen, 0.55, 2.5), sideCF(s.IsNS, s.Sign, segCenter, 15.2, wallInner - 0.5), cyan, Enum.Material.Neon, m, false)
				makePart("FacilityCatwalk", Vector3.new(segLen, 0.9, 4.8), sideCF(s.IsNS, s.Sign, segCenter, 16.6, wallInner - 2.2), trim, Enum.Material.DiamondPlate, m)
				-- Heavy Barbed Wire
				makePart("FacRazorWire", Vector3.new(segLen, 2.5, 2.6), sideCF(s.IsNS, s.Sign, segCenter, 1.3, wallOuter + 2.0), Color3.fromRGB(122, 142, 164), Enum.Material.Metal, m, false)
				table.insert(barbedWireStrips, {
					Pos = sideCF(s.IsNS, s.Sign, segCenter, 1.3, wallOuter + 2.0).Position,
					IsNS = s.IsNS,
					HalfSpan = segLen * 0.5,
					Electrified = false,
				})
			end
			-- Electronic Security Archway Scanner
			local arch = makePart("FacilitySecurityArch", Vector3.new(gateHalf * 2 + 8, 4.6, 5.0), sideCF(s.IsNS, s.Sign, 0, 17.0, wallHalf), steel, Enum.Material.DiamondPlate, m)
			makePart("ArchSensorStrip", Vector3.new(gateHalf * 2 + 6, 0.55, 5.2), sideCF(s.IsNS, s.Sign, 0, 14.9, wallHalf), cyan, Enum.Material.Neon, m, false)
			addSign(arch, (s.Sign < 0) and Enum.NormalId.Back or Enum.NormalId.Front, "SURVIVAL FACILITY • SECTOR " .. string.upper(s.Name), cyan, Color3.fromRGB(20, 26, 36))
		end
		-- 4 Corner Defensive Towers (NE, NW, SE, SW)!
		buildWatchtower(m, cornerIn, -cornerIn, 4, 1)
		buildWatchtower(m, -cornerIn, -cornerIn, 4, 2)
		buildWatchtower(m, cornerIn, cornerIn, 4, 3)
		buildWatchtower(m, -cornerIn, cornerIn, 4, 4)
		-- Functional Medical Station, Ammo Station & Underground Black Market Hatch!
		buildLevel4Stations(m, 4)

	-- === LEVEL 5: APOCALYPSE FORTRESS ===
	else
		local obsidian = Color3.fromRGB(24, 26, 34)
		local gold = Color3.fromRGB(238, 186, 54)
		local crimson = wave20CrownActive and Color3.fromRGB(255, 206, 56) or Color3.fromRGB(255, 62, 88)
		local elecCyan = Color3.fromRGB(78, 232, 255)

		for _, s in ipairs(sides) do
			for _, sideMul in ipairs({ -1, 1 }) do
				local segCenter = sideMul * (gateHalf + (wallHalf - gateHalf) * 0.46)
				local segLen = math.max(20, (wallHalf - gateHalf) - 7)
				-- Massive sloped Obsidian-Gold Citadel Walls + Crimson/Gold Energy Grid!
				makePart("CitadelWall", Vector3.new(segLen, 19.5, 2.8), sideCF(s.IsNS, s.Sign, segCenter, 9.75, wallInner - 0.8), obsidian, Enum.Material.DiamondPlate, m, false)
				makePart("CitadelGoldBelt", Vector3.new(segLen, 1.3, 3.1), sideCF(s.IsNS, s.Sign, segCenter, 17.8, wallInner - 0.8), gold, Enum.Material.Metal, m, false)
				makePart("CitadelPlasmaLine", Vector3.new(segLen, 0.55, 3.2), sideCF(s.IsNS, s.Sign, segCenter, 19.4, wallInner - 0.8), crimson, Enum.Material.Neon, m, false)
				-- Electrified Razor-Wire Perimeter (higher DPS + arc sparks!)
				makePart("ElectrifiedWire", Vector3.new(segLen, 2.6, 2.8), sideCF(s.IsNS, s.Sign, segCenter, 1.4, wallOuter + 2.2), elecCyan, Enum.Material.Neon, m, false)
				table.insert(barbedWireStrips, {
					Pos = sideCF(s.IsNS, s.Sign, segCenter, 1.4, wallOuter + 2.2).Position,
					IsNS = s.IsNS,
					HalfSpan = segLen * 0.5,
					Electrified = true,
				})
			end
			-- Towering Citadel Gatehouse + Spinning Red Warning Sirens!
			local gatehouse = makePart("CitadelGatehouse", Vector3.new(gateHalf * 2 + 10, 6.0, 5.8), sideCF(s.IsNS, s.Sign, 0, 19.5, wallHalf), obsidian, Enum.Material.DiamondPlate, m)
			makePart("GatehouseGoldTrim", Vector3.new(gateHalf * 2 + 10.6, 0.8, 6.2), sideCF(s.IsNS, s.Sign, 0, 22.8, wallHalf), gold, Enum.Material.Metal, m, false)
			addSign(gatehouse, (s.Sign < 0) and Enum.NormalId.Back or Enum.NormalId.Front,
				wave20CrownActive and "SOVEREIGN CITADEL • CROWN" or "APOCALYPSE FORTRESS",
				crimson, obsidian)

			local siren = makePart("WarningSiren", Vector3.new(1.8, 2.0, 1.8), sideCF(s.IsNS, s.Sign, 0, 24.0, wallHalf), crimson, Enum.Material.Neon, m, false)
			local sl = Instance.new("PointLight")
			sl.Color = crimson
			sl.Brightness = 2.6
			sl.Range = 36
			sl.Parent = siren
			table.insert(sirenBeacons, { Part = siren, Light = sl, Phase = (s.Sign < 0) and 0 or math.pi })
		end
		-- 4 Towering Bastion Watchtowers w/ Live Rotating Searchlights & Radar Arrays!
		buildWatchtower(m, cornerIn, -cornerIn, 5, 1)
		buildWatchtower(m, -cornerIn, -cornerIn, 5, 2)
		buildWatchtower(m, cornerIn, cornerIn, 5, 3)
		buildWatchtower(m, -cornerIn, cornerIn, 5, 4)
		-- Functional Med Station, Ammo Station & Black Market Hatch!
		buildLevel4Stations(m, 5)
	end

	-- Staggered rising construction animation when upgrading live!
	if animateRise then
		local targetCFs: { { Part: BasePart, CF: CFrame } } = {}
		for _, desc in ipairs(m:GetDescendants()) do
			if desc:IsA("BasePart") then
				table.insert(targetCFs, { Part = desc, CF = desc.CFrame })
				desc.CFrame = desc.CFrame - Vector3.new(0, 11, 0)
			end
		end
		m.Parent = evolutionFolder
		local riseInfo = TweenInfo.new(0.95, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
		for _, entry in ipairs(targetCFs) do
			TweenService:Create(entry.Part, riseInfo, { CFrame = entry.CF }):Play()
		end
	else
		m.Parent = evolutionFolder
	end
end

local function refreshTerminalUI()
	local tier = GameConfig.BaseEvolution.Tiers[currentLevel]
	local nextTier = GameConfig.BaseEvolution.Tiers[currentLevel + 1]
	if terminalPrompt then
		if nextTier then
			terminalPrompt.ObjectText = string.format("Fortress Lv.%d: %s", currentLevel, tier.Name)
			terminalPrompt.ActionText = string.format("Evolve → %s ($%d | W%d+)", nextTier.ShortName, nextTier.Cost, nextTier.RequiredWave)
			terminalPrompt.Enabled = not isConstructing
		else
			terminalPrompt.ObjectText = "Fortress Lv.5: Apocalypse Fortress"
			terminalPrompt.ActionText = "MAXIMUM CITADEL REACHED"
			terminalPrompt.Enabled = true
		end
	end
	if terminalSignLabel then
		if nextTier then
			terminalSignLabel.Text = string.format("FORTRESS LV.%d\nNEXT: %s\n$%d", currentLevel, string.upper(nextTier.ShortName), nextTier.Cost)
			terminalSignLabel.TextColor3 = nextTier.AccentColor
		else
			terminalSignLabel.Text = "APOCALYPSE\nFORTRESS\nMAX LV.5"
			terminalSignLabel.TextColor3 = Color3.fromRGB(255, 78, 96)
		end
	end
end

local function buildCommandTerminal()
	local termModel = Instance.new("Model")
	termModel.Name = "FortressCommandTerminal"
	termModel.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	termModel.Parent = evolutionFolder

	local pos = Vector3.new(-15.5, 0, -14.5)
	makePart("TerminalPedestal", Vector3.new(4.2, 3.6, 3.2), CFrame.new(pos + Vector3.new(0, 1.8, 0)), Color3.fromRGB(36, 40, 48), Enum.Material.DiamondPlate, termModel)
	local screen = makePart("TerminalScreen", Vector3.new(3.8, 2.4, 0.35), CFrame.new(pos + Vector3.new(0, 4.4, 0)) * CFrame.Angles(math.rad(-14), math.rad(38), 0), Color3.fromRGB(18, 24, 32), Enum.Material.SmoothPlastic, termModel)
	makePart("TerminalGlow", Vector3.new(4.0, 0.28, 0.45), CFrame.new(pos + Vector3.new(0, 5.7, 0)) * CFrame.Angles(math.rad(-14), math.rad(38), 0), Color3.fromRGB(242, 186, 62), Enum.Material.Neon, termModel, false)

	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 36
	sg.Parent = screen
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(14, 18, 24)
	lbl.BorderSizePixel = 0
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextScaled = true
	lbl.Parent = sg
	terminalSignLabel = lbl

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "FortressUpgradePrompt"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = screen
	terminalPart = screen
	terminalPrompt = prompt

	prompt.Triggered:Connect(function(player)
		BaseEvolutionService.TryUpgradeBase(player)
	end)
	refreshTerminalUI()
end

local function broadcastEvolutionState(justCompleted: boolean)
	local tier = GameConfig.BaseEvolution.Tiers[currentLevel]
	Workspace:SetAttribute("BaseEvolutionLevel", currentLevel)
	Workspace:SetAttribute("BaseEvolutionName", tier and tier.Name or "Abandoned Safehouse")
	if evolutionRemote then
		evolutionRemote:FireAllClients({
			Level = currentLevel,
			Name = tier and tier.Name or "Abandoned Safehouse",
			ShortName = tier and tier.ShortName or "Safehouse",
			AccentColor = tier and tier.AccentColor or Color3.fromRGB(218, 168, 92),
			Summary = tier and tier.Summary or "",
			JustCompleted = justCompleted,
		})
	end
end

-- Execute the full 6-Step Animated Construction Sequence!
function BaseEvolutionService.TryUpgradeBase(player: Player?, ignoreRequirements: boolean?): (boolean, string)
	if isConstructing then
		return false, "Fortress construction already in progress!"
	end
	local nextLv = currentLevel + 1
	local nextTier = GameConfig.BaseEvolution.Tiers[nextLv]
	if not nextTier then
		return false, "Apocalypse Fortress is already MAX Level 5!"
	end

	if not ignoreRequirements then
		local curWave = callbacks and callbacks.GetCurrentWave() or 1
		if curWave < nextTier.RequiredWave then
			local msg = string.format("Reach Wave %d to unlock %s!", nextTier.RequiredWave, nextTier.Name)
			if callbacks then callbacks.NotifyFeed(msg, Color3.fromRGB(255, 168, 68)) end
			return false, msg
		end
		if player and callbacks then
			if callbacks.GetPlayerCoins(player) < nextTier.Cost then
				local msg = string.format("Need $%d Coins to evolve base to %s!", nextTier.Cost, nextTier.Name)
				callbacks.NotifyFeed(msg, Color3.fromRGB(255, 118, 92))
				return false, msg
			end
			callbacks.SpendPlayerCoins(player, nextTier.Cost)
		end
	end

	isConstructing = true
	refreshTerminalUI()

	-- Step 1: Construction warning alert & industrial horn
	if callbacks then
		callbacks.NotifyFeed(string.format("CONSTRUCTING BASE LV.%d: %s...", nextLv, string.upper(nextTier.Name)), Color3.fromRGB(255, 198, 56))
	end
	playSiteSound(Vector3.new(0, 8, 0), "rbxassetid://5656322299", 0.9, 0.52)

	-- Step 2: Existing architecture lowers cleanly with construction dust clouds
	if structureModel and structureModel.Parent then
		local dropInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		for _, desc in ipairs(structureModel:GetDescendants()) do
			if desc:IsA("BasePart") then
				TweenService:Create(desc, dropInfo, { CFrame = desc.CFrame - Vector3.new(0, 9, 0) }):Play()
			end
		end
	end
	local cOff = currentWallHalf - 12
	for _, cp in ipairs({ Vector3.new(cOff, 4, -cOff), Vector3.new(-cOff, 4, -cOff), Vector3.new(cOff, 4, cOff), Vector3.new(-cOff, 4, cOff) }) do
		spawnConstructionParticles(cp, Color3.fromRGB(205, 198, 184), Color3.fromRGB(132, 126, 118), 22)
	end

	task.wait(0.48)

	-- Step 3: Build & stagger-rise the brand-new Level architecture!
	currentLevel = nextLv
	buildArchitectureForLevel(currentLevel, currentWallHalf, true)

	-- Step 4: Welding sparks burst across corners & gatehouses!
	for _, cp in ipairs({ Vector3.new(0, 12, -currentWallHalf), Vector3.new(0, 12, currentWallHalf), Vector3.new(currentWallHalf, 12, 0), Vector3.new(-currentWallHalf, 12, 0) }) do
		spawnConstructionParticles(cp, Color3.fromRGB(255, 224, 92), nextTier.AccentColor, 26)
	end
	playSiteSound(Vector3.new(0, 8, 0), "rbxassetid://4604186785", 0.95, 0.78)

	task.wait(0.95)

	-- Step 5 & 6: Power-on boost + Base Core HP bonus + Team Announcement!
	if callbacks and nextTier.CoreHPBonus > 0 then
		callbacks.BoostCoreMaxHP(nextTier.CoreHPBonus)
	end
	isConstructing = false
	refreshTerminalUI()
	broadcastEvolutionState(true)
	if callbacks then
		callbacks.NotifyFeed(string.format("BASE EVOLUTION COMPLETE — LV.%d %s (+%d Core HP)!", currentLevel, string.upper(nextTier.Name), nextTier.CoreHPBonus), nextTier.AccentColor)
		if callbacks.OnFortressEvolved then
			callbacks.OnFortressEvolved(currentLevel)
		end
	end

	return true, string.format("Evolved to %s!", nextTier.Name)
end

-- Live animation loop for Lv.5 Searchlights, Warning Sirens, Radar Dishes & Functional Barbed-Wire Damage!
local function startFortressLoop()
	if animLoopStarted then
		return
	end
	animLoopStarted = true
	RunService.Heartbeat:Connect(function(dt)
		local t = os.clock()

		-- Rotate Level 5 volumetric searchlights
		for _, sl in ipairs(searchlightPivots) do
			if sl.Part.Parent then
				local sweep = math.sin(t * sl.Speed + sl.Phase) * math.rad(46)
				sl.Part.CFrame = sl.BaseCF * CFrame.Angles(0, sweep, 0)
			end
		end

		-- Spin rooftop radar arrays
		for _, rd in ipairs(radarDishes) do
			if rd.Part.Parent then
				rd.Part.CFrame = rd.BaseCF * CFrame.Angles(0, t * rd.Speed, 0)
			end
		end

		-- Pulse Level 5 warning sirens (dramatic flash during Boss/Stage 4 waves)
		for _, sb in ipairs(sirenBeacons) do
			if sb.Part.Parent then
				local pulse = 0.5 + 0.5 * math.sin(t * (isBossAlert and 8.5 or 2.4) + sb.Phase)
				sb.Light.Brightness = isBossAlert and (1.2 + pulse * 3.4) or (0.8 + pulse * 1.2)
			end
		end

		-- Functional Barbed Wire & Electrified Perimeter damage against zombies!
		if #barbedWireStrips > 0 and zombieServiceRef then
			wireDamageAccum += dt
			if wireDamageAccum >= 0.75 then
				wireDamageAccum = 0
				for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
					local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
					if zr and zr:IsA("BasePart") then
						local zp = zr.Position
						for _, strip in ipairs(barbedWireStrips) do
							local perp = strip.IsNS and math.abs(zp.Z - strip.Pos.Z) or math.abs(zp.X - strip.Pos.X)
							local along = strip.IsNS and math.abs(zp.X - strip.Pos.X) or math.abs(zp.Z - strip.Pos.Z)
							if perp <= 3.6 and along <= strip.HalfSpan then
								local dmg = strip.Electrified and 22 or 11
								zombieServiceRef.DamageZombie(zm, dmg, nil, false)
								break
							end
						end
					end
				end
			end
		end
	end)
end

function BaseEvolutionService.SyncToWallHalf(wallHalf: number)
	if math.abs(wallHalf - currentWallHalf) < 0.5 then
		return
	end
	currentWallHalf = wallHalf
	if not isConstructing then
		buildArchitectureForLevel(currentLevel, currentWallHalf, false)
	end
end

function BaseEvolutionService.SetBossAlert(active: boolean)
	isBossAlert = active
end

function BaseEvolutionService.ActivateWave20Crown()
	if wave20CrownActive then return end
	wave20CrownActive = true
	if currentLevel >= 5 and not isConstructing then
		buildArchitectureForLevel(currentLevel, currentWallHalf, false)
	end
end

function BaseEvolutionService.GetLevel(): number
	return currentLevel
end

function BaseEvolutionService.GetBlackMarketHatchPos(): Vector3
	return Vector3.new(0, 2.5, 29)
end

function BaseEvolutionService.Reset(startWallHalf: number?)
	currentLevel = 1
	currentWallHalf = startWallHalf or 78.0
	isConstructing = false
	isBossAlert = false
	wave20CrownActive = false
	table.clear(medStationCd)
	table.clear(ammoStationCd)
	buildArchitectureForLevel(1, currentWallHalf, false)
	refreshTerminalUI()
	broadcastEvolutionState(false)
end

function BaseEvolutionService.Init(remotesFolder: Folder, zombieService: any, cbs: EvolutionCallbacks, startWallHalf: number?)
	zombieServiceRef = zombieService
	callbacks = cbs
	evolutionRemote = remotesFolder:WaitForChild("BaseEvolutionUpdate") :: RemoteEvent
	evolutionFolder = ensureFolder()
	currentLevel = 1
	currentWallHalf = startWallHalf or 78.0
	isConstructing = false

	buildCommandTerminal()
	buildArchitectureForLevel(1, currentWallHalf, false)
	broadcastEvolutionState(false)
	startFortressLoop()
end

return BaseEvolutionService

