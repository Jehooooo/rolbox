--!strict
-- UpgradeChoiceUI.client.luau
-- Premium Every-Two-Rounds Roguelike 3-Choice Upgrade Modal:
--   * Tactical dark-glass full-screen overlay with countdown bar ("CHOOSE YOUR UPGRADE — 24s")
--   * 3 vertical cards with spinning 3D ViewportFrame upgrade emblems (100% native Roblox parts)
--   * 6 Rarity color tiers (Common / Uncommon / Rare / Epic / Legendary / Mythical)
--   * Category tag, Lv.X -> Lv.Y progression badge, hover lift tween, dramatic lock-in burst & SFX

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local TacticalUIKit = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TacticalUIKit"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local choiceOpenRemote = remotes:WaitForChild("UpgradeChoiceOpen") :: RemoteEvent
local pickUpgradeRemote = remotes:WaitForChild("PickUpgradeChoice") :: RemoteFunction

local rarityColors = GameConfig.RoguelikeUpgrades.RarityColors

local function addCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

local function addStroke(inst: GuiObject, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.Parent = inst
	return s
end

local function playUiSfx(soundId: string, volume: number, speed: number)
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.Parent = SoundService
	s:Play()
	task.delay(2.0, function()
		if s.Parent then s:Destroy() end
	end)
end

-- Build 100% native 3D Roblox emblem inside a ViewportFrame for each upgrade card!
local function buildEmblemViewport(parent: Instance, iconShape: string, accent: Color3): (ViewportFrame, Model)
	local vp = Instance.new("ViewportFrame")
	vp.Name = "Emblem3D"
	vp.AnchorPoint = Vector2.new(0.5, 0)
	vp.Position = UDim2.new(0.5, 0, 0, 52)
	vp.Size = UDim2.fromOffset(96, 86)
	vp.BackgroundColor3 = Color3.fromRGB(16, 18, 22)
	vp.BackgroundTransparency = 0.25
	vp.BorderSizePixel = 0
	vp.Ambient = Color3.fromRGB(185, 192, 205)
	vp.LightColor = Color3.fromRGB(255, 255, 255)
	vp.LightDirection = Vector3.new(-1, -1, -1)
	vp.Parent = parent
	addCorner(vp, 8)
	addStroke(vp, accent, 1.2, 0.35)

	local wm = Instance.new("WorldModel")
	wm.Parent = vp

	local model = Instance.new("Model")
	model.Parent = wm

	local function part(sz: Vector3, cf: CFrame, col: Color3, mat: Enum.Material?, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Size = sz
		p.CFrame = cf
		p.Color = col
		p.Material = mat or Enum.Material.Neon
		p.Anchored = true
		p.CanCollide = false
		if shape then p.Shape = shape end
		p.Parent = model
		return p
	end

	local darkMetal = Color3.fromRGB(48, 54, 64)
	if iconShape == "Cross" then
		part(Vector3.new(0.65, 2.2, 0.55), CFrame.identity, accent)
		part(Vector3.new(2.2, 0.65, 0.55), CFrame.identity, accent)
	elseif iconShape == "Shield" then
		part(Vector3.new(2.0, 2.3, 0.38), CFrame.identity, darkMetal, Enum.Material.DiamondPlate)
		part(Vector3.new(1.5, 1.75, 0.44), CFrame.identity, accent, Enum.Material.Neon)
	elseif iconShape == "Bolt" then
		part(Vector3.new(0.55, 1.5, 0.45), CFrame.new(-0.22, 0.52, 0) * CFrame.Angles(0, 0, math.rad(-22)), accent)
		part(Vector3.new(0.55, 1.5, 0.45), CFrame.new(0.22, -0.52, 0) * CFrame.Angles(0, 0, math.rad(-22)), accent)
	elseif iconShape == "Flame" then
		part(Vector3.new(1.4, 1.4, 1.4), CFrame.new(0, -0.25, 0), accent, Enum.Material.Neon, Enum.PartType.Ball)
		part(Vector3.new(0.9, 1.5, 0.9), CFrame.new(0, 0.55, 0) * CFrame.Angles(0, 0, math.rad(12)), Color3.fromRGB(255, 224, 92))
	elseif iconShape == "Blast" then
		part(Vector3.new(1.3, 1.3, 1.3), CFrame.identity, accent, Enum.Material.Neon, Enum.PartType.Ball)
		for i = 1, 4 do
			part(Vector3.new(0.32, 2.5, 0.32), CFrame.Angles(0, 0, math.rad(i * 45)), Color3.fromRGB(255, 228, 128))
		end
	elseif iconShape == "Bullet" then
		part(Vector3.new(0.75, 1.6, 0.75), CFrame.new(0, -0.35, 0), Color3.fromRGB(218, 178, 68), Enum.Material.Metal, Enum.PartType.Cylinder)
		part(Vector3.new(0.72, 1.1, 0.72), CFrame.new(0, 0.72, 0), accent, Enum.Material.Neon, Enum.PartType.Ball)
	elseif iconShape == "Crosshair" then
		part(Vector3.new(2.2, 0.22, 0.22), CFrame.identity, accent)
		part(Vector3.new(0.22, 2.2, 0.22), CFrame.identity, accent)
		part(Vector3.new(1.4, 1.4, 0.28), CFrame.identity, darkMetal, Enum.Material.Metal)
	elseif iconShape == "Tower" then
		part(Vector3.new(1.6, 1.1, 1.6), CFrame.new(0, -0.55, 0), darkMetal, Enum.Material.DiamondPlate)
		part(Vector3.new(1.2, 0.85, 1.4), CFrame.new(0, 0.35, 0), accent, Enum.Material.Metal)
		part(Vector3.new(0.28, 0.28, 1.5), CFrame.new(-0.3, 0.35, -0.9), accent)
		part(Vector3.new(0.28, 0.28, 1.5), CFrame.new(0.3, 0.35, -0.9), accent)
	else
		-- Chevron / Ammo default
		part(Vector3.new(1.5, 1.8, 0.65), CFrame.identity, darkMetal, Enum.Material.Metal)
		part(Vector3.new(1.65, 0.36, 0.74), CFrame.new(0, 0.25, 0), accent)
		part(Vector3.new(1.65, 0.36, 0.74), CFrame.new(0, -0.35, 0), accent)
	end

	local cam = Instance.new("Camera")
	cam.CFrame = CFrame.lookAt(Vector3.new(0, 1.1, 4.4), Vector3.zero)
	cam.FieldOfView = 42
	cam.Parent = vp
	vp.CurrentCamera = cam

	return vp, model
end

-- Build ScreenGui with responsive viewport UIScale
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "UpgradeChoiceUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 45
screenGui.Enabled = false
screenGui.Parent = playerGui

local viewportScale = Instance.new("UIScale")
viewportScale.Scale = 1
viewportScale.Parent = screenGui

local function updateResponsiveScale()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then return end
	viewportScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.68, 1.08)
end
updateResponsiveScale()
task.spawn(function()
	local cam = Workspace.CurrentCamera
	if cam then cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale) end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local nc = Workspace.CurrentCamera
		if nc then
			updateResponsiveScale()
			nc:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
		end
	end)
end)

local backdrop = Instance.new("Frame")
backdrop.Name = "Backdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(10, 12, 16)
backdrop.BackgroundTransparency = 0.28
backdrop.BorderSizePixel = 0
backdrop.Parent = screenGui

local container = Instance.new("Frame")
container.Name = "DraftContainer"
container.AnchorPoint = Vector2.new(0.5, 0.5)
container.Position = UDim2.new(0.5, 0, 0.5, 0)
container.Size = UDim2.fromOffset(824, 452)
container.BackgroundColor3 = Color3.fromRGB(26, 29, 33)
container.BackgroundTransparency = 0.04
container.BorderSizePixel = 0
container.Parent = backdrop
addCorner(container, 8)
local draftChassis = TacticalUIKit.ApplyChassis(container, {
	Rivets = true, Diode = true, EtchLines = true, Stencil = "TAC-OPS // EVOLUTION", CornerRadius = 8,
})
local containerStroke = draftChassis.Stroke or addStroke(container, Color3.fromRGB(148, 124, 78), 1.4, 0.14)
local draftTopAccent = draftChassis.TopAccent or Instance.new("Frame")
draftTopAccent.Name = "DraftTopAccent"

local containerScale = Instance.new("UIScale")
containerScale.Scale = 1
containerScale.Parent = container

local headerTag = Instance.new("TextLabel")
headerTag.Position = UDim2.new(0, 24, 0, 10)
headerTag.Size = UDim2.new(1, -48, 0, 18)
headerTag.BackgroundTransparency = 1
headerTag.Text = "TACTICAL EVOLUTION DRAFT • EVERY 2 WAVES"
headerTag.TextColor3 = Color3.fromRGB(255, 224, 72)
headerTag.TextSize = 13
headerTag.Parent = container
TacticalUIKit.StyleText(headerTag, 2.0, Color3.fromRGB(255, 224, 72))

local headerTitle = Instance.new("TextLabel")
headerTitle.Name = "Title"
headerTitle.Position = UDim2.new(0, 24, 0, 28)
headerTitle.Size = UDim2.new(1, -48, 0, 34)
headerTitle.BackgroundTransparency = 1
headerTitle.Text = "CHOOSE YOUR UPGRADE"
headerTitle.TextColor3 = Color3.new(1, 1, 1)
headerTitle.TextSize = 28
headerTitle.Parent = container
TacticalUIKit.StyleText(headerTitle, 3.0, Color3.new(1, 1, 1))

local timerLabel = Instance.new("TextLabel")
timerLabel.Name = "TimerLabel"
timerLabel.Position = UDim2.new(0, 24, 0, 62)
timerLabel.Size = UDim2.new(1, -48, 0, 18)
timerLabel.BackgroundTransparency = 1
timerLabel.Text = "Auto-selecting in 25s"
timerLabel.TextColor3 = Color3.fromRGB(238, 250, 244)
timerLabel.TextSize = 14
timerLabel.Parent = container
TacticalUIKit.StyleText(timerLabel, 2.0, Color3.fromRGB(238, 250, 244))

local timerBarBg = Instance.new("Frame")
timerBarBg.Position = UDim2.new(0, 28, 0, 82)
timerBarBg.Size = UDim2.new(1, -56, 0, 5)
timerBarBg.BackgroundColor3 = Color3.fromRGB(36, 40, 48)
timerBarBg.BorderSizePixel = 0
timerBarBg.Parent = container
addCorner(timerBarBg, 3)

local timerBarFill = Instance.new("Frame")
timerBarFill.Size = UDim2.fromScale(1, 1)
timerBarFill.BackgroundColor3 = Color3.fromRGB(204, 168, 92)
timerBarFill.BorderSizePixel = 0
timerBarFill.Parent = timerBarBg
addCorner(timerBarFill, 3)
TacticalUIKit.ApplyRecessedBar(timerBarBg, timerBarFill, 4)

local cardsRow = Instance.new("Frame")
cardsRow.Name = "CardsRow"
cardsRow.Position = UDim2.new(0, 24, 0, 100)
cardsRow.Size = UDim2.new(1, -48, 0, 326)
cardsRow.BackgroundTransparency = 1
cardsRow.Parent = container

local rowLayout = Instance.new("UIListLayout")
rowLayout.FillDirection = Enum.FillDirection.Horizontal
rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
rowLayout.Padding = UDim.new(0, 18)
rowLayout.Parent = cardsRow

local spinningModels: { Model } = {}
local currentCardIds: { string } = {}
local draftToken = 0
local pickingLocked = false

RunService.RenderStepped:Connect(function(dt)
	if not screenGui.Enabled then
		return
	end
	for _, m in ipairs(spinningModels) do
		if m.Parent then
			m:PivotTo(m:GetPivot() * CFrame.Angles(0, dt * 1.35, 0))
		end
	end
end)

local function closeDraft()
	draftToken += 1
	table.clear(spinningModels)
	table.clear(currentCardIds)
	for _, c in ipairs(cardsRow:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	screenGui.Enabled = false
	localPlayer:SetAttribute("UpgradeDraftOpen", false)
	pickingLocked = false
end

local function submitUpgradePick(cardId: string, ctaLabel: TextLabel?)
	if pickingLocked or not screenGui.Enabled then return end
	pickingLocked = true
	playUiSfx("rbxassetid://9116351806", 0.72, 1.25)
	if ctaLabel then
		ctaLabel.Text = "LOCKED IN!"
		ctaLabel.BackgroundTransparency = 0
		ctaLabel.TextColor3 = Color3.fromRGB(14, 16, 20)
	end
	local ok, res = pcall(function()
		return pickUpgradeRemote:InvokeServer(cardId)
	end)
	if ok and typeof(res) == "table" and res.Success then
		task.delay(0.22, closeDraft)
	else
		pickingLocked = false
		if ctaLabel then
			ctaLabel.Text = "SELECT UPGRADE"
			ctaLabel.BackgroundTransparency = 0.82
		end
	end
end

local function openDraft(payload: any)
	closeDraft()
	draftToken += 1
	local myToken = draftToken
	local choices = payload.Choices
	if typeof(choices) ~= "table" or #choices == 0 then
		return
	end

	local timeout = tonumber(payload.Timeout) or 25
	local waveNum = tonumber(payload.Wave) or 2
	headerTitle.Text = string.format("WAVE %d CLEARED — CHOOSE YOUR UPGRADE", waveNum)
	timerBarFill.Size = UDim2.fromScale(1, 1)
	TweenService:Create(timerBarFill, TweenInfo.new(timeout, Enum.EasingStyle.Linear), {
		Size = UDim2.fromScale(0, 1),
	}):Play()

	for idx, card in ipairs(choices) do
		local rarity = tostring(card.Rarity or "Common")
		local accent = rarityColors[rarity] or Color3.fromRGB(196, 204, 214)

		local btn = Instance.new("TextButton")
		btn.Name = "UpgradeCard_" .. tostring(idx) .. "_" .. tostring(card.Id)
		btn.LayoutOrder = idx
		btn.Size = UDim2.fromOffset(244, 316)
		btn.BackgroundColor3 = Color3.fromRGB(29, 32, 38)
		btn.BorderSizePixel = 0
		btn.Text = ""
		btn.AutoButtonColor = false
		btn.Parent = cardsRow
		addCorner(btn, 7)
		local mutedCardCol = accent:Lerp(Color3.fromRGB(140, 146, 154), 0.28)
		local cardStroke = addStroke(btn, mutedCardCol, 1.4, 0.22)
		TacticalUIKit.ApplyCardPlate(btn, mutedCardCol)

		-- Top Rarity Banner
		local topBar = Instance.new("TextLabel")
		topBar.Size = UDim2.new(1, 0, 0, 28)
		topBar.BackgroundColor3 = accent
		topBar.BorderSizePixel = 0
		topBar.Text = string.upper(rarity)
		topBar.TextColor3 = Color3.new(1, 1, 1)
		topBar.TextSize = 14
		topBar.Parent = btn
		addCorner(topBar, 8)
		TacticalUIKit.StyleText(topBar, 2.2, Color3.new(1, 1, 1))
		TacticalUIKit.AttachButtonJuice(btn, true)

		-- Category + Stack Badge
		local catLbl = Instance.new("TextLabel")
		catLbl.Position = UDim2.new(0, 12, 0, 30)
		catLbl.Size = UDim2.new(0.55, 0, 0, 16)
		catLbl.BackgroundTransparency = 1
		catLbl.Font = Enum.Font.GothamBold
		catLbl.Text = tostring(card.Category or "UPGRADE")
		catLbl.TextColor3 = Color3.fromRGB(154, 164, 178)
		catLbl.TextSize = 10
		catLbl.TextXAlignment = Enum.TextXAlignment.Left
		catLbl.Parent = btn

		local lvLbl = Instance.new("TextLabel")
		lvLbl.Position = UDim2.new(0.55, 0, 0, 30)
		lvLbl.Size = UDim2.new(0.45, -12, 0, 16)
		lvLbl.BackgroundTransparency = 1
		lvLbl.Font = Enum.Font.GothamBold
		lvLbl.Text = string.format("Lv.%d → Lv.%d", card.CurrentLevel or 0, card.NextLevel or 1)
		lvLbl.TextColor3 = accent
		lvLbl.TextSize = 10
		lvLbl.TextXAlignment = Enum.TextXAlignment.Right
		lvLbl.Parent = btn

		-- 3D Spinning Emblem Preview
		local _, model3d = buildEmblemViewport(btn, tostring(card.IconShape or "Bolt"), accent)
		table.insert(spinningModels, model3d)

		-- Upgrade Name
		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.new(0, 14, 0, 148)
		nameLbl.Size = UDim2.new(1, -28, 0, 36)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Text = tostring(card.Name or card.Id)
		nameLbl.TextColor3 = Color3.new(1, 1, 1)
		nameLbl.TextSize = 18
		nameLbl.TextWrapped = true
		nameLbl.Parent = btn
		TacticalUIKit.StyleText(nameLbl, 2.2, Color3.new(1, 1, 1))

		-- Stat Delta Pill
		local deltaLbl = Instance.new("TextLabel")
		deltaLbl.AnchorPoint = Vector2.new(0.5, 0)
		deltaLbl.Position = UDim2.new(0.5, 0, 0, 190)
		deltaLbl.Size = UDim2.new(1, -36, 0, 24)
		deltaLbl.BackgroundColor3 = Color3.fromRGB(32, 36, 46)
		deltaLbl.BorderSizePixel = 0
		deltaLbl.Font = Enum.Font.GothamBold
		deltaLbl.Text = tostring(card.StatDelta or "")
		deltaLbl.TextColor3 = accent
		deltaLbl.TextSize = 12
		deltaLbl.Parent = btn
		addCorner(deltaLbl, 5)
		addStroke(deltaLbl, accent, 1, 0.4)

		-- Description
		local descLbl = Instance.new("TextLabel")
		descLbl.Position = UDim2.new(0, 14, 0, 222)
		descLbl.Size = UDim2.new(1, -28, 0, 52)
		descLbl.BackgroundTransparency = 1
		descLbl.Font = Enum.Font.SourceSansSemibold
		descLbl.Text = tostring(card.Desc or "")
		descLbl.TextColor3 = Color3.fromRGB(192, 200, 212)
		descLbl.TextSize = 14
		descLbl.TextWrapped = true
		descLbl.TextYAlignment = Enum.TextYAlignment.Top
		descLbl.Parent = btn

		-- Select CTA bar
		local cta = Instance.new("TextLabel")
		cta.AnchorPoint = Vector2.new(0.5, 1)
		cta.Position = UDim2.new(0.5, 0, 1, -10)
		cta.Size = UDim2.new(1, -28, 0, 26)
		cta.BackgroundColor3 = accent
		cta.BackgroundTransparency = 0.82
		cta.BorderSizePixel = 0
		cta.Font = Enum.Font.GothamBold
		cta.Text = string.format("[%d] SELECT UPGRADE", idx)
		cta.TextColor3 = accent
		cta.TextSize = 11
		cta.Parent = btn
		addCorner(cta, 5)

		currentCardIds[idx] = tostring(card.Id)

		btn.MouseEnter:Connect(function()
			if pickingLocked then return end
			playUiSfx("rbxassetid://4604186785", 0.35, 1.55)
			cardStroke.Thickness = 3
			cardStroke.Transparency = 0
			cta.BackgroundTransparency = 0.15
			cta.TextColor3 = Color3.fromRGB(14, 16, 20)
			TweenService:Create(btn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = UDim2.fromOffset(252, 326),
				BackgroundColor3 = Color3.fromRGB(32, 36, 46),
			}):Play()
		end)

		btn.MouseLeave:Connect(function()
			if pickingLocked then return end
			cardStroke.Thickness = 2
			cardStroke.Transparency = 0.16
			cta.BackgroundTransparency = 0.82
			cta.TextColor3 = accent
			TweenService:Create(btn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = UDim2.fromOffset(244, 316),
				BackgroundColor3 = Color3.fromRGB(24, 27, 34),
			}):Play()
		end)

		btn.MouseButton1Click:Connect(function()
			submitUpgradePick(tostring(card.Id), cta)
		end)
	end

	-- Close any conflicting modal and pause combat input during the 3-card draft
	localPlayer:SetAttribute("ShopOpen", false)
	localPlayer:SetAttribute("LoadoutOpen", false)
	localPlayer:SetAttribute("BlackMarketOpen", false)
	localPlayer:SetAttribute("DefenseUIOpen", false)
	localPlayer:SetAttribute("ZombieCodexOpen", false)
	localPlayer:SetAttribute("RewardsHubOpen", false)
	localPlayer:SetAttribute("UpgradeDraftOpen", true)
	containerScale.Scale = 0.86
	screenGui.Enabled = true
	playUiSfx("rbxassetid://4604186785", 0.65, 0.92)
	TweenService:Create(containerScale, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1,
	}):Play()

	task.spawn(function()
		for sec = timeout, 0, -1 do
			if draftToken ~= myToken or not screenGui.Enabled then
				return
			end
			timerLabel.Text = string.format("Select 1 of 3 Upgrades — %ds remaining", sec)
			task.wait(1)
		end
	end)
end

-- Quick keyboard selection [1] / [2] / [3] while draft modal is active
UserInputService.InputBegan:Connect(function(input, gp)
	if gp or not screenGui.Enabled or pickingLocked then
		return
	end
	local idx: number? = nil
	if input.KeyCode == Enum.KeyCode.One then idx = 1
	elseif input.KeyCode == Enum.KeyCode.Two then idx = 2
	elseif input.KeyCode == Enum.KeyCode.Three then idx = 3
	end
	if idx and currentCardIds[idx] then
		submitUpgradePick(currentCardIds[idx], nil)
	end
end)

choiceOpenRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	if payload.Open == true then
		openDraft(payload)
	else
		closeDraft()
	end
end)

-- Round 5/6: Live Military Hardware UI Theme integration for Roguelike Draft window!
local function applyDraftUITheme(themeId: string)
	local theme = TacticalUIKit.GetTheme(themeId)
	draftChassis:ApplyTheme(theme)
	headerTag.TextColor3 = theme.Accent
	headerTitle.TextColor3 = theme.TextPrimary
	timerBarFill.BackgroundColor3 = theme.Accent
	timerBarBg.BackgroundColor3 = theme.SurfaceDark
end

localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then
		applyDraftUITheme(tid)
	end
end)
local initDraftTheme = localPlayer:GetAttribute("EquippedUITheme")
if typeof(initDraftTheme) == "string" and initDraftTheme ~= "" then
	applyDraftUITheme(initDraftTheme)
else
	applyDraftUITheme("EmeraldArcade")
end

