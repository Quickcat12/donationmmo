--!strict
-- The Sky Ladder: a preview of every world above this one, floating behind the portal,
-- climbing toward Celestial. Each island is dressed in its own class's look (WorldStyles)
-- and labeled with the level that unlocks it, with a beam of light linking them.
--
-- This is the game's hook made visible. The concept is "climb to richer worlds", but
-- until now a World 1 player had no idea those worlds existed. Now the first thing a
-- new player sees past the fountain is Gold Quarter's colonnade and Celestial's halo
-- hanging in the sky - "that's where I'm going".

local CollectionService = game:GetService("CollectionService")

local Shared = game:GetService("ReplicatedStorage").Shared
local WorldConfig = require(Shared.Config.WorldConfig)
local WorldStyles = require(script.Parent.WorldStyles)

local SkyLadder = {}

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	for key, value in props do
		if key ~= "Parent" then
			(p :: any)[key] = value
		end
	end
	p.Parent = props.Parent
	return p
end

local function disc(parent: Instance, cf: CFrame, height: number, diameter: number, material: Enum.Material, color: Color3): Part
	return part({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height, diameter, diameter),
		CFrame = cf * CFrame.Angles(0, 0, math.rad(90)),
		Material = material,
		Color = color,
		Parent = parent,
	})
end

local ServerStorage = game:GetService("ServerStorage")

-- Jagged floating-rock underside from the Blender rock meshes (falls back to discs).
local function buildUnderside(island: Model, center: Vector3, radius: number, color: Color3, seed: number): boolean
	local folder = ServerStorage:FindFirstChild("LobbyAssets")
	if not folder then
		return false
	end
	local names = { "RockA", "RockB", "RockC" }
	local rng = Random.new(seed)
	local placed = false
	-- A big inverted core plus a ring of smaller chunks: reads as a torn-off mountain top.
	local pieces = {
		{ offset = Vector3.new(0, -radius * 0.45, 0), scale = radius / 6.5, flip = true },
	}
	for i = 1, 7 do
		local a = i / 7 * math.pi * 2 + rng:NextNumber(0, 0.6)
		local r = radius * rng:NextNumber(0.45, 0.8)
		table.insert(pieces, {
			offset = Vector3.new(math.cos(a) * r, -radius * rng:NextNumber(0.15, 0.4), math.sin(a) * r),
			scale = radius / rng:NextNumber(10, 14),
			flip = rng:NextNumber() > 0.4,
		})
	end
	for i, piece in pieces do
		local template = folder:FindFirstChild(names[(i + seed) % 3 + 1])
		if template and template:IsA("Model") then
			local rock = template:Clone()
			rock:ScaleTo(piece.scale)
			local spin = CFrame.Angles(piece.flip and math.pi or 0, rng:NextNumber(0, math.pi * 2), rng:NextNumber(-0.3, 0.3))
			rock:PivotTo(CFrame.new(center + piece.offset) * spin)
			for _, d in rock:GetDescendants() do
				if d:IsA("BasePart") then
					d.Anchored = true
					d.CanCollide = false
					d.CanQuery = false
					d.Color = color
					d.Material = Enum.Material.Slate
				end
			end
			rock.Parent = island
			placed = true
		end
	end
	return placed
end

-- A thin waterfall spilling off the island's edge into the clouds.
local function buildWaterfall(island: Model, center: Vector3, radius: number, angle: number, color: Color3)
	local edge = center + Vector3.new(math.cos(angle) * radius * 0.95, 1, math.sin(angle) * radius * 0.95)
	local fall = part({
		Name = "Waterfall",
		-- Kept short so it stays inside the shield.
		Size = Vector3.new(radius * 0.18, radius * 0.9, 0.6),
		CFrame = CFrame.lookAt(edge - Vector3.new(0, radius * 0.45, 0), center - Vector3.new(0, radius * 0.45, 0)),
		Material = Enum.Material.Glass,
		Color = color,
		Transparency = 0.35,
		Parent = island,
	})
	local mist = Instance.new("ParticleEmitter")
	mist.Texture = "rbxasset://textures/particles/smoke_main.dds"
	mist.Color = ColorSequence.new(Color3.fromRGB(235, 245, 255))
	mist.Transparency = NumberSequence.new(0.6, 1)
	mist.Size = NumberSequence.new(3, 8)
	mist.Lifetime = NumberRange.new(2, 3)
	mist.Rate = 6
	mist.Speed = NumberRange.new(2, 4)
	mist.EmissionDirection = Enum.NormalId.Bottom
	mist.Parent = fall
end

-- Seals an island off: a shimmering force-field dome (solid, so nothing can fly in)
-- plus a cloud bank and drifting fog. These are previews of worlds that live on other
-- servers - the shield and haze say "not here, not yet: go through the portal".
local function sealIsland(island: Model, center: Vector3, radius: number, accent: Color3)
	local dome = part({
		Name = "Shield",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1, 1, 1) * radius * 2.7,
		CFrame = CFrame.new(center + Vector3.new(0, radius * 0.15, 0)),
		Material = Enum.Material.ForceField,
		Color = accent,
		Transparency = 0.15,
		Parent = island,
	})
	dome.CanCollide = true -- a real barrier, e.g. against Jetpack flights
	dome.CastShadow = false

	-- Frosted inner globe: the island is always glimpsed through haze, from any
	-- distance, never seen crisp - it's a preview, not a place.
	local frost = part({
		Name = "Frost",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1, 1, 1) * radius * 2.62,
		CFrame = dome.CFrame,
		Material = Enum.Material.SmoothPlastic,
		Color = Color3.fromRGB(225, 232, 248):Lerp(accent, 0.15),
		Transparency = 0.72,
		Parent = island,
	})
	frost.CastShadow = false

	-- Cloud bank wrapped around the island's base.
	local cloud = part({
		Name = "CloudBank",
		Size = Vector3.new(radius * 2.6, radius * 0.4, radius * 2.6),
		CFrame = CFrame.new(center - Vector3.new(0, radius * 0.35, 0)),
		Transparency = 1,
		Parent = island,
	})
	local puffs = Instance.new("ParticleEmitter")
	puffs.Name = "Clouds"
	puffs.Texture = "rbxasset://textures/particles/smoke_main.dds"
	puffs.Color = ColorSequence.new(Color3.fromRGB(245, 247, 255), Color3.fromRGB(215, 222, 240))
	puffs.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, 0.25),
		NumberSequenceKeypoint.new(0.75, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	puffs.Size = NumberSequence.new(radius * 0.7, radius * 1.1)
	puffs.Lifetime = NumberRange.new(10, 14)
	puffs.Rate = 14
	puffs.Speed = NumberRange.new(0.5, 1.5)
	puffs.SpreadAngle = Vector2.new(180, 20)
	puffs.RotSpeed = NumberRange.new(-6, 6)
	puffs.LockedToPart = true
	puffs.LightEmission = 0.15
	puffs.Parent = cloud

	-- Fog drifting through the island itself, so it's glimpsed rather than seen.
	local veil = part({
		Name = "FogVeil",
		Size = Vector3.new(radius * 2.2, radius * 1.1, radius * 2.2),
		CFrame = CFrame.new(center + Vector3.new(0, radius * 0.25, 0)),
		Transparency = 1,
		Parent = island,
	})
	local fog = Instance.new("ParticleEmitter")
	fog.Name = "Fog"
	fog.Texture = "rbxasset://textures/particles/smoke_main.dds"
	fog.Color = ColorSequence.new(Color3.fromRGB(230, 235, 248))
	fog.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.4, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	fog.Size = NumberSequence.new(radius * 0.5, radius * 0.8)
	fog.Lifetime = NumberRange.new(8, 12)
	fog.Rate = 9
	fog.Speed = NumberRange.new(0.3, 1)
	fog.SpreadAngle = Vector2.new(180, 180)
	fog.LockedToPart = true
	fog.Parent = veil
end

-- One floating island in a higher world's style.
local function buildIsland(parent: Instance, world: WorldConfig.WorldInfo, center: Vector3, radius: number): Model
	local style = WorldStyles.get(world.id)
	local p = style.palette
	local island = Instance.new("Model")
	island.Name = `Sky_{world.id}`

	local rockColor = p.rock or Color3.fromRGB(110, 105, 100)
	if not buildUnderside(island, center, radius, rockColor, world.order * 7) then
		-- Fallback: stacked shrinking discs.
		for i = 0, 4 do
			local r = radius * (1 - i * 0.2)
			disc(island, CFrame.new(center - Vector3.new(0, 3 + i * radius * 0.16, 0)), radius * 0.18, r * 2, Enum.Material.Slate, rockColor)
		end
	end
	if not style.floating or world.order % 2 == 0 then
		buildWaterfall(island, center, radius, world.order * 1.3, Color3.fromRGB(120, 200, 230))
	end
	-- Ground in the class's land shades (all gold for Gold, crystal for Diamond...),
	-- broken into overlapping patches so it reads as terrain, not a coloured plate.
	local land = style.land
	disc(island, CFrame.new(center), 3, radius * 2, Enum.Material.Grass, land[1])
	local patchRng = Random.new(world.order * 31)
	for i = 1, 7 do
		local a = patchRng:NextNumber(0, math.pi * 2)
		local r = radius * patchRng:NextNumber(0.2, 0.7)
		disc(island, CFrame.new(center + Vector3.new(math.cos(a) * r, 0.08 + i * 0.01, math.sin(a) * r)), 3, radius * patchRng:NextNumber(0.35, 0.6),
			Enum.Material.Grass, land[(i % #land) + 1])
	end
	disc(island, CFrame.new(center + Vector3.new(0, 1.7, 0)), 0.6, radius * 1.3, style.paving, style.pavingColor)
	local rim = disc(island, CFrame.new(center + Vector3.new(0, 2.05, 0)), 0.2, radius * 1.34, Enum.Material.Neon, p.accent)
	rim.Transparency = 0.2

	-- A centrepiece and a ring of the world's signature dressing.
	local top = center + Vector3.new(0, 2, 0)
	disc(island, CFrame.new(top + Vector3.new(0, 1.5, 0)), 3, radius * 0.35, style.trimMaterial, p.stoneLight)
	local orb = part({
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(1, 1, 1) * radius * 0.18,
		CFrame = CFrame.new(top + Vector3.new(0, 3.5 + radius * 0.1, 0)),
		Material = Enum.Material.Neon,
		Color = p.accent,
		Parent = island,
	})
	local light = Instance.new("PointLight")
	light.Color = p.accent
	light.Range = radius
	light.Brightness = 2
	light.Parent = orb

	local count = 8
	for i = 0, count - 1 do
		local a = i / count * math.pi * 2
		local at = top + Vector3.new(math.cos(a) * radius * 0.78, 0, math.sin(a) * radius * 0.78)
		if style.decor == "columns" then
			disc(island, CFrame.new(at + Vector3.new(0, radius * 0.18, 0)), radius * 0.36, radius * 0.07, Enum.Material.Marble, p.stoneLight)
			disc(island, CFrame.new(at + Vector3.new(0, radius * 0.37, 0)), radius * 0.03, radius * 0.11, style.trimMaterial, p.stoneDark)
		elseif style.decor == "crystals" then
			part({
				Size = Vector3.new(radius * 0.06, radius * 0.4, radius * 0.06),
				CFrame = CFrame.new(at + Vector3.new(0, radius * 0.18, 0)) * CFrame.Angles(math.rad(10), a, math.rad(12)),
				Material = Enum.Material.Glass,
				Color = p.accent,
				Transparency = 0.2,
				Parent = island,
			})
		elseif style.decor == "orbs" then
			part({
				Shape = Enum.PartType.Ball,
				Size = Vector3.new(1, 1, 1) * radius * 0.08,
				CFrame = CFrame.new(at + Vector3.new(0, radius * 0.2, 0)),
				Material = Enum.Material.Neon,
				Color = p.accent,
				Parent = island,
			})
		else
			-- Palm-like tree: trunk + leafy crown.
			disc(island, CFrame.new(at + Vector3.new(0, radius * 0.12, 0)), radius * 0.24, radius * 0.04, Enum.Material.Wood, p.trunk or Color3.fromRGB(116, 90, 62))
			part({
				Shape = Enum.PartType.Ball,
				Size = Vector3.new(radius * 0.18, radius * 0.08, radius * 0.18),
				CFrame = CFrame.new(at + Vector3.new(0, radius * 0.25, 0)),
				Material = Enum.Material.Grass,
				Color = p.leaf,
				Parent = island,
			})
		end
	end
	-- Mini market stalls in the world's awning colours, so it reads as "a lobby".
	for i = 0, 3 do
		local a = (i + 0.5) / 4 * math.pi * 2
		local at = top + Vector3.new(math.cos(a) * radius * 0.5, 0, math.sin(a) * radius * 0.5)
		local cf = CFrame.lookAt(at, top) * CFrame.new(0, radius * 0.06, 0)
		part({ Size = Vector3.new(radius * 0.14, radius * 0.08, radius * 0.06), CFrame = cf, Material = Enum.Material.SmoothPlastic, Color = p.stoneLight, Parent = island })
		part({ Size = Vector3.new(radius * 0.16, radius * 0.015, radius * 0.12), CFrame = cf * CFrame.new(0, radius * 0.1, 0), Material = Enum.Material.Fabric, Color = p.canvasStripe, Parent = island })
	end

	-- Label: class name and the level that opens it.
	local anchor = part({
		Size = Vector3.new(1, 1, 1),
		Transparency = 1,
		CFrame = CFrame.new(top + Vector3.new(0, radius * 1.55, 0)),
		Parent = island,
	})
	local board = Instance.new("BillboardGui")
	-- Pixel-sized on purpose: these are read from hundreds of studs away.
	board.Size = UDim2.fromOffset(170, 40)
	board.LightInfluence = 0
	board.MaxDistance = 2500
	board.Parent = anchor
	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 0.6)
	title.BackgroundTransparency = 1
	title.Text = `🔒 {string.upper(world.displayName)}`
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.TextColor3 = p.accent
	title.TextStrokeTransparency = 0.3
	title.Parent = board
	local sub = Instance.new("TextLabel")
	sub.Size = UDim2.fromScale(1, 0.4)
	sub.Position = UDim2.fromScale(0, 0.6)
	sub.BackgroundTransparency = 1
	sub.Text = `Reach Lv {world.requiredLevel} · travel by the Portal`
	sub.Font = Enum.Font.GothamBold
	sub.TextScaled = true
	sub.TextColor3 = Color3.fromRGB(240, 240, 245)
	sub.TextStrokeTransparency = 0.3
	sub.Parent = board

	sealIsland(island, center, radius, p.accent)

	island.Parent = parent
	CollectionService:AddTag(island, "SkyLadderIsland")
	return island
end

-- Builds the ladder for every world above `current`, rising from behind `portalPos`.
function SkyLadder.build(parent: Instance, current: WorldConfig.WorldInfo, portalPos: Vector3)
	local folder = Instance.new("Folder")
	folder.Name = "SkyLadder"
	folder.Parent = parent

	local startAttachmentPart = part({ Size = Vector3.new(1, 1, 1), Transparency = 1, CFrame = CFrame.new(portalPos + Vector3.new(0, 22, 0)), Parent = folder })
	local startAttachment = Instance.new("Attachment")
	startAttachment.Parent = startAttachmentPart
	local previous: Attachment = startAttachment

	local step = 0
	for _, world in WorldConfig.Worlds do
		if world.order <= current.order then
			continue
		end
		step += 1
		-- A gentle spiral up and away behind the portal: each class higher and further
		-- than the last, so the climb literally reads bottom-to-top.
		-- Each world is visibly bigger than the one before (x1.22 per step): the
		-- next world looks small and close, the ones beyond loom larger and larger.
		local radius = 24 * 1.22 ^ (step - 1)
		local angle = math.rad(-90 + (step % 2 == 0 and 1 or -1) * (10 + step * 5))
		local distance = 300 + step * 115 + radius * 1.6
		local height = 100 + step * 100 + radius * 0.6
		local center = Vector3.new(math.cos(angle) * distance, height, math.sin(angle) * distance)
		local island = buildIsland(folder, world, center, radius)

		-- Slow bob so the sky feels alive.
		local pivot = island:GetPivot()
		task.spawn(function()
			local t0 = os.clock() + step
			while island.Parent do
				island:PivotTo(pivot + Vector3.new(0, math.sin((os.clock() - t0) * 0.35) * 3, 0))
				task.wait(0.1)
			end
		end)

		-- Beam of light from the last rung to this one.
		local anchorPart = part({ Size = Vector3.new(1, 1, 1), Transparency = 1, CFrame = CFrame.new(center + Vector3.new(0, -radius * 0.4, 0)), Parent = folder })
		local attachment = Instance.new("Attachment")
		attachment.Parent = anchorPart
		local beam = Instance.new("Beam")
		beam.Attachment0 = previous
		beam.Attachment1 = attachment
		beam.Width0 = 7
		beam.Width1 = 7
		beam.FaceCamera = true
		beam.LightEmission = 1
		beam.Brightness = 3
		beam.Transparency = NumberSequence.new(0.25)
		beam.Color = ColorSequence.new(WorldStyles.get(world.id).palette.accent)
		beam.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		beam.TextureMode = Enum.TextureMode.Wrap
		beam.TextureLength = 8
		beam.TextureSpeed = 0.6
		beam.Parent = anchorPart
		previous = attachment
	end
end

return SkyLadder
