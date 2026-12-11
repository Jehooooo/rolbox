--!strict
-- WeaponService.luau
-- Server-authoritative weapon loadouts, R6/R15 Motor6D-aligned character gun models,
-- raycast shooting, pellet spread, headshot crits, ammo/reloading, and audio/VFX broadcasts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local WeaponService = {}

export type PlayerCombatState = {
	OwnedWeapons: { [string]: boolean },
	ActiveWeapon: string,
	Ammo: { [string]: number },
	Reserve: { [string]: number },
	IsReloading: boolean,
	ReloadToken: number,
	LastFireTime: number,
	LastEmptyClickTime: number,
	DamageBonusLevel: number,
}

local playerStates: { [Player]: PlayerCombatState } = {}
local zombieServiceRef: any = nil
local upgradeServiceRef: any = nil
local powerupServiceRef: any = nil
local onStateChangedCallback: ((player: Player) -> ())? = nil
local onHeadshotKillCallback: ((player: Player) -> ())? = nil
local fireWeaponRemote: RemoteEvent
local weaponActionRemote: RemoteEvent
local burningZombies: { [Model]: number } = {}
local chilledZombies: { [Model]: number } = {}

function WeaponService.SetUpgradeService(upgradeService: any)
	upgradeServiceRef = upgradeService
end

function WeaponService.SetPowerupService(powerupService: any)
	powerupServiceRef = powerupService
end

function WeaponService.SetOnHeadshotKill(cb: (player: Player) -> ())
	onHeadshotKillCallback = cb
end

local function getPerkBonuses(player: Player): any
	if powerupServiceRef and typeof(powerupServiceRef.GetPlayerPerkBonuses) == "function" then
		return powerupServiceRef.GetPlayerPerkBonuses(player)
	end
	return nil
end

local function getPlayerMods(player: Player): any
	if upgradeServiceRef and typeof(upgradeServiceRef.GetPlayerModifiers) == "function" then
		return upgradeServiceRef.GetPlayerModifiers(player)
	end
	return nil
end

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

local function getEffectiveMagSize(player: Player, cfg: any): number
	local mods = getPlayerMods(player)
	local perks = getPerkBonuses(player)
	local mult = ((mods and mods.MagMult) or 1.0) * ((perks and perks.MagMult) or 1.0)
	return math.max(1, math.floor(cfg.MagSize * mult + 0.5))
end

local function getEffectiveMaxReserve(player: Player, cfg: any): number
	local mods = getPlayerMods(player)
	local perks = getPerkBonuses(player)
	local mult = ((mods and mods.AmmoCapMult) or 1.0) * ((perks and perks.AmmoCapMult) or 1.0)
	local baseRes = cfg.MaxReserve or (cfg.MagSize * 6)
	return math.max(cfg.MagSize, math.floor(baseRes * mult + 0.5))
end

function WeaponService.GetEffectiveMagSize(player: Player, cfg: any): number
	return getEffectiveMagSize(player, cfg)
end

function WeaponService.GetEffectiveMaxReserve(player: Player, cfg: any): number
	return getEffectiveMaxReserve(player, cfg)
end

function WeaponService.GetEffectiveReloadTime(player: Player, cfg: any): number
	local mods = getPlayerMods(player)
	local perks = getPerkBonuses(player)
	local reloadMult = ((mods and mods.ReloadMult) or 1.0) * ((perks and perks.ReloadMult) or 1.0)
	return math.max(0.28, cfg.ReloadTime * reloadMult)
end

function WeaponService.GetEffectiveFireRateMult(player: Player): number
	local mods = getPlayerMods(player)
	local perks = getPerkBonuses(player)
	local ov = (powerupServiceRef and powerupServiceRef.IsOverdriveActive()) and 1.45 or 1.0
	local rush = (player:GetAttribute("AdrenalineRushUntil") or 0) > os.clock() and 1.12 or 1.0
	local gridOc = (Workspace:GetAttribute("OverclockedGridActive") == true) and 1.25 or 1.0
	return math.max(0.5, ((mods and mods.FireRateMult) or 1.0) * ((perks and perks.FireRateMult) or 1.0) * ov * rush * gridOc)
end

function WeaponService.OnAmmoModsUpdated(player: Player)
	local state = getOrCreateWeaponState(player)
	for id, owned in pairs(state.OwnedWeapons) do
		if owned then
			local cfg = GameConfig.Weapons[id]
			if cfg then
				state.Ammo[id] = getEffectiveMagSize(player, cfg)
				state.Reserve[id] = getEffectiveMaxReserve(player, cfg)
			end
		end
	end
	if onStateChangedCallback then
		onStateChangedCallback(player)
	end
end

local function applyElementalAndKillEffects(player: Player, hitModel: Model, hitPos: Vector3, dealtDamage: number, didKill: boolean, mods: any, state: PlayerCombatState, cfg: any)
	if not mods or not zombieServiceRef then
		return
	end
	local TweenService = game:GetService("TweenService")

	-- 1. Incendiary Fire Rounds (3s burning DoT + flame VFX!)
	if mods.FireRounds > 0 and not didKill and hitModel.Parent then
		local now = os.clock()
		if (burningZombies[hitModel] or 0) < now then
			burningZombies[hitModel] = now + 3.0
			local torso = hitModel:FindFirstChild("Torso") or hitModel.PrimaryPart
			local flame: ParticleEmitter? = nil
			if torso and torso:IsA("BasePart") then
				local pe = Instance.new("ParticleEmitter")
				pe.Name = "BurnVFX"
				pe.Color = ColorSequence.new(Color3.fromRGB(255, 168, 42), Color3.fromRGB(255, 48, 22))
				pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0) })
				pe.Lifetime = NumberRange.new(0.3, 0.55)
				pe.Rate = 18
				pe.Speed = NumberRange.new(2, 5)
				pe.Parent = torso
				flame = pe
			end
			local burnTickDmg = math.max(5, math.floor(dealtDamage * (0.16 * mods.FireRounds)))
			task.spawn(function()
				for _ = 1, 5 do
					task.wait(0.6)
					if not hitModel.Parent then break end
					zombieServiceRef.DamageZombie(hitModel, burnTickDmg, player, true)
				end
				if flame and flame.Parent then flame:Destroy() end
				burningZombies[hitModel] = nil
			end)
		end
	end

	-- 2. Arc-Lightning Chain Rounds (zaps nearby zombies with glowing cyan bolt!)
	if mods.ElectricRounds > 0 then
		local chainTargets = 1 + mods.ElectricRounds
		local chainDmg = math.max(8, math.floor(dealtDamage * (0.36 + 0.12 * mods.ElectricRounds)))
		local count = 0
		for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
			if zm ~= hitModel and zm.Parent then
				local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
				if zr and zr:IsA("BasePart") and (zr.Position - hitPos).Magnitude <= 16 then
					count += 1
					zombieServiceRef.DamageZombie(zm, chainDmg, player, false)
					local diff = zr.Position - hitPos
					local dist = diff.Magnitude
					if dist > 0.2 then
						local bolt = Instance.new("Part")
						bolt.Name = "ChainLightningBolt"
						bolt.Anchored = true
						bolt.CanCollide = false
						bolt.CanQuery = false
						bolt.Material = Enum.Material.Neon
						bolt.Color = Color3.fromRGB(78, 232, 255)
						bolt.Size = Vector3.new(0.18, 0.18, dist)
						bolt.CFrame = CFrame.lookAt(hitPos, zr.Position) * CFrame.new(0, 0, -dist * 0.5)
						bolt.Parent = getVfxParent()
						TweenService:Create(bolt, TweenInfo.new(0.18), { Transparency = 1 }):Play()
						task.delay(0.2, function() if bolt.Parent then bolt:Destroy() end end)
					end
					if count >= chainTargets then break end
				end
			end
		end
	end

	-- 3. High-Explosive Rounds (AoE blast radius!)
	if mods.ExplosiveRounds > 0 then
		local radius = 8.5 + mods.ExplosiveRounds * 2.0
		local splashDmg = math.max(10, math.floor(dealtDamage * (0.34 + 0.14 * mods.ExplosiveRounds)))
		local sphere = Instance.new("Part")
		sphere.Name = "HERoundBlast"
		sphere.Shape = Enum.PartType.Ball
		sphere.Anchored = true
		sphere.CanCollide = false
		sphere.CanQuery = false
		sphere.Material = Enum.Material.Neon
		sphere.Color = Color3.fromRGB(255, 138, 38)
		sphere.Transparency = 0.3
		sphere.Size = Vector3.new(1.2, 1.2, 1.2)
		sphere.CFrame = CFrame.new(hitPos)
		sphere.Parent = getVfxParent()
		TweenService:Create(sphere, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(radius * 1.4, radius * 1.4, radius * 1.4),
			Transparency = 1,
		}):Play()
		task.delay(0.3, function() if sphere.Parent then sphere:Destroy() end end)
		for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
			if zm ~= hitModel and zm.Parent then
				local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
				if zr and zr:IsA("BasePart") and (zr.Position - hitPos).Magnitude <= radius then
					zombieServiceRef.DamageZombie(zm, splashDmg, player, false)
				end
			end
		end
	end

	-- 3B. Cryo Frost Rounds (chills & slows zombies 42% for 3.5s + icy frost VFX!)
	if (mods.CryoRounds or 0) > 0 and not didKill and hitModel.Parent then
		local now = os.clock()
		if (chilledZombies[hitModel] or 0) < now then
			local slowDur = 3.0 + (mods.CryoRounds * 0.6)
			chilledZombies[hitModel] = now + slowDur
			local zHum = hitModel:FindFirstChildOfClass("Humanoid")
			local origSpeed = zHum and zHum.WalkSpeed or nil
			if zHum and origSpeed then
				zHum.WalkSpeed = math.max(3.5, origSpeed * 0.58)
				hitModel:SetAttribute("CryoChilled", true)
				local hl = Instance.new("Highlight")
				hl.Name = "CryoFrostHL"
				hl.FillColor = Color3.fromRGB(92, 224, 255)
				hl.FillTransparency = 0.52
				hl.OutlineColor = Color3.fromRGB(186, 248, 255)
				hl.Parent = hitModel
				task.delay(slowDur, function()
					chilledZombies[hitModel] = nil
					if hl.Parent then hl:Destroy() end
					if hitModel.Parent then
						hitModel:SetAttribute("CryoChilled", false)
						if zHum and zHum.Parent and zHum.Health > 0 then
							zHum.WalkSpeed = origSpeed
						end
					end
				end)
			end
		end
	end

	-- 3C. Kinetic Ricochet Slugs (bounces 60% damage to nearest zombie within 18 studs!)
	if (mods.RicochetRounds or 0) > 0 then
		local bounceDmg = math.max(10, math.floor(dealtDamage * (0.50 + 0.12 * mods.RicochetRounds)))
		local nearest: Model? = nil
		local nearestPos: Vector3? = nil
		local bestD = 18.5
		for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
			if zm ~= hitModel and zm.Parent then
				local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
				if zr and zr:IsA("BasePart") then
					local d = (zr.Position - hitPos).Magnitude
					if d < bestD then
						bestD = d
						nearest = zm
						nearestPos = zr.Position
					end
				end
			end
		end
		if nearest and nearestPos then
			zombieServiceRef.DamageZombie(nearest, bounceDmg, player, false)
			local dist = (nearestPos - hitPos).Magnitude
			if dist > 0.2 then
				local ric = Instance.new("Part")
				ric.Name = "RicochetTracer"
				ric.Anchored = true; ric.CanCollide = false; ric.CanQuery = false
				ric.Material = Enum.Material.Neon
				ric.Color = Color3.fromRGB(255, 224, 96)
				ric.Size = Vector3.new(0.12, 0.12, dist)
				ric.CFrame = CFrame.lookAt(hitPos, nearestPos) * CFrame.new(0, 0, -dist * 0.5)
				ric.Parent = getVfxParent()
				TweenService:Create(ric, TweenInfo.new(0.14), { Transparency = 1 }):Play()
				task.delay(0.16, function() if ric.Parent then ric:Destroy() end end)
			end
		end
	end

	-- 4. On-Kill Triggers: Explosive Death & Ammo Scavenger
	if didKill then
		if mods.ExplosiveDeath > 0 then
			local radius = 11 + mods.ExplosiveDeath * 2.5
			local blastDmg = math.max(24, math.floor(dealtDamage * (0.75 * mods.ExplosiveDeath)))
			local orb = Instance.new("Part")
			orb.Name = "ExplosiveDeathBurst"
			orb.Shape = Enum.PartType.Ball
			orb.Anchored = true
			orb.CanCollide = false
			orb.CanQuery = false
			orb.Material = Enum.Material.Neon
			orb.Color = Color3.fromRGB(255, 68, 52)
			orb.Transparency = 0.2
			orb.Size = Vector3.new(2, 2, 2)
			orb.CFrame = CFrame.new(hitPos)
			orb.Parent = getVfxParent()
			TweenService:Create(orb, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(radius * 1.6, radius * 1.6, radius * 1.6),
				Transparency = 1,
			}):Play()
			task.delay(0.36, function() if orb.Parent then orb:Destroy() end end)
			for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
				if zm ~= hitModel and zm.Parent then
					local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
					if zr and zr:IsA("BasePart") and (zr.Position - hitPos).Magnitude <= radius then
						zombieServiceRef.DamageZombie(zm, blastDmg, player, false)
					end
				end
			end
		end
		if mods.AmmoScavenger > 0 then
			local maxMag = getEffectiveMagSize(player, cfg)
			local refund = math.max(1, math.floor(maxMag * 0.20 * mods.AmmoScavenger + 0.5))
			local curMag = state.Ammo[state.ActiveWeapon] or 0
			state.Ammo[state.ActiveWeapon] = math.min(maxMag, curMag + refund)
		end
	end
end

local function getOrCreateWeaponState(player: Player): PlayerCombatState
	local state = playerStates[player]
	if state then
		return state
	end

	local ammoMap: { [string]: number } = {}
	local reserveMap: { [string]: number } = {}
	for id, cfg in pairs(GameConfig.Weapons) do
		ammoMap[id] = cfg.MagSize
		reserveMap[id] = cfg.MaxReserve or (cfg.MagSize * 6)
	end

	local newState: PlayerCombatState = {
		OwnedWeapons = { Pistol = true },
		ActiveWeapon = "Pistol",
		Ammo = ammoMap,
		Reserve = reserveMap,
		IsReloading = false,
		ReloadToken = 0,
		LastFireTime = 0,
		LastEmptyClickTime = 0,
		DamageBonusLevel = 0,
	}
	playerStates[player] = newState
	return newState
end

local function clearEquippedModel(character: Model?)
	if not character then
		return
	end
	local existing = character:FindFirstChild("EquippedWeapon")
	if existing then
		existing:Destroy()
	end
	-- Clean up previous Motor6D grip on hand
	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	if hand then
		local oldGrip = hand:FindFirstChild("WeaponGrip")
		if oldGrip then
			oldGrip:Destroy()
		end
	end
end

local function syncCharacterWeaponAttrs(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local state = getOrCreateWeaponState(player)
	char:SetAttribute("ActiveWeapon", state.ActiveWeapon)
	char:SetAttribute("IsReloading", state.IsReloading)
end

local function broadcastWeaponAction(player: Player, action: string, weaponId: string)
	if not weaponActionRemote then
		return
	end
	weaponActionRemote:FireAllClients({
		PlayerUserId = player.UserId,
		Action = action, -- "Equip" | "Unequip" | "ReloadStart" | "ReloadStop" | "Empty"
		WeaponId = weaponId,
	})
end

local function makeGunPart(name: string, size: Vector3, color: Color3, material: Enum.Material, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.CanQuery = false
	p.CastShadow = true
	p.Massless = true
	p.Anchored = false
	p.Parent = parent
	return p
end

local function weldParts(p0: BasePart, p1: BasePart, offset: CFrame)
	p1.CFrame = p0.CFrame * offset
	local w = Instance.new("Weld")
	w.Name = p1.Name .. "_Weld"
	w.Part0 = p0
	w.Part1 = p1
	w.C0 = offset
	w.C1 = CFrame.identity
	w.Parent = p1
end

-- Computes the exact palm-centered C0 on either R15 RightHand or R6 Right Arm.
-- Rotating -90 deg on X aligns the gun's -Z (barrel) along the arm's -Y (forward when raised)
-- and the gun's +Y (top sights) along the arm's -Z (upward when raised).
local function computeHandGripC0(hand: BasePart): CFrame
	local isR6 = (hand.Name == "Right Arm")
	if isR6 then
		return CFrame.new(0, -hand.Size.Y * 0.48, -0.06) * CFrame.Angles(math.rad(-90), 0, 0)
	end

	local gripAtt = hand:FindFirstChild("RightGripAttachment")
	if gripAtt and gripAtt:IsA("Attachment") then
		return CFrame.new(gripAtt.Position) * CFrame.Angles(math.rad(-90), 0, 0)
	end
	return CFrame.new(0, -hand.Size.Y * 0.28, -0.04) * CFrame.Angles(math.rad(-90), 0, 0)
end

function WeaponService.AttachWeaponModel(player: Player)
	local character = player.Character
	if not character then
		return
	end
	clearEquippedModel(character)

	local state = getOrCreateWeaponState(player)
	local cfg = GameConfig.Weapons[state.ActiveWeapon]
	if not cfg then
		return
	end

	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	if not hand or not hand:IsA("BasePart") then
		return
	end

	local weaponId = state.ActiveWeapon
	local gunModel = Instance.new("Model")
	gunModel.Name = "EquippedWeapon"
	gunModel:SetAttribute("WeaponId", weaponId)

	-- Proportioned per weapon so grip sits squarely inside the palm and receiver clears the knuckles
	local gripSize = Vector3.new(0.24, 0.56, 0.30)
	local bodySize = Vector3.new(0.28, 0.34, 1.15)
	local bodyOffset = CFrame.new(0, 0.34, -0.32)
	local barrelSize = Vector3.new(0.15, 0.15, 0.45)
	local barrelOffset = CFrame.new(0, 0.04, -0.78)
	local accentSize = Vector3.new(0.30, 0.08, 0.72)

	if weaponId == "SMG" then
		bodySize = Vector3.new(0.30, 0.38, 1.55)
		bodyOffset = CFrame.new(0, 0.36, -0.38)
		barrelSize = Vector3.new(0.16, 0.16, 0.62)
		barrelOffset = CFrame.new(0, 0.04, -1.06)
		accentSize = Vector3.new(0.32, 0.09, 1.05)
	elseif weaponId == "Shotgun" then
		bodySize = Vector3.new(0.30, 0.36, 1.95)
		bodyOffset = CFrame.new(0, 0.35, -0.52)
		barrelSize = Vector3.new(0.19, 0.19, 1.15)
		barrelOffset = CFrame.new(0, 0.06, -1.52)
		accentSize = Vector3.new(0.32, 0.08, 1.2)
	elseif weaponId == "Rifle" then
		bodySize = Vector3.new(0.30, 0.40, 1.95)
		bodyOffset = CFrame.new(0, 0.36, -0.45)
		barrelSize = Vector3.new(0.16, 0.16, 1.12)
		barrelOffset = CFrame.new(0, 0.05, -1.50)
		accentSize = Vector3.new(0.33, 0.09, 1.3)
	elseif weaponId == "Marksman" then
		bodySize = Vector3.new(0.30, 0.38, 2.20)
		bodyOffset = CFrame.new(0, 0.36, -0.52)
		barrelSize = Vector3.new(0.14, 0.14, 1.55)
		barrelOffset = CFrame.new(0, 0.05, -1.82)
		accentSize = Vector3.new(0.32, 0.08, 1.45)
	elseif weaponId == "KrissVector" then
		bodySize = Vector3.new(0.32, 0.42, 1.48)
		bodyOffset = CFrame.new(0, 0.36, -0.36)
		barrelSize = Vector3.new(0.16, 0.16, 0.65)
		barrelOffset = CFrame.new(0, 0.02, -1.02)
		accentSize = Vector3.new(0.34, 0.09, 1.08)
	elseif weaponId == "HyperionRailgun" then
		bodySize = Vector3.new(0.38, 0.44, 1.70)
		bodyOffset = CFrame.new(0, 0.38, -0.42)
		barrelSize = Vector3.new(0.20, 0.24, 2.05)
		barrelOffset = CFrame.new(0, 0.06, -1.80)
		accentSize = Vector3.new(0.40, 0.12, 1.65)
	elseif weaponId == "AutoShotgun" then
		bodySize = Vector3.new(0.34, 0.40, 1.92)
		bodyOffset = CFrame.new(0, 0.36, -0.46)
		barrelSize = Vector3.new(0.24, 0.24, 1.38)
		barrelOffset = CFrame.new(0, 0.08, -1.58)
		accentSize = Vector3.new(0.36, 0.08, 1.32)
	elseif weaponId == "HeavyLMG" then
		bodySize = Vector3.new(0.42, 0.46, 2.12)
		bodyOffset = CFrame.new(0, 0.36, -0.50)
		barrelSize = Vector3.new(0.22, 0.22, 1.54)
		barrelOffset = CFrame.new(0, 0.06, -1.78)
		accentSize = Vector3.new(0.44, 0.09, 1.45)
	elseif weaponId == "CryoCannon" then
		bodySize = Vector3.new(0.42, 0.46, 1.88)
		bodyOffset = CFrame.new(0, 0.38, -0.46)
		barrelSize = Vector3.new(0.32, 0.32, 1.24)
		barrelOffset = CFrame.new(0, 0.04, -1.55)
		accentSize = Vector3.new(0.44, 0.10, 1.40)
	elseif weaponId == "SolarisLance" then
		bodySize = Vector3.new(0.36, 0.44, 2.02)
		bodyOffset = CFrame.new(0, 0.38, -0.48)
		barrelSize = Vector3.new(0.18, 0.18, 2.15)
		barrelOffset = CFrame.new(0, 0.06, -1.92)
		accentSize = Vector3.new(0.38, 0.12, 1.72)
	elseif weaponId == "ScarHeavy" then
		bodySize = Vector3.new(0.32, 0.42, 2.04)
		bodyOffset = CFrame.new(0, 0.36, -0.46)
		barrelSize = Vector3.new(0.18, 0.18, 1.30)
		barrelOffset = CFrame.new(0, 0.05, -1.60)
		accentSize = Vector3.new(0.34, 0.09, 1.42)
	elseif weaponId == "NemesisGauss" then
		bodySize = Vector3.new(0.40, 0.46, 1.88)
		bodyOffset = CFrame.new(0, 0.38, -0.44)
		barrelSize = Vector3.new(0.20, 0.24, 2.35)
		barrelOffset = CFrame.new(0, 0.06, -1.98)
		accentSize = Vector3.new(0.42, 0.10, 1.72)
	elseif weaponId == "BarrettM82" then
		bodySize = Vector3.new(0.32, 0.44, 2.36)
		bodyOffset = CFrame.new(0, 0.36, -0.52)
		barrelSize = Vector3.new(0.18, 0.18, 1.92)
		barrelOffset = CFrame.new(0, 0.06, -2.08)
		accentSize = Vector3.new(0.34, 0.08, 1.65)
	elseif weaponId == "AegisValkyrie" then
		bodySize = Vector3.new(0.56, 0.54, 1.60)
		bodyOffset = CFrame.new(0, 0.32, -0.36)
		barrelSize = Vector3.new(0.40, 0.40, 2.02)
		barrelOffset = CFrame.new(0, 0.02, -1.68)
		accentSize = Vector3.new(0.58, 0.10, 1.35)
	end

	-- Apply player's equipped 3D Weapon Skin finish cleanly to Body, Accent & Sight!
	local skinId = tostring(player:GetAttribute("EquippedWeaponSkin") or "Standard")
	local skinSpec: any = nil
	if skinId ~= "Standard" then
		for _, sk in ipairs(GameConfig.WeaponSkins or {}) do
			if sk.Id == skinId then skinSpec = sk break end
		end
	end
	local effBodyCol = (skinSpec and skinSpec.BodyColor) or cfg.ModelColor
	local effBodyMat = (skinSpec and skinSpec.Material) or Enum.Material.Metal
	local effAccentCol = (skinSpec and skinSpec.AccentColor) or cfg.AccentColor
	local effAccentMat = (skinSpec and skinSpec.TrimMaterial) or Enum.Material.Neon

	local grip = makeGunPart("Grip", gripSize, Color3.fromRGB(36, 38, 44), Enum.Material.SmoothPlastic, gunModel)
	local body = makeGunPart("Body", bodySize, effBodyCol, effBodyMat, gunModel)
	local barrel = makeGunPart("Barrel", barrelSize, Color3.fromRGB(26, 28, 34), Enum.Material.Metal, gunModel)
	local accent = makeGunPart("Accent", accentSize, effAccentCol, effAccentMat, gunModel)
	local muzzle = makeGunPart("Muzzle", Vector3.new(0.18, 0.18, 0.18), cfg.TracerColor, Enum.Material.Neon, gunModel)
	muzzle.Transparency = 1
	local muzzleAttachment = Instance.new("Attachment")
	muzzleAttachment.Name = "MuzzleAttachment"
	muzzleAttachment.Position = Vector3.zero
	muzzleAttachment.Parent = muzzle

	-- Tactical trigger guard under receiver
	local guard = makeGunPart("TriggerGuard", Vector3.new(0.14, 0.16, 0.32), Color3.fromRGB(30, 32, 38), Enum.Material.Metal, gunModel)
	-- Illuminated front iron sight
	local sight = makeGunPart("FrontSight", Vector3.new(0.08, 0.12, 0.08), effAccentCol, Enum.Material.Neon, gunModel)

	gunModel.PrimaryPart = grip
	gunModel.Parent = character

	-- Attach Grip to Hand via Motor6D so WeaponAnimController can layer recoil & reload cleanly
	local gripC0 = computeHandGripC0(hand)
	local gripC1 = CFrame.new(0, -0.04, 0)
	grip.CFrame = hand.CFrame * gripC0 * gripC1:Inverse()

	local motor = Instance.new("Motor6D")
	motor.Name = "WeaponGrip"
	motor.Part0 = hand
	motor.Part1 = grip
	motor.C0 = gripC0
	motor.C1 = gripC1
	motor.Parent = hand

	weldParts(grip, body, bodyOffset)
	weldParts(grip, guard, CFrame.new(0, 0.16, -0.26))
	weldParts(body, barrel, barrelOffset)
	weldParts(body, accent, CFrame.new(0, bodySize.Y * 0.32, 0))
	weldParts(barrel, muzzle, CFrame.new(0, 0, -(barrelSize.Z * 0.5 + 0.10)))
	weldParts(barrel, sight, CFrame.new(0, barrelSize.Y * 0.5 + 0.05, -(barrelSize.Z * 0.38)))

	-- Weapon-specific furniture (foregrip, pump, magazine, stock)
	if weaponId == "SMG" then
		local mag = makeGunPart("Mag", Vector3.new(0.18, 0.68, 0.24), Color3.fromRGB(28, 30, 36), Enum.Material.Metal, gunModel)
		weldParts(body, mag, CFrame.new(0, -0.44, -0.34) * CFrame.Angles(math.rad(12), 0, 0))

		local foregrip = makeGunPart("Foregrip", Vector3.new(0.20, 0.42, 0.22), Color3.fromRGB(34, 36, 42), Enum.Material.SmoothPlastic, gunModel)
		weldParts(body, foregrip, CFrame.new(0, -0.32, -0.66))

		local stock = makeGunPart("Stock", Vector3.new(0.20, 0.28, 0.65), Color3.fromRGB(40, 44, 52), Enum.Material.Metal, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.04, bodySize.Z * 0.5 + 0.28))
	elseif weaponId == "Shotgun" then
		local pump = makeGunPart("Pump", Vector3.new(0.28, 0.24, 0.78), Color3.fromRGB(115, 76, 46), Enum.Material.WoodPlanks, gunModel)
		weldParts(body, pump, CFrame.new(0, -0.14, -0.78))

		local underTube = makeGunPart("UnderTube", Vector3.new(0.15, 0.15, 1.05), Color3.fromRGB(36, 38, 44), Enum.Material.Metal, gunModel)
		weldParts(body, underTube, CFrame.new(0, -0.08, -1.42))

		local stock = makeGunPart("Stock", Vector3.new(0.24, 0.40, 0.92), Color3.fromRGB(108, 70, 42), Enum.Material.WoodPlanks, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.08, bodySize.Z * 0.5 + 0.40) * CFrame.Angles(math.rad(-6), 0, 0))
	elseif weaponId == "Rifle" then
		local mag = makeGunPart("Mag", Vector3.new(0.20, 0.78, 0.28), Color3.fromRGB(30, 32, 38), Enum.Material.Metal, gunModel)
		weldParts(body, mag, CFrame.new(0, -0.48, -0.36) * CFrame.Angles(math.rad(16), 0, 0))

		local handguard = makeGunPart("Handguard", Vector3.new(0.32, 0.30, 0.84), Color3.fromRGB(82, 62, 44), Enum.Material.WoodPlanks, gunModel)
		weldParts(body, handguard, CFrame.new(0, -0.04, -0.78))

		local stock = makeGunPart("Stock", Vector3.new(0.24, 0.40, 0.90), Color3.fromRGB(82, 62, 44), Enum.Material.WoodPlanks, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.06, bodySize.Z * 0.5 + 0.40) * CFrame.Angles(math.rad(-4), 0, 0))
	elseif weaponId == "Marksman" then
		local mag = makeGunPart("Mag", Vector3.new(0.20, 0.62, 0.34), Color3.fromRGB(32, 36, 42), Enum.Material.Metal, gunModel)
		weldParts(body, mag, CFrame.new(0, -0.42, -0.28))

		local rail = makeGunPart("QuadRail", Vector3.new(0.34, 0.32, 1.18), Color3.fromRGB(54, 60, 68), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, rail, CFrame.new(0, -0.02, -0.95))

		local scope = makeGunPart("ScopeTube", Vector3.new(0.22, 0.22, 0.96), Color3.fromRGB(26, 28, 34), Enum.Material.Metal, gunModel)
		weldParts(body, scope, CFrame.new(0, 0.34, -0.18))

		local scopeLens = makeGunPart("ScopeLens", Vector3.new(0.24, 0.24, 0.08), cfg.AccentColor, Enum.Material.Neon, gunModel)
		weldParts(body, scopeLens, CFrame.new(0, 0.34, -0.68))

		local stock = makeGunPart("PrecisionStock", Vector3.new(0.24, 0.42, 0.98), Color3.fromRGB(40, 46, 52), Enum.Material.Metal, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.06, bodySize.Z * 0.5 + 0.44))
	elseif weaponId == "VoidReaper" then
		-- Dark-energy violet plasma rifle with dual glowing crystal rails
		local rail = makeGunPart("VoidRail", Vector3.new(0.36, 0.14, 1.75), Color3.fromRGB(196, 86, 255), Enum.Material.Neon, gunModel)
		weldParts(body, rail, CFrame.new(0, 0.24, -0.45))
		local core = makeGunPart("VoidCell", Vector3.new(0.38, 0.28, 0.65), Color3.fromRGB(142, 46, 215), Enum.Material.Neon, gunModel)
		weldParts(body, core, CFrame.new(0, -0.18, -0.25))
		local stock = makeGunPart("VoidStock", Vector3.new(0.24, 0.42, 0.92), Color3.fromRGB(28, 20, 38), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.05, bodySize.Z * 0.5 + 0.42))
	elseif weaponId == "HellfireMinigun" then
		-- Multi-barrel rotary minigun + glowing crimson heat shroud + massive underslung ammo drum!
		local drum = makeGunPart("RotaryDrum", Vector3.new(0.68, 0.68, 0.85), Color3.fromRGB(48, 34, 30), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, drum, CFrame.new(0, -0.46, -0.15))
		for _, off in ipairs({ Vector3.new(-0.14, 0.12, -1.35), Vector3.new(0.14, 0.12, -1.35), Vector3.new(-0.14, -0.12, -1.35), Vector3.new(0.14, -0.12, -1.35) }) do
			local b = makeGunPart("MiniBarrel", Vector3.new(0.11, 0.11, 1.65), Color3.fromRGB(32, 28, 28), Enum.Material.Metal, gunModel)
			weldParts(body, b, CFrame.new(off))
		end
		local heatRing = makeGunPart("HeatRing", Vector3.new(0.46, 0.46, 0.22), Color3.fromRGB(255, 108, 36), Enum.Material.Neon, gunModel)
		weldParts(body, heatRing, CFrame.new(0, 0, -1.85))
	elseif weaponId == "Thunderstrike" then
		-- Arc-plasma coil cannon with triple glowing cyan tesla rings
		for idx, zOff in ipairs({ -0.55, -1.05, -1.55 }) do
			local coil = makeGunPart("TeslaCoil_" .. tostring(idx), Vector3.new(0.44, 0.44, 0.16), Color3.fromRGB(78, 232, 255), Enum.Material.Neon, gunModel)
			weldParts(body, coil, CFrame.new(0, 0.06, zOff))
		end
		local cell = makeGunPart("ArcBattery", Vector3.new(0.32, 0.52, 0.48), Color3.fromRGB(46, 138, 196), Enum.Material.Neon, gunModel)
		weldParts(body, cell, CFrame.new(0, -0.34, -0.22))
	elseif weaponId == "ShadowExecutioner" then
		-- Ultra-long suppressed obsidian anti-materiel sniper with crimson thermal optic
		local extBarrel = makeGunPart("StealthSuppressor", Vector3.new(0.18, 0.18, 1.85), Color3.fromRGB(18, 18, 22), Enum.Material.Metal, gunModel)
		weldParts(body, extBarrel, CFrame.new(0, 0.08, -1.55))
		local scope = makeGunPart("ThermalScope", Vector3.new(0.24, 0.24, 1.15), Color3.fromRGB(26, 24, 30), Enum.Material.Metal, gunModel)
		weldParts(body, scope, CFrame.new(0, 0.38, -0.18))
		local lens = makeGunPart("CrimsonLens", Vector3.new(0.26, 0.26, 0.10), Color3.fromRGB(255, 58, 98), Enum.Material.Neon, gunModel)
		weldParts(body, lens, CFrame.new(0, 0.38, -0.76))
		local stock = makeGunPart("ShadowStock", Vector3.new(0.24, 0.44, 1.05), Color3.fromRGB(22, 20, 26), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.06, bodySize.Z * 0.5 + 0.46))
	elseif weaponId == "ApocalypseLauncher" then
		-- Heavy twin-tube plasma-HE shoulder rocket launcher with glowing gold warhead cone!
		local tube = makeGunPart("LauncherTube", Vector3.new(0.58, 0.58, 2.35), Color3.fromRGB(36, 36, 44), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, tube, CFrame.new(0, 0.18, -0.45))
		local band = makeGunPart("HazardGoldBand", Vector3.new(0.64, 0.64, 0.34), Color3.fromRGB(255, 198, 56), Enum.Material.Neon, gunModel)
		weldParts(body, band, CFrame.new(0, 0.18, -1.35))
		local sight = makeGunPart("RocketSight", Vector3.new(0.18, 0.34, 0.45), Color3.fromRGB(255, 68, 82), Enum.Material.Neon, gunModel)
		weldParts(body, sight, CFrame.new(0.32, 0.46, -0.35))
	elseif weaponId == "KrissVector" then
		-- Angular Kriss Vector forward shroud + extended angled stick magazine + holographic red-dot + side laser!
		local shroud = makeGunPart("VectorShroud", Vector3.new(0.30, 0.56, 0.54), effBodyCol, effBodyMat, gunModel)
		weldParts(body, shroud, CFrame.new(0, -0.36, -0.45) * CFrame.Angles(math.rad(-18), 0, 0))
		local stickMag = makeGunPart("VectorMag", Vector3.new(0.18, 0.88, 0.22), Color3.fromRGB(24, 26, 32), Enum.Material.Metal, gunModel)
		weldParts(body, stickMag, CFrame.new(0, -0.62, -0.52) * CFrame.Angles(math.rad(-20), 0, 0))
		local holo = makeGunPart("HoloOptic", Vector3.new(0.22, 0.22, 0.38), Color3.fromRGB(28, 32, 38), Enum.Material.Metal, gunModel)
		weldParts(body, holo, CFrame.new(0, 0.32, -0.10))
		local laserMod = makeGunPart("LaserBox", Vector3.new(0.10, 0.12, 0.34), effAccentCol, Enum.Material.Neon, gunModel)
		weldParts(body, laserMod, CFrame.new(0.20, -0.02, -0.58))
		local stock = makeGunPart("FoldStock", Vector3.new(0.20, 0.28, 0.72), Color3.fromRGB(38, 42, 50), Enum.Material.Metal, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.02, bodySize.Z * 0.5 + 0.32))
	elseif weaponId == "HyperionRailgun" then
		-- Twin-prong electromagnetic railcannon with glowing plasma accelerator channel & rear capacitor!
		local topRail = makeGunPart("TopRailProng", Vector3.new(0.16, 0.16, 2.25), effBodyCol, Enum.Material.DiamondPlate, gunModel)
		weldParts(body, topRail, CFrame.new(0, 0.24, -1.25))
		local botRail = makeGunPart("BotRailProng", Vector3.new(0.16, 0.16, 2.25), effBodyCol, Enum.Material.DiamondPlate, gunModel)
		weldParts(body, botRail, CFrame.new(0, -0.08, -1.25))
		local plasmaCore = makeGunPart("RailPlasmaChannel", Vector3.new(0.12, 0.12, 2.15), effAccentCol, Enum.Material.Neon, gunModel)
		weldParts(body, plasmaCore, CFrame.new(0, 0.08, -1.20))
		local cap = makeGunPart("CapacitorCell", Vector3.new(0.42, 0.38, 0.58), effAccentCol, Enum.Material.Neon, gunModel)
		weldParts(body, cap, CFrame.new(0, -0.34, -0.12))
		local stock = makeGunPart("RailStock", Vector3.new(0.26, 0.44, 0.98), Color3.fromRGB(28, 32, 42), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.05, bodySize.Z * 0.5 + 0.44))
	elseif weaponId == "AutoShotgun" then
		local shield = makeGunPart("SpasHeatshield", Vector3.new(0.28, 0.16, 1.28), Color3.fromRGB(32, 36, 42), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, shield, CFrame.new(0, 0.22, -0.96))
		local tube = makeGunPart("SpasTube", Vector3.new(0.18, 0.18, 1.24), Color3.fromRGB(28, 30, 36), Enum.Material.Metal, gunModel)
		weldParts(body, tube, CFrame.new(0, -0.10, -1.36))
		local topStock = makeGunPart("SpasFoldingStock", Vector3.new(0.30, 0.10, 1.48), Color3.fromRGB(38, 42, 50), Enum.Material.Metal, gunModel)
		weldParts(body, topStock, CFrame.new(0, 0.30, 0.18))
	elseif weaponId == "HeavyLMG" then
		local boxMag = makeGunPart("SawBoxMag", Vector3.new(0.56, 0.56, 0.68), Color3.fromRGB(56, 70, 48), Enum.Material.Metal, gunModel)
		weldParts(body, boxMag, CFrame.new(0, -0.46, -0.22))
		local handle = makeGunPart("CarryHandle", Vector3.new(0.12, 0.18, 0.72), Color3.fromRGB(30, 32, 38), Enum.Material.Metal, gunModel)
		weldParts(body, handle, CFrame.new(0, 0.38, -0.35))
		local bipod = makeGunPart("FrontBipod", Vector3.new(0.42, 0.16, 0.18), Color3.fromRGB(28, 30, 36), Enum.Material.Metal, gunModel)
		weldParts(body, bipod, CFrame.new(0, -0.22, -1.25))
		local stock = makeGunPart("SawStock", Vector3.new(0.30, 0.44, 0.96), Color3.fromRGB(40, 44, 42), Enum.Material.Metal, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.04, bodySize.Z * 0.5 + 0.44))
	elseif weaponId == "CryoCannon" then
		for _, sx in ipairs({ -0.34, 0.34 }) do
			local tank = makeGunPart("CryoTank", Vector3.new(0.24, 0.24, 1.25), effAccentCol, Enum.Material.Neon, gunModel)
			weldParts(body, tank, CFrame.new(sx, 0.04, -0.25))
		end
		local nozzle = makeGunPart("FrostNozzle", Vector3.new(0.44, 0.44, 0.24), effAccentCol, Enum.Material.Neon, gunModel)
		weldParts(body, nozzle, CFrame.new(0, 0.04, -2.12))
	elseif weaponId == "SolarisLance" then
		for idx, zOff in ipairs({ -0.78, -1.36, -1.94 }) do
			local ring = makeGunPart("SolarRing_" .. tostring(idx), Vector3.new(0.44, 0.44, 0.14), effAccentCol, Enum.Material.Neon, gunModel)
			weldParts(body, ring, CFrame.new(0, 0.06, zOff))
		end
		local tip = makeGunPart("SolarTip", Vector3.new(0.26, 0.26, 0.46), effAccentCol, Enum.Material.Neon, gunModel)
		weldParts(body, tip, CFrame.new(0, 0.06, -2.68))
		local stock = makeGunPart("SolarStock", Vector3.new(0.28, 0.44, 0.96), effBodyCol, Enum.Material.DiamondPlate, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.05, bodySize.Z * 0.5 + 0.44))
	elseif weaponId == "ScarHeavy" then
		local mag = makeGunPart("ScarMag", Vector3.new(0.22, 0.72, 0.36), Color3.fromRGB(118, 102, 76), Enum.Material.Metal, gunModel)
		weldParts(body, mag, CFrame.new(0, -0.46, -0.26))
		local suppressor = makeGunPart("ScarSuppressor", Vector3.new(0.22, 0.22, 0.85), Color3.fromRGB(32, 34, 38), Enum.Material.Metal, gunModel)
		weldParts(barrel, suppressor, CFrame.new(0, 0, -0.82))
		local acog = makeGunPart("ACOGOptic", Vector3.new(0.22, 0.22, 0.74), Color3.fromRGB(34, 36, 40), Enum.Material.Metal, gunModel)
		weldParts(body, acog, CFrame.new(0, 0.34, -0.10))
		local acogLens = makeGunPart("ACOGLens", Vector3.new(0.18, 0.18, 0.06), effAccentCol, Enum.Material.Neon, gunModel)
		weldParts(body, acogLens, CFrame.new(0, 0.34, -0.48))
		local foregrip = makeGunPart("AngledForegrip", Vector3.new(0.18, 0.36, 0.22), Color3.fromRGB(38, 40, 44), Enum.Material.SmoothPlastic, gunModel)
		weldParts(body, foregrip, CFrame.new(0, -0.28, -0.82) * CFrame.Angles(math.rad(-22), 0, 0))
		local stock = makeGunPart("ScarBootStock", Vector3.new(0.26, 0.44, 0.96), effBodyCol, effBodyMat, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.05, bodySize.Z * 0.5 + 0.44))
	elseif weaponId == "NemesisGauss" then
		local topRail = makeGunPart("GaussTopRail", Vector3.new(0.16, 0.16, 2.38), Color3.fromRGB(34, 36, 40), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, topRail, CFrame.new(0, 0.24, -1.36))
		local botRail = makeGunPart("GaussBotRail", Vector3.new(0.16, 0.16, 2.38), Color3.fromRGB(34, 36, 40), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, botRail, CFrame.new(0, -0.08, -1.36))
		for idx, zOff in ipairs({ -0.82, -1.44, -2.06 }) do
			local coil = makeGunPart("GaussCoil_" .. tostring(idx), Vector3.new(0.40, 0.40, 0.16), effAccentCol, Enum.Material.Metal, gunModel)
			weldParts(body, coil, CFrame.new(0, 0.08, zOff))
		end
		local coreChannel = makeGunPart("GaussChannel", Vector3.new(0.10, 0.10, 2.28), effAccentCol, Enum.Material.Neon, gunModel)
		weldParts(body, coreChannel, CFrame.new(0, 0.08, -1.32))
		local drum = makeGunPart("GaussCapacitor", Vector3.new(0.46, 0.42, 0.64), Color3.fromRGB(48, 44, 38), Enum.Material.Metal, gunModel)
		weldParts(body, drum, CFrame.new(0, -0.36, -0.14))
		local stock = makeGunPart("GaussStock", Vector3.new(0.28, 0.46, 1.02), effBodyCol, Enum.Material.DiamondPlate, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.05, bodySize.Z * 0.5 + 0.46))
	elseif weaponId == "BarrettM82" then
		local mag = makeGunPart("BarrettMag50", Vector3.new(0.24, 0.62, 0.56), Color3.fromRGB(34, 36, 40), Enum.Material.Metal, gunModel)
		weldParts(body, mag, CFrame.new(0, -0.44, -0.34))
		local brake = makeGunPart("ArrowheadBrake", Vector3.new(0.46, 0.26, 0.44), effAccentCol, Enum.Material.Metal, gunModel)
		weldParts(barrel, brake, CFrame.new(0, 0, -1.04))
		local scope = makeGunPart("BarrettOptic", Vector3.new(0.24, 0.24, 1.22), Color3.fromRGB(28, 30, 34), Enum.Material.Metal, gunModel)
		weldParts(body, scope, CFrame.new(0, 0.38, -0.22))
		local bipod = makeGunPart("BarrettBipod", Vector3.new(0.44, 0.16, 0.22), Color3.fromRGB(32, 34, 38), Enum.Material.Metal, gunModel)
		weldParts(body, bipod, CFrame.new(0, -0.24, -1.06))
		local stock = makeGunPart("BarrettStock", Vector3.new(0.28, 0.48, 1.08), effBodyCol, effBodyMat, gunModel)
		weldParts(body, stock, CFrame.new(0, -0.04, bodySize.Z * 0.5 + 0.50))
	elseif weaponId == "AegisValkyrie" then
		local drum = makeGunPart("VulcanDrum", Vector3.new(0.74, 0.72, 0.92), Color3.fromRGB(48, 52, 46), Enum.Material.DiamondPlate, gunModel)
		weldParts(body, drum, CFrame.new(0, -0.48, -0.10))
		for i = 0, 5 do
			local ang = math.rad(i * 60)
			local bx = math.cos(ang) * 0.16
			local by = math.sin(ang) * 0.16
			local b = makeGunPart("VulcanBarrel_" .. tostring(i + 1), Vector3.new(0.09, 0.09, 2.08), Color3.fromRGB(34, 38, 42), Enum.Material.Metal, gunModel)
			weldParts(body, b, CFrame.new(bx, by, -1.52))
		end
		for idx, zOff in ipairs({ -1.08, -2.14 }) do
			local clamp = makeGunPart("VulcanClamp_" .. tostring(idx), Vector3.new(0.52, 0.52, 0.18), effAccentCol, Enum.Material.Metal, gunModel)
			weldParts(body, clamp, CFrame.new(0, 0, zOff))
		end
		local topBar = makeGunPart("VulcanCarryBar", Vector3.new(0.46, 0.16, 0.92), Color3.fromRGB(30, 32, 36), Enum.Material.Metal, gunModel)
		weldParts(body, topBar, CFrame.new(0, 0.42, -0.18))
	end

	-- Support-hand grip point (gun-local, relative to the Grip part) so the client can pose the
	-- left hand on the foregrip / pump / handguard for a proper two-handed stance.
	local supportOffsets: { [string]: Vector3 } = {
		Pistol = Vector3.new(-0.14, -0.04, -0.02),
		SMG = Vector3.new(-0.04, 0.04, -0.92),
		Shotgun = Vector3.new(-0.04, 0.16, -1.10),
		Rifle = Vector3.new(-0.04, 0.24, -1.04),
		Marksman = Vector3.new(-0.04, 0.24, -1.18),
		KrissVector = Vector3.new(-0.04, 0.02, -0.86),
		AutoShotgun = Vector3.new(-0.04, 0.16, -1.12),
		HeavyLMG = Vector3.new(-0.08, 0.04, -1.16),
		ScarHeavy = Vector3.new(-0.04, 0.20, -1.06),
		BarrettM82 = Vector3.new(-0.04, 0.24, -1.26),
		VoidReaper = Vector3.new(-0.04, 0.22, -1.08),
		HellfireMinigun = Vector3.new(-0.08, -0.04, -1.12),
		Thunderstrike = Vector3.new(-0.04, 0.20, -1.08),
		ShadowExecutioner = Vector3.new(-0.04, 0.24, -1.24),
		ApocalypseLauncher = Vector3.new(-0.06, 0.22, -1.05),
		HyperionRailgun = Vector3.new(-0.04, 0.22, -1.18),
		CryoCannon = Vector3.new(-0.04, 0.16, -1.08),
		SolarisLance = Vector3.new(-0.04, 0.22, -1.20),
		NemesisGauss = Vector3.new(-0.04, 0.22, -1.24),
		AegisValkyrie = Vector3.new(-0.08, -0.02, -1.14),
	}
	gunModel:SetAttribute("SupportGripOffset", supportOffsets[weaponId] or Vector3.new(0, 0.05, -0.45))

	syncCharacterWeaponAttrs(player)
end

function WeaponService.GetState(player: Player): PlayerCombatState
	return getOrCreateWeaponState(player)
end

function WeaponService.ResetPlayer(player: Player)
	local ammoMap: { [string]: number } = {}
	local reserveMap: { [string]: number } = {}
	for id, cfg in pairs(GameConfig.Weapons) do
		ammoMap[id] = cfg.MagSize
		reserveMap[id] = cfg.MaxReserve or (cfg.MagSize * 6)
	end
	playerStates[player] = {
		OwnedWeapons = { Pistol = true },
		ActiveWeapon = "Pistol",
		Ammo = ammoMap,
		Reserve = reserveMap,
		IsReloading = false,
		ReloadToken = 0,
		LastFireTime = 0,
		LastEmptyClickTime = 0,
		DamageBonusLevel = 0,
	}
	WeaponService.AttachWeaponModel(player)
	if onStateChangedCallback then
		onStateChangedCallback(player)
	end
end

function WeaponService.RefillAllAmmo(player: Player): boolean
	local state = getOrCreateWeaponState(player)
	local anyRefilled = false
	for id, owned in pairs(state.OwnedWeapons) do
		if owned then
			local cfg = GameConfig.Weapons[id]
			if cfg then
				local effMag = getEffectiveMagSize(player, cfg)
				local maxRes = getEffectiveMaxReserve(player, cfg)
				if (state.Ammo[id] or 0) < effMag or (state.Reserve[id] or 0) < maxRes then
					state.Ammo[id] = effMag
					state.Reserve[id] = maxRes
					anyRefilled = true
				end
			end
		end
	end
	if anyRefilled then
		if state.IsReloading then
			state.IsReloading = false
			state.ReloadToken += 1
			syncCharacterWeaponAttrs(player)
			broadcastWeaponAction(player, "ReloadStop", state.ActiveWeapon)
		end
		if onStateChangedCallback then
			onStateChangedCallback(player)
		end
	end
	return anyRefilled
end

function WeaponService.AddReserveAmmo(player: Player, fraction: number): number
	local state = getOrCreateWeaponState(player)
	local ratio = math.clamp(fraction, 0.1, 1.0)
	local totalAdded = 0
	for id, owned in pairs(state.OwnedWeapons) do
		if owned then
			local cfg = GameConfig.Weapons[id]
			if cfg then
				local effMag = getEffectiveMagSize(player, cfg)
				local maxRes = getEffectiveMaxReserve(player, cfg)
				local curRes = state.Reserve[id] or 0
				local addAmt = math.max(effMag, math.ceil(maxRes * ratio))
				local newRes = math.min(maxRes, curRes + addAmt)
				totalAdded += math.max(0, newRes - curRes)
				state.Reserve[id] = newRes
				if (state.Ammo[id] or 0) < effMag then
					local magAdd = effMag - (state.Ammo[id] or 0)
					state.Ammo[id] = effMag
					totalAdded += magAdd
				end
			end
		end
	end
	if onStateChangedCallback then
		onStateChangedCallback(player)
	end
	return totalAdded
end

function WeaponService.RemovePlayer(player: Player)
	playerStates[player] = nil
end

function WeaponService.GrantWeapon(player: Player, weaponId: string): boolean
	if not GameConfig.Weapons[weaponId] then
		return false
	end
	local state = getOrCreateWeaponState(player)
	if state.OwnedWeapons[weaponId] then
		return false
	end
	local prevWeapon = state.ActiveWeapon
	if state.IsReloading then
		broadcastWeaponAction(player, "ReloadStop", prevWeapon)
	end
	state.OwnedWeapons[weaponId] = true
	local wCfg = GameConfig.Weapons[weaponId]
	state.Ammo[weaponId] = getEffectiveMagSize(player, wCfg)
	state.Reserve[weaponId] = getEffectiveMaxReserve(player, wCfg)
	state.ActiveWeapon = weaponId
	state.IsReloading = false
	state.ReloadToken += 1
	WeaponService.AttachWeaponModel(player)
	broadcastWeaponAction(player, "Unequip", prevWeapon)
	task.delay(0.06, function()
		if player.Parent == Players then
			broadcastWeaponAction(player, "Equip", weaponId)
		end
	end)
	if onStateChangedCallback then
		onStateChangedCallback(player)
	end
	return true
end

function WeaponService.UpgradeDamage(player: Player): (boolean, number)
	local state = getOrCreateWeaponState(player)
	state.DamageBonusLevel += 1
	if onStateChangedCallback then
		onStateChangedCallback(player)
	end
	return true, state.DamageBonusLevel
end

function WeaponService.EquipWeapon(player: Player, weaponId: string)
	if typeof(weaponId) ~= "string" then
		return
	end
	local state = getOrCreateWeaponState(player)
	if not state.OwnedWeapons[weaponId] or state.ActiveWeapon == weaponId then
		return
	end
	local prevWeapon = state.ActiveWeapon
	if state.IsReloading then
		broadcastWeaponAction(player, "ReloadStop", prevWeapon)
	end
	state.ActiveWeapon = weaponId
	state.IsReloading = false
	state.ReloadToken += 1
	WeaponService.AttachWeaponModel(player)
	broadcastWeaponAction(player, "Unequip", prevWeapon)
	task.delay(0.06, function()
		if player.Parent == Players and getOrCreateWeaponState(player).ActiveWeapon == weaponId then
			broadcastWeaponAction(player, "Equip", weaponId)
		end
	end)
	if onStateChangedCallback then
		onStateChangedCallback(player)
	end
end

function WeaponService.StartReload(player: Player)
	local state = getOrCreateWeaponState(player)
	local cfg = GameConfig.Weapons[state.ActiveWeapon]
	if not cfg then
		return
	end
	if state.IsReloading then
		return
	end
	local currentMag = state.Ammo[state.ActiveWeapon] or 0
	local effMagSize = getEffectiveMagSize(player, cfg)
	if currentMag >= effMagSize then
		return
	end

	local currentReserve = state.Reserve[state.ActiveWeapon] or 0
	-- Sidearm Pistol never soft-locks: if completely empty, load an emergency magazine
	local emergencyPistol = (state.ActiveWeapon == "Pistol" and currentMag <= 0 and currentReserve <= 0)
	if currentReserve <= 0 and not emergencyPistol then
		local now = os.clock()
		if now - state.LastEmptyClickTime >= 0.28 then
			state.LastEmptyClickTime = now
			broadcastWeaponAction(player, "Empty", state.ActiveWeapon)
		end
		return
	end

	state.IsReloading = true
	state.ReloadToken += 1
	local token = state.ReloadToken
	local weaponId = state.ActiveWeapon

	syncCharacterWeaponAttrs(player)
	broadcastWeaponAction(player, "ReloadStart", weaponId)

	if onStateChangedCallback then
		onStateChangedCallback(player)
	end

	local mods = getPlayerMods(player)
	local effReloadTime = math.max(0.32, cfg.ReloadTime * ((mods and mods.ReloadMult) or 1.0))
	task.delay(effReloadTime, function()
		local current = playerStates[player]
		if not current or current.ReloadToken ~= token then
			return
		end
		local magNow = current.Ammo[weaponId] or 0
		local resNow = current.Reserve[weaponId] or 0
		local targetMag = getEffectiveMagSize(player, cfg)
		local needed = math.max(0, targetMag - magNow)
		if resNow > 0 then
			local loadAmt = math.min(needed, resNow)
			current.Ammo[weaponId] = magNow + loadAmt
			current.Reserve[weaponId] = resNow - loadAmt
		elseif weaponId == "Pistol" and magNow <= 0 then
			current.Ammo[weaponId] = targetMag
		end
		current.IsReloading = false
		syncCharacterWeaponAttrs(player)
		if onStateChangedCallback then
			onStateChangedCallback(player)
		end
	end)
end

local function isFiniteVector3(v: any): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	return v.X == v.X
		and v.Y == v.Y
		and v.Z == v.Z
		and math.abs(v.X) < 1e6
		and math.abs(v.Y) < 1e6
		and math.abs(v.Z) < 1e6
end

-- Uniform circular cone spread (never square box distortion)
local function applySpread(direction: Vector3, spreadDeg: number): Vector3
	if spreadDeg <= 0 then
		return direction.Unit
	end
	local maxRad = math.rad(spreadDeg)
	local theta = math.random() * math.pi * 2
	local radius = math.sqrt(math.random()) * maxRad
	local rx = math.cos(theta) * radius
	local ry = math.sin(theta) * radius
	local lookCF = CFrame.lookAt(Vector3.zero, direction.Unit)
	return (lookCF * CFrame.Angles(rx, ry, 0)).LookVector.Unit
end

local function findZombieModel(inst: Instance?): Model?
	local curr = inst
	while curr and curr ~= Workspace do
		if curr:IsA("Model") and curr:GetAttribute("IsZombie") == true then
			return curr
		end
		curr = curr.Parent
	end
	return nil
end

local function getMuzzlePosition(player: Player): Vector3?
	local char = player.Character
	if not char then
		return nil
	end
	local gun = char:FindFirstChild("EquippedWeapon")
	if gun then
		local muzzle = gun:FindFirstChild("Muzzle")
		if muzzle and muzzle:IsA("BasePart") then
			local att = muzzle:FindFirstChild("MuzzleAttachment")
			if att and att:IsA("Attachment") then
				return att.WorldPosition
			end
			return muzzle.Position
		end
	end
	local head = char:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position
	end
	return nil
end

local function handleFireWeapon(player: Player, shotData: any)
	local char = player.Character
	if not char then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end

	local state = getOrCreateWeaponState(player)
	-- Validate weapon ownership & config on server
	if not state.OwnedWeapons[state.ActiveWeapon] then
		return
	end
	local cfg = GameConfig.Weapons[state.ActiveWeapon]
	if not cfg then
		return
	end

	-- Parse structured { Origin, Direction, TargetPos } (with legacy Vector3 fallback)
	local clientOrigin: Vector3? = nil
	local clientDir: Vector3? = nil
	local legacyAimPoint: Vector3? = nil
	if typeof(shotData) == "table" then
		if isFiniteVector3(shotData.Origin) then
			clientOrigin = shotData.Origin
		end
		if isFiniteVector3(shotData.Direction) and (shotData.Direction :: Vector3).Magnitude > 0.01 then
			clientDir = (shotData.Direction :: Vector3).Unit
		end
		if isFiniteVector3(shotData.TargetPos) then
			legacyAimPoint = shotData.TargetPos
		end
	elseif isFiniteVector3(shotData) then
		legacyAimPoint = shotData
	else
		return
	end

	if not clientDir and not legacyAimPoint then
		return
	end

	local now = os.clock()

	-- Trigger dry-fire empty click cleanly if out of ammo
	local currentAmmo = state.Ammo[state.ActiveWeapon] or 0
	if currentAmmo <= 0 then
		if now - state.LastEmptyClickTime >= 0.28 then
			state.LastEmptyClickTime = now
			broadcastWeaponAction(player, "Empty", state.ActiveWeapon)
		end
		if not state.IsReloading then
			WeaponService.StartReload(player)
		end
		return
	end

	if state.IsReloading then
		return
	end

	local mods = getPlayerMods(player)
	local perks = getPerkBonuses(player)
	local rofMult = WeaponService.GetEffectiveFireRateMult(player)
	local effectiveFireRate = cfg.FireRate / math.max(0.5, rofMult)
	if now - state.LastFireTime < effectiveFireRate * 0.85 then
		return
	end

	state.LastFireTime = now
	-- Overdrive Power-Up grants bottomless magazine!
	if not (powerupServiceRef and powerupServiceRef.IsOverdriveActive()) then
		state.Ammo[state.ActiveWeapon] = currentAmmo - 1
	end

	-- Exclude all player characters and cosmetic folders from hit detection
	local ignoreList: { Instance } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(ignoreList, p.Character)
		end
	end
	local vfxFolder = Workspace:FindFirstChild("VFX")
	if vfxFolder then
		table.insert(ignoreList, vfxFolder)
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = ignoreList

	-- Server-validated muzzle origin:
	-- Because procedural arm poses run client-side, the client sends the live MuzzleAttachment
	-- world position, and the server validates both max proximity to the authoritative character
	-- chest AND a chest-to-muzzle obstruction raycast (preventing wall-clipping exploits AND
	-- ensuring point-blank zombies right in front of the player are never bypassed!).
	local chestAnchor = root.Position + Vector3.new(0, 1.35, 0)
	local baseDir: Vector3
	if clientDir then
		baseDir = clientDir
	elseif legacyAimPoint then
		local d = legacyAimPoint - chestAnchor
		baseDir = (d.Magnitude > 0.05) and d.Unit or root.CFrame.LookVector
	else
		baseDir = root.CFrame.LookVector
	end

	local validatedOrigin: Vector3
	if clientOrigin then
		local offset = clientOrigin - chestAnchor
		local maxAllowedRadius = math.clamp(5.2 + root.AssemblyLinearVelocity.Magnitude * 0.14, 5.2, 8.5)
		if offset.Magnitude > maxAllowedRadius then
			validatedOrigin = chestAnchor + offset.Unit * maxAllowedRadius
		else
			validatedOrigin = clientOrigin
		end
	else
		local serverMuzzle = getMuzzlePosition(player)
		if serverMuzzle and (serverMuzzle - chestAnchor).Magnitude <= 5.2 and serverMuzzle.Y >= root.Position.Y + 0.5 then
			validatedOrigin = serverMuzzle
		else
			validatedOrigin = chestAnchor + baseDir * 1.4
		end
	end

	-- Anti-wall-clipping & point-blank safety check from authoritative chest -> validatedOrigin
	local chestToMuzzle = validatedOrigin - chestAnchor
	if chestToMuzzle.Magnitude > 0.08 then
		local clipCheck = Workspace:Raycast(chestAnchor, chestToMuzzle, rayParams)
		if clipCheck then
			-- Pull origin back just in front of the blocking wall or point-blank zombie!
			validatedOrigin = clipCheck.Position - chestToMuzzle.Unit * 0.14
			if legacyAimPoint then
				local recalc = legacyAimPoint - validatedOrigin
				if recalc.Magnitude > 0.05 then
					baseDir = recalc.Unit
				end
			end
		end
	end

	local rayOrigin = validatedOrigin
	local maxRange = cfg.Range
	local damageMult = (1 + (state.DamageBonusLevel * 0.15)) * ((mods and mods.DamageMult) or 1.0) * ((perks and perks.DamageMult) or 1.0)
	local spreadMult = (mods and mods.SpreadMult) or 1.0
	local armorPen = (mods and mods.ArmorPen) or 0.0
	local critChance = math.min(0.85, ((mods and mods.CritChance) or 0.0) + ((perks and perks.CritChance) or 0.0))
	local critMult = (mods and mods.CritMult) or 1.85
	local hsBonus = ((perks and perks.HeadshotBonus) or 0.0) + ((mods and mods.HeadshotBonus) or 0.0)
	local bossBonus = (mods and mods.BossDamageBonus) or 0.0
	local execBonus = (mods and mods.ExecuteBonus) or 0.0
	local instaKillOn = (powerupServiceRef and powerupServiceRef.IsInstaKillActive()) == true
	local pelletsPayload = {}

	for pelletIdx = 1, cfg.Pellets do
		local effectiveSpread = (cfg.Pellets > 1 and pelletIdx == 1) and 0 or (cfg.SpreadDeg * spreadMult)
		local pelletDir = applySpread(baseDir, effectiveSpread)
		local result = Workspace:Raycast(rayOrigin, pelletDir * maxRange, rayParams)
		local endPos = rayOrigin + pelletDir * maxRange
		local hitNormal = -pelletDir
		local hitZombie = false
		local isCrit = false
		local didKillPellet = false
		local elemTag = ""
		local dealtDamage = 0

		if result then
			endPos = result.Position
			hitNormal = result.Normal
			local zombieModel = findZombieModel(result.Instance)
			if zombieModel and zombieServiceRef then
				local isHeadshot = (result.Instance.Name == "Head")
				local isLuckyCrit = (not isHeadshot and critChance > 0 and math.random() < critChance)
				isCrit = isHeadshot or isLuckyCrit
				local critFactor = isHeadshot and (cfg.HeadshotMultiplier + hsBonus) or (isLuckyCrit and critMult or 1)
				local rawDamage = cfg.Damage * damageMult * critFactor
				local zType = tostring(zombieModel:GetAttribute("ZombieType") or "")
				local isBossOrElite = (zombieModel:GetAttribute("IsBoss") == true) or zType == "Elite" or zType == "Mutant" or zType == "VoidWraith" or zType == "FrostStalker" or zType == "PyroJuggernaut" or zType == "AetherSentinel"
				if bossBonus > 0 and isBossOrElite then
					rawDamage *= (1 + bossBonus)
				end
				if execBonus > 0 then
					local zHumCheck = zombieModel:FindFirstChildOfClass("Humanoid")
					if zHumCheck and zHumCheck.MaxHealth > 0 and (zHumCheck.Health / zHumCheck.MaxHealth) <= 0.35 then
						rawDamage *= (1 + execBonus)
					end
				end
				if instaKillOn then
					if zombieModel:GetAttribute("IsBoss") == true then
						rawDamage *= 2.5
					else
						rawDamage = 99999
					end
				end
				local zRes = tonumber(zombieModel:GetAttribute("DamageResistance")) or 0
				local totalPen = armorPen
				if cfg.SpecialEffect == "VoidPierce" then
					totalPen = math.min(0.95, totalPen + 0.55)
				elseif cfg.SpecialEffect == "StealthCrit" then
					totalPen = math.min(0.95, totalPen + 0.70)
				elseif cfg.SpecialEffect == "RailPierce" then
					totalPen = math.min(0.95, totalPen + 0.80)
				elseif cfg.SpecialEffect == "Frostbeam" then
					totalPen = math.min(0.95, totalPen + 0.60)
				elseif cfg.SpecialEffect == "SolarMelt" then
					totalPen = math.min(0.95, totalPen + 0.75)
				elseif cfg.SpecialEffect == "GaussPenetrator" then
					totalPen = math.min(0.95, totalPen + 0.85)
				elseif cfg.SpecialEffect == "HeavyCaliber50" then
					totalPen = math.min(0.95, totalPen + 0.65)
				elseif cfg.SpecialEffect == "VulcanShredder" then
					totalPen = math.min(0.95, totalPen + 0.55)
				end
				if totalPen > 0 and zRes > 0 then
					local pierced = zRes * totalPen
					rawDamage = rawDamage / math.max(0.35, 1 - pierced)
				end
				dealtDamage = math.floor(rawDamage + 0.5)
				local didHit, didKill = zombieServiceRef.DamageZombie(zombieModel, dealtDamage, player)
				hitZombie = didHit
				didKillPellet = (didKill == true)
				if didHit then
					if isHeadshot and didKillPellet and onHeadshotKillCallback then
						onHeadshotKillCallback(player)
					end
					-- Round 5: CryoNova (Headshot unleashes 12-stud glacial frost pulse!)
					if isHeadshot and mods and (mods.CryoNova or 0) > 0 and zombieServiceRef then
						local frostDmg = math.max(14, math.floor(dealtDamage * 0.35 * mods.CryoNova))
						local pulseR = 11.5 + mods.CryoNova * 2.0
						for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
							if zm ~= zombieModel and zm.Parent then
								local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
								if zr and zr:IsA("BasePart") and (zr.Position - endPos).Magnitude <= pulseR then
									zombieServiceRef.DamageZombie(zm, frostDmg, player, false)
									local zh = zm:FindFirstChildOfClass("Humanoid")
									if zh and zh.Health > 0 and not zm:GetAttribute("CryoChilled") then
										local origSpd = zh.WalkSpeed
										zh.WalkSpeed = math.max(3.5, origSpd * 0.55)
										zm:SetAttribute("CryoChilled", true)
										task.delay(3.0, function()
											if zm.Parent then
												zm:SetAttribute("CryoChilled", false)
												if zh and zh.Parent and zh.Health > 0 then
													zh.WalkSpeed = origSpd
												end
											end
										end)
									end
								end
							end
						end
						local ring = Instance.new("Part")
						ring.Name = "CryoNovaRing"
						ring.Shape = Enum.PartType.Cylinder
						ring.Anchored = true; ring.CanCollide = false; ring.CanQuery = false
						ring.Material = Enum.Material.Neon
						ring.Color = Color3.fromRGB(112, 242, 255)
						ring.Transparency = 0.25
						ring.Size = Vector3.new(0.28, 3, 3)
						ring.CFrame = CFrame.new(endPos) * CFrame.Angles(0, 0, math.rad(90))
						ring.Parent = getVfxParent()
						game:GetService("TweenService"):Create(ring, TweenInfo.new(0.36, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
							Size = Vector3.new(0.14, pulseR * 2, pulseR * 2),
							Transparency = 1,
						}):Play()
						task.delay(0.4, function() if ring.Parent then ring:Destroy() end end)
					end
					-- Combine Roguelike mods with Mythical weapon innate superpowers!
					local effMods = mods or {
						FireRounds = 0, ElectricRounds = 0, ExplosiveRounds = 0,
						ExplosiveDeath = 0, AmmoScavenger = 0, CryoRounds = 0, RicochetRounds = 0,
						ChainThermal = 0, FrostShatter = 0,
					}
					local combined = {
						FireRounds = (effMods.FireRounds or 0) + ((cfg.SpecialEffect == "Incendiary" or cfg.SpecialEffect == "SolarMelt") and 2 or ((cfg.SpecialEffect == "VulcanShredder") and 1 or 0)),
						ElectricRounds = (effMods.ElectricRounds or 0) + ((cfg.SpecialEffect == "ChainLightning") and 3 or 0),
						ExplosiveRounds = (effMods.ExplosiveRounds or 0) + ((cfg.SpecialEffect == "RocketHE") and 3 or ((cfg.SpecialEffect == "SolarMelt") and 1 or 0)),
						ExplosiveDeath = (effMods.ExplosiveDeath or 0) + ((cfg.SpecialEffect == "VoidPierce" or cfg.SpecialEffect == "GaussPenetrator") and 1 or 0),
						AmmoScavenger = effMods.AmmoScavenger or 0,
						CryoRounds = (effMods.CryoRounds or 0) + ((cfg.SpecialEffect == "Frostbeam") and 2 or 0),
						RicochetRounds = (effMods.RicochetRounds or 0) + ((cfg.SpecialEffect == "VulcanShredder") and 1 or 0),
						ChainThermal = (effMods.ChainThermal or 0) + ((cfg.SpecialEffect == "SolarMelt") and 1 or 0),
						FrostShatter = (effMods.FrostShatter or 0) + ((cfg.SpecialEffect == "Frostbeam") and 1 or 0),
					}
					if cfg.SpecialEffect == "GaussPenetrator" then
						elemTag = "GAUSS"
					elseif cfg.SpecialEffect == "HeavyCaliber50" then
						elemTag = "50BMG"
					elseif cfg.SpecialEffect == "VulcanShredder" then
						elemTag = "VULCAN"
					elseif cfg.SpecialEffect == "RailPierce" then
						elemTag = "RAIL"
					elseif cfg.SpecialEffect == "SolarMelt" then
						elemTag = "SOLAR"
					elseif cfg.SpecialEffect == "Frostbeam" then
						elemTag = "CRYO"
					elseif cfg.SpecialEffect == "VoidPierce" then
						elemTag = "VOID"
					elseif cfg.SpecialEffect == "StealthCrit" then
						elemTag = "EXEC"
					elseif combined.CryoRounds > 0 then
						elemTag = "CRYO"
					elseif combined.ElectricRounds > 0 then
						elemTag = "ARC"
					elseif combined.FireRounds > 0 then
						elemTag = "BURN"
					elseif combined.ExplosiveRounds > 0 then
						elemTag = "HE"
					end
					applyElementalAndKillEffects(player, zombieModel, endPos, dealtDamage, didKill == true, combined, state, cfg)

					-- Glacial Ice Shatter / Solar Napalm Spread AoE bursts on kill!
					if didKill == true then
						if (combined.FrostShatter or 0) > 0 and zombieModel:GetAttribute("CryoChilled") == true then
							local shDmg = math.max(35, math.floor(dealtDamage * 0.95))
							for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
								if zm ~= zombieModel and zm.Parent then
									local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
									if zr and zr:IsA("BasePart") and (zr.Position - endPos).Magnitude <= 16 then
										zombieServiceRef.DamageZombie(zm, shDmg, player, false)
									end
								end
							end
						end
						if (combined.ChainThermal or 0) > 0 then
							local thDmg = math.max(28, math.floor(dealtDamage * 0.72))
							for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
								if zm ~= zombieModel and zm.Parent then
									local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
									if zr and zr:IsA("BasePart") and (zr.Position - endPos).Magnitude <= 15 then
										zombieServiceRef.DamageZombie(zm, thDmg, player, false)
									end
								end
							end
						end
					end

					-- Hyperion X-9 Railcannon (3 extra), Nemesis M99 Gauss (4 extra = 5 total), & M82A1 .50 BMG (1 extra = 2-target collateral pierce)!
					if cfg.SpecialEffect == "RailPierce" or cfg.SpecialEffect == "GaussPenetrator" or cfg.SpecialEffect == "HeavyCaliber50" then
						local isGauss = (cfg.SpecialEffect == "GaussPenetrator")
						local is50 = (cfg.SpecialEffect == "HeavyCaliber50")
						local maxExtraPierce = isGauss and 4 or (is50 and 1 or 3)
						local pierceRatio = isGauss and 0.90 or (is50 and 0.78 or 0.85)
						local piercedSet: { [Model]: boolean } = { [zombieModel] = true }
						local piercedCount = 0
						local beamDmg = math.floor(dealtDamage * pierceRatio)
						for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
							if not piercedSet[zm] and zm.Parent then
								local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
								if zr and zr:IsA("BasePart") then
									local toZ = zr.Position - rayOrigin
									local proj = toZ:Dot(pelletDir)
									if proj > 2 and proj <= maxRange then
										local perp = (toZ - pelletDir * proj).Magnitude
										if perp <= (isGauss and 3.8 or 3.4) then
											piercedSet[zm] = true
											piercedCount += 1
											zombieServiceRef.DamageZombie(zm, beamDmg, player, false)
											if piercedCount >= maxExtraPierce then break end
										end
									end
								end
							end
						end
						if isGauss then
							local ring = Instance.new("Part")
							ring.Name = "GaussShockwave"
							ring.Shape = Enum.PartType.Cylinder
							ring.Anchored = true; ring.CanCollide = false; ring.CanQuery = false
							ring.Material = Enum.Material.Neon
							ring.Color = Color3.fromRGB(224, 186, 104)
							ring.Transparency = 0.25
							ring.Size = Vector3.new(0.24, 2.5, 2.5)
							ring.CFrame = CFrame.new(endPos) * CFrame.Angles(0, 0, math.rad(90))
							ring.Parent = getVfxParent()
							game:GetService("TweenService"):Create(ring, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
								Size = Vector3.new(0.10, 14, 14),
								Transparency = 1,
							}):Play()
							task.delay(0.32, function() if ring.Parent then ring:Destroy() end end)
						end
					end
				end
			elseif cfg.SpecialEffect == "RocketHE" and zombieServiceRef then
				-- Apocalypse Launcher explodes on terrain/wall impact too (16-stud shockwave)!
				local TweenService = game:GetService("TweenService")
				local sphere = Instance.new("Part")
				sphere.Shape = Enum.PartType.Ball
				sphere.Anchored = true; sphere.CanCollide = false; sphere.CanQuery = false
				sphere.Material = Enum.Material.Neon
				sphere.Color = Color3.fromRGB(255, 186, 48)
				sphere.Transparency = 0.2
				sphere.Size = Vector3.new(2, 2, 2)
				sphere.CFrame = CFrame.new(endPos)
				sphere.Parent = getVfxParent()
				TweenService:Create(sphere, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = Vector3.new(28, 28, 28),
					Transparency = 1,
				}):Play()
				task.delay(0.38, function() if sphere.Parent then sphere:Destroy() end end)
				local splash = math.floor(cfg.Damage * damageMult * 0.72)
				for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
					local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
					if zr and zr:IsA("BasePart") and (zr.Position - endPos).Magnitude <= 16 then
						zombieServiceRef.DamageZombie(zm, splash, player, false)
					end
				end
			end
		end

		table.insert(pelletsPayload, {
			StartPos = rayOrigin,
			EndPos = endPos,
			HitNormal = hitNormal,
			HitZombie = hitZombie,
			IsCrit = isCrit,
			DidKill = didKillPellet,
			Tag = elemTag,
			Damage = dealtDamage,
		})
	end

	fireWeaponRemote:FireAllClients({
		ShooterUserId = player.UserId,
		WeaponId = state.ActiveWeapon,
		TracerColor = cfg.TracerColor,
		Pellets = pelletsPayload,
	})

	if state.Ammo[state.ActiveWeapon] <= 0 then
		-- Brief pause before auto-reload so the final shot is heard clearly
		task.delay(0.18, function()
			local st = playerStates[player]
			if st and st.ActiveWeapon == cfg.Id and (st.Ammo[cfg.Id] or 0) <= 0 and not st.IsReloading then
				WeaponService.StartReload(player)
			end
		end)
		if onStateChangedCallback then
			onStateChangedCallback(player)
		end
	elseif onStateChangedCallback then
		onStateChangedCallback(player)
	end
end

function WeaponService.Init(zombieService: any, remotesFolder: Folder, onStateChanged: (player: Player) -> ())
	zombieServiceRef = zombieService
	onStateChangedCallback = onStateChanged

	fireWeaponRemote = remotesFolder:WaitForChild("FireWeapon") :: RemoteEvent
	weaponActionRemote = remotesFolder:WaitForChild("WeaponAction") :: RemoteEvent
	local reloadRemote = remotesFolder:WaitForChild("ReloadWeapon") :: RemoteEvent
	local equipRemote = remotesFolder:WaitForChild("EquipWeapon") :: RemoteEvent

	fireWeaponRemote.OnServerEvent:Connect(handleFireWeapon)
	reloadRemote.OnServerEvent:Connect(function(player)
		WeaponService.StartReload(player)
	end)
	equipRemote.OnServerEvent:Connect(function(player, weaponId)
		WeaponService.EquipWeapon(player, weaponId)
	end)
end

return WeaponService

