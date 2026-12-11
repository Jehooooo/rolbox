--!strict
-- ShopUI.client.luau
-- Authentic Roblox-native Armory & Upgrades modal toggled with [B] or the HUD Shop button.
-- Uses clean flat Roblox surfaces, hairline UIStroke borders, UIGridLayout, native ViewportFrame
-- 3D icons, and responsive UIScale for PC, tablet, and mobile.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))
local WeaponIconFactory = require(sharedFolder:WaitForChild("WeaponIconFactory"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local buyItemRemote = remotes:WaitForChild("BuyItem") :: RemoteFunction
local playerStateRemote = remotes:WaitForChild("PlayerStateUpdate") :: RemoteEvent

-- Cohesive Roblox-native palette matching HUDController
local COLOR_BG = Color3.fromRGB(25, 27, 29)
local COLOR_HEADER = Color3.fromRGB(31, 34, 38)
local COLOR_CARD = Color3.fromRGB(35, 38, 42)
local COLOR_ICON_BG = Color3.fromRGB(26, 28, 32)
local COLOR_BORDER = Color3.fromRGB(64, 68, 74)
local COLOR_BORDER_SUBTLE = Color3.fromRGB(54, 58, 64)
local COLOR_TEXT_PRIMARY = Color3.fromRGB(242, 244, 247)
local COLOR_TEXT_SECONDARY = Color3.fromRGB(168, 174, 182)
local COLOR_TEXT_MUTED = Color3.fromRGB(116, 122, 130)
local COLOR_BUY = Color3.fromRGB(0, 168, 98)
local COLOR_EQUIP = Color3.fromRGB(0, 118, 224)
local COLOR_EQUIPPED = Color3.fromRGB(54, 60, 68)
local COLOR_DISABLED = Color3.fromRGB(48, 52, 58)
local COLOR_GOLD = Color3.fromRGB(242, 201, 76)
local COLOR_ERROR = Color3.fromRGB(224, 92, 92)
local COLOR_OK = Color3.fromRGB(88, 212, 132)

-- Synced player state
local coins = GameConfig.Match.StartingCoins
local ownedWeapons: { [string]: boolean } = { Pistol = true }
local activeWeapon = "Pistol"
local damageLevel = 0
local turretsPlaced = 0
local maxTurrets = GameConfig.Match.MaxTurrets
local isPurchasing = false

localPlayer:SetAttribute("ShopOpen", false)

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
local shopGui = Instance.new("ScreenGui")
shopGui.Name = "ArmoryShopGui"
shopGui.ResetOnSpawn = false
shopGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
shopGui.DisplayOrder = 20
shopGui.Parent = playerGui

local shopScale = Instance.new("UIScale")
shopScale.Scale = 1
shopScale.Parent = shopGui

local function updateScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	shopScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.68, 1.08)
end

updateScale()
task.spawn(function()
	local cam = Workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local newCam = Workspace.CurrentCamera
		if newCam then
			updateScale()
			newCam:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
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
backdrop.Parent = shopGui

-- Main Roblox-style dialog window
local modal = Instance.new("Frame")
modal.Name = "ShopModal"
modal.AnchorPoint = Vector2.new(0.5, 0.5)
modal.Position = UDim2.fromScale(0.5, 0.5)
modal.Size = UDim2.fromOffset(660, 464)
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
local shopTopAccent = Instance.new("Frame")
shopTopAccent.Name = "ShopTopAccent"
shopTopAccent.Position = UDim2.new(0, 12, 0, 0)
shopTopAccent.Size = UDim2.new(1, -24, 0, 2)
shopTopAccent.BackgroundColor3 = COLOR_GOLD
shopTopAccent.BorderSizePixel = 0
shopTopAccent.ZIndex = 6
shopTopAccent.Parent = modal

-- Top Header Bar
local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 48)
header.BackgroundColor3 = COLOR_HEADER
header.BorderSizePixel = 0
header.Parent = modal

local headerDivider = Instance.new("Frame")
headerDivider.AnchorPoint = Vector2.new(0, 1)
headerDivider.Position = UDim2.new(0, 0, 1, 0)
headerDivider.Size = UDim2.new(1, 0, 0, 1)
headerDivider.BackgroundColor3 = COLOR_BORDER_SUBTLE
headerDivider.BorderSizePixel = 0
headerDivider.Parent = header

local titleLabel = Instance.new("TextLabel")
titleLabel.Position = UDim2.new(0, 16, 0, 0)
titleLabel.Size = UDim2.new(0.5, 0, 1, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Font = Enum.Font.GothamBold
titleLabel.Text = "Armory & Upgrades"
titleLabel.TextColor3 = COLOR_TEXT_PRIMARY
titleLabel.TextSize = 16
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = header

local shopCoinsLabel = Instance.new("TextLabel")
shopCoinsLabel.AnchorPoint = Vector2.new(1, 0.5)
shopCoinsLabel.Position = UDim2.new(1, -54, 0.5, 0)
shopCoinsLabel.Size = UDim2.fromOffset(124, 26)
shopCoinsLabel.BackgroundColor3 = COLOR_ICON_BG
shopCoinsLabel.BorderSizePixel = 0
shopCoinsLabel.Font = Enum.Font.GothamBold
shopCoinsLabel.Text = "Coins: 60"
shopCoinsLabel.TextColor3 = COLOR_GOLD
shopCoinsLabel.TextSize = 13
shopCoinsLabel.Parent = header
addCorner(shopCoinsLabel, 5)
addStroke(shopCoinsLabel, COLOR_BORDER_SUBTLE, 1, 0.25)

local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, -12, 0.5, 0)
closeBtn.Size = UDim2.fromOffset(30, 30)
closeBtn.BackgroundColor3 = Color3.fromRGB(48, 52, 58)
closeBtn.BorderSizePixel = 0
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Text = "X"
closeBtn.TextColor3 = COLOR_TEXT_PRIMARY
closeBtn.TextSize = 13
closeBtn.AutoButtonColor = true
closeBtn.Parent = header
addCorner(closeBtn, 6)

closeBtn.MouseButton1Click:Connect(function()
	localPlayer:SetAttribute("ShopOpen", false)
end)

-- 2-Column Scrollable Grid of Native Item Cards
local gridScroll = Instance.new("ScrollingFrame")
gridScroll.Position = UDim2.new(0, 14, 0, 58)
gridScroll.Size = UDim2.new(1, -28, 1, -100)
gridScroll.BackgroundTransparency = 1
gridScroll.BorderSizePixel = 0
gridScroll.ScrollBarThickness = 5
gridScroll.ScrollBarImageColor3 = Color3.fromRGB(95, 102, 112)
gridScroll.CanvasSize = UDim2.fromOffset(0, 0)
gridScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
gridScroll.Parent = modal

local gridLayout = Instance.new("UIGridLayout")
gridLayout.CellSize = UDim2.fromOffset(304, 86)
gridLayout.CellPadding = UDim2.fromOffset(10, 10)
gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
gridLayout.FillDirectionMaxCells = 2
gridLayout.Parent = gridScroll

local gridPad = Instance.new("UIPadding")
gridPad.PaddingTop = UDim.new(0, 2)
gridPad.PaddingBottom = UDim.new(0, 6)
gridPad.PaddingLeft = UDim.new(0, 2)
gridPad.PaddingRight = UDim.new(0, 6)
gridPad.Parent = gridScroll

-- Clean Footer Status Bar
local footer = Instance.new("Frame")
footer.AnchorPoint = Vector2.new(0, 1)
footer.Position = UDim2.new(0, 0, 1, 0)
footer.Size = UDim2.new(1, 0, 0, 36)
footer.BackgroundColor3 = COLOR_HEADER
footer.BorderSizePixel = 0
footer.Parent = modal

local footerDivider = Instance.new("Frame")
footerDivider.Size = UDim2.new(1, 0, 0, 1)
footerDivider.BackgroundColor3 = COLOR_BORDER_SUBTLE
footerDivider.BorderSizePixel = 0
footerDivider.Parent = footer

local statusLabel = Instance.new("TextLabel")
statusLabel.Position = UDim2.new(0, 16, 0, 0)
statusLabel.Size = UDim2.new(1, -32, 1, 0)
statusLabel.BackgroundTransparency = 1
statusLabel.Font = Enum.Font.SourceSansSemibold
statusLabel.Text = "Press B or click X to close."
statusLabel.TextColor3 = COLOR_TEXT_SECONDARY
statusLabel.TextSize = 14
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Parent = footer

-- Card tracking
type ItemCard = {
	Item: any,
	ActionBtn: TextButton,
	SubTitle: TextLabel,
	IconBox: Frame,
}
local itemCards: { ItemCard } = {}

local function setStatus(message: string, isOk: boolean)
	statusLabel.Text = message
	statusLabel.TextColor3 = isOk and COLOR_OK or COLOR_ERROR
end

local function refreshCards()
	shopCoinsLabel.Text = "Coins: " .. tostring(coins)

	for _, card in ipairs(itemCards) do
		local item = card.Item
		local btn = card.ActionBtn

		if item.Category == "Weapon" then
			if activeWeapon == item.Id then
				btn.Text = "Equipped"
				btn.BackgroundColor3 = COLOR_EQUIPPED
				btn.TextColor3 = COLOR_TEXT_PRIMARY
			elseif ownedWeapons[item.Id] then
				btn.Text = "Equip"
				btn.BackgroundColor3 = COLOR_EQUIP
				btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			else
				local canAfford = coins >= item.Price
				btn.Text = "Buy • " .. tostring(item.Price)
				btn.BackgroundColor3 = canAfford and COLOR_BUY or COLOR_DISABLED
				btn.TextColor3 = canAfford and Color3.fromRGB(255, 255, 255) or COLOR_TEXT_MUTED
			end
		elseif item.Id == "DamageUpgrade" then
			local maxLv = item.MaxLevel or 5
			if damageLevel >= maxLv then
				btn.Text = "Max Level"
				btn.BackgroundColor3 = COLOR_EQUIPPED
				btn.TextColor3 = COLOR_TEXT_SECONDARY
				card.SubTitle.Text = string.format("Lv.%d (+%d%% DMG) — Maxed", damageLevel, damageLevel * 15)
			else
				local nextPrice = item.Price + damageLevel * (item.PriceStep or 90)
				local canAfford = coins >= nextPrice
				btn.Text = string.format("Lv.%d • %d", damageLevel + 1, nextPrice)
				btn.BackgroundColor3 = canAfford and COLOR_BUY or COLOR_DISABLED
				btn.TextColor3 = canAfford and Color3.fromRGB(255, 255, 255) or COLOR_TEXT_MUTED
				card.SubTitle.Text = string.format("+%d%% -> +%d%% weapon damage", damageLevel * 15, (damageLevel + 1) * 15)
			end
		elseif item.Id == "Turret" then
			if turretsPlaced >= maxTurrets then
				btn.Text = string.format("Full (%d/%d)", turretsPlaced, maxTurrets)
				btn.BackgroundColor3 = COLOR_DISABLED
				btn.TextColor3 = COLOR_TEXT_MUTED
			else
				local canAfford = coins >= item.Price
				btn.Text = "Deploy • " .. tostring(item.Price)
				btn.BackgroundColor3 = canAfford and COLOR_BUY or COLOR_DISABLED
				btn.TextColor3 = canAfford and Color3.fromRGB(255, 255, 255) or COLOR_TEXT_MUTED
			end
			card.SubTitle.Text = string.format("Auto-sentry on base corner (%d/%d)", turretsPlaced, maxTurrets)
		else
			local canAfford = coins >= item.Price
			btn.Text = "Buy • " .. tostring(item.Price)
			btn.BackgroundColor3 = canAfford and COLOR_BUY or COLOR_DISABLED
			btn.TextColor3 = canAfford and Color3.fromRGB(255, 255, 255) or COLOR_TEXT_MUTED
		end
	end
end

-- Build 2-column Roblox-native shop item tiles
for order, item in ipairs(GameConfig.ShopItems) do
	local tile = Instance.new("Frame")
	tile.Name = "Item_" .. item.Id
	tile.LayoutOrder = order
	tile.BackgroundColor3 = COLOR_CARD
	tile.BorderSizePixel = 0
	tile.Parent = gridScroll
	addCorner(tile, 6)
	addStroke(tile, COLOR_BORDER_SUBTLE, 1, 0.25)

	-- Native 3D ViewportFrame preview box
	local iconBox = Instance.new("Frame")
	iconBox.Position = UDim2.new(0, 10, 0.5, -31)
	iconBox.Size = UDim2.fromOffset(62, 62)
	iconBox.BackgroundColor3 = COLOR_ICON_BG
	iconBox.BorderSizePixel = 0
	iconBox.Parent = tile
	addCorner(iconBox, 5)
	addStroke(iconBox, COLOR_BORDER_SUBTLE, 1, 0.35)

	WeaponIconFactory.CreateIcon(
		item.Id,
		iconBox,
		UDim2.new(1, -6, 1, -6),
		UDim2.new(0, 3, 0, 3)
	)

	-- Item text + action button on right
	local nameLbl = Instance.new("TextLabel")
	nameLbl.Position = UDim2.new(0, 82, 0, 8)
	nameLbl.Size = UDim2.new(1, -92, 0, 16)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.GothamBold
	nameLbl.Text = item.Name
	nameLbl.TextColor3 = COLOR_TEXT_PRIMARY
	nameLbl.TextSize = 13
	nameLbl.TextXAlignment = Enum.TextXAlignment.Left
	nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
	nameLbl.Parent = tile

	local descLbl = Instance.new("TextLabel")
	descLbl.Position = UDim2.new(0, 82, 0, 26)
	descLbl.Size = UDim2.new(1, -92, 0, 24)
	descLbl.BackgroundTransparency = 1
	descLbl.Font = Enum.Font.SourceSans
	descLbl.Text = item.Description
	descLbl.TextColor3 = COLOR_TEXT_SECONDARY
	descLbl.TextSize = 12
	descLbl.TextWrapped = true
	descLbl.TextXAlignment = Enum.TextXAlignment.Left
	descLbl.TextYAlignment = Enum.TextYAlignment.Top
	descLbl.TextTruncate = Enum.TextTruncate.AtEnd
	descLbl.Parent = tile

	local buyBtn = Instance.new("TextButton")
	buyBtn.AnchorPoint = Vector2.new(0, 1)
	buyBtn.Position = UDim2.new(0, 82, 1, -8)
	buyBtn.Size = UDim2.new(1, -92, 0, 24)
	buyBtn.BackgroundColor3 = COLOR_BUY
	buyBtn.BorderSizePixel = 0
	buyBtn.Font = Enum.Font.GothamBold
	buyBtn.Text = "Buy"
	buyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	buyBtn.TextSize = 12
	buyBtn.AutoButtonColor = true
	buyBtn.Parent = tile
	addCorner(buyBtn, 5)

	buyBtn.MouseButton1Click:Connect(function()
		if isPurchasing then
			return
		end
		isPurchasing = true
		local ok, result = pcall(function()
			return buyItemRemote:InvokeServer(item.Id)
		end)
		isPurchasing = false
		if ok and typeof(result) == "table" then
			setStatus(result.Message or "Done.", result.Success == true)
		else
			setStatus("Shop request failed. Try again.", false)
		end
		refreshCards()
	end)

	table.insert(itemCards, {
		Item = item,
		ActionBtn = buyBtn,
		SubTitle = descLbl,
		IconBox = iconBox,
	})
end

-- Visibility sync via LocalPlayer attribute (mutually exclusive with Loadout / BlackMarket / Defense modals)
local function syncVisibility()
	local open = localPlayer:GetAttribute("ShopOpen") == true
	if open then
		localPlayer:SetAttribute("LoadoutOpen", false)
		localPlayer:SetAttribute("BlackMarketOpen", false)
		localPlayer:SetAttribute("DefenseUIOpen", false)
	end
	backdrop.Visible = open
	if open then
		refreshCards()
	end
end

localPlayer:GetAttributeChangedSignal("ShopOpen"):Connect(syncVisibility)

-- Keyboard toggle ('B' opens/closes shop, 'Esc' closes shop)
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.B then
		if localPlayer:GetAttribute("UpgradeDraftOpen") == true then
			return
		end
		local open = localPlayer:GetAttribute("ShopOpen") == true
		localPlayer:SetAttribute("ShopOpen", not open)
	elseif input.KeyCode == Enum.KeyCode.Escape and backdrop.Visible then
		localPlayer:SetAttribute("ShopOpen", false)
	end
end)

-- Live player state updates
playerStateRemote.OnClientEvent:Connect(function(state)
	coins = state.Coins or coins
	activeWeapon = state.ActiveWeapon or activeWeapon
	damageLevel = state.DamageBonusLevel or damageLevel
	turretsPlaced = state.TurretsPlaced or turretsPlaced
	maxTurrets = state.MaxTurrets or maxTurrets
	table.clear(ownedWeapons)
	if state.OwnedWeapons then
		for _, id in ipairs(state.OwnedWeapons) do
			ownedWeapons[id] = true
		end
	end
	refreshCards()
end)

-- Realistic Military UI Theme & 3D Weapon Skin live sync
local function applyShopTheme(themeId: string)
	for _, t in ipairs(GameConfig.UIThemes or {}) do
		if t.Id == themeId then
			modal.BackgroundColor3 = t.Surface
			header.BackgroundColor3 = t.SurfaceDark
			footer.BackgroundColor3 = t.SurfaceDark
			modalStroke.Color = t.Border
			titleLabel.TextColor3 = t.Accent
			shopTopAccent.BackgroundColor3 = t.Accent
			headerDivider.BackgroundColor3 = t.Border
			footerDivider.BackgroundColor3 = t.Border
			return
		end
	end
end

local function refreshShopWeaponIcons(skinId: string)
	for _, card in ipairs(itemCards) do
		if card.Item.Category == "Weapon" then
			for _, child in ipairs(card.IconBox:GetChildren()) do
				if child:IsA("ViewportFrame") then child:Destroy() end
			end
			WeaponIconFactory.CreateIcon(
				card.Item.Id,
				card.IconBox,
				UDim2.new(1, -6, 1, -6),
				UDim2.new(0, 3, 0, 3),
				skinId
			)
		end
	end
end

localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then applyShopTheme(tid) end
end)
localPlayer:GetAttributeChangedSignal("EquippedWeaponSkin"):Connect(function()
	local sid = localPlayer:GetAttribute("EquippedWeaponSkin")
	if typeof(sid) == "string" and sid ~= "" then refreshShopWeaponIcons(sid) end
end)
local initTheme = localPlayer:GetAttribute("EquippedUITheme")
if typeof(initTheme) == "string" and initTheme ~= "" then applyShopTheme(initTheme) end
local initSkin = localPlayer:GetAttribute("EquippedWeaponSkin")
if typeof(initSkin) == "string" and initSkin ~= "" then refreshShopWeaponIcons(initSkin) end

refreshCards()
