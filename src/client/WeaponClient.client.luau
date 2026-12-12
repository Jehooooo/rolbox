--!strict
-- WeaponClient.client.luau
-- Client-side shooting input (click + hold auto-fire), weapon hotbar keys (1-4),
-- reload ('R'), tactical crosshair with hitmarker, glowing tracers, sparks,
-- and floating 3D damage / headshot CRIT numbers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))
local WeaponAudio = require(sharedFolder:WaitForChild("WeaponAudio"))

WeaponAudio.Preload()

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local fireWeaponRemote = remotes:WaitForChild("FireWeapon") :: RemoteEvent
local reloadWeaponRemote = remotes:WaitForChild("ReloadWeapon") :: RemoteEvent
local equipWeaponRemote = remotes:WaitForChild("EquipWeapon") :: RemoteEvent
local weaponActionRemote = remotes:WaitForChild("WeaponAction") :: RemoteEvent
local playerStateRemote = remotes:WaitForChild("PlayerStateUpdate") :: RemoteEvent

-- Local weapon state synced from server
local activeWeapon = "Pistol"
local ownedWeaponsMap: { [string]: boolean } = { Pistol = true }
local ammoInMag = GameConfig.Weapons.Pistol.MagSize
local reserveAmmo = GameConfig.Weapons.Pistol.MaxReserve or 120
local fireRateMult = 1.0
local isReloading = false
local isDowned = false
local mouseHeld = false
local lastLocalFire = 0
local lastEmptyTrigger = 0

local MYTHICAL_ORDER = { "VoidReaper", "HellfireMinigun", "Thunderstrike", "ShadowExecutioner", "ApocalypseLauncher", "HyperionRailgun", "CryoCannon", "SolarisLance", "NemesisGauss", "AegisValkyrie" }
local MODAL_ATTRIBUTES = { "ShopOpen", "DefenseUIOpen", "BlackMarketOpen", "UpgradeDraftOpen", "LoadoutOpen", "NoteOpen", "ZombieCodexOpen", "RewardsHubOpen" }

local function isAnyModalOpen(): boolean
	for _, attr in ipairs(MODAL_ATTRIBUTES) do
		if localPlayer:GetAttribute(attr) == true then
			return true
		end
	end
	return false
end

-- Ensure cosmetic VFX folder exists locally
local function getVfxFolder(): Folder
	local existing = Workspace:FindFirstChild("VFX")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "VFX"
	folder.Parent = Workspace
	return folder
end

-- Camera remains 100% stable while firing (no additive CurrentCamera.CFrame drift).
-- Recoil feedback is delivered cleanly via weapon/arm kick (WeaponAnimController),
-- crosshair reticle bloom, muzzle flash, smoke, and brass shell casings.

-- Build crisp crosshair + hitmarker GUI (pixel-aligned with ViewportPointToRay)
local crosshairGui = Instance.new("ScreenGui")
crosshairGui.Name = "CrosshairGui"
crosshairGui.IgnoreGuiInset = true
crosshairGui.ResetOnSpawn = false
crosshairGui.DisplayOrder = 25
crosshairGui.Parent = playerGui

local reticle = Instance.new("Frame")
reticle.Name = "Reticle"
reticle.AnchorPoint = Vector2.new(0.5, 0.5)
reticle.Size = UDim2.fromOffset(30, 30)
reticle.BackgroundTransparency = 1
reticle.Parent = crosshairGui

local function makeTick(size: UDim2, pos: UDim2, color: Color3, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local tickColor = Color3.fromRGB(240, 248, 255)
makeTick(UDim2.fromOffset(2, 7), UDim2.new(0.5, 0, 0.5, -9), tickColor, reticle)
makeTick(UDim2.fromOffset(2, 7), UDim2.new(0.5, 0, 0.5, 9), tickColor, reticle)
makeTick(UDim2.fromOffset(7, 2), UDim2.new(0.5, -9, 0.5, 0), tickColor, reticle)
makeTick(UDim2.fromOffset(7, 2), UDim2.new(0.5, 9, 0.5, 0), tickColor, reticle)
local centerDot = makeTick(UDim2.fromOffset(3, 3), UDim2.fromScale(0.5, 0.5), Color3.fromRGB(95, 235, 255), reticle)

local hitMarker = Instance.new("Frame")
hitMarker.Name = "HitMarker"
hitMarker.AnchorPoint = Vector2.new(0.5, 0.5)
hitMarker.Position = UDim2.fromScale(0.5, 0.5)
hitMarker.Size = UDim2.fromOffset(22, 22)
hitMarker.BackgroundTransparency = 1
hitMarker.Visible = false
hitMarker.Parent = reticle

local hitBars: { Frame } = {}
local function makeDiag(rot: number, offsetX: number, offsetY: number)
	local b = Instance.new("Frame")
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Size = UDim2.fromOffset(8, 2)
	b.Position = UDim2.new(0.5, offsetX, 0.5, offsetY)
	b.Rotation = rot
	b.BackgroundColor3 = Color3.fromRGB(255, 85, 85)
	b.BorderSizePixel = 0
	b.Parent = hitMarker
	table.insert(hitBars, b)
end
makeDiag(45, -6, -6)
makeDiag(-45, 6, -6)
makeDiag(-45, -6, 6)
makeDiag(45, 6, 6)

local killRing = Instance.new("Frame")
killRing.Name = "KillConfirmRing"
killRing.AnchorPoint = Vector2.new(0.5, 0.5)
killRing.Position = UDim2.fromScale(0.5, 0.5)
killRing.Size = UDim2.fromOffset(18, 18)
killRing.BackgroundTransparency = 1
killRing.Visible = false
killRing.Parent = reticle
local killRingCorner = Instance.new("UICorner")
killRingCorner.CornerRadius = UDim.new(1, 0)
killRingCorner.Parent = killRing
local killRingStroke = Instance.new("UIStroke")
killRingStroke.Color = Color3.fromRGB(255, 68, 82)
killRingStroke.Thickness = 2
killRingStroke.Transparency = 0
killRingStroke.Parent = killRing

local hitMarkerToken = 0
local function flashHitMarker(isCrit: boolean, isKill: boolean)
	hitMarkerToken += 1
	local myToken = hitMarkerToken
	local col = if isKill
		then (isCrit and Color3.fromRGB(255, 198, 48) or Color3.fromRGB(255, 62, 74))
		elseif isCrit then Color3.fromRGB(255, 224, 68)
		else Color3.fromRGB(246, 249, 255)
	local barLen = if isKill then 11 elseif isCrit then 10 else 8
	for _, bar in ipairs(hitBars) do
		bar.BackgroundColor3 = col
		bar.BackgroundTransparency = 0
		bar.Size = UDim2.fromOffset(barLen, isKill and 3 or 2)
	end
	hitMarker.Visible = true
	hitMarker.Size = if isKill then UDim2.fromOffset(34, 34) elseif isCrit then UDim2.fromOffset(29, 29) else UDim2.fromOffset(23, 23)
	TweenService:Create(hitMarker, TweenInfo.new(isKill and 0.22 or 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromOffset(18, 18),
	}):Play()

	if isKill then
		killRing.Visible = true
		killRing.Size = UDim2.fromOffset(18, 18)
		killRingStroke.Color = isCrit and Color3.fromRGB(255, 212, 62) or Color3.fromRGB(255, 64, 78)
		killRingStroke.Transparency = 0.05
		TweenService:Create(killRing, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(48, 48),
		}):Play()
		TweenService:Create(killRingStroke, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Transparency = 1,
		}):Play()
	end

	WeaponAudio.PlayHitmarker(isCrit, isKill)

	task.delay(isKill and 0.24 or 0.16, function()
		if hitMarkerToken == myToken then
			hitMarker.Visible = false
			killRing.Visible = false
		end
	end)
end

local TAG_COLORS: { [string]: Color3 } = {
	VOID = Color3.fromRGB(206, 118, 255),
	ARC = Color3.fromRGB(88, 236, 255),
	BURN = Color3.fromRGB(255, 148, 54),
	HE = Color3.fromRGB(255, 198, 68),
	EXEC = Color3.fromRGB(255, 88, 128),
	RAIL = Color3.fromRGB(92, 248, 255),
	CRYO = Color3.fromRGB(132, 236, 255),
	SOLAR = Color3.fromRGB(255, 198, 56),
}

-- World-space floating damage popup (elemental tags + headshot CRIT + KILL confirm)
local function spawnDamageNumber(worldPos: Vector3, amount: number, isCrit: boolean, isKill: boolean, tag: string?)
	local anchor = Instance.new("Part")
	anchor.Name = "DmgPopup"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	local jitter = Vector3.new((math.random() - 0.5) * 1.2, 0.45 + math.random() * 0.55, (math.random() - 0.5) * 1.2)
	anchor.CFrame = CFrame.new(worldPos + jitter)
	anchor.Parent = getVfxFolder()

	local bb = Instance.new("BillboardGui")
	bb.Adornee = anchor
	bb.AlwaysOnTop = true
	bb.Size = (isKill or isCrit) and UDim2.fromOffset(136, 38) or UDim2.fromOffset(88, 28)
	bb.Parent = anchor

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	local suffix = ""
	if isKill and isCrit then
		suffix = " HEADSHOT!"
	elseif isKill then
		suffix = " KILL"
	elseif isCrit then
		suffix = " CRIT!"
	elseif typeof(tag) == "string" and tag ~= "" then
		suffix = " " .. tag
	end
	lbl.Text = tostring(amount) .. suffix
	local baseCol = Color3.fromRGB(255, 255, 255)
	if isKill and isCrit then
		baseCol = Color3.fromRGB(255, 212, 62)
	elseif isKill then
		baseCol = Color3.fromRGB(255, 86, 98)
	elseif isCrit then
		baseCol = Color3.fromRGB(255, 224, 72)
	elseif typeof(tag) == "string" and TAG_COLORS[tag] then
		baseCol = TAG_COLORS[tag]
	end
	lbl.TextColor3 = baseCol
	lbl.TextStrokeTransparency = 0.12
	lbl.TextSize = if isKill then 22 elseif isCrit then 20 else 16
	lbl.Parent = bb

	local rise = TweenService:Create(anchor, TweenInfo.new(isKill and 0.78 or 0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = CFrame.new(anchor.Position + Vector3.new(0, isKill and 3.1 or 2.5, 0)),
	})
	local fade = TweenService:Create(lbl, TweenInfo.new(isKill and 0.78 or 0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	rise:Play()
	fade:Play()

	task.delay(0.82, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

-- Glowing bullet tracer + muzzle flash + impact spark
local function spawnTracerVisual(startPos: Vector3, endPos: Vector3, color: Color3, hitZombie: boolean)
	local vfx = getVfxFolder()
	local dist = (endPos - startPos).Magnitude
	if dist < 0.2 then
		return
	end

	local beam = Instance.new("Part")
	beam.Name = "Tracer"
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.Material = Enum.Material.Neon
	beam.Color = color
	beam.Size = Vector3.new(0.11, 0.11, dist)
	beam.CFrame = CFrame.lookAt(startPos, endPos) * CFrame.new(0, 0, -dist * 0.5)
	beam.Parent = vfx

	TweenService:Create(beam, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(0.03, 0.03, dist),
	}):Play()

	-- Brief impact flash sphere
	local spark = Instance.new("Part")
	spark.Name = "Impact"
	spark.Shape = Enum.PartType.Ball
	spark.Anchored = true
	spark.CanCollide = false
	spark.CanQuery = false
	spark.Material = Enum.Material.Neon
	spark.Color = hitZombie and Color3.fromRGB(255, 95, 75) or color
	spark.Size = hitZombie and Vector3.new(0.65, 0.65, 0.65) or Vector3.new(0.4, 0.4, 0.4)
	spark.CFrame = CFrame.new(endPos)
	spark.Parent = vfx

	TweenService:Create(spark, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(0.08, 0.08, 0.08),
	}):Play()

	task.delay(0.16, function()
		if beam.Parent then
			beam:Destroy()
		end
		if spark.Parent then
			spark:Destroy()
		end
	end)
end

local function spawnMuzzleFlash(pos: Vector3, color: Color3)
	local flash = Instance.new("Part")
	flash.Name = "MuzzleFlash"
	flash.Shape = Enum.PartType.Ball
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.Material = Enum.Material.Neon
	flash.Color = color
	flash.Size = Vector3.new(0.55, 0.55, 0.55)
	flash.CFrame = CFrame.new(pos)
	flash.Parent = getVfxFolder()

	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = 2.6
	light.Range = 14
	light.Parent = flash

	-- Quick smoke puff that lingers briefly after the flash
	local smoke = Instance.new("Part")
	smoke.Name = "MuzzleSmoke"
	smoke.Shape = Enum.PartType.Ball
	smoke.Anchored = true
	smoke.CanCollide = false
	smoke.CanQuery = false
	smoke.Material = Enum.Material.SmoothPlastic
	smoke.Color = Color3.fromRGB(195, 195, 200)
	smoke.Transparency = 0.55
	smoke.Size = Vector3.new(0.35, 0.35, 0.35)
	smoke.CFrame = CFrame.new(pos)
	smoke.Parent = getVfxFolder()

	TweenService:Create(smoke, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(1.1, 1.1, 1.1),
	}):Play()

	task.delay(0.34, function()
		if smoke.Parent then
			smoke:Destroy()
		end
	end)

	TweenService:Create(flash, TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Transparency = 1,
		Size = Vector3.new(0.1, 0.1, 0.1),
	}):Play()

	task.delay(0.09, function()
		if flash.Parent then
			flash:Destroy()
		end
	end)
end

-- Ejected shell casing with a small physical arc + spin
local function spawnShellCasing(shooterUserId: number, casingColor: Color3)
	local shooter = (shooterUserId == localPlayer.UserId) and localPlayer or Players:GetPlayerByUserId(shooterUserId)
	local char = shooter and shooter.Character
	if not char then
		return
	end
	local gun = char:FindFirstChild("EquippedWeapon")
	local body = gun and gun:FindFirstChild("Body")
	if not body or not body:IsA("BasePart") then
		return
	end

	local casing = Instance.new("Part")
	casing.Name = "ShellCasing"
	casing.Shape = Enum.PartType.Cylinder
	casing.Size = Vector3.new(0.16, 0.05, 0.05)
	casing.Color = casingColor
	casing.Material = Enum.Material.Metal
	casing.Anchored = false
	casing.CanCollide = false
	casing.CanQuery = false
	casing.CastShadow = false
	casing.Massless = true
	casing.CFrame = body.CFrame * CFrame.new(0.12, 0.14, 0.32) * CFrame.Angles(0, 0, math.rad(90))
	casing.Parent = getVfxFolder()

	-- Pop up, to the side, and slightly back with a tumble
	casing.AssemblyLinearVelocity = body.CFrame:VectorToWorldSpace(Vector3.new(
		1.8 + math.random() * 0.8,
		3.4 + math.random() * 1.2,
		0.6 + math.random() * 0.5
	))
	casing.AssemblyAngularVelocity = Vector3.new(
		(math.random() - 0.5) * 24,
		(math.random() - 0.5) * 24,
		(math.random() - 0.5) * 24
	)

	task.delay(1.2, function()
		if casing.Parent then
			casing:Destroy()
		end
	end)
end

-- Exact screen-space crosshair position (viewport coordinates matching IgnoreGuiInset = true)
local function getCrosshairScreenPosition(): Vector2
	local screenPos = UserInputService:GetMouseLocation()
	reticle.Position = UDim2.fromOffset(screenPos.X, screenPos.Y)
	return screenPos
end

-- Build exclusion list matching server WeaponService (all player characters + cosmetic VFX)
local function buildAimRaycastParams(): RaycastParams
	local ignoreList: { Instance } = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(ignoreList, p.Character)
		end
	end
	local vfx = Workspace:FindFirstChild("VFX")
	if vfx then
		table.insert(ignoreList, vfx)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignoreList
	return params
end

-- Step 1-3: Raycast from the camera through the exact crosshair position to find the intended 3D target.
-- Guards against third-person parallax objects standing BEHIND the character between camera & player.
local function getAimWorldPoint(range: number): Vector3?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end

	local crosshairPos = getCrosshairScreenPosition()
	local unitRay = camera:ViewportPointToRay(crosshairPos.X, crosshairPos.Y)
	local params = buildAimRaycastParams()

	local char = localPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local tChar = 0
	if root and root:IsA("BasePart") then
		local chestPos = root.Position + Vector3.new(0, 1.35, 0)
		tChar = math.max(0, (chestPos - unitRay.Origin):Dot(unitRay.Direction))
	end

	local totalDist = tChar + range
	local result = Workspace:Raycast(unitRay.Origin, unitRay.Direction * totalDist, params)

	-- If camera ray hit something behind the player's back (between camera and character),
	-- advance past the camera-to-player gap and recast forward so bullets never aim backwards!
	if result and tChar > 1.5 then
		local hitT = (result.Position - unitRay.Origin):Dot(unitRay.Direction)
		if hitT < (tChar - 0.8) then
			local forwardOrigin = unitRay.Origin + unitRay.Direction * math.max(0, tChar - 0.4)
			result = Workspace:Raycast(forwardOrigin, unitRay.Direction * range, params)
		end
	end

	if result then
		return result.Position
	end
	return unitRay.Origin + unitRay.Direction * totalDist
end

-- Step 4: Resolve physical weapon MuzzleAttachment world origin (decoupled from visual turn lag
-- and safe at point-blank range when a zombie is touching the barrel).
local function getMuzzleWorldOrigin(
	char: Model,
	root: BasePart,
	oldRootCF: CFrame,
	newRootCF: CFrame,
	targetPos: Vector3
): Vector3
	local chestPos = newRootCF.Position + Vector3.new(0, 1.35, 0)
	local rawMuzzlePos: Vector3? = nil

	local gun = char:FindFirstChild("EquippedWeapon")
	if gun then
		local muzzle = gun:FindFirstChild("Muzzle")
		if muzzle and muzzle:IsA("BasePart") then
			local att = muzzle:FindFirstChild("MuzzleAttachment")
			if att and att:IsA("Attachment") then
				rawMuzzlePos = att.WorldPosition
			else
				rawMuzzlePos = muzzle.Position
			end
		end
	end

	local muzzlePos: Vector3
	if rawMuzzlePos then
		-- Transform into newRootCF space so instant flick-turns fire from the front barrel tip
		local localOffset = oldRootCF:PointToObjectSpace(rawMuzzlePos)
		-- Clamp vertical offset against visual recoil bounce so full-auto origin stays rock-steady
		local clampedLocal = Vector3.new(
			math.clamp(localOffset.X, -2.0, 2.0),
			math.clamp(localOffset.Y, 0.55, 2.45),
			math.clamp(localOffset.Z, -3.6, 0.4)
		)
		muzzlePos = newRootCF:PointToWorldSpace(clampedLocal)
	else
		local aimDir = targetPos - chestPos
		local unitDir = (aimDir.Magnitude > 0.05) and aimDir.Unit or newRootCF.LookVector
		muzzlePos = chestPos + unitDir * 1.5
	end

	-- Point-blank guard: if target is closer to chest than the barrel tip (zombie hugging barrel),
	-- start just in front of chest along target line so bullet never spawns behind the zombie.
	local toTarget = targetPos - chestPos
	local muzzleReach = (muzzlePos - chestPos).Magnitude
	if toTarget.Magnitude > 0.1 and toTarget.Magnitude < (muzzleReach + 0.55) then
		return chestPos + toTarget.Unit * math.min(0.45, toTarget.Magnitude * 0.4)
	end

	return muzzlePos
end

local function canTriggerWeaponInput(): boolean
	if isDowned then
		return false
	end
	if isAnyModalOpen() then
		return false
	end
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return false
	end
	return true
end

local function attemptFire(isManualClick: boolean?)
	if not canTriggerWeaponInput() then
		return
	end
	local cfg = GameConfig.Weapons[activeWeapon]
	if not cfg then
		return
	end
	local now = os.clock()

	-- Handle empty magazine dry-fire click (throttled; never spams reload if out of reserve ammo)
	if ammoInMag <= 0 then
		if isManualClick and (now - lastEmptyTrigger) >= 0.30 then
			lastEmptyTrigger = now
			local aimPoint = getAimWorldPoint(cfg.Range) or Vector3.zero
			fireWeaponRemote:FireServer(aimPoint)
		elseif not isReloading and (reserveAmmo > 0 or activeWeapon == "Pistol") and (now - lastEmptyTrigger) >= 0.30 then
			lastEmptyTrigger = now
			reloadWeaponRemote:FireServer()
		end
		return
	end

	if isReloading then
		return
	end

	local effectiveFireRate = math.max(0.045, cfg.FireRate / math.max(0.5, fireRateMult))
	if now - lastLocalFire < effectiveFireRate then
		return
	end

	local aimPoint = getAimWorldPoint(cfg.Range)
	if not aimPoint then
		return
	end

	lastLocalFire = now
	localPlayer:SetAttribute("LiveAimPoint", aimPoint)

	local char = localPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local muzzleOrigin: Vector3
	local fireDir: Vector3

	if char and root and root:IsA("BasePart") then
		local oldRootCF = root.CFrame
		local newRootCF = oldRootCF
		local flatTarget = Vector3.new(aimPoint.X, root.Position.Y, aimPoint.Z)
		if (flatTarget - root.Position).Magnitude > 1.2 then
			newRootCF = CFrame.lookAt(root.Position, flatTarget)
			root.CFrame = newRootCF
		end

		muzzleOrigin = getMuzzleWorldOrigin(char, root, oldRootCF, newRootCF, aimPoint)
		local delta = aimPoint - muzzleOrigin
		if delta.Magnitude > 0.05 then
			fireDir = delta.Unit
		else
			fireDir = newRootCF.LookVector
		end
	else
		muzzleOrigin = aimPoint
		fireDir = Vector3.new(0, 0, -1)
	end

	fireWeaponRemote:FireServer({
		Origin = muzzleOrigin,
		Direction = fireDir,
		TargetPos = aimPoint,
	})

	-- Tiny tactical reticle kick (purely visual; crosshair center never shifts!)
	reticle.Size = UDim2.fromOffset(38, 38)
	TweenService:Create(reticle, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromOffset(30, 30),
	}):Play()
end

-- Server state sync
playerStateRemote.OnClientEvent:Connect(function(state)
	activeWeapon = state.ActiveWeapon or activeWeapon
	ammoInMag = state.AmmoInMag or 0
	reserveAmmo = state.ReserveAmmo or 0
	fireRateMult = tonumber(state.FireRateMult) or 1.0
	isReloading = state.IsReloading == true
	isDowned = state.IsDowned == true
	table.clear(ownedWeaponsMap)
	if state.OwnedWeapons then
		for _, id in ipairs(state.OwnedWeapons) do
			ownedWeaponsMap[id] = true
		end
	end
	centerDot.BackgroundColor3 = Color3.fromRGB(245, 247, 250)
end)

-- Receive weapon tracers & damage feedback from all shooters & turrets
fireWeaponRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" or typeof(payload.Pellets) ~= "table" then
		return
	end
	local color = payload.TracerColor or Color3.fromRGB(255, 220, 110)
	local isLocalShooter = (payload.ShooterUserId == localPlayer.UserId)
	local anyHit = false
	local anyCrit = false
	local anyKill = false
	local firstStart: Vector3? = nil

	for _, pellet in ipairs(payload.Pellets) do
		if not firstStart then
			firstStart = pellet.StartPos
		end
		spawnTracerVisual(pellet.StartPos, pellet.EndPos, color, pellet.HitZombie == true)
		if isLocalShooter and pellet.HitZombie and (pellet.Damage or 0) > 0 then
			anyHit = true
			if pellet.IsCrit then
				anyCrit = true
			end
			if pellet.DidKill then
				anyKill = true
			end
			spawnDamageNumber(pellet.EndPos, pellet.Damage, pellet.IsCrit == true, pellet.DidKill == true, pellet.Tag)
		end
	end

	if firstStart then
		spawnMuzzleFlash(firstStart, color)
		local fireCfg = GameConfig.Weapons[payload.WeaponId or "Pistol"]
		if fireCfg then
			spawnShellCasing(payload.ShooterUserId or 0, fireCfg.CasingColor or Color3.fromRGB(212, 180, 96))
		end
	end
	-- Play 3D positional weapon fire audio (works for all players & turrets)
	WeaponAudio.PlayFire(payload.WeaponId or "Pistol", payload.ShooterUserId or 0, firstStart)

	if anyHit then
		flashHitMarker(anyCrit, anyKill)
	end
end)

-- Receive 3D positional reload, empty magazine click, equip, and unequip audio
weaponActionRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	if typeof(payload.WeaponId) == "string" and typeof(payload.Action) == "string" and typeof(payload.PlayerUserId) == "number" then
		WeaponAudio.PlayAction(payload.WeaponId, payload.PlayerUserId, payload.Action)
	end
end)

-- Input bindings
local slotKeys: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.One] = "Pistol",
	[Enum.KeyCode.Two] = "SMG",
	[Enum.KeyCode.Three] = "Shotgun",
	[Enum.KeyCode.Four] = "Rifle",
	[Enum.KeyCode.Five] = "Marksman",
	[Enum.KeyCode.Six] = "KrissVector",
	[Enum.KeyCode.Seven] = "AutoShotgun",
	[Enum.KeyCode.Eight] = "HeavyLMG",
	[Enum.KeyCode.Nine] = "ScarHeavy",
	[Enum.KeyCode.Minus] = "BarrettM82",
}

local function getNextOwnedMythical(): string?
	local owned: { string } = {}
	for _, mid in ipairs(MYTHICAL_ORDER) do
		if ownedWeaponsMap[mid] then
			table.insert(owned, mid)
		end
	end
	if #owned == 0 then
		return nil
	end
	for idx, mid in ipairs(owned) do
		if mid == activeWeapon then
			return owned[(idx % #owned) + 1]
		end
	end
	return owned[1]
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if isAnyModalOpen() then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		mouseHeld = true
		localPlayer:SetAttribute("IsFiringHeld", true)
		attemptFire(true)
	elseif input.KeyCode == Enum.KeyCode.R then
		reloadWeaponRemote:FireServer()
	elseif input.KeyCode == Enum.KeyCode.Zero then
		local nextMyth = getNextOwnedMythical()
		if nextMyth and nextMyth ~= activeWeapon then
			equipWeaponRemote:FireServer(nextMyth)
		end
	elseif input.KeyCode == Enum.KeyCode.Six or input.KeyCode == Enum.KeyCode.Seven or input.KeyCode == Enum.KeyCode.Eight or input.KeyCode == Enum.KeyCode.Nine or input.KeyCode == Enum.KeyCode.Minus then
		local targetHeavy = slotKeys[input.KeyCode]
		if targetHeavy and ownedWeaponsMap[targetHeavy] then
			if targetHeavy ~= activeWeapon then
				equipWeaponRemote:FireServer(targetHeavy)
			end
		else
			local nextMyth = getNextOwnedMythical()
			if nextMyth and nextMyth ~= activeWeapon then
				equipWeaponRemote:FireServer(nextMyth)
			end
		end
	else
		local targetWeapon = slotKeys[input.KeyCode]
		if targetWeapon and ownedWeaponsMap[targetWeapon] and targetWeapon ~= activeWeapon then
			equipWeaponRemote:FireServer(targetWeapon)
		end
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		mouseHeld = false
		localPlayer:SetAttribute("IsFiringHeld", false)
	end
end)

-- Crosshair tracking, smooth combat facing while firing, & full-auto fire loop
RunService.RenderStepped:Connect(function(dt)
	local modalOpen = isAnyModalOpen()
	if modalOpen and mouseHeld then
		mouseHeld = false
		localPlayer:SetAttribute("IsFiringHeld", false)
	end
	reticle.Visible = (not modalOpen) and (not isDowned)
	if reticle.Visible then
		local m = UserInputService:GetMouseLocation()
		reticle.Position = UDim2.fromOffset(m.X, m.Y)
	end

	-- Keep character facing smoothly toward crosshair while firing or during brief combat follow-through
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local combatFacing = (mouseHeld or (os.clock() - lastLocalFire) < 0.55) and not modalOpen and not isDowned
	if hum then
		hum.AutoRotate = not combatFacing
	end
	if combatFacing then
		local cfg = GameConfig.Weapons[activeWeapon]
		local aimPt = getAimWorldPoint(cfg and cfg.Range or 180)
		if aimPt then
			localPlayer:SetAttribute("LiveAimPoint", aimPt)
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local flatTarget = Vector3.new(aimPt.X, root.Position.Y, aimPt.Z)
				if (flatTarget - root.Position).Magnitude > 1.2 then
					root.CFrame = root.CFrame:Lerp(CFrame.lookAt(root.Position, flatTarget), math.clamp(dt * 18, 0, 1))
				end
			end
		end
	end

	if mouseHeld then
		local cfg = GameConfig.Weapons[activeWeapon]
		if cfg and cfg.Automatic then
			attemptFire(false)
		end
	end
end)

