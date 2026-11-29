--!strict
-- Lobby items: things to ride, toss and show off between donations. Three ways to get
-- them, each tied to the progression loop:
--   "shop"     - bought with Tokens (earned from every XP-paying activity). Some shop
--                items only appear in higher worlds' shops (minWorld), so climbing
--                unlocks cooler stock, not just bigger multipliers.
--   "gamepass" - the insane ones, sold as game-owned Game Passes (Robux). Owned
--                forever, usable in every world.
--
-- Kinds:
--   "vehicle" - a Tool; equipping mounts a ride under the character (speed + hover)
--   "toy"     - a Tool with an effect on use (confetti, money burst, jetpack thrust...)
--   "trail"   - a cosmetic trail, equipped from the Items panel and saved
--
-- `model` names a template in ServerStorage.ItemAssets (Blender, art/blender/items.py);
-- items still work with primitive stand-ins if the asset hasn't been imported.

export type ItemInfo = {
	id: string,
	name: string,
	kind: "vehicle" | "toy" | "trail" | "weapon",
	source: "shop" | "gamepass",
	price: number, -- Tokens for shop items, Robux for gamepasses (display only)
	gamepassId: number?, -- filled in by scripts/monetization/create_products.py
	minWorld: number?, -- shop stock: only sold in worlds with order >= this
	model: string?,
	icon: string,
	accent: Color3,
	description: string,
	-- Behaviour knobs (by kind)
	speed: number?, -- vehicle WalkSpeed
	hover: number?, -- vehicle extra HipHeight
	pose: string?, -- vehicle rider pose: "stand" | "sit"
	jumpPower: number?, -- vehicle JumpPower while mounted
	effect: string?, -- toy: "confetti" | "money" | "jetpack" | "balloon"
	trailColors: { Color3 }?,
	-- weapon (duel arenas only)
	damage: number?,
	range: number?,
	cooldown: number?,
	bladeColor: Color3?,
	glowColor: Color3?,
}

local ItemConfig = {}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

ItemConfig.Items = {
	-- Everyday shop (every world)
	{
		id = "razor",
		name = "Kick Scooter",
		kind = "vehicle",
		source = "shop",
		price = 150,
		model = "Scooter",
		icon = "🛴",
		accent = rgb(210, 210, 220),
		description = "Zip between booths at double speed.",
		speed = 30,
		hover = 0.6,
		pose = "stand",
	},
	{
		id = "confetti_popper",
		name = "Confetti Popper",
		kind = "toy",
		source = "shop",
		price = 60,
		model = "ConfettiPopper",
		icon = "🎉",
		accent = rgb(255, 120, 200),
		description = "Celebrate a donation. Tap to pop.",
		effect = "confetti",
	},
	{
		id = "party_balloon",
		name = "Party Balloon",
		kind = "toy",
		source = "shop",
		price = 100,
		model = "Balloon",
		icon = "🎈",
		accent = rgb(255, 80, 90),
		description = "Floaty jumps while you hold it.",
		effect = "balloon",
	},
	-- World-gated shop stock: cooler the higher you climb
	{
		id = "sparkle_trail",
		name = "Sparkle Trail",
		kind = "trail",
		source = "shop",
		price = 250,
		minWorld = 3,
		icon = "✨",
		accent = rgb(120, 230, 140),
		description = "Green District stock. A soft sparkling trail.",
		trailColors = { rgb(160, 255, 170), rgb(255, 255, 255) },
	},
	{
		id = "neon_scooter",
		name = "Neon Scooter",
		kind = "vehicle",
		source = "shop",
		price = 600,
		minWorld = 5,
		model = "Scooter",
		icon = "⚡",
		accent = rgb(80, 170, 255),
		description = "Blue Heights stock. Glowing deck, faster ride.",
		speed = 36,
		hover = 0.6,
		pose = "stand",
	},
	{
		id = "gold_scooter",
		name = "Gold Scooter",
		kind = "vehicle",
		source = "shop",
		price = 1500,
		minWorld = 7,
		model = "Scooter",
		icon = "👑",
		accent = rgb(230, 190, 60),
		description = "Gold Quarter stock. Solid gold, naturally.",
		speed = 38,
		hover = 0.6,
		pose = "stand",
	},
	{
		id = "crystal_hoverboard",
		name = "Crystal Hoverboard",
		kind = "vehicle",
		source = "shop",
		price = 3000,
		minWorld = 8,
		model = "Hoverboard",
		icon = "💎",
		accent = rgb(110, 230, 250),
		description = "Diamond Realm stock. Glides a hand above the ground.",
		speed = 42,
		hover = 2.2,
		pose = "stand",
		jumpPower = 60,
	},
	{
		id = "comet_trail",
		name = "Comet Trail",
		kind = "trail",
		source = "shop",
		price = 5000,
		minWorld = 9,
		icon = "☄️",
		accent = rgb(255, 200, 255),
		description = "Celestial stock. A streak of starlight.",
		trailColors = { rgb(255, 230, 255), rgb(200, 150, 255), rgb(120, 200, 255) },
	},
	-- Duel weapons: only deal damage inside Duel Arenas. Every world's shop stocks the
	-- next tier, so the best blades are a visible reason to climb.
	{
		id = "training_sword",
		name = "Training Sword",
		kind = "weapon",
		source = "shop",
		price = 120,
		model = "Sword",
		icon = "🗡️",
		accent = rgb(200, 205, 215),
		description = "Duel Arena starter blade.",
		damage = 12,
		range = 6,
		cooldown = 0.6,
	},
	{
		id = "razor_blade",
		name = "Razor",
		kind = "weapon",
		source = "shop",
		price = 450,
		model = "Razor",
		icon = "⚔️",
		accent = rgb(220, 220, 230),
		description = "A whip-blade held rigid. Longer reach than a sword.",
		damage = 15,
		range = 8.5,
		cooldown = 0.7,
		glowColor = rgb(255, 230, 180),
	},
	{
		id = "jade_razor",
		name = "Jade Razor",
		kind = "weapon",
		source = "shop",
		price = 1500,
		minWorld = 3,
		model = "Razor",
		icon = "⚔️",
		accent = rgb(90, 210, 120),
		description = "Green District forge. Sharper, faster.",
		damage = 17,
		range = 8.5,
		cooldown = 0.65,
		bladeColor = rgb(120, 220, 150),
		glowColor = rgb(120, 255, 160),
	},
	{
		id = "storm_razor",
		name = "Storm Razor",
		kind = "weapon",
		source = "shop",
		price = 3500,
		minWorld = 5,
		model = "Razor",
		icon = "⚔️",
		accent = rgb(80, 160, 255),
		description = "Blue Heights forge. Crackles with light.",
		damage = 19,
		range = 9,
		cooldown = 0.62,
		bladeColor = rgb(150, 190, 255),
		glowColor = rgb(110, 180, 255),
	},
	{
		id = "amethyst_razor",
		name = "Amethyst Razor",
		kind = "weapon",
		source = "shop",
		price = 7000,
		minWorld = 6,
		model = "Razor",
		icon = "⚔️",
		accent = rgb(180, 110, 240),
		description = "Purple Gardens forge.",
		damage = 21,
		range = 9,
		cooldown = 0.6,
		bladeColor = rgb(190, 140, 250),
		glowColor = rgb(210, 150, 255),
	},
	{
		id = "gold_razor",
		name = "Gold Razor",
		kind = "weapon",
		source = "shop",
		price = 15000,
		minWorld = 7,
		model = "Razor",
		icon = "⚔️",
		accent = rgb(230, 190, 60),
		description = "Gold Quarter forge. The blade of the elite.",
		damage = 23,
		range = 9.5,
		cooldown = 0.58,
		bladeColor = rgb(235, 195, 80),
		glowColor = rgb(255, 220, 120),
	},
	{
		id = "diamond_razor",
		name = "Diamond Razor",
		kind = "weapon",
		source = "shop",
		price = 30000,
		minWorld = 8,
		model = "Razor",
		icon = "⚔️",
		accent = rgb(110, 230, 250),
		description = "Diamond Realm forge. Cuts light itself.",
		damage = 25,
		range = 10,
		cooldown = 0.55,
		bladeColor = rgb(190, 240, 255),
		glowColor = rgb(140, 240, 255),
	},
	{
		id = "celestial_razor",
		name = "Celestial Razor",
		kind = "weapon",
		source = "shop",
		price = 60000,
		minWorld = 9,
		model = "Razor",
		icon = "⚔️",
		accent = rgb(255, 210, 255),
		description = "Celestial forge. A sliver of a star.",
		damage = 27,
		range = 10.5,
		cooldown = 0.52,
		bladeColor = rgb(255, 240, 255),
		glowColor = rgb(255, 190, 255),
	},
	-- Gamepass store: the insane ones
	{
		id = "hoverbike",
		name = "Hoverbike",
		kind = "vehicle",
		source = "gamepass",
		price = 499,
		gamepassId = 2100247979,
		model = "Hoverbike",
		icon = "🏍️",
		accent = rgb(255, 120, 60),
		description = "Hovering superbike. Fastest thing on the island.",
		speed = 54,
		hover = 3.2,
		pose = "sit",
		jumpPower = 65,
	},
	{
		id = "jetpack",
		name = "Jetpack",
		kind = "toy",
		source = "gamepass",
		price = 399,
		gamepassId = 2099540086,
		model = "Jetpack",
		icon = "🚀",
		accent = rgb(255, 170, 60),
		description = "Hold to fly. Rooftop booths, here you come.",
		effect = "jetpack",
	},
	{
		id = "money_gun",
		name = "Robux Rain Gun",
		kind = "toy",
		source = "gamepass",
		price = 299,
		gamepassId = 2099750002,
		model = "MoneyGun",
		icon = "💸",
		accent = rgb(90, 220, 120),
		description = "Make it rain (cosmetic). Every donor's favourite flex.",
		effect = "money",
	},
	{
		id = "rainbow_trail",
		name = "Rainbow Trail",
		kind = "trail",
		source = "gamepass",
		price = 199,
		gamepassId = 2101903203,
		icon = "🌈",
		accent = rgb(255, 120, 120),
		description = "The full spectrum, wherever you go.",
		trailColors = {
			rgb(255, 80, 80),
			rgb(255, 170, 60),
			rgb(255, 240, 80),
			rgb(90, 220, 120),
			rgb(80, 160, 255),
			rgb(170, 100, 255),
		},
	},
} :: { ItemInfo }

function ItemConfig.get(id: string): ItemInfo?
	for _, item in ItemConfig.Items do
		if item.id == id then
			return item
		end
	end
	return nil
end

-- Tokens are paid alongside XP: this share of the final (multiplied) XP, at least 1.
-- Because it follows final XP, higher worlds and ranks earn Tokens faster too.
ItemConfig.TokensPerXp = 0.05

-- XP sources that pay no Tokens: bought XP (the shop is the owner's income, not a
-- token faucet) and staff edits.
ItemConfig.NoTokenSources = {
	xp_shop = true,
	admin = true,
	initial = true,
}

return ItemConfig
