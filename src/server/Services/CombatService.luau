--!strict
-- Duel combat, server side. Clients drive their own movement (dashes, multi-jumps) and
-- send attacks; the server checks the weapon, cooldowns, range and facing, works out
-- the damage (weapon x combo step x Power x the defender's Guard, armour and block),
-- then tells everyone what to play (CombatFx) and the defender which way they fly.
--
-- Combat only exists inside a live duel (DuelService); weapons do nothing elsewhere.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ItemConfig = require(Shared.Config.ItemConfig)
local DuelConfig = require(Shared.Config.DuelConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)

local DuelService = require(script.Parent.DuelService)
local ItemService = require(script.Parent.ItemService)

local CombatService = {}

type ItemInfo = ItemConfig.ItemInfo

type Fighter = {
	lastLight: number,
	lastHeavy: number,
	lastShot: number,
	ammo: number,
	reloadUntil: number,
	blocking: boolean,
	step: number,
}

local fighters: { [Player]: Fighter } = {}
local fxEvent: RemoteEvent

local function fighter(player: Player): Fighter
	local f = fighters[player]
	if not f then
		f = { lastLight = 0, lastHeavy = 0, lastShot = 0, ammo = -1, reloadUntil = 0, blocking = false, step = 0 }
		fighters[player] = f
	end
	return f
end

local function equippedWeapon(player: Player): (ItemInfo?, Tool?)
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local id = tool and tool:GetAttribute("ItemId")
	local item = type(id) == "string" and ItemConfig.get(id) or nil
	if item and item.kind == "weapon" and item.weaponClass then
		return item, tool
	end
	return nil, nil
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Final damage of one hit, after every modifier on both sides.
local function computeDamage(attacker: Player, victim: Player, base: number, facingVictim: boolean): (number, boolean)
	local a = DuelService.statsOf(attacker)
	local v = DuelService.statsOf(victim)
	local dmg = base * DuelConfig.damageScale(a) * DuelConfig.defenseScale(v)
	local armor = ItemService.equippedArmor(victim)
	if armor and armor.reduction then
		dmg *= 1 - armor.reduction
	end
	local blocked = false
	local vf = fighters[victim]
	if vf and vf.blocking and facingVictim then
		dmg *= 1 - DuelConfig.BlockReduction
		blocked = true
	end
	return dmg, blocked
end

local function knockback(victim: Player, from: Vector3, strength: number, lift: number?)
	local root = rootOf(victim)
	if not root then
		return
	end
	local armor = ItemService.equippedArmor(victim)
	local resist = if armor and armor.knockbackResist then armor.knockbackResist else 0
	local flat = Vector3.new(root.Position.X - from.X, 0, root.Position.Z - from.Z)
	local dir = if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, 1)
	local velocity = dir * strength * 2.2 * (1 - resist) + Vector3.new(0, (lift or 0) + strength * 0.6, 0) * (1 - resist * 0.5)
	-- The victim's client owns their physics, so it applies the push.
	fxEvent:FireClient(victim, { kind = "knockback", velocity = velocity, stun = math.clamp(strength / 60, 0.1, 0.6) })
end

local function hitFx(at: Vector3, color: Color3, amount: number, blocked: boolean, victim: Player)
	fxEvent:FireAllClients({ kind = "hit", position = at, color = color, amount = math.floor(amount + 0.5), blocked = blocked, victim = victim })
end

local function melee(player: Player, item: ItemInfo, step: DuelConfig.ComboStep)
	local victim = DuelService.opponentOf(player)
	local root = rootOf(player)
	local vroot = victim and rootOf(victim)
	if not victim or not root or not vroot then
		return
	end
	local offset = vroot.Position - root.Position
	local flat = Vector3.new(offset.X, 0, offset.Z)
	-- A little latency tolerance on reach; vertical reach is generous (air combos).
	if flat.Magnitude > (item.range or 6) + 2 or math.abs(offset.Y) > 9 then
		return
	end
	if step.arc < 360 and flat.Magnitude > 1 then
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
		local angle = math.deg(math.acos(math.clamp(look:Dot(flat.Unit), -1, 1)))
		if angle > step.arc / 2 + 25 then
			return
		end
	end
	local vlook = Vector3.new(vroot.CFrame.LookVector.X, 0, vroot.CFrame.LookVector.Z)
	local facing = flat.Magnitude > 0.1 and vlook.Unit:Dot(-flat.Unit) > 0.2
	local dmg, blocked = computeDamage(player, victim, (item.damage or 10) * step.mult, facing)
	local dealt = DuelService.applyDamage(player, victim, dmg)
	if dealt <= 0 and not blocked then
		return
	end
	hitFx(vroot.Position + Vector3.new(0, 1, 0), item.glowColor or Color3.fromRGB(255, 235, 200), dealt, blocked, victim)
	if not blocked then
		knockback(victim, root.Position, step.knockback, step.lift)
	end
	-- RecoilArmor sends part of melee damage back.
	local armor = ItemService.equippedArmor(victim)
	if armor and armor.reflect and dealt > 0 then
		local back = DuelService.applyDamage(victim, player, dealt * armor.reflect)
		if back > 0 then
			hitFx(root.Position + Vector3.new(0, 1, 0), armor.accent, back, false, player)
		end
	end
end

local function shoot(player: Player, item: ItemInfo, aim: Vector3, charged: boolean)
	local f = fighter(player)
	local now = os.clock()
	if now < f.reloadUntil then
		return
	end
	if f.ammo < 0 then
		f.ammo = item.ammo or 6
	end
	if f.ammo <= 0 then
		f.reloadUntil = now + DuelConfig.ReloadSeconds
		f.ammo = item.ammo or 6
		fxEvent:FireClient(player, { kind = "reload", seconds = DuelConfig.ReloadSeconds })
		return
	end
	f.ammo -= 1
	local root = rootOf(player)
	local victim = DuelService.opponentOf(player)
	if not root then
		return
	end
	local origin = root.Position + Vector3.new(0, 1.5, 0) + root.CFrame.LookVector * 2
	local direction = if aim.Magnitude > 0.1 then aim.Unit else root.CFrame.LookVector
	local range = item.range or 100
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = {}
	if player.Character then
		table.insert(ignore, player.Character)
	end
	for _, wall in CollectionService:GetTagged("ArenaShield") do
		table.insert(ignore, wall)
	end
	params.FilterDescendantsInstances = ignore
	local result = Workspace:Raycast(origin, direction * range, params)
	local hitPos = if result then result.Position else origin + direction * range
	local color = item.glowColor or Color3.fromRGB(255, 180, 90)
	fxEvent:FireAllClients({ kind = "shot", from = origin, to = hitPos, color = color, speed = item.projectileSpeed or 200, heavy = charged or item.weaponClass == "blaster", shooter = player })
	if not result or not victim or not victim.Character or not result.Instance:IsDescendantOf(victim.Character) then
		return
	end
	local class = DuelConfig.Classes[item.weaponClass or "pistol"]
	local step = if charged then class.heavy else class.combo[1]
	local vroot = rootOf(victim)
	local facing = false
	if vroot then
		local vlook = Vector3.new(vroot.CFrame.LookVector.X, 0, vroot.CFrame.LookVector.Z)
		facing = vlook.Magnitude > 0 and vlook.Unit:Dot(-Vector3.new(direction.X, 0, direction.Z).Unit) > 0.2
	end
	local dmg, blocked = computeDamage(player, victim, (item.damage or 8) * step.mult, facing)
	local travel = (hitPos - origin).Magnitude / (item.projectileSpeed or 200)
	task.delay(travel, function()
		local dealt = DuelService.applyDamage(player, victim, dmg)
		if dealt > 0 or blocked then
			hitFx(hitPos, color, dealt, blocked, victim)
			if not blocked then
				knockback(victim, origin, step.knockback, step.lift)
			end
		end
	end)
end

------------------------------------------------------------------------------------
-- Practice: Training Dummies by every arena take hits outside duels (no rewards).
------------------------------------------------------------------------------------

local PRACTICE_RANGE = 26
local dummyHitAt: { [Model]: number } = {}

local function nearestDummy(player: Player): Model?
	local root = rootOf(player)
	if not root then
		return nil
	end
	local best: Model? = nil
	local bestDist = PRACTICE_RANGE
	for _, dummy in CollectionService:GetTagged("TrainingDummy") do
		local droot = dummy:IsA("Model") and dummy:FindFirstChild("HumanoidRootPart") :: BasePart?
		if droot then
			local d = (droot.Position - root.Position).Magnitude
			if d < bestDist then
				best, bestDist = dummy :: Model, d
			end
		end
	end
	return best
end

local function hitDummy(player: Player, dummy: Model, base: number, at: Vector3, color: Color3)
	local humanoid = dummy:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local dmg = math.floor(base * DuelConfig.damageScale(DuelService.statsOf(player)) + 0.5)
	humanoid.Health = math.max(1, humanoid.Health - dmg)
	dummyHitAt[dummy] = os.clock()
	fxEvent:FireAllClients({ kind = "hit", position = at, color = color, amount = dmg, blocked = false })
	fxEvent:FireAllClients({ kind = "anim", player = nil, dummy = dummy, anim = "stagger" })
end

local function dummyMelee(player: Player, item: ItemInfo, step: DuelConfig.ComboStep, dummy: Model)
	local root = rootOf(player)
	local droot = dummy:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not droot then
		return
	end
	local offset = droot.Position - root.Position
	local flat = Vector3.new(offset.X, 0, offset.Z)
	if flat.Magnitude > (item.range or 6) + 2.5 then
		return
	end
	if step.arc < 360 and flat.Magnitude > 1 then
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
		if math.deg(math.acos(math.clamp(look:Dot(flat.Unit), -1, 1))) > step.arc / 2 + 30 then
			return
		end
	end
	hitDummy(player, dummy, (item.damage or 10) * step.mult, droot.Position + Vector3.new(0, 1, 0), item.glowColor or Color3.fromRGB(255, 235, 200))
end

local function dummyShoot(player: Player, item: ItemInfo, aim: Vector3, charged: boolean, dummy: Model)
	local root = rootOf(player)
	local droot = dummy:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not droot then
		return
	end
	local origin = root.Position + Vector3.new(0, 1.5, 0) + root.CFrame.LookVector * 2
	local direction = if aim.Magnitude > 0.1 then aim.Unit else root.CFrame.LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
	local result = Workspace:Raycast(origin, direction * (item.range or 100), params)
	local hitPos = if result then result.Position else origin + direction * (item.range or 100)
	local color = item.glowColor or Color3.fromRGB(255, 180, 90)
	fxEvent:FireAllClients({ kind = "shot", from = origin, to = hitPos, color = color, speed = item.projectileSpeed or 200, heavy = charged, shooter = player })
	if result and result.Instance:IsDescendantOf(dummy) then
		local class = DuelConfig.Classes[item.weaponClass or "pistol"]
		local step = if charged then class.heavy else class.combo[1]
		task.delay((hitPos - origin).Magnitude / (item.projectileSpeed or 200), hitDummy, player, dummy, (item.damage or 8) * step.mult, hitPos, color)
	end
end

local function onAction(player: Player, kind: unknown, a: unknown, b: unknown)
	local match = DuelService.matchOf(player)
	local practice: Model? = nil
	if not match or match.phase ~= "fight" then
		if match then
			return -- countdown
		end
		practice = nearestDummy(player)
		if not practice then
			return
		end
	end
	local f = fighter(player)
	local now = os.clock()
	if kind == "block" then
		f.blocking = a == true
		fxEvent:FireAllClients({ kind = "block", player = player, on = f.blocking })
		return
	elseif kind == "move" then
		-- Dashes and air jumps: purely visual for everyone else.
		if a == "dash" or a == "jump" then
			fxEvent:FireAllClients({ kind = "move", player = player, move = a, exclude = player })
		end
		return
	end
	local item = equippedWeapon(player)
	if not item then
		return
	end
	local class = DuelConfig.Classes[item.weaponClass or "sword"]
	if not class or f.blocking then
		return
	end
	if kind == "light" then
		local cooldown = (item.cooldown or 0.4) * 0.8
		if now - f.lastLight < cooldown then
			return
		end
		if class.ranged then
			f.lastLight = now
			if typeof(a) == "Vector3" then
				if practice then
					dummyShoot(player, item, a, false, practice)
				else
					shoot(player, item, a, false)
				end
			end
			fxEvent:FireAllClients({ kind = "anim", player = player, anim = class.combo[1].anim, class = item.weaponClass, exclude = player })
			return
		end
		-- Combo chain: the client says which step; only accept the next one (or a restart).
		local requested = if type(a) == "number" then math.floor(a) else 1
		local expected = if now - f.lastLight > class.comboReset then 1 else f.step % #class.combo + 1
		if requested ~= expected and requested ~= 1 then
			requested = expected
		end
		f.step = requested
		f.lastLight = now
		local step = class.combo[requested]
		fxEvent:FireAllClients({ kind = "anim", player = player, anim = step.anim, class = item.weaponClass, exclude = player })
		-- Hits land partway through the swing.
		if practice then
			task.delay(0.12, dummyMelee, player, item, step, practice)
		else
			task.delay(0.12, melee, player, item, step)
		end
	elseif kind == "heavy" then
		if now - f.lastHeavy < DuelConfig.HeavyCooldown then
			return
		end
		f.lastHeavy = now
		fxEvent:FireAllClients({ kind = "anim", player = player, anim = class.heavy.anim, class = item.weaponClass, exclude = player })
		if class.ranged then
			if typeof(a) == "Vector3" then
				if practice then
					task.delay(0.35, dummyShoot, player, item, a, true, practice)
				else
					task.delay(0.35, shoot, player, item, a, true)
				end
			end
		elseif practice then
			task.delay(0.2, dummyMelee, player, item, class.heavy, practice)
		else
			task.delay(0.2, melee, player, item, class.heavy)
		end
	elseif kind == "reload" then
		f.ammo = item.ammo or 6
		f.reloadUntil = now + DuelConfig.ReloadSeconds
		fxEvent:FireClient(player, { kind = "reload", seconds = DuelConfig.ReloadSeconds })
	end
	local _ = b
end

function CombatService.start()
	fxEvent = Net.get(RemoteNames.Events.CombatFx)
	Net.get(RemoteNames.Events.CombatAction).OnServerEvent:Connect(onAction)
	-- Dummies heal back up a few seconds after the last hit.
	task.spawn(function()
		while true do
			task.wait(1)
			for _, dummy in CollectionService:GetTagged("TrainingDummy") do
				local humanoid = dummy:FindFirstChildOfClass("Humanoid")
				if humanoid and dummy:IsA("Model") and os.clock() - (dummyHitAt[dummy] or 0) > 4 then
					humanoid.Health = humanoid.MaxHealth
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		fighters[player] = nil
	end)
end

return CombatService
