--!strict
-- DefenseUI.client.luau
-- Authentic Roblox-native interaction UI for Base Defense Repairs & Progressive Upgrades:
--   * Zombie Entrance Repair & Wooden Log Reinforcement (North, South, East, West)
--   * Surrounding Barricade Repair & 5-Tier Upgrade (North, South, East, West)
--   * Central Main Power Core Repair & 5-Tier Upgrade
-- Styled consistently with ShopUI & HUDController (flat dark Roblox surfaces, hairline UIStroke,
-- native ProximityPrompt triggers, responsive UIScale, live multiplayer state sync).

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local defenseActionRemote = remotes:WaitForChild("DefenseAction") :: RemoteFunction
local defenseStateRemote = remotes:WaitForChild("DefenseStateUpdate") :: RemoteEvent
local playerStateRemote = remotes:WaitForChild("PlayerStateUpdate") :: RemoteEvent
local gameStateRemote = remotes:WaitForChild("GameStateUpdate") :: RemoteEvent

-- Cohesive Roblox-native palette matching HUDController & ShopUI
local COLOR_BG = Color3.fromRGB(25, 27, 29)
local COLOR_HEADER = Color3.fromRGB(31, 34, 38)
local COLOR_CARD = Color3.fromRGB(35, 38, 42)
local COLOR_BORDER = Color3.fromRGB(64, 68, 74)
local COLOR_BORDER_SUBTLE = Color3.fromRGB(54, 58, 64)
local COLOR_TEXT_PRIMARY = Color3.fromRGB(242, 244, 247)
local COLOR_TEXT_SECONDARY = Color3.fromRGB(168, 174, 182)
local COLOR_TEXT_MUTED = Color3.fromRGB(122, 128, 136)
local COLOR_REPAIR = Color3.fromRGB(0, 168, 98)
local COLOR_UPGRADE = Color3.fromRGB(0, 118, 224)
local COLOR_LASER = Color3.fromRGB(224, 52, 82)
local COLOR_DISABLED = Color3.fromRGB(48, 52, 58)
local COLOR_GOLD = Color3.fromRGB(242, 201, 76)
local COLOR_AMBER = Color3.fromRGB(244, 182, 58)
local COLOR_ERROR = Color3.fromRGB(228, 88, 88)
local COLOR_OK = Color3.fromRGB(82, 214, 130)

-- Live synced state
local playerCoins = GameConfig.Match.StartingCoins
local currentWave = 1
local isDowned = false
local defenseSnapshot: any = nil
local activeTargetType: string? = nil -- "Entrance" | "Barricade" | "Core"
local activeTargetId: string? = nil   -- "North" | "South" | "East" | "West" | "MainCore"
local activePromptParent: BasePart? = nil
local isSubmitting = false

local function addCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

local function addStroke(inst: GuiObject, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0.2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	return s
end

-- ScreenGui with responsive UIScale
local defenseGui = Instance.new("ScreenGui")
defenseGui.Name = "DefenseUpgradeGui"
defenseGui.ResetOnSpawn = false
defenseGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
defenseGui.DisplayOrder = 22
defenseGui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = defenseGui

local function updateScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.70, 1.08)
end
updateScale()
task.spawn(function()
	local cam = Workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local nc = Workspace.CurrentCamera
		if nc then
			updateScale()
			nc:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
		end
	end)
end)

-- Dimmed backdrop
local backdrop = Instance.new("Frame")
backdrop.Name = "Backdrop"
backdrop.Size = UDim2.new(1, 0, 1, 120)
backdrop.Position = UDim2.new(0, 0, 0, -60)
backdrop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
backdrop.BackgroundTransparency = 0.48
backdrop.BorderSizePixel = 0
backdrop.Visible = false
backdrop.Parent = defenseGui

-- Main Roblox-style modal window
local modal = Instance.new("Frame")
modal.Name = "DefenseModal"
modal.AnchorPoint = Vector2.new(0.5, 0.5)
modal.Position = UDim2.fromScale(0.5, 0.5)
modal.Size = UDim2.fromOffset(476, 412)
modal.BackgroundColor3 = COLOR_BG
modal.BackgroundTransparency = 0.03
modal.BorderSizePixel = 0
modal.ClipsDescendants = true
modal.Parent = backdrop
addCorner(modal, 8)
local modalStroke = addStroke(modal, COLOR_BORDER, 1, 0.15)
local modalGrad = Instance.new("UIGradient")
modalGrad.Rotation = 90
modalGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(205, 212, 220)),
})
modalGrad.Parent = modal
local defTopAccent = Instance.new("Frame")
defTopAccent.Name = "DefenseTopAccent"
defTopAccent.Position = UDim2.new(0, 12, 0, 0)
defTopAccent.Size = UDim2.new(1, -24, 0, 2)
defTopAccent.BackgroundColor3 = COLOR_UPGRADE
defTopAccent.BorderSizePixel = 0
defTopAccent.ZIndex = 6
defTopAccent.Parent = modal

-- Header
local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 50)
header.BackgroundColor3 = COLOR_HEADER
header.BorderSizePixel = 0
header.Parent = modal

local headerDivider = Instance.new("Frame")
headerDivider.AnchorPoint = Vector2.new(0, 1)
headerDivider.Position = UDim2.fromScale(0, 1)
headerDivider.Size = UDim2.new(1, 0, 0, 1)
headerDivider.BackgroundColor3 = COLOR_BORDER_SUBTLE
headerDivider.BorderSizePixel = 0
headerDivider.Parent = header

local titleLabel = Instance.new("TextLabel")
titleLabel.Position = UDim2.fromOffset(16, 6)
titleLabel.Size = UDim2.fromOffset(250, 20)
titleLabel.BackgroundTransparency = 1
titleLabel.Font = Enum.Font.GothamBold
titleLabel.Text = "BASE DEFENSE STATION"
titleLabel.TextColor3 = COLOR_TEXT_PRIMARY
titleLabel.TextSize = 15
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = header

local subHeaderLabel = Instance.new("TextLabel")
subHeaderLabel.Position = UDim2.fromOffset(16, 26)
subHeaderLabel.Size = UDim2.fromOffset(250, 16)
subHeaderLabel.BackgroundTransparency = 1
subHeaderLabel.Font = Enum.Font.GothamMedium
subHeaderLabel.Text = "Level 1 / 5 • Wave 1"
subHeaderLabel.TextColor3 = COLOR_TEXT_SECONDARY
subHeaderLabel.TextSize = 11
subHeaderLabel.TextXAlignment = Enum.TextXAlignment.Left
subHeaderLabel.Parent = header

local coinsBadge = Instance.new("TextLabel")
coinsBadge.AnchorPoint = Vector2.new(1, 0.5)
coinsBadge.Position = UDim2.new(1, -54, 0.5, 0)
coinsBadge.Size = UDim2.fromOffset(104, 28)
coinsBadge.BackgroundColor3 = COLOR_CARD
coinsBadge.BorderSizePixel = 0
coinsBadge.Font = Enum.Font.GothamBold
coinsBadge.Text = "$60"
coinsBadge.TextColor3 = COLOR_GOLD
coinsBadge.TextSize = 13
coinsBadge.Parent = header
addCorner(coinsBadge, 6)
addStroke(coinsBadge, COLOR_BORDER_SUBTLE, 1, 0.2)

local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, -12, 0.5, 0)
closeBtn.Size = UDim2.fromOffset(30, 30)
closeBtn.BackgroundColor3 = COLOR_CARD
closeBtn.BorderSizePixel = 0
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Text = "X"
closeBtn.TextColor3 = COLOR_TEXT_PRIMARY
closeBtn.TextSize = 13
closeBtn.Parent = header
addCorner(closeBtn, 6)
addStroke(closeBtn, COLOR_BORDER_SUBTLE, 1, 0.25)

-- Body container
local body = Instance.new("Frame")
body.Position = UDim2.fromOffset(14, 60)
body.Size = UDim2.new(1, -28, 1, -98)
body.BackgroundTransparency = 1
body.Parent = modal

-- 1. Status & Health Card
local statusCard = Instance.new("Frame")
statusCard.Size = UDim2.new(1, 0, 0, 76)
statusCard.BackgroundColor3 = COLOR_CARD
statusCard.BorderSizePixel = 0
statusCard.Parent = body
addCorner(statusCard, 6)
addStroke(statusCard, COLOR_BORDER_SUBTLE, 1, 0.25)

local tierNameLbl = Instance.new("TextLabel")
tierNameLbl.Position = UDim2.fromOffset(12, 8)
tierNameLbl.Size = UDim2.new(0.54, 0, 0, 18)
tierNameLbl.BackgroundTransparency = 1
tierNameLbl.Font = Enum.Font.GothamBold
tierNameLbl.Text = "Basic Wooden Logs"
tierNameLbl.TextColor3 = COLOR_TEXT_PRIMARY
tierNameLbl.TextSize = 13
tierNameLbl.TextTruncate = Enum.TextTruncate.AtEnd
tierNameLbl.TextXAlignment = Enum.TextXAlignment.Left
tierNameLbl.Parent = statusCard

local armorLbl = Instance.new("TextLabel")
armorLbl.AnchorPoint = Vector2.new(1, 0)
armorLbl.Position = UDim2.new(1, -12, 0, 8)
armorLbl.Size = UDim2.new(0.43, 0, 0, 18)
armorLbl.BackgroundTransparency = 1
armorLbl.Font = Enum.Font.GothamBold
armorLbl.Text = "0% Armor"
armorLbl.TextColor3 = Color3.fromRGB(115, 215, 245)
armorLbl.TextSize = 11
armorLbl.TextXAlignment = Enum.TextXAlignment.Right
armorLbl.Parent = statusCard

local hpTextLbl = Instance.new("TextLabel")
hpTextLbl.Position = UDim2.fromOffset(12, 29)
hpTextLbl.Size = UDim2.new(1, -24, 0, 16)
hpTextLbl.BackgroundTransparency = 1
hpTextLbl.Font = Enum.Font.GothamMedium
hpTextLbl.Text = "Health: 220 / 220 HP"
hpTextLbl.TextColor3 = COLOR_TEXT_SECONDARY
hpTextLbl.TextSize = 11
hpTextLbl.TextXAlignment = Enum.TextXAlignment.Left
hpTextLbl.Parent = statusCard

local hpTrack = Instance.new("Frame")
hpTrack.Position = UDim2.fromOffset(12, 51)
hpTrack.Size = UDim2.new(1, -24, 0, 12)
hpTrack.BackgroundColor3 = Color3.fromRGB(22, 24, 28)
hpTrack.BorderSizePixel = 0
hpTrack.Parent = statusCard
addCorner(hpTrack, 4)

local hpFill = Instance.new("Frame")
hpFill.Size = UDim2.fromScale(1, 1)
hpFill.BackgroundColor3 = COLOR_OK
hpFill.BorderSizePixel = 0
hpFill.Parent = hpTrack
addCorner(hpFill, 4)

-- 2. Repair Action Card
local repairCard = Instance.new("Frame")
repairCard.Position = UDim2.fromOffset(0, 86)
repairCard.Size = UDim2.new(1, 0, 0, 88)
repairCard.BackgroundColor3 = COLOR_CARD
repairCard.BorderSizePixel = 0
repairCard.Parent = body
addCorner(repairCard, 6)
addStroke(repairCard, COLOR_BORDER_SUBTLE, 1, 0.25)

local repairTitle = Instance.new("TextLabel")
repairTitle.Position = UDim2.fromOffset(12, 9)
repairTitle.Size = UDim2.new(0.65, 0, 0, 18)
repairTitle.BackgroundTransparency = 1
repairTitle.Font = Enum.Font.GothamBold
repairTitle.Text = "REPAIR STRUCTURE"
repairTitle.TextColor3 = COLOR_TEXT_PRIMARY
repairTitle.TextSize = 12
repairTitle.TextXAlignment = Enum.TextXAlignment.Left
repairTitle.Parent = repairCard

local repairCostTag = Instance.new("TextLabel")
repairCostTag.AnchorPoint = Vector2.new(1, 0)
repairCostTag.Position = UDim2.new(1, -12, 0, 9)
repairCostTag.Size = UDim2.fromOffset(100, 18)
repairCostTag.BackgroundTransparency = 1
repairCostTag.Font = Enum.Font.GothamBold
repairCostTag.Text = "$0"
repairCostTag.TextColor3 = COLOR_GOLD
repairCostTag.TextSize = 12
repairCostTag.TextXAlignment = Enum.TextXAlignment.Right
repairCostTag.Parent = repairCard

local repairDesc = Instance.new("TextLabel")
repairDesc.Position = UDim2.fromOffset(12, 28)
repairDesc.Size = UDim2.new(1, -24, 0, 18)
repairDesc.BackgroundTransparency = 1
repairDesc.Font = Enum.Font.Gotham
repairDesc.Text = "Restore damaged defenses to maximum structural integrity."
repairDesc.TextColor3 = COLOR_TEXT_SECONDARY
repairDesc.TextSize = 11
repairDesc.TextXAlignment = Enum.TextXAlignment.Left
repairDesc.Parent = repairCard

local repairBtn = Instance.new("TextButton")
repairBtn.Position = UDim2.fromOffset(12, 50)
repairBtn.Size = UDim2.new(1, -24, 0, 28)
repairBtn.BackgroundColor3 = COLOR_REPAIR
repairBtn.BorderSizePixel = 0
repairBtn.Font = Enum.Font.GothamBold
repairBtn.Text = "Repair"
repairBtn.TextColor3 = COLOR_TEXT_PRIMARY
repairBtn.TextSize = 12
repairBtn.Parent = repairCard
addCorner(repairBtn, 5)

-- 3. Upgrade Action Card
local upgradeCard = Instance.new("Frame")
upgradeCard.Position = UDim2.fromOffset(0, 184)
upgradeCard.Size = UDim2.new(1, 0, 0, 128)
upgradeCard.BackgroundColor3 = COLOR_CARD
upgradeCard.BorderSizePixel = 0
upgradeCard.Parent = body
addCorner(upgradeCard, 6)
addStroke(upgradeCard, COLOR_BORDER_SUBTLE, 1, 0.25)

local upgradeTitle = Instance.new("TextLabel")
upgradeTitle.Position = UDim2.fromOffset(12, 10)
upgradeTitle.Size = UDim2.new(0.68, 0, 0, 18)
upgradeTitle.BackgroundTransparency = 1
upgradeTitle.Font = Enum.Font.GothamBold
upgradeTitle.Text = "UPGRADE TO LV.2"
upgradeTitle.TextColor3 = COLOR_TEXT_PRIMARY
upgradeTitle.TextSize = 12
upgradeTitle.TextXAlignment = Enum.TextXAlignment.Left
upgradeTitle.Parent = upgradeCard

local upgradeCostTag = Instance.new("TextLabel")
upgradeCostTag.AnchorPoint = Vector2.new(1, 0)
upgradeCostTag.Position = UDim2.new(1, -12, 0, 10)
upgradeCostTag.Size = UDim2.fromOffset(110, 18)
upgradeCostTag.BackgroundTransparency = 1
upgradeCostTag.Font = Enum.Font.GothamBold
upgradeCostTag.Text = "$120"
upgradeCostTag.TextColor3 = COLOR_GOLD
upgradeCostTag.TextSize = 13
upgradeCostTag.TextXAlignment = Enum.TextXAlignment.Right
upgradeCostTag.Parent = upgradeCard

local upgradeDesc = Instance.new("TextLabel")
upgradeDesc.Position = UDim2.fromOffset(12, 30)
upgradeDesc.Size = UDim2.new(1, -24, 0, 34)
upgradeDesc.BackgroundTransparency = 1
upgradeDesc.Font = Enum.Font.Gotham
upgradeDesc.TextWrapped = true
upgradeDesc.Text = "Upgrade description..."
upgradeDesc.TextColor3 = COLOR_TEXT_SECONDARY
upgradeDesc.TextSize = 11
upgradeDesc.TextXAlignment = Enum.TextXAlignment.Left
upgradeDesc.TextYAlignment = Enum.TextYAlignment.Top
upgradeDesc.Parent = upgradeCard

local waveReqLbl = Instance.new("TextLabel")
waveReqLbl.Position = UDim2.fromOffset(12, 66)
waveReqLbl.Size = UDim2.new(1, -24, 0, 16)
waveReqLbl.BackgroundTransparency = 1
waveReqLbl.Font = Enum.Font.GothamBold
waveReqLbl.Text = "Required Wave: Wave 2"
waveReqLbl.TextColor3 = COLOR_AMBER
waveReqLbl.TextSize = 11
waveReqLbl.TextXAlignment = Enum.TextXAlignment.Left
waveReqLbl.Parent = upgradeCard

local upgradeBtn = Instance.new("TextButton")
upgradeBtn.Position = UDim2.fromOffset(12, 88)
upgradeBtn.Size = UDim2.new(1, -24, 0, 30)
upgradeBtn.BackgroundColor3 = COLOR_UPGRADE
upgradeBtn.BorderSizePixel = 0
upgradeBtn.Font = Enum.Font.GothamBold
upgradeBtn.Text = "Confirm Upgrade"
upgradeBtn.TextColor3 = COLOR_TEXT_PRIMARY
upgradeBtn.TextSize = 12
upgradeBtn.Parent = upgradeCard
addCorner(upgradeBtn, 5)

-- 4. Dedicated Gateway Laser Barrier Card (shown when interacting at any of the 4 Circular Barricade Gateways!)
local laserCard = Instance.new("Frame")
laserCard.Name = "GatewayLaserCard"
laserCard.Position = UDim2.fromOffset(0, 322)
laserCard.Size = UDim2.new(1, 0, 0, 116)
laserCard.BackgroundColor3 = COLOR_CARD
laserCard.BorderSizePixel = 0
laserCard.Visible = false
laserCard.Parent = body
addCorner(laserCard, 6)
addStroke(laserCard, Color3.fromRGB(165, 52, 74), 1, 0.25)

local laserTitle = Instance.new("TextLabel")
laserTitle.Position = UDim2.fromOffset(12, 9)
laserTitle.Size = UDim2.new(0.68, 0, 0, 18)
laserTitle.BackgroundTransparency = 1
laserTitle.Font = Enum.Font.GothamBold
laserTitle.Text = "GATEWAY LASER BARRIER"
laserTitle.TextColor3 = Color3.fromRGB(255, 130, 148)
laserTitle.TextSize = 12
laserTitle.TextXAlignment = Enum.TextXAlignment.Left
laserTitle.Parent = laserCard

local laserCostTag = Instance.new("TextLabel")
laserCostTag.AnchorPoint = Vector2.new(1, 0)
laserCostTag.Position = UDim2.new(1, -12, 0, 9)
laserCostTag.Size = UDim2.fromOffset(110, 18)
laserCostTag.BackgroundTransparency = 1
laserCostTag.Font = Enum.Font.GothamBold
laserCostTag.Text = "$220"
laserCostTag.TextColor3 = COLOR_GOLD
laserCostTag.TextSize = 13
laserCostTag.TextXAlignment = Enum.TextXAlignment.Right
laserCostTag.Parent = laserCard

local laserDesc = Instance.new("TextLabel")
laserDesc.Position = UDim2.fromOffset(12, 28)
laserDesc.Size = UDim2.new(1, -24, 0, 30)
laserDesc.BackgroundTransparency = 1
laserDesc.Font = Enum.Font.Gotham
laserDesc.TextWrapped = true
laserDesc.Text = "Installs a health-based instant-kill laser grid across this entrance."
laserDesc.TextColor3 = COLOR_TEXT_SECONDARY
laserDesc.TextSize = 11
laserDesc.TextXAlignment = Enum.TextXAlignment.Left
laserDesc.TextYAlignment = Enum.TextYAlignment.Top
laserDesc.Parent = laserCard

local laserWaveLbl = Instance.new("TextLabel")
laserWaveLbl.Position = UDim2.fromOffset(12, 58)
laserWaveLbl.Size = UDim2.new(1, -24, 0, 15)
laserWaveLbl.BackgroundTransparency = 1
laserWaveLbl.Font = Enum.Font.GothamBold
laserWaveLbl.Text = "Wave 1+ Unlocked"
laserWaveLbl.TextColor3 = COLOR_OK
laserWaveLbl.TextSize = 11
laserWaveLbl.TextXAlignment = Enum.TextXAlignment.Left
laserWaveLbl.Parent = laserCard

local laserBtn = Instance.new("TextButton")
laserBtn.Position = UDim2.fromOffset(12, 78)
laserBtn.Size = UDim2.new(1, -24, 0, 28)
laserBtn.BackgroundColor3 = COLOR_LASER
laserBtn.BorderSizePixel = 0
laserBtn.Font = Enum.Font.GothamBold
laserBtn.Text = "Install Laser Gate ($220)"
laserBtn.TextColor3 = COLOR_TEXT_PRIMARY
laserBtn.TextSize = 12
laserBtn.Parent = laserCard
addCorner(laserBtn, 5)

-- Footer status feedback line
local feedbackLbl = Instance.new("TextLabel")
feedbackLbl.AnchorPoint = Vector2.new(0, 1)
feedbackLbl.Position = UDim2.new(0, 14, 1, -10)
feedbackLbl.Size = UDim2.new(1, -28, 0, 20)
feedbackLbl.BackgroundTransparency = 1
feedbackLbl.Font = Enum.Font.GothamMedium
feedbackLbl.Text = "Press [ESC] or walk away to close"
feedbackLbl.TextColor3 = COLOR_TEXT_MUTED
feedbackLbl.TextSize = 11
feedbackLbl.TextXAlignment = Enum.TextXAlignment.Left
feedbackLbl.Parent = modal

-- ============================ RENDER & INTERACTION LOGIC ============================

local function getTierTable(targetType: string): any
	if targetType == "Entrance" then
		return GameConfig.DefenseUpgrades.EntranceLogs
	elseif targetType == "Barricade" then
		return GameConfig.DefenseUpgrades.Barricades
	elseif targetType == "Turret" then
		return GameConfig.Turret.Levels
	else
		return GameConfig.DefenseUpgrades.Core
	end
end

local function getMaxLevelForType(targetType: string): number
	if targetType == "Barricade" then
		return GameConfig.DefenseUpgrades.BarricadeMaxLevel or 7
	elseif targetType == "Turret" then
		return GameConfig.Turret.MaxLevel or 5
	end
	return GameConfig.DefenseUpgrades.MaxLevel or 5
end

local function getTargetEntry(targetType: string, targetId: string): any
	if not defenseSnapshot then
		return nil
	end
	if targetType == "Entrance" and defenseSnapshot.Entrances then
		return defenseSnapshot.Entrances[targetId]
	elseif targetType == "Barricade" then
		if defenseSnapshot.CircularBarricade then
			return defenseSnapshot.CircularBarricade
		elseif defenseSnapshot.Barricades then
			return defenseSnapshot.Barricades[targetId] or defenseSnapshot.Barricades.Perimeter
		end
	elseif targetType == "Turret" and defenseSnapshot.Turrets then
		return defenseSnapshot.Turrets[targetId]
	elseif targetType == "Core" then
		return defenseSnapshot.Core
	end
	return nil
end

local function renderPanel()
	if not activeTargetType or not activeTargetId or not backdrop.Visible then
		return
	end

	local targetType = activeTargetType
	local targetId = activeTargetId
	local maxLv = getMaxLevelForType(targetType)
	local tierTable = getTierTable(targetType)
	local entry = getTargetEntry(targetType, targetId)

	local level = (entry and entry.Level) or 1
	local waveNow = math.max(1, (defenseSnapshot and defenseSnapshot.CurrentWave) or currentWave)

	local curTier = tierTable[level] or tierTable[1]
	local nextTier = (level < maxLv) and tierTable[level + 1] or nil

	-- Layout adjustments per station type
	local showLaserCard = (targetType == "Barricade")
	local isTurret = (targetType == "Turret")
	laserCard.Visible = showLaserCard
	repairCard.Visible = not isTurret

	if showLaserCard then
		modal.Size = UDim2.fromOffset(486, 536)
		upgradeCard.Position = UDim2.fromOffset(0, 184)
	elseif isTurret then
		modal.Size = UDim2.fromOffset(476, 326)
		upgradeCard.Position = UDim2.fromOffset(0, 88)
	else
		modal.Size = UDim2.fromOffset(476, 412)
		upgradeCard.Position = UDim2.fromOffset(0, 184)
	end

	-- Header
	if targetType == "Entrance" then
		titleLabel.Text = string.upper(targetId) .. " ENTRANCE DEFENSES"
	elseif targetType == "Barricade" then
		titleLabel.Text = "CIRCULAR BARRICADE • " .. string.upper(targetId) .. " GATE"
	elseif targetType == "Turret" then
		titleLabel.Text = "SENTRY TURRET UPGRADE"
	else
		titleLabel.Text = "MAIN POWER CORE STATION"
	end
	subHeaderLabel.Text = string.format("Level %d / %d  •  Current Wave: %d", level, maxLv, waveNow)
	coinsBadge.Text = "$" .. tostring(playerCoins)

	-- Status Card
	tierNameLbl.Text = string.format("Lv.%d — %s", level, curTier.Name)

	if isTurret then
		local dmg = curTier.Damage or 19
		local fr = curTier.FireRate or 0.34
		local rng = curTier.Range or 90
		armorLbl.Text = string.format("DPS: %d", math.floor(dmg / math.max(0.05, fr) + 0.5))
		armorLbl.TextColor3 = curTier.AccentColor or COLOR_GOLD
		hpTextLbl.Text = string.format("Damage: %d  •  Fire Rate: %.2fs  •  Range: %d studs", dmg, fr, rng)
		hpTextLbl.TextColor3 = COLOR_TEXT_SECONDARY
		hpFill.Size = UDim2.fromScale(level / maxLv, 1)
		hpFill.BackgroundColor3 = curTier.AccentColor or COLOR_OK
	else
		local hp = (entry and entry.Health) or curTier.MaxHealth
		local maxHp = (entry and entry.MaxHealth) or curTier.MaxHealth
		local breached = (entry and entry.Breached == true) or (hp <= 0)
		local repairCost = (entry and entry.RepairCost) or 0

		local armorPct = math.floor(((curTier.DamageReduction or 0) * 100) + 0.5)
		if targetType == "Barricade" then
			local hStuds = (entry and entry.HeightStuds) or (5.21 * (GameConfig.DefenseUpgrades.CircularBarricade.HeightRatios[level] or 0.60))
			local hPct = (entry and entry.HeightPercent) or math.floor((GameConfig.DefenseUpgrades.CircularBarricade.HeightRatios[level] or 0.60) * 100 + 0.5)
			local laserTag = (level >= 7) and " • TOP LASER" or ""
			armorLbl.Text = string.format("%.2fst (%d%%)%s", hStuds, hPct, laserTag)
			armorLbl.TextColor3 = (level >= 7) and Color3.fromRGB(255, 92, 118) or Color3.fromRGB(115, 215, 245)
		elseif targetType == "Core" then
			local coreVis = GameConfig.DefenseUpgrades.CoreVisuals and GameConfig.DefenseUpgrades.CoreVisuals[level]
			armorLbl.Text = (coreVis and coreVis.Name) or string.format("%d%% Armor", armorPct)
			armorLbl.TextColor3 = (coreVis and coreVis.CoreColor) or Color3.fromRGB(115, 215, 245)
		else
			armorLbl.Text = (armorPct > 0) and string.format("%d%% Armor", armorPct) or "Standard Armor"
			armorLbl.TextColor3 = Color3.fromRGB(115, 215, 245)
		end

		local ratio = (maxHp > 0) and math.clamp(hp / maxHp, 0, 1) or 0
		hpFill.Size = UDim2.fromScale(ratio, 1)
		if breached then
			hpTextLbl.Text = string.format("STATUS: BREACHED (0 / %d HP)", maxHp)
			hpTextLbl.TextColor3 = COLOR_ERROR
			hpFill.BackgroundColor3 = COLOR_ERROR
		elseif ratio < 0.45 then
			hpTextLbl.Text = string.format("Health: %d / %d HP (Damaged)", hp, maxHp)
			hpTextLbl.TextColor3 = COLOR_AMBER
			hpFill.BackgroundColor3 = COLOR_AMBER
		else
			hpTextLbl.Text = string.format("Health: %d / %d HP", hp, maxHp)
			hpTextLbl.TextColor3 = COLOR_TEXT_SECONDARY
			hpFill.BackgroundColor3 = COLOR_OK
		end

		-- Repair Card
		local missingHp = math.max(0, maxHp - hp)
		if missingHp <= 0 and not breached then
			repairTitle.Text = "REPAIR STRUCTURE"
			repairCostTag.Text = "FULL HP"
			repairCostTag.TextColor3 = COLOR_OK
			repairDesc.Text = "Structure is at maximum health — no repair needed."
			repairBtn.Text = "Already at Full Health"
			repairBtn.BackgroundColor3 = COLOR_DISABLED
			repairBtn.TextColor3 = COLOR_TEXT_MUTED
			repairBtn.Active = false
		else
			repairTitle.Text = breached and "REBUILD BREACHED DEFENSE" or "REPAIR DAMAGED STRUCTURE"
			repairCostTag.Text = (repairCost > 0) and ("$" .. tostring(repairCost)) or "FREE"
			repairCostTag.TextColor3 = (playerCoins >= repairCost) and COLOR_GOLD or COLOR_ERROR
			if breached and missingHp <= 0 then
				repairDesc.Text = "Re-closes & fortifies this entrance barrier at full durability."
			else
				repairDesc.Text = string.format("Restores +%d HP back to full durability (%d HP). Always unlocked.", missingHp, maxHp)
			end
			if playerCoins >= repairCost then
				repairBtn.Text = string.format("Confirm Repair ($%d)", repairCost)
				repairBtn.BackgroundColor3 = COLOR_REPAIR
				repairBtn.TextColor3 = COLOR_TEXT_PRIMARY
				repairBtn.Active = true
			else
				repairBtn.Text = string.format("Insufficient Money (Need $%d)", repairCost)
				repairBtn.BackgroundColor3 = COLOR_DISABLED
				repairBtn.TextColor3 = COLOR_ERROR
				repairBtn.Active = false
			end
		end
	end

	-- Upgrade Card
	if not nextTier then
		upgradeTitle.Text = "MAXIMUM UPGRADE LEVEL REACHED"
		upgradeCostTag.Text = "MAX"
		upgradeCostTag.TextColor3 = COLOR_OK
		upgradeDesc.Text = curTier.Description
		waveReqLbl.Text = string.format("All %d upgrade tiers installed.", maxLv)
		waveReqLbl.TextColor3 = COLOR_OK
		upgradeBtn.Text = string.format("MAX LEVEL (LV.%d)", maxLv)
		upgradeBtn.BackgroundColor3 = COLOR_DISABLED
		upgradeBtn.TextColor3 = COLOR_OK
		upgradeBtn.Active = false
	else
		local nextLv = level + 1
		local reqWave = nextTier.RequiredWave or nextLv
		local waveUnlocked = (waveNow >= reqWave)
		local canAfford = (playerCoins >= nextTier.Cost)

		upgradeTitle.Text = string.format("UPGRADE TO LV.%d — %s", nextLv, nextTier.Name)
		upgradeCostTag.Text = "$" .. tostring(nextTier.Cost)
		upgradeCostTag.TextColor3 = canAfford and COLOR_GOLD or COLOR_ERROR
		if targetType == "Barricade" then
			local nextRatio = (GameConfig.DefenseUpgrades.CircularBarricade.HeightRatios[nextLv] or 1.0)
			local zH = (entry and entry.ZombieHeight) or 5.21
			local nextH = zH * nextRatio
			upgradeDesc.Text = string.format("%s  [%.2f st / %d%% H]", nextTier.Description, nextH, math.floor(nextRatio * 100 + 0.5))
		elseif targetType == "Core" then
			local nextVis = GameConfig.DefenseUpgrades.CoreVisuals and GameConfig.DefenseUpgrades.CoreVisuals[nextLv]
			local visNote = nextVis and (" [" .. nextVis.Name .. " + New Animation]") or ""
			upgradeDesc.Text = nextTier.Description .. visNote
		else
			upgradeDesc.Text = nextTier.Description
		end

		if waveUnlocked then
			waveReqLbl.Text = string.format("Wave Requirement: Unlocked (Wave %d+)", reqWave)
			waveReqLbl.TextColor3 = COLOR_OK
		else
			waveReqLbl.Text = string.format("LOCKED — Unlocks on Wave %d (Current: Wave %d)", reqWave, waveNow)
			waveReqLbl.TextColor3 = COLOR_AMBER
		end

		if not waveUnlocked then
			upgradeBtn.Text = string.format("Locked — Requires Wave %d", reqWave)
			upgradeBtn.BackgroundColor3 = COLOR_DISABLED
			upgradeBtn.TextColor3 = COLOR_AMBER
			upgradeBtn.Active = false
		elseif not canAfford then
			upgradeBtn.Text = string.format("Need $%d (Have $%d)", nextTier.Cost, playerCoins)
			upgradeBtn.BackgroundColor3 = COLOR_DISABLED
			upgradeBtn.TextColor3 = COLOR_ERROR
			upgradeBtn.Active = false
		else
			upgradeBtn.Text = string.format("Confirm Upgrade to Lv.%d ($%d)", nextLv, nextTier.Cost)
			upgradeBtn.BackgroundColor3 = COLOR_UPGRADE
			upgradeBtn.TextColor3 = COLOR_TEXT_PRIMARY
			upgradeBtn.Active = true
		end
	end

	-- Gateway Laser Barrier Card (for North / South / East / West Circular Barricade Gateways)
	if showLaserCard then
		local sideName = (targetId == "North" or targetId == "South" or targetId == "East" or targetId == "West") and targetId or "North"
		local glSnap = defenseSnapshot and defenseSnapshot.GatewayLasers and defenseSnapshot.GatewayLasers[sideName]
		local glLv = (glSnap and glSnap.Level) or 0
		local glMax = GameConfig.DefenseUpgrades.LaserGateMaxLevel or 3
		local nextGL = (glLv < glMax) and GameConfig.DefenseUpgrades.GatewayLasers[glLv + 1] or nil

		if not nextGL then
			local curGL = GameConfig.DefenseUpgrades.GatewayLasers[glMax]
			laserTitle.Text = string.format("%s LASER GATE — LV.%d (MAX)", string.upper(sideName), glLv)
			laserCostTag.Text = "ACTIVE"
			laserCostTag.TextColor3 = COLOR_OK
			laserDesc.Text = curGL and curGL.Description or "Maximum instant-kill laser barrier active."
			laserWaveLbl.Text = "Players pass safely • Instant-kills zombies based on HP."
			laserWaveLbl.TextColor3 = COLOR_OK
			laserBtn.Text = "LASER GATE AT MAX LEVEL (LV.3)"
			laserBtn.BackgroundColor3 = COLOR_DISABLED
			laserBtn.TextColor3 = COLOR_OK
			laserBtn.Active = false
		else
			local nextGlLv = glLv + 1
			local reqW = nextGL.RequiredWave or 1
			local wOk = (waveNow >= reqW)
			local cOk = (playerCoins >= nextGL.Cost)
			local actionVerb = (glLv == 0) and "ADD" or "UPGRADE"

			laserTitle.Text = string.format("%s %s LASER GATE (LV.%d → LV.%d)", actionVerb, string.upper(sideName), glLv, nextGlLv)
			laserCostTag.Text = "$" .. tostring(nextGL.Cost)
			laserCostTag.TextColor3 = cOk and COLOR_GOLD or COLOR_ERROR
			laserDesc.Text = nextGL.Description
			if wOk then
				laserWaveLbl.Text = string.format("Unlocked (Wave %d+)  •  Players pass freely!", reqW)
				laserWaveLbl.TextColor3 = COLOR_OK
			else
				laserWaveLbl.Text = string.format("LOCKED — Unlocks on Wave %d (Current: Wave %d)", reqW, waveNow)
				laserWaveLbl.TextColor3 = COLOR_AMBER
			end

			if not wOk then
				laserBtn.Text = string.format("Locked — Requires Wave %d", reqW)
				laserBtn.BackgroundColor3 = COLOR_DISABLED
				laserBtn.TextColor3 = COLOR_AMBER
				laserBtn.Active = false
			elseif not cOk then
				laserBtn.Text = string.format("Need $%d (Have $%d)", nextGL.Cost, playerCoins)
				laserBtn.BackgroundColor3 = COLOR_DISABLED
				laserBtn.TextColor3 = COLOR_ERROR
				laserBtn.Active = false
			else
				laserBtn.Text = string.format("%s %s ($%d)", (glLv == 0 and "Install" or "Upgrade to"), nextGL.Name, nextGL.Cost)
				laserBtn.BackgroundColor3 = COLOR_LASER
				laserBtn.TextColor3 = COLOR_TEXT_PRIMARY
				laserBtn.Active = true
			end
		end
	end
end

local function closePanel()
	if not backdrop.Visible then
		return
	end
	backdrop.Visible = false
	activeTargetType = nil
	activeTargetId = nil
	activePromptParent = nil
	localPlayer:SetAttribute("DefenseUIOpen", false)
end

local function openPanel(targetType: string, targetId: string, promptParent: BasePart?)
	if isDowned then
		return
	end
	localPlayer:SetAttribute("ShopOpen", false)
	localPlayer:SetAttribute("LoadoutOpen", false)
	localPlayer:SetAttribute("BlackMarketOpen", false)
	activeTargetType = targetType
	activeTargetId = targetId
	activePromptParent = promptParent
	feedbackLbl.Text = "Select Repair or Upgrade below  •  Press [ESC] to close"
	feedbackLbl.TextColor3 = COLOR_TEXT_MUTED
	backdrop.Visible = true
	localPlayer:SetAttribute("DefenseUIOpen", true)
	renderPanel()
end

localPlayer:GetAttributeChangedSignal("DefenseUIOpen"):Connect(function()
	if localPlayer:GetAttribute("DefenseUIOpen") ~= true and backdrop.Visible then
		closePanel()
	end
end)

local function submitCustomAction(tType: string, tId: string, actionType: string)
	if isSubmitting then
		return
	end
	isSubmitting = true
	feedbackLbl.Text = "Processing..."
	feedbackLbl.TextColor3 = COLOR_TEXT_SECONDARY

	local ok, result = pcall(function()
		return defenseActionRemote:InvokeServer(tType, tId, actionType)
	end)
	isSubmitting = false

	if ok and typeof(result) == "table" then
		if result.Snapshot then
			defenseSnapshot = result.Snapshot
		end
		feedbackLbl.Text = tostring(result.Message or "")
		feedbackLbl.TextColor3 = result.Success and COLOR_OK or COLOR_ERROR
	else
		feedbackLbl.Text = "Transaction failed — please try again."
		feedbackLbl.TextColor3 = COLOR_ERROR
	end

	renderPanel()
end

local function submitAction(actionType: string)
	if not activeTargetType or not activeTargetId then
		return
	end
	submitCustomAction(activeTargetType, activeTargetId, actionType)
end

repairBtn.MouseButton1Click:Connect(function()
	if repairBtn.Active then
		submitAction("Repair")
	end
end)

upgradeBtn.MouseButton1Click:Connect(function()
	if upgradeBtn.Active then
		submitAction("Upgrade")
	end
end)

laserBtn.MouseButton1Click:Connect(function()
	if laserBtn.Active and activeTargetId then
		local sideName = (activeTargetId == "North" or activeTargetId == "South" or activeTargetId == "East" or activeTargetId == "West") and activeTargetId or "North"
		submitCustomAction("GatewayLaser", sideName, "Upgrade")
	end
end)

closeBtn.MouseButton1Click:Connect(closePanel)

UserInputService.InputBegan:Connect(function(input, _gameProcessed)
	if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.B then
		if backdrop.Visible then
			closePanel()
		end
	end
end)

-- Open panel cleanly when player interacts with any Defense ProximityPrompt ([E])
ProximityPromptService.PromptTriggered:Connect(function(prompt, triggerPlayer)
	if triggerPlayer ~= localPlayer then
		return
	end
	local tType = prompt:GetAttribute("DefenseTargetType")
	local tId = prompt:GetAttribute("DefenseTargetId")
	if typeof(tType) == "string" and typeof(tId) == "string" then
		local parentPart = (prompt.Parent and prompt.Parent:IsA("BasePart")) and prompt.Parent or nil
		openPanel(tType, tId, parentPart)
	end
end)

-- Auto-close if player walks far away from the station or dies
RunService.Heartbeat:Connect(function()
	if not backdrop.Visible then
		return
	end
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or isDowned then
		closePanel()
		return
	end
	if root and root:IsA("BasePart") and activePromptParent and activePromptParent.Parent then
		if (root.Position - activePromptParent.Position).Magnitude > 25 then
			closePanel()
		end
	end
end)

-- Live multiplayer state sync
defenseStateRemote.OnClientEvent:Connect(function(snapshot)
	if typeof(snapshot) == "table" then
		defenseSnapshot = snapshot
		if typeof(snapshot.CurrentWave) == "number" then
			currentWave = math.max(1, snapshot.CurrentWave)
		end
		renderPanel()
	end
end)

playerStateRemote.OnClientEvent:Connect(function(state)
	if typeof(state) == "table" then
		if typeof(state.Coins) == "number" then
			playerCoins = state.Coins
		end
		isDowned = (state.IsDowned == true)
		if isDowned then
			closePanel()
		else
			renderPanel()
		end
	end
end)

gameStateRemote.OnClientEvent:Connect(function(state)
	if typeof(state) == "table" then
		if typeof(state.Wave) == "number" and state.Wave >= 1 then
			currentWave = state.Wave
		end
		if defenseSnapshot and defenseSnapshot.Core and typeof(state.CoreHP) == "number" and typeof(state.CoreMaxHP) == "number" then
			defenseSnapshot.Core.Health = state.CoreHP
			defenseSnapshot.Core.MaxHealth = state.CoreMaxHP
		end
		renderPanel()
	end
end)

-- Realistic Military UI Theme live sync
local function applyDefenseTheme(themeId: string)
	for _, t in ipairs(GameConfig.UIThemes or {}) do
		if t.Id == themeId then
			modal.BackgroundColor3 = t.Surface
			header.BackgroundColor3 = t.SurfaceDark
			modalStroke.Color = t.Border
			defTopAccent.BackgroundColor3 = t.Accent
			return
		end
	end
end
localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then applyDefenseTheme(tid) end
end)
local initDefTheme = localPlayer:GetAttribute("EquippedUITheme")
if typeof(initDefTheme) == "string" and initDefTheme ~= "" then applyDefenseTheme(initDefTheme) end
