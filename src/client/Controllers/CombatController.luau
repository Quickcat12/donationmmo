--!strict
-- Duel combat, client side: input, movement tech and effects. Active only during a
-- duel (DuelController calls setMatch).
--
-- Controls (PC / mobile buttons appear automatically):
--   Attack      M1 / [Attack]   light combo chain; guns fire
--   Heavy       E  / [Heavy]    launcher / charged shot
--   Dash        Q  / [Dash]     smart dash (below)
--   Block       F  / [Block]    hold: big damage reduction, slower
--   Lock-on     T  / [Lock]     face and track your opponent
--   Jump        Space           double jump (triple with Agility 3+)
--   Reload      R               guns
--
-- Smart dash: locked on and pushing toward them -> dash straight at them (stops just
-- short). Pushing away -> back-dash. Pushing sideways -> curve around them. Not locked
-- -> dash the way you're moving (or facing).

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DuelConfig = require(Shared.Config.DuelConfig)
local ItemConfig = require(Shared.Config.ItemConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)

local CombatAnimations = require(script.Parent.Parent.CombatAnimations)

local player = Players.LocalPlayer

local CombatController = {}

local active = false
local opponent: Player? = nil
local stats: DuelConfig.StatLevels = { agility = 0, health = 0, power = 0, defense = 0 }
local locked = false
local blocking = false
local stunnedUntil = 0
local lastDash = -math.huge
local lastLight = -math.huge
local lastHeavy = -math.huge
local comboStep = 0
local jumpsUsed = 0
local reloadingUntil = 0

local actionEvent: RemoteEvent
local sounds: { [string]: Sound } = {}
local lockMarker: BillboardGui? = nil
local connections: { RBXScriptConnection } = {}

local function sound(name: string, id: string, volume: number, speed: number?)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.Parent = SoundService
	sounds[name] = s
end

local function play(name: string, pitch: number?)
	local s = sounds[name]
	if s then
		s.PlaybackSpeed = pitch or s.PlaybackSpeed
		s:Play()
	end
end

local function character(): Model?
	return player.Character
end

local function rootOf(model: Model?): BasePart?
	return model and model:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function humanoid(): Humanoid?
	local c = character()
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function weapon(): ItemConfig.ItemInfo?
	local c = character()
	local tool = c and c:FindFirstChildOfClass("Tool")
	local id = tool and tool:GetAttribute("ItemId")
	local item = type(id) == "string" and ItemConfig.get(id) or nil
	if item and item.kind == "weapon" and item.weaponClass then
		return item
	end
	return nil
end

-- Practice mode: near a Training Dummy with a weapon out, outside a duel.
local practiceDummy: Model? = nil
local practiceBound = false

local function targetRoot(): BasePart?
	if opponent then
		return rootOf(opponent.Character)
	end
	if practiceDummy then
		return practiceDummy:FindFirstChild("HumanoidRootPart") :: BasePart?
	end
	return nil
end

local function canAct(): boolean
	return (active or practiceDummy ~= nil) and os.clock() >= stunnedUntil
end

------------------------------------------------------------------------------------
-- Effects
------------------------------------------------------------------------------------

-- A quick glowing crescent in front of the attacker.
local function slashArc(model: Model?, color: Color3, wide: boolean)
	local root = rootOf(model)
	if not root then
		return
	end
	local count = if wide then 9 else 6
	local spread = if wide then 150 else 100
	for i = 0, count - 1 do
		local a = math.rad(-spread / 2 + spread * i / (count - 1))
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = color
		p.Size = Vector3.new(0.25, 0.25, 1.8)
		p.CFrame = root.CFrame * CFrame.new(math.sin(a) * 4, 0.6 + math.sin(i) * 0.3, -math.cos(a) * 4) * CFrame.Angles(0, -a + math.rad(90), 0)
		p.Transparency = 0.2
		p.Parent = Workspace
		TweenService:Create(p, TweenInfo.new(0.22), { Transparency = 1, Size = Vector3.new(0.05, 0.05, 2.6) }):Play()
		task.delay(0.25, function()
			p:Destroy()
		end)
	end
end

local function damageNumber(at: Vector3, amount: number, color: Color3, blocked: boolean)
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = at + Vector3.new(math.random(-10, 10) / 10, 1.5, 0)
	anchor.Parent = Workspace
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromOffset(110, 44)
	board.AlwaysOnTop = true
	board.LightInfluence = 0
	board.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = if blocked then `🛡️ {amount}` else tostring(amount)
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = if blocked then Color3.fromRGB(170, 200, 255) else color:Lerp(Color3.new(1, 1, 1), 0.3)
	label.TextStrokeTransparency = 0.2
	label.Parent = board
	TweenService:Create(board, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 3, 0) }):Play()
	TweenService:Create(label, TweenInfo.new(0.8), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(0.85, function()
		anchor:Destroy()
	end)
end

local function sparks(at: Vector3, color: Color3, count: number)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Position = at
	p.Parent = Workspace
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(color)
	e.LightEmission = 1
	e.Size = NumberSequence.new(0.7, 0)
	e.Lifetime = NumberRange.new(0.2, 0.45)
	e.Speed = NumberRange.new(12, 24)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rate = 0
	e.Parent = p
	e:Emit(count)
	task.delay(0.6, function()
		p:Destroy()
	end)
end

local function tracer(from: Vector3, to: Vector3, color: Color3, speed: number, heavy: boolean)
	local bolt = Instance.new("Part")
	bolt.Anchored = true
	bolt.CanCollide = false
	bolt.CanQuery = false
	bolt.CanTouch = false
	bolt.Material = Enum.Material.Neon
	bolt.Color = color
	bolt.Size = if heavy then Vector3.new(0.7, 0.7, 4) else Vector3.new(0.3, 0.3, 2.6)
	bolt.CFrame = CFrame.lookAt(from, to)
	bolt.Parent = Workspace
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 8
	light.Brightness = 3
	light.Parent = bolt
	local distance = (to - from).Magnitude
	local tween = TweenService:Create(bolt, TweenInfo.new(distance / speed, Enum.EasingStyle.Linear), { CFrame = CFrame.lookAt(to, to + (to - from).Unit) })
	tween:Play()
	tween.Completed:Connect(function()
		sparks(to, color, 10)
		bolt:Destroy()
	end)
end

local function cameraShake(intensity: number)
	local camera = Workspace.CurrentCamera
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - t0
		if t > 0.25 then
			conn:Disconnect()
			return
		end
		local k = intensity * (1 - t / 0.25)
		camera.CFrame = camera.CFrame * CFrame.Angles(math.rad((math.random() - 0.5) * k), math.rad((math.random() - 0.5) * k), 0)
	end)
end

------------------------------------------------------------------------------------
-- Movement tech
------------------------------------------------------------------------------------

local function dash()
	local root = rootOf(character())
	local hum = humanoid()
	if not canAct() or not root or not hum or blocking then
		return
	end
	local cooldown = DuelConfig.dashCooldown(stats)
	if os.clock() - lastDash < cooldown then
		return
	end
	lastDash = os.clock()
	local move = hum.MoveDirection
	local target = targetRoot()
	local mode = "forward"
	local dir = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
	local toTarget: Vector3? = nil
	if locked and target then
		local flat = Vector3.new(target.Position.X - root.Position.X, 0, target.Position.Z - root.Position.Z)
		toTarget = if flat.Magnitude > 0.1 then flat.Unit else dir
		if move.Magnitude < 0.2 then
			mode, dir = "toward", toTarget :: Vector3
		else
			local d = move.Unit:Dot(toTarget :: Vector3)
			if d > 0.5 then
				mode, dir = "toward", toTarget :: Vector3
			elseif d < -0.5 then
				mode, dir = "back", -(toTarget :: Vector3)
			else
				mode = "orbit"
				local right = Vector3.new(-(toTarget :: Vector3).Z, 0, (toTarget :: Vector3).X)
				dir = if move:Dot(right) >= 0 then right else -right
			end
		end
	elseif move.Magnitude > 0.2 then
		dir = Vector3.new(move.X, 0, move.Z).Unit
	end

	local distance = DuelConfig.DashDistance
	if mode == "toward" and target then
		local flatDist = Vector3.new(target.Position.X - root.Position.X, 0, target.Position.Z - root.Position.Z).Magnitude
		distance = math.clamp(flatDist - 4, 4, DuelConfig.DashDistance * 1.3)
	end
	local speed = distance / DuelConfig.DashTime
	CombatAnimations.play(character(), if mode == "orbit" then "dashSide" else "dash")
	play("dash", 1.1 + math.random() * 0.2)
	actionEvent:FireServer("move", "dash")

	local attachment = Instance.new("Attachment")
	attachment.Parent = root
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = attachment
	lv.MaxForce = math.huge
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VectorVelocity = dir * speed
	lv.Parent = root
	local trail = Instance.new("Trail")
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.Position, a1.Position = Vector3.new(0, 1, 0), Vector3.new(0, -1, 0)
	a0.Parent, a1.Parent = root, root
	trail.Attachment0, trail.Attachment1 = a0, a1
	trail.Lifetime = 0.25
	trail.Color = ColorSequence.new(Color3.fromRGB(220, 230, 255))
	trail.Transparency = NumberSequence.new(0.3, 1)
	trail.LightEmission = 0.6
	trail.Parent = root

	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.Heartbeat:Connect(function()
		local elapsed = os.clock() - t0
		if elapsed >= DuelConfig.DashTime or not root.Parent then
			conn:Disconnect()
			lv:Destroy()
			attachment:Destroy()
			task.delay(0.3, function()
				trail:Destroy()
				a0:Destroy()
				a1:Destroy()
			end)
			return
		end
		-- Orbit dashes curve around the target instead of flying off in a line.
		if mode == "orbit" then
			local tr = targetRoot()
			if tr then
				local flat = Vector3.new(tr.Position.X - root.Position.X, 0, tr.Position.Z - root.Position.Z)
				if flat.Magnitude > 0.5 then
					local inward = flat.Unit
					local tangent = Vector3.new(-inward.Z, 0, inward.X)
					if tangent:Dot(dir) < 0 then
						tangent = -tangent
					end
					lv.VectorVelocity = tangent * speed + inward * speed * 0.12
				end
			end
		end
	end)
end

local function onJumpRequest()
	local hum = humanoid()
	local root = rootOf(character())
	if not (active or practiceDummy) or not hum or not root then
		return
	end
	local state = hum:GetState()
	if state ~= Enum.HumanoidStateType.Freefall and state ~= Enum.HumanoidStateType.Jumping then
		return
	end
	if jumpsUsed + 1 >= DuelConfig.maxJumps(stats) then
		return
	end
	jumpsUsed += 1
	local v = root.AssemblyLinearVelocity
	root.AssemblyLinearVelocity = Vector3.new(v.X, 58, v.Z)
	hum:ChangeState(Enum.HumanoidStateType.Jumping)
	CombatAnimations.play(character(), "airFlip")
	play("jump", 1.2 + jumpsUsed * 0.15)
	actionEvent:FireServer("move", "jump")
	sparks(root.Position - Vector3.new(0, 3, 0), Color3.fromRGB(220, 230, 255), 8)
end

------------------------------------------------------------------------------------
-- Attacks
------------------------------------------------------------------------------------

local function aimDirection(): Vector3
	local root = rootOf(character())
	local target = targetRoot()
	if locked and target and root then
		return (target.Position - root.Position).Unit
	end
	local camera = Workspace.CurrentCamera
	if UserInputService.MouseEnabled and not UserInputService.TouchEnabled then
		local mouse = UserInputService:GetMouseLocation()
		local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local me = character()
		params.FilterDescendantsInstances = if me then { me } else {}
		local hit = Workspace:Raycast(ray.Origin, ray.Direction * 300, params)
		local point = if hit then hit.Position else ray.Origin + ray.Direction * 300
		if root then
			return (point - (root.Position + Vector3.new(0, 1.5, 0))).Unit
		end
	end
	return camera.CFrame.LookVector
end

local function faceTarget()
	local root = rootOf(character())
	local target = targetRoot()
	if root and target then
		local flat = Vector3.new(target.Position.X, root.Position.Y, target.Position.Z)
		if (flat - root.Position).Magnitude > 0.5 then
			root.CFrame = CFrame.lookAt(root.Position, flat)
		end
	end
end

local function lightAttack()
	local item = weapon()
	if not canAct() or not item or blocking then
		return
	end
	local class = DuelConfig.Classes[item.weaponClass or "sword"]
	if not class then
		return
	end
	local now = os.clock()
	if now - lastLight < (item.cooldown or 0.4) then
		return
	end
	if class.ranged then
		if now < reloadingUntil then
			return
		end
		lastLight = now
		if locked then
			faceTarget()
		end
		CombatAnimations.play(character(), class.combo[1].anim)
		play("shot", 1 + math.random() * 0.1)
		actionEvent:FireServer("light", aimDirection())
		return
	end
	comboStep = if now - lastLight > class.comboReset then 1 else comboStep % #class.combo + 1
	lastLight = now
	local step = class.combo[comboStep]
	if locked then
		faceTarget()
	end
	CombatAnimations.play(character(), step.anim)
	slashArc(character(), item.glowColor or Color3.fromRGB(255, 240, 210), step.arc > 120)
	play("swing", 0.9 + comboStep * 0.08)
	actionEvent:FireServer("light", comboStep)
	-- A small forward step on each swing keeps combos connecting.
	local root = rootOf(character())
	if root then
		local look = root.CFrame.LookVector
		root.AssemblyLinearVelocity += Vector3.new(look.X, 0, look.Z) * 18
	end
end

local function heavyAttack()
	local item = weapon()
	if not canAct() or not item or blocking then
		return
	end
	local class = DuelConfig.Classes[item.weaponClass or "sword"]
	if not class or os.clock() - lastHeavy < DuelConfig.HeavyCooldown then
		return
	end
	lastHeavy = os.clock()
	if locked then
		faceTarget()
	end
	CombatAnimations.play(character(), class.heavy.anim)
	play("heavy", 0.8)
	if class.ranged then
		actionEvent:FireServer("heavy", aimDirection())
	else
		slashArc(character(), item.glowColor or Color3.fromRGB(255, 220, 160), true)
		actionEvent:FireServer("heavy")
	end
end

local function setBlock(on: boolean)
	if not (active or practiceDummy) or blocking == on then
		return
	end
	blocking = on
	local hum = humanoid()
	if hum then
		hum.WalkSpeed = if on then DuelConfig.BlockSpeed else DuelConfig.walkSpeed(stats)
	end
	CombatAnimations.setBlocking(character(), on)
	actionEvent:FireServer("block", on)
end

local function setLock(on: boolean)
	locked = on and (opponent ~= nil or practiceDummy ~= nil)
	local hum = humanoid()
	if hum then
		hum.AutoRotate = not locked
	end
	if lockMarker then
		lockMarker:Destroy()
		lockMarker = nil
	end
	local target = targetRoot()
	if locked and target then
		local board = Instance.new("BillboardGui")
		board.Size = UDim2.fromOffset(46, 46)
		board.StudsOffset = Vector3.new(0, 4.2, 0)
		board.AlwaysOnTop = true
		board.LightInfluence = 0
		local ring = Instance.new("TextLabel")
		ring.Size = UDim2.fromScale(1, 1)
		ring.BackgroundTransparency = 1
		ring.Text = "◎"
		ring.TextScaled = true
		ring.Font = Enum.Font.GothamBlack
		ring.TextColor3 = Color3.fromRGB(255, 90, 90)
		ring.TextStrokeTransparency = 0.3
		ring.Parent = board
		board.Adornee = target
		board.Parent = player:WaitForChild("PlayerGui")
		lockMarker = board
	end
end

------------------------------------------------------------------------------------
-- Binding
------------------------------------------------------------------------------------

type ActionSpec = { name: string, keys: { any }, title: string, pos: UDim2 }
local ACTIONS: { ActionSpec } = {
	{ name = "DuelAttack", keys = { Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2 }, title = "Attack", pos = UDim2.new(1, -110, 1, -130) },
	{ name = "DuelHeavy", keys = { Enum.KeyCode.E, Enum.KeyCode.ButtonY }, title = "Heavy", pos = UDim2.new(1, -190, 1, -150) },
	{ name = "DuelDash", keys = { Enum.KeyCode.Q, Enum.KeyCode.ButtonB }, title = "Dash", pos = UDim2.new(1, -170, 1, -75) },
	{ name = "DuelBlock", keys = { Enum.KeyCode.F, Enum.KeyCode.ButtonL2 }, title = "Block", pos = UDim2.new(1, -110, 1, -210) },
	{ name = "DuelLock", keys = { Enum.KeyCode.T, Enum.KeyCode.ButtonR3 }, title = "Lock", pos = UDim2.new(1, -195, 1, -225) },
	{ name = "DuelReload", keys = { Enum.KeyCode.R, Enum.KeyCode.ButtonX }, title = "Reload", pos = UDim2.new(1, -255, 1, -95) },
}

local function handle(name: string, state: Enum.UserInputState): Enum.ContextActionResult
	local began = state == Enum.UserInputState.Begin
	if name == "DuelAttack" and began then
		lightAttack()
	elseif name == "DuelHeavy" and began then
		heavyAttack()
	elseif name == "DuelDash" and began then
		dash()
	elseif name == "DuelBlock" then
		if began then
			setBlock(true)
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			setBlock(false)
		end
	elseif name == "DuelLock" and began then
		setLock(not locked)
	elseif name == "DuelReload" and began then
		local item = weapon()
		if item and DuelConfig.Classes[item.weaponClass or ""] and DuelConfig.Classes[item.weaponClass or ""].ranged then
			actionEvent:FireServer("reload")
		end
	end
	return Enum.ContextActionResult.Sink
end

local function bind()
	for _, a in ACTIONS do
		ContextActionService:BindAction(a.name, function(n, s)
			return handle(n, s)
		end, true, table.unpack(a.keys))
		ContextActionService:SetTitle(a.name, a.title)
		ContextActionService:SetPosition(a.name, a.pos)
	end
	local button = ContextActionService:GetButton("DuelAttack")
	if button then
		button.Size = UDim2.fromOffset(90, 90)
	end
end

local function unbind()
	for _, a in ACTIONS do
		ContextActionService:UnbindAction(a.name)
	end
end

-- Called by DuelController with each match update.
function CombatController.setMatch(payload: { [string]: any }?)
	local wasActive = active
	if payload and (payload.phase == "fight" or payload.phase == "countdown") then
		opponent = payload.opponent
		if payload.stats then
			stats = payload.stats
		end
		active = payload.phase == "fight"
		if active and not wasActive then
			bind()
			jumpsUsed = 0
			setLock(true)
		end
	else
		active = false
		if wasActive then
			unbind()
			setBlock(false)
			setLock(false)
			blocking = false
			practiceDummy = nil
			practiceBound = false
		end
		opponent = nil
	end
end

function CombatController.isActive(): boolean
	return active
end

function CombatController.start()
	actionEvent = Net.get(RemoteNames.Events.CombatAction)
	sound("swing", "rbxasset://sounds/swordslash.wav", 0.5)
	sound("heavy", "rbxasset://sounds/swordlunge.wav", 0.6)
	sound("hit", "rbxasset://sounds/action_jump_land.mp3", 0.7, 1.4)
	sound("shot", "rbxasset://sounds/electronicpingshort.wav", 0.5)
	sound("dash", "rbxasset://sounds/action_jump.mp3", 0.4)
	sound("jump", "rbxasset://sounds/action_jump.mp3", 0.5)
	CombatAnimations.start()

	UserInputService.JumpRequest:Connect(onJumpRequest)

	-- Landing resets air jumps; locked-on characters keep facing their opponent; the
	-- camera frames both fighters.
	-- Bound just after Roblox's camera update, or the default camera would overwrite
	-- the lock-on framing every frame.
	RunService:BindToRenderStep("DuelLockOn", Enum.RenderPriority.Camera.Value + 1, function()
		local hum = humanoid()
		if hum and hum.FloorMaterial ~= Enum.Material.Air then
			jumpsUsed = 0
		end
		if (active or practiceDummy) and locked then
			local root = rootOf(character())
			local target = targetRoot()
			if root and target then
				faceTarget()
				local camera = Workspace.CurrentCamera
				local toTarget = target.Position - root.Position
				local flat = Vector3.new(toTarget.X, 0, toTarget.Z)
				if flat.Magnitude > 0.5 then
					local back = -flat.Unit
					local eye = root.Position + back * 13 + Vector3.new(0, 6 + math.clamp(toTarget.Y * 0.3, -3, 10), 0)
					local focus = root.Position:Lerp(target.Position, 0.45) + Vector3.new(0, 2, 0)
					camera.CFrame = camera.CFrame:Lerp(CFrame.lookAt(eye, focus), 0.25)
				end
			end
		end
	end)

	-- Practice mode switches on near a dummy with a weapon out (never during a duel).
	task.spawn(function()
		while true do
			task.wait(0.3)
			local dummy: Model? = nil
			local root = rootOf(character())
			if not active and root and weapon() then
				local best = 26
				for _, d in game:GetService("CollectionService"):GetTagged("TrainingDummy") do
					local dr = d:IsA("Model") and d:FindFirstChild("HumanoidRootPart") :: BasePart?
					if dr and (dr.Position - root.Position).Magnitude < best then
						dummy, best = d :: Model, (dr.Position - root.Position).Magnitude
					end
				end
			end
			if dummy ~= practiceDummy then
				practiceDummy = dummy
				if dummy and not practiceBound then
					practiceBound = true
					bind()
				elseif not dummy and practiceBound and not active then
					practiceBound = false
					unbind()
					setBlock(false)
					setLock(false)
				end
			end
		end
	end)

	Net.get(RemoteNames.Events.CombatFx).OnClientEvent:Connect(function(fx: { [string]: any })
		if fx.exclude == player then
			return
		end
		if fx.kind == "anim" and fx.dummy then
			CombatAnimations.play(fx.dummy, fx.anim)
			return
		end
		if fx.kind == "anim" then
			local who = fx.player :: Player?
			CombatAnimations.play(who and who.Character, fx.anim)
			if who and who.Character and not DuelConfig.Classes[fx.class or ""].ranged then
				slashArc(who.Character, Color3.fromRGB(255, 235, 210), false)
			end
		elseif fx.kind == "block" then
			local who = fx.player :: Player?
			if who ~= player then
				CombatAnimations.setBlocking(who and who.Character, fx.on)
			end
		elseif fx.kind == "move" then
			local who = fx.player :: Player?
			CombatAnimations.play(who and who.Character, if fx.move == "jump" then "airFlip" else "dash")
		elseif fx.kind == "hit" then
			sparks(fx.position, fx.color, if fx.blocked then 6 else 16)
			damageNumber(fx.position, fx.amount, fx.color, fx.blocked)
			play("hit", if fx.blocked then 1.4 else 0.9 + math.random() * 0.2)
			if fx.victim == player then
				cameraShake(if fx.blocked then 1.5 else 4)
				CombatAnimations.play(character(), "stagger")
			end
		elseif fx.kind == "shot" then
			tracer(fx.from, fx.to, fx.color, fx.speed, fx.heavy)
			if fx.shooter ~= player then
				play("shot", 0.9)
			end
		elseif fx.kind == "knockback" then
			local root = rootOf(character())
			local hum = humanoid()
			if root and hum then
				hum:ChangeState(Enum.HumanoidStateType.Freefall)
				root.AssemblyLinearVelocity = fx.velocity
				stunnedUntil = os.clock() + (fx.stun or 0.2)
			end
		elseif fx.kind == "reload" then
			reloadingUntil = os.clock() + (fx.seconds or 1.4)
		end
	end)

	player.CharacterAdded:Connect(function()
		CombatController.setMatch(nil)
	end)
	local _ = connections
end

return CombatController
