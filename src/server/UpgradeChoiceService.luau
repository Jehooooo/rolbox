--!strict
-- UpgradeChoiceService.luau
-- Server-authoritative Every-Two-Rounds Roguelike 3-Choice Upgrade System:
--   * Triggers after every 2nd cleared wave (Waves 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22...)
--   * Rolls 3 unique, non-maxed cards per player using wave-scaled rarity probabilities
--   * Pauses wave progression cleanly until all players pick (or 25s timeout auto-picks Card #1)
--   * Computes stacked modifiers for Weapons, Player Stats, Elemental/Special Abilities & Team Turrets/Core
--   * Runs lightweight server loop for Emergency Bio-Surge Regen & EMP Overload Nova Shockwave

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local UpgradeChoiceService = {}

export type PlayerModifiers = {
	DamageMult: number,
	FireRateMult: number,
	ReloadMult: number,
	MagMult: number,
	SpreadMult: number,
	ArmorPen: number,
	CritChance: number,
	CritMult: number,
	MoveSpeedMult: number,
	MaxHPBonus: number,
	MaxArmorBonus: number,
	IncomingDR: number,
	HealMult: number,
	AmmoCapMult: number,
	FireRounds: number,
	ElectricRounds: number,
	ExplosiveRounds: number,
	ExplosiveDeath: number,
	AmmoScavenger: number,
	EmergencyRegen: number,
	ElectricShockwave: number,
	CryoRounds: number,
	VampiricLeech: number,
	BossDamageBonus: number,
	RicochetRounds: number,
	AdrenalineRush: number,
	CoinBonusMult: number,
	ChainThermal: number,
	ArmorSiphon: number,
	HeadshotBonus: number,
	ExecuteBonus: number,
	FrostShatter: number,
	CryoNova: number,
	ArmorRegenRate: number,
	PowerupDropBonus: number,
	ValkyrieProtocol: number,
}

export type TeamBaseModifiers = {
	TurretDmgMult: number,
	TurretRangeMult: number,
	CoreRegenBonus: number,
	CoreDRBonus: number,
}

export type UpgradeCallbacks = {
	OnPlayerStatsUpdated: (player: Player, mods: PlayerModifiers) -> (),
	AddPlayerCurrency: (player: Player, coins: number, blackCoins: number) -> (),
	BoostPowerCoreMaxHP: (bonusHP: number) -> (),
	HealPlayer: (player: Player, amount: number) -> (),
	RegenPlayerArmor: ((player: Player, amount: number) -> ())?,
	NotifyFeed: (text: string, color: Color3?) -> (),
}

local choiceOpenRemote: RemoteEvent? = nil
local upgradesSyncRemote: RemoteEvent? = nil
local pickUpgradeRemote: RemoteFunction? = nil

local zombieServiceRef: any = nil
local turretServiceRef: any = nil
local weaponServiceRef: any = nil
local callbacks: UpgradeCallbacks? = nil

local catalogById: { [string]: any } = {}
for _, item in ipairs(GameConfig.RoguelikeUpgrades.Catalog) do
	catalogById[item.Id] = item
end

local playerStacks: { [Player]: { [string]: number } } = {}
local playerMods: { [Player]: PlayerModifiers } = {}
local pendingHands: { [Player]: { string } } = {}
local teamBaseMods: TeamBaseModifiers = {
	TurretDmgMult = 1.0,
	TurretRangeMult = 1.0,
	CoreRegenBonus = 0,
	CoreDRBonus = 0,
}

local lastEmergencyRegenAt: { [Player]: number } = {}
local lastEmpShockAt: { [Player]: number } = {}
local abilityLoopStarted = false

local function makeDefaultMods(): PlayerModifiers
	return {
		DamageMult = 1.0,
		FireRateMult = 1.0,
		ReloadMult = 1.0,
		MagMult = 1.0,
		SpreadMult = 1.0,
		ArmorPen = 0.0,
		CritChance = 0.0,
		CritMult = 1.85,
		MoveSpeedMult = 1.0,
		MaxHPBonus = 0,
		MaxArmorBonus = 0,
		IncomingDR = 0.0,
		HealMult = 1.0,
		AmmoCapMult = 1.0,
		FireRounds = 0,
		ElectricRounds = 0,
		ExplosiveRounds = 0,
		ExplosiveDeath = 0,
		AmmoScavenger = 0,
		EmergencyRegen = 0,
		ElectricShockwave = 0,
		CryoRounds = 0,
		VampiricLeech = 0,
		BossDamageBonus = 0,
		RicochetRounds = 0,
		AdrenalineRush = 0,
		CoinBonusMult = 0,
		ChainThermal = 0,
		ArmorSiphon = 0,
		HeadshotBonus = 0,
		ExecuteBonus = 0,
		FrostShatter = 0,
		CryoNova = 0,
		ArmorRegenRate = 0,
		PowerupDropBonus = 0,
		ValkyrieProtocol = 0,
	}
end

local function recomputePlayerMods(player: Player): PlayerModifiers
	local stacks = playerStacks[player] or {}
	local m = makeDefaultMods()

	for id, count in pairs(stacks) do
		local def = catalogById[id]
		if def and def.Effect and count > 0 then
			local ef = def.Effect
			if ef.DamageBonus then m.DamageMult += ef.DamageBonus * count end
			if ef.FireRateBonus then m.FireRateMult += ef.FireRateBonus * count end
			if ef.ReloadSpeedBonus then m.ReloadMult = math.max(0.35, m.ReloadMult * math.pow(1 - ef.ReloadSpeedBonus, count)) end
			if ef.MagSizeBonus then m.MagMult += ef.MagSizeBonus * count end
			if ef.SpreadReduce then m.SpreadMult = math.max(0.20, m.SpreadMult * math.pow(1 - ef.SpreadReduce, count)) end
			if ef.ArmorPen then m.ArmorPen = math.min(0.95, m.ArmorPen + ef.ArmorPen * count) end
			if ef.CritChance then m.CritChance = math.min(0.75, m.CritChance + ef.CritChance * count) end
			if ef.CritMultBonus then m.CritMult += ef.CritMultBonus * count end
			if ef.MoveSpeedBonus then m.MoveSpeedMult += ef.MoveSpeedBonus * count end
			if ef.MaxHPBonus then m.MaxHPBonus += ef.MaxHPBonus * count end
			if ef.MaxArmorBonus then m.MaxArmorBonus += ef.MaxArmorBonus * count end
			if ef.IncomingDR then m.IncomingDR = math.min(0.55, m.IncomingDR + ef.IncomingDR * count) end
			if ef.HealBonus then m.HealMult += ef.HealBonus * count end
			if ef.AmmoCapBonus then m.AmmoCapMult += ef.AmmoCapBonus * count end
			if ef.FireRounds then m.FireRounds += ef.FireRounds * count end
			if ef.ElectricRounds then m.ElectricRounds += ef.ElectricRounds * count end
			if ef.ExplosiveRounds then m.ExplosiveRounds += ef.ExplosiveRounds * count end
			if ef.ExplosiveDeath then m.ExplosiveDeath += ef.ExplosiveDeath * count end
			if ef.AmmoScavenger then m.AmmoScavenger += ef.AmmoScavenger * count end
			if ef.EmergencyRegen then m.EmergencyRegen += ef.EmergencyRegen * count end
			if ef.ElectricShockwave then m.ElectricShockwave += ef.ElectricShockwave * count end
			if ef.CryoRounds then m.CryoRounds += ef.CryoRounds * count end
			if ef.VampiricLeech then m.VampiricLeech += ef.VampiricLeech * count end
			if ef.BossDamageBonus then m.BossDamageBonus += ef.BossDamageBonus * count end
			if ef.RicochetRounds then m.RicochetRounds += ef.RicochetRounds * count end
			if ef.AdrenalineRush then m.AdrenalineRush += ef.AdrenalineRush * count end
			if ef.CoinBonusMult then m.CoinBonusMult += ef.CoinBonusMult * count end
			if ef.ChainThermal then m.ChainThermal += ef.ChainThermal * count end
			if ef.ArmorSiphon then m.ArmorSiphon += ef.ArmorSiphon * count end
			if ef.HeadshotBonus then m.HeadshotBonus += ef.HeadshotBonus * count end
			if ef.ExecuteBonus then m.ExecuteBonus += ef.ExecuteBonus * count end
			if ef.FrostShatter then m.FrostShatter += ef.FrostShatter * count end
			if ef.CryoNova then m.CryoNova += ef.CryoNova * count end
			if ef.ArmorRegenRate then m.ArmorRegenRate += ef.ArmorRegenRate * count end
			if ef.PowerupDropBonus then m.PowerupDropBonus += ef.PowerupDropBonus * count end
			if ef.ValkyrieProtocol then m.ValkyrieProtocol += ef.ValkyrieProtocol * count end
		end
	end

	playerMods[player] = m
	return m
end

local function pushPlayerUpgradesToClient(player: Player)
	if not upgradesSyncRemote or player.Parent ~= Players then
		return
	end
	local stacks = playerStacks[player] or {}
	local list = {}
	for id, count in pairs(stacks) do
		local def = catalogById[id]
		if def and count > 0 then
			table.insert(list, {
				Id = id,
				Name = def.Name,
				Tag = def.Tag or id,
				Rarity = def.Rarity,
				Category = def.Category,
				Level = count,
				MaxStacks = def.MaxStacks,
				StatDelta = def.StatDelta,
			})
		end
	end
	table.sort(list, function(a, b)
		return a.Name < b.Name
	end)
	upgradesSyncRemote:FireClient(player, list)
end

-- Wave-scaled rarity weights so early waves give solid fundamentals and Waves 6-20 unlock Epic/Legendary/Mythical power!
local function getRarityWeight(rarity: string, wave: number): number
	if rarity == "Common" then
		return math.max(12, 46 - wave * 1.8)
	elseif rarity == "Uncommon" then
		return math.max(16, 32 - wave * 0.6)
	elseif rarity == "Rare" then
		return 16 + math.min(18, wave * 0.9)
	elseif rarity == "Epic" then
		return (wave >= 2) and (6 + math.min(20, wave * 1.1)) or 2
	elseif rarity == "Legendary" then
		return (wave >= 4) and (3 + math.min(16, (wave - 2) * 0.95)) or 1
	elseif rarity == "Mythical" then
		return (wave >= 8) and (2 + math.min(10, (wave - 6) * 0.65)) or 0.5
	end
	return 10
end

local function rollThreeUniqueChoices(player: Player, wave: number): { any }
	local stacks = playerStacks[player] or {}
	local pool: { { Def: any, Weight: number } } = {}
	for _, def in ipairs(GameConfig.RoguelikeUpgrades.Catalog) do
		local cur = stacks[def.Id] or 0
		if cur < def.MaxStacks then
			table.insert(pool, {
				Def = def,
				Weight = getRarityWeight(def.Rarity, wave),
			})
		end
	end

	local chosen: { any } = {}
	for _ = 1, 3 do
		if #pool == 0 then
			break
		end
		local totalW = 0
		for _, entry in ipairs(pool) do
			totalW += entry.Weight
		end
		local roll = math.random() * math.max(0.01, totalW)
		local accum = 0
		local pickIdx = 1
		for idx, entry in ipairs(pool) do
			accum += entry.Weight
			if roll <= accum then
				pickIdx = idx
				break
			end
		end
		local picked = table.remove(pool, pickIdx)
		if picked then
			local def = picked.Def
			local curLv = stacks[def.Id] or 0
			table.insert(chosen, {
				Id = def.Id,
				Name = def.Name,
				Category = def.Category,
				Rarity = def.Rarity,
				Tag = def.Tag,
				Desc = def.Desc,
				StatDelta = def.StatDelta,
				IconShape = def.IconShape or "Bolt",
				CurrentLevel = curLv,
				NextLevel = curLv + 1,
				MaxStacks = def.MaxStacks,
			})
		end
	end

	return chosen
end

local function applyChosenUpgrade(player: Player, upgradeId: string): (boolean, string)
	local hand = pendingHands[player]
	if not hand then
		return false, "No active upgrade draft."
	end
	local inHand = false
	for _, cid in ipairs(hand) do
		if cid == upgradeId then
			inHand = true
			break
		end
	end
	if not inHand then
		return false, "Invalid upgrade choice."
	end

	local def = catalogById[upgradeId]
	if not def then
		return false, "Unknown upgrade."
	end

	pendingHands[player] = nil
	playerStacks[player] = playerStacks[player] or {}
	local newLv = math.min(def.MaxStacks, (playerStacks[player][upgradeId] or 0) + 1)
	playerStacks[player][upgradeId] = newLv

	local mods = recomputePlayerMods(player)

	-- Apply instant / team effects
	local ef = def.Effect or {}
	if ef.TurretDmgBonus then
		teamBaseMods.TurretDmgMult += ef.TurretDmgBonus
	end
	if ef.TurretRangeBonus then
		teamBaseMods.TurretRangeMult += ef.TurretRangeBonus
	end
	if ef.CoreRegenBonus then
		teamBaseMods.CoreRegenBonus += ef.CoreRegenBonus
	end
	if ef.CoreDRBonus then
		teamBaseMods.CoreDRBonus = math.min(0.50, teamBaseMods.CoreDRBonus + ef.CoreDRBonus)
	end
	if turretServiceRef and typeof(turretServiceRef.SetTeamModifiers) == "function" then
		turretServiceRef.SetTeamModifiers(teamBaseMods.TurretDmgMult, teamBaseMods.TurretRangeMult)
	end
	if ef.CoreHPBonus and callbacks then
		callbacks.BoostPowerCoreMaxHP(ef.CoreHPBonus)
	end
	if (ef.InstantCoins or ef.InstantBC) and callbacks then
		callbacks.AddPlayerCurrency(player, ef.InstantCoins or 0, ef.InstantBC or 0)
	end
	if (ef.AmmoCapBonus or ef.MagSizeBonus) and weaponServiceRef then
		if typeof(weaponServiceRef.OnAmmoModsUpdated) == "function" then
			weaponServiceRef.OnAmmoModsUpdated(player)
		else
			weaponServiceRef.RefillAllAmmo(player)
		end
	end

	-- Apply MaxHP & MaxArmor upgrades directly to live character
	if callbacks then
		callbacks.OnPlayerStatsUpdated(player, mods)
	end
	if ef.MaxHPBonus and player.Character then
		local hum = player.Character:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
			hum.Health = hum.MaxHealth
		end
	end

	pushPlayerUpgradesToClient(player)
	if callbacks then
		local col = GameConfig.RoguelikeUpgrades.RarityColors[def.Rarity] or Color3.fromRGB(220, 230, 240)
		callbacks.NotifyFeed(string.format("%s drafted [%s] %s (Lv.%d)!", player.Name, def.Rarity, def.Name, newLv), col)
	end
	return true, string.format("Equipped %s Lv.%d!", def.Name, newLv)
end

-- Periodic server tick for Emergency Bio-Surge & EMP Overload Nova abilities
local function startAbilityLoop()
	if abilityLoopStarted then
		return
	end
	abilityLoopStarted = true
	task.spawn(function()
		while true do
			task.wait(1.25)
			local now = os.clock()
			for _, player in ipairs(Players:GetPlayers()) do
				local mods = playerMods[player]
				local char = player.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				local root = char and char:FindFirstChild("HumanoidRootPart")
				if not mods or not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
					continue
				end

				-- 1. Emergency Bio-Surge Auto-Regen (<35% HP, 25s CD)
				if mods.EmergencyRegen > 0 and (hum.Health / math.max(1, hum.MaxHealth)) < 0.35 then
					local lastAt = lastEmergencyRegenAt[player] or 0
					if now - lastAt >= 25 then
						lastEmergencyRegenAt[player] = now
						local healAmt = 55 * mods.EmergencyRegen * mods.HealMult
						if callbacks then
							callbacks.HealPlayer(player, healAmt)
							callbacks.NotifyFeed(player.Name .. " triggered Emergency Bio-Surge!", Color3.fromRGB(74, 242, 162))
						end
					end
				end

				-- 1B. Nano-Weave Passive Armor Regeneration (JuggernautPlate)
				if mods.ArmorRegenRate > 0 and callbacks and callbacks.RegenPlayerArmor then
					callbacks.RegenPlayerArmor(player, mods.ArmorRegenRate * 1.25)
				end

				-- 2. Mythical EMP Overload Nova (18-stud proximity lightning shockwave every 7.5s when zombies are close!)
				if mods.ElectricShockwave > 0 and zombieServiceRef then
					local lastEmp = lastEmpShockAt[player] or 0
					local cd = (mods.ElectricShockwave >= 2) and 5.5 or 7.5
					if now - lastEmp >= cd then
						local nearby: { Model } = {}
						for _, zm in ipairs(zombieServiceRef.GetActiveModels()) do
							local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
							if zr and zr:IsA("BasePart") and (zr.Position - root.Position).Magnitude <= 18.5 then
								table.insert(nearby, zm)
							end
						end
						if #nearby > 0 then
							lastEmpShockAt[player] = now
							local empDmg = 65 * mods.ElectricShockwave * mods.DamageMult
							for _, zm in ipairs(nearby) do
								zombieServiceRef.DamageZombie(zm, empDmg, player, true)
							end
							local ring = Instance.new("Part")
							ring.Name = "EMPNovaRing"
							ring.Shape = Enum.PartType.Cylinder
							ring.Anchored = true
							ring.CanCollide = false
							ring.CanQuery = false
							ring.Material = Enum.Material.Neon
							ring.Color = Color3.fromRGB(82, 232, 255)
							ring.Transparency = 0.25
							ring.Size = Vector3.new(0.35, 3, 3)
							ring.CFrame = CFrame.new(root.Position.X, root.Position.Y - 1.5, root.Position.Z) * CFrame.Angles(0, 0, math.rad(90))
							local vfxFolder = Workspace:FindFirstChild("VFX")
							ring.Parent = (vfxFolder and vfxFolder:IsA("Folder")) and vfxFolder or Workspace
							TweenService:Create(ring, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
								Size = Vector3.new(0.18, 37, 37),
								Transparency = 1,
							}):Play()
							task.delay(0.5, function()
								if ring.Parent then ring:Destroy() end
							end)
						end
					end
				end
			end
		end
	end)
end

-- Runs an interactive 3-card upgrade draft for all active players; pauses wave loop until everyone picks or timeout expires!
function UpgradeChoiceService.RunDraftForAllPlayers(wave: number, customTimeout: number?)
	local timeout = customTimeout or GameConfig.RoguelikeUpgrades.ChoiceTimeoutSeconds or 25
	table.clear(pendingHands)

	local sentCount = 0
	for _, player in ipairs(Players:GetPlayers()) do
		local cards = rollThreeUniqueChoices(player, wave)
		if #cards > 0 then
			local ids: { string } = {}
			for _, c in ipairs(cards) do
				table.insert(ids, c.Id)
			end
			pendingHands[player] = ids
			sentCount += 1
			if choiceOpenRemote then
				choiceOpenRemote:FireClient(player, {
					Open = true,
					Wave = wave,
					Timeout = timeout,
					Choices = cards,
				})
			end
		end
	end

	if sentCount == 0 then
		return
	end

	local deadline = os.clock() + timeout
	while os.clock() < deadline do
		local remaining = 0
		for player, _ in pairs(pendingHands) do
			if player.Parent == Players then
				remaining += 1
			else
				pendingHands[player] = nil
			end
		end
		if remaining == 0 then
			break
		end
		task.wait(0.25)
	end

	-- Auto-select Card #1 for any AFK player on timeout so multiplayer never stalls
	for player, hand in pairs(pendingHands) do
		if player.Parent == Players and hand[1] then
			applyChosenUpgrade(player, hand[1])
			if choiceOpenRemote then
				choiceOpenRemote:FireClient(player, { Open = false })
			end
		end
	end
	table.clear(pendingHands)
end

function UpgradeChoiceService.GetPlayerModifiers(player: Player): PlayerModifiers
	local m = playerMods[player]
	if not m then
		m = makeDefaultMods()
		playerMods[player] = m
	end
	return m
end

function UpgradeChoiceService.GetTeamBaseModifiers(): TeamBaseModifiers
	return teamBaseMods
end

function UpgradeChoiceService.GetPlayerStacks(player: Player): { [string]: number }
	return playerStacks[player] or {}
end

function UpgradeChoiceService.ResetPlayer(player: Player)
	playerStacks[player] = {}
	playerMods[player] = makeDefaultMods()
	pendingHands[player] = nil
	lastEmergencyRegenAt[player] = nil
	lastEmpShockAt[player] = nil
	pushPlayerUpgradesToClient(player)
end

function UpgradeChoiceService.RemovePlayer(player: Player)
	playerStacks[player] = nil
	playerMods[player] = nil
	pendingHands[player] = nil
	lastEmergencyRegenAt[player] = nil
	lastEmpShockAt[player] = nil
end

function UpgradeChoiceService.ResetAll()
	table.clear(pendingHands)
	table.clear(lastEmergencyRegenAt)
	table.clear(lastEmpShockAt)
	teamBaseMods.TurretDmgMult = 1.0
	teamBaseMods.TurretRangeMult = 1.0
	teamBaseMods.CoreRegenBonus = 0
	teamBaseMods.CoreDRBonus = 0
	if turretServiceRef and typeof(turretServiceRef.SetTeamModifiers) == "function" then
		turretServiceRef.SetTeamModifiers(1.0, 1.0)
	end
	for _, p in ipairs(Players:GetPlayers()) do
		UpgradeChoiceService.ResetPlayer(p)
		if choiceOpenRemote then
			choiceOpenRemote:FireClient(p, { Open = false })
		end
	end
end

-- Exposed for automated Playtest verification
function UpgradeChoiceService.StartSinglePlayerHandForTest(player: Player, wave: number): { any }
	local cards = rollThreeUniqueChoices(player, wave)
	local ids: { string } = {}
	for _, c in ipairs(cards) do
		table.insert(ids, c.Id)
	end
	pendingHands[player] = ids
	if choiceOpenRemote then
		choiceOpenRemote:FireClient(player, { Open = true, Wave = wave, Timeout = 25, Choices = cards })
	end
	return cards
end

function UpgradeChoiceService.TryPickChoice(player: Player, upgradeId: string): (boolean, string)
	return applyChosenUpgrade(player, upgradeId)
end

function UpgradeChoiceService.Init(remotesFolder: Folder, zombieService: any, turretService: any, weaponService: any, cbs: UpgradeCallbacks)
	zombieServiceRef = zombieService
	turretServiceRef = turretService
	weaponServiceRef = weaponService
	callbacks = cbs

	choiceOpenRemote = remotesFolder:WaitForChild("UpgradeChoiceOpen") :: RemoteEvent
	upgradesSyncRemote = remotesFolder:WaitForChild("PlayerUpgradesUpdate") :: RemoteEvent
	pickUpgradeRemote = remotesFolder:WaitForChild("PickUpgradeChoice") :: RemoteFunction

	pickUpgradeRemote.OnServerInvoke = function(player: Player, upgradeId: any)
		if typeof(upgradeId) ~= "string" then
			return { Success = false, Message = "Invalid choice." }
		end
		local ok, msg = applyChosenUpgrade(player, upgradeId)
		return { Success = ok, Message = msg }
	end

	startAbilityLoop()
end

return UpgradeChoiceService

