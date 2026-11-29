--!strict
-- World 1 (Gray Plaza): a harbor island at sea level instead of the old floating sky
-- plaza. Built entirely at server start, so the repo stays the single source of truth.
--
-- Layout (sea level is Y = 0, island ground is Y = GROUND_Y):
--   south  - arrival: spawn on the harbor path, the pier and moored boat beyond it
--   center - stone plaza with the fountain, prestige showcase, and the world portal
--   ring   - 30 market booths in two arcs facing the fountain, so a donor standing
--            anywhere in the plaza can see every booth at once (density sells)
--   north  - grass hill with a summit, a lighthouse on the north-east headland
--   sea    - three obby islets (Turtle Islet, Spire Islet, Sky Rocks to the sea stack)
--   around - 8 landmarks to discover (DiscoveryService) for one-time XP
--
-- Art: props come from ServerStorage.LobbyAssets (meshes modeled in Blender, see
-- art/blender) when present, and fall back to primitive builds otherwise, so the game
-- never breaks on a place without the imported assets.
--
-- World 1 is the Gray class: pleasant, natural, weathered stone and wood. It is
-- deliberately humble next to what Green and above get (no marble, gold or neon
-- architecture), so every promotion still feels like moving up.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local IslandBuilder = {}

local GROUND_Y = 5
local SEA_FLOOR_Y = -30
local STAND_COUNT = 30
local BOOTH_RADIUS = 108
local WorldStyles = require(script.Parent.WorldStyles)
local SkyLadder = require(script.Parent.SkyLadder)
type Style = WorldStyles.Style

-- The world being built. Set at the top of IslandBuilder.build(); every helper below
-- reads its palette/materials from here, so one layout serves all ten worlds.
local S: Style = WorldStyles.get("gray_plaza")
local PLAZA_RADIUS = S.plazaRadius
local worldPrefix = "" -- discovery ids are namespaced per world (World 1 keeps plain ids)

IslandBuilder.GroundY = GROUND_Y
IslandBuilder.StandCount = STAND_COUNT
-- Water catches every fall on the island, so the kill plane is only a safety net for
-- anything that glitches through terrain.
IslandBuilder.KillY = -200

local TAGS = {
	stand = "DonationStand",
	obbyFinish = "ObbyFinish",
	checkpoint = "ObbyCheckpoint",
	teleporterPrompt = "WorldTeleporterPrompt",
	prestige = "PrestigeStand",
	discovery = "Discovery",
}

-- Current world's palette (see WorldStyles); reassigned in build().
local COLORS: { [string]: Color3 } = S.palette

------------------------------------------------------------------------------------
-- Small helpers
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

-- Roblox cylinders run along X; this stands them upright.
local function uprightCylinder(props: { [string]: any }, position: Vector3, height: number, diameter: number): Part
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(height, diameter, diameter)
	props.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	return part(props)
end

local function smoothstep(edge0: number, edge1: number, x: number): number
	local t = math.clamp((x - edge0) / (edge1 - edge0), 0, 1)
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Clones a Blender-made template from ServerStorage.LobbyAssets if one exists.
-- Returns nil when the asset hasn't been imported, so callers fall back to primitives.
local assetFolder: Folder? = nil
local function tryAsset(name: string, pivot: CFrame, parent: Instance, scale: number?): Model?
	if not assetFolder then
		return nil
	end
	local template = assetFolder:FindFirstChild(name)
	if not template or not template:IsA("Model") then
		return nil
	end
	local clone = template:Clone()
	if scale and scale ~= 1 then
		clone:ScaleTo(scale)
	end
	clone:PivotTo(pivot)
	for _, descendant in clone:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			-- Re-skin the shared Blender props in this world's materials (marble, gold,
			-- glass...) by role name, so one mesh set serves every social class.
			local look = S.roleLooks[descendant.Name]
			if look then
				descendant.Material = look.material
				descendant.Color = look.color
				if look.transparency then
					descendant.Transparency = look.transparency
				end
			end
		end
	end
	clone.Parent = parent
	return clone
end

local function addDiscovery(parent: Instance, id: string, displayName: string, position: Vector3, size: Vector3, xp: number)
	local trigger = part({
		Name = `Discovery_{id}`,
		Size = size,
		CFrame = CFrame.new(position),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = parent,
	})
	trigger:SetAttribute("DiscoveryId", worldPrefix .. id)
	trigger:SetAttribute("DisplayName", displayName)
	trigger:SetAttribute("XpReward", xp)
	CollectionService:AddTag(trigger, TAGS.discovery)
end

------------------------------------------------------------------------------------
-- Terrain: one height function describes the whole island; WriteVoxels turns it into
-- smooth terrain with materials chosen by height, slope and path masks.
------------------------------------------------------------------------------------

type Feature = { x: number, z: number, radius: number, height: number, kind: string }

local FEATURES: { Feature } = {
	-- North-west grass hill with the summit landmark.
	{ x = -170, z = -150, radius = 95, height = 40, kind = "dome" },
	-- North-east headland the lighthouse stands on.
	{ x = 168, z = -172, radius = 64, height = 22, kind = "mesa" },
	-- Obby islets.
	{ x = 392, z = 30, radius = 46, height = 1.5, kind = "islet" }, -- Turtle Islet (east)
	{ x = -402, z = 70, radius = 48, height = 1.5, kind = "islet" }, -- Spire Islet (west)
	{ x = -290, z = -400, radius = 20, height = 30, kind = "stack" }, -- sea stack under the Wind Run crown
}

-- Duel Arena centres (x, z): the open grass ring between the booths and the beach.
local ARENAS: { Vector2 } = {}
for _, degrees in { 40, 135, 190, 320 } do
	local a = math.rad(degrees)
	table.insert(ARENAS, Vector2.new(math.cos(a) * 172, math.sin(a) * 172))
end

local function arenaDistance(x: number, z: number): number
	local best = math.huge
	for _, c in ARENAS do
		best = math.min(best, math.sqrt((x - c.X) ^ 2 + (z - c.Y) ^ 2))
	end
	return best
end

local function coastRadius(x: number, z: number): number
	local theta = math.atan2(z, x)
	return 236 + math.noise(math.cos(theta) * 2.2, math.sin(theta) * 2.2, 3.1) * 30
end

local function baseHeight(x: number, z: number): number
	local r = math.sqrt(x * x + z * z)
	local coast = coastRadius(x, z)
	local h: number
	if r < coast - 46 then
		h = GROUND_Y + math.noise(x / 70, z / 70, 0.4) * 2 * smoothstep(150, 190, r)
	elseif r < coast + 8 then
		-- The beach: a long gentle slope from grass down into the shallows.
		h = lerp(GROUND_Y, -1.5, smoothstep(coast - 46, coast + 8, r))
	else
		h = lerp(-1.5, SEA_FLOOR_Y, smoothstep(coast + 8, coast + 110, r))
	end
	return h
end

local function featureHeight(f: Feature, x: number, z: number): number
	local d = math.sqrt((x - f.x) ^ 2 + (z - f.z) ^ 2)
	if d >= f.radius then
		return -math.huge
	end
	local t = d / f.radius
	if f.kind == "dome" then
		local bump = (1 - t * t) ^ 2
		return GROUND_Y + f.height * bump + math.noise(x / 26, z / 26, 7.7) * 3 * bump
	elseif f.kind == "mesa" then
		-- Flat top for the lighthouse, steep but climbable sides.
		return GROUND_Y + f.height * smoothstep(1, 0.62, t) + math.noise(x / 14, z / 14, 2.2) * 1.5 * (1 - t)
	elseif f.kind == "islet" then
		return lerp(SEA_FLOOR_Y, GROUND_Y + f.height, smoothstep(1, 0.55, t))
			+ math.noise(x / 18, z / 18, 5.5) * 1.5 * (1 - t)
	elseif f.kind == "stack" then
		return lerp(SEA_FLOOR_Y, f.height, smoothstep(1, 0.7, t)) + math.noise(x / 6, z / 6, 9.1) * 2
	end
	return -math.huge
end

local function surfaceHeight(x: number, z: number): number
	local h = baseHeight(x, z)
	for _, f in FEATURES do
		h = math.max(h, featureHeight(f, x, z))
	end
	-- The plaza and booth ring are dead flat so stalls sit cleanly on the ground.
	local r = math.sqrt(x * x + z * z)
	local flatten = math.max(1 - smoothstep(138, 160, r), smoothstep(26, 19, arenaDistance(x, z)))
	return lerp(h, GROUND_Y, flatten)
end

local function distanceToSegment(px: number, pz: number, ax: number, az: number, bx: number, bz: number): number
	local abx, abz = bx - ax, bz - az
	local t = math.clamp(((px - ax) * abx + (pz - az) * abz) / (abx * abx + abz * abz), 0, 1)
	local cx, cz = ax + abx * t, az + abz * t
	return math.sqrt((px - cx) ^ 2 + (pz - cz) ^ 2)
end

-- Footpaths are what make the island read as a place people walk around in rather
-- than a heightmap: the booth promenade, the harbor road, and trails to each landmark.
local PATHS = {
	{ 0, 124, 0, 236, 9 }, -- harbor road south to the pier
	{ 0, -124, 120, -150, 6 }, -- to the lighthouse headland
	{ -60, -110, -150, -130, 5 }, -- to the hill
	{ 110, 40, 222, 30, 5 }, -- east to the Turtle Islet stepping stones
	{ -110, 50, -226, 64, 5 }, -- west to the Spire Islet
}

local function pathMask(x: number, z: number): boolean
	local r = math.sqrt(x * x + z * z)
	if r > BOOTH_RADIUS - 18 and r < BOOTH_RADIUS + 16 then
		return true
	end
	for _, seg in PATHS do
		if distanceToSegment(x, z, seg[1], seg[2], seg[3], seg[4]) < seg[5] then
			return true
		end
	end
	return false
end

local function materialFor(x: number, z: number, h: number): Enum.Material
	local slope = math.max(
		math.abs(surfaceHeight(x + 4, z) - h),
		math.abs(surfaceHeight(x, z + 4) - h)
	) / 4
	if h < -0.5 then
		return if math.noise(x / 40, z / 40, 1.1) > 0.25 then Enum.Material.Ground else Enum.Material.Sand
	end
	if slope > 0.85 then
		return Enum.Material.Rock
	end
	if h < 3.2 then
		return Enum.Material.Sand
	end
	-- Under the paved plaza: no grass, or its blades poke up through the paving parts.
	if x * x + z * z < (PLAZA_RADIUS + 3) ^ 2 then
		return Enum.Material.Pavement
	end
	if arenaDistance(x, z) < 19 then
		return S.pathMaterial
	end
	if pathMask(x, z) and h < GROUND_Y + 1.5 then
		return S.pathMaterial
	end
	if slope > 0.5 or h > GROUND_Y + 30 then
		return if math.noise(x / 12, z / 12, 4.4) > 0 then Enum.Material.Rock else Enum.Material.Grass
	end
	local patch = math.noise(x / 34, z / 34, 8.8)
	if patch > 0.3 then
		return Enum.Material.LeafyGrass
	end
	return Enum.Material.Grass
end

local VOXEL = 4
local TERRAIN_HALF = 512 -- island region spans -512..512 on X and Z
local TERRAIN_MIN_Y = -48
local TERRAIN_MAX_Y = 80
local CHUNK = 64 -- voxels per chunk side

-- Floating worlds: land only, with a rocky underside that tapers to a point toward
-- the coast, so the island hangs in the sky instead of sitting in the sea.
local function undersideY(x: number, z: number, h: number): number
	-- At least 12 studs thick everywhere: thinner rims voxelize into see-through holes.
	local depth = 12 + 76 * smoothstep(0, 6, h) * (0.65 + 0.35 * math.noise(x / 60, z / 60, 3.3))
	return h - depth
end

local function writeChunk(terrain: Terrain, cx0: number, cz0: number)
	local minY = if S.floating then TERRAIN_MIN_Y - 48 else TERRAIN_MIN_Y
	local ny = (TERRAIN_MAX_Y - minY) // VOXEL
	local materials = table.create(CHUNK)
	local occupancies = table.create(CHUNK)
	for ix = 1, CHUNK do
		local matX = table.create(ny)
		local occX = table.create(ny)
		for iy = 1, ny do
			matX[iy] = table.create(CHUNK)
			occX[iy] = table.create(CHUNK)
		end
		local x = cx0 + (ix - 0.5) * VOXEL
		for iz = 1, CHUNK do
			local z = cz0 + (iz - 0.5) * VOXEL
			local h = surfaceHeight(x, z)
			local surfaceMat = materialFor(x, z, h)
			local bottom = if S.floating and h > 0.5 then undersideY(x, z, h) else -math.huge
			for iy = 1, ny do
				local y0 = minY + (iy - 1) * VOXEL
				local occupancy = math.clamp((h - y0) / VOXEL, 0, 1)
				if S.floating then
					occupancy = if h > 0.5 then occupancy * math.clamp((y0 + VOXEL - bottom) / VOXEL, 0, 1) else 0
				end
				if occupancy > 0 then
					matX[iy][iz] = if h - y0 > 10 then Enum.Material.Rock else surfaceMat
					occX[iy][iz] = occupancy
				elseif y0 < 0 and not S.floating then
					matX[iy][iz] = Enum.Material.Water
					occX[iy][iz] = 1
				else
					matX[iy][iz] = Enum.Material.Air
					occX[iy][iz] = 0
				end
			end
		end
		materials[ix] = matX
		occupancies[ix] = occX
	end
	local region = Region3.new(
		Vector3.new(cx0, minY, cz0),
		Vector3.new(cx0 + CHUNK * VOXEL, TERRAIN_MAX_Y, cz0 + CHUNK * VOXEL)
	)
	terrain:WriteVoxels(region, VOXEL, materials, occupancies)
end

local function buildTerrain()
	local terrain = Workspace.Terrain
	terrain:Clear()

	-- Open ocean well past the island region, so the horizon is water in every
	-- direction (atmosphere haze hides the far edge).
	if not S.floating then
		terrain:FillBlock(CFrame.new(0, -40, 0), Vector3.new(4096, 16, 4096), Enum.Material.Sand)
		terrain:FillBlock(CFrame.new(0, -16, 0), Vector3.new(4096, 32, 4096), Enum.Material.Water)
	end

	local chunkStuds = CHUNK * VOXEL
	for cx = -TERRAIN_HALF, TERRAIN_HALF - chunkStuds, chunkStuds do
		for cz = -TERRAIN_HALF, TERRAIN_HALF - chunkStuds, chunkStuds do
			writeChunk(terrain, cx, cz)
		end
	end

	terrain.WaterColor = S.water.color
	terrain.WaterTransparency = S.water.transparency
	terrain.WaterReflectance = S.water.reflectance
	terrain.WaterWaveSize = 0.18
	terrain.WaterWaveSpeed = 8
	pcall(function()
		for material, color in S.terrainColors do
			terrain:SetMaterialColor(material, color)
		end
	end)

	local clouds = terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
	clouds.Cover = S.cloudCover
	clouds.Density = 0.55
	clouds.Color = S.cloudColor
	clouds.Parent = terrain
end

------------------------------------------------------------------------------------
-- Lighting: soft afternoon. Pleasant and clean - the dramatic skies are saved for
-- higher worlds.
------------------------------------------------------------------------------------

local function setupLighting()
	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") or child:IsA("PostEffect") or child:IsA("Sky") then
			child:Destroy()
		end
	end

	Lighting.ClockTime = S.clockTime
	Lighting.GeographicLatitude = 35
	Lighting.Brightness = S.brightness
	Lighting.Ambient = S.ambient
	Lighting.OutdoorAmbient = S.outdoorAmbient
	Lighting.EnvironmentDiffuseScale = 0.8
	Lighting.EnvironmentSpecularScale = 0.8
	Lighting.ShadowSoftness = 0.25
	Lighting.FogEnd = 100000

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = S.atmosphere.density
	atmosphere.Offset = S.atmosphere.offset
	atmosphere.Color = S.atmosphere.color
	atmosphere.Decay = S.atmosphere.decay
	atmosphere.Glare = S.atmosphere.glare
	atmosphere.Haze = S.atmosphere.haze
	atmosphere.Parent = Lighting

	-- Night worlds (Diamond, Celestial) lean on a dense starfield instead of the sun.
	local sky = Instance.new("Sky")
	sky.StarCount = S.starCount
	sky.CelestialBodiesShown = true
	sky.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = S.bloom.intensity
	bloom.Size = S.bloom.size
	bloom.Threshold = S.bloom.threshold
	bloom.Parent = Lighting

	local sunRays = Instance.new("SunRaysEffect")
	sunRays.Intensity = S.sunRays
	sunRays.Spread = 0.6
	sunRays.Parent = Lighting

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = S.grade.saturation
	grade.Contrast = S.grade.contrast
	grade.TintColor = S.grade.tint
	grade.Parent = Lighting
end

------------------------------------------------------------------------------------
-- Props (Blender asset first, primitive fallback)
------------------------------------------------------------------------------------

local function buildLamp(parent: Instance, position: Vector3)
	local pivot = CFrame.new(position)
	local asset = tryAsset("LampPost", pivot, parent)
	if asset then
		local glass = asset:FindFirstChild("Glass")
		if glass then
			local light = Instance.new("PointLight")
			light.Color = COLORS.lampGlow
			light.Range = 18
			light.Brightness = 1.2
			light.Shadows = false
			light.Parent = glass
		end
		return
	end
	local lamp = Instance.new("Model")
	lamp.Name = "LampPost"
	uprightCylinder({ Name = "Pole", Material = Enum.Material.Metal, Color = COLORS.iron, Parent = lamp },
		position + Vector3.new(0, 6, 0), 12, 0.5)
	uprightCylinder({ Name = "Base", Material = Enum.Material.Slate, Color = COLORS.stoneDark, Parent = lamp },
		position + Vector3.new(0, 0.5, 0), 1, 1.6)
	local lantern = part({
		Name = "Lantern",
		Size = Vector3.new(1.3, 1.6, 1.3),
		CFrame = CFrame.new(position + Vector3.new(0, 12.6, 0)),
		Material = Enum.Material.Glass,
		Transparency = 0.2,
		Color = COLORS.lampGlow,
		CanCollide = false,
		Parent = lamp,
	})
	part({
		Name = "Cap",
		Size = Vector3.new(1.8, 0.35, 1.8),
		CFrame = CFrame.new(position + Vector3.new(0, 13.5, 0)),
		Material = Enum.Material.Metal,
		Color = COLORS.iron,
		CanCollide = false,
		Parent = lamp,
	})
	local light = Instance.new("PointLight")
	light.Color = COLORS.lampGlow
	light.Range = 18
	light.Brightness = 1.2
	light.Shadows = false
	light.Parent = lantern
	lamp.Parent = parent
end

local function buildPalm(parent: Instance, position: Vector3, seed: number)
	local yaw = CFrame.Angles(0, seed * 2.39, 0)
	local scale = 0.85 + (seed % 5) * 0.08
	if tryAsset(seed % 2 == 0 and "PalmA" or "PalmB", CFrame.new(position) * yaw, parent, scale) then
		return
	end
	local palm = Instance.new("Model")
	palm.Name = "Palm"
	-- A gently curving trunk from short tapered segments, leaning away from the center.
	local lean = yaw * CFrame.Angles(math.rad(6), 0, 0)
	local cf = CFrame.new(position) * lean
	local segments = 7
	for i = 1, segments do
		local diameter = 2.2 - i * 0.15
		local seg = part({
			Name = "Trunk",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(3.4 * scale, diameter, diameter),
			CFrame = cf * CFrame.new(0, 1.7 * scale, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Material = Enum.Material.Wood,
			Color = COLORS.trunk,
			Parent = palm,
		})
		seg.CanCollide = i <= 2
		cf = cf * CFrame.new(0, 3.2 * scale, 0) * CFrame.Angles(math.rad(3), 0, 0)
	end
	for i = 1, 7 do
		local angle = i / 7 * math.pi * 2
		local frond = part({
			Name = "Frond",
			Size = Vector3.new(1.6, 0.25, 9 * scale),
			CFrame = cf * CFrame.Angles(0, angle, 0) * CFrame.new(0, 0, -4 * scale) * CFrame.Angles(math.rad(-22), 0, 0),
			Material = Enum.Material.Grass,
			Color = COLORS.leaf,
			CanCollide = false,
			Parent = palm,
		})
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = frond
	end
	palm.Parent = parent
end

local function buildRock(parent: Instance, position: Vector3, size: number, seed: number)
	local cf = CFrame.new(position) * CFrame.Angles(seed * 0.7, seed * 1.9, seed * 0.3)
	local names = { "RockA", "RockB", "RockC" }
	if tryAsset(names[(seed % 3) + 1], cf, parent, size / 8) then
		return
	end
	part({
		Name = "Rock",
		Size = Vector3.new(size, size * 0.7, size * 0.9),
		CFrame = cf,
		Material = Enum.Material.Slate,
		Color = COLORS.rock,
		Parent = parent,
	})
end

local function buildBench(parent: Instance, cf: CFrame)
	if tryAsset("Bench", cf, parent) then
		return
	end
	part({ Name = "Seat", Size = Vector3.new(7, 0.5, 2), CFrame = cf * CFrame.new(0, 1.6, 0), Material = Enum.Material.WoodPlanks, Color = COLORS.wood, Parent = parent })
	part({ Name = "Back", Size = Vector3.new(7, 1.6, 0.4), CFrame = cf * CFrame.new(0, 2.6, 0.9) * CFrame.Angles(math.rad(-10), 0, 0), Material = Enum.Material.WoodPlanks, Color = COLORS.wood, Parent = parent })
	for _, side in { -1, 1 } do
		part({ Name = "Leg", Size = Vector3.new(0.5, 1.4, 2), CFrame = cf * CFrame.new(side * 3, 0.7, 0), Material = Enum.Material.Metal, Color = COLORS.iron, Parent = parent })
	end
end


-- Backdrop dressing behind the booth ring, chosen by the world's class.
local function buildColumn(parent: Instance, position: Vector3, height: number)
	uprightCylinder({ Name = "ColumnBase", Material = Enum.Material.Marble, Color = COLORS.stoneLight, Parent = parent },
		position + Vector3.new(0, 0.6, 0), 1.2, 4.2)
	uprightCylinder({ Name = "Column", Material = Enum.Material.Marble, Color = COLORS.stoneLight, Parent = parent },
		position + Vector3.new(0, 1.2 + height / 2, 0), height, 2.8)
	uprightCylinder({ Name = "Capital", Material = S.trimMaterial, Color = COLORS.stoneDark, Parent = parent },
		position + Vector3.new(0, 1.2 + height + 0.5, 0), 1, 4)
end

local function buildCrystal(parent: Instance, position: Vector3, height: number, seed: number)
	for k = 1, 3 do
		local h = height * (1 - (k - 1) * 0.28)
		local tilt = CFrame.Angles(math.rad(8 * k * (seed % 2 == 0 and 1 or -1)), seed * 1.3 + k * 2.1, math.rad(6 * k))
		local crystal = part({
			Name = "Crystal",
			Size = Vector3.new(h * 0.22, h, h * 0.22),
			CFrame = CFrame.new(position) * tilt * CFrame.new(0, h / 2 - 0.5, 0) * CFrame.Angles(0, math.rad(45), 0),
			Material = Enum.Material.Glass,
			Color = COLORS.accent,
			Transparency = 0.25,
			Reflectance = 0.3,
			Parent = parent,
		})
		crystal.CastShadow = false
		if k == 1 then
			local light = Instance.new("PointLight")
			light.Color = COLORS.accent
			light.Range = 16
			light.Brightness = 1.5
			light.Parent = crystal
		end
	end
end

local function buildOrb(parent: Instance, position: Vector3, seed: number)
	uprightCylinder({ Name = "OrbPedestal", Material = Enum.Material.Marble, Color = COLORS.stoneLight, Parent = parent },
		position + Vector3.new(0, 3, 0), 6, 1.2)
	local orb = part({
		Name = "Orb",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(3, 3, 3),
		CFrame = CFrame.new(position + Vector3.new(0, 8.5, 0)),
		Material = Enum.Material.Neon,
		Color = COLORS.accent,
		CanCollide = false,
		Parent = parent,
	})
	orb.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = COLORS.accent
	light.Range = 18
	light.Brightness = 2
	light.Parent = orb
	TweenService:Create(orb, TweenInfo.new(2.4 + (seed % 5) * 0.3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		CFrame = orb.CFrame + Vector3.new(0, 1.6, 0),
	}):Play()
end

local function buildDecor(parent: Instance, position: Vector3, seed: number)
	if S.decor == "columns" then
		buildColumn(parent, position, 14)
	elseif S.decor == "crystals" then
		buildCrystal(parent, position, 12 + (seed % 4) * 3, seed)
	elseif S.decor == "orbs" then
		buildOrb(parent, position, seed)
	else
		buildPalm(parent, position, seed)
	end
end

------------------------------------------------------------------------------------
-- World set pieces: what each class adds on top of the shared layout.
------------------------------------------------------------------------------------

local function ringSegments(radius: number, count: number, gapAngles: { number }, gapWidth: number, fn: (angle: number) -> ())
	for i = 0, count - 1 do
		local angle = (i + 0.5) / count * math.pi * 2
		local skip = false
		for _, gap in gapAngles do
			local diff = math.abs(math.atan2(math.sin(angle - gap), math.cos(angle - gap)))
			if diff < gapWidth then
				skip = true
			end
		end
		if not skip then
			fn(angle)
		end
	end
end

-- The plaza's four walkways (south arrival, north portal, east/west paths).
local ENTRANCES = { math.rad(90), math.rad(270), 0, math.pi }

local function buildFeatures(root: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "WorldFeatures"
	folder.Parent = root
	local f = S.features
	local edge = PLAZA_RADIUS + 5

	if f.hedges then
		-- Low clipped hedges framing the plaza, broken at each walkway.
		ringSegments(edge, 40, ENTRANCES, math.rad(9), function(angle)
			local pos = Vector3.new(math.cos(angle) * edge, GROUND_Y + 1.4, math.sin(angle) * edge)
			part({
				Name = "Hedge",
				Size = Vector3.new(2.4, 2.8, edge * 2 * math.pi / 40 + 0.4),
				CFrame = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 0)) * CFrame.Angles(0, math.rad(90), 0),
				Material = Enum.Material.LeafyGrass,
				Color = COLORS.leaf,
				Parent = folder,
			})
		end)
	end

	if f.flowers then
		local blooms = { COLORS.accent, Color3.fromRGB(255, 240, 200), Color3.fromRGB(255, 170, 190), COLORS.canvasStripe }
		ringSegments(edge + 2.4, 70, ENTRANCES, math.rad(9), function(angle)
			for k = 0, 1 do
				local r = edge + 2.2 + k * 0.9
				local flower = part({
					Name = "Flower",
					Shape = Enum.PartType.Ball,
					Size = Vector3.new(1.1, 1.1, 1.1),
					CFrame = CFrame.new(math.cos(angle + k * 0.03) * r, GROUND_Y + 2.9, math.sin(angle + k * 0.03) * r),
					Material = Enum.Material.SmoothPlastic,
					Color = blooms[(math.floor(angle * 10) + k) % #blooms + 1],
					CanCollide = false,
					Parent = folder,
				})
				flower.CastShadow = false
			end
		end)
	end

	if f.colonnade then
		-- Marble columns around the plaza rim carrying a trimmed ring: the "luxury
		-- architecture" signal that Gold and above get and nothing below does.
		local count = 16
		ringSegments(edge + 3, count, ENTRANCES, math.rad(6), function(angle)
			buildColumn(folder, Vector3.new(math.cos(angle) * (edge + 3), GROUND_Y, math.sin(angle) * (edge + 3)), 16)
		end)
		ringSegments(edge + 3, 64, ENTRANCES, math.rad(6), function(angle)
			local pos = Vector3.new(math.cos(angle) * (edge + 3), GROUND_Y + 19.2, math.sin(angle) * (edge + 3))
			part({
				Name = "Entablature",
				Size = Vector3.new(4.4, 1.6, (edge + 3) * 2 * math.pi / 64 + 0.3),
				CFrame = CFrame.lookAt(pos, Vector3.new(0, pos.Y, 0)) * CFrame.Angles(0, math.rad(90), 0),
				Material = S.trimMaterial,
				Color = COLORS.stoneDark,
				Parent = folder,
			})
		end)
	end

	if f.accentStrips then
		uprightCylinder({ Name = "AccentRing", Material = Enum.Material.Neon, Color = COLORS.accent, CanCollide = false, Parent = folder },
			Vector3.new(0, GROUND_Y + 0.62, 0), 0.06, PLAZA_RADIUS * 2 + 1)
		uprightCylinder({ Name = "AccentRingInner", Material = Enum.Material.Neon, Color = COLORS.accent, CanCollide = false, Parent = folder },
			Vector3.new(0, GROUND_Y + 0.66, 0), 0.06, 45)
	end

	if f.crystals then
		for i = 0, 5 do
			local angle = (i + 0.5) / 6 * math.pi * 2
			local x, z = math.cos(angle) * 168, math.sin(angle) * 168
			buildCrystal(folder, Vector3.new(x, surfaceHeight(x, z) - 1, z), 34, i + 2)
		end
	end

	if f.monument then
		-- A halo of light hanging above the fountain, slowly turning: visible from the
		-- whole island and unlike anything in the worlds below.
		local halo = Instance.new("Model")
		halo.Name = "Halo"
		local segments = 36
		for i = 0, segments - 1 do
			local angle = i / segments * math.pi * 2
			local seg = part({
				Name = "HaloSegment",
				Size = Vector3.new(1.2, 1.2, 2 * math.pi * 26 / segments + 0.4),
				CFrame = CFrame.new(math.cos(angle) * 26, GROUND_Y + 46, math.sin(angle) * 26) * CFrame.Angles(0, -angle, 0),
				Material = Enum.Material.Neon,
				Color = COLORS.accent,
				CanCollide = false,
				Parent = halo,
			})
			seg.CastShadow = false
		end
		halo.Parent = folder
		local pivot = halo:GetPivot()
		task.spawn(function()
			local t0 = os.clock()
			while halo.Parent do
				local t = os.clock() - t0
				halo:PivotTo(pivot * CFrame.Angles(math.rad(8) * math.sin(t * 0.3), t * 0.15, 0))
				task.wait(0.05)
			end
		end)
		-- Obelisks on the four diagonals.
		for i = 0, 3 do
			local angle = math.rad(45 + 90 * i)
			local x, z = math.cos(angle) * 150, math.sin(angle) * 150
			local base = surfaceHeight(x, z)
			part({ Name = "ObeliskBase", Size = Vector3.new(9, 3, 9), CFrame = CFrame.new(x, base + 1.5, z), Material = Enum.Material.Marble, Color = COLORS.stoneLight, Parent = folder })
			part({ Name = "Obelisk", Size = Vector3.new(5, 40, 5), CFrame = CFrame.new(x, base + 23, z), Material = Enum.Material.Marble, Color = COLORS.stoneLight, Parent = folder })
			local tip = part({ Name = "ObeliskTip", Shape = Enum.PartType.Ball, Size = Vector3.new(4, 4, 4), CFrame = CFrame.new(x, base + 45, z), Material = Enum.Material.Neon, Color = COLORS.accent, Parent = folder })
			local light = Instance.new("PointLight")
			light.Color = COLORS.accent
			light.Range = 30
			light.Brightness = 2
			light.Parent = tip
		end
	end

	if f.floatingRocks then
		for i = 1, 12 do
			local angle = i / 12 * math.pi * 2 + 0.2
			local r = 320 + (i % 3) * 60
			local pos = Vector3.new(math.cos(angle) * r, 10 + (i % 4) * 18, math.sin(angle) * r)
			local rock = part({
				Name = "SkyRock",
				Size = Vector3.new(14 + i % 5 * 4, 8 + i % 3 * 3, 12 + i % 4 * 4),
				CFrame = CFrame.new(pos) * CFrame.Angles(i * 0.4, i * 1.1, i * 0.2),
				Material = Enum.Material.Slate,
				Color = COLORS.rock,
				Parent = folder,
			})
			TweenService:Create(rock, TweenInfo.new(5 + i % 4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				CFrame = rock.CFrame + Vector3.new(0, 4, 0),
			}):Play()
		end
	end

	if f.extraRocks then
		for i = 1, 18 do
			local a = i / 18 * math.pi * 2 + 0.31
			local r = coastRadius(math.cos(a), math.sin(a)) - 20 - (i % 3) * 8
			local x, z = math.cos(a) * r, math.sin(a) * r
			buildRock(folder, Vector3.new(x, surfaceHeight(x, z), z), 5 + (i % 4) * 2, i + 40)
		end
	end

	if f.extraBoats then
		for i = 1, 3 do
			local cf = CFrame.new(-14 - i * 2, 0.6, 250 + i * 18) * CFrame.Angles(0, math.rad(-8 + i * 7), 0)
			if not tryAsset("Rowboat", cf, folder) then
				part({ Name = "Hull", Size = Vector3.new(5, 2, 14), CFrame = cf, Material = Enum.Material.WoodPlanks, Color = COLORS.wood, Parent = folder })
			end
		end
	end
end

------------------------------------------------------------------------------------
-- Plaza and fountain
------------------------------------------------------------------------------------

local function buildFountain(parent: Instance)
	local base = Vector3.new(0, GROUND_Y + 0.6, 0)
	local fountain: Model = tryAsset("Fountain", CFrame.new(base), parent) or Instance.new("Model")
	if not fountain.Parent then
		local f = fountain
		f.Name = "Fountain"
		uprightCylinder({ Name = "Basin", Material = Enum.Material.Slate, Color = COLORS.stoneLight, Parent = f }, base + Vector3.new(0, 1.2, 0), 2.4, 30)
		uprightCylinder({ Name = "BasinWater", Material = Enum.Material.Glass, Transparency = 0.35, Color = COLORS.water, CanCollide = false, Parent = f }, base + Vector3.new(0, 2.1, 0), 0.6, 27)
		uprightCylinder({ Name = "Column", Material = Enum.Material.Slate, Color = COLORS.stone, Parent = f }, base + Vector3.new(0, 5, 0), 7, 3.2)
		uprightCylinder({ Name = "UpperBowl", Material = Enum.Material.Slate, Color = COLORS.stoneLight, Parent = f }, base + Vector3.new(0, 8.6, 0), 1.2, 11)
		uprightCylinder({ Name = "UpperWater", Material = Enum.Material.Glass, Transparency = 0.35, Color = COLORS.water, CanCollide = false, Parent = f }, base + Vector3.new(0, 9.1, 0), 0.4, 9.6)
		uprightCylinder({ Name = "Spire", Material = Enum.Material.Slate, Color = COLORS.stone, Parent = f }, base + Vector3.new(0, 11.2, 0), 4, 1.4)
		part({ Name = "Finial", Shape = Enum.PartType.Ball, Size = Vector3.new(2.2, 2.2, 2.2), CFrame = CFrame.new(base + Vector3.new(0, 13.6, 0)), Material = Enum.Material.Slate, Color = COLORS.stoneLight, Parent = f })
		f.Parent = parent
	end

	-- Water spray: particles read as moving water far better than any static mesh.
	local emitterPart = part({
		Name = "SprayEmitter",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(base + Vector3.new(0, 14, 0)),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = fountain,
	})
	local spray = Instance.new("ParticleEmitter")
	spray.Texture = "rbxasset://textures/particles/smoke_main.dds"
	spray.Color = ColorSequence.new(Color3.fromRGB(220, 240, 255))
	spray.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
	spray.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1.8) })
	spray.Lifetime = NumberRange.new(1.1, 1.5)
	spray.Speed = NumberRange.new(9, 12)
	spray.SpreadAngle = Vector2.new(18, 18)
	spray.Acceleration = Vector3.new(0, -26, 0)
	spray.Rate = 60
	spray.Parent = emitterPart
end

local function buildPlaza(parent: Instance)
	local plaza = Instance.new("Folder")
	plaza.Name = "Plaza"
	plaza.Parent = parent

	-- Paved disc with a darker inlaid ring; slightly raised so it reads as built ground.
	uprightCylinder({ Name = "Paving", Material = S.paving, Color = S.pavingColor, Parent = plaza },
		Vector3.new(0, GROUND_Y + 0.3, 0), 0.6, PLAZA_RADIUS * 2)
	uprightCylinder({ Name = "Inlay", Material = S.inlay, Color = S.inlayColor, Parent = plaza },
		Vector3.new(0, GROUND_Y + 0.35, 0), 0.6, 44)
	uprightCylinder({ Name = "InlayInner", Material = S.paving, Color = S.pavingColor, Parent = plaza },
		Vector3.new(0, GROUND_Y + 0.4, 0), 0.6, 40)
	uprightCylinder({ Name = "Curb", Material = S.trimMaterial, Color = COLORS.stoneDark, Parent = plaza },
		Vector3.new(0, GROUND_Y + 0.15, 0), 0.6, PLAZA_RADIUS * 2 + 3)

	buildFountain(plaza)

	-- Benches facing the fountain, between the plaza's four entrances.
	for i = 0, 7 do
		local angle = (i + 0.5) / 8 * math.pi * 2
		local pos = Vector3.new(math.cos(angle) * 34, GROUND_Y + 0.6, math.sin(angle) * 34)
		buildBench(plaza, CFrame.lookAt(pos, Vector3.new(0, pos.Y, 0)) * CFrame.Angles(0, math.pi, 0))
	end
	-- Lamps around the plaza rim.
	for i = 0, 11 do
		local angle = i / 12 * math.pi * 2 + math.pi / 12
		buildLamp(plaza, Vector3.new(math.cos(angle) * (PLAZA_RADIUS - 3), GROUND_Y + 0.6, math.sin(angle) * (PLAZA_RADIUS - 3)))
	end

	-- Tall pennant poles around the plaza in the world's colours: height and colour
	-- from across the island, so the plaza reads as the place to be.
	local flagColors = { COLORS.canvasStripe, COLORS.accent, COLORS.canvas }
	for i = 0, 7 do
		local angle = (i + 0.5) / 8 * math.pi * 2 + math.pi / 8
		local base = Vector3.new(math.cos(angle) * (PLAZA_RADIUS + 9), GROUND_Y, math.sin(angle) * (PLAZA_RADIUS + 9))
		uprightCylinder({ Name = "FlagPole", Material = Enum.Material.Metal, Color = COLORS.iron, Parent = plaza }, base + Vector3.new(0, 11, 0), 22, 0.6)
		part({
			Name = "Flag",
			Size = Vector3.new(0.15, 4, 7),
			CFrame = CFrame.lookAt(base + Vector3.new(0, 19.5, 0), Vector3.new(0, GROUND_Y + 19.5, 0)) * CFrame.Angles(0, math.rad(90), 0) * CFrame.new(0, 0, 3.6),
			Material = Enum.Material.Fabric,
			Color = flagColors[i % #flagColors + 1],
			CanCollide = false,
			Parent = plaza,
		})
		part({
			Name = "FlagTop",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(1, 1, 1),
			CFrame = CFrame.new(base + Vector3.new(0, 22.3, 0)),
			Material = S.trimMaterial,
			Color = COLORS.stoneDark,
			Parent = plaza,
		})
	end
end

------------------------------------------------------------------------------------
-- Booths (DonationStand contract: Podium + DonatePrompt, SignPost > Sign > OwnerLabel
-- / TitleLabel / RaisedLabel, optional TierRing and Canopy). See StandService.
------------------------------------------------------------------------------------

-- y/height are fractions of the sign. Signs are sized in studs (UDim2 scale on a
-- BillboardGui), so they shrink with distance like real signage; pixel-sized signs
-- stay huge from across the plaza and 30 of them bury the view.
local function signLabel(name: string, y: number, height: number, font: Enum.Font, color: Color3, parent: Instance): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = UDim2.fromScale(1, height)
	label.Position = UDim2.fromScale(0, y)
	label.BackgroundTransparency = 1
	label.Font = font
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.5
	label.Text = ""
	label.Parent = parent
	return label
end

local function buildBooth(parent: Instance, index: number, standCf: CFrame)
	-- standCf: origin on the ground at the booth center, -Z (LookVector) facing the plaza.
	local stand = Instance.new("Model")
	stand.Name = `Stand_{index}`

	local deck = part({
		Name = "Deck",
		Size = Vector3.new(11, 0.6, 9),
		CFrame = standCf * CFrame.new(0, 0.3, 0.5),
		Material = Enum.Material.WoodPlanks,
		Color = COLORS.woodDark,
		Parent = stand,
	})
	deck:SetAttribute("BoothIndex", index)

	-- The shell (awning, posts, back wall) is the Blender booth when available.
	local shell = tryAsset("BoothShell", standCf, stand)
	if not shell then
		for _, side in { -1, 1 } do
			for _, depth in { -3, 4 } do
				part({
					Name = "Wood",
					Size = Vector3.new(0.6, 9, 0.6),
					CFrame = standCf * CFrame.new(side * 5, 4.8, depth),
					Material = Enum.Material.Wood,
					Color = COLORS.wood,
					Parent = stand,
				})
			end
		end
		part({
			Name = "WoodDark",
			Size = Vector3.new(10, 5, 0.4),
			CFrame = standCf * CFrame.new(0, 3.1, 4.2),
			Material = Enum.Material.WoodPlanks,
			Color = COLORS.wood,
			Parent = stand,
		})
		-- Striped canvas awning, tilted down toward the front.
		for stripe = 0, 5 do
			-- Named by role so booth themes (BoothConfig) can re-skin them.
			part({
				Name = stripe % 2 == 0 and "Canvas" or "Stripe",
				Size = Vector3.new(11.6 / 6, 0.2, 9.6),
				CFrame = standCf * CFrame.new(-5.8 + (stripe + 0.5) * 11.6 / 6, 9.6, 0.4) * CFrame.Angles(math.rad(-12), 0, 0),
				Material = Enum.Material.Fabric,
				Color = stripe % 2 == 0 and COLORS.canvas or COLORS.canvasStripe,
				CanCollide = false,
				Parent = stand,
			})
		end
	end

	local tierRing = part({
		Name = "TierRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, 15, 15),
		CFrame = standCf * CFrame.new(0, 0.62, 0.5) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(150, 150, 150),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = stand,
	})
	tierRing.CastShadow = false

	-- The counter is the Podium: StandService recolors and re-materials it by rank, so
	-- the most visible surface of the booth is the one that shows the owner's class.
	local podium = part({
		Name = "Podium",
		Size = Vector3.new(7, 3, 2.4),
		CFrame = standCf * CFrame.new(0, 2.1, -2.2),
		Material = Enum.Material.SmoothPlastic,
		Color = Color3.fromRGB(150, 150, 150),
		Parent = stand,
	})
	part({
		Name = "CounterTop",
		Size = Vector3.new(7.6, 0.3, 2.9),
		CFrame = standCf * CFrame.new(0, 3.75, -2.2),
		Material = Enum.Material.WoodPlanks,
		Color = COLORS.wood,
		Parent = stand,
	})

	-- Gold+ upgrade roof, hidden until StandService reveals it.
	part({
		Name = "Canopy",
		Size = Vector3.new(12.4, 0.5, 10.4),
		CFrame = standCf * CFrame.new(0, 10.6, 0.4),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = stand,
	})

	local signPost = part({
		Name = "SignPost",
		Size = Vector3.new(0.4, 0.4, 0.4),
		CFrame = standCf * CFrame.new(0, 12.2, -1),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = stand,
	})
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Sign"
	billboard.Size = UDim2.fromScale(10, 5.2)
	billboard.StudsOffset = Vector3.new(0, 2, 0)
	billboard.MaxDistance = 220
	billboard.LightInfluence = 0
	billboard.Parent = signPost
	signLabel("OwnerLabel", 0, 0.27, Enum.Font.GothamBold, Color3.fromRGB(245, 245, 248), billboard).Text = "Empty Booth"
	-- The owner's own sign text (filtered), PLS DONATE style.
	local message = signLabel("MessageLabel", 0.28, 0.3, Enum.Font.GothamBold, Color3.fromRGB(255, 255, 255), billboard)
	message.TextWrapped = true
	message.BackgroundColor3 = Color3.fromRGB(20, 20, 28)
	message.BackgroundTransparency = 0.35
	signLabel("TitleLabel", 0.6, 0.18, Enum.Font.GothamMedium, Color3.fromRGB(180, 180, 185), billboard)
	signLabel("RaisedLabel", 0.79, 0.21, Enum.Font.GothamBold, Color3.fromRGB(255, 205, 70), billboard)

	local effectAttachment = Instance.new("Attachment")
	effectAttachment.Name = "EffectAttachment"
	effectAttachment.Position = Vector3.new(0, 1.8, 0)
	effectAttachment.Parent = podium
	local burst = Instance.new("ParticleEmitter")
	burst.Name = "DonationBurst"
	burst.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	burst.Color = ColorSequence.new(Color3.fromRGB(255, 221, 110))
	burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0) })
	burst.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
	burst.Lifetime = NumberRange.new(0.8, 1.4)
	burst.Speed = NumberRange.new(8, 16)
	burst.SpreadAngle = Vector2.new(45, 45)
	burst.Rate = 0
	burst.Enabled = false
	burst.Parent = effectAttachment

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DonatePrompt"
	prompt.ActionText = "Donate"
	prompt.ObjectText = "Empty Booth"
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = podium

	stand.PrimaryPart = podium
	stand:SetAttribute("StandIndex", index)
	stand.Parent = parent
	CollectionService:AddTag(stand, TAGS.stand)
end

local function buildBooths(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Booths"
	folder.Parent = parent

	-- Two arcs of 15, leaving a wide southern gap (arrival from spawn) and a narrower
	-- northern gap (trail to the hill and lighthouse). Indexes alternate east/west from
	-- the south entrance outward, so the first players to join fill the booths nearest
	-- spawn - where new arrivals look first.
	local perArc = STAND_COUNT // 2
	local arcs = {
		{ from = math.rad(68), to = math.rad(-72) }, -- east arc, south -> north
		{ from = math.rad(112), to = math.rad(252) }, -- west arc, south -> north
	}
	local index = 0
	local arcFrames: { { CFrame } } = { {}, {} }
	for i = 0, perArc - 1 do
		for a, arc in arcs do
			index += 1
			local angle = lerp(arc.from, arc.to, i / (perArc - 1))
			local pos = Vector3.new(math.cos(angle) * BOOTH_RADIUS, GROUND_Y, math.sin(angle) * BOOTH_RADIUS)
			local cf = CFrame.lookAt(pos, Vector3.new(0, GROUND_Y, 0))
			buildBooth(folder, index, cf)
			table.insert(arcFrames[a], cf)
		end
	end

	-- Festival string lights draped between neighbouring booths' front posts: the
	-- cheapest way to make a market feel busy and warm, especially at dusk/night worlds.
	local bulbColors = { COLORS.lampGlow, COLORS.accent, Color3.fromRGB(255, 150, 120), COLORS.lampGlow }
	for _, frames in arcFrames do
		for i = 1, #frames - 1 do
			local from = (frames[i] * CFrame.new(-5, 8.4, -3)).Position
			local to = (frames[i + 1] * CFrame.new(5, 8.4, -3)).Position
			local segments = 8
			local prev = from
			for s = 1, segments do
				local t = s / segments
				local sag = math.sin(math.pi * t) * 1.6
				local point = from:Lerp(to, t) - Vector3.new(0, sag, 0)
				local length = (point - prev).Magnitude
				part({
					Name = "LightString",
					Size = Vector3.new(0.08, 0.08, length),
					CFrame = CFrame.lookAt((point + prev) / 2, point),
					Material = Enum.Material.SmoothPlastic,
					Color = Color3.fromRGB(40, 40, 44),
					CanCollide = false,
					CanQuery = false,
					CastShadow = false,
					Parent = folder,
				})
				if s < segments then
					local bulb = part({
						Name = "Bulb",
						Shape = Enum.PartType.Ball,
						Size = Vector3.new(0.45, 0.45, 0.45),
						CFrame = CFrame.new(point - Vector3.new(0, 0.3, 0)),
						Material = Enum.Material.Neon,
						Color = bulbColors[(i + s) % #bulbColors + 1],
						CanCollide = false,
						CanQuery = false,
						CastShadow = false,
						Parent = folder,
					})
					local _ = bulb
				end
				prev = point
			end
		end
	end

	-- Lamps between booths on the plaza side, palms behind the ring as a backdrop.
	for i = 0, 35 do
		local angle = i / 36 * math.pi * 2
		local deg = math.deg(angle)
		local inGap = math.abs(deg - 90) < 22 or math.abs(deg - 270) < 16
		if not inGap then
			buildDecor(folder, Vector3.new(math.cos(angle) * 134, GROUND_Y - 0.5, math.sin(angle) * 134), i + 3)
		end
	end
end

------------------------------------------------------------------------------------
-- Arrival: spawn, welcome arch, pier, boat
------------------------------------------------------------------------------------

local function buildArrival(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Arrival"
	folder.Parent = parent

	local spawnPos = Vector3.new(0, GROUND_Y + 0.5, 150)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "MainSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(14, 1, 14)
	spawn.CFrame = CFrame.lookAt(spawnPos, Vector3.new(0, spawnPos.Y, 0))
	spawn.Material = Enum.Material.Pavement
	spawn.Color = COLORS.stoneLight
	spawn.Duration = 0
	spawn.Neutral = true
	spawn.Parent = folder
	local decal = spawn:FindFirstChildOfClass("Decal")
	if decal then
		decal:Destroy()
	end

	-- Welcome arch over the harbor road where it enters the booth ring.
	local archZ = 126
	for _, side in { -1, 1 } do
		part({
			Name = "ArchPillar",
			Size = Vector3.new(3, 16, 3),
			CFrame = CFrame.new(side * 11, GROUND_Y + 8, archZ),
			Material = Enum.Material.Slate,
			Color = COLORS.stone,
			Parent = folder,
		})
		buildLamp(folder, Vector3.new(side * 15, GROUND_Y, archZ + 2))
	end
	local beam = part({
		Name = "ArchBeam",
		Size = Vector3.new(26, 3, 3.4),
		CFrame = CFrame.new(0, GROUND_Y + 15, archZ),
		Material = Enum.Material.Wood,
		Color = COLORS.woodDark,
		Parent = folder,
	})
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local surface = Instance.new("SurfaceGui")
		surface.Face = face
		surface.CanvasSize = Vector2.new(520, 60)
		surface.LightInfluence = 0.4
		surface.Parent = beam
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.Text = S.archText
		text.Font = Enum.Font.GothamBlack
		text.TextScaled = true
		text.TextColor3 = Color3.fromRGB(236, 232, 222)
		text.Parent = surface
	end

	-- Pier: from the beach out into open water. Its end is a landmark.
	local pierStart, pierEnd = 214, 318
	local pierLength = pierEnd - pierStart
	part({
		Name = "PierDeck",
		Size = Vector3.new(12, 1, pierLength),
		CFrame = CFrame.new(0, 2.6, (pierStart + pierEnd) / 2),
		Material = Enum.Material.WoodPlanks,
		Color = COLORS.wood,
		Parent = folder,
	})
	for z = pierStart + 6, pierEnd, 12 do
		for _, side in { -1, 1 } do
			uprightCylinder({ Name = "Piling", Material = Enum.Material.Wood, Color = COLORS.woodDark, Parent = folder },
				Vector3.new(side * 5.6, -8, z), 24, 1.4)
			-- Gap in the east rail for the Torch Ship's gangway (ShipService).
			if side == 1 and z == pierStart + 6 + 12 * 7 then
				continue
			end
			part({
				Name = "Rail",
				Size = Vector3.new(0.4, 0.4, 12),
				CFrame = CFrame.new(side * 5.8, 5.2, z - 6),
				Material = Enum.Material.Wood,
				Color = COLORS.woodDark,
				Parent = folder,
			})
		end
	end
	buildLamp(folder, Vector3.new(-5, 3.1, pierEnd - 2))
	buildLamp(folder, Vector3.new(5, 3.1, pierEnd - 2))
	addDiscovery(folder, "pier_end", "End of the Pier", Vector3.new(0, 6, pierEnd - 6), Vector3.new(12, 8, 10), 150)

	-- A rowboat tied up beside the pier.
	local boatCf = CFrame.new(-11, 0.6, 290) * CFrame.Angles(0, math.rad(4), 0)
	local boat = tryAsset("Rowboat", boatCf, folder)
	if not boat then
		part({ Name = "Hull", Size = Vector3.new(5, 2, 14), CFrame = boatCf, Material = Enum.Material.WoodPlanks, Color = COLORS.wood, Parent = folder })
	end
	-- Gentle bob so the harbor feels alive.
	local bobTarget = boat or folder:FindFirstChild("Hull")
	if bobTarget then
		task.spawn(function()
			local t0 = os.clock()
			while bobTarget.Parent do
				local t = os.clock() - t0
				local cf = boatCf * CFrame.new(0, math.sin(t * 1.3) * 0.25, 0) * CFrame.Angles(math.sin(t * 0.9) * 0.03, 0, math.sin(t * 1.1) * 0.04)
				if bobTarget:IsA("Model") then
					bobTarget:PivotTo(cf)
				elseif bobTarget:IsA("BasePart") then
					bobTarget.CFrame = cf
				end
				task.wait(0.05)
			end
		end)
	end
end

------------------------------------------------------------------------------------
-- Portal and prestige showcase (moved from the old plaza, same tags/contracts)
------------------------------------------------------------------------------------

local function buildPortal(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Teleporter"
	folder.Parent = parent

	local baseZ = -78
	local postSpacing = 9
	local y = GROUND_Y

	part({
		Name = "Dais",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.2, 26, 26),
		CFrame = CFrame.new(0, y + 0.6, baseZ) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Slate,
		Color = COLORS.stoneDark,
		Parent = folder,
	})
	for _, side in { -1, 1 } do
		part({
			Name = "Post",
			Size = Vector3.new(3, 18, 3),
			CFrame = CFrame.new(side * postSpacing, y + 10, baseZ),
			Material = Enum.Material.Slate,
			Color = COLORS.stone,
			Parent = folder,
		})
	end
	part({
		Name = "Lintel",
		Size = Vector3.new(postSpacing * 2 + 4, 2.4, 3.4),
		CFrame = CFrame.new(0, y + 20, baseZ),
		Material = Enum.Material.Slate,
		Color = COLORS.stone,
		Parent = folder,
	})

	local disc = part({
		Name = "PortalDisc",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 15, 15),
		CFrame = CFrame.new(0, y + 10, baseZ) * CFrame.Angles(0, math.rad(90), 0),
		-- Glass, not Neon: Neon plus bloom washes the disc out to a flat white blob.
		Material = Enum.Material.Glass,
		Color = Color3.fromRGB(120, 140, 220),
		Transparency = 0.35,
		CanCollide = false,
		CanQuery = false,
		Parent = folder,
	})
	local swirl = Instance.new("ParticleEmitter")
	swirl.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	swirl.Color = ColorSequence.new(Color3.fromRGB(200, 215, 255))
	swirl.Size = NumberSequence.new(0.5)
	swirl.Lifetime = NumberRange.new(1, 2)
	swirl.Speed = NumberRange.new(1, 3)
	swirl.Rate = 25
	swirl.Parent = disc
	local spin = math.rad(30)
	task.spawn(function()
		while disc.Parent do
			local dt = RunService.Heartbeat:Wait()
			disc.CFrame = disc.CFrame * CFrame.Angles(spin * dt, 0, 0)
		end
	end)

	local label = Instance.new("BillboardGui")
	label.Size = UDim2.fromScale(20, 4)
	label.StudsOffset = Vector3.new(0, 13, 0)
	label.MaxDistance = 220
	label.LightInfluence = 0
	label.Parent = disc
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = "WORLD PORTAL\nHigher ranks, richer worlds"
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(220, 228, 255)
	text.TextStrokeTransparency = 0.4
	text.Parent = label

	local pad = part({
		Name = "TeleporterPad",
		Size = Vector3.new(postSpacing * 2, 0.4, 6),
		CFrame = CFrame.new(0, y + 1.4, baseZ + 5),
		Material = Enum.Material.Slate,
		Color = COLORS.stoneLight,
		Parent = folder,
	})
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TeleporterPrompt"
	prompt.ActionText = "Explore Worlds"
	prompt.ObjectText = "World Portal"
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = pad
	CollectionService:AddTag(prompt, TAGS.teleporterPrompt)
end

-- The Server Board: a giant screen behind the portal showing what this server has
-- raised, the live donation feed and the top donor (ServerBoardService fills it in).
-- Donations are the game's heartbeat; this makes every one of them public.
local function buildServerBoard(parent: Instance)
	local z = -104
	local y = GROUND_Y
	for _, side in { -1, 1 } do
		part({
			Name = "BoardPillar",
			Size = Vector3.new(3, 36, 3),
			CFrame = CFrame.new(side * 21, y + 18, z),
			Material = S.trimMaterial,
			Color = COLORS.stone,
			Parent = parent,
		})
	end
	local frame = part({
		Name = "BoardFrame",
		Size = Vector3.new(42, 21, 1.2),
		CFrame = CFrame.new(0, y + 25, z),
		Material = Enum.Material.Metal,
		Color = Color3.fromRGB(30, 30, 36),
		Parent = parent,
	})
	local screen = part({
		Name = "ServerBoard",
		Size = Vector3.new(40, 19, 0.2),
		CFrame = CFrame.new(0, y + 25, z + 0.7),
		Material = Enum.Material.SmoothPlastic,
		Color = Color3.fromRGB(14, 16, 24),
		CanCollide = false,
		Parent = parent,
	})
	local _ = frame
	local gui = Instance.new("SurfaceGui")
	gui.Name = "BoardGui"
	gui.Face = Enum.NormalId.Back -- faces the plaza (+Z)
	gui.CanvasSize = Vector2.new(1000, 475)
	gui.LightInfluence = 0
	gui.Brightness = 1.4
	gui.Parent = screen
	local function label(name: string, y0: number, h: number, size: number, color: Color3, font: Enum.Font?): TextLabel
		local l = Instance.new("TextLabel")
		l.Name = name
		l.Position = UDim2.fromOffset(30, y0)
		l.Size = UDim2.new(1, -60, 0, h)
		l.BackgroundTransparency = 1
		l.Text = ""
		l.TextSize = size
		l.Font = font or Enum.Font.GothamBold
		l.TextColor3 = color
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.Parent = gui
		return l
	end
	label("Title", 16, 50, 40, COLORS.accent, Enum.Font.GothamBlack).Text = `{string.upper(S.archText)}  ·  LIVE`
	label("Raised", 74, 64, 56, Color3.fromRGB(255, 210, 80), Enum.Font.GothamBlack).Text = "💰 0 R$ raised in this server"
	label("TopDonor", 142, 40, 30, Color3.fromRGB(200, 230, 255)).Text = "👑 Top donor: be the first!"
	label("FeedHeader", 196, 30, 24, Color3.fromRGB(150, 150, 165)).Text = "RECENT DONATIONS"
	for i = 1, 5 do
		label(`Feed{i}`, 196 + i * 46, 42, 30, Color3.fromRGB(235, 235, 240), Enum.Font.Gotham).Text = if i == 1 then "Donate at any booth to appear here" else ""
	end
	CollectionService:AddTag(screen, "ServerBoard")
end

local function buildPrestigePedestal(parent: Instance, index: number, total: number)
	local spread = 56
	-- Order across the row: #1 in the middle, then alternating outward.
	local order = { 3, 2, 4, 1, 5 }
	local x = -spread / 2 + (order[index] - 1) * (spread / (total - 1))
	local z = 44
	local height = index == 1 and 6 or (index <= 3 and 4.5 or 3.5)
	local y = GROUND_Y + 0.6

	local pedestal = Instance.new("Model")
	pedestal.Name = `PrestigePedestal_{index}`

	local riser = part({
		Name = "Riser",
		Size = Vector3.new(7, height, 7),
		CFrame = CFrame.new(x, y + height / 2, z),
		Material = Enum.Material.Slate,
		Color = COLORS.stoneLight,
		Parent = pedestal,
	})
	part({
		Name = "RankPlate",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, 6, 6),
		CFrame = CFrame.new(x, y + height + 0.15, z) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(150, 150, 150),
		CanCollide = false,
		CanQuery = false,
		Parent = pedestal,
	})
	local signPost = part({
		Name = "SignPost",
		Size = Vector3.new(0.4, 0.4, 0.4),
		CFrame = CFrame.new(x, y + height + 6, z),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = pedestal,
	})
	local sign = Instance.new("BillboardGui")
	sign.Name = "Sign"
	sign.Size = UDim2.fromScale(7, 3.6)
	sign.MaxDistance = 160
	sign.LightInfluence = 0
	sign.Parent = signPost
	signLabel("RankLabel", 0, 0.2, Enum.Font.GothamBold, Color3.fromRGB(230, 190, 60), sign).Text = `#{index} DONOR`
	signLabel("NameLabel", 0.2, 0.3, Enum.Font.GothamBold, Color3.fromRGB(240, 240, 245), sign).Text = "Unclaimed"
	signLabel("TitleLabel", 0.5, 0.22, Enum.Font.Gotham, Color3.fromRGB(200, 200, 210), sign)
	signLabel("AmountLabel", 0.73, 0.22, Enum.Font.Gotham, Color3.fromRGB(150, 220, 160), sign)

	pedestal.PrimaryPart = riser
	pedestal.Parent = parent
	CollectionService:AddTag(pedestal, TAGS.prestige)
	pedestal:SetAttribute("Rank", index)
end

local function buildShowcase(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "PrestigeShowcase"
	folder.Parent = parent
	for i = 1, 5 do
		buildPrestigePedestal(folder, i, 5)
	end
end

------------------------------------------------------------------------------------
-- Landmarks: lighthouse, summit, shipwreck, tide pools, cove, palm grove
------------------------------------------------------------------------------------

local function buildLighthouse(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Lighthouse"
	folder.Parent = parent

	local baseX, baseZ = 172, -178
	local groundY = surfaceHeight(baseX, baseZ) - 1
	local towerHeight = 46
	local pivot = CFrame.new(baseX, groundY, baseZ)

	if not tryAsset("Lighthouse", pivot, folder) then
		local bands = 6
		for i = 0, bands - 1 do
			local t = i / bands
			local diameter = lerp(14, 9, t)
			uprightCylinder({
				Name = "Band",
				Material = Enum.Material.Concrete,
				Color = i % 2 == 0 and COLORS.stoneLight or COLORS.canvasStripe,
				Parent = folder,
			}, Vector3.new(baseX, groundY + (i + 0.5) * towerHeight / bands, baseZ), towerHeight / bands + 0.05, diameter)
		end
		local lanternY = groundY + towerHeight
		uprightCylinder({ Name = "Gallery", Material = Enum.Material.Metal, Color = COLORS.iron, Parent = folder },
			Vector3.new(baseX, lanternY + 0.4, baseZ), 0.8, 15)
		uprightCylinder({ Name = "LanternGlass", Material = Enum.Material.Glass, Transparency = 0.4, Color = Color3.fromRGB(255, 240, 200), CanCollide = false, Parent = folder },
			Vector3.new(baseX, lanternY + 3.4, baseZ), 5.4, 7)
		part({ Name = "Roof", Shape = Enum.PartType.Ball, Size = Vector3.new(8, 5, 8), CFrame = CFrame.new(baseX, lanternY + 6.4, baseZ), Material = Enum.Material.Metal, Color = COLORS.iron, Parent = folder })
	end

	-- Gallery railing posts + a ladder up the landward side. A Truss is the one
	-- climbable primitive Roblox characters handle reliably.
	local topY = groundY + towerHeight
	part({
		Name = "GalleryFloor",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.8, 16, 16),
		CFrame = CFrame.new(baseX, topY + 0.4, baseZ) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Metal,
		Color = COLORS.iron,
		Parent = folder,
	})
	local ladderDir = Vector3.new(-baseX, 0, -baseZ).Unit -- face the island center
	local ladderAngle = math.atan2(ladderDir.Z, ladderDir.X)
	for i = 0, 15 do
		local a = i / 16 * math.pi * 2
		-- Leave a gap in the railing where the ladder arrives.
		local diff = math.abs(math.atan2(math.sin(a - ladderAngle), math.cos(a - ladderAngle)))
		if diff < math.rad(30) then
			continue
		end
		part({
			Name = "Rail",
			Size = Vector3.new(0.3, 3, 0.3),
			CFrame = CFrame.new(baseX + math.cos(a) * 7.6, topY + 2.3, baseZ + math.sin(a) * 7.6),
			Material = Enum.Material.Metal,
			Color = COLORS.iron,
			Parent = folder,
		})
	end
	-- Outside the gallery floor's edge (radius 8), and tall enough to step off onto it.
	local ladderHeight = towerHeight + 4
	local truss = Instance.new("TrussPart")
	truss.Name = "Ladder"
	truss.Anchored = true
	truss.Size = Vector3.new(2, ladderHeight, 2)
	truss.CFrame = CFrame.lookAt(
		Vector3.new(baseX, groundY + ladderHeight / 2, baseZ) + ladderDir * 9,
		Vector3.new(baseX, groundY + ladderHeight / 2, baseZ)
	)
	truss.Material = Enum.Material.Metal
	truss.Color = COLORS.iron
	truss.Parent = folder

	-- The beacon: a slow rotating beam, visible from the whole island.
	local beacon = part({
		Name = "Beacon",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(baseX, topY + 3.4, baseZ),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = folder,
	})
	local spot = Instance.new("SpotLight")
	spot.Angle = 24
	spot.Range = 60
	spot.Brightness = 4
	spot.Color = Color3.fromRGB(255, 236, 190)
	spot.Face = Enum.NormalId.Front
	spot.Parent = beacon
	local glow = Instance.new("PointLight")
	glow.Range = 16
	glow.Brightness = 2
	glow.Color = Color3.fromRGB(255, 220, 160)
	glow.Parent = beacon
	-- Per-frame spin: a tween to a full turn is a no-op (same orientation).
	task.spawn(function()
		while beacon.Parent do
			local dt = RunService.Heartbeat:Wait()
			beacon.CFrame = beacon.CFrame * CFrame.Angles(0, math.rad(45) * dt, 0)
		end
	end)

	addDiscovery(folder, "lighthouse", "The Old Lighthouse", Vector3.new(baseX, topY + 3, baseZ), Vector3.new(16, 6, 16), 300)
end

local function buildLandmarks(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Landmarks"
	folder.Parent = parent

	buildLighthouse(folder)

	-- Summit of the north-west hill: a weathered cairn and a bench with the view.
	local summitX, summitZ = -170, -150
	local summitY = surfaceHeight(summitX, summitZ)
	buildRock(folder, Vector3.new(summitX, summitY + 2, summitZ), 7, 4)
	buildRock(folder, Vector3.new(summitX + 2, summitY + 6, summitZ + 1), 4, 7)
	buildBench(folder, CFrame.lookAt(Vector3.new(summitX + 8, summitY, summitZ + 8), Vector3.new(0, summitY, 0)) * CFrame.Angles(0, math.pi, 0))
	addDiscovery(folder, "summit", "Windward Summit", Vector3.new(summitX, summitY + 4, summitZ), Vector3.new(24, 10, 24), 200)

	-- Shipwreck on the south-west beach.
	local wreckAngle = math.rad(140)
	local wreckR = coastRadius(math.cos(wreckAngle), math.sin(wreckAngle)) - 8
	local wreckPos = Vector3.new(math.cos(wreckAngle) * wreckR, 0.5, math.sin(wreckAngle) * wreckR)
	local wreckCf = CFrame.new(wreckPos) * CFrame.Angles(0, math.rad(30), math.rad(18))
	if not tryAsset("Shipwreck", wreckCf, folder) then
		part({ Name = "WreckHull", Size = Vector3.new(9, 5, 28), CFrame = wreckCf, Material = Enum.Material.WoodPlanks, Color = COLORS.woodDark, Parent = folder })
		part({ Name = "WreckMast", Size = Vector3.new(1, 18, 1), CFrame = wreckCf * CFrame.new(0, 8, -3) * CFrame.Angles(math.rad(20), 0, 0), Material = Enum.Material.Wood, Color = COLORS.woodDark, Parent = folder })
	end
	addDiscovery(folder, "shipwreck", "The Driftwood Wreck", wreckPos + Vector3.new(0, 3, 0), Vector3.new(24, 10, 34), 200)

	-- Tide pools: a cluster of rocks in the east shallows.
	local poolAngle = math.rad(-25)
	local poolR = coastRadius(math.cos(poolAngle), math.sin(poolAngle)) + 4
	local poolCenter = Vector3.new(math.cos(poolAngle) * poolR, 0, math.sin(poolAngle) * poolR)
	for i = 1, 7 do
		local a = i * 0.9
		buildRock(folder, poolCenter + Vector3.new(math.cos(a) * (6 + i), 0.5, math.sin(a) * (6 + i)), 3 + (i % 3) * 2, i)
	end
	addDiscovery(folder, "tide_pools", "Tide Pools", poolCenter + Vector3.new(0, 2, 0), Vector3.new(26, 8, 26), 150)

	-- Hidden cove on the south-east shore: palms and a half-buried chest.
	local coveAngle = math.rad(52)
	local coveR = coastRadius(math.cos(coveAngle), math.sin(coveAngle)) - 18
	local coveCenter = Vector3.new(math.cos(coveAngle) * coveR, 0, math.sin(coveAngle) * coveR)
	local coveY = surfaceHeight(coveCenter.X, coveCenter.Z)
	for i = 1, 3 do
		buildPalm(folder, Vector3.new(coveCenter.X + i * 6 - 12, surfaceHeight(coveCenter.X + i * 6 - 12, coveCenter.Z + 6) - 0.5, coveCenter.Z + 6), i * 7)
	end
	local chestCf = CFrame.new(coveCenter.X, coveY + 0.6, coveCenter.Z) * CFrame.Angles(0, 0.4, math.rad(-8))
	if not tryAsset("Chest", chestCf, folder) then
		part({ Name = "Chest", Size = Vector3.new(4, 2.4, 2.6), CFrame = chestCf, Material = Enum.Material.WoodPlanks, Color = COLORS.wood, Parent = folder })
	end
	addDiscovery(folder, "hidden_cove", "Hidden Cove", coveCenter + Vector3.new(0, coveY + 3, 0), Vector3.new(22, 10, 22), 200)

	-- Palm grove in the west, between the booth ring and the beach.
	local groveCenter = Vector3.new(-180, 0, 110)
	for i = 1, 9 do
		local a = i * 2.4
		local px, pz = groveCenter.X + math.cos(a) * (6 + i * 2), groveCenter.Z + math.sin(a) * (6 + i * 2)
		buildPalm(folder, Vector3.new(px, surfaceHeight(px, pz) - 0.5, pz), i + 11)
	end
	addDiscovery(folder, "palm_grove", "Palm Grove", Vector3.new(groveCenter.X, surfaceHeight(groveCenter.X, groveCenter.Z) + 4, groveCenter.Z), Vector3.new(20, 10, 20), 150)

	-- Scattered shoreline rocks so the coast isn't a clean ring.
	for i = 1, 26 do
		local a = i / 26 * math.pi * 2 + 0.13
		local r = coastRadius(math.cos(a), math.sin(a)) + (i % 3) * 6 - 4
		buildRock(folder, Vector3.new(math.cos(a) * r, 0, math.sin(a) * r), 4 + (i % 4) * 2, i + 20)
	end
end

------------------------------------------------------------------------------------
-- Obbies: three courses out to sea. Falling means a swim back, not a reset.
------------------------------------------------------------------------------------

local function platform(parent: Instance, cf: CFrame, size: Vector3, material: Enum.Material, color: Color3): Part
	local p = part({
		Name = "Platform",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(size.Y, size.X, size.X),
		CFrame = cf * CFrame.Angles(0, 0, math.rad(90)),
		Material = material,
		Color = color,
		Parent = parent,
	})
	return p
end

local function finishPad(parent: Instance, position: Vector3, courseId: string, xp: number, displayName: string)
	local pad = part({
		Name = "FinishPad",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 10, 10),
		CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(110, 210, 140),
		Parent = parent,
	})
	pad:SetAttribute("XpReward", xp)
	pad:SetAttribute("CourseId", courseId)
	CollectionService:AddTag(pad, TAGS.obbyFinish)

	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromScale(10, 2.4)
	board.StudsOffset = Vector3.new(0, 5, 0)
	board.MaxDistance = 180
	board.LightInfluence = 0
	board.Parent = pad
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = `{displayName}\n+{xp} XP`
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(170, 240, 190)
	text.TextStrokeTransparency = 0.4
	text.Parent = board
end

local function startSign(parent: Instance, position: Vector3, text: string)
	local post = part({
		Name = "CourseSign",
		Size = Vector3.new(0.6, 6, 0.6),
		CFrame = CFrame.new(position + Vector3.new(0, 3, 0)),
		Material = Enum.Material.Wood,
		Color = COLORS.woodDark,
		Parent = parent,
	})
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromScale(9, 2.4)
	board.StudsOffset = Vector3.new(0, 4.5, 0)
	board.MaxDistance = 120
	board.LightInfluence = 0
	board.Parent = post
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(240, 236, 226)
	label.TextStrokeTransparency = 0.4
	label.Parent = board
end

------------------------------------------------------------------------------------
-- Obby mechanics. Every jump on every course is tuned to the default character
-- (JumpHeight 7.2, WalkSpeed 16 -> ~8 studs of air): edge-to-edge gaps stay at 3-5
-- studs, rises at 2.5 or less, and every platform you land on is at least 6 across.
-- Bounce pads, wind and moving-platform carry run on the client (ObbyFxController),
-- because the player's own client owns their character's physics.
------------------------------------------------------------------------------------

local MECH = {
	lily = Color3.fromRGB(120, 200, 110),
	bounce = Color3.fromRGB(255, 90, 200),
	treadmill = Color3.fromRGB(60, 60, 70),
	wind = Color3.fromRGB(200, 235, 255),
	vanish = Color3.fromRGB(160, 220, 255),
	mover = Color3.fromRGB(255, 170, 80),
	checkpoint = Color3.fromRGB(110, 170, 230),
}

local worldOrder = 1 -- set in build(); later worlds pay more and push a little harder

local function courseXp(base: number): number
	return math.floor(base * (1 + 0.35 * (worldOrder - 1)) / 10 + 0.5) * 10
end

local function checkpointPad(parent: Instance, position: Vector3, diameter: number): Part
	local p = platform(parent, CFrame.new(position), Vector3.new(diameter, 1.4, diameter), Enum.Material.SmoothPlastic, MECH.checkpoint)
	p.Name = "Checkpoint"
	CollectionService:AddTag(p, TAGS.checkpoint)
	local ring = part({
		Name = "CheckpointRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, diameter - 1.2, diameter - 1.2),
		CFrame = CFrame.new(position + Vector3.new(0, 0.72, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(190, 230, 255),
		CanCollide = false,
		CanQuery = false,
		Parent = parent,
	})
	ring.CastShadow = false
	return p
end

-- Sinks a little while you stand on it and floats back up: keep moving.
local function lilyPad(parent: Instance, position: Vector3, diameter: number): Part
	local p = platform(parent, CFrame.new(position), Vector3.new(diameter, 1, diameter), Enum.Material.LeafyGrass, MECH.lily)
	p.Name = "LilyPad"
	local home = p.CFrame
	local sinking = false
	p.Touched:Connect(function(hit)
		if sinking or not hit.Parent or not hit.Parent:FindFirstChildOfClass("Humanoid") then
			return
		end
		sinking = true
		TweenService:Create(p, TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.In), { CFrame = home - Vector3.new(0, 1.8, 0) }):Play()
		task.delay(2.6, function()
			local up = TweenService:Create(p, TweenInfo.new(1, Enum.EasingStyle.Sine), { CFrame = home })
			up:Play()
			up.Completed:Wait()
			sinking = false
		end)
	end)
	return p
end

-- Slides back and forth; ObbyFxController carries anyone standing on it.
local function mover(parent: Instance, cf: CFrame, size: Vector3, offset: Vector3, period: number, color: Color3?): Part
	local p = part({
		Name = "MovingPlatform",
		Size = size,
		CFrame = cf,
		Material = Enum.Material.SmoothPlastic,
		Color = color or MECH.mover,
		Parent = parent,
	})
	CollectionService:AddTag(p, "MovingPlatform")
	TweenService:Create(p, TweenInfo.new(period / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { CFrame = cf + offset }):Play()
	return p
end

-- Fades out a moment after you step on it, comes back a few seconds later.
local function vanishTile(parent: Instance, cf: CFrame, size: Vector3, delayTime: number): Part
	local p = part({
		Name = "VanishTile",
		Size = size,
		CFrame = cf,
		Material = Enum.Material.Glass,
		Color = MECH.vanish,
		Transparency = 0.15,
		Parent = parent,
	})
	local busy = false
	p.Touched:Connect(function(hit)
		if busy or not hit.Parent or not hit.Parent:FindFirstChildOfClass("Humanoid") then
			return
		end
		busy = true
		TweenService:Create(p, TweenInfo.new(delayTime), { Transparency = 0.85 }):Play()
		task.delay(delayTime, function()
			p.CanCollide = false
			task.wait(2.5)
			p.CanCollide = true
			TweenService:Create(p, TweenInfo.new(0.3), { Transparency = 0.15 }):Play()
			busy = false
		end)
	end)
	return p
end

local function bouncePad(parent: Instance, position: Vector3, diameter: number, launch: number): Part
	local p = part({
		Name = "BouncePad",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.5, diameter, diameter),
		CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = MECH.bounce,
		Parent = parent,
	})
	p:SetAttribute("Launch", launch)
	CollectionService:AddTag(p, "BouncePad")
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(MECH.bounce)
	sparkle.Size = NumberSequence.new(0.35, 0)
	sparkle.Lifetime = NumberRange.new(0.6, 1)
	sparkle.Speed = NumberRange.new(4, 7)
	sparkle.EmissionDirection = Enum.NormalId.Right -- cylinder axis is X: "Right" is up
	sparkle.Rate = 8
	sparkle.LightEmission = 1
	sparkle.Parent = p
	return p
end

-- A box of air that pushes players sideways (client applies it). Visible streaks
-- show which way it blows.
local function windZone(parent: Instance, cf: CFrame, size: Vector3, push: Vector3)
	local zone = part({
		Name = "WindZone",
		Size = size,
		CFrame = cf,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = parent,
	})
	zone:SetAttribute("Push", push)
	CollectionService:AddTag(zone, "WindZone")
	local streaks = Instance.new("ParticleEmitter")
	streaks.Color = ColorSequence.new(MECH.wind)
	streaks.Transparency = NumberSequence.new(0.5, 1)
	streaks.Size = NumberSequence.new(0.25)
	streaks.Lifetime = NumberRange.new(1.2, 1.8)
	streaks.Speed = NumberRange.new(push.Magnitude * 1.2)
	streaks.Rate = 40
	streaks.LightEmission = 0.4
	streaks.Orientation = Enum.ParticleOrientation.VelocityParallel
	streaks.Squash = NumberSequence.new(2.5)
	streaks.Acceleration = Vector3.zero
	streaks.EmissionDirection = Enum.NormalId.Front
	streaks.SpreadAngle = Vector2.new(5, 5)
	local emitter = part({
		Name = "WindSource",
		Size = Vector3.new(size.Z, size.Y, 0.2),
		-- Sits on the upwind face and blows along the push direction.
		CFrame = CFrame.lookAt(cf.Position - push.Unit * (size.X / 2), cf.Position),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = parent,
	})
	streaks.Parent = emitter
end

------------------------------------------------------------------------------------
-- Courses
------------------------------------------------------------------------------------

-- Lily Hop (east, easy): stones and sinking lily pads out to Turtle Islet, with two
-- drifting stones in the middle.
local function buildTurtleIslet(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "turtle_islet"
	folder.Parent = parent
	local startX, z = 240, 32
	startSign(folder, Vector3.new(startX - 8, surfaceHeight(startX - 8, z), z + 7), "Lily Hop\nEasy · lily pads sink!")
	local x = startX
	for i = 1, 10 do
		x += 11
		local pos = Vector3.new(x, 2.6 + (i % 2) * 0.8, z + (if i % 2 == 0 then 2.5 else -2.5))
		if i % 3 == 0 then
			lilyPad(folder, pos, 7.5)
		elseif i == 5 or i == 8 then
			mover(folder, CFrame.new(pos), Vector3.new(7, 1.2, 7), Vector3.new(0, 0, 6), 5, Color3.fromRGB(150, 140, 120))
		else
			platform(folder, CFrame.new(pos), Vector3.new(7, 1.2, 7), Enum.Material.Slate, COLORS.stone)
		end
		if i == 6 then
			checkpointPad(folder, Vector3.new(x, 3.4, z + 9), 6)
		end
	end
	finishPad(folder, Vector3.new(392, surfaceHeight(392, 30) + 0.6, 30), "turtle_islet", courseXp(80), "Lily Hop")
end

-- Bounce Spire (west, medium): pistons across the water, then bounce pads up a
-- spiral of ledges around the sea spire.
local function buildSpireIslet(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "spire_islet"
	folder.Parent = parent
	local startX, z = -240, 64
	startSign(folder, Vector3.new(startX + 8, surfaceHeight(startX + 8, z), z + 7), "Bounce Spire\nMedium · ride the pink pads up")
	local x = startX
	for i = 1, 9 do
		x -= 11
		local pos = Vector3.new(x, 3, z + math.sin(i * 1.3) * 2.5)
		if i % 3 == 2 then
			-- Pistons: rise and fall 3 studs; time the hop.
			mover(folder, CFrame.new(pos), Vector3.new(7, 1.2, 7), Vector3.new(0, 3, 0), 4)
		else
			platform(folder, CFrame.new(pos), Vector3.new(7, 1.2, 7), Enum.Material.Slate, COLORS.stone)
		end
	end
	local spireX, spireZ = -402, 70
	local ledges = 8
	local rise = 9
	local spireTop = 4 + ledges * rise
	part({
		Name = "Spire",
		Size = Vector3.new(14, spireTop, 14),
		CFrame = CFrame.new(spireX, spireTop / 2, spireZ) * CFrame.Angles(0, 0.4, 0),
		Material = Enum.Material.Slate,
		Color = COLORS.rock,
		Parent = folder,
	})
	-- ~13 studs of bounce height for a 9 stud climb: generous, but you still steer.
	local launch = 72
	for k = 0, ledges - 1 do
		local a = math.rad(200 + k * 45)
		local center = Vector3.new(spireX + math.cos(a) * 11, 4 + k * rise, spireZ + math.sin(a) * 11)
		if k == 3 or k == 6 then
			checkpointPad(folder, center, 8)
		else
			platform(folder, CFrame.new(center), Vector3.new(8, 1.4, 8), Enum.Material.Slate, COLORS.stone)
		end
		bouncePad(folder, center + Vector3.new(0, 0.95, 0), 3.6, launch)
	end
	finishPad(folder, Vector3.new(spireX, spireTop + 0.5, spireZ), "spire_islet", courseXp(140), "Bounce Spire")
end

-- Wind Run (north-west, hard): from the summit out to the sea-stack crown: floating
-- rocks, a backward treadmill, a crosswind, sliding platforms, glass tiles that vanish.
local STACK_X, STACK_Z = -290, -400
local function buildSkyRocks(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "sky_rocks"
	folder.Parent = parent
	local start = Vector3.new(-186, 0, -176)
	local startY = surfaceHeight(start.X, start.Z)
	startSign(folder, Vector3.new(start.X, startY, start.Z), "Wind Run\nHard · treadmill, wind, vanishing glass")
	local flat = Vector3.new(STACK_X - start.X, 0, STACK_Z - start.Z)
	local dir = flat.Unit
	local right = Vector3.new(-dir.Z, 0, dir.X)
	local base = startY + 2
	local function at(s: number, lateral: number, y: number): CFrame
		local p = Vector3.new(start.X, 0, start.Z) + dir * s + right * lateral
		return CFrame.lookAt(Vector3.new(p.X, y, p.Z), Vector3.new(p.X, y, p.Z) + dir)
	end
	local push = 14 + worldOrder -- crosswind gets a little stronger every world

	-- 1. Floating rocks.
	for i, s in { 10, 20, 30, 40, 50 } do
		platform(folder, at(s, (i % 2) * 2 - 1, base + i * 0.8), Vector3.new(6.5, 1.4, 6.5), Enum.Material.Slate, COLORS.rock)
	end
	-- 2. Treadmill running back toward you.
	local mill = part({
		Name = "Treadmill",
		Size = Vector3.new(6, 1, 30),
		CFrame = at(71, 0, base + 4.5),
		Material = Enum.Material.DiamondPlate,
		Color = MECH.treadmill,
		Parent = folder,
	})
	mill.AssemblyLinearVelocity = -dir * 9
	for side = -1, 1, 2 do
		part({ Name = "Rail", Size = Vector3.new(0.4, 1.2, 30), CFrame = at(71, side * 3.2, base + 5.4), Material = Enum.Material.Metal, Color = COLORS.accent, Parent = folder })
	end
	checkpointPad(folder, at(93, 0, base + 5).Position, 8)
	-- 3. Crosswind over three stones.
	for i, s in { 104, 115, 126 } do
		platform(folder, at(s, -1.5, base + 5 + i * 0.6), Vector3.new(7.5, 1.4, 7.5), Enum.Material.Slate, COLORS.rock)
	end
	windZone(folder, at(115, 0, base + 10), Vector3.new(30, 16, 36), right * push)
	-- 4. Sliding platforms.
	mover(folder, at(137, -4, base + 7.5), Vector3.new(7, 1.2, 7), right * 8, 3.6)
	mover(folder, at(148, 4, base + 8), Vector3.new(7, 1.2, 7), -right * 8, 3.6)
	checkpointPad(folder, at(159, 0, base + 8.5).Position, 8)
	-- 5. Vanishing glass (faster in higher worlds).
	local fade = math.max(0.35, 0.8 - worldOrder * 0.04)
	for i, s in { 169, 178, 187, 196 } do
		vanishTile(folder, at(s, (i % 2) * 3 - 1.5, base + 9 + i * 0.5), Vector3.new(6, 1, 6), fade)
	end
	-- 6. Steps up to the crown on the sea stack.
	for i, s in { 206, 216, 226 } do
		platform(folder, at(s, 0, base + 11 + i * 1.5), Vector3.new(7, 1.4, 7), Enum.Material.Slate, COLORS.rock)
	end
	local crownY = base + 17
	local crown = Vector3.new(STACK_X, crownY, STACK_Z)
	uprightCylinder({ Name = "StackCrown", Material = Enum.Material.Slate, Color = COLORS.rock, Parent = folder }, crown - Vector3.new(0, 15, 0), 30, 16)
	finishPad(folder, crown + Vector3.new(0, 0.6, 0), "sky_rocks", courseXp(320), "Wind Run")
	addDiscovery(folder, "sea_stack", "The Sea Stack", crown + Vector3.new(0, 4, 0), Vector3.new(18, 8, 18), 250)
end

------------------------------------------------------------------------------------
-- Duel Arenas: four sunken stone rings in the open grass between the booths and the
-- beach (Institute-style proving grounds). Razors and swords only hurt in here - see
-- DuelService.
------------------------------------------------------------------------------------

local function buildArena(parent: Instance, index: number, center: Vector3)
	local folder = Instance.new("Model")
	folder.Name = `DuelArena{index}`
	folder.Parent = parent
	local floorY = GROUND_Y + 0.5
	local radius = 15
	local floor = uprightCylinder({ Name = "ArenaFloor", Material = Enum.Material.Slate, Color = COLORS.stone, Parent = folder }, Vector3.new(center.X, floorY, center.Z), 1, radius * 2)
	floor:SetAttribute("Radius", radius)
	CollectionService:AddTag(floor, "DuelArena")
	-- Sigil ring on the floor in the world's accent colour.
	for k = 0, 23 do
		local a = k / 24 * math.pi * 2
		local tile = part({
			Name = "Sigil",
			Size = Vector3.new(0.9, 0.08, 2.4),
			CFrame = CFrame.lookAt(Vector3.new(center.X + math.cos(a) * 10, floorY + 0.52, center.Z + math.sin(a) * 10), Vector3.new(center.X, floorY + 0.52, center.Z)),
			Material = Enum.Material.Neon,
			Color = COLORS.accent,
			CanCollide = false,
			CanQuery = false,
			Parent = folder,
		})
		tile.CastShadow = false
	end
	-- Chest-high wall with two openings (toward the plaza and away from it).
	local toPlaza = math.atan2(-center.Z, -center.X)
	local segments = 22
	for k = 0, segments - 1 do
		local a = k / segments * math.pi * 2
		local diff = math.abs(math.atan2(math.sin(a - toPlaza), math.cos(a - toPlaza)))
		if diff < 0.3 or diff > math.pi - 0.3 then
			continue
		end
		local pos = Vector3.new(center.X + math.cos(a) * (radius + 1), GROUND_Y + 2, center.Z + math.sin(a) * (radius + 1))
		part({
			Name = "Wall",
			Size = Vector3.new(1.6, 4, (radius + 1) * 2 * math.pi / segments + 0.3),
			CFrame = CFrame.lookAt(pos, Vector3.new(center.X, pos.Y, center.Z)) * CFrame.Angles(0, math.rad(90), 0),
			Material = Enum.Material.Cobblestone,
			Color = COLORS.rock,
			Parent = folder,
		})
	end
	-- Four pillars with braziers and class banners.
	for k = 0, 3 do
		local a = toPlaza + math.rad(45) + k * math.pi / 2
		local base = Vector3.new(center.X + math.cos(a) * (radius + 2.5), GROUND_Y, center.Z + math.sin(a) * (radius + 2.5))
		part({ Name = "Pillar", Size = Vector3.new(2.4, 11, 2.4), CFrame = CFrame.new(base + Vector3.new(0, 5.5, 0)), Material = Enum.Material.Slate, Color = COLORS.stone, Parent = folder })
		local bowl = uprightCylinder({ Name = "Brazier", Material = Enum.Material.Metal, Color = COLORS.woodDark, Parent = folder }, base + Vector3.new(0, 11.6, 0), 1.2, 3.4)
		local fire = Instance.new("Fire")
		fire.Size = 5
		fire.Heat = 8
		fire.Color = Color3.fromRGB(255, 150, 60)
		fire.SecondaryColor = COLORS.accent
		fire.Parent = bowl
		local light = Instance.new("PointLight")
		light.Range = 22
		light.Brightness = 1.6
		light.Color = Color3.fromRGB(255, 180, 110)
		light.Parent = bowl
		local banner = part({
			Name = "Banner",
			Size = Vector3.new(2.2, 5.5, 0.15),
			CFrame = CFrame.lookAt(base + Vector3.new(0, 6.5, 0), Vector3.new(center.X, GROUND_Y + 6.5, center.Z)) * CFrame.new(0, 0, -1.3),
			Material = Enum.Material.Fabric,
			Color = COLORS.accent,
			CanCollide = false,
			Parent = folder,
		})
		banner.CastShadow = false
	end
	-- Sign over the plaza-side opening.
	local signPos = Vector3.new(center.X + math.cos(toPlaza) * (radius + 3), GROUND_Y + 7, center.Z + math.sin(toPlaza) * (radius + 3))
	local anchor = part({ Name = "ArenaSign", Size = Vector3.new(1, 1, 1), CFrame = CFrame.new(signPos), Transparency = 1, CanCollide = false, CanQuery = false, Parent = folder })
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromScale(14, 3.6)
	board.MaxDistance = 160
	board.LightInfluence = 0
	board.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.RichText = true
	label.Text = `<b>⚔️ DUEL ARENA</b>\n<font size="14">Razors & swords only hurt in here · win for XP + 💰</font>`
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 235, 200)
	label.TextStrokeTransparency = 0.3
	label.Parent = board
end

local function buildArenas(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "DuelArenas"
	folder.Parent = parent
	for i, spot in ARENAS do
		buildArena(folder, i, Vector3.new(spot.X, GROUND_Y, spot.Y))
	end
end

------------------------------------------------------------------------------------

function IslandBuilder.build(root: Instance, style: Style?, world: { id: string, order: number }?)
	S = style or WorldStyles.get("gray_plaza")
	COLORS = S.palette
	PLAZA_RADIUS = S.plazaRadius
	worldPrefix = if world and world.order > 1 then `{world.id}/` else ""
	worldOrder = if world then world.order else 1

	local found = ServerStorage:FindFirstChild("LobbyAssets")
	assetFolder = if found and found:IsA("Folder") then found else nil

	local started = os.clock()
	setupLighting()
	buildTerrain()
	local terrainSeconds = os.clock() - started

	buildPlaza(root)
	buildBooths(root)
	buildArrival(root)
	buildPortal(root)
	buildShowcase(root)
	buildLandmarks(root)
	buildFeatures(root)
	buildServerBoard(root)
	buildArenas(root)
	if world then
		SkyLadder.build(root, world :: any, Vector3.new(0, GROUND_Y, -78))
	end

	local obbies = Instance.new("Folder")
	obbies.Name = "Obbies"
	obbies.Parent = root
	buildTurtleIslet(obbies)
	buildSpireIslet(obbies)
	buildSkyRocks(obbies)

	print(string.format(
		"[IslandBuilder] %s built in %.2fs (terrain %.2fs), Blender assets: %s",
		S.id,
		os.clock() - started,
		terrainSeconds,
		assetFolder and "yes" or "no (primitive fallbacks)"
	))
end

-- Exposed for tooling (edit-mode previews) and for anything that needs ground height.
IslandBuilder.surfaceHeight = surfaceHeight

return IslandBuilder
