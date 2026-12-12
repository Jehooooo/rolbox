--!strict
-- BlackMarketUI.client.luau
-- Underground Red/Violet Neon Black Market Terminal UI + Tactical Equipment & Survival Quick-Bar:
--   * 3 Tabs: MYTHICAL WEAPONS (5), LEGENDARY GEAR (5), SURVIVAL ITEMS (6)
--   * 3D ViewportFrame previews, Black Coin balance, instant purchase / equip
--   * Live HUD Equipment & Survival Quick-Bar ([Q] Injector, [V] Tactical Scanner, [F] Guardian Shield + Survival buttons!)
--   * Client-side Tactical Threat Scanner Highlight pulse (10s wall-piercing outline on all Zombies & Bosses!)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(shared:WaitForChild("GameConfig"))
local WeaponIconFactory = require(shared:WaitForChild("WeaponIconFactory"))
local TacticalUIKit = require(shared:WaitForChild("TacticalUIKit"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local bmOpenRemote = remotes:WaitForChild("BlackMarketOpen") :: RemoteEvent
local gearSyncRemote = remotes:WaitForChild("PlayerGearUpdate") :: RemoteEvent
local bmActionRemote = remotes:WaitForChild("BlackMarketAction") :: RemoteFunction
local useGearRemote = remotes:WaitForChild("UseEquipmentItem") :: RemoteEvent
local scannerPulseRemote = remotes:WaitForChild("TacticalScannerPulse") :: RemoteEvent
local playerStateRemote = remotes:WaitForChild("PlayerStateUpdate") :: RemoteEvent

local currentBlackCoins = 0
local activeWeaponId = "Pistol"
local currentGearState: any = {
	Unlocked = false,
	OwnedMythicals = {},
	OwnedEquipment = {},
	SurvivalInventory = {},
	InjectorCharges = 0,
	ScannerCooldown = 0,
	ShieldCooldown = 0,
}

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

local function playSfx(id: string, vol: number, spd: number)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = vol
	s.PlaybackSpeed = spd
	s.Parent = SoundService
	s:Play()
	task.delay(2.0, function() if s.Parent then s:Destroy() end end)
end

local function listHas(list: { string }?, val: string): boolean
	if not list then return false end
	for _, x in ipairs(list) do
		if x == val then return true end
	end
	return false
end

-- =========================================================================
-- 1. PERSISTENT EQUIPMENT & SURVIVAL QUICK-BAR (Bottom-Center above Backpack)
-- =========================================================================
local gearGui = Instance.new("ScreenGui")
gearGui.Name = "BlackMarketAndGearUI"
gearGui.ResetOnSpawn = false
gearGui.IgnoreGuiInset = true
gearGui.DisplayOrder = 32
gearGui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = gearGui

local function updateResponsiveScale()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then return end
	uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.70, 1.08)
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

local MODAL_ATTRIBUTES = { "ShopOpen", "DefenseUIOpen", "BlackMarketOpen", "UpgradeDraftOpen", "LoadoutOpen", "NoteOpen", "ZombieCodexOpen", "RewardsHubOpen" }
local function isAnyModalOpen(): boolean
	for _, attr in ipairs(MODAL_ATTRIBUTES) do
		if localPlayer:GetAttribute(attr) == true then return true end
	end
	return false
end

local quickBar = Instance.new("Frame")
quickBar.Name = "EquipmentQuickBar"
quickBar.AnchorPoint = Vector2.new(0.5, 1)
quickBar.Position = UDim2.new(0.5, 0, 1, -86)
quickBar.Size = UDim2.fromOffset(480, 32)
quickBar.BackgroundTransparency = 1
quickBar.Parent = gearGui

local qbLayout = Instance.new("UIListLayout")
qbLayout.FillDirection = Enum.FillDirection.Horizontal
qbLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
qbLayout.VerticalAlignment = Enum.VerticalAlignment.Center
qbLayout.Padding = UDim.new(0, 6)
qbLayout.Parent = quickBar

local function rebuildQuickBar()
	for _, c in ipairs(quickBar:GetChildren()) do
		if c:IsA("TextButton") then c:Destroy() end
	end

	local function makeQuickBtn(name: string, label: string, col: Color3, itemId: string)
		local b = Instance.new("TextButton")
		b.Name = "Quick_" .. name
		b.AutomaticSize = Enum.AutomaticSize.X
		b.Size = UDim2.fromOffset(0, 28)
		b.BackgroundColor3 = Color3.fromRGB(22, 20, 28)
		b.BackgroundTransparency = 0.1
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamBold
		b.Text = label
		b.TextColor3 = col
		b.TextSize = 11
		b.AutoButtonColor = true
		b.Parent = quickBar
		addCorner(b, 5)
		addStroke(b, col, 1.2, 0.2)
		local p = Instance.new("UIPadding")
		p.PaddingLeft = UDim.new(0, 8)
		p.PaddingRight = UDim.new(0, 8)
		p.Parent = b
		b.MouseButton1Click:Connect(function()
			useGearRemote:FireServer(itemId)
		end)
	end

	if listHas(currentGearState.OwnedEquipment, "EmergencyInjector") then
		makeQuickBtn("Injector", string.format("[Q] Injector (%d)", currentGearState.InjectorCharges or 0), Color3.fromRGB(74, 242, 162), "EmergencyInjector")
	end
	if listHas(currentGearState.OwnedEquipment, "TacticalScanner") then
		local cd = currentGearState.ScannerCooldown or 0
		makeQuickBtn("Scanner", cd > 0 and string.format("[V] Scan %ds", cd) or "[V] Scanner", Color3.fromRGB(255, 198, 56), "TacticalScanner")
	end
	if listHas(currentGearState.OwnedEquipment, "GuardianShield") then
		local cd = currentGearState.ShieldCooldown or 0
		makeQuickBtn("Shield", cd > 0 and string.format("[F] Shield %ds", cd) or "[F] Shield", Color3.fromRGB(78, 232, 255), "GuardianShield")
	end

	local inv = currentGearState.SurvivalInventory or {}
	local survNames = {
		{ Id = "AdvancedMedkit", Short = "Medkit", Col = Color3.fromRGB(74, 242, 162) },
		{ Id = "AmmoSupplyCrate", Short = "AmmoBox", Col = Color3.fromRGB(242, 194, 72) },
		{ Id = "TemporaryTurret", Short = "MiniTurret", Col = Color3.fromRGB(78, 198, 255) },
		{ Id = "ExplosiveTrap", Short = "Mine", Col = Color3.fromRGB(255, 92, 58) },
		{ Id = "EmergencyAirSupport", Short = "AirStrike", Col = Color3.fromRGB(255, 62, 88) },
		{ Id = "PortableRepairKit", Short = "CoreFix", Col = Color3.fromRGB(92, 238, 192) },
	}
	for _, s in ipairs(survNames) do
		local q = inv[s.Id] or 0
		if q > 0 then
			makeQuickBtn(s.Id, string.format("%s x%d", s.Short, q), s.Col, s.Id)
		end
	end
end

-- =========================================================================
-- 2. UNDERGROUND BLACK MARKET TERMINAL MODAL (3 Tabs + 3D Previews)
-- =========================================================================
local bmModal = Instance.new("Frame")
bmModal.Name = "BlackMarketModal"
bmModal.AnchorPoint = Vector2.new(0.5, 0.5)
bmModal.Position = UDim2.new(0.5, 0, 0.5, 0)
bmModal.Size = UDim2.fromOffset(780, 494)
bmModal.BackgroundColor3 = Color3.fromRGB(23, 21, 25)
bmModal.BackgroundTransparency = 0.03
bmModal.BorderSizePixel = 0
bmModal.Visible = false
bmModal.ZIndex = 40
bmModal.Parent = gearGui
addCorner(bmModal, 7)
local bmChassis = TacticalUIKit.ApplyChassis(bmModal, {
	Rivets = true, Diode = true, EtchLines = true, Stencil = "SYNDICATE // BLACK-NET", CornerRadius = 7,
})
local bmStroke = bmChassis.Stroke or addStroke(bmModal, Color3.fromRGB(136, 74, 78), 1.4, 0.14)
local bmTopAccent = bmChassis.TopAccent or Instance.new("Frame")
bmTopAccent.Name = "BlackMarketTopAccent"

local titleLbl = Instance.new("TextLabel")
titleLbl.Position = UDim2.new(0, 22, 0, 10)
titleLbl.Size = UDim2.new(0.55, 0, 0, 32)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "BLACK MARKET"
titleLbl.TextColor3 = Color3.fromRGB(255, 214, 62)
titleLbl.TextSize = 26
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.ZIndex = 41
titleLbl.Parent = bmModal
TacticalUIKit.StyleText(titleLbl, 2.8, Color3.fromRGB(255, 214, 62))

local bcBalanceLbl = Instance.new("TextLabel")
bcBalanceLbl.Name = "BlackCoinsBalance"
bcBalanceLbl.Position = UDim2.new(0.54, 0, 0, 12)
bcBalanceLbl.Size = UDim2.new(0.32, 0, 0, 30)
bcBalanceLbl.Text = "BLACK COINS: 0"
bcBalanceLbl.TextColor3 = Color3.new(1, 1, 1)
bcBalanceLbl.TextSize = 15
bcBalanceLbl.ZIndex = 41
bcBalanceLbl.Parent = bmModal
TacticalUIKit.ApplyGlossyPill(bcBalanceLbl, Color3.fromRGB(162, 48, 224), 2.4, 9)
TacticalUIKit.StyleText(bcBalanceLbl, 2.0, Color3.new(1, 1, 1))

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseBlackMarketBtn"
closeBtn.AnchorPoint = Vector2.new(1, 0)
closeBtn.Position = UDim2.new(1, -14, 0, 12)
closeBtn.Size = UDim2.fromOffset(72, 32)
closeBtn.Text = "CLOSE"
closeBtn.TextColor3 = Color3.new(1, 1, 1)
closeBtn.TextSize = 14
closeBtn.ZIndex = 42
closeBtn.Parent = bmModal
TacticalUIKit.ApplyGlossyPill(closeBtn, Color3.fromRGB(242, 46, 62), 2.6, 9)
TacticalUIKit.StyleText(closeBtn, 2.0, Color3.new(1, 1, 1))
TacticalUIKit.CreateCartoonDivider(bmModal, 50, 42)
local function setBlackMarketVisible(visible: boolean)
	if visible then
		localPlayer:SetAttribute("ShopOpen", false)
		localPlayer:SetAttribute("LoadoutOpen", false)
		localPlayer:SetAttribute("DefenseUIOpen", false)
		localPlayer:SetAttribute("ZombieCodexOpen", false)
		localPlayer:SetAttribute("RewardsHubOpen", false)
	end
	bmModal.Visible = visible
	localPlayer:SetAttribute("BlackMarketOpen", visible)
end

closeBtn.MouseButton1Click:Connect(function()
	setBlackMarketVisible(false)
end)

local feedbackLbl = Instance.new("TextLabel")
feedbackLbl.Name = "FeedbackLabel"
feedbackLbl.Position = UDim2.new(0, 22, 0, 44)
feedbackLbl.Size = UDim2.new(1, -44, 0, 18)
feedbackLbl.BackgroundTransparency = 1
feedbackLbl.Font = Enum.Font.GothamBold
feedbackLbl.Text = "Spend Black Coins earned from Bosses, Special Infected & Town Crates."
feedbackLbl.TextColor3 = Color3.fromRGB(178, 172, 194)
feedbackLbl.TextSize = 12
feedbackLbl.TextXAlignment = Enum.TextXAlignment.Left
feedbackLbl.ZIndex = 41
feedbackLbl.Parent = bmModal

-- 3 Category Tabs
local tabsRow = Instance.new("Frame")
tabsRow.Position = UDim2.new(0, 22, 0, 68)
tabsRow.Size = UDim2.new(1, -44, 0, 32)
tabsRow.BackgroundTransparency = 1
tabsRow.ZIndex = 41
tabsRow.Parent = bmModal

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 10)
tabLayout.Parent = tabsRow

local listScroll = Instance.new("ScrollingFrame")
listScroll.Name = "ItemsList"
listScroll.Position = UDim2.new(0, 22, 0, 110)
listScroll.Size = UDim2.new(1, -44, 1, -126)
listScroll.BackgroundColor3 = Color3.fromRGB(12, 10, 18)
listScroll.BackgroundTransparency = 0.25
listScroll.BorderSizePixel = 0
listScroll.ScrollBarThickness = 6
listScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
listScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
listScroll.ZIndex = 41
listScroll.Parent = bmModal
addCorner(listScroll, 8)

local listGrid = Instance.new("UIGridLayout")
listGrid.CellSize = UDim2.fromOffset(352, 108)
listGrid.CellPadding = UDim2.fromOffset(12, 12)
listGrid.Parent = listScroll
local listPad = Instance.new("UIPadding")
listPad.PaddingLeft = UDim.new(0, 10); listPad.PaddingTop = UDim.new(0, 10); listPad.PaddingBottom = UDim.new(0, 10)
listPad.Parent = listScroll

local activeTab = "MythicalWeapons"
local tabButtons: { [string]: TextButton } = {}

local function renderCatalogTab()
	bcBalanceLbl.Text = "BLACK COINS: " .. tostring(currentBlackCoins)
	for id, btn in pairs(tabButtons) do
		local sel = (id == activeTab)
		btn.BackgroundColor3 = sel and Color3.fromRGB(142, 62, 68) or Color3.fromRGB(34, 32, 38)
		btn.TextColor3 = sel and Color3.fromRGB(246, 240, 236) or Color3.fromRGB(182, 184, 192)
	end

	for _, c in ipairs(listScroll:GetChildren()) do
		if c:IsA("Frame") then c:Destroy() end
	end

	local items = GameConfig.BlackMarket[activeTab] or {}
	for _, entry in ipairs(items) do
		local mutedAccent = entry.Accent:Lerp(Color3.fromRGB(186, 178, 166), 0.30)
		local card = Instance.new("Frame")
		card.Name = "BMCard_" .. entry.Id
		card.BackgroundColor3 = Color3.fromRGB(30, 28, 34)
		card.BorderSizePixel = 0
		card.ZIndex = 42
		card.Parent = listScroll
		addCorner(card, 6)
		addStroke(card, mutedAccent, 1.1, 0.35)
		TacticalUIKit.ApplyCardPlate(card, mutedAccent)

		-- 3D Preview Box (weapons use real WeaponIconFactory 3D gun silhouette!)
		local previewBox = Instance.new("Frame")
		previewBox.Position = UDim2.new(0, 10, 0, 10)
		previewBox.Size = UDim2.fromOffset(82, 88)
		previewBox.BackgroundColor3 = Color3.fromRGB(14, 12, 20)
		previewBox.BorderSizePixel = 0
		previewBox.ZIndex = 43
		previewBox.Parent = card
		addCorner(previewBox, 6)
		if activeTab == "MythicalWeapons" then
			local skAttr = localPlayer:GetAttribute("EquippedWeaponSkin")
			local vp = WeaponIconFactory.CreateIcon(entry.Id, previewBox, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), typeof(skAttr) == "string" and skAttr or nil)
			vp.ZIndex = 44
		else
			local tag = Instance.new("TextLabel")
			tag.Size = UDim2.fromScale(1, 1)
			tag.BackgroundTransparency = 1
			tag.Font = Enum.Font.GothamBlack
			tag.Text = entry.Hotkey or "ITEM"
			tag.TextColor3 = entry.Accent
			tag.TextSize = 15
			tag.ZIndex = 44
			tag.Parent = previewBox
		end

		local nm = Instance.new("TextLabel")
		nm.Position = UDim2.new(0, 102, 0, 8)
		nm.Size = UDim2.new(1, -112, 0, 20)
		nm.BackgroundTransparency = 1
		nm.Font = Enum.Font.GothamBlack
		nm.Text = entry.Name
		nm.TextColor3 = entry.Accent
		nm.TextSize = 14
		nm.TextXAlignment = Enum.TextXAlignment.Left
		nm.TextTruncate = Enum.TextTruncate.AtEnd
		nm.ZIndex = 43
		nm.Parent = card

		local desc = Instance.new("TextLabel")
		desc.Position = UDim2.new(0, 102, 0, 28)
		desc.Size = UDim2.new(1, -112, 0, 40)
		desc.BackgroundTransparency = 1
		desc.Font = Enum.Font.SourceSansSemibold
		desc.Text = entry.Desc
		desc.TextColor3 = Color3.fromRGB(196, 192, 212)
		desc.TextSize = 13
		desc.TextWrapped = true
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.TextYAlignment = Enum.TextYAlignment.Top
		desc.ZIndex = 43
		desc.Parent = card

		local actionBtn = Instance.new("TextButton")
		actionBtn.Name = "ActionBtn"
		actionBtn.Position = UDim2.new(0, 102, 1, -32)
		actionBtn.Size = UDim2.new(1, -112, 0, 24)
		actionBtn.BorderSizePixel = 0
		actionBtn.Font = Enum.Font.GothamBold
		actionBtn.TextSize = 11
		actionBtn.ZIndex = 44
		actionBtn.Parent = card
		addCorner(actionBtn, 5)
		TacticalUIKit.ApplyTacticalButton(actionBtn)

		local ownedWeapon = (activeTab == "MythicalWeapons") and listHas(currentGearState.OwnedMythicals, entry.Id)
		local ownedEquip = (activeTab == "LegendaryEquipment") and listHas(currentGearState.OwnedEquipment, entry.Id)
		local invQty = (activeTab == "SurvivalItems") and ((currentGearState.SurvivalInventory or {})[entry.Id] or 0) or 0

		if ownedWeapon then
			local isEq = (activeWeaponId == entry.Id)
			actionBtn.Text = isEq and "EQUIPPED" or "EQUIP WEAPON"
			actionBtn.BackgroundColor3 = isEq and Color3.fromRGB(52, 57, 64) or Color3.fromRGB(48, 122, 78)
			actionBtn.TextColor3 = Color3.fromRGB(242, 246, 248)
		elseif ownedEquip then
			actionBtn.Text = "OWNED • EQUIPPED"
			actionBtn.BackgroundColor3 = Color3.fromRGB(52, 57, 64)
			actionBtn.TextColor3 = Color3.fromRGB(192, 200, 212)
		else
			local suffix = (invQty > 0) and string.format(" (Owned: %d)", invQty) or ""
			actionBtn.Text = string.format("BUY • %d BC%s", entry.Cost, suffix)
			actionBtn.BackgroundColor3 = (currentBlackCoins >= entry.Cost) and Color3.fromRGB(152, 118, 56) or Color3.fromRGB(44, 42, 50)
			actionBtn.TextColor3 = (currentBlackCoins >= entry.Cost) and Color3.fromRGB(248, 244, 232) or Color3.fromRGB(146, 144, 156)
		end

		actionBtn.MouseButton1Click:Connect(function()
			local ok, res = pcall(function()
				return bmActionRemote:InvokeServer(activeTab, entry.Id)
			end)
			if ok and typeof(res) == "table" then
				feedbackLbl.Text = tostring(res.Message or "")
				feedbackLbl.TextColor3 = res.Success and Color3.fromRGB(74, 242, 162) or Color3.fromRGB(255, 110, 110)
				playSfx(res.Success and "rbxassetid://9116351806" or "rbxassetid://132464034", 0.65, res.Success and 1.35 or 0.65)
				renderCatalogTab()
			else
				feedbackLbl.Text = "Black Market link interrupted — retry."
				feedbackLbl.TextColor3 = Color3.fromRGB(255, 110, 110)
			end
		end)
	end
end

for _, tabDef in ipairs({
	{ Id = "MythicalWeapons", Label = "MYTHICAL WEAPONS (10)" },
	{ Id = "LegendaryEquipment", Label = "LEGENDARY GEAR (5)" },
	{ Id = "SurvivalItems", Label = "SURVIVAL ITEMS (6)" },
}) do
	local tb = Instance.new("TextButton")
	tb.Name = "Tab_" .. tabDef.Id
	tb.Size = UDim2.fromOffset(232, 30)
	tb.BackgroundColor3 = Color3.fromRGB(32, 26, 42)
	tb.BorderSizePixel = 0
	tb.Font = Enum.Font.GothamBold
	tb.Text = tabDef.Label
	tb.TextColor3 = Color3.fromRGB(218, 212, 230)
	tb.TextSize = 12
	tb.ZIndex = 42
	tb.Parent = tabsRow
	addCorner(tb, 6)
	tabButtons[tabDef.Id] = tb
	tb.MouseButton1Click:Connect(function()
		activeTab = tabDef.Id
		renderCatalogTab()
	end)
end

-- Hotkeys: [Q] Emergency Injector, [V] Tactical Scanner, [F] Guardian Shield, [Esc] close modal
UserInputService.InputBegan:Connect(function(input, gp)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.Escape and bmModal.Visible then
		setBlackMarketVisible(false)
		return
	end
	if isAnyModalOpen() then return end
	if input.KeyCode == Enum.KeyCode.Q then
		useGearRemote:FireServer("EmergencyInjector")
	elseif input.KeyCode == Enum.KeyCode.V then
		useGearRemote:FireServer("TacticalScanner")
	elseif input.KeyCode == Enum.KeyCode.F then
		useGearRemote:FireServer("GuardianShield")
	end
end)

-- Live 1-second local countdown ticker so [V] Scanner & [F] Shield buttons count down in real time!
task.spawn(function()
	while true do
		task.wait(1)
		local dirty = false
		if (currentGearState.ScannerCooldown or 0) > 0 then
			currentGearState.ScannerCooldown = math.max(0, (currentGearState.ScannerCooldown or 0) - 1)
			dirty = true
		end
		if (currentGearState.ShieldCooldown or 0) > 0 then
			currentGearState.ShieldCooldown = math.max(0, (currentGearState.ShieldCooldown or 0) - 1)
			dirty = true
		end
		if dirty then
			rebuildQuickBar()
		end
	end
end)

localPlayer:GetAttributeChangedSignal("BlackMarketOpen"):Connect(function()
	local wantsOpen = localPlayer:GetAttribute("BlackMarketOpen") == true
	if wantsOpen and not bmModal.Visible then
		setBlackMarketVisible(true)
		renderCatalogTab()
	elseif not wantsOpen and bmModal.Visible then
		bmModal.Visible = false
	end
end)

-- Client-side Tactical Threat Scanner Highlight Pulse (10s wall-piercing outline on zombies & bosses!)
scannerPulseRemote.OnClientEvent:Connect(function(payload)
	local dur = (typeof(payload) == "table" and tonumber(payload.Duration)) or 10
	local created: { Highlight } = {}
	local zf = Workspace:FindFirstChild("Zombies")
	if zf then
		for _, z in ipairs(zf:GetChildren()) do
			if z:IsA("Model") then
				local hl = Instance.new("Highlight")
				hl.Name = "TacticalScanHL"
				hl.FillColor = (z:GetAttribute("IsBoss") == true) and Color3.fromRGB(255, 42, 78) or Color3.fromRGB(255, 198, 56)
				hl.OutlineColor = Color3.fromRGB(255, 255, 255)
				hl.FillTransparency = 0.65
				hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				hl.Parent = z
				table.insert(created, hl)
			end
		end
	end
	task.delay(dur, function()
		for _, hl in ipairs(created) do
			if hl.Parent then hl:Destroy() end
		end
	end)
end)

bmOpenRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) == "table" and payload.Open == true then
		setBlackMarketVisible(true)
		renderCatalogTab()
	else
		setBlackMarketVisible(false)
	end
end)

gearSyncRemote.OnClientEvent:Connect(function(state)
	if typeof(state) ~= "table" then return end
	currentGearState = state
	rebuildQuickBar()
	if bmModal.Visible then
		renderCatalogTab()
	end
end)

playerStateRemote.OnClientEvent:Connect(function(st)
	if typeof(st) ~= "table" then return end
	currentBlackCoins = tonumber(st.BlackCoins) or currentBlackCoins
	if typeof(st.ActiveWeapon) == "string" then
		activeWeaponId = st.ActiveWeapon
	end
	if bmModal.Visible then
		renderCatalogTab()
	end
end)

localPlayer:GetAttributeChangedSignal("EquippedWeaponSkin"):Connect(function()
	if bmModal.Visible and activeTab == "MythicalWeapons" then
		renderCatalogTab()
	end
end)

-- Live Realistic Military UI Theme sync on BlackMarket Terminal
local function applyBlackMarketTheme(themeId: string)
	local t = TacticalUIKit.GetTheme(themeId)
	bmChassis:ApplyTheme(t)
	titleLbl.TextColor3 = t.Accent
	listScroll.BackgroundColor3 = t.SurfaceDark
end
localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then applyBlackMarketTheme(tid) end
end)
local initBmTheme = localPlayer:GetAttribute("EquippedUITheme")
if typeof(initBmTheme) == "string" and initBmTheme ~= "" then applyBlackMarketTheme(initBmTheme) end

