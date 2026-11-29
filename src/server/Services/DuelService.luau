--!strict
-- Duel matches in the arenas (ArenaGeometry / ArenaBuilder).
--
--   challenge -> the other player gets an invite (20 s) -> accept -> both are placed at
--   opposite ends of the pit, the shield rises (nobody in or out; anyone else inside is
--   moved to the stands), 4-second countdown, then 2 minutes of fighting.
--   A knockout wins at once. Otherwise most damage dealt wins; an exact tie pays no one.
--   Winner: XP + Tokens. Loser: loses some XP, never below the floor of their Color.
--
-- CombatService calls DuelService.applyDamage for every hit; it's the only way health
-- changes in a duel, so health, damage totals and knockouts all live here.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DuelConfig = require(Shared.Config.DuelConfig)
local RankConfig = require(Shared.Config.RankConfig)
local ArenaGeometry = require(Shared.Util.ArenaGeometry)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local Theme = require(Shared.Util.Theme)

local XPService = require(script.Parent.XPService)
local ItemService = require(script.Parent.ItemService)
local QuestService = require(script.Parent.QuestService)
local PlayerDataService = require(script.Parent.PlayerDataService)

local DuelService = {}

export type Match = {
	arena: ArenaGeometry.Arena,
	players: { Player },
	phase: "countdown" | "fight" | "over",
	fightAt: number,
	endsAt: number,
	damage: { [Player]: number },
	shield: { [Player]: number }, -- PulseArmor shield HP left
	saved: { [Player]: { walk: number, jump: number, maxHealth: number } },
}

local matches: { Match } = {}
local matchOf: { [Player]: Match } = {}
local invites: { [Player]: { from: Player, expires: number, arenaId: string } } = {}

local stateEvent: RemoteEvent
local refreshChampions: () -> ()

local function now(): number
	return workspace:GetServerTimeNow()
end

local function notify(player: Player, text: string, color: Color3?)
	Net.get(RemoteNames.Events.Notify):FireClient(player, { text = text, color = color or Theme.Accent })
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

function DuelService.statsOf(player: Player): DuelConfig.StatLevels
	local profile = PlayerDataService.get(player)
	local s: { [string]: number } = if profile then profile.duelStats else {}
	return { agility = s.agility or 0, health = s.health or 0, power = s.power or 0, defense = s.defense or 0 }
end

function DuelService.matchOf(player: Player): Match?
	return matchOf[player]
end

function DuelService.opponentOf(player: Player): Player?
	local match = matchOf[player]
	if not match then
		return nil
	end
	return if match.players[1] == player then match.players[2] else match.players[1]
end

local function arenaBusy(arena: ArenaGeometry.Arena): Match?
	for _, m in matches do
		if m.arena.id == arena.id and m.phase ~= "over" then
			return m
		end
	end
	return nil
end

local function setShield(arena: ArenaGeometry.Arena, up: boolean)
	for _, wall in CollectionService:GetTagged("ArenaShield") do
		if wall:IsA("BasePart") and wall:GetAttribute("ArenaId") == arena.id then
			wall.CanCollide = up
			wall.Transparency = if up then 0.45 else 0.9
		end
	end
end

local function broadcastArenas()
	local busy = {}
	for _, m in matches do
		if m.phase ~= "over" then
			busy[m.arena.id] = { a = m.players[1].DisplayName, b = m.players[2].DisplayName, endsAt = m.endsAt }
		end
	end
	stateEvent:FireAllClients({ type = "arenas", busy = busy })
end

local function matchPayload(match: Match, viewer: Player): { [string]: any }
	local opponent = if match.players[1] == viewer then match.players[2] else match.players[1]
	local hv, ho = humanoidOf(viewer), humanoidOf(opponent)
	return {
		type = "match",
		phase = match.phase,
		arenaId = match.arena.id,
		opponent = opponent,
		fightAt = match.fightAt,
		endsAt = match.endsAt,
		myHealth = hv and hv.Health or 0,
		myMax = hv and hv.MaxHealth or 100,
		theirHealth = ho and ho.Health or 0,
		theirMax = ho and ho.MaxHealth or 100,
		myDamage = match.damage[viewer] or 0,
		theirDamage = match.damage[opponent] or 0,
		myShield = match.shield[viewer] or 0,
		stats = DuelService.statsOf(viewer),
	}
end

local function pushMatch(match: Match)
	for _, p in match.players do
		if p.Parent == Players then
			stateEvent:FireClient(p, matchPayload(match, p))
		end
	end
end

------------------------------------------------------------------------------------
-- Ending
------------------------------------------------------------------------------------

local function restore(match: Match, player: Player)
	local humanoid = humanoidOf(player)
	local saved = match.saved[player]
	if humanoid and saved then
		humanoid.WalkSpeed = saved.walk
		humanoid.JumpPower = saved.jump
		humanoid.MaxHealth = saved.maxHealth
		humanoid.Health = saved.maxHealth
	end
	matchOf[player] = nil
end

local function loseXp(player: Player)
	local profile = PlayerDataService.get(player)
	if not profile then
		return 0
	end
	local floor = RankConfig.getRankForXp(profile.xp).xpToReach
	local newXp = math.max(floor, profile.xp - DuelConfig.LossXp)
	local lost = profile.xp - newXp
	if lost > 0 then
		XPService.setXp(player, newXp, "duel_loss")
	end
	return lost
end

local function finish(match: Match, winner: Player?, reason: string)
	if match.phase == "over" then
		return
	end
	match.phase = "over"
	setShield(match.arena, false)
	local a, b = match.players[1], match.players[2]
	local loser = if winner == a then b elseif winner == b then a else nil
	for _, p in match.players do
		local profile = PlayerDataService.get(p)
		local record = profile and profile.duelRecord
		local result: string
		local detail = ""
		if not winner then
			result = "tie"
			if record then
				record.ties += 1
			end
			detail = "Exactly even - nobody wins anything."
		elseif p == winner then
			result = "win"
			if record then
				record.wins += 1
			end
			XPService.grantXp(p, DuelConfig.WinXp, "duel_win")
			ItemService.addTokens(p, DuelConfig.WinTokens)
			QuestService.reportProgress(p, "duel_win")
			detail = `+{DuelConfig.WinXp} XP · +{DuelConfig.WinTokens} 💰`
		else
			result = "loss"
			if record then
				record.losses += 1
			end
			local lost = loseXp(p)
			detail = if lost > 0 then `-{lost} XP` else "Your Color protects your XP floor."
		end
		if p.Parent == Players then
			stateEvent:FireClient(p, {
				type = "end",
				result = result,
				reason = reason,
				detail = detail,
				myDamage = match.damage[p] or 0,
				theirDamage = match.damage[if p == a then b else a] or 0,
			})
		end
		restore(match, p)
	end
	if winner and loser then
		for _, other in Players:GetPlayers() do
			if other ~= winner and other ~= loser then
				local root = rootOf(other)
				if root and (root.Position - ArenaGeometry.point(match.arena, 0.5, 0.5)).Magnitude < 260 then
					notify(other, `⚔️ {winner.DisplayName} defeated {loser.DisplayName} in {match.arena.name}!`)
				end
			end
		end
	end
	local i = table.find(matches, match)
	if i then
		table.remove(matches, i)
	end
	broadcastArenas()
	task.defer(refreshChampions)
end

------------------------------------------------------------------------------------
-- Damage (called by CombatService)
------------------------------------------------------------------------------------

-- Applies a hit from attacker to victim. Returns the damage actually dealt (0 if the
-- hit doesn't count: not both fighting in the same live match).
function DuelService.applyDamage(attacker: Player, victim: Player, amount: number): number
	local match = matchOf[attacker]
	if not match or matchOf[victim] ~= match or match.phase ~= "fight" or now() < match.fightAt then
		return 0
	end
	local humanoid = humanoidOf(victim)
	if not humanoid or humanoid.Health <= 0 then
		return 0
	end
	amount = math.max(1, math.floor(amount + 0.5))
	-- PulseArmor soaks first.
	local shield = match.shield[victim] or 0
	if shield > 0 then
		local soaked = math.min(shield, amount)
		match.shield[victim] = shield - soaked
		amount -= soaked
	end
	local dealt = math.min(amount, humanoid.Health)
	match.damage[attacker] = (match.damage[attacker] or 0) + dealt + (shield - (match.shield[victim] or 0))
	if humanoid.Health - amount <= 0 then
		humanoid.Health = 1
		pushMatch(match)
		finish(match, attacker, "knockout")
		return dealt
	end
	humanoid.Health -= amount
	pushMatch(match)
	return dealt
end

------------------------------------------------------------------------------------
-- Starting
------------------------------------------------------------------------------------

local function start(arena: ArenaGeometry.Arena, a: Player, b: Player)
	local match: Match = {
		arena = arena,
		players = { a, b },
		phase = "countdown",
		fightAt = now() + DuelConfig.CountdownSeconds,
		endsAt = now() + DuelConfig.CountdownSeconds + DuelConfig.MatchSeconds,
		damage = {},
		shield = {},
		saved = {},
	}
	table.insert(matches, match)
	local spotA, spotB = ArenaGeometry.startSpots(arena)
	for i, p in match.players do
		matchOf[p] = match
		local character = p.Character
		local humanoid = humanoidOf(p)
		if character and humanoid then
			match.saved[p] = { walk = humanoid.WalkSpeed, jump = humanoid.JumpPower, maxHealth = humanoid.MaxHealth }
			local stats = DuelService.statsOf(p)
			humanoid.MaxHealth = DuelConfig.maxHealth(stats)
			humanoid.Health = humanoid.MaxHealth
			humanoid.WalkSpeed = 0 -- frozen for the countdown
			character:PivotTo(if i == 1 then spotA else spotB)
			local armor = ItemService.equippedArmor(p)
			match.shield[p] = if armor and armor.shield then armor.shield else 0
		end
	end
	setShield(arena, true)
	pushMatch(match)
	broadcastArenas()
	task.delay(DuelConfig.CountdownSeconds, function()
		if match.phase ~= "countdown" then
			return
		end
		match.phase = "fight"
		for _, p in match.players do
			local humanoid = humanoidOf(p)
			if humanoid then
				humanoid.WalkSpeed = DuelConfig.walkSpeed(DuelService.statsOf(p))
			end
		end
		pushMatch(match)
	end)
end

local function inOrNear(player: Player, arena: ArenaGeometry.Arena): boolean
	local root = rootOf(player)
	return root ~= nil and ArenaGeometry.contains(arena, root.Position, 30)
end

local function onRequest(player: Player, action: unknown, arg: unknown, accept: unknown)
	if action == "challenge" and typeof(arg) == "Instance" and arg:IsA("Player") then
		local target = arg :: Player
		local root = rootOf(player)
		local arena = root and ArenaGeometry.find(root.Position, 30)
		if target == player or not arena or matchOf[player] or matchOf[target] then
			return
		end
		if arenaBusy(arena) then
			notify(player, `{arena.name} is busy - watch from the stands or try another arena.`, Theme.Danger)
			return
		end
		if not inOrNear(target, arena) then
			notify(player, `{target.DisplayName} needs to be at {arena.name} too.`, Theme.Danger)
			return
		end
		invites[target] = { from = player, expires = now() + DuelConfig.InviteSeconds, arenaId = arena.id }
		stateEvent:FireClient(target, { type = "invite", from = player, arenaName = arena.name, expires = invites[target].expires })
		notify(player, `Challenge sent to {target.DisplayName}.`)
	elseif action == "respond" and typeof(arg) == "Instance" and arg:IsA("Player") then
		local from = arg :: Player
		local invite = invites[player]
		invites[player] = nil
		if not invite or invite.from ~= from or now() > invite.expires then
			return
		end
		if accept ~= true then
			notify(from, `{player.DisplayName} declined your duel.`)
			return
		end
		local arena = ArenaGeometry.get(invite.arenaId)
		if not arena or arenaBusy(arena) or matchOf[player] or matchOf[from] or from.Parent ~= Players then
			notify(player, "That duel can't start right now.", Theme.Danger)
			return
		end
		start(arena, from, player)
	elseif action == "forfeit" then
		local match = matchOf[player]
		if match then
			finish(match, DuelService.opponentOf(player), "forfeit")
		end
	end
end

-- Arena Champions boards: the server's top duelists by wins.
function refreshChampions()
	local rows = {}
	for _, p in Players:GetPlayers() do
		local profile = PlayerDataService.get(p)
		local record = profile and profile.duelRecord
		if record and (record.wins + record.losses + record.ties) > 0 then
			table.insert(rows, { name = p.DisplayName, w = record.wins, l = record.losses })
		end
	end
	table.sort(rows, function(x, y)
		return if x.w == y.w then x.l < y.l else x.w > y.w
	end)
	local lines = { "<b>⚔️ ARENA CHAMPIONS</b>", "" }
	for i = 1, math.min(6, #rows) do
		local r = rows[i]
		table.insert(lines, `{if i == 1 then "👑" else tostring(i) .. "."} {r.name}  {r.w}W {r.l}L`)
	end
	if #rows == 0 then
		table.insert(lines, "No duels yet.\nChallenge someone!")
	end
	local text = table.concat(lines, "\n")
	for _, label in CollectionService:GetTagged("ArenaChampionLabel") do
		if label:IsA("TextLabel") then
			label.Text = text
		end
	end
end

function DuelService.start()
	stateEvent = Net.get(RemoteNames.Events.DuelState)
	Net.get(RemoteNames.Events.DuelRequest).OnServerEvent:Connect(onRequest)

	-- Referee loop: the clock, escapes, and keeping spectators out of a live pit.
	task.spawn(function()
		while true do
			task.wait(0.25)
			for _, match in table.clone(matches) do
				if match.phase == "over" then
					continue
				end
				if now() >= match.endsAt then
					local a, b = match.players[1], match.players[2]
					local da, db = match.damage[a] or 0, match.damage[b] or 0
					finish(match, if da > db then a elseif db > da then b else nil, "time")
					continue
				end
				for _, p in match.players do
					local root = rootOf(p)
					local humanoid = humanoidOf(p)
					if p.Parent ~= Players or not root or not humanoid or humanoid.Health <= 0 or not ArenaGeometry.contains(match.arena, root.Position, 4) then
						-- Left, died some other way, or slipped out of the shield: counts as a loss.
						finish(match, DuelService.opponentOf(p), "escape")
						break
					end
				end
				for _, other in Players:GetPlayers() do
					if not matchOf[other] then
						local root = rootOf(other)
						if root and ArenaGeometry.contains(match.arena, root.Position, 0) then
							local character = other.Character
							if character then
								character:PivotTo(ArenaGeometry.standsSpot(match.arena, root.Position))
								notify(other, "A duel is on - watch from the stands!")
							end
						end
					end
				end
			end
			for target, invite in invites do
				if now() > invite.expires then
					invites[target] = nil
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		invites[player] = nil
		local match = matchOf[player]
		if match then
			finish(match, DuelService.opponentOf(player), "left")
		end
	end)
	task.spawn(function()
		while true do
			refreshChampions()
			task.wait(15)
		end
	end)
	Players.PlayerAdded:Connect(function(player)
		task.delay(5, function()
			if player.Parent == Players then
				broadcastArenas()
			end
		end)
	end)
end

return DuelService
