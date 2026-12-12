--!strict
-- RewardsAndCodexService.luau
-- Server-authoritative Playtime Gift Chests (6 timed gifts) & Zombie Codex Bestiary
-- (tracks kills per zombie/boss archetype across all 20 types + first-discovery payouts).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local RewardsAndCodexService = {}

export type Callbacks = {
	GrantCoins: (player: Player, amount: number) -> (),
	GrantBlackCoins: (player: Player, amount: number) -> (),
	GrantArmor: (player: Player, amount: number) -> (),
	NotifyFeed: (text: string, color: Color3?) -> (),
	OnCodexDiscovered: ((player: Player, discoveredCount: number) -> ())?,
	OnGiftClaimed: ((player: Player, claimedCount: number) -> ())?,
}

type PlayerCodexState = {
	JoinedAt: number,
	ClaimedGifts: { [string]: boolean },
	CodexKills: { [string]: number },
	ClaimedCodex: { [string]: boolean },
}

local playerStates: { [Player]: PlayerCodexState } = {}
local updateRemote: RemoteEvent? = nil
local actionRemote: RemoteFunction? = nil
local callbacks: Callbacks? = nil

local function getOrCreateState(player: Player): PlayerCodexState
	local st = playerStates[player]
	if not st then
		st = {
			JoinedAt = os.clock(),
			ClaimedGifts = {},
			CodexKills = {},
			ClaimedCodex = {},
		}
		playerStates[player] = st
	end
	return st
end

local function buildSnapshot(player: Player): { [string]: any }
	local st = getOrCreateState(player)
	local elapsed = math.max(0, math.floor(os.clock() - st.JoinedAt))
	local readyGifts = 0
	for _, g in ipairs(GameConfig.PlaytimeRewards or {}) do
		if elapsed >= g.Seconds and not st.ClaimedGifts[g.Id] then
			readyGifts += 1
		end
	end
	local readyCodex = 0
	local discoveredCount = 0
	for _, entry in ipairs(GameConfig.ZombieCodexOrder or {}) do
		local k = st.CodexKills[entry.Id] or 0
		if k > 0 then
			discoveredCount += 1
			if not st.ClaimedCodex[entry.Id] then
				readyCodex += 1
			end
		end
	end
	return {
		ElapsedSeconds = elapsed,
		ClaimedGifts = st.ClaimedGifts,
		CodexKills = st.CodexKills,
		ClaimedCodex = st.ClaimedCodex,
		ReadyGifts = readyGifts,
		ReadyCodex = readyCodex,
		DiscoveredCount = discoveredCount,
	}
end

function RewardsAndCodexService.PushToPlayer(player: Player)
	if updateRemote and player.Parent == Players then
		updateRemote:FireClient(player, buildSnapshot(player))
	end
end

function RewardsAndCodexService.OnPlayerJoined(player: Player)
	getOrCreateState(player)
	RewardsAndCodexService.PushToPlayer(player)
end

function RewardsAndCodexService.OnPlayerRemoving(player: Player)
	playerStates[player] = nil
end

function RewardsAndCodexService.RecordZombieKill(player: Player, zombieType: string)
	if not player or player.Parent ~= Players then
		return
	end
	local st = getOrCreateState(player)
	local prev = st.CodexKills[zombieType] or 0
	st.CodexKills[zombieType] = prev + 1
	-- Push immediately on first discovery or every 5 kills to keep traffic lean
	if prev == 0 then
		local disc = 0
		for _, k in pairs(st.CodexKills) do
			if k > 0 then disc += 1 end
		end
		if callbacks and callbacks.OnCodexDiscovered then
			callbacks.OnCodexDiscovered(player, disc)
		end
	end
	if prev == 0 or (prev + 1) % 5 == 0 then
		RewardsAndCodexService.PushToPlayer(player)
	end
end

local function findGiftConfig(giftId: string): any
	for _, g in ipairs(GameConfig.PlaytimeRewards or {}) do
		if g.Id == giftId then
			return g
		end
	end
	return nil
end

local function findCodexConfig(zombieId: string): any
	for _, entry in ipairs(GameConfig.ZombieCodexOrder or {}) do
		if entry.Id == zombieId then
			return entry
		end
	end
	return nil
end

function RewardsAndCodexService.Init(remotesFolder: Folder, cbs: Callbacks)
	callbacks = cbs
	updateRemote = remotesFolder:WaitForChild("RewardsCodexUpdate") :: RemoteEvent
	actionRemote = remotesFolder:WaitForChild("RewardsAction") :: RemoteFunction

	if actionRemote then
		actionRemote.OnServerInvoke = function(player: Player, action: any, targetId: any)
			if typeof(action) ~= "string" then
				return false, "Invalid action"
			end
			local st = getOrCreateState(player)

			if action == "GetState" then
				return true, buildSnapshot(player)
			elseif action == "ClaimPlaytimeGift" then
				if typeof(targetId) ~= "string" then
					return false, "Invalid gift ID"
				end
				local gift = findGiftConfig(targetId)
				if not gift then
					return false, "Unknown gift"
				end
				if st.ClaimedGifts[targetId] then
					return false, "Gift already claimed"
				end
				local elapsed = os.clock() - st.JoinedAt
				if elapsed + 0.5 < gift.Seconds then
					local rem = math.ceil(gift.Seconds - elapsed)
					return false, string.format("Unlocks in %ds", rem)
				end
				st.ClaimedGifts[targetId] = true
				local claimedTotal = 0
				for _, v in pairs(st.ClaimedGifts) do
					if v then claimedTotal += 1 end
				end
				if callbacks then
					if (gift.Coins or 0) > 0 then
						callbacks.GrantCoins(player, gift.Coins)
					end
					if (gift.BlackCoins or 0) > 0 then
						callbacks.GrantBlackCoins(player, gift.BlackCoins)
					end
					if (gift.ArmorBonus or 0) > 0 then
						callbacks.GrantArmor(player, gift.ArmorBonus)
					end
					if callbacks.OnGiftClaimed then
						callbacks.OnGiftClaimed(player, claimedTotal)
					end
					callbacks.NotifyFeed(
						string.format("%s claimed %s (+$%d, +%d BC)!", player.Name, gift.Title, gift.Coins or 0, gift.BlackCoins or 0),
						Color3.fromRGB(255, 218, 62)
					)
				end
				RewardsAndCodexService.PushToPlayer(player)
				return true, string.format("Claimed %s! +$%d & +%d BC", gift.Title, gift.Coins or 0, gift.BlackCoins or 0)
			elseif action == "ClaimCodexReward" then
				if typeof(targetId) ~= "string" then
					return false, "Invalid zombie type"
				end
				local entry = findCodexConfig(targetId)
				if not entry then
					return false, "Unknown zombie entry"
				end
				if st.ClaimedCodex[targetId] then
					return false, "Already claimed"
				end
				if (st.CodexKills[targetId] or 0) <= 0 then
					return false, "Eliminate this zombie first to discover it!"
				end
				st.ClaimedCodex[targetId] = true
				if callbacks then
					if (entry.DiscoveryCoins or 0) > 0 then
						callbacks.GrantCoins(player, entry.DiscoveryCoins)
					end
					if (entry.DiscoveryBC or 0) > 0 then
						callbacks.GrantBlackCoins(player, entry.DiscoveryBC)
					end
				end
				local zCfg = GameConfig.Zombies[targetId]
				local zName = (zCfg and zCfg.Name) or targetId
				RewardsAndCodexService.PushToPlayer(player)
				return true, string.format("Codex Bonus (%s): +$%d & +%d BC!", zName, entry.DiscoveryCoins or 0, entry.DiscoveryBC or 0)
			end

			return false, "Unknown action"
		end
	end

	-- Periodically push playtime clock sync (every 5s) so ready badges light up cleanly
	task.spawn(function()
		while true do
			task.wait(5)
			for _, p in ipairs(Players:GetPlayers()) do
				if playerStates[p] then
					RewardsAndCodexService.PushToPlayer(p)
				end
			end
		end
	end)
end

return RewardsAndCodexService
