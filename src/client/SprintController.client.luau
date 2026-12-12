--!strict
-- SprintController.client.luau
-- Smooth, responsive Left Shift sprint controller with server validation,
-- camera FOV ramp, automatic stop on death/immobilization/shop/window blur,
-- and seamless compatibility with weapon handling and Roblox's character controller.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local sprintToggleRemote = remotes:WaitForChild("SprintToggle") :: RemoteEvent

local WALK_SPEED = GameConfig.Movement.WalkSpeed
local SPRINT_SPEED = GameConfig.Movement.SprintSpeed
local DEFAULT_FOV = GameConfig.Movement.DefaultFOV
local SPRINT_FOV = GameConfig.Movement.SprintFOV

local MODAL_ATTRIBUTES = { "ShopOpen", "DefenseUIOpen", "BlackMarketOpen", "UpgradeDraftOpen", "LoadoutOpen", "NoteOpen", "ZombieCodexOpen", "RewardsHubOpen" }
local function isAnyModalOpen(): boolean
	for _, attr in ipairs(MODAL_ATTRIBUTES) do
		if localPlayer:GetAttribute(attr) == true then
			return true
		end
	end
	return false
end

local shiftHeld = false
local isSprinting = false
local currentHumanoid: Humanoid? = nil
local currentCharacter: Model? = nil
local diedConn: RBXScriptConnection? = nil
local activeFovTween: Tween? = nil

localPlayer:SetAttribute("LocalSprinting", false)

local function tweenCameraFov(targetFov: number)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	if activeFovTween then
		activeFovTween:Cancel()
		activeFovTween = nil
	end
	activeFovTween = TweenService:Create(
		cam,
		TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ FieldOfView = targetFov }
	)
	if activeFovTween then
		activeFovTween:Play()
	end
end

local function isCharacterMovable(hum: Humanoid?): boolean
	if not hum or hum.Health <= 0 then
		return false
	end
	if hum.Sit or hum.PlatformStand then
		return false
	end
	local state = hum:GetState()
	if
		state == Enum.HumanoidStateType.Dead
		or state == Enum.HumanoidStateType.Physics
		or state == Enum.HumanoidStateType.Ragdoll
		or state == Enum.HumanoidStateType.Seated
		or state == Enum.HumanoidStateType.FallingDown
	then
		return false
	end
	return true
end

local function setSprinting(active: boolean, forceSync: boolean?)
	if not forceSync and isSprinting == active then
		return
	end
	isSprinting = active
	localPlayer:SetAttribute("LocalSprinting", active)

	if currentCharacter then
		currentCharacter:SetAttribute("IsSprinting", active)
	end

	sprintToggleRemote:FireServer(active)
	tweenCameraFov(active and SPRINT_FOV or DEFAULT_FOV)
end

local function bindCharacter(char: Model)
	if diedConn then
		diedConn:Disconnect()
		diedConn = nil
	end
	currentCharacter = char
	local hum = char:WaitForChild("Humanoid", 8)
	if not hum or not hum:IsA("Humanoid") then
		return
	end
	currentHumanoid = hum
	local initMult = tonumber(char:GetAttribute("MoveSpeedMult")) or 1.0
	hum.WalkSpeed = WALK_SPEED * initMult
	setSprinting(false, true)

	diedConn = hum.Died:Connect(function()
		shiftHeld = false
		setSprinting(false, true)
	end)
end

localPlayer.CharacterAdded:Connect(bindCharacter)
if localPlayer.Character then
	task.spawn(bindCharacter, localPlayer.Character)
end

-- Left Shift input handling (never interferes with WASD, jumping, shooting, or reloading)
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.LeftShift then
		shiftHeld = true
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.LeftShift then
		shiftHeld = false
		setSprinting(false)
	end
end)

-- Prevent stuck sprint if player Alt-Tabs or opens Armory Shop
UserInputService.WindowFocusReleased:Connect(function()
	shiftHeld = false
	setSprinting(false)
end)

for _, attrName in ipairs(MODAL_ATTRIBUTES) do
	localPlayer:GetAttributeChangedSignal(attrName):Connect(function()
		if localPlayer:GetAttribute(attrName) == true then
			setSprinting(false)
		end
	end)
end

-- Smooth speed & animation state loop (preserves server-authoritative MoveSpeedMult from AdrenalineStride & PhantomBoots!)
RunService.RenderStepped:Connect(function(dt)
	local hum = currentHumanoid
	if not hum or not hum.Parent then
		if isSprinting then
			setSprinting(false)
		end
		return
	end

	local modalOpen = isAnyModalOpen()
	local movable = isCharacterMovable(hum)
	local isMoving = hum.MoveDirection.Magnitude > 0.08
	local shouldSprint = shiftHeld and movable and isMoving and (not modalOpen)

	if shouldSprint ~= isSprinting then
		setSprinting(shouldSprint)
	end

	-- Smoothly ramp WalkSpeed for fluid acceleration/deceleration while honoring speed upgrades & Phantom Boots!
	if movable then
		local speedMult = (currentCharacter and tonumber(currentCharacter:GetAttribute("MoveSpeedMult"))) or 1.0
		local targetSpeed = (shouldSprint and SPRINT_SPEED or WALK_SPEED) * speedMult
		local alpha = math.clamp(dt * 14, 0, 1)
		local nextSpeed = hum.WalkSpeed + (targetSpeed - hum.WalkSpeed) * alpha
		if math.abs(targetSpeed - nextSpeed) < 0.05 then
			nextSpeed = targetSpeed
		end
		hum.WalkSpeed = nextSpeed
	end
end)
