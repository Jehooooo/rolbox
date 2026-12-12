--!strict
-- MilestoneAndEventUI.client.luau
-- Animated Wave Milestone Reward Popup (with interactive [CLAIM REWARD] button)
-- & Top-Right Active World Event Tracker Card!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))
local WeaponAudio = require(sharedFolder:WaitForChild("WeaponAudio"))
local TacticalUIKit = require(sharedFolder:WaitForChild("TacticalUIKit"))
local milestoneRemote = remotes:WaitForChild("MilestoneUnlocked") :: RemoteEvent
local claimMilestoneRemote = remotes:WaitForChild("ClaimMilestoneReward") :: RemoteFunction
local worldEventRemote = remotes:WaitForChild("WorldEventUpdate") :: RemoteEvent
local contractRemote = remotes:WaitForChild("ContractUpdate") :: RemoteEvent

local function addCorner(inst: GuiObject, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = inst
end

local function addStroke(inst: GuiObject, col: Color3, thick: number, tr: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = col
	s.Thickness = thick
	s.Transparency = tr or 0
	s.Parent = inst
	return s
end

local function playChime(vol: number, spd: number)
	local s = Instance.new("Sound")
	s.SoundId = "rbxassetid://9116351806"
	s.Volume = vol
	s.PlaybackSpeed = spd
	s.Parent = SoundService
	s:Play()
	task.delay(2.5, function() if s.Parent then s:Destroy() end end)
end

local gui = Instance.new("ScreenGui")
gui.Name = "MilestoneAndEventUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 36
gui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = gui

local function updateResponsiveScale()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then return end
	uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.72, 1.08)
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

-- 1. Active World Event Banner (dynamically docks below Outer World badge once unlocked!)
local eventCard = Instance.new("Frame")
eventCard.Name = "WorldEventCard"
eventCard.Position = UDim2.new(0, 16, 0, (Workspace:GetAttribute("OuterWorldUnlocked") == true) and 118 or 56)
eventCard.Size = UDim2.fromOffset(296, 54)
eventCard.BackgroundColor3 = Color3.fromRGB(20, 18, 26)
eventCard.BackgroundTransparency = 0.08
eventCard.BorderSizePixel = 0
eventCard.Visible = false
eventCard.Parent = gui
addCorner(eventCard, 6)
local eventChassis = TacticalUIKit.ApplyChassis(eventCard, {
	Rivets = true, Diode = true, EtchLines = false, Stencil = "DISPATCH // EVENT", CornerRadius = 6,
})
local eventStroke = eventChassis.Stroke or addStroke(eventCard, Color3.fromRGB(168, 134, 68), 1.3, 0.18)
local eventTopAccent = eventChassis.TopAccent or Instance.new("Frame")
eventTopAccent.Name = "EventTopAccent"

Workspace:GetAttributeChangedSignal("OuterWorldUnlocked"):Connect(function()
	eventCard.Position = UDim2.new(0, 16, 0, (Workspace:GetAttribute("OuterWorldUnlocked") == true) and 118 or 56)
end)

local eventTitle = Instance.new("TextLabel")
eventTitle.Name = "EventTitle"
eventTitle.Position = UDim2.new(0, 12, 0, 6)
eventTitle.Size = UDim2.new(1, -24, 0, 18)
eventTitle.BackgroundTransparency = 1
eventTitle.Font = Enum.Font.GothamBlack
eventTitle.Text = "EVENT ACTIVE"
eventTitle.TextColor3 = Color3.fromRGB(255, 198, 56)
eventTitle.TextSize = 12
eventTitle.TextXAlignment = Enum.TextXAlignment.Left
eventTitle.Parent = eventCard

local eventSub = Instance.new("TextLabel")
eventSub.Name = "EventSubtitle"
eventSub.Position = UDim2.new(0, 12, 0, 24)
eventSub.Size = UDim2.new(1, -24, 0, 24)
eventSub.BackgroundTransparency = 1
eventSub.Font = Enum.Font.SourceSansSemibold
eventSub.Text = ""
eventSub.TextColor3 = Color3.fromRGB(218, 222, 232)
eventSub.TextSize = 13
eventSub.TextWrapped = true
eventSub.TextXAlignment = Enum.TextXAlignment.Left
eventSub.Parent = eventCard

worldEventRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" or payload.Active ~= true then
		eventCard.Visible = false
		return
	end
	local col = (typeof(payload.Accent) == "Color3") and payload.Accent or Color3.fromRGB(255, 198, 56)
	eventStroke.Color = col
	eventTitle.TextColor3 = col
	eventTitle.Text = tostring(payload.Title or "WORLD EVENT")
	eventSub.Text = tostring(payload.Subtitle or "")
	eventCard.Visible = true
	playChime(0.6, 0.88)
end)

-- 2. Animated Claimable Milestone Reward Card (Right-Center toast-modal so it never blocks aiming!)
local mileCard = Instance.new("Frame")
mileCard.Name = "MilestoneRewardCard"
mileCard.AnchorPoint = Vector2.new(1, 0.5)
mileCard.Position = UDim2.new(1, -18, 0.44, 0)
mileCard.Size = UDim2.fromOffset(320, 146)
mileCard.BackgroundColor3 = Color3.fromRGB(18, 20, 28)
mileCard.BackgroundTransparency = 0.05
mileCard.BorderSizePixel = 0
mileCard.Visible = false
mileCard.Parent = gui
addCorner(mileCard, 7)
local mileChassis = TacticalUIKit.ApplyChassis(mileCard, {
	Rivets = true, Diode = false, EtchLines = true, Stencil = "COMMENDATION", CornerRadius = 7,
})
local mileStroke = mileChassis.Stroke or addStroke(mileCard, Color3.fromRGB(168, 134, 68), 1.4, 0.14)
local mileTopAccent = mileChassis.TopAccent or Instance.new("Frame")
mileTopAccent.Name = "MilestoneTopAccent"

local mileScale = Instance.new("UIScale")
mileScale.Scale = 1
mileScale.Parent = mileCard

local mileRarity = Instance.new("TextLabel")
mileRarity.Position = UDim2.new(0, 14, 0, 10)
mileRarity.Size = UDim2.new(1, -28, 0, 16)
mileRarity.BackgroundTransparency = 1
mileRarity.Font = Enum.Font.GothamBlack
mileRarity.Text = "EPIC MILESTONE • WAVE 10"
mileRarity.TextColor3 = Color3.fromRGB(255, 198, 56)
mileRarity.TextSize = 11
mileRarity.TextXAlignment = Enum.TextXAlignment.Left
mileRarity.Parent = mileCard

local mileTitle = Instance.new("TextLabel")
mileTitle.Name = "MilestoneTitle"
mileTitle.Position = UDim2.new(0, 14, 0, 28)
mileTitle.Size = UDim2.new(1, -28, 0, 24)
mileTitle.BackgroundTransparency = 1
mileTitle.Font = Enum.Font.GothamBlack
mileTitle.Text = "MILESTONE UNLOCKED"
mileTitle.TextColor3 = Color3.fromRGB(248, 250, 255)
mileTitle.TextSize = 15
mileTitle.TextXAlignment = Enum.TextXAlignment.Left
mileTitle.TextTruncate = Enum.TextTruncate.AtEnd
mileTitle.Parent = mileCard

local mileDesc = Instance.new("TextLabel")
mileDesc.Position = UDim2.new(0, 14, 0, 54)
mileDesc.Size = UDim2.new(1, -28, 0, 40)
mileDesc.BackgroundTransparency = 1
mileDesc.Font = Enum.Font.SourceSansSemibold
mileDesc.Text = ""
mileDesc.TextColor3 = Color3.fromRGB(205, 214, 226)
mileDesc.TextSize = 14
mileDesc.TextWrapped = true
mileDesc.TextXAlignment = Enum.TextXAlignment.Left
mileDesc.Parent = mileCard

local claimBtn = Instance.new("TextButton")
claimBtn.Name = "ClaimMilestoneBtn"
claimBtn.AnchorPoint = Vector2.new(0.5, 1)
claimBtn.Position = UDim2.new(0.5, 0, 1, -12)
claimBtn.Size = UDim2.new(1, -28, 0, 32)
claimBtn.BackgroundColor3 = Color3.fromRGB(0, 178, 104)
claimBtn.BorderSizePixel = 0
claimBtn.Font = Enum.Font.GothamBlack
claimBtn.Text = "CLAIM REWARD"
claimBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
claimBtn.TextSize = 13
claimBtn.AutoButtonColor = true
claimBtn.Parent = mileCard
addCorner(claimBtn, 5)
TacticalUIKit.ApplyTacticalButton(claimBtn)

local activeMilestoneWave = 0
local mileQueue: { any } = {}

local function showNextMilestone()
	if #mileQueue == 0 then
		mileCard.Visible = false
		activeMilestoneWave = 0
		return
	end
	local m = table.remove(mileQueue, 1)
	activeMilestoneWave = tonumber(m.Wave) or 0
	local col = (typeof(m.Accent) == "Color3") and m.Accent or Color3.fromRGB(255, 198, 56)
	mileStroke.Color = col
	mileRarity.TextColor3 = col
	mileRarity.Text = string.format("%s MILESTONE • WAVE %d", string.upper(tostring(m.Rarity or "RARE")), activeMilestoneWave)
	mileTitle.Text = tostring(m.Title or "Milestone Reached")
	mileDesc.Text = tostring(m.RewardSummary or "")
	claimBtn.Text = "CLAIM REWARD"
	claimBtn.BackgroundColor3 = col
	claimBtn.TextColor3 = Color3.fromRGB(16, 18, 22)

	mileScale.Scale = 0.84
	mileCard.Visible = true
	playChime(0.75, 1.32)
	TweenService:Create(mileScale, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

claimBtn.MouseButton1Click:Connect(function()
	if activeMilestoneWave <= 0 then return end
	local w = activeMilestoneWave
	activeMilestoneWave = 0
	local ok, res = pcall(function()
		return claimMilestoneRemote:InvokeServer(w)
	end)
	if ok and typeof(res) == "table" and res.Success then
		claimBtn.Text = "CLAIMED!"
		playChime(0.8, 1.55)
		task.delay(0.45, showNextMilestone)
	else
		showNextMilestone()
	end
end)

milestoneRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then return end
	table.insert(mileQueue, payload)
	if not mileCard.Visible then
		showNextMilestone()
	end
end)

-- 3. Animated Tactical Contract Completed Toast Banner (Top-Center-Lower, queues cleanly!)
local contractToast = Instance.new("Frame")
contractToast.Name = "ContractCompletedBanner"
contractToast.AnchorPoint = Vector2.new(0.5, 0)
contractToast.Position = UDim2.new(0.5, 0, 0, 174)
contractToast.Size = UDim2.fromOffset(370, 68)
contractToast.BackgroundColor3 = Color3.fromRGB(16, 20, 26)
contractToast.BackgroundTransparency = 0.05
contractToast.BorderSizePixel = 0
contractToast.Visible = false
contractToast.ZIndex = 38
contractToast.Parent = gui
addCorner(contractToast, 6)
local contractChassis = TacticalUIKit.ApplyChassis(contractToast, {
	Rivets = false, Diode = false, EtchLines = false, Stencil = "CONTRACT // VERIFIED", CornerRadius = 6,
})
local ctStroke = contractChassis.Stroke or addStroke(contractToast, Color3.fromRGB(168, 134, 68), 1.4, 0.12)

local ctScale = Instance.new("UIScale")
ctScale.Scale = 1
ctScale.Parent = contractToast

local ctAccent = Instance.new("Frame")
ctAccent.Size = UDim2.new(0, 5, 1, 0)
ctAccent.BackgroundColor3 = Color3.fromRGB(255, 206, 62)
ctAccent.BorderSizePixel = 0
ctAccent.ZIndex = 39
ctAccent.Parent = contractToast
addCorner(ctAccent, 3)

local ctTag = Instance.new("TextLabel")
ctTag.Position = UDim2.new(0, 16, 0, 7)
ctTag.Size = UDim2.new(1, -24, 0, 14)
ctTag.BackgroundTransparency = 1
ctTag.Font = Enum.Font.GothamBlack
ctTag.Text = "TACTICAL CONTRACT COMPLETE • EPIC"
ctTag.TextColor3 = Color3.fromRGB(255, 206, 62)
ctTag.TextSize = 10
ctTag.TextXAlignment = Enum.TextXAlignment.Left
ctTag.ZIndex = 39
ctTag.Parent = contractToast

local ctTitle = Instance.new("TextLabel")
ctTitle.Position = UDim2.new(0, 16, 0, 23)
ctTitle.Size = UDim2.new(1, -24, 0, 20)
ctTitle.BackgroundTransparency = 1
ctTitle.Font = Enum.Font.GothamBlack
ctTitle.Text = "First Blood"
ctTitle.TextColor3 = Color3.fromRGB(246, 250, 255)
ctTitle.TextSize = 15
ctTitle.TextXAlignment = Enum.TextXAlignment.Left
ctTitle.ZIndex = 39
ctTitle.Parent = contractToast

local ctReward = Instance.new("TextLabel")
ctReward.Position = UDim2.new(0, 16, 0, 44)
ctReward.Size = UDim2.new(1, -24, 0, 16)
ctReward.BackgroundTransparency = 1
ctReward.Font = Enum.Font.GothamBold
ctReward.Text = "REWARD: +$100 Coins  •  +2 Black Coins  •  View in [I]"
ctReward.TextColor3 = Color3.fromRGB(110, 244, 174)
ctReward.TextSize = 11
ctReward.TextXAlignment = Enum.TextXAlignment.Left
ctReward.ZIndex = 39
ctReward.Parent = contractToast

local contractQueue: { any } = {}
local contractShowing = false

local function showNextContractToast()
	if #contractQueue == 0 then
		contractShowing = false
		contractToast.Visible = false
		return
	end
	contractShowing = true
	local c = table.remove(contractQueue, 1)
	local col = (typeof(c.Accent) == "Color3") and c.Accent or Color3.fromRGB(255, 206, 62)
	ctStroke.Color = col
	ctAccent.BackgroundColor3 = col
	ctTag.TextColor3 = col
	ctTag.Text = string.format("CONTRACT COMPLETE • %s", string.upper(tostring(c.Rarity or "RARE")))
	ctTitle.Text = tostring(c.Title or "Contract Completed")
	ctReward.Text = string.format("REWARD: +$%d Coins  •  +%d Black Coins  •  Press [I] for Contracts", tonumber(c.Coins) or 0, tonumber(c.BlackCoins) or 0)

	ctScale.Scale = 0.84
	contractToast.Visible = true
	WeaponAudio.PlayContractComplete()
	TweenService:Create(ctScale, TweenInfo.new(0.30, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

	task.delay(4.4, function()
		if contractShowing then
			showNextContractToast()
		end
	end)
end

contractRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" or typeof(payload.JustCompleted) ~= "table" then
		return
	end
	table.insert(contractQueue, payload.JustCompleted)
	if not contractShowing then
		showNextContractToast()
	end
end)

-- Round 5/6: Live Military Hardware UI Theme integration for Event, Milestone & Contract Cards!
local function applyNotificationUITheme(themeId: string)
	local theme = TacticalUIKit.GetTheme(themeId)
	eventChassis:ApplyTheme(theme)
	mileChassis:ApplyTheme(theme)
	contractChassis:ApplyTheme(theme)
	contractToast.BackgroundColor3 = theme.SurfaceDark
	mileTitle.TextColor3 = theme.TextPrimary
	ctTitle.TextColor3 = theme.TextPrimary
end

localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then
		applyNotificationUITheme(tid)
	end
end)
local initNotifTheme = localPlayer:GetAttribute("EquippedUITheme")
if typeof(initNotifTheme) == "string" and initNotifTheme ~= "" then
	applyNotificationUITheme(initNotifTheme)
else
	applyNotificationUITheme("EmeraldArcade")
end
