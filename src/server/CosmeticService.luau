--!strict
-- CosmeticService.luau
-- Server-authoritative 3D Weapon Skins (8 tactical/mythical finishes) &
-- Realistic Military UI Themes (5 HUD skins) with DataService persistence.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local CosmeticService = {}

export type CosmeticCallbacks = {
	GetPlayerCoins: (player: Player) -> number,
	SpendPlayerCoins: (player: Player, amount: number) -> boolean,
	GetPlayerBlackCoins: (player: Player) -> number,
	SpendPlayerBlackCoins: (player: Player, amount: number) -> boolean,
	NotifyFeed: (text: string, color: Color3?) -> (),
	OnCosmeticUnlocked: ((player: Player, totalUnlocked: number) -> ())?,
}

type PlayerCosmetics = {
	OwnedSkins: { [string]: boolean },
	EquippedSkin: string,
	OwnedThemes: { [string]: boolean },
	EquippedTheme: string,
}

local cosmeticRemote: RemoteEvent? = nil
local cosmeticActionRemote: RemoteFunction? = nil
local dataServiceRef: any = nil
local weaponServiceRef: any = nil
local callbacks: CosmeticCallbacks? = nil
local states: { [Player]: PlayerCosmetics } = {}

local function findEntry(list: { any }, id: string): any
	for _, entry in ipairs(list) do
		if entry.Id == id then
			return entry
		end
	end
	return nil
end

local function ensureState(player: Player): PlayerCosmetics
	local st = states[player]
	if not st then
		st = {
			OwnedSkins = { Standard = true },
			EquippedSkin = "Standard",
			OwnedThemes = { TacticalCharcoal = true, EmeraldArcade = true },
			EquippedTheme = "EmeraldArcade",
		}
		states[player] = st
	end
	return st
end

local function mapToArray(m: { [string]: boolean }): { string }
	local out: { string } = {}
	for k, v in pairs(m) do
		if v then
			table.insert(out, k)
		end
	end
	table.sort(out)
	return out
end

local function pushCosmetics(player: Player)
	if player.Parent ~= Players then return end
	local st = ensureState(player)
	player:SetAttribute("EquippedWeaponSkin", st.EquippedSkin)
	player:SetAttribute("EquippedUITheme", st.EquippedTheme)
	if cosmeticRemote then
		cosmeticRemote:FireClient(player, {
			OwnedSkins = mapToArray(st.OwnedSkins),
			EquippedSkin = st.EquippedSkin,
			OwnedThemes = mapToArray(st.OwnedThemes),
			EquippedTheme = st.EquippedTheme,
		})
	end
end

local function syncToData(player: Player)
	local st = ensureState(player)
	if dataServiceRef and typeof(dataServiceRef.UpdateCosmetics) == "function" then
		dataServiceRef.UpdateCosmetics(
			player,
			mapToArray(st.OwnedSkins),
			st.EquippedSkin,
			mapToArray(st.OwnedThemes),
			st.EquippedTheme
		)
	end
end

function CosmeticService.OnPlayerJoined(player: Player)
	local st = ensureState(player)
	if dataServiceRef and typeof(dataServiceRef.GetProfile) == "function" then
		local prof = dataServiceRef.GetProfile(player)
		if prof then
			if typeof(prof.OwnedWeaponSkins) == "table" then
				for _, sid in ipairs(prof.OwnedWeaponSkins) do
					if typeof(sid) == "string" then st.OwnedSkins[sid] = true end
				end
			end
			if typeof(prof.EquippedWeaponSkin) == "string" and st.OwnedSkins[prof.EquippedWeaponSkin] then
				st.EquippedSkin = prof.EquippedWeaponSkin
			end
			if typeof(prof.OwnedUIThemes) == "table" then
				for _, tid in ipairs(prof.OwnedUIThemes) do
					if typeof(tid) == "string" then st.OwnedThemes[tid] = true end
				end
			end
			if typeof(prof.EquippedUITheme) == "string" and st.OwnedThemes[prof.EquippedUITheme] then
				st.EquippedTheme = prof.EquippedUITheme
			end
		end
	end
	pushCosmetics(player)
end

function CosmeticService.RemovePlayer(player: Player)
	states[player] = nil
end

function CosmeticService.GetEquippedSkin(player: Player): string
	local st = states[player]
	return (st and st.EquippedSkin) or "Standard"
end

function CosmeticService.HandleAction(player: Player, kind: string, itemId: string): (boolean, string)
	local st = ensureState(player)
	if kind == "WeaponSkin" then
		local cfg = findEntry(GameConfig.WeaponSkins or {}, itemId)
		if not cfg then return false, "Weapon skin not found." end
		if not st.OwnedSkins[itemId] then
			local price = tonumber(cfg.Price) or 0
			if price > 0 and callbacks then
				if cfg.Currency == "BlackCoins" then
					if not callbacks.SpendPlayerBlackCoins(player, price) then
						return false, string.format("Need %d Black Coins!", price)
					end
				else
					if not callbacks.SpendPlayerCoins(player, price) then
						return false, string.format("Need $%d Coins!", price)
					end
				end
			end
			st.OwnedSkins[itemId] = true
			if callbacks then
				callbacks.NotifyFeed(string.format("%s unlocked Weapon Skin: %s!", player.Name, cfg.Name), cfg.Swatch)
				if callbacks.OnCosmeticUnlocked then
					local total = math.max(0, (#mapToArray(st.OwnedSkins) - 1) + (#mapToArray(st.OwnedThemes) - 1))
					callbacks.OnCosmeticUnlocked(player, total)
				end
			end
		end
		st.EquippedSkin = itemId
		syncToData(player)
		pushCosmetics(player)
		if weaponServiceRef and typeof(weaponServiceRef.AttachWeaponModel) == "function" then
			weaponServiceRef.AttachWeaponModel(player)
		end
		return true, "Equipped skin: " .. cfg.Name .. "!"

	elseif kind == "UITheme" then
		local cfg = findEntry(GameConfig.UIThemes or {}, itemId)
		if not cfg then return false, "UI theme not found." end
		if not st.OwnedThemes[itemId] then
			local price = tonumber(cfg.Price) or 0
			if price > 0 and callbacks then
				if cfg.Currency == "BlackCoins" then
					if not callbacks.SpendPlayerBlackCoins(player, price) then
						return false, string.format("Need %d Black Coins!", price)
					end
				else
					if not callbacks.SpendPlayerCoins(player, price) then
						return false, string.format("Need $%d Coins!", price)
					end
				end
			end
			st.OwnedThemes[itemId] = true
			if callbacks then
				callbacks.NotifyFeed(string.format("%s unlocked Military HUD Theme: %s!", player.Name, cfg.Name), cfg.Accent)
				if callbacks.OnCosmeticUnlocked then
					local total = math.max(0, (#mapToArray(st.OwnedSkins) - 1) + (#mapToArray(st.OwnedThemes) - 1))
					callbacks.OnCosmeticUnlocked(player, total)
				end
			end
		end
		st.EquippedTheme = itemId
		syncToData(player)
		pushCosmetics(player)
		return true, "Activated HUD Theme: " .. cfg.Name .. "!"
	end
	return false, "Invalid cosmetic request."
end

function CosmeticService.Init(remotesFolder: Folder, dataService: any, weaponService: any, cbs: CosmeticCallbacks)
	dataServiceRef = dataService
	weaponServiceRef = weaponService
	callbacks = cbs

	cosmeticRemote = remotesFolder:WaitForChild("CosmeticUpdate") :: RemoteEvent
	cosmeticActionRemote = remotesFolder:WaitForChild("CosmeticAction") :: RemoteFunction

	cosmeticActionRemote.OnServerInvoke = function(player: Player, kind: any, itemId: any)
		if typeof(kind) ~= "string" or typeof(itemId) ~= "string" then
			return { Success = false, Message = "Invalid request." }
		end
		local ok, msg = CosmeticService.HandleAction(player, kind, itemId)
		return { Success = ok, Message = msg }
	end
end

return CosmeticService
