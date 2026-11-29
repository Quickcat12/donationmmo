--!strict
-- Client half of the obby mechanics (the player's client owns their character's
-- physics, so these must run here):
--   BouncePad      - touching one launches you straight up (attribute "Launch", studs/s)
--   WindZone       - while inside the box you're pushed along attribute "Push" (studs/s²)
--   MovingPlatform - standing on one carries you with it instead of sliding off

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net.Net)
local RemoteNames = require(ReplicatedStorage:WaitForChild("Shared").Net.RemoteNames)

local player = Players.LocalPlayer

local ObbyFxController = {}

local lastBounce = 0
local bounceSound: Sound

local function rootPart(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function hookBounce(pad: Instance)
	if not pad:IsA("BasePart") then
		return
	end
	pad.Touched:Connect(function(hit)
		local character = player.Character
		if not character or not hit:IsDescendantOf(character) or os.clock() - lastBounce < 0.35 then
			return
		end
		local root = rootPart()
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not root or not humanoid or humanoid.Health <= 0 then
			return
		end
		lastBounce = os.clock()
		local v = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(v.X, (pad:GetAttribute("Launch") :: number?) or 70, v.Z)
		humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
		bounceSound:Play()
	end)
end

------------------------------------------------------------------------------------
-- Sky obby motion: every "ObbyMotion" part moves here, from the server clock, so all
-- players see the same hammer in the same place and it's perfectly smooth.
------------------------------------------------------------------------------------

local function motionCFrame(p: BasePart, t: number): (CFrame?, Vector3?)
	local base = p:GetAttribute("BaseCFrame") :: CFrame?
	local kind = p:GetAttribute("Motion")
	local periodValue = (p:GetAttribute("Period") :: number?) or 3
	local phase = (p:GetAttribute("Phase") :: number?) or 0
	if not base then
		return nil, nil
	end
	local cycle = (t / math.abs(periodValue) + phase) % 1
	local wave = math.sin(cycle * math.pi * 2)
	if kind == "slide" then
		local axis = (p:GetAttribute("Axis") :: Vector3?) or Vector3.new(1, 0, 0)
		local amp = (p:GetAttribute("Amplitude") :: number?) or 4
		local offset = (p:GetAttribute("Offset") :: number?) or 0
		return base * CFrame.new(axis * (wave * amp + offset)), nil
	elseif kind == "spin" then
		local dir = if periodValue < 0 then -1 else 1
		return base * CFrame.Angles(0, dir * cycle * math.pi * 2, 0), nil
	elseif kind == "swing" then
		local pivot = (p:GetAttribute("Pivot") :: CFrame?) or base
		local amp = (p:GetAttribute("Amplitude") :: number?) or 1
		local rel = pivot:ToObjectSpace(base)
		return pivot * CFrame.Angles(0, 0, wave * amp) * rel, nil
	elseif kind == "orbit" then
		local center = (p:GetAttribute("Center") :: CFrame?) or base
		local radius = (p:GetAttribute("Radius") :: number?) or 8
		local a = cycle * math.pi * 2
		return CFrame.new((center * CFrame.new(math.cos(a) * radius, -0.6, math.sin(a) * radius)).Position) * (base - base.Position), nil
	elseif kind == "slam" then
		-- Quick drop, slow lift.
		local axis = (p:GetAttribute("Axis") :: Vector3?) or Vector3.new(0, -1, 0)
		local amp = (p:GetAttribute("Amplitude") :: number?) or 6
		local k = if cycle < 0.15 then cycle / 0.15 elseif cycle < 0.35 then 1 else 1 - (cycle - 0.35) / 0.65
		return base + axis * amp * k, nil
	elseif kind == "pulse" then
		local minScale = (p:GetAttribute("MinScale") :: number?) or 0.4
		local scale = minScale + (1 - minScale) * (wave * 0.5 + 0.5)
		local size0 = p:GetAttribute("BaseSize") :: Vector3?
		if not size0 then
			size0 = p.Size
			p:SetAttribute("BaseSize", size0)
		end
		local s0 = size0 :: Vector3
		local size = if p:GetAttribute("Radial") then Vector3.new(s0.X, s0.Y * scale, s0.Z * scale) else Vector3.new(s0.X * scale, s0.Y, s0.Z * scale)
		return base, size
	elseif kind == "blink" then
		local duty = (p:GetAttribute("Duty") :: number?) or 0.5
		local on = cycle < duty
		p:SetAttribute("Active", on)
		p.Transparency = if on then 0 else 0.85
		return nil, nil
	end
	return nil, nil
end

local function inside(zone: BasePart, point: Vector3): boolean
	local p = zone.CFrame:PointToObjectSpace(point)
	local half = zone.Size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z
end

function ObbyFxController.start()
	bounceSound = Instance.new("Sound")
	bounceSound.SoundId = "rbxasset://sounds/action_jump.mp3"
	bounceSound.Volume = 0.6
	bounceSound.PlaybackSpeed = 1.3
	bounceSound.Parent = SoundService

	for _, pad in CollectionService:GetTagged("BouncePad") do
		hookBounce(pad)
	end
	CollectionService:GetInstanceAddedSignal("BouncePad"):Connect(hookBounce)

	local obbyEvent = Net.get(RemoteNames.Events.ObbyEvent)

	-- Speedrun timer (starts at a gate, stops at the finish or when you leave the sky).
	local timerGui = Instance.new("ScreenGui")
	timerGui.Name = "ObbyTimer"
	timerGui.ResetOnSpawn = false
	timerGui.DisplayOrder = 24
	timerGui.Parent = player:WaitForChild("PlayerGui")
	local timerLabel = Instance.new("TextLabel")
	timerLabel.AnchorPoint = Vector2.new(0.5, 0)
	timerLabel.Position = UDim2.new(0.5, 0, 0, 170)
	timerLabel.Size = UDim2.fromOffset(300, 34)
	timerLabel.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
	timerLabel.BackgroundTransparency = 0.2
	timerLabel.Font = Enum.Font.GothamBlack
	timerLabel.TextScaled = true
	timerLabel.TextColor3 = Color3.fromRGB(255, 230, 150)
	timerLabel.Visible = false
	timerLabel.Parent = timerGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = timerLabel
	local runName: string? = nil
	local runStart = 0
	local function fmt(seconds: number): string
		return string.format("%d:%05.2f", seconds // 60, seconds % 60)
	end
	obbyEvent.OnClientEvent:Connect(function(kind, data)
		if kind == "timer" then
			runName = data.course
			runStart = data.startedAt
			timerLabel.Visible = true
		elseif kind == "finish" then
			runName = nil
			local line = `🏁 {fmt(data.time)}`
			if data.newRecord then
				line ..= " · NEW SERVER RECORD!"
			elseif data.newPb then
				line ..= " · new personal best!"
			elseif data.pb then
				line ..= ` · PB {fmt(data.pb)}`
			end
			timerLabel.Text = line
			task.delay(5, function()
				if not runName then
					timerLabel.Visible = false
				end
			end)
		end
	end)
	RunService.RenderStepped:Connect(function()
		if runName then
			local root = rootPart()
			if root and root.Position.Y < 400 then
				runName = nil -- left the sky courses
				timerLabel.Visible = false
				return
			end
			timerLabel.Text = `⏱ {runName}  {fmt(Workspace:GetServerTimeNow() - runStart)}`
		end
	end)
	local lastKnock, lastHazard, lastBoost = 0, 0, 0
	local function touchedBy(hit: BasePart): boolean
		local c = player.Character
		return c ~= nil and hit:IsDescendantOf(c)
	end
	local function hookTag(tag: string, fn: (BasePart) -> ())
		local function hook(inst: Instance)
			if inst:IsA("BasePart") then
				inst.Touched:Connect(function(hit)
					if touchedBy(hit) then
						fn(inst)
					end
				end)
			end
		end
		for _, inst in CollectionService:GetTagged(tag) do
			hook(inst)
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(hook)
	end
	-- Hammers, sweepers, colliders, pulse pillars: fling you away.
	hookTag("ObbyKnock", function(p)
		local root = rootPart()
		if not root or os.clock() - lastKnock < 0.4 then
			return
		end
		lastKnock = os.clock()
		local away = root.Position - p.Position
		away = Vector3.new(away.X, 0, away.Z)
		local dir = if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0)
		local strength = (p:GetAttribute("Knock") :: number?) or 50
		root.AssemblyLinearVelocity = dir * strength + Vector3.new(0, strength * 0.5, 0)
		bounceSound:Play()
	end)
	-- Lasers (while lit) and crushers: back to the checkpoint.
	hookTag("ObbyHazard", function(p)
		if os.clock() - lastHazard < 1 then
			return
		end
		if p:GetAttribute("Motion") == "blink" and p:GetAttribute("Active") ~= true then
			return
		end
		lastHazard = os.clock()
		obbyEvent:FireServer("reset")
	end)
	-- Speed pads: a few seconds of sprint.
	hookTag("SpeedPad", function(p)
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid:GetAttribute("Boosted") then
			return
		end
		local base = humanoid.WalkSpeed
		humanoid:SetAttribute("Boosted", true)
		humanoid.WalkSpeed = (p:GetAttribute("Speed") :: number?) or 40
		bounceSound:Play()
		task.delay(2.6, function()
			humanoid.WalkSpeed = base
			humanoid:SetAttribute("Boosted", nil)
		end)
	end)
	-- Booster rings: fired through the air.
	hookTag("BoostRing", function(p)
		local root = rootPart()
		if not root or os.clock() - lastBoost < 0.6 then
			return
		end
		lastBoost = os.clock()
		root.AssemblyLinearVelocity = (p:GetAttribute("Boost") :: Vector3?) or Vector3.new(0, 80, 0)
		bounceSound:Play()
	end)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local lastPlatform: BasePart? = nil
	local lastPlatformCf: CFrame? = nil

	-- Up on the sky courses the island's atmosphere haze washes everything out; thin it
	-- locally while you're up there.
	local Lighting = game:GetService("Lighting")
	local savedAtmosphere: { density: number, haze: number }? = nil
	local function setSkyClear(clear: boolean)
		local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
		if not atmosphere then
			return
		end
		if clear and not savedAtmosphere then
			savedAtmosphere = { density = atmosphere.Density, haze = atmosphere.Haze }
			atmosphere.Density = 0.12
			atmosphere.Haze = 0
		elseif not clear and savedAtmosphere then
			atmosphere.Density = savedAtmosphere.density
			atmosphere.Haze = savedAtmosphere.haze
			savedAtmosphere = nil
		end
	end

	local gravityForce: VectorForce? = nil
	RunService.Heartbeat:Connect(function(dt)
		-- Obby motion first, so the carry below sees this frame's platform positions.
		local camera = Workspace.CurrentCamera
		local t = Workspace:GetServerTimeNow()
		for _, p in CollectionService:GetTagged("ObbyMotion") do
			if p:IsA("BasePart") and (p.Position - camera.CFrame.Position).Magnitude < 700 then
				local cf, size = motionCFrame(p, t)
				if cf then
					p.CFrame = cf
				end
				if size then
					p.Size = size
				end
			end
		end

		local root = rootPart()
		if not root then
			lastPlatform = nil
			return
		end

		setSkyClear(root.Position.Y > 500)

		-- Low-gravity zones: an upward force on the whole character.
		local gravityScale: number? = nil
		for _, zone in CollectionService:GetTagged("GravityZone") do
			if zone:IsA("BasePart") and inside(zone, root.Position) then
				gravityScale = (zone:GetAttribute("Gravity") :: number?) or 0.5
			end
		end
		if gravityScale then
			if not gravityForce or not gravityForce.Parent then
				local found = root:FindFirstChild("GravityAttachment")
				local attachment: Attachment = if found and found:IsA("Attachment") then found else Instance.new("Attachment")
				attachment.Name = "GravityAttachment"
				attachment.Parent = root
				local force = Instance.new("VectorForce")
				force.Attachment0 = attachment
				force.RelativeTo = Enum.ActuatorRelativeTo.World
				force.ApplyAtCenterOfMass = true
				force.Parent = root
				gravityForce = force
			end
			local mass = root.AssemblyMass
			;(gravityForce :: VectorForce).Force = Vector3.new(0, mass * Workspace.Gravity * (1 - gravityScale), 0)
		elseif gravityForce then
			gravityForce:Destroy()
			gravityForce = nil
		end

		-- Wind: a steady push, capped so it nudges rather than flings.
		for _, zone in CollectionService:GetTagged("WindZone") do
			if zone:IsA("BasePart") and inside(zone, root.Position) then
				local push = (zone:GetAttribute("Push") :: Vector3?) or Vector3.zero
				local v = root.AssemblyLinearVelocity + push * dt
				local along = v:Dot(push.Unit)
				if along > push.Magnitude * 0.9 then
					v -= push.Unit * (along - push.Magnitude * 0.9)
				end
				root.AssemblyLinearVelocity = v
			end
		end

		-- Moving platforms: apply the platform's own motion since last frame.
		rayParams.FilterDescendantsInstances = { player.Character :: Instance }
		local hit = Workspace:Raycast(root.Position, Vector3.new(0, -4.5, 0), rayParams)
		local platform = hit and hit.Instance
		if platform and CollectionService:HasTag(platform, "MovingPlatform") then
			if platform == lastPlatform and lastPlatformCf then
				local delta = platform.CFrame * lastPlatformCf:Inverse()
				root.CFrame = delta * root.CFrame
			end
			lastPlatform = platform
			lastPlatformCf = platform.CFrame
		else
			lastPlatform = nil
			lastPlatformCf = nil
		end
	end)
end

return ObbyFxController
