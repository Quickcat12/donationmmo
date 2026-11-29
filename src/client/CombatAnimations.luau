--!strict
-- Procedural combat animations: keyframed joint rotations layered on top of whatever
-- the character's Animator is playing (walk, idle...), so every weapon gets its own
-- moves without uploading animation assets. Runs locally for every character, so
-- other players' swings play on your screen too (CombatFx tells us when).
--
-- A pose is { [jointName]: {pitch, yaw, roll} } in degrees, applied to the R15 Motor6D
-- of that name (RightShoulder, LeftShoulder, RightElbow, LeftElbow, Waist, Neck, Root,
-- RightHip, LeftHip, RightKnee, LeftKnee).

local RunService = game:GetService("RunService")

local CombatAnimations = {}

type Pose = { [string]: { number } }
type Anim = { duration: number, keys: { { t: number, pose: Pose } } }

local function A(duration: number, keys: { { t: number, pose: Pose } }): Anim
	return { duration = duration, keys = keys }
end

local REST: Pose = {}

-- Right-handed weapon swings. Positive shoulder pitch raises the arm forward.
local ANIMS: { [string]: Anim } = {
	slashRight = A(0.32, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { RightShoulder = { 120, 0, 70 }, Waist = { 0, -35, 0 } } },
		{ t = 0.65, pose = { RightShoulder = { 85, 0, -70 }, Waist = { 0, 40, 0 } } },
		{ t = 1, pose = REST },
	}),
	slashLeft = A(0.32, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { RightShoulder = { 95, 0, -80 }, Waist = { 0, 35, 0 } } },
		{ t = 0.65, pose = { RightShoulder = { 110, 0, 60 }, Waist = { 0, -40, 0 } } },
		{ t = 1, pose = REST },
	}),
	overhead = A(0.45, {
		{ t = 0, pose = REST },
		{ t = 0.4, pose = { RightShoulder = { 175, 0, 0 }, LeftShoulder = { 165, 0, 0 }, Waist = { -15, 0, 0 } } },
		{ t = 0.7, pose = { RightShoulder = { 35, 0, 0 }, LeftShoulder = { 35, 0, 0 }, Waist = { 25, 0, 0 }, RightHip = { -20, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	uppercutSlash = A(0.42, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { RightShoulder = { 10, 0, 25 }, Waist = { 25, 0, 0 }, RightKnee = { -30, 0, 0 }, LeftKnee = { -30, 0, 0 } } },
		{ t = 0.7, pose = { RightShoulder = { 175, 0, 10 }, Waist = { -18, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	stab = A(0.22, {
		{ t = 0, pose = REST },
		{ t = 0.35, pose = { RightShoulder = { 55, 0, 15 }, RightElbow = { 80, 0, 0 }, Waist = { 0, -15, 0 } } },
		{ t = 0.6, pose = { RightShoulder = { 92, 0, 0 }, RightElbow = { 0, 0, 0 }, Waist = { 8, 20, 0 } } },
		{ t = 1, pose = REST },
	}),
	stabLeft = A(0.22, {
		{ t = 0, pose = REST },
		{ t = 0.35, pose = { LeftShoulder = { 55, 0, -15 }, LeftElbow = { 80, 0, 0 }, Waist = { 0, 15, 0 } } },
		{ t = 0.6, pose = { LeftShoulder = { 92, 0, 0 }, LeftElbow = { 0, 0, 0 }, Waist = { 8, -20, 0 } } },
		{ t = 1, pose = REST },
	}),
	backhand = A(0.26, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { RightShoulder = { 90, 0, -85 }, Waist = { 0, 30, 0 } } },
		{ t = 0.7, pose = { RightShoulder = { 90, 0, 70 }, Waist = { 0, -30, 0 } } },
		{ t = 1, pose = REST },
	}),
	spinSlash = A(0.5, {
		{ t = 0, pose = REST },
		{ t = 0.25, pose = { RightShoulder = { 90, 0, 80 }, Root = { 0, 120, 0 } } },
		{ t = 0.6, pose = { RightShoulder = { 90, 0, 80 }, Root = { 0, 300, 0 } } },
		{ t = 1, pose = { Root = { 0, 360, 0 } } },
	}),
	lungeStab = A(0.45, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { RightShoulder = { 40, 0, 20 }, RightElbow = { 90, 0, 0 }, Root = { -10, 0, 0 } } },
		{ t = 0.6, pose = { RightShoulder = { 95, 0, 0 }, Root = { 25, 0, 0 }, RightHip = { 40, 0, 0 }, LeftHip = { -30, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	wideRight = A(0.34, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { RightShoulder = { 90, 0, 100 }, Waist = { 0, -50, 0 } } },
		{ t = 0.7, pose = { RightShoulder = { 90, 0, -70 }, Waist = { 0, 50, 0 } } },
		{ t = 1, pose = REST },
	}),
	wideLeft = A(0.34, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { RightShoulder = { 90, 0, -80 }, Waist = { 0, 50, 0 } } },
		{ t = 0.7, pose = { RightShoulder = { 90, 0, 100 }, Waist = { 0, -50, 0 } } },
		{ t = 1, pose = REST },
	}),
	whipRight = A(0.36, {
		{ t = 0, pose = REST },
		{ t = 0.25, pose = { RightShoulder = { 150, 0, 90 }, LeftShoulder = { 40, 0, -30 }, Waist = { 0, -45, 0 } } },
		{ t = 0.6, pose = { RightShoulder = { 70, 0, -90 }, Waist = { 0, 55, 0 } } },
		{ t = 1, pose = REST },
	}),
	whipLeft = A(0.36, {
		{ t = 0, pose = REST },
		{ t = 0.25, pose = { RightShoulder = { 70, 0, -95 }, Waist = { 0, 50, 0 } } },
		{ t = 0.6, pose = { RightShoulder = { 150, 0, 90 }, LeftShoulder = { 40, 0, -30 }, Waist = { 0, -50, 0 } } },
		{ t = 1, pose = REST },
	}),
	whipOverhead = A(0.42, {
		{ t = 0, pose = REST },
		{ t = 0.35, pose = { RightShoulder = { 185, 0, 0 }, Waist = { -20, 0, 0 }, Neck = { -15, 0, 0 } } },
		{ t = 0.65, pose = { RightShoulder = { 20, 0, 0 }, Waist = { 30, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	whipSpin = A(0.6, {
		{ t = 0, pose = REST },
		{ t = 0.2, pose = { RightShoulder = { 95, 0, 95 }, LeftShoulder = { 95, 0, -95 }, Root = { 0, 90, 0 } } },
		{ t = 0.55, pose = { RightShoulder = { 95, 0, 95 }, LeftShoulder = { 95, 0, -95 }, Root = { 0, 400, 0 } } },
		{ t = 1, pose = { Root = { 0, 720, 0 } } },
	}),
	whipLash = A(0.5, {
		{ t = 0, pose = REST },
		{ t = 0.4, pose = { RightShoulder = { 160, 0, 30 }, Waist = { -10, -40, 0 }, Root = { -8, 0, 0 } } },
		{ t = 0.65, pose = { RightShoulder = { 85, 0, -10 }, Waist = { 20, 30, 0 }, Root = { 12, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	jabLeft = A(0.18, {
		{ t = 0, pose = REST },
		{ t = 0.45, pose = { LeftShoulder = { 92, 0, 5 }, LeftElbow = { 0, 0, 0 }, Waist = { 0, -25, 0 } } },
		{ t = 1, pose = REST },
	}),
	jabRight = A(0.18, {
		{ t = 0, pose = REST },
		{ t = 0.45, pose = { RightShoulder = { 92, 0, -5 }, RightElbow = { 0, 0, 0 }, Waist = { 0, 25, 0 } } },
		{ t = 1, pose = REST },
	}),
	hookLeft = A(0.24, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { LeftShoulder = { 80, 0, -80 }, LeftElbow = { 70, 0, 0 }, Waist = { 0, 35, 0 } } },
		{ t = 0.65, pose = { LeftShoulder = { 90, 0, 40 }, LeftElbow = { 60, 0, 0 }, Waist = { 0, -40, 0 } } },
		{ t = 1, pose = REST },
	}),
	hookRight = A(0.24, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { RightShoulder = { 80, 0, 80 }, RightElbow = { 70, 0, 0 }, Waist = { 0, -35, 0 } } },
		{ t = 0.65, pose = { RightShoulder = { 90, 0, -40 }, RightElbow = { 60, 0, 0 }, Waist = { 0, 40, 0 } } },
		{ t = 1, pose = REST },
	}),
	pulseBlast = A(0.5, {
		{ t = 0, pose = REST },
		{ t = 0.4, pose = { RightShoulder = { 60, 0, 30 }, LeftShoulder = { 60, 0, -30 }, RightElbow = { 90, 0, 0 }, LeftElbow = { 90, 0, 0 }, Root = { -10, 0, 0 } } },
		{ t = 0.6, pose = { RightShoulder = { 92, 0, 0 }, LeftShoulder = { 92, 0, 0 }, Root = { 15, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	uppercut = A(0.42, {
		{ t = 0, pose = REST },
		{ t = 0.35, pose = { RightShoulder = { 20, 0, 10 }, RightElbow = { 100, 0, 0 }, RightKnee = { -40, 0, 0 }, LeftKnee = { -40, 0, 0 }, Waist = { 20, 0, 0 } } },
		{ t = 0.65, pose = { RightShoulder = { 175, 0, 0 }, RightElbow = { 20, 0, 0 }, Waist = { -20, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	shoot = A(0.2, {
		{ t = 0, pose = { RightShoulder = { 90, 0, 0 } } },
		{ t = 0.3, pose = { RightShoulder = { 105, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	shootHeavy = A(0.35, {
		{ t = 0, pose = { RightShoulder = { 90, 0, 0 }, LeftShoulder = { 85, 0, 30 } } },
		{ t = 0.3, pose = { RightShoulder = { 115, 0, 0 }, LeftShoulder = { 105, 0, 30 }, Root = { -8, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	chargeShot = A(0.6, {
		{ t = 0, pose = REST },
		{ t = 0.55, pose = { RightShoulder = { 90, 0, 0 }, LeftShoulder = { 88, 0, 30 }, Root = { 6, 0, 0 } } },
		{ t = 0.7, pose = { RightShoulder = { 125, 0, 0 }, LeftShoulder = { 115, 0, 30 }, Root = { -14, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	dash = A(0.22, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { Root = { 25, 0, 0 }, RightShoulder = { -45, 0, 0 }, LeftShoulder = { -45, 0, 0 } } },
		{ t = 1, pose = REST },
	}),
	dashSide = A(0.22, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { Root = { 0, 0, 25 }, RightShoulder = { 0, 0, 40 }, LeftShoulder = { 0, 0, -40 } } },
		{ t = 1, pose = REST },
	}),
	airFlip = A(0.4, {
		{ t = 0, pose = REST },
		{ t = 0.5, pose = { Root = { 180, 0, 0 }, RightKnee = { -80, 0, 0 }, LeftKnee = { -80, 0, 0 }, RightHip = { 60, 0, 0 }, LeftHip = { 60, 0, 0 } } },
		{ t = 1, pose = { Root = { 360, 0, 0 } } },
	}),
	stagger = A(0.3, {
		{ t = 0, pose = REST },
		{ t = 0.3, pose = { Waist = { -20, 0, 0 }, Neck = { -25, 0, 0 }, RightShoulder = { 30, 0, 30 }, LeftShoulder = { 30, 0, -30 } } },
		{ t = 1, pose = REST },
	}),
}

local BLOCK_POSE: Pose = { RightShoulder = { 95, 0, -55 }, LeftShoulder = { 95, 0, 55 }, RightElbow = { 60, 0, 0 }, LeftElbow = { 60, 0, 0 }, Waist = { 8, 0, 0 } }

type Playing = { anim: Anim, start: number }
type CharState = { motors: { [string]: Motor6D }, playing: { Playing }, blocking: boolean }

local states: { [Model]: CharState } = {}

local function motorsOf(character: Model): { [string]: Motor6D }
	local map = {}
	for _, d in character:GetDescendants() do
		if d:IsA("Motor6D") then
			map[d.Name] = d
		end
	end
	return map
end

local function stateOf(character: Model): CharState
	local s = states[character]
	if not s then
		s = { motors = motorsOf(character), playing = {}, blocking = false }
		states[character] = s
		character.Destroying:Connect(function()
			states[character] = nil
		end)
	end
	return s
end

local function lerpRot(a: { number }?, b: { number }?, t: number): (number, number, number)
	local ax, ay, az = 0, 0, 0
	local bx, by, bz = 0, 0, 0
	if a then
		ax, ay, az = a[1], a[2], a[3]
	end
	if b then
		bx, by, bz = b[1], b[2], b[3]
	end
	return ax + (bx - ax) * t, ay + (by - ay) * t, az + (bz - az) * t
end

-- Sum of all active animation offsets for one joint at time `now`.
local function sample(anim: Anim, alpha: number, joint: string): (number, number, number)
	local keys = anim.keys
	for i = 1, #keys - 1 do
		local k0, k1 = keys[i], keys[i + 1]
		if alpha >= k0.t and alpha <= k1.t then
			local t = (alpha - k0.t) / math.max(k1.t - k0.t, 1e-3)
			t = t * t * (3 - 2 * t)
			return lerpRot(k0.pose[joint], k1.pose[joint], t)
		end
	end
	return 0, 0, 0
end

local JOINTS = { "RightShoulder", "LeftShoulder", "RightElbow", "LeftElbow", "Waist", "Neck", "Root", "RightHip", "LeftHip", "RightKnee", "LeftKnee" }

function CombatAnimations.play(character: Model?, name: string)
	local anim = character and ANIMS[name]
	if not character or not anim then
		return
	end
	local s = stateOf(character)
	table.insert(s.playing, { anim = anim, start = os.clock() })
end

function CombatAnimations.setBlocking(character: Model?, on: boolean)
	if character then
		stateOf(character).blocking = on
	end
end

function CombatAnimations.duration(name: string): number
	local anim = ANIMS[name]
	return anim and anim.duration or 0.3
end

function CombatAnimations.start()
	-- PreSimulation runs after the Animator has posed the joints this frame, so these
	-- offsets layer on top of walking/idle instead of replacing them.
	RunService.PreSimulation:Connect(function()
		local now = os.clock()
		for character, s in states do
			if not character.Parent then
				states[character] = nil
				continue
			end
			if #s.playing == 0 and not s.blocking then
				continue
			end
			for _, joint in JOINTS do
				local motor = s.motors[joint]
				if not motor then
					continue
				end
				local rx, ry, rz = 0, 0, 0
				if s.blocking then
					local b = BLOCK_POSE[joint]
					if b then
						rx, ry, rz = b[1], b[2], b[3]
					end
				end
				for _, p in s.playing do
					local alpha = (now - p.start) / p.anim.duration
					if alpha <= 1 then
						local x, y, z = sample(p.anim, alpha, joint)
						rx, ry, rz = rx + x, ry + y, rz + z
					end
				end
				if rx ~= 0 or ry ~= 0 or rz ~= 0 then
					motor.Transform = motor.Transform * CFrame.Angles(math.rad(rx), math.rad(ry), math.rad(rz))
				end
			end
			for i = #s.playing, 1, -1 do
				if (now - s.playing[i].start) / s.playing[i].anim.duration > 1 then
					table.remove(s.playing, i)
				end
			end
		end
	end)
end

return CombatAnimations
