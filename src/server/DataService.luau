--!strict
-- DataService.luau
-- Studio-safe DataStoreService persistence for Last Light: Zombie Courtyard:
--   * Saves & loads Black Coins, Mythical Weapon unlocks, Best Wave, Career Kills, and Survivor Titles
--   * Gracefully falls back to in-memory session storage in Studio if API Services are disabled (0 errors!)

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local DataService = {}

export type SurvivorProfile = {
	BlackCoins: number,
	OwnedMythicals: { string },
	CompletedContracts: { string },
	OwnedWeaponSkins: { string },
	EquippedWeaponSkin: string,
	OwnedUIThemes: { string },
	EquippedUITheme: string,
	BestWave: number,
	CareerKills: number,
	Title: string,
}

local STORE_NAME = "LastLight_SurvivorProfile_v1"
local profileStore: DataStore? = nil
local profiles: { [Player]: SurvivorProfile } = {}
local profileRemote: RemoteEvent? = nil

pcall(function()
	profileStore = DataStoreService:GetDataStore(STORE_NAME)
end)

local function makeDefaultProfile(): SurvivorProfile
	return {
		BlackCoins = 0,
		OwnedMythicals = {},
		CompletedContracts = {},
		OwnedWeaponSkins = { "Standard" },
		EquippedWeaponSkin = "Standard",
		OwnedUIThemes = { "TacticalCharcoal", "EmeraldArcade" },
		EquippedUITheme = "EmeraldArcade",
		BestWave = 0,
		CareerKills = 0,
		Title = "SURVIVOR",
	}
end

local function computeTitleForWave(bestWave: number): string
	if bestWave >= 20 then
		return "APOCALYPSE SLAYER"
	elseif bestWave >= 15 then
		return "WARLORD BREAKER"
	elseif bestWave >= 10 then
		return "BLACK MARKET OPERATIVE"
	elseif bestWave >= 5 then
		return "OUTBREAK VETERAN"
	end
	return "SURVIVOR"
end

function DataService.PushProfile(player: Player)
	local p = profiles[player]
	if profileRemote and p and player.Parent == Players then
		profileRemote:FireClient(player, {
			BlackCoins = p.BlackCoins,
			OwnedMythicals = p.OwnedMythicals,
			CompletedContracts = p.CompletedContracts,
			OwnedWeaponSkins = p.OwnedWeaponSkins,
			EquippedWeaponSkin = p.EquippedWeaponSkin,
			OwnedUIThemes = p.OwnedUIThemes,
			EquippedUITheme = p.EquippedUITheme,
			BestWave = p.BestWave,
			CareerKills = p.CareerKills,
			Title = p.Title,
		})
	end
end

function DataService.LoadPlayer(player: Player): SurvivorProfile
	local prof = makeDefaultProfile()
	if profileStore and player.UserId > 0 then
		local ok, raw = pcall(function()
			return (profileStore :: DataStore):GetAsync("u_" .. tostring(player.UserId))
		end)
		if ok and typeof(raw) == "table" then
			prof.BlackCoins = math.max(0, math.floor(tonumber(raw.BlackCoins) or 0))
			prof.BestWave = math.max(0, math.floor(tonumber(raw.BestWave) or 0))
			prof.CareerKills = math.max(0, math.floor(tonumber(raw.CareerKills) or 0))
			if typeof(raw.OwnedMythicals) == "table" then
				local seen: { [string]: boolean } = {}
				for _, wid in ipairs(raw.OwnedMythicals) do
					if typeof(wid) == "string" and not seen[wid] then
						seen[wid] = true
						table.insert(prof.OwnedMythicals, wid)
					end
				end
			end
			if typeof(raw.CompletedContracts) == "table" then
				local seenC: { [string]: boolean } = {}
				for _, cid in ipairs(raw.CompletedContracts) do
					if typeof(cid) == "string" and not seenC[cid] then
						seenC[cid] = true
						table.insert(prof.CompletedContracts, cid)
					end
				end
			end
			if typeof(raw.OwnedWeaponSkins) == "table" then
				local seenS: { [string]: boolean } = { Standard = true }
				for _, sid in ipairs(raw.OwnedWeaponSkins) do
					if typeof(sid) == "string" and not seenS[sid] then
						seenS[sid] = true
						table.insert(prof.OwnedWeaponSkins, sid)
					end
				end
			end
			if typeof(raw.EquippedWeaponSkin) == "string" and raw.EquippedWeaponSkin ~= "" then
				prof.EquippedWeaponSkin = raw.EquippedWeaponSkin
			end
			if typeof(raw.OwnedUIThemes) == "table" then
				local seenT: { [string]: boolean } = { TacticalCharcoal = true, EmeraldArcade = true }
				for _, tid in ipairs(raw.OwnedUIThemes) do
					if typeof(tid) == "string" and not seenT[tid] then
						seenT[tid] = true
						table.insert(prof.OwnedUIThemes, tid)
					end
				end
			end
			if typeof(raw.EquippedUITheme) == "string" and raw.EquippedUITheme ~= "" then
				prof.EquippedUITheme = raw.EquippedUITheme
			end
			prof.Title = (typeof(raw.Title) == "string" and raw.Title ~= "") and raw.Title or computeTitleForWave(prof.BestWave)
		end
	end
	profiles[player] = prof
	DataService.PushProfile(player)
	return prof
end

function DataService.GetProfile(player: Player): SurvivorProfile
	return profiles[player] or DataService.LoadPlayer(player)
end

function DataService.UpdateProgress(player: Player, blackCoins: number, ownedMythicals: { string }, reachedWave: number, addKills: number?)
	local prof = profiles[player]
	if not prof then return end
	prof.BlackCoins = math.max(0, math.floor(blackCoins))
	prof.OwnedMythicals = ownedMythicals
	if reachedWave > prof.BestWave then
		prof.BestWave = reachedWave
		prof.Title = computeTitleForWave(prof.BestWave)
	end
	if addKills and addKills > 0 then
		prof.CareerKills += addKills
	end
	DataService.PushProfile(player)
end

function DataService.MarkContractCompleted(player: Player, contractId: string)
	local prof = profiles[player]
	if not prof or typeof(contractId) ~= "string" or contractId == "" then
		return
	end
	for _, existing in ipairs(prof.CompletedContracts) do
		if existing == contractId then
			return
		end
	end
	table.insert(prof.CompletedContracts, contractId)
	DataService.PushProfile(player)
end

function DataService.UpdateCosmetics(player: Player, ownedSkins: { string }, eqSkin: string, ownedThemes: { string }, eqTheme: string)
	local prof = profiles[player]
	if not prof then return end
	prof.OwnedWeaponSkins = ownedSkins
	prof.EquippedWeaponSkin = eqSkin
	prof.OwnedUIThemes = ownedThemes
	prof.EquippedUITheme = eqTheme
	DataService.PushProfile(player)
end

function DataService.SavePlayer(player: Player): boolean
	local prof = profiles[player]
	if not prof or not profileStore or player.UserId <= 0 then
		return false
	end
	local ok = pcall(function()
		(profileStore :: DataStore):SetAsync("u_" .. tostring(player.UserId), {
			BlackCoins = prof.BlackCoins,
			OwnedMythicals = prof.OwnedMythicals,
			CompletedContracts = prof.CompletedContracts,
			OwnedWeaponSkins = prof.OwnedWeaponSkins,
			EquippedWeaponSkin = prof.EquippedWeaponSkin,
			OwnedUIThemes = prof.OwnedUIThemes,
			EquippedUITheme = prof.EquippedUITheme,
			BestWave = prof.BestWave,
			CareerKills = prof.CareerKills,
			Title = prof.Title,
		})
	end)
	return ok
end

function DataService.RemovePlayer(player: Player)
	DataService.SavePlayer(player)
	profiles[player] = nil
end

function DataService.Init(remotesFolder: Folder)
	profileRemote = remotesFolder:WaitForChild("ProfileUpdate") :: RemoteEvent
	game:BindToClose(function()
		for _, p in ipairs(Players:GetPlayers()) do
			DataService.SavePlayer(p)
		end
	end)
end

return DataService
