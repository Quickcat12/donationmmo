--!strict
-- Duel Arenas: small stone rings around the island where Razors and swords from the
-- item shop actually do something. Rules, all enforced here:
--   - damage only lands when BOTH players stand inside the same arena (no lobby griefing)
--   - stepping out of an arena heals you to full
--   - a knockout pays a little XP + Tokens, with a per-victim cooldown so two friends
--     can't farm each other
-- Weapons are Tools tagged "DuelWeapon" by ItemService; this service owns their swings.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemConfig = require(Shared.Config.ItemConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local Theme = require(Shared.Util.Theme)

local XPService = require(script.Parent.XPService)
local ItemService = require(script.Parent.ItemService)
local QuestService = require(script.Parent.QuestService)

local DuelService = {}

local ARENA_TAG = "DuelArena"
local WEAPON_TAG = "DuelWeapon"
local KO_XP = 40
local KO_TOKENS = 10
local KO_COOLDOWN = 20

local lastSwing: { [Player]: number } = {}
local lastKO: { [string]: number } = {} -- "attacker:victim" -> os.clock()

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- The arena a player is standing in, if any.
function DuelService.arenaOf(player: Player): BasePart?
	local root = rootOf(player)
	if not root then
		return nil
	end
	for _, arena in CollectionService:GetTagged(ARENA_TAG) do
		if arena:IsA("BasePart") then
			local radius = (arena:GetAttribute("Radius") :: number?) or 16
			local offset = root.Position - arena.Position
			if Vector2.new(offset.X, offset.Z).Magnitude <= radius and offset.Y > -3 and offset.Y < 25 then
				return arena
			end
		end
	end
	return nil
end

local function notify(player: Player, text: string, color: Color3?)
	Net.get(RemoteNames.Events.Notify):FireClient(player, { text = text, color = color or Theme.Accent })
end

local function hitSpark(at: Vector3, color: Color3)
	local spark = Instance.new("Part")
	spark.Anchored = true
	spark.CanCollide = false
	spark.CanQuery = false
	spark.Transparency = 1
	spark.Size = Vector3.new(0.2, 0.2, 0.2)
	spark.Position = at
	spark.Parent = workspace
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new(color)
	emitter.Size = NumberSequence.new(0.6, 0)
	emitter.Lifetime = NumberRange.new(0.25, 0.45)
	emitter.Speed = NumberRange.new(10, 18)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.LightEmission = 1
	emitter.Rate = 0
	emitter.Parent = spark
	emitter:Emit(18)
	task.delay(1, function()
		spark:Destroy()
	end)
end

local function onKO(attacker: Player, victim: Player)
	local key = `{attacker.UserId}:{victim.UserId}`
	local now = os.clock()
	if now - (lastKO[key] or -math.huge) < KO_COOLDOWN then
		notify(attacker, `You beat {victim.Name}! (rewards on cooldown for this opponent)`)
		return
	end
	lastKO[key] = now
	XPService.grantXp(attacker, KO_XP, "duel_win")
	ItemService.addTokens(attacker, KO_TOKENS)
	QuestService.reportProgress(attacker, "duel_win")
	notify(attacker, `⚔️ You defeated {victim.Name}! +{KO_TOKENS} 💰`, Theme.Success)
	notify(victim, `⚔️ {attacker.Name} won the duel. Rematch?`, Theme.Danger)
end

local function swing(player: Player, tool: Tool)
	local itemId = tool:GetAttribute("ItemId")
	local item = type(itemId) == "string" and ItemConfig.get(itemId) or nil
	if not item or item.kind ~= "weapon" then
		return
	end
	local now = os.clock()
	if now - (lastSwing[player] or 0) < (item.cooldown or 0.6) then
		return
	end
	lastSwing[player] = now

	-- The default Animate script plays its slash when a "toolanim" value appears.
	local anim = Instance.new("StringValue")
	anim.Name = "toolanim"
	anim.Value = "Slash"
	anim.Parent = tool
	task.delay(0.3, function()
		anim:Destroy()
	end)

	local arena = DuelService.arenaOf(player)
	local root = rootOf(player)
	if not arena or not root then
		return -- swinging outside an arena is just for show
	end
	local range = item.range or 6
	for _, other in Players:GetPlayers() do
		if other == player then
			continue
		end
		local otherRoot = rootOf(other)
		local humanoid = other.Character and other.Character:FindFirstChildOfClass("Humanoid")
		if not otherRoot or not humanoid or humanoid.Health <= 0 or DuelService.arenaOf(other) ~= arena then
			continue
		end
		local offset = otherRoot.Position - root.Position
		if offset.Magnitude > range or root.CFrame.LookVector:Dot(offset.Unit) < 0.25 then
			continue
		end
		humanoid:TakeDamage(item.damage or 10)
		hitSpark(otherRoot.Position + Vector3.new(0, 0.5, 0), item.glowColor or Color3.fromRGB(255, 230, 180))
		if humanoid.Health <= 0 then
			onKO(player, other)
		end
	end
end

local function hookWeapon(tool: Instance)
	if not tool:IsA("Tool") then
		return
	end
	tool.Activated:Connect(function()
		local character = tool.Parent
		local player = character and Players:GetPlayerFromCharacter(character)
		if player then
			swing(player, tool)
		end
	end)
end

function DuelService.start()
	for _, tool in CollectionService:GetTagged(WEAPON_TAG) do
		hookWeapon(tool)
	end
	CollectionService:GetInstanceAddedSignal(WEAPON_TAG):Connect(hookWeapon)

	-- Out of the arena = full health, so a duel never follows you back to your booth.
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid and humanoid.Health > 0 and humanoid.Health < humanoid.MaxHealth and not DuelService.arenaOf(player) then
					humanoid.Health = humanoid.MaxHealth
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastSwing[player] = nil
	end)
end

return DuelService
