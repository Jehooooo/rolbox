--!strict
-- LootService.luau
-- Server-authoritative Outer World Loot Containers, Locked Key Rooms & Survivor Notes:
--   * Strictly gated behind ExplorationService.IsUnlocked() (zero pre-Wave 5 exploits).
--   * Atomic per-container lock + server proximity validation (zero duplicate collection in multiplayer).
--   * Integrates directly with WeaponService (guns, rare M110 DMR, reserve ammo, Hollow-Point upgrades),
--     Humanoid health & armor, Player Coins, and Power Core repairs.
--   * Supports 3 discoverable Keys unlocking 3 guaranteed-Rare locked vaults/rooms + 8 environmental Notes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local LootService = {}

export type LootCallbacks = {
	AddPlayerCoins: (player: Player, amount: number) -> (),
	AddPlayerBlackCoins: ((player: Player, amount: number) -> ())?,
	HealPowerCore: (amount: number) -> (),
	IsPlayerDowned: (player: Player) -> boolean,
	NotifyFeed: (text: string, color: Color3?) -> (),
	SendHealEffect: (player: Player) -> (),
	OnLootOpened: ((player: Player) -> ())?,
	OnVaultUnlocked: ((player: Player) -> ())?,
}

type ContainerRecord = {
	Part: BasePart,
	Prompt: ProximityPrompt,
	Category: string,
	Label: string,
	GuaranteedKey: string?,
	RarityOverride: string?,
	BaseColor: Color3,
	Looted: boolean,
	Busy: boolean,
}

type DoorRecord = {
	Part: BasePart,
	Prompt: ProximityPrompt,
	RequiredKey: string,
	Label: string,
	ClosedCF: CFrame,
	Opened: boolean,
	Busy: boolean,
}

local containers: { ContainerRecord } = {}
local lockedDoors: { DoorRecord } = {}
local collectedKeys: { [string]: boolean } = {}
local lootActivated = false
local initialized = false

local explorationServiceRef: any = nil
local weaponServiceRef: any = nil
local callbacks: LootCallbacks? = nil
local lootCollectedRemote: RemoteEvent
local noteOpenRemote: RemoteEvent

local function getVfxParent(): Instance
	local existing = Workspace:FindFirstChild("VFX")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "VFX"
	folder.Parent = Workspace
	return folder
end

local function playSoundAt(pos: Vector3, soundKey: string)
	local sounds = GameConfig.OuterWorld and GameConfig.OuterWorld.Sounds
	local spec = sounds and sounds[soundKey]
	if not spec then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "LootSFX"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(pos)
	anchor.Parent = getVfxParent()

	local s = Instance.new("Sound")
	s.SoundId = spec.SoundId
	s.Volume = spec.Volume or 0.8
	s.PlaybackSpeed = spec.PlaybackSpeed or 1.0
	s.RollOffMaxDistance = 48
	s.Parent = anchor
	s:Play()
	task.delay(2.5, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

local function spawnLootBurst(pos: Vector3, color: Color3)
	local anchor = Instance.new("Part")
	anchor.Name = "LootBurstVFX"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.4, 0.4, 0.4)
	anchor.CFrame = CFrame.new(pos + Vector3.new(0, 1.0, 0))
	anchor.Parent = getVfxParent()

	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(0.45, 0.85)
	pe.Speed = NumberRange.new(4, 10)
	pe.SpreadAngle = Vector2.new(65, 65)
	pe.Enabled = false
	pe.Parent = anchor
	pe:Emit(18)

	task.delay(1.1, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

local function isPlayerValidAndNear(player: Player, targetPart: BasePart, maxDist: number): (boolean, Humanoid?)
	if player.Parent ~= Players then
		return false, nil
	end
	if callbacks and callbacks.IsPlayerDowned(player) then
		return false, nil
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not hum or hum.Health <= 0 then
		return false, nil
	end
	if (root.Position - targetPart.Position).Magnitude > maxDist then
		return false, nil
	end
	return true, hum
end

local function rollLootEntry(category: string, rarityOverride: string?): any
	local tables = GameConfig.OuterWorld.LootTables
	local pool = tables[category] or tables.House
	local filtered = {}
	if rarityOverride then
		for _, item in ipairs(pool) do
			if item.Rarity == rarityOverride then
				table.insert(filtered, item)
			end
		end
	end
	local source = (#filtered > 0) and filtered or pool

	local totalWeight = 0
	for _, item in ipairs(source) do
		totalWeight += (item.Weight or 10)
	end
	local roll = math.random() * math.max(1, totalWeight)
	local accum = 0
	for _, item in ipairs(source) do
		accum += (item.Weight or 10)
		if roll <= accum then
			return item
		end
	end
	return source[1]
end

local function applyLootReward(player: Player, hum: Humanoid, entry: any): (string, string, string)
	local itemName: string = entry.Name or "Supply Pack"
	local rarity: string = entry.Rarity or "Common"
	local effectText = ""

	if entry.Kind == "Heal" then
		local healAmt = entry.Value or 30
		local before = hum.Health
		hum.Health = math.min(hum.MaxHealth, hum.Health + healAmt)
		local gained = math.floor(hum.Health - before + 0.5)
		if gained > 0 then
			effectText = string.format("+%d HP", gained)
			if callbacks then
				callbacks.SendHealEffect(player)
			end
		else
			-- Already full HP: convert into bonus salvage coins so loot never feels wasted!
			local salvage = 30
			if callbacks then
				callbacks.AddPlayerCoins(player, salvage)
			end
			effectText = string.format("Full HP (+$%d Salvage)", salvage)
		end
	elseif entry.Kind == "MaxHealthArmor" then
		local bonus = entry.Value or 25
		-- Never shrink MaxHealth if the player already stacked Roguelike IronVitality above 175!
		local armorCap = 260
		local newMax = math.max(hum.MaxHealth, math.min(armorCap, hum.MaxHealth + bonus))
		local actual = math.floor(newMax - hum.MaxHealth + 0.5)
		hum.MaxHealth = newMax
		hum.Health = newMax
		if callbacks then
			callbacks.SendHealEffect(player)
		end
		if actual > 0 then
			effectText = string.format("+%d MaxHP Armor & Full Heal!", actual)
		else
			if callbacks then
				callbacks.AddPlayerCoins(player, 125)
			end
			effectText = "Full Armor (+$125 Coins)"
		end
	elseif entry.Kind == "Ammo" then
		local added = weaponServiceRef and weaponServiceRef.AddReserveAmmo(player, entry.Value or 0.4) or 0
		if added > 0 then
			effectText = string.format("+%d Reserve Rounds", added)
		else
			if callbacks then
				callbacks.AddPlayerCoins(player, 35)
			end
			effectText = "Ammo Full (+$35 Coins)"
		end
	elseif entry.Kind == "FullAmmo" then
		local did = weaponServiceRef and weaponServiceRef.RefillAllAmmo(player)
		effectText = did and "All Weapons Refilled!" or "Ammo Full (+$65 Coins)"
		if not did and callbacks then
			callbacks.AddPlayerCoins(player, 65)
		end
	elseif entry.Kind == "Weapon" then
		local wid = entry.WeaponId
		local granted = (wid and weaponServiceRef) and weaponServiceRef.GrantWeapon(player, wid) or false
		if granted then
			effectText = "NEW WEAPON EQUIPPED!"
		else
			if weaponServiceRef then
				weaponServiceRef.RefillAllAmmo(player)
			end
			local fb = entry.FallbackCoins or 150
			if callbacks then
				callbacks.AddPlayerCoins(player, fb)
			end
			effectText = string.format("Owned — Full Ammo + $%d!", fb)
		end
	elseif entry.Kind == "DamageUpgrade" then
		local ws = weaponServiceRef and weaponServiceRef.GetState(player)
		local maxLv = 5
		if ws and ws.DamageBonusLevel < maxLv then
			local _, newLv = weaponServiceRef.UpgradeDamage(player)
			effectText = string.format("Weapon DMG Upgraded to Lv.%d!", newLv)
		else
			local fb = entry.FallbackCoins or 180
			if callbacks then
				callbacks.AddPlayerCoins(player, fb)
			end
			effectText = string.format("Max DMG (+$%d Coins)", fb)
		end
	elseif entry.Kind == "CoreRepair" then
		local rep = entry.Value or 100
		if callbacks then
			callbacks.HealPowerCore(rep)
		end
		effectText = string.format("Base Power Core +%d HP", rep)
	elseif entry.Kind == "Coins" then
		local amt = entry.Value or 75
		if callbacks then
			callbacks.AddPlayerCoins(player, amt)
		end
		effectText = string.format("+$%d Coins", amt)
	end

	if entry.BonusCoins and entry.BonusCoins > 0 and callbacks then
		callbacks.AddPlayerCoins(player, entry.BonusCoins)
		effectText = (effectText ~= "" and (effectText .. " | ") or "") .. string.format("+$%d", entry.BonusCoins)
	end

	return itemName, rarity, effectText
end

local function handleContainerSearch(rec: ContainerRecord, player: Player): boolean
	-- Strict server-authoritative anti-exploit gates
	if not lootActivated or not explorationServiceRef or not explorationServiceRef.IsUnlocked() then
		return false
	end
	if rec.Looted or rec.Busy then
		return false
	end
	local valid, hum = isPlayerValidAndNear(player, rec.Part, 15.5)
	if not valid or not hum then
		return false
	end

	rec.Busy = true
	rec.Looted = true
	rec.Prompt.Enabled = false
	rec.Part:SetAttribute("Looted", true)

	local entry = rollLootEntry(rec.Category, rec.RarityOverride)
	local itemName, rarity, effectText = applyLootReward(player, hum, entry)
	local keyAwardedName: string? = nil

	-- Scavenging outer-world containers also yields Black Coins for the Underground Black Market!
	local bcBonus = (rec.Category == "SupplyDrop" and 12) or (rarity == "Rare" and 6) or (rarity == "Uncommon" and 2) or 1
	if callbacks and callbacks.AddPlayerBlackCoins then
		callbacks.AddPlayerBlackCoins(player, bcBonus)
		effectText = (effectText ~= "" and (effectText .. " | ") or "") .. string.format("+%d BC", bcBonus)
	end

	-- Check if container holds one of the 3 discoverable locked-room keys
	if rec.GuaranteedKey and not collectedKeys[rec.GuaranteedKey] then
		collectedKeys[rec.GuaranteedKey] = true
		Workspace:SetAttribute("HasKey_" .. rec.GuaranteedKey, true)
		local keyInfo = GameConfig.OuterWorld.Keys[rec.GuaranteedKey]
		keyAwardedName = keyInfo and keyInfo.Name or rec.GuaranteedKey
		if callbacks then
			callbacks.NotifyFeed(
				string.format("%s found the %s!", player.Name, keyAwardedName :: string),
				keyInfo and keyInfo.Color or Color3.fromRGB(250, 204, 72)
			)
		end
	end

	-- Visual & audio confirmation (dimmed container + rarity burst)
	local rarityCol = GameConfig.OuterWorld.RarityColors[rarity] or Color3.fromRGB(210, 218, 226)
	rec.Part.Color = Color3.new(rec.BaseColor.R * 0.45, rec.BaseColor.G * 0.45, rec.BaseColor.B * 0.45)
	local trim = rec.Part:FindFirstChild(rec.Part.Name .. "_Trim")
	if trim and trim:IsA("BasePart") then
		trim.Transparency = 0.85
	end
	spawnLootBurst(rec.Part.Position, rarityCol)
	playSoundAt(rec.Part.Position, (rarity == "Rare" or keyAwardedName ~= nil) and "RareLoot" or "LootOpen")

	if lootCollectedRemote then
		lootCollectedRemote:FireClient(player, {
			ItemName = itemName,
			Quantity = entry.Qty or 1,
			Rarity = rarity,
			EffectText = effectText,
			KeyFound = keyAwardedName,
			ContainerLabel = rec.Label,
		})
	end

	if rarity == "Rare" and callbacks then
		callbacks.NotifyFeed(string.format("%s discovered RARE loot: %s!", player.Name, itemName), rarityCol)
	end
	if callbacks and callbacks.OnLootOpened then
		callbacks.OnLootOpened(player)
	end

	rec.Busy = false
	return true
end

local function handleDoorInteract(door: DoorRecord, player: Player): boolean
	if not lootActivated or not explorationServiceRef or not explorationServiceRef.IsUnlocked() then
		return false
	end
	if door.Opened or door.Busy then
		return false
	end
	local valid = isPlayerValidAndNear(player, door.Part, 15.5)
	if not valid then
		return false
	end

	door.Busy = true
	if not collectedKeys[door.RequiredKey] then
		playSoundAt(door.Part.Position, "DoorLocked")
		local keyInfo = GameConfig.OuterWorld.Keys[door.RequiredKey]
		local keyName = keyInfo and keyInfo.Name or door.RequiredKey
		if lootCollectedRemote then
			lootCollectedRemote:FireClient(player, {
				ItemName = door.Label .. " Locked",
				Quantity = 0,
				Rarity = "Common",
				EffectText = "Find the " .. keyName .. " first!",
			})
		end
		door.Busy = false
		return false
	end

	-- Unlock & slide door smoothly open for all players!
	door.Opened = true
	door.Prompt.Enabled = false
	door.Part.CanCollide = false
	door.Part:SetAttribute("Unlocked", true)
	playSoundAt(door.Part.Position, "DoorUnlock")
	spawnLootBurst(door.Part.Position, Color3.fromRGB(92, 238, 178))

	TweenService:Create(door.Part, TweenInfo.new(0.85, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out), {
		CFrame = door.ClosedCF * CFrame.new(door.Part.Size.X * 0.92, 0, 0),
		Transparency = 0.25,
	}):Play()

	if callbacks then
		callbacks.NotifyFeed(string.format("%s unlocked %s!", player.Name, door.Label), Color3.fromRGB(92, 240, 178))
		if callbacks.OnVaultUnlocked then
			callbacks.OnVaultUnlocked(player)
		end
	end
	door.Busy = false
	return true
end

local function readMetaString(inst: Instance, key: string): string?
	local attr = inst:GetAttribute(key)
	if typeof(attr) == "string" and attr ~= "" then
		return attr
	end
	local valObj = inst:FindFirstChild(key)
	if valObj and valObj:IsA("StringValue") and valObj.Value ~= "" then
		return valObj.Value
	end
	return nil
end

local function bindOuterWorldObjects()
	table.clear(containers)
	table.clear(lockedDoors)

	local ow = Workspace:FindFirstChild("OuterWorld")
	if not ow then
		return
	end

	-- 1. Bind all tagged LootSpawns
	local lootFolder = ow:FindFirstChild("LootSpawns")
	if lootFolder then
		for _, child in ipairs(lootFolder:GetChildren()) do
			if child:IsA("BasePart") then
				for _, old in ipairs(child:GetChildren()) do
					if old:IsA("ProximityPrompt") then
						old:Destroy()
					end
				end
				local cat = readMetaString(child, "LootCategory") or "House"
				local lbl = readMetaString(child, "ContainerLabel") or "Supply Crate"
				local gKey = readMetaString(child, "GuaranteedKey")
				local rOv = readMetaString(child, "RarityOverride")

				local prompt = Instance.new("ProximityPrompt")
				prompt.Name = "LootPrompt"
				prompt.ObjectText = lbl
				prompt.ActionText = "Search Supplies"
				prompt.KeyboardKeyCode = Enum.KeyCode.E
				prompt.HoldDuration = 0.35
				prompt.MaxActivationDistance = 11
				prompt.RequiresLineOfSight = false
				prompt.Enabled = false
				prompt.Parent = child

				local rec: ContainerRecord = {
					Part = child,
					Prompt = prompt,
					Category = cat,
					Label = lbl,
					GuaranteedKey = (typeof(gKey) == "string") and gKey or nil,
					RarityOverride = (typeof(rOv) == "string") and rOv or nil,
					BaseColor = child.Color,
					Looted = false,
					Busy = false,
				}
				child:SetAttribute("Looted", false)
				prompt.Triggered:Connect(function(player)
					handleContainerSearch(rec, player)
				end)
				table.insert(containers, rec)
			end
		end
	end

	-- 2. Bind Locked Storage / Vault Doors
	local doorsFolder = ow:FindFirstChild("LockedDoors")
	if doorsFolder then
		for _, child in ipairs(doorsFolder:GetChildren()) do
			if child:IsA("BasePart") then
				for _, old in ipairs(child:GetChildren()) do
					if old:IsA("ProximityPrompt") then
						old:Destroy()
					end
				end
				local reqKey = readMetaString(child, "RequiredKey") or "ArmoryKey"
				local lbl = readMetaString(child, "DoorLabel") or "Locked Room"

				local prompt = Instance.new("ProximityPrompt")
				prompt.Name = "DoorUnlockPrompt"
				prompt.ObjectText = lbl
				prompt.ActionText = "Unlock Door"
				prompt.KeyboardKeyCode = Enum.KeyCode.E
				prompt.HoldDuration = 0.25
				prompt.MaxActivationDistance = 14
				prompt.RequiresLineOfSight = false
				prompt.Enabled = false
				prompt.Parent = child

				local dRec: DoorRecord = {
					Part = child,
					Prompt = prompt,
					RequiredKey = reqKey,
					Label = lbl,
					ClosedCF = child.CFrame,
					Opened = false,
					Busy = false,
				}
				child:SetAttribute("Unlocked", false)
				prompt.Triggered:Connect(function(player)
					handleDoorInteract(dRec, player)
				end)
				table.insert(lockedDoors, dRec)
			end
		end
	end

	-- 3. Bind Environmental Storytelling Survivor Notes (readable once outer world opens)
	local notesFolder = ow:FindFirstChild("SurvivorNotes")
	if notesFolder then
		for _, child in ipairs(notesFolder:GetChildren()) do
			if child:IsA("BasePart") then
				for _, old in ipairs(child:GetChildren()) do
					if old:IsA("ProximityPrompt") then
						old:Destroy()
					end
				end
				local noteId = readMetaString(child, "NoteId") or child.Name
				local noteData = GameConfig.OuterWorld.SurvivorNotes[noteId]
				local prompt = Instance.new("ProximityPrompt")
				prompt.Name = "ReadNotePrompt"
				prompt.ObjectText = noteData and noteData.Title or "Survivor Note"
				prompt.ActionText = "Read Note"
				prompt.KeyboardKeyCode = Enum.KeyCode.E
				prompt.HoldDuration = 0
				prompt.MaxActivationDistance = 10
				prompt.RequiresLineOfSight = false
				prompt.Enabled = true
				prompt.Parent = child

				prompt.Triggered:Connect(function(player)
					if noteData and noteOpenRemote then
						noteOpenRemote:FireClient(player, noteData)
					end
				end)
			end
		end
	end
end

function LootService.ActivateWorldLoot()
	lootActivated = true
	for _, rec in ipairs(containers) do
		if not rec.Looted and rec.Part.Parent then
			rec.Prompt.Enabled = true
		end
	end
	for _, door in ipairs(lockedDoors) do
		if not door.Opened and door.Part.Parent then
			door.Prompt.Enabled = true
		end
	end
end

-- Exposed strictly for automated Playtest verification & server checks
function LootService.TryCollectContainer(player: Player, containerPart: BasePart): boolean
	for _, rec in ipairs(containers) do
		if rec.Part == containerPart then
			return handleContainerSearch(rec, player)
		end
	end
	return false
end

function LootService.TryUnlockDoor(player: Player, doorPart: BasePart): boolean
	for _, door in ipairs(lockedDoors) do
		if door.Part == doorPart then
			return handleDoorInteract(door, player)
		end
	end
	return false
end

function LootService.GetStats(): (number, number, number)
	local lootedCount = 0
	for _, rec in ipairs(containers) do
		if rec.Looted then
			lootedCount += 1
		end
	end
	local keysCount = 0
	for _ in pairs(collectedKeys) do
		keysCount += 1
	end
	return #containers, lootedCount, keysCount
end

function LootService.Reset()
	lootActivated = false
	table.clear(collectedKeys)
	for keyId in pairs(GameConfig.OuterWorld.Keys) do
		Workspace:SetAttribute("HasKey_" .. keyId, false)
	end

	for _, rec in ipairs(containers) do
		rec.Looted = false
		rec.Busy = false
		if rec.Part.Parent then
			rec.Part.Color = rec.BaseColor
			rec.Part:SetAttribute("Looted", false)
			rec.Prompt.Enabled = false
			local trim = rec.Part:FindFirstChild(rec.Part.Name .. "_Trim")
			if trim and trim:IsA("BasePart") then
				trim.Transparency = 0
			end
		end
	end

	for _, door in ipairs(lockedDoors) do
		door.Opened = false
		door.Busy = false
		if door.Part.Parent then
			door.Part.CFrame = door.ClosedCF
			door.Part.CanCollide = true
			door.Part.Transparency = 0
			door.Part:SetAttribute("Unlocked", false)
			door.Prompt.Enabled = false
		end
	end
end

function LootService.Init(remotesFolder: Folder, explorationService: any, weaponService: any, cb: LootCallbacks)
	explorationServiceRef = explorationService
	weaponServiceRef = weaponService
	callbacks = cb
	lootCollectedRemote = remotesFolder:WaitForChild("LootCollected") :: RemoteEvent
	noteOpenRemote = remotesFolder:WaitForChild("SurvivorNoteOpen") :: RemoteEvent

	if not initialized then
		initialized = true
		bindOuterWorldObjects()
	end
	LootService.Reset()
end

return LootService

