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

local ShipService = {}

-- Layout (matches IslandBuilder's pier: deck top Y 3.1, x -6..6, z 214..318).
local DECK_Y = 3.1
local SHIP_CF = CFrame.new(25, DECK_Y + 0.3, 292) * CFrame.Angles(0, math.pi, 0) -- bow out to sea (+Z)
local GANGWAY_Z = 298
local DEPART_SECONDS = 13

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

-- Primitive Torch Ship, used until the Blender TorchShip is imported into ItemAssets.
local function primitiveShip(): Model
	local model = Instance.new("Model")
	model.Name = "TorchShip"
	local ivory, gold = Color3.fromRGB(240, 236, 228), Color3.fromRGB(225, 180, 70)
	local hull = part({ Name = "Hull", Size = Vector3.new(11, 4, 40), CFrame = CFrame.new(0, -2.2, 0), Material = Enum.Material.SmoothPlastic, Color = ivory, Parent = model })
	part({ Name = "Hull", Size = Vector3.new(8, 3, 8), CFrame = CFrame.new(0, -2, -22) * CFrame.Angles(0, math.rad(45), 0), Material = Enum.Material.SmoothPlastic, Color = ivory, Parent = model })
	part({ Name = "Deck", Size = Vector3.new(9, 0.3, 30), CFrame = CFrame.new(0, 0.15, -2), Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(110, 80, 55), Parent = model })
	part({ Name = "Deck", Size = Vector3.new(8, 4, 8), CFrame = CFrame.new(0, 2.2, 13), Material = Enum.Material.SmoothPlastic, Color = ivory, Parent = model })
	part({ Name = "Glass", Size = Vector3.new(7.6, 2.4, 0.3), CFrame = CFrame.new(0, 2.6, 8.9), Material = Enum.Material.Glass, Color = Color3.fromRGB(150, 200, 240), Transparency = 0.35, Parent = model })
	for side = -1, 1, 2 do
		part({ Name = "Trim", Size = Vector3.new(0.4, 0.4, 40), CFrame = CFrame.new(side * 5.6, 0.1, 0), Material = Enum.Material.Foil, Color = gold, Parent = model })
		part({ Name = "Hull", Size = Vector3.new(7, 0.5, 9), CFrame = CFrame.new(side * 8.5, -0.8, 7) * CFrame.Angles(0, side * 0.35, 0), Material = Enum.Material.SmoothPlastic, Color = ivory, Parent = model })
		local engine = part({ Name = "Engine", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4, 3.4, 3.4), CFrame = CFrame.new(side * 2.6, -0.8, 21.5) * CFrame.Angles(0, math.rad(90), 0), Material = Enum.Material.Metal, Color = Color3.fromRGB(50, 52, 60), Parent = model })
		part({ Name = "Glow", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 2.6, 2.6), CFrame = engine.CFrame * CFrame.new(-2.05, 0, 0), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 160, 80), Parent = model })
	end
	part({ Name = "Trim", Size = Vector3.new(0.6, 0.6, 5), CFrame = CFrame.new(0, 0.2, -24), Material = Enum.Material.Foil, Color = gold, Parent = model })
	model.PrimaryPart = hull
	model.WorldPivot = CFrame.new(0, 0, 0)
	-- The primitive is modelled bow toward -Z like the Blender one.
	return model
end

local function buildShip(parent: Instance): Model
	local assets = ServerStorage:FindFirstChild("ItemAssets")
	local template = assets and assets:FindFirstChild("TorchShip")
	local ship: Model
	if template and template:IsA("Model") then
		ship = template:Clone()
		for _, d in ship:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = d.Name == "Deck" or d.Name == "Hull"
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
	-- Gangway from the pier's rail gap to the ship's side.
	part({
		Name = "Gangway",
		Size = Vector3.new(14, 0.4, 4.5),
		CFrame = CFrame.new(12.5, DECK_Y + 0.15, GANGWAY_Z),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(120, 90, 60),
		Parent = parent,
	})
	for side = -1, 1, 2 do
		part({ Name = "GangwayRail", Size = Vector3.new(14, 0.3, 0.3), CFrame = CFrame.new(12.5, DECK_Y + 2.4, GANGWAY_Z + side * 2.2), Material = Enum.Material.Foil, Color = Color3.fromRGB(225, 180, 70), CanCollide = false, Parent = parent })
	end
	return ship
end

-- An NPC from a HumanoidDescription (no catalog assets needed: colours + scale only),
-- with extra parts welded on for hats, armour and props.
local function npc(name: string, displayName: string, cf: CFrame, colors: { skin: Color3, torso: Color3, legs: Color3 }, parent: Instance, height: number?): Model
	local description = Instance.new("HumanoidDescription")
	description.HeadColor = colors.skin
	description.LeftArmColor = colors.torso
	description.RightArmColor = colors.torso
	description.TorsoColor = colors.torso
	description.LeftLegColor = colors.legs
	description.RightLegColor = colors.legs
	description.HeightScale = height or 1
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	local rig: Model
	if ok and model then
		rig = model
	else
		-- Fallback figure if the rig can't be generated.
		rig = Instance.new("Model")
		local root = part({ Name = "HumanoidRootPart", Size = Vector3.new(2, 2, 1), Transparency = 1, CFrame = cf, Parent = rig })
		part({ Name = "UpperTorso", Size = Vector3.new(2, 2.4, 1), Color = colors.torso, CFrame = cf, Parent = rig })
		part({ Name = "Head", Size = Vector3.new(1.2, 1.2, 1.2), Color = colors.skin, CFrame = cf * CFrame.new(0, 1.8, 0), Parent = rig })
		Instance.new("Humanoid").Parent = rig
		rig.PrimaryPart = root
	end
	rig.Name = name
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayName = displayName
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
		humanoid.NameDisplayDistance = 60
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
	local root = rig:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.Anchored = true
	end
	rig:PivotTo(cf + Vector3.new(0, 3 * (height or 1), 0))
	rig.Parent = parent
	return rig
end

local function attach(rig: Model, limbName: string, props: { [string]: any }, offset: CFrame)
	local limb = rig:FindFirstChild(limbName) :: BasePart?
	if not limb then
		return
	end
	props.Anchored = false
	props.CanCollide = false
	props.CanQuery = false
	props.Massless = true
	props.CFrame = limb.CFrame * offset
	props.Parent = rig
	local p = part(props)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = limb
	weld.Part1 = p
	weld.Parent = p
end

local function buildCaptain(parent: Instance): Model
	local cf = CFrame.lookAt(Vector3.new(-1.5, DECK_Y, 300), Vector3.new(-1.5, DECK_Y, 250))
	local gray, coat = Color3.fromRGB(200, 196, 190), Color3.fromRGB(75, 78, 86)
	local rig = npc("CaptainColloway", "Captain Colloway", cf, { skin = gray, torso = coat, legs = Color3.fromRGB(55, 57, 64) }, parent)
	-- Captain's cap with a silver band, and an iron Gray sigil on the chest.
	attach(rig, "Head", { Name = "Cap", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 1.35, 1.35), Material = Enum.Material.Fabric, Color = Color3.fromRGB(45, 47, 54) }, CFrame.new(0, 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)))
	attach(rig, "Head", { Name = "CapBrim", Size = Vector3.new(1.2, 0.1, 0.5), Material = Enum.Material.Fabric, Color = Color3.fromRGB(30, 30, 34) }, CFrame.new(0, 0.42, -0.7))
	attach(rig, "Head", { Name = "CapBand", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.12, 1.4, 1.4), Material = Enum.Material.Metal, Color = Color3.fromRGB(190, 195, 205) }, CFrame.new(0, 0.42, 0) * CFrame.Angles(0, 0, math.rad(90)))
	attach(rig, "UpperTorso", { Name = "Sigil", Size = Vector3.new(0.35, 0.35, 0.05), Material = Enum.Material.Metal, Color = Color3.fromRGB(190, 195, 205) }, CFrame.new(-0.45, 0.35, -0.52) * CFrame.Angles(0, 0, math.rad(45)))
	local root = rig:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TalkPrompt"
		prompt.ActionText = "Talk"
		prompt.ObjectText = "Captain Colloway"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight = false
		prompt.Parent = root
		prompt.Triggered:Connect(function(player)
			ShipService.talk(player)
		end)
	end
	return rig
end

local function buildGuard(parent: Instance, index: number, cf: CFrame): Model
	local armor = Color3.fromRGB(70, 72, 80)
	local rig = npc(`ShipGuard{index}`, "Gray Legionnaire", cf, { skin = Color3.fromRGB(205, 200, 195), torso = armor, legs = Color3.fromRGB(50, 52, 58) }, parent, 1.08)
	attach(rig, "Head", { Name = "Helm", Size = Vector3.new(1.3, 0.8, 1.3), Material = Enum.Material.Metal, Color = Color3.fromRGB(95, 98, 108) }, CFrame.new(0, 0.4, 0))
	attach(rig, "Head", { Name = "Crest", Size = Vector3.new(0.18, 0.5, 1.2), Material = Enum.Material.Fabric, Color = Color3.fromRGB(150, 40, 40) }, CFrame.new(0, 0.95, 0))
	attach(rig, "UpperTorso", { Name = "Chestplate", Size = Vector3.new(2.1, 1.7, 1.15), Material = Enum.Material.Metal, Color = Color3.fromRGB(105, 108, 118) }, CFrame.new(0, 0.1, 0))
	attach(rig, "RightHand", { Name = "Spear", Size = Vector3.new(0.18, 8, 0.18), Material = Enum.Material.Metal, Color = Color3.fromRGB(60, 50, 45) }, CFrame.new(0, 2.4, 0))
	attach(rig, "RightHand", { Name = "SpearTip", Size = Vector3.new(0.3, 0.9, 0.3), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 170, 90) }, CFrame.new(0, 6.8, 0))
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
	local rig = npc("Sculptor", "Sculptor Aurelian", cf, { skin = Color3.fromRGB(235, 225, 240), torso = Color3.fromRGB(110, 60, 160), legs = Color3.fromRGB(80, 40, 120) }, parent)
	attach(rig, "UpperTorso", { Name = "Mantle", Size = Vector3.new(2.3, 0.4, 1.3), Material = Enum.Material.Foil, Color = Color3.fromRGB(210, 210, 225) }, CFrame.new(0, 0.85, 0))
	attach(rig, "LowerTorso", { Name = "Robe", Size = Vector3.new(2.1, 3.4, 1.3), Material = Enum.Material.Fabric, Color = Color3.fromRGB(110, 60, 160) }, CFrame.new(0, -1.6, 0))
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
		gangwayZ = GANGWAY_Z,
		deckY = DECK_Y,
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
	actors.ship = buildShip(folder)
	actors.captain = buildCaptain(folder)
	actors.guards = {
		buildGuard(folder, 1, CFrame.lookAt(Vector3.new(4, DECK_Y, GANGWAY_Z - 4), Vector3.new(-10, DECK_Y, GANGWAY_Z - 4))),
		buildGuard(folder, 2, CFrame.lookAt(Vector3.new(4, DECK_Y, GANGWAY_Z + 4), Vector3.new(-10, DECK_Y, GANGWAY_Z + 4))),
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
