--!strict
-- The moment-to-moment reward layer (FunConfig): Token orbs all over the island, timed
-- session gifts, the free spin wheel, and random server events (Token Rain, Double XP
-- Rush, Treasure Hunt). Every payout runs through XPService/ItemService, so it feeds
-- the same ladder, Hype meter and quests as everything else.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FunConfig = require(Shared.Config.FunConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)

local PlayerDataService = require(script.Parent.PlayerDataService)
local XPService = require(script.Parent.XPService)
local ItemService = require(script.Parent.ItemService)
local QuestService = require(script.Parent.QuestService)
local IslandBuilder = require(script.Parent.Parent.World.IslandBuilder)

local FunService = {}

local GROUND_Y = IslandBuilder.GroundY
local ORB_TAG = "TokenOrb"

local rng = Random.new()
local orbFolder: Folder
local sessionStart: { [Player]: number } = {}
local giftsClaimed: { [Player]: { [number]: boolean } } = {}
local xpRushUntil = 0

local function announce(title: string, subtitle: string, color: Color3, seconds: number)
	Net.get(RemoteNames.Events.EventAnnouncement):FireAllClients({
		title = title,
		subtitle = subtitle,
		color = color,
		seconds = seconds,
	})
end

------------------------------------------------------------------------------------
-- Token orbs
------------------------------------------------------------------------------------

local function randomGroundPoint(minR: number, maxR: number): Vector3?
	for _ = 1, 12 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = math.sqrt(rng:NextNumber((minR / maxR) ^ 2, 1)) * maxR
		local x, z = math.cos(a) * r, math.sin(a) * r
		local h = IslandBuilder.surfaceHeight(x, z)
		-- Land only (and not up a cliff), so every orb is reachable on foot.
		if h > 2 and h < GROUND_Y + 30 then
			return Vector3.new(x, h + 2.2, z)
		end
	end
	return nil
end

local function collect(orb: BasePart, player: Player)
	if not orb.Parent or orb:GetAttribute("Taken") then
		return
	end
	-- Server-side reach check: a touch event alone can be spoofed from far away.
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (root.Position - orb.Position).Magnitude > 14 then
		return
	end
	orb:SetAttribute("Taken", true)
	local rare = orb:GetAttribute("Rare") == true
	local tokens = orb:GetAttribute("Tokens") :: number? or FunConfig.Orbs.Tokens
	local xp = orb:GetAttribute("Xp") :: number? or FunConfig.Orbs.Xp
	local position = orb.Position
	orb:Destroy()
	ItemService.addTokens(player, tokens)
	XPService.grantXp(player, xp, "orb")
	QuestService.reportProgress(player, "orb_collect")
	Net.get(RemoteNames.Events.OrbCollected):FireClient(player, { position = position, tokens = tokens, rare = rare })
end

local function makeOrb(position: Vector3, rare: boolean, physics: boolean): Part
	local orb = Instance.new("Part")
	orb.Name = rare and "DiamondOrb" or "TokenOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(1, 1, 1) * (rare and 2.4 or 1.7)
	orb.Material = Enum.Material.Neon
	orb.Color = rare and Color3.fromRGB(110, 230, 255) or Color3.fromRGB(255, 205, 70)
	orb.CanCollide = physics
	orb.CanQuery = false
	orb.Anchored = not physics
	orb.CastShadow = false
	orb.Position = position
	orb:SetAttribute("Rare", rare)
	orb:SetAttribute("Tokens", rare and FunConfig.Orbs.RareTokens or FunConfig.Orbs.Tokens)
	orb:SetAttribute("Xp", rare and FunConfig.Orbs.RareXp or FunConfig.Orbs.Xp)
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(orb.Color)
	sparkle.Size = NumberSequence.new(0.35, 0)
	sparkle.Lifetime = NumberRange.new(0.6, 1)
	sparkle.Rate = rare and 10 or 3
	sparkle.Speed = NumberRange.new(0.5, 1)
	sparkle.LightEmission = 1
	sparkle.Parent = orb
	if rare then
		local light = Instance.new("PointLight")
		light.Color = orb.Color
		light.Range = 10
		light.Parent = orb
	end
	orb.Touched:Connect(function(hit)
		local model = hit:FindFirstAncestorOfClass("Model")
		local player = model and Players:GetPlayerFromCharacter(model)
		if player then
			collect(orb, player)
		end
	end)
	orb.Parent = orbFolder
	CollectionService:AddTag(orb, ORB_TAG)
	if physics then
		orb:SetNetworkOwner(nil)
		-- Settle and freeze once landed so a rain doesn't roll into the sea.
		task.delay(5, function()
			if orb.Parent then
				orb.Anchored = true
				orb.CanCollide = false
			end
		end)
	end
	return orb
end

local function countOrbs(): number
	local n = 0
	for _, orb in orbFolder:GetChildren() do
		if orb:GetAttribute("Event") ~= true then
			n += 1
		end
	end
	return n
end

local function orbLoop()
	while true do
		task.wait(FunConfig.Orbs.RespawnSeconds)
		if countOrbs() < FunConfig.Orbs.MaxOnIsland then
			local point = randomGroundPoint(20, FunConfig.Orbs.SpawnRadius)
			if point then
				makeOrb(point, rng:NextNumber() < FunConfig.Orbs.RareChance, false)
			end
		end
	end
end

------------------------------------------------------------------------------------
-- Gifts
------------------------------------------------------------------------------------

local function pushGifts(player: Player)
	local started = sessionStart[player]
	if not started then
		return
	end
	local claimed = {}
	local claimedSet = giftsClaimed[player]
	if claimedSet then
		for index in claimedSet do
			table.insert(claimed, index)
		end
	end
	Net.get(RemoteNames.Events.GiftsUpdated):FireClient(player, {
		elapsed = os.time() - started,
		claimed = claimed,
	})
end

local function onClaimGift(player: Player, index: unknown)
	if type(index) ~= "number" then
		return
	end
	local tier = FunConfig.Gifts[index]
	local started = sessionStart[player]
	local claimed = giftsClaimed[player]
	local profile = PlayerDataService.get(player)
	if not tier or not started or not claimed or claimed[index] or not profile then
		return
	end
	if os.time() - started < tier.minutes * 60 then
		return
	end
	claimed[index] = true
	ItemService.addTokens(player, tier.tokens)
	if tier.xp then
		XPService.grantXp(player, tier.xp, "gift")
	end
	if tier.spins then
		profile.spins.extra += tier.spins
	end
	pushGifts(player)
	FunService.pushSpins(player)
end

------------------------------------------------------------------------------------
-- Spin wheel (free only)
------------------------------------------------------------------------------------

function FunService.pushSpins(player: Player)
	local profile = PlayerDataService.get(player)
	if not profile then
		return
	end
	local nextFree = profile.spins.lastFree + FunConfig.FreeSpinHours * 3600
	Net.get(RemoteNames.Events.SpinUpdated):FireClient(player, {
		extra = profile.spins.extra,
		freeIn = math.max(0, nextFree - os.time()),
	})
end

local function pickReward(): number
	local total = 0
	for _, reward in FunConfig.SpinRewards do
		total += reward.weight
	end
	local roll = rng:NextNumber(0, total)
	for i, reward in FunConfig.SpinRewards do
		roll -= reward.weight
		if roll <= 0 then
			return i
		end
	end
	return 1
end

local spinning: { [Player]: boolean } = {}

local function onSpin(player: Player)
	local profile = PlayerDataService.get(player)
	if not profile or spinning[player] then
		return
	end
	local freeReady = os.time() >= profile.spins.lastFree + FunConfig.FreeSpinHours * 3600
	if freeReady then
		profile.spins.lastFree = os.time()
	elseif profile.spins.extra > 0 then
		profile.spins.extra -= 1
	else
		return
	end
	spinning[player] = true
	local index = pickReward()
	local reward = FunConfig.SpinRewards[index]
	Net.get(RemoteNames.Events.SpinResult):FireClient(player, index)
	-- Pay out when the wheel stops on the client (~4s), so the reveal lands first.
	task.delay(4.2, function()
		spinning[player] = nil
		if not player.Parent then
			return
		end
		if reward.kind == "tokens" then
			ItemService.addTokens(player, reward.amount)
		elseif reward.kind == "xp" then
			XPService.grantXp(player, reward.amount, "spin")
		elseif reward.kind == "boost" then
			local current = player:GetAttribute("PersonalBoostUntil")
			local base = math.max(os.time(), type(current) == "number" and current or 0)
			player:SetAttribute("PersonalBoostUntil", base + reward.amount)
		end
		QuestService.reportProgress(player, "spin")
		FunService.pushSpins(player)
	end)
end

------------------------------------------------------------------------------------
-- Random server events
------------------------------------------------------------------------------------

local function tokenRain()
	announce("💰 TOKEN RAIN!", "Tokens are falling on the plaza - grab them!", Color3.fromRGB(255, 205, 70), 6)
	for i = 1, FunConfig.Events.TokenRainOrbs do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(5, 70)
		local orb = makeOrb(Vector3.new(math.cos(a) * r, GROUND_Y + rng:NextNumber(40, 70), math.sin(a) * r), rng:NextNumber() < 0.08, true)
		orb:SetAttribute("Event", true)
		task.delay(60, function()
			if orb.Parent then
				orb:Destroy()
			end
		end)
		if i % 10 == 0 then
			task.wait(0.4)
		end
	end
end

local function xpRush()
	xpRushUntil = os.time() + FunConfig.Events.XpRushSeconds
	announce(
		`⚡ {FunConfig.Events.XpRushMultiplier}x XP RUSH!`,
		`Everything pays double XP for {FunConfig.Events.XpRushSeconds // 60} minutes`,
		Color3.fromRGB(120, 200, 255),
		6
	)
end

local AREA_NAMES = {
	{ angle = 0, name = "the east beach" },
	{ angle = 90, name = "the harbor" },
	{ angle = 180, name = "the west shore" },
	{ angle = 270, name = "the lighthouse cliffs" },
}

local function treasureHunt()
	local point = randomGroundPoint(120, 215)
	if not point then
		return
	end
	local angle = (math.deg(math.atan2(point.Z, point.X)) + 360) % 360
	local hint = AREA_NAMES[1].name
	local best = 999
	for _, area in AREA_NAMES do
		local diff = math.abs(((angle - area.angle + 540) % 360) - 180)
		if diff < best then
			best, hint = diff, area.name
		end
	end
	local chest = Instance.new("Part")
	chest.Name = "TreasureChest"
	chest.Size = Vector3.new(4, 3, 3)
	chest.Anchored = true
	chest.Material = Enum.Material.Foil
	chest.Color = Color3.fromRGB(230, 185, 70)
	chest.Position = point + Vector3.new(0, -0.4, 0)
	chest.Parent = orbFolder
	local beacon = Instance.new("Attachment")
	beacon.Parent = chest
	local beam = Instance.new("ParticleEmitter")
	beam.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 220, 110))
	beam.Size = NumberSequence.new(1.2, 0)
	beam.Lifetime = NumberRange.new(2, 3)
	beam.Speed = NumberRange.new(12, 18)
	beam.SpreadAngle = Vector2.new(4, 4)
	beam.EmissionDirection = Enum.NormalId.Top
	beam.Rate = 30
	beam.LightEmission = 1
	beam.Parent = beacon
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 210, 100)
	light.Range = 20
	light.Brightness = 3
	light.Parent = chest
	local found = false
	chest.Touched:Connect(function(hit)
		local model = hit:FindFirstAncestorOfClass("Model")
		local player = model and Players:GetPlayerFromCharacter(model)
		if not player or found then
			return
		end
		found = true
		chest:Destroy()
		ItemService.addTokens(player, FunConfig.Events.TreasureTokens)
		XPService.grantXp(player, FunConfig.Events.TreasureXp, "treasure")
		announce("🏆 TREASURE FOUND!", `{player.Name} found the chest: +{FunConfig.Events.TreasureTokens} Tokens`, Color3.fromRGB(255, 210, 90), 5)
	end)
	announce("🗺️ TREASURE HUNT!", `A golden chest appeared near {hint}. First to find it wins!`, Color3.fromRGB(255, 210, 90), 7)
	task.delay(FunConfig.Events.TreasureSeconds, function()
		if chest.Parent and not found then
			chest:Destroy()
		end
	end)
end

local function eventLoop()
	local events = { tokenRain, xpRush, treasureHunt }
	local last = 0
	while true do
		task.wait(rng:NextInteger(FunConfig.Events.MinGapSeconds, FunConfig.Events.MaxGapSeconds))
		if #Players:GetPlayers() == 0 then
			continue
		end
		local index = rng:NextInteger(1, #events)
		if index == last then
			index = index % #events + 1
		end
		last = index
		task.spawn(events[index])
	end
end

-- Exposed for the staff panel.
FunService.runEvent = function(name: string): boolean
	local map = { rain = tokenRain, rush = xpRush, treasure = treasureHunt }
	local fn = map[name]
	if fn then
		task.spawn(fn)
		return true
	end
	return false
end

------------------------------------------------------------------------------------

function FunService.start()
	orbFolder = Instance.new("Folder")
	orbFolder.Name = "TokenOrbs"
	orbFolder.Parent = Workspace

	XPService.addMultiplierProvider(function()
		return if os.time() < xpRushUntil then FunConfig.Events.XpRushMultiplier else 1
	end)

	Net.get(RemoteNames.Events.RequestClaimGift).OnServerEvent:Connect(onClaimGift)
	Net.get(RemoteNames.Events.RequestSpin).OnServerEvent:Connect(onSpin)

	PlayerDataService.DataLoaded:Connect(function(player: Player)
		sessionStart[player] = os.time()
		giftsClaimed[player] = {}
		pushGifts(player)
		FunService.pushSpins(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		sessionStart[player] = nil
		giftsClaimed[player] = nil
		spinning[player] = nil
	end)

	-- Fill the island at boot so the first player sees orbs everywhere.
	for _ = 1, FunConfig.Orbs.MaxOnIsland do
		local point = randomGroundPoint(20, FunConfig.Orbs.SpawnRadius)
		if point then
			makeOrb(point, rng:NextNumber() < FunConfig.Orbs.RareChance, false)
		end
	end
	task.spawn(orbLoop)
	task.spawn(eventLoop)
end

return FunService
