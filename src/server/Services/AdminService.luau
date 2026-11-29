--!strict
-- Staff tools for the owning group's high ranks: move people around, adjust XP / level /
-- rank, hand out titles, kick, announce, and start a free server blessing.
--
-- Security model: the client panel is just buttons. Every AdminCommand is re-checked
-- here against the caller's live group rank (AdminConfig), arguments are type-checked,
-- and every action is printed to the server log with who did what to whom.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AdminConfig = require(Shared.Config.AdminConfig)
local RankConfig = require(Shared.Config.RankConfig)
local WorldConfig = require(Shared.Config.WorldConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local Theme = require(Shared.Util.Theme)

local PlayerDataService = require(script.Parent.PlayerDataService)
local XPService = require(script.Parent.XPService)
local CosmeticService = require(script.Parent.CosmeticService)
local ServerBoostService = require(script.Parent.ServerBoostService)
local ItemService = require(script.Parent.ItemService)
local FunService = require(script.Parent.FunService)
local ItemConfig = require(Shared.Config.ItemConfig)

local AdminService = {}

local MAX_XP = 1e12
local COMMAND_COOLDOWN = 0.25

local isAdminCache: { [Player]: boolean } = {}
local lastCommandAt: { [Player]: number } = {}

local function ownerGroupId(): number?
	if game.CreatorType == Enum.CreatorType.Group and game.CreatorId ~= 0 then
		return game.CreatorId
	end
	return nil
end

local function computeIsAdmin(player: Player): boolean
	if RunService:IsStudio() and AdminConfig.EveryoneIsAdminInStudio then
		return true
	end
	if table.find(AdminConfig.ExtraAdminUserIds, player.UserId) then
		return true
	end
	local groupId = ownerGroupId()
	if not groupId then
		-- A user-owned experience: the owner is the admin.
		return game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId
	end
	local ok, rank = pcall(function()
		return player:GetRankInGroupAsync(groupId)
	end)
	return ok and rank >= AdminConfig.MinGroupRank
end

function AdminService.isAdmin(player: Player): boolean
	local cached = isAdminCache[player]
	if cached == nil then
		cached = computeIsAdmin(player)
		isAdminCache[player] = cached
	end
	return cached
end

local function reply(player: Player, ok: boolean, text: string)
	Net.get(RemoteNames.Events.AdminResult):FireClient(player, { ok = ok, text = text })
end

local function findTarget(name: unknown): Player?
	if type(name) ~= "string" or name == "" then
		return nil
	end
	local lower = string.lower(name)
	for _, p in Players:GetPlayers() do
		if string.lower(p.Name) == lower or string.lower(p.DisplayName) == lower then
			return p
		end
	end
	-- Unique prefix match, so admins can type "dr_fl" instead of the full name.
	local match: Player? = nil
	for _, p in Players:GetPlayers() do
		if string.sub(string.lower(p.Name), 1, #lower) == lower then
			if match then
				return nil
			end
			match = p
		end
	end
	return match
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function numberArg(value: unknown): number?
	local n = if type(value) == "number" then value elseif type(value) == "string" then tonumber(value) else nil
	if n == nil or n ~= n or math.abs(n) > MAX_XP then
		return nil
	end
	return n
end

type Handler = (admin: Player, target: Player?, value: unknown) -> (boolean, string)

local COMMANDS: { [string]: Handler } = {
	goto = function(admin, target)
		local to, me = target and rootOf(target), rootOf(admin)
		if not to or not me then
			return false, "Target has no character."
		end
		(admin.Character :: Model):PivotTo(to.CFrame * CFrame.new(0, 0, 4))
		return true, `Teleported to {(target :: Player).Name}.`
	end,
	bring = function(admin, target)
		local me, them = rootOf(admin), target and rootOf(target)
		if not me or not them or not target then
			return false, "Target has no character."
		end
		(target.Character :: Model):PivotTo(me.CFrame * CFrame.new(0, 0, -4))
		return true, `Brought {target.Name}.`
	end,
	sendWorld = function(admin, target, value)
		local world = type(value) == "string" and WorldConfig.getWorldById(value) or nil
		local who = target or admin
		if not world or world.placeId == 0 then
			return false, "Unknown world."
		end
		-- Staff travel ignores the level gate on purpose (moderating a higher world);
		-- the arrival gate there still checks, so send staff only.
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(world.placeId, { who })
		end)
		return ok, ok and `Sending {who.Name} to {world.displayName}.` or `Teleport failed: {err}`
	end,
	addXp = function(_admin, target, value)
		local amount = numberArg(value)
		local profile = target and PlayerDataService.get(target)
		if not target or not profile or not amount then
			return false, "Pick a player and enter an amount."
		end
		XPService.setXp(target, profile.xp + amount, "admin")
		return true, `{amount >= 0 and "Added" or "Removed"} {math.abs(amount)} XP {amount >= 0 and "to" or "from"} {target.Name}.`
	end,
	setXp = function(_admin, target, value)
		local amount = numberArg(value)
		if not target or not amount then
			return false, "Pick a player and enter an XP total."
		end
		XPService.setXp(target, amount, "admin")
		return true, `{target.Name} now has {math.floor(math.max(0, amount))} XP.`
	end,
	setLevel = function(_admin, target, value)
		local level = numberArg(value)
		if not target or not level or level < 1 then
			return false, "Pick a player and enter a level (1+)."
		end
		XPService.setXp(target, RankConfig.getXpForLevel(level), "admin")
		return true, `{target.Name} is now level {math.floor(level)}.`
	end,
	setRank = function(_admin, target, value)
		local rank = type(value) == "string" and RankConfig.getRankByName(value) or nil
		if not target or not rank then
			return false, "Pick a player and a rank."
		end
		XPService.setXp(target, rank.xpToReach, "admin")
		return true, `{target.Name} is now {rank.name}.`
	end,
	giveTitle = function(_admin, target, value)
		if not target or type(value) ~= "string" then
			return false, "Pick a player and enter a title."
		end
		local title = string.sub(string.gsub(value, "^%s+", ""), 1, 32)
		if title == "" then
			return false, "Title can't be empty."
		end
		CosmeticService.grantTitle(target, title)
		CosmeticService.equipTitle(target, title)
		return true, `Gave {target.Name} the title "{title}".`
	end,
	giveTokens = function(_admin, target, value)
		local amount = numberArg(value)
		if not target or not amount then
			return false, "Pick a player and enter an amount."
		end
		ItemService.addTokens(target, amount)
		return true, `Gave {target.Name} {math.floor(amount)} Tokens.`
	end,
	giveItem = function(_admin, target, value)
		if not target or type(value) ~= "string" then
			return false, "Pick a player and type an item name or id."
		end
		local query = string.lower(value)
		for _, item in ItemConfig.Items do
			if item.id == query or string.lower(item.name) == query then
				ItemService.grant(target, item)
				return true, `Gave {target.Name} {item.name}.`
			end
		end
		return false, "No item with that name."
	end,
	event = function(_admin, _target, value)
		if type(value) ~= "string" or not FunService.runEvent(string.lower(value)) then
			return false, "Type rain, rush or treasure."
		end
		return true, `Started event: {value}.`
	end,
	kick = function(admin, target)
		if not target then
			return false, "Pick a player."
		end
		if AdminService.isAdmin(target) and target ~= admin then
			return false, "Staff can't kick other staff."
		end
		target:Kick(`Removed by staff ({admin.Name}).`)
		return true, `Kicked {target.Name}.`
	end,
	announce = function(admin, _target, value)
		if type(value) ~= "string" or value == "" then
			return false, "Type a message."
		end
		Net.get(RemoteNames.Events.Notify):FireAllClients({
			text = `[STAFF] {admin.Name}: {string.sub(value, 1, 120)}`,
			color = Theme.Accent,
		})
		return true, "Announced."
	end,
	blessing = function(admin)
		ServerBoostService.adminActivate(admin.Name)
		return true, "Server blessing started."
	end,
}

local function onAdminCommand(admin: Player, command: unknown, targetName: unknown, value: unknown)
	if not AdminService.isAdmin(admin) then
		return -- not staff: ignore silently, don't confirm the remote exists
	end
	local now = os.clock()
	if now - (lastCommandAt[admin] or 0) < COMMAND_COOLDOWN then
		return
	end
	lastCommandAt[admin] = now
	if type(command) ~= "string" then
		return
	end
	local handler = COMMANDS[command]
	if not handler then
		reply(admin, false, "Unknown command.")
		return
	end
	local target = findTarget(targetName)
	local ok, success, message = pcall(handler, admin, target, value)
	if not ok then
		reply(admin, false, `Error: {success}`)
		return
	end
	print(`[Admin] {admin.Name} -> {command} {target and target.Name or "-"} {tostring(value)}: {message}`)
	reply(admin, success, message)
end

function AdminService.start()
	Net.get(RemoteNames.Events.AdminCommand).OnServerEvent:Connect(onAdminCommand)

	local function onJoin(player: Player)
		-- The attribute only decides whether the client shows the panel; the server
		-- never trusts it.
		player:SetAttribute("IsAdmin", AdminService.isAdmin(player))
	end
	Players.PlayerAdded:Connect(onJoin)
	for _, player in Players:GetPlayers() do
		task.spawn(onJoin, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		isAdminCache[player] = nil
		lastCommandAt[player] = nil
	end)
end

return AdminService
