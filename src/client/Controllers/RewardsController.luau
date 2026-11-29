--!strict
-- The Gifts panel (dock "Gifts" button): timed session gifts and the free spin wheel.
-- A red badge on the dock counts gifts/spins ready to claim - the "free stuff waiting"
-- nudge that keeps a session going for one more gift.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FunConfig = require(Shared.Config.FunConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local UICreate = require(Shared.Util.UICreate)
local Theme = require(Shared.Util.Theme)

local Dock = require(script.Parent.Parent.Dock)

local player = Players.LocalPlayer

local RewardsController = {}

local GIFT_COLOR = Color3.fromRGB(255, 120, 160)

local giftElapsedAt = 0 -- os.clock() when `elapsed` was received
local giftElapsed = 0
local claimed: { [number]: boolean } = {}
local spinState = { extra = 0, freeIn = 0, receivedAt = 0 }
local giftTiles: { { button: TextButton, label: TextLabel } } = {}
local spinButton: TextButton
local spinInfo: TextLabel
local wheel: Frame
local resultLabel: TextLabel
local spinningNow = false
local tickSound: Sound

local function clock(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then
		return string.format("%d:%02d:%02d", seconds // 3600, (seconds % 3600) // 60, seconds % 60)
	end
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function freeSpinIn(): number
	return spinState.freeIn - (os.clock() - spinState.receivedAt)
end

local function refresh()
	local elapsed = giftElapsed + (os.clock() - giftElapsedAt)
	local ready = 0
	for i, tier in FunConfig.Gifts do
		local tile = giftTiles[i]
		if not tile then
			continue
		end
		local wait = tier.minutes * 60 - elapsed
		if claimed[i] then
			tile.button.Text = "✓"
			tile.button.BackgroundColor3 = Theme.Background
			tile.button.TextColor3 = Theme.TextSecondary
		elseif wait <= 0 then
			ready += 1
			tile.button.Text = "CLAIM"
			tile.button.BackgroundColor3 = GIFT_COLOR
			tile.button.TextColor3 = Theme.Background
		else
			tile.button.Text = clock(wait)
			tile.button.BackgroundColor3 = Theme.Background
			tile.button.TextColor3 = Theme.TextSecondary
		end
	end
	local freeReady = freeSpinIn() <= 0
	local spins = spinState.extra + (freeReady and 1 or 0)
	if spinningNow then
		spinButton.Text = "Spinning..."
	elseif spins > 0 then
		spinButton.Text = `SPIN ({spins})`
	else
		spinButton.Text = `Free spin in {clock(freeSpinIn())}`
	end
	spinButton.BackgroundColor3 = (spins > 0 and not spinningNow) and Theme.Accent or Theme.Background
	spinButton.TextColor3 = (spins > 0 and not spinningNow) and Theme.Background or Theme.TextSecondary
	spinInfo.Text = if freeReady then "Free spin ready!" else `Next free spin in {clock(freeSpinIn())}`
	Dock.setBadge("Gifts", ready + spins)
end

local function buildWheel(parent: Instance)
	local holder = UICreate("Frame", {
		Size = UDim2.new(1, 0, 0, 230),
		LayoutOrder = 20,
		BackgroundTransparency = 1,
		Parent = parent,
	})
	wheel = UICreate("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 108),
		Size = UDim2.fromOffset(200, 200),
		BackgroundColor3 = Theme.Background,
		Parent = holder,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(1, 0) }),
		UICreate("UIStroke", { Color = Theme.Accent, Thickness = 3 }),
	}) :: Frame
	local count = #FunConfig.SpinRewards
	for i, reward in FunConfig.SpinRewards do
		-- Cards sit on a circle facing outward; rotating `wheel` turns them all together.
		local angle = (i - 1) / count * 360
		local rad = math.rad(angle)
		UICreate("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + 0.34 * math.sin(rad), 0.5 - 0.34 * math.cos(rad)),
			Size = UDim2.fromOffset(58, 40),
			Rotation = angle,
			BackgroundColor3 = reward.color,
			Text = reward.label,
			TextWrapped = true,
			TextScaled = true,
			Font = Theme.Font,
			TextColor3 = Color3.fromRGB(25, 20, 20),
			Parent = wheel,
		}, {
			UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }),
			UICreate("UIPadding", { PaddingLeft = UDim.new(0, 3), PaddingRight = UDim.new(0, 3), PaddingTop = UDim.new(0, 3), PaddingBottom = UDim.new(0, 3) }),
		})
	end
	UICreate("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(34, 34),
		BackgroundColor3 = Theme.Accent,
		Parent = wheel,
	}, { UICreate("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	-- Fixed pointer at the top.
	UICreate("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -6),
		Size = UDim2.fromOffset(30, 26),
		BackgroundTransparency = 1,
		Text = "▼",
		TextSize = 26,
		Font = Theme.Font,
		TextColor3 = Color3.fromRGB(255, 80, 90),
		ZIndex = 5,
		Parent = holder,
	})
	resultLabel = UICreate("TextLabel", {
		Position = UDim2.new(0, 0, 0, 212),
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
		Text = "",
		Font = Theme.Font,
		TextSize = 14,
		TextColor3 = Theme.Accent,
		Parent = holder,
	}) :: TextLabel
end

local function playSpin(index: number)
	spinningNow = true
	refresh()
	local count = #FunConfig.SpinRewards
	-- Land segment `index` under the top pointer after several full turns.
	local target = -((index - 1) / count * 360) + 360 * 6
	wheel.Rotation = wheel.Rotation % 360
	local tween = TweenService:Create(wheel, TweenInfo.new(4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Rotation = target })
	tween:Play()
	task.spawn(function()
		local last = wheel.Rotation
		while tween.PlaybackState == Enum.PlaybackState.Playing do
			if math.abs(wheel.Rotation - last) >= 360 / count then
				last = wheel.Rotation
				tickSound:Play()
			end
			task.wait()
		end
	end)
	tween.Completed:Wait()
	local reward = FunConfig.SpinRewards[index]
	resultLabel.Text = `You won {reward.label}!`
	spinningNow = false
	refresh()
end

local function build()
	local hud = player:WaitForChild("PlayerGui"):WaitForChild("HUD") :: ScreenGui
	tickSound = Instance.new("Sound")
	tickSound.SoundId = "rbxasset://sounds/volume_slider.ogg"
	tickSound.Volume = 0.35
	tickSound.Parent = SoundService

	local panel = UICreate("Frame", {
		Name = "GiftsPanel",
		Size = UDim2.fromOffset(380, 520),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		Parent = hud,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 12) }),
		UICreate("UIStroke", { Color = GIFT_COLOR, Transparency = 0.5, Thickness = 2 }),
		UICreate("TextLabel", {
			Size = UDim2.new(1, -20, 0, 30),
			Position = UDim2.fromOffset(10, 8),
			BackgroundTransparency = 1,
			Text = "🎁 Free Gifts",
			Font = Theme.Font,
			TextSize = 20,
			TextColor3 = Theme.TextPrimary,
		}),
	}) :: Frame

	local scroll = UICreate("ScrollingFrame", {
		Position = UDim2.fromOffset(12, 44),
		Size = UDim2.new(1, -24, 1, -54),
		BackgroundTransparency = 1,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = panel,
	}, {
		UICreate("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})

	UICreate("TextLabel", {
		Size = UDim2.new(1, 0, 0, 18),
		LayoutOrder = 1,
		BackgroundTransparency = 1,
		Text = "PLAYTIME GIFTS · stay to unlock each one",
		Font = Theme.Font,
		TextSize = 12,
		TextColor3 = Theme.TextSecondary,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = scroll,
	})
	local grid = UICreate("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		Parent = scroll,
	}, {
		UICreate("UIGridLayout", { CellSize = UDim2.fromOffset(80, 92), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	for i, tier in FunConfig.Gifts do
		local extra = if tier.spins then "+1 spin" elseif tier.xp then `+{tier.xp} XP` else ""
		local tile = UICreate("Frame", {
			LayoutOrder = i,
			BackgroundColor3 = Theme.PanelLight,
			Parent = grid,
		}, {
			UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }),
			UICreate("TextLabel", {
				Size = UDim2.new(1, 0, 0, 26),
				Position = UDim2.fromOffset(0, 4),
				BackgroundTransparency = 1,
				Text = "🎁",
				TextSize = 22,
				Font = Theme.Font,
			}),
			UICreate("TextLabel", {
				Size = UDim2.new(1, 0, 0, 16),
				Position = UDim2.fromOffset(0, 30),
				BackgroundTransparency = 1,
				Text = `💰 {tier.tokens}`,
				Font = Theme.Font,
				TextSize = 13,
				TextColor3 = Theme.Accent,
			}),
			UICreate("TextLabel", {
				Size = UDim2.new(1, 0, 0, 14),
				Position = UDim2.fromOffset(0, 46),
				BackgroundTransparency = 1,
				Text = extra,
				Font = Theme.FontRegular,
				TextSize = 11,
				TextColor3 = GIFT_COLOR,
			}),
		})
		local button = UICreate("TextButton", {
			Position = UDim2.new(0, 5, 1, -28),
			Size = UDim2.new(1, -10, 0, 24),
			Text = "",
			Font = Theme.Font,
			TextSize = 12,
			Parent = tile,
		}, { UICreate("UICorner", { CornerRadius = UDim.new(0, 6) }) }) :: TextButton
		button.Activated:Connect(function()
			Net.get(RemoteNames.Events.RequestClaimGift):FireServer(i)
		end)
		giftTiles[i] = { button = button, label = button :: any }
	end

	UICreate("TextLabel", {
		Size = UDim2.new(1, 0, 0, 18),
		LayoutOrder = 10,
		BackgroundTransparency = 1,
		Text = "FREE SPIN WHEEL · one free spin every 4 hours",
		Font = Theme.Font,
		TextSize = 12,
		TextColor3 = Theme.TextSecondary,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = scroll,
	})
	buildWheel(scroll)
	spinInfo = UICreate("TextLabel", {
		Size = UDim2.new(1, 0, 0, 16),
		LayoutOrder = 21,
		BackgroundTransparency = 1,
		Text = "",
		Font = Theme.FontRegular,
		TextSize = 12,
		TextColor3 = Theme.TextSecondary,
		Parent = scroll,
	}) :: TextLabel
	spinButton = UICreate("TextButton", {
		Size = UDim2.new(1, 0, 0, 42),
		LayoutOrder = 22,
		Text = "",
		Font = Theme.Font,
		TextSize = 16,
		Parent = scroll,
	}, { UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }) }) :: TextButton
	spinButton.Activated:Connect(function()
		if not spinningNow then
			Net.get(RemoteNames.Events.RequestSpin):FireServer()
		end
	end)

	Dock.addButton({ id = "Gifts", icon = "🎁", label = "Gifts", order = 2, accent = GIFT_COLOR, panel = panel })
end

function RewardsController.start()
	build()
	Net.get(RemoteNames.Events.GiftsUpdated).OnClientEvent:Connect(function(payload)
		giftElapsed = payload.elapsed
		giftElapsedAt = os.clock()
		claimed = {}
		for _, index in payload.claimed do
			claimed[index] = true
		end
		refresh()
	end)
	Net.get(RemoteNames.Events.SpinUpdated).OnClientEvent:Connect(function(payload)
		spinState = { extra = payload.extra, freeIn = payload.freeIn, receivedAt = os.clock() }
		refresh()
	end)
	Net.get(RemoteNames.Events.SpinResult).OnClientEvent:Connect(function(index: number)
		task.spawn(playSpin, index)
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			refresh()
		end
	end)
end

return RewardsController
