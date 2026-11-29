--!strict
-- Duel Arenas: long curved sand pits (colosseum style) in the open land around the
-- booths, ArenaGeometry says where. Each one is a war zone: floating stones you can
-- climb with double/triple jumps, broken pillars and barricades for cover, craters,
-- wreckage, braziers, banners, terraced stands for spectators, gate arches at both
-- ends, and a Trainer by the gate. A shield (ArenaShield) wraps the pit all the way up:
-- DuelService raises it during a duel so nobody gets in or out.
--
-- Every world dresses its arenas differently (THEMES): ash and iron for Gray, overgrown
-- jade for Green, frozen crystal for Blue, amethyst for Purple, gold for Gold, ice
-- diamond for Diamond, pearl and starlight for Celestial.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")

local ArenaGeometry = require(ReplicatedStorage:WaitForChild("Shared").Util.ArenaGeometry)
local NpcBuilder = require(script.Parent.NpcBuilder)

local ArenaBuilder = {}

-- Ground height lookup (IslandBuilder.surfaceHeight), set in build().
local heightAt: (number, number) -> number = function()
	return 5
end
local function ground(x: number, z: number, fallback: number): number
	return math.max(fallback, heightAt(x, z))
end

type Theme = {
	stone: Color3,
	stoneMaterial: Enum.Material,
	rock: Color3,
	accent: Color3,
	accentMaterial: Enum.Material,
	banner: Color3,
	fire: Color3,
	shield: Color3,
	prop: "iron" | "vines" | "ice" | "crystal" | "gold" | "diamond" | "star",
}

local function c(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local THEMES: { [number]: Theme } = {
	[1] = { stone = c(120, 116, 110), stoneMaterial = Enum.Material.Cobblestone, rock = c(90, 86, 82), accent = c(150, 150, 155), accentMaterial = Enum.Material.CorrodedMetal, banner = c(140, 40, 40), fire = c(255, 140, 60), shield = c(255, 150, 90), prop = "iron" },
	[2] = { stone = c(128, 122, 112), stoneMaterial = Enum.Material.Slate, rock = c(96, 92, 84), accent = c(160, 155, 140), accentMaterial = Enum.Material.CorrodedMetal, banner = c(120, 50, 40), fire = c(255, 150, 70), shield = c(255, 170, 110), prop = "iron" },
	[3] = { stone = c(110, 128, 104), stoneMaterial = Enum.Material.Slate, rock = c(80, 98, 78), accent = c(90, 210, 120), accentMaterial = Enum.Material.Marble, banner = c(40, 130, 70), fire = c(140, 255, 150), shield = c(110, 255, 150), prop = "vines" },
	[4] = { stone = c(104, 124, 112), stoneMaterial = Enum.Material.Slate, rock = c(70, 96, 80), accent = c(100, 220, 160), accentMaterial = Enum.Material.Marble, banner = c(30, 120, 90), fire = c(130, 255, 190), shield = c(110, 255, 190), prop = "vines" },
	[5] = { stone = c(150, 170, 190), stoneMaterial = Enum.Material.Glacier, rock = c(110, 130, 160), accent = c(80, 160, 250), accentMaterial = Enum.Material.Glass, banner = c(40, 80, 170), fire = c(120, 190, 255), shield = c(110, 180, 255), prop = "ice" },
	[6] = { stone = c(130, 110, 150), stoneMaterial = Enum.Material.Basalt, rock = c(90, 70, 110), accent = c(180, 110, 240), accentMaterial = Enum.Material.Glass, banner = c(110, 50, 160), fire = c(210, 140, 255), shield = c(200, 140, 255), prop = "crystal" },
	[7] = { stone = c(225, 200, 140), stoneMaterial = Enum.Material.Marble, rock = c(190, 150, 70), accent = c(240, 195, 70), accentMaterial = Enum.Material.Foil, banner = c(240, 240, 235), fire = c(255, 210, 110), shield = c(255, 215, 110), prop = "gold" },
	[8] = { stone = c(205, 225, 240), stoneMaterial = Enum.Material.Marble, rock = c(150, 190, 220), accent = c(130, 225, 255), accentMaterial = Enum.Material.Glass, banner = c(220, 240, 255), fire = c(140, 230, 255), shield = c(140, 235, 255), prop = "diamond" },
	[9] = { stone = c(235, 230, 245), stoneMaterial = Enum.Material.Marble, rock = c(200, 190, 230), accent = c(230, 190, 255), accentMaterial = Enum.Material.Neon, banner = c(255, 245, 255), fire = c(240, 200, 255), shield = c(240, 200, 255), prop = "star" },
	[10] = { stone = c(240, 236, 250), stoneMaterial = Enum.Material.Marble, rock = c(210, 200, 240), accent = c(255, 230, 255), accentMaterial = Enum.Material.Neon, banner = c(255, 240, 220), fire = c(255, 230, 255), shield = c(255, 230, 255), prop = "star" },
}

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

local function polar(angle: number, r: number, y: number): Vector3
	return Vector3.new(math.cos(angle) * r, y, math.sin(angle) * r)
end

-- Runs `fn(angle, chord)` for segments along an arc of radius r.
local function alongArc(arena: ArenaGeometry.Arena, r: number, segLength: number, fn: (number, number) -> ())
	local length = arena.span * r
	local count = math.max(2, math.ceil(length / segLength))
	local step = arena.span / count
	for i = 0, count - 1 do
		local a = arena.angle - arena.span / 2 + step * (i + 0.5)
		fn(a, 2 * r * math.sin(step / 2) + 0.4)
	end
end

local function tangentFrame(angle: number, r: number, y: number): CFrame
	local p = polar(angle, r, y)
	-- Look along the arc (tangent), so X is radial and Z runs along the arc.
	local tangent = Vector3.new(-math.sin(angle), 0, math.cos(angle))
	return CFrame.lookAt(p, p + tangent)
end

------------------------------------------------------------------------------------

local function buildShield(folder: Instance, arena: ArenaGeometry.Arena, theme: Theme)
	local shields = Instance.new("Folder")
	shields.Name = "Shield"
	shields.Parent = folder
	local h = ArenaGeometry.Height
	local y = arena.floorY + h / 2 - 4
	local function wall(cf: CFrame, width: number)
		local p = part({
			Name = "ShieldWall",
			Size = Vector3.new(1, h, width),
			CFrame = cf,
			Material = Enum.Material.ForceField,
			Color = theme.shield,
			Transparency = 0.9,
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
			Parent = shields,
		})
		p:SetAttribute("ArenaId", arena.id)
		CollectionService:AddTag(p, "ArenaShield")
	end
	for _, r in { arena.rIn, arena.rOut } do
		alongArc(arena, r, 10, function(angle, chord)
			wall(tangentFrame(angle, r, y), chord)
		end)
	end
	for _, side in { -1, 1 } do
		local a = arena.angle + side * arena.span / 2
		local mid = (arena.rIn + arena.rOut) / 2
		local p = polar(a, mid, y)
		wall(CFrame.lookAt(p, p + Vector3.new(math.cos(a), 0, math.sin(a))) * CFrame.Angles(0, math.rad(90), 0), arena.rOut - arena.rIn)
	end
end

local function buildStands(folder: Instance, arena: ArenaGeometry.Arena, theme: Theme, groundY: number)
	local stands = Instance.new("Folder")
	stands.Name = "Stands"
	stands.Parent = folder
	-- Outer side: four tiers rising away from the pit. Inner side: two low tiers.
	for tier = 0, 3 do
		local r = arena.rOut + 3 + tier * 3
		alongArc(arena, r, 9, function(angle, chord)
			part({
				Name = "Tier",
				Size = Vector3.new(3, 1.6 * (tier + 1), chord),
				CFrame = tangentFrame(angle, r, groundY + 0.8 * (tier + 1)),
				Material = theme.stoneMaterial,
				Color = theme.stone:Lerp(Color3.new(1, 1, 1), tier * 0.04),
				Parent = stands,
			})
		end)
	end
	for tier = 0, 1 do
		local r = arena.rIn - 3 - tier * 3
		alongArc(arena, r, 9, function(angle, chord)
			part({
				Name = "Tier",
				Size = Vector3.new(3, 1.4 * (tier + 1), chord),
				CFrame = tangentFrame(angle, r, groundY + 0.7 * (tier + 1)),
				Material = theme.stoneMaterial,
				Color = theme.stone,
				Parent = stands,
			})
		end)
	end
	-- Parapet right at the pit edge, with columns, braziers and banners every so often.
	for _, r in { arena.rIn - 1, arena.rOut + 1 } do
		local k = 0
		alongArc(arena, r, 12, function(angle, chord)
			k += 1
			part({ Name = "Parapet", Size = Vector3.new(1.4, 2.6, chord), CFrame = tangentFrame(angle, r, groundY + 1.3), Material = theme.stoneMaterial, Color = theme.rock, Parent = stands })
			if k % 2 == 0 then
				local base = polar(angle, r, groundY)
				part({ Name = "Column", Size = Vector3.new(2.2, 14, 2.2), CFrame = CFrame.new(base + Vector3.new(0, 7, 0)), Material = theme.stoneMaterial, Color = theme.stone, Parent = stands })
				local bowl = part({ Name = "Brazier", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.2, 3.2, 3.2), CFrame = CFrame.new(base + Vector3.new(0, 14.6, 0)) * CFrame.Angles(0, 0, math.rad(90)), Material = theme.accentMaterial, Color = theme.accent, Parent = stands })
				local fire = Instance.new("Fire")
				fire.Size = 5
				fire.Heat = 9
				fire.Color = theme.fire
				fire.SecondaryColor = theme.accent
				fire.Parent = bowl
				local light = Instance.new("PointLight")
				light.Color = theme.fire
				light.Range = 24
				light.Brightness = 1.4
				light.Parent = bowl
				local banner = part({
					Name = "Banner",
					Size = Vector3.new(0.15, 6, 2.4),
					CFrame = tangentFrame(angle, r + (if r > arena.rIn then 1.3 else -1.3), groundY + 8.5),
					Material = Enum.Material.Fabric,
					Color = theme.banner,
					CanCollide = false,
					Parent = stands,
				})
				banner.CastShadow = false
			end
		end)
	end
end

local function gateArch(folder: Instance, arena: ArenaGeometry.Arena, theme: Theme, side: number, groundY: number)
	local a = arena.angle + side * (arena.span / 2 + 0.035)
	local mid = (arena.rIn + arena.rOut) / 2
	local center = polar(a, mid, groundY)
	local radial = Vector3.new(math.cos(a), 0, math.sin(a))
	for _, off in { -20, 20 } do
		local p = center + radial * off
		-- Pillars reach down to the real ground (hillsides) and up to the lintel.
		local bottom = math.min(heightAt(p.X, p.Z), groundY) - 2
		local top = groundY + 22
		part({ Name = "GatePillar", Size = Vector3.new(4, top - bottom, 4), CFrame = CFrame.new(p.X, (top + bottom) / 2, p.Z), Material = theme.stoneMaterial, Color = theme.stone, Parent = folder })
		part({ Name = "GateCap", Size = Vector3.new(5, 1.5, 5), CFrame = CFrame.new(p.X, groundY + 22.5, p.Z), Material = theme.accentMaterial, Color = theme.accent, Parent = folder })
	end
	local lintel = part({
		Name = "GateLintel",
		Size = Vector3.new(44, 3, 4),
		CFrame = CFrame.lookAt(center + Vector3.new(0, 21, 0), center + Vector3.new(0, 21, 0) + Vector3.new(-radial.Z, 0, radial.X)) * CFrame.Angles(0, math.rad(90), 0),
		Material = theme.stoneMaterial,
		Color = theme.rock,
		Parent = folder,
	})
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromScale(26, 5)
	board.StudsOffset = Vector3.new(0, 5, 0)
	board.MaxDistance = 260
	board.LightInfluence = 0
	board.Parent = lintel
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.RichText = true
	label.Text = `<b>⚔️ {string.upper(arena.name)}</b>\n<font size="16">Duel Arena · walk in to challenge someone</font>`
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = theme.accent:Lerp(Color3.new(1, 1, 1), 0.4)
	label.TextStrokeTransparency = 0.25
	label.Parent = board
end

-- The war zone inside the pit. Deterministic per arena/world so every server matches.
local function buildWarZone(folder: Instance, arena: ArenaGeometry.Arena, theme: Theme, order: number)
	local zone = Instance.new("Folder")
	zone.Name = "WarZone"
	zone.Parent = folder
	local rng = Random.new(#arena.id * 977 + order * 131)
	local floorY = arena.floorY
	local rocks = ServerStorage:FindFirstChild("LobbyAssets")

	local function spot(minS: number, maxS: number): Vector3
		return ArenaGeometry.point(arena, rng:NextNumber(0.08, 0.92), rng:NextNumber(minS, maxS), floorY)
	end

	-- Floating stones in tiers: low ones you can hop onto, high ones for triple jumps.
	for i = 1, 18 do
		local p = spot(0.12, 0.88)
		local height = 6 + (i % 6) * 9 + rng:NextNumber(0, 5)
		local size = rng:NextNumber(7, 12)
		local cf = CFrame.new(p.X, floorY + height, p.Z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
		local stone: Instance
		local template = rocks and rocks:FindFirstChild(({ "RockA", "RockB", "RockC" })[i % 3 + 1])
		if template and template:IsA("Model") then
			local clone = template:Clone()
			clone:ScaleTo(size / 8)
			clone:PivotTo(cf)
			for _, d in clone:GetDescendants() do
				if d:IsA("BasePart") then
					d.Anchored = true
					d.Color = theme.rock
				end
			end
			clone.Parent = zone
			stone = clone
		else
			stone = part({ Name = "FloatingStone", Size = Vector3.new(size, 2.4, size * 0.8), CFrame = cf, Material = Enum.Material.Rock, Color = theme.rock, Parent = zone })
		end
		-- A flat standable cap so every floating stone is a real platform.
		local top = part({ Name = "StoneTop", Size = Vector3.new(size * 0.7, 0.6, size * 0.55), CFrame = cf * CFrame.new(0, 1.4, 0), Material = theme.stoneMaterial, Color = theme.stone, Parent = zone })
		if i % 3 == 0 then
			-- A few drift slowly up and down (carried by the client's moving-platform code).
			CollectionService:AddTag(top, "MovingPlatform")
			local offset = Vector3.new(0, rng:NextNumber(4, 8), 0)
			TweenService:Create(top, TweenInfo.new(rng:NextNumber(3.5, 6), Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { CFrame = top.CFrame + offset }):Play()
			if stone:IsA("BasePart") then
				TweenService:Create(stone, TweenInfo.new(rng:NextNumber(3.5, 6), Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { CFrame = stone.CFrame + offset }):Play()
			end
		end
		local glow = part({ Name = "StoneGlow", Shape = Enum.PartType.Ball, Size = Vector3.new(1, 1, 1), CFrame = cf * CFrame.new(0, -1.8, 0), Material = Enum.Material.Neon, Color = theme.accent, CanCollide = false, CanQuery = false, Parent = zone })
		glow.CastShadow = false
	end
	-- Broken pillars for cover.
	for _ = 1, 10 do
		local p = spot(0.15, 0.85)
		local h = rng:NextNumber(6, 18)
		local tilt = rng:NextNumber(-0.15, 0.15)
		part({ Name = "BrokenPillar", Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, 4, 4), CFrame = CFrame.new(p + Vector3.new(0, h / 2, 0)) * CFrame.Angles(tilt, 0, math.rad(90)), Material = theme.stoneMaterial, Color = theme.stone, Parent = zone })
	end
	-- Barricades / low walls.
	for _ = 1, 8 do
		local p = spot(0.2, 0.8)
		local len = rng:NextNumber(10, 18)
		part({ Name = "Barricade", Size = Vector3.new(len, rng:NextNumber(3, 5), 2), CFrame = CFrame.new(p + Vector3.new(0, 2, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), rng:NextNumber(-0.05, 0.05)), Material = theme.stoneMaterial, Color = theme.rock, Parent = zone })
	end
	-- Scorch craters on the sand.
	for _ = 1, 9 do
		local p = spot(0.1, 0.9)
		local d = rng:NextNumber(6, 12)
		part({ Name = "Crater", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.12, d, d), CFrame = CFrame.new(p + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Basalt, Color = Color3.fromRGB(40, 36, 34), CanCollide = false, Parent = zone })
	end
	-- Theme set-pieces.
	for i = 1, 5 do
		local p = spot(0.25, 0.75)
		if theme.prop == "iron" then
			-- Wrecked siege machine: a tilted iron hull and snapped beams.
			part({ Name = "Wreck", Size = Vector3.new(10, 5, 16), CFrame = CFrame.new(p + Vector3.new(0, 2, 0)) * CFrame.Angles(0.2, rng:NextNumber(0, 6), 0.35), Material = Enum.Material.CorrodedMetal, Color = theme.accent, Parent = zone })
			part({ Name = "WreckBeam", Size = Vector3.new(1.2, 1.2, 18), CFrame = CFrame.new(p + Vector3.new(3, 5, 0)) * CFrame.Angles(0.6, rng:NextNumber(0, 6), 0), Material = Enum.Material.Wood, Color = Color3.fromRGB(70, 50, 36), Parent = zone })
		elseif theme.prop == "vines" then
			part({ Name = "RuinArch", Size = Vector3.new(14, 12, 3), CFrame = CFrame.new(p + Vector3.new(0, 6, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0.08), Material = Enum.Material.Slate, Color = theme.stone, Parent = zone })
			part({ Name = "Vines", Size = Vector3.new(14.4, 6, 3.4), CFrame = CFrame.new(p + Vector3.new(0, 9, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0.08), Material = Enum.Material.LeafyGrass, Color = Color3.fromRGB(60, 130, 60), CanCollide = false, Parent = zone })
		else
			-- Crystal / gold / star obelisks and shards.
			local mat = if theme.prop == "gold" then Enum.Material.Foil elseif theme.prop == "star" then Enum.Material.Neon else Enum.Material.Glass
			local h = rng:NextNumber(10, 22)
			local shard = part({ Name = "Obelisk", Size = Vector3.new(3.4, h, 3.4), CFrame = CFrame.new(p + Vector3.new(0, h / 2, 0)) * CFrame.Angles(rng:NextNumber(-0.25, 0.25), rng:NextNumber(0, 6), rng:NextNumber(-0.25, 0.25)), Material = mat, Color = theme.accent, Transparency = if mat == Enum.Material.Glass then 0.2 else 0, Parent = zone })
			if i % 2 == 0 then
				local light = Instance.new("PointLight")
				light.Color = theme.accent
				light.Range = 18
				light.Parent = shard
			end
		end
	end
end

-- "Arena Champions": a stone tablet by the east gate; DuelService fills it in.
local function championBoard(folder: Instance, arena: ArenaGeometry.Arena, theme: Theme, groundY: number)
	local a = arena.angle + arena.span / 2 + 0.1
	local p0 = polar(a, arena.rIn + 8, groundY)
	groundY = ground(p0.X, p0.Z, groundY)
	local p = Vector3.new(p0.X, groundY, p0.Z)
	local gate = polar(arena.angle + arena.span / 2, (arena.rIn + arena.rOut) / 2, groundY)
	local face = Vector3.new(gate.X, groundY, gate.Z) + (p - gate).Unit * 30
	local tablet = part({
		Name = "ChampionBoard",
		Size = Vector3.new(9, 11, 1),
		CFrame = CFrame.lookAt(p + Vector3.new(0, 5.5, 0), Vector3.new(face.X, groundY + 5.5, face.Z)),
		Material = theme.stoneMaterial,
		Color = theme.stone,
		Parent = folder,
	})
	part({ Name = "ChampionCap", Size = Vector3.new(10, 1, 1.6), CFrame = tablet.CFrame * CFrame.new(0, 6, 0), Material = theme.accentMaterial, Color = theme.accent, Parent = folder })
	local surface = Instance.new("SurfaceGui")
	surface.Face = Enum.NormalId.Front
	surface.CanvasSize = Vector2.new(360, 440)
	surface.LightInfluence = 0.2
	surface.Parent = tablet
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.RichText = true
	label.TextWrapped = true
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Font = Enum.Font.GothamBold
	label.TextSize = 30
	label.TextColor3 = Color3.fromRGB(255, 240, 210)
	label.Text = "<b>⚔️ ARENA CHAMPIONS</b>\n\nNo duels yet."
	label.Parent = surface
	CollectionService:AddTag(label, "ArenaChampionLabel")
end

local function buildTrainer(folder: Instance, arena: ArenaGeometry.Arena, theme: Theme, groundY: number)
	-- Just outside the arena's west gate, facing the people walking in.
	local a = arena.angle - arena.span / 2 - 0.1
	local p0 = polar(a, arena.rIn + 7, groundY)
	local p = Vector3.new(p0.X, ground(p0.X, p0.Z, groundY), p0.Z)
	local gate = polar(arena.angle - arena.span / 2, (arena.rIn + arena.rOut) / 2, groundY)
	local cf = CFrame.lookAt(p, Vector3.new(gate.X, p.Y, gate.Z) + (Vector3.new(p.X, gate.Y, p.Z) - gate).Unit * 30)
	local rig = NpcBuilder.npc(`Trainer_{arena.id}`, "Arena Trainer", cf, {
		skin = Color3.fromRGB(200, 170, 140),
		torso = theme.banner:Lerp(Color3.new(0.1, 0.1, 0.1), 0.4),
		legs = Color3.fromRGB(45, 42, 40),
	}, folder, 1.1)
	NpcBuilder.attach(rig, "UpperTorso", { Name = "Harness", Size = Vector3.new(2.1, 0.3, 1.15), Material = Enum.Material.Leather, Color = Color3.fromRGB(60, 40, 30) }, CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(35)))
	NpcBuilder.attach(rig, "LeftUpperArm", { Name = "Pauldron", Size = Vector3.new(1.3, 0.5, 1.3), Material = theme.accentMaterial, Color = theme.accent }, CFrame.new(0, 0.55, 0))
	NpcBuilder.attach(rig, "RightHand", { Name = "TrainingStaff", Size = Vector3.new(0.25, 7, 0.25), Material = Enum.Material.Wood, Color = Color3.fromRGB(110, 80, 50) }, CFrame.new(0, 2, 0))
	NpcBuilder.prompt(rig, "Train", "Arena Trainer", "TrainerPrompt")
	-- Practice yard: straw dummies that take hits any time (equip a weapon and swing).
	for k = 1, 3 do
		local s0 = cf * CFrame.new(-4 - k * 6, 0, -5)
		local spot = CFrame.new(s0.X, ground(s0.X, s0.Z, groundY), s0.Z) * s0.Rotation
		local dummy = NpcBuilder.npc(`TrainingDummy{k}`, "Training Dummy", spot, {
			skin = Color3.fromRGB(205, 175, 110),
			torso = Color3.fromRGB(170, 140, 90),
			legs = Color3.fromRGB(120, 95, 60),
		}, folder)
		local humanoid = dummy:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.MaxHealth = 500
			humanoid.Health = 500
			humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.DisplayWhenDamaged
			humanoid.HealthDisplayDistance = 40
		end
		NpcBuilder.attach(dummy, "UpperTorso", { Name = "Target", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.1, 1.4, 1.4), Material = Enum.Material.Neon, Color = Color3.fromRGB(220, 60, 60) }, CFrame.new(0, 0.2, -0.55) * CFrame.Angles(0, math.rad(90), 0))
		part({ Name = "DummyPost", Size = Vector3.new(0.6, 3, 0.6), CFrame = spot * CFrame.new(0, 1.5, 0.8), Material = Enum.Material.Wood, Color = Color3.fromRGB(100, 72, 46), Parent = folder })
		CollectionService:AddTag(dummy, "TrainingDummy")
	end
	-- A weapon rack beside the Trainer.
	local rack = cf * CFrame.new(5, 0, 0)
	part({ Name = "Rack", Size = Vector3.new(6, 0.5, 1), CFrame = rack * CFrame.new(0, 4, 0), Material = Enum.Material.Wood, Color = Color3.fromRGB(80, 56, 40), Parent = folder })
	for k = -1, 1 do
		part({ Name = "RackBlade", Size = Vector3.new(0.2, 4, 0.5), CFrame = rack * CFrame.new(k * 1.6, 3, -0.2) * CFrame.Angles(0.15, 0, 0), Material = Enum.Material.Metal, Color = Color3.fromRGB(200, 205, 215), Parent = folder })
	end
end

function ArenaBuilder.build(root: Instance, worldOrder: number, groundY: number, surfaceHeight: ((number, number) -> number)?)
	if surfaceHeight then
		heightAt = surfaceHeight
	end
	local theme = THEMES[worldOrder] or THEMES[1]
	local all = Instance.new("Folder")
	all.Name = "DuelArenas"
	all.Parent = root
	for _, arena in ArenaGeometry.Arenas do
		local folder = Instance.new("Folder")
		folder.Name = `Arena_{arena.id}`
		folder:SetAttribute("ArenaId", arena.id)
		folder.Parent = all
		buildShield(folder, arena, theme)
		buildStands(folder, arena, theme, groundY)
		gateArch(folder, arena, theme, -1, groundY)
		gateArch(folder, arena, theme, 1, groundY)
		buildWarZone(folder, arena, theme, worldOrder)
		buildTrainer(folder, arena, theme, groundY)
		championBoard(folder, arena, theme, groundY)
	end
end

return ArenaBuilder
