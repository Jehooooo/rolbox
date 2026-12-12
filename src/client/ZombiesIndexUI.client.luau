--!strict
-- ZombiesIndexUI.client.luau
-- Vibrant Chunky Cartoon "ZOMBIES" Bestiary / Codex Modal (opened via Left Dock "Zombies" tile or [Z]).
-- Displays all 20 Zombie & Boss Archetypes with live 3D ViewportFrame portrait heads,
-- wave debut badges, HP/Speed/Armor/Reward stats, kill counters, and 1-click Discovery Rewards!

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

local TIER_COLORS: { [string]: { Color3 } } = {
	Common = { Color3.fromRGB(48, 174, 86), Color3.fromRGB(66, 202, 106) },
	Uncommon = { Color3.fromRGB(52, 152, 224), Color3.fromRGB(74, 176, 246) },
	Rare = { Color3.fromRGB(142, 76, 222), Color3.fromRGB(168, 98, 244) },
	Epic = { Color3.fromRGB(218, 48, 108), Color3.fromRGB(242, 74, 134) },
	Legendary = { Color3.fromRGB(228, 154, 24), Color3.fromRGB(252, 184, 52) },
	Boss = { Color3.fromRGB(214, 34, 46), Color3.fromRGB(244, 62, 74) },
}

local gui = Instance.new("ScreenGui")
gui.Name = "ZombiesIndexGui"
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
panel.Name = "CodexPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(760, 520)
panel.BackgroundColor3 = Color3.fromRGB(42, 212, 102)
panel.BorderSizePixel = 0
panel.ZIndex = 10
panel.Parent = backdrop
local panelChassis = TacticalUIKit.ApplyChassis(panel, { Rivets = false, Diode = false, AccentTrim = false, CornerRadius = 16 })

local panelScale = Instance.new("UIScale")
panelScale.Scale = 1
panelScale.Parent = panel

-- Bold Cartoon Title Row (Image 4 Style!)
local titleLbl = Instance.new("TextLabel")
titleLbl.Name = "TitleLabel"
titleLbl.Position = UDim2.new(0, 20, 0, 10)
titleLbl.Size = UDim2.new(1, -180, 0, 36)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "ZOMBIE CODEX  (0 / 20)"
titleLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLbl.TextSize = 28
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.ZIndex = 14
titleLbl.Parent = panel
TacticalUIKit.StyleText(titleLbl, 3.0, Color3.fromRGB(255, 255, 255))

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

-- Filter Tabs + Progress Summary Row
local filterBar = Instance.new("Frame")
filterBar.Position = UDim2.new(0, 14, 0, 64)
filterBar.Size = UDim2.new(1, -28, 0, 34)
filterBar.BackgroundTransparency = 1
filterBar.ZIndex = 14
filterBar.Parent = panel

local filterMode = "All"
local filterBtns: { [string]: TextButton } = {}
local filterSpecs = {
	{ Id = "All", Label = "All (20)", Color = Color3.fromRGB(48, 178, 244), Width = 104 },
	{ Id = "Regular", Label = "Infected (12)", Color = Color3.fromRGB(42, 204, 96), Width = 132 },
	{ Id = "Boss", Label = "Bosses (8)", Color = Color3.fromRGB(238, 48, 68), Width = 122 },
}

local xCur = 0
local rebuildCards: () -> ()
for _, spec in ipairs(filterSpecs) do
	local b = Instance.new("TextButton")
	b.Name = "Filter_" .. spec.Id
	b.Position = UDim2.fromOffset(xCur, 0)
	b.Size = UDim2.fromOffset(spec.Width, 32)
	b.Text = spec.Label
	b.TextSize = 15
	b.TextColor3 = Color3.new(1, 1, 1)
	b.ZIndex = 15
	b.Parent = filterBar
	TacticalUIKit.ApplyGlossyPill(b, spec.Color, 2.5, 9)
	TacticalUIKit.StyleText(b, 2.0, Color3.new(1, 1, 1))
	filterBtns[spec.Id] = b
	xCur += spec.Width + 10

	b.MouseButton1Click:Connect(function()
		filterMode = spec.Id
		if rebuildCards then rebuildCards() end
	end)
end

local statusLbl = Instance.new("TextLabel")
statusLbl.Name = "StatusLabel"
statusLbl.AnchorPoint = Vector2.new(1, 0.5)
statusLbl.Position = UDim2.new(1, 0, 0.5, 0)
statusLbl.Size = UDim2.fromOffset(310, 28)
statusLbl.BackgroundTransparency = 1
statusLbl.Text = "Eliminate zombies to claim Codex Bonuses!"
statusLbl.TextColor3 = Color3.fromRGB(255, 242, 148)
statusLbl.TextSize = 14
statusLbl.TextXAlignment = Enum.TextXAlignment.Right
statusLbl.ZIndex = 15
statusLbl.Parent = filterBar
TacticalUIKit.StyleText(statusLbl, 2.0, Color3.fromRGB(255, 242, 148))

-- Dark Recessed Inner Tray (Matches Image 4 dark-emerald recessed body!)
local scrollTray = Instance.new("Frame")
scrollTray.Position = UDim2.new(0, 14, 0, 106)
scrollTray.Size = UDim2.new(1, -28, 1, -120)
scrollTray.BackgroundColor3 = Color3.fromRGB(14, 72, 36)
scrollTray.BorderSizePixel = 0
scrollTray.ZIndex = 12
scrollTray.Parent = panel
local stCor = Instance.new("UICorner")
stCor.CornerRadius = UDim.new(0, 12)
stCor.Parent = scrollTray
local stStr = Instance.new("UIStroke")
stStr.Color = BLACK_INK
stStr.Thickness = 2.8
stStr.Parent = scrollTray

local scroll = Instance.new("ScrollingFrame")
scroll.Name = "ZombieList"
scroll.Position = UDim2.fromOffset(8, 8)
scroll.Size = UDim2.new(1, -16, 1, -16)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 8
scroll.ScrollBarImageColor3 = Color3.fromRGB(255, 224, 72)
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.CanvasSize = UDim2.fromOffset(0, 0)
scroll.ZIndex = 13
scroll.Parent = scrollTray

local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(342, 122)
grid.CellPadding = UDim2.fromOffset(10, 10)
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.Parent = scroll

local pad = Instance.new("UIPadding")
pad.PaddingBottom = UDim.new(0, 10)
pad.Parent = scroll

local codexKills: { [string]: number } = {}
local claimedCodex: { [string]: boolean } = {}
local busyClaim = false

rebuildCards = function()
	for _, ch in ipairs(scroll:GetChildren()) do
		if ch:IsA("Frame") then
			ch:Destroy()
		end
	end

	local discovered = 0
	for _, entry in ipairs(GameConfig.ZombieCodexOrder or {}) do
		if (codexKills[entry.Id] or 0) > 0 then
			discovered += 1
		end
	end
	titleLbl.Text = string.format("ZOMBIE CODEX  (%d / %d)", discovered, #(GameConfig.ZombieCodexOrder or {}))

	for idx, entry in ipairs(GameConfig.ZombieCodexOrder or {}) do
		local zCfg = GameConfig.Zombies[entry.Id]
		if zCfg then
			local isBoss = zCfg.IsBoss == true
			local show = (filterMode == "All")
				or (filterMode == "Boss" and isBoss)
				or (filterMode == "Regular" and not isBoss)
			if show then
				local kills = codexKills[entry.Id] or 0
				local isDiscovered = kills > 0
				local isClaimed = claimedCodex[entry.Id] == true
				local colors = TIER_COLORS[entry.Tier] or TIER_COLORS.Common

				local card = Instance.new("Frame")
				card.Name = "CodexCard_" .. entry.Id
				card.BackgroundColor3 = isDiscovered and Color3.fromRGB(24, 114, 58) or Color3.fromRGB(26, 42, 36)
				card.BorderSizePixel = 0
				card.LayoutOrder = idx
				card.ZIndex = 14
				card.Parent = scroll
				local cc = Instance.new("UICorner")
				cc.CornerRadius = UDim.new(0, 12)
				cc.Parent = card
				TacticalUIKit.ApplyCardPlate(card, colors[2])

				-- Left 3D Checkered Portrait Box
				local portraitBox = Instance.new("Frame")
				portraitBox.Position = UDim2.fromOffset(10, 10)
				portraitBox.Size = UDim2.fromOffset(96, 102)
				portraitBox.BackgroundColor3 = colors[1]
				portraitBox.BorderSizePixel = 0
				portraitBox.ZIndex = 15
				portraitBox.Parent = card
				local pc = Instance.new("UICorner")
				pc.CornerRadius = UDim.new(0, 10)
				pc.Parent = portraitBox
				local ps = Instance.new("UIStroke")
				ps.Color = BLACK_INK
				ps.Thickness = 2.6
				ps.Parent = portraitBox
				TacticalUIKit.ApplyCheckerBg(portraitBox, colors[1], colors[2], 4, 4, 16)

				local vp = IconArtFactory.CreateZombieHead(entry.Id, portraitBox, 19)
				if not isDiscovered then
					vp.ImageColor3 = Color3.fromRGB(92, 104, 112)
				end

				-- Wave Debut Pill on top-left of portrait
				local waveBadge = Instance.new("TextLabel")
				waveBadge.Position = UDim2.fromOffset(4, 4)
				waveBadge.Size = UDim2.fromOffset(48, 18)
				waveBadge.BackgroundColor3 = BLACK_INK
				waveBadge.BackgroundTransparency = 0.25
				waveBadge.Text = "W" .. tostring(entry.DebutWave)
				waveBadge.TextColor3 = Color3.fromRGB(255, 224, 72)
				waveBadge.TextSize = 11
				waveBadge.ZIndex = 22
				waveBadge.Parent = portraitBox
				local wc = Instance.new("UICorner")
				wc.CornerRadius = UDim.new(0, 5)
				wc.Parent = waveBadge
				TacticalUIKit.StyleText(waveBadge, 1.6, Color3.fromRGB(255, 224, 72))

				-- Right Info Column
				local nameLbl = Instance.new("TextLabel")
				nameLbl.Position = UDim2.fromOffset(116, 8)
				nameLbl.Size = UDim2.new(1, -126, 0, 22)
				nameLbl.BackgroundTransparency = 1
				nameLbl.Text = zCfg.Name
				nameLbl.TextColor3 = isBoss and Color3.fromRGB(255, 212, 76) or Color3.new(1, 1, 1)
				nameLbl.TextSize = 17
				nameLbl.TextXAlignment = Enum.TextXAlignment.Left
				nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
				nameLbl.ZIndex = 16
				nameLbl.Parent = card
				TacticalUIKit.StyleText(nameLbl, 2.2, isBoss and Color3.fromRGB(255, 212, 76) or Color3.new(1, 1, 1))

				local statsLbl = Instance.new("TextLabel")
				statsLbl.Position = UDim2.fromOffset(116, 30)
				statsLbl.Size = UDim2.new(1, -126, 0, 18)
				statsLbl.BackgroundTransparency = 1
				local armorPct = math.floor((zCfg.DamageResistance or 0) * 100 + 0.5)
				statsLbl.Text = string.format("HP %d  •  SPD %.0f  •  ARM %d%%  •  Kills: %d", zCfg.MaxHealth or 100, zCfg.ChaseSpeed or 12, armorPct, kills)
				statsLbl.TextColor3 = Color3.fromRGB(186, 246, 206)
				statsLbl.TextSize = 11
				statsLbl.TextXAlignment = Enum.TextXAlignment.Left
				statsLbl.ZIndex = 16
				statsLbl.Parent = card
				TacticalUIKit.StyleText(statsLbl, 1.5, Color3.fromRGB(186, 246, 206))

				local blurbLbl = Instance.new("TextLabel")
				blurbLbl.Position = UDim2.fromOffset(116, 48)
				blurbLbl.Size = UDim2.new(1, -126, 0, 32)
				blurbLbl.BackgroundTransparency = 1
				blurbLbl.Font = Enum.Font.GothamMedium
				blurbLbl.Text = entry.Blurb
				blurbLbl.TextColor3 = Color3.fromRGB(224, 236, 230)
				blurbLbl.TextSize = 10
				blurbLbl.TextWrapped = true
				blurbLbl.TextXAlignment = Enum.TextXAlignment.Left
				blurbLbl.TextYAlignment = Enum.TextYAlignment.Top
				blurbLbl.ZIndex = 16
				blurbLbl.Parent = card

				-- Action / Discovery Claim Button
				local claimBtn = Instance.new("TextButton")
				claimBtn.Name = "ClaimBtn"
				claimBtn.Position = UDim2.new(0, 116, 1, -34)
				claimBtn.Size = UDim2.new(1, -126, 0, 26)
				claimBtn.TextSize = 13
				claimBtn.TextColor3 = Color3.new(1, 1, 1)
				claimBtn.ZIndex = 18
				claimBtn.Parent = card

				if isClaimed then
					claimBtn.Text = "DISCOVERED  ✓"
					TacticalUIKit.ApplyGlossyPill(claimBtn, Color3.fromRGB(48, 128, 76), 2.2, 8)
				elseif isDiscovered then
					claimBtn.Text = string.format("CLAIM  +$%d  +%d BC!", entry.DiscoveryCoins, entry.DiscoveryBC)
					TacticalUIKit.ApplyGlossyPill(claimBtn, Color3.fromRGB(42, 224, 96), 2.4, 8)
					claimBtn.MouseButton1Click:Connect(function()
						if busyClaim then return end
						busyClaim = true
						local ok, _success, msg = pcall(function()
							return rewardsActionRemote:InvokeServer("ClaimCodexReward", entry.Id)
						end)
						busyClaim = false
						if ok then
							statusLbl.Text = tostring(msg or "Updated!")
						end
					end)
				else
					claimBtn.Text = string.format("LOCKED  •  Reward: $%d + %d BC", entry.DiscoveryCoins, entry.DiscoveryBC)
					TacticalUIKit.ApplyGlossyPill(claimBtn, Color3.fromRGB(72, 82, 94), 2.2, 8)
				end
				TacticalUIKit.StyleText(claimBtn, 1.8, Color3.new(1, 1, 1))
			end
		end
	end
end

local function applyTheme(themeId: string)
	local theme = TacticalUIKit.GetTheme(themeId)
	panelChassis:ApplyTheme(theme)
	scrollTray.BackgroundColor3 = theme.SurfaceDark
end

local function setOpen(open: boolean)
	if open then
		for _, attr in ipairs(MODAL_ATTRIBUTES) do
			if attr ~= "ZombieCodexOpen" and localPlayer:GetAttribute(attr) == true then
				localPlayer:SetAttribute(attr, false)
			end
		end
		backdrop.Visible = true
		panelScale.Scale = 0.88
		TweenService:Create(panelScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		rebuildCards()
		task.spawn(function()
			local ok, _success, snap = pcall(function()
				return rewardsActionRemote:InvokeServer("GetState")
			end)
			if ok and typeof(snap) == "table" then
				if typeof(snap.CodexKills) == "table" then codexKills = snap.CodexKills end
				if typeof(snap.ClaimedCodex) == "table" then claimedCodex = snap.ClaimedCodex end
				rebuildCards()
			end
		end)
	else
		backdrop.Visible = false
	end
end

closeBtn.MouseButton1Click:Connect(function()
	localPlayer:SetAttribute("ZombieCodexOpen", false)
end)

localPlayer:GetAttributeChangedSignal("ZombieCodexOpen"):Connect(function()
	setOpen(localPlayer:GetAttribute("ZombieCodexOpen") == true)
end)

UserInputService.InputBegan:Connect(function(input, gp)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.Z then
		localPlayer:SetAttribute("ZombieCodexOpen", not (localPlayer:GetAttribute("ZombieCodexOpen") == true))
	elseif input.KeyCode == Enum.KeyCode.Escape and backdrop.Visible then
		localPlayer:SetAttribute("ZombieCodexOpen", false)
	end
end)

rewardsCodexRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then return end
	if typeof(payload.CodexKills) == "table" then
		codexKills = payload.CodexKills
	end
	if typeof(payload.ClaimedCodex) == "table" then
		claimedCodex = payload.ClaimedCodex
	end
	if backdrop.Visible then
		rebuildCards()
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
