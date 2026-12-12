--!strict
-- IconArtFactory.luau
-- 100% Native Roblox 3D ViewportFrame & Rhos-style Chunky Outlined 2D Icon Factory.
-- Builds:
--   * All 7 iconic Left-Dock 3D emblems (Guns, Store, Gears, Tasks, Zombies, Rewards, Inventory)
--   * All 20 Zombie & Boss 3D portrait heads for the Zombie Codex & Boss Splash cards
--   * Crisp thick-black-outlined Rhos-style 2D icons (Coin, BlackCoin, Heart, Shield, Plus, Star, Crown, Trophy, Gift, Skull, Ammo, Cash)
-- Zero external AI images/textures — 100% native Roblox geometry, materials, and UI primitives.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local IconArtFactory = {}

local BLACK_INK = Color3.fromRGB(12, 14, 18)
local ZOMBIE_FACE_DECAL = "rbxassetid://7074882"

local function makePart(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, parent: Instance, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	if shape then
		p.Shape = shape
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function makeViewportBase(parent: Instance, size: UDim2?, pos: UDim2?, zIndex: number?): (ViewportFrame, WorldModel, Camera)
	local vp = Instance.new("ViewportFrame")
	vp.Name = "Icon3DViewport"
	vp.Size = size or UDim2.fromScale(1, 1)
	vp.Position = pos or UDim2.fromScale(0, 0)
	vp.BackgroundTransparency = 1
	vp.BorderSizePixel = 0
	vp.Ambient = Color3.fromRGB(224, 232, 240)
	vp.LightColor = Color3.fromRGB(255, 252, 244)
	vp.LightDirection = Vector3.new(-0.45, -0.75, -0.55)
	vp.ZIndex = zIndex or 6
	vp.Parent = parent

	local wm = Instance.new("WorldModel")
	wm.Parent = vp

	local cam = Instance.new("Camera")
	cam.FieldOfView = 34
	cam.Parent = vp
	vp.CurrentCamera = cam

	return vp, wm, cam
end

-- =========================================================================
-- 1. LEFT-DOCK 3D ICONS (Matching all 7 Checkered Action Dock Icons)
-- =========================================================================
function IconArtFactory.CreateDockIcon(kind: string, parent: Instance, zIndex: number?): ViewportFrame
	local vp, wm, cam = makeViewportBase(
		parent,
		UDim2.new(1, -6, 1, -10),
		UDim2.new(0, 3, 0, 2),
		zIndex or 6
	)
	local model = Instance.new("Model")
	model.Name = "DockIcon_" .. kind
	model.Parent = wm

	if kind == "Guns" then
		-- Iconic chunky 3D tilted tactical Pistol (dark steel slide, angled grip, trigger guard)
		local slideCol = Color3.fromRGB(92, 102, 118)
		local bodyCol = Color3.fromRGB(58, 66, 78)
		local darkCol = Color3.fromRGB(26, 30, 38)
		local rootCF = CFrame.Angles(0, 0, math.rad(22))
		makePart(Vector3.new(2.35, 0.62, 0.48), rootCF * CFrame.new(0.05, 0.42, 0), slideCol, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(2.20, 0.24, 0.44), rootCF * CFrame.new(0.02, 0.08, 0), bodyCol, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.68, 1.15, 0.42), rootCF * CFrame.new(-0.76, -0.45, 0) * CFrame.Angles(0, 0, math.rad(-16)), bodyCol, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.54, 0.92, 0.46), rootCF * CFrame.new(-0.76, -0.45, 0) * CFrame.Angles(0, 0, math.rad(-16)), darkCol, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.55, 0.14, 0.24), rootCF * CFrame.new(-0.18, -0.22, 0), darkCol, Enum.Material.Metal, model)
		makePart(Vector3.new(0.14, 0.26, 0.20), rootCF * CFrame.new(0.08, -0.10, 0), darkCol, Enum.Material.Metal, model)
		makePart(Vector3.new(0.26, 0.26, 0.28), rootCF * CFrame.new(1.24, 0.44, 0), darkCol, Enum.Material.Metal, model)
		makePart(Vector3.new(0.24, 0.16, 0.16), rootCF * CFrame.new(1.06, 0.76, 0), Color3.fromRGB(220, 232, 245), Enum.Material.SmoothPlastic, model)
		cam.CFrame = CFrame.lookAt(Vector3.new(0.15, 0.28, 4.55), Vector3.new(0.0, 0.05, 0))
	elseif kind == "Store" then
		-- Bright Red 3D Shopping Basket with Light-Blue Handle
		local redMain = Color3.fromRGB(242, 46, 68)
		local redDark = Color3.fromRGB(182, 22, 42)
		local redInner = Color3.fromRGB(132, 16, 30)
		local handleBlue = Color3.fromRGB(136, 198, 245)
		local rot = CFrame.Angles(math.rad(-18), math.rad(34), math.rad(6))
		-- Tapered basket body (base + mid + flared lip)
		makePart(Vector3.new(1.55, 0.42, 1.10), rot * CFrame.new(0, -0.52, 0), redDark, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(1.85, 0.56, 1.32), rot * CFrame.new(0, -0.08, 0), redMain, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(2.12, 0.28, 1.54), rot * CFrame.new(0, 0.28, 0), Color3.fromRGB(255, 76, 94), Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(1.74, 0.14, 1.18), rot * CFrame.new(0, 0.36, 0), redInner, Enum.Material.SmoothPlastic, model)
		-- Basket ribs
		for _, rx in ipairs({ -0.62, -0.22, 0.22, 0.62 }) do
			makePart(Vector3.new(0.12, 0.50, 1.38), rot * CFrame.new(rx, -0.10, 0), redDark, Enum.Material.SmoothPlastic, model)
		end
		-- Iconic sky-blue handle arched on top
		makePart(Vector3.new(0.24, 0.92, 0.24), rot * CFrame.new(-0.78, 0.72, 0), handleBlue, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.24, 0.92, 0.24), rot * CFrame.new(0.78, 0.72, 0), handleBlue, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(1.80, 0.26, 0.26), rot * CFrame.new(0, 1.12, 0), handleBlue, Enum.Material.SmoothPlastic, model)
		cam.CFrame = CFrame.lookAt(Vector3.new(0, 0.92, 4.75), Vector3.new(0, 0.14, 0))
	elseif kind == "Gears" then
		-- Wooden X-Frame Barbed-Wire Barricade (matches Gears icon!)
		local wood = Color3.fromRGB(186, 114, 46)
		local woodDark = Color3.fromRGB(134, 78, 28)
		local wireCol = Color3.fromRGB(216, 224, 236)
		local rot = CFrame.Angles(math.rad(-8), math.rad(22), 0)
		-- Left & Right wooden X-legs
		for _, lx in ipairs({ -0.88, 0.88 }) do
			makePart(Vector3.new(0.26, 2.05, 0.26), rot * CFrame.new(lx, -0.05, 0) * CFrame.Angles(math.rad(28), 0, 0), wood, Enum.Material.WoodPlanks, model)
			makePart(Vector3.new(0.26, 2.05, 0.26), rot * CFrame.new(lx, -0.05, 0) * CFrame.Angles(math.rad(-28), 0, 0), woodDark, Enum.Material.WoodPlanks, model)
		end
		-- Main horizontal timber log
		makePart(Vector3.new(2.45, 0.34, 0.34), rot * CFrame.new(0, 0.08, 0), wood, Enum.Material.WoodPlanks, model)
		makePart(Vector3.new(2.35, 0.24, 0.24), rot * CFrame.new(0, -0.52, 0.36), woodDark, Enum.Material.WoodPlanks, model)
		-- Coiled silver barbed wire loops wrapped across timber
		for i = -2, 2 do
			local cx = i * 0.40
			for seg = 0, 7 do
				local a = (seg / 8) * math.pi * 2
				local r = 0.62
				local pCF = rot * CFrame.new(cx + math.sin(a) * 0.12, 0.14 + math.cos(a) * r, math.sin(a) * r)
				makePart(Vector3.new(0.11, 0.14, 0.14), pCF, wireCol, Enum.Material.Metal, model)
			end
		end
		cam.CFrame = CFrame.lookAt(Vector3.new(0, 0.42, 4.95), Vector3.new(0, 0.02, 0))
	elseif kind == "Tasks" then
		-- Rolled Bandage / Task Scroll with vivid Red Wrap Band (matches Tasks icon!)
		local cloth = Color3.fromRGB(246, 198, 146)
		local clothShade = Color3.fromRGB(214, 152, 98)
		local bandRed = Color3.fromRGB(238, 42, 58)
		local rot = CFrame.Angles(0, math.rad(-14), math.rad(38))
		makePart(Vector3.new(2.35, 0.92, 0.92), rot, cloth, Enum.Material.SmoothPlastic, model, Enum.PartType.Cylinder)
		makePart(Vector3.new(0.66, 1.00, 1.00), rot * CFrame.new(0, 0, 0), bandRed, Enum.Material.SmoothPlastic, model, Enum.PartType.Cylinder)
		-- Flared scroll end tips
		makePart(Vector3.new(0.22, 1.02, 1.02), rot * CFrame.new(-1.12, 0, 0), clothShade, Enum.Material.SmoothPlastic, model, Enum.PartType.Cylinder)
		makePart(Vector3.new(0.22, 1.02, 1.02), rot * CFrame.new(1.12, 0, 0), clothShade, Enum.Material.SmoothPlastic, model, Enum.PartType.Cylinder)
		-- Red ribbon tail accent
		makePart(Vector3.new(0.32, 0.18, 0.56), rot * CFrame.new(0.20, -0.42, 0.34) * CFrame.Angles(0, 0, math.rad(-25)), Color3.fromRGB(204, 24, 38), Enum.Material.SmoothPlastic, model)
		cam.CFrame = CFrame.lookAt(Vector3.new(0, 0.15, 4.45), Vector3.new(0, 0, 0))
	elseif kind == "Zombies" then
		-- Iconic Vibrant Emerald-Green Roblox Zombie Head with Official Face Decal!
		local head = makePart(Vector3.new(1.88, 1.88, 1.88), CFrame.new(0, 0.05, 0), Color3.fromRGB(48, 220, 74), Enum.Material.SmoothPlastic, model)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Head
		mesh.Scale = Vector3.new(1.16, 1.16, 1.16)
		mesh.Parent = head
		local decal = Instance.new("Decal")
		decal.Face = Enum.NormalId.Front
		decal.Texture = ZOMBIE_FACE_DECAL
		decal.Parent = head
		cam.CFrame = CFrame.lookAt(Vector3.new(0, 0.12, -3.75), Vector3.new(0, 0.05, 0))
	elseif kind == "Rewards" then
		-- Vibrant Red/Magenta Gift Box with Golden-Yellow Ribbons & Top Bow!
		local boxRed = Color3.fromRGB(242, 34, 72)
		local lidRed = Color3.fromRGB(255, 58, 94)
		local gold = Color3.fromRGB(255, 208, 38)
		local goldHi = Color3.fromRGB(255, 232, 92)
		local rot = CFrame.Angles(math.rad(-14), math.rad(42), 0)
		makePart(Vector3.new(1.62, 1.44, 1.62), rot * CFrame.new(0, -0.22, 0), boxRed, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(1.82, 0.38, 1.82), rot * CFrame.new(0, 0.56, 0), lidRed, Enum.Material.SmoothPlastic, model)
		-- Vertical ribbons wrapping all 4 sides
		makePart(Vector3.new(0.36, 1.86, 1.86), rot * CFrame.new(0, -0.08, 0), gold, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(1.86, 1.86, 0.36), rot * CFrame.new(0, -0.08, 0), gold, Enum.Material.SmoothPlastic, model)
		-- Fluffy twin ribbon bow loops on top
		makePart(Vector3.new(0.76, 0.52, 0.42), rot * CFrame.new(-0.44, 0.96, 0) * CFrame.Angles(0, 0, math.rad(28)), goldHi, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.76, 0.52, 0.42), rot * CFrame.new(0.44, 0.96, 0) * CFrame.Angles(0, 0, math.rad(-28)), goldHi, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.38, 0.40, 0.46), rot * CFrame.new(0, 0.92, 0), gold, Enum.Material.SmoothPlastic, model)
		cam.CFrame = CFrame.lookAt(Vector3.new(0, 0.85, 4.95), Vector3.new(0, 0.14, 0))
	else
		-- "Inventory": Isometric Bright Orange Cardboard/Supply Crate!
		local crateTop = Color3.fromRGB(255, 174, 96)
		local crateSide = Color3.fromRGB(246, 134, 52)
		local crateTape = Color3.fromRGB(255, 224, 174)
		local rot = CFrame.Angles(math.rad(-22), math.rad(40), 0)
		makePart(Vector3.new(1.82, 1.66, 1.82), rot * CFrame.new(0, -0.04, 0), crateSide, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(1.84, 0.16, 1.84), rot * CFrame.new(0, 0.78, 0), crateTop, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.36, 0.22, 1.86), rot * CFrame.new(0, 0.78, 0), crateTape, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.36, 0.48, 0.08), rot * CFrame.new(0, 0.56, 0.91), crateTape, Enum.Material.SmoothPlastic, model)
		cam.CFrame = CFrame.lookAt(Vector3.new(0, 0.78, 4.70), Vector3.new(0, 0.02, 0))
	end

	return vp
end

-- =========================================================================
-- 2. 3D ZOMBIE & BOSS PORTRAIT HEADS (All 20 Archetypes for Zombie Codex & Boss Splash!)
-- =========================================================================
function IconArtFactory.CreateZombieHead(zombieType: string, parent: Instance, zIndex: number?): ViewportFrame
	local vp, wm, cam = makeViewportBase(parent, UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), zIndex or 8)
	local cfg = GameConfig.Zombies[zombieType] or GameConfig.Zombies.Walker
	local skinCol = (cfg.SkinPalette and cfg.SkinPalette[1]) or cfg.SkinColor or Color3.fromRGB(78, 172, 86)
	local eyeCol = cfg.EyeColor or Color3.fromRGB(255, 58, 58)
	local accent = cfg.AccentColor or Color3.fromRGB(255, 180, 62)
	local isBoss = cfg.IsBoss == true

	local model = Instance.new("Model")
	model.Name = "ZombiePortrait_" .. zombieType
	model.Parent = wm

	local rot = CFrame.Angles(math.rad(-6), math.rad(16), 0)
	local head = makePart(Vector3.new(1.80, 1.80, 1.80), rot, skinCol, Enum.Material.SmoothPlastic, model)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Head
	mesh.Scale = Vector3.new(1.18, 1.18, 1.18)
	mesh.Parent = head

	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Front
	decal.Texture = ZOMBIE_FACE_DECAL
	decal.Parent = head

	-- Glowing expressive eyes matching archetype
	makePart(Vector3.new(0.28, 0.20, 0.16), rot * CFrame.new(-0.34, 0.22, -0.88), eyeCol, Enum.Material.Neon, model)
	makePart(Vector3.new(0.28, 0.20, 0.16), rot * CFrame.new(0.34, 0.22, -0.88), eyeCol, Enum.Material.Neon, model)

	-- Shoulder collar hint for silhouette richness
	local shirtCol = (cfg.ShirtPalette and cfg.ShirtPalette[1]) or cfg.ShirtColor or Color3.fromRGB(64, 70, 78)
	makePart(Vector3.new(2.25, 0.66, 1.25), rot * CFrame.new(0, -1.18, 0.08), shirtCol, Enum.Material.SmoothPlastic, model)

	-- Distinctive 3D archetype headgear / mutation traits!
	if isBoss then
		-- Menacing Boss Crown / Horns / Energy Crest
		makePart(Vector3.new(2.04, 0.36, 2.04), rot * CFrame.new(0, 0.82, 0), Color3.fromRGB(32, 34, 42), Enum.Material.Metal, model)
		makePart(Vector3.new(0.30, 0.92, 0.30), rot * CFrame.new(-0.88, 1.18, -0.25) * CFrame.Angles(0, 0, math.rad(22)), accent, Enum.Material.Neon, model)
		makePart(Vector3.new(0.30, 0.92, 0.30), rot * CFrame.new(0.88, 1.18, -0.25) * CFrame.Angles(0, 0, math.rad(-22)), accent, Enum.Material.Neon, model)
		makePart(Vector3.new(0.42, 0.62, 0.28), rot * CFrame.new(0, 1.12, -0.78), accent, Enum.Material.Neon, model)
	elseif zombieType == "Strong" or zombieType == "Brute" or zombieType == "Elite" then
		-- Tactical Combat Helmet & Visor
		makePart(Vector3.new(2.04, 0.72, 2.06), rot * CFrame.new(0, 0.68, 0.06), Color3.fromRGB(48, 56, 66), Enum.Material.Metal, model)
		makePart(Vector3.new(1.72, 0.34, 0.28), rot * CFrame.new(0, 0.26, -0.96), accent, Enum.Material.Neon, model)
	elseif zombieType == "Explosive" or zombieType == "PyroJuggernaut" then
		-- Volatile glowing blisters / furnace vents
		makePart(Vector3.new(0.64, 0.64, 0.64), rot * CFrame.new(0.76, 0.56, -0.35), Color3.fromRGB(255, 112, 32), Enum.Material.Neon, model, Enum.PartType.Ball)
		makePart(Vector3.new(0.52, 0.52, 0.52), rot * CFrame.new(-0.78, 0.38, -0.25), Color3.fromRGB(255, 174, 42), Enum.Material.Neon, model, Enum.PartType.Ball)
	elseif zombieType == "Toxic" then
		-- Yellow Hazmat hood & green chemical breather canister
		makePart(Vector3.new(2.02, 0.74, 2.02), rot * CFrame.new(0, 0.64, 0.06), Color3.fromRGB(224, 194, 42), Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.76, 0.44, 0.52), rot * CFrame.new(0, -0.36, -0.98), Color3.fromRGB(98, 255, 76), Enum.Material.Neon, model)
	elseif zombieType == "FrostStalker" then
		-- Crystalline Ice Spikes sprouting from skull
		makePart(Vector3.new(0.30, 0.88, 0.30), rot * CFrame.new(-0.52, 1.08, 0) * CFrame.Angles(0, 0, math.rad(18)), Color3.fromRGB(132, 240, 255), Enum.Material.Neon, model)
		makePart(Vector3.new(0.28, 0.96, 0.28), rot * CFrame.new(0.32, 1.12, -0.15) * CFrame.Angles(0, 0, math.rad(-14)), Color3.fromRGB(168, 248, 255), Enum.Material.Neon, model)
	elseif zombieType == "VoidWraith" or zombieType == "AetherSentinel" then
		-- Floating Rift Halo Ring behind head
		makePart(Vector3.new(2.20, 0.22, 0.22), rot * CFrame.new(0, 1.06, 0.25), accent, Enum.Material.Neon, model)
		makePart(Vector3.new(0.24, 0.74, 0.24), rot * CFrame.new(-1.02, 0.52, 0.20), accent, Enum.Material.Neon, model)
		makePart(Vector3.new(0.24, 0.74, 0.24), rot * CFrame.new(1.02, 0.52, 0.20), accent, Enum.Material.Neon, model)
	elseif zombieType == "Mutant" then
		-- Asymmetric bone spikes
		makePart(Vector3.new(0.32, 0.82, 0.32), rot * CFrame.new(0.68, 0.92, -0.1) * CFrame.Angles(0, 0, math.rad(-32)), Color3.fromRGB(235, 222, 186), Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.26, 0.64, 0.26), rot * CFrame.new(-0.76, 0.82, 0.1) * CFrame.Angles(0, 0, math.rad(28)), Color3.fromRGB(235, 222, 186), Enum.Material.SmoothPlastic, model)
	elseif zombieType == "Runner" then
		-- Red sporty sweatband
		makePart(Vector3.new(1.94, 0.28, 1.94), rot * CFrame.new(0, 0.54, 0), Color3.fromRGB(235, 52, 62), Enum.Material.Fabric, model)
	end

	cam.CFrame = CFrame.lookAt(Vector3.new(0.12, 0.24, -4.35), Vector3.new(0, 0.08, 0))
	return vp
end

-- =========================================================================
-- 3. RHOS-STYLE CHUNKY THICK-BLACK-OUTLINED 2D ICONS (Crisp at any size!)
-- =========================================================================
local function addInkStroke(inst: GuiObject, thickness: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = BLACK_INK
	s.Thickness = thickness or 2.4
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Parent = inst
	return s
end

local function addGlossDot(parent: GuiObject, pos: UDim2, size: UDim2, z: number)
	local g = Instance.new("Frame")
	g.Position = pos
	g.Size = size
	g.BackgroundColor3 = Color3.new(1, 1, 1)
	g.BackgroundTransparency = 0.52
	g.BorderSizePixel = 0
	g.ZIndex = z
	g.Parent = parent
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = g
end

function IconArtFactory.CreateVectorIcon(kind: string, parent: Instance, sizePx: number?, zIndex: number?): Frame
	local px = sizePx or 26
	local z = zIndex or 10

	local root = Instance.new("Frame")
	root.Name = "RhosIcon_" .. kind
	root.Size = UDim2.fromOffset(px, px)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.ZIndex = z
	root.Parent = parent

	if kind == "Coin" or kind == "Cash" then
		-- Rhos-style chunky gold coin with thick black rim & inner ring!
		local coin = Instance.new("Frame")
		coin.AnchorPoint = Vector2.new(0.5, 0.5)
		coin.Position = UDim2.fromScale(0.5, 0.5)
		coin.Size = UDim2.new(0.88, 0, 0.88, 0)
		coin.BackgroundColor3 = Color3.fromRGB(255, 206, 36)
		coin.BorderSizePixel = 0
		coin.ZIndex = z + 1
		coin.Parent = root
		local cc = Instance.new("UICorner")
		cc.CornerRadius = UDim.new(1, 0)
		cc.Parent = coin
		addInkStroke(coin, 2.4)

		local inner = Instance.new("Frame")
		inner.AnchorPoint = Vector2.new(0.5, 0.5)
		inner.Position = UDim2.fromScale(0.5, 0.52)
		inner.Size = UDim2.fromScale(0.68, 0.68)
		inner.BackgroundColor3 = Color3.fromRGB(242, 162, 18)
		inner.BorderSizePixel = 0
		inner.ZIndex = z + 2
		inner.Parent = coin
		local ic = Instance.new("UICorner")
		ic.CornerRadius = UDim.new(1, 0)
		ic.Parent = inner

		local sym = Instance.new("TextLabel")
		sym.Size = UDim2.fromScale(1, 1)
		sym.BackgroundTransparency = 1
		sym.Font = Enum.Font.FredokaOne
		sym.Text = "$"
		sym.TextColor3 = Color3.fromRGB(255, 246, 178)
		sym.TextScaled = true
		sym.ZIndex = z + 3
		sym.Parent = coin
		local ts = Instance.new("UIStroke")
		ts.Color = Color3.fromRGB(132, 74, 8)
		ts.Thickness = 1.6
		ts.Parent = sym

		addGlossDot(coin, UDim2.fromScale(0.18, 0.14), UDim2.fromScale(0.28, 0.18), z + 4)
	elseif kind == "BlackCoin" or kind == "Gem" then
		-- Rhos-style vibrant purple/magenta faceted diamond gem!
		local gem = Instance.new("Frame")
		gem.AnchorPoint = Vector2.new(0.5, 0.5)
		gem.Position = UDim2.fromScale(0.5, 0.5)
		gem.Size = UDim2.fromScale(0.68, 0.68)
		gem.Rotation = 45
		gem.BackgroundColor3 = Color3.fromRGB(192, 62, 255)
		gem.BorderSizePixel = 0
		gem.ZIndex = z + 1
		gem.Parent = root
		local gc = Instance.new("UICorner")
		gc.CornerRadius = UDim.new(0, 3)
		gc.Parent = gem
		addInkStroke(gem, 2.4)

		local facet = Instance.new("Frame")
		facet.AnchorPoint = Vector2.new(0.5, 0.5)
		facet.Position = UDim2.fromScale(0.42, 0.42)
		facet.Size = UDim2.fromScale(0.52, 0.52)
		facet.BackgroundColor3 = Color3.fromRGB(238, 166, 255)
		facet.BorderSizePixel = 0
		facet.ZIndex = z + 2
		facet.Parent = gem
		local fc = Instance.new("UICorner")
		fc.CornerRadius = UDim.new(0, 2)
		fc.Parent = facet
	elseif kind == "Plus" then
		-- Chunky Upgrade '+' icon (like Image 4!)
		local hBar = Instance.new("Frame")
		hBar.AnchorPoint = Vector2.new(0.5, 0.5)
		hBar.Position = UDim2.fromScale(0.5, 0.5)
		hBar.Size = UDim2.fromScale(0.84, 0.30)
		hBar.BackgroundColor3 = Color3.fromRGB(232, 240, 248)
		hBar.BorderSizePixel = 0
		hBar.ZIndex = z + 2
		hBar.Parent = root
		local hc = Instance.new("UICorner")
		hc.CornerRadius = UDim.new(0, 3)
		hc.Parent = hBar
		addInkStroke(hBar, 2.2)

		local vBar = Instance.new("Frame")
		vBar.AnchorPoint = Vector2.new(0.5, 0.5)
		vBar.Position = UDim2.fromScale(0.5, 0.5)
		vBar.Size = UDim2.fromScale(0.30, 0.84)
		vBar.BackgroundColor3 = Color3.fromRGB(232, 240, 248)
		vBar.BorderSizePixel = 0
		vBar.ZIndex = z + 3
		vBar.Parent = root
		local vc = Instance.new("UICorner")
		vc.CornerRadius = UDim.new(0, 3)
		vc.Parent = vBar
		addInkStroke(vBar, 2.2)

		-- Seamless inner core so stroke doesn't cross center
		local core = Instance.new("Frame")
		core.AnchorPoint = Vector2.new(0.5, 0.5)
		core.Position = UDim2.fromScale(0.5, 0.5)
		core.Size = UDim2.fromScale(0.72, 0.22)
		core.BackgroundColor3 = Color3.fromRGB(244, 248, 255)
		core.BorderSizePixel = 0
		core.ZIndex = z + 4
		core.Parent = root
	elseif kind == "Heart" then
		-- Chunky crimson Rhos-style Heart badge!
		local bg = Instance.new("Frame")
		bg.AnchorPoint = Vector2.new(0.5, 0.5)
		bg.Position = UDim2.fromScale(0.5, 0.5)
		bg.Size = UDim2.fromScale(0.88, 0.88)
		bg.BackgroundColor3 = Color3.fromRGB(242, 42, 72)
		bg.BorderSizePixel = 0
		bg.ZIndex = z + 1
		bg.Parent = root
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(1, 0)
		bc.Parent = bg
		addInkStroke(bg, 2.3)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.FredokaOne
		lbl.Text = "+"
		lbl.TextColor3 = Color3.new(1, 1, 1)
		lbl.TextScaled = true
		lbl.ZIndex = z + 2
		lbl.Parent = bg
		local ls = Instance.new("UIStroke")
		ls.Color = Color3.fromRGB(128, 14, 28)
		ls.Thickness = 1.8
		ls.Parent = lbl
		addGlossDot(bg, UDim2.fromScale(0.18, 0.12), UDim2.fromScale(0.28, 0.16), z + 3)
	elseif kind == "Shield" then
		local sh = Instance.new("Frame")
		sh.AnchorPoint = Vector2.new(0.5, 0.5)
		sh.Position = UDim2.fromScale(0.5, 0.5)
		sh.Size = UDim2.fromScale(0.82, 0.90)
		sh.BackgroundColor3 = Color3.fromRGB(56, 168, 255)
		sh.BorderSizePixel = 0
		sh.ZIndex = z + 1
		sh.Parent = root
		local sc = Instance.new("UICorner")
		sc.CornerRadius = UDim.new(0, 7)
		sc.Parent = sh
		addInkStroke(sh, 2.3)
		local inner = Instance.new("Frame")
		inner.AnchorPoint = Vector2.new(0.5, 0.5)
		inner.Position = UDim2.fromScale(0.5, 0.5)
		inner.Size = UDim2.fromScale(0.58, 0.66)
		inner.BackgroundColor3 = Color3.fromRGB(132, 212, 255)
		inner.BorderSizePixel = 0
		inner.ZIndex = z + 2
		inner.Parent = sh
		local ic = Instance.new("UICorner")
		ic.CornerRadius = UDim.new(0, 4)
		ic.Parent = inner
		addGlossDot(sh, UDim2.fromScale(0.16, 0.12), UDim2.fromScale(0.32, 0.16), z + 3)
	else
		-- Generic vibrant Rhos-style Star / Trophy / Skull / Crown / Gift / Gear emblem pill
		local glyphMap: { [string]: { bg: Color3, text: string, textCol: Color3 } } = {
			Star = { bg = Color3.fromRGB(255, 206, 36), text = "★", textCol = Color3.fromRGB(255, 252, 224) },
			Crown = { bg = Color3.fromRGB(255, 194, 28), text = "♛", textCol = Color3.fromRGB(255, 248, 208) },
			Trophy = { bg = Color3.fromRGB(255, 186, 26), text = "1", textCol = Color3.fromRGB(255, 255, 255) },
			Skull = { bg = Color3.fromRGB(232, 236, 244), text = "☠", textCol = Color3.fromRGB(40, 44, 54) },
			Gift = { bg = Color3.fromRGB(242, 42, 82), text = "★", textCol = Color3.fromRGB(255, 226, 62) },
			Gear = { bg = Color3.fromRGB(196, 204, 216), text = "⚙", textCol = Color3.fromRGB(48, 54, 66) },
			Ammo = { bg = Color3.fromRGB(244, 152, 36), text = "⚡", textCol = Color3.fromRGB(255, 250, 212) },
			Check = { bg = Color3.fromRGB(42, 224, 96), text = "✓", textCol = Color3.fromRGB(255, 255, 255) },
		}
		local spec = glyphMap[kind] or glyphMap.Star
		local badge = Instance.new("Frame")
		badge.AnchorPoint = Vector2.new(0.5, 0.5)
		badge.Position = UDim2.fromScale(0.5, 0.5)
		badge.Size = UDim2.fromScale(0.88, 0.88)
		badge.BackgroundColor3 = spec.bg
		badge.BorderSizePixel = 0
		badge.ZIndex = z + 1
		badge.Parent = root
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(0, 7)
		bc.Parent = badge
		addInkStroke(badge, 2.3)

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(0.92, 0.92)
		lbl.AnchorPoint = Vector2.new(0.5, 0.5)
		lbl.Position = UDim2.fromScale(0.5, 0.5)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.FredokaOne
		lbl.Text = spec.text
		lbl.TextColor3 = spec.textCol
		lbl.TextScaled = true
		lbl.ZIndex = z + 2
		lbl.Parent = badge
		local ts = Instance.new("UIStroke")
		ts.Color = BLACK_INK
		ts.Thickness = 1.8
		ts.Parent = lbl
		addGlossDot(badge, UDim2.fromScale(0.16, 0.12), UDim2.fromScale(0.32, 0.16), z + 3)
	end

	return root
end

return IconArtFactory
