--!strict
-- The Ship Dock, on the pier of every island:
--   Captain Colloway (a Gray, ship's captain) - talk to him. Under-level: he tells you
--     what you still need. Eligible: he congratulates you, names the Color you're sailing
--     to, and offers passage on his Torch Ship.
--   Two Gray guards who escort you aboard, and off again at the other end.
--   The Sculptor, by the harbor road - transforms you into your new Color (SkinService).
--
-- The cutscenes themselves run on the client (ShipCutsceneController): this service
-- validates, sends the actors and spots, and does the parts that must be server-side
-- (the teleport, and the transformation at the right beat).
--
-- Studio: travel can't teleport, so after the departure the arrival plays in place.
-- Set Workspace attribute "PreviewArrival" = true to play the arrival on join.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TeleportService = game:GetService("TeleportService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WorldConfig = require(Shared.Config.WorldConfig)
local RankConfig = require(Shared.Config.RankConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)

local XPService = require(script.Parent.XPService)
local QuestService = require(script.Parent.QuestService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local SkinService = require(script.Parent.SkinService)
local WorldStyles = require(script.Parent.Parent.World.WorldStyles)
local NpcBuilder = require(script.Parent.Parent.World.NpcBuilder)

local ShipService = {}

-- Layout (matches IslandBuilder's pier: deck top Y 3.1, x -6..6, z 214..318).
-- The Skyport: a landing pad at the island's south-east edge, by the harbor road. The
-- Torch Ship (a luxury interceptor) hovers over it, bow toward the island, boarding
-- hatch on its west flank with a ramp down to the pad.
local PAD_Y = 5.5 -- pad top (ground level)
local PAD_CENTER = Vector3.new(70, PAD_Y, 200)
local PAD_SIZE = Vector3.new(70, 12, 100)
local SHIP_CF = CFrame.new(70, PAD_Y + 8, 200) -- belly 8 studs over the pad, bow -Z
local HATCH = Vector3.new(64.2, PAD_Y + 9.2, 190) -- hatch sill (west flank)
local RAMP_FOOT = Vector3.new(50, PAD_Y, 190)
local DEPART_SECONDS = 14

local actors: {
	ship: Model?,
	captain: Model?,
	guards: { Model },
	sculptor: Model?,
	sculptorSpot: CFrame?,
} = { guards = {} }

local boarding: { [Player]: boolean } = {}
local arriving: { [Player]: boolean } = {}

------------------------------------------------------------------------------------
-- Building the dock
------------------------------------------------------------------------------------

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		if key ~= "Parent" then
			(p :: any)[key] = value
		end
	end
	p.Parent = props.Parent
	return p
end

-- Primitive Torch Ship (jet silhouette), used until the Blender TorchShip is imported
-- into ItemAssets. Same pivot and orientation: belly at the pivot, bow toward -Z,
-- hatch on the -X flank at z = -10.
local function primitiveShip(): Model
	local model = Instance.new("Model")
	model.Name = "TorchShip"
	local ivory, gold = Color3.fromRGB(240, 236, 228), Color3.fromRGB(225, 180, 70)
	local body = part({ Name = "Hull", Size = Vector3.new(11, 8.5, 60), CFrame = CFrame.new(0, 4.25, 4), Material = Enum.Material.SmoothPlastic, Color = ivory, Parent = model })
	part({ Name = "Hull", Shape = Enum.PartType.Ball, Size = Vector3.new(11, 8.5, 22), CFrame = CFrame.new(0, 4.25, -26), Material = Enum.Material.SmoothPlastic, Color = ivory, Parent = model })
	part({ Name = "Glass", Size = Vector3.new(5.5, 3.5, 16), CFrame = CFrame.new(0, 8.6, -20), Material = Enum.Material.Glass, Color = Color3.fromRGB(150, 200, 240), Transparency = 0.3, Parent = model })
	for side = -1, 1, 2 do
		part({ Name = "Hull", Size = Vector3.new(24, 0.9, 16), CFrame = CFrame.new(side * 15, 2.8, 18) * CFrame.Angles(0, side * 0.45, 0), Material = Enum.Material.SmoothPlastic, Color = ivory, Parent = model })
		part({ Name = "Trim", Size = Vector3.new(24, 0.5, 0.6), CFrame = CFrame.new(side * 15, 3.3, 10.5) * CFrame.Angles(0, side * 0.45, 0), Material = Enum.Material.Foil, Color = gold, Parent = model })
		part({ Name = "Hull", Size = Vector3.new(0.6, 10, 9), CFrame = CFrame.new(side * 3.4, 12, 33) * CFrame.Angles(0, 0, side * -0.35), Material = Enum.Material.SmoothPlastic, Color = ivory, Parent = model })
		part({ Name = "Trim", Size = Vector3.new(0.5, 0.5, 58), CFrame = CFrame.new(side * 5.6, 4.6, 4), Material = Enum.Material.Foil, Color = gold, Parent = model })
	end
	for _, x in { -5, 0, 5 } do
		local engine = part({ Name = "Engine", Shape = Enum.PartType.Cylinder, Size = Vector3.new(8, 4.4, 4.4), CFrame = CFrame.new(x, 4.25, 36) * CFrame.Angles(0, math.rad(90), 0), Material = Enum.Material.Metal, Color = Color3.fromRGB(50, 52, 60), Parent = model })
		part({ Name = "Glow", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 3.4, 3.4), CFrame = engine.CFrame * CFrame.new(-4.1, 0, 0), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 160, 80), Parent = model })
	end
	part({ Name = "Hatch", Size = Vector3.new(0.4, 6.2, 5), CFrame = CFrame.new(-5.6, 4.25, -10), Material = Enum.Material.Metal, Color = Color3.fromRGB(70, 64, 58), Parent = model })
	model.PrimaryPart = body
	model.WorldPivot = CFrame.new(0, 0, 0)
	return model
end

local function buildSkyport(parent: Instance, style: any)
	local folder = Instance.new("Folder")
	folder.Name = "Skyport"
	folder.Parent = parent
	local palette = style.palette
	local accent = palette.accent :: Color3
	-- Clear any terrain (grassy rises, beach) above the pad and walkway so they sit flush.
	local terrain = workspace.Terrain
	terrain:FillBlock(CFrame.new(PAD_CENTER + Vector3.new(0, 12, 0)), PAD_SIZE + Vector3.new(4, 12, 4), Enum.Material.Air)
	terrain:FillBlock(CFrame.new(21, PAD_Y + 12, 206), Vector3.new(32, 24, 14), Enum.Material.Air)
	part({ Name = "Pad", Size = PAD_SIZE, CFrame = CFrame.new(PAD_CENTER - Vector3.new(0, PAD_SIZE.Y / 2, 0)), Material = Enum.Material.Concrete, Color = (palette.stoneLight or palette.stone) :: Color3, Parent = folder })
	part({ Name = "PadTrim", Size = PAD_SIZE + Vector3.new(1.2, -11.6, 1.2), CFrame = CFrame.new(PAD_CENTER - Vector3.new(0, 0.3, 0)), Material = Enum.Material.Metal, Color = Color3.fromRGB(60, 62, 70), Parent = folder })
	-- Landing ring and centre sigil under the ship.
	for _, d in { 46, 44 } do
		part({ Name = if d == 46 then "LandingRing" else "LandingRingInner", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.12, d, d), CFrame = CFrame.new(PAD_CENTER + Vector3.new(0, 0.06 + (46 - d) * 0.005, 0)) * CFrame.Angles(0, 0, math.rad(90)), Material = if d == 46 then Enum.Material.Neon else Enum.Material.Concrete, Color = if d == 46 then accent else (palette.stoneLight or palette.stone) :: Color3, CanCollide = false, Parent = folder })
	end
	for k = 0, 3 do
		part({ Name = "Chevron", Size = Vector3.new(1.2, 0.1, 8), CFrame = CFrame.new(PAD_CENTER + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, k * math.pi / 2 + math.pi / 4, 0) * CFrame.new(0, 0, -14), Material = Enum.Material.Neon, Color = accent, CanCollide = false, Parent = folder })
	end
	-- Edge lights around the pad.
	for x = -1, 1, 2 do
		for z = PAD_CENTER.Z - PAD_SIZE.Z / 2 + 5, PAD_CENTER.Z + PAD_SIZE.Z / 2 - 5, 10 do
			local light = part({ Name = "EdgeLight", Size = Vector3.new(1, 0.3, 1), CFrame = CFrame.new(PAD_CENTER.X + x * (PAD_SIZE.X / 2 - 1), PAD_Y + 0.15, z), Material = Enum.Material.Neon, Color = accent, CanCollide = false, Parent = folder })
			light.CastShadow = false
		end
	end
	-- Beacon towers on the seaward corners.
	for _, corner in { Vector3.new(PAD_CENTER.X + 31, PAD_Y, PAD_CENTER.Z - 46), Vector3.new(PAD_CENTER.X + 31, PAD_Y, PAD_CENTER.Z + 46) } do
		part({ Name = "BeaconTower", Size = Vector3.new(2, 24, 2), CFrame = CFrame.new(corner + Vector3.new(0, 12, 0)), Material = Enum.Material.Metal, Color = Color3.fromRGB(70, 72, 80), Parent = folder })
		local beacon = part({ Name = "Beacon", Shape = Enum.PartType.Ball, Size = Vector3.new(2.6, 2.6, 2.6), CFrame = CFrame.new(corner + Vector3.new(0, 25, 0)), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 70, 70), Parent = folder })
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 80, 80)
		light.Range = 30
		light.Parent = beacon
	end
	-- Walkway from the harbor road.
	part({ Name = "Walkway", Size = Vector3.new(28, 1, 10), CFrame = CFrame.new(21, PAD_Y - 0.5, 206), Material = Enum.Material.Concrete, Color = (palette.stoneLight or palette.stone) :: Color3, Parent = folder })
	-- Boarding ramp from the pad up to the hatch.
	local rise = HATCH.Y - RAMP_FOOT.Y
	local run = HATCH.X - RAMP_FOOT.X
	local length = math.sqrt(rise * rise + run * run)
	local mid = (HATCH + RAMP_FOOT) / 2
	local ramp = part({ Name = "BoardingRamp", Size = Vector3.new(length, 0.6, 5), CFrame = CFrame.new(mid) * CFrame.Angles(0, 0, math.atan2(rise, run)), Material = Enum.Material.DiamondPlate, Color = Color3.fromRGB(150, 150, 158), Parent = folder })
	for side = -1, 1, 2 do
		part({ Name = "RampRail", Size = Vector3.new(length, 0.25, 0.25), CFrame = ramp.CFrame * CFrame.new(0, 2.4, side * 2.4), Material = Enum.Material.Foil, Color = Color3.fromRGB(225, 180, 70), CanCollide = false, Parent = folder })
	end
	-- Sign by the walkway.
	local post = part({ Name = "SkyportSign", Size = Vector3.new(1, 12, 1), CFrame = CFrame.new(37, PAD_Y + 6, 212), Material = Enum.Material.Metal, Color = Color3.fromRGB(70, 72, 80), Parent = folder })
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromScale(18, 4)
	board.StudsOffset = Vector3.new(0, 8, 0)
	board.MaxDistance = 220
	board.LightInfluence = 0
	board.Parent = post
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.RichText = true
	label.Text = `<b>🚀 SKYPORT</b>\n<font size="16">Captain Colloway flies you to the next island</font>`
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = accent:Lerp(Color3.new(1, 1, 1), 0.4)
	label.TextStrokeTransparency = 0.3
	label.Parent = board
	-- Cargo crates.
	for i = 0, 4 do
		part({ Name = "Crate", Size = Vector3.new(4, 4, 4), CFrame = CFrame.new(98 - (i % 2) * 4.2, PAD_Y + 2 + (if i == 4 then 4 else 0), 236 - (i // 2) * 4.2) * CFrame.Angles(0, i * 0.2, 0), Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(140, 105, 70), Parent = folder })
	end
end

local function buildShip(parent: Instance): Model
	local assets = ServerStorage:FindFirstChild("ItemAssets")
	local template = assets and assets:FindFirstChild("TorchShip")
	local ship: Model
	-- Only the jet-shaped asset fits the Skyport; the older boat-shaped import has no Hatch.
	if template and template:IsA("Model") and template:FindFirstChild("Hatch") then
		ship = template:Clone()
		for _, d in ship:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = d.Name == "Hull"
				d.CanQuery = true
				d.Massless = false
			end
		end
	else
		ship = primitiveShip()
	end
	ship.Name = "TorchShip"
	ship:PivotTo(SHIP_CF)
	ship.Parent = parent
	for _, glow in ship:GetDescendants() do
		if glow:IsA("BasePart") and glow.Name == "Glow" then
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 170, 90)
			light.Range = 14
			light.Brightness = 2
			light.Parent = glow
		end
	end
	-- Hover: a gentle bob (server side; slow enough to replicate smoothly).
	task.spawn(function()
		local t0 = os.clock()
		while ship.Parent do
			if not ship:GetAttribute("InCutscene") then
				local t = os.clock() - t0
				ship:PivotTo(SHIP_CF * CFrame.new(0, math.sin(t * 0.8) * 0.4, 0) * CFrame.Angles(math.sin(t * 0.6) * 0.01, 0, math.sin(t * 0.7) * 0.012))
			end
			task.wait(0.1)
		end
	end)
	return ship
end

local function buildCaptain(parent: Instance): Model
	local cf = CFrame.lookAt(Vector3.new(44, PAD_Y, 199), Vector3.new(0, PAD_Y, 199))
	local rig = NpcBuilder.npc("CaptainColloway", "Captain Colloway", cf, {
		skin = Color3.fromRGB(200, 196, 190),
		torso = Color3.fromRGB(96, 100, 92),
		legs = Color3.fromRGB(70, 72, 68),
	}, parent)
	NpcBuilder.grayUniform(rig, true)
	local prompt = NpcBuilder.prompt(rig, "Talk", "Captain Colloway")
	if prompt then
		prompt.Triggered:Connect(function(player)
			ShipService.talk(player)
		end)
	end
	return rig
end

local function buildGuard(parent: Instance, index: number, cf: CFrame): Model
	local rig = NpcBuilder.npc(`ShipGuard{index}`, "Gray Legionnaire", cf, {
		skin = Color3.fromRGB(205, 200, 195),
		torso = Color3.fromRGB(96, 100, 92),
		legs = Color3.fromRGB(60, 62, 58),
	}, parent, 1.08)
	NpcBuilder.grayUniform(rig, false)
	NpcBuilder.attach(rig, "RightHand", { Name = "Spear", Size = Vector3.new(0.18, 8, 0.18), Material = Enum.Material.Metal, Color = Color3.fromRGB(60, 50, 45) }, CFrame.new(0, 2.4, 0))
	NpcBuilder.attach(rig, "RightHand", { Name = "SpearTip", Size = Vector3.new(0.3, 0.9, 0.3), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 170, 90) }, CFrame.new(0, 6.8, 0))
	return rig
end

local function buildSculptor(parent: Instance, style: any)
	local x, z = 18, 188
	local IslandBuilder = require(script.Parent.Parent.World.IslandBuilder)
	local y = math.max(IslandBuilder.surfaceHeight(x, z), 1)
	local accent = style.palette.accent :: Color3
	local dais = part({
		Name = "SculptorDais",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 14, 14),
		CFrame = CFrame.new(x, y + 0.4, z) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Marble,
		Color = Color3.fromRGB(235, 230, 240),
		Parent = parent,
	})
	part({
		Name = "SculptorRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, 12, 12),
		CFrame = dais.CFrame * CFrame.new(0.52, 0, 0),
		Material = Enum.Material.Neon,
		Color = accent,
		CanCollide = false,
		Parent = parent,
	})
	part({ Name = "SculptorDaisInner", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.14, 11, 11), CFrame = dais.CFrame * CFrame.new(0.55, 0, 0), Material = Enum.Material.Marble, Color = Color3.fromRGB(235, 230, 240), Parent = parent })
	for side = -1, 1, 2 do
		local pylon = part({ Name = "Pylon", Size = Vector3.new(1.4, 9, 1.4), CFrame = CFrame.new(x + 4, y + 5, z + side * 5.5) * CFrame.Angles(0, math.rad(45), 0), Material = Enum.Material.Glass, Color = Color3.fromRGB(200, 160, 255), Transparency = 0.2, Parent = parent })
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(210, 170, 255)
		light.Range = 14
		light.Parent = pylon
	end
	-- Sculptors are Violets: robes in amethyst, silver sigils.
	local cf = CFrame.lookAt(Vector3.new(x + 3, y + 0.9, z), Vector3.new(0, y + 0.9, z))
	local rig = NpcBuilder.npc("Sculptor", "Sculptor Aurelian", cf, { skin = Color3.fromRGB(235, 225, 240), torso = Color3.fromRGB(110, 60, 160), legs = Color3.fromRGB(80, 40, 120) }, parent)
	NpcBuilder.attach(rig, "UpperTorso", { Name = "Mantle", Size = Vector3.new(2.3, 0.4, 1.3), Material = Enum.Material.Foil, Color = Color3.fromRGB(210, 210, 225) }, CFrame.new(0, 0.85, 0))
	NpcBuilder.attach(rig, "LowerTorso", { Name = "Robe", Size = Vector3.new(2.1, 3.4, 1.3), Material = Enum.Material.Fabric, Color = Color3.fromRGB(110, 60, 160) }, CFrame.new(0, -1.6, 0))
	actors.sculptorSpot = CFrame.lookAt(Vector3.new(x - 3, y + 0.9, z), Vector3.new(x + 3, y + 0.9, z))
	local root = rig:FindFirstChild("HumanoidRootPart")
	if root then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TalkPrompt"
		prompt.ActionText = "Talk"
		prompt.ObjectText = "The Sculptor"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight = false
		prompt.Parent = root
		prompt.Triggered:Connect(function(player)
			ShipService.sculpt(player)
		end)
	end
	actors.sculptor = rig
end

------------------------------------------------------------------------------------
-- Dialogue and travel
------------------------------------------------------------------------------------

local function nextWorld(): WorldConfig.WorldInfo?
	local current = WorldConfig.getCurrentWorld()
	return WorldConfig.Worlds[current.order + 1]
end

local function dialog(player: Player, payload: { [string]: any })
	Net.get(RemoteNames.Events.CaptainDialog):FireClient(player, payload)
end

local function colorOf(rankName: string): Color3
	local info = RankConfig.getRankByName(rankName)
	return info and info.chatTagColor or Color3.new(1, 1, 1)
end

function ShipService.talk(player: Player)
	if boarding[player] then
		return
	end
	local name = player.DisplayName
	local target = nextWorld()
	local level = XPService.getLevel(player) or 1
	if not target then
		dialog(player, {
			speaker = "Captain Colloway",
			lines = {
				`Well, {name}. This is as far as my charts go.`,
				"There's no island above this one. But the ladder never ends - keep earning, keep giving, and make this summit yours.",
			},
			canBoard = false,
		})
		return
	end
	local newColor = target.requiredRank ~= WorldConfig.getCurrentWorld().requiredRank
	if not WorldConfig.canEnter(target, level) then
		dialog(player, {
			speaker = "Captain Colloway",
			lines = {
				`Not yet, {name}. My Torch Ship only carries those who've earned the passage.`,
				`{target.displayName} needs Level {target.requiredLevel}. You're Level {level}. Donate, help others and climb - I'll be right here.`,
			},
			canBoard = false,
			nextName = target.displayName,
			nextColor = colorOf(target.requiredRank),
		})
		return
	end
	dialog(player, {
		speaker = "Captain Colloway",
		lines = {
			`Congratulations, {name}! You've earned it.`,
			if newColor
				then `You're bound for {target.displayName}. From today you are {target.requiredRank}. Shall we sail?`
				else `Next stop: {target.displayName}, deeper into {target.requiredRank} country. Shall we sail?`,
		},
		canBoard = target.placeId ~= 0 or RunService:IsStudio(),
		nextName = target.displayName,
		nextColor = colorOf(target.requiredRank),
		nextRank = target.requiredRank,
	})
end

local function arrivalPayload(player: Player): { [string]: any }
	local pending = SkinService.pendingTransform(player)
	local profile = PlayerDataService.get(player)
	local rank = RankConfig.getRankForXp(profile and profile.xp or 0)
	return {
		phase = "arrive",
		ship = actors.ship,
		shipCf = SHIP_CF,
		hatch = HATCH,
		rampFoot = RAMP_FOOT,
		padY = PAD_Y,
		guards = actors.guards,
		sculptor = actors.sculptor,
		sculptorSpot = actors.sculptorSpot,
		worldName = WorldConfig.getCurrentWorld().displayName,
		newRank = if pending then rank.name else nil,
		rankColor = rank.chatTagColor,
	}
end

local function playArrival(player: Player)
	arriving[player] = true
	Net.get(RemoteNames.Events.ShipCutscene):FireClient(player, arrivalPayload(player))
	-- If the client never reaches the Sculptor beat (left, crashed), drop the flag.
	task.delay(60, function()
		arriving[player] = nil
	end)
end

local function board(player: Player)
	if boarding[player] then
		return
	end
	local target = nextWorld()
	local level = XPService.getLevel(player) or 1
	if not target or not WorldConfig.canEnter(target, level) then
		return
	end
	if target.placeId == 0 and not RunService:IsStudio() then
		return
	end
	boarding[player] = true
	QuestService.reportProgress(player, "world_travel")
	Net.get(RemoteNames.Events.ShipCutscene):FireClient(player, {
		phase = "depart",
		ship = actors.ship,
		shipCf = SHIP_CF,
		captain = actors.captain,
		guards = actors.guards,
		hatch = HATCH,
		rampFoot = RAMP_FOOT,
		padY = PAD_Y,
		worldName = target.displayName,
		rankColor = colorOf(target.requiredRank),
		seconds = DEPART_SECONDS,
	})
	task.delay(DEPART_SECONDS, function()
		if player.Parent ~= Players then
			return
		end
		if RunService:IsStudio() then
			-- No teleports in Studio: play the arrival right here instead.
			boarding[player] = nil
			playArrival(player)
			return
		end
		local options = Instance.new("TeleportOptions")
		options:SetTeleportData({ arrival = "ship", from = WorldConfig.getCurrentWorld().id })
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(target.placeId, { player }, options)
		end)
		if not ok then
			warn(`[ShipService] teleport failed for {player.Name}: {err}`)
			boarding[player] = nil
			Net.get(RemoteNames.Events.WorldTravelDenied):FireClient(player, "The Torch Ship couldn't launch - please try again.")
		end
	end)
end

-- The Sculptor: transform players who've earned a Color he hasn't carved yet.
function ShipService.sculpt(player: Player)
	if arriving[player] or boarding[player] then
		return
	end
	if not SkinService.pendingTransform(player) then
		dialog(player, {
			speaker = "Sculptor Aurelian",
			lines = {
				`Your colours suit you, {player.DisplayName}.`,
				"Earn the next Color and come back - I'll carve you anew. (Change skins any time in Shop > Skins.)",
			},
			canBoard = false,
		})
		return
	end
	local payload = arrivalPayload(player)
	payload.phase = "sculpt"
	arriving[player] = true
	Net.get(RemoteNames.Events.ShipCutscene):FireClient(player, payload)
	task.delay(30, function()
		arriving[player] = nil
	end)
end

local function onRequest(player: Player, action: unknown)
	if action == "board" then
		board(player)
	elseif action == "transform" then
		-- The client's cutscene reached the Sculptor's flash; do the real change now.
		if arriving[player] then
			arriving[player] = nil
			if SkinService.pendingTransform(player) then
				SkinService.transform(player)
			end
		end
	end
end

function ShipService.start()
	local root = Workspace:FindFirstChild("GeneratedWorld") or Workspace
	local folder = Instance.new("Folder")
	folder.Name = "ShipDock"
	folder.Parent = root
	local world = WorldConfig.getCurrentWorld()
	buildSkyport(folder, WorldStyles.get(world.id))
	actors.ship = buildShip(folder)
	actors.captain = buildCaptain(folder)
	actors.guards = {
		buildGuard(folder, 1, CFrame.lookAt(Vector3.new(49, PAD_Y, 185.5), Vector3.new(0, PAD_Y, 185.5))),
		buildGuard(folder, 2, CFrame.lookAt(Vector3.new(49, PAD_Y, 194.5), Vector3.new(0, PAD_Y, 194.5))),
	}
	buildSculptor(folder, WorldStyles.get(world.id))

	Net.get(RemoteNames.Events.RequestBoardShip).OnServerEvent:Connect(onRequest)

	PlayerDataService.DataLoaded:Connect(function(player: Player)
		local data = player:GetJoinData().TeleportData
		local viaShip = type(data) == "table" and (data :: any).arrival == "ship"
		if not viaShip and not (RunService:IsStudio() and Workspace:GetAttribute("PreviewArrival")) then
			return
		end
		task.spawn(function()
			if not player:HasAppearanceLoaded() then
				player.CharacterAppearanceLoaded:Wait()
			end
			task.wait(0.5)
			playArrival(player)
		end)
	end)
	Players.PlayerRemoving:Connect(function(player)
		boarding[player] = nil
		arriving[player] = nil
	end)
end

return ShipService
