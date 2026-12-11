--!strict
-- MilestoneService.luau
-- Server-authoritative Wave Milestone Reward System (Waves 3, 5, 7, 10, 12, 15, 18, 20 + Endless 25/30...).
-- Tracks unlocked milestones per match and validates single-claim per player via ClaimMilestoneReward RemoteFunction.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local MilestoneService = {}

export type MilestoneCallbacks = {
	GrantRewards: (player: Player, coins: number, blackCoins: number, armorBonus: number, freeItem: string?) -> (),
	NotifyFeed: (text: string, color: Color3?) -> (),
}

local milestoneRemote: RemoteEvent? = nil
local claimRemote: RemoteFunction? = nil
local callbacks: MilestoneCallbacks? = nil

local unlockedWaves: { [number]: any } = {}
local claimedByPlayer: { [Player]: { [number]: boolean } } = {}

local function getMilestoneDef(wave: number): any
	local preset = GameConfig.Milestones and GameConfig.Milestones[wave]
	if preset then
		return preset
	end
	if wave >= 25 and wave % 5 == 0 then
		return {
			Wave = wave,
			Rarity = "Mythical",
			Title = string.format("Endless Overlord — Wave %d", wave),
			Accent = Color3.fromRGB(224, 92, 255),
			Coins = 2500 + (wave - 20) * 200,
			BlackCoins = 80 + (wave - 20) * 6,
			ArmorBonus = 10,
			FreeItem = "EmergencyAirSupport",
			RewardSummary = string.format("+$%d Coins, +%d BC & Free Air Strike!", 2500 + (wave - 20) * 200, 80 + (wave - 20) * 6),
		}
	end
	return nil
end

function MilestoneService.OnWaveCleared(wave: number): boolean
	local def = getMilestoneDef(wave)
	if not def or unlockedWaves[wave] then
		return false
	end
	unlockedWaves[wave] = def
	if milestoneRemote then
		milestoneRemote:FireAllClients({
			Wave = wave,
			Rarity = def.Rarity,
			Title = def.Title,
			Accent = def.Accent,
			RewardSummary = def.RewardSummary,
		})
	end
	if callbacks then
		callbacks.NotifyFeed(string.format("MILESTONE UNLOCKED [Wave %d]: %s!", wave, def.Title), def.Accent)
	end
	return true
end

function MilestoneService.TryClaim(player: Player, wave: number): (boolean, string)
	local def = unlockedWaves[wave]
	if not def then
		return false, "Milestone not yet unlocked."
	end
	claimedByPlayer[player] = claimedByPlayer[player] or {}
	if claimedByPlayer[player][wave] then
		return false, "Already claimed!"
	end
	claimedByPlayer[player][wave] = true
	if callbacks then
		callbacks.GrantRewards(player, def.Coins or 0, def.BlackCoins or 0, def.ArmorBonus or 0, def.FreeItem)
	end
	return true, "Claimed " .. def.RewardSummary
end

function MilestoneService.Reset()
	table.clear(unlockedWaves)
	table.clear(claimedByPlayer)
end

function MilestoneService.RemovePlayer(player: Player)
	claimedByPlayer[player] = nil
end

function MilestoneService.Init(remotesFolder: Folder, cbs: MilestoneCallbacks)
	callbacks = cbs
	milestoneRemote = remotesFolder:WaitForChild("MilestoneUnlocked") :: RemoteEvent
	claimRemote = remotesFolder:WaitForChild("ClaimMilestoneReward") :: RemoteFunction

	claimRemote.OnServerInvoke = function(player: Player, waveNum: any)
		if typeof(waveNum) ~= "number" then
			return { Success = false, Message = "Invalid milestone." }
		end
		local ok, msg = MilestoneService.TryClaim(player, math.floor(waveNum))
		return { Success = ok, Message = msg }
	end
end

return MilestoneService
