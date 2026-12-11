--!strict
-- ExplorationService.luau
-- Server-authoritative Wave-Locked Outer World Boundary & Wave 5 Unlock System:
--   * Before Wave 5 is cleared: Players are physically kept inside the base perimeter via
--     dedicated PhysicsService CollisionGroups (Players <-> ExplorationLockWall = true;
--     Zombies & Default bullets pass freely; outer town stays 100% visible over walls/gates!).
--   * Dynamically repositions boundaries flush with BaseExpansionService Stages 0..4 (WallHalf 78..130).
--   * Lightweight anti-exploit guard returns glitched/clipped players safely inside nearest gate.
--   * On Wave 5 completion: Unlocks ONCE for the rest of the session, removes barriers, opens outer gates,
--     shifts gate beacons to emerald-cyan, spawns localized POI stray zombies, and notifies all players.

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local ExplorationService = {}

type WallRef = {
	Side: string,
	IsNS: boolean,
	OutSign: number,
	Part: Part,
}

type GateStripRef = {
	Side: string,
	IsNS: boolean,
	OutSign: number,
	Part: Part,
	Label: TextLabel?,
}

local boundaryFolder: Folder
local walls: { WallRef } = {}
local gateStrips: { GateStripRef } = {}
local activeTweens: { Tween } = {}

local outerWorldRemote: RemoteEvent
local defenseServiceRef: any = nil
local zombieServiceRef: any = nil
local baseExpansionRef: any = nil

local initialized = false
local isUnlocked = false
local currentWallHalf = 78.0
local guardAccum = 0

local function setupCollisionGroups()
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Players")
	end)
	pcall(function()
		PhysicsService:RegisterCollisionGroup("ExplorationLockWall")
	end)
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Zombies")
	end)

	-- Players collide solidly with ExplorationLockWall; Zombies & Default (bullets/projectiles) pass freely!
	pcall(function()
		PhysicsService:CollisionGroupSetCollidable("Players", "ExplorationLockWall", true)
		PhysicsService:CollisionGroupSetCollidable("Zombies", "ExplorationLockWall", false)
		PhysicsService:CollisionGroupSetCollidable("Default", "ExplorationLockWall", false)
		PhysicsService:CollisionGroupSetCollidable("Players", "Players", true)
		PhysicsService:CollisionGroupSetCollidable("Players", "Zombies", true)
	end)
end

local function tagCharacterParts(character: Model)
	for _, desc in ipairs(character:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CollisionGroup = "Players"
		end
	end
	character.DescendantAdded:Connect(function(desc)
		if desc:IsA("BasePart") then
			desc.CollisionGroup = "Players"
		end
	end)
end

local function hookPlayer(player: Player)
	if player.Character then
		task.spawn(tagCharacterParts, player.Character)
	end
	player.CharacterAdded:Connect(function(char)
		task.defer(tagCharacterParts, char)
	end)
end

local function ensureBoundaryFolder(): Folder
	local existing = Workspace:FindFirstChild("ExplorationBoundaries")
	if existing and existing:IsA("Folder") then
		existing:ClearAllChildren()
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "ExplorationBoundaries"
	f.Parent = Workspace
	return f
end

local function cancelTweens()
	for _, tw in ipairs(activeTweens) do
		pcall(function()
			tw:Cancel()
		end)
	end
	table.clear(activeTweens)
end

local function computeWallTransform(isNS: boolean, outSign: number, wallHalf: number): (CFrame, Vector3)
	local h = (GameConfig.OuterWorld and GameConfig.OuterWorld.BoundaryHeight) or 96
	local thick = 4.0
	local span = (wallHalf + 6) * 2
	local dist = wallHalf + 0.8
	if isNS then
		return CFrame.new(0, h * 0.5 - 2, outSign * dist), Vector3.new(span, h, thick)
	else
		return CFrame.new(outSign * dist, h * 0.5 - 2, 0), Vector3.new(thick, h, span)
	end
end

local function computeGateStripTransform(isNS: boolean, outSign: number, wallHalf: number): (CFrame, Vector3)
	local gateHalf = (GameConfig.BaseExpansion and GameConfig.BaseExpansion.GateOpeningHalfWidth) or 12.0
	local width = gateHalf * 2 - 1.2
	local height = 10.5
	local dist = wallHalf + 1.6
	if isNS then
		local rot = (outSign < 0) and CFrame.Angles(0, 0, 0) or CFrame.Angles(0, math.rad(180), 0)
		return CFrame.new(0, height * 0.5 + 0.4, outSign * dist) * rot, Vector3.new(width, height, 0.35)
	else
		local rot = (outSign > 0) and CFrame.Angles(0, math.rad(-90), 0) or CFrame.Angles(0, math.rad(90), 0)
		return CFrame.new(outSign * dist, height * 0.5 + 0.4, 0) * rot, Vector3.new(width, height, 0.35)
	end
end

local function buildBoundaries(wallHalf: number)
	cancelTweens()
	table.clear(walls)
	table.clear(gateStrips)
	boundaryFolder:ClearAllChildren()
	currentWallHalf = wallHalf

	local sides = {
		{ Side = "North", IsNS = true, OutSign = -1 },
		{ Side = "South", IsNS = true, OutSign = 1 },
		{ Side = "East", IsNS = false, OutSign = 1 },
		{ Side = "West", IsNS = false, OutSign = -1 },
	}

	for _, s in ipairs(sides) do
		local cf, sz = computeWallTransform(s.IsNS, s.OutSign, wallHalf)
		local wall = Instance.new("Part")
		wall.Name = "LockWall_" .. s.Side
		wall.Size = sz
		wall.CFrame = cf
		wall.Transparency = 1
		wall.Anchored = true
		wall.CanCollide = not isUnlocked
		wall.CanQuery = false -- Bullets & raycasts pass straight through!
		wall.CastShadow = false
		wall.CollisionGroup = "ExplorationLockWall"
		wall.Parent = boundaryFolder
		table.insert(walls, { Side = s.Side, IsNS = s.IsNS, OutSign = s.OutSign, Part = wall })

		-- Subtle translucent quarantine forcefield banner across the 4 gate openings (outer world remains visible!)
		local gcf, gsz = computeGateStripTransform(s.IsNS, s.OutSign, wallHalf)
		local strip = Instance.new("Part")
		strip.Name = "QuarantineCurtain_" .. s.Side
		strip.Size = gsz
		strip.CFrame = gcf
		strip.Color = Color3.fromRGB(235, 82, 58)
		strip.Material = Enum.Material.ForceField
		strip.Transparency = isUnlocked and 1 or 0.78
		strip.Anchored = true
		strip.CanCollide = false
		strip.CanQuery = false
		strip.CastShadow = false
		strip.Parent = boundaryFolder

		local lbl: TextLabel? = nil
		if not isUnlocked then
			local sg = Instance.new("SurfaceGui")
			sg.Name = "LockSign"
			sg.Face = Enum.NormalId.Back
			sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			sg.PixelsPerStud = 34
			sg.Parent = strip

			local tl = Instance.new("TextLabel")
			tl.Size = UDim2.new(1, 0, 0.34, 0)
			tl.Position = UDim2.new(0, 0, 0.33, 0)
			tl.BackgroundTransparency = 1
			tl.Font = Enum.Font.GothamBlack
			tl.Text = "OUTER ZONE LOCKED • CLEAR WAVE 5 TO EXPLORE"
			tl.TextColor3 = Color3.fromRGB(255, 206, 152)
			tl.TextStrokeTransparency = 0.25
			tl.TextScaled = true
			tl.Parent = sg
			lbl = tl
		end

		table.insert(gateStrips, { Side = s.Side, IsNS = s.IsNS, OutSign = s.OutSign, Part = strip, Label = lbl })
	end
end

local function setGateBeaconsColor(color: Color3)
	local pw = Workspace:FindFirstChild("PerimeterWalls")
	if not pw then
		return
	end
	for _, child in ipairs(pw:GetChildren()) do
		if child:IsA("BasePart") and string.find(child.Name, "BreachBeacon_") then
			child.Color = color
			local pl = child:FindFirstChildOfClass("PointLight")
			if pl then
				pl.Color = color
			end
		end
	end
end

local function playUnlockSound()
	local cfg = GameConfig.OuterWorld and GameConfig.OuterWorld.Sounds and GameConfig.OuterWorld.Sounds.UnlockFanfare
	if not cfg then
		return
	end
	local anchor = Workspace:FindFirstChild("PowerCore") and Workspace.PowerCore:FindFirstChild("CorePart")
	local parent: Instance = anchor or Workspace
	local s = Instance.new("Sound")
	s.Name = "OuterWorldUnlockSFX"
	s.SoundId = cfg.SoundId
	s.Volume = cfg.Volume or 0.95
	s.PlaybackSpeed = cfg.PlaybackSpeed or 0.72
	s.Parent = parent
	s:Play()
	task.delay(3.5, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

-- Sync invisible boundaries seamlessly whenever BaseExpansionService grows WallHalf (78 -> 91 -> 104 -> 117 -> 130)
function ExplorationService.SyncBoundaryToLayout(layout: any, duration: number)
	if not initialized or not layout then
		return
	end
	local wallHalf = layout.WallHalf or 78.0
	currentWallHalf = wallHalf
	if isUnlocked then
		return
	end

	cancelTweens()
	local twInfo = (duration and duration > 0) and TweenInfo.new(duration, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out) or nil

	for _, w in ipairs(walls) do
		if w.Part.Parent then
			local cf, sz = computeWallTransform(w.IsNS, w.OutSign, wallHalf)
			if twInfo then
				local tw = TweenService:Create(w.Part, twInfo, { CFrame = cf, Size = sz })
				table.insert(activeTweens, tw)
				tw:Play()
			else
				w.Part.Size = sz
				w.Part.CFrame = cf
			end
		end
	end

	for _, gs in ipairs(gateStrips) do
		if gs.Part.Parent then
			local cf, sz = computeGateStripTransform(gs.IsNS, gs.OutSign, wallHalf)
			if twInfo then
				local tw = TweenService:Create(gs.Part, twInfo, { CFrame = cf, Size = sz })
				table.insert(activeTweens, tw)
				tw:Play()
			else
				gs.Part.Size = sz
				gs.Part.CFrame = cf
			end
		end
	end
end

-- Anti-exploit fallback: ONLY triggers if a player somehow clips beyond WallHalf + margin while locked
local function enforceServerContainment()
	if isUnlocked then
		return
	end
	local margin = (GameConfig.OuterWorld and GameConfig.OuterWorld.AntiBypassMargin) or 4.5
	local limit = currentWallHalf + margin
	local safeIn = math.max(24, currentWallHalf - 8)

	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and hum and hum.Health > 0 then
			local p = root.Position
			if math.abs(p.X) > limit or math.abs(p.Z) > limit or p.Y > 68 then
				local clampedX = math.clamp(p.X, -safeIn, safeIn)
				local clampedZ = math.clamp(p.Z, -safeIn, safeIn)
				root.AssemblyLinearVelocity = Vector3.zero
				char:PivotTo(CFrame.new(clampedX, 4.5, clampedZ))
			end
		end
	end
end

function ExplorationService.IsUnlocked(): boolean
	return isUnlocked
end

function ExplorationService.PushStateToPlayer(player: Player)
	if outerWorldRemote then
		local notif = GameConfig.OuterWorld.UnlockNotification
		outerWorldRemote:FireClient(player, {
			Unlocked = isUnlocked,
			ShowBanner = false,
			Title = notif.Title,
			Message = notif.Message,
		})
	end
end

-- Triggered strictly ONCE when all zombies in Wave 5 are eliminated
function ExplorationService.UnlockOuterWorld(): boolean
	if isUnlocked then
		return false
	end
	isUnlocked = true
	Workspace:SetAttribute("OuterWorldUnlocked", true)

	cancelTweens()
	-- Remove physical player lock walls immediately & dissolve quarantine curtains smoothly
	for _, w in ipairs(walls) do
		if w.Part.Parent then
			w.Part.CanCollide = false
			w.Part:Destroy()
		end
	end
	table.clear(walls)

	local dissolveInfo = TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for _, gs in ipairs(gateStrips) do
		if gs.Part.Parent then
			local sg = gs.Part:FindFirstChild("LockSign")
			if sg then
				sg:Destroy()
			end
			gs.Part.Color = Color3.fromRGB(64, 245, 165)
			TweenService:Create(gs.Part, dissolveInfo, {
				Transparency = 1,
				CFrame = gs.Part.CFrame * CFrame.new(0, 8, 0),
			}):Play()
			task.delay(0.95, function()
				if gs.Part.Parent then
					gs.Part:Destroy()
				end
			end)
		end
	end
	table.clear(gateStrips)

	-- Shift outer gate beacons from red warning to welcoming emerald-cyan
	setGateBeaconsColor(Color3.fromRGB(58, 240, 178))
	playUnlockSound()

	-- Open outer wooden entrance barriers so players can walk straight onto all 4 highways
	if defenseServiceRef and typeof(defenseServiceRef.OpenEntrancesForExploration) == "function" then
		defenseServiceRef.OpenEntrancesForExploration()
	end

	-- Spawn localized ambient stray zombies guarding outer-world POIs (never march on Power Core!)
	if zombieServiceRef and typeof(zombieServiceRef.SpawnAmbientZombie) == "function" and GameConfig.OuterWorld.AmbientStrays then
		for _, stray in ipairs(GameConfig.OuterWorld.AmbientStrays) do
			zombieServiceRef.SpawnAmbientZombie(stray.Type, stray.Pos, stray.Radius)
		end
	end

	-- Broadcast "THE AREA IS SECURE!" notification to every player
	if outerWorldRemote then
		local notif = GameConfig.OuterWorld.UnlockNotification
		outerWorldRemote:FireAllClients({
			Unlocked = true,
			ShowBanner = true,
			Title = notif.Title,
			Message = notif.Message,
		})
	end

	return true
end

function ExplorationService.Reset()
	isUnlocked = false
	Workspace:SetAttribute("OuterWorldUnlocked", false)
	local wallHalf = 78.0
	if baseExpansionRef and typeof(baseExpansionRef.GetCurrentLayout) == "function" then
		local layout = baseExpansionRef.GetCurrentLayout()
		if layout and layout.WallHalf then
			wallHalf = layout.WallHalf
		end
	end
	setGateBeaconsColor(Color3.fromRGB(255, 65, 55))
	buildBoundaries(wallHalf)
	if outerWorldRemote then
		outerWorldRemote:FireAllClients({
			Unlocked = false,
			ShowBanner = false,
		})
	end
end

function ExplorationService.Init(remotesFolder: Folder, baseExpansionService: any, defenseService: any, zombieService: any)
	baseExpansionRef = baseExpansionService
	defenseServiceRef = defenseService
	zombieServiceRef = zombieService
	outerWorldRemote = remotesFolder:WaitForChild("OuterWorldStateUpdate") :: RemoteEvent

	setupCollisionGroups()
	boundaryFolder = ensureBoundaryFolder()
	isUnlocked = false
	Workspace:SetAttribute("OuterWorldUnlocked", false)

	local startWallHalf = 78.0
	if baseExpansionRef and typeof(baseExpansionRef.GetCurrentLayout) == "function" then
		local layout = baseExpansionRef.GetCurrentLayout()
		if layout and layout.WallHalf then
			startWallHalf = layout.WallHalf
		end
	end
	buildBoundaries(startWallHalf)

	Players.PlayerAdded:Connect(hookPlayer)
	for _, p in ipairs(Players:GetPlayers()) do
		hookPlayer(p)
	end

	if not initialized then
		initialized = true
		RunService.Heartbeat:Connect(function(dt)
			if isUnlocked then
				return
			end
			guardAccum += dt
			if guardAccum >= 0.5 then
				guardAccum = 0
				enforceServerContainment()
			end
		end)
	end
end

return ExplorationService

