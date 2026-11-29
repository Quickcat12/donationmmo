--!strict
-- Client half of the obby mechanics (the player's client owns their character's
-- physics, so these must run here):
--   BouncePad      - touching one launches you straight up (attribute "Launch", studs/s)
--   WindZone       - while inside the box you're pushed along attribute "Push" (studs/s²)
--   MovingPlatform - standing on one carries you with it instead of sliding off

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local ObbyFxController = {}

local lastBounce = 0
local bounceSound: Sound

local function rootPart(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function hookBounce(pad: Instance)
	if not pad:IsA("BasePart") then
		return
	end
	pad.Touched:Connect(function(hit)
		local character = player.Character
		if not character or not hit:IsDescendantOf(character) or os.clock() - lastBounce < 0.35 then
			return
		end
		local root = rootPart()
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not root or not humanoid or humanoid.Health <= 0 then
			return
		end
		lastBounce = os.clock()
		local v = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(v.X, (pad:GetAttribute("Launch") :: number?) or 70, v.Z)
		humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
		bounceSound:Play()
	end)
end

local function inside(zone: BasePart, point: Vector3): boolean
	local p = zone.CFrame:PointToObjectSpace(point)
	local half = zone.Size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z
end

function ObbyFxController.start()
	bounceSound = Instance.new("Sound")
	bounceSound.SoundId = "rbxasset://sounds/action_jump.mp3"
	bounceSound.Volume = 0.6
	bounceSound.PlaybackSpeed = 1.3
	bounceSound.Parent = SoundService

	for _, pad in CollectionService:GetTagged("BouncePad") do
		hookBounce(pad)
	end
	CollectionService:GetInstanceAddedSignal("BouncePad"):Connect(hookBounce)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local lastPlatform: BasePart? = nil
	local lastPlatformCf: CFrame? = nil

	RunService.Heartbeat:Connect(function(dt)
		local root = rootPart()
		if not root then
			lastPlatform = nil
			return
		end

		-- Wind: a steady push, capped so it nudges rather than flings.
		for _, zone in CollectionService:GetTagged("WindZone") do
			if zone:IsA("BasePart") and inside(zone, root.Position) then
				local push = (zone:GetAttribute("Push") :: Vector3?) or Vector3.zero
				local v = root.AssemblyLinearVelocity + push * dt
				local along = v:Dot(push.Unit)
				if along > push.Magnitude * 0.9 then
					v -= push.Unit * (along - push.Magnitude * 0.9)
				end
				root.AssemblyLinearVelocity = v
			end
		end

		-- Moving platforms: apply the platform's own motion since last frame.
		rayParams.FilterDescendantsInstances = { player.Character :: Instance }
		local hit = Workspace:Raycast(root.Position, Vector3.new(0, -4.5, 0), rayParams)
		local platform = hit and hit.Instance
		if platform and CollectionService:HasTag(platform, "MovingPlatform") then
			if platform == lastPlatform and lastPlatformCf then
				local delta = platform.CFrame * lastPlatformCf:Inverse()
				root.CFrame = delta * root.CFrame
			end
			lastPlatform = platform
			lastPlatformCf = platform.CFrame
		else
			lastPlatform = nil
			lastPlatformCf = nil
		end
	end)
end

return ObbyFxController
