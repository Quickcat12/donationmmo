--!strict
-- Arena Trainers (one by every Duel Arena): spend Tokens on duel stats. Each Color can
-- train further (DuelConfig.StatCaps), so climbing the ladder also makes you a better
-- fighter.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DuelConfig = require(Shared.Config.DuelConfig)
local RankConfig = require(Shared.Config.RankConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local Theme = require(Shared.Util.Theme)

local PlayerDataService = require(script.Parent.PlayerDataService)
local ItemService = require(script.Parent.ItemService)

local TrainerService = {}

local function capFor(player: Player): number
	local profile = PlayerDataService.get(player)
	local rank = RankConfig.getRankForXp(profile and profile.xp or 0)
	return DuelConfig.StatCaps[rank.order] or DuelConfig.StatCaps[1]
end

local function push(player: Player, open: boolean?)
	local profile = PlayerDataService.get(player)
	if not profile then
		return
	end
	local rank = RankConfig.getRankForXp(profile.xp)
	Net.get(RemoteNames.Events.TrainerState):FireClient(player, {
		open = open == true,
		stats = profile.duelStats,
		cap = capFor(player),
		rank = rank.name,
		tokens = profile.tokens,
		record = profile.duelRecord,
	})
end

local function onAction(player: Player, action: unknown, statId: unknown)
	if action ~= "upgrade" or type(statId) ~= "string" then
		return
	end
	local valid = false
	for _, s in DuelConfig.Stats do
		if s.id == statId then
			valid = true
		end
	end
	local profile = PlayerDataService.get(player)
	if not valid or not profile then
		return
	end
	local level = profile.duelStats[statId] or 0
	if level >= capFor(player) then
		Net.get(RemoteNames.Events.Notify):FireClient(player, { text = "That's the limit for your Color. Climb higher to train further.", color = Theme.Danger })
		return
	end
	local cost = DuelConfig.statCost(level)
	if profile.tokens < cost then
		Net.get(RemoteNames.Events.Notify):FireClient(player, { text = `You need {cost - profile.tokens} more Tokens.`, color = Theme.Danger })
		return
	end
	ItemService.addTokens(player, -cost)
	profile.duelStats[statId] = level + 1
	push(player)
end

function TrainerService.start()
	Net.get(RemoteNames.Events.TrainerAction).OnServerEvent:Connect(onAction)
	local function hook(prompt: Instance)
		if prompt:IsA("ProximityPrompt") then
			prompt.Triggered:Connect(function(player)
				push(player, true)
			end)
		end
	end
	for _, prompt in CollectionService:GetTagged("TrainerPrompt") do
		hook(prompt)
	end
	CollectionService:GetInstanceAddedSignal("TrainerPrompt"):Connect(hook)
	PlayerDataService.DataLoaded:Connect(function(player)
		push(player)
	end)
end

return TrainerService
