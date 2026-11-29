--!strict
-- Duel rules, shared by server (CombatService/DuelService) and client (CombatController).
--
-- A duel: two players inside an arena's shield, 2 minutes. A knockout wins outright;
-- otherwise whoever dealt more damage wins. An exact tie pays nobody. Winning pays XP
-- and Tokens, losing costs a little XP (never enough to drop your Color).
--
-- Combat: light-attack chains per weapon class (the last hit of a chain is a finisher
-- with knockback), a heavy attack (launcher), lock-on, smart dashes, multi-jumps, block.

local DuelConfig = {}

DuelConfig.MatchSeconds = 120
DuelConfig.InviteSeconds = 20
DuelConfig.CountdownSeconds = 4
DuelConfig.BaseHealth = 100
DuelConfig.WinXp = 250
DuelConfig.WinTokens = 60
DuelConfig.LossXp = 120 -- never below the floor of your current Color
DuelConfig.WinnerPotShare = 0.1 -- the winning duelist's cut of the spectator Token pot
DuelConfig.BetAmounts = { 25, 100, 500, 2500 }

-- Movement (in arena)
DuelConfig.DashDistance = 22
DuelConfig.DashTime = 0.18
DuelConfig.DashCooldown = 1.1
DuelConfig.BaseJumps = 2 -- double jump for everyone; agility unlocks the third
DuelConfig.TripleJumpAgility = 3
DuelConfig.BlockReduction = 0.7
DuelConfig.BlockSpeed = 7

-- Trainer stats: each level costs Tokens; each Color can train further.
DuelConfig.Stats = {
	{ id = "health", name = "Vitality", icon = "❤️", perLevel = "+12 max health", description = "More health in duels." },
	{ id = "agility", name = "Agility", icon = "💨", perLevel = "+0.8 speed, faster dashes", description = "Speed, dash cooldown, and the triple jump at level 3." },
	{ id = "power", name = "Power", icon = "💪", perLevel = "+5% damage", description = "Every hit lands harder." },
	{ id = "defense", name = "Guard", icon = "🛡️", perLevel = "-4% damage taken", description = "Take less from every hit." },
}

-- Max level per stat by Color (rank order 1..7).
DuelConfig.StatCaps = { 2, 3, 4, 5, 7, 9, 12 }

function DuelConfig.statCost(level: number): number
	return 150 * (level + 1) ^ 2
end

export type StatLevels = { agility: number, health: number, power: number, defense: number }

function DuelConfig.maxHealth(stats: StatLevels): number
	return DuelConfig.BaseHealth + 12 * (stats.health or 0)
end

function DuelConfig.damageScale(stats: StatLevels): number
	return 1 + 0.05 * (stats.power or 0)
end

function DuelConfig.defenseScale(stats: StatLevels): number
	return math.max(0.4, 1 - 0.04 * (stats.defense or 0))
end

function DuelConfig.walkSpeed(stats: StatLevels): number
	return 18 + 0.8 * (stats.agility or 0)
end

function DuelConfig.dashCooldown(stats: StatLevels): number
	return DuelConfig.DashCooldown * math.max(0.55, 1 - 0.05 * (stats.agility or 0))
end

function DuelConfig.maxJumps(stats: StatLevels): number
	return if (stats.agility or 0) >= DuelConfig.TripleJumpAgility then 3 else DuelConfig.BaseJumps
end

-- Weapon classes. `combo` is the light chain: each step names a procedural animation
-- (CombatAnimations), its damage multiplier, swing arc (degrees, for hit checks) and
-- knockback. `heavy` is the launcher. Ranged classes fire projectiles instead.
export type ComboStep = { anim: string, mult: number, arc: number, knockback: number, lift: number? }
export type WeaponClass = {
	ranged: boolean,
	combo: { ComboStep },
	heavy: ComboStep,
	comboReset: number, -- seconds before the chain resets
}

DuelConfig.Classes = {
	sword = {
		ranged = false,
		comboReset = 0.9,
		combo = {
			{ anim = "slashRight", mult = 1, arc = 100, knockback = 4 },
			{ anim = "slashLeft", mult = 1, arc = 100, knockback = 4 },
			{ anim = "overhead", mult = 1.6, arc = 70, knockback = 26 },
		},
		heavy = { anim = "uppercutSlash", mult = 1.4, arc = 80, knockback = 8, lift = 45 },
	},
	dagger = {
		ranged = false,
		comboReset = 0.7,
		combo = {
			{ anim = "stab", mult = 1, arc = 60, knockback = 2 },
			{ anim = "stabLeft", mult = 1, arc = 60, knockback = 2 },
			{ anim = "stab", mult = 1, arc = 60, knockback = 2 },
			{ anim = "backhand", mult = 1.2, arc = 90, knockback = 3 },
			{ anim = "spinSlash", mult = 1.8, arc = 360, knockback = 22 },
		},
		heavy = { anim = "lungeStab", mult = 2, arc = 50, knockback = 14 },
	},
	saber = {
		ranged = false,
		comboReset = 0.9,
		combo = {
			{ anim = "wideRight", mult = 1, arc = 150, knockback = 5 },
			{ anim = "wideLeft", mult = 1, arc = 150, knockback = 5 },
			{ anim = "wideRight", mult = 1.1, arc = 150, knockback = 5 },
			{ anim = "spinSlash", mult = 1.7, arc = 360, knockback = 28 },
		},
		heavy = { anim = "uppercutSlash", mult = 1.5, arc = 100, knockback = 6, lift = 50 },
	},
	razor = {
		ranged = false,
		comboReset = 1.0,
		combo = {
			{ anim = "whipRight", mult = 1, arc = 120, knockback = 6 },
			{ anim = "whipLeft", mult = 1, arc = 120, knockback = 6 },
			{ anim = "whipOverhead", mult = 1.2, arc = 70, knockback = 8 },
			{ anim = "whipSpin", mult = 2.1, arc = 360, knockback = 34 },
		},
		heavy = { anim = "whipLash", mult = 1.8, arc = 40, knockback = 12, lift = 40 },
	},
	fists = {
		ranged = false,
		comboReset = 0.6,
		combo = {
			{ anim = "jabLeft", mult = 1, arc = 70, knockback = 2 },
			{ anim = "jabRight", mult = 1, arc = 70, knockback = 2 },
			{ anim = "hookLeft", mult = 1.1, arc = 90, knockback = 3 },
			{ anim = "hookRight", mult = 1.1, arc = 90, knockback = 3 },
			{ anim = "pulseBlast", mult = 2.2, arc = 80, knockback = 40 },
		},
		heavy = { anim = "uppercut", mult = 1.6, arc = 70, knockback = 4, lift = 60 },
	},
	pistol = {
		ranged = true,
		comboReset = 1,
		combo = { { anim = "shoot", mult = 1, arc = 0, knockback = 2 } },
		heavy = { anim = "chargeShot", mult = 2.4, arc = 0, knockback = 18 },
	},
	blaster = {
		ranged = true,
		comboReset = 1,
		combo = { { anim = "shootHeavy", mult = 1, arc = 0, knockback = 12 } },
		heavy = { anim = "chargeShot", mult = 2.2, arc = 0, knockback = 30 },
	},
} :: { [string]: WeaponClass }

DuelConfig.HeavyCooldown = 2.2
DuelConfig.ReloadSeconds = 1.4

return DuelConfig
