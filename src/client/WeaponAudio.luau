--!strict
-- WeaponAudio.luau
-- 3D positional, gun-specific sound effects for Pistol, SMG, Shotgun, Rifle, and Turrets.
-- Handles firing, reload, empty magazine clicks, equip/unequip audio with distance rolloff,
-- DSP shaping per weapon category, voice limits, and anti-overlap throttling.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local WeaponAudio = {}

type SoundSpec = {
	SoundId: string,
	Volume: number?,
	PlaybackSpeed: number?,
	Duration: number?,
	RollOffMin: number?,
	RollOffMax: number?,
	LowGain: number?,
	MidGain: number?,
	HighGain: number?,
	Distortion: number?,
}

-- Per-owner voice & throttle tracking to prevent duplicate or muddy overlapping audio
local activeChannelSounds: { [string]: { [string]: Sound } } = {}
local activeFireVoices: { [string]: { Sound } } = {}
local lastFireSoundAt: { [string]: number } = {}
local lastHitAudioAt = 0
local lastBaseAlertAt = 0
local preloaded = false

local function ensureVfxFolder(): Folder
	local existing = Workspace:FindFirstChild("VFX")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "VFX"
	folder.Parent = Workspace
	return folder
end

function WeaponAudio.Preload()
	if preloaded then
		return
	end
	preloaded = true

	task.spawn(function()
		local seen: { [string]: boolean } = {}
		local preloadInstances: { Instance } = {}

		local function registerId(id: string?)
			if typeof(id) == "string" and id ~= "" and not seen[id] then
				seen[id] = true
				local s = Instance.new("Sound")
				s.SoundId = id
				table.insert(preloadInstances, s)
			end
		end

		for _, cfg in pairs(GameConfig.Weapons) do
			if cfg.Sounds then
				for _, spec in pairs(cfg.Sounds) do
					registerId(spec.SoundId)
				end
			end
		end
		if GameConfig.Turret and GameConfig.Turret.FireSound then
			registerId(GameConfig.Turret.FireSound.SoundId)
		end

		pcall(function()
			ContentProvider:PreloadAsync(preloadInstances)
		end)
		for _, inst in ipairs(preloadInstances) do
			inst:Destroy()
		end
	end)
end

local function findPlayerSoundParent(userId: number, preferMuzzle: boolean): Instance?
	local player = Players:GetPlayerByUserId(userId)
	if not player or not player.Character then
		return nil
	end
	local char = player.Character
	local gun = char:FindFirstChild("EquippedWeapon")
	if gun then
		if preferMuzzle then
			local muzzle = gun:FindFirstChild("Muzzle")
			if muzzle and muzzle:IsA("BasePart") then
				return muzzle
			end
		end
		local body = gun:FindFirstChild("Body")
		if body and body:IsA("BasePart") then
			return body
		end
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function createWorldEmitter(pos: Vector3): Part
	local emitter = Instance.new("Part")
	emitter.Name = "AudioEmitter"
	emitter.Anchored = true
	emitter.CanCollide = false
	emitter.CanQuery = false
	emitter.CastShadow = false
	emitter.Transparency = 1
	emitter.Size = Vector3.new(0.2, 0.2, 0.2)
	emitter.CFrame = CFrame.new(pos)
	emitter.Parent = ensureVfxFolder()
	return emitter
end

local function configureSound(spec: SoundSpec, parent: Instance, jitterPitch: boolean): Sound
	local sound = Instance.new("Sound")
	sound.SoundId = spec.SoundId
	sound.Volume = spec.Volume or 0.8
	local baseSpeed = spec.PlaybackSpeed or 1.0
	if jitterPitch then
		baseSpeed *= (0.97 + math.random() * 0.06)
	end
	sound.PlaybackSpeed = baseSpeed
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = spec.RollOffMin or 12
	sound.RollOffMaxDistance = spec.RollOffMax or 130
	sound.Looped = false

	-- Weapon-category EQ shaping for unmistakably distinct sound signatures
	if spec.LowGain or spec.MidGain or spec.HighGain then
		local eq = Instance.new("EqualizerSoundEffect")
		eq.LowGain = spec.LowGain or 0
		eq.MidGain = spec.MidGain or 0
		eq.HighGain = spec.HighGain or 0
		eq.Parent = sound
	end

	if spec.Distortion and spec.Distortion > 0 then
		local dist = Instance.new("DistortionSoundEffect")
		dist.Level = math.clamp(spec.Distortion, 0, 0.9)
		dist.Parent = sound
	end

	sound.Parent = parent
	return sound
end

local function cleanupSoundAfter(sound: Sound, tempEmitter: Part?, maxDuration: number)
	local cleaned = false
	local function dispose()
		if cleaned then
			return
		end
		cleaned = true
		if sound.Parent then
			sound:Stop()
			sound:Destroy()
		end
		if tempEmitter and tempEmitter.Parent then
			tempEmitter:Destroy()
		end
	end

	sound.Ended:Connect(dispose)
	task.delay(maxDuration, dispose)
end

function WeaponAudio.StopChannel(ownerKey: string, channel: string)
	local channels = activeChannelSounds[ownerKey]
	if not channels then
		return
	end
	local existing = channels[channel]
	if existing then
		channels[channel] = nil
		if existing.Parent then
			existing:Stop()
			existing:Destroy()
		end
	end
end

function WeaponAudio.PlayFire(weaponId: string, shooterUserId: number, worldPos: Vector3?)
	local spec: SoundSpec? = nil
	local minInterval = 0.065

	if weaponId == "Turret" then
		spec = GameConfig.Turret.FireSound
		-- Keep throttle below Lv.5 Hyper-Laser Turret's 0.14s fire interval
		minInterval = 0.105
	else
		local cfg = GameConfig.Weapons[weaponId]
		if cfg and cfg.Sounds then
			spec = cfg.Sounds.Fire
			-- Scale throttle below max RapidTrigger fire-rate stacks so rapid shots never drop audio
			minInterval = math.max(0.035, cfg.FireRate * 0.45)
		end
	end

	if not spec or not spec.SoundId or spec.SoundId == "" then
		return
	end

	-- Owner key (turrets grouped by coarse world position so multiple turrets stay distinct)
	local ownerKey = (weaponId == "Turret" and worldPos)
		and string.format("Turret_%d_%d", math.floor(worldPos.X + 0.5), math.floor(worldPos.Z + 0.5))
		or ("Player_" .. tostring(shooterUserId))

	-- Prevent duplicated / spammed firing sounds from burst network events
	local now = os.clock()
	if (now - (lastFireSoundAt[ownerKey] or 0)) < minInterval then
		return
	end
	lastFireSoundAt[ownerKey] = now

	-- Attach directly to gun muzzle in 3D space (or temporary emitter at shot origin)
	local parentInst: Instance? = nil
	local tempEmitter: Part? = nil
	if weaponId ~= "Turret" and shooterUserId > 0 then
		parentInst = findPlayerSoundParent(shooterUserId, true)
	end
	if not parentInst and worldPos then
		tempEmitter = createWorldEmitter(worldPos)
		parentInst = tempEmitter
	end
	if not parentInst then
		return
	end

	-- Cap simultaneous overlapping firing voices per shooter to max 2 (clean rapid-fire clarity)
	local voices = activeFireVoices[ownerKey]
	if not voices then
		voices = {}
		activeFireVoices[ownerKey] = voices
	end
	for i = #voices, 1, -1 do
		if not voices[i].Parent or not voices[i].IsPlaying then
			table.remove(voices, i)
		end
	end
	while #voices >= 2 do
		local oldest = table.remove(voices, 1)
		if oldest and oldest.Parent then
			oldest:Stop()
			oldest:Destroy()
		end
	end

	local sound = configureSound(spec, parentInst, true)
	table.insert(voices, sound)
	sound:Play()

	local maxDur = (spec.Duration or 0.85) + 0.05
	cleanupSoundAfter(sound, tempEmitter, maxDur)
end

function WeaponAudio.PlayAction(weaponId: string, playerUserId: number, action: string)
	local ownerKey = "Player_" .. tostring(playerUserId)

	if action == "ReloadStop" then
		WeaponAudio.StopChannel(ownerKey, "Reload")
		return
	end

	local cfg = GameConfig.Weapons[weaponId]
	if not cfg or not cfg.Sounds then
		return
	end

	local channelKey = action
	local specKey = action
	if action == "ReloadStart" then
		channelKey = "Reload"
		specKey = "Reload"
	end

	local spec: SoundSpec? = cfg.Sounds[specKey]
	if not spec or not spec.SoundId or spec.SoundId == "" then
		return
	end

	local parentInst = findPlayerSoundParent(playerUserId, false)
	if not parentInst then
		return
	end

	-- Stop any previous sound on this same mechanical channel to prevent overlap/stacking
	WeaponAudio.StopChannel(ownerKey, channelKey)

	local sound = configureSound(spec, parentInst, false)
	local channels = activeChannelSounds[ownerKey]
	if not channels then
		channels = {}
		activeChannelSounds[ownerKey] = channels
	end
	channels[channelKey] = sound

	sound:Play()
	local maxDur = (spec.Duration or 1.4) + 0.08
	cleanupSoundAfter(sound, nil, maxDur)
end

-- =========================================================================
-- 2D TACTICAL COMBAT FEEDBACK AUDIO (Hitmarkers, Kill Confirm, Streaks, Alerts)
-- =========================================================================
local function play2DSound(soundId: string, volume: number, speed: number, duration: number, highGain: number?)
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.Looped = false
	if highGain and highGain ~= 0 then
		local eq = Instance.new("EqualizerSoundEffect")
		eq.HighGain = highGain
		eq.MidGain = 2
		eq.Parent = s
	end
	s.Parent = SoundService
	s:Play()
	task.delay(duration, function()
		if s.Parent then
			s:Stop()
			s:Destroy()
		end
	end)
end

function WeaponAudio.PlayHitmarker(isCrit: boolean, isKill: boolean)
	local now = os.clock()
	if (now - lastHitAudioAt) < 0.042 then
		return
	end
	lastHitAudioAt = now

	-- Crisp mechanical tick pitched by hit severity (body vs headshot/crit)
	if isCrit then
		play2DSound("rbxassetid://132464034", 0.58, 2.38, 0.22, 6)
	else
		play2DSound("rbxassetid://132464034", 0.42, 1.85, 0.18, 2)
	end

	-- Layered kill-confirmation ping for unmistakable takedown satisfaction
	if isKill then
		play2DSound("rbxassetid://9116351806", isCrit and 0.40 or 0.32, isCrit and 1.78 or 1.48, 0.55, 3)
	end
end

function WeaponAudio.PlayStreakTone(streakCount: number)
	if streakCount < 2 then
		return
	end
	local pitch = 1.12 + math.min(0.68, (streakCount - 2) * 0.045)
	play2DSound("rbxassetid://9116351806", 0.36, pitch, 0.9, 2)
end

function WeaponAudio.PlayBaseAlert(isCore: boolean)
	local now = os.clock()
	if (now - lastBaseAlertAt) < 2.2 then
		return
	end
	lastBaseAlertAt = now
	local basePitch = isCore and 0.72 or 0.92
	play2DSound("rbxassetid://132464034", 0.48, basePitch, 0.25, -2)
	task.delay(0.14, function()
		play2DSound("rbxassetid://132464034", 0.44, basePitch * 0.85, 0.25, -2)
	end)
end

function WeaponAudio.PlayContractComplete()
	play2DSound("rbxassetid://9116351806", 0.48, 1.24, 1.2, 2)
	task.delay(0.14, function()
		play2DSound("rbxassetid://9116351806", 0.52, 1.58, 1.4, 3)
	end)
end

-- Cleanup when players leave
Players.PlayerRemoving:Connect(function(player)
	local ownerKey = "Player_" .. tostring(player.UserId)
	local channels = activeChannelSounds[ownerKey]
	if channels then
		for _, s in pairs(channels) do
			if s.Parent then
				s:Stop()
				s:Destroy()
			end
		end
		activeChannelSounds[ownerKey] = nil
	end
	activeFireVoices[ownerKey] = nil
	lastFireSoundAt[ownerKey] = nil
end)

return WeaponAudio
