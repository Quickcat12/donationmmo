--!strict
-- NPCs built from a HumanoidDescription (colours and scale only, no catalog assets),
-- plus welded-on parts for hats, armour, uniforms and props. Used by the Ship Dock
-- (Colloway, guards, Sculptor) and the Duel Arenas (Trainers).

local Players = game:GetService("Players")

local NpcBuilder = {}

export type Colors = { skin: Color3, torso: Color3, legs: Color3, arms: Color3? }

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		if key ~= "Parent" then
			(p :: any)[key] = value
		end
	end
	p.Parent = props.Parent
	return p
end

-- Builds an R15 NPC standing at `cf` (feet on cf's position).
function NpcBuilder.npc(name: string, displayName: string, cf: CFrame, colors: Colors, parent: Instance, height: number?): Model
	local description = Instance.new("HumanoidDescription")
	description.HeadColor = colors.skin
	description.LeftArmColor = colors.arms or colors.torso
	description.RightArmColor = colors.arms or colors.torso
	description.TorsoColor = colors.torso
	description.LeftLegColor = colors.legs
	description.RightLegColor = colors.legs
	description.HeightScale = height or 1
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	local rig: Model
	if ok and model then
		rig = model
	else
		rig = Instance.new("Model")
		local root = part({ Name = "HumanoidRootPart", Size = Vector3.new(2, 2, 1), Transparency = 1, CFrame = cf, Parent = rig })
		part({ Name = "UpperTorso", Size = Vector3.new(2, 2.4, 1), Color = colors.torso, CFrame = cf, Parent = rig })
		part({ Name = "Head", Size = Vector3.new(1.2, 1.2, 1.2), Color = colors.skin, CFrame = cf * CFrame.new(0, 1.8, 0), Parent = rig })
		Instance.new("Humanoid").Parent = rig
		rig.PrimaryPart = root
	end
	rig.Name = name
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayName = displayName
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
		humanoid.NameDisplayDistance = 60
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
	local root = rig:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.Anchored = true
	end
	rig:PivotTo(cf + Vector3.new(0, 3 * (height or 1), 0))
	rig.Parent = parent
	return rig
end

-- Welds an extra part to one of the rig's limbs (offset is relative to the limb).
function NpcBuilder.attach(rig: Model, limbName: string, props: { [string]: any }, offset: CFrame): Part?
	local limb = rig:FindFirstChild(limbName) :: BasePart?
	if not limb then
		return nil
	end
	props.Anchored = false
	props.CanCollide = false
	props.CanQuery = false
	props.Massless = true
	props.CFrame = limb.CFrame * offset
	props.Parent = rig
	local p = part(props)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = limb
	weld.Part1 = p
	weld.Parent = p
	return p
end

function NpcBuilder.prompt(rig: Model, action: string, object: string, tag: string?): ProximityPrompt?
	local root = rig:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TalkPrompt"
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = root
	if tag then
		game:GetService("CollectionService"):AddTag(prompt, tag)
	end
	return prompt
end

-- A Gray legion uniform: fatigues, boots, belt, cap or helm. Used by Colloway (cap)
-- and his guards (helm + armour).
function NpcBuilder.grayUniform(rig: Model, officer: boolean)
	local fatigue = Color3.fromRGB(96, 100, 92)
	local dark = Color3.fromRGB(52, 54, 52)
	local silver = Color3.fromRGB(190, 195, 205)
	for _, limb in { "UpperTorso", "LowerTorso", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg" } do
		local p = rig:FindFirstChild(limb)
		if p and p:IsA("BasePart") then
			p.Color = if limb:find("Leg") then dark:Lerp(fatigue, 0.4) else fatigue
			p.Material = Enum.Material.Fabric
		end
	end
	for _, foot in { "LeftFoot", "RightFoot" } do
		NpcBuilder.attach(rig, foot, { Name = "Boot", Size = Vector3.new(0.85, 0.75, 1.15), Material = Enum.Material.Leather, Color = Color3.fromRGB(28, 26, 24) }, CFrame.new(0, 0.05, -0.08))
	end
	NpcBuilder.attach(rig, "LowerTorso", { Name = "Belt", Size = Vector3.new(2.06, 0.28, 1.08), Material = Enum.Material.Leather, Color = Color3.fromRGB(35, 32, 28) }, CFrame.new(0, 0.25, 0))
	NpcBuilder.attach(rig, "LowerTorso", { Name = "Buckle", Size = Vector3.new(0.34, 0.24, 0.06), Material = Enum.Material.Metal, Color = silver }, CFrame.new(0, 0.25, -0.56))
	NpcBuilder.attach(rig, "UpperTorso", { Name = "Collar", Size = Vector3.new(1.3, 0.25, 1.05), Material = Enum.Material.Fabric, Color = dark }, CFrame.new(0, 0.95, 0))
	NpcBuilder.attach(rig, "UpperTorso", { Name = "ChestPocketL", Size = Vector3.new(0.5, 0.45, 0.06), Material = Enum.Material.Fabric, Color = fatigue:Lerp(dark, 0.3) }, CFrame.new(-0.5, 0.25, -0.53))
	NpcBuilder.attach(rig, "UpperTorso", { Name = "ChestPocketR", Size = Vector3.new(0.5, 0.45, 0.06), Material = Enum.Material.Fabric, Color = fatigue:Lerp(dark, 0.3) }, CFrame.new(0.5, 0.25, -0.53))
	NpcBuilder.attach(rig, "UpperTorso", { Name = "Sigil", Size = Vector3.new(0.3, 0.3, 0.05), Material = Enum.Material.Metal, Color = silver }, CFrame.new(-0.5, 0.62, -0.55) * CFrame.Angles(0, 0, math.rad(45)))
	for side = -1, 1, 2 do
		NpcBuilder.attach(rig, if side < 0 then "LeftUpperArm" else "RightUpperArm", { Name = "Epaulette", Size = Vector3.new(1.05, 0.18, 1.1), Material = Enum.Material.Fabric, Color = dark }, CFrame.new(0, 0.55, 0))
		if officer then
			NpcBuilder.attach(rig, if side < 0 then "LeftUpperArm" else "RightUpperArm", { Name = "Rank", Size = Vector3.new(0.7, 0.06, 0.25), Material = Enum.Material.Metal, Color = silver }, CFrame.new(0, 0.66, 0))
		end
	end
	if officer then
		-- Peaked officer's cap and a ribbon bar.
		NpcBuilder.attach(rig, "Head", { Name = "Cap", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.55, 1.4, 1.4), Material = Enum.Material.Fabric, Color = fatigue:Lerp(dark, 0.5) }, CFrame.new(0, 0.65, 0) * CFrame.Angles(0, 0, math.rad(90)))
		NpcBuilder.attach(rig, "Head", { Name = "CapBrim", Size = Vector3.new(1.25, 0.1, 0.55), Material = Enum.Material.Leather, Color = Color3.fromRGB(20, 20, 22) }, CFrame.new(0, 0.42, -0.72))
		NpcBuilder.attach(rig, "Head", { Name = "CapBand", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.12, 1.43, 1.43), Material = Enum.Material.Metal, Color = silver }, CFrame.new(0, 0.44, 0) * CFrame.Angles(0, 0, math.rad(90)))
		NpcBuilder.attach(rig, "UpperTorso", { Name = "Ribbons", Size = Vector3.new(0.55, 0.16, 0.05), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(150, 40, 40) }, CFrame.new(0.5, 0.62, -0.55))
	else
		NpcBuilder.attach(rig, "Head", { Name = "Helm", Size = Vector3.new(1.3, 0.8, 1.3), Material = Enum.Material.Metal, Color = Color3.fromRGB(95, 98, 108) }, CFrame.new(0, 0.4, 0))
		NpcBuilder.attach(rig, "Head", { Name = "Crest", Size = Vector3.new(0.18, 0.5, 1.2), Material = Enum.Material.Fabric, Color = Color3.fromRGB(150, 40, 40) }, CFrame.new(0, 0.95, 0))
		NpcBuilder.attach(rig, "UpperTorso", { Name = "Chestplate", Size = Vector3.new(2.1, 1.7, 1.15), Material = Enum.Material.Metal, Color = Color3.fromRGB(105, 108, 118) }, CFrame.new(0, 0.1, 0))
	end
end

return NpcBuilder
