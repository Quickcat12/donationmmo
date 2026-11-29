--!strict
-- Class skins (SkinConfig): gold sigils on the backs of the hands and forearms, ivory or
-- solid-gold bodies, and the equivalents for every other Color. You can wear skins of
-- your current class; switching is free. ArrivalService calls transform() when the
-- Sculptor dresses a player in their new Color.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SkinConfig = require(Shared.Config.SkinConfig)
local RankConfig = require(Shared.Config.RankConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)

local PlayerDataService = require(script.Parent.PlayerDataService)
local XPService = require(script.Parent.XPService)

type Skin = SkinConfig.Skin

local SkinService = {}

local BODY_PARTS = {
	"Head", "UpperTorso", "LowerTorso", "Torso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
	"Left Arm", "Right Arm", "Left Leg", "Right Leg",
}
local HANDS = { LeftHand = true, RightHand = true }

local originals: { [Model]: HumanoidDescription } = {}

local function rankOf(player: Player): string
	local profile = PlayerDataService.get(player)
	return RankConfig.getRankForXp(profile and profile.xp or 0).name
end

local function orderOf(rankName: string): number
	local info = RankConfig.getRankByName(rankName)
	return info and info.order or 1
end

-- The highest class whose skins you may wear: your rank, but only once the Sculptor
-- has transformed you into it (so becoming Gold is a moment, not a menu toggle).
local function unlockedOrder(player: Player): number
	local profile = PlayerDataService.get(player)
	if not profile then
		return 1
	end
	return math.max(1, math.min(orderOf(rankOf(player)), orderOf(profile.skinRank)))
end

local function canWear(player: Player, skin: Skin): boolean
	return orderOf(skin.rank) <= unlockedOrder(player)
end

-- True when the player has earned a Color the Sculptor hasn't dressed them in yet.
function SkinService.pendingTransform(player: Player): boolean
	return orderOf(rankOf(player)) > unlockedOrder(player)
end

local function push(player: Player)
	local profile = PlayerDataService.get(player)
	if profile then
		Net.get(RemoteNames.Events.SkinsUpdated):FireClient(player, {
			equipped = profile.equippedSkin,
			rank = rankOf(player),
			unlockedOrder = unlockedOrder(player),
			pending = SkinService.pendingTransform(player),
		})
	end
end

-- A small glowing/metal piece welded flush to one face of a limb.
local function inlay(limb: BasePart, folder: Folder, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material)
	local p = Instance.new("Part")
	p.Name = "Sigil"
	p.Size = size
	p.CFrame = limb.CFrame * offset
	p.Color = color
	p.Material = material
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = limb
	weld.Part1 = p
	weld.Parent = p
	p.Parent = folder
end

-- Sigils on the outside of each forearm (a diamond with three digit bars above it)
-- and a smaller diamond on the back of each hand.
local function addSigils(character: Model, folder: Folder, skin: Skin)
	local material = skin.sigilMaterial or Enum.Material.Neon
	for _, side in { "Left", "Right" } do
		local sign = if side == "Right" then 1 else -1
		local forearm = character:FindFirstChild(`{side}LowerArm`) or character:FindFirstChild(`{side} Arm`)
		local hand = character:FindFirstChild(`{side}Hand`)
		if forearm and forearm:IsA("BasePart") then
			local x = sign * (forearm.Size.X / 2 + 0.01)
			local y = if forearm.Name:find(" Arm") then -forearm.Size.Y * 0.2 else 0
			inlay(forearm, folder, Vector3.new(0.04, 0.32, 0.32), CFrame.new(x, y, 0) * CFrame.Angles(math.rad(45), 0, 0), skin.sigil, material)
			for k = 1, 3 do
				inlay(forearm, folder, Vector3.new(0.04, 0.07, 0.22), CFrame.new(x, y + 0.2 + k * 0.11, 0), skin.sigil, material)
			end
			-- Wrist band.
			inlay(forearm, folder, Vector3.new(forearm.Size.X + 0.04, 0.08, forearm.Size.Z + 0.04), CFrame.new(0, -forearm.Size.Y / 2 + 0.1, 0), skin.sigil, material)
		end
		if hand and hand:IsA("BasePart") then
			inlay(hand, folder, Vector3.new(0.04, 0.2, 0.2), CFrame.new(sign * (hand.Size.X / 2 + 0.01), 0, 0) * CFrame.Angles(math.rad(45), 0, 0), skin.sigil, material)
		end
	end
end

-- Ivory skins: a belt and collar in the class colour.
local function addAccents(character: Model, folder: Folder, skin: Skin)
	local lower = character:FindFirstChild("LowerTorso") or character:FindFirstChild("Torso")
	local upper = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	local material = Enum.Material.Foil
	if lower and lower:IsA("BasePart") then
		local y = if lower.Name == "Torso" then -lower.Size.Y / 2 + 0.12 else lower.Size.Y / 2 - 0.12
		inlay(lower, folder, Vector3.new(lower.Size.X + 0.05, 0.2, lower.Size.Z + 0.05), CFrame.new(0, y, 0), skin.sigil, material)
	end
	if upper and upper:IsA("BasePart") then
		inlay(upper, folder, Vector3.new(upper.Size.X * 0.55, 0.14, upper.Size.Z + 0.05), CFrame.new(0, upper.Size.Y / 2 - 0.07, 0), skin.sigil, material)
	end
end

local function clear(character: Model)
	local old = character:FindFirstChild("ClassSkin")
	if old then
		old:Destroy()
	end
end

local function apply(character: Model, skin: Skin?)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	-- Remember the real avatar once, so changing skins (or taking one off) restores it.
	if not originals[character] then
		local ok, description = pcall(function()
			return humanoid:GetAppliedDescription()
		end)
		if ok and description then
			originals[character] = description
		end
	end
	local wasSkinned = character:GetAttribute("ClassSkin") ~= nil
	clear(character)
	character:SetAttribute("ClassSkin", if skin then skin.id else nil)
	if wasSkinned and originals[character] then
		pcall(function()
			humanoid:ApplyDescription(originals[character])
		end)
		for _, name in BODY_PARTS do
			local limb = character:FindFirstChild(name)
			if limb and limb:IsA("BasePart") then
				limb.Material = Enum.Material.Plastic
				limb.Transparency = 0
			end
		end
	end
	if not skin then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = "ClassSkin"
	folder.Parent = character
	if skin.style ~= "sigil" then
		for _, child in character:GetChildren() do
			if child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") then
				child:Destroy()
			end
		end
		for _, name in BODY_PARTS do
			local limb = character:FindFirstChild(name)
			if limb and limb:IsA("BasePart") then
				local handAccent = skin.style == "ivory" and HANDS[name]
				limb.Color = if handAccent then skin.sigil else (skin.body or limb.Color)
				limb.Material = if handAccent then (skin.sigilMaterial or Enum.Material.Foil) else (skin.bodyMaterial or Enum.Material.SmoothPlastic)
				if skin.bodyMaterial == Enum.Material.Glass then
					limb.Transparency = if name == "Head" then 0 else 0.15
				end
			end
		end
		local bodyColors = character:FindFirstChildOfClass("BodyColors")
		if bodyColors and skin.body then
			bodyColors.HeadColor3 = skin.body
			bodyColors.TorsoColor3 = skin.body
			bodyColors.LeftArmColor3 = skin.body
			bodyColors.RightArmColor3 = skin.body
			bodyColors.LeftLegColor3 = skin.body
			bodyColors.RightLegColor3 = skin.body
		end
	end
	addSigils(character, folder, skin)
	if skin.style == "ivory" then
		addAccents(character, folder, skin)
	end
end

local function applyFor(player: Player)
	local character = player.Character
	local profile = PlayerDataService.get(player)
	if not character or not profile then
		return
	end
	local skin = SkinConfig.get(profile.equippedSkin)
	-- A skin from a class you no longer hold (rank reset by an admin, say) comes off.
	if skin and not canWear(player, skin) then
		skin = nil
	end
	apply(character, skin)
end

function SkinService.equip(player: Player, id: string)
	local profile = PlayerDataService.get(player)
	if not profile then
		return
	end
	if id ~= "" then
		local skin = SkinConfig.get(id)
		if not skin or not canWear(player, skin) then
			return
		end
	end
	profile.equippedSkin = id
	applyFor(player)
	push(player)
end

-- The Sculptor's transformation: dress the player in their class's first skin (or keep
-- their pick if it's already from this class). Returns the skin worn.
function SkinService.transform(player: Player): Skin?
	local profile = PlayerDataService.get(player)
	if not profile then
		return nil
	end
	local rank = rankOf(player)
	profile.skinRank = rank
	local current = SkinConfig.get(profile.equippedSkin)
	local skin = if current and current.rank == rank then current else SkinConfig.defaultFor(rank :: any)
	if skin then
		profile.equippedSkin = skin.id
	end
	applyFor(player)
	push(player)
	return skin
end

function SkinService.start()
	Net.get(RemoteNames.Events.RequestEquipSkin).OnServerEvent:Connect(function(player, id)
		if type(id) == "string" and #id < 40 then
			SkinService.equip(player, id)
		end
	end)
	local function watch(player: Player)
		player.CharacterAppearanceLoaded:Connect(function()
			applyFor(player)
		end)
		if player.Character and player:HasAppearanceLoaded() then
			applyFor(player)
		end
		push(player)
	end
	PlayerDataService.DataLoaded:Connect(watch)
	XPService.RankChanged:Connect(function(player: Player)
		applyFor(player)
		push(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		if player.Character then
			originals[player.Character] = nil
		end
	end)
	-- Characters are replaced on respawn; drop their stored descriptions.
	Players.PlayerAdded:Connect(function(player)
		player.CharacterRemoving:Connect(function(character)
			originals[character] = nil
		end)
	end)
end

return SkinService
