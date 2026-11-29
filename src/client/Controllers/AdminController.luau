--!strict
-- The staff panel. Only appears (a "Staff" dock button) for players the server marked
-- IsAdmin; every button just sends an AdminCommand, and the server decides whether the
-- caller is allowed - this file holds no authority of its own.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RankConfig = require(Shared.Config.RankConfig)
local WorldConfig = require(Shared.Config.WorldConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local UICreate = require(Shared.Util.UICreate)
local Theme = require(Shared.Util.Theme)

local Dock = require(script.Parent.Parent.Dock)

local player = Players.LocalPlayer

local AdminController = {}

local STAFF_COLOR = Color3.fromRGB(240, 90, 90)

local built = false

local function sectionLabel(text: string, order: number, parent: Instance)
	UICreate("TextLabel", {
		Size = UDim2.new(1, 0, 0, 18),
		LayoutOrder = order,
		BackgroundTransparency = 1,
		Text = text,
		Font = Theme.Font,
		TextSize = 12,
		TextColor3 = Theme.TextSecondary,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = parent,
	})
end

local function grid(order: number, cell: Vector2, parent: Instance): Frame
	return UICreate("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order,
		BackgroundTransparency = 1,
		Parent = parent,
	}, {
		UICreate("UIGridLayout", {
			CellSize = UDim2.fromOffset(cell.X, cell.Y),
			CellPadding = UDim2.fromOffset(6, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	}) :: Frame
end

local function button(text: string, color: Color3, parent: Instance, order: number, onClick: () -> ()): TextButton
	local b = UICreate("TextButton", {
		LayoutOrder = order,
		BackgroundColor3 = color,
		Text = text,
		Font = Theme.Font,
		TextSize = 13,
		TextColor3 = Theme.Background,
		AutoButtonColor = true,
		Parent = parent,
	}, { UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }) }) :: TextButton
	b.Activated:Connect(onClick)
	return b
end

local function textBox(placeholder: string, order: number, parent: Instance): TextBox
	return UICreate("TextBox", {
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = order,
		BackgroundColor3 = Theme.Background,
		PlaceholderText = placeholder,
		Text = "",
		ClearTextOnFocus = false,
		Font = Theme.FontRegular,
		TextSize = 14,
		TextColor3 = Theme.TextPrimary,
		PlaceholderColor3 = Theme.TextSecondary,
		Parent = parent,
	}, { UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }) }) :: TextBox
end

local function build()
	if built then
		return
	end
	built = true
	local playerGui = player:WaitForChild("PlayerGui")
	local hud = (playerGui:FindFirstChild("HUD") :: ScreenGui?)
		or (UICreate("ScreenGui", { Name = "HUD", ResetOnSpawn = false, Parent = playerGui }) :: ScreenGui)
	local commandEvent = Net.get(RemoteNames.Events.AdminCommand)

	local panel = UICreate("Frame", {
		Name = "AdminPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 18),
		Size = UDim2.fromOffset(400, 520),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		Parent = hud,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 12) }),
		UICreate("UIStroke", { Color = STAFF_COLOR, Transparency = 0.4, Thickness = 2 }),
		UICreate("TextLabel", {
			Size = UDim2.new(1, -20, 0, 32),
			Position = UDim2.fromOffset(10, 8),
			BackgroundTransparency = 1,
			Text = "🛡️ Staff Panel",
			Font = Theme.Font,
			TextSize = 20,
			TextColor3 = STAFF_COLOR,
		}),
	}) :: Frame

	local scroll = UICreate("ScrollingFrame", {
		Position = UDim2.fromOffset(12, 46),
		Size = UDim2.new(1, -24, 1, -86),
		BackgroundTransparency = 1,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = panel,
	}, {
		UICreate("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	}) :: ScrollingFrame

	local resultLabel = UICreate("TextLabel", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -8),
		Size = UDim2.new(1, -24, 0, 30),
		BackgroundTransparency = 1,
		Text = "Pick a player, then an action.",
		TextWrapped = true,
		Font = Theme.FontRegular,
		TextSize = 13,
		TextColor3 = Theme.TextSecondary,
		Parent = panel,
	}) :: TextLabel

	-- Target: a name box plus tappable chips for everyone in the server.
	sectionLabel("PLAYER", 1, scroll)
	local targetBox = textBox("Player name (blank = you, for worlds)", 2, scroll)
	local chips = UICreate("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, 36),
		LayoutOrder = 3,
		BackgroundTransparency = 1,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 4,
		Parent = scroll,
	}, {
		UICreate("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }),
	}) :: ScrollingFrame

	local function refreshChips()
		for _, child in chips:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		for _, p in Players:GetPlayers() do
			local chip = UICreate("TextButton", {
				Size = UDim2.fromOffset(0, 30),
				AutomaticSize = Enum.AutomaticSize.X,
				BackgroundColor3 = Theme.PanelLight,
				Text = `  {p.Name}  `,
				Font = Theme.Font,
				TextSize = 13,
				TextColor3 = (p:GetAttribute("RankColor") :: Color3?) or Theme.TextPrimary,
				Parent = chips,
			}, { UICreate("UICorner", { CornerRadius = UDim.new(1, 0) }) }) :: TextButton
			chip.Activated:Connect(function()
				targetBox.Text = p.Name
			end)
		end
	end
	refreshChips()
	Players.PlayerAdded:Connect(refreshChips)
	Players.PlayerRemoving:Connect(function()
		task.defer(refreshChips)
	end)

	sectionLabel("VALUE", 4, scroll)
	local valueBox = textBox("Amount / level / title / message", 5, scroll)

	local function send(command: string, value: any?)
		resultLabel.Text = "…"
		resultLabel.TextColor3 = Theme.TextSecondary
		commandEvent:FireServer(command, targetBox.Text, if value ~= nil then value else valueBox.Text)
	end

	sectionLabel("ACTIONS", 6, scroll)
	local actions = grid(7, Vector2.new(116, 36), scroll)
	type ActionSpec = { label: string, command: string, color: Color3 }
	local spec: { ActionSpec } = {
		{ label = "Go To", command = "goto", color = Theme.Accent },
		{ label = "Bring", command = "bring", color = Theme.Accent },
		{ label = "Add XP", command = "addXp", color = Theme.Success },
		{ label = "Set XP", command = "setXp", color = Theme.Success },
		{ label = "Set Level", command = "setLevel", color = Theme.Success },
		{ label = "Give Title", command = "giveTitle", color = Color3.fromRGB(255, 190, 90) },
		{ label = "Give Tokens", command = "giveTokens", color = Color3.fromRGB(255, 210, 90) },
		{ label = "Give Item", command = "giveItem", color = Color3.fromRGB(255, 150, 90) },
		{ label = "Start Event", command = "event", color = Color3.fromRGB(255, 205, 70) },
		{ label = "Announce", command = "announce", color = Color3.fromRGB(120, 200, 255) },
		{ label = "Bless Server", command = "blessing", color = Color3.fromRGB(200, 160, 255) },
		{ label = "Kick", command = "kick", color = Theme.Danger },
	}
	for i, entry in spec do
		button(entry.label, entry.color, actions, i, function()
			send(entry.command)
		end)
	end

	sectionLabel("SET RANK", 8, scroll)
	local ranks = grid(9, Vector2.new(84, 32), scroll)
	for i, rank in RankConfig.Ranks do
		button(rank.name, rank.color, ranks, i, function()
			send("setRank", rank.name)
		end)
	end

	sectionLabel("SEND TO WORLD (bypasses level gate)", 10, scroll)
	local worlds = grid(11, Vector2.new(176, 32), scroll)
	for i, world in WorldConfig.Worlds do
		button(`{world.order}. {world.displayName}`, Theme.PanelLight, worlds, i, function()
			send("sendWorld", world.id)
		end).TextColor3 = Theme.TextPrimary
	end

	Net.get(RemoteNames.Events.AdminResult).OnClientEvent:Connect(function(result)
		resultLabel.Text = tostring(result.text)
		resultLabel.TextColor3 = result.ok and Theme.Success or Theme.Danger
	end)

	Dock.addButton({
		id = "Staff",
		icon = "🛡️",
		label = "Staff",
		order = 99,
		accent = STAFF_COLOR,
		panel = panel,
	})
end

function AdminController.start()
	if player:GetAttribute("IsAdmin") == true then
		build()
	end
	player:GetAttributeChangedSignal("IsAdmin"):Connect(function()
		if player:GetAttribute("IsAdmin") == true then
			build()
		end
	end)
end

return AdminController
