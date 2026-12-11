--!strict
-- AchievementService.luau
-- Server-authoritative 12 Tactical Contracts / Achievements tracker.
-- Persists completed contracts via DataService, awards instant Coins & Black Coins
-- mid-match, and pushes live progress & unlock celebrations over ContractUpdate!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local AchievementService = {}

export type AchievementCallbacks = {
	GrantReward: (player: Player, coins: number, blackCoins: number) -> (),
	NotifyFeed: (text: string, color: Color3?) -> (),
}

local contractRemote: RemoteEvent? = nil
local dataServiceRef: any = nil
local callbacks: AchievementCallbacks? = nil

local playerStats: { [Player]: { [string]: number } } = {}
local completedByPlayer: { [Player]: { [string]: boolean } } = {}

local function ensurePlayerState(player: Player): ({ [string]: number }, { [string]: boolean })
	local st = playerStats[player]
	if not st then
		st = {}
		playerStats[player] = st
	end
	local comp = completedByPlayer[player]
	if not comp then
		comp = {}
		completedByPlayer[player] = comp
	end
	return st, comp
end

local function buildSnapshot(player: Player): { any }
	local st, comp = ensurePlayerState(player)
	local out: { any } = {}
	local contracts = GameConfig.Contracts or {}
	for _, c in ipairs(contracts) do
		local done = (comp[c.Id] == true)
		local cur = done and c.Target or math.min(c.Target, st[c.StatKey] or 0)
		table.insert(out, {
			Id = c.Id,
			Title = c.Title,
			Rarity = c.Rarity,
			Desc = c.Desc,
			Progress = cur,
			Target = c.Target,
			Completed = done,
			Coins = c.Coins,
			BlackCoins = c.BlackCoins,
			Accent = c.Accent,
		})
	end
	return out
end

local function pushUpdate(player: Player, justCompleted: any?)
	if not contractRemote or player.Parent ~= Players then
		return
	end
	contractRemote:FireClient(player, {
		Contracts = buildSnapshot(player),
		JustCompleted = justCompleted,
	})
end

local function evaluatePlayerContracts(player: Player, statKey: string)
	if player.Parent ~= Players then
		return
	end
	local st, comp = ensurePlayerState(player)
	local currentVal = st[statKey] or 0
	local contracts = GameConfig.Contracts or {}
	local anyChanged = false

	for _, c in ipairs(contracts) do
		if c.StatKey == statKey and not comp[c.Id] and currentVal >= c.Target then
			comp[c.Id] = true
			anyChanged = true
			if dataServiceRef and typeof(dataServiceRef.MarkContractCompleted) == "function" then
				dataServiceRef.MarkContractCompleted(player, c.Id)
			end
			if callbacks then
				callbacks.GrantReward(player, c.Coins or 0, c.BlackCoins or 0)
				callbacks.NotifyFeed(
					string.format("CONTRACT COMPLETE: %s (%s) — +$%d | +%d BC!", string.upper(c.Title), player.Name, c.Coins or 0, c.BlackCoins or 0),
					c.Accent or Color3.fromRGB(255, 206, 62)
				)
			end
			pushUpdate(player, {
				Id = c.Id,
				Title = c.Title,
				Rarity = c.Rarity,
				Desc = c.Desc,
				Coins = c.Coins,
				BlackCoins = c.BlackCoins,
				Accent = c.Accent,
			})
		end
	end

	if not anyChanged then
		pushUpdate(player, nil)
	end
end

function AchievementService.OnPlayerJoined(player: Player)
	local st, comp = ensurePlayerState(player)
	if dataServiceRef and typeof(dataServiceRef.GetProfile) == "function" then
		local prof = dataServiceRef.GetProfile(player)
		if prof then
			if typeof(prof.CompletedContracts) == "table" then
				for _, cid in ipairs(prof.CompletedContracts) do
					if typeof(cid) == "string" then
						comp[cid] = true
					end
				end
			end
			if (prof.CareerKills or 0) > (st.Kills or 0) then
				st.Kills = prof.CareerKills
			end
			if (prof.BestWave or 0) > (st.WaveCleared or 0) then
				st.WaveCleared = prof.BestWave
			end
			if typeof(prof.OwnedMythicals) == "table" and #prof.OwnedMythicals > 0 then
				st.MythicalsBought = math.max(st.MythicalsBought or 0, #prof.OwnedMythicals)
			end
		end
	end
	pushUpdate(player, nil)
end

function AchievementService.RemovePlayer(player: Player)
	playerStats[player] = nil
	completedByPlayer[player] = nil
end

function AchievementService.AddProgress(player: Player, statKey: string, delta: number)
	if not player or player.Parent ~= Players or delta <= 0 then
		return
	end
	local st = ensurePlayerState(player)
	st[statKey] = (st[statKey] or 0) + delta
	evaluatePlayerContracts(player, statKey)
end

function AchievementService.SetMaxProgress(player: Player, statKey: string, value: number)
	if not player or player.Parent ~= Players then
		return
	end
	local st = ensurePlayerState(player)
	if value > (st[statKey] or 0) then
		st[statKey] = value
		evaluatePlayerContracts(player, statKey)
	end
end

function AchievementService.SetTeamMaxProgress(statKey: string, value: number)
	for _, p in ipairs(Players:GetPlayers()) do
		AchievementService.SetMaxProgress(p, statKey, value)
	end
end

function AchievementService.GetPlayerSnapshot(player: Player): { any }
	return buildSnapshot(player)
end

function AchievementService.Init(remotesFolder: Folder, dataService: any, cbs: AchievementCallbacks)
	contractRemote = remotesFolder:WaitForChild("ContractUpdate") :: RemoteEvent
	dataServiceRef = dataService
	callbacks = cbs
end

return AchievementService
