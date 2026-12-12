--!strict
-- InventoryUI.client.luau
-- Press [I] (or click [I] Gear on HUD) to open the Military-Apocalypse Tactical Loadout & Career Profile Drawer:
--   * Shows Best Wave, Career Kills, Earned Title & Black Coins
--   * Full 10-Weapon Arsenal Grid (Standard + Town M110 DMR + 5 Mythical Black Market Guns) w/ 3D previews & 1-click Equip!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(shared:WaitForChild("GameConfig"))
local WeaponIconFactory = require(shared:WaitForChild("WeaponIconFactory"))
local TacticalUIKit = require(shared:WaitForChild("TacticalUIKit"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local equipWeaponRemote = remotes:WaitForChild("EquipWeapon") :: RemoteEvent
local playerStateRemote = remotes:WaitForChild("PlayerStateUpdate") :: RemoteEvent
local profileRemote = remotes:WaitForChild("ProfileUpdate") :: RemoteEvent
local contractRemote = remotes:WaitForChild("ContractUpdate") :: RemoteEvent
local cosmeticRemote = remotes:WaitForChild("CosmeticUpdate") :: RemoteEvent
local cosmeticActionRemote = remotes:WaitForChild("CosmeticAction") :: RemoteFunction

local ALL_WEAPON_IDS = {
	"Pistol", "SMG", "Shotgun", "Rifle", "Marksman", "KrissVector", "AutoShotgun", "HeavyLMG", "ScarHeavy", "BarrettM82",
	"VoidReaper", "HellfireMinigun", "Thunderstrike", "ShadowExecutioner", "ApocalypseLauncher", "HyperionRailgun", "CryoCannon", "SolarisLance", "NemesisGauss", "AegisValkyrie",
}

local ownedWeaponsMap: { [string]: boolean } = { Pistol = true }
local activeWeaponId = "Pistol"
local profileState = { BestWave = 0, CareerKills = 0, BlackCoins = 0, Title = "SURVIVOR" }
local contractsList: { any } = {}
local ownedSkinsMap: { [string]: boolean } = { Standard = true }
local equippedSkinId = "Standard"
local ownedThemesMap: { [string]: boolean } = { TacticalCharcoal = true, EmeraldArcade = true }
local equippedThemeId = "EmeraldArcade"
local activeTab = "Arsenal" -- "Arsenal" | "Contracts" | "Skins"
local skinsFilter = "All" -- "All" | "Weapons" | "Themes"
local previewSkinId = "Standard"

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

local gui = Instance.new("ScreenGui")
gui.Name = "InventoryLoadoutUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 38
gui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = gui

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

local modal = Instance.new("Frame")
modal.Name = "LoadoutModal"
modal.AnchorPoint = Vector2.new(0.5, 0.5)
modal.Position = UDim2.new(0.5, 0, 0.5, 0)
modal.Size = UDim2.fromOffset(764, 480)
modal.BackgroundColor3 = Color3.fromRGB(26, 29, 33)
modal.BackgroundTransparency = 0.03
modal.BorderSizePixel = 0
modal.Visible = false
modal.Parent = gui
addCorner(modal, 7)
local loadoutChassis = TacticalUIKit.ApplyChassis(modal, {
	Rivets = true, Diode = true, EtchLines = true, Stencil = "LOADOUT // SEC-09", CornerRadius = 7,
})
local modalStroke = loadoutChassis.Stroke or addStroke(modal, Color3.fromRGB(84, 91, 100), 1.2, 0.14)
local modalTopBar = loadoutChassis.TopAccent or Instance.new("Frame")
modalTopBar.Name = "LoadoutTopAccent"

local titleLbl = Instance.new("TextLabel")
titleLbl.Position = UDim2.new(0, 22, 0, 10)
titleLbl.Size = UDim2.new(0.65, 0, 0, 32)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "INVENTORY, TASKS & SKINS"
titleLbl.TextColor3 = Color3.new(1, 1, 1)
titleLbl.TextSize = 24
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = modal
TacticalUIKit.StyleText(titleLbl, 2.8, Color3.new(1, 1, 1))
TacticalUIKit.CreateCartoonDivider(modal, 44, 10)

local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1, 0)
closeBtn.Position = UDim2.new(1, -14, 0, 14)
closeBtn.Size = UDim2.fromOffset(72, 26)
closeBtn.BackgroundColor3 = Color3.fromRGB(48, 54, 66)
closeBtn.BorderSizePixel = 0
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Text = "CLOSE [I]"
closeBtn.TextColor3 = Color3.fromRGB(242, 246, 252)
closeBtn.TextSize = 11
closeBtn.Parent = modal
addCorner(closeBtn, 5)
closeBtn.MouseButton1Click:Connect(function()
	localPlayer:SetAttribute("LoadoutOpen", false)
end)

local statsBar = Instance.new("TextLabel")
statsBar.Name = "CareerStatsBar"
statsBar.Position = UDim2.new(0, 22, 0, 46)
statsBar.Size = UDim2.new(1, -44, 0, 26)
statsBar.BackgroundColor3 = Color3.fromRGB(26, 30, 38)
statsBar.BorderSizePixel = 0
statsBar.Font = Enum.Font.GothamBold
statsBar.Text = "TITLE: SURVIVOR   •   BEST WAVE: 0   •   CAREER KILLS: 0   •   BLACK COINS: 0"
statsBar.TextColor3 = Color3.fromRGB(242, 198, 72)
statsBar.TextSize = 12
statsBar.Parent = modal
addCorner(statsBar, 6)
addStroke(statsBar, Color3.fromRGB(64, 72, 84), 1, 0.3)

-- Dual Tab Bar: [ARSENAL (10)] | [CONTRACTS (0/12)]
local tabRow = Instance.new("Frame")
tabRow.Name = "TabRow"
tabRow.Position = UDim2.new(0, 22, 0, 78)
tabRow.Size = UDim2.new(1, -44, 0, 28)
tabRow.BackgroundTransparency = 1
tabRow.Parent = modal

local tabArsenalBtn = Instance.new("TextButton")
tabArsenalBtn.Name = "TabArsenal"
tabArsenalBtn.Position = UDim2.new(0, 0, 0, 0)
tabArsenalBtn.Size = UDim2.fromOffset(172, 26)
tabArsenalBtn.BackgroundColor3 = Color3.fromRGB(36, 98, 152)
tabArsenalBtn.BorderSizePixel = 0
tabArsenalBtn.Font = Enum.Font.GothamBlack
tabArsenalBtn.Text = "ARSENAL (20 WEAPONS)"
tabArsenalBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
tabArsenalBtn.TextSize = 11
tabArsenalBtn.Parent = tabRow
addCorner(tabArsenalBtn, 5)

local tabContractsBtn = Instance.new("TextButton")
tabContractsBtn.Name = "TabContracts"
tabContractsBtn.Position = UDim2.new(0, 180, 0, 0)
tabContractsBtn.Size = UDim2.fromOffset(196, 26)
tabContractsBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
tabContractsBtn.BorderSizePixel = 0
tabContractsBtn.Font = Enum.Font.GothamBlack
tabContractsBtn.Text = "TACTICAL CONTRACTS (0/32)"
tabContractsBtn.TextColor3 = Color3.fromRGB(186, 196, 210)
tabContractsBtn.TextSize = 11
tabContractsBtn.Parent = tabRow
addCorner(tabContractsBtn, 5)

local tabSkinsBtn = Instance.new("TextButton")
tabSkinsBtn.Name = "TabSkins"
tabSkinsBtn.Position = UDim2.new(0, 384, 0, 0)
tabSkinsBtn.Size = UDim2.fromOffset(204, 26)
tabSkinsBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
tabSkinsBtn.BorderSizePixel = 0
tabSkinsBtn.Font = Enum.Font.GothamBlack
tabSkinsBtn.Text = "SKINS & UI THEMES (54)"
tabSkinsBtn.TextColor3 = Color3.fromRGB(186, 196, 210)
tabSkinsBtn.TextSize = 11
tabSkinsBtn.Parent = tabRow
addCorner(tabSkinsBtn, 5)
TacticalUIKit.ApplyTacticalButton(tabArsenalBtn)
TacticalUIKit.ApplyTacticalButton(tabContractsBtn)
TacticalUIKit.ApplyTacticalButton(tabSkinsBtn)
TacticalUIKit.ApplyTacticalButton(closeBtn)

-- Round 5: Live 3D Rotating Gun Skin Showcase & Filter Bar (visible exclusively inside Skins tab!)
local skinsStage = Instance.new("Frame")
skinsStage.Name = "SkinPreviewStage"
skinsStage.Position = UDim2.new(0, 22, 0, 112)
skinsStage.Size = UDim2.new(1, -44, 0, 88)
skinsStage.BackgroundColor3 = Color3.fromRGB(14, 17, 23)
skinsStage.BorderSizePixel = 0
skinsStage.Visible = false
skinsStage.Parent = modal
addCorner(skinsStage, 8)
local stageStroke = addStroke(skinsStage, Color3.fromRGB(128, 86, 214), 1.4, 0.25)

local stageVpHolder = Instance.new("Frame")
stageVpHolder.Name = "ViewportStageHolder"
stageVpHolder.Position = UDim2.new(0, 8, 0, 6)
stageVpHolder.Size = UDim2.fromOffset(176, 76)
stageVpHolder.BackgroundColor3 = Color3.fromRGB(10, 12, 16)
stageVpHolder.BorderSizePixel = 0
stageVpHolder.Parent = skinsStage
addCorner(stageVpHolder, 6)
addStroke(stageVpHolder, Color3.fromRGB(64, 72, 86), 1, 0.3)

local stageTitle = Instance.new("TextLabel")
stageTitle.Name = "StageSkinName"
stageTitle.Position = UDim2.new(0, 196, 0, 8)
stageTitle.Size = UDim2.new(1, -208, 0, 20)
stageTitle.BackgroundTransparency = 1
stageTitle.Font = Enum.Font.GothamBlack
stageTitle.Text = "3D SKIN INSPECTOR • FACTORY ISSUE"
stageTitle.TextColor3 = Color3.fromRGB(246, 250, 255)
stageTitle.TextSize = 13
stageTitle.TextXAlignment = Enum.TextXAlignment.Left
stageTitle.Parent = skinsStage

local stageMeta = Instance.new("TextLabel")
stageMeta.Name = "StageSkinMeta"
stageMeta.Position = UDim2.new(0, 196, 0, 29)
stageMeta.Size = UDim2.new(1, -208, 0, 16)
stageMeta.BackgroundTransparency = 1
stageMeta.Font = Enum.Font.GothamBold
stageMeta.Text = "HOVER ANY 3D GUN SKIN CARD TO LIVE-COAT YOUR EQUIPPED WEAPON"
stageMeta.TextColor3 = Color3.fromRGB(154, 172, 196)
stageMeta.TextSize = 10
stageMeta.TextXAlignment = Enum.TextXAlignment.Left
stageMeta.Parent = skinsStage

local filterRow = Instance.new("Frame")
filterRow.Name = "SkinsFilterBar"
filterRow.Position = UDim2.new(0, 196, 0, 52)
filterRow.Size = UDim2.new(1, -208, 0, 26)
filterRow.BackgroundTransparency = 1
filterRow.Parent = skinsStage

local function makeFilterBtn(name: string, xOff: number, w: number, text: string): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.Position = UDim2.new(0, xOff, 0, 0)
	b.Size = UDim2.fromOffset(w, 24)
	b.BackgroundColor3 = Color3.fromRGB(32, 36, 46)
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamBlack
	b.Text = text
	b.TextColor3 = Color3.fromRGB(210, 218, 230)
	b.TextSize = 10
	b.Parent = filterRow
	addCorner(b, 5)
	return b
end

local filterAllBtn = makeFilterBtn("FilterAll", 0, 96, "ALL (34)")
local filterWeaponsBtn = makeFilterBtn("FilterWeapons", 104, 150, "3D GUN SKINS (18)")
local filterThemesBtn = makeFilterBtn("FilterThemes", 262, 160, "MILITARY UI THEMES (16)")

local stageActiveViewport: ViewportFrame? = nil
local stageSpinAngle = 0

local function rebuildSkinPreviewStage(skinId: string)
	previewSkinId = skinId
	for _, ch in ipairs(stageVpHolder:GetChildren()) do
		if ch:IsA("ViewportFrame") then ch:Destroy() end
	end
	local skinCfg: any = nil
	for _, s in ipairs(GameConfig.WeaponSkins or {}) do
		if s.Id == skinId then skinCfg = s break end
	end
	local vp = WeaponIconFactory.CreateIcon(activeWeaponId, stageVpHolder, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), skinId)
	stageActiveViewport = vp
	if skinCfg then
		local matName = skinCfg.Material and tostring(skinCfg.Material.Name) or "Factory Steel"
		local trimName = skinCfg.TrimMaterial and tostring(skinCfg.TrimMaterial.Name) or "Standard"
		local wCfg = GameConfig.Weapons[activeWeaponId]
		stageTitle.Text = string.format("LIVE 3D PREVIEW • %s (%s)", string.upper(tostring(skinCfg.Name)), string.upper(tostring(skinCfg.Rarity or "COMMON")))
		stageTitle.TextColor3 = skinCfg.Swatch or Color3.fromRGB(246, 250, 255)
		stageMeta.Text = string.format("MODEL: %s   •   SURFACE: %s   •   TRIM: %s", tostring(wCfg and wCfg.Name or activeWeaponId), matName, trimName)
		stageStroke.Color = skinCfg.Swatch or Color3.fromRGB(128, 86, 214)
	end
end

-- Lightweight 3D turntable rotation strictly when Skins tab is open
RunService.RenderStepped:Connect(function(dt)
	if not modal.Visible or activeTab ~= "Skins" then return end
	if not stageActiveViewport or not stageActiveViewport.Parent then return end
	local cam = stageActiveViewport.CurrentCamera
	if not cam then return end
	stageSpinAngle += dt * 0.65
	local dist = 3.1
	cam.CFrame = CFrame.lookAt(Vector3.new(math.cos(stageSpinAngle) * dist, 0.55, math.sin(stageSpinAngle) * dist), Vector3.zero)
end)

local scroll = Instance.new("ScrollingFrame")
scroll.Name = "WeaponGrid"
scroll.Position = UDim2.new(0, 22, 0, 112)
scroll.Size = UDim2.new(1, -44, 1, -128)
scroll.BackgroundColor3 = Color3.fromRGB(14, 16, 20)
scroll.BackgroundTransparency = 0.25
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 6
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
scroll.Parent = modal
addCorner(scroll, 8)

local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(224, 128)
grid.CellPadding = UDim2.fromOffset(12, 12)
grid.Parent = scroll
local pad = Instance.new("UIPadding")
pad.PaddingLeft = UDim.new(0, 10); pad.PaddingTop = UDim.new(0, 10); pad.PaddingBottom = UDim.new(0, 10)
pad.Parent = scroll

local function getContractsToRender(): { any }
	if #contractsList > 0 then
		return contractsList
	end
	local fallback: { any } = {}
	for _, c in ipairs(GameConfig.Contracts or {}) do
		table.insert(fallback, {
			Id = c.Id, Title = c.Title, Rarity = c.Rarity, Desc = c.Desc,
			Progress = 0, Target = c.Target, Completed = false,
			Coins = c.Coins, BlackCoins = c.BlackCoins, Accent = c.Accent,
		})
	end
	return fallback
end

local function updateTabVisuals()
	local list = getContractsToRender()
	local doneCount = 0
	for _, c in ipairs(list) do
		if c.Completed then doneCount += 1 end
	end
	tabContractsBtn.Text = string.format("TACTICAL CONTRACTS (%d/%d)", doneCount, #list)

	if activeTab == "Arsenal" then
		tabArsenalBtn.BackgroundColor3 = Color3.fromRGB(36, 112, 178)
		tabArsenalBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		tabContractsBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
		tabContractsBtn.TextColor3 = Color3.fromRGB(178, 188, 202)
		tabSkinsBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
		tabSkinsBtn.TextColor3 = Color3.fromRGB(178, 188, 202)
	elseif activeTab == "Contracts" then
		tabArsenalBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
		tabArsenalBtn.TextColor3 = Color3.fromRGB(178, 188, 202)
		tabContractsBtn.BackgroundColor3 = Color3.fromRGB(178, 128, 32)
		tabContractsBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		tabSkinsBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
		tabSkinsBtn.TextColor3 = Color3.fromRGB(178, 188, 202)
	else
		tabArsenalBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
		tabArsenalBtn.TextColor3 = Color3.fromRGB(178, 188, 202)
		tabContractsBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 44)
		tabContractsBtn.TextColor3 = Color3.fromRGB(178, 188, 202)
		tabSkinsBtn.BackgroundColor3 = Color3.fromRGB(128, 58, 196)
		tabSkinsBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	end
end

local function renderLoadout()
	updateTabVisuals()
	statsBar.Text = string.format("TITLE: %s   •   BEST WAVE: %d   •   CAREER KILLS: %d   •   BLACK COINS: %d",
		tostring(profileState.Title or "SURVIVOR"),
		tonumber(profileState.BestWave) or 0,
		tonumber(profileState.CareerKills) or 0,
		tonumber(profileState.BlackCoins) or 0)

	for _, c in ipairs(scroll:GetChildren()) do
		if c:IsA("Frame") then c:Destroy() end
	end

	local isSkinsTab = (activeTab == "Skins")
	skinsStage.Visible = isSkinsTab
	scroll.Position = isSkinsTab and UDim2.new(0, 22, 0, 206) or UDim2.new(0, 22, 0, 112)
	scroll.Size = isSkinsTab and UDim2.new(1, -44, 1, -222) or UDim2.new(1, -44, 1, -128)
	if isSkinsTab then
		local nSkins = #(GameConfig.WeaponSkins or {})
		local nThemes = #(GameConfig.UIThemes or {})
		tabSkinsBtn.Text = string.format("SKINS & UI THEMES (%d)", nSkins + nThemes)
		filterAllBtn.Text = string.format("ALL (%d)", nSkins + nThemes)
		filterWeaponsBtn.Text = string.format("3D GUN SKINS (%d)", nSkins)
		filterThemesBtn.Text = string.format("MILITARY UI THEMES (%d)", nThemes)
		filterAllBtn.BackgroundColor3 = (skinsFilter == "All") and Color3.fromRGB(118, 62, 192) or Color3.fromRGB(32, 36, 46)
		filterWeaponsBtn.BackgroundColor3 = (skinsFilter == "Weapons") and Color3.fromRGB(42, 118, 186) or Color3.fromRGB(32, 36, 46)
		filterThemesBtn.BackgroundColor3 = (skinsFilter == "Themes") and Color3.fromRGB(48, 146, 108) or Color3.fromRGB(32, 36, 46)
		rebuildSkinPreviewStage(equippedSkinId)
	end

	if activeTab == "Contracts" then
		grid.CellSize = UDim2.fromOffset(338, 102)
		for _, c in ipairs(getContractsToRender()) do
			local done = (c.Completed == true)
			local col = (typeof(c.Accent) == "Color3") and c.Accent or Color3.fromRGB(242, 198, 72)
			local prog = math.min(tonumber(c.Progress) or 0, math.max(1, tonumber(c.Target) or 1))
			local tgt = math.max(1, tonumber(c.Target) or 1)
			local ratio = math.clamp(prog / tgt, 0, 1)

			local card = Instance.new("Frame")
			card.Name = "Contract_" .. tostring(c.Id)
			card.BackgroundColor3 = done and Color3.fromRGB(20, 34, 28) or Color3.fromRGB(24, 28, 36)
			card.BorderSizePixel = 0
			card.Parent = scroll
			addCorner(card, 7)
			addStroke(card, done and Color3.fromRGB(74, 238, 152) or col, done and 1.8 or 1.2, done and 0.10 or 0.35)

			local rTag = Instance.new("TextLabel")
			rTag.Position = UDim2.new(0, 10, 0, 8)
			rTag.Size = UDim2.new(0.55, 0, 0, 14)
			rTag.BackgroundTransparency = 1
			rTag.Font = Enum.Font.GothamBlack
			rTag.Text = string.upper(tostring(c.Rarity or "COMMON")) .. (done and "  •  COMPLETED" or "")
			rTag.TextColor3 = done and Color3.fromRGB(82, 246, 162) or col
			rTag.TextSize = 10
			rTag.TextXAlignment = Enum.TextXAlignment.Left
			rTag.Parent = card

			local rewLbl = Instance.new("TextLabel")
			rewLbl.AnchorPoint = Vector2.new(1, 0)
			rewLbl.Position = UDim2.new(1, -10, 0, 8)
			rewLbl.Size = UDim2.fromOffset(145, 14)
			rewLbl.BackgroundTransparency = 1
			rewLbl.Font = Enum.Font.GothamBold
			rewLbl.Text = string.format("+$%d  •  +%d BC", tonumber(c.Coins) or 0, tonumber(c.BlackCoins) or 0)
			rewLbl.TextColor3 = Color3.fromRGB(255, 212, 74)
			rewLbl.TextSize = 10
			rewLbl.TextXAlignment = Enum.TextXAlignment.Right
			rewLbl.Parent = card

			local cTitle = Instance.new("TextLabel")
			cTitle.Position = UDim2.new(0, 10, 0, 24)
			cTitle.Size = UDim2.new(1, -20, 0, 20)
			cTitle.BackgroundTransparency = 1
			cTitle.Font = Enum.Font.GothamBlack
			cTitle.Text = tostring(c.Title or c.Id)
			cTitle.TextColor3 = Color3.fromRGB(246, 250, 255)
			cTitle.TextSize = 14
			cTitle.TextXAlignment = Enum.TextXAlignment.Left
			cTitle.Parent = card

			local cDesc = Instance.new("TextLabel")
			cDesc.Position = UDim2.new(0, 10, 0, 44)
			cDesc.Size = UDim2.new(1, -20, 0, 26)
			cDesc.BackgroundTransparency = 1
			cDesc.Font = Enum.Font.SourceSansSemibold
			cDesc.Text = tostring(c.Desc or "")
			cDesc.TextColor3 = Color3.fromRGB(184, 194, 208)
			cDesc.TextSize = 13
			cDesc.TextWrapped = true
			cDesc.TextXAlignment = Enum.TextXAlignment.Left
			cDesc.Parent = card

			local barBg = Instance.new("Frame")
			barBg.Position = UDim2.new(0, 10, 1, -22)
			barBg.Size = UDim2.new(1, -82, 0, 12)
			barBg.BackgroundColor3 = Color3.fromRGB(36, 42, 52)
			barBg.BorderSizePixel = 0
			barBg.ClipsDescendants = true
			barBg.Parent = card
			addCorner(barBg, 4)

			local barFill = Instance.new("Frame")
			barFill.Size = UDim2.fromScale(ratio, 1)
			barFill.BackgroundColor3 = done and Color3.fromRGB(74, 238, 152) or col
			barFill.BorderSizePixel = 0
			barFill.Parent = barBg
			addCorner(barFill, 4)

			local progLbl = Instance.new("TextLabel")
			progLbl.AnchorPoint = Vector2.new(1, 1)
			progLbl.Position = UDim2.new(1, -10, 1, -10)
			progLbl.Size = UDim2.fromOffset(66, 14)
			progLbl.BackgroundTransparency = 1
			progLbl.Font = Enum.Font.GothamBold
			progLbl.Text = done and "DONE" or string.format("%d / %d", prog, tgt)
			progLbl.TextColor3 = done and Color3.fromRGB(82, 246, 162) or Color3.fromRGB(224, 232, 242)
			progLbl.TextSize = 11
			progLbl.TextXAlignment = Enum.TextXAlignment.Right
			progLbl.Parent = card
		end
		return
	end

	if activeTab == "Skins" then
		grid.CellSize = UDim2.fromOffset(224, 124)
		local function addCosmeticCard(kind: string, entry: any, isOwned: boolean, isEquipped: boolean, swatchCol: Color3)
			local card = Instance.new("Frame")
			card.Name = kind .. "_" .. tostring(entry.Id)
			card.BackgroundColor3 = isEquipped and Color3.fromRGB(36, 41, 48) or Color3.fromRGB(28, 31, 36)
			card.BorderSizePixel = 0
			card.Parent = scroll
			addCorner(card, 6)
			local mutedSw = swatchCol:Lerp(Color3.fromRGB(172, 178, 186), 0.25)
			addStroke(card, isEquipped and Color3.fromRGB(212, 178, 92) or mutedSw, isEquipped and 1.6 or 1.0, isEquipped and 0.08 or 0.42)
			TacticalUIKit.ApplyCardPlate(card, isEquipped and Color3.fromRGB(212, 178, 92) or mutedSw)

			local sw = Instance.new("Frame")
			sw.Position = UDim2.new(0, 10, 0, 10)
			sw.Size = UDim2.fromOffset(36, 32)
			sw.BackgroundColor3 = (kind == "UITheme" and entry.Surface) or (entry.BodyColor or swatchCol)
			sw.BorderSizePixel = 0
			sw.ClipsDescendants = true
			sw.Parent = card
			addCorner(sw, 4)
			addStroke(sw, (kind == "UITheme" and entry.Border) or swatchCol, 1.2, 0.15)
			TacticalUIKit.ApplyBrushedMetal(sw, 0.85)
			if kind == "UITheme" then
				-- Realistic 4-layer beveled military hardware bezel miniature!
				local topStrip = Instance.new("Frame")
				topStrip.Size = UDim2.new(1, -6, 0, 2)
				topStrip.Position = UDim2.new(0, 3, 0, 2)
				topStrip.BackgroundColor3 = entry.Accent or swatchCol
				topStrip.BackgroundTransparency = 0.22
				topStrip.BorderSizePixel = 0
				topStrip.Parent = sw
				for _, rx in ipairs({ 3, 31 }) do
					local rv = Instance.new("Frame")
					rv.Position = UDim2.fromOffset(rx, 26)
					rv.Size = UDim2.fromOffset(2, 2)
					rv.BackgroundColor3 = entry.Border or swatchCol
					rv.BorderSizePixel = 0
					rv.Parent = sw
				end
				local barMock = Instance.new("Frame")
				barMock.Position = UDim2.new(0, 5, 0, 12)
				barMock.Size = UDim2.new(1, -10, 0, 6)
				barMock.BackgroundColor3 = entry.SurfaceDark or Color3.fromRGB(14, 16, 19)
				barMock.BorderSizePixel = 0
				barMock.Parent = sw
				local barIn = Instance.new("Frame")
				barIn.Size = UDim2.fromScale(0.72, 1)
				barIn.BackgroundColor3 = entry.Accent or swatchCol
				barIn.BorderSizePixel = 0
				barIn.Parent = barMock
			else
				-- Dual-tone Weapon Skin Body + Accent coating preview chip!
				local accentHalf = Instance.new("Frame")
				accentHalf.Position = UDim2.fromScale(0.55, 0)
				accentHalf.Size = UDim2.fromScale(0.45, 1)
				accentHalf.BackgroundColor3 = entry.AccentColor or swatchCol
				accentHalf.BorderSizePixel = 0
				accentHalf.Parent = sw
			end

			local kindLbl = Instance.new("TextLabel")
			kindLbl.Position = UDim2.new(0, 48, 0, 8)
			kindLbl.Size = UDim2.new(1, -56, 0, 13)
			kindLbl.BackgroundTransparency = 1
			kindLbl.Font = Enum.Font.GothamBlack
			kindLbl.Text = (kind == "WeaponSkin" and "3D GUN SKIN • " or "HUD THEME • ") .. string.upper(tostring(entry.Rarity or "COMMON"))
			kindLbl.TextColor3 = swatchCol
			kindLbl.TextSize = 9
			kindLbl.TextXAlignment = Enum.TextXAlignment.Left
			kindLbl.Parent = card

			local nm = Instance.new("TextLabel")
			nm.Position = UDim2.new(0, 48, 0, 22)
			nm.Size = UDim2.new(1, -56, 0, 20)
			nm.BackgroundTransparency = 1
			nm.Font = Enum.Font.GothamBlack
			nm.Text = tostring(entry.Name or entry.Id)
			nm.TextColor3 = Color3.fromRGB(246, 250, 255)
			nm.TextSize = 12
			nm.TextTruncate = Enum.TextTruncate.AtEnd
			nm.TextXAlignment = Enum.TextXAlignment.Left
			nm.Parent = card

			local desc = Instance.new("TextLabel")
			desc.Position = UDim2.new(0, 10, 0, 48)
			desc.Size = UDim2.new(1, -20, 0, 36)
			desc.BackgroundTransparency = 1
			desc.Font = Enum.Font.SourceSansSemibold
			desc.Text = tostring(entry.Desc or "")
			desc.TextColor3 = Color3.fromRGB(178, 188, 202)
			desc.TextSize = 12
			desc.TextWrapped = true
			desc.TextXAlignment = Enum.TextXAlignment.Left
			desc.Parent = card

			local btn = Instance.new("TextButton")
			btn.Position = UDim2.new(0, 10, 1, -30)
			btn.Size = UDim2.new(1, -20, 0, 22)
			btn.BorderSizePixel = 0
			btn.Font = Enum.Font.GothamBold
			btn.TextSize = 11
			btn.Parent = card
			addCorner(btn, 5)
			if isEquipped then
				btn.Text = "EQUIPPED"
				btn.BackgroundColor3 = Color3.fromRGB(54, 62, 74)
				btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			elseif isOwned then
				btn.Text = "EQUIP"
				btn.BackgroundColor3 = Color3.fromRGB(0, 168, 98)
				btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			else
				local priceStr = (entry.Currency == "BlackCoins") and (tostring(entry.Price) .. " BC") or ("$" .. tostring(entry.Price))
				btn.Text = "UNLOCK (" .. priceStr .. ")"
				btn.BackgroundColor3 = (entry.Currency == "BlackCoins") and Color3.fromRGB(132, 46, 204) or Color3.fromRGB(42, 104, 168)
				btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			end
			btn.MouseButton1Click:Connect(function()
				if isEquipped then return end
				local ok, res = pcall(function()
					return cosmeticActionRemote:InvokeServer(kind, entry.Id)
				end)
				if ok and typeof(res) == "table" and not res.Success then
					btn.Text = tostring(res.Message or "LOCKED")
				end
			end)
			if kind == "WeaponSkin" then
				card.MouseEnter:Connect(function()
					if activeTab == "Skins" then
						rebuildSkinPreviewStage(entry.Id)
					end
				end)
			end
		end

		if skinsFilter == "All" or skinsFilter == "Weapons" then
			for _, sk in ipairs(GameConfig.WeaponSkins or {}) do
				addCosmeticCard("WeaponSkin", sk, ownedSkinsMap[sk.Id] == true, equippedSkinId == sk.Id, sk.Swatch)
			end
		end
		if skinsFilter == "All" or skinsFilter == "Themes" then
			for _, th in ipairs(GameConfig.UIThemes or {}) do
				addCosmeticCard("UITheme", th, ownedThemesMap[th.Id] == true, equippedThemeId == th.Id, th.Accent)
			end
		end
		return
	end

	grid.CellSize = UDim2.fromOffset(224, 128)

	for _, wid in ipairs(ALL_WEAPON_IDS) do
		local cfg = GameConfig.Weapons[wid]
		if not cfg then continue end
		local owned = (ownedWeaponsMap[wid] == true)
		local equipped = (activeWeaponId == wid)
		local accent = cfg.AccentColor or Color3.fromRGB(168, 178, 192)

		local card = Instance.new("Frame")
		card.Name = "Arsenal_" .. wid
		card.BackgroundColor3 = owned and Color3.fromRGB(26, 30, 38) or Color3.fromRGB(18, 20, 26)
		card.BorderSizePixel = 0
		card.Parent = scroll
		addCorner(card, 7)
		addStroke(card, equipped and Color3.fromRGB(255, 255, 255) or (owned and accent or Color3.fromRGB(48, 52, 60)), equipped and 2 or 1.2, owned and 0.15 or 0.5)

		local vp = WeaponIconFactory.CreateIcon(wid, card, UDim2.fromOffset(96, 54), UDim2.new(0, 8, 0, 8), equippedSkinId)
		vp.ImageTransparency = owned and 0 or 0.65

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.new(0, 108, 0, 10)
		nameLbl.Size = UDim2.new(1, -114, 0, 32)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.GothamBlack
		nameLbl.Text = cfg.Name
		nameLbl.TextColor3 = owned and accent or Color3.fromRGB(128, 134, 144)
		nameLbl.TextSize = 12
		nameLbl.TextWrapped = true
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.Parent = card

		local statsLbl = Instance.new("TextLabel")
		statsLbl.Position = UDim2.new(0, 10, 0, 68)
		statsLbl.Size = UDim2.new(1, -20, 0, 22)
		statsLbl.BackgroundTransparency = 1
		statsLbl.Font = Enum.Font.SourceSansSemibold
		statsLbl.Text = string.format("DMG %d  •  MAG %d  •  %s", cfg.Damage, cfg.MagSize, cfg.BlackMarketOnly and "MYTHICAL" or (cfg.LootOnly and "TOWN" or "ARMORY"))
		statsLbl.TextColor3 = Color3.fromRGB(178, 186, 198)
		statsLbl.TextSize = 12
		statsLbl.TextXAlignment = Enum.TextXAlignment.Left
		statsLbl.Parent = card

		local btn = Instance.new("TextButton")
		btn.Position = UDim2.new(0, 10, 1, -30)
		btn.Size = UDim2.new(1, -20, 0, 22)
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.GothamBold
		btn.TextSize = 11
		btn.Parent = card
		addCorner(btn, 5)
		if equipped then
			btn.Text = "EQUIPPED"
			btn.BackgroundColor3 = Color3.fromRGB(54, 62, 74)
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		elseif owned then
			btn.Text = "EQUIP"
			btn.BackgroundColor3 = Color3.fromRGB(0, 168, 98)
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			btn.MouseButton1Click:Connect(function()
				equipWeaponRemote:FireServer(wid)
			end)
		else
			btn.Text = cfg.BlackMarketOnly and ("BLACK MARKET (" .. tostring(cfg.BlackCoinPrice or 50) .. " BC)") or (cfg.LootOnly and "SCAVENGE TOWN (W5+)" or ("SHOP ($" .. tostring(cfg.Price) .. ")"))
			btn.BackgroundColor3 = Color3.fromRGB(36, 40, 48)
			btn.TextColor3 = Color3.fromRGB(142, 148, 160)
		end
	end
end

localPlayer:GetAttributeChangedSignal("LoadoutOpen"):Connect(function()
	local isOpen = (localPlayer:GetAttribute("LoadoutOpen") == true)
	if isOpen then
		localPlayer:SetAttribute("ShopOpen", false)
		localPlayer:SetAttribute("BlackMarketOpen", false)
		localPlayer:SetAttribute("DefenseUIOpen", false)
		localPlayer:SetAttribute("ZombieCodexOpen", false)
		localPlayer:SetAttribute("RewardsHubOpen", false)
		local reqTab = localPlayer:GetAttribute("LoadoutTab")
		if reqTab == "Contracts" or reqTab == "Skins" or reqTab == "Arsenal" then
			activeTab = reqTab
		end
	end
	modal.Visible = isOpen
	if isOpen then
		renderLoadout()
	end
end)

UserInputService.InputBegan:Connect(function(input, gp)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.I then
		if localPlayer:GetAttribute("UpgradeDraftOpen") == true then return end
		local isOpen = (localPlayer:GetAttribute("LoadoutOpen") == true)
		localPlayer:SetAttribute("LoadoutOpen", not isOpen)
	elseif input.KeyCode == Enum.KeyCode.Escape and modal.Visible then
		localPlayer:SetAttribute("LoadoutOpen", false)
	end
end)

playerStateRemote.OnClientEvent:Connect(function(st)
	if typeof(st) ~= "table" then return end
	if typeof(st.ActiveWeapon) == "string" then
		activeWeaponId = st.ActiveWeapon
	end
	if typeof(st.OwnedWeapons) == "table" then
		table.clear(ownedWeaponsMap)
		for _, id in ipairs(st.OwnedWeapons) do
			ownedWeaponsMap[id] = true
		end
	end
	if typeof(st.BlackCoins) == "number" then
		profileState.BlackCoins = st.BlackCoins
	end
	if modal.Visible then
		renderLoadout()
	end
end)

tabArsenalBtn.MouseButton1Click:Connect(function()
	activeTab = "Arsenal"
	renderLoadout()
end)
tabContractsBtn.MouseButton1Click:Connect(function()
	activeTab = "Contracts"
	renderLoadout()
end)
tabSkinsBtn.MouseButton1Click:Connect(function()
	activeTab = "Skins"
	renderLoadout()
end)
filterAllBtn.MouseButton1Click:Connect(function()
	skinsFilter = "All"
	renderLoadout()
end)
filterWeaponsBtn.MouseButton1Click:Connect(function()
	skinsFilter = "Weapons"
	renderLoadout()
end)
filterThemesBtn.MouseButton1Click:Connect(function()
	skinsFilter = "Themes"
	renderLoadout()
end)

local function applyLoadoutTheme(themeId: string)
	local t = TacticalUIKit.GetTheme(themeId)
	loadoutChassis:ApplyTheme(t)
	titleLbl.TextColor3 = t.Accent
	statsBar.BackgroundColor3 = t.SurfaceDark
	scroll.BackgroundColor3 = t.SurfaceDark
	skinsStage.BackgroundColor3 = t.SurfaceDark
	stageStroke.Color = t.Border
end

cosmeticRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then return end
	if typeof(payload.OwnedSkins) == "table" then
		table.clear(ownedSkinsMap)
		for _, sid in ipairs(payload.OwnedSkins) do ownedSkinsMap[sid] = true end
	end
	if typeof(payload.EquippedSkin) == "string" then equippedSkinId = payload.EquippedSkin end
	if typeof(payload.OwnedThemes) == "table" then
		table.clear(ownedThemesMap)
		for _, tid in ipairs(payload.OwnedThemes) do ownedThemesMap[tid] = true end
	end
	if typeof(payload.EquippedTheme) == "string" then
		equippedThemeId = payload.EquippedTheme
		applyLoadoutTheme(equippedThemeId)
	end
	if modal.Visible then renderLoadout() end
end)

localPlayer:GetAttributeChangedSignal("EquippedUITheme"):Connect(function()
	local tid = localPlayer:GetAttribute("EquippedUITheme")
	if typeof(tid) == "string" and tid ~= "" then applyLoadoutTheme(tid) end
end)
local initInvTheme = localPlayer:GetAttribute("EquippedUITheme")
if typeof(initInvTheme) == "string" and initInvTheme ~= "" then
	applyLoadoutTheme(initInvTheme)
else
	applyLoadoutTheme("EmeraldArcade")
end

profileRemote.OnClientEvent:Connect(function(prof)
	if typeof(prof) ~= "table" then return end
	profileState = prof
	if modal.Visible then
		renderLoadout()
	end
end)

contractRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" or typeof(payload.Contracts) ~= "table" then
		return
	end
	contractsList = payload.Contracts
	updateTabVisuals()
	if modal.Visible and activeTab == "Contracts" then
		renderLoadout()
	end
end)

