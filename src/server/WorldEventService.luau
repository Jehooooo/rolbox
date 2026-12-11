--!strict
-- WorldEventService.luau
-- 9 Playable Dynamic Random World Events starting Wave 4+:
--   1. SupplyAirdrop      - Parachuting flare crate w/ red beacon granting Coins, Black Coins, Ammo & Armor
--   2. BloodMoon          - Crimson sky shift for 1 wave granting 2x Coin Rewards & +1 BC per kill
--   3. PowerFailure       - Sparking Backup Generator repairable ([E] 2.5s) for +12 BC & +$250 squad reward
--   4. MilitaryConvoy     - Armored truck + 3 searchable military crates & 4 soldier zombie guards outside gate
--   5. MutantOutbreak     - High-bounty glowing Apex Charger Mini-Boss dropping +25 Black Coins & +$400
--   6. EmergencyResupply  - Timed 45s cyan drop pod inside courtyard offering instant Full Heal + Full Ammo
--   7. MysteriousMerchant - Hooded traveling courier inside courtyard opening temporary Black Market access!
--   8. OrbitalBarrage     - Allied 14s orbital plasma bombardment locking onto live zombie packs from the sky!
--   9. OverclockedGrid    - 25s azure power surge supercharging Turrets (+65% ROF/+35% DMG) & Guns (+25% ROF)!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local WorldEventService = {}

export type WorldEventCallbacks = {
	AddTeamCurrency: (coins: number, blackCoins: number) -> (),
	AddPlayerCurrency: (player: Player, coins: number, blackCoins: number) -> (),
	HealPlayer: (player: Player, amount: number) -> (),
	AddPlayerArmor: (player: Player, maxBonus: number, refill: number) -> (),
	RefillPlayerAmmo: (player: Player) -> (),
	OpenBlackMarketUI: (player: Player) -> (),
	SetTempMerchantOpen: (open: boolean) -> (),
	NotifyFeed: (text: string, color: Color3?) -> (),
	OnEventTriggered: ((eventId: string) -> ())?,
	HealPowerCore: ((amount: number) -> ())?,
}

local eventRemote: RemoteEvent? = nil
local zombieServiceRef: any = nil
local callbacks: WorldEventCallbacks? = nil
local eventFolder: Folder

local activeEventId: string? = nil
local lastEventId: string? = nil
local bloodMoonActive = false
local powerFailureActive = false
local overclockedGridActive = false
local eventToken = 0

local ALL_EVENTS = {
	"SupplyAirdrop",
	"BloodMoon",
	"PowerFailure",
	"MilitaryConvoy",
	"MutantOutbreak",
	"EmergencyResupply",
	"MysteriousMerchant",
	"OrbitalBarrage",
	"OverclockedGrid",
}

local function ensureEventFolder(): Folder
	local f = Workspace:FindFirstChild("WorldEvents")
	if f and f:IsA("Folder") then
		f:ClearAllChildren()
		return f
	end
	local nf = Instance.new("Folder")
	nf.Name = "WorldEvents"
	nf.Parent = Workspace
	return nf
end

local function broadcastEvent(active: boolean, id: string?, title: string?, subtitle: string?, accent: Color3?)
	if eventRemote then
		eventRemote:FireAllClients({
			Active = active,
			Id = id or "",
			Title = title or "",
			Subtitle = subtitle or "",
			Accent = accent or Color3.fromRGB(255, 186, 56),
		})
	end
end

local function makeEventPart(name: string, sz: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, parent: Instance, collide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = sz
	p.CFrame = cf
	p.Color = col
	p.Material = mat
	p.Anchored = true
	p.CanCollide = (collide ~= false)
	p.Parent = parent
	return p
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

local function playEventSound(pos: Vector3, id: string, vol: number, spd: number)
	local a = Instance.new("Part")
	a.Anchored = true; a.CanCollide = false; a.CanQuery = false; a.Transparency = 1
	a.Size = Vector3.new(0.2, 0.2, 0.2); a.CFrame = CFrame.new(pos); a.Parent = getVfxParent()
	local s = Instance.new("Sound")
	s.SoundId = id; s.Volume = vol; s.PlaybackSpeed = spd; s.RollOffMaxDistance = 220; s.Parent = a
	s:Play()
	task.delay(4, function() if a.Parent then a:Destroy() end end)
end

function WorldEventService.ClearEventObjects()
	eventToken += 1
	activeEventId = nil
	bloodMoonActive = false
	powerFailureActive = false
	overclockedGridActive = false
	Workspace:SetAttribute("BloodMoonActive", false)
	Workspace:SetAttribute("PowerFailureActive", false)
	Workspace:SetAttribute("OverclockedGridActive", false)
	if callbacks then
		callbacks.SetTempMerchantOpen(false)
	end
	if eventFolder then
		eventFolder:ClearAllChildren()
	end
	broadcastEvent(false)
end

function WorldEventService.TriggerEvent(eventId: string, wave: number): boolean
	WorldEventService.ClearEventObjects()
	eventToken += 1
	local myToken = eventToken
	activeEventId = eventId
	lastEventId = eventId
	if callbacks and callbacks.OnEventTriggered then
		callbacks.OnEventTriggered(eventId)
	end

	-- 1. SUPPLY AIRDROP
	if eventId == "SupplyAirdrop" then
		local dropPos = Vector3.new(math.random(-28, 28), 2.2, math.random(-28, 28))
		if dropPos.Magnitude < 16 then dropPos = Vector3.new(26, 2.2, -24) end
		local pod = makeEventPart("EventAirdropPod", Vector3.new(5.2, 4.2, 5.2), CFrame.new(dropPos.X, 95, dropPos.Z), Color3.fromRGB(64, 78, 56), Enum.Material.DiamondPlate, eventFolder)
		local beacon = makeEventPart("AirdropBeacon", Vector3.new(1.2, 90, 1.2), CFrame.new(dropPos.X, 45, dropPos.Z), Color3.fromRGB(255, 68, 86), Enum.Material.Neon, eventFolder, false)
		beacon.Transparency = 0.45
		playEventSound(dropPos, "rbxassetid://5656322299", 0.9, 0.55)
		TweenService:Create(pod, TweenInfo.new(2.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = CFrame.new(dropPos) }):Play()

		local claimedBy: { [Player]: boolean } = {}
		local pp = Instance.new("ProximityPrompt")
		pp.ObjectText = "Rare Supply Airdrop"
		pp.ActionText = "Claim Supply Drop (+$350, +18 BC)"
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.HoldDuration = 0.35
		pp.MaxActivationDistance = 13
		pp.RequiresLineOfSight = false
		pp.Parent = pod
		pp.Triggered:Connect(function(p)
			if claimedBy[p] then return end
			claimedBy[p] = true
			if callbacks then
				callbacks.AddPlayerCurrency(p, 350, 18)
				callbacks.AddPlayerArmor(p, 0, 25)
				callbacks.RefillPlayerAmmo(p)
				callbacks.NotifyFeed(p.Name .. " claimed the Rare Supply Airdrop (+$350, +18 BC)!", Color3.fromRGB(255, 198, 56))
			end
			playEventSound(dropPos, "rbxassetid://9116351806", 0.8, 1.35)
		end)
		broadcastEvent(true, eventId, "EVENT: SUPPLY AIRDROP", "Claim the red-beacon Drop Pod inside the compound!", Color3.fromRGB(255, 198, 56))
		task.delay(65, function()
			if eventToken == myToken then WorldEventService.ClearEventObjects() end
		end)
		return true

	-- 2. BLOOD MOON
	elseif eventId == "BloodMoon" then
		bloodMoonActive = true
		Workspace:SetAttribute("BloodMoonActive", true)
		playEventSound(Vector3.new(0, 12, 0), "rbxassetid://5656322299", 0.95, 0.38)
		broadcastEvent(true, eventId, "EVENT: BLOOD MOON", "Crimson skies! 2x Coins & +1 Bonus Black Coin per kill!", Color3.fromRGB(255, 58, 72))
		if callbacks then
			callbacks.NotifyFeed("BLOOD MOON RISES! Earn 2x Coins & Bonus Black Coins this wave!", Color3.fromRGB(255, 58, 72))
		end
		return true

	-- 3. POWER FAILURE (Repairable Backup Generator!)
	elseif eventId == "PowerFailure" then
		powerFailureActive = true
		Workspace:SetAttribute("PowerFailureActive", true)
		local genPos = Vector3.new(18, 2.2, -16)
		local gen = makeEventPart("BackupGenerator", Vector3.new(5.5, 4.4, 3.8), CFrame.new(genPos), Color3.fromRGB(168, 126, 36), Enum.Material.DiamondPlate, eventFolder)
		local sparks = Instance.new("ParticleEmitter")
		sparks.Color = ColorSequence.new(Color3.fromRGB(255, 224, 92), Color3.fromRGB(82, 224, 255))
		sparks.Size = NumberSequence.new(0.35)
		sparks.Lifetime = NumberRange.new(0.25, 0.5)
		sparks.Rate = 24
		sparks.Speed = NumberRange.new(4, 12)
		sparks.Parent = gen
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 92, 58)
		pl.Brightness = 2.0
		pl.Range = 22
		pl.Parent = gen

		local repaired = false
		local pp = Instance.new("ProximityPrompt")
		pp.ObjectText = "Backup Compound Generator (OFFLINE)"
		pp.ActionText = "Repair Generator (2.5s) -> +$250 & +12 BC"
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.HoldDuration = 2.5
		pp.MaxActivationDistance = 12
		pp.RequiresLineOfSight = false
		pp.Parent = gen
		pp.Triggered:Connect(function(p)
			if repaired then return end
			repaired = true
			pp.Enabled = false
			sparks.Enabled = false
			pl.Color = Color3.fromRGB(72, 245, 168)
			powerFailureActive = false
			Workspace:SetAttribute("PowerFailureActive", false)
			playEventSound(genPos, "rbxassetid://4604186785", 0.9, 1.15)
			if callbacks then
				callbacks.AddTeamCurrency(250, 12)
				callbacks.NotifyFeed(p.Name .. " RESTORED COMPOUND POWER! Team earned +$250 & +12 BC!", Color3.fromRGB(72, 245, 168))
			end
			broadcastEvent(false)
			task.delay(3, function() if gen.Parent then gen:Destroy() end end)
		end)
		broadcastEvent(true, eventId, "EVENT: POWER FAILURE", "Repair the sparking Backup Generator (NE of Core) for +12 BC!", Color3.fromRGB(255, 118, 52))
		return true

	-- 4. MILITARY CONVOY
	elseif eventId == "MilitaryConvoy" then
		local basePos = Vector3.new(0, 0, -56)
		local truck = makeEventPart("ConvoyArmoredTruck", Vector3.new(10, 6.2, 18), CFrame.new(basePos + Vector3.new(0, 3.1, 0)), Color3.fromRGB(62, 74, 54), Enum.Material.DiamondPlate, eventFolder)
		makeEventPart("ConvoyBeacon", Vector3.new(1.4, 1.4, 1.4), CFrame.new(basePos + Vector3.new(0, 6.8, 0)), Color3.fromRGB(255, 198, 56), Enum.Material.Neon, eventFolder, false)
		for i, dx in ipairs({ -7.5, 7.5, 0 }) do
			local dz = (i == 3) and 11 or 0
			local crate = makeEventPart("ConvoyCrate_" .. tostring(i), Vector3.new(3.4, 2.2, 2.8), CFrame.new(basePos + Vector3.new(dx, 1.1, dz)), Color3.fromRGB(78, 92, 62), Enum.Material.Metal, eventFolder)
			local looted = false
			local pp = Instance.new("ProximityPrompt")
			pp.ObjectText = "Military Convoy Crate #" .. tostring(i)
			pp.ActionText = "Loot Convoy (+$180 & +8 BC)"
			pp.KeyboardKeyCode = Enum.KeyCode.E
			pp.HoldDuration = 0.35
			pp.MaxActivationDistance = 12
			pp.RequiresLineOfSight = false
			pp.Parent = crate
			pp.Triggered:Connect(function(p)
				if looted then return end
				looted = true
				pp.Enabled = false
				crate.Color = Color3.fromRGB(42, 46, 40)
				if callbacks then
					callbacks.AddPlayerCurrency(p, 180, 8)
					callbacks.RefillPlayerAmmo(p)
					callbacks.NotifyFeed(p.Name .. " raided Military Convoy Crate #" .. tostring(i) .. " (+$180, +8 BC)!", Color3.fromRGB(118, 224, 134))
				end
				playEventSound(crate.Position, "rbxassetid://4604186785", 0.78, 1.2)
			end)
		end
		-- Spawn 3 armored soldier zombie guards around the convoy (excluded from wave quota so HUD counter stays exact!)
		if zombieServiceRef then
			for _ = 1, 3 do
				zombieServiceRef.SpawnZombie("Strong", math.max(3, wave), true)
			end
		end
		broadcastEvent(true, eventId, "EVENT: MILITARY CONVOY", "Armored Convoy breached North Courtyard — raid 3 military crates!", Color3.fromRGB(118, 224, 134))
		task.delay(75, function()
			if eventToken == myToken and truck.Parent then WorldEventService.ClearEventObjects() end
		end)
		return true

	-- 5. MUTANT OUTBREAK (High-Bounty Mini-Boss, excluded from wave quota!)
	elseif eventId == "MutantOutbreak" then
		if zombieServiceRef then
			local m = zombieServiceRef.SpawnZombie("Mutant", math.max(13, wave + 2), true)
			if m then
				m.Name = "APEX MUTANT ALPHA"
				local hum = m:FindFirstChildOfClass("Humanoid")
				if hum then
					hum.MaxHealth = math.floor(hum.MaxHealth * 1.8)
					hum.Health = hum.MaxHealth
					hum.Died:Connect(function()
						if callbacks then
							callbacks.AddTeamCurrency(400, 25)
							callbacks.NotifyFeed("APEX MUTANT ALPHA ELIMINATED! Squad bounty: +$400 & +25 Black Coins!", Color3.fromRGB(255, 198, 56))
						end
						if eventToken == myToken then broadcastEvent(false) end
					end)
				end
			end
		end
		broadcastEvent(true, eventId, "EVENT: MUTANT OUTBREAK", "Eliminate the Apex Mutant Alpha for +$400 & +25 Black Coins!", Color3.fromRGB(255, 168, 52))
		return true

	-- 6. EMERGENCY RESUPPLY POD
	elseif eventId == "EmergencyResupply" then
		local pos = Vector3.new(-18, 2.2, 16)
		local pod = makeEventPart("EmergencyResupplyPod", Vector3.new(4.8, 4.4, 4.8), CFrame.new(pos), Color3.fromRGB(42, 74, 92), Enum.Material.DiamondPlate, eventFolder)
		makeEventPart("ResupplyBeacon", Vector3.new(1.0, 75, 1.0), CFrame.new(pos.X, 38, pos.Z), Color3.fromRGB(78, 232, 255), Enum.Material.Neon, eventFolder, false).Transparency = 0.5
		local pp = Instance.new("ProximityPrompt")
		pp.ObjectText = "Emergency Resupply Pod (45s)"
		pp.ActionText = "Full Health + Full Ammo"
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.HoldDuration = 0.2
		pp.MaxActivationDistance = 13
		pp.RequiresLineOfSight = false
		pp.Parent = pod
		pp.Triggered:Connect(function(p)
			if callbacks then
				callbacks.HealPlayer(p, 9999)
				callbacks.RefillPlayerAmmo(p)
				callbacks.NotifyFeed(p.Name .. " resupplied at the Emergency Pod!", Color3.fromRGB(78, 232, 255))
			end
			playEventSound(pos, "rbxassetid://4604186785", 0.78, 1.32)
		end)
		broadcastEvent(true, eventId, "EVENT: EMERGENCY RESUPPLY", "Cyan Resupply Pod active (45s) — Full Heal & Ammo!", Color3.fromRGB(78, 232, 255))
		task.delay(45, function()
			if eventToken == myToken then WorldEventService.ClearEventObjects() end
		end)
		return true

	-- 7. MYSTERIOUS MERCHANT (Traveling Black Market Courier!)
	elseif eventId == "MysteriousMerchant" then
		local pos = Vector3.new(18, 0, 16)
		local body = makeEventPart("CourierBody", Vector3.new(2.8, 5.2, 2.0), CFrame.new(pos + Vector3.new(0, 2.6, 0)), Color3.fromRGB(28, 18, 38), Enum.Material.Fabric, eventFolder)
		makeEventPart("CourierHood", Vector3.new(1.9, 1.9, 1.9), CFrame.new(pos + Vector3.new(0, 5.8, 0)), Color3.fromRGB(36, 22, 48), Enum.Material.Fabric, eventFolder)
		local lantern = makeEventPart("CourierLantern", Vector3.new(0.9, 1.2, 0.9), CFrame.new(pos + Vector3.new(2.2, 3.8, 0)), Color3.fromRGB(204, 86, 255), Enum.Material.Neon, eventFolder, false)
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(204, 86, 255); pl.Brightness = 2.4; pl.Range = 24; pl.Parent = lantern

		if callbacks then callbacks.SetTempMerchantOpen(true) end
		local pp = Instance.new("ProximityPrompt")
		pp.ObjectText = "Mysterious Courier (60s)"
		pp.ActionText = "Trade at Black Market Terminal"
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.HoldDuration = 0
		pp.MaxActivationDistance = 14
		pp.RequiresLineOfSight = false
		pp.Parent = body
		pp.Triggered:Connect(function(p)
			if callbacks then callbacks.OpenBlackMarketUI(p) end
		end)
		broadcastEvent(true, eventId, "EVENT: MYSTERIOUS MERCHANT", "Hooded Courier arrived SE of Core — early Black Market access (60s)!", Color3.fromRGB(204, 86, 255))
		task.delay(60, function()
			if eventToken == myToken then WorldEventService.ClearEventObjects() end
		end)
		return true

	-- 8. ALLIED ORBITAL BARRAGE (14s Orbital Plasma Sky Strikes!)
	elseif eventId == "OrbitalBarrage" then
		broadcastEvent(true, eventId, "EVENT: ORBITAL BARRAGE", "Allied orbital cannons bombarding live infected packs for 14s!", Color3.fromRGB(78, 224, 255))
		if callbacks then
			callbacks.NotifyFeed("ALLIED ORBITAL BARRAGE INBOUND! Sky plasma beams obliterating infected!", Color3.fromRGB(78, 224, 255))
		end
		local strikeDmg = math.floor(240 + (wave * 24))
		task.spawn(function()
			for _ = 1, 8 do
				if eventToken ~= myToken then return end
				local targetPos: Vector3? = nil
				if zombieServiceRef and typeof(zombieServiceRef.GetActiveModels) == "function" then
					local models = zombieServiceRef.GetActiveModels()
					if #models > 0 then
						local pick = models[math.random(1, #models)]
						local root = pick and (pick.PrimaryPart or pick:FindFirstChild("HumanoidRootPart"))
						if root and root:IsA("BasePart") then
							targetPos = Vector3.new(root.Position.X, 1.0, root.Position.Z)
						end
					end
				end
				if not targetPos then
					targetPos = Vector3.new(math.random(-36, 36), 1.0, math.random(-36, 36))
				end
				if targetPos then
					local vfxP = getVfxParent()
					local beam = makeEventPart("OrbitalStrikeBeam", Vector3.new(3.2, 140, 3.2), CFrame.new(targetPos + Vector3.new(0, 70, 0)), Color3.fromRGB(92, 232, 255), Enum.Material.Neon, vfxP, false)
					beam.Transparency = 0.12
					local coreBeam = makeEventPart("OrbitalCoreBeam", Vector3.new(1.3, 140, 1.3), CFrame.new(targetPos + Vector3.new(0, 70, 0)), Color3.fromRGB(255, 246, 178), Enum.Material.Neon, vfxP, false)
					local ring = makeEventPart("OrbitalBlastRing", Vector3.new(0.4, 4, 4), CFrame.new(targetPos + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(78, 224, 255), Enum.Material.Neon, vfxP, false)
					ring.Shape = Enum.PartType.Cylinder
					playEventSound(targetPos, "rbxassetid://5656322299", 0.92, 1.15)
					TweenService:Create(beam, TweenInfo.new(0.45), { Size = Vector3.new(0.2, 140, 0.2), Transparency = 1 }):Play()
					TweenService:Create(coreBeam, TweenInfo.new(0.35), { Size = Vector3.new(0.1, 140, 0.1), Transparency = 1 }):Play()
					TweenService:Create(ring, TweenInfo.new(0.48, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.25, 34, 34), Transparency = 1 }):Play()
					task.delay(0.55, function()
						if beam.Parent then beam:Destroy() end
						if coreBeam.Parent then coreBeam:Destroy() end
						if ring.Parent then ring:Destroy() end
					end)
					if zombieServiceRef and typeof(zombieServiceRef.GetActiveModels) == "function" then
						for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
							local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
							if zr and zr:IsA("BasePart") and (zr.Position - targetPos).Magnitude <= 17.5 then
								zombieServiceRef.DamageZombie(zm, strikeDmg, nil, false)
							end
						end
					end
				end
				task.wait(1.65)
			end
			if eventToken == myToken then
				WorldEventService.ClearEventObjects()
			end
		end)
		return true

	-- 9. FORTRESS GRID OVERCLOCK (25s Azure Power Surge!)
	elseif eventId == "OverclockedGrid" then
		overclockedGridActive = true
		Workspace:SetAttribute("OverclockedGridActive", true)
		playEventSound(Vector3.new(0, 10, 0), "rbxassetid://4604186785", 0.95, 1.35)
		local surgeBeam = makeEventPart("OverclockCoreSpire", Vector3.new(2.2, 72, 2.2), CFrame.new(0, 38, 0), Color3.fromRGB(72, 232, 255), Enum.Material.Neon, eventFolder, false)
		surgeBeam.Transparency = 0.42
		if callbacks then
			if callbacks.HealPowerCore then
				callbacks.HealPowerCore(150)
			end
			callbacks.NotifyFeed("FORTRESS GRID OVERCLOCKED (25s)! Turrets +65% ROF/+35% DMG, Weapons +25% ROF & +150 Core HP!", Color3.fromRGB(72, 232, 255))
		end
		broadcastEvent(true, eventId, "EVENT: GRID OVERCLOCK (25s)", "Turrets +65% ROF/+35% DMG, Weapons +25% ROF & +150 Core HP!", Color3.fromRGB(72, 232, 255))
		task.delay(25, function()
			if eventToken == myToken then
				WorldEventService.ClearEventObjects()
			end
		end)
		return true
	end

	return false
end

function WorldEventService.MaybeTriggerWaveEvent(wave: number)
	if bloodMoonActive then
		bloodMoonActive = false
		Workspace:SetAttribute("BloodMoonActive", false)
		broadcastEvent(false)
	end
	if wave < 4 then return end
	if math.random() > 0.60 then return end

	local candidates: { string } = {}
	for _, ev in ipairs(ALL_EVENTS) do
		if ev ~= lastEventId then
			table.insert(candidates, ev)
		end
	end
	local pick = candidates[math.random(1, #candidates)]
	if pick then
		WorldEventService.TriggerEvent(pick, wave)
	end
end

function WorldEventService.IsBloodMoonActive(): boolean
	return bloodMoonActive
end

function WorldEventService.IsPowerFailureActive(): boolean
	return powerFailureActive
end

function WorldEventService.IsOverclockedGridActive(): boolean
	return overclockedGridActive
end

function WorldEventService.GetAllEventIds(): { string }
	return ALL_EVENTS
end

function WorldEventService.Init(remotesFolder: Folder, zombieService: any, cbs: WorldEventCallbacks)
	zombieServiceRef = zombieService
	callbacks = cbs
	eventRemote = remotesFolder:WaitForChild("WorldEventUpdate") :: RemoteEvent
	eventFolder = ensureEventFolder()
	Workspace:SetAttribute("BloodMoonActive", false)
	Workspace:SetAttribute("PowerFailureActive", false)
	Workspace:SetAttribute("OverclockedGridActive", false)
end

return WorldEventService

