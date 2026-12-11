--!strict
-- WeaponIconFactory.luau
-- Builds authentic native Roblox ViewportFrame 3D icons for Backpack slots & Armory Shop cards.
-- Uses real 3D Roblox parts matching the in-game weapons and field gear (zero AI art or external decals).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local WeaponIconFactory = {}

local function makePart(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, parent: Instance): Part
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.Parent = parent
	return p
end

local function findSkinSpec(skinId: string?): any
	if typeof(skinId) ~= "string" or skinId == "" or skinId == "Standard" then
		return nil
	end
	for _, s in ipairs(GameConfig.WeaponSkins or {}) do
		if s.Id == skinId then
			return s
		end
	end
	return nil
end

local function populateWeaponModel(model: Model, weaponId: string, skinId: string?)
	local cfg = GameConfig.Weapons[weaponId] or GameConfig.Weapons.Pistol
	local skin = findSkinSpec(skinId)
	local bodyColor = (skin and skin.BodyColor) or cfg.ModelColor
	local bodyMat = (skin and skin.Material) or Enum.Material.Metal
	local darkMetal = Color3.fromRGB(36, 39, 44)
	local gripColor = Color3.fromRGB(48, 52, 58)
	local woodColor = Color3.fromRGB(116, 78, 48)
	local accentColor = (skin and skin.AccentColor) or cfg.AccentColor
	local accentMat = (skin and skin.TrimMaterial) or Enum.Material.Neon

	if weaponId == "Pistol" then
		makePart(Vector3.new(0.28, 0.36, 1.25), CFrame.new(0, 0.25, -0.1), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.24, 0.62, 0.34), CFrame.new(0, -0.18, 0.32) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.16, 0.16, 0.42), CFrame.new(0, 0.28, -0.82), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.30, 0.08, 0.78), CFrame.new(0, 0.38, -0.06), accentColor, accentMat, model)
		makePart(Vector3.new(0.14, 0.18, 0.30), CFrame.new(0, 0.02, 0.02), darkMetal, Enum.Material.Metal, model)
	elseif weaponId == "SMG" then
		makePart(Vector3.new(0.32, 0.40, 1.55), CFrame.new(0, 0.18, 0), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.24, 0.56, 0.30), CFrame.new(0, -0.22, 0.46) * CFrame.Angles(math.rad(12), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.20, 0.72, 0.26), CFrame.new(0, -0.34, -0.22) * CFrame.Angles(math.rad(14), 0, 0), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.20, 0.42, 0.22), CFrame.new(0, -0.20, -0.58), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.16, 0.16, 0.62), CFrame.new(0, 0.22, -1.04), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.20, 0.30, 0.68), CFrame.new(0, 0.14, 1.08), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.34, 0.08, 1.05), CFrame.new(0, 0.34, 0), accentColor, accentMat, model)
	elseif weaponId == "Shotgun" then
		makePart(Vector3.new(0.30, 0.36, 1.85), CFrame.new(0, 0.12, -0.05), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.24, 0.54, 0.30), CFrame.new(0, -0.22, 0.62) * CFrame.Angles(math.rad(16), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.20, 0.20, 1.20), CFrame.new(0, 0.18, -1.45), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.16, 0.16, 1.08), CFrame.new(0, 0.02, -1.38), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.32, 0.28, 0.80), CFrame.new(0, -0.02, -0.78), woodColor, Enum.Material.WoodPlanks, model)
		makePart(Vector3.new(0.26, 0.44, 0.98), CFrame.new(0, 0.02, 1.28) * CFrame.Angles(math.rad(-8), 0, 0), woodColor, Enum.Material.WoodPlanks, model)
		makePart(Vector3.new(0.32, 0.07, 1.15), CFrame.new(0, 0.27, -0.05), accentColor, accentMat, model)
	elseif weaponId == "Marksman" then
		makePart(Vector3.new(0.30, 0.38, 2.05), CFrame.new(0, 0.14, -0.04), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.24, 0.54, 0.30), CFrame.new(0, -0.24, 0.56) * CFrame.Angles(math.rad(12), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.20, 0.62, 0.34), CFrame.new(0, -0.32, -0.18), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.34, 0.30, 1.05), CFrame.new(0, 0.12, -0.84), Color3.fromRGB(56, 62, 70), Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.14, 0.14, 1.48), CFrame.new(0, 0.18, -1.72), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.22, 0.22, 0.92), CFrame.new(0, 0.46, -0.16), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.24, 0.24, 0.10), CFrame.new(0, 0.46, -0.64), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.24, 0.42, 0.96), CFrame.new(0, 0.08, 1.36), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.32, 0.08, 1.35), CFrame.new(0, 0.32, -0.04), accentColor, accentMat, model)
	elseif weaponId == "VoidReaper" or weaponId == "Thunderstrike" then
		makePart(Vector3.new(0.34, 0.42, 2.05), CFrame.new(0, 0.14, 0), bodyColor, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.38, 0.14, 1.85), CFrame.new(0, 0.38, -0.35), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.26, 0.58, 0.32), CFrame.new(0, -0.26, 0.55) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.36, 0.38, 0.56), CFrame.new(0, -0.24, -0.25), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.22, 0.22, 1.35), CFrame.new(0, 0.18, -1.55), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.26, 0.44, 0.95), CFrame.new(0, 0.08, 1.36), bodyColor, Enum.Material.DiamondPlate, model)
	elseif weaponId == "HellfireMinigun" then
		makePart(Vector3.new(0.54, 0.54, 1.55), CFrame.new(0, 0.10, 0.15), bodyColor, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.68, 0.68, 0.85), CFrame.new(0, -0.45, 0.05), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.42, 0.42, 1.85), CFrame.new(0, 0.12, -1.35), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.50, 0.50, 0.24), CFrame.new(0, 0.12, -1.95), accentColor, Enum.Material.Neon, model)
	elseif weaponId == "ShadowExecutioner" then
		makePart(Vector3.new(0.30, 0.38, 2.25), CFrame.new(0, 0.14, 0), bodyColor, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.18, 0.18, 1.85), CFrame.new(0, 0.18, -1.95), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.24, 0.24, 1.10), CFrame.new(0, 0.46, -0.18), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.26, 0.26, 0.12), CFrame.new(0, 0.46, -0.74), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.26, 0.44, 1.05), CFrame.new(0, 0.08, 1.48), bodyColor, Enum.Material.DiamondPlate, model)
	elseif weaponId == "ApocalypseLauncher" then
		makePart(Vector3.new(0.62, 0.62, 2.65), CFrame.new(0, 0.18, -0.15), bodyColor, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.68, 0.68, 0.36), CFrame.new(0, 0.18, -1.15), accentColor, accentMat, model)
		makePart(Vector3.new(0.26, 0.58, 0.34), CFrame.new(0, -0.34, 0.35), gripColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.22, 0.38, 0.50), CFrame.new(0.32, 0.52, -0.15), Color3.fromRGB(255, 68, 82), Enum.Material.Neon, model)
	elseif weaponId == "KrissVector" then
		-- Iconic forward-swept Kriss Vector tactical PDW housing + angled extended stick mag + holo sight!
		makePart(Vector3.new(0.32, 0.42, 1.48), CFrame.new(0, 0.20, -0.05), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.30, 0.58, 0.52), CFrame.new(0, -0.16, -0.45) * CFrame.Angles(math.rad(-18), 0, 0), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.20, 0.86, 0.24), CFrame.new(0, -0.42, -0.52) * CFrame.Angles(math.rad(-20), 0, 0), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.24, 0.54, 0.30), CFrame.new(0, -0.18, 0.48) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.18, 0.18, 0.68), CFrame.new(0, 0.16, -1.06), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.20, 0.28, 0.72), CFrame.new(0, 0.18, 1.02), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.22, 0.22, 0.38), CFrame.new(0, 0.48, -0.08), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.34, 0.08, 1.15), CFrame.new(0, 0.36, -0.12), accentColor, accentMat, model)
	elseif weaponId == "HyperionRailgun" then
		-- Twin-prong split electromagnetic railcannon with glowing cyan plasma core bridge!
		makePart(Vector3.new(0.38, 0.44, 1.55), CFrame.new(0, 0.14, 0.25), bodyColor, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.16, 0.18, 2.25), CFrame.new(0, 0.30, -1.15), bodyColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.16, 0.18, 2.25), CFrame.new(0, 0.00, -1.15), bodyColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.12, 0.12, 2.10), CFrame.new(0, 0.15, -1.10), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.42, 0.38, 0.55), CFrame.new(0, -0.22, -0.05), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.26, 0.56, 0.32), CFrame.new(0, -0.24, 0.65) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.28, 0.46, 0.96), CFrame.new(0, 0.08, 1.44), darkMetal, Enum.Material.DiamondPlate, model)
	elseif weaponId == "AutoShotgun" then
		makePart(Vector3.new(0.34, 0.40, 1.90), CFrame.new(0, 0.12, -0.05), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.26, 0.54, 0.32), CFrame.new(0, -0.22, 0.62) * CFrame.Angles(math.rad(16), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.26, 0.24, 1.38), CFrame.new(0, 0.20, -1.42), darkMetal, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.18, 0.18, 1.24), CFrame.new(0, 0.00, -1.34), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.32, 0.10, 1.48), CFrame.new(0, 0.44, 0.15), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.36, 0.08, 1.28), CFrame.new(0, 0.30, -0.10), accentColor, accentMat, model)
	elseif weaponId == "HeavyLMG" then
		makePart(Vector3.new(0.42, 0.46, 2.08), CFrame.new(0, 0.16, -0.04), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.56, 0.56, 0.68), CFrame.new(0, -0.36, -0.22), Color3.fromRGB(58, 72, 48), Enum.Material.Metal, model)
		makePart(Vector3.new(0.26, 0.56, 0.32), CFrame.new(0, -0.22, 0.64) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.22, 0.22, 1.52), CFrame.new(0, 0.20, -1.58), darkMetal, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.14, 0.18, 0.72), CFrame.new(0, 0.52, -0.35), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.30, 0.44, 0.96), CFrame.new(0, 0.08, 1.44), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.44, 0.08, 1.40), CFrame.new(0, 0.36, -0.05), accentColor, accentMat, model)
	elseif weaponId == "CryoCannon" then
		makePart(Vector3.new(0.42, 0.46, 1.85), CFrame.new(0, 0.14, 0.05), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.24, 0.24, 1.25), CFrame.new(-0.32, 0.16, -0.25), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.24, 0.24, 1.25), CFrame.new(0.32, 0.16, -0.25), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.34, 0.34, 1.20), CFrame.new(0, 0.14, -1.42), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.44, 0.44, 0.24), CFrame.new(0, 0.14, -1.96), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.26, 0.54, 0.32), CFrame.new(0, -0.26, 0.56) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.Metal, model)
	elseif weaponId == "SolarisLance" then
		makePart(Vector3.new(0.36, 0.44, 2.02), CFrame.new(0, 0.14, 0.08), bodyColor, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.18, 0.18, 2.15), CFrame.new(0, 0.18, -1.52), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.42, 0.42, 0.16), CFrame.new(0, 0.18, -0.85), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.42, 0.42, 0.16), CFrame.new(0, 0.18, -1.45), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.28, 0.28, 0.42), CFrame.new(0, 0.18, -2.28), accentColor, Enum.Material.Neon, model)
		makePart(Vector3.new(0.26, 0.56, 0.32), CFrame.new(0, -0.24, 0.62) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.28, 0.44, 0.96), CFrame.new(0, 0.08, 1.48), bodyColor, Enum.Material.DiamondPlate, model)
	elseif weaponId == "ScarHeavy" then
		-- MK17 SCAR-H monolithic FDE upper/lower, 7.62 box mag, suppressor, ACOG optic, boot stock!
		makePart(Vector3.new(0.32, 0.44, 2.02), CFrame.new(0, 0.16, -0.04), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.24, 0.56, 0.30), CFrame.new(0, -0.24, 0.54) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.22, 0.72, 0.36), CFrame.new(0, -0.36, -0.22), Color3.fromRGB(122, 106, 78), Enum.Material.Metal, model)
		makePart(Vector3.new(0.20, 0.20, 1.26), CFrame.new(0, 0.18, -1.62), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.22, 0.22, 0.72), CFrame.new(0, 0.46, -0.10), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.18, 0.36, 0.22), CFrame.new(0, -0.16, -0.78) * CFrame.Angles(math.rad(-22), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.26, 0.46, 0.96), CFrame.new(0, 0.08, 1.38), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.34, 0.08, 1.42), CFrame.new(0, 0.36, -0.06), accentColor, accentMat, model)
	elseif weaponId == "NemesisGauss" then
		-- Nemesis M99 twin-rail tungsten Gauss Cannon with 3 brass induction rings & heavy capacitor drum!
		makePart(Vector3.new(0.40, 0.46, 1.85), CFrame.new(0, 0.14, 0.16), bodyColor, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.16, 0.16, 2.38), CFrame.new(0, 0.30, -1.32), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.16, 0.16, 2.38), CFrame.new(0, 0.00, -1.32), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.38, 0.38, 0.16), CFrame.new(0, 0.15, -0.82), accentColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.38, 0.38, 0.16), CFrame.new(0, 0.15, -1.42), accentColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.38, 0.38, 0.16), CFrame.new(0, 0.15, -2.02), accentColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.46, 0.42, 0.64), CFrame.new(0, -0.26, -0.08), Color3.fromRGB(48, 44, 38), Enum.Material.Metal, model)
		makePart(Vector3.new(0.26, 0.56, 0.32), CFrame.new(0, -0.24, 0.68) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.28, 0.48, 1.02), CFrame.new(0, 0.08, 1.48), bodyColor, Enum.Material.DiamondPlate, model)
	elseif weaponId == "BarrettM82" then
		-- M82A1 .50 BMG anti-materiel sniper: heavy box receiver, long fluted barrel, arrowhead muzzle brake, large scope & 10-rd .50 mag!
		makePart(Vector3.new(0.32, 0.44, 2.38), CFrame.new(0, 0.14, 0.04), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.24, 0.56, 0.30), CFrame.new(0, -0.24, 0.56) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.24, 0.62, 0.54), CFrame.new(0, -0.32, -0.28), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.18, 0.18, 1.88), CFrame.new(0, 0.18, -1.96), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.46, 0.28, 0.42), CFrame.new(0, 0.18, -2.96), accentColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.24, 0.24, 1.18), CFrame.new(0, 0.50, -0.22), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.28, 0.48, 1.08), CFrame.new(0, 0.08, 1.54), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.34, 0.08, 1.65), CFrame.new(0, 0.36, -0.10), accentColor, accentMat, model)
	elseif weaponId == "AegisValkyrie" then
		-- M134 Vulcan Valkyrie 6-barrel titanium rotary autocannon with brass barrel clamps & heavy ammo drum!
		makePart(Vector3.new(0.56, 0.54, 1.58), CFrame.new(0, 0.12, 0.18), bodyColor, Enum.Material.DiamondPlate, model)
		makePart(Vector3.new(0.74, 0.72, 0.92), CFrame.new(0, -0.46, 0.04), Color3.fromRGB(48, 52, 46), Enum.Material.Metal, model)
		makePart(Vector3.new(0.44, 0.44, 2.02), CFrame.new(0, 0.14, -1.46), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.54, 0.54, 0.20), CFrame.new(0, 0.14, -1.02), accentColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.54, 0.54, 0.20), CFrame.new(0, 0.14, -2.18), accentColor, Enum.Material.Metal, model)
		makePart(Vector3.new(0.46, 0.16, 0.94), CFrame.new(0, 0.52, -0.18), darkMetal, Enum.Material.Metal, model)
	else -- Rifle
		makePart(Vector3.new(0.32, 0.42, 1.90), CFrame.new(0, 0.16, 0), bodyColor, bodyMat, model)
		makePart(Vector3.new(0.24, 0.56, 0.30), CFrame.new(0, -0.24, 0.56) * CFrame.Angles(math.rad(14), 0, 0), gripColor, Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.22, 0.82, 0.30), CFrame.new(0, -0.38, -0.25) * CFrame.Angles(math.rad(18), 0, 0), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.34, 0.32, 0.86), CFrame.new(0, 0.12, -0.78), woodColor, Enum.Material.WoodPlanks, model)
		makePart(Vector3.new(0.16, 0.16, 1.12), CFrame.new(0, 0.20, -1.48), darkMetal, Enum.Material.Metal, model)
		makePart(Vector3.new(0.26, 0.42, 0.94), CFrame.new(0, 0.08, 1.32) * CFrame.Angles(math.rad(-5), 0, 0), woodColor, Enum.Material.WoodPlanks, model)
		makePart(Vector3.new(0.34, 0.08, 1.25), CFrame.new(0, 0.33, 0), accentColor, accentMat, model)
	end
end

local function populateShopPropModel(model: Model, itemId: string)
	if itemId == "Medkit" then
		makePart(Vector3.new(1.5, 1.1, 0.65), CFrame.new(0, 0, 0), Color3.fromRGB(238, 242, 246), Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.62, 0.20, 0.72), CFrame.new(0, 0, 0), Color3.fromRGB(214, 54, 54), Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.20, 0.62, 0.72), CFrame.new(0, 0, 0), Color3.fromRGB(214, 54, 54), Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(0.65, 0.16, 0.24), CFrame.new(0, 0.64, 0), Color3.fromRGB(68, 74, 82), Enum.Material.Metal, model)
	elseif itemId == "AmmoRefill" then
		makePart(Vector3.new(1.45, 0.95, 0.85), CFrame.new(0, -0.05, 0), Color3.fromRGB(72, 92, 66), Enum.Material.Metal, model)
		makePart(Vector3.new(1.52, 0.22, 0.92), CFrame.new(0, 0.42, 0), Color3.fromRGB(56, 72, 52), Enum.Material.Metal, model)
		makePart(Vector3.new(0.95, 0.22, 0.88), CFrame.new(0, -0.02, 0), Color3.fromRGB(228, 184, 62), Enum.Material.SmoothPlastic, model)
	elseif itemId == "CoreRepair" then
		makePart(Vector3.new(1.05, 1.05, 1.05), CFrame.Angles(math.rad(25), math.rad(40), math.rad(15)), Color3.fromRGB(62, 206, 236), Enum.Material.SmoothPlastic, model)
		makePart(Vector3.new(1.35, 0.22, 1.35), CFrame.new(0, -0.7, 0), Color3.fromRGB(66, 74, 86), Enum.Material.Metal, model)
	elseif itemId == "Turret" then
		makePart(Vector3.new(0.9, 0.85, 0.9), CFrame.new(0, -0.6, 0), Color3.fromRGB(58, 62, 72), Enum.Material.Metal, model)
		makePart(Vector3.new(0.95, 0.62, 1.05), CFrame.new(0, 0.12, 0), Color3.fromRGB(74, 80, 92), Enum.Material.Metal, model)
		makePart(Vector3.new(1.02, 0.16, 0.85), CFrame.new(0, 0.46, 0.05), Color3.fromRGB(228, 174, 48), Enum.Material.Metal, model)
		makePart(Vector3.new(0.16, 0.16, 1.15), CFrame.new(-0.22, 0.12, -0.78), Color3.fromRGB(34, 36, 42), Enum.Material.Metal, model)
		makePart(Vector3.new(0.16, 0.16, 1.15), CFrame.new(0.22, 0.12, -0.78), Color3.fromRGB(34, 36, 42), Enum.Material.Metal, model)
	else -- DamageUpgrade (brass bullet rounds)
		for idx, dx in ipairs({ -0.45, 0, 0.45 }) do
			local h = idx == 2 and 1.15 or 0.95
			makePart(Vector3.new(0.28, h, 0.28), CFrame.new(dx, -0.1, 0), Color3.fromRGB(216, 174, 68), Enum.Material.Metal, model)
			makePart(Vector3.new(0.22, 0.34, 0.22), CFrame.new(dx, h * 0.5 + 0.04, 0), Color3.fromRGB(205, 92, 68), Enum.Material.Metal, model)
		end
	end
end

function WeaponIconFactory.CreateIcon(itemId: string, parent: Instance, size: UDim2?, pos: UDim2?, skinId: string?): ViewportFrame
	local vp = Instance.new("ViewportFrame")
	vp.Name = "IconViewport"
	vp.Size = size or UDim2.fromScale(1, 1)
	vp.Position = pos or UDim2.fromScale(0, 0)
	vp.BackgroundTransparency = 1
	vp.BorderSizePixel = 0
	vp.Ambient = Color3.fromRGB(200, 206, 214)
	vp.LightColor = Color3.fromRGB(255, 255, 255)
	vp.LightDirection = Vector3.new(-0.6, -0.8, -0.5)
	vp.Parent = parent

	local world = Instance.new("WorldModel")
	world.Parent = vp

	local model = Instance.new("Model")
	model.Name = "Preview_" .. itemId
	model.Parent = world

	local isWeapon = GameConfig.Weapons[itemId] ~= nil
	if isWeapon then
		populateWeaponModel(model, itemId, skinId)
	else
		populateShopPropModel(model, itemId)
	end

	local cf, extents = model:GetBoundingBox()
	local maxDim = math.max(extents.X, extents.Y, extents.Z)

	local cam = Instance.new("Camera")
	cam.FieldOfView = 34
	cam.Parent = vp
	vp.CurrentCamera = cam

	if isWeapon then
		-- Side-profile weapon silhouette at a slight heroic 3/4 tilt (classic Roblox FPS backpack view)
		local dist = maxDim * 1.48
		local camPos = cf.Position + Vector3.new(dist * 0.96, dist * 0.22, dist * 0.24)
		cam.CFrame = CFrame.lookAt(camPos, cf.Position)
	else
		local dist = maxDim * 1.72
		local camPos = cf.Position + Vector3.new(dist * 0.62, dist * 0.42, dist * 0.78)
		cam.CFrame = CFrame.lookAt(camPos, cf.Position)
	end

	return vp
end

return WeaponIconFactory

