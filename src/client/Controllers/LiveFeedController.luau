--!strict
-- Makes the server feel alive: big banners for server events (Token Rain, XP Rush,
-- Treasure Hunt), a banner + sound for EVERY donation anyone makes, "+3 💰" popups and a
-- chime when you grab a Token orb, and spinning/bobbing orbs (animated locally so the
-- server sends nothing per frame).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local UICreate = require(Shared.Util.UICreate)
local Theme = require(Shared.Util.Theme)

local Dock = require(script.Parent.Parent.Dock)

local player = Players.LocalPlayer

local LiveFeedController = {}

local gui: ScreenGui
local feedStack: Frame
local orbSound: Sound
local rareSound: Sound
local cashSound: Sound
local eventSound: Sound

local function sound(id: string, volume: number): Sound
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.Parent = SoundService
	return s
end

local function showEvent(payload: { title: string, subtitle: string, color: Color3, seconds: number })
	eventSound:Play()
	local banner = UICreate("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromOffset(560, 104),
		BackgroundColor3 = Theme.Background,
		BackgroundTransparency = 0.1,
		Parent = gui,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 16) }),
		UICreate("UIStroke", { Color = payload.color, Thickness = 3 }),
		UICreate("UIScale", { Scale = 0.3 }),
		UICreate("TextLabel", {
			Size = UDim2.new(1, -20, 0, 54),
			Position = UDim2.fromOffset(10, 8),
			BackgroundTransparency = 1,
			Text = payload.title,
			Font = Enum.Font.GothamBlack,
			TextScaled = true,
			TextColor3 = payload.color,
		}),
		UICreate("TextLabel", {
			Size = UDim2.new(1, -20, 0, 28),
			Position = UDim2.fromOffset(10, 64),
			BackgroundTransparency = 1,
			Text = payload.subtitle,
			Font = Theme.Font,
			TextScaled = true,
			TextColor3 = Theme.TextPrimary,
		}),
	}) :: Frame
	Dock.autoScale(banner)
	local pop = banner:FindFirstChild("UIScale") :: UIScale
	TweenService:Create(pop, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(payload.seconds, function()
		local out = TweenService:Create(pop, TweenInfo.new(0.25), { Scale = 0 })
		out:Play()
		out.Completed:Wait()
		banner:Destroy()
	end)
end

local function showDonation(payload: { donorName: string, receiverName: string, robux: number, donorColor: Color3? })
	cashSound:Play()
	local big = payload.robux >= 100
	local card = UICreate("TextLabel", {
		Size = UDim2.new(1, 0, 0, big and 34 or 26),
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 0.1,
		Text = `💸 {payload.donorName} donated {payload.robux} R$ to {payload.receiverName}!`,
		Font = Theme.Font,
		TextSize = big and 17 or 14,
		TextColor3 = big and Color3.fromRGB(255, 215, 90) or Color3.fromRGB(150, 235, 170),
		Parent = feedStack,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }),
		UICreate("UIStroke", { Color = payload.donorColor or Theme.Accent, Transparency = 0.4, Thickness = 1.5 }),
	}) :: TextLabel
	task.delay(5, function()
		local fade = TweenService:Create(card, TweenInfo.new(0.4), { TextTransparency = 1, BackgroundTransparency = 1 })
		fade:Play()
		fade.Completed:Wait()
		card:Destroy()
	end)
end

local function showOrb(payload: { position: Vector3, tokens: number, rare: boolean })
	if payload.rare then
		rareSound:Play()
	else
		orbSound.PlaybackSpeed = 1 + math.random() * 0.25
		orbSound:Play()
	end
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = payload.position
	anchor.Parent = Workspace
	local board = UICreate("BillboardGui", {
		Size = UDim2.fromOffset(120, 40),
		AlwaysOnTop = true,
		LightInfluence = 0,
		Parent = anchor,
	}, {
		UICreate("TextLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = `+{payload.tokens} 💰`,
			Font = Enum.Font.GothamBlack,
			TextScaled = true,
			TextColor3 = payload.rare and Color3.fromRGB(120, 230, 255) or Color3.fromRGB(255, 215, 80),
			TextStrokeTransparency = 0.3,
		}),
	}) :: BillboardGui
	TweenService:Create(board, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 4, 0) }):Play()
	local label = board:FindFirstChildOfClass("TextLabel") :: TextLabel
	TweenService:Create(label, TweenInfo.new(0.9), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(1, function()
		anchor:Destroy()
	end)
end

-- Local spin + bob for orbs near the camera (anchored on the server, moved only here).
local function animateOrbs()
	local base: { [BasePart]: Vector3 } = {}
	RunService.RenderStepped:Connect(function()
		local camera = Workspace.CurrentCamera
		local t = os.clock()
		for _, orb in CollectionService:GetTagged("TokenOrb") do
			if orb:IsA("BasePart") and orb.Anchored then
				local origin = base[orb]
				if not origin then
					origin = orb.Position
					base[orb] = origin
				end
				if camera and (camera.CFrame.Position - origin).Magnitude < 160 then
					local seed = origin.X + origin.Z
					orb.CFrame = CFrame.new(origin + Vector3.new(0, math.sin(t * 2.2 + seed) * 0.5, 0)) * CFrame.Angles(0, t * 2 + seed, 0)
				end
			end
		end
	end)
	CollectionService:GetInstanceRemovedSignal("TokenOrb"):Connect(function(orb)
		base[orb :: BasePart] = nil
	end)
end

function LiveFeedController.start()
	gui = UICreate("ScreenGui", {
		Name = "LiveFeed",
		ResetOnSpawn = false,
		DisplayOrder = 25,
		Parent = player:WaitForChild("PlayerGui"),
	}) :: ScreenGui
	-- News lane (top-left, under Roblox's menu buttons): donations and arrivals.
	feedStack = UICreate("Frame", {
		Name = "NewsStack",
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.new(0, 12, 0, 64),
		Size = UDim2.fromOffset(340, 220),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		UICreate("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Left }),
	}) :: Frame
	Dock.autoScale(feedStack)

	orbSound = sound("rbxasset://sounds/volume_slider.ogg", 0.3)
	-- Built-in Studio sounds are limited; pitch the one soft tick for different cues.
	-- (Swap in Roblox audio-library ids for proper chimes later.)
	rareSound = sound("rbxasset://sounds/volume_slider.ogg", 0.6)
	rareSound.PlaybackSpeed = 0.6
	cashSound = sound("rbxasset://sounds/volume_slider.ogg", 0.6)
	cashSound.PlaybackSpeed = 1.6
	eventSound = sound("rbxasset://sounds/action_jump_land.mp3", 0.6)

	Net.get(RemoteNames.Events.EventAnnouncement).OnClientEvent:Connect(showEvent)
	Net.get(RemoteNames.Events.DonationFeed).OnClientEvent:Connect(showDonation)
	Net.get(RemoteNames.Events.OrbCollected).OnClientEvent:Connect(showOrb)
	animateOrbs()
end

return LiveFeedController
