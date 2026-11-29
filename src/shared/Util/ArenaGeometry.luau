--!strict
-- Where the Duel Arenas are. Each arena is a curved sand pit that follows the ring of
-- open land between the booths and the beach (an arc of a ring around the island
-- centre), roughly 125 studs long and 72 wide. Shared so server (rules, shields,
-- terrain) and client (the "challenge someone" card) agree on who is inside.

local ArenaGeometry = {}

export type Arena = {
	id: string,
	name: string,
	angle: number, -- centre angle (radians, atan2(z, x))
	span: number, -- angular length (radians)
	rIn: number,
	rOut: number,
	floorY: number, -- top of the sand
}

local GROUND_Y = 5
ArenaGeometry.FloorY = GROUND_Y - 3 -- sunken a few studs: you look down into the pit
ArenaGeometry.Height = 900 -- shields go (practically) forever up

ArenaGeometry.Arenas = {
	{ id = "north", name = "The Ash Pit", angle = math.rad(-90), span = 0.66, rIn = 142, rOut = 214, floorY = GROUND_Y - 3 },
	{ id = "east", name = "The Iron Ring", angle = math.rad(8), span = 0.62, rIn = 142, rOut = 212, floorY = GROUND_Y - 3 },
	{ id = "west", name = "The Proving Ground", angle = math.rad(186), span = 0.62, rIn = 142, rOut = 212, floorY = GROUND_Y - 3 },
} :: { Arena }

local function wrap(a: number): number
	return math.atan2(math.sin(a), math.cos(a))
end

-- Signed distance-ish "how far inside" (positive = inside, studs) on the flat plane.
function ArenaGeometry.inset(arena: Arena, x: number, z: number): number
	local r = math.sqrt(x * x + z * z)
	local da = math.abs(wrap(math.atan2(z, x) - arena.angle))
	local radial = math.min(r - arena.rIn, arena.rOut - r)
	local along = (arena.span / 2 - da) * r
	return math.min(radial, along)
end

function ArenaGeometry.contains(arena: Arena, position: Vector3, margin: number?): boolean
	if position.Y < arena.floorY - 6 or position.Y > arena.floorY + ArenaGeometry.Height then
		return false
	end
	return ArenaGeometry.inset(arena, position.X, position.Z) >= -(margin or 0)
end

function ArenaGeometry.find(position: Vector3, margin: number?): Arena?
	for _, arena in ArenaGeometry.Arenas do
		if ArenaGeometry.contains(arena, position, margin) then
			return arena
		end
	end
	return nil
end

function ArenaGeometry.get(id: string): Arena?
	for _, arena in ArenaGeometry.Arenas do
		if arena.id == id then
			return arena
		end
	end
	return nil
end

-- A point inside the arena at (t along 0..1, s across 0..1).
function ArenaGeometry.point(arena: Arena, t: number, s: number, y: number?): Vector3
	local a = arena.angle - arena.span / 2 + arena.span * t
	local r = arena.rIn + (arena.rOut - arena.rIn) * s
	return Vector3.new(math.cos(a) * r, y or arena.floorY, math.sin(a) * r)
end

-- Where duelists start (each end of the pit) facing each other.
function ArenaGeometry.startSpots(arena: Arena): (CFrame, CFrame)
	local a = ArenaGeometry.point(arena, 0.12, 0.5, arena.floorY + 3)
	local b = ArenaGeometry.point(arena, 0.88, 0.5, arena.floorY + 3)
	return CFrame.lookAt(a, Vector3.new(b.X, a.Y, b.Z)), CFrame.lookAt(b, Vector3.new(a.X, b.Y, a.Z))
end

-- Spectator spot: on the stands outside the outer wall, nearest the given position.
function ArenaGeometry.standsSpot(arena: Arena, near: Vector3): CFrame
	local a = math.atan2(near.Z, near.X)
	local da = math.clamp(wrap(a - arena.angle), -arena.span / 2 * 0.9, arena.span / 2 * 0.9)
	local angle = arena.angle + da
	local r = arena.rOut + 9
	local p = Vector3.new(math.cos(angle) * r, GROUND_Y + 6, math.sin(angle) * r)
	return CFrame.lookAt(p, Vector3.new(0, p.Y, 0))
end

return ArenaGeometry
