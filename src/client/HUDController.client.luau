--!strict
-- HUDController.client.luau
-- Authentic Roblox-native HUD:
--   * Top-Center: Compact Base Health bar (healthy/damaged/critical transitions + trailing damage feedback) & Wave status
--   * Bottom-Center: Native Roblox-style Backpack inventory slots with 3D ViewportFrame weapon icons
--   * Bottom-Right: Clean Gun Information card (name, current mag, reserve ammo, reload status)
--   * Bottom-Left: Symmetrical Survivor Health, Coins/Kills/Turrets, Sprint tag, and Shop button
--   * Responsive UIScale across PC, tablet, and mobile viewports

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))
local WeaponIconFactory = require(sharedFolder:WaitForChild("WeaponIconFactory"))
local IconArtFactory = require(sharedFolder:WaitForChild("IconArtFactory"))
local WeaponAudio = require(sharedFolder:WaitForChild("WeaponAudio"))
local TacticalUIKit = require(sharedFolder:WaitForChild("TacticalUIKit"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local gameStateRemote = remotes:WaitForChild("GameStateUpdate") :: RemoteEvent
local playerStateRemote = remotes:WaitForChild("PlayerStateUpdate") :: RemoteEvent
local damageEffectRemote = remotes:WaitForChild("DamageEffect") :: RemoteEvent
local killFeedRemote = remotes:WaitForChild("KillFeed") :: RemoteEvent
local equipWeaponRemote = remotes:WaitForChild("EquipWeapon") :: RemoteEvent
local reloadWeaponRemote = remotes:WaitForChild("ReloadWeapon") :: RemoteEvent
local skipIntermissionRemote = remotes:WaitForChild("SkipIntermission") :: RemoteEvent
local outerWorldRemote = remotes:WaitForChild("OuterWorldStateUpdate") :: RemoteEvent
local lootCollectedRemote = remotes:WaitForChild("LootCollected") :: RemoteEvent
local survivorNoteRemote = remotes:WaitForChild("SurvivorNoteOpen") :: RemoteEvent
local startEndlessWaveRemote = remotes:WaitForChild("StartEndlessWave") :: RemoteEvent
local bossStateRemote = remotes:WaitForChild("BossStateUpdate") :: RemoteEvent
local playerUpgradesRemote = remotes:WaitForChild("PlayerUpgradesUpdate") :: RemoteEvent
local baseEvolutionRemote = remotes:WaitForChild("BaseEvolutionUpdate") :: RemoteEvent
local killStreakRemote = remotes:WaitForChild("KillStreakUpdate") :: RemoteEvent
local waveDebriefRemote = remotes:WaitForChild("WaveDebrief") :: RemoteEvent
local baseUnderAttackRemote = remotes:WaitForChild("BaseUnderAttack") :: RemoteEvent
local cosmeticRemote = remotes:WaitForChild("CosmeticUpdate") :: RemoteEvent
local powerupRemote = remotes:WaitForChild("PowerupStateUpdate") :: RemoteEvent
local rewardsCodexRemote = remotes:WaitForChild("RewardsCodexUpdate") :: RemoteEvent

-- Disable empty default CoreGui Backpack so our custom native-style Backpack occupies bottom-center cleanly
task.spawn(function()
	for _ = 1, 5 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		end)
		if ok then
			break
		end
		task.wait(0.4)
	end
end)

-- Vibrant Cartoon Arcade-Defense Palette (glossy emerald, pure-black outlines, vivid green/red HP!)
local COLOR_SURFACE = Color3.fromRGB(42, 212, 102)
local COLOR_SURFACE_DARK = Color3.fromRGB(16, 94, 46)
local COLOR_SLOT_EQUIPPED = Color3.fromRGB(48, 224, 108)
local COLOR_SLOT_HOVER = Color3.fromRGB(44, 152, 84)
local COLOR_TROUGH = Color3.fromRGB(232, 34, 34)
local COLOR_BORDER = Color3.fromRGB(12, 14, 18)
local COLOR_BORDER_SELECTED = Color3.fromRGB(255, 214, 48)
local COLOR_TEXT_PRIMARY = Color3.fromRGB(255, 255, 255)
local COLOR_TEXT_SECONDARY = Color3.fromRGB(236, 250, 240)
local COLOR_TEXT_MUTED = Color3.fromRGB(196, 224, 206)
local COLOR_HEALTHY = Color3.fromRGB(28, 232, 46)
local COLOR_DAMAGED = Color3.fromRGB(252, 198, 36)
local COLOR_CRITICAL = Color3.fromRGB(236, 46, 54)
local COLOR_GOLD = Color3.fromRGB(255, 224, 58)
local COLOR_BLUE = Color3.fromRGB(46, 162, 246)
local COLOR_GREEN_BTN = Color3.fromRGB(42, 224, 96)

local function addCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

local function addStroke(inst: GuiObject, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0.25
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	return s
end

local function getHealthColor(ratio: number): Color3
	if ratio > 0.55 then
		return COLOR_HEALTHY
	elseif ratio > 0.25 then
		return COLOR_DAMAGED
	else
		return COLOR_CRITICAL
	end
end

-- Root ScreenGui with responsive multi-device UIScale (PC, tablet, mobile)
local hudGui = Instance.new("ScreenGui")
hudGui.Name = "WaveDefenseHUD"
hudGui.ResetOnSpawn = false
hudGui.IgnoreGuiInset = false
hudGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
hudGui.DisplayOrder = 5
hudGui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = hudGui

local function updateResponsiveScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	local s = math.min(vp.X / 1280, vp.Y / 720)
	uiScale.Scale = math.clamp(s, 0.72, 1.12)
end

updateResponsiveScale()
task.spawn(function()
	local cam = Workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local newCam = Workspace.CurrentCamera
		if newCam then
			updateResponsiveScale()
			newCam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
		end
	end)
end)

-- Subtle full-screen damage / heal vignette flash
local vignette = Instance.new("Frame")
vignette.Name = "ScreenFlash"
vignette.Size = UDim2.new(1, 0, 1, 80)
vignette.Position = UDim2.new(0, 0, 0, -40)
vignette.BackgroundColor3 = COLOR_CRITICAL
vignette.BackgroundTransparency = 1
vignette.BorderSizePixel = 0
vignette.ZIndex = 1
vignette.Parent = hudGui

-- =========================================================================
-- TOP-CENTER: COMPACT BASE HEALTH & WAVE STATUS BAR
-- =========================================================================
local baseHud = Instance.new("Frame")
baseHud.Name = "BaseHealthHud"
baseHud.AnchorPoint = Vector2.new(0.5, 0)
baseHud.Position = UDim2.new(0.5, 0, 0, 8)
baseHud.Size = UDim2.fromOffset(396, 60)
baseHud.BackgroundColor3 = COLOR_SURFACE
baseHud.BackgroundTransparency = 0.16
baseHud.BorderSizePixel = 0
baseHud.Parent = hudGui
addCorner(baseHud, 6)
local baseStroke = addStroke(baseHud, COLOR_BORDER, 1, 0.2)

local basePadding = Instance.new("UIPadding")
basePadding.PaddingLeft = UDim.new(0, 10)
basePadding.PaddingRight = UDim.new(0, 10)
basePadding.PaddingTop = UDim.new(0, 6)
basePadding.PaddingBottom = UDim.new(0, 8)
basePadding.Parent = baseHud

local waveRow = Instance.new("Frame")
waveRow.Size = UDim2.new(1, 0, 0, 18)
waveRow.BackgroundTransparency = 1
waveRow.Parent = baseHud

local waveLabel = Instance.new("TextLabel")
waveLabel.Name = "WaveLabel"
waveLabel.Size = UDim2.new(0.64, 0, 1, 0)
waveLabel.BackgroundTransparency = 1
waveLabel.Font = Enum.Font.GothamBold
waveLabel.Text = "Wave 0"
waveLabel.TextColor3 = COLOR_TEXT_PRIMARY
waveLabel.TextSize = 12
waveLabel.TextTruncate = Enum.TextTruncate.AtEnd
waveLabel.TextXAlignment = Enum.TextXAlignment.Left
waveLabel.Parent = waveRow

local phaseStatusLabel = Instance.new("TextLabel")
phaseStatusLabel.Name = "PhaseStatus"
phaseStatusLabel.Position = UDim2.fromScale(0.64, 0)
phaseStatusLabel.Size = UDim2.new(0.36, 0, 1, 0)
phaseStatusLabel.BackgroundTransparency = 1
phaseStatusLabel.Font = Enum.Font.SourceSansSemibold
phaseStatusLabel.Text = "Waiting for players"
phaseStatusLabel.TextColor3 = COLOR_TEXT_SECONDARY
phaseStatusLabel.TextSize = 14
phaseStatusLabel.TextXAlignment = Enum.TextXAlignment.Right
phaseStatusLabel.Parent = waveRow

-- Base Health bar trough + delayed damage trail + main fill
local baseBarBg = Instance.new("Frame")
baseBarBg.Name = "BaseHealthBar"
baseBarBg.Position = UDim2.new(0, 0, 0, 24)
baseBarBg.Size = UDim2.new(1, 0, 0, 20)
baseBarBg.BackgroundColor3 = COLOR_TROUGH
baseBarBg.BorderSizePixel = 0
baseBarBg.ClipsDescendants = true
baseBarBg.Parent = baseHud
addCorner(baseBarBg, 4)
addStroke(baseBarBg, Color3.fromRGB(52, 56, 62), 1, 0.35)

local baseTrailFill = Instance.new("Frame")
baseTrailFill.Name = "DamageTrail"
baseTrailFill.Size = UDim2.fromScale(1, 1)
baseTrailFill.BackgroundColor3 = Color3.fromRGB(238, 198, 198)
baseTrailFill.BorderSizePixel = 0
baseTrailFill.ZIndex = 2
baseTrailFill.Parent = baseBarBg
addCorner(baseTrailFill, 4)

local baseFill = Instance.new("Frame")
baseFill.Name = "Fill"
baseFill.Size = UDim2.fromScale(1, 1)
baseFill.BackgroundColor3 = COLOR_HEALTHY
baseFill.BorderSizePixel = 0
baseFill.ZIndex = 3
baseFill.Parent = baseBarBg
addCorner(baseFill, 4)

local baseTitleOverlay = Instance.new("TextLabel")
baseTitleOverlay.Position = UDim2.new(0, 8, 0, 0)
baseTitleOverlay.Size = UDim2.new(0.5, -8, 1, 0)
baseTitleOverlay.BackgroundTransparency = 1
baseTitleOverlay.Font = Enum.Font.GothamBold
baseTitleOverlay.Text = "Base Health"
baseTitleOverlay.TextColor3 = COLOR_TEXT_PRIMARY
baseTitleOverlay.TextStrokeTransparency = 0.55
baseTitleOverlay.TextSize = 11
baseTitleOverlay.TextXAlignment = Enum.TextXAlignment.Left
baseTitleOverlay.ZIndex = 4
baseTitleOverlay.Parent = baseBarBg

local baseValueOverlay = Instance.new("TextLabel")
baseValueOverlay.Position = UDim2.new(0.5, 0, 0, 0)
baseValueOverlay.Size = UDim2.new(0.5, -8, 1, 0)
baseValueOverlay.BackgroundTransparency = 1
baseValueOverlay.Font = Enum.Font.GothamBold
baseValueOverlay.Text = "1000 / 1000"
baseValueOverlay.TextColor3 = Color3.fromRGB(255, 255, 255)
baseValueOverlay.TextStrokeTransparency = 0.55
baseValueOverlay.TextSize = 11
baseValueOverlay.TextXAlignment = Enum.TextXAlignment.Right
baseValueOverlay.ZIndex = 4
baseValueOverlay.Parent = baseBarBg

-- Subtle contextual notice strip below Base Health (Boss alert / Game Over / Base Under Attack)
local alertBanner = Instance.new("TextLabel")
alertBanner.Name = "AlertBanner"
alertBanner.AnchorPoint = Vector2.new(0.5, 0)
alertBanner.Position = UDim2.new(0.5, 0, 0, 74)
alertBanner.Size = UDim2.fromOffset(460, 26)
alertBanner.BackgroundColor3 = COLOR_SURFACE
alertBanner.BackgroundTransparency = 0.16
alertBanner.BorderSizePixel = 0
alertBanner.Font = Enum.Font.GothamBold
alertBanner.Text = ""
alertBanner.TextColor3 = COLOR_TEXT_PRIMARY
alertBanner.TextSize = 12
alertBanner.Visible = false
alertBanner.Parent = hudGui
addCorner(alertBanner, 5)
local alertStroke = addStroke(alertBanner, COLOR_BORDER, 1, 0.25)

-- Clean flat Start Next Wave button during Intermission
local skipBtn = Instance.new("TextButton")
skipBtn.Name = "SkipIntermissionBtn"
skipBtn.AnchorPoint = Vector2.new(0.5, 0)
skipBtn.Position = UDim2.new(0.5, 0, 0, 72)
skipBtn.Size = UDim2.fromOffset(172, 28)
skipBtn.BackgroundColor3 = COLOR_GREEN_BTN
skipBtn.BorderSizePixel = 0
skipBtn.Font = Enum.Font.GothamBold
skipBtn.Text = "Start Next Wave"
skipBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
skipBtn.TextSize = 12
skipBtn.Visible = false
skipBtn.AutoButtonColor = true
skipBtn.Parent = hudGui
addCorner(skipBtn, 6)

skipBtn.MouseButton1Click:Connect(function()
	skipIntermissionRemote:FireServer()
	skipBtn.Visible = false
end)

-- Optional button shown during Open Exploration after Wave 5 to launch Endless Wave 6+
local startEndlessBtn = Instance.new("TextButton")
startEndlessBtn.Name = "StartEndlessWaveBtn"
startEndlessBtn.AnchorPoint = Vector2.new(0.5, 0)
startEndlessBtn.Position = UDim2.new(0.5, 0, 0, 72)
startEndlessBtn.Size = UDim2.fromOffset(216, 28)
startEndlessBtn.BackgroundColor3 = Color3.fromRGB(224, 134, 34)
startEndlessBtn.BorderSizePixel = 0
startEndlessBtn.Font = Enum.Font.GothamBold
startEndlessBtn.Text = "Start Endless Wave 6"
startEndlessBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
startEndlessBtn.TextSize = 12
startEndlessBtn.Visible = false
startEndlessBtn.AutoButtonColor = true
startEndlessBtn.Parent = hudGui
addCorner(startEndlessBtn, 6)
addStroke(startEndlessBtn, Color3.fromRGB(255, 198, 108), 1, 0.25)

startEndlessBtn.MouseButton1Click:Connect(function()
	startEndlessWaveRemote:FireServer()
	startEndlessBtn.Visible = false
end)

-- =========================================================================
-- BOTTOM-CENTER: AUTHENTIC ROBLOX BACKPACK INVENTORY BAR
-- =========================================================================
local backpackFrame = Instance.new("Frame")
backpackFrame.Name = "RobloxBackpack"
backpackFrame.AnchorPoint = Vector2.new(0.5, 1)
backpackFrame.Position = UDim2.new(0.5, 0, 1, -12)
backpackFrame.Size = UDim2.fromOffset(576, 66)
backpackFrame.BackgroundTransparency = 1
backpackFrame.Parent = hudGui

local backpackLayout = Instance.new("UIListLayout")
backpackLayout.FillDirection = Enum.FillDirection.Horizontal
backpackLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
backpackLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
backpackLayout.Padding = UDim.new(0, 4)
backpackLayout.SortOrder = Enum.SortOrder.LayoutOrder
backpackLayout.Parent = backpackFrame

type BackpackSlot = {
	Button: TextButton,
	Stroke: UIStroke,
	KeyLabel: TextLabel,
	NameLabel: TextLabel,
	SelectedBar: Frame,
	Icon: ViewportFrame,
	Owned: boolean,
	Equipped: boolean,
}
local backpackSlots: { [string]: BackpackSlot } = {}

for idx, weaponId in ipairs(GameConfig.WeaponOrder) do
	local cfg = GameConfig.Weapons[weaponId]
	local slotBtn = Instance.new("TextButton")
	slotBtn.Name = "Slot_" .. tostring(idx) .. "_" .. weaponId
	slotBtn.LayoutOrder = idx
	slotBtn.Size = UDim2.fromOffset(48, 62)
	slotBtn.BackgroundColor3 = COLOR_SURFACE
	slotBtn.BackgroundTransparency = 0.2
	slotBtn.BorderSizePixel = 0
	slotBtn.Text = ""
	slotBtn.AutoButtonColor = false
	slotBtn.Parent = backpackFrame
	addCorner(slotBtn, 6)
	local slotStroke = addStroke(slotBtn, COLOR_BORDER, 1, 0.25)

	-- Classic top-left slot number (1-4)
	local keyLbl = Instance.new("TextLabel")
	keyLbl.Name = "SlotNumber"
	keyLbl.Position = UDim2.new(0, 6, 0, 4)
	keyLbl.Size = UDim2.fromOffset(16, 14)
	keyLbl.BackgroundTransparency = 1
	keyLbl.Font = Enum.Font.GothamBold
	keyLbl.Text = (idx == 10) and "-" or tostring(idx)
	keyLbl.TextColor3 = COLOR_TEXT_SECONDARY
	keyLbl.TextSize = 11
	keyLbl.TextXAlignment = Enum.TextXAlignment.Left
	keyLbl.ZIndex = 3
	keyLbl.Parent = slotBtn

	-- Native Roblox 3D ViewportFrame weapon silhouette icon
	local icon = WeaponIconFactory.CreateIcon(
		weaponId,
		slotBtn,
		UDim2.new(1, -10, 1, -24),
		UDim2.new(0, 5, 0, 10)
	)
	icon.ZIndex = 2

	-- Clean bottom weapon short label / price when locked
	local nameLbl = Instance.new("TextLabel")
	nameLbl.Name = "SlotLabel"
	nameLbl.AnchorPoint = Vector2.new(0.5, 1)
	nameLbl.Position = UDim2.new(0.5, 0, 1, -5)
	nameLbl.Size = UDim2.new(1, -8, 0, 13)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.SourceSansSemibold
	nameLbl.Text = cfg.ShortName or weaponId
	nameLbl.TextColor3 = COLOR_TEXT_SECONDARY
	nameLbl.TextSize = 12
	nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
	nameLbl.ZIndex = 3
	nameLbl.Parent = slotBtn

	-- Clean subtle white selection indicator bar at bottom of equipped slot
	local selBar = Instance.new("Frame")
	selBar.Name = "SelectedIndicator"
	selBar.AnchorPoint = Vector2.new(0.5, 1)
	selBar.Position = UDim2.new(0.5, 0, 1, -1)
	selBar.Size = UDim2.new(0.65, 0, 0, 2)
	selBar.BackgroundColor3 = COLOR_BORDER_SELECTED
	selBar.BorderSizePixel = 0
	selBar.Visible = false
	selBar.ZIndex = 4
	selBar.Parent = slotBtn
	addCorner(selBar, 1)

	local slotRecord: BackpackSlot = {
		Button = slotBtn,
		Stroke = slotStroke,
		KeyLabel = keyLbl,
		NameLabel = nameLbl,
		SelectedBar = selBar,
		Icon = icon,
		Owned = (weaponId == "Pistol"),
		Equipped = (weaponId == "Pistol"),
	}
	backpackSlots[weaponId] = slotRecord

	slotBtn.MouseEnter:Connect(function()
		if not slotRecord.Equipped then
			slotBtn.BackgroundColor3 = slotRecord.Owned and COLOR_SLOT_HOVER or Color3.fromRGB(26, 28, 32)
		end
	end)
	slotBtn.MouseLeave:Connect(function()
		if not slotRecord.Equipped then
			slotBtn.BackgroundColor3 = slotRecord.Owned and COLOR_SURFACE or COLOR_SURFACE_DARK
		end
	end)
	slotBtn.MouseButton1Click:Connect(function()
		if slotRecord.Owned then
			equipWeaponRemote:FireServer(weaponId)
		elseif cfg.LootOnly then
			localPlayer:SetAttribute("OuterWorldHint", weaponId)
		else
			-- Clicking a locked weapon slot opens the Armory Shop directly
			localPlayer:SetAttribute("ShopOpen", true)
		end
	end)
end

-- Dynamic Slot [0]: Mythical Black Market Weapon Slot (cycles all 10 Mythical Black Market guns!)
local MYTHICAL_ORDER = { "VoidReaper", "HellfireMinigun", "Thunderstrike", "ShadowExecutioner", "ApocalypseLauncher", "HyperionRailgun", "CryoCannon", "SolarisLance", "NemesisGauss", "AegisValkyrie" }
local ownedMythicalsList: { string } = {}
local displayedMythicalId = ""
local activeWeaponClientId = "Pistol"

local mythBtn = Instance.new("TextButton")
mythBtn.Name = "Slot_0_Mythical"
mythBtn.LayoutOrder = 11
mythBtn.Size = UDim2.fromOffset(48, 62)
mythBtn.BackgroundColor3 = Color3.fromRGB(30, 27, 24)
mythBtn.BackgroundTransparency = 0.14
mythBtn.BorderSizePixel = 0
mythBtn.Text = ""
mythBtn.AutoButtonColor = false
mythBtn.Visible = false
mythBtn.Parent = backpackFrame
addCorner(mythBtn, 5)
local mythStroke = addStroke(mythBtn, Color3.fromRGB(192, 152, 82), 1.3, 0.18)

local mythKeyLbl = Instance.new("TextLabel")
mythKeyLbl.Name = "SlotNumber"
mythKeyLbl.Position = UDim2.new(0, 6, 0, 4)
mythKeyLbl.Size = UDim2.fromOffset(16, 14)
mythKeyLbl.BackgroundTransparency = 1
mythKeyLbl.Font = Enum.Font.GothamBold
mythKeyLbl.Text = "0"
mythKeyLbl.TextColor3 = Color3.fromRGB(224, 188, 112)
mythKeyLbl.TextSize = 11
mythKeyLbl.TextXAlignment = Enum.TextXAlignment.Left
mythKeyLbl.ZIndex = 3
mythKeyLbl.Parent = mythBtn

local mythIconHolder = Instance.new("Frame")
mythIconHolder.Name = "MythicalIconHolder"
mythIconHolder.Size = UDim2.new(1, -10, 1, -24)
mythIconHolder.Position = UDim2.new(0, 5, 0, 10)
mythIconHolder.BackgroundTransparency = 1
mythIconHolder.ZIndex = 2
mythIconHolder.Parent = mythBtn

local mythNameLbl = Instance.new("TextLabel")
mythNameLbl.Name = "SlotLabel"
mythNameLbl.AnchorPoint = Vector2.new(0.5, 1)
mythNameLbl.Position = UDim2.new(0.5, 0, 1, -5)
mythNameLbl.Size = UDim2.new(1, -8, 0, 13)
mythNameLbl.BackgroundTransparency = 1
mythNameLbl.Font = Enum.Font.GothamBold
mythNameLbl.Text = "MYTH"
mythNameLbl.TextColor3 = Color3.fromRGB(232, 168, 255)
mythNameLbl.TextSize = 10
mythNameLbl.TextTruncate = Enum.TextTruncate.AtEnd
mythNameLbl.ZIndex = 3
mythNameLbl.Parent = mythBtn

local mythSelBar = Instance.new("Frame")
mythSelBar.Name = "SelectedIndicator"
mythSelBar.AnchorPoint = Vector2.new(0.5, 1)
mythSelBar.Position = UDim2.new(0.5, 0, 1, -1)
mythSelBar.Size = UDim2.new(0.65, 0, 0, 2)
mythSelBar.BackgroundColor3 = Color3.fromRGB(255, 224, 102)
mythSelBar.BorderSizePixel = 0
mythSelBar.Visible = false
mythSelBar.ZIndex = 4
mythSelBar.Parent = mythBtn
addCorner(mythSelBar, 1)

mythBtn.MouseButton1Click:Connect(function()
	if #ownedMythicalsList == 0 then return end
	local targetId = ownedMythicalsList[1]
	for idx, mid in ipairs(ownedMythicalsList) do
		if mid == activeWeaponClientId then
			targetId = ownedMythicalsList[(idx % #ownedMythicalsList) + 1]
			break
		end
	end
	if targetId ~= activeWeaponClientId then
		equipWeaponRemote:FireServer(targetId)
	end
end)

-- =========================================================================
-- BOTTOM-RIGHT: CLEAN GUN INFORMATION CARD
-- =========================================================================
local gunPanel = Instance.new("TextButton")
gunPanel.Name = "GunInfoPanel"
gunPanel.AnchorPoint = Vector2.new(1, 1)
gunPanel.Position = UDim2.new(1, -16, 1, -12)
gunPanel.Size = UDim2.fromOffset(224, 94)
gunPanel.BackgroundColor3 = COLOR_SURFACE
gunPanel.BackgroundTransparency = 0.16
gunPanel.BorderSizePixel = 0
gunPanel.Text = ""
gunPanel.AutoButtonColor = false
gunPanel.Parent = hudGui
addCorner(gunPanel, 6)
addStroke(gunPanel, COLOR_BORDER, 1, 0.2)

local gunPad = Instance.new("UIPadding")
gunPad.PaddingLeft = UDim.new(0, 12)
gunPad.PaddingRight = UDim.new(0, 12)
gunPad.PaddingTop = UDim.new(0, 8)
gunPad.PaddingBottom = UDim.new(0, 8)
gunPad.Parent = gunPanel

-- Tapping the Gun Info card also triggers Reload (convenient on mobile/tablet)
gunPanel.MouseButton1Click:Connect(function()
	reloadWeaponRemote:FireServer()
end)

local gunHeaderRow = Instance.new("Frame")
gunHeaderRow.Size = UDim2.new(1, 0, 0, 16)
gunHeaderRow.BackgroundTransparency = 1
gunHeaderRow.Parent = gunPanel

local gunNameLabel = Instance.new("TextLabel")
gunNameLabel.Size = UDim2.new(0.72, 0, 1, 0)
gunNameLabel.BackgroundTransparency = 1
gunNameLabel.Font = Enum.Font.GothamBold
gunNameLabel.Text = "M9 Tactical"
gunNameLabel.TextColor3 = COLOR_TEXT_PRIMARY
gunNameLabel.TextSize = 13
gunNameLabel.TextXAlignment = Enum.TextXAlignment.Left
gunNameLabel.TextTruncate = Enum.TextTruncate.AtEnd
gunNameLabel.Parent = gunHeaderRow

local fireModeLabel = Instance.new("TextLabel")
fireModeLabel.Position = UDim2.fromScale(0.72, 0)
fireModeLabel.Size = UDim2.new(0.28, 0, 1, 0)
fireModeLabel.BackgroundTransparency = 1
fireModeLabel.Font = Enum.Font.SourceSansSemibold
fireModeLabel.Text = "Semi"
fireModeLabel.TextColor3 = COLOR_TEXT_MUTED
fireModeLabel.TextSize = 12
fireModeLabel.TextXAlignment = Enum.TextXAlignment.Right
fireModeLabel.Parent = gunHeaderRow

-- Current Ammo / Reserve Ammo + Reload Status row
local ammoRow = Instance.new("Frame")
ammoRow.Position = UDim2.new(0, 0, 0, 20)
ammoRow.Size = UDim2.new(1, 0, 0, 30)
ammoRow.BackgroundTransparency = 1
ammoRow.Parent = gunPanel

local ammoCountGroup = Instance.new("Frame")
ammoCountGroup.Size = UDim2.new(0.58, 0, 1, 0)
ammoCountGroup.BackgroundTransparency = 1
ammoCountGroup.Parent = ammoRow

local ammoGroupLayout = Instance.new("UIListLayout")
ammoGroupLayout.FillDirection = Enum.FillDirection.Horizontal
ammoGroupLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
ammoGroupLayout.Padding = UDim.new(0, 4)
ammoGroupLayout.SortOrder = Enum.SortOrder.LayoutOrder
ammoGroupLayout.Parent = ammoCountGroup

local magAmmoLabel = Instance.new("TextLabel")
magAmmoLabel.LayoutOrder = 1
magAmmoLabel.AutomaticSize = Enum.AutomaticSize.X
magAmmoLabel.Size = UDim2.new(0, 0, 0, 28)
magAmmoLabel.BackgroundTransparency = 1
magAmmoLabel.Font = Enum.Font.GothamBold
magAmmoLabel.Text = "12"
magAmmoLabel.TextColor3 = COLOR_TEXT_PRIMARY
magAmmoLabel.TextSize = 25
magAmmoLabel.TextYAlignment = Enum.TextYAlignment.Bottom
magAmmoLabel.Parent = ammoCountGroup

local ammoSepLabel = Instance.new("TextLabel")
ammoSepLabel.LayoutOrder = 2
ammoSepLabel.AutomaticSize = Enum.AutomaticSize.X
ammoSepLabel.Size = UDim2.new(0, 0, 0, 24)
ammoSepLabel.BackgroundTransparency = 1
ammoSepLabel.Font = Enum.Font.SourceSans
ammoSepLabel.Text = "/"
ammoSepLabel.TextColor3 = COLOR_TEXT_MUTED
ammoSepLabel.TextSize = 18
ammoSepLabel.TextYAlignment = Enum.TextYAlignment.Bottom
ammoSepLabel.Parent = ammoCountGroup

local reserveAmmoLabel = Instance.new("TextLabel")
reserveAmmoLabel.LayoutOrder = 3
reserveAmmoLabel.AutomaticSize = Enum.AutomaticSize.X
reserveAmmoLabel.Size = UDim2.new(0, 0, 0, 23)
reserveAmmoLabel.BackgroundTransparency = 1
reserveAmmoLabel.Font = Enum.Font.GothamMedium
reserveAmmoLabel.Text = "120"
reserveAmmoLabel.TextColor3 = COLOR_TEXT_SECONDARY
reserveAmmoLabel.TextSize = 16
reserveAmmoLabel.TextYAlignment = Enum.TextYAlignment.Bottom
reserveAmmoLabel.Parent = ammoCountGroup

local reloadStatusLabel = Instance.new("TextLabel")
reloadStatusLabel.Position = UDim2.fromScale(0.56, 0)
reloadStatusLabel.Size = UDim2.new(0.44, 0, 1, 0)
reloadStatusLabel.BackgroundTransparency = 1
reloadStatusLabel.Font = Enum.Font.SourceSansSemibold
reloadStatusLabel.Text = "Ready"
reloadStatusLabel.TextColor3 = COLOR_TEXT_SECONDARY
reloadStatusLabel.TextSize = 13
reloadStatusLabel.TextXAlignment = Enum.TextXAlignment.Right
reloadStatusLabel.TextYAlignment = Enum.TextYAlignment.Bottom
reloadStatusLabel.Parent = ammoRow

-- Stat-Trak™ Active 3D Skin & Session Kill Telemetry row (authentic military weapon card!)
local skinTelemetryRow = Instance.new("Frame")
skinTelemetryRow.Name = "SkinTelemetryRow"
skinTelemetryRow.AnchorPoint = Vector2.new(0, 1)
skinTelemetryRow.Position = UDim2.new(0, 0, 1, -8)
skinTelemetryRow.Size = UDim2.new(1, 0, 0, 14)
skinTelemetryRow.BackgroundTransparency = 1
skinTelemetryRow.Parent = gunPanel

local skinSwatchDot = Instance.new("Frame")
skinSwatchDot.Name = "SkinSwatchDot"
skinSwatchDot.AnchorPoint = Vector2.new(0, 0.5)
skinSwatchDot.Position = UDim2.new(0, 0, 0.5, 0)
skinSwatchDot.Size = UDim2.fromOffset(8, 8)
skinSwatchDot.BackgroundColor3 = Color3.fromRGB(92, 98, 108)
skinSwatchDot.BorderSizePixel = 0
skinSwatchDot.Parent = skinTelemetryRow
addCorner(skinSwatchDot, 4)

local skinTelemetryLabel = Instance.new("TextLabel")
skinTelemetryLabel.Name = "SkinTelemetryLabel"
skinTelemetryLabel.Position = UDim2.new(0, 12, 0, 0)
skinTelemetryLabel.Size = UDim2.new(1, -12, 1, 0)
skinTelemetryLabel.BackgroundTransparency = 1
skinTelemetryLabel.Font = Enum.Font.GothamBold
skinTelemetryLabel.Text = "FACTORY ISSUE  •  STAT-TRAK 0"
skinTelemetryLabel.TextColor3 = COLOR_TEXT_MUTED
skinTelemetryLabel.TextSize = 10
skinTelemetryLabel.TextTruncate = Enum.TextTruncate.AtEnd
skinTelemetryLabel.TextXAlignment = Enum.TextXAlignment.Left
skinTelemetryLabel.Parent = skinTelemetryRow

local currentStatTrakKills = 0
local currentSkinDisplayName = "FACTORY ISSUE"
local function refreshSkinTelemetry()
	skinTelemetryLabel.Text = string.format("%s  •  STAT-TRAK %d", string.upper(currentSkinDisplayName), currentStatTrakKills)
end

-- Clean thin ammo / reload progress indicator
local reloadBarBg = Instance.new("Frame")
reloadBarBg.AnchorPoint = Vector2.new(0, 1)
reloadBarBg.Position = UDim2.new(0, 0, 1, 0)
reloadBarBg.Size = UDim2.new(1, 0, 0, 4)
reloadBarBg.BackgroundColor3 = COLOR_TROUGH
reloadBarBg.BorderSizePixel = 0
reloadBarBg.Parent = gunPanel
addCorner(reloadBarBg, 2)

local reloadBarFill = Instance.new("Frame")
reloadBarFill.Size = UDim2.fromScale(1, 1)
reloadBarFill.BackgroundColor3 = Color3.fromRGB(220, 224, 230)
reloadBarFill.BorderSizePixel = 0
reloadBarFill.Parent = reloadBarBg
addCorner(reloadBarFill, 2)

-- =========================================================================
-- BOTTOM-LEFT: SYMMETRICAL SURVIVOR STATUS & SHOP PANEL
-- =========================================================================
local survivorPanel = Instance.new("Frame")
survivorPanel.Name = "SurvivorPanel"
survivorPanel.AnchorPoint = Vector2.new(0, 1)
survivorPanel.Position = UDim2.new(0, 16, 1, -12)
survivorPanel.Size = UDim2.fromOffset(252, 92)
survivorPanel.BackgroundColor3 = COLOR_SURFACE
survivorPanel.BackgroundTransparency = 0.16
survivorPanel.BorderSizePixel = 0
survivorPanel.Parent = hudGui
addCorner(survivorPanel, 6)
addStroke(survivorPanel, COLOR_BORDER, 1, 0.2)

local survPad = Instance.new("UIPadding")
survPad.PaddingLeft = UDim.new(0, 10)
survPad.PaddingRight = UDim.new(0, 10)
survPad.PaddingTop = UDim.new(0, 6)
survPad.PaddingBottom = UDim.new(0, 6)
survPad.Parent = survivorPanel

local survTopRow = Instance.new("Frame")
survTopRow.Size = UDim2.new(1, 0, 0, 16)
survTopRow.BackgroundTransparency = 1
survTopRow.Parent = survivorPanel

local coinsLabel = Instance.new("TextLabel")
coinsLabel.Size = UDim2.new(0.42, 0, 1, 0)
coinsLabel.BackgroundTransparency = 1
coinsLabel.Font = Enum.Font.GothamBold
coinsLabel.Text = "$1000000"
coinsLabel.TextColor3 = COLOR_GOLD
coinsLabel.TextSize = 12
coinsLabel.TextXAlignment = Enum.TextXAlignment.Left
coinsLabel.Parent = survTopRow

local blackCoinsLabel = Instance.new("TextLabel")
blackCoinsLabel.Name = "BlackCoinsLabel"
blackCoinsLabel.Position = UDim2.fromScale(0.42, 0)
blackCoinsLabel.Size = UDim2.new(0.28, 0, 1, 0)
blackCoinsLabel.BackgroundTransparency = 1
blackCoinsLabel.Font = Enum.Font.GothamBold
blackCoinsLabel.Text = "BC: 0"
blackCoinsLabel.TextColor3 = Color3.fromRGB(204, 128, 255)
blackCoinsLabel.TextSize = 12
blackCoinsLabel.TextXAlignment = Enum.TextXAlignment.Center
blackCoinsLabel.Parent = survTopRow

local killsLabel = Instance.new("TextLabel")
killsLabel.Position = UDim2.fromScale(0.70, 0)
killsLabel.Size = UDim2.new(0.30, 0, 1, 0)
killsLabel.BackgroundTransparency = 1
killsLabel.Font = Enum.Font.SourceSansSemibold
killsLabel.Text = "Kills: 0"
killsLabel.TextColor3 = COLOR_TEXT_SECONDARY
killsLabel.TextSize = 12
killsLabel.TextXAlignment = Enum.TextXAlignment.Right
killsLabel.Parent = survTopRow

-- Armor Shield bar (shown cleanly above HP when player has armor)
local armorBg = Instance.new("Frame")
armorBg.Name = "ArmorBar"
armorBg.Position = UDim2.new(0, 0, 0, 20)
armorBg.Size = UDim2.new(1, 0, 0, 10)
armorBg.BackgroundColor3 = Color3.fromRGB(26, 36, 48)
armorBg.BorderSizePixel = 0
armorBg.ClipsDescendants = true
armorBg.Visible = false
armorBg.Parent = survivorPanel
addCorner(armorBg, 3)

local armorFill = Instance.new("Frame")
armorFill.Size = UDim2.fromScale(1, 1)
armorFill.BackgroundColor3 = Color3.fromRGB(86, 146, 186)
armorFill.BorderSizePixel = 0
armorFill.Parent = armorBg
addCorner(armorFill, 3)

local armorText = Instance.new("TextLabel")
armorText.Size = UDim2.fromScale(1, 1)
armorText.BackgroundTransparency = 1
armorText.Font = Enum.Font.GothamBold
armorText.Text = "ARMOR 0 / 0"
armorText.TextColor3 = Color3.fromRGB(232, 248, 255)
armorText.TextSize = 9
armorText.ZIndex = 2
armorText.Parent = armorBg

-- Survivor Health bar with clean trailing damage bar + low-HP critical pulse border
local hpBg = Instance.new("Frame")
hpBg.Position = UDim2.new(0, 0, 0, 24)
hpBg.Size = UDim2.new(1, 0, 0, 24)
hpBg.BackgroundColor3 = COLOR_TROUGH
hpBg.BorderSizePixel = 0
hpBg.ClipsDescendants = true
hpBg.Parent = survivorPanel
addCorner(hpBg, 4)
local hpCriticalStroke = addStroke(hpBg, COLOR_CRITICAL, 1.5, 1)

local hpTrail = Instance.new("Frame")
hpTrail.Size = UDim2.fromScale(1, 1)
hpTrail.BackgroundColor3 = Color3.fromRGB(238, 198, 198)
hpTrail.BorderSizePixel = 0
hpTrail.ZIndex = 2
hpTrail.Parent = hpBg
addCorner(hpTrail, 4)

local hpFill = Instance.new("Frame")
hpFill.Size = UDim2.fromScale(1, 1)
hpFill.BackgroundColor3 = COLOR_HEALTHY
hpFill.BorderSizePixel = 0
hpFill.ZIndex = 3
hpFill.Parent = hpBg
addCorner(hpFill, 4)

local hpText = Instance.new("TextLabel")
hpText.Size = UDim2.fromScale(1, 1)
hpText.BackgroundTransparency = 1
hpText.Font = Enum.Font.GothamBold
hpText.Text = "HP  100 / 100"
hpText.TextColor3 = Color3.fromRGB(255, 255, 255)
hpText.TextStrokeTransparency = 0.55
hpText.TextSize = 11
hpText.ZIndex = 4
hpText.Parent = hpBg

-- Bottom row: Turrets + Sprint tag + Shop [B] button
local survBottomRow = Instance.new("Frame")
survBottomRow.AnchorPoint = Vector2.new(0, 1)
survBottomRow.Position = UDim2.new(0, 0, 1, 0)
survBottomRow.Size = UDim2.new(1, 0, 0, 22)
survBottomRow.BackgroundTransparency = 1
survBottomRow.Parent = survivorPanel

local metaLabel = Instance.new("TextLabel")
metaLabel.Size = UDim2.new(1, -82, 1, 0)
metaLabel.BackgroundTransparency = 1
metaLabel.Font = Enum.Font.SourceSansSemibold
metaLabel.Text = "Turrets 0/4"
metaLabel.TextColor3 = COLOR_TEXT_SECONDARY
metaLabel.TextSize = 12
metaLabel.TextXAlignment = Enum.TextXAlignment.Left
metaLabel.TextTruncate = Enum.TextTruncate.AtEnd
metaLabel.Parent = survBottomRow

local sprintTag = Instance.new("TextLabel")
sprintTag.Name = "SprintTag"
sprintTag.AnchorPoint = Vector2.new(1, 0.5)
sprintTag.Position = UDim2.new(1, -84, 0.5, 0)
sprintTag.Size = UDim2.fromOffset(44, 16)
sprintTag.BackgroundColor3 = Color3.fromRGB(52, 58, 66)
sprintTag.BorderSizePixel = 0
sprintTag.Font = Enum.Font.GothamBold
sprintTag.Text = "Sprint"
sprintTag.TextColor3 = COLOR_TEXT_PRIMARY
sprintTag.TextSize = 10
sprintTag.Visible = false
sprintTag.Parent = survBottomRow
addCorner(sprintTag, 4)

localPlayer:GetAttributeChangedSignal("LocalSprinting"):Connect(function()
	sprintTag.Visible = (localPlayer:GetAttribute("LocalSprinting") == true)
end)

local shopBtn = Instance.new("TextButton")
shopBtn.Name = "ShopToggleButton"
shopBtn.AnchorPoint = Vector2.new(1, 0.5)
shopBtn.Position = UDim2.new(1, 0, 0.5, 0)
shopBtn.Size = UDim2.fromOffset(66, 22)
shopBtn.BackgroundColor3 = COLOR_BLUE
shopBtn.BorderSizePixel = 0
shopBtn.Font = Enum.Font.GothamBold
shopBtn.Text = "Shop [B]"
shopBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
shopBtn.TextSize = 11
shopBtn.AutoButtonColor = true
shopBtn.Parent = survBottomRow
addCorner(shopBtn, 5)

local loadoutBtn = Instance.new("TextButton")
loadoutBtn.Name = "LoadoutToggleButton"
loadoutBtn.AnchorPoint = Vector2.new(1, 0.5)
loadoutBtn.Position = UDim2.new(1, -70, 0.5, 0)
loadoutBtn.Size = UDim2.fromOffset(64, 22)
loadoutBtn.BackgroundColor3 = Color3.fromRGB(64, 72, 86)
loadoutBtn.BorderSizePixel = 0
loadoutBtn.Font = Enum.Font.GothamBold
loadoutBtn.Text = "Gear [I]"
loadoutBtn.TextColor3 = Color3.fromRGB(242, 246, 252)
loadoutBtn.TextSize = 11
loadoutBtn.AutoButtonColor = true
loadoutBtn.Parent = survBottomRow
addCorner(loadoutBtn, 5)

loadoutBtn.MouseButton1Click:Connect(function()
	local isOpen = localPlayer:GetAttribute("LoadoutOpen") == true
	localPlayer:SetAttribute("LoadoutOpen", not isOpen)
end)

shopBtn.MouseButton1Click:Connect(function()
	local isOpen = localPlayer:GetAttribute("ShopOpen") == true
	localPlayer:SetAttribute("ShopOpen", not isOpen)
end)

-- =========================================================================
-- RIGHT-SIDE CLEAN NOTIFICATION FEED & DOWNED NOTICE (docks cleanly below TacticalRadar!)
-- =========================================================================
local feedContainer = Instance.new("Frame")
feedContainer.Name = "EventFeed"
feedContainer.AnchorPoint = Vector2.new(1, 0)
feedContainer.Position = UDim2.new(1, -16, 0, (localPlayer:GetAttribute("RadarVisible") == false) and 44 or 186)
feedContainer.Size = UDim2.fromOffset(280, 160)
feedContainer.BackgroundTransparency = 1
feedContainer.Parent = hudGui

localPlayer:GetAttributeChangedSignal("RadarVisible"):Connect(function()
	local targetY = (localPlayer:GetAttribute("RadarVisible") == false) and 44 or 186
	TweenService:Create(feedContainer, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.new(1, -16, 0, targetY),
	}):Play()
end)

local feedLayout = Instance.new("UIListLayout")
feedLayout.SortOrder = Enum.SortOrder.LayoutOrder
feedLayout.VerticalAlignment = Enum.VerticalAlignment.Top
feedLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
feedLayout.Padding = UDim.new(0, 5)
feedLayout.Parent = feedContainer

local feedCounter = 0
local function pushFeedToast(text: string, color: Color3)
	feedCounter += 1
	local toast = Instance.new("TextLabel")
	toast.LayoutOrder = -feedCounter
	toast.AutomaticSize = Enum.AutomaticSize.X
	toast.Size = UDim2.fromOffset(0, 24)
	toast.BackgroundColor3 = COLOR_SURFACE
	toast.BackgroundTransparency = 0.22
	toast.BorderSizePixel = 0
	toast.Font = Enum.Font.SourceSansSemibold
	toast.Text = text
	toast.TextColor3 = color
	toast.TextSize = 13
	toast.Parent = feedContainer
	addCorner(toast, 5)
	addStroke(toast, COLOR_BORDER, 1, 0.35)

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = toast

	local labels: { TextLabel } = {}
	for _, c in ipairs(feedContainer:GetChildren()) do
		if c:IsA("TextLabel") then
			table.insert(labels, c)
		end
	end
	if #labels > 4 then
		table.sort(labels, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		labels[#labels]:Destroy()
	end

	task.delay(3.8, function()
		if toast.Parent then
			TweenService:Create(toast, TweenInfo.new(0.4), {
				BackgroundTransparency = 1,
				TextTransparency = 1,
			}):Play()
			task.delay(0.45, function()
				if toast.Parent then
					toast:Destroy()
				end
			end)
		end
	end)
end

local downedBanner = Instance.new("TextLabel")
downedBanner.Name = "DownedBanner"
downedBanner.AnchorPoint = Vector2.new(0.5, 0.5)
downedBanner.Position = UDim2.new(0.5, 0, 0.76, 0)
downedBanner.Size = UDim2.fromOffset(360, 36)
downedBanner.BackgroundColor3 = Color3.fromRGB(110, 26, 28)
downedBanner.BackgroundTransparency = 0.14
downedBanner.BorderSizePixel = 0
downedBanner.Font = Enum.Font.GothamBold
downedBanner.Text = "You are downed — survive the wave to revive"
downedBanner.TextColor3 = Color3.fromRGB(255, 232, 232)
downedBanner.TextSize = 13
downedBanner.Visible = false
downedBanner.Parent = hudGui
addCorner(downedBanner, 6)
addStroke(downedBanner, COLOR_CRITICAL, 1, 0.2)

-- =========================================================================
-- LIVE CHARACTER HEALTH BINDING
-- =========================================================================
local healthConn: RBXScriptConnection? = nil
local maxHealthConn: RBXScriptConnection? = nil
local prevPlayerHp = 100
local isLowHpCritical = false

-- Gentle heartbeat warning pulse on Survivor HP bar whenever HP drops below 28%
task.spawn(function()
	local pulseOn = false
	while true do
		if isLowHpCritical then
			pulseOn = not pulseOn
			TweenService:Create(hpCriticalStroke, TweenInfo.new(0.42, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
				Transparency = pulseOn and 0.05 or 0.72,
			}):Play()
			task.wait(0.45)
		else
			if hpCriticalStroke.Transparency < 1 then
				hpCriticalStroke.Transparency = 1
			end
			task.wait(0.25)
		end
	end
end)

local function formatHpValue(val: number): string
	local rounded = math.floor(val * 100 + 0.5) / 100
	if math.abs(rounded - math.floor(rounded)) < 0.005 then
		return tostring(math.floor(rounded + 0.5))
	end
	local formatted = string.format("%.2f", rounded)
	formatted = string.gsub(formatted, "0$", "")
	return formatted
end

local function bindCharacterHealth(char: Model)
	if healthConn then
		healthConn:Disconnect()
		healthConn = nil
	end
	if maxHealthConn then
		maxHealthConn:Disconnect()
		maxHealthConn = nil
	end
	local hum = char:WaitForChild("Humanoid", 8)
	if not hum or not hum:IsA("Humanoid") then
		return
	end
	prevPlayerHp = hum.Health

	local function refreshHP()
		local hp = math.max(0, hum.Health)
		local maxHp = math.max(1, hum.MaxHealth)
		local ratio = math.clamp(hp / maxHp, 0, 1)
		local col = getHealthColor(ratio)

		TweenService:Create(hpFill, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(ratio, 1),
			BackgroundColor3 = col,
		}):Play()

		if hp < prevPlayerHp then
			TweenService:Create(hpTrail, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = UDim2.fromScale(ratio, 1),
			}):Play()
		else
			hpTrail.Size = UDim2.fromScale(ratio, 1)
		end

		prevPlayerHp = hp
		isLowHpCritical = (hp > 0 and ratio <= 0.28)
		hpText.Text = string.format("HP  %s / %s", formatHpValue(hp), formatHpValue(maxHp))
	end

	refreshHP()
	healthConn = hum.HealthChanged:Connect(refreshHP)
	maxHealthConn = hum:GetPropertyChangedSignal("MaxHealth"):Connect(refreshHP)
end

localPlayer.CharacterAdded:Connect(bindCharacterHealth)
if localPlayer.Character then
	task.spawn(bindCharacterHealth, localPlayer.Character)
end

-- Clean native expansion unlock notice (positioned cleanly below Intermission button)
local expansionNotice = Instance.new("TextLabel")
expansionNotice.Name = "ExpansionNotice"
expansionNotice.AnchorPoint = Vector2.new(0.5, 0)
expansionNotice.Position = UDim2.new(0.5, 0, 0, 108)
expansionNotice.Size = UDim2.fromOffset(360, 28)
expansionNotice.BackgroundColor3 = COLOR_SURFACE
expansionNotice.BackgroundTransparency = 0.12
expansionNotice.BorderSizePixel = 0
expansionNotice.Font = Enum.Font.GothamBold
expansionNotice.Text = ""
expansionNotice.TextColor3 = COLOR_TEXT_PRIMARY
expansionNotice.TextSize = 12
expansionNotice.Visible = false
expansionNotice.Parent = hudGui
addCorner(expansionNotice, 6)
addStroke(expansionNotice, Color3.fromRGB(78, 178, 212), 1.2, 0.15)

-- =========================================================================
-- BASE HEALTH DAMAGE FEEDBACK & STATE SYNC
-- =========================================================================
local prevCoreHp = GameConfig.Match.CoreMaxHP
local baseDamageToken = 0
local lastExpansionStage = 0
local expansionNoticeToken = 0
local lastAnnouncedWave = 0
local threatBannerToken = 0

local function showThreatBanner(message: string, accent: Color3, duration: number)
	threatBannerToken += 1
	local myToken = threatBannerToken
	alertBanner.Text = message
	alertBanner.TextColor3 = accent
	alertStroke.Color = accent
	alertBanner.TextTransparency = 0
	alertBanner.BackgroundTransparency = 0.14
	alertBanner.Visible = true

	if duration > 0 then
		task.delay(duration, function()
			if threatBannerToken ~= myToken then
				return
			end
			TweenService:Create(alertBanner, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				TextTransparency = 1,
				BackgroundTransparency = 1,
			}):Play()
			task.delay(0.5, function()
				if threatBannerToken == myToken then
					alertBanner.Visible = false
					alertBanner.TextTransparency = 0
					alertBanner.BackgroundTransparency = 0.16
				end
			end)
		end)
	end
end

local function showExpansionBanner(message: string)
	expansionNoticeToken += 1
	local myToken = expansionNoticeToken
	expansionNotice.Text = message
	expansionNotice.TextTransparency = 0
	expansionNotice.BackgroundTransparency = 0.12
	expansionNotice.Visible = true

	task.delay(4.5, function()
		if expansionNoticeToken ~= myToken then
			return
		end
		TweenService:Create(expansionNotice, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			TextTransparency = 1,
			BackgroundTransparency = 1,
		}):Play()
		task.delay(0.5, function()
			if expansionNoticeToken == myToken then
				expansionNotice.Visible = false
			end
		end)
	end)
end

local function triggerBaseDamageFeedback()
	baseDamageToken += 1
	local token = baseDamageToken

	baseStroke.Color = COLOR_CRITICAL
	baseStroke.Transparency = 0
	TweenService:Create(baseStroke, TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Color = COLOR_BORDER,
		Transparency = 0.2,
	}):Play()

	-- Subtle damped horizontal shake on the Base Health frame
	task.spawn(function()
		local offsets = { -3, 3, -2, 1, 0 }
		for _, dx in ipairs(offsets) do
			if baseDamageToken ~= token then
				return
			end
			baseHud.Position = UDim2.new(0.5, dx, 0, 8)
			task.wait(0.03)
		end
		baseHud.Position = UDim2.new(0.5, 0, 0, 8)
	end)
end

gameStateRemote.OnClientEvent:Connect(function(state)
	local wave = state.Wave or 0
	local expStage = state.ExpansionStage or 0
	local expPct = state.ExpansionPercent or 0
	local diffLabel = (typeof(state.DifficultyLabel) == "string" and state.DifficultyLabel ~= "") and state.DifficultyLabel or nil

	if wave > 0 and diffLabel then
		if expPct > 0 then
			waveLabel.Text = string.format("Wave %d • %s • Base %d%%", wave, diffLabel, expPct)
		else
			waveLabel.Text = string.format("Wave %d • %s", wave, diffLabel)
		end
	elseif expPct > 0 then
		waveLabel.Text = string.format("Wave %d • Base %d%%", wave, expPct)
	else
		waveLabel.Text = "Wave " .. tostring(wave)
	end

	-- Display clean expansion unlock notification once whenever a new stage is reached
	if expStage > lastExpansionStage then
		lastExpansionStage = expStage
		if typeof(state.ExpansionMessage) == "string" and state.ExpansionMessage ~= "" then
			showExpansionBanner(state.ExpansionMessage)
		end
	elseif expStage < lastExpansionStage then
		-- Reset tracker cleanly on match restart
		lastExpansionStage = expStage
		expansionNotice.Visible = false
	end

	local phase = state.Phase or "Waiting"
	local isIntermission = (phase == "Intermission")
	local isExploration = (phase == "Exploration")

	if phase == "Wave" then
		phaseStatusLabel.Text = tostring(state.ZombiesRemaining or 0) .. " Zombies Left"
		phaseStatusLabel.TextColor3 = Color3.fromRGB(235, 130, 120)
	elseif isIntermission then
		phaseStatusLabel.Text = "Intermission • " .. tostring(state.Timer or 0) .. "s"
		phaseStatusLabel.TextColor3 = COLOR_HEALTHY
	elseif isExploration then
		local tLeft = tonumber(state.Timer) or 0
		phaseStatusLabel.Text = (tLeft > 0) and ("Explore • " .. tostring(tLeft) .. "s") or "Outer World Open"
		phaseStatusLabel.TextColor3 = Color3.fromRGB(72, 240, 168)
	elseif phase == "UpgradeDraft" then
		phaseStatusLabel.Text = "Choose Upgrade!"
		phaseStatusLabel.TextColor3 = Color3.fromRGB(255, 198, 56)
	elseif phase == "Starting" then
		phaseStatusLabel.Text = "Starting in " .. tostring(state.Timer or 0) .. "s"
		phaseStatusLabel.TextColor3 = Color3.fromRGB(160, 205, 240)
	elseif phase == "GameOver" then
		phaseStatusLabel.Text = "Restarting in " .. tostring(state.Timer or 0) .. "s"
		phaseStatusLabel.TextColor3 = COLOR_CRITICAL
	else
		phaseStatusLabel.Text = "Waiting for players"
		phaseStatusLabel.TextColor3 = COLOR_TEXT_SECONDARY
	end

	-- Base Health bar update + trailing damage catch-up
	local coreHP = math.max(0, state.CoreHP or 0)
	local coreMax = math.max(1, state.CoreMaxHP or 1000)
	local ratio = math.clamp(coreHP / coreMax, 0, 1)
	local barColor = getHealthColor(ratio)

	TweenService:Create(baseFill, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(ratio, 1),
		BackgroundColor3 = barColor,
	}):Play()

	if coreHP < prevCoreHp then
		triggerBaseDamageFeedback()
		TweenService:Create(baseTrailFill, TweenInfo.new(0.48, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(ratio, 1),
		}):Play()
	else
		baseTrailFill.Size = UDim2.fromScale(ratio, 1)
	end
	prevCoreHp = coreHP
	local evoLv = tonumber(state.BaseEvolutionLevel) or tonumber(Workspace:GetAttribute("BaseEvolutionLevel")) or 1
	baseTitleOverlay.Text = string.format("Fortress Lv.%d • Base HP", evoLv)
	baseValueOverlay.Text = string.format("%d / %d", coreHP, coreMax)

	-- Show wave threat alerts when new zombie types debut, plus persistent Boss / Game Over alerts
	skipBtn.Visible = isIntermission
	startEndlessBtn.Visible = isExploration
	if isExploration then
		startEndlessBtn.Text = "Start Wave " .. tostring(wave + 1) .. " Now"
	end
	if wave == 0 then
		lastAnnouncedWave = 0
	end

	if phase == "GameOver" then
		threatBannerToken += 1
		alertBanner.Visible = true
		alertBanner.TextTransparency = 0
		alertBanner.BackgroundTransparency = 0.16
		alertBanner.Text = state.BannerText or "Base Destroyed"
		alertBanner.TextColor3 = Color3.fromRGB(255, 185, 185)
		alertStroke.Color = COLOR_CRITICAL
	elseif phase == "Wave" and wave > 0 and (state.BossType ~= nil or wave % 5 == 0) then
		lastAnnouncedWave = wave
		threatBannerToken += 1
		alertBanner.Visible = true
		alertBanner.TextTransparency = 0
		alertBanner.BackgroundTransparency = 0.14
		alertBanner.Text = (typeof(state.WaveThreatAlert) == "string" and state.WaveThreatAlert ~= "")
			and state.WaveThreatAlert
			or "Boss Wave — Campaign Boss Incoming!"
		alertBanner.TextColor3 = (typeof(state.WaveThreatColor) == "Color3") and state.WaveThreatColor or Color3.fromRGB(232, 168, 255)
		alertStroke.Color = alertBanner.TextColor3
	elseif phase == "Wave" and wave > lastAnnouncedWave then
		lastAnnouncedWave = wave
		if typeof(state.WaveThreatAlert) == "string" and state.WaveThreatAlert ~= "" then
			local col = (typeof(state.WaveThreatColor) == "Color3") and state.WaveThreatColor or Color3.fromRGB(255, 192, 92)
			showThreatBanner(state.WaveThreatAlert, col, 5.5)
		end
	elseif phase ~= "Wave" then
		threatBannerToken += 1
		alertBanner.Visible = false
	end

	shopBtn.BackgroundColor3 = (isIntermission or isExploration) and COLOR_GREEN_BTN or COLOR_BLUE
end)

-- =========================================================================
-- BACKPACK & GUN INFO SYNC
-- =========================================================================
local activeReloadTween: Tween? = nil
local lastCoinsCount: number? = nil
local lastBlackCoinsCount: number? = nil
local currentSurvivorLevel = 1
local currentSurvivorRank = 1
local spawnFloatingGain: ((text: string, color: Color3) -> ())? = nil
local syncGlossyPills: ((coins: number, bc: number, lvl: number, rnk: number) -> ())? = nil

playerStateRemote.OnClientEvent:Connect(function(state)
	local newCoins = tonumber(state.Coins) or 0
	local newBC = tonumber(state.BlackCoins) or 0
	if lastCoinsCount ~= nil and newCoins > lastCoinsCount and spawnFloatingGain then
		spawnFloatingGain("+$" .. tostring(newCoins - lastCoinsCount), Color3.fromRGB(255, 224, 62))
	end
	if lastBlackCoinsCount ~= nil and newBC > lastBlackCoinsCount and spawnFloatingGain then
		spawnFloatingGain("+" .. tostring(newBC - lastBlackCoinsCount) .. " BC", Color3.fromRGB(224, 126, 255))
	end
	lastCoinsCount = newCoins
	lastBlackCoinsCount = newBC
	currentSurvivorLevel = tonumber(state.Level) or currentSurvivorLevel
	currentSurvivorRank = tonumber(state.Rank) or currentSurvivorRank

	coinsLabel.Text = "$" .. tostring(newCoins)
	blackCoinsLabel.Text = "BC: " .. tostring(newBC)
	if syncGlossyPills then
		syncGlossyPills(newCoins, newBC, currentSurvivorLevel, currentSurvivorRank)
	end
	currentStatTrakKills = tonumber(state.Kills) or 0
	killsLabel.Text = string.format("Lv.%d R%d • %dK", currentSurvivorLevel, currentSurvivorRank, currentStatTrakKills)
	refreshSkinTelemetry()

	local maxAr = tonumber(state.MaxArmor) or 0
	local curAr = tonumber(state.Armor) or 0
	if maxAr > 0 then
		armorBg.Visible = true
		armorFill.Size = UDim2.fromScale(math.clamp(curAr / maxAr, 0, 1), 1)
		armorText.Text = string.format("ARMOR %d / %d", curAr, maxAr)
		hpBg.Position = UDim2.new(0, 0, 0, 33)
		hpBg.Size = UDim2.new(1, 0, 0, 18)
	else
		armorBg.Visible = false
		hpBg.Position = UDim2.new(0, 0, 0, 24)
		hpBg.Size = UDim2.new(1, 0, 0, 24)
	end

	local dmgBonus = (state.DamageBonusLevel or 0) * 15
	if dmgBonus > 0 then
		metaLabel.Text = string.format("Turrets %d/%d • +%d%%", state.TurretsPlaced or 0, state.MaxTurrets or 4, dmgBonus)
	else
		metaLabel.Text = string.format("Turrets %d/%d", state.TurretsPlaced or 0, state.MaxTurrets or 4)
	end
	downedBanner.Visible = (state.IsDowned == true)

	-- Update Gun Information panel
	local activeId = state.ActiveWeapon or "Pistol"
	activeWeaponClientId = activeId
	local cfg = GameConfig.Weapons[activeId] or GameConfig.Weapons.Pistol
	gunNameLabel.Text = cfg.Name
	fireModeLabel.Text = cfg.Automatic and "Auto" or "Semi"

	local mag = state.AmmoInMag or 0
	local maxMag = math.max(1, state.MaxMag or cfg.MagSize)
	local reserve = state.ReserveAmmo or 0

	magAmmoLabel.Text = tostring(mag)
	reserveAmmoLabel.Text = tostring(reserve)
	reserveAmmoLabel.TextColor3 = (reserve <= 0 and activeId ~= "Pistol") and COLOR_CRITICAL or COLOR_TEXT_SECONDARY

	if state.IsReloading then
		magAmmoLabel.TextColor3 = COLOR_DAMAGED
		reloadStatusLabel.Text = "Reloading..."
		reloadStatusLabel.TextColor3 = COLOR_DAMAGED

		if activeReloadTween then
			activeReloadTween:Cancel()
		end
		reloadBarFill.Size = UDim2.fromScale(0, 1)
		reloadBarFill.BackgroundColor3 = COLOR_DAMAGED
		activeReloadTween = TweenService:Create(
			reloadBarFill,
			TweenInfo.new(state.ReloadTime or cfg.ReloadTime, Enum.EasingStyle.Linear),
			{ Size = UDim2.fromScale(1, 1) }
		)
		if activeReloadTween then
			activeReloadTween:Play()
		end
	else
		if activeReloadTween then
			activeReloadTween:Cancel()
			activeReloadTween = nil
		end

		local magRatio = math.clamp(mag / maxMag, 0, 1)
		reloadBarFill.Size = UDim2.fromScale(magRatio, 1)

		if mag <= 0 then
			magAmmoLabel.TextColor3 = COLOR_CRITICAL
			reloadBarFill.BackgroundColor3 = COLOR_CRITICAL
			if reserve <= 0 and activeId ~= "Pistol" then
				reloadStatusLabel.Text = "No Ammo"
			else
				reloadStatusLabel.Text = "Empty [R]"
			end
			reloadStatusLabel.TextColor3 = COLOR_CRITICAL
		elseif mag <= math.max(2, math.floor(maxMag * 0.25)) then
			magAmmoLabel.TextColor3 = COLOR_DAMAGED
			reloadBarFill.BackgroundColor3 = COLOR_DAMAGED
			reloadStatusLabel.Text = "Low Ammo"
			reloadStatusLabel.TextColor3 = COLOR_DAMAGED
		else
			magAmmoLabel.TextColor3 = COLOR_TEXT_PRIMARY
			reloadBarFill.BackgroundColor3 = Color3.fromRGB(220, 224, 230)
			reloadStatusLabel.Text = "Ready"
			reloadStatusLabel.TextColor3 = COLOR_TEXT_SECONDARY
		end
	end

	-- Update Backpack inventory slots (Equipped / Owned / Locked visual states)
	local ownedMap: { [string]: boolean } = {}
	if state.OwnedWeapons then
		for _, id in ipairs(state.OwnedWeapons) do
			ownedMap[id] = true
		end
	end

	for _, weaponId in ipairs(GameConfig.WeaponOrder) do
		local slot = backpackSlots[weaponId]
		local wCfg = GameConfig.Weapons[weaponId]
		if slot and wCfg then
			local owned = (ownedMap[weaponId] == true)
			local equipped = (weaponId == activeId)
			slot.Owned = owned
			slot.Equipped = equipped

			if equipped then
				slot.Button.BackgroundColor3 = COLOR_SLOT_EQUIPPED
				slot.Button.BackgroundTransparency = 0.08
				slot.Stroke.Color = COLOR_BORDER_SELECTED
				slot.Stroke.Thickness = 2
				slot.Stroke.Transparency = 0
				slot.KeyLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
				slot.NameLabel.Text = wCfg.ShortName or weaponId
				slot.NameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
				slot.SelectedBar.Visible = true
				slot.Icon.ImageTransparency = 0
			elseif owned then
				slot.Button.BackgroundColor3 = COLOR_SURFACE
				slot.Button.BackgroundTransparency = 0.2
				slot.Stroke.Color = COLOR_BORDER
				slot.Stroke.Thickness = 1
				slot.Stroke.Transparency = 0.25
				slot.KeyLabel.TextColor3 = COLOR_TEXT_SECONDARY
				slot.NameLabel.Text = wCfg.ShortName or weaponId
				slot.NameLabel.TextColor3 = COLOR_TEXT_SECONDARY
				slot.SelectedBar.Visible = false
				slot.Icon.ImageTransparency = 0.08
			else
				slot.Button.BackgroundColor3 = COLOR_SURFACE_DARK
				slot.Button.BackgroundTransparency = 0.4
				slot.Stroke.Color = Color3.fromRGB(48, 52, 58)
				slot.Stroke.Thickness = 1
				slot.Stroke.Transparency = 0.4
				slot.KeyLabel.TextColor3 = COLOR_TEXT_MUTED
				if wCfg.LootOnly then
					slot.NameLabel.Text = "TOWN"
					slot.NameLabel.TextColor3 = Color3.fromRGB(92, 226, 255)
				else
					slot.NameLabel.Text = "$" .. tostring(wCfg.Price)
					slot.NameLabel.TextColor3 = COLOR_GOLD
				end
				slot.SelectedBar.Visible = false
				slot.Icon.ImageTransparency = 0.62
			end
		end
	end

	-- Update dynamic Slot [6] Mythical Black Market weapon slot
	table.clear(ownedMythicalsList)
	for _, mid in ipairs(MYTHICAL_ORDER) do
		if ownedMap[mid] then
			table.insert(ownedMythicalsList, mid)
		end
	end
	if #ownedMythicalsList > 0 then
		mythBtn.Visible = true
		local showId = ownedMythicalsList[1]
		local mythEquipped = false
		for _, mid in ipairs(ownedMythicalsList) do
			if mid == activeId then
				showId = mid
				mythEquipped = true
				break
			end
		end
		local mCfg = GameConfig.Weapons[showId]
		local mAccent = (mCfg and mCfg.AccentColor) or Color3.fromRGB(204, 86, 255)
		if displayedMythicalId ~= showId then
			displayedMythicalId = showId
			mythIconHolder:ClearAllChildren()
			local skAttr = localPlayer:GetAttribute("EquippedWeaponSkin")
			local vp = WeaponIconFactory.CreateIcon(showId, mythIconHolder, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), typeof(skAttr) == "string" and skAttr or nil)
			vp.ZIndex = 2
		end
		mythNameLbl.Text = (mCfg and mCfg.ShortName) or showId
		if mythEquipped then
			mythBtn.BackgroundColor3 = Color3.fromRGB(46, 40, 32)
			mythBtn.BackgroundTransparency = 0.06
			mythStroke.Color = Color3.fromRGB(218, 178, 92)
			mythStroke.Thickness = 2
			mythStroke.Transparency = 0
			mythKeyLbl.TextColor3 = Color3.fromRGB(246, 240, 228)
			mythNameLbl.TextColor3 = Color3.fromRGB(246, 240, 228)
			mythSelBar.Visible = true
		else
			mythBtn.BackgroundColor3 = Color3.fromRGB(28, 26, 24)
			mythBtn.BackgroundTransparency = 0.16
			mythStroke.Color = Color3.fromRGB(148, 122, 74)
			mythStroke.Thickness = 1.3
			mythStroke.Transparency = 0.18
			mythKeyLbl.TextColor3 = Color3.fromRGB(218, 184, 114)
			mythNameLbl.TextColor3 = Color3.fromRGB(218, 184, 114)
			mythSelBar.Visible = false
		end
	else
		mythBtn.Visible = false
		displayedMythicalId = ""
	end
end)

damageEffectRemote.OnClientEvent:Connect(function(kind)
	if kind == "Heal" then
		vignette.BackgroundColor3 = COLOR_HEALTHY
		vignette.BackgroundTransparency = 0.80
	else
		vignette.BackgroundColor3 = COLOR_CRITICAL
		vignette.BackgroundTransparency = 0.72
	end
	TweenService:Create(vignette, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 1,
	}):Play()
end)

killFeedRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) == "table" and typeof(payload.Text) == "string" then
		pushFeedToast(payload.Text, payload.Color or COLOR_TEXT_PRIMARY)
	end
end)

-- =========================================================================
-- OUTER WORLD EXPANSION UI:
--   * Top-Left "OUTER WORLD OPEN" status + Collected Keys strip
--   * Animated "THE AREA IS SECURE!" Wave 5 Unlock Modal
--   * Rarity-Colored Loot Collected Toast
--   * Weathered Survivor Note Reader Modal
-- =========================================================================
local outerStatusStrip = Instance.new("Frame")
outerStatusStrip.Name = "OuterWorldStatusStrip"
outerStatusStrip.Position = UDim2.new(0, 16, 0, 56)
outerStatusStrip.Size = UDim2.fromOffset(250, 56)
outerStatusStrip.BackgroundTransparency = 1
outerStatusStrip.Visible = (Workspace:GetAttribute("OuterWorldUnlocked") == true)
outerStatusStrip.Parent = hudGui

local outerBadge = Instance.new("TextLabel")
outerBadge.Name = "OuterOpenBadge"
outerBadge.Size = UDim2.fromOffset(238, 24)
outerBadge.BackgroundColor3 = Color3.fromRGB(16, 36, 30)
outerBadge.BackgroundTransparency = 0.12
outerBadge.BorderSizePixel = 0
outerBadge.Font = Enum.Font.GothamBold
outerBadge.Text = "OUTER WORLD OPEN • EXPLORE TOWN"
outerBadge.TextColor3 = Color3.fromRGB(82, 246, 178)
outerBadge.TextSize = 11
outerBadge.Parent = outerStatusStrip
addCorner(outerBadge, 5)
addStroke(outerBadge, Color3.fromRGB(58, 212, 148), 1.2, 0.2)

local keysRow = Instance.new("Frame")
keysRow.Name = "KeysRow"
keysRow.Position = UDim2.new(0, 0, 0, 29)
keysRow.Size = UDim2.new(1, 0, 0, 22)
keysRow.BackgroundTransparency = 1
keysRow.Parent = outerStatusStrip

local keysLayout = Instance.new("UIListLayout")
keysLayout.FillDirection = Enum.FillDirection.Horizontal
keysLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
keysLayout.Padding = UDim.new(0, 5)
keysLayout.Parent = keysRow

local keyDisplayList = {
	{ Id = "ArmoryKey", Short = "Vault Key", Color = Color3.fromRGB(248, 196, 64) },
	{ Id = "ClinicKey", Short = "Clinic Key", Color = Color3.fromRGB(88, 226, 168) },
	{ Id = "BunkerKeycard", Short = "Delta Card", Color = Color3.fromRGB(92, 210, 255) },
}

local keyPills: { [string]: TextLabel } = {}
for idx, kd in ipairs(keyDisplayList) do
	local pill = Instance.new("TextLabel")
	pill.Name = "KeyPill_" .. kd.Id
	pill.LayoutOrder = idx
	pill.AutomaticSize = Enum.AutomaticSize.X
	pill.Size = UDim2.fromOffset(0, 20)
	pill.BackgroundColor3 = COLOR_SURFACE
	pill.BackgroundTransparency = 0.14
	pill.BorderSizePixel = 0
	pill.Font = Enum.Font.GothamBold
	pill.Text = kd.Short
	pill.TextColor3 = kd.Color
	pill.TextSize = 10
	pill.Visible = (Workspace:GetAttribute("HasKey_" .. kd.Id) == true)
	pill.Parent = keysRow
	addCorner(pill, 4)
	addStroke(pill, kd.Color, 1, 0.25)

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 7)
	pad.PaddingRight = UDim.new(0, 7)
	pad.Parent = pill

	keyPills[kd.Id] = pill
	Workspace:GetAttributeChangedSignal("HasKey_" .. kd.Id):Connect(function()
		pill.Visible = (Workspace:GetAttribute("HasKey_" .. kd.Id) == true)
	end)
end

-- Animated "THE AREA IS SECURE!" Unlock Modal
local unlockModal = Instance.new("Frame")
unlockModal.Name = "OuterWorldUnlockModal"
unlockModal.AnchorPoint = Vector2.new(0.5, 0.5)
unlockModal.Position = UDim2.new(0.5, 0, 0.36, 0)
unlockModal.Size = UDim2.fromOffset(540, 222)
unlockModal.BackgroundColor3 = Color3.fromRGB(16, 22, 26)
unlockModal.BackgroundTransparency = 0.06
unlockModal.BorderSizePixel = 0
unlockModal.Visible = false
unlockModal.ZIndex = 30
unlockModal.Parent = hudGui
addCorner(unlockModal, 10)
addStroke(unlockModal, Color3.fromRGB(64, 242, 168), 2, 0.12)

local unlockScale = Instance.new("UIScale")
unlockScale.Scale = 1
unlockScale.Parent = unlockModal

local unlockTopAccent = Instance.new("Frame")
unlockTopAccent.Size = UDim2.new(1, 0, 0, 4)
unlockTopAccent.BackgroundColor3 = Color3.fromRGB(64, 242, 168)
unlockTopAccent.BorderSizePixel = 0
unlockTopAccent.ZIndex = 31
unlockTopAccent.Parent = unlockModal
addCorner(unlockTopAccent, 2)

local unlockSubLabel = Instance.new("TextLabel")
unlockSubLabel.Position = UDim2.new(0, 20, 0, 14)
unlockSubLabel.Size = UDim2.new(1, -40, 0, 16)
unlockSubLabel.BackgroundTransparency = 1
unlockSubLabel.Font = Enum.Font.GothamBold
unlockSubLabel.Text = "WAVE 5 ELIMINATED • QUARANTINE BARRIERS LIFTED"
unlockSubLabel.TextColor3 = Color3.fromRGB(110, 232, 186)
unlockSubLabel.TextSize = 11
unlockSubLabel.ZIndex = 31
unlockSubLabel.Parent = unlockModal

local unlockTitleLabel = Instance.new("TextLabel")
unlockTitleLabel.Name = "Title"
unlockTitleLabel.Position = UDim2.new(0, 20, 0, 32)
unlockTitleLabel.Size = UDim2.new(1, -40, 0, 34)
unlockTitleLabel.BackgroundTransparency = 1
unlockTitleLabel.Font = Enum.Font.GothamBlack
unlockTitleLabel.Text = "THE AREA IS SECURE!"
unlockTitleLabel.TextColor3 = Color3.fromRGB(246, 252, 250)
unlockTitleLabel.TextSize = 26
unlockTitleLabel.ZIndex = 31
unlockTitleLabel.Parent = unlockModal

local unlockBodyLabel = Instance.new("TextLabel")
unlockBodyLabel.Name = "Message"
unlockBodyLabel.Position = UDim2.new(0, 24, 0, 72)
unlockBodyLabel.Size = UDim2.new(1, -48, 0, 92)
unlockBodyLabel.BackgroundTransparency = 1
unlockBodyLabel.Font = Enum.Font.SourceSansSemibold
unlockBodyLabel.Text = GameConfig.OuterWorld.UnlockNotification.Message
unlockBodyLabel.TextColor3 = Color3.fromRGB(208, 220, 226)
unlockBodyLabel.TextSize = 16
unlockBodyLabel.TextWrapped = true
unlockBodyLabel.TextYAlignment = Enum.TextYAlignment.Top
unlockBodyLabel.ZIndex = 31
unlockBodyLabel.Parent = unlockModal

local unlockDismissBtn = Instance.new("TextButton")
unlockDismissBtn.Name = "ExploreNowBtn"
unlockDismissBtn.AnchorPoint = Vector2.new(0.5, 1)
unlockDismissBtn.Position = UDim2.new(0.5, 0, 1, -14)
unlockDismissBtn.Size = UDim2.fromOffset(176, 32)
unlockDismissBtn.BackgroundColor3 = COLOR_GREEN_BTN
unlockDismissBtn.BorderSizePixel = 0
unlockDismissBtn.Font = Enum.Font.GothamBold
unlockDismissBtn.Text = "EXPLORE NOW"
unlockDismissBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
unlockDismissBtn.TextSize = 13
unlockDismissBtn.AutoButtonColor = true
unlockDismissBtn.ZIndex = 32
unlockDismissBtn.Parent = unlockModal
addCorner(unlockDismissBtn, 6)

local unlockModalToken = 0
local function closeUnlockModal()
	if not unlockModal.Visible then
		return
	end
	unlockModalToken += 1
	TweenService:Create(unlockScale, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Scale = 0.9,
	}):Play()
	task.delay(0.22, function()
		unlockModal.Visible = false
		unlockScale.Scale = 1
	end)
end

unlockDismissBtn.MouseButton1Click:Connect(closeUnlockModal)

local function showUnlockModal(title: string, message: string)
	unlockModalToken += 1
	local myToken = unlockModalToken
	unlockTitleLabel.Text = title
	unlockBodyLabel.Text = message
	unlockScale.Scale = 0.84
	unlockModal.Visible = true
	TweenService:Create(unlockScale, TweenInfo.new(0.38, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1,
	}):Play()

	task.delay(12, function()
		if unlockModalToken == myToken and unlockModal.Visible then
			closeUnlockModal()
		end
	end)
end

outerWorldRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	local unlocked = (payload.Unlocked == true)
	outerStatusStrip.Visible = unlocked
	if not unlocked then
		unlockModal.Visible = false
		for _, pill in pairs(keyPills) do
			pill.Visible = false
		end
		return
	end
	if payload.ShowBanner == true then
		local title = (typeof(payload.Title) == "string" and payload.Title ~= "")
			and payload.Title
			or GameConfig.OuterWorld.UnlockNotification.Title
		local msg = (typeof(payload.Message) == "string" and payload.Message ~= "")
			and payload.Message
			or GameConfig.OuterWorld.UnlockNotification.Message
		showUnlockModal(title, msg)
	end
end)

-- Rarity-Colored Loot Collected Toast (positioned cleanly ABOVE EquipmentQuickBar & Backpack!)
local lootToast = Instance.new("Frame")
lootToast.Name = "LootToastCard"
lootToast.AnchorPoint = Vector2.new(0.5, 1)
lootToast.Position = UDim2.new(0.5, 0, 1, -126)
lootToast.Size = UDim2.fromOffset(360, 62)
lootToast.BackgroundColor3 = Color3.fromRGB(20, 23, 27)
lootToast.BackgroundTransparency = 0.1
lootToast.BorderSizePixel = 0
lootToast.Visible = false
lootToast.ZIndex = 22
lootToast.Parent = hudGui
addCorner(lootToast, 7)
local lootToastStroke = addStroke(lootToast, Color3.fromRGB(205, 212, 222), 1.6, 0.12)

local lootRarityTag = Instance.new("TextLabel")
lootRarityTag.Name = "RarityTag"
lootRarityTag.Position = UDim2.new(0, 12, 0, 8)
lootRarityTag.Size = UDim2.fromOffset(78, 16)
lootRarityTag.BackgroundColor3 = Color3.fromRGB(48, 54, 62)
lootRarityTag.BorderSizePixel = 0
lootRarityTag.Font = Enum.Font.GothamBlack
lootRarityTag.Text = "COMMON"
lootRarityTag.TextColor3 = Color3.fromRGB(255, 255, 255)
lootRarityTag.TextSize = 10
lootRarityTag.ZIndex = 23
lootRarityTag.Parent = lootToast
addCorner(lootRarityTag, 4)

local lootItemLabel = Instance.new("TextLabel")
lootItemLabel.Name = "ItemName"
lootItemLabel.Position = UDim2.new(0, 98, 0, 6)
lootItemLabel.Size = UDim2.new(1, -110, 0, 20)
lootItemLabel.BackgroundTransparency = 1
lootItemLabel.Font = Enum.Font.GothamBold
lootItemLabel.Text = "Supply Pack"
lootItemLabel.TextColor3 = COLOR_TEXT_PRIMARY
lootItemLabel.TextSize = 14
lootItemLabel.TextXAlignment = Enum.TextXAlignment.Left
lootItemLabel.TextTruncate = Enum.TextTruncate.AtEnd
lootItemLabel.ZIndex = 23
lootItemLabel.Parent = lootToast

local lootEffectLabel = Instance.new("TextLabel")
lootEffectLabel.Name = "EffectText"
lootEffectLabel.Position = UDim2.new(0, 12, 0, 32)
lootEffectLabel.Size = UDim2.new(1, -24, 0, 22)
lootEffectLabel.BackgroundTransparency = 1
lootEffectLabel.Font = Enum.Font.SourceSansSemibold
lootEffectLabel.Text = ""
lootEffectLabel.TextColor3 = COLOR_TEXT_SECONDARY
lootEffectLabel.TextSize = 14
lootEffectLabel.TextXAlignment = Enum.TextXAlignment.Left
lootEffectLabel.TextTruncate = Enum.TextTruncate.AtEnd
lootEffectLabel.ZIndex = 23
lootEffectLabel.Parent = lootToast

local lootToastToken = 0
local function showLootToast(payload: any)
	lootToastToken += 1
	local myToken = lootToastToken
	local rarity = tostring(payload.Rarity or "Common")
	local rarityCol = (GameConfig.OuterWorld and GameConfig.OuterWorld.RarityColors and GameConfig.OuterWorld.RarityColors[rarity])
		or Color3.fromRGB(205, 212, 222)
	local qty = tonumber(payload.Quantity) or 1
	local itemName = tostring(payload.ItemName or "Supplies")
	if qty > 1 then
		itemName = string.format("%s x%d", itemName, qty)
	end

	local effectLine = tostring(payload.EffectText or "")
	if typeof(payload.KeyFound) == "string" and payload.KeyFound ~= "" then
		rarityCol = Color3.fromRGB(250, 204, 72)
		lootRarityTag.Text = "KEY FOUND"
		effectLine = string.format("KEY: %s  •  %s", payload.KeyFound, effectLine)
	elseif qty == 0 then
		rarityCol = COLOR_DAMAGED
		lootRarityTag.Text = "LOCKED"
	else
		lootRarityTag.Text = string.upper(rarity)
	end

	lootRarityTag.BackgroundColor3 = rarityCol
	lootRarityTag.TextColor3 = Color3.fromRGB(16, 18, 22)
	lootToastStroke.Color = rarityCol
	lootItemLabel.Text = itemName
	lootItemLabel.TextColor3 = (rarity == "Rare" or payload.KeyFound) and rarityCol or COLOR_TEXT_PRIMARY
	lootEffectLabel.Text = effectLine

	lootToast.Position = UDim2.new(0.5, 0, 1, -114)
	lootToast.Visible = true
	TweenService:Create(lootToast, TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.new(0.5, 0, 1, -126),
	}):Play()

	task.delay(3.8, function()
		if lootToastToken == myToken then
			lootToast.Visible = false
		end
	end)
end

lootCollectedRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) == "table" then
		showLootToast(payload)
	end
end)

-- Weathered Survivor Note Reader Modal
local noteModal = Instance.new("Frame")
noteModal.Name = "SurvivorNoteModal"
noteModal.AnchorPoint = Vector2.new(0.5, 0.5)
noteModal.Position = UDim2.new(0.5, 0, 0.48, 0)
noteModal.Size = UDim2.fromOffset(468, 264)
noteModal.BackgroundColor3 = Color3.fromRGB(28, 25, 22)
noteModal.BackgroundTransparency = 0.05
noteModal.BorderSizePixel = 0
noteModal.Visible = false
noteModal.ZIndex = 35
noteModal.Parent = hudGui
addCorner(noteModal, 9)
addStroke(noteModal, Color3.fromRGB(186, 152, 98), 1.8, 0.15)

local noteHeaderTag = Instance.new("TextLabel")
noteHeaderTag.Position = UDim2.new(0, 20, 0, 14)
noteHeaderTag.Size = UDim2.new(1, -40, 0, 15)
noteHeaderTag.BackgroundTransparency = 1
noteHeaderTag.Font = Enum.Font.GothamBold
noteHeaderTag.Text = "RECOVERED SURVIVOR NOTE"
noteHeaderTag.TextColor3 = Color3.fromRGB(196, 162, 108)
noteHeaderTag.TextSize = 10
noteHeaderTag.TextXAlignment = Enum.TextXAlignment.Left
noteHeaderTag.ZIndex = 36
noteHeaderTag.Parent = noteModal

local noteTitleLabel = Instance.new("TextLabel")
noteTitleLabel.Name = "NoteTitle"
noteTitleLabel.Position = UDim2.new(0, 20, 0, 30)
noteTitleLabel.Size = UDim2.new(1, -40, 0, 26)
noteTitleLabel.BackgroundTransparency = 1
noteTitleLabel.Font = Enum.Font.GothamBlack
noteTitleLabel.Text = "SURVIVOR NOTE"
noteTitleLabel.TextColor3 = Color3.fromRGB(246, 238, 224)
noteTitleLabel.TextSize = 18
noteTitleLabel.TextXAlignment = Enum.TextXAlignment.Left
noteTitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
noteTitleLabel.ZIndex = 36
noteTitleLabel.Parent = noteModal

local noteAuthorLabel = Instance.new("TextLabel")
noteAuthorLabel.Name = "NoteAuthor"
noteAuthorLabel.Position = UDim2.new(0, 20, 0, 56)
noteAuthorLabel.Size = UDim2.new(1, -40, 0, 18)
noteAuthorLabel.BackgroundTransparency = 1
noteAuthorLabel.Font = Enum.Font.SourceSansItalic
noteAuthorLabel.Text = ""
noteAuthorLabel.TextColor3 = Color3.fromRGB(178, 164, 142)
noteAuthorLabel.TextSize = 14
noteAuthorLabel.TextXAlignment = Enum.TextXAlignment.Left
noteAuthorLabel.ZIndex = 36
noteAuthorLabel.Parent = noteModal

local noteDivider = Instance.new("Frame")
noteDivider.Position = UDim2.new(0, 20, 0, 78)
noteDivider.Size = UDim2.new(1, -40, 0, 1)
noteDivider.BackgroundColor3 = Color3.fromRGB(112, 96, 74)
noteDivider.BorderSizePixel = 0
noteDivider.ZIndex = 36
noteDivider.Parent = noteModal

local noteBodyLabel = Instance.new("TextLabel")
noteBodyLabel.Name = "NoteBody"
noteBodyLabel.Position = UDim2.new(0, 20, 0, 88)
noteBodyLabel.Size = UDim2.new(1, -40, 0, 122)
noteBodyLabel.BackgroundTransparency = 1
noteBodyLabel.Font = Enum.Font.SourceSans
noteBodyLabel.Text = ""
noteBodyLabel.TextColor3 = Color3.fromRGB(232, 224, 210)
noteBodyLabel.TextSize = 17
noteBodyLabel.TextWrapped = true
noteBodyLabel.TextXAlignment = Enum.TextXAlignment.Left
noteBodyLabel.TextYAlignment = Enum.TextYAlignment.Top
noteBodyLabel.ZIndex = 36
noteBodyLabel.Parent = noteModal

local noteCloseBtn = Instance.new("TextButton")
noteCloseBtn.Name = "CloseNoteBtn"
noteCloseBtn.AnchorPoint = Vector2.new(0.5, 1)
noteCloseBtn.Position = UDim2.new(0.5, 0, 1, -14)
noteCloseBtn.Size = UDim2.fromOffset(140, 30)
noteCloseBtn.BackgroundColor3 = Color3.fromRGB(78, 68, 56)
noteCloseBtn.BorderSizePixel = 0
noteCloseBtn.Font = Enum.Font.GothamBold
noteCloseBtn.Text = "Close [Esc]"
noteCloseBtn.TextColor3 = Color3.fromRGB(246, 240, 228)
noteCloseBtn.TextSize = 12
noteCloseBtn.AutoButtonColor = true
noteCloseBtn.ZIndex = 37
noteCloseBtn.Parent = noteModal
addCorner(noteCloseBtn, 5)
addStroke(noteCloseBtn, Color3.fromRGB(162, 136, 94), 1, 0.3)

local function setNoteModalVisible(vis: boolean)
	noteModal.Visible = vis
	localPlayer:SetAttribute("NoteOpen", vis)
end

noteCloseBtn.MouseButton1Click:Connect(function()
	setNoteModalVisible(false)
end)

UserInputService.InputBegan:Connect(function(input, _gp)
	if input.KeyCode == Enum.KeyCode.Escape then
		if noteModal.Visible then
			setNoteModalVisible(false)
		elseif unlockModal.Visible then
			closeUnlockModal()
		end
	end
end)

survivorNoteRemote.OnClientEvent:Connect(function(noteData)
	if typeof(noteData) ~= "table" then
		return
	end
	noteTitleLabel.Text = tostring(noteData.Title or "SURVIVOR NOTE")
	noteAuthorLabel.Text = "— " .. tostring(noteData.Author or "Unknown Survivor")
	noteBodyLabel.Text = tostring(noteData.Body or "")
	setNoteModalVisible(true)
end)

-- Notify player if they click the locked Town-only weapon slot
localPlayer:GetAttributeChangedSignal("OuterWorldHint"):Connect(function()
	local wid = localPlayer:GetAttribute("OuterWorldHint")
	if typeof(wid) == "string" and wid ~= "" then
		local wCfg = GameConfig.Weapons[wid]
		local label = (wCfg and wCfg.Name) or wid
		pushFeedToast("Find the " .. label .. " inside the Abandoned Town (unlocks after Wave 5)!", Color3.fromRGB(92, 226, 255))
		localPlayer:SetAttribute("OuterWorldHint", "")
	end
end)

-- =========================================================================
-- CINEMATIC TOP-CENTER BOSS HEALTH BAR (Waves 5, 10, 15, 20 & Endless Bosses)
-- =========================================================================
local bossBar = Instance.new("Frame")
bossBar.Name = "BossHealthBar"
bossBar.AnchorPoint = Vector2.new(0.5, 0)
bossBar.Position = UDim2.new(0.5, 0, 0, 104)
bossBar.Size = UDim2.fromOffset(486, 56)
bossBar.BackgroundColor3 = Color3.fromRGB(18, 16, 22)
bossBar.BackgroundTransparency = 0.08
bossBar.BorderSizePixel = 0
bossBar.Visible = false
bossBar.ZIndex = 18
bossBar.Parent = hudGui
addCorner(bossBar, 7)
local bossBarStroke = addStroke(bossBar, Color3.fromRGB(255, 68, 92), 1.8, 0.12)

local bossPad = Instance.new("UIPadding")
bossPad.PaddingLeft = UDim.new(0, 12)
bossPad.PaddingRight = UDim.new(0, 12)
bossPad.PaddingTop = UDim.new(0, 6)
bossPad.PaddingBottom = UDim.new(0, 6)
bossPad.Parent = bossBar

local bossHeaderRow = Instance.new("Frame")
bossHeaderRow.Size = UDim2.new(1, 0, 0, 18)
bossHeaderRow.BackgroundTransparency = 1
bossHeaderRow.ZIndex = 19
bossHeaderRow.Parent = bossBar

local bossTitleLabel = Instance.new("TextLabel")
bossTitleLabel.Name = "BossTitle"
bossTitleLabel.Size = UDim2.new(0.66, 0, 1, 0)
bossTitleLabel.BackgroundTransparency = 1
bossTitleLabel.Font = Enum.Font.GothamBlack
bossTitleLabel.Text = "THE BUTCHER • Cleaver Juggernaut"
bossTitleLabel.TextColor3 = Color3.fromRGB(255, 236, 236)
bossTitleLabel.TextSize = 13
bossTitleLabel.TextXAlignment = Enum.TextXAlignment.Left
bossTitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
bossTitleLabel.ZIndex = 19
bossTitleLabel.Parent = bossHeaderRow

local bossPhaseBadge = Instance.new("TextLabel")
bossPhaseBadge.Name = "BossPhaseBadge"
bossPhaseBadge.Position = UDim2.fromScale(0.66, 0)
bossPhaseBadge.Size = UDim2.new(0.34, 0, 1, 0)
bossPhaseBadge.BackgroundTransparency = 1
bossPhaseBadge.Font = Enum.Font.GothamBold
bossPhaseBadge.Text = "PHASE 1"
bossPhaseBadge.TextColor3 = Color3.fromRGB(255, 196, 86)
bossPhaseBadge.TextSize = 11
bossPhaseBadge.TextXAlignment = Enum.TextXAlignment.Right
bossPhaseBadge.ZIndex = 19
bossPhaseBadge.Parent = bossHeaderRow

local bossBarBg = Instance.new("Frame")
bossBarBg.Position = UDim2.new(0, 0, 0, 22)
bossBarBg.Size = UDim2.new(1, 0, 0, 14)
bossBarBg.BackgroundColor3 = Color3.fromRGB(36, 26, 32)
bossBarBg.BorderSizePixel = 0
bossBarBg.ClipsDescendants = true
bossBarBg.ZIndex = 19
bossBarBg.Parent = bossBar
addCorner(bossBarBg, 4)

local bossTrail = Instance.new("Frame")
bossTrail.Size = UDim2.fromScale(1, 1)
bossTrail.BackgroundColor3 = Color3.fromRGB(255, 210, 180)
bossTrail.BorderSizePixel = 0
bossTrail.ZIndex = 20
bossTrail.Parent = bossBarBg
addCorner(bossTrail, 4)

local bossFill = Instance.new("Frame")
bossFill.Name = "Fill"
bossFill.Size = UDim2.fromScale(1, 1)
bossFill.BackgroundColor3 = Color3.fromRGB(255, 68, 92)
bossFill.BorderSizePixel = 0
bossFill.ZIndex = 21
bossFill.Parent = bossBarBg
addCorner(bossFill, 4)

local bossHpLabel = Instance.new("TextLabel")
bossHpLabel.Size = UDim2.fromScale(1, 1)
bossHpLabel.BackgroundTransparency = 1
bossHpLabel.Font = Enum.Font.GothamBold
bossHpLabel.Text = "1150 / 1150 HP"
bossHpLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
bossHpLabel.TextStrokeTransparency = 0.4
bossHpLabel.TextSize = 10
bossHpLabel.ZIndex = 22
bossHpLabel.Parent = bossBarBg

local bossWarnLabel = Instance.new("TextLabel")
bossWarnLabel.Name = "BossAbilityWarning"
bossWarnLabel.Position = UDim2.new(0, 0, 0, 38)
bossWarnLabel.Size = UDim2.new(1, 0, 0, 12)
bossWarnLabel.BackgroundTransparency = 1
bossWarnLabel.Font = Enum.Font.GothamBold
bossWarnLabel.Text = ""
bossWarnLabel.TextColor3 = Color3.fromRGB(255, 214, 96)
bossWarnLabel.TextSize = 10
bossWarnLabel.TextXAlignment = Enum.TextXAlignment.Center
bossWarnLabel.ZIndex = 19
bossWarnLabel.Parent = bossBar

local prevBossHp = 0
local lastSplashedBossName = ""
local showBossSplash: ((bossName: string, subtitle: string, bossType: string, accent: Color3) -> ())? = nil

bossStateRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" or payload.Active ~= true then
		bossBar.Visible = false
		expansionNotice.Position = UDim2.new(0.5, 0, 0, 108)
		prevBossHp = 0
		lastSplashedBossName = ""
		return
	end
	local hp = math.max(0, tonumber(payload.HP) or 0)
	local maxHp = math.max(1, tonumber(payload.MaxHP) or 1000)
	local ratio = math.clamp(hp / maxHp, 0, 1)
	local accent = (typeof(payload.AccentColor) == "Color3") and payload.AccentColor or Color3.fromRGB(255, 68, 92)
	local phaseNum = tonumber(payload.Phase) or 1
	local bName = tostring(payload.Name or "BOSS")
	if bName ~= lastSplashedBossName then
		lastSplashedBossName = bName
		if showBossSplash then
			showBossSplash(bName, tostring(payload.Subtitle or "APEX THREAT DETECTED"), tostring(payload.BossType or "Boss_Butcher"), accent)
		end
	end

	bossTitleLabel.Text = string.format("%s • %s", string.upper(tostring(payload.Name or "BOSS")), tostring(payload.Subtitle or ""))
	if payload.ShieldActive then
		bossPhaseBadge.Text = "SHIELD ACTIVE (FLANK!)"
		bossPhaseBadge.TextColor3 = Color3.fromRGB(72, 238, 255)
	elseif phaseNum >= 2 then
		bossPhaseBadge.Text = "PHASE 2 • ENRAGED"
		bossPhaseBadge.TextColor3 = Color3.fromRGB(255, 206, 56)
	else
		bossPhaseBadge.Text = "PHASE 1"
		bossPhaseBadge.TextColor3 = accent
	end

	bossBarStroke.Color = (phaseNum >= 2) and Color3.fromRGB(255, 206, 56) or accent
	bossFill.BackgroundColor3 = (phaseNum >= 2) and Color3.fromRGB(255, 178, 42) or accent
	bossHpLabel.Text = string.format("%d / %d HP", hp, maxHp)
	bossWarnLabel.Text = (typeof(payload.AbilityWarning) == "string" and payload.AbilityWarning ~= "") and ("⚠ " .. payload.AbilityWarning) or ""

	TweenService:Create(bossFill, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(ratio, 1),
	}):Play()
	if hp < prevBossHp then
		TweenService:Create(bossTrail, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(ratio, 1),
		}):Play()
	else
		bossTrail.Size = UDim2.fromScale(ratio, 1)
	end
	prevBossHp = hp
	bossBar.Visible = true
	expansionNotice.Position = UDim2.new(0.5, 0, 0, 166)
end)

-- =========================================================================
-- ACTIVE ROGUELIKE UPGRADES STRIP (Compact rarity-bordered badges above SurvivorPanel)
-- =========================================================================
local activeUpgradesStrip = Instance.new("Frame")
activeUpgradesStrip.Name = "ActiveUpgradesStrip"
activeUpgradesStrip.AnchorPoint = Vector2.new(0, 1)
activeUpgradesStrip.Position = UDim2.new(0, 16, 1, -110)
activeUpgradesStrip.Size = UDim2.fromOffset(310, 52)
activeUpgradesStrip.BackgroundTransparency = 1
activeUpgradesStrip.Parent = hudGui

local upgradesGrid = Instance.new("UIGridLayout")
upgradesGrid.CellSize = UDim2.fromOffset(72, 22)
upgradesGrid.CellPadding = UDim2.fromOffset(4, 4)
upgradesGrid.FillDirection = Enum.FillDirection.Horizontal
upgradesGrid.VerticalAlignment = Enum.VerticalAlignment.Bottom
upgradesGrid.Parent = activeUpgradesStrip

playerUpgradesRemote.OnClientEvent:Connect(function(upgradesList)
	for _, c in ipairs(activeUpgradesStrip:GetChildren()) do
		if c:IsA("TextLabel") then
			c:Destroy()
		end
	end
	if typeof(upgradesList) ~= "table" then
		return
	end
	local rCols = GameConfig.RoguelikeUpgrades and GameConfig.RoguelikeUpgrades.RarityColors or {}
	for idx, up in ipairs(upgradesList) do
		if idx > 8 then break end
		local col = rCols[up.Rarity] or COLOR_TEXT_PRIMARY
		local badge = Instance.new("TextLabel")
		badge.Name = "UpgradeBadge_" .. tostring(up.Id)
		badge.BackgroundColor3 = COLOR_SURFACE
		badge.BackgroundTransparency = 0.14
		badge.BorderSizePixel = 0
		badge.Font = Enum.Font.GothamBold
		badge.Text = string.format("%s Lv.%d", tostring(up.Tag or up.Id), tonumber(up.Level) or 1)
		badge.TextColor3 = col
		badge.TextSize = 10
		badge.Parent = activeUpgradesStrip
		addCorner(badge, 4)
		addStroke(badge, col, 1, 0.25)
	end
end)

baseEvolutionRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	local lv = tonumber(payload.Level) or 1
	local name = tostring(payload.Name or "Fortress")
	baseTitleOverlay.Text = string.format("Fortress Lv.%d • Base HP", lv)
	if payload.JustCompleted == true then
		local col = (typeof(payload.AccentColor) == "Color3") and payload.AccentColor or Color3.fromRGB(255, 198, 56)
		showThreatBanner(string.format("BASE EVOLUTION COMPLETE — LV.%d %s!", lv, string.upper(name)), col, 5.5)
	end
end)

-- =========================================================================
-- ANIMATED KILL STREAK COMBO BADGE (Docked cleanly above GunInfoPanel, with draining timer!)
-- =========================================================================
local streakCard = Instance.new("Frame")
streakCard.Name = "KillStreakBadge"
streakCard.AnchorPoint = Vector2.new(1, 1)
streakCard.Position = UDim2.new(1, -16, 1, -100)
streakCard.Size = UDim2.fromOffset(224, 64)
streakCard.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
streakCard.BackgroundTransparency = 0.10
streakCard.BorderSizePixel = 0
streakCard.Visible = false
streakCard.ZIndex = 24
streakCard.Parent = hudGui
addCorner(streakCard, 8)
local streakStroke = addStroke(streakCard, Color3.fromRGB(255, 198, 56), 2, 0.08)

local streakScale = Instance.new("UIScale")
streakScale.Scale = 1
streakScale.Parent = streakCard

local streakCountLbl = Instance.new("TextLabel")
streakCountLbl.Name = "StreakCount"
streakCountLbl.Position = UDim2.new(0, 12, 0, 6)
streakCountLbl.Size = UDim2.fromOffset(58, 36)
streakCountLbl.BackgroundTransparency = 1
streakCountLbl.Font = Enum.Font.GothamBlack
streakCountLbl.Text = "2x"
streakCountLbl.TextColor3 = Color3.fromRGB(96, 226, 255)
streakCountLbl.TextSize = 28
streakCountLbl.TextXAlignment = Enum.TextXAlignment.Left
streakCountLbl.ZIndex = 25
streakCountLbl.Parent = streakCard

local streakTitleLbl = Instance.new("TextLabel")
streakTitleLbl.Name = "StreakTitle"
streakTitleLbl.Position = UDim2.new(0, 72, 0, 8)
streakTitleLbl.Size = UDim2.new(1, -82, 0, 18)
streakTitleLbl.BackgroundTransparency = 1
streakTitleLbl.Font = Enum.Font.GothamBlack
streakTitleLbl.Text = "DOUBLE KILL"
streakTitleLbl.TextColor3 = Color3.fromRGB(248, 250, 255)
streakTitleLbl.TextSize = 13
streakTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
streakTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
streakTitleLbl.ZIndex = 25
streakTitleLbl.Parent = streakCard

local streakBonusLbl = Instance.new("TextLabel")
streakBonusLbl.Name = "StreakBonus"
streakBonusLbl.Position = UDim2.new(0, 72, 0, 27)
streakBonusLbl.Size = UDim2.new(1, -82, 0, 14)
streakBonusLbl.BackgroundTransparency = 1
streakBonusLbl.Font = Enum.Font.GothamBold
streakBonusLbl.Text = "+10% COMBO COINS"
streakBonusLbl.TextColor3 = Color3.fromRGB(255, 212, 76)
streakBonusLbl.TextSize = 10
streakBonusLbl.TextXAlignment = Enum.TextXAlignment.Left
streakBonusLbl.ZIndex = 25
streakBonusLbl.Parent = streakCard

local streakTimerBg = Instance.new("Frame")
streakTimerBg.AnchorPoint = Vector2.new(0.5, 1)
streakTimerBg.Position = UDim2.new(0.5, 0, 1, -7)
streakTimerBg.Size = UDim2.new(1, -20, 0, 5)
streakTimerBg.BackgroundColor3 = Color3.fromRGB(38, 42, 48)
streakTimerBg.BorderSizePixel = 0
streakTimerBg.ClipsDescendants = true
streakTimerBg.ZIndex = 25
streakTimerBg.Parent = streakCard
addCorner(streakTimerBg, 3)

local streakTimerFill = Instance.new("Frame")
streakTimerFill.Size = UDim2.fromScale(1, 1)
streakTimerFill.BackgroundColor3 = Color3.fromRGB(96, 226, 255)
streakTimerFill.BorderSizePixel = 0
streakTimerFill.ZIndex = 26
streakTimerFill.Parent = streakTimerBg
addCorner(streakTimerFill, 3)

local streakToken = 0
local streakBarTween: Tween? = nil
killStreakRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	local count = tonumber(payload.Count) or 0
	if count < 2 then
		streakCard.Visible = false
		return
	end
	streakToken += 1
	local myToken = streakToken
	local col = (typeof(payload.Color) == "Color3") and payload.Color or Color3.fromRGB(255, 198, 56)
	local dur = math.clamp(tonumber(payload.Duration) or 4.8, 1.5, 10)
	local bonusPct = tonumber(payload.BonusPct) or 0
	local extraBC = tonumber(payload.ExtraBC) or 0

	streakCountLbl.Text = tostring(count) .. "x"
	streakCountLbl.TextColor3 = col
	streakTitleLbl.Text = tostring(payload.Label or "KILL STREAK")
	if extraBC > 0 then
		streakBonusLbl.Text = string.format("+%d%% COINS • +%d BLACK COIN!", bonusPct, extraBC)
		streakBonusLbl.TextColor3 = Color3.fromRGB(255, 220, 74)
	elseif bonusPct > 0 then
		streakBonusLbl.Text = string.format("+%d%% COMBO COINS", bonusPct)
		streakBonusLbl.TextColor3 = Color3.fromRGB(168, 245, 192)
	else
		streakBonusLbl.Text = "KEEP CHAINING KILLS!"
		streakBonusLbl.TextColor3 = COLOR_TEXT_SECONDARY
	end
	streakStroke.Color = col
	streakTimerFill.BackgroundColor3 = col
	streakCard.Visible = true

	-- Crisp spring pop
	streakScale.Scale = 1.16
	TweenService:Create(streakScale, TweenInfo.new(0.20, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.0,
	}):Play()

	if streakBarTween then
		streakBarTween:Cancel()
	end
	streakTimerFill.Size = UDim2.fromScale(1, 1)
	streakBarTween = TweenService:Create(streakTimerFill, TweenInfo.new(dur, Enum.EasingStyle.Linear), {
		Size = UDim2.fromScale(0, 1),
	})
	if streakBarTween then
		streakBarTween:Play()
	end

	WeaponAudio.PlayStreakTone(count)

	task.delay(dur + 0.05, function()
		if streakToken == myToken then
			streakCard.Visible = false
		end
	end)
end)

-- =========================================================================
-- BASE UNDER ATTACK DIRECTIONAL ALERT PILL (Non-spammy pulsing tactical warning!)
-- =========================================================================
local baseAttackPill = Instance.new("Frame")
baseAttackPill.Name = "BaseUnderAttackAlert"
baseAttackPill.AnchorPoint = Vector2.new(0.5, 0)
baseAttackPill.Position = UDim2.new(0.5, 0, 0, 140)
baseAttackPill.Size = UDim2.fromOffset(360, 28)
baseAttackPill.BackgroundColor3 = Color3.fromRGB(48, 12, 16)
baseAttackPill.BackgroundTransparency = 0.08
baseAttackPill.BorderSizePixel = 0
baseAttackPill.Visible = false
baseAttackPill.ZIndex = 23
baseAttackPill.Parent = hudGui
addCorner(baseAttackPill, 6)
local baseAttackStroke = addStroke(baseAttackPill, Color3.fromRGB(255, 74, 82), 1.8, 0.05)

local baseAttackLbl = Instance.new("TextLabel")
baseAttackLbl.Size = UDim2.new(1, -16, 1, 0)
baseAttackLbl.Position = UDim2.new(0, 8, 0, 0)
baseAttackLbl.BackgroundTransparency = 1
baseAttackLbl.Font = Enum.Font.GothamBlack
baseAttackLbl.Text = "⚠ NORTH GATE UNDER ATTACK"
baseAttackLbl.TextColor3 = Color3.fromRGB(255, 224, 224)
baseAttackLbl.TextSize = 12
baseAttackLbl.ZIndex = 24
baseAttackLbl.Parent = baseAttackPill

local baseAttackToken = 0
baseUnderAttackRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	baseAttackToken += 1
	local myToken = baseAttackToken
	local zone = string.upper(tostring(payload.Zone or "DEFENSE"))
	local hp = tonumber(payload.HP) or 0
	local maxHp = math.max(1, tonumber(payload.MaxHP) or 100)
	local pct = math.floor((hp / maxHp) * 100 + 0.5)
	local isCore = (payload.IsCore == true)
	local breached = (payload.Breached == true)

	if breached then
		baseAttackLbl.Text = string.format("⚠ %s BREACHED! DEFEND CORE!", zone)
		baseAttackPill.BackgroundColor3 = Color3.fromRGB(82, 14, 18)
		baseAttackStroke.Color = Color3.fromRGB(255, 58, 68)
	elseif isCore then
		baseAttackLbl.Text = string.format("⚠ POWER CORE UNDER ATTACK! (%d%% HP)", pct)
		baseAttackPill.BackgroundColor3 = Color3.fromRGB(76, 16, 22)
		baseAttackStroke.Color = Color3.fromRGB(255, 82, 92)
	else
		baseAttackLbl.Text = string.format("⚠ %s UNDER ATTACK (%d%%)", zone, pct)
		baseAttackPill.BackgroundColor3 = Color3.fromRGB(48, 22, 14)
		baseAttackStroke.Color = Color3.fromRGB(255, 164, 56)
	end

	-- Position below BossBar if BossBar is active
	local topY = bossBar.Visible and 166 or 106
	baseAttackPill.Position = UDim2.new(0.5, 0, 0, topY)
	baseAttackPill.Visible = true
	WeaponAudio.PlayBaseAlert(isCore or breached)

	task.delay(3.4, function()
		if baseAttackToken == myToken then
			baseAttackPill.Visible = false
		end
	end)
end)

-- =========================================================================
-- WAVE CLEAR TACTICAL DEBRIEF CARD (Non-blocking 5s wave performance summary!)
-- =========================================================================
local debriefCard = Instance.new("Frame")
debriefCard.Name = "WaveDebriefCard"
debriefCard.AnchorPoint = Vector2.new(0.5, 0)
debriefCard.Position = UDim2.new(0.5, 0, 0, 142)
debriefCard.Size = UDim2.fromOffset(386, 128)
debriefCard.BackgroundColor3 = Color3.fromRGB(16, 20, 26)
debriefCard.BackgroundTransparency = 0.06
debriefCard.BorderSizePixel = 0
debriefCard.Visible = false
debriefCard.ZIndex = 26
debriefCard.Parent = hudGui
addCorner(debriefCard, 8)
local debriefStroke = addStroke(debriefCard, Color3.fromRGB(74, 232, 152), 1.8, 0.12)

local debriefScale = Instance.new("UIScale")
debriefScale.Scale = 1
debriefScale.Parent = debriefCard

local debriefTopAccent = Instance.new("Frame")
debriefTopAccent.Size = UDim2.new(1, 0, 0, 3)
debriefTopAccent.BackgroundColor3 = Color3.fromRGB(74, 232, 152)
debriefTopAccent.BorderSizePixel = 0
debriefTopAccent.ZIndex = 27
debriefTopAccent.Parent = debriefCard

local debriefHeader = Instance.new("TextLabel")
debriefHeader.Name = "DebriefHeader"
debriefHeader.Position = UDim2.new(0, 14, 0, 9)
debriefHeader.Size = UDim2.new(1, -28, 0, 20)
debriefHeader.BackgroundTransparency = 1
debriefHeader.Font = Enum.Font.GothamBlack
debriefHeader.Text = "WAVE 1 CLEARED • 00:42"
debriefHeader.TextColor3 = Color3.fromRGB(110, 248, 174)
debriefHeader.TextSize = 14
debriefHeader.TextXAlignment = Enum.TextXAlignment.Left
debriefHeader.ZIndex = 27
debriefHeader.Parent = debriefCard

local debriefGrid = Instance.new("Frame")
debriefGrid.Position = UDim2.new(0, 12, 0, 34)
debriefGrid.Size = UDim2.new(1, -24, 0, 56)
debriefGrid.BackgroundTransparency = 1
debriefGrid.ZIndex = 27
debriefGrid.Parent = debriefCard

local dgLayout = Instance.new("UIGridLayout")
dgLayout.CellSize = UDim2.new(0.25, -5, 1, 0)
dgLayout.CellPadding = UDim2.fromOffset(6, 0)
dgLayout.Parent = debriefGrid

local function makeStatTile(labelTxt: string, valCol: Color3): TextLabel
	local tile = Instance.new("Frame")
	tile.BackgroundColor3 = Color3.fromRGB(24, 30, 38)
	tile.BackgroundTransparency = 0.14
	tile.BorderSizePixel = 0
	tile.ZIndex = 27
	tile.Parent = debriefGrid
	addCorner(tile, 5)
	addStroke(tile, Color3.fromRGB(54, 66, 80), 1, 0.35)

	local tTitle = Instance.new("TextLabel")
	tTitle.Position = UDim2.new(0, 4, 0, 6)
	tTitle.Size = UDim2.new(1, -8, 0, 13)
	tTitle.BackgroundTransparency = 1
	tTitle.Font = Enum.Font.GothamBold
	tTitle.Text = labelTxt
	tTitle.TextColor3 = COLOR_TEXT_SECONDARY
	tTitle.TextSize = 9
	tTitle.ZIndex = 28
	tTitle.Parent = tile

	local tVal = Instance.new("TextLabel")
	tVal.Position = UDim2.new(0, 4, 0, 21)
	tVal.Size = UDim2.new(1, -8, 0, 28)
	tVal.BackgroundTransparency = 1
	tVal.Font = Enum.Font.GothamBlack
	tVal.Text = "0"
	tVal.TextColor3 = valCol
	tVal.TextSize = 15
	tVal.TextScaled = false
	tVal.ZIndex = 28
	tVal.Parent = tile
	return tVal
end

local statKillsVal = makeStatTile("KILLS", Color3.fromRGB(244, 248, 255))
local statHsVal = makeStatTile("HEADSHOT %", Color3.fromRGB(255, 212, 74))
local statEarnVal = makeStatTile("EARNED", Color3.fromRGB(98, 242, 164))
local statStreakVal = makeStatTile("BEST STREAK", Color3.fromRGB(255, 148, 72))

local debriefNextLbl = Instance.new("TextLabel")
debriefNextLbl.Name = "NextWavePreview"
debriefNextLbl.Position = UDim2.new(0, 14, 1, -26)
debriefNextLbl.Size = UDim2.new(1, -28, 0, 18)
debriefNextLbl.BackgroundTransparency = 1
debriefNextLbl.Font = Enum.Font.GothamBold
debriefNextLbl.Text = "NEXT: WAVE 2 • AGGRESSIVE HORDE"
debriefNextLbl.TextColor3 = Color3.fromRGB(186, 206, 224)
debriefNextLbl.TextSize = 11
debriefNextLbl.TextXAlignment = Enum.TextXAlignment.Left
debriefNextLbl.TextTruncate = Enum.TextTruncate.AtEnd
debriefNextLbl.ZIndex = 27
debriefNextLbl.Parent = debriefCard

local debriefToken = 0
localPlayer:GetAttributeChangedSignal("UpgradeDraftOpen"):Connect(function()
	if localPlayer:GetAttribute("UpgradeDraftOpen") == true then
		debriefCard.Visible = false
	end
end)

waveDebriefRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	if localPlayer:GetAttribute("UpgradeDraftOpen") == true then
		return
	end
	debriefToken += 1
	local myToken = debriefToken

	local wNum = tonumber(payload.Wave) or 1
	local dur = math.max(1, tonumber(payload.DurationSec) or 1)
	local mins = math.floor(dur / 60)
	local secs = dur % 60
	local kills = tonumber(payload.Kills) or 0
	local hs = tonumber(payload.Headshots) or 0
	local hsPct = (kills > 0) and math.min(100, math.floor((hs / kills) * 100 + 0.5)) or 0
	local coinsEarned = tonumber(payload.CoinsEarned) or 0
	local bcEarned = tonumber(payload.BCEarned) or 0
	local bestStr = tonumber(payload.BestStreak) or 0
	local nextBoss = tostring(payload.NextBossName or "")

	debriefHeader.Text = string.format("WAVE %d CLEARED • %02d:%02d", wNum, mins, secs)
	statKillsVal.Text = tostring(kills)
	statHsVal.Text = tostring(hsPct) .. "%"
	statEarnVal.Text = string.format("$%d • %dBC", coinsEarned, bcEarned)
	statEarnVal.TextSize = (coinsEarned >= 1000) and 11 or 12
	statStreakVal.Text = tostring(bestStr) .. "x"

	if nextBoss ~= "" then
		debriefNextLbl.Text = string.format("⚠ NEXT: WAVE %d BOSS — %s!", tonumber(payload.NextWave) or (wNum + 1), string.upper(nextBoss))
		debriefNextLbl.TextColor3 = Color3.fromRGB(255, 118, 128)
		debriefStroke.Color = Color3.fromRGB(255, 168, 62)
	else
		debriefNextLbl.Text = string.format("NEXT: WAVE %d • %s", tonumber(payload.NextWave) or (wNum + 1), string.upper(tostring(payload.NextTier or "HORDE")))
		debriefNextLbl.TextColor3 = Color3.fromRGB(168, 214, 236)
		debriefStroke.Color = Color3.fromRGB(74, 232, 152)
	end

	debriefScale.Scale = 0.88
	debriefCard.Visible = true
	TweenService:Create(debriefScale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1,
	}):Play()

	task.delay(5.2, function()
		if debriefToken == myToken then
			debriefCard.Visible = false
		end
	end)
end)

-- =========================================================================
-- ACTIVE FIELD POWER-UPS BAR & OWNED COMPOUND PERKS STRIP
-- =========================================================================
local powerupsBar = Instance.new("Frame")
powerupsBar.Name = "ActivePowerupsBar"
powerupsBar.AnchorPoint = Vector2.new(0.5, 1)
powerupsBar.Position = UDim2.new(0.5, 0, 1, -122)
powerupsBar.Size = UDim2.fromOffset(480, 26)
powerupsBar.BackgroundTransparency = 1
powerupsBar.ZIndex = 20
powerupsBar.Parent = hudGui

local puLayout = Instance.new("UIListLayout")
puLayout.FillDirection = Enum.FillDirection.Horizontal
puLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
puLayout.VerticalAlignment = Enum.VerticalAlignment.Center
puLayout.Padding = UDim.new(0, 6)
puLayout.Parent = powerupsBar

local perksStrip = Instance.new("Frame")
perksStrip.Name = "OwnedPerksStrip"
perksStrip.AnchorPoint = Vector2.new(0, 1)
perksStrip.Position = UDim2.new(0, 16, 1, -166)
perksStrip.Size = UDim2.fromOffset(310, 24)
perksStrip.BackgroundTransparency = 1
perksStrip.ZIndex = 18
perksStrip.Parent = hudGui

local pkLayout = Instance.new("UIListLayout")
pkLayout.FillDirection = Enum.FillDirection.Horizontal
pkLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
pkLayout.Padding = UDim.new(0, 5)
pkLayout.Parent = perksStrip

powerupRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then return end
	for _, c in ipairs(powerupsBar:GetChildren()) do
		if c:IsA("TextLabel") then c:Destroy() end
	end
	if typeof(payload.ActiveBuffs) == "table" then
		for _, buff in ipairs(payload.ActiveBuffs) do
			local col = (typeof(buff.Color) == "Color3") and buff.Color or Color3.fromRGB(255, 212, 68)
			local pill = Instance.new("TextLabel")
			pill.Name = "Buff_" .. tostring(buff.Id)
			pill.AutomaticSize = Enum.AutomaticSize.X
			pill.Size = UDim2.fromOffset(0, 22)
			pill.BackgroundColor3 = Color3.fromRGB(16, 20, 26)
			pill.BackgroundTransparency = 0.08
			pill.BorderSizePixel = 0
			pill.Font = Enum.Font.GothamBlack
			pill.Text = string.format("★ %s  %ds", string.upper(tostring(buff.Name or buff.Id)), tonumber(buff.Remaining) or 0)
			pill.TextColor3 = col
			pill.TextSize = 11
			pill.ZIndex = 21
			pill.Parent = powerupsBar
			addCorner(pill, 5)
			addStroke(pill, col, 1.5, 0.1)
			local pad = Instance.new("UIPadding")
			pad.PaddingLeft = UDim.new(0, 9); pad.PaddingRight = UDim.new(0, 9)
			pad.Parent = pill
		end
	end

	for _, c in ipairs(perksStrip:GetChildren()) do
		if c:IsA("TextLabel") then c:Destroy() end
	end
	if typeof(payload.Perks) == "table" then
		for _, pk in ipairs(payload.Perks) do
			local col = (typeof(pk.Accent) == "Color3") and pk.Accent or Color3.fromRGB(82, 232, 162)
			local tag = Instance.new("TextLabel")
			tag.Name = "Perk_" .. tostring(pk.Id)
			tag.AutomaticSize = Enum.AutomaticSize.X
			tag.Size = UDim2.fromOffset(0, 20)
			tag.BackgroundColor3 = Color3.fromRGB(18, 22, 28)
			tag.BackgroundTransparency = 0.12
			tag.BorderSizePixel = 0
			tag.Font = Enum.Font.GothamBlack
			tag.Text = "◆ " .. tostring(pk.Short or pk.Id)
			tag.TextColor3 = col
			tag.TextSize = 10
			tag.ZIndex = 19
			tag.Parent = perksStrip
			addCorner(tag, 4)
			addStroke(tag, col, 1.2, 0.18)
			local pad = Instance.new("UIPadding")
			pad.PaddingLeft = UDim.new(0, 7); pad.PaddingRight = UDim.new(0, 7)
			pad.Parent = tag
		end
	end
end)

-- =========================================================================
-- MACHINED MILITARY AZIMUTH BEARING COMPASS (Flush above GunInfoPanel)
-- =========================================================================
local compassFrame = Instance.new("Frame")
compassFrame.Name = "TacticalCompass"
compassFrame.AnchorPoint = Vector2.new(1, 1)
compassFrame.Position = UDim2.new(1, -16, 1, -112)
compassFrame.Size = UDim2.fromOffset(224, 24)
compassFrame.BackgroundColor3 = COLOR_SURFACE
compassFrame.BackgroundTransparency = 0.14
compassFrame.BorderSizePixel = 0
compassFrame.ClipsDescendants = true
compassFrame.Parent = hudGui
addCorner(compassFrame, 5)

local compassHdgBox = Instance.new("TextLabel")
compassHdgBox.Name = "HeadingBox"
compassHdgBox.AnchorPoint = Vector2.new(0, 0.5)
compassHdgBox.Position = UDim2.new(0, 6, 0.5, 0)
compassHdgBox.Size = UDim2.fromOffset(58, 16)
compassHdgBox.BackgroundColor3 = COLOR_SURFACE_DARK
compassHdgBox.BorderSizePixel = 0
compassHdgBox.Font = Enum.Font.Code
compassHdgBox.Text = "HDG 000"
compassHdgBox.TextColor3 = Color3.fromRGB(214, 178, 98)
compassHdgBox.TextSize = 10
compassHdgBox.ZIndex = 6
compassHdgBox.Parent = compassFrame
addCorner(compassHdgBox, 3)

local compassTapeLbl = Instance.new("TextLabel")
compassTapeLbl.Name = "BearingTape"
compassTapeLbl.AnchorPoint = Vector2.new(1, 0.5)
compassTapeLbl.Position = UDim2.new(1, -6, 0.5, 0)
compassTapeLbl.Size = UDim2.new(1, -72, 0, 16)
compassTapeLbl.BackgroundTransparency = 1
compassTapeLbl.Font = Enum.Font.Code
compassTapeLbl.Text = "345  |  N  |  015"
compassTapeLbl.TextColor3 = Color3.fromRGB(224, 230, 236)
compassTapeLbl.TextSize = 10
compassTapeLbl.ZIndex = 5
compassTapeLbl.Parent = compassFrame

local compassNotch = Instance.new("Frame")
compassNotch.Name = "LubberNotch"
compassNotch.AnchorPoint = Vector2.new(0.5, 0)
compassNotch.Position = UDim2.new(0.5, 31, 0, 2)
compassNotch.Size = UDim2.fromOffset(2, 4)
compassNotch.BackgroundColor3 = Color3.fromRGB(214, 178, 98)
compassNotch.BorderSizePixel = 0
compassNotch.ZIndex = 7
compassNotch.Parent = compassFrame

local COMPASS_MARKS: { [number]: string } = {
	[0] = "N", [45] = "NE", [90] = "E", [135] = "SE",
	[180] = "S", [225] = "SW", [270] = "W", [315] = "NW",
}
local function formatBearingMark(deg: number): string
	local d = ((deg % 360) + 360) % 360
	return COMPASS_MARKS[d] or string.format("%03d", d)
end

local lastCompassHeading = -1
RunService.RenderStepped:Connect(function()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local lv = cam.CFrame.LookVector
	local deg = math.floor((math.deg(math.atan2(lv.X, -lv.Z)) + 360) % 360 + 0.5) % 360
	if deg == lastCompassHeading then return end
	lastCompassHeading = deg
	local card = COMPASS_MARKS[math.floor(((deg + 22.5) % 360) / 45) * 45] or "N"
	compassHdgBox.Text = string.format("%03d° %s", deg, card)
	local snap = math.floor((deg + 7.5) / 15) * 15
	compassTapeLbl.Text = string.format("%s · %s · [%s] · %s · %s",
		formatBearingMark(snap - 30),
		formatBearingMark(snap - 15),
		formatBearingMark(snap),
		formatBearingMark(snap + 15),
		formatBearingMark(snap + 30))
end)

-- =========================================================================
-- LIVE REALISTIC MILITARY HARDWARE CHASSIS & 20-THEME HUD RESTYLER (ZERO NEON!)
-- =========================================================================
local hudChassisHandles: { TacticalUIKit.ChassisHandle } = {}
local hardwareLeds: { Frame } = {}

local function registerHardwarePanel(panel: GuiObject, opts: TacticalUIKit.ChassisOptions)
	local h = TacticalUIKit.ApplyChassis(panel, opts)
	table.insert(hudChassisHandles, h)
	if h.DiodeCore then
		table.insert(hardwareLeds, h.DiodeCore)
	end
	return h
end

-- Apply vibrant glossy thick-outlined Cartoon Chassis to every primary HUD widget!
registerHardwarePanel(baseHud, { Rivets = true, Diode = true, EtchLines = false, Stencil = "", CornerRadius = 12 })
registerHardwarePanel(survivorPanel, { Rivets = true, Diode = false, EtchLines = false, Stencil = "", CornerRadius = 12 })
registerHardwarePanel(gunPanel, { Rivets = true, Diode = true, EtchLines = false, Stencil = "", CornerRadius = 12 })
registerHardwarePanel(compassFrame, { Rivets = false, Diode = false, EtchLines = false, CornerRadius = 8 })
registerHardwarePanel(streakCard, { Rivets = false, Diode = false, EtchLines = false, CornerRadius = 10 })
registerHardwarePanel(debriefCard, { Rivets = true, Diode = false, EtchLines = false, Stencil = "", CornerRadius = 14 })
registerHardwarePanel(bossBar, { Rivets = true, Diode = true, EtchLines = false, Stencil = "", CornerRadius = 12 })

-- Chunky Vivid Neon-Green over Red Health Bars & High-Contrast Cartoon Gauges!
TacticalUIKit.ApplyChunkyHPBar(baseBarBg, baseFill)
TacticalUIKit.ApplyChunkyHPBar(hpBg, hpFill)
TacticalUIKit.ApplyRecessedBar(armorBg, armorFill, 0)
TacticalUIKit.ApplyRecessedBar(reloadBarBg, reloadBarFill, 0)
TacticalUIKit.ApplyRecessedBar(bossBarBg, bossFill, 0)

-- Glossy 3D-Beveled Cartoon Buttons
TacticalUIKit.ApplyGlossyPill(shopBtn, Color3.fromRGB(48, 168, 246), 2.2, 7)
TacticalUIKit.ApplyGlossyPill(loadoutBtn, Color3.fromRGB(122, 86, 224), 2.2, 7)
TacticalUIKit.ApplyGlossyPill(skipBtn, Color3.fromRGB(42, 224, 96), 2.6, 9)
TacticalUIKit.ApplyGlossyPill(startEndlessBtn, Color3.fromRGB(246, 152, 32), 2.6, 9)

-- Bold FredokaOne Pure-Black Outlined Typography on ALL Primary HUD Readouts!
for _, lbl in ipairs({
	waveLabel, phaseStatusLabel, baseTitleOverlay, baseValueOverlay,
	coinsLabel, blackCoinsLabel, killsLabel, hpText, armorText, metaLabel,
	gunNameLabel, magLabel, reserveLabel, modeLabel, reloadStatusLabel,
	bossTitleLabel, bossPhaseBadge, bossHpLabel, bossWarnLabel,
	shopBtn, loadoutBtn, skipBtn, startEndlessBtn,
}) do
	if lbl then
		TacticalUIKit.StyleText(lbl, 2.0)
	end
end
TacticalUIKit.StyleText(waveLabel, 2.2, Color3.fromRGB(255, 232, 76))
TacticalUIKit.StyleText(baseValueOverlay, 2.0, Color3.new(1, 1, 1))
TacticalUIKit.StyleText(hpText, 2.0, Color3.new(1, 1, 1))
TacticalUIKit.StyleText(coinsLabel, 2.0, Color3.fromRGB(255, 228, 62))
TacticalUIKit.StyleText(blackCoinsLabel, 2.0, Color3.fromRGB(232, 154, 255))

-- Chunky Outlined Glossy Backpack Hotbar Slots
for _, slot in pairs(backpackSlots) do
	TacticalUIKit.ApplyCardPlate(slot.Button, Color3.fromRGB(255, 224, 72))
	local numLbl = slot.Button:FindFirstChild("SlotNumber")
	local nameLbl = slot.Button:FindFirstChild("SlotLabel")
	if numLbl then TacticalUIKit.StyleText(numLbl, 1.8) end
	if nameLbl then TacticalUIKit.StyleText(nameLbl, 1.8) end
end
TacticalUIKit.ApplyCardPlate(mythBtn, Color3.fromRGB(224, 126, 255))
TacticalUIKit.StyleText(mythKeyLbl, 1.8, Color3.fromRGB(255, 224, 92))
TacticalUIKit.StyleText(mythNameLbl, 1.8, Color3.fromRGB(238, 174, 255))
mythSelBar.BackgroundColor3 = Color3.fromRGB(255, 224, 72)

-- =========================================================================
-- LEFT-SIDE 2-COLUMN CHECKERED ICON DOCK (Exact Match to Reference Image 1!)
--   Row 1: Guns (Teal)       | Store (Purple, Gold text)
--   Row 2: Gears (Amber)     | Tasks (Crimson-Pink)
--   Row 3: Zombies (Emerald) | Rewards (Golden-Yellow)
--   Row 4: Inventory (Periwinkle-Blue)
-- =========================================================================
local ALL_MODALS = {
	"ShopOpen",
	"DefenseUIOpen",
	"BlackMarketOpen",
	"UpgradeDraftOpen",
	"LoadoutOpen",
	"NoteOpen",
	"ZombieCodexOpen",
	"RewardsHubOpen",
}

local function toggleExclusiveModal(targetAttr: string, extraSetup: (() -> ())?)
	local alreadyOpen = localPlayer:GetAttribute(targetAttr) == true
	for _, attr in ipairs(ALL_MODALS) do
		if localPlayer:GetAttribute(attr) == true then
			localPlayer:SetAttribute(attr, false)
		end
	end
	if not alreadyOpen then
		if extraSetup then
			extraSetup()
		end
		localPlayer:SetAttribute(targetAttr, true)
	end
end

local leftDock = Instance.new("Frame")
leftDock.Name = "LeftActionDock"
leftDock.AnchorPoint = Vector2.new(0, 0.5)
leftDock.Position = UDim2.new(0, 12, 0.43, 0)
leftDock.Size = UDim2.fromOffset(146, 312)
leftDock.BackgroundTransparency = 1
leftDock.BorderSizePixel = 0
leftDock.ZIndex = 6
leftDock.Parent = hudGui

local dockGrid = Instance.new("UIGridLayout")
dockGrid.CellSize = UDim2.fromOffset(66, 72)
dockGrid.CellPadding = UDim2.fromOffset(10, 6)
dockGrid.FillDirection = Enum.FillDirection.Horizontal
dockGrid.FillDirectionMaxCells = 2
dockGrid.SortOrder = Enum.SortOrder.LayoutOrder
dockGrid.Parent = leftDock

local dockGuns = TacticalUIKit.CreateDockTile({
	Name = "Guns",
	Label = "Guns",
	IconKind = "Guns",
	ColorA = Color3.fromRGB(76, 146, 168),
	ColorB = Color3.fromRGB(102, 178, 200),
	LayoutOrder = 1,
	OnClick = function()
		toggleExclusiveModal("ShopOpen", function()
			localPlayer:SetAttribute("ShopTab", "Guns")
		end)
	end,
})
dockGuns.Container.Parent = leftDock

local dockStore = TacticalUIKit.CreateDockTile({
	Name = "Store",
	Label = "Store",
	IconKind = "Store",
	ColorA = Color3.fromRGB(142, 32, 174),
	ColorB = Color3.fromRGB(174, 56, 208),
	LabelColor = Color3.fromRGB(255, 208, 74),
	LayoutOrder = 2,
	OnClick = function()
		toggleExclusiveModal("ShopOpen", function()
			localPlayer:SetAttribute("ShopTab", "Store")
		end)
	end,
})
dockStore.Container.Parent = leftDock

local dockGears = TacticalUIKit.CreateDockTile({
	Name = "Gears",
	Label = "Gears",
	IconKind = "Gears",
	ColorA = Color3.fromRGB(184, 128, 44),
	ColorB = Color3.fromRGB(212, 156, 68),
	LayoutOrder = 3,
	OnClick = function()
		toggleExclusiveModal("DefenseUIOpen")
	end,
})
dockGears.Container.Parent = leftDock

local dockTasks = TacticalUIKit.CreateDockTile({
	Name = "Tasks",
	Label = "Tasks",
	IconKind = "Tasks",
	ColorA = Color3.fromRGB(154, 22, 74),
	ColorB = Color3.fromRGB(192, 42, 100),
	LayoutOrder = 4,
	OnClick = function()
		toggleExclusiveModal("LoadoutOpen", function()
			localPlayer:SetAttribute("LoadoutTab", "Contracts")
		end)
	end,
})
dockTasks.Container.Parent = leftDock

local dockZombies = TacticalUIKit.CreateDockTile({
	Name = "Zombies",
	Label = "Zombies",
	IconKind = "Zombies",
	ColorA = Color3.fromRGB(32, 142, 68),
	ColorB = Color3.fromRGB(54, 178, 92),
	LayoutOrder = 5,
	OnClick = function()
		toggleExclusiveModal("ZombieCodexOpen")
	end,
})
dockZombies.Container.Parent = leftDock

local dockRewards = TacticalUIKit.CreateDockTile({
	Name = "Rewards",
	Label = "Rewards",
	IconKind = "Rewards",
	ColorA = Color3.fromRGB(184, 168, 36),
	ColorB = Color3.fromRGB(218, 202, 58),
	LayoutOrder = 6,
	OnClick = function()
		toggleExclusiveModal("RewardsHubOpen")
	end,
})
dockRewards.Container.Parent = leftDock

local dockInventory = TacticalUIKit.CreateDockTile({
	Name = "Inventory",
	Label = "Inventory",
	IconKind = "Inventory",
	ColorA = Color3.fromRGB(92, 112, 188),
	ColorB = Color3.fromRGB(118, 138, 214),
	LayoutOrder = 7,
	OnClick = function()
		toggleExclusiveModal("LoadoutOpen", function()
			localPlayer:SetAttribute("LoadoutTab", "Arsenal")
		end)
	end,
})
dockInventory.Container.Parent = leftDock

rewardsCodexRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then return end
	dockRewards.SetBadge(tonumber(payload.ReadyGifts) or 0)
	dockZombies.SetBadge(tonumber(payload.ReadyCodex) or 0)
end)

-- =========================================================================
-- BOTTOM-LEFT GLOSSY EMERALD CURRENCY PILL & CHUNKY UPGRADE BUTTON (Image 3!)
-- Docked cleanly above SurvivorPanel with animated floating +$ / +BC gain popups!
-- =========================================================================
local glossyActionStack = Instance.new("Frame")
glossyActionStack.Name = "GlossyCurrencyStack"
glossyActionStack.AnchorPoint = Vector2.new(0, 1)
glossyActionStack.Position = UDim2.new(0, 16, 1, -110)
glossyActionStack.Size = UDim2.fromOffset(252, 74)
glossyActionStack.BackgroundTransparency = 1
glossyActionStack.ZIndex = 7
glossyActionStack.Parent = hudGui

local coinsPill = Instance.new("Frame")
coinsPill.Name = "CoinsPill"
coinsPill.Position = UDim2.fromOffset(0, 0)
coinsPill.Size = UDim2.fromOffset(148, 34)
coinsPill.ZIndex = 8
coinsPill.Parent = glossyActionStack
TacticalUIKit.ApplyGlossyPill(coinsPill, Color3.fromRGB(46, 224, 106), 2.8, 10)

local coinIcon = IconArtFactory.CreateVectorIcon("Coin", coinsPill, 26, 11)
coinIcon.AnchorPoint = Vector2.new(0, 0.5)
coinIcon.Position = UDim2.new(0, 6, 0.5, 0)

local coinsPillValue = Instance.new("TextLabel")
coinsPillValue.Name = "CoinsValue"
coinsPillValue.Position = UDim2.fromOffset(36, 0)
coinsPillValue.Size = UDim2.new(1, -42, 1, 0)
coinsPillValue.BackgroundTransparency = 1
coinsPillValue.Text = "1,000,000"
coinsPillValue.TextColor3 = Color3.new(1, 1, 1)
coinsPillValue.TextSize = 18
coinsPillValue.TextScaled = true
coinsPillValue.TextXAlignment = Enum.TextXAlignment.Left
coinsPillValue.ZIndex = 12
coinsPillValue.Parent = coinsPill
TacticalUIKit.StyleText(coinsPillValue, 2.4, Color3.new(1, 1, 1))

local bcPill = Instance.new("Frame")
bcPill.Name = "BlackCoinPill"
bcPill.Position = UDim2.fromOffset(156, 0)
bcPill.Size = UDim2.fromOffset(96, 34)
bcPill.ZIndex = 8
bcPill.Parent = glossyActionStack
TacticalUIKit.ApplyGlossyPill(bcPill, Color3.fromRGB(168, 52, 224), 2.8, 10)

local bcIcon = IconArtFactory.CreateVectorIcon("BlackCoin", bcPill, 24, 11)
bcIcon.AnchorPoint = Vector2.new(0, 0.5)
bcIcon.Position = UDim2.new(0, 6, 0.5, 0)

local bcPillValue = Instance.new("TextLabel")
bcPillValue.Name = "BCValue"
bcPillValue.Position = UDim2.fromOffset(32, 0)
bcPillValue.Size = UDim2.new(1, -38, 1, 0)
bcPillValue.BackgroundTransparency = 1
bcPillValue.Text = "0"
bcPillValue.TextColor3 = Color3.new(1, 1, 1)
bcPillValue.TextSize = 19
bcPillValue.TextXAlignment = Enum.TextXAlignment.Left
bcPillValue.ZIndex = 12
bcPillValue.Parent = bcPill
TacticalUIKit.StyleText(bcPillValue, 2.4, Color3.new(1, 1, 1))

-- Exact Image-3 Chunky Glossy Green "Upgrade" Button directly underneath the Coins Pill!
local quickUpgradeBtn = Instance.new("TextButton")
quickUpgradeBtn.Name = "QuickUpgradeButton"
quickUpgradeBtn.Position = UDim2.fromOffset(0, 40)
quickUpgradeBtn.Size = UDim2.fromOffset(148, 34)
quickUpgradeBtn.Text = "Upgrade"
quickUpgradeBtn.TextColor3 = Color3.new(1, 1, 1)
quickUpgradeBtn.TextSize = 22
quickUpgradeBtn.ZIndex = 9
quickUpgradeBtn.Parent = glossyActionStack
TacticalUIKit.ApplyGlossyPill(quickUpgradeBtn, Color3.fromRGB(46, 224, 106), 2.8, 10)
TacticalUIKit.StyleText(quickUpgradeBtn, 2.6, Color3.new(1, 1, 1))
quickUpgradeBtn.MouseButton1Click:Connect(function()
	toggleExclusiveModal("DefenseUIOpen")
end)

local rankBadgePill = Instance.new("Frame")
rankBadgePill.Name = "RankBadgePill"
rankBadgePill.Position = UDim2.fromOffset(156, 40)
rankBadgePill.Size = UDim2.fromOffset(96, 34)
rankBadgePill.ZIndex = 8
rankBadgePill.Parent = glossyActionStack
TacticalUIKit.ApplyGlossyPill(rankBadgePill, Color3.fromRGB(48, 152, 242), 2.8, 10)

local rankPillLbl = Instance.new("TextLabel")
rankPillLbl.Size = UDim2.fromScale(1, 1)
rankPillLbl.BackgroundTransparency = 1
rankPillLbl.Text = "Lv.1 • R1"
rankPillLbl.TextColor3 = Color3.new(1, 1, 1)
rankPillLbl.TextSize = 16
rankPillLbl.ZIndex = 12
rankPillLbl.Parent = rankBadgePill
TacticalUIKit.StyleText(rankPillLbl, 2.2, Color3.new(1, 1, 1))

-- Shift ActiveUpgradesStrip slightly higher so it never touches GlossyCurrencyStack!
activeUpgradesStrip.Position = UDim2.new(0, 16, 1, -190)

local function formatCommaInt(n: number): string
	local s = tostring(math.floor(n))
	local rev = string.reverse(s)
	local grouped = string.gsub(rev, "(%d%d%d)", "%1,")
	local res = string.reverse(grouped)
	if string.sub(res, 1, 1) == "," then
		res = string.sub(res, 2)
	end
	return res
end

syncGlossyPills = function(coins: number, bc: number, lvl: number, rnk: number)
	coinsPillValue.Text = formatCommaInt(coins)
	bcPillValue.Text = formatCommaInt(bc)
	rankPillLbl.Text = string.format("Lv.%d • R%d", lvl, rnk)
end

spawnFloatingGain = function(text: string, color: Color3)
	local pop = Instance.new("TextLabel")
	pop.AnchorPoint = Vector2.new(0.5, 1)
	pop.Position = UDim2.new(0, 74 + math.random(-22, 22), 0, -4)
	pop.Size = UDim2.fromOffset(130, 24)
	pop.BackgroundTransparency = 1
	pop.Text = text
	pop.TextColor3 = color
	pop.TextSize = 18
	pop.ZIndex = 24
	pop.Parent = glossyActionStack
	TacticalUIKit.StyleText(pop, 2.2, color)
	TweenService:Create(pop, TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = pop.Position - UDim2.fromOffset(0, 46),
		TextTransparency = 1,
	}):Play()
	local st = pop:FindFirstChild("CartoonTextStroke")
	if st and st:IsA("UIStroke") then
		TweenService:Create(st, TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 1,
		}):Play()
	end
	task.delay(1.0, function()
		if pop.Parent then pop:Destroy() end
	end)
end

-- =========================================================================
-- DRAMATIC CARTOON BOSS ENTRANCE SPLASH CARD (3D Boss Head + Animated Slam!)
-- =========================================================================
local bossSplash = Instance.new("Frame")
bossSplash.Name = "BossEntranceSplash"
bossSplash.AnchorPoint = Vector2.new(0.5, 0)
bossSplash.Position = UDim2.new(0.5, 0, 0, 126)
bossSplash.Size = UDim2.fromOffset(410, 96)
bossSplash.BackgroundColor3 = Color3.fromRGB(218, 34, 52)
bossSplash.BorderSizePixel = 0
bossSplash.Visible = false
bossSplash.ZIndex = 26
bossSplash.Parent = hudGui
TacticalUIKit.ApplyChassis(bossSplash, { Rivets = false, Diode = false, AccentTrim = false, CornerRadius = 14 })
TacticalUIKit.ApplyCheckerBg(bossSplash, Color3.fromRGB(186, 24, 42), Color3.fromRGB(224, 44, 62), 6, 2, 27)

local bossSplashScale = Instance.new("UIScale")
bossSplashScale.Scale = 1
bossSplashScale.Parent = bossSplash

local bossSplashPortrait = Instance.new("Frame")
bossSplashPortrait.Position = UDim2.fromOffset(10, 10)
bossSplashPortrait.Size = UDim2.fromOffset(76, 76)
bossSplashPortrait.BackgroundColor3 = Color3.fromRGB(26, 16, 22)
bossSplashPortrait.BorderSizePixel = 0
bossSplashPortrait.ZIndex = 29
bossSplashPortrait.Parent = bossSplash
local bspC = Instance.new("UICorner")
bspC.CornerRadius = UDim.new(0, 10)
bspC.Parent = bossSplashPortrait
local bspS = Instance.new("UIStroke")
bspS.Color = Color3.fromRGB(12, 14, 18)
bspS.Thickness = 2.6
bspS.Parent = bossSplashPortrait

local bossSplashTag = Instance.new("TextLabel")
bossSplashTag.Position = UDim2.fromOffset(96, 10)
bossSplashTag.Size = UDim2.new(1, -108, 0, 18)
bossSplashTag.BackgroundTransparency = 1
bossSplashTag.Text = "⚠ BOSS APPROACHING ⚠"
bossSplashTag.TextColor3 = Color3.fromRGB(255, 228, 76)
bossSplashTag.TextSize = 14
bossSplashTag.TextXAlignment = Enum.TextXAlignment.Left
bossSplashTag.ZIndex = 30
bossSplashTag.Parent = bossSplash
TacticalUIKit.StyleText(bossSplashTag, 2.0, Color3.fromRGB(255, 228, 76))

local bossSplashTitle = Instance.new("TextLabel")
bossSplashTitle.Position = UDim2.fromOffset(96, 28)
bossSplashTitle.Size = UDim2.new(1, -108, 0, 32)
bossSplashTitle.BackgroundTransparency = 1
bossSplashTitle.Text = "THE BUTCHER"
bossSplashTitle.TextColor3 = Color3.new(1, 1, 1)
bossSplashTitle.TextSize = 26
bossSplashTitle.TextXAlignment = Enum.TextXAlignment.Left
bossSplashTitle.ZIndex = 30
bossSplashTitle.Parent = bossSplash
TacticalUIKit.StyleText(bossSplashTitle, 2.8, Color3.new(1, 1, 1))

local bossSplashSub = Instance.new("TextLabel")
bossSplashSub.Position = UDim2.fromOffset(96, 62)
bossSplashSub.Size = UDim2.new(1, -108, 0, 22)
bossSplashSub.BackgroundTransparency = 1
bossSplashSub.Text = "STAGE BOSS"
bossSplashSub.TextColor3 = Color3.fromRGB(255, 232, 182)
bossSplashSub.TextSize = 14
bossSplashSub.TextXAlignment = Enum.TextXAlignment.Left
bossSplashSub.ZIndex = 30
bossSplashSub.Parent = bossSplash
TacticalUIKit.StyleText(bossSplashSub, 2.0, Color3.fromRGB(255, 232, 182))

local bossSplashToken = 0
showBossSplash = function(bossName: string, subtitle: string, bossType: string, accent: Color3)
	bossSplashToken += 1
	local tok = bossSplashToken
	bossSplashTitle.Text = string.upper(bossName)
	bossSplashSub.Text = subtitle
	bossSplashTag.TextColor3 = accent
	for _, ch in ipairs(bossSplashPortrait:GetChildren()) do
		if ch:IsA("ViewportFrame") then ch:Destroy() end
	end
	IconArtFactory.CreateZombieHead(bossType, bossSplashPortrait, 30)

	bossSplash.Visible = true
	bossSplashScale.Scale = 0.65
	TweenService:Create(bossSplashScale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.0 }):Play()
	task.delay(3.4, function()
		if bossSplashToken == tok and bossSplash.Parent then
			local outTw = TweenService:Create(bossSplashScale, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.72 })
			outTw:Play()
			outTw.Completed:Connect(function()
				if bossSplashToken == tok then
					bossSplash.Visible = false
				end
			end)
		end
	end)
end

-- Subtle 1.4s physical hardware diode pulse
task.spawn(function()
	local dim = false
	while true do
		task.wait(1.4)
		dim = not dim
		for _, led in ipairs(hardwareLeds) do
			if led.Parent then
				led.BackgroundTransparency = dim and 0.62 or 0.14
			end
		end
	end
end)

local function applyUITheme(themeId: string)
	local theme = TacticalUIKit.GetTheme(themeId)
	COLOR_SURFACE = theme.Surface
	COLOR_SURFACE_DARK = theme.SurfaceDark
	COLOR_BORDER = theme.Border
	COLOR_BORDER_SELECTED = theme.Accent

	for _, h in ipairs(hudChassisHandles) do
		h:ApplyTheme(theme)
	end
	streakCard.BackgroundColor3 = theme.SurfaceDark
	debriefCard.BackgroundColor3 = theme.SurfaceDark
	gunNameLabel.TextColor3 = theme.TextPrimary
	waveLabel.TextColor3 = theme.Accent
	skinTelemetryLabel.TextColor3 = theme.Accent
	mythSelBar.BackgroundColor3 = theme.Accent
	compassHdgBox.BackgroundColor3 = theme.SurfaceDark
	compassHdgBox.TextColor3 = theme.Accent
	compassNotch.BackgroundColor3 = theme.Accent
	compassTapeLbl.TextColor3 = theme.TextPrimary
end

local currentHotbarSkinId = "Standard"
local function applyHotbarWeaponSkin(skinId: string)
	if skinId == "" then return end
	-- Always update Stat-Trak active skin badge & color dot
	for _, sk in ipairs(GameConfig.WeaponSkins or {}) do
		if sk.Id == skinId then
			currentSkinDisplayName = tostring(sk.Name or skinId)
			skinSwatchDot.BackgroundColor3 = sk.Swatch or Color3.fromRGB(92, 98, 108)
			break
		end
	end
	refreshSkinTelemetry()
	if skinId == currentHotbarSkinId then return end
	currentHotbarSkinId = skinId
	for weaponId, slot in pairs(backpackSlots) do
		local prevTr = slot.Icon.ImageTransparency
		slot.Icon:Destroy()
		local newIcon = WeaponIconFactory.CreateIcon(
			weaponId,
			slot.Button,
			UDim2.new(1, -10, 1, -24),
			UDim2.new(0, 5, 0, 10),
			skinId
		)
		newIcon.ZIndex = 2
		newIcon.ImageTransparency = prevTr
		slot.Icon = newIcon
	end
	if displayedMythicalId ~= "" then
		mythIconHolder:ClearAllChildren()
		local vp = WeaponIconFactory.CreateIcon(displayedMythicalId, mythIconHolder, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), skinId)
		vp.ZIndex = 2
	end
end

cosmeticRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then return end
	if typeof(payload.EquippedTheme) == "string" then
		applyUITheme(payload.EquippedTheme)
	end
	if typeof(payload.EquippedSkin) == "string" then
		applyHotbarWeaponSkin(payload.EquippedSkin)
	end
end)
localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then
		applyUITheme(tid)
	end
end)
localPlayer:GetAttributeChangedSignal("EquippedWeaponSkin"):Connect(function()
	local sid = localPlayer:GetAttribute("EquippedWeaponSkin")
	if typeof(sid) == "string" and sid ~= "" then
		applyHotbarWeaponSkin(sid)
	end
end)
local initTheme = localPlayer:GetAttribute("EquippedUITheme")
if typeof(initTheme) == "string" and initTheme ~= "" then
	applyUITheme(initTheme)
else
	applyUITheme("EmeraldArcade")
end
local initSkin = localPlayer:GetAttribute("EquippedWeaponSkin")
if typeof(initSkin) == "string" and initSkin ~= "" then
	applyHotbarWeaponSkin(initSkin)
end

