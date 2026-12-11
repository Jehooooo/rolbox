--!strict
-- PowerupService.luau
-- Server-authoritative Field Power-Up Drops (CoD Zombies-style glowing rotating orbs)
-- AND 4 Physical Compound Perk Machines around the Power Core (Vitality Core,
-- Speed Loader, Overcharge Tap, Deadshot Optics).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local PowerupService = {}

export type PowerupCallbacks = {
	GetPlayerCoins: (player: Player) -> number,
	SpendPlayerCoins: (player: Player, amount: number) -> boolean,
	IsPlayerDowned: (player: Player) -> boolean,
	OnPlayerPerkUpdated: (player: Player) -> (),
	RefillAllTeamAmmo: () -> (),
	HealPowerCore: (amount: number) -> (),
	GrantTeamAegisArmor: (amount: number) -> (),
	NotifyFeed: (text: string, color: Color3?) -> (),
	OnPowerupCollected: ((player: Player, powerupId: string) -> ())?,
	OnPerkCountChanged: ((player: Player, perkCount: number) -> ())?,
	OnTacticalNuke: ((activator: Player) -> ())?,
	OnBlackCoinRush: ((activator: Player, amount: number) -> ())?,
	OnCryoFreezeField: ((activator: Player, duration: number) -> ())?,
}

type ActiveDrop = {
	Id: string,
	Model: Model,
	Orb: Part,
	BasePos: Vector3,
	ExpiresAt: number,
}

export type PlayerPerkBonuses = {
	MaxHPBonus: number,
	MaxArmorBonus: number,
	IncomingDR: number,
	MoveSpeedMult: number,
	ReloadMult: number,
	FireRateMult: number,
	DamageMult: number,
	CritChance: number,
	HeadshotBonus: number,
	HealthRegenPerSec: number,
	HealMult: number,
	MagMult: number,
	AmmoCapMult: number,
}

local powerupRemote: RemoteEvent? = nil
local callbacks: PowerupCallbacks? = nil
local dropsFolder: Folder? = nil
local stationsFolder: Folder? = nil

local activeDrops: { ActiveDrop } = {}
local activeBuffEnds: { [string]: number } = {}
local playerPerks: { [Player]: { [string]: boolean } } = {}
local loopStarted = false

local MAX_ACTIVE_DROPS = 5
local DROP_LIFETIME_SEC = 28

local function getVfxParent(): Instance
	local f = Workspace:FindFirstChild("VFX")
	if f and f:IsA("Folder") then
		return f
	end
	local nf = Instance.new("Folder")
	nf.Name = "VFX"
	nf.Parent = Workspace
	return nf
end

local function ensureFolder(name: string): Folder
	local f = Workspace:FindFirstChild(name)
	if f and f:IsA("Folder") then
		return f
	end
	local nf = Instance.new("Folder")
	nf.Name = name
	nf.Parent = Workspace
	return nf
end

local function playWorldSound(pos: Vector3, soundId: string, vol: number, spd: number)
	local p = Instance.new("Part")
	p.Name = "PowerupAudio"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.CFrame = CFrame.new(pos)
	p.Parent = getVfxParent()

	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = vol
	s.PlaybackSpeed = spd
	s.RollOffMaxDistance = 120
	s.Parent = p
	s:Play()
	task.delay(2.0, function()
		if p.Parent then p:Destroy() end
	end)
end

local function spawnPickupRing(pos: Vector3, color: Color3)
	local ring = Instance.new("Part")
	ring.Name = "PowerupRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.2
	ring.Size = Vector3.new(0.4, 2, 2)
	ring.CFrame = CFrame.new(pos.X, pos.Y + 0.5, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = getVfxParent()

	TweenService:Create(ring, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.15, 16, 16),
		Transparency = 1,
	}):Play()
	task.delay(0.48, function()
		if ring.Parent then ring:Destroy() end
	end)
end

local function buildBuffsList(): { any }
	local now = os.clock()
	local out: { any } = {}
	for id, endsAt in pairs(activeBuffEnds) do
		local rem = math.ceil(endsAt - now)
		if rem > 0 then
			local cfg = GameConfig.Powerups and GameConfig.Powerups[id]
			table.insert(out, {
				Id = id,
				Name = (cfg and cfg.Name) or id,
				Remaining = rem,
				Duration = (cfg and cfg.Duration) or 10,
				Color = (cfg and cfg.Color) or Color3.fromRGB(255, 212, 68),
			})
		end
	end
	return out
end

local function getOwnedPerksList(player: Player): { any }
	local owned = playerPerks[player] or {}
	local out: { any } = {}
	for _, perk in ipairs(GameConfig.Perks or {}) do
		if owned[perk.Id] then
			table.insert(out, {
				Id = perk.Id,
				Short = perk.Short,
				Name = perk.Name,
				Accent = perk.Accent,
			})
		end
	end
	return out
end

local function pushStateToPlayer(player: Player)
	if not powerupRemote or player.Parent ~= Players then return end
	powerupRemote:FireClient(player, {
		ActiveBuffs = buildBuffsList(),
		Perks = getOwnedPerksList(player),
	})
end

local function pushStateToAll()
	for _, p in ipairs(Players:GetPlayers()) do
		pushStateToPlayer(p)
	end
end

-- === PUBLIC BUFF GETTERS ===
function PowerupService.IsInstaKillActive(): boolean
	return (activeBuffEnds.InstaKill or 0) > os.clock()
end

function PowerupService.IsDoubleCoinsActive(): boolean
	return (activeBuffEnds.DoubleCoins or 0) > os.clock()
end

function PowerupService.IsOverdriveActive(): boolean
	return (activeBuffEnds.OverdriveROF or 0) > os.clock()
end

function PowerupService.IsTeamAegisActive(): boolean
	return (activeBuffEnds.TeamAegis or 0) > os.clock()
end

function PowerupService.IsCryoFreezeActive(): boolean
	return (activeBuffEnds.CryoFreezeField or 0) > os.clock()
end

function PowerupService.GetPlayerPerkBonuses(player: Player): PlayerPerkBonuses
	local owned = playerPerks[player]
	local b: PlayerPerkBonuses = {
		MaxHPBonus = 0,
		MaxArmorBonus = 0,
		IncomingDR = 0.0,
		MoveSpeedMult = 1.0,
		ReloadMult = 1.0,
		FireRateMult = 1.0,
		DamageMult = 1.0,
		CritChance = 0.0,
		HeadshotBonus = 0.0,
		HealthRegenPerSec = 0.0,
		HealMult = 1.0,
		MagMult = 1.0,
		AmmoCapMult = 1.0,
	}
	if not owned then return b end
	if owned.VitalityCore then b.MaxHPBonus += 60 end
	if owned.AegisPlating then
		b.MaxArmorBonus += 50
		b.IncomingDR += 0.15
	end
	if owned.StaminUp then b.MoveSpeedMult *= 1.22 end
	if owned.SpeedLoader then b.ReloadMult *= 0.65 end
	if owned.DoubleTap then
		b.FireRateMult *= 1.22
		b.DamageMult *= 1.15
	end
	if owned.DeadshotOptics then
		b.CritChance += 0.18
		b.HeadshotBonus += 0.25
	end
	if owned.TraumaKit then
		b.HealthRegenPerSec += 3.5
		b.HealMult *= 1.30
	end
	if owned.MunitionsPack then
		b.MagMult *= 1.20
		b.AmmoCapMult *= 1.40
	end
	return b
end

-- === BUILD 4 PHYSICAL COMPOUND PERK STATIONS ===
local function buildPerkStations()
	local folder = ensureFolder("PerkStations")
	stationsFolder = folder
	folder:ClearAllChildren()

	for _, perk in ipairs(GameConfig.Perks or {}) do
		local m = Instance.new("Model")
		m.Name = "PerkStation_" .. perk.Id
		m.Parent = folder

		local pos: Vector3 = perk.Position
		-- Armored base plinth
		local plinth = Instance.new("Part")
		plinth.Name = "Plinth"
		plinth.Size = Vector3.new(3.4, 0.7, 3.0)
		plinth.CFrame = CFrame.new(pos.X, pos.Y + 0.35, pos.Z)
		plinth.Color = Color3.fromRGB(36, 40, 48)
		plinth.Material = Enum.Material.DiamondPlate
		plinth.Anchored = true
		plinth.CanCollide = true
		plinth.Parent = m

		-- Main military vending cabinet body
		local body = Instance.new("Part")
		body.Name = "Cabinet"
		body.Size = Vector3.new(2.8, 5.2, 2.2)
		body.CFrame = CFrame.new(pos.X, pos.Y + 3.3, pos.Z)
		body.Color = Color3.fromRGB(28, 32, 38)
		body.Material = Enum.Material.Metal
		body.Anchored = true
		body.CanCollide = true
		body.Parent = m

		-- Glowing tactical display glass & accent header
		local screen = Instance.new("Part")
		screen.Name = "PerkScreen"
		screen.Size = Vector3.new(2.2, 2.2, 2.32)
		screen.CFrame = CFrame.new(pos.X, pos.Y + 3.9, pos.Z)
		screen.Color = perk.Accent
		screen.Material = Enum.Material.Neon
		screen.Transparency = 0.22
		screen.Anchored = true
		screen.CanCollide = false
		screen.Parent = m

		local crown = Instance.new("Part")
		crown.Name = "CrownLight"
		crown.Size = Vector3.new(3.0, 0.65, 2.4)
		crown.CFrame = CFrame.new(pos.X, pos.Y + 6.1, pos.Z)
		crown.Color = perk.Accent
		crown.Material = Enum.Material.Neon
		crown.Anchored = true
		crown.CanCollide = false
		crown.Parent = m

		local light = Instance.new("PointLight")
		light.Color = perk.Accent
		light.Brightness = 1.6
		light.Range = 18
		light.Parent = crown

		local bb = Instance.new("BillboardGui")
		bb.Adornee = crown
		bb.Size = UDim2.fromOffset(170, 44)
		bb.StudsOffset = Vector3.new(0, 2.0, 0)
		bb.MaxDistance = 58
		bb.Parent = crown

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
		lbl.BackgroundTransparency = 0.25
		lbl.Font = Enum.Font.GothamBlack
		lbl.Text = string.format("%s\n$%d PERK", string.upper(perk.Name), perk.Price)
		lbl.TextColor3 = perk.Accent
		lbl.TextStrokeTransparency = 0.35
		lbl.TextSize = 11
		lbl.Parent = bb
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 5)
		c.Parent = lbl

		local pp = Instance.new("ProximityPrompt")
		pp.Name = "PerkPrompt_" .. perk.Id
		pp.ObjectText = perk.Name
		pp.ActionText = string.format("Buy Perk ($%d)", perk.Price)
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.HoldDuration = 0.2
		pp.MaxActivationDistance = 10
		pp.RequiresLineOfSight = false
		pp.Parent = body

		pp.Triggered:Connect(function(player)
			PowerupService.TryBuyPerk(player, perk.Id)
		end)
	end
end

function PowerupService.TryBuyPerk(player: Player, perkId: string): (boolean, string)
	if not callbacks then return false, "Service not ready." end
	if callbacks.IsPlayerDowned(player) then
		return false, "Cannot buy perks while downed!"
	end
	local perkCfg: any = nil
	for _, p in ipairs(GameConfig.Perks or {}) do
		if p.Id == perkId then perkCfg = p break end
	end
	if not perkCfg then return false, "Unknown perk." end

	local owned = playerPerks[player]
	if not owned then
		owned = {}
		playerPerks[player] = owned
	end
	if owned[perkId] then
		callbacks.NotifyFeed(string.format("%s already has %s active!", player.Name, perkCfg.Name), perkCfg.Accent)
		return false, "Already owned!"
	end
	if not callbacks.SpendPlayerCoins(player, perkCfg.Price) then
		callbacks.NotifyFeed(string.format("Need $%d Coins for %s!", perkCfg.Price, perkCfg.Name), Color3.fromRGB(255, 118, 92))
		return false, "Insufficient coins!"
	end

	owned[perkId] = true
	playWorldSound(perkCfg.Position, "rbxassetid://9116351806", 0.82, 1.35)
	spawnPickupRing(perkCfg.Position, perkCfg.Accent)
	callbacks.OnPlayerPerkUpdated(player)
	callbacks.NotifyFeed(string.format("%s activated PERK: %s!", player.Name, string.upper(perkCfg.Name)), perkCfg.Accent)

	local count = 0
	for _, v in pairs(owned) do
		if v then count += 1 end
	end
	if callbacks.OnPerkCountChanged then
		callbacks.OnPerkCountChanged(player, count)
	end
	pushStateToPlayer(player)
	return true, "Activated " .. perkCfg.Name .. "!"
end

-- === FIELD POWER-UP DROPS ===
local function pickRandomPowerupId(): string
	local pool = GameConfig.Powerups or {}
	local total = 0
	for _, cfg in pairs(pool) do
		total += (cfg.Weight or 10)
	end
	local roll = math.random() * math.max(1, total)
	local accum = 0
	for id, cfg in pairs(pool) do
		accum += (cfg.Weight or 10)
		if roll <= accum then
			return id
		end
	end
	return "DoubleCoins"
end

function PowerupService.SpawnDrop(pos: Vector3, forcedId: string?)
	if #activeDrops >= MAX_ACTIVE_DROPS then
		return
	end
	local folder = dropsFolder or ensureFolder("PowerupDrops")
	dropsFolder = folder

	local pid = forcedId or pickRandomPowerupId()
	local cfg = GameConfig.Powerups and GameConfig.Powerups[pid]
	if not cfg then return end

	local m = Instance.new("Model")
	m.Name = "Powerup_" .. pid
	m.Parent = folder

	local basePos = Vector3.new(pos.X, math.max(2.6, pos.Y + 1.4), pos.Z)
	local orb = Instance.new("Part")
	orb.Name = "CoreOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(2.2, 2.2, 2.2)
	orb.CFrame = CFrame.new(basePos)
	orb.Color = cfg.Color
	orb.Material = Enum.Material.Neon
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.Parent = m

	local beacon = Instance.new("Part")
	beacon.Name = "LightBeam"
	beacon.Shape = Enum.PartType.Cylinder
	beacon.Size = Vector3.new(18, 0.55, 0.55)
	beacon.CFrame = CFrame.new(basePos.X, basePos.Y + 8, basePos.Z) * CFrame.Angles(0, 0, math.rad(90))
	beacon.Color = cfg.Color
	beacon.Material = Enum.Material.Neon
	beacon.Transparency = 0.68
	beacon.Anchored = true
	beacon.CanCollide = false
	beacon.CanQuery = false
	beacon.Parent = m

	local pl = Instance.new("PointLight")
	pl.Color = cfg.Color
	pl.Brightness = 2.4
	pl.Range = 20
	pl.Parent = orb

	local bb = Instance.new("BillboardGui")
	bb.Adornee = orb
	bb.AlwaysOnTop = true
	bb.Size = UDim2.fromOffset(145, 32)
	bb.StudsOffset = Vector3.new(0, 2.6, 0)
	bb.MaxDistance = 120
	bb.Parent = orb

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
	lbl.BackgroundTransparency = 0.2
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = "★ " .. string.upper(cfg.Name)
	lbl.TextColor3 = cfg.Color
	lbl.TextStrokeTransparency = 0.25
	lbl.TextSize = 12
	lbl.Parent = bb
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 5)
	c.Parent = lbl

	table.insert(activeDrops, {
		Id = pid,
		Model = m,
		Orb = orb,
		BasePos = basePos,
		ExpiresAt = os.clock() + DROP_LIFETIME_SEC,
	})
end

function PowerupService.MaybeSpawnDrop(pos: Vector3, zombieType: string, isBoss: boolean)
	local chance = 0.055
	if isBoss then
		chance = 1.0
	elseif zombieType == "Elite" or zombieType == "Mutant" or zombieType == "FrostStalker" or zombieType == "VoidWraith" or zombieType == "PyroJuggernaut" or zombieType == "AetherSentinel" then
		chance = 0.24
	elseif zombieType == "Brute" or zombieType == "Explosive" or zombieType == "Toxic" then
		chance = 0.11
	end
	if math.random() <= chance then
		PowerupService.SpawnDrop(pos, nil)
	end
end

local function activatePowerup(player: Player, pid: string, pos: Vector3)
	local cfg = GameConfig.Powerups and GameConfig.Powerups[pid]
	if not cfg then return end

	playWorldSound(pos, "rbxassetid://9116351806", 0.92, 1.55)
	spawnPickupRing(pos, cfg.Color)

	if cfg.Duration and cfg.Duration > 0 then
		activeBuffEnds[pid] = math.max(activeBuffEnds[pid] or 0, os.clock()) + cfg.Duration
	end

	if callbacks then
		if pid == "MaxAmmo" then
			callbacks.RefillAllTeamAmmo()
		elseif pid == "NaniteRepair" then
			callbacks.HealPowerCore(350)
		elseif pid == "TeamAegis" then
			callbacks.GrantTeamAegisArmor(50)
		elseif pid == "TacticalNuke" and callbacks.OnTacticalNuke then
			callbacks.OnTacticalNuke(player)
		elseif pid == "BlackCoinRush" and callbacks.OnBlackCoinRush then
			callbacks.OnBlackCoinRush(player, 12)
		elseif pid == "CryoFreezeField" and callbacks.OnCryoFreezeField then
			callbacks.OnCryoFreezeField(player, cfg.Duration or 10)
		end
		callbacks.NotifyFeed(string.format("POWER-UP: %s activated by %s! %s", cfg.Name, player.Name, cfg.Desc), cfg.Color)
		if callbacks.OnPowerupCollected then
			callbacks.OnPowerupCollected(player, pid)
		end
	end
	pushStateToAll()
end

local function startUpdateLoop()
	if loopStarted then return end
	loopStarted = true
	local syncAccum = 0
	RunService.Heartbeat:Connect(function(dt)
		local now = os.clock()

		-- Bob, rotate, expire & detect pickup on active orbs
		for i = #activeDrops, 1, -1 do
			local d = activeDrops[i]
			if not d.Model.Parent or now >= d.ExpiresAt then
				if d.Model.Parent then d.Model:Destroy() end
				table.remove(activeDrops, i)
			else
				local yBob = math.sin(now * 3.4 + i) * 0.45
				d.Orb.CFrame = CFrame.new(d.BasePos + Vector3.new(0, yBob, 0)) * CFrame.Angles(0, now * 2.2, 0)
				local collectedBy: Player? = nil
				for _, p in ipairs(Players:GetPlayers()) do
					local char = p.Character
					local root = char and char:FindFirstChild("HumanoidRootPart")
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					if root and root:IsA("BasePart") and hum and hum.Health > 0 then
						if (root.Position - d.BasePos).Magnitude <= 5.6 then
							collectedBy = p
							break
						end
					end
				end
				if collectedBy then
					local pid = d.Id
					local pos = d.BasePos
					if d.Model.Parent then d.Model:Destroy() end
					table.remove(activeDrops, i)
					activatePowerup(collectedBy, pid, pos)
				end
			end
		end

		-- Broadcast live buff countdown ticks & apply Bio-Med Stabilizer passive HP regen once per second
		syncAccum += dt
		if syncAccum >= 1.0 then
			syncAccum = 0
			for p, owned in pairs(playerPerks) do
				if owned and owned.TraumaKit and p.Parent == Players and (not callbacks or not callbacks.IsPlayerDowned(p)) then
					local char = p.Character
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 and hum.Health < hum.MaxHealth then
						hum.Health = math.min(hum.MaxHealth, hum.Health + 3.5)
					end
				end
			end
			local hadAny = false
			for id, endsAt in pairs(activeBuffEnds) do
				hadAny = true
				if now >= endsAt then
					activeBuffEnds[id] = nil
				end
			end
			if hadAny then
				pushStateToAll()
			end
		end
	end)
end

function PowerupService.OnPlayerJoined(player: Player)
	pushStateToPlayer(player)
end

function PowerupService.RemovePlayer(player: Player)
	playerPerks[player] = nil
end

function PowerupService.ResetMatch()
	table.clear(activeBuffEnds)
	table.clear(playerPerks)
	for _, d in ipairs(activeDrops) do
		if d.Model.Parent then d.Model:Destroy() end
	end
	table.clear(activeDrops)
	if dropsFolder then dropsFolder:ClearAllChildren() end
	pushStateToAll()
end

function PowerupService.Init(remotesFolder: Folder, cbs: PowerupCallbacks)
	callbacks = cbs
	powerupRemote = remotesFolder:WaitForChild("PowerupStateUpdate") :: RemoteEvent
	dropsFolder = ensureFolder("PowerupDrops")
	buildPerkStations()
	startUpdateLoop()
end

return PowerupService
