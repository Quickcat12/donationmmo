--!strict
-- Server Hype: one meter the whole server fills together. Donations add the most (2
-- points per Robux), but obbies, quests, landmarks, booth duty and streaks all add a
-- little, so free players visibly help too. A full meter starts a "Hype Train": 1.5x
-- XP for everyone for 10 minutes, announced to the server. The next goal is 25% bigger.
--
-- Why it matters for the loop: a donation now visibly helps the whole room (social
-- proof plus a shared reward), and players have a reason to stay in a server that's
-- close to its next Hype Train instead of hopping.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)

local XPService = require(script.Parent.XPService)

local HypeService = {}

local FIRST_GOAL = 1500
local GOAL_GROWTH = 1.25
local MULTIPLIER = 1.5
local DURATION = 10 * 60
local POINTS_PER_ROBUX = 2

-- Points for non-donation activity, by XP source (prefix match for obby_/quest_/journal_).
local SOURCE_POINTS: { { any } } = {
	{ "obby_", 15 },
	{ "quest_", 25 },
	{ "journal_", 25 },
	{ "discovery", 20 },
	{ "booth_duty", 4 },
	{ "playtime", 1 },
	{ "daily_streak", 10 },
	{ "orb", 1 },
	{ "treasure", 60 },
}

local points = 0
local goal = FIRST_GOAL
local activeUntil = 0

local function broadcast()
	Net.get(RemoteNames.Events.HypeUpdated):FireAllClients({
		points = points,
		goal = goal,
		activeUntil = activeUntil,
		multiplier = MULTIPLIER,
		now = os.time(),
	})
end

function HypeService.getMultiplier(): number
	return if os.time() < activeUntil then MULTIPLIER else 1
end

function HypeService.add(amount: number, byName: string?)
	if amount <= 0 then
		return
	end
	points += amount
	if points >= goal then
		points -= goal
		goal = math.floor(goal * GOAL_GROWTH / 50 + 0.5) * 50
		-- Stacks onto a running train instead of wasting the overlap.
		activeUntil = math.max(os.time(), activeUntil) + DURATION
		Net.get(RemoteNames.Events.Notify):FireAllClients({
			text = `🚂 HYPE TRAIN! Everyone gets {MULTIPLIER}x XP for 10 minutes{byName and ` (thanks, {byName}!)` or ""}`,
			color = Color3.fromRGB(255, 150, 60),
		})
	end
	broadcast()
end

local function pointsForSource(source: string): number
	for _, pair in SOURCE_POINTS do
		local key = pair[1] :: string
		if string.sub(source, 1, #key) == key then
			return pair[2] :: number
		end
	end
	return 0
end

-- Called by DonationService for every verified donation.
function HypeService.addDonation(robux: number, donorName: string)
	HypeService.add(math.floor(robux * POINTS_PER_ROBUX), donorName)
end

function HypeService.start()
	XPService.addMultiplierProvider(HypeService.getMultiplier)
	XPService.XpGranted:Connect(function(player: Player, _amount: number, source: string)
		local p = pointsForSource(source)
		if p > 0 then
			HypeService.add(p, nil)
		end
	end)
	-- Late joiners get the current meter right away.
	Players.PlayerAdded:Connect(function(player)
		task.delay(4, function()
			if player.Parent then
				Net.get(RemoteNames.Events.HypeUpdated):FireClient(player, {
					points = points,
					goal = goal,
					activeUntil = activeUntil,
					multiplier = MULTIPLIER,
					now = os.time(),
				})
			end
		end)
	end)
end

return HypeService
