--!strict
-- WeatherController.client.luau
-- Client-side atmospheric sky, synced Overcast/LightRain/Thunderstorm cycle,
-- indoor-occluded rain particles, natural lightning flashes + distance-delayed thunder,
-- distance-culled flickering lights in abandoned buildings, and subtle survival ambience.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local weatherFlashRemote = remotes:WaitForChild("WeatherFlash") :: RemoteEvent

local weatherPresets = GameConfig.OuterWorld.WeatherPresets
local currentMode = tostring(Workspace:GetAttribute("WeatherMode") or "Overcast")
local targetPreset = weatherPresets[currentMode] or weatherPresets.Overcast
local activeBaseBright = targetPreset.Brightness
local activeBaseOutdoor = targetPreset.OutdoorAmbient
local lightningActive = false

-- 1. Camera-local Rain Emitter part (zero server overhead, pauses automatically under roofs!)
local rainPart = Instance.new("Part")
rainPart.Name = "LocalStormRain"
rainPart.Anchored = true
rainPart.CanCollide = false
rainPart.CanQuery = false
rainPart.CastShadow = false
rainPart.Transparency = 1
rainPart.Size = Vector3.new(88, 1, 88)
rainPart.Parent = Workspace

local rainEmitter = Instance.new("ParticleEmitter")
rainEmitter.Name = "RainDrops"
rainEmitter.Color = ColorSequence.new(Color3.fromRGB(184, 204, 224))
rainEmitter.Size = NumberSequence.new(0.11)
rainEmitter.Squash = NumberSequence.new(3.2) -- Elongates native particles into realistic diagonal rain streaks!
rainEmitter.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.45),
	NumberSequenceKeypoint.new(0.85, 0.55),
	NumberSequenceKeypoint.new(1, 1),
})
rainEmitter.Lifetime = NumberRange.new(0.75, 1.05)
rainEmitter.Speed = NumberRange.new(44, 58)
rainEmitter.EmissionDirection = Enum.NormalId.Bottom
rainEmitter.Acceleration = Vector3.new(6, -18, 4) -- Slight wind slant
rainEmitter.Rate = 0
rainEmitter.Parent = rainPart

-- 2. Apply Weather Preset + Apocalypse Stage Atmosphere smoothly (preserving readable brightness floor >= 1.70!)
local function blendColor(a: Color3, b: Color3, alpha: number): Color3
	return a:Lerp(b, alpha)
end

local function applyWeatherMode(modeName: string, instant: boolean?)
	local preset = weatherPresets[modeName] or weatherPresets.Overcast
	local stageId = tonumber(Workspace:GetAttribute("ApocalypseStage")) or 1
	local stage = (GameConfig.ApocalypseStages and GameConfig.ApocalypseStages[stageId]) or nil
	currentMode = modeName
	targetPreset = preset
	local dur = instant and 0 or 5.0
	local ti = TweenInfo.new(dur, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

	local finalClock = stage and stage.ClockTime or preset.ClockTime
	local finalBright = math.max(1.72, preset.Brightness + (stage and stage.BrightnessOffset or 0))
	local finalAmb = stage and blendColor(preset.Ambient, stage.AmbientTint, 0.58) or preset.Ambient
	local finalOut = stage and blendColor(preset.OutdoorAmbient, stage.OutdoorTint, 0.58) or preset.OutdoorAmbient
	local finalAtmoCol = stage and blendColor(preset.AtmoColor, stage.AtmoColor, 0.65) or preset.AtmoColor
	local finalAtmoDec = stage and blendColor(preset.AtmoDecay, stage.AtmoDecay, 0.65) or preset.AtmoDecay
	local finalCloudCol = stage and blendColor(preset.CloudColor, stage.CloudColor, 0.62) or preset.CloudColor

	-- Blood Moon World Event dramatic crimson-amber shift (calibrated >= 1.74 Brightness so always navigable!)
	if Workspace:GetAttribute("BloodMoonActive") == true then
		finalBright = math.max(1.76, finalBright)
		finalAmb = Color3.fromRGB(142, 86, 92)
		finalOut = Color3.fromRGB(162, 92, 96)
		finalAtmoCol = Color3.fromRGB(158, 56, 64)
		finalAtmoDec = Color3.fromRGB(78, 22, 28)
		finalCloudCol = Color3.fromRGB(156, 68, 72)
	end

	activeBaseBright = finalBright
	activeBaseOutdoor = finalOut

	if instant then
		Lighting.ClockTime = finalClock
		Lighting.Brightness = finalBright
		Lighting.Ambient = finalAmb
		Lighting.OutdoorAmbient = finalOut
	else
		TweenService:Create(Lighting, ti, {
			ClockTime = finalClock,
			Brightness = finalBright,
			Ambient = finalAmb,
			OutdoorAmbient = finalOut,
		}):Play()
	end

	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmo then
		if instant then
			atmo.Density = preset.AtmoDensity
			atmo.Haze = preset.AtmoHaze
			atmo.Color = finalAtmoCol
			atmo.Decay = finalAtmoDec
		else
			TweenService:Create(atmo, ti, {
				Density = preset.AtmoDensity,
				Haze = preset.AtmoHaze,
				Color = finalAtmoCol,
				Decay = finalAtmoDec,
			}):Play()
		end
	end

	local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
	if cc and stage and stage.GradeTint then
		if instant then
			cc.TintColor = stage.GradeTint
		else
			TweenService:Create(cc, ti, { TintColor = stage.GradeTint }):Play()
		end
	end

	local clouds = Workspace.Terrain:FindFirstChildOfClass("Clouds")
	if clouds then
		if instant then
			clouds.Cover = preset.CloudCover
			clouds.Density = preset.CloudDensity
			clouds.Color = finalCloudCol
		else
			TweenService:Create(clouds, ti, {
				Cover = preset.CloudCover,
				Density = preset.CloudDensity,
				Color = finalCloudCol,
			}):Play()
		end
	end

	rainEmitter.Rate = preset.RainRate or 0
end

applyWeatherMode(currentMode, true)
Workspace:GetAttributeChangedSignal("WeatherMode"):Connect(function()
	local newMode = tostring(Workspace:GetAttribute("WeatherMode") or "Overcast")
	applyWeatherMode(newMode, false)
end)
Workspace:GetAttributeChangedSignal("ApocalypseStage"):Connect(function()
	applyWeatherMode(currentMode, false)
end)
Workspace:GetAttributeChangedSignal("BloodMoonActive"):Connect(function()
	applyWeatherMode(currentMode, false)
end)

-- 3. Synchronized Natural Lightning Flash + Distance-Delayed Thunder
local function playLocalSound(soundId: string, volume: number, speed: number)
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.Parent = SoundService
	s:Play()
	task.delay(4.5, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

weatherFlashRemote.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" or lightningActive then
		return
	end
	lightningActive = true
	local intensity = math.clamp(tonumber(payload.Intensity) or 1.0, 0.5, 1.5)
	local thunderDelay = math.clamp(tonumber(payload.ThunderDelay) or 1.6, 0.5, 3.8)
	local baseBright = activeBaseBright
	local baseOut = activeBaseOutdoor

	-- Natural brief double-pulse flash (always restores active Stage/BloodMoon lighting!)
	task.spawn(function()
		Lighting.Brightness = baseBright + 1.55 * intensity
		Lighting.OutdoorAmbient = Color3.fromRGB(192, 206, 232)
		task.wait(0.08)
		Lighting.Brightness = baseBright + 0.35
		Lighting.OutdoorAmbient = baseOut
		task.wait(0.06)
		Lighting.Brightness = baseBright + 1.15 * intensity
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 194, 222)
		task.wait(0.10)
		TweenService:Create(Lighting, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Brightness = activeBaseBright,
			OutdoorAmbient = activeBaseOutdoor,
		}):Play()
		task.wait(0.5)
		lightningActive = false
	end)

	-- Distance-delayed thunder rumble (lower volume when further away!)
	task.delay(thunderDelay, function()
		local thunderCfg = GameConfig.OuterWorld.Sounds.Thunder
		if thunderCfg then
			local distAtten = math.clamp(1.15 - thunderDelay * 0.22, 0.35, 0.95)
			playLocalSound(thunderCfg.SoundId, (thunderCfg.Volume or 0.7) * distAtten, (thunderCfg.PlaybackSpeed or 0.34) + (math.random() - 0.5) * 0.08)
		end
	end)
end)

-- 4. Distance-Culled Flickering Lights + Indoor Rain Occlusion + Cloud Drift + Subtle Ambient Audio
local flickerState: { [BasePart]: { BaseBright: number, NextToggle: number, IsDim: boolean } } = {}

-- Auto-register offline .rbxlx FlickerLight markers into CollectionService (streaming-safe)
local function bindOuterWorldFlickerLights()
	local ow = Workspace:FindFirstChild("OuterWorld")
	if not ow then
		return
	end
	local function maybeTag(inst: Instance)
		if inst:IsA("BasePart") and (inst.Name == "FlickerLight" or inst:FindFirstChild("FlickerLight") ~= nil) then
			if not CollectionService:HasTag(inst, "FlickerLight") then
				CollectionService:AddTag(inst, "FlickerLight")
			end
		end
	end
	for _, d in ipairs(ow:GetDescendants()) do
		maybeTag(d)
	end
	ow.DescendantAdded:Connect(maybeTag)
end
task.defer(bindOuterWorldFlickerLights)
local roofParams = RaycastParams.new()
roofParams.FilterType = Enum.RaycastFilterType.Exclude

local rainCheckAccum = 0
local flickerAccum = 0
local ambientNextAt = os.clock() + 14

RunService.RenderStepped:Connect(function(dt)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local camPos = cam.CFrame.Position
	local now = os.clock()

	-- Keep rain volume centered cleanly above the camera & pause indoors under roofs
	rainCheckAccum += dt
	if rainCheckAccum >= 0.12 then
		rainCheckAccum = 0
		rainPart.CFrame = CFrame.new(camPos.X, camPos.Y + 34, camPos.Z)
		local desiredRate = targetPreset.RainRate or 0
		if desiredRate > 0 then
			local char = localPlayer.Character
			roofParams.FilterDescendantsInstances = char and { char, rainPart } or { rainPart }
			local roofHit = Workspace:Raycast(camPos + Vector3.new(0, 1.5, 0), Vector3.new(0, 28, 0), roofParams)
			rainEmitter.Rate = roofHit and 0 or desiredRate
		else
			rainEmitter.Rate = 0
		end
	end

	-- Distance-culled abandoned building light flickering (only within 130 studs of camera)
	flickerAccum += dt
	if flickerAccum >= 0.08 then
		flickerAccum = 0
		for part in pairs(flickerState) do
			if not part.Parent then
				flickerState[part] = nil
			end
		end
		for _, inst in ipairs(CollectionService:GetTagged("FlickerLight")) do
			if inst:IsA("BasePart") and inst.Parent then
				local dist = (inst.Position - camPos).Magnitude
				if dist <= 130 then
					local pl = inst:FindFirstChildOfClass("PointLight")
					local st = flickerState[inst]
					if not st then
						st = {
							BaseBright = pl and pl.Brightness or 1.6,
							NextToggle = now + math.random() * 1.2,
							IsDim = false,
						}
						flickerState[inst] = st
					end
					if now >= st.NextToggle then
						st.IsDim = not st.IsDim
						if st.IsDim then
							inst.Transparency = 0.65
							if pl then pl.Brightness = st.BaseBright * 0.18 end
							st.NextToggle = now + 0.06 + math.random() * 0.16
						else
							inst.Transparency = 0
							if pl then pl.Brightness = st.BaseBright end
							st.NextToggle = now + 0.35 + math.random() * 2.4
						end
					end
				end
			end
		end
	end

	-- Occasional eerie distant ambient sounds (creaking metal / far-off undead groan in abandoned town)
	if now >= ambientNextAt then
		ambientNextAt = now + 18 + math.random() * 22
		local distFromCenter = Vector3.new(camPos.X, 0, camPos.Z).Magnitude
		if distFromCenter > 135 or Workspace:GetAttribute("OuterWorldUnlocked") == true then
			if math.random() < 0.55 then
				local creak = GameConfig.OuterWorld.Sounds.MetalCreak
				if creak then
					playLocalSound(creak.SoundId, creak.Volume * (0.7 + math.random() * 0.5), creak.PlaybackSpeed + (math.random() - 0.5) * 0.10)
				end
			else
				local pool = GameConfig.ZombieGroanSounds
				if pool and #pool > 0 then
					local g = pool[math.random(1, #pool)]
					playLocalSound(g.SoundId, 0.22, 0.68 + math.random() * 0.18)
				end
			end
		end
	end
end)

