--!strict
-- GameManager.server.luau
-- Core server orchestrator for Last Light: Zombie Courtyard.
-- Handles match loop, waves, Power Core health/visuals, shop purchases,
-- leaderstats, player respawns, and syncing state to all clients.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local ZombieService = require(ServerScriptService:WaitForChild("ZombieService"))
local WeaponService = require(ServerScriptService:WaitForChild("WeaponService"))
local TurretService = require(ServerScriptService:WaitForChild("TurretService"))
local BaseExpansionService = require(ServerScriptService:WaitForChild("BaseExpansionService"))
local DefenseUpgradeService = require(ServerScriptService:WaitForChild("DefenseUpgradeService"))
local ExplorationService = require(ServerScriptService:WaitForChild("ExplorationService"))
local LootService = require(ServerScriptService:WaitForChild("LootService"))
local UpgradeChoiceService = require(ServerScriptService:WaitForChild("UpgradeChoiceService"))
local BaseEvolutionService = require(ServerScriptService:WaitForChild("BaseEvolutionService"))
local BlackMarketService = require(ServerScriptService:WaitForChild("BlackMarketService"))
local MilestoneService = require(ServerScriptService:WaitForChild("MilestoneService"))
local WorldEventService = require(ServerScriptService:WaitForChild("WorldEventService"))
local DataService = require(ServerScriptService:WaitForChild("DataService"))
local AchievementService = require(ServerScriptService:WaitForChild("AchievementService"))
local CosmeticService = require(ServerScriptService:WaitForChild("CosmeticService"))
local PowerupService = require(ServerScriptService:WaitForChild("PowerupService"))
local RewardsAndCodexService = require(ServerScriptService:WaitForChild("RewardsAndCodexService"))

-- Take clean control of player respawns (revive on wave clear & match reset)
Players.CharacterAutoLoads = false

-- Ensure Remotes folder and all remotes exist
local function ensureRemotes(): Folder
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder or not folder:IsA("Folder") then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end

	local eventNames = {
		"FireWeapon",
		"ReloadWeapon",
		"EquipWeapon",
		"WeaponAction",
		"SprintToggle",
		"SkipIntermission",
		"GameStateUpdate",
		"PlayerStateUpdate",
		"DamageEffect",
		"KillFeed",
		"DefenseStateUpdate",
		"OuterWorldStateUpdate",
		"LootCollected",
		"SurvivorNoteOpen",
		"WeatherFlash",
		"StartEndlessWave",
		"BossStateUpdate",
		"UpgradeChoiceOpen",
		"PlayerUpgradesUpdate",
		"BaseEvolutionUpdate",
		"BlackMarketOpen",
		"PlayerGearUpdate",
		"UseEquipmentItem",
		"TacticalScannerPulse",
		"MilestoneUnlocked",
		"WorldEventUpdate",
		"ProfileUpdate",
		"KillStreakUpdate",
		"WaveDebrief",
		"BaseUnderAttack",
		"ContractUpdate",
		"CosmeticUpdate",
		"PowerupStateUpdate",
		"RewardsCodexUpdate",
	}
	for _, name in ipairs(eventNames) do
		if not folder:FindFirstChild(name) then
			local ev = Instance.new("RemoteEvent")
			ev.Name = name
			ev.Parent = folder
		end
	end

	if not folder:FindFirstChild("BuyItem") then
		local fn = Instance.new("RemoteFunction")
		fn.Name = "BuyItem"
		fn.Parent = folder
	end
	if not folder:FindFirstChild("DefenseAction") then
		local fn = Instance.new("RemoteFunction")
		fn.Name = "DefenseAction"
		fn.Parent = folder
	end
	if not folder:FindFirstChild("PickUpgradeChoice") then
		local fn = Instance.new("RemoteFunction")
		fn.Name = "PickUpgradeChoice"
		fn.Parent = folder
	end
	if not folder:FindFirstChild("BlackMarketAction") then
		local fn = Instance.new("RemoteFunction")
		fn.Name = "BlackMarketAction"
		fn.Parent = folder
	end
	if not folder:FindFirstChild("ClaimMilestoneReward") then
		local fn = Instance.new("RemoteFunction")
		fn.Name = "ClaimMilestoneReward"
		fn.Parent = folder
	end
	if not folder:FindFirstChild("CosmeticAction") then
		local fn = Instance.new("RemoteFunction")
		fn.Name = "CosmeticAction"
		fn.Parent = folder
	end
	if not folder:FindFirstChild("RewardsAction") then
		local fn = Instance.new("RemoteFunction")
		fn.Name = "RewardsAction"
		fn.Parent = folder
	end

	return folder :: Folder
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

local remotesFolder = ensureRemotes()
local gameStateRemote = remotesFolder:WaitForChild("GameStateUpdate") :: RemoteEvent
local playerStateRemote = remotesFolder:WaitForChild("PlayerStateUpdate") :: RemoteEvent
local damageEffectRemote = remotesFolder:WaitForChild("DamageEffect") :: RemoteEvent
local killFeedRemote = remotesFolder:WaitForChild("KillFeed") :: RemoteEvent
local skipIntermissionRemote = remotesFolder:WaitForChild("SkipIntermission") :: RemoteEvent
local sprintToggleRemote = remotesFolder:WaitForChild("SprintToggle") :: RemoteEvent
local weaponActionRemote = remotesFolder:WaitForChild("WeaponAction") :: RemoteEvent
local weatherFlashRemote = remotesFolder:WaitForChild("WeatherFlash") :: RemoteEvent
local startEndlessWaveRemote = remotesFolder:WaitForChild("StartEndlessWave") :: RemoteEvent
local bossStateRemote = remotesFolder:WaitForChild("BossStateUpdate") :: RemoteEvent
local killStreakRemote = remotesFolder:WaitForChild("KillStreakUpdate") :: RemoteEvent
local waveDebriefRemote = remotesFolder:WaitForChild("WaveDebrief") :: RemoteEvent
local baseUnderAttackRemote = remotesFolder:WaitForChild("BaseUnderAttack") :: RemoteEvent
local buyItemRemote = remotesFolder:WaitForChild("BuyItem") :: RemoteFunction

-- Post-apocalyptic atmospheric sky, moving storm clouds, haze & dynamic weather cycle
-- Calibrated to stay moody and dramatic while keeping the entire abandoned town clearly navigable!
local function setupAtmosphere()
	local preset = GameConfig.OuterWorld.WeatherPresets.Overcast
	Lighting.ClockTime = preset.ClockTime
	Lighting.Brightness = preset.Brightness
	Lighting.GlobalShadows = true
	Lighting.Ambient = preset.Ambient
	Lighting.OutdoorAmbient = preset.OutdoorAmbient
	Lighting.ShadowSoftness = 0.25

	if not Lighting:FindFirstChildOfClass("Sky") then
		local sky = Instance.new("Sky")
		sky.Name = "ApocalypseSky"
		sky.CelestialBodiesShown = true
		sky.StarCount = 1200
		sky.Parent = Lighting
	end

	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atmo then
		atmo = Instance.new("Atmosphere")
		atmo.Parent = Lighting
	end
	atmo.Density = preset.AtmoDensity
	atmo.Offset = 0.18
	atmo.Color = preset.AtmoColor
	atmo.Decay = preset.AtmoDecay
	atmo.Glare = 0.08
	atmo.Haze = preset.AtmoHaze

	local clouds = Workspace.Terrain:FindFirstChildOfClass("Clouds")
	if not clouds then
		clouds = Instance.new("Clouds")
		clouds.Parent = Workspace.Terrain
	end
	clouds.Cover = preset.CloudCover
	clouds.Density = preset.CloudDensity
	clouds.Color = preset.CloudColor

	if not Lighting:FindFirstChildOfClass("BloomEffect") then
		local bloom = Instance.new("BloomEffect")
		bloom.Intensity = 0.42
		bloom.Size = 18
		bloom.Threshold = 1.05
		bloom.Parent = Lighting
	end

	if not Lighting:FindFirstChildOfClass("ColorCorrectionEffect") then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "SurvivalGrade"
		cc.Contrast = 0.06
		cc.Saturation = -0.10
		cc.TintColor = Color3.fromRGB(244, 246, 252)
		cc.Parent = Lighting
	end

	Workspace:SetAttribute("WeatherMode", "Overcast")
	Workspace:SetAttribute("ApocalypseStage", 1)

	-- Server-synchronized weather cycle & natural thunderstorm lightning loop
	task.spawn(function()
		local order = GameConfig.OuterWorld.WeatherOrder
		local idx = 1
		while true do
			local modeName = order[idx] or "Overcast"
			local wPreset = GameConfig.OuterWorld.WeatherPresets[modeName] or preset
			Workspace:SetAttribute("WeatherMode", modeName)

			local duration = math.random(wPreset.DurationMin or 70, wPreset.DurationMax or 100)
			local endAt = os.clock() + duration
			local nextLightningAt = os.clock() + math.random(12, 22)

			while os.clock() < endAt do
				if wPreset.LightningEnabled and os.clock() >= nextLightningAt then
					nextLightningAt = os.clock() + math.random(15, 29)
					weatherFlashRemote:FireAllClients({
						Intensity = 0.75 + math.random() * 0.55,
						ThunderDelay = 0.9 + math.random() * 2.2,
					})
				end
				task.wait(1.0)
			end

			idx = (idx % #order) + 1
		end
	end)
end

-- Match State
local phase = "Waiting" -- "Waiting" | "Starting" | "Wave" | "Intermission" | "GameOver"
local currentWave = 0
local phaseTimer = 0
local zombiesRemaining = 0
local coreMaxHP = GameConfig.Match.CoreMaxHP
local coreHP = coreMaxHP
local bannerText = "WAITING FOR SURVIVORS..."
local bannerColor = Color3.fromRGB(90, 215, 255)
local skipRequested = false
local startEndlessRequested = false

-- Player Session Data
local playerCoins: { [Player]: number } = {}
local playerBlackCoins: { [Player]: number } = {}
local playerArmor: { [Player]: number } = {}
local playerMaxArmor: { [Player]: number } = {}
local playerUpgradeArmorApplied: { [Player]: number } = {}
local playerKills: { [Player]: number } = {}
local playerStreakCount: { [Player]: number } = {}
local playerStreakExpiresAt: { [Player]: number } = {}
local playerBestStreak: { [Player]: number } = {}
local playerWaveKills: { [Player]: number } = {}
local playerWaveHeadshots: { [Player]: number } = {}
local playerWaveCoins: { [Player]: number } = {}
local playerWaveBC: { [Player]: number } = {}
local waveStartClock = 0
local playerDowned: { [Player]: boolean } = {}
local playerSprinting: { [Player]: boolean } = {}
local registeredPlayers: { [Player]: boolean } = {}
local lastStageId = 0

local STREAK_WINDOW_SEC = 4.8
local function getStreakTier(count: number): (string, number, Color3)
	if count >= 18 then
		return "APOCALYPSE GOD", 0.35, Color3.fromRGB(255, 214, 72)
	elseif count >= 12 then
		return "UNSTOPPABLE", 0.30, Color3.fromRGB(206, 98, 255)
	elseif count >= 8 then
		return "RAMPAGE", 0.25, Color3.fromRGB(255, 76, 98)
	elseif count >= 5 then
		return "KILLING SPREE", 0.20, Color3.fromRGB(255, 154, 52)
	elseif count == 4 then
		return "QUAD KILL", 0.15, Color3.fromRGB(255, 216, 74)
	elseif count == 3 then
		return "TRIPLE KILL", 0.10, Color3.fromRGB(86, 242, 152)
	elseif count == 2 then
		return "DOUBLE KILL", 0.05, Color3.fromRGB(96, 226, 255)
	end
	return "", 0, Color3.fromRGB(240, 244, 248)
end

local function recordKillerStreak(killer: Player, baseCoins: number): (number, number)
	local now = os.clock()
	local streak = 1
	if now <= (playerStreakExpiresAt[killer] or 0) then
		streak = (playerStreakCount[killer] or 0) + 1
	end
	playerStreakCount[killer] = streak
	playerStreakExpiresAt[killer] = now + STREAK_WINDOW_SEC
	if streak > (playerBestStreak[killer] or 0) then
		playerBestStreak[killer] = streak
	end
	AchievementService.SetMaxProgress(killer, "MaxStreak", streak)

	local label, bonusPct, col = getStreakTier(streak)
	local bonusCoins = (bonusPct > 0) and math.max(1, math.floor(baseCoins * bonusPct + 0.5)) or 0
	local bonusBC = 0
	if streak >= 15 and streak % 15 == 0 then
		bonusBC = 1
		sendFeed(string.format("%s HIT A %dx RAMPAGE! +1 BLACK COIN!", killer.Name, streak), Color3.fromRGB(255, 208, 66))
	end

	if streak >= 2 then
		killStreakRemote:FireClient(killer, {
			Count = streak,
			Label = label,
			BonusPct = math.floor(bonusPct * 100 + 0.5),
			Duration = STREAK_WINDOW_SEC,
			Color = col,
			ExtraBC = bonusBC,
		})
	end
	return bonusCoins, bonusBC
end

-- Power Core visual references
local corePart: BasePart? = nil
local coreLight: PointLight? = nil
local coreBaseY = 6.5
local coreFlashUntil = 0
local coreBillboardLabel: TextLabel? = nil

local function initPowerCoreVisuals()
	local coreModel = Workspace:FindFirstChild("PowerCore")
	if not coreModel then
		return
	end
	local cp = coreModel:FindFirstChild("CorePart")
	if cp and cp:IsA("BasePart") then
		corePart = cp
		coreBaseY = cp.Position.Y
		coreLight = cp:FindFirstChildOfClass("PointLight")

		local bb = Instance.new("BillboardGui")
		bb.Name = "CoreStatusBillboard"
		bb.Adornee = cp
		bb.Size = UDim2.fromOffset(180, 38)
		bb.StudsOffset = Vector3.new(0, 4.6, 0)
		bb.MaxDistance = 120
		bb.Parent = cp

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBlack
		lbl.Text = string.format("POWER CORE\n%d / %d HP", coreHP, coreMaxHP)
		lbl.TextColor3 = Color3.fromRGB(95, 235, 255)
		lbl.TextStrokeTransparency = 0.2
		lbl.TextSize = 14
		lbl.Parent = bb
		coreBillboardLabel = lbl
	end
end

local function getCoreHealthyColor(): Color3
	local ratio = coreHP / math.max(1, coreMaxHP)
	if ratio <= 0.25 then
		return Color3.fromRGB(255, 65, 65)
	end
	local vis = DefenseUpgradeService.GetCoreVisualTheme()
	if vis and vis.CoreColor then
		return vis.CoreColor
	end
	return Color3.fromRGB(50, 230, 255)
end

local function updateCoreBillboard()
	if coreBillboardLabel then
		local coreLv = DefenseUpgradeService.GetCoreLevel()
		coreBillboardLabel.Text = string.format("POWER CORE (LV.%d)\n%d / %d HP", coreLv, math.max(0, math.floor(coreHP)), coreMaxHP)
		coreBillboardLabel.TextColor3 = getCoreHealthyColor()
	end
end

-- Broadcast helpers
local lastExpansionNotice = ""

local function buildGameStatePayload()
	local expStage, expPercent = BaseExpansionService.GetProgress()
	local waveDiff = GameConfig.GetWaveDifficulty(math.max(1, currentWave))
	local stageInfo = GameConfig.GetApocalypseStage(math.max(1, currentWave))
	return {
		Phase = phase,
		Wave = currentWave,
		StageId = stageInfo.Id,
		StageName = stageInfo.Name,
		BossType = waveDiff.BossType,
		DifficultyTier = waveDiff.Tier,
		DifficultyLabel = waveDiff.TierLabel,
		WaveHPMult = waveDiff.HealthMult,
		WaveStructureMult = waveDiff.StructureDamageMult,
		WaveThreatAlert = waveDiff.ThreatAlert,
		WaveThreatColor = waveDiff.ThreatColor,
		Timer = math.max(0, math.ceil(phaseTimer)),
		ZombiesRemaining = zombiesRemaining,
		CoreHP = math.max(0, math.floor(coreHP)),
		CoreMaxHP = coreMaxHP,
		BannerText = bannerText,
		BannerColor = bannerColor,
		TurretsPlaced = TurretService.GetCount(),
		MaxTurrets = GameConfig.Match.MaxTurrets,
		ExpansionStage = expStage,
		ExpansionPercent = expPercent,
		ExpansionMessage = lastExpansionNotice,
		BaseEvolutionLevel = BaseEvolutionService.GetLevel(),
		OuterWorldUnlocked = ExplorationService.IsUnlocked(),
	}
end

local function broadcastGameState()
	gameStateRemote:FireAllClients(buildGameStatePayload())
end

local function syncLeaderstats(player: Player)
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		return
	end
	local coinsVal = ls:FindFirstChild("Coins")
	local bcVal = ls:FindFirstChild("BlackCoins")
	local killsVal = ls:FindFirstChild("Kills")
	local waveVal = ls:FindFirstChild("Wave")
	if coinsVal and coinsVal:IsA("IntValue") then
		coinsVal.Value = playerCoins[player] or 0
	end
	if bcVal and bcVal:IsA("IntValue") then
		bcVal.Value = playerBlackCoins[player] or 0
	end
	if killsVal and killsVal:IsA("IntValue") then
		killsVal.Value = playerKills[player] or 0
	end
	if waveVal and waveVal:IsA("IntValue") then
		waveVal.Value = currentWave
	end
end

local function getPlayerLevelAndRank(player: Player): (number, number)
	local prof = DataService.GetProfile(player)
	local careerKills = (prof and prof.CareerKills) or (playerKills[player] or 0)
	local totalK = math.max(careerKills, playerKills[player] or 0)
	return GameConfig.ComputeLevelAndRank(totalK)
end

local function updatePlayerOverheadNameplate(player: Player)
	local char = player.Character
	if not char then return end
	local head = char:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then return end
	local bb = head:FindFirstChild("SurvivorNameplate")
	if not bb or not bb:IsA("BillboardGui") then return end
	local nameLbl = bb:FindFirstChild("NameLabel", true)
	if nameLbl and nameLbl:IsA("TextLabel") then
		local lvl, rnk = getPlayerLevelAndRank(player)
		nameLbl.Text = string.format("%s [Level %d] [Rank %d]", player.DisplayName ~= "" and player.DisplayName or player.Name, lvl, rnk)
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hpFill = bb:FindFirstChild("HPFill", true)
	if hum and hpFill and hpFill:IsA("Frame") then
		local ratio = math.clamp(hum.Health / math.max(1, hum.MaxHealth), 0, 1)
		hpFill.Size = UDim2.fromScale(ratio, 1)
	end
end

local function attachPlayerOverheadNameplate(player: Player, character: Model, hum: Humanoid)
	local head = character:WaitForChild("Head", 4)
	if not head or not head:IsA("BasePart") then
		return
	end
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	local old = head:FindFirstChild("SurvivorNameplate")
	if old then old:Destroy() end

	local bb = Instance.new("BillboardGui")
	bb.Name = "SurvivorNameplate"
	bb.Adornee = head
	bb.Size = UDim2.fromOffset(224, 42)
	bb.StudsOffset = Vector3.new(0, 2.35, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 120
	bb.Parent = head

	local lvl, rnk = getPlayerLevelAndRank(player)
	local nameLbl = Instance.new("TextLabel")
	nameLbl.Name = "NameLabel"
	nameLbl.Position = UDim2.fromOffset(0, 0)
	nameLbl.Size = UDim2.new(1, 0, 0, 22)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.FredokaOne
	nameLbl.Text = string.format("%s [Level %d] [Rank %d]", player.DisplayName ~= "" and player.DisplayName or player.Name, lvl, rnk)
	nameLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
	nameLbl.TextSize = 16
	nameLbl.Parent = bb
	local nStroke = Instance.new("UIStroke")
	nStroke.Color = Color3.fromRGB(10, 12, 16)
	nStroke.Thickness = 2.4
	nStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	nStroke.LineJoinMode = Enum.LineJoinMode.Round
	nStroke.Parent = nameLbl

	-- Exact Image-2 Chunky Vivid Neon-Green over Red Health Bar framed in pure black!
	local barBg = Instance.new("Frame")
	barBg.Name = "HPBarBg"
	barBg.AnchorPoint = Vector2.new(0.5, 0)
	barBg.Position = UDim2.new(0.5, 0, 0, 24)
	barBg.Size = UDim2.fromOffset(146, 13)
	barBg.BackgroundColor3 = Color3.fromRGB(232, 34, 34)
	barBg.BorderSizePixel = 0
	barBg.ClipsDescendants = true
	barBg.Parent = bb
	local bCor = Instance.new("UICorner")
	bCor.CornerRadius = UDim.new(0, 3)
	bCor.Parent = barBg
	local bStr = Instance.new("UIStroke")
	bStr.Color = Color3.fromRGB(10, 12, 16)
	bStr.Thickness = 2.4
	bStr.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bStr.Parent = barBg

	local fill = Instance.new("Frame")
	fill.Name = "HPFill"
	fill.Size = UDim2.fromScale(math.clamp(hum.Health / math.max(1, hum.MaxHealth), 0, 1), 1)
	fill.BackgroundColor3 = Color3.fromRGB(28, 232, 46)
	fill.BorderSizePixel = 0
	fill.Parent = barBg

	local gloss = Instance.new("Frame")
	gloss.Size = UDim2.new(1, 0, 0, 3)
	gloss.BackgroundColor3 = Color3.new(1, 1, 1)
	gloss.BackgroundTransparency = 0.72
	gloss.BorderSizePixel = 0
	gloss.ZIndex = 3
	gloss.Parent = barBg

	hum.HealthChanged:Connect(function()
		updatePlayerOverheadNameplate(player)
	end)
	hum:GetPropertyChangedSignal("MaxHealth"):Connect(function()
		updatePlayerOverheadNameplate(player)
	end)
end

local function pushPlayerState(player: Player)
	if player.Parent ~= Players then
		return
	end
	syncLeaderstats(player)
	updatePlayerOverheadNameplate(player)
	local pLevel, pRank = getPlayerLevelAndRank(player)
	AchievementService.SetMaxProgress(player, "SurvivorLevel", pLevel)
	local ws = WeaponService.GetState(player)
	local activeCfg = GameConfig.Weapons[ws.ActiveWeapon] or GameConfig.Weapons.Pistol
	local ownedList: { string } = {}
	for id, isOwned in pairs(ws.OwnedWeapons) do
		if isOwned then
			table.insert(ownedList, id)
		end
	end

	local effMaxMag = WeaponService.GetEffectiveMagSize(player, activeCfg)
	local effMaxReserve = WeaponService.GetEffectiveMaxReserve(player, activeCfg)
	local effReloadTime = WeaponService.GetEffectiveReloadTime(player, activeCfg)
	local effFireRateMult = WeaponService.GetEffectiveFireRateMult(player)

	playerStateRemote:FireClient(player, {
		OwnedWeapons = ownedList,
		ActiveWeapon = ws.ActiveWeapon,
		AmmoInMag = ws.Ammo[ws.ActiveWeapon] or 0,
		MaxMag = effMaxMag,
		ReserveAmmo = ws.Reserve[ws.ActiveWeapon] or 0,
		MaxReserve = effMaxReserve,
		IsReloading = ws.IsReloading,
		ReloadTime = effReloadTime,
		FireRateMult = effFireRateMult,
		Coins = playerCoins[player] or 0,
		BlackCoins = playerBlackCoins[player] or 0,
		Armor = math.floor(playerArmor[player] or 0),
		MaxArmor = math.floor(playerMaxArmor[player] or 0),
		Kills = playerKills[player] or 0,
		Level = pLevel,
		Rank = pRank,
		DamageBonusLevel = ws.DamageBonusLevel,
		TurretsPlaced = TurretService.GetCount(),
		MaxTurrets = GameConfig.Match.MaxTurrets,
		IsDowned = playerDowned[player] == true,
	})
end

local function pushAllPlayerStates()
	for _, p in ipairs(Players:GetPlayers()) do
		pushPlayerState(p)
	end
end

local function sendFeed(text: string, color: Color3?, targetPlayer: Player?)
	local payload = {
		Text = text,
		Color = color or Color3.fromRGB(230, 238, 250),
	}
	if targetPlayer then
		killFeedRemote:FireClient(targetPlayer, payload)
	else
		killFeedRemote:FireAllClients(payload)
	end
end

local function countAlivePlayers(): number
	local alive = 0
	for _, player in ipairs(Players:GetPlayers()) do
		if not playerDowned[player] then
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				alive += 1
			end
		end
	end
	return alive
end

local function spawnPlayerCharacter(player: Player)
	if player.Parent ~= Players then
		return
	end
	playerDowned[player] = false
	player:LoadCharacter()
end

local function applyPlayerSprint(player: Player, wantsSprint: boolean)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local canSprint = wantsSprint
		and char ~= nil
		and hum ~= nil
		and hum.Health > 0
		and not playerDowned[player]
		and not hum.Sit
		and not hum.PlatformStand

	playerSprinting[player] = canSprint
	if char and hum then
		local mods = UpgradeChoiceService.GetPlayerModifiers(player)
		local bmSpeed = BlackMarketService.GetPassiveBonuses(player)
		local perkBonuses = PowerupService.GetPlayerPerkBonuses(player)
		local rushSpeed = ((player:GetAttribute("AdrenalineRushUntil") or 0) > os.clock()) and 1.16 or 1.0
		local spdMult = ((mods and mods.MoveSpeedMult) or 1.0) * bmSpeed * ((perkBonuses and perkBonuses.MoveSpeedMult) or 1.0) * rushSpeed
		char:SetAttribute("IsSprinting", canSprint)
		char:SetAttribute("MoveSpeedMult", spdMult)
		hum.WalkSpeed = (canSprint and GameConfig.Movement.SprintSpeed or GameConfig.Movement.WalkSpeed) * spdMult
	end
end

local function setupCharacterConnections(player: Player, character: Model)
	local hum = character:WaitForChild("Humanoid", 5)
	if not hum or not hum:IsA("Humanoid") then
		return
	end

	playerSprinting[player] = false
	character:SetAttribute("IsSprinting", false)
	local mods = UpgradeChoiceService.GetPlayerModifiers(player)
	local bmSpeed = BlackMarketService.GetPassiveBonuses(player)
	local perkBonuses = PowerupService.GetPlayerPerkBonuses(player)
	local rushSpeed = ((player:GetAttribute("AdrenalineRushUntil") or 0) > os.clock()) and 1.16 or 1.0
	local spdMult = ((mods and mods.MoveSpeedMult) or 1.0) * bmSpeed * ((perkBonuses and perkBonuses.MoveSpeedMult) or 1.0) * rushSpeed
	character:SetAttribute("MoveSpeedMult", spdMult)
	hum.WalkSpeed = GameConfig.Movement.WalkSpeed * spdMult
	BlackMarketService.ApplyCharacterPassives(player, character)
	local totalMaxHpBonus = ((mods and mods.MaxHPBonus) or 0) + (perkBonuses and perkBonuses.MaxHPBonus or 0)
	if totalMaxHpBonus > 0 then
		hum.MaxHealth = 100 + totalMaxHpBonus
		hum.Health = hum.MaxHealth
	end

	-- Automatically stop sprinting if character sits or becomes immobilized
	hum:GetPropertyChangedSignal("Sit"):Connect(function()
		if hum.Sit and playerSprinting[player] then
			applyPlayerSprint(player, false)
		end
	end)
	hum:GetPropertyChangedSignal("PlatformStand"):Connect(function()
		if hum.PlatformStand and playerSprinting[player] then
			applyPlayerSprint(player, false)
		end
	end)

	-- Attach current gun slightly after limbs settle + chunky overhead Level/Rank Nameplate!
	task.defer(function()
		if player.Character == character then
			attachPlayerOverheadNameplate(player, character, hum)
			WeaponService.AttachWeaponModel(player)
			pushPlayerState(player)
		end
	end)

	hum.Died:Connect(function()
		playerSprinting[player] = false
		character:SetAttribute("IsSprinting", false)
		character:SetAttribute("IsReloading", false)
		weaponActionRemote:FireAllClients({
			PlayerUserId = player.UserId,
			Action = "ReloadStop",
			WeaponId = WeaponService.GetState(player).ActiveWeapon,
		})
		if phase == "Wave" then
			playerDowned[player] = true
			pushPlayerState(player)
			sendFeed(player.Name .. " was overrun! Survive the wave to revive.", Color3.fromRGB(255, 95, 95))
		else
			-- Outside of active combat, auto-respawn promptly
			task.delay(2.5, function()
				if player.Parent == Players and phase ~= "Wave" then
					spawnPlayerCharacter(player)
				end
			end)
		end
	end)
end

local function onPlayerAdded(player: Player)
	if registeredPlayers[player] then
		return
	end
	registeredPlayers[player] = true

	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	ls.Parent = player

	local coinsVal = Instance.new("IntValue")
	coinsVal.Name = "Coins"
	coinsVal.Value = GameConfig.Match.StartingCoins
	coinsVal.Parent = ls

	local bcVal = Instance.new("IntValue")
	bcVal.Name = "BlackCoins"
	bcVal.Value = 0
	bcVal.Parent = ls

	local killsVal = Instance.new("IntValue")
	killsVal.Name = "Kills"
	killsVal.Value = 0
	killsVal.Parent = ls

	local waveVal = Instance.new("IntValue")
	waveVal.Name = "Wave"
	waveVal.Value = currentWave
	waveVal.Parent = ls

	local profile = DataService.LoadPlayer(player)
	playerCoins[player] = GameConfig.Match.StartingCoins
	playerBlackCoins[player] = math.max(playerBlackCoins[player] or 0, profile.BlackCoins or 0)
	playerArmor[player] = 0
	playerMaxArmor[player] = 0
	playerUpgradeArmorApplied[player] = 0
	playerKills[player] = 0
	playerDowned[player] = false

	player.CharacterAdded:Connect(function(char)
		setupCharacterConnections(player, char)
	end)

	WeaponService.ResetPlayer(player)
	if profile.OwnedMythicals and #profile.OwnedMythicals > 0 then
		BlackMarketService.GrantPersistentMythicals(player, profile.OwnedMythicals)
	end

	if player.Character then
		setupCharacterConnections(player, player.Character)
	else
		spawnPlayerCharacter(player)
	end

	gameStateRemote:FireClient(player, buildGameStatePayload())
	pushPlayerState(player)
	DefenseUpgradeService.PushStateToPlayer(player)
	ExplorationService.PushStateToPlayer(player)
	BlackMarketService.PushToPlayer(player)
	AchievementService.OnPlayerJoined(player)
	CosmeticService.OnPlayerJoined(player)
	PowerupService.OnPlayerJoined(player)
	RewardsAndCodexService.OnPlayerJoined(player)
	task.delay(1.0, function()
		if player.Parent == Players then
			gameStateRemote:FireClient(player, buildGameStatePayload())
			pushPlayerState(player)
		end
	end)
end

local function countOwnedWeapons(p: Player): number
	local st = WeaponService.GetState(p)
	local n = 0
	for _, owned in pairs(st.OwnedWeapons) do
		if owned then n += 1 end
	end
	return n
end

local playerMunitionsApplied: { [Player]: boolean } = {}

local function onPlayerRemoving(player: Player)
	-- Persist Black Coins & Mythicals BEFORE clearing in-memory player tables!
	local savedBC = playerBlackCoins[player] or 0
	local savedMythicals = BlackMarketService.GetOwnedMythicals(player)
	DataService.UpdateProgress(player, savedBC, savedMythicals, currentWave, 0)
	DataService.RemovePlayer(player)
	RewardsAndCodexService.OnPlayerRemoving(player)

	registeredPlayers[player] = nil
	playerCoins[player] = nil
	playerBlackCoins[player] = nil
	playerArmor[player] = nil
	playerMaxArmor[player] = nil
	playerUpgradeArmorApplied[player] = nil
	playerKills[player] = nil
	playerStreakCount[player] = nil
	playerStreakExpiresAt[player] = nil
	playerBestStreak[player] = nil
	playerWaveKills[player] = nil
	playerWaveHeadshots[player] = nil
	playerWaveCoins[player] = nil
	playerWaveBC[player] = nil
	playerDowned[player] = nil
	playerSprinting[player] = nil
	playerMunitionsApplied[player] = nil
	WeaponService.RemovePlayer(player)
	UpgradeChoiceService.RemovePlayer(player)
	BlackMarketService.RemovePlayer(player)
	MilestoneService.RemovePlayer(player)
	AchievementService.RemovePlayer(player)
	CosmeticService.RemovePlayer(player)
	PowerupService.RemovePlayer(player)
end

-- Shop purchase handler
local function findShopItem(itemId: string): any
	for _, item in ipairs(GameConfig.ShopItems) do
		if item.Id == itemId then
			return item
		end
	end
	return nil
end

buyItemRemote.OnServerInvoke = function(player: Player, itemId: any)
	if typeof(itemId) ~= "string" then
		return { Success = false, Message = "Invalid item." }
	end

	local item = findShopItem(itemId)
	if not item then
		return { Success = false, Message = "Item not found." }
	end

	if playerDowned[player] then
		return { Success = false, Message = "Cannot shop while downed!" }
	end

	local coins = playerCoins[player] or 0
	local ws = WeaponService.GetState(player)

	if item.Category == "Weapon" then
		if ws.OwnedWeapons[item.Id] then
			WeaponService.EquipWeapon(player, item.Id)
			return { Success = true, Message = "Equipped " .. item.Name .. "!" }
		end
		if coins < item.Price then
			return { Success = false, Message = string.format("Need %d Coins!", item.Price) }
		end
		playerCoins[player] = coins - item.Price
		WeaponService.GrantWeapon(player, item.Id)
		AchievementService.SetMaxProgress(player, "WeaponsOwned", countOwnedWeapons(player))
		if item.Id == "AutoShotgun" or item.Id == "HeavyLMG" or item.Id == "ScarHeavy" or item.Id == "BarrettM82" then
			AchievementService.AddProgress(player, "HeavyWeaponsBought", 1)
		end
		sendFeed(string.format("%s bought %s!", player.Name, item.Name), item.Accent)
		pushPlayerState(player)
		return { Success = true, Message = "Purchased & equipped " .. item.Name .. "!" }
	end

	if item.Id == "AmmoRefill" then
		if coins < item.Price then
			return { Success = false, Message = string.format("Need %d Coins!", item.Price) }
		end
		local didRefill = WeaponService.RefillAllAmmo(player)
		if not didRefill then
			return { Success = false, Message = "All owned weapons are already full!" }
		end
		playerCoins[player] = coins - item.Price
		pushPlayerState(player)
		return { Success = true, Message = "Refilled ammo for all weapons!" }
	end

	if item.Id == "Medkit" then
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			return { Success = false, Message = "Must be alive to heal." }
		end
		if hum.Health >= hum.MaxHealth then
			return { Success = false, Message = "Health is already full!" }
		end
		if coins < item.Price then
			return { Success = false, Message = string.format("Need %d Coins!", item.Price) }
		end
		playerCoins[player] = coins - item.Price
		local mods = UpgradeChoiceService.GetPlayerModifiers(player)
		local perkB = PowerupService.GetPlayerPerkBonuses(player)
		local healMult = ((mods and mods.HealMult) or 1.0) * ((perkB and perkB.HealMult) or 1.0)
		local healAmt = math.floor((item.HealAmount or 60) * healMult + 0.5)
		hum.Health = math.min(hum.MaxHealth, hum.Health + healAmt)
		damageEffectRemote:FireClient(player, "Heal")
		pushPlayerState(player)
		return { Success = true, Message = string.format("Restored +%d HP!", healAmt) }
	end

	if item.Id == "CoreRepair" then
		if coreHP >= coreMaxHP then
			return { Success = false, Message = "Power Core is already at 100% HP!" }
		end
		if coins < item.Price then
			return { Success = false, Message = string.format("Need %d Coins!", item.Price) }
		end
		playerCoins[player] = coins - item.Price
		coreHP = math.min(coreMaxHP, coreHP + (item.RepairAmount or 250))
		updateCoreBillboard()
		broadcastGameState()
		pushPlayerState(player)
		sendFeed(string.format("%s repaired the Power Core (+%d HP)!", player.Name, item.RepairAmount or 250), item.Accent)
		return { Success = true, Message = "Power Core repaired!" }
	end

	if item.Id == "Turret" then
		if TurretService.GetCount() >= GameConfig.Match.MaxTurrets then
			return { Success = false, Message = "All 4 turret pads are deployed!" }
		end
		if coins < item.Price then
			return { Success = false, Message = string.format("Need %d Coins!", item.Price) }
		end
		local ok, msg = TurretService.PlaceTurret(player)
		if not ok then
			return { Success = false, Message = msg }
		end
		playerCoins[player] = coins - item.Price
		DefenseUpgradeService.OnTurretsChanged()
		AchievementService.SetTeamMaxProgress("TurretsDeployed", TurretService.GetCount())
		broadcastGameState()
		pushAllPlayerStates()
		sendFeed(string.format("%s deployed an Auto-Turret!", player.Name), item.Accent)
		return { Success = true, Message = msg }
	end

	if item.Id == "DamageUpgrade" then
		local maxLv = item.MaxLevel or 5
		if ws.DamageBonusLevel >= maxLv then
			return { Success = false, Message = "Damage Upgrade is already MAX level!" }
		end
		local price = item.Price + ws.DamageBonusLevel * (item.PriceStep or 90)
		if coins < price then
			return { Success = false, Message = string.format("Need %d Coins!", price) }
		end
		playerCoins[player] = coins - price
		local _, newLv = WeaponService.UpgradeDamage(player)
		pushPlayerState(player)
		sendFeed(string.format("%s upgraded Ammo to Lv.%d (+%d%% DMG)!", player.Name, newLv, newLv * 15), item.Accent)
		return { Success = true, Message = string.format("Upgraded to Level %d (+%d%% DMG)!", newLv, newLv * 15) }
	end

	return { Success = false, Message = "Unknown shop action." }
end

skipIntermissionRemote.OnServerEvent:Connect(function(player)
	if phase == "Intermission" and not skipRequested then
		skipRequested = true
		sendFeed(player.Name .. " signaled READY — starting next wave!", Color3.fromRGB(110, 240, 175))
	end
end)

startEndlessWaveRemote.OnServerEvent:Connect(function(player)
	if phase == "Exploration" and not startEndlessRequested then
		startEndlessRequested = true
		sendFeed(player.Name .. " initiated Endless Wave " .. tostring(currentWave + 1) .. "!", Color3.fromRGB(255, 186, 78))
	end
end)

-- Server-validated sprint toggle for multiplayer consistency
sprintToggleRemote.OnServerEvent:Connect(function(player, wantsSprint)
	if typeof(wantsSprint) ~= "boolean" then
		return
	end
	applyPlayerSprint(player, wantsSprint)
end)

-- Initialize Services
setupAtmosphere()
initPowerCoreVisuals()

local lastBaseAlertByZone: { [string]: number } = {}
local function notifyBaseUnderAttack(zone: string, hp: number, maxHp: number, isCore: boolean, breached: boolean)
	local now = os.clock()
	local cooldown = isCore and 3.0 or 4.5
	if not breached and (now - (lastBaseAlertByZone[zone] or 0)) < cooldown then
		return
	end
	lastBaseAlertByZone[zone] = now
	baseUnderAttackRemote:FireAllClients({
		Zone = zone,
		HP = math.max(0, math.floor(hp)),
		MaxHP = math.max(1, math.floor(maxHp)),
		IsCore = isCore,
		Breached = breached,
	})
end

ZombieService.SetBossRemote(bossStateRemote)
ZombieService.Init({
	OnZombieKilled = function(zombieType: string, killer: Player?, coinReward: number, _deathPos: Vector3, excludeFromQuota: boolean?, blackCoinReward: number?)
		if not excludeFromQuota then
			zombiesRemaining = math.max(0, zombiesRemaining - 1)
		end
		if killer and killer.Parent == Players then
			DataService.UpdateProgress(killer, playerBlackCoins[killer] or 0, BlackMarketService.GetOwnedMythicals(killer), currentWave, 1)
			AchievementService.AddProgress(killer, "Kills", 1)
			RewardsAndCodexService.RecordZombieKill(killer, zombieType)
		end
		local isBloodMoon = WorldEventService.IsBloodMoonActive()
		local isDoubleCoins = PowerupService.IsDoubleCoinsActive()
		local killerMods = (killer and killer.Parent == Players) and UpgradeChoiceService.GetPlayerModifiers(killer) or nil
		local bountyMult = 1.0 + ((killerMods and killerMods.CoinBonusMult) or 0)
		local coinMult = (isBloodMoon and 2 or 1) * (isDoubleCoins and 2 or 1) * bountyMult
		local finalCoinReward = math.max(1, math.floor(coinReward * coinMult + 0.5))
		local bcAmt = (blackCoinReward or 0) + (isBloodMoon and 1 or 0)
		local isBoss = ZombieService.IsBossType(zombieType)
		local zCfg = GameConfig.Zombies[zombieType]

		-- Spawn glowing CoD-style Field Power-Up drops on Bosses/Elites/lucky kills!
		PowerupService.MaybeSpawnDrop(_deathPos, zombieType, isBoss)

		-- Vampiric Bio-Siphon & Kill-Chain Adrenaline Rush on-kill Roguelike triggers!
		if killer and killer.Parent == Players and killerMods then
			if (killerMods.VampiricLeech or 0) > 0 then
				local kChar = killer.Character
				local kHum = kChar and kChar:FindFirstChildOfClass("Humanoid")
				if kHum and kHum.Health > 0 then
					local leechHP = 6 * killerMods.VampiricLeech
					kHum.Health = math.min(kHum.MaxHealth, kHum.Health + leechHP)
				end
				if (playerMaxArmor[killer] or 0) > 0 then
					playerArmor[killer] = math.min(playerMaxArmor[killer], (playerArmor[killer] or 0) + (4 * killerMods.VampiricLeech))
				end
			end
			if (killerMods.ArmorSiphon or 0) > 0 and (playerMaxArmor[killer] or 0) > 0 then
				playerArmor[killer] = math.min(playerMaxArmor[killer], (playerArmor[killer] or 0) + (8 * killerMods.ArmorSiphon))
			end
			if (killerMods.AdrenalineRush or 0) > 0 then
				killer:SetAttribute("AdrenalineRushUntil", os.clock() + 3.5)
				applyPlayerSprint(killer, playerSprinting[killer] == true)
			end
		end

		local streakBonusCoins = 0
		local streakBonusBC = 0
		if killer and killer.Parent == Players then
			streakBonusCoins, streakBonusBC = recordKillerStreak(killer, finalCoinReward)
			playerWaveKills[killer] = (playerWaveKills[killer] or 0) + 1
			playerWaveCoins[killer] = (playerWaveCoins[killer] or 0) + finalCoinReward + streakBonusCoins
			playerWaveBC[killer] = (playerWaveBC[killer] or 0) + bcAmt + streakBonusBC
		end

		if isBoss then
			if killer and killer.Parent == Players then
				playerCoins[killer] = (playerCoins[killer] or 0) + finalCoinReward + streakBonusCoins
				playerBlackCoins[killer] = (playerBlackCoins[killer] or 0) + streakBonusBC
				playerKills[killer] = (playerKills[killer] or 0) + 1
			end
			for _, p in ipairs(Players:GetPlayers()) do
				if bcAmt > 0 then
					playerBlackCoins[p] = (playerBlackCoins[p] or 0) + bcAmt
					if p ~= killer then
						playerWaveBC[p] = (playerWaveBC[p] or 0) + bcAmt
					end
				end
				pushPlayerState(p)
			end
			local bossName = string.upper((zCfg and zCfg.Name) or zombieType)
			sendFeed(string.format("BOSS DEFEATED: %s! +%d Black Coins | +%d Coins!", bossName, bcAmt, finalCoinReward), (zCfg and zCfg.AccentColor) or Color3.fromRGB(225, 130, 255))
		else
			if killer and killer.Parent == Players then
				playerCoins[killer] = (playerCoins[killer] or 0) + finalCoinReward + streakBonusCoins
				playerKills[killer] = (playerKills[killer] or 0) + 1
				local totalKillerBC = bcAmt + streakBonusBC
				if totalKillerBC > 0 then
					playerBlackCoins[killer] = (playerBlackCoins[killer] or 0) + totalKillerBC
				end
				pushPlayerState(killer)
			end
			if zombieType == "Elite" then
				sendFeed("ELITE APEX RAVAGER SLAIN! +" .. tostring(finalCoinReward) .. " Coins!", Color3.fromRGB(255, 118, 138))
			elseif zombieType == "Mutant" then
				sendFeed("BONE-PLATE CHARGER SLAIN! +" .. tostring(bcAmt) .. " Black Coins!", Color3.fromRGB(255, 194, 68))
			end
		end
		broadcastGameState()
	end,

	OnCoreDamaged = function(amount: number, _attackerName: string)
		if phase ~= "Wave" then
			return
		end
		local dmgMult = DefenseUpgradeService.GetCoreDamageMultiplier()
		local teamMods = UpgradeChoiceService.GetTeamBaseModifiers()
		local aegisMult = 1.0 - math.min(0.50, (teamMods and teamMods.CoreDRBonus) or 0)
		local reducedAmount = math.max(1, amount * dmgMult * aegisMult)
		coreHP = math.max(0, coreHP - reducedAmount)
		coreFlashUntil = os.clock() + 0.16
		updateCoreBillboard()
		broadcastGameState()
		notifyBaseUnderAttack("Power Core", coreHP, coreMaxHP, true, coreHP <= 0)
	end,

	ApplyPlayerDamage = function(player: Player, amount: number)
		-- Pre-absorption damage pipeline: Guardian Shield -> DR -> Armor -> Health!
		-- Prevents lethal hits from killing a low-HP survivor before Shield or Armor absorbs them.
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 or amount <= 0 then
			return
		end
		if BlackMarketService.IsPlayerShieldImmune(player) then
			return
		end

		local mods = UpgradeChoiceService.GetPlayerModifiers(player)
		local _, bmDr = BlackMarketService.GetPassiveBonuses(player)
		local perkBonuses = PowerupService.GetPlayerPerkBonuses(player)
		local aegisDr = PowerupService.IsTeamAegisActive() and 0.45 or 0
		local dr = math.min(0.82, ((mods and mods.IncomingDR) or 0) + bmDr + ((perkBonuses and perkBonuses.IncomingDR) or 0) + aegisDr)
		local afterDr = math.max(0, amount * (1 - dr))

		local curArmor = playerArmor[player] or 0
		local absorbed = 0
		if curArmor > 0 and afterDr > 0 then
			absorbed = math.min(curArmor, afterDr)
			playerArmor[player] = math.max(0, curArmor - absorbed)
			pushPlayerState(player)
		end

		local hpDamage = math.max(0, afterDr - absorbed)
		if hpDamage > 0 then
			-- Round 5 Mythical: ValkyrieProtocol cheat-death shockwave (once per wave!)
			if hpDamage >= hum.Health and mods and (mods.ValkyrieProtocol or 0) > 0
				and (player:GetAttribute("ValkyrieUsedWave") or -1) ~= currentWave
			then
				player:SetAttribute("ValkyrieUsedWave", currentWave)
				hum.Health = math.max(1, math.floor(hum.MaxHealth * 0.60))
				damageEffectRemote:FireClient(player, "Heal")
				local rootP = char:FindFirstChild("HumanoidRootPart")
				if rootP and rootP:IsA("BasePart") then
					for _, zm in ipairs(ZombieService.GetActiveModels()) do
						local zr = zm.PrimaryPart or zm:FindFirstChild("HumanoidRootPart")
						if zr and zr:IsA("BasePart") and (zr.Position - rootP.Position).Magnitude <= 18 then
							ZombieService.DamageZombie(zm, 300, player, true)
						end
					end
					local ring = Instance.new("Part")
					ring.Name = "ValkyrieSecondWindRing"
					ring.Shape = Enum.PartType.Cylinder
					ring.Anchored = true; ring.CanCollide = false; ring.CanQuery = false
					ring.Material = Enum.Material.Neon
					ring.Color = Color3.fromRGB(255, 214, 72)
					ring.Transparency = 0.15
					ring.Size = Vector3.new(0.45, 4, 4)
					ring.CFrame = CFrame.new(rootP.Position) * CFrame.Angles(0, 0, math.rad(90))
					ring.Parent = getVfxParent()
					TweenService:Create(ring, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = Vector3.new(0.2, 38, 38),
						Transparency = 1,
					}):Play()
					task.delay(0.6, function() if ring.Parent then ring:Destroy() end end)
				end
				sendFeed(player.Name .. " triggered VALKYRIE SECOND WIND! (60% HP Restored + Shockwave)", Color3.fromRGB(255, 214, 72))
				return
			end
			hum:TakeDamage(hpDamage)
		end
		damageEffectRemote:FireClient(player, "Hit")
	end,

	OnPlayerDamaged = function(player: Player, _amount: number)
		damageEffectRemote:FireClient(player, "Hit")
	end,
})

WeaponService.SetUpgradeService(UpgradeChoiceService)
UpgradeChoiceService.Init(remotesFolder, ZombieService, TurretService, WeaponService, {
	OnPlayerStatsUpdated = function(player: Player, mods: any)
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
			local targetMaxHP = 100 + (mods.MaxHPBonus or 0)
			if targetMaxHP > hum.MaxHealth then
				local gain = targetMaxHP - hum.MaxHealth
				hum.MaxHealth = targetMaxHP
				hum.Health = math.min(hum.MaxHealth, hum.Health + gain)
			end
			applyPlayerSprint(player, playerSprinting[player] == true)
		end
		-- Additively apply only the NEW KevlarPlating armor delta so Black Market / Milestone armor is never clobbered!
		local totalUpgradeAr = (mods.MaxArmorBonus or 0)
		local alreadyApplied = playerUpgradeArmorApplied[player] or 0
		local deltaAr = totalUpgradeAr - alreadyApplied
		if deltaAr > 0 then
			playerUpgradeArmorApplied[player] = totalUpgradeAr
			playerMaxArmor[player] = (playerMaxArmor[player] or 0) + deltaAr
			playerArmor[player] = math.min(playerMaxArmor[player], (playerArmor[player] or 0) + deltaAr)
		end
		pushPlayerState(player)
	end,
	AddPlayerCurrency = function(player: Player, coins: number, blackCoins: number)
		playerCoins[player] = (playerCoins[player] or 0) + coins
		playerBlackCoins[player] = (playerBlackCoins[player] or 0) + blackCoins
		pushPlayerState(player)
	end,
	BoostPowerCoreMaxHP = function(bonusHP: number)
		coreMaxHP += bonusHP
		coreHP = math.min(coreMaxHP, coreHP + bonusHP)
		updateCoreBillboard()
		broadcastGameState()
	end,
	HealPlayer = function(player: Player, amount: number)
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
			hum.Health = math.min(hum.MaxHealth, hum.Health + amount)
			damageEffectRemote:FireClient(player, "Heal")
		end
	end,
	RegenPlayerArmor = function(player: Player, amount: number)
		local maxAr = playerMaxArmor[player] or 0
		if maxAr <= 0 then return end
		local curAr = playerArmor[player] or 0
		if curAr < maxAr then
			playerArmor[player] = math.min(maxAr, curAr + amount)
			pushPlayerState(player)
		end
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
})

DataService.Init(remotesFolder)
AchievementService.Init(remotesFolder, DataService, {
	GrantReward = function(p: Player, coins: number, blackCoins: number)
		playerCoins[p] = (playerCoins[p] or 0) + coins
		playerBlackCoins[p] = (playerBlackCoins[p] or 0) + blackCoins
		pushPlayerState(p)
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
})

MilestoneService.Init(remotesFolder, {
	GrantRewards = function(p: Player, coins: number, blackCoins: number, armorBonus: number, freeItem: string?)
		playerCoins[p] = (playerCoins[p] or 0) + coins
		playerBlackCoins[p] = (playerBlackCoins[p] or 0) + blackCoins
		if armorBonus > 0 then
			playerMaxArmor[p] = (playerMaxArmor[p] or 0) + armorBonus
			playerArmor[p] = math.min(playerMaxArmor[p], (playerArmor[p] or 0) + armorBonus)
		end
		if freeItem then
			BlackMarketService.GrantSurvivalItem(p, freeItem)
		end
		pushPlayerState(p)
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
})

local bmOpenRemote = remotesFolder:WaitForChild("BlackMarketOpen") :: RemoteEvent
WorldEventService.Init(remotesFolder, ZombieService, {
	AddTeamCurrency = function(coins: number, bc: number)
		for _, p in ipairs(Players:GetPlayers()) do
			playerCoins[p] = (playerCoins[p] or 0) + coins
			playerBlackCoins[p] = (playerBlackCoins[p] or 0) + bc
			pushPlayerState(p)
		end
	end,
	AddPlayerCurrency = function(p: Player, coins: number, bc: number)
		playerCoins[p] = (playerCoins[p] or 0) + coins
		playerBlackCoins[p] = (playerBlackCoins[p] or 0) + bc
		pushPlayerState(p)
	end,
	HealPlayer = function(p: Player, amount: number)
		local ch = p.Character
		local hm = ch and ch:FindFirstChildOfClass("Humanoid")
		if hm and hm.Health > 0 then
			local mods = UpgradeChoiceService.GetPlayerModifiers(p)
			local perkB = PowerupService.GetPlayerPerkBonuses(p)
			local eff = math.floor(amount * ((mods and mods.HealMult) or 1.0) * ((perkB and perkB.HealMult) or 1.0) + 0.5)
			hm.Health = math.min(hm.MaxHealth, hm.Health + eff)
			damageEffectRemote:FireClient(p, "Heal")
		end
	end,
	AddPlayerArmor = function(p: Player, maxB: number, refill: number)
		local curMax = (playerMaxArmor[p] or 0) + maxB
		if refill > 0 and curMax < refill then
			curMax = refill
		end
		playerMaxArmor[p] = curMax
		playerArmor[p] = math.min(curMax, (playerArmor[p] or 0) + refill)
		pushPlayerState(p)
	end,
	RefillPlayerAmmo = function(p: Player)
		WeaponService.RefillAllAmmo(p)
	end,
	OpenBlackMarketUI = function(p: Player)
		bmOpenRemote:FireClient(p, { Open = true })
	end,
	SetTempMerchantOpen = function(open: boolean)
		BlackMarketService.SetTempMerchantOpen(open)
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
	OnEventTriggered = function(_eventId: string)
		for _, p in ipairs(Players:GetPlayers()) do
			AchievementService.AddProgress(p, "WorldEventsTriggered", 1)
		end
	end,
	HealPowerCore = function(amount: number)
		coreHP = math.min(coreMaxHP, coreHP + amount)
		updateCoreBillboard()
		broadcastGameState()
	end,
})

BaseEvolutionService.Init(remotesFolder, ZombieService, {
	GetPlayerCoins = function(p: Player): number
		return playerCoins[p] or 0
	end,
	SpendPlayerCoins = function(p: Player, amount: number): boolean
		local c = playerCoins[p] or 0
		if c < amount then return false end
		playerCoins[p] = c - amount
		pushPlayerState(p)
		return true
	end,
	GetCurrentWave = function(): number
		return math.max(1, currentWave)
	end,
	BoostCoreMaxHP = function(bonusHP: number)
		coreMaxHP += bonusHP
		coreHP = math.min(coreMaxHP, coreHP + bonusHP)
		updateCoreBillboard()
		broadcastGameState()
	end,
	HealPlayer = function(p: Player, amount: number)
		local ch = p.Character
		local hm = ch and ch:FindFirstChildOfClass("Humanoid")
		if hm and hm.Health > 0 then
			local mods = UpgradeChoiceService.GetPlayerModifiers(p)
			local perkB = PowerupService.GetPlayerPerkBonuses(p)
			local eff = math.floor(amount * ((mods and mods.HealMult) or 1.0) * ((perkB and perkB.HealMult) or 1.0) + 0.5)
			hm.Health = math.min(hm.MaxHealth, hm.Health + eff)
			damageEffectRemote:FireClient(p, "Heal")
		end
	end,
	RefillPlayerAmmo = function(p: Player, frac: number): number
		return WeaponService.AddReserveAmmo(p, frac)
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
	OnFortressEvolved = function(newLevel: number)
		AchievementService.SetTeamMaxProgress("FortressLevel", newLevel)
	end,
}, 78.0)
BaseExpansionService.SetEvolutionService(BaseEvolutionService)

BlackMarketService.Init(remotesFolder, WeaponService, ZombieService, {
	GetPlayerBlackCoins = function(p: Player): number
		return playerBlackCoins[p] or 0
	end,
	SpendPlayerBlackCoins = function(p: Player, amount: number): boolean
		local bc = playerBlackCoins[p] or 0
		if bc < amount then return false end
		playerBlackCoins[p] = bc - amount
		pushPlayerState(p)
		return true
	end,
	HealPlayer = function(p: Player, amount: number)
		local ch = p.Character
		local hm = ch and ch:FindFirstChildOfClass("Humanoid")
		if hm and hm.Health > 0 then
			local mods = UpgradeChoiceService.GetPlayerModifiers(p)
			local perkB = PowerupService.GetPlayerPerkBonuses(p)
			local eff = math.floor(amount * ((mods and mods.HealMult) or 1.0) * ((perkB and perkB.HealMult) or 1.0) + 0.5)
			hm.Health = math.min(hm.MaxHealth, hm.Health + eff)
			damageEffectRemote:FireClient(p, "Heal")
		end
	end,
	AddPlayerArmor = function(p: Player, maxBonus: number, refillAmt: number)
		local curMax = (playerMaxArmor[p] or 0) + maxBonus
		if refillAmt > 0 and curMax < refillAmt then
			curMax = refillAmt
		end
		playerMaxArmor[p] = curMax
		playerArmor[p] = math.min(curMax, (playerArmor[p] or 0) + refillAmt)
		pushPlayerState(p)
	end,
	HealPowerCore = function(amount: number)
		coreHP = math.min(coreMaxHP, coreHP + amount)
		updateCoreBillboard()
		broadcastGameState()
	end,
	OnGearUpdated = function(p: Player)
		applyPlayerSprint(p, playerSprinting[p] == true)
		pushPlayerState(p)
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
	OnMythicalPurchased = function(p: Player, _weaponId: string)
		AchievementService.AddProgress(p, "MythicalsBought", 1)
		AchievementService.SetMaxProgress(p, "WeaponsOwned", countOwnedWeapons(p))
	end,
})

WeaponService.Init(ZombieService, remotesFolder, pushPlayerState)
WeaponService.SetPowerupService(PowerupService)
CosmeticService.Init(remotesFolder, DataService, WeaponService, {
	GetPlayerCoins = function(p: Player): number
		return playerCoins[p] or 0
	end,
	SpendPlayerCoins = function(p: Player, amount: number): boolean
		local c = playerCoins[p] or 0
		if c < amount then return false end
		playerCoins[p] = c - amount
		pushPlayerState(p)
		return true
	end,
	GetPlayerBlackCoins = function(p: Player): number
		return playerBlackCoins[p] or 0
	end,
	SpendPlayerBlackCoins = function(p: Player, amount: number): boolean
		local bc = playerBlackCoins[p] or 0
		if bc < amount then return false end
		playerBlackCoins[p] = bc - amount
		pushPlayerState(p)
		return true
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
	OnCosmeticUnlocked = function(p: Player, totalUnlocked: number)
		AchievementService.SetMaxProgress(p, "CosmeticsUnlocked", totalUnlocked)
	end,
})
PowerupService.Init(remotesFolder, {
	GetPlayerCoins = function(p: Player): number
		return playerCoins[p] or 0
	end,
	SpendPlayerCoins = function(p: Player, amount: number): boolean
		local c = playerCoins[p] or 0
		if c < amount then return false end
		playerCoins[p] = c - amount
		pushPlayerState(p)
		return true
	end,
	IsPlayerDowned = function(p: Player): boolean
		return playerDowned[p] == true
	end,
	OnPlayerPerkUpdated = function(p: Player)
		local ch = p.Character
		local hm = ch and ch:FindFirstChildOfClass("Humanoid")
		local mods = UpgradeChoiceService.GetPlayerModifiers(p)
		local perks = PowerupService.GetPlayerPerkBonuses(p)
		if hm and hm.Health > 0 then
			local targetMax = 100 + ((mods and mods.MaxHPBonus) or 0) + (perks and perks.MaxHPBonus or 0)
			if targetMax > hm.MaxHealth then
				local gain = targetMax - hm.MaxHealth
				hm.MaxHealth = targetMax
				hm.Health = math.min(hm.MaxHealth, hm.Health + gain)
			end
		end
		if perks and (perks.MaxArmorBonus or 0) > 0 then
			local minArmor = (perks.MaxArmorBonus or 0) + ((mods and mods.MaxArmorBonus) or 0)
			if (playerMaxArmor[p] or 0) < minArmor then
				playerMaxArmor[p] = minArmor
			end
			playerArmor[p] = playerMaxArmor[p]
		end
		if perks and ((perks.MagMult or 1.0) > 1.0 or (perks.AmmoCapMult or 1.0) > 1.0) and not playerMunitionsApplied[p] then
			playerMunitionsApplied[p] = true
			WeaponService.OnAmmoModsUpdated(p)
		end
		applyPlayerSprint(p, playerSprinting[p] == true)
		pushPlayerState(p)
	end,
	RefillAllTeamAmmo = function()
		for _, p in ipairs(Players:GetPlayers()) do
			WeaponService.RefillAllAmmo(p)
		end
	end,
	HealPowerCore = function(amount: number)
		coreHP = math.min(coreMaxHP, coreHP + amount)
		updateCoreBillboard()
		broadcastGameState()
	end,
	GrantTeamAegisArmor = function(amount: number)
		for _, p in ipairs(Players:GetPlayers()) do
			local newMax = math.max(playerMaxArmor[p] or 0, amount)
			playerMaxArmor[p] = newMax
			playerArmor[p] = math.min(newMax, (playerArmor[p] or 0) + amount)
			pushPlayerState(p)
		end
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
	OnPowerupCollected = function(p: Player, _pid: string)
		AchievementService.AddProgress(p, "PowerupsCollected", 1)
	end,
	OnPerkCountChanged = function(p: Player, perkCount: number)
		AchievementService.SetMaxProgress(p, "PerksOwned", perkCount)
	end,
	OnTacticalNuke = function(activator: Player)
		for _, zm in ipairs(ZombieService.GetActiveModels()) do
			if zm.Parent then
				local dmg = (zm:GetAttribute("IsBoss") == true) and 1200 or 999999
				ZombieService.DamageZombie(zm, dmg, activator, false)
			end
		end
		for _, p in ipairs(Players:GetPlayers()) do
			playerCoins[p] = (playerCoins[p] or 0) + 400
			pushPlayerState(p)
		end
	end,
	OnBlackCoinRush = function(_activator: Player, amount: number)
		for _, p in ipairs(Players:GetPlayers()) do
			playerBlackCoins[p] = (playerBlackCoins[p] or 0) + amount
			pushPlayerState(p)
		end
	end,
	OnCryoFreezeField = function(_activator: Player, duration: number)
		for _, zm in ipairs(ZombieService.GetActiveModels()) do
			if zm.Parent then
				local zHum = zm:FindFirstChildOfClass("Humanoid")
				if zHum and zHum.Health > 0 and zm:GetAttribute("CryoChilled") ~= true then
					local origSpd = zHum.WalkSpeed
					zHum.WalkSpeed = math.max(3.0, origSpd * 0.45)
					zm:SetAttribute("CryoChilled", true)
					local hl = Instance.new("Highlight")
					hl.Name = "CryoFieldHL"
					hl.FillColor = Color3.fromRGB(92, 232, 255)
					hl.FillTransparency = 0.48
					hl.OutlineColor = Color3.fromRGB(206, 252, 255)
					hl.Parent = zm
					task.delay(duration, function()
						if hl.Parent then hl:Destroy() end
						if zm.Parent then
							zm:SetAttribute("CryoChilled", false)
							if zHum.Parent and zHum.Health > 0 then
								zHum.WalkSpeed = origSpd
							end
						end
					end)
				end
			end
		end
	end,
})
RewardsAndCodexService.Init(remotesFolder, {
	GrantCoins = function(p: Player, amount: number)
		playerCoins[p] = (playerCoins[p] or 0) + amount
		pushPlayerState(p)
	end,
	GrantBlackCoins = function(p: Player, amount: number)
		playerBlackCoins[p] = (playerBlackCoins[p] or 0) + amount
		DataService.UpdateProgress(p, playerBlackCoins[p], BlackMarketService.GetOwnedMythicals(p), currentWave, 0)
		pushPlayerState(p)
	end,
	GrantArmor = function(p: Player, amount: number)
		playerMaxArmor[p] = math.max(playerMaxArmor[p] or 0, amount)
		playerArmor[p] = math.min(playerMaxArmor[p], (playerArmor[p] or 0) + amount)
		pushPlayerState(p)
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
	OnCodexDiscovered = function(p: Player, discoveredCount: number)
		AchievementService.SetMaxProgress(p, "CodexDiscovered", discoveredCount)
	end,
	OnGiftClaimed = function(p: Player, claimedCount: number)
		AchievementService.SetMaxProgress(p, "GiftsClaimed", claimedCount)
	end,
})
WeaponService.SetOnHeadshotKill(function(player: Player)
	playerWaveHeadshots[player] = (playerWaveHeadshots[player] or 0) + 1
	AchievementService.AddProgress(player, "Headshots", 1)
end)
TurretService.Init(ZombieService, remotesFolder)
BaseExpansionService.Init(TurretService)
DefenseUpgradeService.Init(remotesFolder, BaseExpansionService, ZombieService, {
	GetCurrentWave = function(): number
		return math.max(1, currentWave)
	end,
	GetPlayerCoins = function(p: Player): number
		return playerCoins[p] or 0
	end,
	DeductPlayerCoins = function(p: Player, amount: number): boolean
		local cur = playerCoins[p] or 0
		if amount < 0 or cur < amount then
			return false
		end
		playerCoins[p] = cur - amount
		pushPlayerState(p)
		return true
	end,
	IsPlayerDowned = function(p: Player): boolean
		return playerDowned[p] == true
	end,
	GetCoreHealth = function(): (number, number)
		return coreHP, coreMaxHP
	end,
	SetCoreHealth = function(newHP: number, newMaxHP: number)
		coreMaxHP = math.max(1, newMaxHP)
		coreHP = math.clamp(newHP, 0, coreMaxHP)
		updateCoreBillboard()
		broadcastGameState()
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
	OnBaseUnderAttack = function(zone: string, hp: number, maxHp: number, breached: boolean)
		notifyBaseUnderAttack(zone, hp, maxHp, false, breached)
	end,
	OnBarricadeUpgraded = function(newLevel: number)
		AchievementService.SetTeamMaxProgress("BarricadeLevel", newLevel)
	end,
	OnTurretUpgraded = function(newLevel: number)
		AchievementService.SetTeamMaxProgress("TurretMaxLevel", newLevel)
	end,
})
BaseExpansionService.SetDefenseService(DefenseUpgradeService)
ZombieService.SetDefenseService(DefenseUpgradeService)
DefenseUpgradeService.SetTurretService(TurretService)

ExplorationService.Init(remotesFolder, BaseExpansionService, DefenseUpgradeService, ZombieService)
BaseExpansionService.SetExplorationService(ExplorationService)
LootService.Init(remotesFolder, ExplorationService, WeaponService, {
	AddPlayerCoins = function(p: Player, amount: number)
		if p.Parent == Players and amount > 0 then
			playerCoins[p] = (playerCoins[p] or 0) + amount
			pushPlayerState(p)
		end
	end,
	AddPlayerBlackCoins = function(p: Player, amount: number)
		if p.Parent == Players and amount > 0 then
			playerBlackCoins[p] = (playerBlackCoins[p] or 0) + amount
			pushPlayerState(p)
		end
	end,
	HealPowerCore = function(amount: number)
		if amount > 0 then
			coreHP = math.min(coreMaxHP, coreHP + amount)
			updateCoreBillboard()
			broadcastGameState()
		end
	end,
	IsPlayerDowned = function(p: Player): boolean
		return playerDowned[p] == true
	end,
	NotifyFeed = function(text: string, color: Color3?)
		sendFeed(text, color)
	end,
	SendHealEffect = function(p: Player)
		damageEffectRemote:FireClient(p, "Heal")
	end,
	OnLootOpened = function(p: Player)
		AchievementService.AddProgress(p, "LootOpened", 1)
	end,
	OnVaultUnlocked = function(p: Player)
		AchievementService.AddProgress(p, "VaultsUnlocked", 1)
	end,
})

-- Animate the Power Core with level-distinct colors, pulse, orbiting gyroscope rings & shards
RunService.Heartbeat:Connect(function()
	if not corePart or not corePart.Parent then
		return
	end
	local t = os.clock()
	local liveColor = DefenseUpgradeService.StepCoreAnimation(
		corePart,
		coreLight,
		coreBaseY,
		t,
		coreFlashUntil,
		coreHP,
		coreMaxHP
	)
	if coreBillboardLabel and liveColor then
		coreBillboardLabel.TextColor3 = liveColor
	end
end)

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, p)
end

-- Reset everything for a clean new match
local function resetMatch()
	ZombieService.ClearAll()
	TurretService.ClearAll()
	BaseExpansionService.Reset()
	coreMaxHP = GameConfig.Match.CoreMaxHP
	coreHP = coreMaxHP
	DefenseUpgradeService.Reset()
	ExplorationService.Reset()
	LootService.Reset()
	UpgradeChoiceService.ResetAll()
	BaseEvolutionService.Reset(78.0)
	BlackMarketService.ResetMatch()
	MilestoneService.Reset()
	WorldEventService.ClearEventObjects()
	PowerupService.ResetMatch()
	table.clear(playerMunitionsApplied)
	lastExpansionNotice = ""
	lastStageId = 0
	Workspace:SetAttribute("ApocalypseStage", 1)
	currentWave = 0
	coreHP = coreMaxHP
	zombiesRemaining = 0
	skipRequested = false
	startEndlessRequested = false
	updateCoreBillboard()

	for _, player in ipairs(Players:GetPlayers()) do
		playerCoins[player] = GameConfig.Match.StartingCoins
		playerKills[player] = 0
		playerStreakCount[player] = 0
		playerStreakExpiresAt[player] = 0
		playerBestStreak[player] = 0
		playerWaveKills[player] = 0
		playerWaveHeadshots[player] = 0
		playerWaveCoins[player] = 0
		playerWaveBC[player] = 0
		playerDowned[player] = false
		playerUpgradeArmorApplied[player] = 0
		local persistArmor = BlackMarketService.GetStartingArmorBonus(player)
		playerMaxArmor[player] = persistArmor
		playerArmor[player] = persistArmor
		WeaponService.ResetPlayer(player)
		local prof = DataService.GetProfile(player)
		if prof and prof.OwnedMythicals and #prof.OwnedMythicals > 0 then
			BlackMarketService.GrantPersistentMythicals(player, prof.OwnedMythicals)
		end
		spawnPlayerCharacter(player)
	end
	pushAllPlayerStates()
end

-- Wait helper that ticks timer smoothly every second
local function runCountdown(seconds: number, allowSkip: boolean)
	phaseTimer = seconds
	skipRequested = false
	while phaseTimer > 0 do
		if allowSkip and skipRequested then
			break
		end
		if #Players:GetPlayers() == 0 then
			break
		end
		broadcastGameState()
		task.wait(1)
		phaseTimer -= 1
	end
	phaseTimer = 0
end

-- Main Match Loop
task.spawn(function()
	while true do
		-- Wait until at least one survivor is present
		if #Players:GetPlayers() == 0 then
			phase = "Waiting"
			bannerText = "WAITING FOR SURVIVORS..."
			bannerColor = Color3.fromRGB(140, 175, 220)
			broadcastGameState()
			task.wait(1)
			continue
		end

		-- Fresh match initialization
		resetMatch()

		-- Ensure at least one character has finished spawning before Wave 1 countdown finishes
		phase = "Starting"
		bannerText = "DEFEND THE POWER CORE! WAVE 1 INCOMING..."
		bannerColor = Color3.fromRGB(90, 225, 255)
		runCountdown(GameConfig.Match.InitialCountdown, false)

		local matchLost = false
		local lossReason = ""

		while not matchLost and #Players:GetPlayers() > 0 do
			currentWave += 1
			phase = "Wave"
			waveStartClock = os.clock()
			for _, p in ipairs(Players:GetPlayers()) do
				playerWaveKills[p] = 0
				playerWaveHeadshots[p] = 0
				playerWaveCoins[p] = 0
				playerWaveBC[p] = 0
			end
			DefenseUpgradeService.OnWaveChanged()
			local waveDiff = GameConfig.GetWaveDifficulty(currentWave)
			local stageInfo = GameConfig.GetApocalypseStage(currentWave)
			if stageInfo.Id ~= lastStageId then
				lastStageId = stageInfo.Id
				Workspace:SetAttribute("ApocalypseStage", stageInfo.Id)
				sendFeed(string.format("STAGE %d: %s (%s)", stageInfo.Id, stageInfo.Name, stageInfo.WaveRange), stageInfo.AccentColor)
			end
			local queue = GameConfig.BuildWaveQueue(currentWave, #Players:GetPlayers())
			zombiesRemaining = #queue

			local isBossWave = (waveDiff.BossType ~= nil)
			BaseEvolutionService.SetBossAlert(isBossWave or (stageInfo.Id >= 4))
			WorldEventService.MaybeTriggerWaveEvent(currentWave)
			if isBossWave then
				local bCfg = GameConfig.Zombies[waveDiff.BossType]
				bannerText = string.format("WAVE %d (%s) — BOSS: %s!", currentWave, waveDiff.TierLabel, string.upper((bCfg and bCfg.Name) or "BOSS"))
				bannerColor = (bCfg and bCfg.AccentColor) or Color3.fromRGB(215, 95, 255)
				sendFeed(waveDiff.ThreatAlert, waveDiff.ThreatColor)
			else
				bannerText = string.format("WAVE %d (%s) — %d HOSTILES!", currentWave, waveDiff.TierLabel, #queue)
				bannerColor = waveDiff.ThreatColor or Color3.fromRGB(255, 115, 90)
				if waveDiff.ThreatAlert and waveDiff.ThreatAlert ~= "" then
					sendFeed(waveDiff.ThreatAlert, waveDiff.ThreatColor)
				end
			end
			broadcastGameState()
			pushAllPlayerStates()

			local spawnIndex = 1
			local spawnInterval = waveDiff.SpawnInterval
			local maxActive = waveDiff.MaxActive or 24
			local lastSpawnAt = 0

			-- Active wave combat loop
			while true do
				if #Players:GetPlayers() == 0 then
					matchLost = true
					lossReason = "No survivors remaining."
					break
				end

				if coreHP <= 0 then
					matchLost = true
					lossReason = "POWER CORE DESTROYED!"
					break
				end

				if countAlivePlayers() == 0 then
					matchLost = true
					lossReason = "ALL SURVIVORS FALLEN!"
					break
				end

				-- Spawn next zombie in queue (cap simultaneous active zombies dynamically per wave for smooth FPS)
				local now = os.clock()
				if spawnIndex <= #queue and ZombieService.GetAliveCount() < maxActive and (now - lastSpawnAt) >= spawnInterval then
					lastSpawnAt = now
					ZombieService.SpawnZombie(queue[spawnIndex], currentWave)
					spawnIndex += 1
				end

				-- Wave complete check
				if spawnIndex > #queue and ZombieService.GetAliveCount() == 0 then
					zombiesRemaining = 0
					break
				end

				task.wait(0.25)
			end

			if matchLost then
				break
			end

			-- Wave Cleared rewards & revives (progressive wave clear Coins + Black Coins!)
			BlackMarketService.OnWaveCleared()
			MilestoneService.OnWaveCleared(currentWave)
			AchievementService.SetTeamMaxProgress("WaveCleared", currentWave)
			if currentWave >= (GameConfig.BlackMarket.UnlockWave or 10) and not BlackMarketService.IsUnlocked() then
				BlackMarketService.UnlockBlackMarket()
			end
			local waveBonus = GameConfig.GetWaveClearBonus(currentWave)
			local waveBC = waveDiff.BlackCoinBonus or 2
			local teamMods = UpgradeChoiceService.GetTeamBaseModifiers()
			local coreWaveHeal = GameConfig.Match.CoreWaveRegen + DefenseUpgradeService.GetCoreBonusWaveRegen() + (teamMods.CoreRegenBonus or 0)
			coreHP = math.min(coreMaxHP, coreHP + coreWaveHeal)
			updateCoreBillboard()

			for _, player in ipairs(Players:GetPlayers()) do
				playerCoins[player] = (playerCoins[player] or 0) + waveBonus
				playerBlackCoins[player] = (playerBlackCoins[player] or 0) + waveBC
				DataService.UpdateProgress(player, playerBlackCoins[player], BlackMarketService.GetOwnedMythicals(player), currentWave, 0)
				if (playerMaxArmor[player] or 0) > 0 then
					playerArmor[player] = math.min(playerMaxArmor[player], (playerArmor[player] or 0) + math.floor(playerMaxArmor[player] * 0.35))
				end
				WeaponService.RefillAllAmmo(player)
				if playerDowned[player] or not player.Character then
					spawnPlayerCharacter(player)
				else
					local hum = player.Character:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 then
						local pMods = UpgradeChoiceService.GetPlayerModifiers(player)
						local stacks = UpgradeChoiceService.GetPlayerStacks(player)
						local medicStacks = stacks and stacks.CombatMedic or 0
						local waveHeal = math.floor((25 + medicStacks * 12) * ((pMods and pMods.HealMult) or 1.0) + 0.5)
						hum.Health = math.min(hum.MaxHealth, hum.Health + waveHeal)
					end
				end
				pushPlayerState(player)
			end

			local nextDiff = GameConfig.GetWaveDifficulty(currentWave + 1)
			local nextBossCfg = nextDiff.BossType and GameConfig.Zombies[nextDiff.BossType] or nil
			local waveDurSec = math.max(1, math.floor(os.clock() - waveStartClock + 0.5))
			for _, p in ipairs(Players:GetPlayers()) do
				waveDebriefRemote:FireClient(p, {
					Wave = currentWave,
					Kills = playerWaveKills[p] or 0,
					Headshots = playerWaveHeadshots[p] or 0,
					CoinsEarned = (playerWaveCoins[p] or 0) + waveBonus,
					BCEarned = (playerWaveBC[p] or 0) + waveBC,
					BestStreak = playerBestStreak[p] or 0,
					DurationSec = waveDurSec,
					CoreHP = math.floor(coreHP),
					CoreMaxHP = coreMaxHP,
					NextWave = currentWave + 1,
					NextTier = nextDiff.TierLabel,
					NextBossName = nextBossCfg and nextBossCfg.Name or "",
				})
			end
			sendFeed(
				string.format("WAVE %d CLEARED! +%d Coins | +%d BC | Core +%d HP — Next: %s", currentWave, waveBonus, waveBC, coreWaveHeal, nextDiff.TierLabel),
				Color3.fromRGB(95, 245, 145)
			)

			-- Campaign Victory celebration upon clearing Wave 20 before continuing into Endless Mode (Wave 21+)!
			if currentWave == 20 then
				BaseEvolutionService.ActivateWave20Crown()
				for _, p in ipairs(Players:GetPlayers()) do
					playerBlackCoins[p] = (playerBlackCoins[p] or 0) + 150
					pushPlayerState(p)
				end
				sendFeed("CAMPAIGN VICTORY! THE APOCALYPSE TITAN HAS FALLEN! +150 BLACK COINS — ENTERING STAGE 5: EXTINCTION PROTOCOL (WAVES 21-25)!", Color3.fromRGB(255, 206, 56))
			elseif currentWave == 25 then
				for _, p in ipairs(Players:GetPlayers()) do
					playerBlackCoins[p] = (playerBlackCoins[p] or 0) + 250
					pushPlayerState(p)
				end
				sendFeed("EXTINCTION PROTOCOL CONQUERED! THE OMEGA OVERLORD HAS FALLEN! +250 BLACK COINS — ENTERING STAGE 6: SINGULARITY ENDGAME (WAVES 26-30)!", Color3.fromRGB(204, 86, 255))
			elseif currentWave == 30 then
				for _, p in ipairs(Players:GetPlayers()) do
					playerBlackCoins[p] = (playerBlackCoins[p] or 0) + 400
					pushPlayerState(p)
				end
				sendFeed("SINGULARITY ENDGAME CONQUERED! THE SINGULARITY EMPEROR HAS FALLEN! +400 BLACK COINS — ENTERING INFINITE ASCENDED ENDLESS MODE!", Color3.fromRGB(255, 206, 56))
			end

			-- Trigger progressive Base Expansion on wave completion (Wave 2->25%, 3->50%, 4->75%, 5->100%)
			local didExpand, _expStage, _expPct, expMessage = BaseExpansionService.OnWaveCompleted(currentWave)
			if didExpand and expMessage then
				lastExpansionNotice = expMessage
				sendFeed(expMessage, Color3.fromRGB(115, 215, 245))
			end

			-- Every 2 cleared waves (Waves 2, 4, 6, 8, 10...), pause progression for 3-Card Roguelike Upgrade Draft!
			local everyN = (GameConfig.RoguelikeUpgrades and GameConfig.RoguelikeUpgrades.EveryNWaves) or 2
			if currentWave % everyN == 0 and #Players:GetPlayers() > 0 then
				phase = "UpgradeDraft"
				bannerText = string.format("WAVE %d CLEARED — CHOOSE YOUR UPGRADE!", currentWave)
				bannerColor = Color3.fromRGB(255, 198, 56)
				broadcastGameState()
				UpgradeChoiceService.RunDraftForAllPlayers(currentWave)
			end

			-- Wave 5 Completion: Unlock the Expanded Outer World ONCE & run 75s Exploration Window (with early Ready button!)
			if currentWave >= (GameConfig.OuterWorld.UnlockWave or 5) and not ExplorationService.IsUnlocked() then
				ExplorationService.UnlockOuterWorld()
				LootService.ActivateWorldLoot()
				sendFeed("THE AREA IS SECURE! Gates unlocked — 75s to scavenge the abandoned town before Wave 6!", Color3.fromRGB(74, 240, 178))

				phase = "Exploration"
				startEndlessRequested = false
				phaseTimer = GameConfig.OuterWorld.ExplorationWindowSeconds or 75
				bannerText = "OUTER WORLD UNLOCKED — EXPLORE THE ABANDONED TOWN!"
				bannerColor = Color3.fromRGB(74, 240, 178)

				while phaseTimer > 0 and not startEndlessRequested and #Players:GetPlayers() > 0 do
					broadcastGameState()
					task.wait(1)
					phaseTimer -= 1
				end
				phaseTimer = 0
				startEndlessRequested = false
			else
				-- Intermission shopping phase
				phase = "Intermission"
				bannerText = string.format("WAVE %d CLEARED! PRESS [B] FOR ARMORY SHOP", currentWave)
				bannerColor = Color3.fromRGB(95, 245, 145)
				runCountdown(GameConfig.Match.IntermissionTime, true)
			end
		end

		-- Game Over phase
		ZombieService.ClearAll()
		TurretService.ClearAll()
		phase = "GameOver"
		bannerText = string.format("%s — REACHED WAVE %d", lossReason ~= "" and lossReason or "GAME OVER", currentWave)
		bannerColor = Color3.fromRGB(255, 65, 65)
		sendFeed(bannerText .. " — Restarting soon...", Color3.fromRGB(255, 85, 85))
		runCountdown(GameConfig.Match.GameOverResetTime, false)
	end
end)

