--!strict
-- BlackMarketService.luau
-- Server-authoritative Wave 10 Underground Black Market Bunker, Mythical Weapons,
-- Legendary Equipment ([Q] Injector, [V] Tactical Scanner, [F] Guardian Shield, Juggernaut Armor, Phantom Boots),
-- and 6 Functional Special Survival Items (Medkit, Team Ammo Crate, 45s Mini-Sentry, Proximity Mine, Airstrike, Core Repair)!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local BlackMarketService = {}

export type BlackMarketCallbacks = {
	GetPlayerBlackCoins: (player: Player) -> number,
	SpendPlayerBlackCoins: (player: Player, amount: number) -> boolean,
	HealPlayer: (player: Player, amount: number) -> (),
	AddPlayerArmor: (player: Player, maxBonus: number, refillAmt: number) -> (),
	HealPowerCore: (amount: number) -> (),
	OnGearUpdated: (player: Player) -> (),
	NotifyFeed: (text: string, color: Color3?) -> (),
	OnMythicalPurchased: ((player: Player, weaponId: string) -> ())?,
}

export type PlayerGearState = {
	OwnedEquipment: { [string]: boolean },
	SurvivalInventory: { [string]: number },
	InjectorCharges: number,
	ScannerReadyAt: number,
	ShieldReadyAt: number,
	ShieldImmuneUntil: number,
}

local bmOpenRemote: RemoteEvent? = nil
local gearSyncRemote: RemoteEvent? = nil
local bmActionRemote: RemoteFunction? = nil
local useGearRemote: RemoteEvent? = nil
local scannerPulseRemote: RemoteEvent? = nil

local weaponServiceRef: any = nil
local zombieServiceRef: any = nil
local callbacks: BlackMarketCallbacks? = nil

local isUnlocked = false
local tempMerchantOpen = false
local playerGear: { [Player]: PlayerGearState } = {}
local holoParts: { { Part: BasePart, BaseCF: CFrame } } = {}
local hatchPrompt: ProximityPrompt? = nil
local hatchRingPart: BasePart? = nil
local deployFolder: Folder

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

local function ensureDeployFolder(): Folder
	local f = Workspace:FindFirstChild("BlackMarketDeployables")
	if f and f:IsA("Folder") then
		f:ClearAllChildren()
		return f
	end
	local nf = Instance.new("Folder")
	nf.Name = "BlackMarketDeployables"
	nf.Parent = Workspace
	return nf
end

local function getOrCreateGear(player: Player): PlayerGearState
	local g = playerGear[player]
	if g then
		return g
	end
	local ng: PlayerGearState = {
		OwnedEquipment = {},
		SurvivalInventory = {},
		InjectorCharges = 0,
		ScannerReadyAt = 0,
		ShieldReadyAt = 0,
		ShieldImmuneUntil = 0,
	}
	playerGear[player] = ng
	return ng
end

local function pushGearState(player: Player)
	if not gearSyncRemote or player.Parent ~= Players then
		return
	end
	local g = getOrCreateGear(player)
	local now = os.clock()
	local ownedEquip: { string } = {}
	for k, v in pairs(g.OwnedEquipment) do
		if v then table.insert(ownedEquip, k) end
	end
	local ownedMythicals: { string } = {}
	if weaponServiceRef then
		local ws = weaponServiceRef.GetState(player)
		for _, mw in ipairs(GameConfig.BlackMarket.MythicalWeapons) do
			if ws.OwnedWeapons[mw.Id] then
				table.insert(ownedMythicals, mw.Id)
			end
		end
	end
	gearSyncRemote:FireClient(player, {
		Unlocked = isUnlocked or tempMerchantOpen,
		OwnedMythicals = ownedMythicals,
		OwnedEquipment = ownedEquip,
		SurvivalInventory = g.SurvivalInventory,
		InjectorCharges = g.InjectorCharges,
		ScannerCooldown = math.max(0, math.ceil(g.ScannerReadyAt - now)),
		ShieldCooldown = math.max(0, math.ceil(g.ShieldReadyAt - now)),
	})
end

local function playPosSound(pos: Vector3, soundId: string, vol: number, speed: number)
	local a = Instance.new("Part")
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
	s.RollOffMaxDistance = 120
	s.Parent = a
	s:Play()
	task.delay(3.5, function() if a.Parent then a:Destroy() end end)
end

-- Attach shadowy violet foot trail for Phantom Boots owners
function BlackMarketService.ApplyCharacterPassives(player: Player, char: Model)
	local g = getOrCreateGear(player)
	if g.OwnedEquipment.PhantomBoots then
		local root = char:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and not root:FindFirstChild("PhantomBootsTrail") then
			local pe = Instance.new("ParticleEmitter")
			pe.Name = "PhantomBootsTrail"
			pe.Color = ColorSequence.new(Color3.fromRGB(196, 86, 255), Color3.fromRGB(72, 28, 128))
			pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0) })
			pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) })
			pe.Lifetime = NumberRange.new(0.3, 0.55)
			pe.Rate = 16
			pe.Speed = NumberRange.new(0.5, 2)
			pe.Parent = root
		end
	end
end

-- === DEPLOYABLE & SURVIVAL ITEM IMPLEMENTATIONS ===
local function deployAmmoSupplyCrate(player: Player, pos: Vector3)
	local crate = Instance.new("Part")
	crate.Name = "TeamAmmoSupplyCrate"
	crate.Size = Vector3.new(4.2, 2.2, 3.0)
	crate.CFrame = CFrame.new(pos.X, 1.1, pos.Z)
	crate.Color = Color3.fromRGB(64, 78, 52)
	crate.Material = Enum.Material.Metal
	crate.Anchored = true
	crate.Parent = deployFolder

	local trim = Instance.new("Part")
	trim.Size = Vector3.new(4.3, 0.25, 3.1)
	trim.CFrame = crate.CFrame * CFrame.new(0, 0.85, 0)
	trim.Color = Color3.fromRGB(246, 198, 62)
	trim.Material = Enum.Material.Neon
	trim.Anchored = true
	trim.CanCollide = false
	trim.Parent = crate

	local uses = 4
	local pp = Instance.new("ProximityPrompt")
	pp.ObjectText = "Team Ammo Crate (4 Uses)"
	pp.ActionText = "Refill 100% Ammo"
	pp.KeyboardKeyCode = Enum.KeyCode.E
	pp.HoldDuration = 0.2
	pp.MaxActivationDistance = 11
	pp.RequiresLineOfSight = false
	pp.Parent = crate
	pp.Triggered:Connect(function(user)
		if uses <= 0 then return end
		if weaponServiceRef then
			weaponServiceRef.RefillAllAmmo(user)
		end
		uses -= 1
		pp.ObjectText = string.format("Team Ammo Crate (%d Uses)", uses)
		playPosSound(crate.Position, "rbxassetid://4604186785", 0.75, 1.15)
		if uses <= 0 then
			crate:Destroy()
		end
	end)
	playPosSound(pos, "rbxassetid://4604186785", 0.8, 0.92)
	if callbacks then callbacks.NotifyFeed(player.Name .. " deployed a Team Ammo Supply Crate!", Color3.fromRGB(246, 198, 62)) end
end

local function deployTemporaryTurret(player: Player, pos: Vector3)
	local m = Instance.new("Model")
	m.Name = "MiniSentry_" .. player.Name
	m.Parent = deployFolder

	local stand = Instance.new("Part")
	stand.Size = Vector3.new(2.6, 2.2, 2.6)
	stand.CFrame = CFrame.new(pos.X, 1.1, pos.Z)
	stand.Color = Color3.fromRGB(36, 44, 54)
	stand.Material = Enum.Material.DiamondPlate
	stand.Anchored = true
	stand.Parent = m

	local head = Instance.new("Part")
	head.Size = Vector3.new(1.8, 1.2, 2.4)
	head.CFrame = CFrame.new(pos.X, 2.8, pos.Z)
	head.Color = Color3.fromRGB(78, 198, 255)
	head.Material = Enum.Material.Metal
	head.Anchored = true
	head.Parent = m

	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(78, 224, 255)
	glow.Brightness = 1.6
	glow.Range = 16
	glow.Parent = head

	playPosSound(pos, "rbxassetid://4604186785", 0.85, 1.25)
	if callbacks then callbacks.NotifyFeed(player.Name .. " deployed a 45s Tactical Mini-Sentry!", Color3.fromRGB(78, 224, 255)) end

	task.spawn(function()
		local endAt = os.clock() + 45
		while os.clock() < endAt and m.Parent do
			if zombieServiceRef then
				local bestZ: Model? = nil
				local bestP: BasePart? = nil
				local bestD = 78
				for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
					local zp = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
					if zp and zp:IsA("BasePart") then
						local d = (zp.Position - head.Position).Magnitude
						if d < bestD then bestD = d; bestZ = zm; bestP = zp end
					end
				end
				if bestZ and bestP then
					head.CFrame = CFrame.lookAt(head.Position, bestP.Position)
					zombieServiceRef.DamageZombie(bestZ, 32, player, false)
					local beam = Instance.new("Part")
					beam.Anchored = true; beam.CanCollide = false; beam.CanQuery = false
					beam.Material = Enum.Material.Neon
					beam.Color = Color3.fromRGB(78, 228, 255)
					beam.Size = Vector3.new(0.14, 0.14, bestD)
					beam.CFrame = CFrame.lookAt(head.Position, bestP.Position) * CFrame.new(0, 0, -bestD * 0.5)
					beam.Parent = getVfxParent()
					TweenService:Create(beam, TweenInfo.new(0.12), { Transparency = 1 }):Play()
					task.delay(0.14, function() if beam.Parent then beam:Destroy() end end)
				end
			end
			task.wait(0.24)
		end
		if m.Parent then m:Destroy() end
	end)
end

local function deployExplosiveTrap(player: Player, pos: Vector3)
	local mine = Instance.new("Part")
	mine.Name = "ProximityMine"
	mine.Shape = Enum.PartType.Cylinder
	mine.Size = Vector3.new(0.45, 2.6, 2.6)
	mine.CFrame = CFrame.new(pos.X, 0.35, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
	mine.Color = Color3.fromRGB(48, 36, 36)
	mine.Material = Enum.Material.Metal
	mine.Anchored = true
	mine.CanCollide = false
	mine.Parent = deployFolder

	local led = Instance.new("Part")
	led.Size = Vector3.new(0.6, 0.35, 0.6)
	led.CFrame = CFrame.new(pos.X, 0.65, pos.Z)
	led.Color = Color3.fromRGB(255, 58, 58)
	led.Material = Enum.Material.Neon
	led.Anchored = true
	led.CanCollide = false
	led.Parent = mine

	playPosSound(pos, "rbxassetid://132464034", 0.72, 1.45)
	if callbacks then callbacks.NotifyFeed(player.Name .. " planted an armed Proximity Claymore Mine!", Color3.fromRGB(255, 112, 68)) end

	task.spawn(function()
		local expireAt = os.clock() + 180
		while os.clock() < expireAt and mine.Parent do
			if zombieServiceRef then
				local triggered = false
				for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
					local zp = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
					if zp and zp:IsA("BasePart") and (zp.Position - mine.Position).Magnitude <= 7.5 then
						triggered = true
						break
					end
				end
				if triggered then
					local blastPos = mine.Position
					mine:Destroy()
					local sphere = Instance.new("Part")
					sphere.Shape = Enum.PartType.Ball
					sphere.Anchored = true; sphere.CanCollide = false; sphere.CanQuery = false
					sphere.Material = Enum.Material.Neon
					sphere.Color = Color3.fromRGB(255, 92, 36)
					sphere.Transparency = 0.15
					sphere.Size = Vector3.new(3, 3, 3)
					sphere.CFrame = CFrame.new(blastPos + Vector3.new(0, 1.5, 0))
					sphere.Parent = getVfxParent()
					playPosSound(blastPos, "rbxassetid://5656322299", 0.95, 0.88)
					TweenService:Create(sphere, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = Vector3.new(34, 34, 34),
						Transparency = 1,
					}):Play()
					task.delay(0.5, function() if sphere.Parent then sphere:Destroy() end end)
					for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
						local zp = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
						if zp and zp:IsA("BasePart") and (zp.Position - blastPos).Magnitude <= 18.5 then
							zombieServiceRef.DamageZombie(zm, 380, player, true)
						end
					end
					break
				end
			end
			task.wait(0.20)
		end
		if mine.Parent then mine:Destroy() end
	end)
end

local function callEmergencyAirSupport(player: Player)
	if callbacks then
		callbacks.NotifyFeed(player.Name .. " CALLED IN AN EMERGENCY AIRSTRIKE!", Color3.fromRGB(255, 68, 92))
	end
	playPosSound(Vector3.new(0, 20, 0), "rbxassetid://5656322299", 0.95, 0.50)

	task.spawn(function()
		for b = 1, 5 do
			local dropPos = Vector3.new(math.random(-55, 55), 2, math.random(-55, 55))
			if zombieServiceRef then
				local models = zombieServiceRef.GetActiveModels()
				if #models > 0 then
					local pick = models[math.random(1, #models)]
					local pr = pick.PrimaryPart or pick:FindFirstChild("HumanoidRootPart")
					if pr and pr:IsA("BasePart") then
						dropPos = pr.Position
					end
				end
			end
			-- Red flare laser strike telegraph -> explosion!
			local beam = Instance.new("Part")
			beam.Anchored = true; beam.CanCollide = false; beam.CanQuery = false
			beam.Material = Enum.Material.Neon
			beam.Color = Color3.fromRGB(255, 58, 72)
			beam.Size = Vector3.new(1.6, 120, 1.6)
			beam.CFrame = CFrame.new(dropPos.X, 60, dropPos.Z)
			beam.Parent = getVfxParent()
			TweenService:Create(beam, TweenInfo.new(0.45), { Transparency = 1 }):Play()
			task.delay(0.48, function() if beam.Parent then beam:Destroy() end end)

			local blast = Instance.new("Part")
			blast.Shape = Enum.PartType.Ball
			blast.Anchored = true; blast.CanCollide = false; blast.CanQuery = false
			blast.Material = Enum.Material.Neon
			blast.Color = Color3.fromRGB(255, 132, 38)
			blast.Transparency = 0.15
			blast.Size = Vector3.new(4, 4, 4)
			blast.CFrame = CFrame.new(dropPos + Vector3.new(0, 2, 0))
			blast.Parent = getVfxParent()
			playPosSound(dropPos, "rbxassetid://5656322299", 0.95, 0.78)
			TweenService:Create(blast, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(42, 42, 42),
				Transparency = 1,
			}):Play()
			task.delay(0.6, function() if blast.Parent then blast:Destroy() end end)

			if zombieServiceRef then
				for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
					local zp = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
					if zp and zp:IsA("BasePart") and (zp.Position - dropPos).Magnitude <= 22 then
						zombieServiceRef.DamageZombie(zm, 420, player, true)
					end
				end
			end
			task.wait(0.42)
		end
	end)
end

-- === ACTIVATE LEGENDARY EQUIPMENT OR SURVIVAL ITEM ===
function BlackMarketService.UseItemOrEquipment(player: Player, itemId: string): (boolean, string)
	local g = getOrCreateGear(player)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return false, "Must be alive!"
	end
	local now = os.clock()

	-- Active Legendary Equipment ([Q], [V], [F])
	if itemId == "EmergencyInjector" then
		if not g.OwnedEquipment.EmergencyInjector then return false, "Not owned." end
		if g.InjectorCharges <= 0 then return false, "No charges left this wave!" end
		g.InjectorCharges -= 1
		if callbacks then
			callbacks.HealPlayer(player, hum.MaxHealth)
			callbacks.NotifyFeed(player.Name .. " used Bio-Emergency Injector!", Color3.fromRGB(74, 242, 162))
		end
		task.spawn(function()
			for _ = 1, 4 do
				task.wait(1)
				if hum.Parent and hum.Health > 0 then
					hum.Health = math.min(hum.MaxHealth, hum.Health + 15)
				end
			end
		end)
		pushGearState(player)
		return true, "Full Heal + 4s Regen active!"

	elseif itemId == "TacticalScanner" then
		if not g.OwnedEquipment.TacticalScanner then return false, "Not owned." end
		if now < g.ScannerReadyAt then return false, string.format("Scanner recharging (%ds)...", math.ceil(g.ScannerReadyAt - now)) end
		g.ScannerReadyAt = now + 25
		if scannerPulseRemote then
			scannerPulseRemote:FireClient(player, { Duration = 10 })
		end
		playPosSound(root.Position, "rbxassetid://9116351806", 0.65, 1.85)
		pushGearState(player)
		return true, "Tactical Scanner pulse active (10s)!"

	elseif itemId == "GuardianShield" then
		if not g.OwnedEquipment.GuardianShield then return false, "Not owned." end
		if now < g.ShieldReadyAt then return false, string.format("Shield recharging (%ds)...", math.ceil(g.ShieldReadyAt - now)) end
		g.ShieldReadyAt = now + 40
		g.ShieldImmuneUntil = now + 5.0
		-- Translucent glowing energy sphere welded around player!
		local dome = Instance.new("Part")
		dome.Name = "GuardianShieldDome"
		dome.Shape = Enum.PartType.Ball
		dome.Size = Vector3.new(9.5, 9.5, 9.5)
		dome.Color = Color3.fromRGB(78, 232, 255)
		dome.Material = Enum.Material.ForceField
		dome.Transparency = 0.38
		dome.CanCollide = false
		dome.CanQuery = false
		dome.Massless = true
		dome.CFrame = root.CFrame
		dome.Parent = char
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = dome
		weld.Parent = dome
		playPosSound(root.Position, "rbxassetid://4604186785", 0.85, 0.72)
		task.delay(5.0, function()
			if dome.Parent then dome:Destroy() end
		end)
		pushGearState(player)
		return true, "Guardian Energy Shield active (5s Immunity)!"
	end

	-- Consumable Survival Items
	local qty = g.SurvivalInventory[itemId] or 0
	if qty <= 0 then
		return false, "None in inventory!"
	end
	g.SurvivalInventory[itemId] = qty - 1

	if itemId == "AdvancedMedkit" then
		if callbacks then
			callbacks.HealPlayer(player, hum.MaxHealth)
			callbacks.AddPlayerArmor(player, 0, 40)
		end
	elseif itemId == "AmmoSupplyCrate" then
		deployAmmoSupplyCrate(player, root.Position + root.CFrame.LookVector * 4)
	elseif itemId == "TemporaryTurret" then
		deployTemporaryTurret(player, root.Position + root.CFrame.LookVector * 4)
	elseif itemId == "ExplosiveTrap" then
		deployExplosiveTrap(player, root.Position + root.CFrame.LookVector * 3.5)
	elseif itemId == "EmergencyAirSupport" then
		callEmergencyAirSupport(player)
	elseif itemId == "PortableRepairKit" then
		if callbacks then
			callbacks.HealPowerCore(450)
			callbacks.NotifyFeed(player.Name .. " deployed Nanite Repair Kit (+450 Core HP)!", Color3.fromRGB(92, 238, 192))
		end
	end

	pushGearState(player)
	return true, "Deployed " .. itemId .. "!"
end

-- === PURCHASE HANDLER (MYTHICAL WEAPONS / LEGENDARY GEAR / SURVIVAL ITEMS) ===
local function findCatalogEntry(category: string, id: string): any
	local list = GameConfig.BlackMarket[category]
	if not list then return nil end
	for _, entry in ipairs(list) do
		if entry.Id == id then return entry end
	end
	return nil
end

function BlackMarketService.TryPurchase(player: Player, category: string, itemId: string, discountMult: number?): (boolean, string)
	if not isUnlocked and not tempMerchantOpen then
		return false, "Black Market unlocks after defeating the Wave 10 Boss!"
	end
	local entry = findCatalogEntry(category, itemId)
	if not entry then
		return false, "Item not found in Black Market."
	end
	local g = getOrCreateGear(player)
	local finalCost = math.max(1, math.floor(entry.Cost * (discountMult or 1.0) + 0.5))

	if category == "MythicalWeapons" then
		if weaponServiceRef and weaponServiceRef.GetState(player).OwnedWeapons[itemId] then
			weaponServiceRef.EquipWeapon(player, itemId)
			pushGearState(player)
			return true, "Equipped " .. entry.Name .. "!"
		end
		if not callbacks or not callbacks.SpendPlayerBlackCoins(player, finalCost) then
			return false, string.format("Need %d Black Coins!", finalCost)
		end
		if weaponServiceRef then
			weaponServiceRef.GrantWeapon(player, itemId)
		end
		callbacks.NotifyFeed(string.format("%s acquired MYTHICAL WEAPON: %s!", player.Name, entry.Name), entry.Accent)
		if callbacks.OnMythicalPurchased then
			callbacks.OnMythicalPurchased(player, itemId)
		end
		pushGearState(player)
		return true, "Unlocked & equipped " .. entry.Name .. "!"

	elseif category == "LegendaryEquipment" then
		if g.OwnedEquipment[itemId] then
			return false, "Already owned!"
		end
		if not callbacks or not callbacks.SpendPlayerBlackCoins(player, finalCost) then
			return false, string.format("Need %d Black Coins!", finalCost)
		end
		g.OwnedEquipment[itemId] = true
		if itemId == "JuggernautArmor" then
			callbacks.AddPlayerArmor(player, 80, 80)
		elseif itemId == "EmergencyInjector" then
			g.InjectorCharges = 1
		elseif itemId == "PhantomBoots" and player.Character then
			BlackMarketService.ApplyCharacterPassives(player, player.Character)
		end
		callbacks.OnGearUpdated(player)
		callbacks.NotifyFeed(string.format("%s equipped LEGENDARY GEAR: %s!", player.Name, entry.Name), entry.Accent)
		pushGearState(player)
		return true, "Equipped " .. entry.Name .. "!"

	elseif category == "SurvivalItems" then
		if not callbacks or not callbacks.SpendPlayerBlackCoins(player, finalCost) then
			return false, string.format("Need %d Black Coins!", finalCost)
		end
		g.SurvivalInventory[itemId] = (g.SurvivalInventory[itemId] or 0) + 1
		pushGearState(player)
		return true, "Added " .. entry.Name .. " to Survival Bar!"
	end

	return false, "Unknown Black Market category."
end

-- === BUNKER WORLD PROMPTS & HOLOGRAM ANIMATION ===
local function bindBunkerInteractions()
	table.clear(holoParts)
	local bunker = Workspace:FindFirstChild("BlackMarketBunker")
	if not bunker then return end

	for _, d in ipairs(bunker:GetDescendants()) do
		if d:IsA("BasePart") and (d:GetAttribute("BlackMarketHolo") == true or string.sub(d.Name, 1, 9) == "HoloItem_") then
			table.insert(holoParts, { Part = d, BaseCF = d.CFrame })
		end
	end

	-- 1. Courtyard Entry Hatch at (0, 0.38, 29) -> teleports player into Underground Bunker!
	local hatch = bunker:FindFirstChild("CourtyardBlackMarketHatch")
	local hRing = bunker:FindFirstChild("CourtyardHatchRing")
	if hRing and hRing:IsA("BasePart") then hatchRingPart = hRing end
	if hatch and hatch:IsA("BasePart") then
		for _, old in ipairs(hatch:GetChildren()) do
			if old:IsA("ProximityPrompt") then old:Destroy() end
		end
		local pp = Instance.new("ProximityPrompt")
		pp.Name = "EnterBlackMarketPrompt"
		pp.ObjectText = "Underground Black Market"
		pp.ActionText = "Locked (Clear Wave 10)"
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.HoldDuration = 0.25
		pp.MaxActivationDistance = 12
		pp.RequiresLineOfSight = false
		pp.Parent = hatch
		hatchPrompt = pp
		pp.Triggered:Connect(function(player)
			if not isUnlocked and not tempMerchantOpen then
				if callbacks then
					callbacks.NotifyFeed("Underground Black Market unlocks after defeating the Wave 10 Boss!", Color3.fromRGB(196, 86, 255))
				end
				return
			end
			local char = player.Character
			if char then
				char:PivotTo(CFrame.new(0, -54.5, 11))
				playPosSound(Vector3.new(0, -54, 11), "rbxassetid://132464034", 0.78, 0.72)
			end
		end)
	end

	-- 2. Bunker Exit Lift Pad -> returns player smoothly to courtyard!
	local exitPad = bunker:FindFirstChild("BunkerExitPad")
	if exitPad and exitPad:IsA("BasePart") then
		for _, old in ipairs(exitPad:GetChildren()) do
			if old:IsA("ProximityPrompt") then old:Destroy() end
		end
		local ep = Instance.new("ProximityPrompt")
		ep.Name = "ExitBlackMarketPrompt"
		ep.ObjectText = "Surface Lift"
		ep.ActionText = "Ascend to Base Compound"
		ep.KeyboardKeyCode = Enum.KeyCode.E
		ep.HoldDuration = 0.2
		ep.MaxActivationDistance = 12
		ep.RequiresLineOfSight = false
		ep.Parent = exitPad
		ep.Triggered:Connect(function(player)
			if player.Character then
				player.Character:PivotTo(CFrame.new(0, 4.5, 22))
				playPosSound(Vector3.new(0, 4.5, 22), "rbxassetid://132464034", 0.78, 0.92)
			end
		end)
	end

	-- 3. Merchant Counter Terminal -> opens BlackMarketUI!
	local counter = bunker:FindFirstChild("MerchantCounter")
	if counter and counter:IsA("BasePart") then
		for _, old in ipairs(counter:GetChildren()) do
			if old:IsA("ProximityPrompt") then old:Destroy() end
		end
		local mp = Instance.new("ProximityPrompt")
		mp.Name = "OpenBlackMarketPrompt"
		mp.ObjectText = "Black Market Merchant"
		mp.ActionText = "Browse Underground Armory"
		mp.KeyboardKeyCode = Enum.KeyCode.E
		mp.HoldDuration = 0
		mp.MaxActivationDistance = 14
		mp.RequiresLineOfSight = false
		mp.Parent = counter
		mp.Triggered:Connect(function(player)
			if bmOpenRemote then
				bmOpenRemote:FireClient(player, { Open = true })
			end
		end)
	end
end

function BlackMarketService.UnlockBlackMarket()
	if isUnlocked then return end
	isUnlocked = true
	Workspace:SetAttribute("BlackMarketUnlocked", true)
	if hatchPrompt then
		hatchPrompt.ActionText = "Enter Underground Black Market"
	end
	if hatchRingPart then
		hatchRingPart.Color = Color3.fromRGB(255, 48, 86)
	end
	for _, p in ipairs(Players:GetPlayers()) do
		pushGearState(p)
	end
	if callbacks then
		callbacks.NotifyFeed("BLACK MARKET UNLOCKED! Descend the Courtyard Hatch (South of Core) to spend Black Coins!", Color3.fromRGB(255, 68, 128))
	end
end

function BlackMarketService.SetTempMerchantOpen(open: boolean)
	tempMerchantOpen = open
	for _, p in ipairs(Players:GetPlayers()) do
		pushGearState(p)
	end
end

function BlackMarketService.OnWaveCleared()
	for _, p in ipairs(Players:GetPlayers()) do
		local g = playerGear[p]
		if g and g.OwnedEquipment.EmergencyInjector then
			g.InjectorCharges = 1
			pushGearState(p)
		end
	end
end

function BlackMarketService.IsPlayerShieldImmune(player: Player): boolean
	local g = playerGear[player]
	return g ~= nil and os.clock() < g.ShieldImmuneUntil
end

function BlackMarketService.GetPassiveBonuses(player: Player): (number, number)
	local g = playerGear[player]
	if not g then return 1.0, 0.0 end
	local speedMult = g.OwnedEquipment.PhantomBoots and 1.25 or 1.0
	local drBonus = g.OwnedEquipment.JuggernautArmor and 0.20 or 0.0
	return speedMult, drBonus
end

function BlackMarketService.GetStartingArmorBonus(player: Player): number
	local g = playerGear[player]
	if g and g.OwnedEquipment.JuggernautArmor then
		return 80
	end
	return 0
end

function BlackMarketService.IsUnlocked(): boolean
	return isUnlocked or tempMerchantOpen
end

function BlackMarketService.PushToPlayer(player: Player)
	pushGearState(player)
end

function BlackMarketService.GrantSurvivalItem(player: Player, itemId: string)
	local g = getOrCreateGear(player)
	g.SurvivalInventory[itemId] = (g.SurvivalInventory[itemId] or 0) + 1
	pushGearState(player)
end

function BlackMarketService.GrantPersistentMythicals(player: Player, weaponIds: { string })
	if not weaponServiceRef then return end
	local ws = weaponServiceRef.GetState(player)
	for _, wid in ipairs(weaponIds) do
		if GameConfig.Weapons[wid] then
			ws.OwnedWeapons[wid] = true
		end
	end
	pushGearState(player)
end

function BlackMarketService.GetOwnedMythicals(player: Player): { string }
	local out: { string } = {}
	if not weaponServiceRef then return out end
	local ws = weaponServiceRef.GetState(player)
	for _, mw in ipairs(GameConfig.BlackMarket.MythicalWeapons) do
		if ws.OwnedWeapons[mw.Id] then
			table.insert(out, mw.Id)
		end
	end
	return out
end

function BlackMarketService.ResetMatch()
	isUnlocked = false
	tempMerchantOpen = false
	Workspace:SetAttribute("BlackMarketUnlocked", false)
	if hatchPrompt then
		hatchPrompt.ActionText = "Locked (Clear Wave 10)"
	end
	if hatchRingPart then
		hatchRingPart.Color = Color3.fromRGB(186, 72, 255)
	end
	if deployFolder then deployFolder:ClearAllChildren() end
	for _, p in ipairs(Players:GetPlayers()) do
		local g = getOrCreateGear(p)
		g.InjectorCharges = g.OwnedEquipment.EmergencyInjector and 1 or 0
		g.ScannerReadyAt = 0
		g.ShieldReadyAt = 0
		g.ShieldImmuneUntil = 0
		pushGearState(p)
	end
end

function BlackMarketService.RemovePlayer(player: Player)
	playerGear[player] = nil
end

function BlackMarketService.Init(remotesFolder: Folder, weaponService: any, zombieService: any, cbs: BlackMarketCallbacks)
	weaponServiceRef = weaponService
	zombieServiceRef = zombieService
	callbacks = cbs
	deployFolder = ensureDeployFolder()

	bmOpenRemote = remotesFolder:WaitForChild("BlackMarketOpen") :: RemoteEvent
	gearSyncRemote = remotesFolder:WaitForChild("PlayerGearUpdate") :: RemoteEvent
	bmActionRemote = remotesFolder:WaitForChild("BlackMarketAction") :: RemoteFunction
	useGearRemote = remotesFolder:WaitForChild("UseEquipmentItem") :: RemoteEvent
	scannerPulseRemote = remotesFolder:WaitForChild("TacticalScannerPulse") :: RemoteEvent

	Workspace:SetAttribute("BlackMarketUnlocked", false)
	bindBunkerInteractions()

	bmActionRemote.OnServerInvoke = function(player: Player, category: any, itemId: any)
		if typeof(category) ~= "string" or typeof(itemId) ~= "string" then
			return { Success = false, Message = "Invalid request." }
		end
		if category == "EquipWeapon" then
			if weaponServiceRef and weaponServiceRef.GetState(player).OwnedWeapons[itemId] then
				weaponServiceRef.EquipWeapon(player, itemId)
				pushGearState(player)
				return { Success = true, Message = "Equipped " .. itemId .. "!" }
			end
			return { Success = false, Message = "Weapon not owned." }
		end
		local ok, msg = BlackMarketService.TryPurchase(player, category, itemId, 1.0)
		return { Success = ok, Message = msg }
	end

	useGearRemote.OnServerEvent:Connect(function(player, itemId)
		if typeof(itemId) == "string" then
			BlackMarketService.UseItemOrEquipment(player, itemId)
		end
	end)

	-- Smoothly spin holographic Mythical weapon displays inside the underground bunker!
	RunService.Heartbeat:Connect(function()
		local t = os.clock()
		for idx, h in ipairs(holoParts) do
			if h.Part.Parent then
				h.Part.CFrame = h.BaseCF * CFrame.new(0, math.sin(t * 2.2 + idx) * 0.35, 0) * CFrame.Angles(0, t * 1.1 + idx, 0)
			end
		end
	end)
end

return BlackMarketService

