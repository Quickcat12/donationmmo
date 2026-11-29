--!strict
-- Generic completion tracking for parkour/obby courses. I can't build the physical
-- courses (that's 3D level design, not scriptable), but any finish-line part a builder
-- places just needs:
--   - CollectionService tag "ObbyFinish"
--   - Optional NumberValue attribute "XpReward" (defaults to 300 if unset)
--   - Optional StringValue attribute "CourseId" (defaults to the part's Name; used only
--     for the per-player cooldown so one course can't be spammed for infinite XP)

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net.Net)
local RemoteNames = require(ReplicatedStorage:WaitForChild("Shared").Net.RemoteNames)
local ObbyBuilder = require(script.Parent.Parent.World.ObbyBuilder)

local XPService = require(script.Parent.XPService)
local QuestService = require(script.Parent.QuestService)
local CheckpointService = require(script.Parent.CheckpointService)
local PlayerDataService = require(script.Parent.PlayerDataService)

local FINISH_TAG = "ObbyFinish"
local DEFAULT_XP_REWARD = 300
local COOLDOWN_SECONDS = 30

local ObbyService = {}

-- [player] = { [courseId]: lastCompletionUnix }
local cooldowns: { [Player]: { [string]: number } } = {}

-- Back to the island's main spawn (the "homeland").
local function sendHome(player: Player)
	local character = player.Character
	local spawn = Workspace:FindFirstChild("MainSpawn", true)
	if character and spawn and spawn:IsA("BasePart") then
		character:PivotTo(spawn.CFrame + Vector3.new(0, 4, 0))
	end
end

local lastReset: { [Player]: number } = {}

-- Speedruns: a run starts at a gate and ends at that course's finish.
local runs: { [Player]: { course: string, started: number } } = {}
local serverBest: { [string]: { name: string, time: number } } = {}

local function fmt(seconds: number): string
	return string.format("%d:%05.2f", seconds // 60, seconds % 60)
end

local function refreshBoards(courseId: string)
	local best = serverBest[courseId]
	for _, label in CollectionService:GetTagged("ObbyRecordLabel") do
		if label:IsA("TextLabel") and label:GetAttribute("CourseId") == courseId and best then
			label.Text = `⏱ Today's best: {best.name} {fmt(best.time)}`
		end
	end
end

-- Fell off or hit a hazard: back to the last checkpoint on this course, else its start.
local function resetToCheckpoint(player: Player, courseStart: CFrame?)
	local character = player.Character
	if not character or os.clock() - (lastReset[player] or 0) < 0.5 then
		return
	end
	lastReset[player] = os.clock()
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local target = CheckpointService.get(player)
	-- Only use the checkpoint if it's up in the sky courses (not a stale island one).
	if target and target.Position.Y < ObbyBuilder.COURSE_Y - 100 then
		target = nil
	end
	if not target and root then
		-- Nearest course start below/around the player.
		local best: CFrame? = courseStart
		if not best then
			local bestDist = math.huge
			for _, course in ObbyBuilder.Courses do
				if course.start then
					local d = (course.start.Position - root.Position).Magnitude
					if d < bestDist then
						best, bestDist = course.start, d
					end
				end
			end
		end
		target = best
	end
	if target then
		if root then
			root.AssemblyLinearVelocity = Vector3.zero
		end
		character:PivotTo(target)
	end
end

local function onFinishTouched(finishPart: BasePart, hit: BasePart)
	local character = hit:FindFirstAncestorOfClass("Model")
	if not character then
		return
	end
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end

	local courseId = (finishPart:GetAttribute("CourseId") :: string?) or finishPart.Name
	local playerCooldowns = cooldowns[player]
	if not playerCooldowns then
		playerCooldowns = {}
		cooldowns[player] = playerCooldowns
	end

	local lastCompletion = playerCooldowns[courseId]
	if lastCompletion and os.time() - lastCompletion < COOLDOWN_SECONDS then
		if finishPart:GetAttribute("SendHome") then
			sendHome(player)
		end
		return
	end
	playerCooldowns[courseId] = os.time()

	-- Speedrun result (only when the run started at this course's gate).
	local run = runs[player]
	if run and run.course == courseId then
		runs[player] = nil
		local elapsed = os.clock() - run.started
		local profile = PlayerDataService.get(player)
		local key = `{courseId}:{os.time() // 86400}`
		local pb = profile and profile.obbyBests[key]
		local newPb = not pb or elapsed < pb
		if profile and newPb then
			profile.obbyBests[key] = elapsed
		end
		local best = serverBest[courseId]
		local newRecord = not best or elapsed < best.time
		if newRecord then
			serverBest[courseId] = { name = player.DisplayName, time = elapsed }
			refreshBoards(courseId)
		end
		Net.get(RemoteNames.Events.ObbyEvent):FireClient(player, "finish", {
			time = elapsed,
			pb = if newPb then elapsed else pb,
			newPb = newPb,
			record = serverBest[courseId],
			newRecord = newRecord,
		})
	end

	local xpReward = (finishPart:GetAttribute("XpReward") :: number?) or DEFAULT_XP_REWARD
	XPService.grantXp(player, xpReward, `obby_{courseId}`)
	QuestService.reportProgress(player, "obby_finish")
	CheckpointService.clear(player)

	-- First-ever clear of a course feeds the journal's "finish every islet obby".
	local profile = PlayerDataService.get(player)
	if profile and not profile.obbiesCompleted[courseId] then
		profile.obbiesCompleted[courseId] = true
		QuestService.reportProgress(player, "obby_unique")
	end
	if finishPart:GetAttribute("SendHome") then
		Net.get(RemoteNames.Events.Notify):FireClient(player, { text = `🏁 Course complete! +{xpReward} XP. Flying you home...` })
		task.delay(1.2, sendHome, player)
	end
end

local function hookFinishPart(instance: Instance)
	if not instance:IsA("BasePart") then
		return
	end
	instance.Touched:Connect(function(hit)
		onFinishTouched(instance, hit)
	end)
end

function ObbyService.start()
	for _, part in CollectionService:GetTagged(FINISH_TAG) do
		hookFinishPart(part)
	end
	CollectionService:GetInstanceAddedSignal(FINISH_TAG):Connect(hookFinishPart)

	-- Obby Gates on the island fly you up to a course's start.
	local function hookGate(gate: Instance)
		if not gate:IsA("BasePart") then
			return
		end
		local cooldown: { [Player]: number } = {}
		gate.Touched:Connect(function(hit)
			local character = hit:FindFirstAncestorOfClass("Model")
			local player = character and Players:GetPlayerFromCharacter(character)
			local course = ObbyBuilder.get(gate:GetAttribute("CourseId") :: string? or "")
			if not player or not character or not course or not course.start or os.clock() - (cooldown[player] or 0) < 3 then
				return
			end
			cooldown[player] = os.clock()
			CheckpointService.clear(player)
			character:PivotTo(course.start)
			runs[player] = { course = course.id, started = os.clock() }
			Net.get(RemoteNames.Events.ObbyEvent):FireClient(player, "timer", { course = course.name, startedAt = workspace:GetServerTimeNow() })
		end)
	end
	for _, gate in CollectionService:GetTagged("ObbyGate") do
		hookGate(gate)
	end
	CollectionService:GetInstanceAddedSignal("ObbyGate"):Connect(hookGate)

	-- The void under each course.
	local function hookVoid(void: Instance)
		if not void:IsA("BasePart") then
			return
		end
		void.Touched:Connect(function(hit)
			local character = hit:FindFirstAncestorOfClass("Model")
			local player = character and Players:GetPlayerFromCharacter(character)
			if player then
				resetToCheckpoint(player, void:GetAttribute("StartCFrame") :: CFrame?)
			end
		end)
	end
	for _, void in CollectionService:GetTagged("ObbyVoid") do
		hookVoid(void)
	end
	CollectionService:GetInstanceAddedSignal("ObbyVoid"):Connect(hookVoid)

	-- Hazards (lasers, crushers) are detected on the client, where they move.
	Net.get(RemoteNames.Events.ObbyEvent).OnServerEvent:Connect(function(player, action)
		if action == "reset" then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root and root.Position.Y > ObbyBuilder.COURSE_Y - 120 then
				resetToCheckpoint(player, nil)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		cooldowns[player] = nil
		lastReset[player] = nil
		runs[player] = nil
	end)
end

return ObbyService
