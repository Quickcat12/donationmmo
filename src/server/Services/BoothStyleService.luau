--!strict
-- Booth themes and effects (BoothConfig): bought with Tokens, gated by rank, saved in
-- the profile, and applied to whichever booth the player owns this session. Everyone
-- in the server sees them - that's the point: a Gilded Pavilion with a Golden Aura is
-- a billboard for its owner's class, and the kind of booth donors walk up to.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BoothConfig = require(Shared.Config.BoothConfig)
local RankConfig = require(Shared.Config.RankConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local Theme = require(Shared.Util.Theme)

local PlayerDataService = require(script.Parent.PlayerDataService)
local XPService = require(script.Parent.XPService)
local StandService = require(script.Parent.StandService)
local ItemService = require(script.Parent.ItemService)

local BoothStyleService = {}

-- Parts StandService owns (rank visuals, sign); themes never touch them.
local SKIP = { Podium = true, TierRing = true, Canopy = true, SignPost = true }

local function rankOrder(player: Player): number
	local rank = XPService.getRank(player)
	return rank and rank.order or 1
end

------------------------------------------------------------------------------------
-- Applying looks
------------------------------------------------------------------------------------

local function applyTheme(stand: Model, theme: BoothConfig.BoothTheme?)
	for _, part in stand:GetDescendants() do
		if not part:IsA("BasePart") or SKIP[part.Name] or part:FindFirstAncestor("BoothEffect") then
			continue
		end
		if part:GetAttribute("OrigColor") == nil then
			part:SetAttribute("OrigColor", part.Color)
			part:SetAttribute("OrigMaterial", part.Material.Name)
		end
		local look = theme and theme.looks[part.Name]
		if look then
			part.Color = look.color
			part.Material = look.material
		else
			part.Color = part:GetAttribute("OrigColor") :: Color3
			local materialName = part:GetAttribute("OrigMaterial") :: string
			part.Material = (Enum.Material :: any)[materialName]
		end
	end
end

local function effectPart(folder: Instance, cf: CFrame, size: Vector3): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = size
	p.CFrame = cf
	p.Parent = folder
	return p
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	for key, value in props do
		(e :: any)[key] = value
	end
	e.Parent = parent
	return e
end

local function buildEffect(stand: Model, effect: BoothConfig.BoothEffect)
	local deck = stand:FindFirstChild("Deck") :: BasePart?
	local podium = stand:FindFirstChild("Podium") :: BasePart?
	local base = (deck or podium) and ((deck or podium) :: BasePart).CFrame
	if not base then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "BoothEffect"
	folder.Parent = stand
	local color = effect.color

	if effect.kind == "sparkles" then
		local volume = effectPart(folder, base * CFrame.new(0, 5, 0), Vector3.new(11, 8, 9))
		emitter(volume, {
			Color = ColorSequence.new(color),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
			Lifetime = NumberRange.new(1, 1.6),
			Rate = 10,
			Speed = NumberRange.new(0.5, 1.5),
			LightEmission = 1,
		})
	elseif effect.kind == "confetti" then
		local top = effectPart(folder, base * CFrame.new(0, 12, 0), Vector3.new(11, 0.2, 9))
		emitter(top, {
			Texture = "",
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 90, 120)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 220, 80)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 200, 255)),
			}),
			Size = NumberSequence.new(0.25),
			Lifetime = NumberRange.new(3, 4),
			Rate = 8,
			Speed = NumberRange.new(0, 0.5),
			Acceleration = Vector3.new(0, -2.5, 0),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-120, 120),
			EmissionDirection = Enum.NormalId.Bottom,
		})
	elseif effect.kind == "spotlight" then
		local lamp = effectPart(folder, base * CFrame.new(0, 16, -6) * CFrame.Angles(math.rad(-70), 0, 0), Vector3.new(1, 1, 1))
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Front
		spot.Angle = 55
		spot.Range = 24
		spot.Brightness = 4
		spot.Color = color
		spot.Parent = lamp
	elseif effect.kind == "flames" then
		for _, side in { -1, 1 } do
			local torch = Instance.new("Part")
			torch.Anchored = true
			torch.CanCollide = false
			torch.Shape = Enum.PartType.Cylinder
			torch.Size = Vector3.new(3.6, 0.5, 0.5)
			torch.Material = Enum.Material.Metal
			torch.Color = Color3.fromRGB(60, 50, 45)
			torch.CFrame = base * CFrame.new(side * 6.2, 1.8, -4.2) * CFrame.Angles(0, 0, math.rad(90))
			torch.Parent = folder
			local tip = effectPart(folder, base * CFrame.new(side * 6.2, 3.9, -4.2), Vector3.new(0.6, 0.6, 0.6))
			local fire = Instance.new("Fire")
			fire.Size = 3
			fire.Heat = 6
			fire.Color = color
			fire.SecondaryColor = Color3.fromRGB(255, 220, 120)
			fire.Parent = tip
			local light = Instance.new("PointLight")
			light.Color = color
			light.Range = 12
			light.Brightness = 1.5
			light.Parent = tip
		end
	elseif effect.kind == "aura" then
		local ground = effectPart(folder, base * CFrame.new(0, 0.5, 0), Vector3.new(12, 0.2, 10))
		emitter(ground, {
			Color = ColorSequence.new(color),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0) }),
			Lifetime = NumberRange.new(2, 3),
			Rate = 22,
			Speed = NumberRange.new(2, 4),
			EmissionDirection = Enum.NormalId.Top,
			LightEmission = 1,
		})
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 18
		light.Brightness = 2
		light.Parent = ground
	elseif effect.kind == "halo" then
		local center = base * CFrame.new(0, 13.5, 0.5)
		local pieces: { Part } = {}
		for i = 1, 10 do
			local crystal = Instance.new("Part")
			crystal.Anchored = true
			crystal.CanCollide = false
			crystal.CanQuery = false
			crystal.Material = Enum.Material.Neon
			crystal.Color = color
			crystal.Size = Vector3.new(0.6, 1.6, 0.6)
			crystal.Parent = folder
			table.insert(pieces, crystal)
			crystal:SetAttribute("Angle", i / 10 * math.pi * 2)
		end
		local light = effectPart(folder, center, Vector3.new(1, 1, 1))
		local glow = Instance.new("PointLight")
		glow.Color = color
		glow.Range = 16
		glow.Brightness = 2
		glow.Parent = light
		task.spawn(function()
			local t0 = os.clock()
			while folder.Parent do
				local t = os.clock() - t0
				for _, crystal in pieces do
					local a = (crystal:GetAttribute("Angle") :: number) + t * 0.8
					crystal.CFrame = center * CFrame.new(math.cos(a) * 5, math.sin(t * 2 + a) * 0.4, math.sin(a) * 5)
						* CFrame.Angles(0, -a, math.rad(20))
				end
				RunService.Heartbeat:Wait()
			end
		end)
	elseif effect.kind == "nebula" then
		local volume = effectPart(folder, base * CFrame.new(0, 7, 0), Vector3.new(13, 10, 11))
		emitter(volume, {
			Texture = "rbxasset://textures/particles/smoke_main.dds",
			Color = ColorSequence.new(color, Color3.fromRGB(110, 170, 255)),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.4, 0.7), NumberSequenceKeypoint.new(1, 1) }),
			Size = NumberSequence.new(4, 7),
			Lifetime = NumberRange.new(4, 6),
			Rate = 4,
			Speed = NumberRange.new(0.2, 0.6),
			LightEmission = 0.8,
		})
		emitter(volume, {
			Color = ColorSequence.new(Color3.fromRGB(255, 255, 255)),
			Size = NumberSequence.new(0.3),
			Lifetime = NumberRange.new(1.5, 2.5),
			Rate = 14,
			Speed = NumberRange.new(0, 0.3),
			LightEmission = 1,
		})
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 20
		light.Brightness = 2
		light.Parent = volume
	end
end

-- Re-applies the player's saved theme/effect to their booth (or clears it). Items
-- above the player's current rank are skipped, e.g. after a staff demotion.
function BoothStyleService.refresh(player: Player)
	local stand = StandService.getStand(player)
	local profile = PlayerDataService.get(player)
	if not stand then
		return
	end
	local order = rankOrder(player)
	local theme = profile and profile.boothTheme and BoothConfig.getTheme(profile.boothTheme)
	if theme and theme.minRank > order then
		theme = nil
	end
	applyTheme(stand, theme)

	local old = stand:FindFirstChild("BoothEffect")
	if old then
		old:Destroy()
	end
	local effect = profile and profile.boothEffect and BoothConfig.getEffect(profile.boothEffect)
	if effect and effect.minRank <= order then
		buildEffect(stand, effect)
	end
end

local function clearStand(stand: Model)
	applyTheme(stand, nil)
	local old = stand:FindFirstChild("BoothEffect")
	if old then
		old:Destroy()
	end
end

------------------------------------------------------------------------------------
-- Buying / equipping
------------------------------------------------------------------------------------

local function pushState(player: Player)
	local profile = PlayerDataService.get(player)
	if not profile then
		return
	end
	local themes, effects = {}, {}
	for id in profile.boothThemes do
		table.insert(themes, id)
	end
	for id in profile.boothEffects do
		table.insert(effects, id)
	end
	Net.get(RemoteNames.Events.BoothStyleUpdated):FireClient(player, {
		themes = themes,
		effects = effects,
		theme = profile.boothTheme,
		effect = profile.boothEffect,
		rankOrder = rankOrder(player),
	})
end

local function notify(player: Player, text: string, color: Color3?)
	Net.get(RemoteNames.Events.Notify):FireClient(player, { text = text, color = color or Theme.Accent })
end

local function onRequest(player: Player, action: unknown, kind: unknown, id: unknown)
	local profile = PlayerDataService.get(player)
	if not profile or type(action) ~= "string" or (kind ~= "theme" and kind ~= "effect") then
		return
	end
	local owned = if kind == "theme" then profile.boothThemes else profile.boothEffects

	if action == "unequip" then
		if kind == "theme" then
			profile.boothTheme = nil
		else
			profile.boothEffect = nil
		end
		BoothStyleService.refresh(player)
		pushState(player)
		return
	end

	if type(id) ~= "string" then
		return
	end
	local entry: any = if kind == "theme" then BoothConfig.getTheme(id) else BoothConfig.getEffect(id)
	if not entry then
		return
	end
	if entry.minRank > rankOrder(player) then
		local rank = RankConfig.Ranks[entry.minRank]
		notify(player, `{entry.name} unlocks at {rank and rank.name or "a higher rank"}.`, Theme.Danger)
		return
	end

	if action == "buy" and not owned[id] then
		if profile.tokens < entry.price then
			notify(player, `You need {entry.price - profile.tokens} more Tokens.`, Theme.Danger)
			return
		end
		ItemService.addTokens(player, -entry.price)
		owned[id] = true
		notify(player, `Unlocked {entry.name} for your booth!`, Theme.Success)
	end
	if not owned[id] then
		return
	end
	-- Buying equips immediately; "equip" swaps between owned looks.
	if kind == "theme" then
		profile.boothTheme = id
	else
		profile.boothEffect = id
	end
	BoothStyleService.refresh(player)
	pushState(player)
end

function BoothStyleService.start()
	Net.get(RemoteNames.Events.RequestBoothStyle).OnServerEvent:Connect(onRequest)
	StandService.StandAssigned:Connect(function(player: Player)
		BoothStyleService.refresh(player)
		pushState(player)
	end)
	StandService.StandReleased:Connect(clearStand)
	XPService.RankChanged:Connect(function(player: Player)
		BoothStyleService.refresh(player)
		pushState(player)
	end)
end

return BoothStyleService
