--!strict
-- The Items panel (dock "Shop" button): Token shop, Gamepass store, and owned items,
-- plus the Token counter beside the HUD bar and the rider pose for seated vehicles.
--
-- Locked world items stay visible ("Sold in Gold Quarter") on purpose: seeing the
-- Crystal Hoverboard you can't buy yet is a reason to climb.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemConfig = require(Shared.Config.ItemConfig)
local BoothConfig = require(Shared.Config.BoothConfig)
local SkinConfig = require(Shared.Config.SkinConfig)
local RankConfig = require(Shared.Config.RankConfig)
local WorldConfig = require(Shared.Config.WorldConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local UICreate = require(Shared.Util.UICreate)
local Theme = require(Shared.Util.Theme)

local Dock = require(script.Parent.Parent.Dock)

local player = Players.LocalPlayer

type ItemInfo = ItemConfig.ItemInfo
type State = { tokens: number, owned: { string }, equippedTrail: string?, equippedArmor: string?, worldOrder: number }

local ItemsController = {}

local TOKEN_COLOR = Color3.fromRGB(255, 205, 70)

local state: State = { tokens = 0, owned = {}, equippedTrail = nil, worldOrder = 1 }
local currentTab = "shop"
local list: ScrollingFrame
local tabButtons: { [string]: TextButton } = {}
local tokenLabel: TextLabel
local panelTokens: TextLabel

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local function isOwned(id: string): boolean
	return table.find(state.owned, id) ~= nil
end

local function itemCard(item: ItemInfo, order: number)
	local owned = isOwned(item.id)
	local locked = item.source == "shop" and (item.minWorld or 1) > state.worldOrder
	local card = UICreate("Frame", {
		Size = UDim2.new(1, 0, 0, 78),
		LayoutOrder = order,
		BackgroundColor3 = Theme.PanelLight,
		Parent = list,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }),
		UICreate("UIStroke", { Color = item.accent, Transparency = locked and 0.85 or 0.5, Thickness = 1.5 }),
		UICreate("TextLabel", {
			Position = UDim2.fromOffset(8, 8),
			Size = UDim2.fromOffset(62, 62),
			BackgroundColor3 = Theme.Background,
			Text = item.icon,
			TextSize = 34,
			Font = Theme.Font,
			TextTransparency = locked and 0.5 or 0,
		}, { UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }) }),
		UICreate("TextLabel", {
			Position = UDim2.fromOffset(80, 8),
			Size = UDim2.new(1, -190, 0, 20),
			BackgroundTransparency = 1,
			Text = item.name,
			Font = Theme.Font,
			TextSize = 15,
			TextColor3 = locked and Theme.TextSecondary or item.accent,
			TextXAlignment = Enum.TextXAlignment.Left,
		}),
		UICreate("TextLabel", {
			Position = UDim2.fromOffset(80, 30),
			Size = UDim2.new(1, -190, 0, 40),
			BackgroundTransparency = 1,
			Text = item.description,
			TextWrapped = true,
			Font = Theme.FontRegular,
			TextSize = 12,
			TextColor3 = Theme.TextSecondary,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		}),
	})

	local label: string
	local color: Color3
	local action: (() -> ())? = nil
	if owned and item.kind == "trail" then
		local equipped = state.equippedTrail == item.id
		label = equipped and "Equipped" or "Equip"
		color = equipped and Theme.Success or Theme.Accent
		action = function()
			Net.get(RemoteNames.Events.RequestEquipTrail):FireServer(equipped and "" or item.id)
		end
	elseif owned and item.kind == "armor" then
		local equipped = state.equippedArmor == item.id
		label = equipped and "Wearing" or "Wear"
		color = equipped and Theme.Success or Theme.Accent
		action = function()
			Net.get(RemoteNames.Events.RequestEquipTrail):FireServer(item.id)
		end
	elseif owned then
		label = "In hotbar"
		color = Theme.Background
	elseif locked then
		local world = WorldConfig.Worlds[item.minWorld or 1]
		label = `🔒 {world and world.displayName or "Higher world"}`
		color = Theme.Background
	elseif item.source == "gamepass" then
		label = `R$ {item.price}`
		color = Color3.fromRGB(90, 220, 120)
		action = function()
			Net.get(RemoteNames.Events.RequestBuyItem):FireServer(item.id)
		end
	else
		label = `💰 {formatNumber(item.price)}`
		local affordable = state.tokens >= item.price
		color = affordable and TOKEN_COLOR or Theme.Background
		action = function()
			Net.get(RemoteNames.Events.RequestBuyItem):FireServer(item.id)
		end
	end

	local button = UICreate("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(100, 40),
		BackgroundColor3 = color,
		Text = label,
		TextScaled = true,
		Font = Theme.Font,
		TextColor3 = if color == Theme.Background then Theme.TextSecondary else Theme.Background,
		AutoButtonColor = action ~= nil,
		Parent = card,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }),
		UICreate("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }),
	}) :: TextButton
	if action then
		button.Activated:Connect(action)
	end
end

------------------------------------------------------------------------------------
-- Booth tab (BoothConfig themes/effects, BoothStyleService)
------------------------------------------------------------------------------------

type BoothState = { themes: { string }, effects: { string }, theme: string?, effect: string?, rankOrder: number }
local booth: BoothState = { themes = {}, effects = {}, theme = nil, effect = nil, rankOrder = 1 }

local function sectionHeader(text: string, order: number)
	UICreate("TextLabel", {
		Size = UDim2.new(1, 0, 0, 22),
		LayoutOrder = order,
		BackgroundTransparency = 1,
		Text = text,
		Font = Theme.Font,
		TextSize = 12,
		TextColor3 = Theme.TextSecondary,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = list,
	})
end

local function boothCard(kind: string, entry: any, order: number)
	local ownedList = if kind == "theme" then booth.themes else booth.effects
	local owned = table.find(ownedList, entry.id) ~= nil
	local equipped = (if kind == "theme" then booth.theme else booth.effect) == entry.id
	local locked = entry.minRank > booth.rankOrder
	local rank = RankConfig.Ranks[entry.minRank]
	local accent = rank and rank.color or Theme.Accent

	local card = UICreate("Frame", {
		Size = UDim2.new(1, 0, 0, 64),
		LayoutOrder = order,
		BackgroundColor3 = Theme.PanelLight,
		Parent = list,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }),
		UICreate("UIStroke", { Color = accent, Transparency = locked and 0.85 or 0.45, Thickness = 1.5 }),
	}) :: Frame

	-- Preview: two colour swatches for themes, the icon for effects.
	local preview = UICreate("Frame", {
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.fromOffset(48, 48),
		BackgroundColor3 = Theme.Background,
		ClipsDescendants = true,
		Parent = card,
	}, { UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }) }) :: Frame
	if kind == "theme" then
		for i, color in entry.swatch do
			UICreate("Frame", {
				Position = UDim2.fromScale((i - 1) / #entry.swatch, 0),
				Size = UDim2.fromScale(1 / #entry.swatch, 1),
				BackgroundColor3 = color,
				BorderSizePixel = 0,
				Parent = preview,
			})
		end
	else
		UICreate("TextLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = entry.icon,
			TextSize = 28,
			Font = Theme.Font,
			Parent = preview,
		})
	end

	UICreate("TextLabel", {
		Position = UDim2.fromOffset(66, 10),
		Size = UDim2.new(1, -180, 0, 20),
		BackgroundTransparency = 1,
		Text = entry.name,
		Font = Theme.Font,
		TextSize = 15,
		TextColor3 = locked and Theme.TextSecondary or Theme.TextPrimary,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = card,
	})
	UICreate("TextLabel", {
		Position = UDim2.fromOffset(66, 32),
		Size = UDim2.new(1, -180, 0, 18),
		BackgroundTransparency = 1,
		Text = `{rank and rank.name or "Gray"} rank · {kind == "theme" and "awning theme" or "booth effect"}`,
		Font = Theme.FontRegular,
		TextSize = 12,
		TextColor3 = accent,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = card,
	})

	local label, color, action
	if equipped then
		label, color = "Equipped", Theme.Success
		action = function()
			Net.get(RemoteNames.Events.RequestBoothStyle):FireServer("unequip", kind, entry.id)
		end
	elseif owned and not locked then
		label, color = "Equip", Theme.Accent
		action = function()
			Net.get(RemoteNames.Events.RequestBoothStyle):FireServer("equip", kind, entry.id)
		end
	elseif locked then
		label, color = `🔒 {rank and rank.name or "Higher"}`, Theme.Background
	else
		label = `💰 {formatNumber(entry.price)}`
		color = state.tokens >= entry.price and TOKEN_COLOR or Theme.Background
		action = function()
			Net.get(RemoteNames.Events.RequestBoothStyle):FireServer("buy", kind, entry.id)
		end
	end
	local button = UICreate("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(100, 38),
		BackgroundColor3 = color,
		Text = label,
		TextScaled = true,
		Font = Theme.Font,
		TextColor3 = if color == Theme.Background then Theme.TextSecondary else Theme.Background,
		Parent = card,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }),
		UICreate("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }),
	}) :: TextButton
	if action then
		button.Activated:Connect(action)
	end
end

local function renderBooth()
	sectionHeader("AWNING THEMES · shown to everyone in the server", 1)
	for i, theme in BoothConfig.Themes do
		boothCard("theme", theme, 1 + i)
	end
	sectionHeader("BOOTH EFFECTS", 100)
	for i, effect in BoothConfig.Effects do
		boothCard("effect", effect, 100 + i)
	end
end

type SkinState = { equipped: string, rank: string, unlockedOrder: number, pending: boolean }
local skins: SkinState = { equipped = "", rank = "Gray", unlockedOrder = 1, pending = false }

local function skinCard(skin: SkinConfig.Skin?, order: number)
	local rankInfo = skin and RankConfig.getRankByName(skin.rank)
	local wearable = not skin or (rankInfo and rankInfo.order or 1) <= skins.unlockedOrder
	local id = skin and skin.id or ""
	local equipped = skins.equipped == id
	local swatchColor = skin and (skin.body or skin.sigil) or Theme.Background
	local card = UICreate("Frame", {
		Size = UDim2.new(1, 0, 0, 70),
		LayoutOrder = order,
		BackgroundColor3 = Theme.PanelLight,
		Parent = list,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 10) }),
		UICreate("UIStroke", { Color = skin and skin.sigil or Theme.Accent, Transparency = wearable and 0.4 or 0.85, Thickness = 1.5 }),
		UICreate("Frame", {
			Position = UDim2.fromOffset(10, 10),
			Size = UDim2.fromOffset(50, 50),
			BackgroundColor3 = swatchColor,
			BackgroundTransparency = wearable and 0 or 0.6,
		}, {
			UICreate("UICorner", { CornerRadius = UDim.new(1, 0) }),
			UICreate("UIStroke", { Color = skin and skin.sigil or Theme.TextSecondary, Thickness = 3 }),
			UICreate("TextLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = if skin then "◆" else "🙂",
				TextSize = 22,
				Font = Theme.Font,
				TextColor3 = skin and skin.sigil or Theme.TextPrimary,
			}),
		}),
		UICreate("TextLabel", {
			Position = UDim2.fromOffset(72, 8),
			Size = UDim2.new(1, -190, 0, 20),
			BackgroundTransparency = 1,
			Text = skin and skin.name or "Your own avatar",
			Font = Theme.Font,
			TextSize = 15,
			TextColor3 = if wearable then (skin and skin.sigil or Theme.TextPrimary) else Theme.TextSecondary,
			TextXAlignment = Enum.TextXAlignment.Left,
		}),
		UICreate("TextLabel", {
			Position = UDim2.fromOffset(72, 30),
			Size = UDim2.new(1, -190, 0, 34),
			BackgroundTransparency = 1,
			Text = skin and skin.description or "No class skin.",
			TextWrapped = true,
			Font = Theme.FontRegular,
			TextSize = 12,
			TextColor3 = Theme.TextSecondary,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		}),
	})
	local label = if equipped then "Wearing" elseif wearable then "Wear" else `🔒 {skin and skin.rank or ""}`
	local button = UICreate("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(100, 38),
		BackgroundColor3 = if equipped then Theme.Success elseif wearable then Theme.Accent else Theme.Background,
		Text = label,
		TextScaled = true,
		Font = Theme.Font,
		TextColor3 = if wearable then Theme.Background else Theme.TextSecondary,
		AutoButtonColor = wearable and not equipped,
		Parent = card,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }),
		UICreate("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }),
	}) :: TextButton
	if wearable and not equipped then
		button.Activated:Connect(function()
			Net.get(RemoteNames.Events.RequestEquipSkin):FireServer(id)
		end)
	end
end

local function renderSkins()
	if skins.pending then
		sectionHeader(`✨ Visit the Sculptor at the Ship Dock to become {skins.rank}`, 0)
	end
	sectionHeader("CLASS SKINS · every Color wears its colour", 1)
	skinCard(nil, 2)
	for i, skin in SkinConfig.Skins do
		local info = RankConfig.getRankByName(skin.rank)
		-- Your class first, then the classes above you (a reason to climb), then below.
		local o = info and info.order or 1
		local key = if o == skins.unlockedOrder then 10 elseif o > skins.unlockedOrder then 100 + o * 10 else 300 + o * 10
		skinCard(skin, key + i)
	end
end

local function render()
	for _, child in list:GetChildren() do
		if child:IsA("Frame") or child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	if currentTab == "booth" then
		renderBooth()
	elseif currentTab == "skins" then
		renderSkins()
	end
	local order = 0
	for _, item in ItemConfig.Items do
		local show = (currentTab == "shop" and item.source == "shop")
			or (currentTab == "gamepass" and item.source == "gamepass")
			or (currentTab == "owned" and isOwned(item.id))
		if show then
			order += 1
			-- Shop: buyable here first, locked world stock after (in climb order).
			local sortKey = if item.source == "shop" then (item.minWorld or 1) * 100 + order else order
			itemCard(item, sortKey)
		end
	end
	for id, b in tabButtons do
		b.BackgroundColor3 = id == currentTab and Theme.Accent or Theme.Background
		b.TextColor3 = id == currentTab and Theme.Background or Theme.TextSecondary
	end
	panelTokens.Text = `💰 {formatNumber(state.tokens)} Tokens`
	tokenLabel.Text = `💰 {formatNumber(state.tokens)}`
end

local function build()
	local playerGui = player:WaitForChild("PlayerGui")
	local hud = playerGui:WaitForChild("HUD") :: ScreenGui

	-- Token counter just right of the HUD bar (inside its frame so it scales with it).
	local bar = hud:WaitForChild("XPBarContainer")
	tokenLabel = UICreate("TextLabel", {
		Name = "TokenChip",
		Position = UDim2.new(1, 8, 0, 0),
		Size = UDim2.fromOffset(96, 60),
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 0.08,
		Text = "💰 0",
		Font = Theme.Font,
		TextSize = 16,
		TextColor3 = TOKEN_COLOR,
		Parent = bar,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 12) }),
		UICreate("UIStroke", { Color = TOKEN_COLOR, Transparency = 0.55, Thickness = 1.5 }),
	}) :: TextLabel

	local panel = UICreate("Frame", {
		Name = "ItemsPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 18),
		Size = UDim2.fromOffset(420, 500),
		BackgroundColor3 = Theme.Panel,
		Visible = false,
		Parent = hud,
	}, {
		UICreate("UICorner", { CornerRadius = UDim.new(0, 12) }),
		UICreate("TextLabel", {
			Size = UDim2.new(1, -20, 0, 30),
			Position = UDim2.fromOffset(10, 8),
			BackgroundTransparency = 1,
			Text = "🛒 Item Shop",
			Font = Theme.Font,
			TextSize = 20,
			TextColor3 = Theme.TextPrimary,
		}),
	}) :: Frame

	panelTokens = UICreate("TextLabel", {
		Position = UDim2.fromOffset(12, 38),
		Size = UDim2.new(1, -24, 0, 18),
		BackgroundTransparency = 1,
		Text = "",
		Font = Theme.Font,
		TextSize = 14,
		TextColor3 = TOKEN_COLOR,
		Parent = panel,
	}) :: TextLabel

	local tabs = UICreate("Frame", {
		Position = UDim2.fromOffset(12, 62),
		Size = UDim2.new(1, -24, 0, 34),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		UICreate("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	for i, spec in { { "shop", "💰 Shop" }, { "skins", "◆ Skins" }, { "booth", "🏪 Booth" }, { "gamepass", "💎 Pass" }, { "owned", "🎒 Mine" } } do
		local b = UICreate("TextButton", {
			Size = UDim2.new(1 / 5, -5, 1, 0),
			LayoutOrder = i,
			Text = spec[2],
			Font = Theme.Font,
			TextSize = 13,
			Parent = tabs,
		}, { UICreate("UICorner", { CornerRadius = UDim.new(0, 8) }) }) :: TextButton
		b.Activated:Connect(function()
			currentTab = spec[1]
			render()
		end)
		tabButtons[spec[1]] = b
	end

	list = UICreate("ScrollingFrame", {
		Position = UDim2.fromOffset(12, 104),
		Size = UDim2.new(1, -24, 1, -116),
		BackgroundTransparency = 1,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = panel,
	}, {
		UICreate("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	}) :: ScrollingFrame

	Dock.addButton({
		id = "Items",
		icon = "🛒",
		label = "Shop",
		order = 0,
		accent = TOKEN_COLOR,
		panel = panel,
	})
	render()
end

-- Seated rides (Hoverbike): loop the character's own sit animation while mounted.
local function watchPose(character: Model)
	local track: AnimationTrack? = nil
	local function refresh()
		local pose = character:GetAttribute("MountPose")
		if pose == "sit" and not track then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
			local animate = character:FindFirstChild("Animate")
			local sit = animate and animate:FindFirstChild("sit")
			local anim = sit and sit:FindFirstChildOfClass("Animation")
			if animator and anim then
				local t = animator:LoadAnimation(anim)
				t.Priority = Enum.AnimationPriority.Action
				t.Looped = true
				t:Play(0.15)
				track = t
			end
		elseif pose ~= "sit" and track then
			track:Stop(0.15)
			track = nil
		end
	end
	character:GetAttributeChangedSignal("MountPose"):Connect(refresh)
	refresh()
end

function ItemsController.start()
	build()
	Net.get(RemoteNames.Events.BoothStyleUpdated).OnClientEvent:Connect(function(payload: BoothState)
		booth = payload
		render()
	end)
	Net.get(RemoteNames.Events.SkinsUpdated).OnClientEvent:Connect(function(payload: SkinState)
		skins = payload
		render()
	end)
	Net.get(RemoteNames.Events.ItemsUpdated).OnClientEvent:Connect(function(payload: State)
		state = payload
		render()
	end)
	if player.Character then
		watchPose(player.Character)
	end
	player.CharacterAdded:Connect(watchPose)
end

return ItemsController
