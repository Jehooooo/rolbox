--!strict
-- RewardsHubUI.client.luau
-- Vibrant Chunky Cartoon "REWARDS" Hub Modal (opened via Left Dock "Rewards" tile or [J]).
-- Features 2 live interactive tabs:
--   * PLAYTIME GIFTS (6 timed survival gift chests with live countdown timers & 1-click server Claim!)
--   * WAVE MILESTONES (all 12 progression unlocks across Waves 3–40 with status & 1-click Claim!)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))
local IconArtFactory = require(sharedFolder:WaitForChild("IconArtFactory"))
local TacticalUIKit = require(sharedFolder:WaitForChild("TacticalUIKit"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local rewardsCodexRemote = remotes:WaitForChild("RewardsCodexUpdate") :: RemoteEvent
local rewardsActionRemote = remotes:WaitForChild("RewardsAction") :: RemoteFunction
local claimMilestoneRemote = remotes:WaitForChild("ClaimMilestoneReward") :: RemoteFunction
local gameStateRemote = remotes:WaitForChild("GameStateUpdate") :: RemoteEvent

local MODAL_ATTRIBUTES = {
	"ShopOpen",
	"DefenseUIOpen",
	"BlackMarketOpen",
	"UpgradeDraftOpen",
	"LoadoutOpen",
	"NoteOpen",
	"ZombieCodexOpen",
	"RewardsHubOpen",
}

local BLACK_INK = Color3.fromRGB(12, 14, 18)

local gui = Instance.new("ScreenGui")
gui.Name = "RewardsHubGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 32
gui.Parent = playerGui

local backdrop = Instance.new("Frame")
backdrop.Name = "Backdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(6, 10, 14)
backdrop.BackgroundTransparency = 0.45
backdrop.BorderSizePixel = 0
backdrop.Visible = false
backdrop.Parent = gui

local panel = Instance.new("Frame")
panel.Name = "RewardsPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(740, 500)
panel.BackgroundColor3 = Color3.fromRGB(42, 212, 102)
panel.BorderSizePixel = 0
panel.ZIndex = 10
panel.Parent = backdrop
local panelChassis = TacticalUIKit.ApplyChassis(panel, { Rivets = false, Diode = false, AccentTrim = false, CornerRadius = 16 })

local panelScale = Instance.new("UIScale")
panelScale.Scale = 1
panelScale.Parent = panel

local titleLbl = Instance.new("TextLabel")
titleLbl.Name = "TitleLabel"
titleLbl.Position = UDim2.new(0, 20, 0, 10)
titleLbl.Size = UDim2.new(1, -180, 0, 36)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "REWARDS & GIFTS"
titleLbl.TextColor3 = Color3.fromRGB(255, 224, 72)
titleLbl.TextSize = 28
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.ZIndex = 14
titleLbl.Parent = panel
TacticalUIKit.StyleText(titleLbl, 3.0, Color3.fromRGB(255, 224, 72))

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseBtn"
closeBtn.AnchorPoint = Vector2.new(1, 0)
closeBtn.Position = UDim2.new(1, -14, 0, 10)
closeBtn.Size = UDim2.fromOffset(42, 36)
closeBtn.Text = "X"
closeBtn.TextSize = 22
closeBtn.TextColor3 = Color3.new(1, 1, 1)
closeBtn.ZIndex = 16
closeBtn.Parent = panel
TacticalUIKit.ApplyGlossyPill(closeBtn, Color3.fromRGB(242, 46, 62), 2.8, 10)
TacticalUIKit.StyleText(closeBtn, 2.4, Color3.new(1, 1, 1))

TacticalUIKit.CreateCartoonDivider(panel, 52, 14)

-- Tab Bar
local tabBar = Instance.new("Frame")
tabBar.Position = UDim2.new(0, 14, 0, 64)
tabBar.Size = UDim2.new(1, -28, 0, 36)
tabBar.BackgroundTransparency = 1
tabBar.ZIndex = 14
tabBar.Parent = panel

local tabGiftsBtn = Instance.new("TextButton")
tabGiftsBtn.Name = "TabGifts"
tabGiftsBtn.Position = UDim2.fromOffset(0, 0)
tabGiftsBtn.Size = UDim2.fromOffset(186, 34)
tabGiftsBtn.Text = "Playtime Gifts (6)"
tabGiftsBtn.TextSize = 15
tabGiftsBtn.TextColor3 = Color3.new(1, 1, 1)
tabGiftsBtn.ZIndex = 15
tabGiftsBtn.Parent = tabBar
TacticalUIKit.ApplyGlossyPill(tabGiftsBtn, Color3.fromRGB(246, 178, 28), 2.6, 10)
TacticalUIKit.StyleText(tabGiftsBtn, 2.0, Color3.new(1, 1, 1))

local tabMilestonesBtn = Instance.new("TextButton")
tabMilestonesBtn.Name = "TabMilestones"
tabMilestonesBtn.Position = UDim2.fromOffset(196, 0)
tabMilestonesBtn.Size = UDim2.fromOffset(204, 34)
tabMilestonesBtn.Text = "Wave Milestones (12)"
tabMilestonesBtn.TextSize = 15
tabMilestonesBtn.TextColor3 = Color3.new(1, 1, 1)
tabMilestonesBtn.ZIndex = 15
tabMilestonesBtn.Parent = tabBar
TacticalUIKit.ApplyGlossyPill(tabMilestonesBtn, Color3.fromRGB(168, 62, 232), 2.6, 10)
TacticalUIKit.StyleText(tabMilestonesBtn, 2.0, Color3.new(1, 1, 1))

local feedbackLbl = Instance.new("TextLabel")
feedbackLbl.Name = "FeedbackLabel"
feedbackLbl.AnchorPoint = Vector2.new(1, 0.5)
feedbackLbl.Position = UDim2.new(1, 0, 0.5, 0)
feedbackLbl.Size = UDim2.fromOffset(296, 28)
feedbackLbl.BackgroundTransparency = 1
feedbackLbl.Text = "Stay alive to unlock free Gift Chests!"
feedbackLbl.TextColor3 = Color3.fromRGB(255, 246, 172)
feedbackLbl.TextSize = 13
feedbackLbl.TextXAlignment = Enum.TextXAlignment.Right
feedbackLbl.ZIndex = 15
feedbackLbl.Parent = tabBar
TacticalUIKit.StyleText(feedbackLbl, 1.8, Color3.fromRGB(255, 246, 172))

-- Dark Recessed Inner Tray
local tray = Instance.new("Frame")
tray.Position = UDim2.new(0, 14, 0, 108)
tray.Size = UDim2.new(1, -28, 1, -122)
tray.BackgroundColor3 = Color3.fromRGB(14, 72, 36)
tray.BorderSizePixel = 0
tray.ZIndex = 12
tray.Parent = panel
local trCor = Instance.new("UICorner")
trCor.CornerRadius = UDim.new(0, 12)
trCor.Parent = tray
local trStr = Instance.new("UIStroke")
trStr.Color = BLACK_INK
trStr.Thickness = 2.8
trStr.Parent = tray

-- Gifts Page (2x3 Grid of Checkered Gift Chest Cards!)
local giftsPage = Instance.new("Frame")
giftsPage.Name = "GiftsPage"
giftsPage.Position = UDim2.fromOffset(10, 10)
giftsPage.Size = UDim2.new(1, -20, 1, -20)
giftsPage.BackgroundTransparency = 1
giftsPage.ZIndex = 13
giftsPage.Parent = tray

local giftsGrid = Instance.new("UIGridLayout")
giftsGrid.CellSize = UDim2.fromOffset(220, 166)
giftsGrid.CellPadding = UDim2.fromOffset(14, 14)
giftsGrid.SortOrder = Enum.SortOrder.LayoutOrder
giftsGrid.HorizontalAlignment = Enum.HorizontalAlignment.Center
giftsGrid.Parent = giftsPage

-- Milestones Page (Scrolling list of all 12 Wave Milestones)
local milestonesPage = Instance.new("ScrollingFrame")
milestonesPage.Name = "MilestonesPage"
milestonesPage.Position = UDim2.fromOffset(8, 8)
milestonesPage.Size = UDim2.new(1, -16, 1, -16)
milestonesPage.BackgroundTransparency = 1
milestonesPage.BorderSizePixel = 0
milestonesPage.ScrollBarThickness = 8
milestonesPage.ScrollBarImageColor3 = Color3.fromRGB(255, 224, 72)
milestonesPage.AutomaticCanvasSize = Enum.AutomaticSize.Y
milestonesPage.CanvasSize = UDim2.fromOffset(0, 0)
milestonesPage.Visible = false
milestonesPage.ZIndex = 13
milestonesPage.Parent = tray

local msList = Instance.new("UIListLayout")
msList.Padding = UDim.new(0, 10)
msList.SortOrder = Enum.SortOrder.LayoutOrder
msList.Parent = milestonesPage

local elapsedBase = 0
local syncedAt = os.clock()
local claimedGifts: { [string]: boolean } = {}
local claimedMilestones: { [number]: boolean } = {}
local highestWaveCleared = 0
local activeTab = "Gifts"
local busy = false

type GiftCardRef = {
	GiftId: string,
	Seconds: number,
	Btn: TextButton,
	TimerLabel: TextLabel,
}
local giftCardRefs: { GiftCardRef } = {}

local function formatTimer(sec: number): string
	local s = math.max(0, math.ceil(sec))
	local m = math.floor(s / 60)
	local r = s % 60
	return string.format("%02d:%02d", m, r)
end

local function buildGiftCards()
	for _, ch in ipairs(giftsPage:GetChildren()) do
		if ch:IsA("Frame") then ch:Destroy() end
	end
	table.clear(giftCardRefs)

	for idx, gift in ipairs(GameConfig.PlaytimeRewards or {}) do
		local card = Instance.new("Frame")
		card.Name = "GiftCard_" .. gift.Id
		card.BackgroundColor3 = gift.Color
		card.BorderSizePixel = 0
		card.LayoutOrder = idx
		card.ZIndex = 14
		card.Parent = giftsPage
		local cc = Instance.new("UICorner")
		cc.CornerRadius = UDim.new(0, 12)
		cc.Parent = card
		local cs = Instance.new("UIStroke")
		cs.Color = BLACK_INK
		cs.Thickness = 2.8
		cs.Parent = card

		local colB = gift.Color:Lerp(Color3.new(1, 1, 1), 0.16)
		TacticalUIKit.ApplyCheckerBg(card, gift.Color, colB, 4, 3, 15)

		-- 3D Gift Box Viewport centered on top half!
		local iconBox = Instance.new("Frame")
		iconBox.AnchorPoint = Vector2.new(0.5, 0)
		iconBox.Position = UDim2.new(0.5, 0, 0, 6)
		iconBox.Size = UDim2.fromOffset(74, 68)
		iconBox.BackgroundTransparency = 1
		iconBox.ZIndex = 18
		iconBox.Parent = card
		IconArtFactory.CreateDockIcon("Rewards", iconBox, 18)

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.new(0, 6, 0, 74)
		nameLbl.Size = UDim2.new(1, -12, 0, 20)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Text = gift.Title
		nameLbl.TextColor3 = Color3.new(1, 1, 1)
		nameLbl.TextSize = 15
		nameLbl.ZIndex = 19
		nameLbl.Parent = card
		TacticalUIKit.StyleText(nameLbl, 2.2, Color3.new(1, 1, 1))

		local rewardLbl = Instance.new("TextLabel")
		rewardLbl.Position = UDim2.new(0, 6, 0, 95)
		rewardLbl.Size = UDim2.new(1, -12, 0, 18)
		rewardLbl.BackgroundTransparency = 1
		rewardLbl.Text = string.format("+$%d  •  +%d BC  •  +%d Armor", gift.Coins, gift.BlackCoins, gift.ArmorBonus or 0)
		rewardLbl.TextColor3 = Color3.fromRGB(255, 242, 132)
		rewardLbl.TextSize = 12
		rewardLbl.ZIndex = 19
		rewardLbl.Parent = card
		TacticalUIKit.StyleText(rewardLbl, 1.8, Color3.fromRGB(255, 242, 132))

		local btn = Instance.new("TextButton")
		btn.Name = "ClaimGiftBtn"
		btn.AnchorPoint = Vector2.new(0.5, 1)
		btn.Position = UDim2.new(0.5, 0, 1, -10)
		btn.Size = UDim2.new(1, -24, 0, 32)
		btn.Text = formatTimer(gift.Seconds)
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.TextSize = 16
		btn.ZIndex = 20
		btn.Parent = card
		TacticalUIKit.ApplyGlossyPill(btn, Color3.fromRGB(62, 74, 88), 2.4, 9)
		TacticalUIKit.StyleText(btn, 2.0, Color3.new(1, 1, 1))

		btn.MouseButton1Click:Connect(function()
			if busy then return end
			busy = true
			local ok, _success, msg = pcall(function()
				return rewardsActionRemote:InvokeServer("ClaimPlaytimeGift", gift.Id)
			end)
			busy = false
			if ok then
				feedbackLbl.Text = tostring(msg or "Updated!")
			end
		end)

		table.insert(giftCardRefs, {
			GiftId = gift.Id,
			Seconds = gift.Seconds,
			Btn = btn,
			TimerLabel = rewardLbl,
		})
	end
end

local function updateGiftTimers()
	local nowElapsed = elapsedBase + (os.clock() - syncedAt)
	for _, ref in ipairs(giftCardRefs) do
		if claimedGifts[ref.GiftId] then
			ref.Btn.Text = "CLAIMED  ✓"
			ref.Btn.BackgroundColor3 = Color3.fromRGB(48, 128, 76)
		elseif nowElapsed >= ref.Seconds then
			ref.Btn.Text = "CLAIM GIFT!"
			ref.Btn.BackgroundColor3 = Color3.fromRGB(42, 224, 96)
		else
			ref.Btn.Text = "UNLOCKS " .. formatTimer(ref.Seconds - nowElapsed)
			ref.Btn.BackgroundColor3 = Color3.fromRGB(64, 74, 88)
		end
	end
end

local function rebuildMilestones()
	for _, ch in ipairs(milestonesPage:GetChildren()) do
		if ch:IsA("Frame") then ch:Destroy() end
	end

	local waves: { number } = {}
	for w in pairs(GameConfig.Milestones or {}) do
		if typeof(w) == "number" then
			table.insert(waves, w)
		end
	end
	table.sort(waves)

	for idx, waveNum in ipairs(waves) do
		local ms = GameConfig.Milestones[waveNum]
		local unlocked = highestWaveCleared >= waveNum
		local claimed = claimedMilestones[waveNum] == true

		local row = Instance.new("Frame")
		row.Name = "MilestoneRow_W" .. tostring(waveNum)
		row.Size = UDim2.new(1, -8, 0, 68)
		row.BackgroundColor3 = unlocked and Color3.fromRGB(28, 124, 62) or Color3.fromRGB(24, 42, 36)
		row.BorderSizePixel = 0
		row.LayoutOrder = idx
		row.ZIndex = 14
		row.Parent = milestonesPage
		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0, 10)
		rc.Parent = row
		TacticalUIKit.ApplyCardPlate(row, Color3.fromRGB(255, 214, 52))

		-- Left Wave Pill
		local wavePill = Instance.new("TextLabel")
		wavePill.Position = UDim2.fromOffset(10, 12)
		wavePill.Size = UDim2.fromOffset(82, 44)
		wavePill.BackgroundColor3 = unlocked and Color3.fromRGB(242, 44, 72) or Color3.fromRGB(64, 74, 88)
		wavePill.BorderSizePixel = 0
		wavePill.Text = "WAVE " .. tostring(waveNum)
		wavePill.TextColor3 = Color3.new(1, 1, 1)
		wavePill.TextSize = 15
		wavePill.ZIndex = 16
		wavePill.Parent = row
		local wc = Instance.new("UICorner")
		wc.CornerRadius = UDim.new(0, 8)
		wc.Parent = wavePill
		local ws = Instance.new("UIStroke")
		ws.Color = BLACK_INK
		ws.Thickness = 2.4
		ws.Parent = wavePill
		TacticalUIKit.StyleText(wavePill, 2.0, Color3.new(1, 1, 1))

		local titleL = Instance.new("TextLabel")
		titleL.Position = UDim2.fromOffset(104, 8)
		titleL.Size = UDim2.new(1, -264, 0, 24)
		titleL.BackgroundTransparency = 1
		titleL.Text = string.format("%s  [%s]", tostring(ms.Title or ("Wave " .. waveNum)), tostring(ms.Rarity or "Rare"))
		titleL.TextColor3 = Color3.fromRGB(255, 232, 92)
		titleL.TextSize = 16
		titleL.TextXAlignment = Enum.TextXAlignment.Left
		titleL.ZIndex = 16
		titleL.Parent = row
		TacticalUIKit.StyleText(titleL, 2.0, Color3.fromRGB(255, 232, 92))

		local descL = Instance.new("TextLabel")
		descL.Position = UDim2.fromOffset(104, 34)
		descL.Size = UDim2.new(1, -264, 0, 26)
		descL.BackgroundTransparency = 1
		descL.Font = Enum.Font.GothamMedium
		descL.Text = tostring(ms.Description or "Clear this wave to unlock major survival rewards!")
		descL.TextColor3 = Color3.fromRGB(232, 244, 238)
		descL.TextSize = 11
		descL.TextWrapped = true
		descL.TextXAlignment = Enum.TextXAlignment.Left
		descL.ZIndex = 16
		descL.Parent = row

		local claimBtn = Instance.new("TextButton")
		claimBtn.Name = "ClaimMilestoneBtn"
		claimBtn.AnchorPoint = Vector2.new(1, 0.5)
		claimBtn.Position = UDim2.new(1, -12, 0.5, 0)
		claimBtn.Size = UDim2.fromOffset(138, 38)
		claimBtn.TextSize = 15
		claimBtn.TextColor3 = Color3.new(1, 1, 1)
		claimBtn.ZIndex = 18
		claimBtn.Parent = row

		if claimed then
			claimBtn.Text = "CLAIMED  ✓"
			TacticalUIKit.ApplyGlossyPill(claimBtn, Color3.fromRGB(48, 128, 76), 2.4, 9)
		elseif unlocked then
			claimBtn.Text = "CLAIM!"
			TacticalUIKit.ApplyGlossyPill(claimBtn, Color3.fromRGB(42, 224, 96), 2.6, 9)
			claimBtn.MouseButton1Click:Connect(function()
				if busy then return end
				busy = true
				local ok, success, msg = pcall(function()
					return claimMilestoneRemote:InvokeServer(waveNum)
				end)
				busy = false
				if ok then
					if success then
						claimedMilestones[waveNum] = true
					end
					feedbackLbl.Text = tostring(msg or (success and "Milestone claimed!" or "Already claimed"))
					rebuildMilestones()
				end
			end)
		else
			claimBtn.Text = "CLEAR W" .. tostring(waveNum)
			TacticalUIKit.ApplyGlossyPill(claimBtn, Color3.fromRGB(72, 82, 94), 2.4, 9)
		end
		TacticalUIKit.StyleText(claimBtn, 2.0, Color3.new(1, 1, 1))
	end
end

local function switchTab(tabName: string)
	activeTab = tabName
	giftsPage.Visible = (tabName == "Gifts")
	milestonesPage.Visible = (tabName == "Milestones")
	if tabName == "Milestones" then
		rebuildMilestones()
	else
		updateGiftTimers()
	end
end

tabGiftsBtn.MouseButton1Click:Connect(function()
	switchTab("Gifts")
end)
tabMilestonesBtn.MouseButton1Click:Connect(function()
	switchTab("Milestones")
end)

local function applyTheme(themeId: string)
	local theme = TacticalUIKit.GetTheme(themeId)
	panelChassis:ApplyTheme(theme)
	tray.BackgroundColor3 = theme.SurfaceDark
end

local function setOpen(open: boolean)
	if open then
		for _, attr in ipairs(MODAL_ATTRIBUTES) do
			if attr ~= "RewardsHubOpen" and localPlayer:GetAttribute(attr) == true then
				localPlayer:SetAttribute(attr, false)
			end
		end
		backdrop.Visible = true
		panelScale.Scale = 0.88
		TweenService:Create(panelScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		switchTab(activeTab)
		task.spawn(function()
			local ok, _success, snap = pcall(function()
				return rewardsActionRemote:InvokeServer("GetState")
			end)
			if ok and typeof(snap) == "table" then
				elapsedBase = tonumber(snap.ElapsedSeconds) or elapsedBase
				syncedAt = os.clock()
				if typeof(snap.ClaimedGifts) == "table" then claimedGifts = snap.ClaimedGifts end
				updateGiftTimers()
			end
		end)
	else
		backdrop.Visible = false
	end
end

closeBtn.MouseButton1Click:Connect(function()
	localPlayer:SetAttribute("RewardsHubOpen", false)
end)

localPlayer:GetAttributeChangedSignal("RewardsHubOpen"):Connect(function()
	setOpen(localPlayer:GetAttribute("RewardsHubOpen") == true)
end)

UserInputService.InputBegan:Connect(function(input, gp)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.J then
		localPlayer:SetAttribute("RewardsHubOpen", not (localPlayer:GetAttribute("RewardsHubOpen") == true))
	elseif input.KeyCode == Enum.KeyCode.Escape and backdrop.Visible then
		localPlayer:SetAttribute("RewardsHubOpen", false)
	end
end)

rewardsCodexRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then return end
	if typeof(payload.ElapsedSeconds) == "number" then
		elapsedBase = payload.ElapsedSeconds
		syncedAt = os.clock()
	end
	if typeof(payload.ClaimedGifts) == "table" then
		claimedGifts = payload.ClaimedGifts
	end
	if backdrop.Visible then
		updateGiftTimers()
	end
end)

gameStateRemote.OnClientEvent:Connect(function(state)
	if typeof(state) ~= "table" then return end
	local w = tonumber(state.Wave) or 0
	if state.Phase == "Intermission" or state.Phase == "Exploration" then
		highestWaveCleared = math.max(highestWaveCleared, w)
	elseif w > 1 then
		highestWaveCleared = math.max(highestWaveCleared, w - 1)
	end
	if backdrop.Visible and activeTab == "Milestones" then
		rebuildMilestones()
	end
end)

buildGiftCards()

task.spawn(function()
	while true do
		task.wait(1)
		if backdrop.Visible and activeTab == "Gifts" then
			updateGiftTimers()
		end
	end
end)

localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then
		applyTheme(tid)
	end
end)
local initTheme = localPlayer:GetAttribute("EquippedUITheme")
applyTheme((typeof(initTheme) == "string" and initTheme ~= "") and initTheme or "EmeraldArcade")
