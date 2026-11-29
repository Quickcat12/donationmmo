--!strict
-- Lobby items (ItemConfig): Tokens, the item shop, the Gamepass store, and the items
-- themselves.
--
-- Tokens are paid automatically alongside XP (XPService.XpGranted), so every activity
-- that already rewards progress also feeds the shop - and higher worlds, with their
-- bigger multipliers, fill it faster. Shop purchases are validated here (price, world
-- gate, ownership); Game Pass ownership is always read from Roblox, never trusted from
-- the client.
--
-- Items are Tools so they use Roblox's own hotbar on every platform (tap on mobile):
--   vehicle - equipping welds the ride under the character and raises speed/hover
--   toy     - Activated plays an effect (confetti, money burst, jetpack thrust...)
--   trail   - not a Tool; equipped from the Items panel and saved in the profile

local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemConfig = require(Shared.Config.ItemConfig)
local WorldConfig = require(Shared.Config.WorldConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)
local Theme = require(Shared.Util.Theme)

local PlayerDataService = require(script.Parent.PlayerDataService)
local XPService = require(script.Parent.XPService)

type ItemInfo = ItemConfig.ItemInfo

local ItemService = {}

local TOY_COOLDOWN = 0.8
local JETPACK_FUEL = 2.5 -- seconds of thrust before it needs to recharge
local JETPACK_RECHARGE = 3

-- Per-item re-skins of the shared meshes (one Scooter mesh, three scooters).
local RESKINS: { [string]: { [string]: { material: Enum.Material, color: Color3, transparency: number? } } } = {
	neon_scooter = {
		Deck = { material = Enum.Material.Neon, color = Color3.fromRGB(70, 160, 255) },
		Frame = { material = Enum.Material.Metal, color = Color3.fromRGB(40, 50, 70) },
	},
	gold_scooter = {
		Deck = { material = Enum.Material.Foil, color = Color3.fromRGB(230, 185, 70) },
		Frame = { material = Enum.Material.Foil, color = Color3.fromRGB(230, 185, 70) },
		Wheel = { material = Enum.Material.Marble, color = Color3.fromRGB(245, 242, 235) },
	},
	crystal_hoverboard = {
		Deck = { material = Enum.Material.Glass, color = Color3.fromRGB(150, 230, 255), transparency = 0.2 },
		Glow = { material = Enum.Material.Neon, color = Color3.fromRGB(110, 230, 250) },
	},
}

local currentWorldOrder = WorldConfig.getCurrentWorld().order

-- Session state
local ownedPasses: { [Player]: { [string]: boolean } } = {}
local lastToyUse: { [Player]: number } = {}

------------------------------------------------------------------------------------
-- Ownership + tokens
------------------------------------------------------------------------------------

local function owns(player: Player, item: ItemInfo): boolean
	if item.source == "gamepass" then
		local passes = ownedPasses[player]
		return passes ~= nil and passes[item.id] == true
	end
	local profile = PlayerDataService.get(player)
	return profile ~= nil and profile.ownedItems[item.id] == true
end

local function pushState(player: Player)
	local profile = PlayerDataService.get(player)
	if not profile then
		return
	end
	local owned = {}
	for _, item in ItemConfig.Items do
		if owns(player, item) then
			table.insert(owned, item.id)
		end
	end
	player:SetAttribute("Tokens", profile.tokens)
	Net.get(RemoteNames.Events.ItemsUpdated):FireClient(player, {
		tokens = profile.tokens,
		owned = owned,
		equippedTrail = profile.equippedTrail,
		equippedArmor = profile.equippedArmor,
		worldOrder = currentWorldOrder,
	})
end

-- The armour a player wears into duels (nil if none / not owned).
function ItemService.equippedArmor(player: Player): ItemInfo?
	local profile = PlayerDataService.get(player)
	local item = profile and profile.equippedArmor ~= "" and ItemConfig.get(profile.equippedArmor) or nil
	if item and item.kind == "armor" and owns(player, item) then
		return item
	end
	return nil
end

function ItemService.addTokens(player: Player, amount: number)
	local profile = PlayerDataService.get(player)
	if not profile or amount == 0 then
		return
	end
	profile.tokens = math.max(0, profile.tokens + math.floor(amount))
	pushState(player)
end

------------------------------------------------------------------------------------
-- Building item models
------------------------------------------------------------------------------------

local function cloneModel(item: ItemInfo): Model?
	return ItemService.cloneModel(item)
end

function ItemService.cloneModel(item: ItemInfo): Model?
	local folder = ServerStorage:FindFirstChild("ItemAssets")
	local template = folder and item.model and folder:FindFirstChild(item.model)
	if not template or not template:IsA("Model") then
		return nil
	end
	local model = template:Clone()
	type Look = { material: Enum.Material, color: Color3, transparency: number? }
	local skin: { [string]: Look } = table.clone(RESKINS[item.id] or {})
	-- Weapon tiers share one mesh; blade and edge colours come from ItemConfig.
	if item.bladeColor then
		skin.Blade = { material = Enum.Material.Metal, color = item.bladeColor }
	end
	if item.glowColor then
		skin.Glow = { material = Enum.Material.Neon, color = item.glowColor }
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Massless = true
			local look = skin[part.Name]
			if look then
				part.Material = look.material
				part.Color = look.color
				part.Transparency = look.transparency or 0
			end
		end
	end
	return model
end

-- A primitive stand-in when the Blender asset isn't in this place yet.
local function fallbackModel(item: ItemInfo): Model
	local model = Instance.new("Model")
	model.Name = item.model or item.id
	local part = Instance.new("Part")
	part.Name = "Deck"
	part.Size = if item.kind == "vehicle" then Vector3.new(1.4, 0.3, 4) else Vector3.new(0.5, 0.5, 1.6)
	part.Color = item.accent
	part.Material = Enum.Material.SmoothPlastic
	part.CanCollide = false
	part.Massless = true
	part.CFrame = CFrame.new(0, part.Size.Y / 2 + 0.3, 0)
	part.Parent = model
	model.WorldPivot = CFrame.new()
	return model
end

-- Welds every part of `model` to `anchorPart` where it currently sits.
local function weldAll(model: Model, anchorPart: BasePart)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part ~= anchorPart then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = anchorPart
			weld.Part1 = part
			weld.Parent = part
		end
	end
end

local function firstPart(model: Model): BasePart?
	return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
end

------------------------------------------------------------------------------------
-- Vehicles
------------------------------------------------------------------------------------

local function mount(player: Player, item: ItemInfo)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not humanoid or not root then
		return
	end
	local existing = character:FindFirstChild("MountedItem")
	if existing then
		existing:Destroy()
	end

	local model = cloneModel(item) or fallbackModel(item)
	model.Name = "MountedItem"
	-- Pivot = ground contact under the feet, front = -Z, so it lines up with the root.
	local feet = root.CFrame * CFrame.new(0, -(root.Size.Y / 2 + humanoid.HipHeight), 0)
	model:PivotTo(feet)
	local anchor = firstPart(model)
	if not anchor then
		model:Destroy()
		return
	end
	weldAll(model, anchor)
	local toRoot = Instance.new("WeldConstraint")
	toRoot.Part0 = root
	toRoot.Part1 = anchor
	toRoot.Parent = anchor
	model.Parent = character

	-- Remember the stock values once, so swapping rides never compounds them.
	if humanoid:GetAttribute("BaseWalkSpeed") == nil then
		humanoid:SetAttribute("BaseWalkSpeed", humanoid.WalkSpeed)
		humanoid:SetAttribute("BaseHipHeight", humanoid.HipHeight)
		humanoid:SetAttribute("BaseJumpPower", humanoid.JumpPower)
		humanoid:SetAttribute("BaseUseJumpPower", humanoid.UseJumpPower)
	end
	humanoid.WalkSpeed = item.speed or 24
	humanoid.HipHeight = (humanoid:GetAttribute("BaseHipHeight") :: number) + (item.hover or 0.5)
	if item.jumpPower then
		humanoid.UseJumpPower = true
		humanoid.JumpPower = item.jumpPower
	end
	character:SetAttribute("MountPose", item.pose or "stand")

	-- Glow parts get a soft light so rides read at night (Diamond, Celestial).
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Material == Enum.Material.Neon then
			local light = Instance.new("PointLight")
			light.Color = part.Color
			light.Range = 10
			light.Brightness = 1.2
			light.Parent = part
			break
		end
	end
end

local function dismount(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return
	end
	local existing = character:FindFirstChild("MountedItem")
	if existing then
		existing:Destroy()
	end
	local baseSpeed = humanoid:GetAttribute("BaseWalkSpeed")
	if type(baseSpeed) == "number" then
		humanoid.WalkSpeed = baseSpeed
		humanoid.HipHeight = humanoid:GetAttribute("BaseHipHeight") :: number
		humanoid.JumpPower = humanoid:GetAttribute("BaseJumpPower") :: number
		humanoid.UseJumpPower = humanoid:GetAttribute("BaseUseJumpPower") :: boolean
	end
	character:SetAttribute("MountPose", nil)
end

------------------------------------------------------------------------------------
-- Toys
------------------------------------------------------------------------------------

local function burst(at: BasePart, colors: { Color3 }, count: number, speed: number, size: number)
	local attachment = Instance.new("Attachment")
	attachment.Position = Vector3.new(0, 0, -1)
	attachment.Parent = at
	local emitter = Instance.new("ParticleEmitter")
	local keypoints = {}
	for i, color in colors do
		table.insert(keypoints, ColorSequenceKeypoint.new((i - 1) / math.max(1, #colors - 1), color))
	end
	if #keypoints == 1 then
		table.insert(keypoints, ColorSequenceKeypoint.new(1, colors[1]))
	end
	emitter.Color = ColorSequence.new(keypoints)
	emitter.Size = NumberSequence.new(size)
	emitter.Lifetime = NumberRange.new(1.2, 2)
	emitter.Speed = NumberRange.new(speed * 0.6, speed)
	emitter.SpreadAngle = Vector2.new(35, 35)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-200, 200)
	emitter.Acceleration = Vector3.new(0, -18, 0)
	emitter.Drag = 1.5
	emitter.EmissionDirection = Enum.NormalId.Front
	emitter.Rate = 0
	emitter.Parent = attachment
	emitter:Emit(count)
	task.delay(3, function()
		attachment:Destroy()
	end)
end

local CONFETTI = {
	Color3.fromRGB(255, 90, 120),
	Color3.fromRGB(255, 210, 80),
	Color3.fromRGB(90, 200, 255),
	Color3.fromRGB(140, 240, 120),
	Color3.fromRGB(200, 120, 255),
}

local function setFloat(player: Player, name: string, fractionOfWeight: number?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local existing = root:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
	if not fractionOfWeight then
		return
	end
	local attachment = root:FindFirstChild("ItemForceAttachment") :: Attachment?
	if not attachment then
		local a = Instance.new("Attachment")
		a.Name = "ItemForceAttachment"
		a.Parent = root
		attachment = a
	end
	local mass = 0
	for _, part in (character :: Model):GetDescendants() do
		if part:IsA("BasePart") and not part.Massless then
			mass += part:GetMass()
		end
	end
	local force = Instance.new("VectorForce")
	force.Name = name
	force.Attachment0 = attachment
	force.RelativeTo = Enum.ActuatorRelativeTo.World
	force.ApplyAtCenterOfMass = true
	force.Force = Vector3.new(0, mass * Workspace.Gravity * fractionOfWeight, 0)
	force.Parent = root
end

local function wearOnBack(player: Player, item: ItemInfo): Model?
	local character = player.Character
	local torso = character and (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")) :: BasePart?
	if not character or not torso then
		return nil
	end
	local model = cloneModel(item) or fallbackModel(item)
	model.Name = "WornItem"
	model:PivotTo(torso.CFrame * CFrame.new(0, 0, torso.Size.Z / 2))
	local anchor = firstPart(model)
	if not anchor then
		model:Destroy()
		return nil
	end
	weldAll(model, anchor)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = torso
	weld.Part1 = anchor
	weld.Parent = anchor
	model.Parent = character
	return model
end

------------------------------------------------------------------------------------
-- Tools
------------------------------------------------------------------------------------

local function makeHandle(tool: Tool, item: ItemInfo)
	local model = cloneModel(item) or fallbackModel(item)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.4, 0.4, 0.4)
	handle.Transparency = 1
	handle.CanCollide = false
	handle.Massless = true
	handle.CFrame = model:GetPivot()
	handle.Parent = tool
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Parent = tool
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Parent = handle
			weld.Part1 = part
		end
	end
	model:Destroy()
	-- Grip: models point their business end at -Z with the grip at the pivot; hold
	-- them pointing forward. The balloon floats above the hand instead.
	tool.Grip = if item.effect == "balloon" then CFrame.new(0, 0, 0) else CFrame.Angles(0, 0, 0)
end

local function buildTool(player: Player, item: ItemInfo): Tool
	local tool = Instance.new("Tool")
	tool.Name = item.name
	tool.ToolTip = item.description
	tool.CanBeDropped = false
	tool:SetAttribute("ItemId", item.id)
	tool.TextureId = "" -- the hotbar shows the name; icons live in our own panel

	local fists = item.weaponClass == "fists"
	if item.kind == "vehicle" or item.effect == "jetpack" or fists then
		tool.RequiresHandle = false
	else
		makeHandle(tool, item)
	end

	if item.kind == "weapon" then
		local class = item.weaponClass
		if class == "pistol" or class == "blaster" then
			tool.Grip = CFrame.new(0, -0.15, 0.1) -- barrel already points forward (-Z)
		else
			-- Blades are modelled pointing up from the grip; hold them forward-up.
			tool.Grip = CFrame.Angles(math.rad(-90), 0, 0)
		end
		if fists then
			-- A gauntlet welded to each hand while equipped.
			tool.Equipped:Connect(function()
				local character = player.Character
				if not character then
					return
				end
				for _, handName in { "LeftHand", "RightHand", "Left Arm", "Right Arm" } do
					local hand = character:FindFirstChild(handName)
					local gauntlet = if hand and hand:IsA("BasePart") then ItemService.cloneModel(item) else nil
					if hand and gauntlet then
						gauntlet.Name = "PulseGauntlet"
						gauntlet:PivotTo((hand :: BasePart).CFrame * CFrame.Angles(math.rad(180), 0, 0) * CFrame.new(0, 0.25, 0))
						for _, part in gauntlet:GetDescendants() do
							if part:IsA("BasePart") then
								local weld = Instance.new("WeldConstraint")
								weld.Part0 = hand :: BasePart
								weld.Part1 = part
								weld.Parent = part
							end
						end
						gauntlet.Parent = character
					end
				end
			end)
			tool.Unequipped:Connect(function()
				local character = player.Character
				if character then
					for _, child in character:GetChildren() do
						if child.Name == "PulseGauntlet" then
							child:Destroy()
						end
					end
				end
			end)
		end
		CollectionService:AddTag(tool, "DuelWeapon") -- CombatService owns the attacks
		return tool
	end

	if item.kind == "vehicle" then
		tool.Equipped:Connect(function()
			mount(player, item)
		end)
		tool.Unequipped:Connect(function()
			dismount(player)
		end)
	elseif item.effect == "balloon" then
		tool.Equipped:Connect(function()
			setFloat(player, "BalloonLift", 0.55)
		end)
		tool.Unequipped:Connect(function()
			setFloat(player, "BalloonLift", nil)
		end)
	elseif item.effect == "jetpack" then
		local worn: Model? = nil
		local fuel = JETPACK_FUEL
		local thrusting = false
		local function stop()
			thrusting = false
			setFloat(player, "JetpackThrust", nil)
		end
		tool.Equipped:Connect(function()
			worn = wearOnBack(player, item)
		end)
		tool.Unequipped:Connect(function()
			stop()
			if worn then
				worn:Destroy()
				worn = nil
			end
		end)
		tool.Activated:Connect(function()
			if fuel <= 0.2 or thrusting then
				return
			end
			thrusting = true
			setFloat(player, "JetpackThrust", 1.45)
			task.spawn(function()
				while thrusting and fuel > 0 do
					fuel -= 0.1
					task.wait(0.1)
				end
				stop()
			end)
		end)
		tool.Deactivated:Connect(stop)
		task.spawn(function()
			while tool.Parent do
				task.wait(0.25)
				if not thrusting then
					fuel = math.min(JETPACK_FUEL, fuel + 0.25 * JETPACK_FUEL / JETPACK_RECHARGE)
				end
			end
		end)
	else
		tool.Activated:Connect(function()
			local now = os.clock()
			if now - (lastToyUse[player] or 0) < TOY_COOLDOWN then
				return
			end
			lastToyUse[player] = now
			local handle = tool:FindFirstChild("Handle") :: BasePart?
			if not handle then
				return
			end
			if item.effect == "money" then
				burst(handle, { Color3.fromRGB(110, 220, 120), Color3.fromRGB(60, 170, 90) }, 45, 28, 0.7)
			else
				burst(handle, CONFETTI, 70, 24, 0.35)
			end
		end)
	end
	return tool
end

-- Puts a Tool for every owned tool-kind item in the Backpack. Respawning empties the
-- Backpack, so this runs on every spawn; it skips anything already held or packed.
local function giveTools(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return
	end
	local held: { [string]: boolean } = {}
	local containers: { Instance } = { backpack }
	if player.Character then
		table.insert(containers, player.Character)
	end
	for _, container in containers do
		do
			for _, t in container:GetChildren() do
				local id = t:IsA("Tool") and t:GetAttribute("ItemId")
				if type(id) == "string" then
					held[id] = true
				end
			end
		end
	end
	for _, item in ItemConfig.Items do
		if item.kind ~= "trail" and item.kind ~= "armor" and owns(player, item) and not held[item.id] then
			buildTool(player, item).Parent = backpack
		end
	end
end

------------------------------------------------------------------------------------
-- Trails
------------------------------------------------------------------------------------

local function applyTrail(player: Player)
	local profile = PlayerDataService.get(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not profile or not root then
		return
	end
	for _, name in { "ItemTrail", "ItemTrailA0", "ItemTrailA1" } do
		local old = root:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local item = profile.equippedTrail and ItemConfig.get(profile.equippedTrail)
	if not item or not item.trailColors or not owns(player, item) then
		return
	end
	local a0 = Instance.new("Attachment")
	a0.Name = "ItemTrailA0"
	a0.Position = Vector3.new(0, 0.9, 0.4)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Name = "ItemTrailA1"
	a1.Position = Vector3.new(0, -1.6, 0.4)
	a1.Parent = root
	local keypoints = {}
	local colors = item.trailColors
	for i, color in colors do
		table.insert(keypoints, ColorSequenceKeypoint.new((i - 1) / math.max(1, #colors - 1), color))
	end
	if #keypoints == 1 then
		table.insert(keypoints, ColorSequenceKeypoint.new(1, colors[1]))
	end
	local trail = Instance.new("Trail")
	trail.Name = "ItemTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Color = ColorSequence.new(keypoints)
	trail.Lifetime = 0.7
	trail.LightEmission = 0.7
	trail.Transparency = NumberSequence.new(0.15, 1)
	trail.FaceCamera = true
	trail.Parent = root
end

------------------------------------------------------------------------------------
-- Remotes
------------------------------------------------------------------------------------

local function notify(player: Player, text: string, color: Color3?)
	Net.get(RemoteNames.Events.Notify):FireClient(player, { text = text, color = color or Theme.Accent })
end

function ItemService.grant(player: Player, item: ItemInfo)
	local profile = PlayerDataService.get(player)
	if not profile then
		return
	end
	if item.source == "gamepass" then
		local passes = ownedPasses[player] or {}
		passes[item.id] = true
		ownedPasses[player] = passes
	else
		profile.ownedItems[item.id] = true
	end
	if item.kind == "trail" then
		profile.equippedTrail = item.id
		applyTrail(player)
	elseif item.kind == "armor" then
		profile.equippedArmor = item.id
	else
		giveTools(player)
	end
	pushState(player)
end

local function onBuy(player: Player, itemId: unknown)
	if type(itemId) ~= "string" then
		return
	end
	local item = ItemConfig.get(itemId)
	local profile = PlayerDataService.get(player)
	if not item or not profile or owns(player, item) then
		return
	end
	if item.source == "gamepass" then
		if item.gamepassId and item.gamepassId ~= 0 then
			MarketplaceService:PromptGamePassPurchase(player, item.gamepassId)
		else
			notify(player, `{item.name} isn't on sale yet.`, Theme.Danger)
		end
		return
	end
	if (item.minWorld or 1) > currentWorldOrder then
		local world = WorldConfig.Worlds[item.minWorld or 1]
		notify(player, `{item.name} is only sold in {world and world.displayName or "a higher world"}.`, Theme.Danger)
		return
	end
	if profile.tokens < item.price then
		notify(player, `You need {item.price - profile.tokens} more Tokens.`, Theme.Danger)
		return
	end
	profile.tokens -= item.price
	ItemService.grant(player, item)
	notify(player, `Unlocked {item.name}! Find it in your hotbar.`, Theme.Success)
end

local function onEquipTrail(player: Player, itemId: unknown)
	local profile = PlayerDataService.get(player)
	if not profile then
		return
	end
	if itemId == "" or itemId == nil then
		profile.equippedTrail = nil
	elseif type(itemId) == "string" then
		local item = ItemConfig.get(itemId)
		if item and item.kind == "armor" and owns(player, item) then
			-- Armour toggles on/off from the same button.
			profile.equippedArmor = if profile.equippedArmor == item.id then "" else item.id
			pushState(player)
			return
		end
		if not item or item.kind ~= "trail" or not owns(player, item) then
			return
		end
		profile.equippedTrail = item.id
	end
	applyTrail(player)
	pushState(player)
end

local function checkPasses(player: Player)
	local passes = {}
	for _, item in ItemConfig.Items do
		if item.source == "gamepass" and item.gamepassId and item.gamepassId ~= 0 then
			local ok, has = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, item.gamepassId :: number)
			end)
			passes[item.id] = ok and has == true
		end
	end
	ownedPasses[player] = passes
end

local function onCharacterAdded(player: Player, character: Model)
	character:WaitForChild("HumanoidRootPart", 5)
	player:WaitForChild("Backpack", 5)
	giveTools(player)
	applyTrail(player)
end

function ItemService.start()
	Net.get(RemoteNames.Events.RequestBuyItem).OnServerEvent:Connect(onBuy)
	Net.get(RemoteNames.Events.RequestEquipTrail).OnServerEvent:Connect(onEquipTrail)

	XPService.XpGranted:Connect(function(player: Player, amount: number, source: string)
		if ItemConfig.NoTokenSources[source] then
			return
		end
		ItemService.addTokens(player, math.max(1, math.floor(amount * ItemConfig.TokensPerXp)))
	end)

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
		if not purchased then
			return
		end
		for _, item in ItemConfig.Items do
			if item.source == "gamepass" and item.gamepassId == passId then
				ItemService.grant(player, item)
				notify(player, `{item.name} is yours forever!`, Theme.Success)
			end
		end
	end)

	PlayerDataService.DataLoaded:Connect(function(player: Player)
		checkPasses(player)
		pushState(player)
		if player.Character then
			task.spawn(onCharacterAdded, player, player.Character)
		end
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		ownedPasses[player] = nil
		lastToyUse[player] = nil
	end)
end

return ItemService
