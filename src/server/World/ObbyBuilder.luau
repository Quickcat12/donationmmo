--!strict
-- Sky Obbies: three long, shielded courses floating high above the sea, assembled from
-- a library of 30 section types (each with randomised layout, timing and theme), so a
-- course is a fresh combination every day and on every island. Reached through the Obby
-- Gates by the harbor road; the finish pays XP and sends you home.
--
-- Section motion (hammers, sweepers, sliders, pistons, pulsators, lasers...) runs on
-- each client from the server clock (ObbyFxController reads the "Motion" attributes),
-- so it's perfectly smooth and the platforms you stand on carry you. The server keeps
-- the authoritative bits: checkpoints, falling/vanishing tiles, the finish.
--
-- Tuned to the default character (jump ~7 studs high, ~8 across at walk speed): gaps
-- 3-5 studs, rises <= 2.5, landing pads >= 5 wide unless a section says otherwise.

local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local ObbyBuilder = {}

export type Course = {
	id: string,
	name: string,
	difficulty: number, -- 1 easy, 2 medium, 3 hard
	sections: number,
	xp: number,
	start: CFrame?,
	floorY: number?,
}

ObbyBuilder.COURSE_Y = 700

local COURSES: { Course } = {
	{ id = "turtle_islet", name = "Cloudline Dash", difficulty = 1, sections = 9, xp = 150 },
	{ id = "spire_islet", name = "The Gauntlet", difficulty = 2, sections = 13, xp = 320 },
	{ id = "sky_rocks", name = "Stormbreaker", difficulty = 3, sections = 17, xp = 650 },
}
ObbyBuilder.Courses = COURSES

type Ctx = {
	folder: Folder,
	rng: Random,
	difficulty: number,
	intensity: number, -- 0..1, grows with difficulty and world
	palette: { base: Color3, alt: Color3, accent: Color3, material: Enum.Material },
	sectionIndex: number,
}

local MECH = {
	knock = Color3.fromRGB(255, 80, 80),
	bounce = Color3.fromRGB(255, 90, 200),
	speed = Color3.fromRGB(80, 255, 140),
	lily = Color3.fromRGB(120, 200, 110),
	vanish = Color3.fromRGB(160, 220, 255),
	mover = Color3.fromRGB(255, 170, 80),
	laser = Color3.fromRGB(255, 40, 60),
	ice = Color3.fromRGB(190, 235, 255),
	checkpoint = Color3.fromRGB(110, 170, 230),
	wind = Color3.fromRGB(200, 235, 255),
	gravity = Color3.fromRGB(170, 120, 255),
	conveyor = Color3.fromRGB(55, 55, 65),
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

-- A platform whose top surface is at cf.Y, starting at cf and running `depth` forward.
local function pad(ctx: Ctx, cf: CFrame, width: number, depth: number, color: Color3?, material: Enum.Material?): (Part, CFrame)
	-- Neon edge strips on the front and back of every pad: readable landing targets.
	if width >= 2 and depth >= 2 then
		for _, z in { -0.15, -depth + 0.15 } do
			local strip = part({
				Name = "EdgeGlow",
				Size = Vector3.new(width, 0.12, 0.3),
				CFrame = cf * CFrame.new(0, 0.06, z),
				Material = Enum.Material.Neon,
				Color = ctx.palette.accent,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				Parent = ctx.folder,
			})
			strip.CastShadow = false
		end
	end
	local p = part({
		Name = "Pad",
		Size = Vector3.new(width, 1.2, depth),
		CFrame = cf * CFrame.new(0, -0.6, -depth / 2),
		Material = material or ctx.palette.material,
		Color = color or (if ctx.rng:NextNumber() < 0.5 then ctx.palette.base else ctx.palette.alt),
		Parent = ctx.folder,
	})
	return p, cf * CFrame.new(0, 0, -depth)
end

local function gap(ctx: Ctx): number
	return ctx.rng:NextNumber(3, 3.6 + ctx.intensity * 1.4)
end

-- Client-side motion: ObbyFxController moves the part from its BaseCFrame.
local function motion(p: BasePart, kind: string, params: { [string]: any })
	p:SetAttribute("Motion", kind)
	p:SetAttribute("BaseCFrame", p.CFrame)
	for k, v in params do
		p:SetAttribute(k, v)
	end
	CollectionService:AddTag(p, "ObbyMotion")
end

local function knock(p: BasePart, strength: number)
	p:SetAttribute("Knock", strength)
	CollectionService:AddTag(p, "ObbyKnock")
end

local function hazard(p: BasePart)
	CollectionService:AddTag(p, "ObbyHazard")
end

local function carry(p: BasePart)
	CollectionService:AddTag(p, "MovingPlatform")
end

local function period(ctx: Ctx, slow: number, fast: number): number
	return slow + (fast - slow) * ctx.intensity
end

------------------------------------------------------------------------------------
-- The section library. Each takes the walking-level CFrame at the end of the previous
-- section (looking along the course) and returns the same at its own end.
------------------------------------------------------------------------------------

type Section = { name: string, minDifficulty: number, build: (Ctx, CFrame) -> CFrame }
local SECTIONS: { Section } = {}
local function section(name: string, minDifficulty: number, build: (Ctx, CFrame) -> CFrame)
	table.insert(SECTIONS, { name = name, minDifficulty = minDifficulty, build = build })
end

section("Stepping Stones", 1, function(ctx, cf)
	for _ = 1, ctx.rng:NextInteger(5, 7) do
		local lateral = ctx.rng:NextNumber(-2.5, 2.5)
		local _, e = pad(ctx, cf * CFrame.new(lateral, ctx.rng:NextNumber(-0.5, 1), -gap(ctx)), 6, 6)
		cf = e * CFrame.new(-lateral, 0, 0)
	end
	return cf
end)

section("Zigzag", 1, function(ctx, cf)
	local side = 1
	for _ = 1, 6 do
		local _, e = pad(ctx, cf * CFrame.new(side * 5, 0, -gap(ctx) + 2), 6, 6)
		cf = e * CFrame.new(-side * 5, 0, 0)
		side = -side
	end
	return cf
end)

section("Sky Stairs", 1, function(ctx, cf)
	for _ = 1, ctx.rng:NextInteger(5, 7) do
		local _, e = pad(ctx, cf * CFrame.new(0, 2.2, -gap(ctx) + 0.5), 7, 5)
		cf = e
	end
	return cf
end)

section("Sinking Lilies", 1, function(ctx, cf)
	for i = 1, 6 do
		local p, e = pad(ctx, cf * CFrame.new(ctx.rng:NextNumber(-2, 2), 0, -gap(ctx)), 6.5, 6.5, MECH.lily, Enum.Material.LeafyGrass)
		p.Name = "LilyPad"
		local home = p.CFrame
		local sinking = false
		p.Touched:Connect(function(hit)
			if sinking or not (hit.Parent and hit.Parent:FindFirstChildOfClass("Humanoid")) then
				return
			end
			sinking = true
			TweenService:Create(p, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.In), { CFrame = home - Vector3.new(0, 3, 0) }):Play()
			task.delay(2.4, function()
				local up = TweenService:Create(p, TweenInfo.new(0.8), { CFrame = home })
				up:Play()
				up.Completed:Wait()
				sinking = false
			end)
		end)
		cf = e * CFrame.new(0, 0, 0)
		if i == 6 then
			break
		end
	end
	return cf
end)

section("Sliding Platforms", 1, function(ctx, cf)
	for i = 1, 4 do
		local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 7, 7, MECH.mover)
		motion(p, "slide", { Axis = Vector3.new(1, 0, 0), Amplitude = 6 + ctx.intensity * 4, Period = period(ctx, 4.5, 2.6), Phase = i * 0.25 })
		carry(p)
		cf = e
	end
	return cf
end)

section("Pistons", 1, function(ctx, cf)
	for i = 1, 5 do
		local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 6.5, 6.5, MECH.mover)
		motion(p, "slide", { Axis = Vector3.new(0, 1, 0), Amplitude = 2.5, Period = period(ctx, 4, 2.4), Phase = i * 0.33 })
		carry(p)
		cf = e
	end
	return cf
end)

section("Sweeper", 2, function(ctx, cf)
	-- A round arena with a spinning bar you must jump over.
	local d = 30
	local center = cf * CFrame.new(0, 0, -gap(ctx) - d / 2)
	part({ Name = "Disc", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.2, d, d), CFrame = center * CFrame.new(0, -0.6, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = ctx.palette.material, Color = ctx.palette.base, Parent = ctx.folder })
	local bar = part({ Name = "SweeperBar", Size = Vector3.new(d - 2, 1.6, 1.6), CFrame = center * CFrame.new(0, 1.2, 0), Material = Enum.Material.Neon, Color = MECH.knock, Parent = ctx.folder })
	motion(bar, "spin", { Axis = Vector3.new(0, 1, 0), Period = period(ctx, 4.5, 2.2) })
	knock(bar, 55)
	local hub = part({ Name = "Hub", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3, 3, 3), CFrame = center * CFrame.new(0, 1.2, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Metal, Color = ctx.palette.accent, Parent = ctx.folder })
	hub.CanCollide = true
	return center * CFrame.new(0, 0, -d / 2)
end)

section("Hammer Bridge", 2, function(ctx, cf)
	local length = 36
	local _, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 6, length)
	for i = 1, 3 do
		local hinge = cf * CFrame.new(0, 14, -gap(ctx) - i * length / 4)
		local head = part({ Name = "Hammer", Size = Vector3.new(7, 3.2, 3.2), CFrame = hinge * CFrame.new(0, -11, 0), Material = Enum.Material.Metal, Color = MECH.knock, Parent = ctx.folder })
		local arm = part({ Name = "HammerArm", Size = Vector3.new(0.6, 11, 0.6), CFrame = hinge * CFrame.new(0, -5.5, 0), Material = Enum.Material.Metal, Color = Color3.fromRGB(60, 60, 66), CanCollide = false, Parent = ctx.folder })
		for _, p in { head, arm } do
			motion(p, "swing", { Pivot = hinge, Axis = Vector3.new(0, 0, 1), Amplitude = math.rad(70), Period = period(ctx, 3.2, 2), Phase = i * 0.3 })
		end
		knock(head, 60)
	end
	return e
end)

section("Colliders", 2, function(ctx, cf)
	local length = 32
	local _, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 8, length)
	for i = 1, 3 do
		for side = -1, 1, 2 do
			local block = part({ Name = "Collider", Size = Vector3.new(6, 5, 4), CFrame = cf * CFrame.new(side * 7, 2.5, -gap(ctx) - i * length / 4), Material = Enum.Material.Metal, Color = MECH.knock, Parent = ctx.folder })
			motion(block, "slide", { Axis = Vector3.new(-side, 0, 0), Amplitude = 2.6, Period = period(ctx, 3, 1.8), Phase = i * 0.2, Offset = 2.6 })
			knock(block, 45)
		end
	end
	return e
end)

section("Pulsators", 2, function(ctx, cf)
	-- Platforms that breathe: big enough to stand on, then barely there.
	for i = 1, 5 do
		local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx) - 1), 8, 8, ctx.palette.accent, Enum.Material.Neon)
		motion(p, "pulse", { MinScale = 0.35, Period = period(ctx, 3.6, 2.2), Phase = i * 0.2 })
		cf = e
	end
	return cf
end)

section("Pulse Pillars", 2, function(ctx, cf)
	local length = 34
	local _, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 12, length)
	for i = 1, 4 do
		local side = if i % 2 == 0 then 1 else -1
		local pillar = part({ Name = "PulsePillar", Shape = Enum.PartType.Cylinder, Size = Vector3.new(8, 4, 4), CFrame = cf * CFrame.new(side * 3, 4, -gap(ctx) - i * length / 5) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Neon, Color = MECH.knock, Parent = ctx.folder })
		motion(pillar, "pulse", { MinScale = 0.5, Period = period(ctx, 2.6, 1.6), Phase = i * 0.25, Radial = true })
		knock(pillar, 50)
	end
	return e
end)

section("Speed Lane", 1, function(ctx, cf)
	local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 8, 24)
	local boost = part({ Name = "SpeedPad", Size = Vector3.new(6, 0.3, 4), CFrame = p.CFrame * CFrame.new(0, 0.75, p.Size.Z / 2 - 3), Material = Enum.Material.Neon, Color = MECH.speed, Parent = ctx.folder })
	boost:SetAttribute("Speed", 46)
	CollectionService:AddTag(boost, "SpeedPad")
	-- A long gap only a boosted runner clears.
	local _, e2 = pad(ctx, e * CFrame.new(0, 0, -12), 8, 10)
	return e2
end)

section("Treadmill", 1, function(ctx, cf)
	local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 7, 34, MECH.conveyor, Enum.Material.DiamondPlate)
	p.AssemblyLinearVelocity = p.CFrame.LookVector * (8 + ctx.intensity * 4) -- runs back at you
	return e
end)

section("Side Conveyor", 2, function(ctx, cf)
	local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 9, 30, MECH.conveyor, Enum.Material.DiamondPlate)
	p.AssemblyLinearVelocity = p.CFrame.RightVector * (6 + ctx.intensity * 4) * (if ctx.rng:NextNumber() < 0.5 then 1 else -1)
	return e
end)

section("Bounce Climb", 1, function(ctx, cf)
	local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 8, 8)
	local b = part({ Name = "BouncePad", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 4.5, 4.5), CFrame = p.CFrame * CFrame.new(0, 0.85, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Neon, Color = MECH.bounce, Parent = ctx.folder })
	b:SetAttribute("Launch", 82)
	CollectionService:AddTag(b, "BouncePad")
	local _, e2 = pad(ctx, e * CFrame.new(0, 13, -1.5), 8, 8)
	return e2
end)

section("Crosswind", 2, function(ctx, cf)
	local start = cf
	for _ = 1, 4 do
		local _, e = pad(ctx, cf * CFrame.new(-1.5, 0, -gap(ctx)), 7, 7)
		cf = e * CFrame.new(1.5, 0, 0)
	end
	local mid = start:Lerp(cf, 0.5)
	local zone = part({ Name = "WindZone", Size = Vector3.new(40, 20, (cf.Position - start.Position).Magnitude), CFrame = mid * CFrame.new(0, 6, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = ctx.folder })
	zone:SetAttribute("Push", mid.RightVector * (12 + ctx.intensity * 8))
	CollectionService:AddTag(zone, "WindZone")
	return cf
end)

section("Vanishing Glass", 2, function(ctx, cf)
	for _ = 1, 6 do
		local p, e = pad(ctx, cf * CFrame.new(ctx.rng:NextNumber(-2, 2), 0, -gap(ctx)), 6, 6, MECH.vanish, Enum.Material.Glass)
		p.Transparency = 0.15
		local busy = false
		p.Touched:Connect(function(hit)
			if busy or not (hit.Parent and hit.Parent:FindFirstChildOfClass("Humanoid")) then
				return
			end
			busy = true
			TweenService:Create(p, TweenInfo.new(0.6), { Transparency = 0.85 }):Play()
			task.delay(0.6, function()
				p.CanCollide = false
				task.wait(2.5)
				p.CanCollide = true
				p.Transparency = 0.15
				busy = false
			end)
		end)
		cf = e
	end
	return cf
end)

section("Falling Tiles", 2, function(ctx, cf)
	for row = 1, 4 do
		for col = -1, 1 do
			local p = part({ Name = "FallingTile", Size = Vector3.new(4.6, 1, 4.6), CFrame = cf * CFrame.new(col * 5, -0.5, -gap(ctx) * 0.5 - row * 5), Material = ctx.palette.material, Color = ctx.palette.alt, Parent = ctx.folder })
			local home = p.CFrame
			local busy = false
			p.Touched:Connect(function(hit)
				if busy or not (hit.Parent and hit.Parent:FindFirstChildOfClass("Humanoid")) then
					return
				end
				busy = true
				task.wait(0.35)
				TweenService:Create(p, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = home - Vector3.new(0, 30, 0), Transparency = 1 }):Play()
				task.wait(3)
				p.CFrame = home
				p.Transparency = 0
				busy = false
			end)
		end
	end
	return cf * CFrame.new(0, 0, -gap(ctx) * 0.5 - 22.5)
end)

section("Laser Gates", 2, function(ctx, cf)
	local length = 36
	local _, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 8, length)
	for i = 1, 4 do
		local beam = part({ Name = "Laser", Size = Vector3.new(8, 0.4, 0.4), CFrame = cf * CFrame.new(0, 1.2 + (i % 2) * 2.4, -gap(ctx) - i * length / 5), Material = Enum.Material.Neon, Color = MECH.laser, CanCollide = false, Parent = ctx.folder })
		motion(beam, "blink", { Period = period(ctx, 3, 2), Phase = i * 0.25, Duty = 0.5 })
		hazard(beam)
		for side = -1, 1, 2 do
			part({ Name = "Emitter", Size = Vector3.new(0.8, 6, 0.8), CFrame = cf * CFrame.new(side * 4.4, 3, -gap(ctx) - i * length / 5), Material = Enum.Material.Metal, Color = Color3.fromRGB(50, 50, 56), Parent = ctx.folder })
		end
	end
	return e
end)

section("Spinning Discs", 2, function(ctx, cf)
	for i = 1, 3 do
		local d = 14
		local center = cf * CFrame.new(0, 0, -gap(ctx) - d / 2)
		local disc = part({ Name = "SpinDisc", Size = Vector3.new(d, 1.2, d), CFrame = center * CFrame.new(0, -0.6, 0), Material = ctx.palette.material, Color = if i % 2 == 0 then ctx.palette.base else MECH.mover, Parent = ctx.folder })
		motion(disc, "spin", { Axis = Vector3.new(0, 1, 0), Period = period(ctx, 7, 4) * (if i % 2 == 0 then -1 else 1) })
		carry(disc)
		cf = center * CFrame.new(0, 0, -d / 2)
	end
	return cf
end)

section("Tightrope", 2, function(ctx, cf)
	local length = 30
	local beam, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 1.4, length, ctx.palette.accent, Enum.Material.Metal)
	beam.Name = "Tightrope"
	return e
end)

section("Ice Slide", 2, function(ctx, cf)
	local length = 34
	local drop = 10
	local slope = math.atan2(drop, length)
	-- Tilted so its far end is lower (a positive X rotation would tip the front up).
	local ramp = part({ Name = "IceSlide", Size = Vector3.new(8, 1, math.sqrt(length ^ 2 + drop ^ 2)), CFrame = cf * CFrame.new(0, -drop / 2 - 0.5, -gap(ctx) - length / 2) * CFrame.Angles(-slope, 0, 0), Material = Enum.Material.Ice, Color = MECH.ice, Parent = ctx.folder })
	ramp.CustomPhysicalProperties = PhysicalProperties.new(0.9, 0, 0.3, 100, 1)
	local _, e = pad(ctx, cf * CFrame.new(0, -drop, -gap(ctx) - length - 6), 8, 8)
	return e
end)

section("Low Gravity", 3, function(ctx, cf)
	local start = cf
	for i = 1, 4 do
		local _, e = pad(ctx, cf * CFrame.new(ctx.rng:NextNumber(-3, 3), 4, -9), 6, 6, MECH.gravity, Enum.Material.Neon)
		cf = e
		if i == 4 then
			break
		end
	end
	local mid = start:Lerp(cf, 0.5)
	local zone = part({ Name = "GravityZone", Size = Vector3.new(30, 40, (cf.Position - start.Position).Magnitude + 10), CFrame = mid * CFrame.new(0, 8, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = ctx.folder })
	zone:SetAttribute("Gravity", 0.45)
	CollectionService:AddTag(zone, "GravityZone")
	return cf
end)

section("Trampoline Chain", 3, function(ctx, cf)
	for _ = 1, 4 do
		local center = cf * CFrame.new(0, 0, -9)
		local b = part({ Name = "Trampoline", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 6, 6), CFrame = center * CFrame.new(0, -0.3, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Neon, Color = MECH.bounce, Parent = ctx.folder })
		b:SetAttribute("Launch", 62)
		CollectionService:AddTag(b, "BouncePad")
		cf = center * CFrame.new(0, 0, -3)
	end
	local _, e = pad(ctx, cf * CFrame.new(0, 0, -6), 8, 8)
	return e
end)

section("Crusher Hall", 3, function(ctx, cf)
	local length = 34
	local _, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 8, length)
	for i = 1, 3 do
		local block = part({ Name = "Crusher", Size = Vector3.new(8, 6, 6), CFrame = cf * CFrame.new(0, 9, -gap(ctx) - i * length / 4), Material = Enum.Material.Metal, Color = MECH.knock, Parent = ctx.folder })
		motion(block, "slam", { Axis = Vector3.new(0, -1, 0), Amplitude = 6, Period = period(ctx, 3.4, 2.2), Phase = i * 0.33 })
		hazard(block)
	end
	return e
end)

section("Launch Pad Wall", 2, function(ctx, cf)
	local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 9, 12)
	local jp = part({ Name = "JumpPad", Size = Vector3.new(6, 0.3, 5), CFrame = p.CFrame * CFrame.new(0, 0.75, -2), Material = Enum.Material.Neon, Color = MECH.speed, Parent = ctx.folder })
	jp:SetAttribute("Launch", 75)
	CollectionService:AddTag(jp, "BouncePad")
	part({ Name = "Wall", Size = Vector3.new(9, 10, 2), CFrame = e * CFrame.new(0, 5, -2), Material = ctx.palette.material, Color = ctx.palette.alt, Parent = ctx.folder })
	local _, e2 = pad(ctx, e * CFrame.new(0, 0, -6), 9, 10)
	return e2
end)

section("Pendulum Rafts", 3, function(ctx, cf)
	for i = 1, 4 do
		local raftCenter = cf * CFrame.new(0, 0, -gap(ctx) - 3.5)
		local hinge = raftCenter * CFrame.new(0, 18, 0)
		local raft = part({ Name = "PendulumRaft", Size = Vector3.new(7, 1.2, 7), CFrame = raftCenter * CFrame.new(0, -0.6, 0), Material = ctx.palette.material, Color = MECH.mover, Parent = ctx.folder })
		motion(raft, "swing", { Pivot = hinge, Axis = Vector3.new(0, 0, 1), Amplitude = math.rad(22), Period = period(ctx, 4, 2.8), Phase = i * 0.5 })
		carry(raft)
		cf = raftCenter * CFrame.new(0, 0, -3.5)
	end
	return cf
end)

section("Spiral Tower", 3, function(ctx, cf)
	local center = cf * CFrame.new(0, 0, -gap(ctx) - 12)
	part({ Name = "TowerCore", Shape = Enum.PartType.Cylinder, Size = Vector3.new(26, 8, 8), CFrame = center * CFrame.new(0, 11, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = ctx.palette.material, Color = ctx.palette.accent, Parent = ctx.folder })
	local last = center
	for k = 0, 9 do
		local a = math.rad(180 + k * 36)
		local p = center * CFrame.new(math.cos(a) * 8.5, k * 2.2, math.sin(a) * 8.5)
		part({ Name = "SpiralStep", Size = Vector3.new(5.5, 1, 5.5), CFrame = p * CFrame.new(0, -0.5, 0), Material = ctx.palette.material, Color = ctx.palette.base, Parent = ctx.folder })
		last = p
	end
	return CFrame.new(last.Position) * (cf - cf.Position) * CFrame.new(0, 0, -2)
end)

section("Booster Rings", 2, function(ctx, cf)
	local p, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 8, 8)
	local ring = part({ Name = "BoostRing", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 9, 9), CFrame = e * CFrame.new(0, 4, -1) * CFrame.Angles(0, math.rad(90), 0), Material = Enum.Material.Neon, Color = MECH.speed, Transparency = 0.4, CanCollide = false, Parent = ctx.folder })
	ring:SetAttribute("Boost", e.LookVector * 85 + Vector3.new(0, 30, 0))
	CollectionService:AddTag(ring, "BoostRing")
	local _ = p
	local _, e2 = pad(ctx, e * CFrame.new(0, 2, -34), 10, 10)
	return e2
end)

section("Narrow Beams", 2, function(ctx, cf)
	for i = 1, 4 do
		local w = if i % 2 == 0 then 2 else 2.4
		local lateral = (if i % 2 == 0 then 1 else -1) * 3
		local _, e = pad(ctx, cf * CFrame.new(lateral, 0, -gap(ctx) + 1), w, 10, ctx.palette.accent, Enum.Material.Metal)
		cf = e * CFrame.new(-lateral, 0, 0)
	end
	return cf
end)

section("Orbit Platforms", 3, function(ctx, cf)
	local d = 22
	local center = cf * CFrame.new(0, 0, -gap(ctx) - d / 2)
	part({ Name = "OrbitCore", Shape = Enum.PartType.Ball, Size = Vector3.new(5, 5, 5), CFrame = center * CFrame.new(0, -2, 0), Material = Enum.Material.Neon, Color = ctx.palette.accent, Parent = ctx.folder })
	for k = 0, 2 do
		local p = part({ Name = "OrbitPad", Size = Vector3.new(6, 1.2, 6), CFrame = center * CFrame.new(d / 2 - 3, -0.6, 0), Material = ctx.palette.material, Color = MECH.mover, Parent = ctx.folder })
		motion(p, "orbit", { Center = center, Radius = d / 2 - 3, Period = period(ctx, 8, 5), Phase = k / 3 })
		carry(p)
	end
	return center * CFrame.new(0, 0, -d / 2)
end)

section("Rest Stop", 1, function(ctx, cf)
	local _, e = pad(ctx, cf * CFrame.new(0, 0, -gap(ctx)), 12, 12, ctx.palette.alt)
	return e
end)

------------------------------------------------------------------------------------
-- Course assembly
------------------------------------------------------------------------------------

local function shieldWalls(ctx: Ctx, from: CFrame, to: CFrame)
	local a, b = from.Position, to.Position
	local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local len = flat.Magnitude
	if len < 1 then
		return
	end
	local mid = (a + b) / 2
	local look = CFrame.lookAt(Vector3.new(mid.X, 0, mid.Z), Vector3.new(b.X, 0, b.Z))
	local low = math.min(a.Y, b.Y) - 14
	local high = math.max(a.Y, b.Y) + 32
	for side = -1, 1, 2 do
		local wall = part({
			Name = "ObbyShield",
			Size = Vector3.new(0.6, high - low, len + 1),
			CFrame = (look - look.Position) + Vector3.new(mid.X, (low + high) / 2, mid.Z) + look.RightVector * side * 17,
			Material = Enum.Material.ForceField,
			Color = ctx.palette.accent,
			Transparency = 0.55,
			CastShadow = false,
			Parent = ctx.folder,
		})
		wall.CFrame = CFrame.lookAt(wall.Position, wall.Position + look.LookVector)
	end
end

local function checkpoint(ctx: Ctx, cf: CFrame): CFrame
	local p, e = pad(ctx, cf * CFrame.new(0, 0, -3.5), 10, 10, MECH.checkpoint, Enum.Material.SmoothPlastic)
	p.Name = "Checkpoint"
	CollectionService:AddTag(p, "ObbyCheckpoint")
	local ring = part({ Name = "CheckpointRing", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.1, 8, 8), CFrame = p.CFrame * CFrame.new(0, 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Neon, Color = Color3.fromRGB(190, 230, 255), CanCollide = false, Parent = ctx.folder })
	ring.CastShadow = false
	return e
end

local function sign(parent: Instance, cf: CFrame, text: string, color: Color3)
	local anchor = part({ Name = "Sign", Size = Vector3.new(1, 1, 1), CFrame = cf, Transparency = 1, CanCollide = false, CanQuery = false, Parent = parent })
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromScale(11, 2.8)
	board.MaxDistance = 200
	board.LightInfluence = 0
	board.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.RichText = true
	label.Text = text
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.3
	label.Parent = board
end

-- A small "today's best" board; ObbyService rewrites every board for a course.
local function recordBoard(parent: Instance, cf: CFrame, courseId: string)
	local anchor = part({ Name = "RecordBoard", Size = Vector3.new(1, 1, 1), CFrame = cf, Transparency = 1, CanCollide = false, CanQuery = false, Parent = parent })
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromScale(8, 1.2)
	board.MaxDistance = 120
	board.LightInfluence = 0
	board.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 0.35
	label.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
	label.Text = "⏱ Today's best: nobody yet - be first!"
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 230, 150)
	label.Parent = board
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = label
	label:SetAttribute("CourseId", courseId)
	CollectionService:AddTag(label, "ObbyRecordLabel")
end

function ObbyBuilder.xpFor(course: Course, worldOrder: number): number
	return math.floor(course.xp * (1 + 0.35 * (worldOrder - 1)) / 10 + 0.5) * 10
end

-- Each course has its own bold look (on top of the island's accent colour).
local COURSE_LOOKS = {
	{ base = Color3.fromRGB(235, 245, 250), alt = Color3.fromRGB(120, 220, 235), accent = Color3.fromRGB(80, 255, 220), material = Enum.Material.SmoothPlastic },
	{ base = Color3.fromRGB(60, 62, 72), alt = Color3.fromRGB(255, 170, 60), accent = Color3.fromRGB(255, 200, 80), material = Enum.Material.DiamondPlate },
	{ base = Color3.fromRGB(30, 28, 36), alt = Color3.fromRGB(200, 40, 70), accent = Color3.fromRGB(255, 60, 110), material = Enum.Material.Basalt },
}

local function buildCourse(root: Instance, course: Course, index: number, worldOrder: number, islandPalette: { base: Color3, alt: Color3, accent: Color3, material: Enum.Material }, day: number)
	local look = COURSE_LOOKS[index + 1] or COURSE_LOOKS[1]
	local palette = {
		base = look.base,
		alt = look.alt:Lerp(islandPalette.accent, 0.25),
		accent = look.accent,
		material = look.material,
	}
	local folder = Instance.new("Folder")
	folder.Name = `Obby_{course.id}`
	folder.Parent = root
	local rng = Random.new(day * 7919 + worldOrder * 104729 + index * 31)
	local ctx: Ctx = {
		folder = folder,
		rng = rng,
		difficulty = course.difficulty,
		intensity = math.clamp((course.difficulty - 1) * 0.35 + (worldOrder - 1) * 0.04, 0, 1),
		palette = palette,
		sectionIndex = 0,
	}
	-- Courses run away from the island, side by side, high in the sky.
	local origin = CFrame.new(-420 + index * 420, ObbyBuilder.COURSE_Y, 760) * CFrame.Angles(0, math.rad(180), 0)
	course.start = origin * CFrame.new(0, 3, 4)
	course.floorY = ObbyBuilder.COURSE_Y

	local _, cf = pad(ctx, origin * CFrame.new(0, 0, 8), 16, 16, palette.alt)
	sign(folder, origin * CFrame.new(0, 16, 6), `<b>{course.name}</b>\n<font size="16">{({ "Easy", "Medium", "Hard" })[course.difficulty]} · +{ObbyBuilder.xpFor(course, worldOrder)} XP · new layout daily</font>`, palette.accent:Lerp(Color3.new(1, 1, 1), 0.4))
	recordBoard(folder, origin * CFrame.new(-7, 3.5, 2), course.id)
	local eligible = {}
	for _, s in SECTIONS do
		if s.minDifficulty <= course.difficulty then
			table.insert(eligible, s)
		end
	end
	local sections = course.sections + math.floor((worldOrder - 1) / 2)
	local lastName = ""
	local lowest = cf.Position.Y
	for i = 1, sections do
		local s: Section
		repeat
			s = eligible[rng:NextInteger(1, #eligible)]
		until s.name ~= lastName or #eligible < 2
		lastName = s.name
		ctx.sectionIndex = i
		local before = cf
		cf = s.build(ctx, cf)
		-- Gentle turns, but never more than 30 degrees off the course's heading so the
		-- three courses never wander into each other.
		if rng:NextNumber() < 0.3 then
			cf = cf * CFrame.Angles(0, math.rad(rng:NextNumber(-25, 25)), 0)
			local facing = cf.LookVector
			local heading = math.deg(math.atan2(facing.X, facing.Z))
			if math.abs(heading) > 30 then
				cf = CFrame.new(cf.Position) * CFrame.Angles(0, math.rad(180 + math.clamp(heading, -30, 30)), 0)
				cf = CFrame.lookAt(cf.Position, cf.Position + Vector3.new(math.sin(math.rad(math.clamp(heading, -30, 30))), 0, math.cos(math.rad(math.clamp(heading, -30, 30)))))
			end
		end
		shieldWalls(ctx, before, cf)
		lowest = math.min(lowest, cf.Position.Y)
		if i % 3 == 0 and i < sections then
			local cpBefore = cf
			cf = checkpoint(ctx, cf)
			shieldWalls(ctx, cpBefore, cf)
		end
	end
	-- Finish platform.
	local finishCf = cf * CFrame.new(0, 0, -4)
	local _, e = pad(ctx, finishCf, 14, 14, palette.alt)
	local finish = part({
		Name = "FinishPad",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 10, 10),
		CFrame = finishCf * CFrame.new(0, 0.2, -7) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(110, 230, 150),
		Parent = folder,
	})
	finish:SetAttribute("XpReward", ObbyBuilder.xpFor(course, worldOrder))
	finish:SetAttribute("CourseId", course.id)
	finish:SetAttribute("SendHome", true)
	CollectionService:AddTag(finish, "ObbyFinish")
	sign(folder, finishCf * CFrame.new(0, 9, -7), `<b>FINISH</b>\n<font size="16">+{ObbyBuilder.xpFor(course, worldOrder)} XP · back to the island</font>`, Color3.fromRGB(170, 255, 200))
	local _ = e
	-- A soft cloud deck under the course so it floats above weather, not empty blue.
	for i = 1, 28 do
		local t = i / 28
		local p = origin.Position:Lerp(cf.Position, t) + Vector3.new(rng:NextNumber(-60, 60), rng:NextNumber(-40, -22), rng:NextNumber(-30, 30))
		local puff = part({
			Name = "Cloud",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * rng:NextNumber(18, 34),
			CFrame = CFrame.new(p),
			Material = Enum.Material.SmoothPlastic,
			Color = Color3.fromRGB(250, 250, 255),
			Transparency = 0.25,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
			Parent = folder,
		})
		local _ = puff
	end
	-- Fall too far and you're returned to your last checkpoint (or the start).
	local void = part({
		Name = "ObbyVoid",
		Size = Vector3.new(400, 2, 1800),
		CFrame = CFrame.new(origin.Position.X, lowest - 45, origin.Position.Z + 800),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = folder,
	})
	void:SetAttribute("CourseId", course.id)
	void:SetAttribute("StartCFrame", course.start)
	CollectionService:AddTag(void, "ObbyVoid")
end

-- Gates on the island: step on one to fly up to its course.
local function buildGate(parent: Instance, course: Course, at: CFrame, palette: { accent: Color3 })
	local gate = Instance.new("Model")
	gate.Name = `ObbyGate_{course.id}`
	gate.Parent = parent
	local color = ({ Color3.fromRGB(110, 230, 150), Color3.fromRGB(255, 190, 80), Color3.fromRGB(255, 90, 110) })[course.difficulty]
	part({ Name = "GateBase", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 12, 12), CFrame = at * CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Marble, Color = Color3.fromRGB(230, 228, 235), Parent = gate })
	local padPart = part({ Name = "GatePad", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, 9, 9), CFrame = at * CFrame.new(0, 1.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Neon, Color = color, Parent = gate })
	local ring = part({ Name = "GateRing", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.8, 14, 14), CFrame = at * CFrame.new(0, 8.5, 0) * CFrame.Angles(0, math.rad(90), 0), Material = Enum.Material.Neon, Color = color, Transparency = 0.2, CanCollide = false, Parent = gate })
	local swirl = Instance.new("ParticleEmitter")
	swirl.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	swirl.Color = ColorSequence.new(color)
	swirl.LightEmission = 1
	swirl.Size = NumberSequence.new(0.5, 0)
	swirl.Speed = NumberRange.new(2, 5)
	swirl.Rate = 25
	swirl.EmissionDirection = Enum.NormalId.Right
	swirl.Parent = padPart
	local _ = ring
	padPart:SetAttribute("CourseId", course.id)
	CollectionService:AddTag(padPart, "ObbyGate")
	recordBoard(gate, at * CFrame.new(0, 13.5, 0), course.id)
	sign(gate, at * CFrame.new(0, 18, 0), `<b>{course.name}</b>\n<font size="16">Sky Obby · {({ "Easy", "Medium", "Hard" })[course.difficulty]} · step on to fly up</font>`, color)
end

function ObbyBuilder.build(root: Instance, worldOrder: number, palette: { base: Color3, alt: Color3, accent: Color3, material: Enum.Material }, gateSpots: { CFrame })
	local folder = Instance.new("Folder")
	folder.Name = "SkyObbies"
	folder.Parent = root
	local day = os.time() // 86400
	for i, course in COURSES do
		buildCourse(folder, course, i - 1, worldOrder, palette, day)
		if gateSpots[i] then
			buildGate(folder, course, gateSpots[i], palette)
		end
	end
	folder:SetAttribute("SectionTypes", #SECTIONS)
end

function ObbyBuilder.get(id: string): Course?
	for _, c in COURSES do
		if c.id == id then
			return c
		end
	end
	return nil
end

return ObbyBuilder
