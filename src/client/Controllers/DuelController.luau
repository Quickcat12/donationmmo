--!strict
-- Duel UI:
--   Arena card    - walk into an arena: challenge anyone else there (or see the duel in
--                   progress, if it's busy)
--   Invite        - someone challenged you: Accept / Decline
--   Match HUD     - countdown, 2:00 timer, both health bars, damage dealt, forfeit
--   Result        - VICTORY / DEFEAT / TIE with what it paid or cost
--   Trainer       - opened by an Arena Trainer: spend Tokens on duel stats

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DuelConfig = require(Shared.Config.DuelConfig)
local ArenaGeometry = require(Shared.Util.ArenaGeometry)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local UICreate = require(Shared.Util.UICreate)
local Theme = require(Shared.Util.Theme)

local Dock = require(script.Parent.Parent.Dock)
local CombatController = require(script.Parent.CombatController)

local player = Players.LocalPlayer

local DuelController = {}

local gui: ScreenGui
local arenaCard: Frame
local arenaList: Frame
local arenaTitle: TextLabel
local inviteCard: Frame
local hud: Frame
local countdownLabel: TextLabel
local resultCard: Frame
local trainerPanel: Frame

local busy: { [string]: { a: string, b: string, endsAt: number } } = {}
local currentMatch: { [string]: any }? = nil
local requestEvent: RemoteEvent

local function fmtTime(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function rootPos(p: Player): Vector3?
	local c = p.Character
	local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
	return r and r.Position
end

local function label(props: { [string]: any }): TextLabel
	props.BackgroundTransparency = props.BackgroundTransparency or 1
	props.Font = props.Font or Theme.Font
	props.TextColor3 = props.TextColor3 or Theme.TextPrimary
	return UICreate("TextLabel", props) :: TextLabel
end

local function button(text: string, color: Color3, parent: Instance, onClick: () -> (), size: UDim2?): TextButton
	local b = UICreate("TextButton", {
		Size = size or UDim2.fromOffset(110, 34),
		BackgroundColor3 = color,
		Text = text,
		TextScaled = true,
		Font = Theme.Font,
		TextColor3 = if color == Theme.Background or color == Theme.PanelLight then Theme.TextPrimary else Theme.Background,
		Parent = parent,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }),
		UICreate("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }),
	}) :: TextButton
	b.Activated:Connect(onClick)
	return b
end

------------------------------------------------------------------------------------
-- Arena card
------------------------------------------------------------------------------------

local lastListKey = "-"

local function refreshArenaCard()
	local me = rootPos(player)
	local arena = me and ArenaGeometry.find(me, 6)
	if not arena or currentMatch then
		arenaCard.Visible = false
		lastListKey = "-"
		return
	end
	arenaCard.Visible = true
	local b = busy[arena.id]
	if b then
		arenaTitle.Text = `⚔️ {arena.name} · {b.a} vs {b.b} · {fmtTime(b.endsAt - Workspace:GetServerTimeNow())}`
	else
		arenaTitle.Text = `⚔️ {arena.name} · challenge someone here`
	end
	local others = {}
	if not b then
		for _, other in Players:GetPlayers() do
			local pos = if other ~= player then rootPos(other) else nil
			if pos and ArenaGeometry.contains(arena, pos, 30) then
				table.insert(others, other)
			end
		end
	end
	local key = (if b then "busy" else "") .. table.concat((function()
		local names = {}
		for _, o in others do
			table.insert(names, o.Name)
		end
		return names
	end)(), ",")
	if key == lastListKey then
		return
	end
	lastListKey = key
	for _, child in arenaList:GetChildren() do
		if child:IsA("Frame") or child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	if b then
		label({ Size = UDim2.new(1, 0, 0, 24), Text = "Duel in progress - watch from the stands!", TextSize = 13, TextColor3 = Theme.TextSecondary, Parent = arenaList })
	elseif #others == 0 then
		label({ Size = UDim2.new(1, 0, 0, 36), Text = "Nobody else here yet. Bring a friend - equip a weapon from Shop first!", TextWrapped = true, TextSize = 12, TextColor3 = Theme.TextSecondary, Parent = arenaList })
	end
	for i, other in others do
		if i > 4 then
			break
		end
		local row = UICreate("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = i, Parent = arenaList }) :: Frame
		label({ Size = UDim2.new(1, -110, 1, 0), Text = other.DisplayName, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, Parent = row })
		local b2 = button("⚔️ Challenge", Theme.Accent, row, function()
			requestEvent:FireServer("challenge", other)
		end, UDim2.fromOffset(104, 30))
		b2.AnchorPoint = Vector2.new(1, 0.5)
		b2.Position = UDim2.new(1, 0, 0.5, 0)
	end
end

------------------------------------------------------------------------------------
-- Invite
------------------------------------------------------------------------------------

local inviteFrom: Player? = nil

local function showInvite(from: Player, arenaName: string, expires: number)
	inviteFrom = from
	local text = inviteCard:FindFirstChild("Text") :: TextLabel
	text.Text = `⚔️ {from.DisplayName} challenges you to a duel at {arenaName}!`
	inviteCard.Visible = true
	task.spawn(function()
		while inviteCard.Visible and inviteFrom == from do
			local left = expires - Workspace:GetServerTimeNow()
			if left <= 0 then
				inviteCard.Visible = false
				break
			end
			task.wait(0.25)
		end
	end)
end

------------------------------------------------------------------------------------
-- Match HUD
------------------------------------------------------------------------------------

local function setBar(side: string, value: number, max: number, damage: number, name: string)
	local frame = hud:FindFirstChild(side) :: Frame
	local fill = frame:FindFirstChild("Fill") :: Frame
	local text = frame:FindFirstChild("Name") :: TextLabel
	local dmg = frame:FindFirstChild("Damage") :: TextLabel
	TweenService:Create(fill, TweenInfo.new(0.15), { Size = UDim2.fromScale(math.clamp(value / math.max(max, 1), 0, 1), 1) }):Play()
	text.Text = `{name}  {math.floor(value)}/{math.floor(max)}`
	dmg.Text = `⚔️ {math.floor(damage)} dmg`
end

local underlay: { ScreenGui } = {}
local function hideLobbyUi(hide: boolean)
	local playerGui = player:WaitForChild("PlayerGui")
	if hide then
		underlay = {}
		for _, name in { "Dock", "DailyStreak", "LiveFeed" } do
			local g = playerGui:FindFirstChild(name)
			if g and g:IsA("ScreenGui") and g.Enabled then
				g.Enabled = false
				table.insert(underlay, g)
			end
		end
	else
		for _, g in underlay do
			g.Enabled = true
		end
		underlay = {}
	end
end

local function onMatch(payload: { [string]: any })
	local first = currentMatch == nil
	currentMatch = payload
	CombatController.setMatch(payload)
	if first then
		hideLobbyUi(true)
		arenaCard.Visible = false
		inviteCard.Visible = false
	end
	hud.Visible = true
	local opponent = payload.opponent :: Player?
	setBar("Me", payload.myHealth, payload.myMax, payload.myDamage, player.DisplayName)
	setBar("Them", payload.theirHealth, payload.theirMax, payload.theirDamage, opponent and opponent.DisplayName or "?")
	local shield = hud:FindFirstChild("Shield") :: TextLabel
	shield.Text = if (payload.myShield or 0) > 0 then `🔷 Pulse shield {math.floor(payload.myShield)}` else ""
end

local function showResult(payload: { [string]: any })
	currentMatch = nil
	CombatController.setMatch(nil)
	hud.Visible = false
	countdownLabel.Visible = false
	hideLobbyUi(false)
	local title = resultCard:FindFirstChild("Title") :: TextLabel
	local detail = resultCard:FindFirstChild("Detail") :: TextLabel
	local reasons = { knockout = "Knockout!", time = "Time! Most damage wins.", escape = "Opponent left the arena.", forfeit = "Forfeit.", left = "Opponent left the game." }
	if payload.result == "win" then
		title.Text = "VICTORY"
		title.TextColor3 = Color3.fromRGB(255, 215, 90)
	elseif payload.result == "loss" then
		title.Text = "DEFEAT"
		title.TextColor3 = Color3.fromRGB(255, 100, 100)
	else
		title.Text = "TIE"
		title.TextColor3 = Theme.TextPrimary
	end
	detail.Text = `{reasons[payload.reason] or ""}  You dealt {math.floor(payload.myDamage)} · took {math.floor(payload.theirDamage)}\n{payload.detail}`
	local scale = resultCard:FindFirstChild("Pop") :: UIScale
	scale.Scale = 0.3
	resultCard.Visible = true
	TweenService:Create(scale, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(4.5, function()
		resultCard.Visible = false
	end)
end

------------------------------------------------------------------------------------
-- Trainer
------------------------------------------------------------------------------------

local function renderTrainer(state: { [string]: any })
	local list = trainerPanel:FindFirstChild("List") :: Frame
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local header = trainerPanel:FindFirstChild("Header") :: TextLabel
	local record = state.record or { wins = 0, losses = 0, ties = 0 }
	header.Text = `{state.rank} can train each stat to level {state.cap} · 💰 {state.tokens} · Record {record.wins}W {record.losses}L {record.ties}T`
	for i, stat in DuelConfig.Stats do
		local level = (state.stats or {})[stat.id] or 0
		local maxed = level >= state.cap
		local cost = DuelConfig.statCost(level)
		local row = UICreate("Frame", { Size = UDim2.new(1, 0, 0, 62), LayoutOrder = i, BackgroundColor3 = Theme.PanelLight, Parent = list }, {
			UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }),
		}) :: Frame
		label({ Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -160, 0, 22), Text = `{stat.icon} {stat.name}  ·  Lv {level}/{state.cap}`, TextSize = 16, TextXAlignment = Enum.TextXAlignment.Left, Parent = row })
		label({ Position = UDim2.fromOffset(12, 30), Size = UDim2.new(1, -160, 0, 26), Text = `{stat.description} ({stat.perLevel} per level)`, Font = Theme.FontRegular, TextSize = 12, TextWrapped = true, TextColor3 = Theme.TextSecondary, TextXAlignment = Enum.TextXAlignment.Left, Parent = row })
		local b = button(if maxed then "Maxed" else `💰 {cost}`, if maxed then Theme.Background else Theme.Accent, row, function()
			if not maxed then
				Net.get(RemoteNames.Events.TrainerAction):FireServer("upgrade", stat.id)
			end
		end, UDim2.fromOffset(130, 40))
		b.AnchorPoint = Vector2.new(1, 0.5)
		b.Position = UDim2.new(1, -10, 0.5, 0)
	end
end

------------------------------------------------------------------------------------

local function build()
	gui = UICreate("ScreenGui", { Name = "Duel", ResetOnSpawn = false, DisplayOrder = 30, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = player:WaitForChild("PlayerGui") }) :: ScreenGui

	arenaCard = UICreate("Frame", {
		Name = "ArenaCard",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -12, 1, -170),
		Size = UDim2.fromOffset(330, 190),
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 0.06,
		Visible = false,
		Parent = gui,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 12) }),
		UICreate("UIStroke", { Color = Theme.Accent, Transparency = 0.5, Thickness = 1.5 }),
	}) :: Frame
	arenaTitle = label({ Position = UDim2.fromOffset(12, 8), Size = UDim2.new(1, -24, 0, 22), TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Theme.Accent, Parent = arenaCard })
	arenaList = UICreate("Frame", { Position = UDim2.fromOffset(12, 36), Size = UDim2.new(1, -24, 1, -44), BackgroundTransparency = 1, Parent = arenaCard }, {
		UICreate("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	}) :: Frame
	Dock.autoScale(arenaCard)

	inviteCard = UICreate("Frame", {
		Name = "Invite",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 120),
		Size = UDim2.fromOffset(440, 120),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		Parent = gui,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 14) }),
		UICreate("UIStroke", { Color = Color3.fromRGB(255, 120, 90), Thickness = 2 }),
	}) :: Frame
	label({ Name = "Text", Position = UDim2.fromOffset(14, 10), Size = UDim2.new(1, -28, 0, 50), TextScaled = true, TextWrapped = true, Parent = inviteCard })
	local inviteButtons = UICreate("Frame", { Position = UDim2.new(0, 14, 1, -50), Size = UDim2.new(1, -28, 0, 40), BackgroundTransparency = 1, Parent = inviteCard }, {
		UICreate("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 12), HorizontalAlignment = Enum.HorizontalAlignment.Center }),
	})
	button("Accept", Theme.Success, inviteButtons, function()
		inviteCard.Visible = false
		if inviteFrom then
			requestEvent:FireServer("respond", inviteFrom, true)
		end
	end, UDim2.fromOffset(170, 40))
	button("Decline", Theme.PanelLight, inviteButtons, function()
		inviteCard.Visible = false
		if inviteFrom then
			requestEvent:FireServer("respond", inviteFrom, false)
		end
	end, UDim2.fromOffset(170, 40))
	Dock.autoScale(inviteCard)

	hud = UICreate("Frame", {
		Name = "MatchHud",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(640, 92),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	}) :: Frame
	label({ Name = "Timer", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromOffset(110, 44), BackgroundTransparency = 0.15, BackgroundColor3 = Theme.Background, Text = "2:00", TextScaled = true, Font = Enum.Font.GothamBlack, Parent = hud }).Parent = hud
	for _, side in { "Me", "Them" } do
		local left = side == "Me"
		local frame = UICreate("Frame", {
			Name = side,
			AnchorPoint = Vector2.new(if left then 0 else 1, 0),
			Position = UDim2.fromScale(if left then 0 else 1, 0),
			Size = UDim2.fromOffset(255, 26),
			BackgroundColor3 = Theme.Background,
			BackgroundTransparency = 0.2,
			Parent = hud,
		}, {
			UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }),
			UICreate("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = if left then Color3.fromRGB(90, 210, 120) else Color3.fromRGB(230, 90, 90) }, { UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }) }),
		}) :: Frame
		label({ Name = "Name", Size = UDim2.fromScale(1, 1), Text = "", TextScaled = true, ZIndex = 2, TextStrokeTransparency = 0.4, Parent = frame })
		label({ Name = "Damage", Position = UDim2.new(0, 0, 1, 4), Size = UDim2.new(1, 0, 0, 18), Text = "", TextScaled = true, TextColor3 = Color3.fromRGB(255, 220, 150), TextXAlignment = if left then Enum.TextXAlignment.Left else Enum.TextXAlignment.Right, Parent = frame })
	end
	label({ Name = "Shield", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 50), Size = UDim2.fromOffset(240, 18), Text = "", TextScaled = true, TextColor3 = Color3.fromRGB(130, 220, 255), Parent = hud })
	local forfeit = button("Forfeit", Theme.PanelLight, hud, function()
		requestEvent:FireServer("forfeit")
	end, UDim2.fromOffset(76, 22))
	forfeit.AnchorPoint = Vector2.new(0.5, 0)
	forfeit.Position = UDim2.new(0.5, 0, 0, 70)
	Dock.autoScale(hud)

	countdownLabel = label({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.38), Size = UDim2.fromOffset(300, 120), Text = "", TextScaled = true, Font = Enum.Font.GothamBlack, TextColor3 = Color3.fromRGB(255, 220, 120), TextStrokeTransparency = 0.2, Visible = false, Parent = gui })

	resultCard = UICreate("Frame", {
		Name = "Result",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromOffset(520, 130),
		BackgroundColor3 = Theme.Background,
		BackgroundTransparency = 0.1,
		Visible = false,
		Parent = gui,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 16) }),
		UICreate("UIStroke", { Color = Theme.Accent, Thickness = 2 }),
		UICreate("UIScale", { Name = "Pop" }),
	}) :: Frame
	label({ Name = "Title", Position = UDim2.fromOffset(12, 8), Size = UDim2.new(1, -24, 0, 64), TextScaled = true, Font = Enum.Font.GothamBlack, Parent = resultCard })
	label({ Name = "Detail", Position = UDim2.fromOffset(12, 74), Size = UDim2.new(1, -24, 0, 48), TextScaled = true, TextWrapped = true, Font = Theme.FontRegular, Parent = resultCard })
	Dock.autoScale(resultCard)

	-- Trainer window (a modal like every other menu; opened by the Trainer NPC).
	local hudGui = player:WaitForChild("PlayerGui"):WaitForChild("HUD")
	trainerPanel = UICreate("Frame", {
		Name = "TrainerPanel",
		Size = UDim2.fromOffset(640, 440),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		Parent = hudGui,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 12) }),
	}) :: Frame
	label({ Position = UDim2.fromOffset(14, 10), Size = UDim2.new(1, -70, 0, 30), Text = "🏋️ Arena Trainer", TextSize = 22, TextXAlignment = Enum.TextXAlignment.Left, Parent = trainerPanel })
	label({ Name = "Header", Position = UDim2.fromOffset(14, 42), Size = UDim2.new(1, -28, 0, 20), Text = "", TextSize = 13, TextColor3 = Theme.Accent, TextXAlignment = Enum.TextXAlignment.Left, Parent = trainerPanel })
	UICreate("Frame", { Name = "List", Position = UDim2.fromOffset(14, 70), Size = UDim2.new(1, -28, 0, 280), BackgroundTransparency = 1, Parent = trainerPanel }, {
		UICreate("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	label({
		Position = UDim2.new(0, 14, 1, -84),
		Size = UDim2.new(1, -28, 0, 76),
		Text = "Combat: Attack (M1) chains combos, Heavy (E) launches, Dash (Q) - locked on: push toward to close in, sideways to circle, back to escape. Block (F), Lock-on (T), Space double/triple jumps. Most damage after 2:00 wins; a knockout wins outright.",
		TextWrapped = true,
		Font = Theme.FontRegular,
		TextSize = 12,
		TextColor3 = Theme.TextSecondary,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = trainerPanel,
	})
	Dock.registerPanel(trainerPanel)
end

function DuelController.start()
	build()
	requestEvent = Net.get(RemoteNames.Events.DuelRequest)
	Net.get(RemoteNames.Events.DuelState).OnClientEvent:Connect(function(payload: { [string]: any })
		if payload.type == "arenas" then
			busy = payload.busy or {}
			lastListKey = "-"
		elseif payload.type == "invite" then
			showInvite(payload.from, payload.arenaName, payload.expires)
		elseif payload.type == "match" then
			onMatch(payload)
		elseif payload.type == "end" then
			showResult(payload)
		end
	end)
	Net.get(RemoteNames.Events.TrainerState).OnClientEvent:Connect(function(state: { [string]: any })
		renderTrainer(state)
		if state.open then
			trainerPanel.Visible = true
		end
	end)

	-- Timer, countdown and the arena card, a few times a second.
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if currentMatch then
			local now = Workspace:GetServerTimeNow()
			local timer = hud:FindFirstChild("Timer") :: TextLabel
			if now < currentMatch.fightAt then
				countdownLabel.Visible = true
				countdownLabel.Text = tostring(math.ceil(currentMatch.fightAt - now))
				timer.Text = fmtTime(DuelConfig.MatchSeconds)
			else
				if countdownLabel.Visible and now - currentMatch.fightAt < 0.8 then
					countdownLabel.Text = "FIGHT!"
				else
					countdownLabel.Visible = false
				end
				timer.Text = fmtTime(currentMatch.endsAt - now)
				timer.TextColor3 = if currentMatch.endsAt - now < 15 then Color3.fromRGB(255, 110, 110) else Theme.TextPrimary
			end
		end
		if acc >= 0.4 then
			acc = 0
			refreshArenaCard()
		end
	end)
end

return DuelController
