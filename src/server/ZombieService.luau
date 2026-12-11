--!strict
-- ZombieService.luau
-- Spawns realistic, visually varied Roblox zombies with native-Roblox 3D costumes/skins
-- (Hazmat, SWAT, Construction Worker, Lab Scientist, Military Soldier, Street Hoodie,
-- Track Runner, Riot Juggernaut, Toxic Mutagen Brute, Necro-Titan Boss),
-- biomechanical multi-gait procedural animations (Dragging Limp, Hunched Reacher,
-- Unstable Stagger, Predatory Runner Sprint, Heavy Juggernaut Stomp, Attack, HitReact, Dead),
-- throttled PathfindingService + LOS AI, and server-validated 0.50% MaxHealth player damage.

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local ZombieService = {}

export type ZombieCallbacks = {
	OnZombieKilled: (zombieType: string, killer: Player?, coinReward: number, deathPosition: Vector3, excludeFromQuota: boolean?, blackCoinReward: number?) -> (),
	OnCoreDamaged: (amount: number, attackerName: string) -> (),
	OnPlayerDamaged: (player: Player, amount: number) -> (),
	ApplyPlayerDamage: ((player: Player, amount: number) -> ())?,
}

type JointSet = {
	RootJoint: Motor6D,
	Neck: Motor6D,
	LeftShoulder: Motor6D,
	RightShoulder: Motor6D,
	LeftElbow: Motor6D,
	RightElbow: Motor6D,
	LeftHip: Motor6D,
	RightHip: Motor6D,
	LeftKnee: Motor6D,
	RightKnee: Motor6D,
}

type RestC0Set = {
	RootJoint: CFrame,
	Neck: CFrame,
	LeftShoulder: CFrame,
	RightShoulder: CFrame,
	LeftElbow: CFrame,
	RightElbow: CFrame,
	LeftHip: CFrame,
	RightHip: CFrame,
	LeftKnee: CFrame,
	RightKnee: CFrame,
}

type ActiveZombie = {
	Model: Model,
	Humanoid: Humanoid,
	RootPart: BasePart,
	Torso: BasePart,
	Head: BasePart,
	ZombieType: string,
	CostumeId: string,
	Config: any,
	Wave: number,
	Scale: number,
	SkinColor: Color3,
	ShirtColor: Color3,

	-- Wave-scaled server-authoritative combat & pursuit stats
	WalkSpeed: number,
	ChaseSpeed: number,
	StructureDamage: number,
	AttackCooldown: number,
	DamageResistance: number,
	StaggerResist: number,
	AttackDurationScale: number,
	DetectRange: number,
	LoseRange: number,
	CoinReward: number,
	BlackCoinReward: number,

	-- AI & Pathfinding state
	AIState: string, -- "Idle" | "Walk" | "Chase" | "Attack" | "Dead"
	IsBoss: boolean,
	IsBossMinion: boolean,
	IsAmbientStray: boolean,
	HomePos: Vector3,
	PatrolRadius: number,
	GateWaypoint: Vector3,
	SpawnSide: string,
	HasEnteredCourtyard: boolean,
	ChasingPlayer: Player?,
	Waypoints: { PathWaypoint },
	WaypointIndex: number,
	LastPathComputeAt: number,
	PathComputing: boolean,
	LastPos: Vector3,
	StuckTimer: number,

	-- Special Infected & Multi-Phase Boss Ability State
	NextAbilityAt: number,
	ShieldPhaseUntil: number,
	ChargeUntil: number,
	ChargeDir: Vector3,
	Phase2Triggered: boolean,
	Rally65Done: boolean,
	Rally30Done: boolean,
	AbilityWarning: string,
	AbilityWarningUntil: number,
	ShieldPart: BasePart?,
	EnrageParts: { BasePart }?,

	-- Server-authoritative single-hit-per-attack combat state
	AttackInProgress: boolean,
	AttackHitApplied: boolean,
	AttackStartedAt: number,
	AttackDuration: number,
	AttackStrikeTime: number,
	AttackStyle: number, -- 1 = Lunge Attack, 2 = Clawing Slash, 3 = Biting Chomp
	AttackSide: number, -- -1 (left) or +1 (right)
	AttackTargetType: string, -- "Player" | "Core" | "Entrance" | "Barricade"
	AttackTargetPlayer: Player?,
	AttackTargetSide: string?,
	AttackTargetPos: Vector3?,
	NextAttackAllowedAt: number,

	-- Hit reaction & procedural variation
	HitReactUntil: number,
	HitReactDir: number,
	LimpSide: number, -- -1 (left limp) or +1 (right limp)
	WalkStyle: number, -- 1 = Dragging Limp, 2 = Hunched Reacher, 3 = Unstable Stagger
	AnimSpeedJitter: number,
	HeadTiltBias: number,
	InstabilityOffset: number,
	MoveBlend: number,
	ChaseBlend: number,
	NextTwitchAt: number,
	TwitchEndAt: number,
	TwitchDir: number,
	WalkPhase: number,
	IdlePhase: number,
	NextGroanAt: number,
	GroanSound: Sound?,
	MouthPart: Part?,
	MouthBaseSize: Vector3?,

	Motors: JointSet,
	RestC0: RestC0Set,
	HealthBarFill: Frame,
	Dead: boolean,
}

local BASE_ATTACK_DURATION = 0.64
local ATTACK_STRIKE_RATIO = 0.44
local HIT_REACT_DURATION = 0.24
local MAX_CONCURRENT_PATHS = 4
local GROAN_IDLE_MIN_GAP = 5.5
local GROAN_IDLE_MAX_GAP = 13
local GROAN_CHASE_MIN_GAP = 2.5
local GROAN_CHASE_MAX_GAP = 5.5

local zombiesFolder: Folder
local abilitiesFolder: Folder
local activeZombies: { [Model]: ActiveZombie } = {}
local callbacks: ZombieCallbacks? = nil
local bossStateRemote: RemoteEvent? = nil
local bossBroadcastAccum = 0
local lastBossWasActive = false
local aiAccumulator = 0
local corePosition = Vector3.new(0, 3, 0)
local coreAttackRadius = 6.2
local activePathJobs = 0

-- Route ALL zombie/boss player hits through server-authoritative Shield -> DR -> Armor -> HP pipeline
-- so a lethal hit never kills a low-HP survivor before Guardian Shield or Armor absorbs it!
local function dealDamageToPlayer(player: Player, hum: Humanoid, amount: number)
	if amount <= 0 or hum.Health <= 0 then
		return
	end
	if callbacks and callbacks.ApplyPlayerDamage then
		callbacks.ApplyPlayerDamage(player, amount)
	else
		hum:TakeDamage(amount)
		if callbacks then
			callbacks.OnPlayerDamaged(player, amount)
		end
	end
end

local function isBossType(zombieType: string): boolean
	local cfg = GameConfig.Zombies[zombieType]
	if cfg and cfg.IsBoss == true then
		return true
	end
	return zombieType == "Boss" or string.sub(zombieType, 1, 5) == "Boss_"
end

function ZombieService.IsBossType(zombieType: string): boolean
	return isBossType(zombieType)
end

function ZombieService.SetBossRemote(remote: RemoteEvent)
	bossStateRemote = remote
end

local function pickRandom<T>(list: { T }): T
	return list[math.random(1, #list)]
end

local function setupCollisionGroups()
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Zombies")
	end)
	pcall(function()
		PhysicsService:CollisionGroupSetCollidable("Zombies", "Zombies", false)
	end)
end

local function ensureZombiesFolder(): Folder
	local existing = Workspace:FindFirstChild("Zombies")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "Zombies"
	folder.Parent = Workspace
	return folder
end

local function ensureAbilitiesFolder(): Folder
	local existing = Workspace:FindFirstChild("ZombieAbilities")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "ZombieAbilities"
	folder.Parent = Workspace
	return folder
end

local function makePart(name: string, size: Vector3, color: Color3, material: Enum.Material, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.CollisionGroup = "Zombies"
	p.Anchored = false
	p.Massless = true
	p.Parent = parent
	return p
end

local function makeCylinder(name: string, size: Vector3, color: Color3, material: Enum.Material, parent: Instance): Part
	local p = makePart(name, size, color, material, parent)
	p.Shape = Enum.PartType.Cylinder
	return p
end

-- Attach cosmetic zombie details via explicit Weld (C0 = offset) so they ALWAYS stay locked
-- at the exact local offset on Part0 even when Motor6D repositions limbs far from world origin.
local function weldDetail(part0: BasePart, part1: BasePart, offset: CFrame)
	part1.CanQuery = false
	part1.CFrame = part0.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Name = part1.Name .. "_Weld"
	weld.Part0 = part0
	weld.Part1 = part1
	weld.C0 = offset
	weld.C1 = CFrame.identity
	weld.Parent = part1
end

local function makeMotor(name: string, part0: BasePart, part1: BasePart, c0: CFrame, c1: CFrame): Motor6D
	local m = Instance.new("Motor6D")
	m.Name = name
	m.Part0 = part0
	m.Part1 = part1
	m.C0 = c0
	m.C1 = c1
	m.Parent = part0
	return m
end

-- Clean Roblox-native floating zombie health bar with distinct threat tags (Strong / Heavy / Special / ELITE / Boss)
local function createHealthBar(head: BasePart, displayName: string, zombieType: string, scale: number): Frame
	local isBoss = isBossType(zombieType)
	local isElite = (zombieType == "Elite")
	local isSpecial = (zombieType == "Explosive" or zombieType == "Toxic" or zombieType == "Mutant")
	local hasTag = isBoss or isElite or isSpecial or zombieType == "Brute" or zombieType == "Strong"

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "HealthBar"
	billboard.Adornee = head
	billboard.Size = isBoss and UDim2.fromOffset(152, 34) or ((isElite or isSpecial) and UDim2.fromOffset(116, 28) or (hasTag and UDim2.fromOffset(88, 24) or UDim2.fromOffset(66, 18)))
	billboard.StudsOffset = Vector3.new(0, 1.44 * scale, 0)
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = isBoss and 190 or ((isElite or isSpecial) and 130 or 90)
	billboard.Parent = head

	local container = Instance.new("Frame")
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundTransparency = 1
	container.Parent = billboard

	local cfg = GameConfig.Zombies[zombieType]
	local accent = (cfg and cfg.AccentColor) or Color3.fromRGB(230, 175, 255)

	if hasTag then
		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(1, 0, 0, 13)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBold
		if isBoss then
			title.Text = "BOSS • " .. string.upper(displayName)
			title.TextColor3 = accent
		elseif isElite then
			title.Text = "ELITE • " .. displayName
			title.TextColor3 = Color3.fromRGB(255, 118, 138)
		elseif zombieType == "Explosive" then
			title.Text = "VOLATILE BLOATER"
			title.TextColor3 = Color3.fromRGB(255, 132, 48)
		elseif zombieType == "Toxic" then
			title.Text = "CORROSIVE SPITTER"
			title.TextColor3 = Color3.fromRGB(122, 255, 86)
		elseif zombieType == "Mutant" then
			title.Text = "BONE CHARGER"
			title.TextColor3 = Color3.fromRGB(255, 198, 72)
		elseif zombieType == "Brute" then
			title.Text = "HEAVY BRUTE"
			title.TextColor3 = Color3.fromRGB(255, 186, 98)
		else
			title.Text = "ARMORED"
			title.TextColor3 = Color3.fromRGB(242, 212, 118)
		end
		title.TextStrokeTransparency = 0.35
		title.TextSize = isBoss and 11 or 10
		title.Parent = container
	end

	local bg = Instance.new("Frame")
	bg.Size = isBoss and UDim2.new(1, 0, 0, 10) or ((isElite or isSpecial) and UDim2.new(1, 0, 0, 8) or UDim2.new(1, 0, 0, 7))
	bg.Position = hasTag and UDim2.new(0, 0, 0, 15) or UDim2.new(0, 0, 0.5, -3)
	bg.BackgroundColor3 = Color3.fromRGB(25, 27, 29)
	bg.BorderSizePixel = 0
	bg.Parent = container

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 3)
	corner.Parent = bg

	local stroke = Instance.new("UIStroke")
	stroke.Color = isBoss and accent
		or (isElite and Color3.fromRGB(235, 68, 96)
		or (zombieType == "Explosive" and Color3.fromRGB(255, 118, 36)
		or (zombieType == "Toxic" and Color3.fromRGB(115, 255, 72)
		or (zombieType == "Mutant" and Color3.fromRGB(255, 188, 52) or Color3.fromRGB(64, 68, 74)))))
	stroke.Thickness = 1
	stroke.Parent = bg

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = isBoss and accent
		or (isElite and Color3.fromRGB(235, 64, 92) or Color3.fromRGB(58, 196, 108))
	fill.BorderSizePixel = 0
	fill.Parent = bg

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 3)
	fillCorner.Parent = fill

	return fill
end

-- Sculpt recognizable zombie facial details, wounds, and varied headgear onto the rounded Head mesh
-- Returns MouthCavity Part so Biting attacks can animate jaw opening & chomping cleanly
local function buildZombieHeadFeatures(model: Model, head: BasePart, zombieType: string, skinColor: Color3, eyeColor: Color3, s: number, skipHeadgear: boolean?): Part
	-- 1. Smooth rounded Roblox character head shape (eliminates blocky square head)
	local headMesh = Instance.new("SpecialMesh")
	headMesh.MeshType = Enum.MeshType.Head
	headMesh.Scale = Vector3.new(1.06, 1.06, 1.06)
	headMesh.Parent = head

	-- 2. Official classic Roblox Zombie Face decal on front face
	local faceDecal = Instance.new("Decal")
	faceDecal.Name = "face"
	faceDecal.Face = Enum.NormalId.Front
	faceDecal.Texture = GameConfig.ZombieFaceTexture or "rbxassetid://7074882"
	faceDecal.Parent = head

	-- 3. Sculpted 3D sunken eye sockets, furrowed scowl brows, glowing irises, and jagged zombie mouth
	local socketColor = Color3.fromRGB(32, 28, 30)
	local browColor = Color3.new(
		math.clamp(skinColor.R * 0.72, 0, 1),
		math.clamp(skinColor.G * 0.72, 0, 1),
		math.clamp(skinColor.B * 0.72, 0, 1)
	)

	-- Sunken dark eye sockets
	local lSocket = makePart("LeftEyeSocket", Vector3.new(0.28 * s, 0.22 * s, 0.08 * s), socketColor, Enum.Material.SmoothPlastic, model)
	local rSocket = makePart("RightEyeSocket", Vector3.new(0.28 * s, 0.22 * s, 0.08 * s), socketColor, Enum.Material.SmoothPlastic, model)
	weldDetail(head, lSocket, CFrame.new(-0.24 * s, 0.14 * s, -0.58 * s) * CFrame.Angles(0, math.rad(14), math.rad(-5)))
	weldDetail(head, rSocket, CFrame.new(0.24 * s, 0.14 * s, -0.58 * s) * CFrame.Angles(0, math.rad(-14), math.rad(5)))

	-- Glowing sunken necrotic eyes
	local lEye = makePart("LeftEye", Vector3.new(0.14 * s, 0.11 * s, 0.07 * s), eyeColor, Enum.Material.Neon, model)
	local rEye = makePart("RightEye", Vector3.new(0.14 * s, 0.11 * s, 0.07 * s), eyeColor, Enum.Material.Neon, model)
	weldDetail(head, lEye, CFrame.new(-0.24 * s, 0.14 * s, -0.61 * s) * CFrame.Angles(0, math.rad(14), 0))
	weldDetail(head, rEye, CFrame.new(0.24 * s, 0.14 * s, -0.61 * s) * CFrame.Angles(0, math.rad(-14), 0))

	-- Furrowed scowling brow ridge
	local lBrow = makePart("LeftBrow", Vector3.new(0.32 * s, 0.10 * s, 0.12 * s), browColor, Enum.Material.SmoothPlastic, model)
	local rBrow = makePart("RightBrow", Vector3.new(0.32 * s, 0.10 * s, 0.12 * s), browColor, Enum.Material.SmoothPlastic, model)
	weldDetail(head, lBrow, CFrame.new(-0.24 * s, 0.28 * s, -0.58 * s) * CFrame.Angles(math.rad(8), math.rad(12), math.rad(-14)))
	weldDetail(head, rBrow, CFrame.new(0.24 * s, 0.28 * s, -0.58 * s) * CFrame.Angles(math.rad(8), math.rad(-12), math.rad(14)))

	-- Snarling gaping mouth + uneven bone-white teeth
	local mouthCavity = makePart("MouthCavity", Vector3.new(0.52 * s, 0.24 * s, 0.09 * s), Color3.fromRGB(36, 18, 22), Enum.Material.SmoothPlastic, model)
	weldDetail(head, mouthCavity, CFrame.new(0, -0.22 * s, -0.57 * s) * CFrame.Angles(0, 0, math.rad(math.random(-6, 6))))

	local toothColor = Color3.fromRGB(218, 212, 188)
	local toothOffsets = { -0.17, -0.05, 0.08, 0.18 }
	for tIdx, tx in ipairs(toothOffsets) do
		local toothH = (tIdx % 2 == 0) and (0.09 * s) or (0.12 * s)
		local toothY = (tIdx % 2 == 0) and (-0.28 * s) or (-0.15 * s)
		local tooth = makePart("Tooth_" .. tostring(tIdx), Vector3.new(0.08 * s, toothH, 0.07 * s), toothColor, Enum.Material.SmoothPlastic, model)
		weldDetail(head, tooth, CFrame.new(tx * s, toothY, -0.61 * s))
	end

	-- 4. Randomized facial wound / scar detail so zombies look distinct & battle-damaged
	local scarStyle = math.random(1, 4)
	if scarStyle == 1 then
		-- Cheek gash
		local gash = makePart("CheekWound", Vector3.new(0.24 * s, 0.08 * s, 0.06 * s), Color3.fromRGB(98, 28, 30), Enum.Material.SmoothPlastic, model)
		weldDetail(head, gash, CFrame.new(0.36 * s, -0.05 * s, -0.52 * s) * CFrame.Angles(0, math.rad(-26), math.rad(-18)))
	elseif scarStyle == 2 then
		-- Forehead dark scar
		local scar = makePart("ForeheadScar", Vector3.new(0.08 * s, 0.28 * s, 0.06 * s), Color3.fromRGB(84, 30, 32), Enum.Material.SmoothPlastic, model)
		weldDetail(head, scar, CFrame.new(-0.14 * s, 0.38 * s, -0.56 * s) * CFrame.Angles(0, math.rad(8), math.rad(16)))
	elseif scarStyle == 3 then
		-- Necrotic bruise blotch on cheek
		local bruise = makePart("Bruise", Vector3.new(0.26 * s, 0.22 * s, 0.05 * s), Color3.fromRGB(64, 58, 72), Enum.Material.SmoothPlastic, model)
		weldDetail(head, bruise, CFrame.new(-0.34 * s, -0.06 * s, -0.52 * s) * CFrame.Angles(0, math.rad(28), 0))
	end

	-- 5. Randomized headgear / hair accessories (skipped when costume provides dedicated helmet/hood)
	if not skipHeadgear then
		if zombieType == "Boss" then
			-- Necro-Titan bone-plated crown & glowing horns
			local crown = makePart("BossCrown", Vector3.new(1.36 * s, 0.26 * s, 1.36 * s), Color3.fromRGB(44, 32, 58), Enum.Material.Metal, model)
			weldDetail(head, crown, CFrame.new(0, 0.48 * s, 0))
			local lHorn = makePart("LeftHorn", Vector3.new(0.24 * s, 0.72 * s, 0.24 * s), eyeColor, Enum.Material.Neon, model)
			local rHorn = makePart("RightHorn", Vector3.new(0.24 * s, 0.72 * s, 0.24 * s), eyeColor, Enum.Material.Neon, model)
			weldDetail(head, lHorn, CFrame.new(-0.56 * s, 0.76 * s, -0.10 * s) * CFrame.Angles(math.rad(-14), 0, math.rad(24)))
			weldDetail(head, rHorn, CFrame.new(0.56 * s, 0.76 * s, -0.10 * s) * CFrame.Angles(math.rad(-14), 0, math.rad(-24)))
		elseif zombieType == "Brute" then
			-- Heavy cracked riot/worker helmet
			local helmet = makePart("BruteHelmet", Vector3.new(1.38 * s, 0.56 * s, 1.40 * s), Color3.fromRGB(58, 62, 68), Enum.Material.Metal, model)
			local hMesh = Instance.new("SpecialMesh")
			hMesh.MeshType = Enum.MeshType.Sphere
			hMesh.Scale = Vector3.new(1.02, 1.05, 1.02)
			hMesh.Parent = helmet
			weldDetail(head, helmet, CFrame.new(0, 0.36 * s, 0.04 * s))

			local visorRim = makePart("HelmetRim", Vector3.new(1.32 * s, 0.14 * s, 0.42 * s), Color3.fromRGB(44, 48, 54), Enum.Material.Metal, model)
			weldDetail(head, visorRim, CFrame.new(0, 0.32 * s, -0.58 * s) * CFrame.Angles(math.rad(10), 0, 0))
		else
			local hatRoll = math.random(1, 4)
			if hatRoll == 1 then
				-- Messy dark tattered hair cap
				local hairColor = pickRandom({ Color3.fromRGB(36, 32, 28), Color3.fromRGB(54, 42, 34), Color3.fromRGB(28, 30, 34) })
				local hairTop = makePart("HairTop", Vector3.new(1.28 * s, 0.34 * s, 1.30 * s), hairColor, Enum.Material.Slate, model)
				weldDetail(head, hairTop, CFrame.new(0, 0.52 * s, 0.04 * s) * CFrame.Angles(math.rad(-4), 0, math.rad(math.random(-6, 6))))
				local hairBack = makePart("HairBack", Vector3.new(1.24 * s, 0.62 * s, 0.34 * s), hairColor, Enum.Material.Slate, model)
				weldDetail(head, hairBack, CFrame.new(0, 0.18 * s, 0.54 * s))
			elseif hatRoll == 2 then
				-- Torn survivor cap
				local capColor = pickRandom({ Color3.fromRGB(58, 68, 84), Color3.fromRGB(84, 52, 46), Color3.fromRGB(64, 72, 58) })
				local capDome = makePart("CapDome", Vector3.new(1.28 * s, 0.38 * s, 1.30 * s), capColor, Enum.Material.Fabric, model)
				weldDetail(head, capDome, CFrame.new(0, 0.48 * s, 0.02 * s))
				local capBrim = makePart("CapBrim", Vector3.new(1.12 * s, 0.09 * s, 0.54 * s), capColor, Enum.Material.Fabric, model)
				weldDetail(head, capBrim, CFrame.new(0, 0.36 * s, -0.72 * s) * CFrame.Angles(math.rad(8), 0, math.rad(math.random(-8, 8))))
			elseif hatRoll == 3 then
				-- Bloodstained forehead bandage wrap
				local band = makePart("Bandage", Vector3.new(1.28 * s, 0.26 * s, 1.28 * s), Color3.fromRGB(196, 188, 172), Enum.Material.Fabric, model)
				weldDetail(head, band, CFrame.new(0, 0.38 * s, 0) * CFrame.Angles(0, 0, math.rad(math.random(-10, 10))))
				local stain = makePart("BandageStain", Vector3.new(0.28 * s, 0.22 * s, 0.06 * s), Color3.fromRGB(115, 28, 30), Enum.Material.Fabric, model)
				weldDetail(head, stain, CFrame.new(0.22 * s, 0.38 * s, -0.63 * s))
			end
			-- hatRoll == 4: scarred bald zombie with full rounded head visible
		end
	end

	return mouthCavity
end

type ZombieRigParts = {
	Torso: Part,
	Head: Part,
	LeftUpperArm: Part,
	LeftLowerArm: Part,
	RightUpperArm: Part,
	RightLowerArm: Part,
	LeftUpperLeg: Part,
	LeftLowerLeg: Part,
	RightUpperLeg: Part,
	RightLowerLeg: Part,
}

-- Build rich, unmistakable 3D zombie skins & costumes strictly from native Roblox Studio Parts,
-- Cylinders, SpecialMeshes, Materials, and Lights — all locked cleanly with explicit Welds.
local function applyZombieCostume(
	model: Model,
	zombieType: string,
	s: number,
	skinColor: Color3,
	eyeColor: Color3,
	parts: ZombieRigParts
): (string, Color3, boolean)
	local costumeId = "StreetHoodie"
	if zombieType == "Boss_Butcher" then
		costumeId = "ButcherBoss"
	elseif zombieType == "Boss_Abomination" then
		costumeId = "AbominationBoss"
	elseif zombieType == "Boss_Warlord" then
		costumeId = "WarlordBoss"
	elseif zombieType == "Boss_ApocalypseTitan" then
		costumeId = "ApocalypseTitanBoss"
	elseif zombieType == "Boss_OmegaOverlord" then
		costumeId = "OmegaOverlordBoss"
	elseif zombieType == "Boss_SingularityEmperor" then
		costumeId = "SingularityEmperorBoss"
	elseif zombieType == "Boss_AbyssalSovereign" then
		costumeId = "AbyssalSovereignBoss"
	elseif zombieType == "FrostStalker" then
		costumeId = "CryoStalker"
	elseif zombieType == "VoidWraith" then
		costumeId = "VoidWraith"
	elseif zombieType == "PyroJuggernaut" then
		costumeId = "PyroJuggernaut"
	elseif zombieType == "AetherSentinel" then
		costumeId = "AetherSentinel"
	elseif zombieType == "Boss" then
		costumeId = "NecroTitan"
	elseif zombieType == "Explosive" then
		costumeId = "VolatileBloater"
	elseif zombieType == "Toxic" then
		costumeId = "CorrosiveSpitter"
	elseif zombieType == "Mutant" then
		costumeId = "BoneCharger"
	elseif zombieType == "Elite" then
		costumeId = "ApexRavager"
	elseif zombieType == "Brute" then
		costumeId = pickRandom({ "RiotJuggernaut", "ToxicBrute" })
	elseif zombieType == "Strong" then
		costumeId = pickRandom({ "EnforcerArmor", "BreacherRig" })
	elseif zombieType == "Runner" then
		costumeId = pickRandom({ "TrackRunner", "TrackRunner", "StreetHoodie", "Hazmat", "Worker", "Scientist", "Soldier" })
	else
		costumeId = pickRandom({ "Hazmat", "SWAT", "Worker", "Scientist", "Soldier", "StreetHoodie" })
	end

	local torso = parts.Torso
	local head = parts.Head
	local lUA, lLA = parts.LeftUpperArm, parts.LeftLowerArm
	local rUA, rLA = parts.RightUpperArm, parts.RightLowerArm
	local lUL, lLL = parts.LeftUpperLeg, parts.LeftLowerLeg
	local rUL, rLL = parts.RightUpperLeg, parts.RightLowerLeg

	local function setOutfitColors(
		shirtCol: Color3,
		shirtMat: Enum.Material,
		pantsCol: Color3,
		pantsMat: Enum.Material,
		sleeveLowerCol: Color3?,
		sleeveLowerMat: Enum.Material?
	)
		torso.Color = shirtCol
		torso.Material = shirtMat
		lUA.Color = shirtCol
		lUA.Material = shirtMat
		rUA.Color = shirtCol
		rUA.Material = shirtMat
		lLA.Color = sleeveLowerCol or skinColor
		lLA.Material = sleeveLowerMat or Enum.Material.SmoothPlastic
		rLA.Color = sleeveLowerCol or skinColor
		rLA.Material = sleeveLowerMat or Enum.Material.SmoothPlastic
		lUL.Color = pantsCol
		lUL.Material = pantsMat
		lLL.Color = pantsCol
		lLL.Material = pantsMat
		rUL.Color = pantsCol
		rUL.Material = pantsMat
		rLL.Color = pantsCol
		rLL.Material = pantsMat
	end

	local function addBoots(bootCol: Color3, bootMat: Enum.Material, soleCol: Color3?)
		local lBoot = makePart("LeftBoot", Vector3.new(0.84 * s, 0.36 * s, 0.98 * s), bootCol, bootMat, model)
		local rBoot = makePart("RightBoot", Vector3.new(0.84 * s, 0.36 * s, 0.98 * s), bootCol, bootMat, model)
		weldDetail(lLL, lBoot, CFrame.new(0, -0.34 * s, -0.06 * s))
		weldDetail(rLL, rBoot, CFrame.new(0, -0.34 * s, -0.06 * s))
		if soleCol then
			local lSole = makePart("LeftSole", Vector3.new(0.86 * s, 0.10 * s, 1.02 * s), soleCol, Enum.Material.SmoothPlastic, model)
			local rSole = makePart("RightSole", Vector3.new(0.86 * s, 0.10 * s, 1.02 * s), soleCol, Enum.Material.SmoothPlastic, model)
			weldDetail(lLL, lSole, CFrame.new(0, -0.49 * s, -0.06 * s))
			weldDetail(rLL, rSole, CFrame.new(0, -0.49 * s, -0.06 * s))
		end
	end

	local function addTornSleeveCuffs(cuffCol: Color3, cuffMat: Enum.Material)
		local lCuff = makePart("LeftTornCuff", Vector3.new(0.76 * s, 0.18 * s, 0.76 * s), cuffCol, cuffMat, model)
		local rCuff = makePart("RightTornCuff", Vector3.new(0.76 * s, 0.22 * s, 0.76 * s), cuffCol, cuffMat, model)
		weldDetail(lLA, lCuff, CFrame.new(0, 0.38 * s, 0) * CFrame.Angles(0, 0, math.rad(-7)))
		weldDetail(rLA, rCuff, CFrame.new(0, 0.36 * s, 0) * CFrame.Angles(0, 0, math.rad(9)))
	end

	local skipHeadgear = false
	local finalShirtColor = torso.Color

	if costumeId == "Hazmat" then
		-- Biohazard Containment Worker: quarantine yellow suit, rubber gloves, O2 tank, sealed hood & twin filters
		local suitYellow = Color3.fromRGB(224, 184, 38)
		local gloveBlack = Color3.fromRGB(38, 40, 44)
		setOutfitColors(suitYellow, Enum.Material.SmoothPlastic, Color3.fromRGB(204, 166, 32), Enum.Material.SmoothPlastic, gloveBlack, Enum.Material.SmoothPlastic)
		finalShirtColor = suitYellow
		addBoots(Color3.fromRGB(30, 32, 36), Enum.Material.SmoothPlastic)

		-- Black sealing tape bands + biohazard warning stripe
		local belt = makePart("HazmatBelt", Vector3.new(1.96 * s, 0.22 * s, 1.04 * s), gloveBlack, Enum.Material.SmoothPlastic, model)
		weldDetail(torso, belt, CFrame.new(0, -0.78 * s, 0))
		local bioStripe = makePart("BioStripe", Vector3.new(1.94 * s, 0.16 * s, 1.03 * s), Color3.fromRGB(215, 58, 42), Enum.Material.SmoothPlastic, model)
		weldDetail(torso, bioStripe, CFrame.new(0, 0.32 * s, 0))
		local chestZip = makePart("HazmatZip", Vector3.new(0.10 * s, 1.78 * s, 0.06 * s), gloveBlack, Enum.Material.Metal, model)
		weldDetail(torso, chestZip, CFrame.new(0, 0.04 * s, -0.50 * s))

		-- Upright cylindrical back Oxygen/Containment Tank + harness straps
		local tank = makeCylinder("HazmatO2Tank", Vector3.new(1.36 * s, 0.56 * s, 0.56 * s), Color3.fromRGB(162, 168, 174), Enum.Material.Metal, model)
		weldDetail(torso, tank, CFrame.new(0, 0.12 * s, 0.72 * s) * CFrame.Angles(0, 0, math.rad(90)))
		local tankValve = makeCylinder("TankValve", Vector3.new(0.24 * s, 0.24 * s, 0.24 * s), Color3.fromRGB(215, 58, 42), Enum.Material.Metal, model)
		weldDetail(torso, tankValve, CFrame.new(0, 0.88 * s, 0.72 * s) * CFrame.Angles(0, 0, math.rad(90)))
		for _, sx in ipairs({ -0.56, 0.56 }) do
			local strap = makePart("HarnessStrap", Vector3.new(0.18 * s, 1.88 * s, 1.08 * s), gloveBlack, Enum.Material.Fabric, model)
			weldDetail(torso, strap, CFrame.new(sx * s, 0.04 * s, 0.02 * s))
		end

		-- Yellow Containment Hood wrapping head + smoked glass faceplate + twin cheek respirator canisters
		local hoodTop = makePart("HazmatHoodTop", Vector3.new(1.38 * s, 0.42 * s, 1.40 * s), suitYellow, Enum.Material.SmoothPlastic, model)
		weldDetail(head, hoodTop, CFrame.new(0, 0.48 * s, 0.04 * s))
		local hoodBack = makePart("HazmatHoodBack", Vector3.new(1.38 * s, 1.24 * s, 0.48 * s), suitYellow, Enum.Material.SmoothPlastic, model)
		weldDetail(head, hoodBack, CFrame.new(0, 0.02 * s, 0.52 * s))
		local hoodLeft = makePart("HazmatHoodLeft", Vector3.new(0.24 * s, 1.18 * s, 1.22 * s), suitYellow, Enum.Material.SmoothPlastic, model)
		local hoodRight = makePart("HazmatHoodRight", Vector3.new(0.24 * s, 1.18 * s, 1.22 * s), suitYellow, Enum.Material.SmoothPlastic, model)
		weldDetail(head, hoodLeft, CFrame.new(-0.62 * s, 0.02 * s, 0.06 * s))
		weldDetail(head, hoodRight, CFrame.new(0.62 * s, 0.02 * s, 0.06 * s))

		local visor = makePart("HazmatVisor", Vector3.new(1.12 * s, 0.56 * s, 0.10 * s), Color3.fromRGB(48, 66, 78), Enum.Material.Glass, model)
		visor.Transparency = 0.38
		weldDetail(head, visor, CFrame.new(0, 0.14 * s, -0.64 * s))

		local maskBridge = makePart("RespiratorMask", Vector3.new(0.64 * s, 0.36 * s, 0.24 * s), gloveBlack, Enum.Material.Metal, model)
		weldDetail(head, maskBridge, CFrame.new(0, -0.26 * s, -0.62 * s))
		local lFilter = makeCylinder("LeftFilter", Vector3.new(0.24 * s, 0.30 * s, 0.30 * s), Color3.fromRGB(54, 58, 64), Enum.Material.Metal, model)
		local rFilter = makeCylinder("RightFilter", Vector3.new(0.24 * s, 0.30 * s, 0.30 * s), Color3.fromRGB(54, 58, 64), Enum.Material.Metal, model)
		weldDetail(head, lFilter, CFrame.new(-0.34 * s, -0.26 * s, -0.70 * s) * CFrame.Angles(0, math.rad(108), 0))
		weldDetail(head, rFilter, CFrame.new(0.34 * s, -0.26 * s, -0.70 * s) * CFrame.Angles(0, math.rad(72), 0))
		skipHeadgear = true

	elseif costumeId == "SWAT" then
		-- Infected Tactical Responder: dark navy fatigues, DiamondPlate ballistic vest, pouches, badge & riot visor helmet
		local navy = Color3.fromRGB(34, 44, 64)
		local armorDark = Color3.fromRGB(42, 46, 54)
		setOutfitColors(navy, Enum.Material.Fabric, Color3.fromRGB(28, 36, 52), Enum.Material.Fabric, Color3.fromRGB(34, 36, 42), Enum.Material.Fabric)
		finalShirtColor = navy
		addBoots(Color3.fromRGB(22, 24, 28), Enum.Material.Metal)

		-- Ballistic Plate Carrier + Back Plate + Shoulder Straps
		local vestFront = makePart("SwatVestFront", Vector3.new(1.78 * s, 1.48 * s, 0.24 * s), armorDark, Enum.Material.DiamondPlate, model)
		local vestBack = makePart("SwatVestBack", Vector3.new(1.74 * s, 1.48 * s, 0.24 * s), armorDark, Enum.Material.DiamondPlate, model)
		weldDetail(torso, vestFront, CFrame.new(0, 0.06 * s, -0.52 * s))
		weldDetail(torso, vestBack, CFrame.new(0, 0.06 * s, 0.52 * s))
		local badge = makePart("SwatBadge", Vector3.new(0.28 * s, 0.30 * s, 0.06 * s), Color3.fromRGB(228, 186, 64), Enum.Material.Metal, model)
		weldDetail(torso, badge, CFrame.new(0.46 * s, 0.44 * s, -0.66 * s))
		for _, px in ipairs({ -0.46, 0, 0.46 }) do
			local pouch = makePart("MagPouch", Vector3.new(0.34 * s, 0.42 * s, 0.20 * s), Color3.fromRGB(32, 36, 42), Enum.Material.Fabric, model)
			weldDetail(torso, pouch, CFrame.new(px * s, -0.34 * s, -0.66 * s))
		end
		local dutyBelt = makePart("DutyBelt", Vector3.new(1.98 * s, 0.24 * s, 1.08 * s), Color3.fromRGB(24, 26, 30), Enum.Material.Metal, model)
		weldDetail(torso, dutyBelt, CFrame.new(0, -0.84 * s, 0))
		local lPad = makePart("SwatLeftPad", Vector3.new(0.84 * s, 0.32 * s, 0.84 * s), armorDark, Enum.Material.Metal, model)
		local rPad = makePart("SwatRightPad", Vector3.new(0.84 * s, 0.32 * s, 0.84 * s), armorDark, Enum.Material.Metal, model)
		weldDetail(lUA, lPad, CFrame.new(0, 0.30 * s, 0))
		weldDetail(rUA, rPad, CFrame.new(0, 0.30 * s, 0))

		-- Tactical Riot Helmet + Smoked Glass Face Shield
		local helmet = makePart("SwatHelmet", Vector3.new(1.38 * s, 0.68 * s, 1.44 * s), Color3.fromRGB(30, 34, 42), Enum.Material.Metal, model)
		local hMesh = Instance.new("SpecialMesh")
		hMesh.MeshType = Enum.MeshType.Sphere
		hMesh.Scale = Vector3.new(1.04, 1.08, 1.04)
		hMesh.Parent = helmet
		weldDetail(head, helmet, CFrame.new(0, 0.36 * s, 0.06 * s))
		local shield = makePart("RiotVisor", Vector3.new(1.22 * s, 0.56 * s, 0.08 * s), Color3.fromRGB(64, 92, 118), Enum.Material.Glass, model)
		shield.Transparency = 0.42
		weldDetail(head, shield, CFrame.new(0, 0.14 * s, -0.68 * s) * CFrame.Angles(math.rad(-8), 0, 0))
		skipHeadgear = true

	elseif costumeId == "Worker" then
		-- Infected Construction Crew: flannel shirt, orange hi-vis safety vest + reflective stripes, tool belt & yellow hard hat
		local flannel = pickRandom({ Color3.fromRGB(116, 46, 44), Color3.fromRGB(58, 76, 98), Color3.fromRGB(84, 78, 66) })
		local denim = Color3.fromRGB(54, 72, 96)
		setOutfitColors(flannel, Enum.Material.Fabric, denim, Enum.Material.Fabric)
		finalShirtColor = flannel
		addTornSleeveCuffs(flannel, Enum.Material.Fabric)
		addBoots(Color3.fromRGB(98, 64, 34), Enum.Material.Fabric)

		-- High-Visibility Safety Orange Vest + Glowing Reflective Yellow Stripes
		local vestOrange = Color3.fromRGB(238, 112, 26)
		local refLime = Color3.fromRGB(218, 255, 68)
		local vestBody = makePart("SafetyVest", Vector3.new(1.96 * s, 1.56 * s, 1.06 * s), vestOrange, Enum.Material.Fabric, model)
		weldDetail(torso, vestBody, CFrame.new(0, -0.02 * s, 0))
		local hStripe = makePart("ReflectiveBand", Vector3.new(2.00 * s, 0.16 * s, 1.10 * s), refLime, Enum.Material.Neon, model)
		weldDetail(torso, hStripe, CFrame.new(0, -0.34 * s, 0))
		for _, sx in ipairs({ -0.54, 0.54 }) do
			local vStripe = makePart("ReflectiveStrap", Vector3.new(0.16 * s, 1.58 * s, 1.10 * s), refLime, Enum.Material.Neon, model)
			weldDetail(torso, vStripe, CFrame.new(sx * s, -0.02 * s, 0))
		end

		-- Leather Tool Belt + Side Pouch
		local toolBelt = makePart("ToolBelt", Vector3.new(2.00 * s, 0.24 * s, 1.08 * s), Color3.fromRGB(76, 52, 34), Enum.Material.Fabric, model)
		weldDetail(torso, toolBelt, CFrame.new(0, -0.84 * s, 0))
		local sidePouch = makePart("ToolPouch", Vector3.new(0.28 * s, 0.44 * s, 0.46 * s), Color3.fromRGB(92, 62, 38), Enum.Material.Fabric, model)
		weldDetail(torso, sidePouch, CFrame.new(1.06 * s, -0.84 * s, -0.10 * s))

		-- Bright Yellow Construction Hard Hat
		local hatYellow = Color3.fromRGB(246, 198, 28)
		local hardHat = makePart("HardHatDome", Vector3.new(1.36 * s, 0.56 * s, 1.38 * s), hatYellow, Enum.Material.SmoothPlastic, model)
		local hhMesh = Instance.new("SpecialMesh")
		hhMesh.MeshType = Enum.MeshType.Sphere
		hhMesh.Scale = Vector3.new(1.04, 1.04, 1.04)
		hhMesh.Parent = hardHat
		weldDetail(head, hardHat, CFrame.new(0, 0.40 * s, 0.02 * s))
		local ridge = makePart("HardHatRidge", Vector3.new(0.22 * s, 0.16 * s, 1.32 * s), hatYellow, Enum.Material.SmoothPlastic, model)
		weldDetail(head, ridge, CFrame.new(0, 0.66 * s, 0.02 * s))
		local brim = makePart("HardHatBrim", Vector3.new(1.42 * s, 0.08 * s, 1.62 * s), hatYellow, Enum.Material.SmoothPlastic, model)
		weldDetail(head, brim, CFrame.new(0, 0.34 * s, -0.14 * s))
		skipHeadgear = true

	elseif costumeId == "Scientist" then
		-- Infected Lab Researcher: stained white lab coat over teal scrubs, ID badge, stethoscope & coat tails
		local coatWhite = Color3.fromRGB(214, 218, 222)
		local scrubTeal = Color3.fromRGB(48, 126, 134)
		setOutfitColors(coatWhite, Enum.Material.Fabric, scrubTeal, Enum.Material.Fabric)
		finalShirtColor = coatWhite
		addTornSleeveCuffs(coatWhite, Enum.Material.Fabric)
		addBoots(Color3.fromRGB(44, 46, 52), Enum.Material.SmoothPlastic)

		-- Teal scrub inner shirt visible through open coat front
		local innerScrub = makePart("ScrubChest", Vector3.new(0.64 * s, 1.78 * s, 0.08 * s), scrubTeal, Enum.Material.Fabric, model)
		weldDetail(torso, innerScrub, CFrame.new(0, -0.02 * s, -0.49 * s))
		-- Lab Coat lapels & hanging coat tails over thighs
		for _, lx in ipairs({ -0.44, 0.44 }) do
			local lapel = makePart("CoatLapel", Vector3.new(0.32 * s, 0.88 * s, 0.10 * s), Color3.fromRGB(228, 232, 236), Enum.Material.Fabric, model)
			weldDetail(torso, lapel, CFrame.new(lx * s, 0.42 * s, -0.52 * s) * CFrame.Angles(0, 0, math.rad(lx > 0 and -12 or 12)))
		end
		local lFlap = makePart("CoatTailLeft", Vector3.new(0.88 * s, 0.72 * s, 0.90 * s), coatWhite, Enum.Material.Fabric, model)
		local rFlap = makePart("CoatTailRight", Vector3.new(0.88 * s, 0.72 * s, 0.90 * s), coatWhite, Enum.Material.Fabric, model)
		weldDetail(lUL, lFlap, CFrame.new(-0.02 * s, 0.14 * s, 0.02 * s))
		weldDetail(rUL, rFlap, CFrame.new(0.02 * s, 0.14 * s, 0.02 * s))

		-- Lab ID Card + Blood Splatter + Stethoscope Collar
		local idBadge = makePart("LabIDBadge", Vector3.new(0.28 * s, 0.34 * s, 0.05 * s), Color3.fromRGB(92, 174, 242), Enum.Material.SmoothPlastic, model)
		weldDetail(torso, idBadge, CFrame.new(0.56 * s, 0.36 * s, -0.54 * s))
		local blood = makePart("LabBloodStain", Vector3.new(0.68 * s, 0.56 * s, 0.06 * s), Color3.fromRGB(118, 22, 26), Enum.Material.Fabric, model)
		weldDetail(torso, blood, CFrame.new(-0.42 * s, -0.18 * s, -0.52 * s) * CFrame.Angles(0, 0, math.rad(18)))
		local steth = makePart("Stethoscope", Vector3.new(1.16 * s, 0.14 * s, 1.06 * s), Color3.fromRGB(36, 38, 42), Enum.Material.SmoothPlastic, model)
		weldDetail(torso, steth, CFrame.new(0, 0.92 * s, 0))
		skipHeadgear = false

	elseif costumeId == "Soldier" then
		-- Infected Military Infantry: olive-drab uniform, tactical webbing harness, combat belt & steel army helmet
		local olive = Color3.fromRGB(78, 92, 62)
		local camoDark = Color3.fromRGB(58, 68, 48)
		local webbing = Color3.fromRGB(108, 96, 72)
		setOutfitColors(olive, Enum.Material.Fabric, camoDark, Enum.Material.Fabric)
		finalShirtColor = olive
		addTornSleeveCuffs(olive, Enum.Material.Fabric)
		addBoots(Color3.fromRGB(116, 94, 68), Enum.Material.Fabric)

		-- Military tactical webbing + shoulder straps + ammo pouches
		local milBelt = makePart("MilBelt", Vector3.new(1.98 * s, 0.24 * s, 1.06 * s), webbing, Enum.Material.Fabric, model)
		weldDetail(torso, milBelt, CFrame.new(0, -0.82 * s, 0))
		for _, sx in ipairs({ -0.52, 0.52 }) do
			local strap = makePart("WebStrap", Vector3.new(0.20 * s, 1.88 * s, 1.06 * s), webbing, Enum.Material.Fabric, model)
			weldDetail(torso, strap, CFrame.new(sx * s, 0.04 * s, 0))
			local pouch = makePart("AmmoPouch", Vector3.new(0.36 * s, 0.36 * s, 0.24 * s), Color3.fromRGB(64, 72, 52), Enum.Material.Fabric, model)
			weldDetail(torso, pouch, CFrame.new(sx * s, -0.66 * s, -0.58 * s))
		end
		local dogTag = makePart("DogTag", Vector3.new(0.18 * s, 0.24 * s, 0.05 * s), Color3.fromRGB(186, 192, 198), Enum.Material.Metal, model)
		weldDetail(torso, dogTag, CFrame.new(0.08 * s, 0.52 * s, -0.52 * s) * CFrame.Angles(0, 0, math.rad(-14)))

		-- Steel Olive Combat Army Helmet + Band Strap
		local armyHelmet = makePart("ArmyHelmet", Vector3.new(1.42 * s, 0.62 * s, 1.46 * s), Color3.fromRGB(68, 82, 54), Enum.Material.Metal, model)
		local ahMesh = Instance.new("SpecialMesh")
		ahMesh.MeshType = Enum.MeshType.Sphere
		ahMesh.Scale = Vector3.new(1.04, 1.06, 1.04)
		ahMesh.Parent = armyHelmet
		weldDetail(head, armyHelmet, CFrame.new(0, 0.38 * s, 0.04 * s))
		local helmetBand = makePart("HelmetBand", Vector3.new(1.44 * s, 0.12 * s, 1.48 * s), Color3.fromRGB(44, 48, 38), Enum.Material.Fabric, model)
		weldDetail(head, helmetBand, CFrame.new(0, 0.32 * s, 0.04 * s))
		skipHeadgear = true

	elseif costumeId == "TrackRunner" then
		-- Infected Sprinter/Athlete: bold track jacket with white racing stripes, athletic headband & sneakers
		local trackCol = pickRandom({ Color3.fromRGB(168, 40, 46), Color3.fromRGB(38, 84, 152), Color3.fromRGB(38, 128, 86), Color3.fromRGB(182, 92, 32) })
		local stripeWhite = Color3.fromRGB(235, 238, 242)
		setOutfitColors(trackCol, Enum.Material.Fabric, Color3.fromRGB(34, 36, 44), Enum.Material.Fabric)
		finalShirtColor = trackCol
		addTornSleeveCuffs(trackCol, Enum.Material.Fabric)
		addBoots(Color3.fromRGB(44, 46, 54), Enum.Material.Fabric, stripeWhite)

		-- Crisp athletic stripes across chest & sleeves
		local chestStripe = makePart("TrackChestStripe", Vector3.new(1.94 * s, 0.24 * s, 1.02 * s), stripeWhite, Enum.Material.Fabric, model)
		weldDetail(torso, chestStripe, CFrame.new(0, 0.34 * s, 0))
		local lArmStripe = makePart("LeftTrackStripe", Vector3.new(0.80 * s, 0.16 * s, 0.80 * s), stripeWhite, Enum.Material.Fabric, model)
		local rArmStripe = makePart("RightTrackStripe", Vector3.new(0.80 * s, 0.16 * s, 0.80 * s), stripeWhite, Enum.Material.Fabric, model)
		weldDetail(lUA, lArmStripe, CFrame.new(0, 0.16 * s, 0))
		weldDetail(rUA, rArmStripe, CFrame.new(0, 0.16 * s, 0))
		local zip = makePart("TrackZip", Vector3.new(0.08 * s, 1.84 * s, 0.06 * s), stripeWhite, Enum.Material.Metal, model)
		weldDetail(torso, zip, CFrame.new(0, 0.02 * s, -0.50 * s))
		-- Sweat headband on forehead
		local headband = makePart("SweatHeadband", Vector3.new(1.30 * s, 0.22 * s, 1.30 * s), trackCol, Enum.Material.Fabric, model)
		weldDetail(head, headband, CFrame.new(0, 0.38 * s, 0))
		local headStripe = makePart("HeadbandStripe", Vector3.new(1.32 * s, 0.07 * s, 1.32 * s), stripeWhite, Enum.Material.Fabric, model)
		weldDetail(head, headStripe, CFrame.new(0, 0.38 * s, 0))
		skipHeadgear = true

	elseif costumeId == "RiotJuggernaut" then
		-- Brute Armored Riot Breaker: heavy DiamondPlate chestplate, hazard chevron, steel pauldrons, bracers & red-slit visor helmet
		local armorSlate = Color3.fromRGB(44, 48, 56)
		local hazardYellow = Color3.fromRGB(238, 178, 34)
		setOutfitColors(armorSlate, Enum.Material.Metal, Color3.fromRGB(32, 34, 42), Enum.Material.Metal, Color3.fromRGB(52, 56, 64), Enum.Material.DiamondPlate)
		finalShirtColor = armorSlate
		addBoots(Color3.fromRGB(26, 28, 34), Enum.Material.DiamondPlate)

		local chestPlate = makePart("JuggChestPlate", Vector3.new(1.98 * s, 1.54 * s, 1.18 * s), Color3.fromRGB(56, 62, 72), Enum.Material.DiamondPlate, model)
		weldDetail(torso, chestPlate, CFrame.new(0, 0.10 * s, 0))
		local hazBand = makePart("HazardBand", Vector3.new(2.02 * s, 0.22 * s, 1.22 * s), hazardYellow, Enum.Material.SmoothPlastic, model)
		weldDetail(torso, hazBand, CFrame.new(0, -0.22 * s, 0))
		local lPad = makePart("LeftShoulderPad", Vector3.new(1.06 * s, 0.56 * s, 1.12 * s), Color3.fromRGB(58, 64, 74), Enum.Material.DiamondPlate, model)
		local rPad = makePart("RightShoulderPad", Vector3.new(1.06 * s, 0.56 * s, 1.12 * s), Color3.fromRGB(58, 64, 74), Enum.Material.DiamondPlate, model)
		weldDetail(lUA, lPad, CFrame.new(-0.08 * s, 0.30 * s, 0))
		weldDetail(rUA, rPad, CFrame.new(0.08 * s, 0.30 * s, 0))
		local lKneePad = makePart("LeftKneeGuard", Vector3.new(0.88 * s, 0.38 * s, 0.22 * s), hazardYellow, Enum.Material.Metal, model)
		local rKneePad = makePart("RightKneeGuard", Vector3.new(0.88 * s, 0.38 * s, 0.22 * s), hazardYellow, Enum.Material.Metal, model)
		weldDetail(lLL, lKneePad, CFrame.new(0, 0.26 * s, -0.44 * s))
		weldDetail(rLL, rKneePad, CFrame.new(0, 0.26 * s, -0.44 * s))

		-- Heavy Armored Riot Helmet with Glowing Red Tactical Visor Slit
		local jHelmet = makePart("JuggHelmet", Vector3.new(1.44 * s, 1.12 * s, 1.46 * s), Color3.fromRGB(46, 50, 58), Enum.Material.DiamondPlate, model)
		weldDetail(head, jHelmet, CFrame.new(0, 0.18 * s, 0.04 * s))
		local visorSlit = makePart("JuggVisorSlit", Vector3.new(1.14 * s, 0.20 * s, 0.12 * s), Color3.fromRGB(255, 56, 56), Enum.Material.Neon, model)
		weldDetail(head, visorSlit, CFrame.new(0, 0.14 * s, -0.70 * s))
		skipHeadgear = true

	elseif costumeId == "ToxicBrute" then
		-- Brute Mutagen Carrier: industrial welder apron, twin glowing toxic-green back tanks with PointLight & welding mask
		local rustSuit = Color3.fromRGB(96, 56, 40)
		local darkIron = Color3.fromRGB(46, 48, 52)
		local toxicGreen = Color3.fromRGB(82, 255, 88)
		setOutfitColors(rustSuit, Enum.Material.Fabric, Color3.fromRGB(48, 44, 42), Enum.Material.Fabric)
		finalShirtColor = rustSuit
		addTornSleeveCuffs(darkIron, Enum.Material.Metal)
		addBoots(darkIron, Enum.Material.DiamondPlate)

		-- Heavy Welder Apron + Industrial Pauldrons
		local apron = makePart("WelderApron", Vector3.new(1.76 * s, 1.66 * s, 0.18 * s), Color3.fromRGB(64, 46, 36), Enum.Material.Slate, model)
		weldDetail(torso, apron, CFrame.new(0, -0.06 * s, -0.54 * s))
		local lPad = makePart("LeftShoulderPad", Vector3.new(1.04 * s, 0.50 * s, 1.08 * s), darkIron, Enum.Material.DiamondPlate, model)
		local rPad = makePart("RightShoulderPad", Vector3.new(1.04 * s, 0.50 * s, 1.08 * s), darkIron, Enum.Material.DiamondPlate, model)
		weldDetail(lUA, lPad, CFrame.new(0, 0.30 * s, 0))
		weldDetail(rUA, rPad, CFrame.new(0, 0.30 * s, 0))

		-- Twin Glowing Radioactive Mutagen Tanks on Back + PointLight
		for idx, tx in ipairs({ -0.44, 0.44 }) do
			local tank = makeCylinder("MutagenTank_" .. tostring(idx), Vector3.new(1.50 * s, 0.52 * s, 0.52 * s), toxicGreen, Enum.Material.Neon, model)
			weldDetail(torso, tank, CFrame.new(tx * s, 0.18 * s, 0.74 * s) * CFrame.Angles(0, 0, math.rad(90)))
			local capTop = makeCylinder("TankCapTop_" .. tostring(idx), Vector3.new(0.22 * s, 0.58 * s, 0.58 * s), darkIron, Enum.Material.Metal, model)
			local capBot = makeCylinder("TankCapBot_" .. tostring(idx), Vector3.new(0.22 * s, 0.58 * s, 0.58 * s), darkIron, Enum.Material.Metal, model)
			weldDetail(torso, capTop, CFrame.new(tx * s, 0.90 * s, 0.74 * s) * CFrame.Angles(0, 0, math.rad(90)))
			weldDetail(torso, capBot, CFrame.new(tx * s, -0.54 * s, 0.74 * s) * CFrame.Angles(0, 0, math.rad(90)))
			if idx == 1 then
				local glow = Instance.new("PointLight")
				glow.Color = toxicGreen
				glow.Brightness = 1.4
				glow.Range = 14
				glow.Parent = tank
			end
		end

		-- Bolted Iron Welding Mask with Toxic Green Slit
		local weldMask = makePart("WeldingMask", Vector3.new(1.40 * s, 1.18 * s, 0.24 * s), darkIron, Enum.Material.Metal, model)
		weldDetail(head, weldMask, CFrame.new(0, 0.04 * s, -0.62 * s))
		local weldSlit = makePart("WeldingSlit", Vector3.new(0.98 * s, 0.18 * s, 0.10 * s), toxicGreen, Enum.Material.Neon, model)
		weldDetail(head, weldSlit, CFrame.new(0, 0.16 * s, -0.74 * s))
		local weldHood = makePart("WeldingHood", Vector3.new(1.38 * s, 0.48 * s, 1.38 * s), darkIron, Enum.Material.Metal, model)
		weldDetail(head, weldHood, CFrame.new(0, 0.44 * s, 0.04 * s))
		skipHeadgear = true

	elseif costumeId == "NecroTitan" then
		-- Boss Apex Overlord: obsidian-violet DiamondPlate armor, glowing energy veins, spiked pauldrons, chest crystal & back plasma vents
		local obsidian = Color3.fromRGB(36, 24, 52)
		local trimPurple = Color3.fromRGB(78, 36, 114)
		setOutfitColors(obsidian, Enum.Material.DiamondPlate, Color3.fromRGB(28, 20, 42), Enum.Material.DiamondPlate, Color3.fromRGB(48, 34, 68), Enum.Material.Metal)
		finalShirtColor = obsidian
		addBoots(Color3.fromRGB(24, 18, 34), Enum.Material.DiamondPlate, eyeColor)

		-- Ribbed Armored Breastplate framing pulsing Neon BossChestCore
		local armorChest = makePart("BossArmorChest", Vector3.new(2.04 * s, 1.56 * s, 1.14 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(torso, armorChest, CFrame.new(0, 0.10 * s, 0))
		local coreCrystal = makePart("BossChestCore", Vector3.new(0.78 * s, 0.78 * s, 0.30 * s), eyeColor, Enum.Material.Neon, model)
		weldDetail(torso, coreCrystal, CFrame.new(0, 0.16 * s, -0.52 * s) * CFrame.Angles(0, 0, math.rad(45)))
		local bossLight = Instance.new("PointLight")
		bossLight.Color = eyeColor
		bossLight.Brightness = 2.2
		bossLight.Range = 20
		bossLight.Parent = coreCrystal

		-- Spiked Obsidian Shoulder Pauldrons + Neon Energy Trim
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local la = (side < 0) and lLA or rLA
			local ll = (side < 0) and lLL or rLL
			local pad = makePart("BossShoulderPad", Vector3.new(1.12 * s, 0.56 * s, 1.16 * s), trimPurple, Enum.Material.DiamondPlate, model)
			weldDetail(ua, pad, CFrame.new(side * 0.08 * s, 0.32 * s, 0))
			local spike = makePart("BossShoulderSpike", Vector3.new(0.24 * s, 0.62 * s, 0.24 * s), eyeColor, Enum.Material.Neon, model)
			weldDetail(ua, spike, CFrame.new(side * 0.42 * s, 0.66 * s, 0) * CFrame.Angles(0, 0, math.rad(-side * 24)))
			local gauntlet = makePart("BossGauntlet", Vector3.new(0.78 * s, 0.64 * s, 0.78 * s), trimPurple, Enum.Material.Metal, model)
			weldDetail(la, gauntlet, CFrame.new(0, -0.14 * s, 0))
			local vein = makePart("BossArmVein", Vector3.new(0.14 * s, 0.54 * s, 0.82 * s), eyeColor, Enum.Material.Neon, model)
			weldDetail(la, vein, CFrame.new(0, -0.14 * s, 0))
			local greave = makePart("BossGreave", Vector3.new(0.88 * s, 0.66 * s, 0.90 * s), trimPurple, Enum.Material.DiamondPlate, model)
			weldDetail(ll, greave, CFrame.new(0, 0.06 * s, 0))
		end

		-- Twin Angled Dorsal Plasma Vents on Back
		for _, side in ipairs({ -1, 1 }) do
			local vent = makePart("BossBackVent", Vector3.new(0.36 * s, 1.08 * s, 0.36 * s), obsidian, Enum.Material.Metal, model)
			weldDetail(torso, vent, CFrame.new(side * 0.56 * s, 0.58 * s, 0.68 * s) * CFrame.Angles(math.rad(-22), 0, math.rad(-side * 16)))
			local ventGlow = makePart("BossVentGlow", Vector3.new(0.24 * s, 0.22 * s, 0.24 * s), eyeColor, Enum.Material.Neon, model)
			weldDetail(torso, ventGlow, CFrame.new(side * 0.72 * s, 1.12 * s, 0.88 * s) * CFrame.Angles(math.rad(-22), 0, math.rad(-side * 16)))
		end
		local bossAura = Instance.new("ParticleEmitter")
		bossAura.Name = "BossDreadAura"
		bossAura.Color = ColorSequence.new(eyeColor, Color3.fromRGB(92, 32, 138))
		bossAura.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.42 * s), NumberSequenceKeypoint.new(1, 0) })
		bossAura.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
		bossAura.Lifetime = NumberRange.new(0.55, 1.05)
		bossAura.Rate = 12
		bossAura.Speed = NumberRange.new(1.5, 3.8)
		bossAura.SpreadAngle = Vector2.new(35, 35)
		bossAura.Parent = coreCrystal
		skipHeadgear = false -- Keeps BossCrown & Horns from buildZombieHeadFeatures

	elseif costumeId == "EnforcerArmor" then
		-- Wave 3 Strong Zombie: Dark riveted tactical enforcer plate armor, bronze trim, forearm bracers & open-jaw armored helmet
		local gunmetal = Color3.fromRGB(48, 52, 60)
		local bronzeTrim = Color3.fromRGB(168, 128, 62)
		setOutfitColors(gunmetal, Enum.Material.Metal, Color3.fromRGB(36, 40, 48), Enum.Material.Fabric, Color3.fromRGB(58, 62, 70), Enum.Material.DiamondPlate)
		finalShirtColor = gunmetal
		addBoots(Color3.fromRGB(28, 30, 36), Enum.Material.DiamondPlate)

		local plateFront = makePart("EnforcerChest", Vector3.new(1.94 * s, 1.44 * s, 1.12 * s), Color3.fromRGB(56, 62, 72), Enum.Material.DiamondPlate, model)
		weldDetail(torso, plateFront, CFrame.new(0, 0.08 * s, 0))
		local trimBar = makePart("EnforcerTrim", Vector3.new(1.98 * s, 0.18 * s, 1.16 * s), bronzeTrim, Enum.Material.Metal, model)
		weldDetail(torso, trimBar, CFrame.new(0, 0.42 * s, 0))
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local la = (side < 0) and lLA or rLA
			local ul = (side < 0) and lUL or rUL
			local pad = makePart("EnforcerPad", Vector3.new(0.96 * s, 0.44 * s, 1.00 * s), gunmetal, Enum.Material.DiamondPlate, model)
			weldDetail(ua, pad, CFrame.new(side * 0.06 * s, 0.30 * s, 0))
			local bracer = makePart("EnforcerBracer", Vector3.new(0.76 * s, 0.50 * s, 0.78 * s), bronzeTrim, Enum.Material.Metal, model)
			weldDetail(la, bracer, CFrame.new(0, -0.10 * s, 0))
			local thigh = makePart("EnforcerThigh", Vector3.new(0.90 * s, 0.42 * s, 0.90 * s), gunmetal, Enum.Material.DiamondPlate, model)
			weldDetail(ul, thigh, CFrame.new(0, 0.04 * s, 0))
		end
		-- Heavy Combat Helmet with Riveted Brow Bar (leaves snarling jaw exposed for Biting attacks!)
		local eHelm = makePart("EnforcerHelmet", Vector3.new(1.42 * s, 0.64 * s, 1.44 * s), gunmetal, Enum.Material.DiamondPlate, model)
		local ehMesh = Instance.new("SpecialMesh")
		ehMesh.MeshType = Enum.MeshType.Sphere
		ehMesh.Scale = Vector3.new(1.04, 1.06, 1.04)
		ehMesh.Parent = eHelm
		weldDetail(head, eHelm, CFrame.new(0, 0.38 * s, 0.04 * s))
		local browBar = makePart("EnforcerBrowBar", Vector3.new(1.36 * s, 0.16 * s, 0.34 * s), bronzeTrim, Enum.Material.Metal, model)
		weldDetail(head, browBar, CFrame.new(0, 0.32 * s, -0.60 * s))
		skipHeadgear = true

	elseif costumeId == "BreacherRig" then
		-- Wave 3 Strong Zombie: Industrial steel exoskeleton chest rig, amber hazard stripes, steel pauldrons & breather helmet
		local steelCol = Color3.fromRGB(68, 72, 78)
		local amber = Color3.fromRGB(228, 152, 34)
		setOutfitColors(Color3.fromRGB(58, 52, 46), Enum.Material.Fabric, Color3.fromRGB(42, 44, 48), Enum.Material.Fabric)
		finalShirtColor = Color3.fromRGB(58, 52, 46)
		addTornSleeveCuffs(steelCol, Enum.Material.Metal)
		addBoots(Color3.fromRGB(34, 34, 38), Enum.Material.Metal)

		local exoChest = makePart("BreacherRigChest", Vector3.new(1.96 * s, 1.48 * s, 1.14 * s), steelCol, Enum.Material.DiamondPlate, model)
		weldDetail(torso, exoChest, CFrame.new(0, 0.06 * s, 0))
		local hazStripe = makePart("BreacherAmberStripe", Vector3.new(2.00 * s, 0.20 * s, 1.18 * s), amber, Enum.Material.SmoothPlastic, model)
		weldDetail(torso, hazStripe, CFrame.new(0, -0.26 * s, 0))
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local pad = makePart("BreacherPad", Vector3.new(0.98 * s, 0.46 * s, 1.02 * s), steelCol, Enum.Material.Metal, model)
			weldDetail(ua, pad, CFrame.new(side * 0.06 * s, 0.32 * s, 0))
		end
		local bHelm = makePart("BreacherHelmet", Vector3.new(1.40 * s, 0.58 * s, 1.42 * s), steelCol, Enum.Material.Metal, model)
		weldDetail(head, bHelm, CFrame.new(0, 0.42 * s, 0.02 * s))
		local bStripe = makePart("BreacherHelmStripe", Vector3.new(0.24 * s, 0.14 * s, 1.44 * s), amber, Enum.Material.SmoothPlastic, model)
		weldDetail(head, bStripe, CFrame.new(0, 0.72 * s, 0.02 * s))
		skipHeadgear = true

	elseif costumeId == "ApexRavager" then
		-- Wave 5 Elite Zombie: Obsidian-crimson DiamondPlate predator armor, molten neon chest core, claw blades, dorsal spine & ember aura
		local obsidian = Color3.fromRGB(28, 20, 26)
		local crimsonArmor = Color3.fromRGB(122, 24, 38)
		local moltenGold = Color3.fromRGB(255, 192, 52)
		setOutfitColors(obsidian, Enum.Material.DiamondPlate, Color3.fromRGB(24, 18, 22), Enum.Material.DiamondPlate, obsidian, Enum.Material.Metal)
		finalShirtColor = obsidian
		addBoots(obsidian, Enum.Material.DiamondPlate, eyeColor)

		-- Ribbed Crimson-Obsidian Predator Breastplate + Glowing Molten Core Slit
		local chest = makePart("EliteArmorChest", Vector3.new(2.00 * s, 1.56 * s, 1.14 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(torso, chest, CFrame.new(0, 0.08 * s, 0))
		local coreSlit = makePart("EliteCoreSlit", Vector3.new(0.32 * s, 1.04 * s, 0.22 * s), eyeColor, Enum.Material.Neon, model)
		weldDetail(torso, coreSlit, CFrame.new(0, 0.12 * s, -0.52 * s))
		local eliteLight = Instance.new("PointLight")
		eliteLight.Color = eyeColor
		eliteLight.Brightness = 1.65
		eliteLight.Range = 15
		eliteLight.Parent = coreSlit

		-- Swept Bladed Shoulder Pauldrons & Neon Claw-Tipped Forearm Gauntlets
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local la = (side < 0) and lLA or rLA
			local pad = makePart("ElitePauldron", Vector3.new(1.06 * s, 0.48 * s, 1.08 * s), crimsonArmor, Enum.Material.DiamondPlate, model)
			weldDetail(ua, pad, CFrame.new(side * 0.08 * s, 0.34 * s, 0))
			local blade = makePart("EliteShoulderBlade", Vector3.new(0.20 * s, 0.56 * s, 0.34 * s), moltenGold, Enum.Material.Metal, model)
			weldDetail(ua, blade, CFrame.new(side * 0.42 * s, 0.62 * s, 0) * CFrame.Angles(0, 0, math.rad(-side * 28)))
			local gauntlet = makePart("EliteGauntlet", Vector3.new(0.76 * s, 0.64 * s, 0.78 * s), crimsonArmor, Enum.Material.Metal, model)
			weldDetail(la, gauntlet, CFrame.new(0, -0.14 * s, 0))
			-- Twin glowing claw blades extending past forearms
			for _, cx in ipairs({ -0.16, 0.16 }) do
				local claw = makePart("EliteClaw", Vector3.new(0.10 * s, 0.44 * s, 0.14 * s), eyeColor, Enum.Material.Neon, model)
				weldDetail(la, claw, CFrame.new(cx * s, -0.58 * s, -0.16 * s) * CFrame.Angles(math.rad(-14), 0, 0))
			end
		end

		-- Dorsal Crimson Spine Ridge + Subtle Threatening Ember Aura
		for i = 1, 3 do
			local spine = makePart("EliteSpine_" .. tostring(i), Vector3.new(0.20 * s, 0.34 * s, 0.36 * s), eyeColor, Enum.Material.Neon, model)
			weldDetail(torso, spine, CFrame.new(0, (0.64 - (i - 1) * 0.54) * s, 0.62 * s) * CFrame.Angles(math.rad(-28), 0, 0))
		end
		local aura = Instance.new("ParticleEmitter")
		aura.Name = "EliteEmberAura"
		aura.Color = ColorSequence.new(eyeColor, moltenGold)
		aura.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.28 * s), NumberSequenceKeypoint.new(1, 0) })
		aura.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
		aura.Lifetime = NumberRange.new(0.45, 0.85)
		aura.Rate = 10
		aura.Speed = NumberRange.new(1.4, 3.2)
		aura.SpreadAngle = Vector2.new(30, 30)
		aura.Parent = coreSlit

		-- Horned Predator Crest Helmet (leaves snarling mouth visible for Biting attacks!)
		local crown = makePart("EliteCrest", Vector3.new(1.38 * s, 0.44 * s, 1.42 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(head, crown, CFrame.new(0, 0.46 * s, 0.04 * s))
		local lHorn = makePart("EliteHornL", Vector3.new(0.18 * s, 0.52 * s, 0.20 * s), eyeColor, Enum.Material.Neon, model)
		local rHorn = makePart("EliteHornR", Vector3.new(0.18 * s, 0.52 * s, 0.20 * s), eyeColor, Enum.Material.Neon, model)
		weldDetail(head, lHorn, CFrame.new(-0.54 * s, 0.68 * s, -0.14 * s) * CFrame.Angles(math.rad(-22), 0, math.rad(20)))
		weldDetail(head, rHorn, CFrame.new(0.54 * s, 0.68 * s, -0.14 * s) * CFrame.Angles(math.rad(-22), 0, math.rad(-20)))
		skipHeadgear = true

	elseif costumeId == "VolatileBloater" then
		-- Stage 2 Explosive Infected: Swollen neon-orange/red volatile pustule sacs + glowing belly reactor + warning sparks
		local charred = Color3.fromRGB(72, 42, 34)
		local pustule = Color3.fromRGB(255, 114, 34)
		local hotCore = Color3.fromRGB(255, 58, 32)
		setOutfitColors(charred, Enum.Material.Slate, Color3.fromRGB(40, 30, 28), Enum.Material.Fabric, skinColor, Enum.Material.Slate)
		finalShirtColor = charred
		addBoots(Color3.fromRGB(32, 24, 24), Enum.Material.Metal)

		-- Swollen glowing belly & back bio-sacs (translucent neon spheres)
		local sacSpecs = {
			{ P = Vector3.new(0, -0.10, -0.58), Sz = 1.18, Col = pustule },
			{ P = Vector3.new(0.58, 0.34, -0.44), Sz = 0.72, Col = hotCore },
			{ P = Vector3.new(-0.56, 0.24, -0.42), Sz = 0.68, Col = pustule },
			{ P = Vector3.new(0.24, 0.36, 0.56), Sz = 0.92, Col = pustule },
			{ P = Vector3.new(-0.42, -0.18, 0.52), Sz = 0.80, Col = hotCore },
		}
		for idx, sc in ipairs(sacSpecs) do
			local sac = makePart("VolatileSac_" .. tostring(idx), Vector3.new(sc.Sz * s, sc.Sz * s, sc.Sz * s), sc.Col, Enum.Material.Neon, model)
			sac.Shape = Enum.PartType.Ball
			sac.Transparency = 0.14
			weldDetail(torso, sac, CFrame.new(sc.P * s))
			if idx == 1 then
				local pl = Instance.new("PointLight")
				pl.Color = pustule
				pl.Brightness = 1.9
				pl.Range = 16
				pl.Parent = sac
				local pe = Instance.new("ParticleEmitter")
				pe.Color = ColorSequence.new(pustule, hotCore)
				pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.26 * s), NumberSequenceKeypoint.new(1, 0) })
				pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
				pe.Lifetime = NumberRange.new(0.35, 0.65)
				pe.Rate = 12
				pe.Speed = NumberRange.new(1.5, 4.0)
				pe.SpreadAngle = Vector2.new(45, 45)
				pe.Parent = sac
			end
		end
		skipHeadgear = false

	elseif costumeId == "CorrosiveSpitter" then
		-- Stage 3 Toxic Infected: Acid-green dorsal venom pods, glowing cheek glands, toxic vapor aura
		local darkAcid = Color3.fromRGB(36, 56, 38)
		local acidNeon = Color3.fromRGB(115, 255, 72)
		setOutfitColors(darkAcid, Enum.Material.Fabric, Color3.fromRGB(28, 40, 30), Enum.Material.Fabric, skinColor, Enum.Material.Slate)
		finalShirtColor = darkAcid
		addBoots(Color3.fromRGB(26, 34, 28), Enum.Material.Metal, acidNeon)

		for idx, dy in ipairs({ 0.56, 0.04, -0.44 }) do
			for _, side in ipairs({ -0.46, 0.46 }) do
				local gland = makePart("VenomGland_" .. tostring(idx), Vector3.new(0.46 * s, 0.44 * s, 0.52 * s), acidNeon, Enum.Material.Neon, model)
				gland.Shape = Enum.PartType.Ball
				gland.Transparency = 0.12
				weldDetail(torso, gland, CFrame.new(side * s, dy * s, 0.52 * s))
			end
		end
		local jawSac = makePart("SpitterJawSac", Vector3.new(0.76 * s, 0.42 * s, 0.54 * s), acidNeon, Enum.Material.Neon, model)
		jawSac.Shape = Enum.PartType.Ball
		jawSac.Transparency = 0.18
		weldDetail(head, jawSac, CFrame.new(0, -0.46 * s, -0.34 * s))
		local pl = Instance.new("PointLight")
		pl.Color = acidNeon
		pl.Brightness = 1.6
		pl.Range = 14
		pl.Parent = jawSac
		local mist = Instance.new("ParticleEmitter")
		mist.Color = ColorSequence.new(acidNeon, Color3.fromRGB(58, 180, 48))
		mist.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35 * s), NumberSequenceKeypoint.new(1, 0.85 * s) })
		mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1) })
		mist.Lifetime = NumberRange.new(0.5, 0.9)
		mist.Rate = 10
		mist.Speed = NumberRange.new(0.8, 2.2)
		mist.Parent = jawSac
		skipHeadgear = true

	elseif costumeId == "BoneCharger" then
		-- Stage 3 Mutant Infected: Massive bone-plated spine ridge + oversized spiked right battering-ram arm!
		local fleshDark = Color3.fromRGB(54, 34, 38)
		local boneIvory = Color3.fromRGB(224, 214, 192)
		local amberGlow = Color3.fromRGB(255, 184, 48)
		setOutfitColors(fleshDark, Enum.Material.Slate, Color3.fromRGB(34, 26, 30), Enum.Material.Slate, fleshDark, Enum.Material.Slate)
		finalShirtColor = fleshDark
		addBoots(Color3.fromRGB(44, 38, 36), Enum.Material.Slate, boneIvory)

		-- Bone breastplate & jagged dorsal bone ridge
		local ribPlate = makePart("MutantBoneChest", Vector3.new(2.04 * s, 1.44 * s, 1.16 * s), boneIvory, Enum.Material.Limestone, model)
		weldDetail(torso, ribPlate, CFrame.new(0, 0.14 * s, -0.06 * s))
		for i = 1, 4 do
			local spike = makePart("BoneRidge_" .. tostring(i), Vector3.new(0.32 * s, 0.56 * s, 0.62 * s), boneIvory, Enum.Material.Limestone, model)
			weldDetail(torso, spike, CFrame.new(0, (0.76 - (i - 1) * 0.48) * s, 0.66 * s) * CFrame.Angles(math.rad(-26), 0, 0))
		end
		-- Oversized Asymmetric Spiked Right Battering-Ram Arm!
		local ramUpper = makePart("ChargerRamUpper", Vector3.new(1.38 * s, 1.24 * s, 1.38 * s), boneIvory, Enum.Material.Limestone, model)
		weldDetail(rUA, ramUpper, CFrame.new(0.24 * s, 0.08 * s, 0))
		local ramFist = makePart("ChargerRamFist", Vector3.new(1.52 * s, 1.38 * s, 1.52 * s), boneIvory, Enum.Material.Limestone, model)
		weldDetail(rLA, ramFist, CFrame.new(0.20 * s, -0.18 * s, -0.10 * s))
		for _, sy in ipairs({ -0.34, 0.18 }) do
			local horn = makePart("RamSpike", Vector3.new(0.28 * s, 0.28 * s, 0.68 * s), amberGlow, Enum.Material.Neon, model)
			weldDetail(rLA, horn, CFrame.new(0.38 * s, sy * s, -0.92 * s))
		end
		local browCrest = makePart("MutantBoneBrow", Vector3.new(1.42 * s, 0.42 * s, 1.46 * s), boneIvory, Enum.Material.Limestone, model)
		weldDetail(head, browCrest, CFrame.new(0, 0.46 * s, -0.06 * s))
		skipHeadgear = true

	elseif costumeId == "ButcherBoss" then
		-- WAVE 5 BOSS: THE BUTCHER ("Cleaver Juggernaut") — Blood apron, iron chains, furnace visor, giant 3D Meat Cleaver!
		local bloodApron = Color3.fromRGB(78, 24, 26)
		local forgedIron = Color3.fromRGB(42, 44, 48)
		local steelBlade = Color3.fromRGB(192, 198, 206)
		local furnaceGlow = Color3.fromRGB(255, 92, 44)
		setOutfitColors(Color3.fromRGB(54, 46, 44), Enum.Material.Fabric, Color3.fromRGB(32, 26, 28), Enum.Material.Fabric, skinColor, Enum.Material.Slate)
		finalShirtColor = bloodApron
		addBoots(forgedIron, Enum.Material.DiamondPlate, furnaceGlow)

		-- Thick blood-stained leather butcher apron & crossed iron chains
		local apron = makePart("ButcherApron", Vector3.new(1.86 * s, 2.38 * s, 0.22 * s), bloodApron, Enum.Material.Fabric, model)
		weldDetail(torso, apron, CFrame.new(0, -0.34 * s, -0.52 * s))
		for _, ang in ipairs({ 36, -36 }) do
			local chain = makePart("ButcherChain", Vector3.new(0.24 * s, 2.28 * s, 1.18 * s), forgedIron, Enum.Material.DiamondPlate, model)
			weldDetail(torso, chain, CFrame.new(0, 0.08 * s, 0) * CFrame.Angles(0, 0, math.rad(ang)))
		end
		-- Heavy spiked iron pauldrons
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local pad = makePart("ButcherPauldron", Vector3.new(1.18 * s, 0.62 * s, 1.20 * s), forgedIron, Enum.Material.DiamondPlate, model)
			weldDetail(ua, pad, CFrame.new(side * 0.12 * s, 0.34 * s, 0))
			local hook = makePart("ButcherHook", Vector3.new(0.18 * s, 0.56 * s, 0.22 * s), furnaceGlow, Enum.Material.Neon, model)
			weldDetail(ua, hook, CFrame.new(side * 0.48 * s, 0.72 * s, 0) * CFrame.Angles(0, 0, math.rad(-side * 20)))
		end
		-- GIANT 3D STEEL MEAT CLEAVER bolted to Right Forearm!
		local handle = makePart("CleaverHandle", Vector3.new(0.32 * s, 0.36 * s, 1.45 * s), Color3.fromRGB(88, 52, 32), Enum.Material.Wood, model)
		weldDetail(rLA, handle, CFrame.new(0, -0.48 * s, -0.55 * s))
		local blade = makePart("CleaverBlade", Vector3.new(0.16 * s, 1.24 * s, 2.55 * s), steelBlade, Enum.Material.Metal, model)
		weldDetail(rLA, blade, CFrame.new(0, -0.78 * s, -2.15 * s))
		local hotEdge = makePart("CleaverHotEdge", Vector3.new(0.18 * s, 0.20 * s, 2.58 * s), furnaceGlow, Enum.Material.Neon, model)
		weldDetail(rLA, hotEdge, CFrame.new(0, -1.34 * s, -2.15 * s))
		local cleaverLight = Instance.new("PointLight")
		cleaverLight.Color = furnaceGlow
		cleaverLight.Brightness = 2.2
		cleaverLight.Range = 20
		cleaverLight.Parent = hotEdge

		-- Iron Furnace Cage Helm with Glowing Orange Grill Slits
		local helm = makePart("ButcherHelm", Vector3.new(1.44 * s, 1.24 * s, 1.44 * s), forgedIron, Enum.Material.DiamondPlate, model)
		weldDetail(head, helm, CFrame.new(0, 0.12 * s, 0))
		local slit = makePart("ButcherVisor", Vector3.new(1.04 * s, 0.22 * s, 0.16 * s), furnaceGlow, Enum.Material.Neon, model)
		weldDetail(head, slit, CFrame.new(0, 0.18 * s, -0.72 * s))
		skipHeadgear = true

	elseif costumeId == "AbominationBoss" then
		-- WAVE 10 BOSS: THE ABOMINATION ("Mutated Bio-Horror") — 6 glowing toxic tumor pods, jagged dorsal ribs, dripping acid aura!
		local bioDark = Color3.fromRGB(34, 54, 34)
		local toxicNeon = Color3.fromRGB(115, 255, 72)
		setOutfitColors(bioDark, Enum.Material.Slate, Color3.fromRGB(24, 38, 24), Enum.Material.Slate, bioDark, Enum.Material.Slate)
		finalShirtColor = bioDark
		addBoots(Color3.fromRGB(26, 36, 26), Enum.Material.Slate, toxicNeon)

		local pods = {
			{ P = Vector3.new(0, 0.18, -0.56), Sz = 1.16 },
			{ P = Vector3.new(-0.74, 0.62, -0.34), Sz = 0.86 },
			{ P = Vector3.new(0.76, 0.56, -0.28), Sz = 0.92 },
			{ P = Vector3.new(-0.48, 0.52, 0.62), Sz = 0.98 },
			{ P = Vector3.new(0.52, 0.34, 0.66), Sz = 1.04 },
			{ P = Vector3.new(0, -0.34, 0.58), Sz = 0.88 },
		}
		for idx, pd in ipairs(pods) do
			local pod = makePart("AbomTumor_" .. tostring(idx), Vector3.new(pd.Sz * s, pd.Sz * s, pd.Sz * s), toxicNeon, Enum.Material.Neon, model)
			pod.Shape = Enum.PartType.Ball
			pod.Transparency = 0.14
			weldDetail(torso, pod, CFrame.new(pd.P * s))
			if idx == 1 then
				local pl = Instance.new("PointLight")
				pl.Color = toxicNeon
				pl.Brightness = 2.4
				pl.Range = 24
				pl.Parent = pod
				local aura = Instance.new("ParticleEmitter")
				aura.Color = ColorSequence.new(toxicNeon, Color3.fromRGB(48, 165, 42))
				aura.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55 * s), NumberSequenceKeypoint.new(1, 1.2 * s) })
				aura.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
				aura.Lifetime = NumberRange.new(0.65, 1.15)
				aura.Rate = 16
				aura.Speed = NumberRange.new(1.2, 3.2)
				aura.Parent = pod
			end
		end
		-- Oversized clawed toxic tendrils on forearms
		for _, side in ipairs({ -1, 1 }) do
			local la = (side < 0) and lLA or rLA
			for _, cx in ipairs({ -0.22, 0, 0.22 }) do
				local claw = makePart("AbomClaw", Vector3.new(0.14 * s, 0.72 * s, 0.18 * s), toxicNeon, Enum.Material.Neon, model)
				weldDetail(la, claw, CFrame.new(cx * s, -0.74 * s, -0.18 * s) * CFrame.Angles(math.rad(-18), 0, 0))
			end
		end
		skipHeadgear = false

	elseif costumeId == "WarlordBoss" then
		-- WAVE 15 BOSS: THE WARLORD ("Armored Undead Commander") — Obsidian-gold heavy plate, shoulder cannons & glowing RIOT ENERGY SHIELD!
		local obsidian = Color3.fromRGB(28, 30, 38)
		local goldTrim = Color3.fromRGB(246, 192, 56)
		local shieldCyan = Color3.fromRGB(72, 224, 255)
		setOutfitColors(obsidian, Enum.Material.DiamondPlate, Color3.fromRGB(22, 24, 30), Enum.Material.DiamondPlate, obsidian, Enum.Material.Metal)
		finalShirtColor = obsidian
		addBoots(obsidian, Enum.Material.DiamondPlate, goldTrim)

		local breast = makePart("WarlordBreastplate", Vector3.new(2.14 * s, 1.66 * s, 1.22 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(torso, breast, CFrame.new(0, 0.08 * s, 0))
		local emblem = makePart("WarlordEmblem", Vector3.new(0.86 * s, 0.86 * s, 0.22 * s), goldTrim, Enum.Material.Neon, model)
		weldDetail(torso, emblem, CFrame.new(0, 0.16 * s, -0.58 * s) * CFrame.Angles(0, 0, math.rad(45)))
		local wLight = Instance.new("PointLight")
		wLight.Color = goldTrim
		wLight.Brightness = 2.3
		wLight.Range = 22
		wLight.Parent = emblem

		-- Shoulder armor + twin artillery pods
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local pad = makePart("WarlordPauldron", Vector3.new(1.22 * s, 0.64 * s, 1.24 * s), goldTrim, Enum.Material.Metal, model)
			weldDetail(ua, pad, CFrame.new(side * 0.10 * s, 0.36 * s, 0))
			local pod = makePart("WarlordPod", Vector3.new(0.42 * s, 0.42 * s, 0.96 * s), obsidian, Enum.Material.DiamondPlate, model)
			weldDetail(torso, pod, CFrame.new(side * 0.86 * s, 1.02 * s, 0.36 * s))
		end

		-- HUGE PHYSICAL RIOT ENERGY SHIELD on Left Forearm!
		local shieldFrame = makePart("WarlordShieldFrame", Vector3.new(2.35 * s, 3.20 * s, 0.28 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(lLA, shieldFrame, CFrame.new(-0.52 * s, -0.10 * s, -0.82 * s))
		local shieldField = makePart("WarlordEnergyShield", Vector3.new(2.04 * s, 2.86 * s, 0.34 * s), shieldCyan, Enum.Material.ForceField, model)
		shieldField.Transparency = 0.35
		weldDetail(lLA, shieldField, CFrame.new(-0.52 * s, -0.10 * s, -0.86 * s))
		-- Heavy Warlord Commander Helmet + Crimson Tactical Visor
		local helm = makePart("WarlordHelm", Vector3.new(1.48 * s, 1.18 * s, 1.48 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(head, helm, CFrame.new(0, 0.16 * s, 0))
		local crest = makePart("WarlordCrest", Vector3.new(0.28 * s, 0.48 * s, 1.54 * s), goldTrim, Enum.Material.Neon, model)
		weldDetail(head, crest, CFrame.new(0, 0.84 * s, 0))
		local visor = makePart("WarlordVisor", Vector3.new(1.16 * s, 0.24 * s, 0.16 * s), Color3.fromRGB(255, 58, 72), Enum.Material.Neon, model)
		weldDetail(head, visor, CFrame.new(0, 0.22 * s, -0.74 * s))
		skipHeadgear = true

	elseif costumeId == "ApocalypseTitanBoss" then
		-- WAVE 20 FINAL BOSS: THE APOCALYPSE TITAN ("Sovereign of the End") — Colossal obsidian-crimson colossus, dorsal reactor wings & molten core!
		local obsidian = Color3.fromRGB(22, 16, 22)
		local crimsonNeon = Color3.fromRGB(255, 42, 78)
		local goldMetal = Color3.fromRGB(238, 178, 52)
		setOutfitColors(obsidian, Enum.Material.DiamondPlate, Color3.fromRGB(18, 12, 18), Enum.Material.DiamondPlate, obsidian, Enum.Material.Metal)
		finalShirtColor = obsidian
		addBoots(obsidian, Enum.Material.DiamondPlate, crimsonNeon)

		local breast = makePart("TitanChest", Vector3.new(2.24 * s, 1.76 * s, 1.28 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(torso, breast, CFrame.new(0, 0.10 * s, 0))
		local core = makePart("TitanMoltenCore", Vector3.new(0.96 * s, 0.96 * s, 0.34 * s), crimsonNeon, Enum.Material.Neon, model)
		core:SetAttribute("TitanEnragePart", true)
		weldDetail(torso, core, CFrame.new(0, 0.18 * s, -0.58 * s) * CFrame.Angles(0, 0, math.rad(45)))
		local tLight = Instance.new("PointLight")
		tLight.Color = crimsonNeon
		tLight.Brightness = 3.0
		tLight.Range = 30
		tLight.Parent = core
		local aura = Instance.new("ParticleEmitter")
		aura.Name = "TitanDreadAura"
		aura.Color = ColorSequence.new(crimsonNeon, goldMetal)
		aura.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.56 * s), NumberSequenceKeypoint.new(1, 0) })
		aura.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
		aura.Lifetime = NumberRange.new(0.65, 1.2)
		aura.Rate = 22
		aura.Speed = NumberRange.new(2.2, 5.2)
		aura.SpreadAngle = Vector2.new(45, 45)
		aura.Parent = core

		-- Blazing 6-Fin Dorsal Reactor Wings on Back!
		for _, side in ipairs({ -1, 1 }) do
			for fIdx = 1, 3 do
				local finLen = (2.15 - (fIdx - 1) * 0.42) * s
				local fin = makePart("TitanWingFin", Vector3.new(0.22 * s, finLen, 0.48 * s), crimsonNeon, Enum.Material.Neon, model)
				fin:SetAttribute("TitanEnragePart", true)
				local pitch = math.rad(-18 - fIdx * 10)
				local roll = math.rad(-side * (28 + fIdx * 16))
				weldDetail(torso, fin, CFrame.new(side * (0.72 + fIdx * 0.36) * s, (0.85 - (fIdx - 1) * 0.42) * s, 0.88 * s) * CFrame.Angles(pitch, 0, roll))
			end
			local ua = (side < 0) and lUA or rUA
			local la = (side < 0) and lLA or rLA
			local pad = makePart("TitanPauldron", Vector3.new(1.26 * s, 0.68 * s, 1.28 * s), obsidian, Enum.Material.DiamondPlate, model)
			weldDetail(ua, pad, CFrame.new(side * 0.12 * s, 0.36 * s, 0))
			local spike = makePart("TitanPauldronSpike", Vector3.new(0.28 * s, 0.86 * s, 0.28 * s), crimsonNeon, Enum.Material.Neon, model)
			spike:SetAttribute("TitanEnragePart", true)
			weldDetail(ua, spike, CFrame.new(side * 0.52 * s, 0.82 * s, 0) * CFrame.Angles(0, 0, math.rad(-side * 24)))
			local gaunt = makePart("TitanGauntlet", Vector3.new(0.92 * s, 0.78 * s, 0.92 * s), goldMetal, Enum.Material.Metal, model)
			weldDetail(la, gaunt, CFrame.new(0, -0.16 * s, 0))
		end

		-- Swept Sovereign Crown & Twin Giant Glowing Horns
		local crown = makePart("TitanCrown", Vector3.new(1.52 * s, 0.46 * s, 1.52 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(head, crown, CFrame.new(0, 0.48 * s, 0))
		for _, side in ipairs({ -1, 1 }) do
			local horn = makePart("TitanHorn", Vector3.new(0.28 * s, 1.18 * s, 0.28 * s), crimsonNeon, Enum.Material.Neon, model)
			horn:SetAttribute("TitanEnragePart", true)
			weldDetail(head, horn, CFrame.new(side * 0.66 * s, 0.96 * s, -0.14 * s) * CFrame.Angles(math.rad(-20), 0, math.rad(-side * 28)))
		end
		skipHeadgear = true

	elseif costumeId == "CryoStalker" then
		-- Stage 5 Cryo Infected: Glacial frost armor plates, shoulder ice shards & freezing mist!
		local frostSteel = Color3.fromRGB(48, 72, 92)
		local iceCyan = Color3.fromRGB(112, 240, 255)
		setOutfitColors(frostSteel, Enum.Material.Ice, Color3.fromRGB(32, 46, 62), Enum.Material.Ice, skinColor, Enum.Material.Ice)
		finalShirtColor = frostSteel
		addBoots(Color3.fromRGB(34, 52, 68), Enum.Material.Metal, iceCyan)
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local shard = makePart("CryoShard", Vector3.new(0.32 * s, 0.96 * s, 0.34 * s), iceCyan, Enum.Material.Neon, model)
			weldDetail(ua, shard, CFrame.new(side * 0.42 * s, 0.46 * s, 0) * CFrame.Angles(0, 0, math.rad(-side * 26)))
		end
		local core = makePart("CryoCore", Vector3.new(0.68 * s, 0.68 * s, 0.30 * s), iceCyan, Enum.Material.Neon, model)
		weldDetail(torso, core, CFrame.new(0, 0.14 * s, -0.46 * s))
		local pl = Instance.new("PointLight")
		pl.Color = iceCyan; pl.Brightness = 1.6; pl.Range = 14; pl.Parent = core
		skipHeadgear = true

	elseif costumeId == "VoidWraith" then
		-- Stage 5 Void Infected: Obsidian shroud, glowing violet plasma ribs & phase halo!
		local voidDark = Color3.fromRGB(28, 18, 44)
		local voidViolet = Color3.fromRGB(204, 86, 255)
		setOutfitColors(voidDark, Enum.Material.Glass, Color3.fromRGB(20, 14, 32), Enum.Material.Glass, voidDark, Enum.Material.Glass)
		finalShirtColor = voidDark
		addBoots(voidDark, Enum.Material.Metal, voidViolet)
		for i = 1, 3 do
			local rib = makePart("VoidRib_" .. tostring(i), Vector3.new(1.78 * s, 0.14 * s, 1.14 * s), voidViolet, Enum.Material.Neon, model)
			weldDetail(torso, rib, CFrame.new(0, (0.48 - (i - 1) * 0.42) * s, 0))
		end
		local crest = makePart("VoidHood", Vector3.new(1.42 * s, 0.48 * s, 1.44 * s), voidDark, Enum.Material.DiamondPlate, model)
		weldDetail(head, crest, CFrame.new(0, 0.46 * s, 0.04 * s))
		local pl = Instance.new("PointLight")
		pl.Color = voidViolet; pl.Brightness = 1.8; pl.Range = 16; pl.Parent = torso
		skipHeadgear = true

	elseif costumeId == "OmegaOverlordBoss" then
		-- WAVE 25 MEGA-BOSS: THE OMEGA OVERLORD (Extinction Sovereign) — Obsidian armor, cyan/violet singularity core, crown & plasma blades!
		local obsidian = Color3.fromRGB(18, 14, 28)
		local voidViolet = Color3.fromRGB(204, 86, 255)
		local hyperCyan = Color3.fromRGB(88, 244, 255)
		setOutfitColors(obsidian, Enum.Material.DiamondPlate, Color3.fromRGB(16, 12, 24), Enum.Material.DiamondPlate, obsidian, Enum.Material.Metal)
		finalShirtColor = obsidian
		addBoots(obsidian, Enum.Material.DiamondPlate, hyperCyan)

		local singCore = makePart("OmegaSingularity", Vector3.new(1.12 * s, 1.12 * s, 0.52 * s), hyperCyan, Enum.Material.Neon, model)
		singCore.Shape = Enum.PartType.Ball
		singCore:SetAttribute("TitanEnragePart", true)
		weldDetail(torso, singCore, CFrame.new(0, 0.14 * s, -0.52 * s))
		local pl = Instance.new("PointLight")
		pl.Color = voidViolet; pl.Brightness = 3.2; pl.Range = 28; pl.Parent = singCore

		-- 6-Prong Sovereign Void Halo behind back + Twin Plasma Blades on forearms!
		for _, side in ipairs({ -1, 1 }) do
			for fIdx = 1, 3 do
				local spire = makePart("OmegaSpire", Vector3.new(0.24 * s, (2.35 - (fIdx - 1) * 0.36) * s, 0.44 * s), (fIdx == 2) and hyperCyan or voidViolet, Enum.Material.Neon, model)
				spire:SetAttribute("TitanEnragePart", true)
				weldDetail(torso, spire, CFrame.new(side * (0.78 + fIdx * 0.38) * s, (0.95 - (fIdx - 1) * 0.38) * s, 0.90 * s) * CFrame.Angles(math.rad(-18 - fIdx * 8), 0, math.rad(-side * (24 + fIdx * 16))))
			end
			local la = (side < 0) and lLA or rLA
			local blade = makePart("OmegaPlasmaBlade", Vector3.new(0.22 * s, 0.42 * s, 2.65 * s), (side > 0) and hyperCyan or voidViolet, Enum.Material.Neon, model)
			blade:SetAttribute("TitanEnragePart", true)
			weldDetail(la, blade, CFrame.new(0, -0.45 * s, -1.65 * s))
		end

		local crown = makePart("OmegaCrown", Vector3.new(1.56 * s, 0.48 * s, 1.56 * s), obsidian, Enum.Material.DiamondPlate, model)
		weldDetail(head, crown, CFrame.new(0, 0.50 * s, 0))
		for _, side in ipairs({ -1, 1 }) do
			local horn = makePart("OmegaHorn", Vector3.new(0.28 * s, 1.32 * s, 0.28 * s), hyperCyan, Enum.Material.Neon, model)
			horn:SetAttribute("TitanEnragePart", true)
			weldDetail(head, horn, CFrame.new(side * 0.68 * s, 1.02 * s, -0.14 * s) * CFrame.Angles(math.rad(-22), 0, math.rad(-side * 26)))
		end
		skipHeadgear = true

	elseif costumeId == "PyroJuggernaut" then
		-- Stage 6 Inferno Siege Juggernaut: Scorched basalt heavy armor + incandescent magma shoulder vents & furnace core!
		local basalt = Color3.fromRGB(36, 22, 20)
		local magma = Color3.fromRGB(255, 118, 32)
		setOutfitColors(basalt, Enum.Material.Basalt, Color3.fromRGB(26, 16, 14), Enum.Material.Basalt, Color3.fromRGB(58, 32, 24), Enum.Material.Basalt)
		finalShirtColor = basalt
		addBoots(basalt, Enum.Material.Metal, magma)
		local furnace = makePart("MagmaFurnace", Vector3.new(0.95 * s, 0.78 * s, 0.36 * s), magma, Enum.Material.Neon, model)
		weldDetail(torso, furnace, CFrame.new(0, 0.14 * s, -0.48 * s))
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local vent = makePart("MagmaVent", Vector3.new(0.56 * s, 0.56 * s, 0.56 * s), magma, Enum.Material.Neon, model)
			weldDetail(ua, vent, CFrame.new(side * 0.42 * s, 0.36 * s, 0))
		end
		local pl = Instance.new("PointLight")
		pl.Color = magma; pl.Brightness = 2.0; pl.Range = 18; pl.Parent = furnace
		skipHeadgear = true

	elseif costumeId == "AetherSentinel" then
		-- Stage 6 Aether Shield Sentinel: Deep naval cobalt armor + floating cyan-gold energy halo!
		local navy = Color3.fromRGB(24, 34, 52)
		local aether = Color3.fromRGB(92, 236, 255)
		local gold = Color3.fromRGB(255, 212, 72)
		setOutfitColors(navy, Enum.Material.DiamondPlate, Color3.fromRGB(18, 26, 42), Enum.Material.Metal, Color3.fromRGB(58, 72, 94), Enum.Material.Metal)
		finalShirtColor = navy
		addBoots(navy, Enum.Material.Metal, aether)
		local halo = makePart("AetherHalo", Vector3.new(1.85 * s, 0.16 * s, 1.85 * s), aether, Enum.Material.Neon, model)
		weldDetail(torso, halo, CFrame.new(0, 1.25 * s, 0.42 * s) * CFrame.Angles(math.rad(16), 0, 0))
		local crest = makePart("AetherCore", Vector3.new(0.62 * s, 0.62 * s, 0.32 * s), gold, Enum.Material.Neon, model)
		weldDetail(torso, crest, CFrame.new(0, 0.18 * s, -0.48 * s))
		local pl = Instance.new("PointLight")
		pl.Color = aether; pl.Brightness = 1.9; pl.Range = 18; pl.Parent = halo
		skipHeadgear = true

	elseif costumeId == "SingularityEmperorBoss" then
		-- WAVE 30 ULTIMATE BOSS: THE SINGULARITY EMPEROR — Gilded obsidian colossus, dual sovereign rings, solar-void glaives & imperial crown!
		local obsidian = Color3.fromRGB(16, 12, 24)
		local gold = Color3.fromRGB(255, 206, 56)
		local crimson = Color3.fromRGB(255, 58, 92)
		local cyan = Color3.fromRGB(88, 244, 255)
		setOutfitColors(obsidian, Enum.Material.DiamondPlate, Color3.fromRGB(14, 10, 20), Enum.Material.DiamondPlate, obsidian, Enum.Material.Metal)
		finalShirtColor = obsidian
		addBoots(obsidian, Enum.Material.DiamondPlate, gold)

		local heart = makePart("SingularityHeart", Vector3.new(1.26 * s, 1.26 * s, 0.56 * s), gold, Enum.Material.Neon, model)
		heart.Shape = Enum.PartType.Ball
		heart:SetAttribute("TitanEnragePart", true)
		weldDetail(torso, heart, CFrame.new(0, 0.16 * s, -0.56 * s))
		local pl = Instance.new("PointLight")
		pl.Color = gold; pl.Brightness = 3.8; pl.Range = 34; pl.Parent = heart

		for _, side in ipairs({ -1, 1 }) do
			for fIdx = 1, 4 do
				local wingCol = (fIdx % 2 == 1) and gold or ((side > 0) and cyan or crimson)
				local wing = makePart("ImperialWing", Vector3.new(0.24 * s, (2.65 - (fIdx - 1) * 0.34) * s, 0.46 * s), wingCol, Enum.Material.Neon, model)
				wing:SetAttribute("TitanEnragePart", true)
				weldDetail(torso, wing, CFrame.new(side * (0.82 + fIdx * 0.38) * s, (1.15 - (fIdx - 1) * 0.36) * s, 0.96 * s) * CFrame.Angles(math.rad(-16 - fIdx * 7), 0, math.rad(-side * (22 + fIdx * 14))))
			end
			local la = (side < 0) and lLA or rLA
			local glaive = makePart("EmperorGlaive", Vector3.new(0.24 * s, 0.46 * s, 3.05 * s), (side > 0) and gold or crimson, Enum.Material.Neon, model)
			glaive:SetAttribute("TitanEnragePart", true)
			weldDetail(la, glaive, CFrame.new(0, -0.46 * s, -1.85 * s))
		end

		local crown = makePart("ImperialCrown", Vector3.new(1.66 * s, 0.54 * s, 1.66 * s), gold, Enum.Material.Metal, model)
		weldDetail(head, crown, CFrame.new(0, 0.52 * s, 0))
		for _, side in ipairs({ -1, 1 }) do
			local spire = makePart("CrownSpire", Vector3.new(0.28 * s, 1.48 * s, 0.28 * s), (side > 0) and cyan or crimson, Enum.Material.Neon, model)
			spire:SetAttribute("TitanEnragePart", true)
			weldDetail(head, spire, CFrame.new(side * 0.72 * s, 1.08 * s, -0.14 * s) * CFrame.Angles(math.rad(-20), 0, math.rad(-side * 24)))
		end
		skipHeadgear = true

	elseif costumeId == "AbyssalSovereignBoss" then
		-- WAVE 35 OMEGA HORIZON BOSS: THE ABYSSAL SOVEREIGN — Forged obsidian-steel siege colossus, twin shoulder artillery pods, molten-brass siege armor, spiked iron crown & dual gauntlets!
		local obsidianIron = Color3.fromRGB(22, 20, 24)
		local forgedBronze = Color3.fromRGB(162, 118, 56)
		local emberAmber = Color3.fromRGB(238, 152, 54)
		local oxidizedCrimson = Color3.fromRGB(186, 56, 52)
		setOutfitColors(obsidianIron, Enum.Material.DiamondPlate, Color3.fromRGB(18, 16, 20), Enum.Material.DiamondPlate, obsidianIron, Enum.Material.Metal)
		finalShirtColor = obsidianIron
		addBoots(obsidianIron, Enum.Material.DiamondPlate, forgedBronze)

		-- Armored Siege Furnace Reactor on Chest
		local furnaceFrame = makePart("SovereignChestFrame", Vector3.new(2.08 * s, 1.62 * s, 1.24 * s), forgedBronze, Enum.Material.DiamondPlate, model)
		weldDetail(torso, furnaceFrame, CFrame.new(0, 0.08 * s, 0))
		local reactor = makePart("AbyssalCore", Vector3.new(1.16 * s, 1.16 * s, 0.48 * s), emberAmber, Enum.Material.Neon, model)
		reactor.Shape = Enum.PartType.Ball
		reactor:SetAttribute("TitanEnragePart", true)
		weldDetail(torso, reactor, CFrame.new(0, 0.16 * s, -0.58 * s))
		local pl = Instance.new("PointLight")
		pl.Color = emberAmber; pl.Brightness = 3.6; pl.Range = 36; pl.Parent = reactor

		-- Twin Shoulder Siege Pods + Armored Pauldrons + Heavy Siege Gauntlets
		for _, side in ipairs({ -1, 1 }) do
			local ua = (side < 0) and lUA or rUA
			local la = (side < 0) and lLA or rLA
			local pauldron = makePart("SovereignPauldron", Vector3.new(1.24 * s, 0.68 * s, 1.28 * s), forgedBronze, Enum.Material.DiamondPlate, model)
			weldDetail(ua, pauldron, CFrame.new(side * 0.12 * s, 0.34 * s, 0))
			local pod = makePart("ArtilleryPod", Vector3.new(0.76 * s, 0.92 * s, 1.38 * s), obsidianIron, Enum.Material.Metal, model)
			weldDetail(torso, pod, CFrame.new(side * 1.18 * s, 1.12 * s, 0.34 * s))
			local podVents = makePart("ArtilleryVent", Vector3.new(0.54 * s, 0.54 * s, 0.24 * s), (side > 0) and emberAmber or oxidizedCrimson, Enum.Material.Neon, model)
			podVents:SetAttribute("TitanEnragePart", true)
			weldDetail(pod, podVents, CFrame.new(0, 0, -0.70 * s))
			local gauntlet = makePart("SiegeGauntlet", Vector3.new(1.06 * s, 1.18 * s, 1.12 * s), forgedBronze, Enum.Material.DiamondPlate, model)
			weldDetail(la, gauntlet, CFrame.new(0, -0.20 * s, -0.08 * s))
			local edge = makePart("GauntletEdge", Vector3.new(0.28 * s, 0.48 * s, 2.75 * s), emberAmber, Enum.Material.Neon, model)
			edge:SetAttribute("TitanEnragePart", true)
			weldDetail(la, edge, CFrame.new(0, -0.44 * s, -1.72 * s))
		end

		-- Forged Iron War-Helm + Spiked Sovereign Crown + Glowing Amber Visor
		local helm = makePart("SovereignHelm", Vector3.new(1.62 * s, 1.34 * s, 1.64 * s), obsidianIron, Enum.Material.DiamondPlate, model)
		weldDetail(head, helm, CFrame.new(0, 0.14 * s, 0.04 * s))
		local visor = makePart("SovereignVisor", Vector3.new(1.28 * s, 0.24 * s, 0.14 * s), emberAmber, Enum.Material.Neon, model)
		visor:SetAttribute("TitanEnragePart", true)
		weldDetail(head, visor, CFrame.new(0, 0.16 * s, -0.80 * s))
		for _, sx in ipairs({ -0.66, 0, 0.66 }) do
			local spike = makePart("IronCrownSpike", Vector3.new(0.24 * s, (sx == 0 and 1.36 or 1.08) * s, 0.24 * s), forgedBronze, Enum.Material.Metal, model)
			weldDetail(head, spike, CFrame.new(sx * s, 0.98 * s, -0.10 * s) * CFrame.Angles(math.rad(-14), 0, math.rad(-sx * 22)))
		end
		skipHeadgear = true

	else
		-- StreetHoodie: Infected Civilian Survivor with 4 hoodie colorways, 3D bunched hood collar, drawstrings & front pocket
		local hoodieCol = pickRandom({
			Color3.fromRGB(132, 44, 48), -- Worn Crimson
			Color3.fromRGB(48, 72, 114), -- Faded Cobalt
			Color3.fromRGB(168, 126, 44), -- Grimy Mustard
			Color3.fromRGB(64, 68, 74), -- Charcoal Street
		})
		local jeansCol = pickRandom({ Color3.fromRGB(44, 58, 82), Color3.fromRGB(42, 44, 48), Color3.fromRGB(58, 54, 46) })
		local darkerHoodie = Color3.new(
			math.clamp(hoodieCol.R * 0.76, 0, 1),
			math.clamp(hoodieCol.G * 0.76, 0, 1),
			math.clamp(hoodieCol.B * 0.76, 0, 1)
		)
		setOutfitColors(hoodieCol, Enum.Material.Fabric, jeansCol, Enum.Material.Fabric)
		finalShirtColor = hoodieCol
		addTornSleeveCuffs(darkerHoodie, Enum.Material.Fabric)
		addBoots(Color3.fromRGB(36, 36, 40), Enum.Material.Fabric, Color3.fromRGB(206, 204, 198))

		-- Bunched 3D Hoodie Collar + Kangaroo Front Pocket + White Drawstrings + Weathered Grime Tear
		local hoodCollar = makePart("HoodieCollar", Vector3.new(1.52 * s, 0.34 * s, 1.18 * s), darkerHoodie, Enum.Material.Fabric, model)
		weldDetail(torso, hoodCollar, CFrame.new(0, 0.86 * s, 0.14 * s))
		local pocket = makePart("HoodiePocket", Vector3.new(1.32 * s, 0.46 * s, 0.14 * s), darkerHoodie, Enum.Material.Fabric, model)
		weldDetail(torso, pocket, CFrame.new(0, -0.52 * s, -0.50 * s))
		for _, dx in ipairs({ -0.22, 0.22 }) do
			local cord = makePart("Drawstring", Vector3.new(0.06 * s, 0.56 * s, 0.05 * s), Color3.fromRGB(218, 214, 204), Enum.Material.Fabric, model)
			weldDetail(torso, cord, CFrame.new(dx * s, 0.48 * s, -0.52 * s))
		end
		local belt = makePart("Belt", Vector3.new(1.94 * s, 0.20 * s, 1.02 * s), Color3.fromRGB(38, 32, 28), Enum.Material.Fabric, model)
		weldDetail(torso, belt, CFrame.new(0, -0.86 * s, 0))
		local tear = makePart("ChestTear", Vector3.new(0.58 * s, 0.44 * s, 0.06 * s), Color3.fromRGB(76, 24, 26), Enum.Material.Fabric, model)
		weldDetail(torso, tear, CFrame.new((math.random() > 0.5 and 0.38 or -0.38) * s, 0.10 * s, -0.51 * s) * CFrame.Angles(0, 0, math.rad(math.random(-22, 22))))
		skipHeadgear = false
	end

	return costumeId, finalShirtColor, skipHeadgear
end

local function buildZombieRig(zombieType: string, wave: number, spawnCFrame: CFrame): (Model, ActiveZombie)
	local cfg = GameConfig.Zombies[zombieType] or GameConfig.Zombies.Walker
	local waveStats = GameConfig.GetZombieStatsForWave(zombieType, wave)
	local isBoss = isBossType(zombieType)
	local sizeJitter = isBoss and 1.0 or (0.94 + math.random() * 0.12)
	local s = (cfg.Scale :: number) * sizeJitter
	local maxHP = waveStats.MaxHealth

	local baseSkin = pickRandom(cfg.SkinPalette)
	-- Subtle per-zombie undead skin variation (pale decay, bruised olive, ashen rot)
	local skinTint = 0.88 + math.random() * 0.24
	local skinColor = Color3.new(
		math.clamp(baseSkin.R * skinTint, 0.12, 0.82),
		math.clamp(baseSkin.G * (skinTint + (math.random() - 0.5) * 0.08), 0.14, 0.84),
		math.clamp(baseSkin.B * skinTint, 0.12, 0.80)
	)
	local shirtColor = pickRandom(cfg.ShirtPalette)
	local pantsColor = pickRandom(cfg.PantsPalette)
	local walkStyle = math.random(1, 3)

	local model = Instance.new("Model")
	model.Name = cfg.Name
	model:SetAttribute("IsZombie", true)
	model:SetAttribute("IsBoss", isBoss)
	model:SetAttribute("ZombieType", zombieType)
	model:SetAttribute("WaveNumber", wave)
	model:SetAttribute("CoinReward", waveStats.CoinReward)
	model:SetAttribute("StructureDamage", waveStats.StructureDamage)
	model:SetAttribute("DamageResistance", waveStats.DamageResistance)
	model:SetAttribute("AIState", "Walk")
	model:SetAttribute("WalkStyle", walkStyle)

	local root = makePart("HumanoidRootPart", Vector3.new(1.9 * s, 1.95 * s, 1.0 * s), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, model)
	root.Transparency = 1
	root.CanCollide = true
	root.CanQuery = false
	root.Massless = false
	root.CFrame = spawnCFrame

	-- Torso + Head (pre-positioned cleanly at spawnCFrame so zero parts ever originate at world (0,0,0))
	local torso = makePart("Torso", Vector3.new(1.9 * s, 1.95 * s, 0.98 * s), shirtColor, Enum.Material.SmoothPlastic, model)
	torso.CFrame = spawnCFrame
	local head = makePart("Head", Vector3.new(1.22 * s, 1.22 * s, 1.22 * s), skinColor, Enum.Material.SmoothPlastic, model)
	head.CFrame = spawnCFrame * CFrame.new(0, 1.58 * s, 0)

	-- 2-Segment Articulated Arms (sleeved upper arms + exposed rotting forearms)
	local lUpperArm = makePart("LeftUpperArm", Vector3.new(0.76 * s, 1.02 * s, 0.76 * s), shirtColor, Enum.Material.SmoothPlastic, model)
	lUpperArm.CFrame = spawnCFrame * CFrame.new(-1.34 * s, 0.36 * s, 0)
	local lLowerArm = makePart("LeftLowerArm", Vector3.new(0.68 * s, 0.98 * s, 0.68 * s), skinColor, Enum.Material.SmoothPlastic, model)
	lLowerArm.CFrame = spawnCFrame * CFrame.new(-1.34 * s, -0.58 * s, 0)
	local rUpperArm = makePart("RightUpperArm", Vector3.new(0.76 * s, 1.02 * s, 0.76 * s), shirtColor, Enum.Material.SmoothPlastic, model)
	rUpperArm.CFrame = spawnCFrame * CFrame.new(1.34 * s, 0.36 * s, 0)
	local rLowerArm = makePart("RightLowerArm", Vector3.new(0.68 * s, 0.98 * s, 0.68 * s), skinColor, Enum.Material.SmoothPlastic, model)
	rLowerArm.CFrame = spawnCFrame * CFrame.new(1.34 * s, -0.58 * s, 0)

	-- 2-Segment Articulated Legs (tattered pants + shins/boots)
	local lUpperLeg = makePart("LeftUpperLeg", Vector3.new(0.84 * s, 1.02 * s, 0.84 * s), pantsColor, Enum.Material.SmoothPlastic, model)
	lUpperLeg.CFrame = spawnCFrame * CFrame.new(-0.48 * s, -1.48 * s, 0)
	local lLowerLeg = makePart("LeftLowerLeg", Vector3.new(0.78 * s, 1.02 * s, 0.80 * s), pantsColor, Enum.Material.SmoothPlastic, model)
	lLowerLeg.CFrame = spawnCFrame * CFrame.new(-0.48 * s, -2.48 * s, 0)
	local rUpperLeg = makePart("RightUpperLeg", Vector3.new(0.84 * s, 1.02 * s, 0.84 * s), pantsColor, Enum.Material.SmoothPlastic, model)
	rUpperLeg.CFrame = spawnCFrame * CFrame.new(0.48 * s, -1.48 * s, 0)
	local rLowerLeg = makePart("RightLowerLeg", Vector3.new(0.78 * s, 1.02 * s, 0.80 * s), pantsColor, Enum.Material.SmoothPlastic, model)
	rLowerLeg.CFrame = spawnCFrame * CFrame.new(0.48 * s, -2.48 * s, 0)

	-- Apply distinct 3D zombie skin & costume before head features so headgear never overlaps
	local rigParts: ZombieRigParts = {
		Torso = torso,
		Head = head,
		LeftUpperArm = lUpperArm,
		LeftLowerArm = lLowerArm,
		RightUpperArm = rUpperArm,
		RightLowerArm = rLowerArm,
		LeftUpperLeg = lUpperLeg,
		LeftLowerLeg = lLowerLeg,
		RightUpperLeg = rUpperLeg,
		RightLowerLeg = rLowerLeg,
	}
	local costumeId, finalShirtColor, skipHeadgear = applyZombieCostume(model, zombieType, s, skinColor, cfg.EyeColor, rigParts)
	shirtColor = finalShirtColor
	model:SetAttribute("CostumeId", costumeId)

	-- Sculpt head shape, face decal, eyes, brows, teeth, wounds, and optional headgear
	local mouthPart = buildZombieHeadFeatures(model, head, zombieType, skinColor, cfg.EyeColor, s, skipHeadgear)
	local mouthBaseSize = mouthPart.Size

	-- Articulated Motor6D Joints (10 joints for organic head/torso/arm/elbow/leg/knee motion)
	local restC0: RestC0Set = {
		RootJoint = CFrame.new(0, 0, 0),
		Neck = CFrame.new(0, 0.98 * s, 0),
		LeftShoulder = CFrame.new(-1.34 * s, 0.74 * s, 0),
		RightShoulder = CFrame.new(1.34 * s, 0.74 * s, 0),
		LeftElbow = CFrame.new(0, -0.48 * s, 0),
		RightElbow = CFrame.new(0, -0.48 * s, 0),
		LeftHip = CFrame.new(-0.48 * s, -0.98 * s, 0),
		RightHip = CFrame.new(0.48 * s, -0.98 * s, 0),
		LeftKnee = CFrame.new(0, -0.50 * s, 0),
		RightKnee = CFrame.new(0, -0.50 * s, 0),
	}

	local motors: JointSet = {
		RootJoint = makeMotor("RootJoint", root, torso, restC0.RootJoint, CFrame.new(0, 0, 0)),
		Neck = makeMotor("Neck", torso, head, restC0.Neck, CFrame.new(0, -0.60 * s, 0)),
		LeftShoulder = makeMotor("LeftShoulder", torso, lUpperArm, restC0.LeftShoulder, CFrame.new(0, 0.38 * s, 0)),
		RightShoulder = makeMotor("RightShoulder", torso, rUpperArm, restC0.RightShoulder, CFrame.new(0, 0.38 * s, 0)),
		LeftElbow = makeMotor("LeftElbow", lUpperArm, lLowerArm, restC0.LeftElbow, CFrame.new(0, 0.46 * s, 0)),
		RightElbow = makeMotor("RightElbow", rUpperArm, rLowerArm, restC0.RightElbow, CFrame.new(0, 0.46 * s, 0)),
		LeftHip = makeMotor("LeftHip", torso, lUpperLeg, restC0.LeftHip, CFrame.new(0, 0.50 * s, 0)),
		RightHip = makeMotor("RightHip", torso, rUpperLeg, restC0.RightHip, CFrame.new(0, 0.50 * s, 0)),
		LeftKnee = makeMotor("LeftKnee", lUpperLeg, lLowerLeg, restC0.LeftKnee, CFrame.new(0, 0.50 * s, 0)),
		RightKnee = makeMotor("RightKnee", rUpperLeg, rLowerLeg, restC0.RightKnee, CFrame.new(0, 0.50 * s, 0)),
	}

	-- Humanoid with exact HipHeight matching the 2-segment legs (2.04 * s)
	local speedJitter = 0.94 + math.random() * 0.12
	local scaledWalkSpeed = waveStats.WalkSpeed * speedJitter
	local scaledChaseSpeed = waveStats.ChaseSpeed * speedJitter
	local animJitter = 0.90 + math.random() * 0.22

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.AutomaticScalingEnabled = false
	humanoid.HipHeight = 2.04 * s
	humanoid.MaxHealth = maxHP
	humanoid.Health = maxHP
	humanoid.WalkSpeed = scaledWalkSpeed
	humanoid.JumpPower = 48
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = model

	model.PrimaryPart = root
	local fill = createHealthBar(head, cfg.Name, zombieType, s)

	-- Positional ambient groan emitter in the head (longer audible reach for Elite/Boss)
	local groanSound = Instance.new("Sound")
	groanSound.Name = "ZombieGroan"
	groanSound.RollOffMode = Enum.RollOffMode.InverseTapered
	groanSound.RollOffMaxDistance = (zombieType == "Boss" and 110) or (zombieType == "Elite" and 85) or 58
	groanSound.RollOffMinDistance = 5
	groanSound.Parent = head

	model.Parent = zombiesFolder or ensureZombiesFolder()

	-- Server owns zombie physics cleanly for multiplayer consistency
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			pcall(function()
				desc:SetNetworkOwner(nil)
			end)
		end
	end

	local shieldPartRef = model:FindFirstChild("WarlordEnergyShield")
	local enrageList: { BasePart } = {}
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") and desc:GetAttribute("TitanEnragePart") == true then
			table.insert(enrageList, desc)
		end
	end

	local now = os.clock()
	local record: ActiveZombie = {
		Model = model,
		Humanoid = humanoid,
		RootPart = root,
		Torso = torso,
		Head = head,
		ZombieType = zombieType,
		CostumeId = costumeId,
		Config = cfg,
		Wave = wave,
		Scale = s,
		SkinColor = skinColor,
		ShirtColor = shirtColor,

		WalkSpeed = scaledWalkSpeed,
		ChaseSpeed = scaledChaseSpeed,
		StructureDamage = waveStats.StructureDamage,
		AttackCooldown = waveStats.AttackCooldown,
		DamageResistance = waveStats.DamageResistance,
		StaggerResist = waveStats.StaggerResist,
		AttackDurationScale = waveStats.AttackDurationScale,
		DetectRange = waveStats.DetectRange,
		LoseRange = waveStats.LoseRange,
		CoinReward = waveStats.CoinReward,
		BlackCoinReward = waveStats.BlackCoinReward or 0,

		AIState = "Walk",
		IsBoss = isBoss,
		IsBossMinion = false,
		IsAmbientStray = false,
		HomePos = root.Position,
		PatrolRadius = 30,
		GateWaypoint = Vector3.new(0, 3, 0),
		SpawnSide = "North",
		HasEnteredCourtyard = false,
		ChasingPlayer = nil,
		Waypoints = {},
		WaypointIndex = 1,
		LastPathComputeAt = 0,
		PathComputing = false,
		LastPos = root.Position,
		StuckTimer = 0,

		NextAbilityAt = now + (isBoss and 4.5 or 3.5),
		ShieldPhaseUntil = 0,
		ChargeUntil = 0,
		ChargeDir = Vector3.new(0, 0, -1),
		Phase2Triggered = false,
		Rally65Done = false,
		Rally30Done = false,
		AbilityWarning = "",
		AbilityWarningUntil = 0,
		ShieldPart = (shieldPartRef and shieldPartRef:IsA("BasePart")) and shieldPartRef or nil,
		EnrageParts = (#enrageList > 0) and enrageList or nil,

		AttackInProgress = false,
		AttackHitApplied = false,
		AttackStartedAt = 0,
		AttackDuration = BASE_ATTACK_DURATION * waveStats.AttackDurationScale,
		AttackStrikeTime = BASE_ATTACK_DURATION * waveStats.AttackDurationScale * ATTACK_STRIKE_RATIO,
		AttackStyle = 1,
		AttackSide = 1,
		AttackTargetType = "Core",
		AttackTargetPlayer = nil,
		AttackTargetSide = nil,
		AttackTargetPos = nil,
		NextAttackAllowedAt = 0,

		HitReactUntil = 0,
		HitReactDir = 1,
		LimpSide = (math.random() > 0.5) and 1 or -1,
		WalkStyle = walkStyle,
		AnimSpeedJitter = animJitter,
		HeadTiltBias = math.rad(math.random(-15, 15)),
		InstabilityOffset = math.random() * math.pi * 2,
		MoveBlend = 0,
		ChaseBlend = 0,
		NextTwitchAt = now + 1.4 + math.random() * 2.5,
		TwitchEndAt = 0,
		TwitchDir = 1,
		WalkPhase = math.random() * math.pi * 2,
		IdlePhase = math.random() * math.pi * 2,
		NextGroanAt = now + 2 + math.random() * 4,
		GroanSound = groanSound,
		MouthPart = mouthPart,
		MouthBaseSize = mouthBaseSize,

		Motors = motors,
		RestC0 = restC0,
		HealthBarFill = fill,
		Dead = false,
	}

	return model, record
end

-- Positional zombie groan from the head; pitch-shifted by archetype so Elites/Brutes/Bosses sound truly menacing
local function playZombieGroan(z: ActiveZombie, aggressive: boolean)
	local sound = z.GroanSound
	if not sound or not sound.Parent or z.Dead then
		return
	end
	local pool = GameConfig.ZombieGroanSounds
	if #pool == 0 then
		return
	end
	local groan = pool[math.random(1, #pool)]
	local speed = groan.MinSpeed + math.random() * (groan.MaxSpeed - groan.MinSpeed)
	if z.IsBoss then
		speed *= 0.62
	elseif z.ZombieType == "Brute" or z.ZombieType == "Mutant" then
		speed *= 0.74
	elseif z.ZombieType == "Elite" then
		speed *= 0.80
	elseif z.ZombieType == "Strong" or z.ZombieType == "Explosive" then
		speed *= 0.86
	elseif z.ZombieType == "Runner" or z.ZombieType == "Toxic" then
		speed *= 1.12
	end
	if aggressive then
		speed = math.clamp(speed * 1.09, 0.52, 1.38)
	end
	local volMult = (z.IsBoss and 1.65) or (z.ZombieType == "Elite" and 1.48) or ((z.ZombieType == "Brute" or z.ZombieType == "Mutant") and 1.25) or 1.0
	sound.SoundId = groan.SoundId
	sound.Volume = math.min(1.6, groan.Volume * volMult * (aggressive and 1.30 or 1.0))
	sound.PlaybackSpeed = speed
	sound:Play()
end

local function setAIState(z: ActiveZombie, newState: string)
	if z.AIState == newState then
		return
	end
	z.AIState = newState
	if z.Model.Parent then
		z.Model:SetAttribute("AIState", newState)
	end
	-- Aggressive snarl the moment the zombie locks onto a chase
	if newState == "Chase" then
		playZombieGroan(z, true)
	end
end

local function updateHealthBarUI(z: ActiveZombie)
	if not z.HealthBarFill.Parent then
		return
	end
	local ratio = math.clamp(z.Humanoid.Health / math.max(1, z.Humanoid.MaxHealth), 0, 1)
	z.HealthBarFill.Size = UDim2.fromScale(ratio, 1)
	if not z.IsBoss and z.ZombieType ~= "Elite" then
		if ratio > 0.55 then
			z.HealthBarFill.BackgroundColor3 = Color3.fromRGB(58, 196, 108)
		elseif ratio > 0.25 then
			z.HealthBarFill.BackgroundColor3 = Color3.fromRGB(232, 168, 48)
		else
			z.HealthBarFill.BackgroundColor3 = Color3.fromRGB(218, 62, 62)
		end
	end
end

local function flashZombieHit(z: ActiveZombie)
	z.Torso.Color = Color3.fromRGB(235, 220, 220)
	z.Head.Color = Color3.fromRGB(245, 225, 225)
	task.delay(0.08, function()
		if not z.Dead and z.Model.Parent then
			z.Torso.Color = z.ShirtColor
			z.Head.Color = z.SkinColor
		end
	end)
end

-- Proper multi-joint collapse death animation before cleanup
local function handleZombieDeath(z: ActiveZombie, killer: Player?)
	if z.Dead then
		return
	end
	z.Dead = true
	z.AttackInProgress = false
	z.AttackHitApplied = true
	setAIState(z, "Dead")
	activeZombies[z.Model] = nil

	local deathPos = z.RootPart.Position
	z.Humanoid.WalkSpeed = 0
	-- Anchor RootPart during collapse animation so the corpse stays cleanly on the ground instead of falling through the floor
	z.RootPart.Anchored = true
	z.RootPart.AssemblyLinearVelocity = Vector3.zero
	z.RootPart.AssemblyAngularVelocity = Vector3.zero

	for _, desc in ipairs(z.Model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanQuery = false
		elseif desc:IsA("BillboardGui") then
			desc.Enabled = false
		end
	end

	-- Randomly pitch forward or backward collapse with buckled knees and splayed arms
	local fallDir = (math.random() > 0.5) and 1 or -1
	local fallRoll = math.rad(math.random(-22, 22))
	local fallInfo = TweenInfo.new(0.52, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	TweenService:Create(z.Motors.RootJoint, fallInfo, {
		C0 = z.RestC0.RootJoint
			* CFrame.new(0, -1.78 * z.Scale, fallDir * 0.45 * z.Scale)
			* CFrame.Angles(math.rad(-84 * fallDir), 0, fallRoll),
	}):Play()
	TweenService:Create(z.Motors.Neck, fallInfo, {
		C0 = z.RestC0.Neck * CFrame.Angles(math.rad(28 * fallDir), math.rad(math.random(-25, 25)), math.rad(18)),
	}):Play()
	TweenService:Create(z.Motors.LeftShoulder, fallInfo, {
		C0 = z.RestC0.LeftShoulder * CFrame.Angles(math.rad(15), 0, math.rad(-58)),
	}):Play()
	TweenService:Create(z.Motors.RightShoulder, fallInfo, {
		C0 = z.RestC0.RightShoulder * CFrame.Angles(math.rad(22), 0, math.rad(54)),
	}):Play()
	TweenService:Create(z.Motors.LeftHip, fallInfo, {
		C0 = z.RestC0.LeftHip * CFrame.Angles(math.rad(34 * fallDir), 0, math.rad(-14)),
	}):Play()
	TweenService:Create(z.Motors.RightHip, fallInfo, {
		C0 = z.RestC0.RightHip * CFrame.Angles(math.rad(18 * fallDir), 0, math.rad(16)),
	}):Play()
	TweenService:Create(z.Motors.LeftKnee, fallInfo, {
		C0 = z.RestC0.LeftKnee * CFrame.Angles(math.rad(-42), 0, 0),
	}):Play()
	TweenService:Create(z.Motors.RightKnee, fallInfo, {
		C0 = z.RestC0.RightKnee * CFrame.Angles(math.rad(-28), 0, 0),
	}):Play()

	if callbacks then
		callbacks.OnZombieKilled(z.ZombieType, killer, z.CoinReward, deathPos, z.IsAmbientStray or z.IsBossMinion, z.BlackCoinReward)
	end

	-- Volatile Bloater detonation on death! Shooting it far outside the walls keeps the base safe!
	if z.ZombieType == "Explosive" and not z.IsAmbientStray then
		task.spawn(function()
			local blastRadius = (z.Config and z.Config.BlastRadius) or 15.5
			local blastStructDmg = math.floor(((z.Config and z.Config.BlastStructureDamage) or 135) * (1 + math.max(0, z.Wave - 6) * 0.08))
			local blastPart = Instance.new("Part")
			blastPart.Name = "BloaterExplosion"
			blastPart.Shape = Enum.PartType.Ball
			blastPart.Anchored = true
			blastPart.CanCollide = false
			blastPart.CanQuery = false
			blastPart.Material = Enum.Material.Neon
			blastPart.Color = Color3.fromRGB(255, 96, 32)
			blastPart.Transparency = 0.2
			blastPart.Size = Vector3.new(2, 2, 2)
			blastPart.CFrame = CFrame.new(deathPos + Vector3.new(0, 1.5, 0))
			blastPart.Parent = abilitiesFolder or Workspace
			local sfx = Instance.new("Sound")
			sfx.SoundId = "rbxassetid://5656322299"
			sfx.Volume = 0.85
			sfx.PlaybackSpeed = 0.92
			sfx.RollOffMaxDistance = 85
			sfx.Parent = blastPart
			sfx:Play()
			TweenService:Create(blastPart, TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(blastRadius * 1.9, blastRadius * 1.9, blastRadius * 1.9),
				Transparency = 1,
			}):Play()
			task.delay(0.5, function()
				if blastPart.Parent then blastPart:Destroy() end
			end)
			-- Radial player splash (capped cleanly so armor/health feel fair)
			for _, pl in ipairs(Players:GetPlayers()) do
				local ch = pl.Character
				local rt = ch and ch:FindFirstChild("HumanoidRootPart")
				local hm = ch and ch:FindFirstChildOfClass("Humanoid")
				if rt and rt:IsA("BasePart") and hm and hm.Health > 0 then
					local d = (rt.Position - deathPos).Magnitude
					if d <= blastRadius then
						local falloff = 1 - (d / blastRadius) * 0.55
						local dmg = math.max(4, hm.MaxHealth * ((z.Config and z.Config.BlastPlayerDamageRatio) or 0.06) * falloff)
						dealDamageToPlayer(pl, hm, dmg)
					end
				end
			end
			-- Radial structure splash against nearby barricade or Power Core
			if (deathPos - corePosition).Magnitude <= blastRadius + 5 and callbacks then
				callbacks.OnCoreDamaged(math.floor(blastStructDmg * 0.75), "Volatile Bloater Blast")
			elseif defenseServiceRef then
				local bSide = defenseServiceRef.FindBlockingBarricadeNear(deathPos, blastRadius)
				if bSide then
					defenseServiceRef.DamageBarricade(bSide, blastStructDmg)
				end
			end
		end)
	end

	-- Immediate Boss Bar refresh when a Boss falls
	if z.IsBoss and bossStateRemote then
		bossStateRemote:FireAllClients({ Active = false })
		lastBossWasActive = false
	end

	-- Hold corpse briefly on the ground, then fade out cleanly
	task.delay(0.55, function()
		if not z.Model.Parent then
			return
		end
		local fadeInfo = TweenInfo.new(0.60, Enum.EasingStyle.Linear)
		for _, desc in ipairs(z.Model:GetDescendants()) do
			if desc:IsA("BasePart") and desc.Name ~= "HumanoidRootPart" then
				TweenService:Create(desc, fadeInfo, { Transparency = 1 }):Play()
			elseif desc:IsA("Decal") then
				TweenService:Create(desc, fadeInfo, { Transparency = 1 }):Play()
			end
		end
		task.delay(0.65, function()
			if z.Model.Parent then
				z.Model:Destroy()
			end
		end)
	end)
end

function ZombieService.DamageZombie(model: Model, amount: number, attacker: Player?, ignoreResistance: boolean?): (boolean, boolean)
	local z = activeZombies[model]
	if not z or z.Dead or z.Humanoid.Health <= 0 then
		return false, false
	end

	-- Apply archetype & wave damage resistance (bypassed for Laser Gate instant-kills)
	-- Warlord Boss Tactical Shield Phase grants 60% frontal DR (flanking from behind deals FULL damage!)
	local effectiveDmg = amount
	if not ignoreResistance and z.DamageResistance > 0 then
		effectiveDmg = math.max(1, amount * (1 - z.DamageResistance))
	end
	if not ignoreResistance and z.ZombieType == "Boss_Warlord" and os.clock() < z.ShieldPhaseUntil then
		local isFrontal = true
		if attacker and attacker.Character then
			local aRoot = attacker.Character:FindFirstChild("HumanoidRootPart")
			if aRoot and aRoot:IsA("BasePart") then
				local toAttacker = (aRoot.Position - z.RootPart.Position)
				local flatDir = Vector3.new(toAttacker.X, 0, toAttacker.Z)
				if flatDir.Magnitude > 0.1 then
					isFrontal = z.RootPart.CFrame.LookVector:Dot(flatDir.Unit) > -0.15
				end
			end
		end
		if isFrontal then
			effectiveDmg = math.max(1, effectiveDmg * 0.40)
		end
	end

	z.Humanoid.Health = math.max(0, z.Humanoid.Health - effectiveDmg)
	updateHealthBarUI(z)
	flashZombieHit(z)

	-- Trigger realistic hit-reaction stagger scaled by archetype poise (Strong/Brute/Elite/Boss resist stagger)
	local now = os.clock()
	z.HitReactUntil = now + math.max(0.08, HIT_REACT_DURATION * z.StaggerResist)
	z.HitReactDir = (math.random() > 0.5) and 1 or -1

	-- If shot from range, immediately alert zombie to chase the shooter if within courtyard
	if attacker and attacker.Parent == Players and z.HasEnteredCourtyard and not z.ChasingPlayer then
		z.ChasingPlayer = attacker
	end

	if z.Humanoid.Health <= 0 then
		handleZombieDeath(z, attacker)
		return true, true
	end
	return true, false
end

local function getLivingPlayerInfo(player: Player?): (BasePart?, Humanoid?)
	if not player or player.Parent ~= Players then
		return nil, nil
	end
	local char = player.Character
	if not char then
		return nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if hum and hum.Health > 0 and root and root:IsA("BasePart") then
		return root, hum
	end
	return nil, nil
end

local function findNearestLivingPlayer(origin: Vector3, maxRange: number): (Player?, BasePart?, Humanoid?, number)
	local bestPlayer: Player? = nil
	local bestRoot: BasePart? = nil
	local bestHum: Humanoid? = nil
	local bestDist = maxRange

	for _, player in ipairs(Players:GetPlayers()) do
		local root, hum = getLivingPlayerInfo(player)
		if root and hum then
			local dist = (root.Position - origin).Magnitude
			if dist < bestDist then
				bestDist = dist
				bestPlayer = player
				bestRoot = root
				bestHum = hum
			end
		end
	end

	return bestPlayer, bestRoot, bestHum, bestDist
end

-- Fast line-of-sight obstacle check so unobstructed courtyard chases skip pathfinding overhead
local function hasDirectPath(fromPos: Vector3, toPos: Vector3): boolean
	local diff = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z)
	local dist = diff.Magnitude
	if dist < 4 then
		return true
	end

	local ignoreList: { Instance } = { zombiesFolder }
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

	local origin = Vector3.new(fromPos.X, fromPos.Y + 0.3, fromPos.Z)
	local hit = Workspace:Raycast(origin, diff.Unit * math.min(dist - 1.5, 48), params)
	if not hit then
		return true
	end
	-- Ignore PowerCore parts when marching directly on the PowerCore
	local powerCore = Workspace:FindFirstChild("PowerCore")
	if powerCore and hit.Instance:IsDescendantOf(powerCore) and (toPos - corePosition).Magnitude < 3 then
		return true
	end
	return false
end

-- Async throttled PathfindingService computation around obstacles (crates, barricades, containers, walls)
local function requestPathAsync(z: ActiveZombie, goalPos: Vector3)
	if z.PathComputing or activePathJobs >= MAX_CONCURRENT_PATHS then
		return
	end
	z.PathComputing = true
	z.LastPathComputeAt = os.clock()
	activePathJobs += 1

	local startPos = z.RootPart.Position
	local radius = math.clamp(1.6 * z.Scale, 1.4, 3.2)
	local height = math.clamp(5.0 * z.Scale, 4.5, 9.5)

	task.spawn(function()
		local path = PathfindingService:CreatePath({
			AgentRadius = radius,
			AgentHeight = height,
			AgentCanJump = false,
			WaypointSpacing = 5,
		})
		local ok = pcall(function()
			path:ComputeAsync(startPos, goalPos)
		end)
		activePathJobs = math.max(0, activePathJobs - 1)
		z.PathComputing = false

		if ok and not z.Dead and z.Model.Parent and path.Status == Enum.PathStatus.Success then
			local wps = path:GetWaypoints()
			if #wps >= 2 then
				z.Waypoints = wps
				z.WaypointIndex = 2
			end
		end
	end)
end

local function navigateToward(z: ActiveZombie, goalPos: Vector3, now: number)
	local pos = z.RootPart.Position

	-- Fast direct pursuit when line-of-sight is clear
	if hasDirectPath(pos, goalPos) then
		table.clear(z.Waypoints)
		z.WaypointIndex = 1
		z.Humanoid:MoveTo(goalPos)
		return
	end

	-- Obstructed: recompute PathfindingService route on a staggered cadence
	if (#z.Waypoints == 0 or z.WaypointIndex > #z.Waypoints) or (now - z.LastPathComputeAt) >= (1.15 + math.random() * 0.45) then
		requestPathAsync(z, goalPos)
	end

	if #z.Waypoints > 0 and z.WaypointIndex <= #z.Waypoints then
		local wp = z.Waypoints[z.WaypointIndex]
		local flatDist = Vector3.new(pos.X - wp.Position.X, 0, pos.Z - wp.Position.Z).Magnitude
		if flatDist <= 4.2 and z.WaypointIndex < #z.Waypoints then
			z.WaypointIndex += 1
			wp = z.Waypoints[z.WaypointIndex]
		end
		if wp.Action == Enum.PathWaypointAction.Jump then
			z.Humanoid.Jump = true
		end
		z.Humanoid:MoveTo(wp.Position)
	else
		z.Humanoid:MoveTo(goalPos)
	end
end

-- Start a single server-validated attack swing (cannot overlap or fire multiple times)
local defenseServiceRef: any = nil

function ZombieService.SetDefenseService(defenseService: any)
	defenseServiceRef = defenseService
end

-- Exact dynamic standing height of the zombie rig from ground to top of head (used by Circular Barricade height progression)
function ZombieService.GetStandardStandingHeight(zombieType: string?): number
	local cfg = GameConfig.Zombies[zombieType or "Walker"] or GameConfig.Zombies.Walker
	local s = (cfg.Scale :: number) or 1.0
	local hipHeight = 2.04 * s
	local rootHalfY = (1.95 * s) * 0.5
	local neckC0Y = 0.98 * s
	local neckC1Y = -0.60 * s
	local headHalfY = (1.22 * s) * 0.5
	return hipHeight + rootHalfY + (neckC0Y - neckC1Y) + headHalfY
end

local function setupZombieCollisionGroups()
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Zombies")
	end)
	pcall(function()
		PhysicsService:RegisterCollisionGroup("BarricadeAntiClimb")
	end)
	-- Zombies collide solidly with BarricadeAntiClimb so they can NEVER jump/climb over barricades,
	-- while Default (players & projectiles) pass freely without interference!
	pcall(function()
		PhysicsService:CollisionGroupSetCollidable("Zombies", "BarricadeAntiClimb", true)
		PhysicsService:CollisionGroupSetCollidable("Default", "BarricadeAntiClimb", false)
	end)
end

local function beginAttack(z: ActiveZombie, targetType: string, targetPlayer: Player?, now: number, targetSide: string?, targetPos: Vector3?)
	if z.AttackInProgress or now < z.NextAttackAllowedAt then
		return
	end
	local duration = BASE_ATTACK_DURATION * z.AttackDurationScale
	z.AttackInProgress = true
	z.AttackHitApplied = false
	z.AttackStartedAt = now
	z.AttackDuration = duration
	z.AttackStrikeTime = duration * ATTACK_STRIKE_RATIO
	z.AttackTargetType = targetType
	z.AttackTargetPlayer = targetPlayer
	z.AttackTargetSide = targetSide
	z.AttackTargetPos = targetPos
	z.AttackSide = (math.random() > 0.5) and 1 or -1
	-- Choose among 1 = Lunge Attack, 2 = Clawing Slash, 3 = Biting Chomp (favor Bite/Lunge on players, Claw/Lunge on structures)
	if targetType == "Player" then
		z.AttackStyle = math.random(1, 3)
	else
		z.AttackStyle = (math.random() < 0.55) and 2 or 1
	end
	z.NextAttackAllowedAt = now + math.max(duration + 0.10, z.AttackCooldown)
	setAIState(z, "Attack")
	playZombieGroan(z, true)
	z.Humanoid:MoveTo(z.RootPart.Position)
end

-- Resolve active attack swing: applies damage ONCE at exact strike apex with live server validation
-- Player hits strictly use 0.50% MaxHealth; structure hits use wave & archetype-scaled StructureDamage.
local function processActiveAttack(z: ActiveZombie, now: number): boolean
	if not z.AttackInProgress then
		return false
	end

	local elapsed = now - z.AttackStartedAt
	local pos = z.RootPart.Position

	-- Face target smoothly during attack windup & strike
	if z.AttackTargetType == "Player" then
		local tRoot = getLivingPlayerInfo(z.AttackTargetPlayer)
		if tRoot then
			local lookPos = Vector3.new(tRoot.Position.X, pos.Y, tRoot.Position.Z)
			if (lookPos - pos).Magnitude > 0.2 then
				z.RootPart.CFrame = z.RootPart.CFrame:Lerp(CFrame.lookAt(pos, lookPos), 0.42)
			end
		end
	elseif z.AttackTargetType == "Entrance" or z.AttackTargetType == "Barricade" then
		local tPos = z.AttackTargetPos or corePosition
		local lookPos = Vector3.new(tPos.X, pos.Y, tPos.Z)
		if (lookPos - pos).Magnitude > 0.2 then
			z.RootPart.CFrame = z.RootPart.CFrame:Lerp(CFrame.lookAt(pos, lookPos), 0.42)
		end
	else
		local lookPos = Vector3.new(corePosition.X, pos.Y, corePosition.Z)
		if (lookPos - pos).Magnitude > 0.2 then
			z.RootPart.CFrame = z.RootPart.CFrame:Lerp(CFrame.lookAt(pos, lookPos), 0.42)
		end
	end

	-- Apply damage ONCE at the exact strike apex of the animation
	if not z.AttackHitApplied and elapsed >= z.AttackStrikeTime then
		z.AttackHitApplied = true

		if z.AttackTargetType == "Player" then
			local targetPlayer = z.AttackTargetPlayer
			local tRoot, tHum = getLivingPlayerInfo(targetPlayer)
			if targetPlayer and tRoot and tHum then
				local dist = (tRoot.Position - pos).Magnitude
				-- Server range validation (gives players fair room to sprint/dodge away from windup!)
				if dist <= (z.Config.AttackRange + 1.45) then
					-- Strictly dynamic 0.50% of Player's MaxHealth (MaxHealth * 0.005) — preserved!
					local pctDamage = GameConfig.CalculateZombiePlayerDamage(tHum.MaxHealth)
					if pctDamage > 0 then
						dealDamageToPlayer(targetPlayer, tHum, pctDamage)
					end
				end
			end
		elseif z.AttackTargetType == "Entrance" then
			if defenseServiceRef and z.AttackTargetSide then
				defenseServiceRef.DamageEntrance(z.AttackTargetSide, z.StructureDamage)
			end
		elseif z.AttackTargetType == "Barricade" then
			if defenseServiceRef and z.AttackTargetSide then
				defenseServiceRef.DamageBarricade(z.AttackTargetSide, z.StructureDamage)
			end
		elseif z.AttackTargetType == "Core" then
			local coreDist = Vector3.new(pos.X - corePosition.X, 0, pos.Z - corePosition.Z).Magnitude
			if coreDist <= (coreAttackRadius + z.Config.AttackRange * 0.75) then
				if callbacks then
					callbacks.OnCoreDamaged(z.StructureDamage, z.Config.Name)
				end
			end
		end
	end

	-- End attack swing after full recovery phase completes
	if elapsed >= z.AttackDuration then
		z.AttackInProgress = false
		z.AttackTargetPlayer = nil
		return false
	end

	return true
end

-- =========================================================================
-- SPECIAL INFECTED & 4-BOSS MULTI-PHASE ABILITY ENGINE
-- =========================================================================
local function spawnShockwaveRing(origin: Vector3, maxRadius: number, color: Color3, duration: number, soundSpeed: number?)
	local ring = Instance.new("Part")
	ring.Name = "BossShockwaveRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.25
	ring.Size = Vector3.new(0.45, 2.5, 2.5)
	ring.CFrame = CFrame.new(origin.X, 1.35, origin.Z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = abilitiesFolder or Workspace

	local sfx = Instance.new("Sound")
	sfx.SoundId = "rbxassetid://5656322299"
	sfx.Volume = 0.9
	sfx.PlaybackSpeed = soundSpeed or 0.72
	sfx.RollOffMaxDistance = 120
	sfx.Parent = ring
	sfx:Play()

	TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.25, maxRadius * 2, maxRadius * 2),
		Transparency = 1,
	}):Play()
	task.delay(duration + 0.1, function()
		if ring.Parent then ring:Destroy() end
	end)
end

local function spawnAcidPuddle(pos: Vector3, radius: number, duration: number)
	local pool = Instance.new("Part")
	pool.Name = "ToxicAcidPuddle"
	pool.Shape = Enum.PartType.Cylinder
	pool.Anchored = true
	pool.CanCollide = false
	pool.CanQuery = false
	pool.Material = Enum.Material.Neon
	pool.Color = Color3.fromRGB(110, 255, 68)
	pool.Transparency = 0.35
	pool.Size = Vector3.new(0.22, 1.2, 1.2)
	pool.CFrame = CFrame.new(pos.X, 1.15, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
	pool.Parent = abilitiesFolder or Workspace

	local steam = Instance.new("ParticleEmitter")
	steam.Color = ColorSequence.new(Color3.fromRGB(125, 255, 78), Color3.fromRGB(48, 172, 42))
	steam.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 1.1) })
	steam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
	steam.Lifetime = NumberRange.new(0.6, 1.1)
	steam.Rate = 18
	steam.Speed = NumberRange.new(1.5, 3.6)
	steam.Parent = pool

	TweenService:Create(pool, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.22, radius * 2, radius * 2),
	}):Play()

	task.spawn(function()
		local endAt = os.clock() + duration
		while os.clock() < endAt and pool.Parent do
			for _, pl in ipairs(Players:GetPlayers()) do
				local ch = pl.Character
				local rt = ch and ch:FindFirstChild("HumanoidRootPart")
				local hm = ch and ch:FindFirstChildOfClass("Humanoid")
				if rt and rt:IsA("BasePart") and hm and hm.Health > 0 then
					local d = Vector3.new(rt.Position.X - pos.X, 0, rt.Position.Z - pos.Z).Magnitude
					if d <= radius then
						local tickDmg = math.max(2, hm.MaxHealth * 0.03)
						dealDamageToPlayer(pl, hm, tickDmg)
					end
				end
			end
			task.wait(0.70)
		end
		if pool.Parent then
			steam.Enabled = false
			TweenService:Create(pool, TweenInfo.new(0.45), { Transparency = 1 }):Play()
			task.delay(0.5, function()
				if pool.Parent then pool:Destroy() end
			end)
		end
	end)
end

local function launchAcidSpit(origin: Vector3, targetPos: Vector3, radius: number, duration: number)
	local orb = Instance.new("Part")
	orb.Name = "AcidSpitOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.Material = Enum.Material.Neon
	orb.Color = Color3.fromRGB(122, 255, 72)
	orb.Size = Vector3.new(1.1, 1.1, 1.1)
	orb.CFrame = CFrame.new(origin)
	orb.Parent = abilitiesFolder or Workspace

	task.spawn(function()
		local travel = 0.52
		local t0 = os.clock()
		while os.clock() - t0 < travel do
			local a = math.clamp((os.clock() - t0) / travel, 0, 1)
			local lerped = origin:Lerp(targetPos, a)
			local arcY = math.sin(a * math.pi) * 7.5
			orb.CFrame = CFrame.new(lerped.X, lerped.Y + arcY, lerped.Z)
			task.wait()
		end
		if orb.Parent then orb:Destroy() end
		spawnAcidPuddle(targetPos, radius, duration)
	end)
end

local function spawnBossMinionNear(zType: string, wave: number, nearPos: Vector3)
	local angle = math.random() * math.pi * 2
	local offset = Vector3.new(math.cos(angle) * 7.5, 0, math.sin(angle) * 7.5)
	local spawnPos = Vector3.new(nearPos.X + offset.X, 4.0, nearPos.Z + offset.Z)
	local look = Vector3.new(corePosition.X, spawnPos.Y, corePosition.Z)
	local spawnCF = ((look - spawnPos).Magnitude > 0.5) and CFrame.lookAt(spawnPos, look) or CFrame.new(spawnPos)
	local model, rec = buildZombieRig(zType, wave, spawnCF)
	rec.IsBossMinion = true
	rec.HasEnteredCourtyard = true
	model:SetAttribute("IsBossMinion", true)
	activeZombies[model] = rec
end

local function stepSpecialAndBossAbilities(z: ActiveZombie, now: number, targetRoot: BasePart?, coreDist: number)
	local pos = z.RootPart.Position
	local hpRatio = z.Humanoid.Health / math.max(1, z.Humanoid.MaxHealth)

	-- Keep Warlord shield glow synced visually
	if z.ShieldPart and z.ShieldPart.Parent then
		if now < z.ShieldPhaseUntil then
			z.ShieldPart.Color = Color3.fromRGB(72, 238, 255)
			z.ShieldPart.Transparency = 0.14
		else
			z.ShieldPart.Color = Color3.fromRGB(246, 192, 56)
			z.ShieldPart.Transparency = 0.45
		end
	end

	-- 1. TOXIC SPITTER: Arcing Acid Spit
	if z.ZombieType == "Toxic" and now >= z.NextAbilityAt and targetRoot then
		local dist = (targetRoot.Position - pos).Magnitude
		local spitRange = (z.Config and z.Config.SpitRange) or 36
		if dist <= spitRange and dist >= 7 then
			z.NextAbilityAt = now + ((z.Config and z.Config.SpitCooldown) or 5.2)
			playZombieGroan(z, true)
			launchAcidSpit(z.Head.Position + Vector3.new(0, 0.5, 0), targetRoot.Position, (z.Config and z.Config.AcidRadius) or 8.0, (z.Config and z.Config.AcidDuration) or 4.5)
		end

	-- 2. MUTANT BONE CHARGER: Telegraphed Bull-Rush Dash
	elseif z.ZombieType == "Mutant" and now >= z.NextAbilityAt and now >= z.ChargeUntil then
		local aimPos = targetRoot and targetRoot.Position or corePosition
		local flat = Vector3.new(aimPos.X - pos.X, 0, aimPos.Z - pos.Z)
		if flat.Magnitude >= 10 and flat.Magnitude <= 34 then
			z.NextAbilityAt = now + ((z.Config and z.Config.ChargeCooldown) or 6.5)
			z.ChargeDir = flat.Unit
			z.ChargeUntil = now + ((z.Config and z.Config.ChargeDuration) or 1.35)
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 6.5, Color3.fromRGB(255, 184, 48), 0.35, 1.15)
		end

	-- 3. WAVE 5 BOSS: THE BUTCHER (Crushing Leap Slam + Cleaver Sweep)
	elseif z.ZombieType == "Boss_Butcher" and now >= z.NextAbilityAt then
		z.NextAbilityAt = now + 8.5
		local slamTarget = targetRoot and targetRoot.Position or corePosition
		local flatDist = Vector3.new(slamTarget.X - pos.X, 0, slamTarget.Z - pos.Z).Magnitude
		if flatDist <= 28 then
			z.AbilityWarning = "INCOMING: CRUSHING LEAP SLAM!"
			z.AbilityWarningUntil = now + 2.2
			playZombieGroan(z, true)
			-- Telegraph red danger ring on ground for 0.9s before slam
			local warnRing = Instance.new("Part")
			warnRing.Name = "ButcherSlamTelegraph"
			warnRing.Shape = Enum.PartType.Cylinder
			warnRing.Anchored = true
			warnRing.CanCollide = false
			warnRing.CanQuery = false
			warnRing.Material = Enum.Material.Neon
			warnRing.Color = Color3.fromRGB(255, 58, 42)
			warnRing.Transparency = 0.55
			warnRing.Size = Vector3.new(0.18, 24, 24)
			warnRing.CFrame = CFrame.new(slamTarget.X, 1.15, slamTarget.Z) * CFrame.Angles(0, 0, math.rad(90))
			warnRing.Parent = abilitiesFolder or Workspace
			task.delay(0.95, function()
				if warnRing.Parent then warnRing:Destroy() end
				if z.Dead or not z.Model.Parent then return end
				local impactPos = z.RootPart.Position
				spawnShockwaveRing(impactPos, 15, Color3.fromRGB(255, 86, 48), 0.48, 0.62)
				for _, pl in ipairs(Players:GetPlayers()) do
					local rt, hm = getLivingPlayerInfo(pl)
					if rt and hm and (rt.Position - impactPos).Magnitude <= 14.5 then
						local dmg = math.max(5, hm.MaxHealth * 0.08)
						dealDamageToPlayer(pl, hm, dmg)
					end
				end
				if (impactPos - corePosition).Magnitude <= 16 and callbacks then
					callbacks.OnCoreDamaged(math.floor(z.StructureDamage * 1.1), "The Butcher Slam")
				end
			end)
		end

	-- 4. WAVE 10 BOSS: THE ABOMINATION (Acid Barrage + 50% HP Bio-Burst Nova)
	elseif z.ZombieType == "Boss_Abomination" then
		if not z.Phase2Triggered and hpRatio <= 0.50 then
			z.Phase2Triggered = true
			z.AbilityWarning = "BIO-BURST NOVA — VOLATILE BLOATERS SPAWNED!"
			z.AbilityWarningUntil = now + 3.5
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 20, Color3.fromRGB(115, 255, 72), 0.58, 0.54)
			spawnBossMinionNear("Explosive", z.Wave, pos)
			spawnBossMinionNear("Explosive", z.Wave, pos)
		elseif now >= z.NextAbilityAt then
			z.NextAbilityAt = now + 7.5
			z.AbilityWarning = "INCOMING: TRIPLE ACID BARRAGE!"
			z.AbilityWarningUntil = now + 2.4
			playZombieGroan(z, true)
			local center = targetRoot and targetRoot.Position or corePosition
			for i = 1, 3 do
				local ang = (i - 1) * (math.pi * 2 / 3) + math.random() * 0.5
				local dropPos = center + Vector3.new(math.cos(ang) * 9.5, 0, math.sin(ang) * 9.5)
				launchAcidSpit(z.Head.Position + Vector3.new(0, 1.0, 0), dropPos, 8.5, 5.0)
			end
		end

	-- 5. WAVE 15 BOSS: THE WARLORD (Tactical Shield Phase + Commander's Rally)
	elseif z.ZombieType == "Boss_Warlord" then
		if not z.Rally65Done and hpRatio <= 0.65 then
			z.Rally65Done = true
			z.AbilityWarning = "COMMANDER'S RALLY — ARMORED GUARDS DEPLOYED!"
			z.AbilityWarningUntil = now + 3.5
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 18, Color3.fromRGB(255, 194, 58), 0.52, 0.68)
			spawnBossMinionNear("Strong", z.Wave, pos)
			spawnBossMinionNear("Strong", z.Wave, pos)
			spawnBossMinionNear("Elite", z.Wave, pos)
		elseif not z.Rally30Done and hpRatio <= 0.30 then
			z.Rally30Done = true
			z.Phase2Triggered = true
			z.AbilityWarning = "WARLORD FINAL RALLY — ELITE VANGUARD!"
			z.AbilityWarningUntil = now + 3.5
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 20, Color3.fromRGB(255, 178, 42), 0.55, 0.60)
			spawnBossMinionNear("Elite", z.Wave, pos)
			spawnBossMinionNear("Elite", z.Wave, pos)
			spawnBossMinionNear("Mutant", z.Wave, pos)
		elseif now >= z.NextAbilityAt then
			z.NextAbilityAt = now + 10.5
			z.ShieldPhaseUntil = now + 4.5
			z.AbilityWarning = "TACTICAL ENERGY SHIELD ACTIVE (60% FRONT DR — FLANK HIM!)"
			z.AbilityWarningUntil = now + 4.5
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 12, Color3.fromRGB(72, 224, 255), 0.42, 0.95)
		end

	-- 6. WAVE 20 FINAL BOSS: THE APOCALYPSE TITAN (Cataclysmic Slam, Void Beam Sweep & Phase 2 Enrage!)
	elseif z.ZombieType == "Boss_ApocalypseTitan" then
		if not z.Phase2Triggered and hpRatio <= 0.50 then
			z.Phase2Triggered = true
			z.WalkSpeed *= 1.22
			z.ChaseSpeed *= 1.22
			z.AbilityWarning = "PHASE 2 ENRAGE — SOVEREIGN OVERDRIVE!"
			z.AbilityWarningUntil = now + 4.5
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 28, Color3.fromRGB(255, 206, 56), 0.72, 0.48)
			if z.EnrageParts then
				for _, ep in ipairs(z.EnrageParts) do
					if ep.Parent then
						ep.Color = Color3.fromRGB(255, 206, 56)
					end
				end
			end
			spawnBossMinionNear("Elite", z.Wave, pos)
			spawnBossMinionNear("Elite", z.Wave, pos)
		elseif now >= z.NextAbilityAt then
			z.NextAbilityAt = now + (z.Phase2Triggered and 6.8 or 9.2)
			if math.random() < 0.50 then
				-- Cataclysmic Slam
				z.AbilityWarning = "INCOMING: CATACLYSMIC SHOCKWAVE SLAM!"
				z.AbilityWarningUntil = now + 2.5
				playZombieGroan(z, true)
				local slamCol = z.Phase2Triggered and Color3.fromRGB(255, 206, 56) or Color3.fromRGB(255, 42, 78)
				spawnShockwaveRing(pos, 24, slamCol, 0.64, 0.50)
				for _, pl in ipairs(Players:GetPlayers()) do
					local rt, hm = getLivingPlayerInfo(pl)
					if rt and hm and (rt.Position - pos).Magnitude <= 22 then
						local dmg = math.max(6, hm.MaxHealth * 0.09)
						dealDamageToPlayer(pl, hm, dmg)
					end
				end
				if coreDist <= 22 and callbacks then
					callbacks.OnCoreDamaged(math.floor(z.StructureDamage * 1.15), "Apocalypse Titan Slam")
				end
			else
				-- Void Beam Sweep (sweeping glowing laser beam from Titan chest core!)
				z.AbilityWarning = "INCOMING: VOID BEAM SWEEP — DODGE!"
				z.AbilityWarningUntil = now + 2.4
				playZombieGroan(z, true)
				local beamCol = z.Phase2Triggered and Color3.fromRGB(255, 206, 56) or Color3.fromRGB(255, 42, 92)
				local beam = Instance.new("Part")
				beam.Name = "TitanVoidBeam"
				beam.Anchored = true
				beam.CanCollide = false
				beam.CanQuery = false
				beam.Material = Enum.Material.Neon
				beam.Color = beamCol
				beam.Size = Vector3.new(1.1, 1.1, 38)
				beam.Parent = abilitiesFolder or Workspace
				task.spawn(function()
					local baseDir = z.RootPart.CFrame.LookVector
					local baseYaw = math.atan2(-baseDir.X, -baseDir.Z)
					local sweepDur = 1.5
					local t0 = os.clock()
					local hitCd: { [Player]: number } = {}
					while os.clock() - t0 < sweepDur and not z.Dead and z.Model.Parent do
						local a = (os.clock() - t0) / sweepDur
						local yaw = baseYaw + math.rad(-48 + a * 96)
						local origin = z.Torso.Position + Vector3.new(0, 0.4, 0)
						local dir = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
						beam.CFrame = CFrame.lookAt(origin + dir * 19, origin + dir * 38)
						for _, pl in ipairs(Players:GetPlayers()) do
							local rt, hm = getLivingPlayerInfo(pl)
							if rt and hm and (not hitCd[pl] or os.clock() > hitCd[pl]) then
								local rel = rt.Position - origin
								local proj = rel:Dot(dir)
								if proj > 2 and proj < 38 then
									local perp = (rel - dir * proj).Magnitude
									if perp <= 3.0 then
										hitCd[pl] = os.clock() + 0.55
										local dmg = math.max(5, hm.MaxHealth * 0.08)
										dealDamageToPlayer(pl, hm, dmg)
									end
								end
							end
						end
						task.wait(0.04)
					end
					if beam.Parent then beam:Destroy() end
				end)
			end
		end

	-- 7. STAGE 5 SPECIAL INFECTED: VOID PHASE WRAITH (Short-range Void Phase Blink!)
	elseif z.ZombieType == "VoidWraith" then
		if now >= z.NextAbilityAt and nearestPlayer and nearestPlayerDist > 12 and nearestPlayerDist < 42 then
			z.NextAbilityAt = now + 7.5
			local rt = nearestPlayer.Character and nearestPlayer.Character:FindFirstChild("HumanoidRootPart")
			if rt and rt:IsA("BasePart") then
				local stepDir = Vector3.new(rt.Position.X - pos.X, 0, rt.Position.Z - pos.Z)
				if stepDir.Magnitude > 1 then
					local blinkTarget = pos + stepDir.Unit * math.min(11, stepDir.Magnitude - 4.5)
					spawnShockwaveRing(pos, 6, Color3.fromRGB(196, 86, 255), 0.30, 1.45)
					z.RootPart.CFrame = CFrame.new(blinkTarget.X, pos.Y, blinkTarget.Z) * z.RootPart.CFrame.Rotation
					spawnShockwaveRing(blinkTarget, 6, Color3.fromRGB(118, 240, 255), 0.30, 1.65)
				end
			end
		end

	-- 8. WAVE 25 MEGA-BOSS: THE OMEGA OVERLORD (Omega Singularity Nova, Void Rift Summons & Phase 2 Sovereign!)
	elseif z.ZombieType == "Boss_OmegaOverlord" then
		if not z.Phase2Triggered and hpRatio <= 0.50 then
			z.Phase2Triggered = true
			z.WalkSpeed *= 1.24
			z.ChaseSpeed *= 1.24
			z.AbilityWarning = "PHASE 2 — EXTINCTION SINGULARITY OVERDRIVE!"
			z.AbilityWarningUntil = now + 5.0
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 32, Color3.fromRGB(92, 244, 255), 0.80, 0.44)
			if z.EnrageParts then
				for _, ep in ipairs(z.EnrageParts) do
					if ep.Parent then ep.Color = Color3.fromRGB(255, 212, 68) end
				end
			end
			spawnBossMinionNear("FrostStalker", z.Wave, pos)
			spawnBossMinionNear("VoidWraith", z.Wave, pos)
			spawnBossMinionNear("VoidWraith", z.Wave, pos)
		elseif now >= z.NextAbilityAt then
			z.NextAbilityAt = now + (z.Phase2Triggered and 6.2 or 8.4)
			if math.random() < 0.55 then
				-- Omega Singularity Nova (26-stud violet-cyan shockwave!)
				z.AbilityWarning = "INCOMING: OMEGA SINGULARITY NOVA — CLEAR 26 STUDS!"
				z.AbilityWarningUntil = now + 2.6
				playZombieGroan(z, true)
				spawnShockwaveRing(pos, 26, Color3.fromRGB(204, 86, 255), 0.68, 0.52)
				spawnShockwaveRing(pos, 18, Color3.fromRGB(88, 244, 255), 0.48, 0.88)
				for _, pl in ipairs(Players:GetPlayers()) do
					local rt, hm = getLivingPlayerInfo(pl)
					if rt and hm and (rt.Position - pos).Magnitude <= 25 then
						local dmg = math.max(7, hm.MaxHealth * 0.10)
						dealDamageToPlayer(pl, hm, dmg)
					end
				end
				if coreDist <= 25 and callbacks then
					callbacks.OnCoreDamaged(math.floor(z.StructureDamage * 1.25), "Omega Overlord Nova")
				end
			else
				-- Void Rift Summon + Tactical Shield
				z.ShieldPhaseUntil = now + 3.5
				z.AbilityWarning = "VOID RIFT OPENED — WRAITH REINFORCEMENTS INCOMING!"
				z.AbilityWarningUntil = now + 3.5
				playZombieGroan(z, true)
				spawnShockwaveRing(pos, 14, Color3.fromRGB(88, 244, 255), 0.45, 1.15)
				spawnBossMinionNear("FrostStalker", z.Wave, pos)
				spawnBossMinionNear("VoidWraith", z.Wave, pos)
			end
		end

	-- 9. STAGE 6 SPECIAL INFECTED: PYRO JUGGERNAUT & AETHER SENTINEL
	elseif z.ZombieType == "PyroJuggernaut" then
		if now >= z.NextAbilityAt and nearestPlayer and nearestPlayerDist <= 15 then
			z.NextAbilityAt = now + 7.2
			spawnShockwaveRing(pos, 15, Color3.fromRGB(255, 118, 32), 0.45, 0.92)
			for _, pl in ipairs(Players:GetPlayers()) do
				local rt, hm = getLivingPlayerInfo(pl)
				if rt and hm and (rt.Position - pos).Magnitude <= 14.5 then
					dealDamageToPlayer(pl, hm, math.max(5, hm.MaxHealth * 0.06))
				end
			end
		end

	elseif z.ZombieType == "AetherSentinel" then
		if now >= z.NextAbilityAt then
			z.NextAbilityAt = now + 9.0
			z.ShieldPhaseUntil = now + 2.8
			spawnShockwaveRing(pos, 12, Color3.fromRGB(92, 236, 255), 0.40, 1.25)
		end

	-- 10. WAVE 30 ULTIMATE BOSS: THE SINGULARITY EMPEROR (Singularity Collapse, Imperial Guard Rift & Ascended Overdrive!)
	elseif z.ZombieType == "Boss_SingularityEmperor" then
		if not z.Phase2Triggered and hpRatio <= 0.50 then
			z.Phase2Triggered = true
			z.WalkSpeed *= 1.28
			z.ChaseSpeed *= 1.28
			z.AbilityWarning = "PHASE 2 — ASCENDED SINGULARITY SOVEREIGN!"
			z.AbilityWarningUntil = now + 5.5
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 36, Color3.fromRGB(255, 206, 56), 0.85, 0.40)
			spawnShockwaveRing(pos, 26, Color3.fromRGB(255, 58, 92), 0.65, 0.62)
			if z.EnrageParts then
				for _, ep in ipairs(z.EnrageParts) do
					if ep.Parent then ep.Color = Color3.fromRGB(255, 244, 168) end
				end
			end
			spawnBossMinionNear("PyroJuggernaut", z.Wave, pos)
			spawnBossMinionNear("AetherSentinel", z.Wave, pos)
			spawnBossMinionNear("VoidWraith", z.Wave, pos)
		elseif now >= z.NextAbilityAt then
			z.NextAbilityAt = now + (z.Phase2Triggered and 5.8 or 8.0)
			if math.random() < 0.58 then
				z.AbilityWarning = "INCOMING: SINGULARITY COLLAPSE — EVADE 28 STUDS!"
				z.AbilityWarningUntil = now + 2.8
				playZombieGroan(z, true)
				spawnShockwaveRing(pos, 28, Color3.fromRGB(255, 206, 56), 0.72, 0.48)
				spawnShockwaveRing(pos, 20, Color3.fromRGB(88, 244, 255), 0.52, 0.82)
				for _, pl in ipairs(Players:GetPlayers()) do
					local rt, hm = getLivingPlayerInfo(pl)
					if rt and hm and (rt.Position - pos).Magnitude <= 27 then
						dealDamageToPlayer(pl, hm, math.max(8, hm.MaxHealth * 0.11))
					end
				end
				if coreDist <= 27 and callbacks then
					callbacks.OnCoreDamaged(math.floor(z.StructureDamage * 1.35), "Singularity Emperor Collapse")
				end
			else
				z.ShieldPhaseUntil = now + 3.8
				z.AbilityWarning = "IMPERIAL GUARD RIFT — PYRO & AETHER GUARDIANS SUMMONED!"
				z.AbilityWarningUntil = now + 3.8
				playZombieGroan(z, true)
				spawnShockwaveRing(pos, 16, Color3.fromRGB(255, 196, 56), 0.50, 1.05)
				spawnBossMinionNear("PyroJuggernaut", z.Wave, pos)
				spawnBossMinionNear("AetherSentinel", z.Wave, pos)
			end
		end

	-- 11. WAVE 35 OMEGA HORIZON BOSS: THE ABYSSAL SOVEREIGN (Tectonic Collapse, Armored Vanguard Rift & Ironclad Overdrive!)
	elseif z.ZombieType == "Boss_AbyssalSovereign" then
		if not z.Phase2Triggered and hpRatio <= 0.50 then
			z.Phase2Triggered = true
			z.WalkSpeed *= 1.30
			z.ChaseSpeed *= 1.30
			z.AbilityWarning = "PHASE 2 — IRONCLAD OVERDRIVE ENGAGED!"
			z.AbilityWarningUntil = now + 5.5
			playZombieGroan(z, true)
			spawnShockwaveRing(pos, 38, Color3.fromRGB(238, 152, 54), 0.88, 0.38)
			spawnShockwaveRing(pos, 26, Color3.fromRGB(186, 56, 52), 0.66, 0.60)
			if z.EnrageParts then
				for _, ep in ipairs(z.EnrageParts) do
					if ep.Parent then ep.Color = Color3.fromRGB(255, 198, 92) end
				end
			end
			spawnBossMinionNear("PyroJuggernaut", z.Wave, pos)
			spawnBossMinionNear("PyroJuggernaut", z.Wave, pos)
			spawnBossMinionNear("AetherSentinel", z.Wave, pos)
		elseif now >= z.NextAbilityAt then
			z.NextAbilityAt = now + (z.Phase2Triggered and 5.4 or 7.6)
			if math.random() < 0.56 then
				z.AbilityWarning = "INCOMING: TECTONIC COLLAPSE — CLEAR 30 STUDS!"
				z.AbilityWarningUntil = now + 2.8
				playZombieGroan(z, true)
				spawnShockwaveRing(pos, 30, Color3.fromRGB(238, 152, 54), 0.74, 0.45)
				spawnShockwaveRing(pos, 22, Color3.fromRGB(186, 56, 52), 0.54, 0.78)
				for _, pl in ipairs(Players:GetPlayers()) do
					local rt, hm = getLivingPlayerInfo(pl)
					if rt and hm and (rt.Position - pos).Magnitude <= 30 then
						dealDamageToPlayer(pl, hm, math.max(9, hm.MaxHealth * 0.12))
					end
				end
				if coreDist <= 30 and callbacks then
					callbacks.OnCoreDamaged(math.floor(z.StructureDamage * 1.40), "Abyssal Sovereign Tectonic Collapse")
				end
			else
				z.ShieldPhaseUntil = now + 4.0
				z.AbilityWarning = "ARMORED VANGUARD RIFT — HEAVY ASSAULT COLUMN DEPLOYED!"
				z.AbilityWarningUntil = now + 4.0
				playZombieGroan(z, true)
				spawnShockwaveRing(pos, 18, Color3.fromRGB(218, 146, 56), 0.52, 1.00)
				spawnBossMinionNear("PyroJuggernaut", z.Wave, pos)
				spawnBossMinionNear("AetherSentinel", z.Wave, pos)
				spawnBossMinionNear("VoidWraith", z.Wave, pos)
			end
		end
	end
end

local function broadcastLiveBossState(now: number)
	if not bossStateRemote then
		return
	end
	local topBoss: ActiveZombie? = nil
	for _, z in pairs(activeZombies) do
		if z.IsBoss and not z.Dead and z.Model.Parent and z.Humanoid.Health > 0 then
			if not topBoss or z.Humanoid.MaxHealth > topBoss.Humanoid.MaxHealth then
				topBoss = z
			end
		end
	end
	if topBoss then
		lastBossWasActive = true
		local cfg = topBoss.Config or {}
		local warnText = (now < topBoss.AbilityWarningUntil) and topBoss.AbilityWarning or ""
		bossStateRemote:FireAllClients({
			Active = true,
			Name = cfg.Name or topBoss.ZombieType,
			Subtitle = cfg.Subtitle or "Campaign Boss",
			HP = math.max(0, math.floor(topBoss.Humanoid.Health)),
			MaxHP = math.max(1, math.floor(topBoss.Humanoid.MaxHealth)),
			Phase = topBoss.Phase2Triggered and 2 or 1,
			AccentColor = cfg.AccentColor or Color3.fromRGB(235, 86, 255),
			AbilityWarning = warnText,
			ShieldActive = (topBoss.ZombieType == "Boss_Warlord" and now < topBoss.ShieldPhaseUntil),
		})
	elseif lastBossWasActive then
		lastBossWasActive = false
		bossStateRemote:FireAllClients({ Active = false })
	end
end

local function stepAI(dt: number)
	local now = os.clock()

	bossBroadcastAccum += dt
	if bossBroadcastAccum >= 0.25 then
		bossBroadcastAccum = 0
		broadcastLiveBossState(now)
	end

	for model, z in pairs(activeZombies) do
		if z.Dead or not model.Parent then
			activeZombies[model] = nil
			continue
		end
		if z.Humanoid.Health <= 0 then
			handleZombieDeath(z, nil)
			continue
		end

		local pos = z.RootPart.Position
		if pos.Y < -25 then
			handleZombieDeath(z, nil)
			continue
		end

		-- Apply brief stagger slow during hit reaction (scaled by archetype stagger resistance)
		local hitSlowMult = (now < z.HitReactUntil) and (1.0 - 0.35 * z.StaggerResist) or 1.0

		-- If currently executing an attack swing (windup -> strike -> recovery), finish it cleanly
		if processActiveAttack(z, now) then
			continue
		end

		local detectRange = z.DetectRange
		local loseRange = z.LoseRange

		-- Ambient outer-world stray zombies patrol their POI and only chase nearby explorers (never march on Power Core!)
		if z.IsAmbientStray then
			local strayDetect = math.max(36, z.PatrolRadius + 8)
			local strayLose = strayDetect + 24
			local targetPlayer: Player? = nil
			local targetRoot: BasePart? = nil
			local playerDist = math.huge

			if z.ChasingPlayer then
				local cRoot = getLivingPlayerInfo(z.ChasingPlayer)
				if cRoot then
					local d = (cRoot.Position - pos).Magnitude
					local homeDist = (cRoot.Position - z.HomePos).Magnitude
					if d <= strayLose and homeDist <= (z.PatrolRadius + 48) then
						targetPlayer = z.ChasingPlayer
						targetRoot = cRoot
						playerDist = d
					else
						z.ChasingPlayer = nil
					end
				else
					z.ChasingPlayer = nil
				end
			end

			local nearestP, nearestR, _, nearestDist = findNearestLivingPlayer(pos, strayDetect)
			if nearestP and nearestR and (not targetPlayer or nearestDist + 4 < playerDist) then
				targetPlayer = nearestP
				targetRoot = nearestR
				playerDist = nearestDist
				z.ChasingPlayer = nearestP
			end

			if targetPlayer and targetRoot then
				if playerDist <= z.Config.AttackRange then
					if now >= z.NextAttackAllowedAt then
						beginAttack(z, "Player", targetPlayer, now)
					else
						setAIState(z, "Idle")
						z.Humanoid:MoveTo(pos)
					end
				else
					setAIState(z, "Chase")
					z.Humanoid.WalkSpeed = z.ChaseSpeed * hitSlowMult
					z.Humanoid:MoveTo(targetRoot.Position)
				end
			else
				local homeDist = Vector3.new(pos.X - z.HomePos.X, 0, pos.Z - z.HomePos.Z).Magnitude
				if homeDist > 6 then
					setAIState(z, "Walk")
					z.Humanoid.WalkSpeed = z.WalkSpeed * 0.78 * hitSlowMult
					z.Humanoid:MoveTo(z.HomePos)
				else
					setAIState(z, "Idle")
					z.Humanoid:MoveTo(pos)
				end
			end
			continue
		end

		-- Step 1: Enter courtyard through assigned breach gate (attack wooden log barrier first if intact!)
		if not z.HasEnteredCourtyard then
			local gateDist = Vector3.new(pos.X - z.GateWaypoint.X, 0, pos.Z - z.GateWaypoint.Z).Magnitude
			local flatCoreDist = Vector3.new(pos.X - corePosition.X, 0, pos.Z - corePosition.Z).Magnitude
			if gateDist <= 9 or flatCoreDist <= 68 then
				z.HasEnteredCourtyard = true
			elseif z.IsBoss then
				-- Bosses trigger Phase 2 Enrage / Rally / Abilities even if sniped outside the outer gate!
				local _, nr = findNearestLivingPlayer(pos, detectRange)
				stepSpecialAndBossAbilities(z, now, nr, flatCoreDist)
			end
			if not z.HasEnteredCourtyard then
				local blockedByGate = false
				if defenseServiceRef and z.SpawnSide then
					local isBlocking, barrierPos = defenseServiceRef.GetEntranceBarrierInfo(z.SpawnSide)
					if isBlocking and barrierPos then
						local isNS = (z.SpawnSide == "North" or z.SpawnSide == "South")
						local perpDist = isNS and math.abs(pos.Z - barrierPos.Z) or math.abs(pos.X - barrierPos.X)
						local latDist = isNS and math.abs(pos.X - barrierPos.X) or math.abs(pos.Z - barrierPos.Z)
						if perpDist <= (z.Config.AttackRange + 2.6) and latDist <= 12.5 then
							blockedByGate = true
							if now >= z.NextAttackAllowedAt then
								beginAttack(z, "Entrance", nil, now, z.SpawnSide, barrierPos)
							else
								setAIState(z, "Idle")
								z.Humanoid:MoveTo(pos)
							end
						else
							-- March directly toward the gate's wooden log barrier
							blockedByGate = true
							setAIState(z, "Walk")
							z.Humanoid.WalkSpeed = z.WalkSpeed * hitSlowMult
							local aimPos = Vector3.new(barrierPos.X, pos.Y, barrierPos.Z)
							z.Humanoid:MoveTo(aimPos)
						end
					end
				end
				if not blockedByGate then
					setAIState(z, "Walk")
					z.Humanoid.WalkSpeed = z.WalkSpeed * hitSlowMult
					z.Humanoid:MoveTo(z.GateWaypoint)
				end
			end
		end

		if z.HasEnteredCourtyard then
			-- Validate or acquire nearby player target with wave-scaled detection & hysteresis
			local targetPlayer: Player? = nil
			local targetRoot: BasePart? = nil
			local playerDist = math.huge

			if z.ChasingPlayer then
				local cRoot = getLivingPlayerInfo(z.ChasingPlayer)
				if cRoot then
					local d = (cRoot.Position - pos).Magnitude
					if d <= loseRange then
						targetPlayer = z.ChasingPlayer
						targetRoot = cRoot
						playerDist = d
					else
						z.ChasingPlayer = nil
					end
				else
					z.ChasingPlayer = nil
				end
			end

			local nearestP, nearestR, _, nearestDist = findNearestLivingPlayer(pos, detectRange)
			if nearestP and nearestR and (not targetPlayer or nearestDist + 5 < playerDist) then
				targetPlayer = nearestP
				targetRoot = nearestR
				playerDist = nearestDist
				z.ChasingPlayer = nearestP
			end

			local coreDist = Vector3.new(pos.X - corePosition.X, 0, pos.Z - corePosition.Z).Magnitude
			local playerPriorityBonus = (z.ZombieType == "Elite" or z.ZombieType == "Runner" or z.ZombieType == "Mutant") and 24 or 16

			-- Trigger Special Infected & Multi-Phase Boss abilities!
			if z.IsBoss or z.ZombieType == "Toxic" or z.ZombieType == "Mutant" then
				stepSpecialAndBossAbilities(z, now, targetRoot, coreDist)
			end

			-- Active Mutant Bull-Rush Charge overrides normal walk speed
			if z.ZombieType == "Mutant" and now < z.ChargeUntil then
				setAIState(z, "Chase")
				local mult = (z.Config and z.Config.ChargeSpeedMult) or 2.08
				z.Humanoid.WalkSpeed = math.min(34, z.ChaseSpeed * mult)
				z.Humanoid:MoveTo(pos + z.ChargeDir * 20)
				continue
			end

			if targetPlayer and targetRoot and (playerDist < coreDist + playerPriorityBonus) then
				-- Player detected: aggressive chase or attack
				if playerDist <= z.Config.AttackRange then
					if now >= z.NextAttackAllowedAt then
						beginAttack(z, "Player", targetPlayer, now)
					else
						setAIState(z, "Idle")
						z.Humanoid:MoveTo(pos)
					end
				else
					setAIState(z, "Chase")
					z.Humanoid.WalkSpeed = z.ChaseSpeed * hitSlowMult
					navigateToward(z, targetRoot.Position, now)
				end
			elseif #Players:GetPlayers() > 0 then
				-- No player nearby: advance toward the Base Power Core (Elites/Runners still sprint aggressively)
				if coreDist <= (coreAttackRadius + z.Config.AttackRange * 0.55) then
					if now >= z.NextAttackAllowedAt then
						beginAttack(z, "Core", nil, now)
					else
						setAIState(z, "Idle")
						z.Humanoid:MoveTo(pos)
					end
				else
					local sprintToCore = (z.ZombieType == "Elite" or (z.ZombieType == "Runner" and z.Wave >= 2))
					setAIState(z, sprintToCore and "Chase" or "Walk")
					z.Humanoid.WalkSpeed = (sprintToCore and z.ChaseSpeed or z.WalkSpeed) * hitSlowMult
					navigateToward(z, corePosition, now)
				end
			else
				-- No active target: return smoothly to Idle
				setAIState(z, "Idle")
				z.Humanoid:MoveTo(pos)
			end
		end

		-- Obstacle avoidance & anti-stuck recovery (only while actively trying to move)
		local moved = (pos - z.LastPos).Magnitude
		z.LastPos = pos
		if (z.AIState == "Walk" or z.AIState == "Chase") and moved < 0.35 then
			z.StuckTimer += dt
			-- If blocked directly against the intact Circular Barricade, attack it & never vault/climb over it!
			if z.HasEnteredCourtyard and z.StuckTimer >= 0.30 and defenseServiceRef then
				local barSide, barPos = defenseServiceRef.FindBlockingBarricadeNear(pos, z.Config.AttackRange + 2.0)
				if barSide and barPos then
					z.StuckTimer = 0
					if now >= z.NextAttackAllowedAt then
						beginAttack(z, "Barricade", nil, now, barSide, barPos)
					else
						setAIState(z, "Idle")
						z.Humanoid:MoveTo(pos)
					end
					continue
				end
			end
			if z.StuckTimer >= 0.80 then
				z.StuckTimer = 0
				-- Never allow zombies to jump over an adjacent intact circular barricade
				local nearBar = defenseServiceRef and defenseServiceRef.FindBlockingBarricadeNear(pos, 7.5)
				if not nearBar then
					z.Humanoid.Jump = true
				end
				table.clear(z.Waypoints)
				z.LastPathComputeAt = 0
				local sidestep = Vector3.new(math.random(-7, 7), 0, math.random(-7, 7))
				z.Humanoid:MoveTo(pos + sidestep)
			end
		else
			z.StuckTimer = 0
		end
	end
end

-- Advanced biomechanical procedural zombie animation engine:
--   * Smooth continuous Idle <-> Walk <-> Aggressive Sprint transitions (MoveBlend + ChaseBlend)
--   * Hunched forward-leaning chase posture, asymmetric reaching/swinging arms, irregular shoulder instability & foot-drag hitch
--   * Dedicated 3-style Attacks (1: Lunge Grab, 2: Overhead/Diagonal Claw Slash, 3: Jaw-Chomping Bite) with explicit Windup -> Impact -> Recovery
--   * Stride-matched foot cadence & anatomically accurate swing-phase knee flexion across all 6 zombie archetypes
local function stepProceduralAnimation(dt: number)
	local now = os.clock()
	local blendAlpha = math.clamp(dt * 15, 0, 1)
	local stateBlendRate = math.clamp(dt * 5.2, 0, 1)

	for _, z in pairs(activeZombies) do
		if z.Dead then
			continue
		end

		local speed = Vector3.new(z.RootPart.AssemblyLinearVelocity.X, 0, z.RootPart.AssemblyLinearVelocity.Z).Magnitude
		local s = z.Scale
		local limp = z.LimpSide

		-- Smoothly blend movement & chase intensity so Idle <-> Walk <-> Sprint transitions never snap
		local targetMove = (z.AIState ~= "Attack" and speed > 0.35) and math.clamp((speed - 0.35) / 2.4, 0, 1) or 0
		local targetChase = (z.AIState == "Chase" and speed > 1.0) and 1 or 0
		z.MoveBlend += (targetMove - z.MoveBlend) * math.clamp(dt * 7.5, 0, 1)
		z.ChaseBlend += (targetChase - z.ChaseBlend) * stateBlendRate

		-- Occasional eerie zombie head twitch
		if now >= z.NextTwitchAt then
			z.TwitchEndAt = now + 0.14
			z.TwitchDir = (math.random() > 0.5) and 1 or -1
			z.NextTwitchAt = now + 1.6 + math.random() * 3.0
		end
		local twitchRoll = (now < z.TwitchEndAt) and (math.rad(19) * z.TwitchDir) or 0

		-- Ambient groans: more frequent and more aggressive while chasing
		if now >= z.NextGroanAt then
			local chasing = (z.AIState == "Chase")
			playZombieGroan(z, chasing)
			local minGap = chasing and GROAN_CHASE_MIN_GAP or GROAN_IDLE_MIN_GAP
			local maxGap = chasing and GROAN_CHASE_MAX_GAP or GROAN_IDLE_MAX_GAP
			z.NextGroanAt = now + minGap + math.random() * (maxGap - minGap)
		end

		-- Advance asynchronous phase timers with physical stride-matched angular frequency
		z.IdlePhase += dt * (1.68 * z.AnimSpeedJitter)
		if speed > 0.35 then
			local strideLen = 7.4 * s
			if z.ZombieType == "Runner" or z.ZombieType == "Elite" or z.ZombieType == "Mutant" then
				strideLen = 8.9 * s
			elseif z.ZombieType == "Brute" or z.ZombieType == "Explosive" then
				strideLen = 8.4 * s
			elseif z.IsBoss then
				strideLen = 8.8 * s
			elseif z.ZombieType == "Strong" then
				strideLen = 7.8 * s
			elseif z.ChaseBlend > 0.4 then
				strideLen = 7.8 * s
			end
			local omega = math.clamp((math.pi * 2 * speed) / math.max(2.5, strideLen), 2.4, 14.2)
			z.WalkPhase += dt * omega * z.AnimSpeedJitter
		end

		-- Compute Idle pose first so locomotion blends seamlessly in/out of rest
		local sway1 = math.sin(z.IdlePhase)
		local sway2 = math.sin(z.IdlePhase * 1.63 + 1.1)

		local idleRoot = z.RestC0.RootJoint
			* CFrame.new(sway1 * 0.04 * s, sway2 * 0.04 * s, 0)
			* CFrame.Angles(math.rad(-10) + sway2 * 0.04, sway1 * 0.05, math.rad(6 * limp) + sway1 * 0.06)
		local idleNeck = z.RestC0.Neck * CFrame.Angles(math.rad(7) + sway2 * 0.06, sway1 * 0.10, z.HeadTiltBias * 1.2 + twitchRoll)
		local idleLSh = z.RestC0.LeftShoulder * CFrame.Angles(math.rad(30) + sway1 * 0.07, 0, math.rad(-8))
		local idleRSh = z.RestC0.RightShoulder * CFrame.Angles(math.rad(38) - sway2 * 0.07, 0, math.rad(8))
		local idleLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(30) + sway2 * 0.05, 0, 0)
		local idleREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(36) - sway1 * 0.05, 0, 0)
		local idleLHip = z.RestC0.LeftHip * CFrame.Angles(math.rad(4), 0, math.rad(-2))
		local idleRHip = z.RestC0.RightHip * CFrame.Angles(math.rad(-4), 0, math.rad(2))
		local idleLKnee = z.RestC0.LeftKnee * CFrame.Angles(math.rad(-10), 0, 0)
		local idleRKnee = z.RestC0.RightKnee * CFrame.Angles(math.rad(-12), 0, 0)

		local tRoot = idleRoot
		local tNeck = idleNeck
		local tLSh = idleLSh
		local tRSh = idleRSh
		local tLEl = idleLEl
		local tREl = idleREl
		local tLHip = idleLHip
		local tRHip = idleRHip
		local tLKnee = idleLKnee
		local tRKnee = idleRKnee

		local biteJawScaleY = 1.0

		if z.AIState == "Attack" then
			-- Dedicated 3-style attack animations with explicit Windup (0..0.34) -> Impact (0.34..0.64) -> Recovery (0.64..1.0)
			local dur = math.max(0.25, z.AttackDuration)
			local p = math.clamp((now - z.AttackStartedAt) / dur, 0, 1)
			local side = z.AttackSide

			-- Smooth phase envelopes for Windup, Strike Apex, and Recovery
			local windup = (p < 0.34) and math.sin((p / 0.34) * math.pi * 0.5) or math.max(0, 1 - (p - 0.34) / 0.14)
			local strike = (p >= 0.30 and p <= 0.72) and math.sin(math.clamp((p - 0.30) / 0.42, 0, 1) * math.pi) or 0
			local recover = (p > 0.64) and math.sin(((p - 0.64) / 0.36) * math.pi) or 0

			if z.AttackStyle == 1 then
				-- ATTACK 1: LUNGE ATTACK — coils back, then lunges upper body forward with grabbing outstretched arms & torso twist
				local torsoPitch = math.rad(14 * windup - 35 * strike - 10 * recover)
				local torsoYaw = math.rad(side * (-12 * windup + 18 * strike))
				local forwardZ = (-0.68 * strike + 0.18 * windup - 0.14 * recover) * s
				local dropY = (-0.18 * strike - 0.10 * windup) * s

				tRoot = z.RestC0.RootJoint
					* CFrame.new(side * 0.08 * strike * s, dropY, forwardZ)
					* CFrame.Angles(torsoPitch, torsoYaw, math.rad(side * 8 * strike))
				tNeck = z.RestC0.Neck * CFrame.Angles(math.rad(-10 * windup + 18 * strike), -torsoYaw * 0.6, z.HeadTiltBias * 0.5)

				-- Asymmetric grabbing lunge: lead arm thrusts straight ahead, secondary arm reaches slightly lower
				local leadPitch = math.rad(46 * windup + 124 * strike + 52 * recover)
				local offPitch = math.rad(34 * windup + 102 * strike + 44 * recover)
				local lPitch = (side < 0) and leadPitch or offPitch
				local rPitch = (side > 0) and leadPitch or offPitch

				tLSh = z.RestC0.LeftShoulder * CFrame.Angles(lPitch, math.rad(22 * strike), math.rad(-18 * windup + 10 * strike))
				tRSh = z.RestC0.RightShoulder * CFrame.Angles(rPitch, math.rad(-22 * strike), math.rad(18 * windup - 10 * strike))
				tLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(62 * windup + 14 * strike + 38 * recover), 0, 0)
				tREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(62 * windup + 14 * strike + 38 * recover), 0, 0)

				tLHip = z.RestC0.LeftHip * CFrame.Angles(math.rad(26 * strike - 12 * windup), 0, math.rad(-4))
				tRHip = z.RestC0.RightHip * CFrame.Angles(math.rad(-28 * strike + 10 * windup), 0, math.rad(4))
				tLKnee = z.RestC0.LeftKnee * CFrame.Angles(math.rad(-32 * strike - 24 * windup - 14), 0, 0)
				tRKnee = z.RestC0.RightKnee * CFrame.Angles(math.rad(-24 * strike - 24 * windup - 14), 0, 0)

			elseif z.AttackStyle == 2 then
				-- ATTACK 2: CLAWING SLASH — raises slashing arm high overhead/outward, twists torso, slashes diagonally down across target
				local torsoPitch = math.rad(16 * windup - 28 * strike - 8 * recover)
				local torsoYaw = math.rad(side * (-26 * windup + 30 * strike + 10 * recover))
				local slashPitch = math.rad(154 * windup + 34 * strike + 58 * recover)
				local slashYaw = math.rad(side * (16 * windup - 34 * strike))
				local slashRoll = math.rad(side * (30 * windup - 14 * strike))
				local offPitch = math.rad(42 + 24 * strike - 18 * windup)

				tRoot = z.RestC0.RootJoint
					* CFrame.new(-side * 0.12 * strike * s, -0.14 * strike * s, (-0.46 * strike + 0.14 * windup) * s)
					* CFrame.Angles(torsoPitch, torsoYaw, math.rad(-side * 12 * strike + side * 8 * windup))
				tNeck = z.RestC0.Neck * CFrame.Angles(math.rad(14 * strike), -torsoYaw * 0.55, z.HeadTiltBias * 0.5)

				if side > 0 then
					-- Right arm overhead/diagonal claw slash
					tRSh = z.RestC0.RightShoulder * CFrame.Angles(slashPitch, slashYaw, slashRoll)
					tREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(66 * windup + 18 * strike + 34 * recover), 0, 0)
					tLSh = z.RestC0.LeftShoulder * CFrame.Angles(offPitch, math.rad(10), math.rad(-16 - 14 * strike))
					tLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(42), 0, 0)
				else
					-- Left arm overhead/diagonal claw slash
					tLSh = z.RestC0.LeftShoulder * CFrame.Angles(slashPitch, slashYaw, slashRoll)
					tLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(66 * windup + 18 * strike + 34 * recover), 0, 0)
					tRSh = z.RestC0.RightShoulder * CFrame.Angles(offPitch, math.rad(-10), math.rad(16 + 14 * strike))
					tREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(42), 0, 0)
				end

				tLHip = z.RestC0.LeftHip * CFrame.Angles(math.rad(-20 * strike * side), 0, math.rad(-4))
				tRHip = z.RestC0.RightHip * CFrame.Angles(math.rad(20 * strike * side), 0, math.rad(4))
				tLKnee = z.RestC0.LeftKnee * CFrame.Angles(math.rad(-24 * strike - 16), 0, 0)
				tRKnee = z.RestC0.RightKnee * CFrame.Angles(math.rad(-24 * strike - 16), 0, 0)

			else
				-- ATTACK 3: BITING CHOMP — spreads arms to grab prey, cocks head back with wide-open jaw, then lunges head & snaps jaw shut!
				local torsoPitch = math.rad(18 * windup - 34 * strike - 6 * recover)
				local gnashYaw = math.sin(p * math.pi * 6) * math.rad(12) * strike
				local headPitch = math.rad(24 * windup - 36 * strike + 10 * recover)

				-- Open mouth wide on windup, snap violently shut at bite strike apex!
				if p < 0.36 then
					biteJawScaleY = 1.0 + 0.92 * windup
				elseif p < 0.56 then
					biteJawScaleY = 0.52
				else
					biteJawScaleY = 1.0
				end

				tRoot = z.RestC0.RootJoint
					* CFrame.new(0, (-0.16 * strike) * s, (-0.62 * strike + 0.16 * windup) * s)
					* CFrame.Angles(torsoPitch, gnashYaw * 0.4, math.rad(6 * limp))
				tNeck = z.RestC0.Neck * CFrame.Angles(headPitch, gnashYaw, z.HeadTiltBias * 0.4 + math.rad(side * 12 * strike))

				-- Arms spread wide during windup, then clamp inward as if grabbing player's shoulders during bite!
				tLSh = z.RestC0.LeftShoulder * CFrame.Angles(math.rad(68 * windup + 88 * strike + 46 * recover), math.rad(-24 * windup + 34 * strike), math.rad(-32 * windup + 12 * strike))
				tRSh = z.RestC0.RightShoulder * CFrame.Angles(math.rad(68 * windup + 88 * strike + 46 * recover), math.rad(24 * windup - 34 * strike), math.rad(32 * windup - 12 * strike))
				tLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(28 * windup + 64 * strike + 32 * recover), 0, 0)
				tREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(28 * windup + 64 * strike + 32 * recover), 0, 0)

				tLHip = z.RestC0.LeftHip * CFrame.Angles(math.rad(20 * strike), 0, math.rad(-4))
				tRHip = z.RestC0.RightHip * CFrame.Angles(math.rad(-22 * strike), 0, math.rad(4))
				tLKnee = z.RestC0.LeftKnee * CFrame.Angles(math.rad(-28 * strike - 14), 0, 0)
				tRKnee = z.RestC0.RightKnee * CFrame.Angles(math.rad(-26 * strike - 14), 0, 0)
			end

		elseif z.MoveBlend > 0.02 then
			local moveBlend = z.MoveBlend
			local cb = z.ChaseBlend -- Smooth 0..1 intensity between normal Walk and Aggressive Sprint/Chase
			local ph = z.WalkPhase
			local st = math.sin(ph)
			local ct = math.cos(ph)
			local armLag = math.sin(ph - 0.55)
			local headLag = math.sin(ph - 0.72)
			-- Off-harmonic undead instability wave so running/walking never looks robotic or symmetrical
			local instab = math.sin(ph * 1.47 + z.InstabilityOffset)
			local strideDrop = st * st

			local wRoot, wNeck, wLSh, wRSh, wLEl, wREl, wLHip, wRHip, wLKnee, wRKnee

			if z.ZombieType == "Runner" or z.ZombieType == "Elite" then
				-- Predatory Feral Sprint / Elite Apex Hunt:
				-- Deep forward hunter hunch, forward-tilted lock-on head, asymmetric reaching + slashing arms, unstable ferocious stride
				local isElite = (z.ZombieType == "Elite")
				local lean = math.rad(-20 - 11 * cb) + math.cos(2 * ph) * 0.06
				local strideAmp = (isElite and 0.78 or 0.74) + 0.18 * cb
				local yDrop = -strideDrop * (0.16 + 0.09 * cb) * s
				local xShift = (ct + instab * 0.25) * 0.12 * s
				local forwardSurge = (-0.08 - 0.12 * cb) * s

				wRoot = z.RestC0.RootJoint
					* CFrame.new(xShift, yDrop, forwardSurge)
					* CFrame.Angles(lean, st * (0.16 + 0.08 * cb) + instab * 0.06, -ct * 0.10 + instab * 0.08 + math.rad(4 * limp))
				-- Head pitches slightly down/forward relative to hunched torso, staring dead ahead with jagged twitch
				wNeck = z.RestC0.Neck * CFrame.Angles(math.rad(16 - 5 * cb) + headLag * 0.10, -st * 0.10 + twitchRoll * 0.3, z.HeadTiltBias * 0.6 + instab * 0.08 + twitchRoll * 0.7)

				-- Asymmetric predatory chase arms: one lead claw reaching out, trailing arm pumping hard for momentum
				local leadBase = math.rad((isElite and 68 or 54) + 46 * cb)
				local trailBase = math.rad((isElite and 42 or 36) + 28 * cb)
				local lBase = (limp > 0) and leadBase or trailBase
				local rBase = (limp < 0) and leadBase or trailBase
				local lSwing = (limp > 0) and (0.34 + 0.16 * cb) or (0.64 + 0.22 * cb)
				local rSwing = (limp < 0) and (0.34 + 0.16 * cb) or (0.64 + 0.22 * cb)

				wLSh = z.RestC0.LeftShoulder * CFrame.Angles(lBase - st * lSwing, math.rad(12 * cb), math.rad(-10) - instab * 0.10)
				wRSh = z.RestC0.RightShoulder * CFrame.Angles(rBase + st * rSwing, math.rad(-12 * cb), math.rad(10) + instab * 0.10)
				wLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(46 + 14 * cb) - armLag * 0.36, 0, 0)
				wREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(52 + 12 * cb) + armLag * 0.36, 0, 0)

				-- Heavy uncoordinated predator legs with high swing-phase heel tuck
				local lHipAng = st * strideAmp
				local rHipAng = -st * strideAmp
				local lKneeAng = -math.max(0, ct) * (0.86 + 0.16 * cb) - 0.16 - math.max(0, st * -ct) * 0.22
				local rKneeAng = -math.max(0, -ct) * (0.86 + 0.16 * cb) - 0.16 - math.max(0, -st * ct) * 0.22

				wLHip = z.RestC0.LeftHip * CFrame.Angles(lHipAng, 0, math.rad(-4))
				wRHip = z.RestC0.RightHip * CFrame.Angles(rHipAng, 0, math.rad(4))
				wLKnee = z.RestC0.LeftKnee * CFrame.Angles(lKneeAng, 0, 0)
				wRKnee = z.RestC0.RightKnee * CFrame.Angles(rKneeAng, 0, 0)

			elseif z.ZombieType == "Brute" or z.IsBoss then
				-- Heavy Juggernaut Charge / Multi-Boss Dread March: massive hunched charge, rolling shoulders & earth-shaking footsteps
				local isBoss = z.IsBoss
				local lean = math.rad((isBoss and -12 or -15) - 9 * cb) + math.cos(2 * ph) * 0.05
				local rollAmp = (isBoss and 0.15 or 0.20) + 0.05 * cb
				local latShift = (ct + instab * 0.20) * (isBoss and 0.23 or 0.26) * s
				local yDrop = -strideDrop * ((isBoss and 0.22 or 0.21) + 0.06 * cb) * s

				wRoot = z.RestC0.RootJoint
					* CFrame.new(latShift, yDrop, -0.10 * cb * s)
					* CFrame.Angles(lean, st * (0.15 + 0.06 * cb), -ct * rollAmp + instab * 0.06)
				wNeck = z.RestC0.Neck * CFrame.Angles(math.rad((isBoss and 8 or 11) - 4 * cb) + headLag * 0.07, -st * 0.09, z.HeadTiltBias * 0.45 + ct * 0.09 + twitchRoll * 0.5)

				-- Asymmetric battering arms: lead fist drives forward when charging, off-arm heaves heavily
				local lBase = (limp > 0) and math.rad((isBoss and 36 or 46) + 42 * cb) or math.rad((isBoss and 28 or 34) + 26 * cb)
				local rBase = (limp < 0) and math.rad((isBoss and 36 or 46) + 42 * cb) or math.rad((isBoss and 28 or 34) + 26 * cb)
				local armSwing = (isBoss and 0.36 or 0.44) + 0.16 * cb
				wLSh = z.RestC0.LeftShoulder * CFrame.Angles(lBase - st * armSwing, math.rad(8), math.rad(-15))
				wRSh = z.RestC0.RightShoulder * CFrame.Angles(rBase + st * armSwing, math.rad(-8), math.rad(15))
				wLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(40 + 12 * cb) - armLag * 0.26, 0, 0)
				wREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(44 + 10 * cb) + armLag * 0.26, 0, 0)

				local strideAmp = (isBoss and 0.54 or 0.62) + 0.12 * cb
				local lHipAng = st * strideAmp
				local rHipAng = -st * strideAmp
				local lKneeAng = -math.max(0, ct) * 0.72 - 0.16 - math.max(0, st * -ct) * 0.24
				local rKneeAng = -math.max(0, -ct) * 0.72 - 0.16 - math.max(0, -st * ct) * 0.24

				wLHip = z.RestC0.LeftHip * CFrame.Angles(lHipAng, 0, math.rad(-6))
				wRHip = z.RestC0.RightHip * CFrame.Angles(rHipAng, 0, math.rad(6))
				wLKnee = z.RestC0.LeftKnee * CFrame.Angles(lKneeAng, 0, 0)
				wRKnee = z.RestC0.RightKnee * CFrame.Angles(rKneeAng, 0, 0)

			else
				-- Walker & Strong Enforcer: 3 distinct undead walk styles that smoothly escalate into a hunched,
				-- unstable, asymmetric-arm aggressive chase sprint (via cb = ChaseBlend)!
				local isStrong = (z.ZombieType == "Strong")
				local style = z.WalkStyle
				if style == 1 then
					-- STYLE 1: DRAGGING LIMP — injured leg drags behind even when sprinting aggressively, hunched shoulder dip
					local goodStride = 0.62 + 0.20 * cb
					local dragStride = 0.30 + 0.24 * cb

					local lHipAng = (limp < 0) and (st * dragStride - 0.18) or (st * goodStride)
					local rHipAng = (limp > 0) and (-st * dragStride - 0.18) or (-st * goodStride)
					local lKneeAng = (limp < 0)
						and (-0.24 - math.max(0, ct) * (0.28 + 0.20 * cb))
						or (-math.max(0, ct) * (0.76 + 0.14 * cb) - 0.14 - math.max(0, st * -ct) * 0.18)
					local rKneeAng = (limp > 0)
						and (-0.24 - math.max(0, -ct) * (0.28 + 0.20 * cb))
						or (-math.max(0, -ct) * (0.76 + 0.14 * cb) - 0.14 - math.max(0, -st * ct) * 0.18)

					local limpDip = math.max(0, ct * limp) * (0.18 + 0.05 * cb) * s
					local yDrop = -strideDrop * (0.12 + 0.06 * cb) * s - limpDip
					local xShift = (ct + instab * 0.25) * 0.14 * s - limp * 0.06 * s

					wRoot = z.RestC0.RootJoint
						* CFrame.new(xShift, yDrop, -0.10 * cb * s)
						* CFrame.Angles(math.rad(-14 - 13 * cb) + math.cos(2 * ph) * 0.05, st * (0.11 + 0.07 * cb) + instab * 0.05, math.rad(-11 * limp) - ct * 0.12 + instab * 0.07)
					wNeck = z.RestC0.Neck * CFrame.Angles(math.rad(10 - 3 * cb) + headLag * 0.10, math.rad(7 * limp) - st * 0.07, z.HeadTiltBias + math.rad(8 * limp) + twitchRoll)

					-- Asymmetric arms: good arm reaches straight ahead toward prey; injured arm swings wildly lower
					local lArmBase = (limp < 0) and math.rad(28 + 26 * cb) or math.rad(74 + 26 * cb)
					local rArmBase = (limp > 0) and math.rad(28 + 26 * cb) or math.rad(74 + 26 * cb)
					local lSwing = (limp < 0) and (0.38 + 0.24 * cb) or (0.22 + 0.12 * cb)
					local rSwing = (limp > 0) and (0.38 + 0.24 * cb) or (0.22 + 0.12 * cb)
					wLSh = z.RestC0.LeftShoulder * CFrame.Angles(lArmBase - st * lSwing, math.rad(8 + 6 * cb), math.rad(-10) - instab * 0.08)
					wRSh = z.RestC0.RightShoulder * CFrame.Angles(rArmBase + st * rSwing, math.rad(-8 - 6 * cb), math.rad(10) + instab * 0.08)
					wLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(28 + 14 * cb) - armLag * 0.28, 0, 0)
					wREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(34 + 14 * cb) + armLag * 0.28, 0, 0)

					wLHip = z.RestC0.LeftHip * CFrame.Angles(lHipAng, 0, math.rad(-3))
					wRHip = z.RestC0.RightHip * CFrame.Angles(rHipAng, 0, math.rad(3))
					wLKnee = z.RestC0.LeftKnee * CFrame.Angles(lKneeAng, 0, 0)
					wRKnee = z.RestC0.RightKnee * CFrame.Angles(rKneeAng, 0, 0)

				elseif style == 2 then
					-- STYLE 2: HUNCHED REACHER — deeply hunched forward sprint, lead claw reaching far forward while off-arm pumps
					local strideAmp = 0.64 + 0.20 * cb
					local yDrop = -strideDrop * (0.16 + 0.06 * cb) * s
					local xShift = (ct + instab * 0.22) * 0.13 * s

					wRoot = z.RestC0.RootJoint
						* CFrame.new(xShift, yDrop, (-0.08 - 0.10 * cb) * s)
						* CFrame.Angles(math.rad(-19 - 10 * cb) + math.cos(2 * ph) * 0.06, st * (0.13 + 0.07 * cb), -ct * 0.10 + instab * 0.08 + math.rad(4 * limp))
					wNeck = z.RestC0.Neck * CFrame.Angles(math.rad(14 - 4 * cb) + headLag * 0.09, -st * 0.09, z.HeadTiltBias * 0.85 + twitchRoll)

					local lBase = (limp > 0) and math.rad(86 + 18 * cb) or math.rad(66 - 10 * cb)
					local rBase = (limp < 0) and math.rad(86 + 18 * cb) or math.rad(66 - 10 * cb)
					local lSw = (limp > 0) and (0.24 + 0.14 * cb) or (0.34 + 0.26 * cb)
					local rSw = (limp < 0) and (0.24 + 0.14 * cb) or (0.34 + 0.26 * cb)
					wLSh = z.RestC0.LeftShoulder * CFrame.Angles(lBase - st * lSw, math.rad(12), math.rad(-8))
					wRSh = z.RestC0.RightShoulder * CFrame.Angles(rBase + st * rSw, math.rad(-12), math.rad(8))
					wLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(24 + 16 * cb) + armLag * 0.30, 0, 0)
					wREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(30 + 16 * cb) - armLag * 0.30, 0, 0)

					-- Slight asymmetric drag on one foot so gait stays distinctly undead
					local lHipAng = st * (strideAmp * ((limp < 0) and 0.84 or 1.0))
					local rHipAng = -st * (strideAmp * ((limp > 0) and 0.84 or 1.0))
					local lKneeAng = -math.max(0, ct) * (0.80 + 0.14 * cb) - 0.16 - math.max(0, st * -ct) * 0.18
					local rKneeAng = -math.max(0, -ct) * (0.80 + 0.14 * cb) - 0.16 - math.max(0, -st * ct) * 0.18

					wLHip = z.RestC0.LeftHip * CFrame.Angles(lHipAng, 0, math.rad(-3))
					wRHip = z.RestC0.RightHip * CFrame.Angles(rHipAng, 0, math.rad(3))
					wLKnee = z.RestC0.LeftKnee * CFrame.Angles(lKneeAng, 0, 0)
					wRKnee = z.RestC0.RightKnee * CFrame.Angles(rKneeAng, 0, 0)

				else
					-- STYLE 3: UNSTABLE STAGGER — erratic dual-harmonic lurch, crooked hunched chase & flailing asymmetric shoulders
					local wobble = math.sin(ph * 2 + 0.6) * 0.38 + instab * 0.30
					local strideAmp = (isStrong and 0.64 or 0.60) + 0.22 * cb
					local yDrop = -strideDrop * (0.15 + 0.06 * cb) * s
					local xShift = (ct + wobble * 0.42) * 0.17 * s

					wRoot = z.RestC0.RootJoint
						* CFrame.new(xShift, yDrop, -0.09 * cb * s)
						* CFrame.Angles(math.rad(-13 - 13 * cb) + wobble * 0.09, st * (0.16 + 0.07 * cb) + wobble * 0.08, -ct * 0.16 + instab * 0.10 + math.rad(6 * limp))
					wNeck = z.RestC0.Neck * CFrame.Angles(math.rad(10 - 3 * cb) + headLag * 0.14, -st * 0.12, z.HeadTiltBias * 1.45 - ct * 0.12 + twitchRoll * 1.15)

					local lBase = (limp > 0) and math.rad(76 + 24 * cb) or math.rad(38 + 20 * cb)
					local rBase = (limp < 0) and math.rad(76 + 24 * cb) or math.rad(38 + 20 * cb)
					wLSh = z.RestC0.LeftShoulder * CFrame.Angles(lBase - st * (0.42 + 0.20 * cb), math.rad(10), math.rad(-14) - wobble * 0.15)
					wRSh = z.RestC0.RightShoulder * CFrame.Angles(rBase + st * (0.42 + 0.20 * cb), math.rad(-10), math.rad(14) + wobble * 0.15)
					wLEl = z.RestC0.LeftElbow * CFrame.Angles(math.rad(42 + 12 * cb) - armLag * 0.32, 0, 0)
					wREl = z.RestC0.RightElbow * CFrame.Angles(math.rad(36 + 14 * cb) + armLag * 0.30, 0, 0)

					local lHipAng = st * strideAmp
					local rHipAng = -st * (strideAmp * 0.86)
					local lKneeAng = -math.max(0, ct) * (0.76 + 0.14 * cb) - 0.15 - math.max(0, st * -ct) * 0.20
					local rKneeAng = -math.max(0, -ct) * (0.72 + 0.14 * cb) - 0.15 - math.max(0, -st * ct) * 0.20

					wLHip = z.RestC0.LeftHip * CFrame.Angles(lHipAng, 0, math.rad(-4))
					wRHip = z.RestC0.RightHip * CFrame.Angles(rHipAng, 0, math.rad(4))
					wLKnee = z.RestC0.LeftKnee * CFrame.Angles(lKneeAng, 0, 0)
					wRKnee = z.RestC0.RightKnee * CFrame.Angles(rKneeAng, 0, 0)
				end
			end

			-- Smoothly blend Idle -> Locomotion by smoothed MoveBlend
			if moveBlend >= 0.99 then
				tRoot, tNeck = wRoot, wNeck
				tLSh, tRSh, tLEl, tREl = wLSh, wRSh, wLEl, wREl
				tLHip, tRHip, tLKnee, tRKnee = wLHip, wRHip, wLKnee, wRKnee
			else
				tRoot = idleRoot:Lerp(wRoot, moveBlend)
				tNeck = idleNeck:Lerp(wNeck, moveBlend)
				tLSh = idleLSh:Lerp(wLSh, moveBlend)
				tRSh = idleRSh:Lerp(wRSh, moveBlend)
				tLEl = idleLEl:Lerp(wLEl, moveBlend)
				tREl = idleREl:Lerp(wREl, moveBlend)
				tLHip = idleLHip:Lerp(wLHip, moveBlend)
				tRHip = idleRHip:Lerp(wRHip, moveBlend)
				tLKnee = idleLKnee:Lerp(wLKnee, moveBlend)
				tRKnee = idleRKnee:Lerp(wRKnee, moveBlend)
			end
		end

		-- Animate 3D mouth jaw opening/snapping cleanly during Bite attacks (zero allocation when idle)
		if z.MouthPart and z.MouthBaseSize and z.MouthPart.Parent then
			local targetY = z.MouthBaseSize.Y * biteJawScaleY
			if math.abs(z.MouthPart.Size.Y - targetY) > 0.01 then
				z.MouthPart.Size = Vector3.new(z.MouthBaseSize.X, targetY, z.MouthBaseSize.Z)
			end
		end

		-- Layer Hit Reaction recoil smoothly on top (scaled by archetype stagger resistance)
		if now < z.HitReactUntil then
			local rem = math.clamp((z.HitReactUntil - now) / HIT_REACT_DURATION, 0, 1)
			local intensity = z.StaggerResist
			tRoot = tRoot * CFrame.Angles(math.rad(15 * rem * intensity), math.rad(12 * z.HitReactDir * rem * intensity), 0)
			tNeck = tNeck * CFrame.Angles(math.rad(22 * rem * intensity), math.rad(-10 * z.HitReactDir * rem * intensity), 0)
			tLSh = tLSh * CFrame.Angles(math.rad(-16 * rem * intensity), 0, math.rad(-14 * rem * intensity))
			tRSh = tRSh * CFrame.Angles(math.rad(-16 * rem * intensity), 0, math.rad(14 * rem * intensity))
		end

		-- Smoothly blend all 10 Motor6D joints for fluid transitions between states
		z.Motors.RootJoint.C0 = z.Motors.RootJoint.C0:Lerp(tRoot, blendAlpha)
		z.Motors.Neck.C0 = z.Motors.Neck.C0:Lerp(tNeck, blendAlpha)
		z.Motors.LeftShoulder.C0 = z.Motors.LeftShoulder.C0:Lerp(tLSh, blendAlpha)
		z.Motors.RightShoulder.C0 = z.Motors.RightShoulder.C0:Lerp(tRSh, blendAlpha)
		z.Motors.LeftElbow.C0 = z.Motors.LeftElbow.C0:Lerp(tLEl, blendAlpha)
		z.Motors.RightElbow.C0 = z.Motors.RightElbow.C0:Lerp(tREl, blendAlpha)
		z.Motors.LeftHip.C0 = z.Motors.LeftHip.C0:Lerp(tLHip, blendAlpha)
		z.Motors.RightHip.C0 = z.Motors.RightHip.C0:Lerp(tRHip, blendAlpha)
		z.Motors.LeftKnee.C0 = z.Motors.LeftKnee.C0:Lerp(tLKnee, blendAlpha)
		z.Motors.RightKnee.C0 = z.Motors.RightKnee.C0:Lerp(tRKnee, blendAlpha)
	end
end

function ZombieService.Init(cb: ZombieCallbacks)
	callbacks = cb
	setupCollisionGroups()
	zombiesFolder = ensureZombiesFolder()
	abilitiesFolder = ensureAbilitiesFolder()
	setupZombieCollisionGroups()

	local coreModel = Workspace:FindFirstChild("PowerCore")
	if coreModel then
		local corePart = coreModel:FindFirstChild("CorePart")
		if corePart and corePart:IsA("BasePart") then
			corePosition = Vector3.new(corePart.Position.X, 3, corePart.Position.Z)
		end
	end

	RunService.Heartbeat:Connect(function(dt)
		stepProceduralAnimation(dt)
		aiAccumulator += dt
		if aiAccumulator >= 0.16 then
			stepAI(aiAccumulator)
			aiAccumulator = 0
		end
	end)
end

function ZombieService.SpawnZombie(zombieType: string, wave: number, excludeFromQuota: boolean?): Model?
	local spawnsFolder = Workspace:FindFirstChild("ZombieSpawns")
	local spawnPads: { BasePart } = {}
	if spawnsFolder then
		for _, child in ipairs(spawnsFolder:GetChildren()) do
			if child:IsA("BasePart") then
				table.insert(spawnPads, child)
			end
		end
	end

	local spawnPos = Vector3.new(0, 6, -90)
	local gateWaypoint = Vector3.new(0, 3, -66)
	local spawnSide = "North"
	if #spawnPads > 0 then
		local chosen = spawnPads[math.random(1, #spawnPads)]
		if string.find(chosen.Name, "South") then
			spawnSide = "South"
		elseif string.find(chosen.Name, "East") then
			spawnSide = "East"
		elseif string.find(chosen.Name, "West") then
			spawnSide = "West"
		else
			spawnSide = "North"
		end
		local jitter = Vector3.new(math.random(-5, 5), 0, math.random(-5, 5))
		spawnPos = chosen.Position + Vector3.new(0, 4, 0) + jitter
		local attr = chosen:GetAttribute("GateWaypoint")
		if typeof(attr) == "Vector3" then
			gateWaypoint = attr
		else
			local dirToCenter = (Vector3.new(0, 0, 0) - Vector3.new(chosen.Position.X, 0, chosen.Position.Z)).Unit
			gateWaypoint = chosen.Position + dirToCenter * 24
			gateWaypoint = Vector3.new(gateWaypoint.X, 3, gateWaypoint.Z)
		end
	end

	-- Safety guarantee: zombies can never spawn inside the circular defensive barricade perimeter
	local circRadius = tonumber(Workspace:GetAttribute("CircularBarricadeRadius")) or 40.7
	local flatSpawn = Vector3.new(spawnPos.X, 0, spawnPos.Z)
	if flatSpawn.Magnitude < circRadius + 10 then
		local outDir = (flatSpawn.Magnitude > 0.1) and flatSpawn.Unit or Vector3.new(0, 0, -1)
		spawnPos = Vector3.new(outDir.X * (circRadius + 16), spawnPos.Y, outDir.Z * (circRadius + 16))
	end

	local lookTarget = Vector3.new(gateWaypoint.X, spawnPos.Y, gateWaypoint.Z)
	local spawnCF = CFrame.lookAt(spawnPos, lookTarget)
	local model, record = buildZombieRig(zombieType, wave, spawnCF)
	record.GateWaypoint = gateWaypoint
	record.SpawnSide = spawnSide
	if excludeFromQuota == true then
		record.IsBossMinion = true
		model:SetAttribute("IsBossMinion", true)
	end
	activeZombies[model] = record
	return model
end

-- Spawns a localized roaming outer-world stray zombie guarding a town POI after Wave 5 unlock
-- Does NOT count toward wave zombie quotas and NEVER marches on the Power Core!
function ZombieService.SpawnAmbientZombie(zombieType: string, homePos: Vector3, patrolRadius: number?): Model?
	local spawnPos = Vector3.new(homePos.X, math.max(3.5, homePos.Y), homePos.Z)
	local spawnCF = CFrame.new(spawnPos) * CFrame.Angles(0, math.random() * math.pi * 2, 0)
	local model, record = buildZombieRig(zombieType, 3, spawnCF)
	model:SetAttribute("IsAmbientStray", true)
	record.IsAmbientStray = true
	record.HasEnteredCourtyard = true
	record.HomePos = spawnPos
	record.PatrolRadius = patrolRadius or 30
	record.AIState = "Idle"
	activeZombies[model] = record
	return model
end

function ZombieService.GetAliveCount(): number
	local count = 0
	for model, z in pairs(activeZombies) do
		if not z.Dead and not z.IsAmbientStray and not z.IsBossMinion and model.Parent and z.Humanoid.Health > 0 then
			count += 1
		end
	end
	return count
end

function ZombieService.GetActiveModels(): { Model }
	local list: { Model } = {}
	for model, z in pairs(activeZombies) do
		if not z.Dead and model.Parent and z.Humanoid.Health > 0 then
			table.insert(list, model)
		end
	end
	return list
end

function ZombieService.ClearAll()
	for model, z in pairs(activeZombies) do
		z.Dead = true
		if model.Parent then
			model:Destroy()
		end
	end
	table.clear(activeZombies)
	if bossStateRemote and lastBossWasActive then
		lastBossWasActive = false
		bossStateRemote:FireAllClients({ Active = false })
	end
	if zombiesFolder then
		zombiesFolder:ClearAllChildren()
	end
	if abilitiesFolder then
		abilitiesFolder:ClearAllChildren()
	end
end

return ZombieService

