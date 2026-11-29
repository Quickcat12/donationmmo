--!strict
-- Captain Colloway's dialogue card and the Torch Ship cutscenes (ShipService sends the
-- actors and spots; everything moves locally, so nobody else's game is affected).
--
--   depart - UI vanishes, you walk past Colloway with the guards, board, the ship lifts
--            off and flies out to sea; fade to black while the server teleports you
--   arrive - the ship flies in and docks, you walk off with the guards, they bring you
--            to the Sculptor, a flash - and you're your new Color
--   sculpt - just the Sculptor's transformation (talking to him when one is due)

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local UICreate = require(Shared.Util.UICreate)
local Theme = require(Shared.Util.Theme)

local Dock = require(script.Parent.Parent.Dock)

local player = Players.LocalPlayer

local ShipCutsceneController = {}

local WALK_ANIM = "rbxassetid://507777826"
local IDLE_ANIM = "rbxassetid://507766666"

local gui: ScreenGui
local topBar: Frame
local bottomBar: Frame
local blackout: Frame
local blackText: TextLabel
local flash: Frame
local banner: Frame
local dialogCard: Frame
local playing = false

------------------------------------------------------------------------------------
-- Cinematic mode: no UI, no controls, letterbox bars
------------------------------------------------------------------------------------

local hiddenGuis: { ScreenGui } = {}
local cinematic = false

local function controls(): any?
	local ok, module = pcall(function()
		local playerModule = player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 5)
		return playerModule and (require :: any)(playerModule):GetControls()
	end)
	return if ok then module else nil
end

local function setCinematic(on: boolean)
	local playerGui = player:WaitForChild("PlayerGui")
	if on == cinematic then
		-- Already in this mode (Studio runs the arrival straight after the departure).
		if not on then
			return
		end
		for _, g in playerGui:GetChildren() do
			if g:IsA("ScreenGui") and g ~= gui and g.Enabled and g.Name ~= "TeleportGui" then
				g.Enabled = false
				table.insert(hiddenGuis, g)
			end
		end
		return
	end
	cinematic = on
	if on then
		hiddenGuis = {}
		for _, g in playerGui:GetChildren() do
			if g:IsA("ScreenGui") and g ~= gui and g.Enabled and g.Name ~= "TeleportGui" then
				g.Enabled = false
				table.insert(hiddenGuis, g)
			end
		end
		pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
		end)
		ProximityPromptService.Enabled = false
		local c = controls()
		if c then
			c:Disable()
		end
		TweenService:Create(topBar, TweenInfo.new(0.5), { Size = UDim2.new(1, 0, 0.11, 0) }):Play()
		TweenService:Create(bottomBar, TweenInfo.new(0.5), { Size = UDim2.new(1, 0, 0.11, 0) }):Play()
	else
		for _, g in hiddenGuis do
			if g.Parent then
				g.Enabled = true
			end
		end
		hiddenGuis = {}
		pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
		end)
		ProximityPromptService.Enabled = true
		local c = controls()
		if c then
			c:Enable()
		end
		TweenService:Create(topBar, TweenInfo.new(0.5), { Size = UDim2.new(1, 0, 0, 0) }):Play()
		TweenService:Create(bottomBar, TweenInfo.new(0.5), { Size = UDim2.new(1, 0, 0, 0) }):Play()
		local camera = Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Custom
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end
end

local function fadeBlack(to: number, seconds: number, text: string?, color: Color3?)
	blackText.Text = text or ""
	blackText.TextColor3 = color or Color3.new(1, 1, 1)
	local tween = TweenService:Create(blackout, TweenInfo.new(seconds), { BackgroundTransparency = to })
	TweenService:Create(blackText, TweenInfo.new(seconds), { TextTransparency = if text and to < 0.5 then 0 else 1 }):Play()
	tween:Play()
	tween.Completed:Wait()
end

------------------------------------------------------------------------------------
-- Camera and actors
------------------------------------------------------------------------------------

-- Holds the camera at `from` looking at whatever `target()` returns, for `seconds`
-- (or until `stop()` says so), optionally drifting toward `drift`.
local function shot(from: Vector3, target: () -> Vector3, seconds: number, drift: Vector3?)
	local camera = Workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local t0 = os.clock()
	while os.clock() - t0 < seconds do
		local a = math.clamp((os.clock() - t0) / seconds, 0, 1)
		local eye = if drift then from:Lerp(drift, a * a * (3 - 2 * a)) else from
		camera.CFrame = CFrame.lookAt(eye, target())
		RunService.RenderStepped:Wait()
	end
end

local function playAnim(model: Model, id: string, looped: boolean): AnimationTrack?
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local anim = Instance.new("Animation")
	anim.AnimationId = id
	local ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(anim)
	end)
	if ok and track then
		track.Looped = looped
		track:Play(0.2)
		return track
	end
	return nil
end

type Actor = { clone: Model, original: Model, originalParent: Instance?, walk: AnimationTrack?, idle: AnimationTrack? }

-- A local stand-in for a server NPC (the original is hidden locally meanwhile).
local function actor(original: Model?): Actor?
	if not original then
		return nil
	end
	original.Archivable = true
	local clone = original:Clone()
	for _, d in clone:GetDescendants() do
		if d:IsA("ProximityPrompt") then
			d:Destroy()
		end
	end
	local a: Actor = { clone = clone, original = original, originalParent = original.Parent }
	clone.Parent = Workspace
	original.Parent = nil
	a.idle = playAnim(clone, IDLE_ANIM, true)
	return a
end

local function release(a: Actor?)
	if a then
		a.clone:Destroy()
		a.original.Parent = a.originalParent
	end
end

local function walkActor(a: Actor?, to: Vector3, speed: number)
	if not a then
		return
	end
	local from = a.clone:GetPivot()
	local target = Vector3.new(to.X, from.Position.Y, to.Z)
	local distance = (target - from.Position).Magnitude
	if distance < 0.1 then
		return
	end
	local goal = CFrame.lookAt(target, target + (target - from.Position).Unit)
	if not a.walk then
		a.walk = playAnim(a.clone, WALK_ANIM, true)
	end
	local value = Instance.new("CFrameValue")
	value.Value = CFrame.lookAt(from.Position, target)
	local conn = value.Changed:Connect(function(cf)
		a.clone:PivotTo(cf)
	end)
	local tween = TweenService:Create(value, TweenInfo.new(distance / speed, Enum.EasingStyle.Linear), { Value = goal })
	tween:Play()
	tween.Completed:Wait()
	conn:Disconnect()
	value:Destroy()
	if a.walk then
		a.walk:Stop(0.2)
		a.walk = nil
	end
end

local function walkPlayer(to: Vector3, timeout: number)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	humanoid:MoveTo(to)
	local done = false
	local conn = humanoid.MoveToFinished:Connect(function()
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < timeout do
		task.wait()
	end
	conn:Disconnect()
end

local function rootPart(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Keeps the player (and any actors) riding on the ship while it moves.
local function ride(ship: Model, riders: { { model: Model?, rel: CFrame } }): () -> ()
	local root = rootPart()
	if root then
		root.Anchored = true
	end
	local conn = RunService.RenderStepped:Connect(function()
		local pivot = ship:GetPivot()
		for _, r in riders do
			if r.model == nil then
				local rp = rootPart()
				if rp then
					rp.CFrame = pivot * r.rel
				end
			elseif r.model.Parent then
				r.model:PivotTo(pivot * r.rel)
			end
		end
	end)
	return function()
		conn:Disconnect()
		local rp = rootPart()
		if rp then
			rp.Anchored = false
		end
	end
end

-- Moves the ship along a path function over `seconds` (t in 0..1 -> CFrame).
local function fly(ship: Model, seconds: number, path: (number) -> CFrame, easing: Enum.EasingStyle?)
	local value = Instance.new("NumberValue")
	local conn = value.Changed:Connect(function(t)
		ship:PivotTo(path(t))
	end)
	local tween = TweenService:Create(value, TweenInfo.new(seconds, easing or Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = 1 })
	tween:Play()
	tween.Completed:Wait()
	conn:Disconnect()
	value:Destroy()
end

local function setEngines(ship: Model, power: number)
	for _, d in ship:GetDescendants() do
		if d:IsA("PointLight") then
			d.Brightness = 2 + power * 6
			d.Range = 14 + power * 20
		end
	end
	for _, glow in ship:GetDescendants() do
		if glow:IsA("BasePart") and glow.Name == "Glow" then
			local fire = glow:FindFirstChild("CutsceneThrust") :: Fire?
			if power > 0 and not fire then
				local f = Instance.new("Fire")
				f.Name = "CutsceneThrust"
				f.Color = Color3.fromRGB(255, 170, 90)
				f.SecondaryColor = Color3.fromRGB(255, 240, 200)
				f.Heat = 25
				f.Size = 8
				f.Parent = glow
			elseif power <= 0 and fire then
				fire:Destroy()
			end
		end
	end
end

local function showBanner(title: string, subtitle: string, color: Color3, seconds: number)
	local titleLabel = banner:FindFirstChild("Title") :: TextLabel
	local subLabel = banner:FindFirstChild("Subtitle") :: TextLabel
	titleLabel.Text = title
	titleLabel.TextColor3 = color
	subLabel.Text = subtitle
	local stroke = banner:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = color
	end
	local scale = banner:FindFirstChild("Pop") :: UIScale
	scale.Scale = 0.2
	banner.Visible = true
	TweenService:Create(scale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.wait(seconds)
	local out = TweenService:Create(scale, TweenInfo.new(0.25), { Scale = 0 })
	out:Play()
	out.Completed:Wait()
	banner.Visible = false
end

------------------------------------------------------------------------------------
-- Sequences
------------------------------------------------------------------------------------

local function sculptorBeat(payload: { [string]: any }, guardActors: { Actor })
	local spot = payload.sculptorSpot :: CFrame?
	local sculptor = payload.sculptor :: Model?
	if not spot then
		return
	end
	walkPlayer(spot.Position, 6)
	local root = rootPart()
	if root then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + spot.LookVector)
	end
	local sculptorPos = sculptor and sculptor:GetPivot().Position or (spot * CFrame.new(0, 0, -6)).Position
	local side = spot * CFrame.new(9, 3.5, -3)
	local newRank = payload.newRank :: string?
	local color = (payload.rankColor :: Color3?) or Theme.Accent

	-- Glow gathering around the player, then the flash.
	local swirl: ParticleEmitter? = nil
	if root and newRank then
		local e = Instance.new("ParticleEmitter")
		e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		e.Color = ColorSequence.new(color)
		e.LightEmission = 1
		e.Size = NumberSequence.new(0.6, 0)
		e.Lifetime = NumberRange.new(0.8, 1.2)
		e.Speed = NumberRange.new(2, 4)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Rate = 70
		e.Parent = root
		swirl = e
	end
	task.spawn(shot, side.Position, function()
		local r = rootPart()
		return (r and r.Position or spot.Position):Lerp(sculptorPos, 0.35)
	end, if newRank then 2.4 else 1.6, (spot * CFrame.new(5, 2.6, -1.5)).Position)
	task.wait(if newRank then 2.2 else 1.4)
	if newRank then
		flash.BackgroundTransparency = 1
		local inTween = TweenService:Create(flash, TweenInfo.new(0.2), { BackgroundTransparency = 0 })
		inTween:Play()
		inTween.Completed:Wait()
	end
	Net.get(RemoteNames.Events.RequestBoardShip):FireServer("transform")
	if swirl then
		swirl.Enabled = false
		task.delay(2, function()
			(swirl :: ParticleEmitter):Destroy()
		end)
	end
	if newRank then
		task.wait(0.5) -- the server re-skins the character during the white-out
		TweenService:Create(flash, TweenInfo.new(1.2), { BackgroundTransparency = 1 }):Play()
		task.spawn(shot, (spot * CFrame.new(-7, 3.2, -3)).Position, function()
			local r = rootPart()
			return (r and r.Position or spot.Position) + Vector3.new(0, 1, 0)
		end, 3.8, (spot * CFrame.new(-5.5, 2.6, -2.5)).Position)
		showBanner(`YOU ARE NOW {string.upper(newRank)}`, `New Color, new chat tag, new skins (Shop > Skins). Welcome to {payload.worldName}.`, color, 3.2)
	else
		showBanner(`WELCOME TO {string.upper(payload.worldName or "")}`, "The Sculptor nods. Your colours are already true.", color, 2.2)
	end
	-- Guards salute out: they head back toward the dock.
	for _, g in guardActors do
		task.spawn(walkActor, g, (g.clone:GetPivot() * CFrame.new(0, 0, 16)).Position, 10)
	end
end

local function depart(payload: { [string]: any })
	local ship = payload.ship :: Model?
	if not ship then
		return
	end
	playing = true
	local shipCf = payload.shipCf :: CFrame
	local gz = payload.gangwayZ :: number
	local deckY = payload.deckY :: number
	local color = (payload.rankColor :: Color3?) or Theme.Accent
	setCinematic(true)
	-- Keeps the screen black through the teleport into the next island.
	local teleportGui = UICreate("ScreenGui", { Name = "TeleportGui", IgnoreGuiInset = true }, {
		UICreate("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0 }, {
			UICreate("TextLabel", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(0.8, 0, 0, 44),
				BackgroundTransparency = 1,
				Text = `Sailing to {payload.worldName}…`,
				TextScaled = true,
				Font = Enum.Font.GothamBlack,
				TextColor3 = color,
			}),
		}),
	}) :: ScreenGui
	pcall(function()
		TeleportService:SetTeleportGui(teleportGui)
	end)
	local guards: { Actor } = {}
	for _, g in ((payload.guards or {}) :: { Model }) do
		local a = actor(g)
		if a then
			table.insert(guards, a)
		end
	end

	local deckSpot = Vector3.new(shipCf.Position.X, deckY + 3.6, gz - 2)
	local camFrom = Vector3.new(-12, deckY + 7, gz - 20)
	task.spawn(shot, camFrom, function()
		local r = rootPart()
		return r and r.Position or deckSpot
	end, 4.6, Vector3.new(-6, deckY + 9, gz - 14))
	task.spawn(function()
		task.wait(0.6)
		if guards[1] then
			walkActor(guards[1], Vector3.new(15, 0, gz - 1.2), 13)
			walkActor(guards[1], Vector3.new(shipCf.Position.X - 2, 0, gz - 5), 13)
		end
	end)
	task.spawn(function()
		task.wait(1.1)
		if guards[2] then
			walkActor(guards[2], Vector3.new(15, 0, gz + 1.2), 13)
			walkActor(guards[2], Vector3.new(shipCf.Position.X - 2, 0, gz + 2), 13)
		end
	end)
	walkPlayer(Vector3.new(3, deckY + 3, gz), 3)
	walkPlayer(Vector3.new(18.5, deckY + 3, gz), 2.5)
	walkPlayer(deckSpot, 1.5)
	task.wait(0.6)

	-- Everyone aboard rides the ship from here.
	local riders: { { model: Model?, rel: CFrame } } = {}
	local root = rootPart()
	local face = CFrame.lookAt(deckSpot, deckSpot + Vector3.new(0, 0, 1))
	table.insert(riders, { model = nil, rel = shipCf:ToObjectSpace(if root then CFrame.lookAt(root.Position, root.Position + Vector3.new(0, 0, 1)) else face) })
	for _, g in guards do
		table.insert(riders, { model = g.clone, rel = shipCf:ToObjectSpace(g.clone:GetPivot()) })
	end
	local stopRide = ride(ship, riders)

	setEngines(ship, 0.6)
	task.spawn(shot, Vector3.new(4, deckY + 2, gz + 26), function()
		return ship:GetPivot().Position + Vector3.new(0, 3, 0)
	end, 2.2)
	fly(ship, 2.2, function(t)
		return shipCf * CFrame.new(0, 18 * t, -6 * t) * CFrame.Angles(math.rad(6) * t, 0, 0)
	end)
	setEngines(ship, 1)
	local lifted = ship:GetPivot()
	task.spawn(shot, Vector3.new(-14, deckY + 10, gz - 30), function()
		return ship:GetPivot().Position
	end, 3.6, Vector3.new(-10, deckY + 16, gz - 10))
	task.spawn(function()
		task.wait(2.4)
		fadeBlack(0, 1, `Sailing to {payload.worldName}…`, color)
	end)
	fly(ship, 3.6, function(t)
		return lifted * CFrame.new(0, 70 * t * t, -560 * t * t)
	end, Enum.EasingStyle.Quad)

	stopRide()
	-- Park the character safely on the pier in case the launch fails.
	local parked = rootPart()
	if parked then
		parked.CFrame = CFrame.new(3, deckY + 3, gz)
	end
	for _, g in guards do
		release(g)
	end
	setEngines(ship, 0)
	ship:PivotTo(shipCf)
	playing = false
	-- If no teleport or arrival comes (failed launch), give the player their game back.
	task.delay(18, function()
		if not playing and blackout.BackgroundTransparency < 0.5 then
			fadeBlack(1, 0.6)
			setCinematic(false)
		end
	end)
end

local function arrive(payload: { [string]: any })
	local ship = payload.ship :: Model?
	if not ship then
		fadeBlack(1, 0.5)
		setCinematic(false)
		return
	end
	playing = true
	local shipCf = payload.shipCf :: CFrame
	local color = (payload.rankColor :: Color3?) or Theme.Accent
	if blackout.BackgroundTransparency > 0.5 then
		fadeBlack(0, 0.2, `Arriving at {payload.worldName}…`, color)
	end
	setCinematic(true)
	local arriving = TeleportService:GetArrivingTeleportGui()
	if arriving then
		arriving:Destroy()
	end
	local guards: { Actor } = {}
	for _, g in ((payload.guards or {}) :: { Model }) do
		local a = actor(g)
		if a then
			table.insert(guards, a)
		end
	end

	-- Riders on deck (relative to the docked ship).
	local dockedDeck = shipCf * CFrame.new(0, 3.3, 4)
	local riders: { { model: Model?, rel: CFrame } } = {
		{ model = nil, rel = shipCf:ToObjectSpace(CFrame.lookAt(dockedDeck.Position, dockedDeck.Position + Vector3.new(-1, 0, 0))) },
	}
	for i, g in guards do
		local spot = shipCf * CFrame.new(if i == 1 then -2 else 2, 3.1, 7)
		table.insert(riders, { model = g.clone, rel = shipCf:ToObjectSpace(CFrame.lookAt(spot.Position, spot.Position + Vector3.new(-1, 0, 0))) })
	end
	local far = CFrame.lookAt(shipCf.Position + Vector3.new(0, 90, 620), shipCf.Position + Vector3.new(0, 20, 48))
	local near = CFrame.lookAt(shipCf.Position + Vector3.new(0, 20, 48), shipCf.Position + Vector3.new(0, 14, -60))
	ship:PivotTo(far)
	local stopRide = ride(ship, riders)
	setEngines(ship, 1)

	task.spawn(shot, shipCf.Position + Vector3.new(-30, 16, -70), function()
		return ship:GetPivot().Position
	end, 4.6, shipCf.Position + Vector3.new(-26, 12, -40))
	fadeBlack(1, 0.8)
	fly(ship, 4.2, function(t)
		local p = far.Position:Lerp(near.Position, t)
		return CFrame.lookAt(p, p + far.LookVector)
	end, Enum.EasingStyle.Quad)
	-- Turn about and settle into the dock, bow back out to sea.
	setEngines(ship, 0.5)
	task.spawn(shot, shipCf.Position + Vector3.new(-26, 9, 10), function()
		return ship:GetPivot().Position + Vector3.new(0, 2, 0)
	end, 2.8)
	fly(ship, 2.6, function(t)
		local p = near.Position:Lerp(shipCf.Position, t)
		local yaw = math.pi * t
		return CFrame.new(p) * near.Rotation * CFrame.Angles(0, yaw, 0)
	end)
	ship:PivotTo(shipCf)
	setEngines(ship, 0)
	stopRide()
	task.wait(0.3)

	-- Off the ship: guards lead, you follow down the gangway onto the pier.
	local gz = shipCf.Position.Z + 6
	task.spawn(shot, Vector3.new(-8, 9, gz + 16), function()
		local r = rootPart()
		return r and r.Position or shipCf.Position
	end, 3.2)
	for i, g in guards do
		task.spawn(function()
			task.wait(i * 0.25)
			walkActor(g, Vector3.new(16, 0, gz + (if i == 1 then -1.2 else 1.2)), 13)
			walkActor(g, Vector3.new(2, 0, gz + (if i == 1 then -1.2 else 1.2)), 13)
		end)
	end
	walkPlayer(Vector3.new(18, 6, gz), 2.5)
	walkPlayer(Vector3.new(4, 6, gz), 2)
	fadeBlack(0, 0.4)

	-- Cut: the escort reaches the harbor road, just short of the Sculptor.
	local spot = payload.sculptorSpot :: CFrame?
	if spot then
		local start = spot * CFrame.new(0, 0, 9)
		local root = rootPart()
		if root then
			root.CFrame = CFrame.lookAt(start.Position + Vector3.new(0, 2, 0), spot.Position + Vector3.new(0, 2, 0))
		end
		for i, g in guards do
			g.clone:PivotTo(start * CFrame.new(if i == 1 then -3 else 3, 0.1, 2.5))
		end
		for i, g in guards do
			task.spawn(walkActor, g, (spot * CFrame.new(if i == 1 then -3.5 else 3.5, 0, 2)).Position, 9)
		end
	end
	fadeBlack(1, 0.5)
	sculptorBeat(payload, guards)
	task.wait(0.6)
	for _, g in guards do
		release(g)
	end
	setCinematic(false)
	playing = false
end

local function sculpt(payload: { [string]: any })
	playing = true
	setCinematic(true)
	sculptorBeat(payload, {})
	setCinematic(false)
	playing = false
end

------------------------------------------------------------------------------------
-- Dialogue card
------------------------------------------------------------------------------------

local function showDialog(payload: { speaker: string, lines: { string }, canBoard: boolean, nextName: string?, nextColor: Color3? })
	if playing then
		return
	end
	dialogCard.Visible = true
	local speaker = dialogCard:FindFirstChild("Speaker") :: TextLabel
	local body = dialogCard:FindFirstChild("Body") :: TextLabel
	local buttons = dialogCard:FindFirstChild("Buttons") :: Frame
	speaker.Text = payload.speaker
	for _, b in buttons:GetChildren() do
		if b:IsA("TextButton") then
			b:Destroy()
		end
	end
	local function button(text: string, color: Color3, order: number, onClick: () -> ())
		local b = UICreate("TextButton", {
			Size = UDim2.new(0.5, -6, 1, 0),
			LayoutOrder = order,
			BackgroundColor3 = color,
			Text = text,
			TextScaled = true,
			Font = Theme.Font,
			TextColor3 = if color == Theme.Background then Theme.TextPrimary else Theme.Background,
			Parent = buttons,
		}, {
			UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }),
			UICreate("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }),
		}) :: TextButton
		b.Activated:Connect(onClick)
	end
	local index = 0
	local function nextLine()
		index += 1
		local line = payload.lines[index]
		for _, b in buttons:GetChildren() do
			if b:IsA("TextButton") then
				b:Destroy()
			end
		end
		if not line then
			dialogCard.Visible = false
			return
		end
		body.Text = line
		body.MaxVisibleGraphemes = 0
		task.spawn(function()
			for n = 1, utf8.len(line) or #line do
				if body.Text ~= line then
					return
				end
				body.MaxVisibleGraphemes = n
				task.wait(0.018)
			end
			body.MaxVisibleGraphemes = -1
		end)
		if index < #payload.lines then
			button("Next", Theme.Accent, 1, nextLine)
			button("Close", Theme.Background, 2, function()
				dialogCard.Visible = false
			end)
		elseif payload.canBoard then
			button("⛵ Set sail", payload.nextColor or Theme.Success, 1, function()
				dialogCard.Visible = false
				Net.get(RemoteNames.Events.RequestBoardShip):FireServer("board")
			end)
			button("Not yet", Theme.Background, 2, function()
				dialogCard.Visible = false
			end)
		else
			button("Farewell", Theme.Background, 1, function()
				dialogCard.Visible = false
			end)
		end
	end
	nextLine()
end

------------------------------------------------------------------------------------

local function build()
	gui = UICreate("ScreenGui", {
		Name = "Cutscene",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 90,
		Parent = player:WaitForChild("PlayerGui"),
	}) :: ScreenGui
	topBar = UICreate("Frame", { Name = "TopBar", Size = UDim2.new(1, 0, 0, 0), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Parent = gui }) :: Frame
	bottomBar = UICreate("Frame", { Name = "BottomBar", AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 0), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Parent = gui }) :: Frame
	flash = UICreate("Frame", { Name = "Flash", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 5, Parent = gui }) :: Frame
	blackout = UICreate("Frame", { Name = "Blackout", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 10, Parent = gui }) :: Frame
	blackText = UICreate("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.8, 0, 0, 44),
		BackgroundTransparency = 1,
		Text = "",
		TextTransparency = 1,
		TextScaled = true,
		Font = Enum.Font.GothamBlack,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 11,
		Parent = blackout,
	}) :: TextLabel
	banner = UICreate("Frame", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.24),
		Size = UDim2.fromOffset(600, 120),
		BackgroundColor3 = Color3.fromRGB(12, 12, 16),
		BackgroundTransparency = 0.15,
		Visible = false,
		ZIndex = 6,
		Parent = gui,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 16) }),
		UICreate("UIStroke", { Thickness = 3, Color = Theme.Accent }),
		UICreate("UIScale", { Name = "Pop", Scale = 1 }),
		UICreate("TextLabel", { Name = "Title", Position = UDim2.fromOffset(12, 10), Size = UDim2.new(1, -24, 0, 62), BackgroundTransparency = 1, TextScaled = true, Font = Enum.Font.GothamBlack, ZIndex = 7 }),
		UICreate("TextLabel", { Name = "Subtitle", Position = UDim2.fromOffset(12, 76), Size = UDim2.new(1, -24, 0, 32), BackgroundTransparency = 1, TextScaled = true, Font = Theme.Font, TextColor3 = Theme.TextPrimary, ZIndex = 7 }),
	}) :: Frame
	Dock.autoScale(banner)

	dialogCard = UICreate("Frame", {
		Name = "Dialog",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(540, 178),
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 0.04,
		Visible = false,
		Parent = gui,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 14) }),
		UICreate("UIStroke", { Color = Color3.fromRGB(190, 195, 205), Transparency = 0.4, Thickness = 2 }),
		UICreate("TextLabel", { Name = "Speaker", Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -32, 0, 24), BackgroundTransparency = 1, Font = Theme.Font, TextSize = 18, TextColor3 = Color3.fromRGB(205, 210, 220), TextXAlignment = Enum.TextXAlignment.Left }),
		UICreate("TextLabel", { Name = "Body", Position = UDim2.fromOffset(16, 38), Size = UDim2.new(1, -32, 0, 76), BackgroundTransparency = 1, Font = Theme.FontRegular, TextSize = 16, TextWrapped = true, TextColor3 = Theme.TextPrimary, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top }),
		UICreate("Frame", { Name = "Buttons", Position = UDim2.new(0, 16, 1, -58), Size = UDim2.new(1, -32, 0, 46), BackgroundTransparency = 1 }, {
			UICreate("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder }),
		}),
	}) :: Frame
	Dock.autoScale(dialogCard)
end

-- Gentle idle animation on the dock NPCs (local only).
local function animateDockNpcs()
	task.spawn(function()
		local dock = Workspace:WaitForChild("GeneratedWorld", 30)
		dock = dock and dock:WaitForChild("ShipDock", 30)
		if not dock then
			return
		end
		task.wait(1)
		for _, child in dock:GetChildren() do
			if child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") then
				playAnim(child, IDLE_ANIM, true)
			end
		end
	end)
end

function ShipCutsceneController.start()
	build()
	-- Arriving by ship: stay black until the server starts the arrival.
	local ok, data = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	if ok and type(data) == "table" and (data :: any).arrival == "ship" then
		blackout.BackgroundTransparency = 0
		task.delay(20, function()
			if not playing and blackout.BackgroundTransparency < 0.5 then
				fadeBlack(1, 0.6)
			end
		end)
	end

	Net.get(RemoteNames.Events.CaptainDialog).OnClientEvent:Connect(showDialog)
	Net.get(RemoteNames.Events.ShipCutscene).OnClientEvent:Connect(function(payload)
		-- Studio plays the arrival right after the departure: wait for it to finish.
		local waited = 0
		while playing and waited < 10 do
			waited += task.wait(0.1)
		end
		if playing then
			return
		end
		dialogCard.Visible = false
		local handler = if payload.phase == "depart" then depart elseif payload.phase == "arrive" then arrive else sculpt
		task.spawn(function()
			local success, err = pcall(handler, payload)
			if not success then
				warn("[ShipCutscene]", err)
				playing = false
				fadeBlack(1, 0.3)
				setCinematic(false)
			end
		end)
	end)
	Net.get(RemoteNames.Events.WorldTravelDenied).OnClientEvent:Connect(function()
		if not playing and blackout.BackgroundTransparency < 0.5 then
			fadeBlack(1, 0.5)
			setCinematic(false)
		end
	end)
	animateDockNpcs()
end

return ShipCutsceneController
