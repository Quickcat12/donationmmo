--!strict
-- Tuning for the moment-to-moment layer: Token orbs, timed gifts, the spin wheel and
-- random server events. These exist so a player always has something to grab in the
-- next ten seconds and a reason to stay ten more minutes - the "one more" pull every
-- chart-topping Roblox game has - while the real progression stays donating and
-- climbing worlds.
--
-- The spin wheel is FREE ONLY (timer + spins earned from gifts). It must never be sold
-- for Robux: paid random rewards fall under Roblox's paid-random-item rules, which the
-- owner wants to decide on deliberately.

local FunConfig = {}

-- Token orbs scattered over the island.
FunConfig.Orbs = {
	MaxOnIsland = 40,
	RespawnSeconds = 3,
	SpawnRadius = 210, -- studs from the plaza centre
	Tokens = 3,
	Xp = 5,
	RareChance = 0.05, -- "diamond orb"
	RareTokens = 25,
	RareXp = 40,
}

-- Timed gifts: claimable after this many minutes in the session.
export type GiftTier = { minutes: number, tokens: number, xp: number?, spins: number? }
FunConfig.Gifts = {
	{ minutes = 1, tokens = 20 },
	{ minutes = 3, tokens = 40 },
	{ minutes = 6, tokens = 75 },
	{ minutes = 10, tokens = 100, spins = 1 },
	{ minutes = 15, tokens = 150 },
	{ minutes = 25, tokens = 250, xp = 500 },
	{ minutes = 40, tokens = 400, spins = 1 },
	{ minutes = 60, tokens = 1000, xp = 1500 },
} :: { GiftTier }

-- Spin wheel segments (weights are relative).
export type SpinReward = { label: string, kind: "tokens" | "xp" | "boost", amount: number, weight: number, color: Color3 }
FunConfig.FreeSpinHours = 4
FunConfig.SpinRewards = {
	{ label = "50 💰", kind = "tokens", amount = 50, weight = 30, color = Color3.fromRGB(255, 205, 70) },
	{ label = "300 XP", kind = "xp", amount = 300, weight = 15, color = Color3.fromRGB(90, 200, 120) },
	{ label = "100 💰", kind = "tokens", amount = 100, weight = 22, color = Color3.fromRGB(255, 170, 60) },
	{ label = "2x XP 15m", kind = "boost", amount = 900, weight = 8, color = Color3.fromRGB(170, 110, 255) },
	{ label = "250 💰", kind = "tokens", amount = 250, weight = 12, color = Color3.fromRGB(255, 130, 80) },
	{ label = "1,000 XP", kind = "xp", amount = 1000, weight = 7, color = Color3.fromRGB(80, 170, 255) },
	{ label = "750 💰", kind = "tokens", amount = 750, weight = 5, color = Color3.fromRGB(255, 100, 140) },
	{ label = "JACKPOT 5K 💰", kind = "tokens", amount = 5000, weight = 1, color = Color3.fromRGB(255, 240, 120) },
} :: { SpinReward }

-- Random server events.
FunConfig.Events = {
	MinGapSeconds = 300,
	MaxGapSeconds = 420,
	TokenRainOrbs = 70,
	XpRushMultiplier = 2,
	XpRushSeconds = 180,
	TreasureTokens = 1500,
	TreasureXp = 500,
	TreasureSeconds = 180,
}

return FunConfig
