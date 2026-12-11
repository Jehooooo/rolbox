--!strict
-- WeaponAnimController.client.luau
-- Procedural R15 (AnimationConstraint & Motor6D) and R6 upper-body weapon holding,
-- distinct Ready vs. Firing/Aiming stances, third-person aim facing on fire,
-- two-handed support-hand IK, punchy firing recoil, reload motion, and sprint carry.
-- Runs on RunService.PreSimulation so it layers cleanly after Roblox's Animator.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local fireWeaponRemote = remotes:WaitForChild("FireWeapon") :: RemoteEvent

type StanceSpec = {
	-- Relaxed tactical ready hold (while idle / walking)
	ReadyRShoulderPitch: number,
	ReadyRElbowPitch: number,
	ReadyRShoulderYaw: number,
	ReadyWaistYaw: number,
	ReadyGunYaw: number,
	ReadyGripTilt: number,
	-- Raised active firing / aiming stance (when shooting)
	AimRShoulderPitch: number,
	AimRElbowPitch: number,
	AimRShoulderYaw: number,
	AimWaistYaw: number,
	AimWaistPitch: number,
	-- Fallback support (left) arm angles (used during reload / equip / sprint)
	LShoulderPitch: number,
	LShoulderYaw: number,
	LElbowPitch: number,
	-- R6 equivalents (single shoulder joint per arm)
	R6ReadyPitch: number,
	R6AimPitch: number,
	R6RightYaw: number,
	R6LeftPitch: number,
	R6LeftYaw: number,
}

-- Calibrated live against R15 AnimationConstraint/Motor6D & R6 rigs:
--   * Bladed WaistYaw (-18 to -34 deg) swings the left shoulder forward and tucks the stock
--     into the right shoulder so the left hand physically reaches the grip/forend via 3D IK!
--   * Neck counter-rotates (+WaistYaw) so the head looks straight down the sights.
--   * Ready hold keeps the weapon cleanly forward at chest height (never pointing at feet).
--   * Firing/Aiming snaps up to a dead-level sightline (GunLook.Y ~= 0) with strong recoil.
local STANCES: { [string]: StanceSpec } = {
	Pistol = {
		ReadyRShoulderPitch = 46,
		ReadyRElbowPitch = 30,
		ReadyRShoulderYaw = 30,
		ReadyWaistYaw = -12,
		ReadyGunYaw = 6,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 62,
		AimRElbowPitch = 28,
		AimRShoulderYaw = 28,
		AimWaistYaw = -16,
		AimWaistPitch = -3,
		LShoulderPitch = 62,
		LShoulderYaw = -36,
		LElbowPitch = 28,
		R6ReadyPitch = 74,
		R6AimPitch = 86,
		R6RightYaw = 14,
		R6LeftPitch = 80,
		R6LeftYaw = -32,
	},
	SMG = {
		ReadyRShoulderPitch = 28,
		ReadyRElbowPitch = 48,
		ReadyRShoulderYaw = 40,
		ReadyWaistYaw = -22,
		ReadyGunYaw = 14,
		ReadyGripTilt = -5,
		AimRShoulderPitch = 34,
		AimRElbowPitch = 56,
		AimRShoulderYaw = 42,
		AimWaistYaw = -28,
		AimWaistPitch = -4,
		LShoulderPitch = 60,
		LShoulderYaw = -42,
		LElbowPitch = 32,
		R6ReadyPitch = 74,
		R6AimPitch = 86,
		R6RightYaw = 18,
		R6LeftPitch = 82,
		R6LeftYaw = -36,
	},
	Shotgun = {
		ReadyRShoulderPitch = 24,
		ReadyRElbowPitch = 52,
		ReadyRShoulderYaw = 44,
		ReadyWaistYaw = -26,
		ReadyGunYaw = 16,
		ReadyGripTilt = -6,
		AimRShoulderPitch = 28,
		AimRElbowPitch = 62,
		AimRShoulderYaw = 46,
		AimWaistYaw = -32,
		AimWaistPitch = -4,
		LShoulderPitch = 64,
		LShoulderYaw = -40,
		LElbowPitch = 26,
		R6ReadyPitch = 74,
		R6AimPitch = 86,
		R6RightYaw = 20,
		R6LeftPitch = 82,
		R6LeftYaw = -34,
	},
	Rifle = {
		ReadyRShoulderPitch = 26,
		ReadyRElbowPitch = 50,
		ReadyRShoulderYaw = 42,
		ReadyWaistYaw = -26,
		ReadyGunYaw = 16,
		ReadyGripTilt = -5,
		AimRShoulderPitch = 30,
		AimRElbowPitch = 60,
		AimRShoulderYaw = 44,
		AimWaistYaw = -32,
		AimWaistPitch = -4,
		LShoulderPitch = 62,
		LShoulderYaw = -42,
		LElbowPitch = 28,
		R6ReadyPitch = 74,
		R6AimPitch = 86,
		R6RightYaw = 18,
		R6LeftPitch = 82,
		R6LeftYaw = -36,
	},
	Marksman = {
		ReadyRShoulderPitch = 24,
		ReadyRElbowPitch = 52,
		ReadyRShoulderYaw = 44,
		ReadyWaistYaw = -28,
		ReadyGunYaw = 16,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 29,
		AimRElbowPitch = 62,
		AimRShoulderYaw = 46,
		AimWaistYaw = -35,
		AimWaistPitch = -3,
		LShoulderPitch = 64,
		LShoulderYaw = -44,
		LElbowPitch = 26,
		R6ReadyPitch = 75,
		R6AimPitch = 88,
		R6RightYaw = 20,
		R6LeftPitch = 84,
		R6LeftYaw = -38,
	},
	VoidReaper = {
		ReadyRShoulderPitch = 27,
		ReadyRElbowPitch = 50,
		ReadyRShoulderYaw = 42,
		ReadyWaistYaw = -26,
		ReadyGunYaw = 15,
		ReadyGripTilt = -5,
		AimRShoulderPitch = 31,
		AimRElbowPitch = 60,
		AimRShoulderYaw = 44,
		AimWaistYaw = -32,
		AimWaistPitch = -4,
		LShoulderPitch = 62,
		LShoulderYaw = -42,
		LElbowPitch = 28,
		R6ReadyPitch = 74,
		R6AimPitch = 86,
		R6RightYaw = 18,
		R6LeftPitch = 82,
		R6LeftYaw = -36,
	},
	HellfireMinigun = {
		-- Low-slung heavy rotary hip-fire brace (distinct from rifles!)
		ReadyRShoulderPitch = 8,
		ReadyRElbowPitch = 52,
		ReadyRShoulderYaw = 24,
		ReadyWaistYaw = -16,
		ReadyGunYaw = 8,
		ReadyGripTilt = -12,
		AimRShoulderPitch = 14,
		AimRElbowPitch = 58,
		AimRShoulderYaw = 28,
		AimWaistYaw = -22,
		AimWaistPitch = -6,
		LShoulderPitch = 42,
		LShoulderYaw = -34,
		LElbowPitch = 40,
		R6ReadyPitch = 56,
		R6AimPitch = 66,
		R6RightYaw = 14,
		R6LeftPitch = 64,
		R6LeftYaw = -28,
	},
	Thunderstrike = {
		ReadyRShoulderPitch = 25,
		ReadyRElbowPitch = 52,
		ReadyRShoulderYaw = 43,
		ReadyWaistYaw = -26,
		ReadyGunYaw = 16,
		ReadyGripTilt = -5,
		AimRShoulderPitch = 30,
		AimRElbowPitch = 61,
		AimRShoulderYaw = 45,
		AimWaistYaw = -32,
		AimWaistPitch = -4,
		LShoulderPitch = 63,
		LShoulderYaw = -42,
		LElbowPitch = 28,
		R6ReadyPitch = 74,
		R6AimPitch = 86,
		R6RightYaw = 19,
		R6LeftPitch = 82,
		R6LeftYaw = -36,
	},
	ShadowExecutioner = {
		ReadyRShoulderPitch = 23,
		ReadyRElbowPitch = 53,
		ReadyRShoulderYaw = 44,
		ReadyWaistYaw = -30,
		ReadyGunYaw = 16,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 28,
		AimRElbowPitch = 63,
		AimRShoulderYaw = 46,
		AimWaistYaw = -36,
		AimWaistPitch = -3,
		LShoulderPitch = 64,
		LShoulderYaw = -44,
		LElbowPitch = 25,
		R6ReadyPitch = 75,
		R6AimPitch = 88,
		R6RightYaw = 20,
		R6LeftPitch = 84,
		R6LeftYaw = -38,
	},
	ApocalypseLauncher = {
		-- Elevated heavy shoulder-mounted rocket launcher stance!
		ReadyRShoulderPitch = 36,
		ReadyRElbowPitch = 54,
		ReadyRShoulderYaw = 34,
		ReadyWaistYaw = -22,
		ReadyGunYaw = 12,
		ReadyGripTilt = -3,
		AimRShoulderPitch = 44,
		AimRElbowPitch = 60,
		AimRShoulderYaw = 36,
		AimWaistYaw = -28,
		AimWaistPitch = -2,
		LShoulderPitch = 70,
		LShoulderYaw = -38,
		LElbowPitch = 30,
		R6ReadyPitch = 82,
		R6AimPitch = 94,
		R6RightYaw = 16,
		R6LeftPitch = 86,
		R6LeftYaw = -32,
	},
	KrissVector = {
		-- Compact high-ready CQB tactical PDW stance
		ReadyRShoulderPitch = 28,
		ReadyRElbowPitch = 56,
		ReadyRShoulderYaw = 38,
		ReadyWaistYaw = -22,
		ReadyGunYaw = 14,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 34,
		AimRElbowPitch = 64,
		AimRShoulderYaw = 40,
		AimWaistYaw = -28,
		AimWaistPitch = -4,
		LShoulderPitch = 60,
		LShoulderYaw = -38,
		LElbowPitch = 32,
		R6ReadyPitch = 74,
		R6AimPitch = 85,
		R6RightYaw = 16,
		R6LeftPitch = 80,
		R6LeftYaw = -34,
	},
	HyperionRailgun = {
		-- Heavy braced electromagnetic railcannon stance
		ReadyRShoulderPitch = 24,
		ReadyRElbowPitch = 52,
		ReadyRShoulderYaw = 44,
		ReadyWaistYaw = -30,
		ReadyGunYaw = 16,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 29,
		AimRElbowPitch = 62,
		AimRShoulderYaw = 46,
		AimWaistYaw = -36,
		AimWaistPitch = -3,
		LShoulderPitch = 65,
		LShoulderYaw = -44,
		LElbowPitch = 25,
		R6ReadyPitch = 76,
		R6AimPitch = 89,
		R6RightYaw = 20,
		R6LeftPitch = 85,
		R6LeftYaw = -38,
	},
	AutoShotgun = {
		-- Heavy tactical combat shotgun shoulder brace
		ReadyRShoulderPitch = 24,
		ReadyRElbowPitch = 50,
		ReadyRShoulderYaw = 40,
		ReadyWaistYaw = -26,
		ReadyGunYaw = 15,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 30,
		AimRElbowPitch = 60,
		AimRShoulderYaw = 42,
		AimWaistYaw = -32,
		AimWaistPitch = -4,
		LShoulderPitch = 62,
		LShoulderYaw = -42,
		LElbowPitch = 28,
		R6ReadyPitch = 74,
		R6AimPitch = 86,
		R6RightYaw = 18,
		R6LeftPitch = 82,
		R6LeftYaw = -36,
	},
	HeavyLMG = {
		-- Low-braced belt-fed squad automatic machine gun stance
		ReadyRShoulderPitch = 14,
		ReadyRElbowPitch = 40,
		ReadyRShoulderYaw = 30,
		ReadyWaistYaw = -20,
		ReadyGunYaw = 10,
		ReadyGripTilt = -8,
		AimRShoulderPitch = 20,
		AimRElbowPitch = 48,
		AimRShoulderYaw = 34,
		AimWaistYaw = -26,
		AimWaistPitch = -3,
		LShoulderPitch = 52,
		LShoulderYaw = -34,
		LElbowPitch = 34,
		R6ReadyPitch = 62,
		R6AimPitch = 74,
		R6RightYaw = 14,
		R6LeftPitch = 70,
		R6LeftYaw = -28,
	},
	CryoCannon = {
		-- Forward-balanced twin-tank cryo cannon stance
		ReadyRShoulderPitch = 22,
		ReadyRElbowPitch = 48,
		ReadyRShoulderYaw = 38,
		ReadyWaistYaw = -26,
		ReadyGunYaw = 14,
		ReadyGripTilt = -5,
		AimRShoulderPitch = 28,
		AimRElbowPitch = 58,
		AimRShoulderYaw = 42,
		AimWaistYaw = -32,
		AimWaistPitch = -3,
		LShoulderPitch = 60,
		LShoulderYaw = -40,
		LElbowPitch = 28,
		R6ReadyPitch = 72,
		R6AimPitch = 84,
		R6RightYaw = 16,
		R6LeftPitch = 80,
		R6LeftYaw = -34,
	},
	SolarisLance = {
		-- Precision high-output solar lance stance
		ReadyRShoulderPitch = 26,
		ReadyRElbowPitch = 54,
		ReadyRShoulderYaw = 44,
		ReadyWaistYaw = -30,
		ReadyGunYaw = 16,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 31,
		AimRElbowPitch = 63,
		AimRShoulderYaw = 46,
		AimWaistYaw = -36,
		AimWaistPitch = -3,
		LShoulderPitch = 66,
		LShoulderYaw = -44,
		LElbowPitch = 24,
		R6ReadyPitch = 76,
		R6AimPitch = 89,
		R6RightYaw = 20,
		R6LeftPitch = 85,
		R6LeftYaw = -38,
	},
	ScarHeavy = {
		-- Suppressed 7.62 NATO tactical battle rifle shoulder stance
		ReadyRShoulderPitch = 25,
		ReadyRElbowPitch = 51,
		ReadyRShoulderYaw = 43,
		ReadyWaistYaw = -27,
		ReadyGunYaw = 15,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 30,
		AimRElbowPitch = 61,
		AimRShoulderYaw = 45,
		AimWaistYaw = -33,
		AimWaistPitch = -3,
		LShoulderPitch = 63,
		LShoulderYaw = -43,
		LElbowPitch = 26,
		R6ReadyPitch = 75,
		R6AimPitch = 87,
		R6RightYaw = 19,
		R6LeftPitch = 83,
		R6LeftYaw = -37,
	},
	NemesisGauss = {
		-- Heavy twin-rail tungsten Gauss Cannon braced stance
		ReadyRShoulderPitch = 22,
		ReadyRElbowPitch = 50,
		ReadyRShoulderYaw = 44,
		ReadyWaistYaw = -30,
		ReadyGunYaw = 16,
		ReadyGripTilt = -5,
		AimRShoulderPitch = 28,
		AimRElbowPitch = 60,
		AimRShoulderYaw = 46,
		AimWaistYaw = -36,
		AimWaistPitch = -3,
		LShoulderPitch = 65,
		LShoulderYaw = -44,
		LElbowPitch = 24,
		R6ReadyPitch = 76,
		R6AimPitch = 89,
		R6RightYaw = 20,
		R6LeftPitch = 85,
		R6LeftYaw = -38,
	},
	BarrettM82 = {
		-- Heavy .50 BMG anti-materiel precision sniper shoulder brace
		ReadyRShoulderPitch = 22,
		ReadyRElbowPitch = 53,
		ReadyRShoulderYaw = 45,
		ReadyWaistYaw = -31,
		ReadyGunYaw = 16,
		ReadyGripTilt = -4,
		AimRShoulderPitch = 27,
		AimRElbowPitch = 63,
		AimRShoulderYaw = 47,
		AimWaistYaw = -36,
		AimWaistPitch = -3,
		LShoulderPitch = 65,
		LShoulderYaw = -45,
		LElbowPitch = 24,
		R6ReadyPitch = 76,
		R6AimPitch = 89,
		R6RightYaw = 20,
		R6LeftPitch = 85,
		R6LeftYaw = -38,
	},
	AegisValkyrie = {
		-- Low-slung twin-grip M134 Vulcan rotary hip-fire brace
		ReadyRShoulderPitch = 9,
		ReadyRElbowPitch = 50,
		ReadyRShoulderYaw = 26,
		ReadyWaistYaw = -18,
		ReadyGunYaw = 8,
		ReadyGripTilt = -11,
		AimRShoulderPitch = 15,
		AimRElbowPitch = 56,
		AimRShoulderYaw = 30,
		AimWaistYaw = -24,
		AimWaistPitch = -5,
		LShoulderPitch = 44,
		LShoulderYaw = -34,
		LElbowPitch = 38,
		R6ReadyPitch = 58,
		R6AimPitch = 68,
		R6RightYaw = 14,
		R6LeftPitch = 66,
		R6LeftYaw = -28,
	},
}

type AnimState = {
	RecoilDeg: number,
	LastFireAt: number,
	LastAimWorldPos: Vector3?,
	AimBlend: number,
	ReloadBlend: number,
	SprintBlend: number,
	AimPitchDeg: number,
	ReloadPhase: number,
	BobPhase: number,
	EquipBlend: number,
	PumpPhase: number,
	IKShoulderCF: CFrame?,
	IKElbowRad: number,
	EquippedModel: Model?,
}

local animStates: { [number]: AnimState } = {}

-- Supports BOTH modern Roblox R15 AnimationConstraint rigs and classic Motor6D rigs!
local function isAnimJoint(inst: Instance?): boolean
	return inst ~= nil and (inst:IsA("Motor6D") or inst:IsA("AnimationConstraint"))
end

local function getJointC0(joint: Instance): CFrame
	if joint:IsA("Motor6D") then
		return joint.C0
	elseif joint:IsA("AnimationConstraint") and joint.Attachment0 then
		return joint.Attachment0.CFrame
	end
	return CFrame.identity
end

local function getJointC1(joint: Instance): CFrame
	if joint:IsA("Motor6D") then
		return joint.C1
	elseif joint:IsA("AnimationConstraint") and joint.Attachment1 then
		return joint.Attachment1.CFrame
	end
	return CFrame.identity
end

local function setJointTransform(joint: Instance?, cf: CFrame)
	if not joint then
		return
	end
	if joint:IsA("Motor6D") then
		joint.Transform = cf
	elseif joint:IsA("AnimationConstraint") then
		joint.Transform = cf
	end
end

local function getJointTransform(joint: Instance?): CFrame
	if not joint then
		return CFrame.identity
	end
	if joint:IsA("Motor6D") then
		return joint.Transform
	elseif joint:IsA("AnimationConstraint") then
		return joint.Transform
	end
	return CFrame.identity
end

local function getAnimState(userId: number): AnimState
	local st = animStates[userId]
	if st then
		return st
	end
	local created: AnimState = {
		RecoilDeg = 0,
		LastFireAt = 0,
		LastAimWorldPos = nil,
		AimBlend = 0,
		ReloadBlend = 0,
		SprintBlend = 0,
		AimPitchDeg = 0,
		ReloadPhase = 0,
		BobPhase = 0,
		EquipBlend = 0,
		PumpPhase = 0,
		IKShoulderCF = nil,
		IKElbowRad = math.rad(28),
		EquippedModel = nil,
	}
	animStates[userId] = created
	return created
end

Players.PlayerRemoving:Connect(function(player)
	animStates[player.UserId] = nil
end)

-- Trigger visible recoil kick + active firing aim stance for any player who fires
fireWeaponRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	local uid = payload.ShooterUserId
	if typeof(uid) ~= "number" or uid <= 0 then
		return
	end
	local weaponId = payload.WeaponId
	local cfg = (typeof(weaponId) == "string") and GameConfig.Weapons[weaponId] or nil
	local kick = (cfg and cfg.RecoilKickDeg) or 12

	local st = getAnimState(uid)
	st.RecoilDeg = math.min(34, st.RecoilDeg + kick * 1.15)
	st.LastFireAt = os.clock()
	if weaponId == "Shotgun" then
		st.PumpPhase = 1.0
	end
	if typeof(payload.Pellets) == "table" and payload.Pellets[1] and typeof(payload.Pellets[1].EndPos) == "Vector3" then
		st.LastAimWorldPos = payload.Pellets[1].EndPos
	end
end)

local function lerpNum(a: number, b: number, alpha: number): number
	return a + (b - a) * math.clamp(alpha, 0, 1)
end

-- Exact 3D two-bone IK solver for R15 Left Arm (supports both AnimationConstraint & Motor6D).
-- Compensates for blocky R15 LeftUpperArm lateral shoulder offset (Attachment1.X = +0.50)
-- and constrains the elbow to bend naturally DOWN and OUTWARD (never up in front of the face).
local function solveLeftArmIK(
	upperTorsoCF: CFrame,
	lsC0: CFrame,
	lsC1: CFrame,
	leC0: CFrame,
	leC1: CFrame,
	lwC0: CFrame,
	lwC1: CFrame,
	targetWorld: Vector3
): (CFrame?, number?)
	local sCF = upperTorsoCF * lsC0
	local targetLocal = sCF:PointToObjectSpace(targetWorld)

	local vUpperRest = lsC1:PointToObjectSpace(leC0.Position)
	local vLowerRest = leC1:PointToObjectSpace(lwC0.Position)
	local handPalmDrop = math.max(0.08, math.abs(lwC1.Position.Y))
	local L1 = math.abs(vUpperRest.Y)
	local L2 = math.abs(vLowerRest.Y) + handPalmDrop

	if L1 < 0.05 or L2 < 0.05 or targetLocal.Magnitude < 0.05 then
		return nil, nil
	end

	local lateralOffset = Vector3.new(vUpperRest.X, 0, vUpperRest.Z)
	local pole = Vector3.new(-0.42, -0.90, 0.14).Unit

	local shRot = CFrame.identity
	local elbowAngle = math.rad(25)
	local P = targetLocal

	for _ = 1, 2 do
		local dist = P.Magnitude
		if dist < 0.05 then
			return nil, nil
		end
		local uTarget = P / dist
		local d = math.clamp(dist, math.abs(L1 - L2) + 0.04, L1 + L2 - 0.02)

		local bendDir = pole - uTarget * pole:Dot(uTarget)
		if bendDir.Magnitude < 1e-4 then
			bendDir = Vector3.new(0, -1, 0)
		else
			bendDir = bendDir.Unit
		end

		local cosSh = math.clamp((L1 * L1 + d * d - L2 * L2) / (2 * L1 * d), -1, 1)
		local sinSh = math.sqrt(math.max(0, 1 - cosSh * cosSh))
		local elbowPos = (uTarget * cosSh + bendDir * sinSh) * L1
		local handPos = uTarget * d

		local upperDir = elbowPos.Unit
		local lowerVec = handPos - elbowPos
		if lowerVec.Magnitude < 1e-4 then
			return nil, nil
		end
		local lowerDir = lowerVec.Unit

		local dotUL = math.clamp(upperDir:Dot(lowerDir), -1, 1)
		elbowAngle = math.acos(dotUL)

		local bendForward = lowerDir - upperDir * dotUL
		if bendForward.Magnitude < 1e-4 then
			bendForward = -bendDir
		else
			bendForward = bendForward.Unit
		end

		local yAxis = -upperDir
		local zAxis = -bendForward
		local xAxis = yAxis:Cross(zAxis)
		if xAxis.Magnitude < 1e-4 then
			return nil, nil
		end
		xAxis = xAxis.Unit
		zAxis = xAxis:Cross(yAxis).Unit

		shRot = CFrame.fromMatrix(Vector3.zero, xAxis, yAxis, zAxis)
		P = targetLocal - shRot:VectorToWorldSpace(lateralOffset)
	end

	return shRot, math.clamp(elbowAngle, math.rad(6), math.rad(132))
end

local function updateCharacterPose(player: Player, dt: number)
	local char = player.Character
	if not char then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end

	local weaponModel = char:FindFirstChild("EquippedWeapon")
	if not weaponModel or not weaponModel:IsA("Model") then
		return
	end

	local weaponIdAttr = char:GetAttribute("ActiveWeapon") or weaponModel:GetAttribute("WeaponId")
	local weaponId = (typeof(weaponIdAttr) == "string" and STANCES[weaponIdAttr]) and weaponIdAttr or "Pistol"
	local stance = STANCES[weaponId]

	local st = getAnimState(player.UserId)
	local now = os.clock()

	-- Equip raise transition
	if st.EquippedModel ~= weaponModel then
		st.EquippedModel = weaponModel
		st.EquipBlend = 1
		st.IKShoulderCF = nil
		st.IKElbowRad = math.rad(stance.LElbowPitch)
	end
	st.EquipBlend = lerpNum(st.EquipBlend, 0, dt * 6)
	local eq = st.EquipBlend

	-- Recoil & shotgun pump recovery
	st.RecoilDeg = lerpNum(st.RecoilDeg, 0, dt * 13)
	st.PumpPhase = math.max(0, st.PumpPhase - dt * 2.6)
	local pumpPull = math.sin(st.PumpPhase * math.pi) * 18

	-- Reload animation blend
	local isReloading = (char:GetAttribute("IsReloading") == true)
	st.ReloadBlend = lerpNum(st.ReloadBlend, isReloading and 1 or 0, dt * 11)
	if isReloading then
		st.ReloadPhase += dt * 5.8
	else
		st.ReloadPhase = 0
	end

	-- Active Firing / Aiming Stance blend (raises firmly when clicking/holding LMB or right after firing!)
	local localHoldingFire = (player == localPlayer and localPlayer:GetAttribute("IsFiringHeld") == true)
	local recentlyFired = (now - st.LastFireAt) < 0.70
	local isAiming = (localHoldingFire or recentlyFired) and (not isReloading)
	st.AimBlend = lerpNum(st.AimBlend, isAiming and 1 or 0, dt * (isAiming and 18 or 7))

	-- Sprint tactical carry blend (snaps instantly to firing aim when shooting)
	local horizSpeed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
	local isSprintingAttr = (char:GetAttribute("IsSprinting") == true)
	local sprintActive = isSprintingAttr and horizSpeed > 3.5 and (not isReloading) and (not isAiming)
	st.SprintBlend = lerpNum(st.SprintBlend, sprintActive and 1 or 0, dt * 10)

	-- Rhythmic walk / sprint sway & idle breathing
	if horizSpeed > 1.2 then
		st.BobPhase += dt * (isSprintingAttr and 13.5 or 7.5)
	end
	local moveFactor = math.clamp(horizSpeed / 16, 0, 1.5)
	local bobY = math.sin(st.BobPhase * 2) * 1.3 * moveFactor
	local bobX = math.cos(st.BobPhase) * 2.0 * moveFactor
	local idleFactor = 1 - math.clamp(horizSpeed / 4, 0, 1)
	local breathY = math.sin(now * 1.5) * 0.8 * idleFactor
	local breathX = math.cos(now * 1.1) * 0.5 * idleFactor

	-- Vertical aim pitch: tracks actual target elevation while firing (or camera pitch)
	local targetPitch = 0
	if player == localPlayer then
		local aimTargetAttr = localPlayer:GetAttribute("LiveAimPoint")
		local aimPos: Vector3? = (typeof(aimTargetAttr) == "Vector3") and aimTargetAttr or st.LastAimWorldPos
		if isAiming and aimPos then
			local delta = aimPos - (root.Position + Vector3.new(0, 1.3, 0))
			if delta.Magnitude > 1.5 then
				targetPitch = math.clamp(math.deg(math.asin(math.clamp(delta.Unit.Y, -0.75, 0.75))), -30, 35)
			end
		else
			local cam = Workspace.CurrentCamera
			if cam then
				targetPitch = math.clamp(math.deg(math.asin(math.clamp(cam.CFrame.LookVector.Y, -0.7, 0.7))), -22, 26) * 0.55
			end
		end
	elseif isAiming and st.LastAimWorldPos then
		local delta = st.LastAimWorldPos - (root.Position + Vector3.new(0, 1.3, 0))
		if delta.Magnitude > 1.5 then
			targetPitch = math.clamp(math.deg(math.asin(math.clamp(delta.Unit.Y, -0.75, 0.75))), -30, 35)
		end
	end
	st.AimPitchDeg = lerpNum(st.AimPitchDeg, targetPitch * (1 - st.SprintBlend * 0.8) * (1 - st.ReloadBlend), dt * 16)

	local ab = st.AimBlend
	local rb = st.ReloadBlend
	local sb = st.SprintBlend
	local recoil = st.RecoilDeg
	local reloadDip = math.sin(st.ReloadPhase) * 16 * rb

	-- Apply transforms for R15 (AnimationConstraint OR Motor6D) vs R6
	local rightUpperArm = char:FindFirstChild("RightUpperArm")
	if rightUpperArm then
		-- ==================== R15 RIG (AnimationConstraint & Motor6D) ====================
		local rShoulder = rightUpperArm:FindFirstChild("RightShoulder")
		local rLower = char:FindFirstChild("RightLowerArm")
		local rElbow = rLower and rLower:FindFirstChild("RightElbow")
		local rHand = char:FindFirstChild("RightHand")
		local rWrist = rHand and rHand:FindFirstChild("RightWrist")

		local lUpper = char:FindFirstChild("LeftUpperArm")
		local lShoulder = lUpper and lUpper:FindFirstChild("LeftShoulder")
		local lLower = char:FindFirstChild("LeftLowerArm")
		local lElbow = lLower and lLower:FindFirstChild("LeftElbow")
		local lHand = char:FindFirstChild("LeftHand")
		local lWrist = lHand and lHand:FindFirstChild("LeftWrist")

		local upperTorso = char:FindFirstChild("UpperTorso")
		local lowerTorso = char:FindFirstChild("LowerTorso")
		local waist = upperTorso and upperTorso:FindFirstChild("Waist")
		local head = char:FindFirstChild("Head")
		local neck = head and head:FindFirstChild("Neck")

		-- 1. Bladed upper-torso twist — explicitly cancels Roblox R15 LowerTorso idle/walk yaw & pitch
		--    so UpperTorso and the weapon barrel ALWAYS align dead straight with HumanoidRootPart!
		local ltRelPitch, ltRelYaw = 0, 0
		if lowerTorso and lowerTorso:IsA("BasePart") then
			local ltRel = root.CFrame:ToObjectSpace(lowerTorso.CFrame)
			local rx, ry, _ = ltRel:ToEulerAnglesYXZ()
			ltRelPitch = math.deg(rx)
			ltRelYaw = math.deg(ry)
		end

		local targetWaistYaw = lerpNum(stance.ReadyWaistYaw, stance.AimWaistYaw, ab) * (1 - sb * 0.75) * (1 - rb * 0.5)
		local targetWaistPitch = lerpNum(0, stance.AimWaistPitch, ab) + recoil * 0.14 + breathY * 0.35
		if isSprintingAttr and horizSpeed > 3.5 and not isAiming then
			local sprintLean = -12 * math.clamp(horizSpeed / GameConfig.Movement.SprintSpeed, 0.3, 1)
			targetWaistPitch = lerpNum(targetWaistPitch, sprintLean, sb)
		end
		local waistYaw = targetWaistYaw - ltRelYaw
		local waistPitch = targetWaistPitch - ltRelPitch
		local waistCF = CFrame.Angles(0, math.rad(waistYaw), 0) * CFrame.Angles(math.rad(waistPitch), 0, math.rad(bobX * 0.35))
		if isAnimJoint(waist) then
			setJointTransform(waist, waistCF)
		end

		-- Counter-rotate Neck relative to targetWaistYaw so head looks dead straight down the sights!
		if isAnimJoint(neck) then
			local neckYaw = -targetWaistYaw * (0.85 + 0.15 * ab)
			local neckPitch = math.clamp(st.AimPitchDeg * 0.45 - targetWaistPitch * 0.5, -20, 22)
			local neckRoll = -5 * ab -- subtle cheek-weld tilt when aiming
			setJointTransform(neck, CFrame.Angles(math.rad(neckPitch), math.rad(neckYaw), math.rad(neckRoll)))
		end

		-- 2. Right (trigger) arm: clean Ready hold -> crisp Raised Firing/Aiming stance
		local baseRShoulderPitch = lerpNum(stance.ReadyRShoulderPitch, stance.AimRShoulderPitch, ab)
		local baseRElbowPitch = lerpNum(stance.ReadyRElbowPitch, stance.AimRElbowPitch, ab)
		local baseRShoulderYaw = lerpNum(stance.ReadyRShoulderYaw, stance.AimRShoulderYaw, ab)

		local rPitch = baseRShoulderPitch + st.AimPitchDeg + recoil * 0.55 - sb * 18 - rb * 12 + bobY * (0.3 + sb * 0.7) + breathY - eq * 36
		local rYaw = baseRShoulderYaw + sb * 14 + rb * 10 + bobX * sb * 0.7 + breathX + eq * 14
		local rElbowPitch = baseRElbowPitch + recoil * 0.28 + sb * 14 + rb * 14 + eq * 18

		local rShoulderCF = CFrame.Angles(0, math.rad(rYaw), 0) * CFrame.Angles(math.rad(rPitch), 0, 0)
		local rElbowCF = CFrame.Angles(math.rad(rElbowPitch), 0, 0)
		local rWristCF = CFrame.identity

		if isAnimJoint(rShoulder) then
			setJointTransform(rShoulder, rShoulderCF)
		end
		if isAnimJoint(rElbow) then
			setJointTransform(rElbow, rElbowCF)
		end
		if isAnimJoint(rWrist) then
			setJointTransform(rWrist, rWristCF)
		end

		-- 3. WeaponGrip Motor6D: counter-rotates (rYaw + targetWaistYaw) so muzzle points DEAD STRAIGHT
		--    along HumanoidRootPart.LookVector when firing, and sits in natural low-ready when idle.
		local gripMotor: Motor6D? = nil
		local gripTransform = CFrame.identity
		if rHand then
			local gm = rHand:FindFirstChild("WeaponGrip")
			if gm and gm:IsA("Motor6D") then
				gripMotor = gm
				local readyGunYaw = stance.ReadyGunYaw * (1 - ab)
				local counterYaw = -(rYaw + targetWaistYaw) + readyGunYaw + sb * 32 + rb * 22
				local readyTilt = stance.ReadyGripTilt * (1 - ab)
				local gunPitch = readyTilt + recoil * 0.85 - rb * 16
				local gunRoll = rb * 32 + sb * 14 + (1 - ab) * 4
				local recoilZ = math.min(0.38, recoil * 0.016)
				gripTransform = CFrame.new(0, 0, recoilZ)
					* CFrame.Angles(math.rad(gunPitch), math.rad(counterYaw), math.rad(gunRoll))
				gm.Transform = gripTransform
			end
		end

		-- 4. Left (support) arm: exact 3D two-bone IK using current-frame FK (ZERO frame lag!)
		local fallbackLPitch = lerpNum(stance.LShoulderPitch - 10, stance.LShoulderPitch, ab)
			+ st.AimPitchDeg
			+ recoil * 0.45
			- sb * 16
			- rb * 24
			+ reloadDip
			+ bobY * (0.3 + sb * 0.7)
			+ breathY
			- eq * 30
		local fallbackLYaw = stance.LShoulderYaw - sb * 10 - rb * 12 + bobX * sb * 0.6 + breathX + eq * 12
		local fallbackLElbow = stance.LElbowPitch + sb * 12 + rb * 28 + eq * 18

		local lShoulderCF = CFrame.Angles(0, math.rad(fallbackLYaw), 0) * CFrame.Angles(math.rad(fallbackLPitch), 0, 0)
		local lElbowRad = math.rad(fallbackLElbow)

		local supportOffset = weaponModel:GetAttribute("SupportGripOffset")
		if
			gripMotor
			and typeof(supportOffset) == "Vector3"
			and isAnimJoint(lShoulder)
			and isAnimJoint(lElbow)
			and isAnimJoint(lWrist)
			and isAnimJoint(rShoulder)
			and isAnimJoint(rElbow)
			and isAnimJoint(rWrist)
			and upperTorso
			and upperTorso:IsA("BasePart")
		then
			-- Compute EXACT current-frame UpperTorso & Grip CFrames via FK so left hand stays
			-- 100% locked onto the foregrip/pump/handguard even during rapid turns and recoil!
			local curUpperTorsoCF = upperTorso.CFrame
			if lowerTorso and lowerTorso:IsA("BasePart") and isAnimJoint(waist) then
				curUpperTorsoCF = lowerTorso.CFrame
					* getJointC0(waist :: Instance)
					* waistCF
					* getJointC1(waist :: Instance):Inverse()
			end
			local curRUpperCF = curUpperTorsoCF
				* getJointC0(rShoulder :: Instance)
				* rShoulderCF
				* getJointC1(rShoulder :: Instance):Inverse()
			local curRLowerCF = curRUpperCF
				* getJointC0(rElbow :: Instance)
				* rElbowCF
				* getJointC1(rElbow :: Instance):Inverse()
			local curRHandCF = curRLowerCF
				* getJointC0(rWrist :: Instance)
				* rWristCF
				* getJointC1(rWrist :: Instance):Inverse()
			local curGripCF = curRHandCF * gripMotor.C0 * gripTransform * gripMotor.C1:Inverse()

			-- Animate Shotgun pump sliding back & forth along +Z on the barrel!
			local pumpSlideZ = (weaponId == "Shotgun") and (math.sin(st.PumpPhase * math.pi) * 0.36) or 0
			local targetWorld = curGripCF:PointToWorldSpace(supportOffset + Vector3.new(0, 0, pumpSlideZ))

			local solvedSh, solvedEl = solveLeftArmIK(
				curUpperTorsoCF,
				getJointC0(lShoulder :: Instance),
				getJointC1(lShoulder :: Instance),
				getJointC0(lElbow :: Instance),
				getJointC1(lElbow :: Instance),
				getJointC0(lWrist :: Instance),
				getJointC1(lWrist :: Instance),
				targetWorld
			)
			if solvedSh and solvedEl then
				if st.IKShoulderCF then
					local alpha = math.clamp(dt * 24, 0, 1)
					st.IKShoulderCF = st.IKShoulderCF:Lerp(solvedSh, alpha)
					st.IKElbowRad = lerpNum(st.IKElbowRad, solvedEl, alpha)
				else
					st.IKShoulderCF = solvedSh
					st.IKElbowRad = solvedEl
				end

				local ikWeight = (1 - rb) * (1 - sb * 0.75) * (1 - eq)
				lShoulderCF = lShoulderCF:Lerp(st.IKShoulderCF :: CFrame, ikWeight)
				lElbowRad = lerpNum(lElbowRad, st.IKElbowRad, ikWeight)
			end
		end

		if isAnimJoint(lShoulder) then
			setJointTransform(lShoulder, lShoulderCF)
		end
		if isAnimJoint(lElbow) then
			setJointTransform(lElbow, CFrame.Angles(lElbowRad, 0, 0))
		end
		if isAnimJoint(lWrist) then
			setJointTransform(lWrist, CFrame.Angles(math.rad(-8), 0, math.rad(10)))
		end
	else
		-- ==================== R6 RIG ====================
		local torso = char:FindFirstChild("Torso")
		local rArm = char:FindFirstChild("Right Arm")
		if not torso then
			return
		end

		local rShoulder = torso:FindFirstChild("Right Shoulder")
		local lShoulder = torso:FindFirstChild("Left Shoulder")
		local rootJoint = root:FindFirstChild("RootJoint")

		local baseR6Pitch = lerpNum(stance.R6ReadyPitch, stance.R6AimPitch, ab)
		local rPitch = baseR6Pitch + st.AimPitchDeg + recoil * 0.65 - sb * 18 - rb * 12 + bobY * (0.35 + sb * 0.75) + breathY - eq * 36
		local rYaw = stance.R6RightYaw + sb * 20 + rb * 14 + bobX * sb * 0.8 + breathX + eq * 18

		local lPitch = lerpNum(stance.R6LeftPitch - 14, stance.R6LeftPitch, ab)
			+ st.AimPitchDeg
			+ recoil * 0.45
			- sb * 18
			- rb * 24
			+ reloadDip
			- pumpPull * 0.4
			+ bobY * (0.35 + sb * 0.75)
			+ breathY
			- eq * 30
		local lYaw = stance.R6LeftYaw - sb * 12 - rb * 14 + bobX * sb * 0.6 + breathX + eq * 14

		if isAnimJoint(rShoulder) then
			setJointTransform(rShoulder, CFrame.Angles(0, math.rad(rYaw), 0) * CFrame.Angles(0, 0, math.rad(rPitch)))
		end
		if isAnimJoint(lShoulder) then
			setJointTransform(lShoulder, CFrame.Angles(0, math.rad(lYaw), 0) * CFrame.Angles(0, 0, math.rad(-lPitch)))
		end

		if isAnimJoint(rootJoint) and (isSprintingAttr and horizSpeed > 3.5 and not isAiming) then
			local leanDeg = 10 * math.clamp(horizSpeed / GameConfig.Movement.SprintSpeed, 0.3, 1)
			setJointTransform(rootJoint, getJointTransform(rootJoint) * CFrame.Angles(math.rad(leanDeg), 0, 0))
		end

		if rArm then
			local gripMotor = rArm:FindFirstChild("WeaponGrip")
			if gripMotor and gripMotor:IsA("Motor6D") then
				local counterYaw = -rYaw + sb * 32 + rb * 20
				local readyTilt = -8 * (1 - ab)
				local gunPitch = readyTilt + recoil * 0.78 - rb * 16
				local gunRoll = rb * 32 + sb * 16
				local recoilZ = math.min(0.36, recoil * 0.015)
				gripMotor.Transform = CFrame.new(0, 0, recoilZ)
					* CFrame.Angles(math.rad(gunPitch), math.rad(counterYaw), math.rad(gunRoll))
			end
		end
	end
end

RunService.PreSimulation:Connect(function(dt)
	for _, player in ipairs(Players:GetPlayers()) do
		updateCharacterPose(player, dt)
	end
end)


