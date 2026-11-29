--!strict
-- Booth customization: awning themes and booth effects, bought with Tokens. Premium
-- ones need a minimum rank (RankConfig order), so a booth's look says how far its owner
-- has climbed - the design doc's "your stand is a visual representation of your
-- accomplishments". Rank-gated items stay visible (locked) so lower classes see what
-- they're climbing toward.
--
-- Theme looks re-skin booth parts by role name (the Blender BoothShell's Canvas, Stripe,
-- Wood, WoodDark, Iron, Glow; primitive booths use "Awning" stripes and "Post"s).

export type Look = { material: Enum.Material, color: Color3 }

export type BoothTheme = {
	id: string,
	name: string,
	price: number,
	minRank: number,
	swatch: { Color3 }, -- UI preview colors
	looks: { [string]: Look },
}

export type BoothEffect = {
	id: string,
	name: string,
	price: number,
	minRank: number,
	icon: string,
	color: Color3,
	kind: string, -- "sparkles" | "confetti" | "spotlight" | "flames" | "aura" | "halo" | "nebula"
}

local M = Enum.Material
local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local BoothConfig = {}

BoothConfig.Themes = {
	{
		id = "ocean",
		name = "Ocean Breeze",
		price = 200,
		minRank = 1,
		swatch = { rgb(240, 240, 235), rgb(40, 150, 170) },
		looks = { Canvas = { material = M.Fabric, color = rgb(240, 240, 235) }, Stripe = { material = M.Fabric, color = rgb(40, 150, 170) } },
	},
	{
		id = "sunset",
		name = "Sunset Market",
		price = 300,
		minRank = 1,
		swatch = { rgb(250, 230, 200), rgb(235, 120, 60) },
		looks = { Canvas = { material = M.Fabric, color = rgb(250, 230, 200) }, Stripe = { material = M.Fabric, color = rgb(235, 120, 60) } },
	},
	{
		id = "garden",
		name = "Garden Party",
		price = 600,
		minRank = 2,
		swatch = { rgb(245, 240, 215), rgb(70, 150, 80) },
		looks = {
			Canvas = { material = M.Fabric, color = rgb(245, 240, 215) },
			Stripe = { material = M.Fabric, color = rgb(70, 150, 80) },
			Iron = { material = M.Metal, color = rgb(160, 125, 60) },
		},
	},
	{
		id = "royal",
		name = "Royal Navy",
		price = 1000,
		minRank = 3,
		swatch = { rgb(245, 246, 252), rgb(35, 60, 130) },
		looks = {
			Canvas = { material = M.Fabric, color = rgb(245, 246, 252) },
			Stripe = { material = M.Fabric, color = rgb(35, 60, 130) },
			Iron = { material = M.Metal, color = rgb(200, 165, 70) },
			Wood = { material = M.Wood, color = rgb(70, 50, 40) },
		},
	},
	{
		id = "velvet",
		name = "Velvet Lounge",
		price = 2000,
		minRank = 4,
		swatch = { rgb(225, 205, 240), rgb(110, 50, 160) },
		looks = {
			Canvas = { material = M.Fabric, color = rgb(225, 205, 240) },
			Stripe = { material = M.Fabric, color = rgb(110, 50, 160) },
			Wood = { material = M.Wood, color = rgb(60, 35, 45) },
			WoodDark = { material = M.WoodPlanks, color = rgb(50, 30, 40) },
			Iron = { material = M.Metal, color = rgb(205, 165, 75) },
			Glow = { material = M.Neon, color = rgb(255, 170, 230) },
		},
	},
	{
		id = "gilded",
		name = "Gilded Pavilion",
		price = 5000,
		minRank = 5,
		swatch = { rgb(250, 248, 242), rgb(220, 178, 70) },
		looks = {
			Canvas = { material = M.Fabric, color = rgb(250, 248, 242) },
			Stripe = { material = M.Foil, color = rgb(220, 178, 70) },
			Wood = { material = M.Marble, color = rgb(244, 242, 236) },
			WoodDark = { material = M.Marble, color = rgb(232, 228, 220) },
			Iron = { material = M.Foil, color = rgb(220, 178, 70) },
			Glow = { material = M.Neon, color = rgb(255, 215, 130) },
		},
	},
	{
		id = "crystal",
		name = "Crystal Atelier",
		price = 10000,
		minRank = 6,
		swatch = { rgb(225, 245, 255), rgb(90, 210, 235) },
		looks = {
			Canvas = { material = M.Glass, color = rgb(225, 245, 255) },
			Stripe = { material = M.Glass, color = rgb(90, 210, 235) },
			Wood = { material = M.Glass, color = rgb(200, 235, 250) },
			WoodDark = { material = M.Glass, color = rgb(170, 220, 240) },
			Iron = { material = M.Metal, color = rgb(210, 230, 240) },
			Glow = { material = M.Neon, color = rgb(150, 240, 255) },
		},
	},
	{
		id = "cosmic",
		name = "Cosmic Throne",
		price = 20000,
		minRank = 7,
		swatch = { rgb(252, 248, 255), rgb(200, 150, 255) },
		looks = {
			Canvas = { material = M.Fabric, color = rgb(252, 248, 255) },
			Stripe = { material = M.Neon, color = rgb(200, 150, 255) },
			Wood = { material = M.Marble, color = rgb(250, 246, 255) },
			WoodDark = { material = M.Marble, color = rgb(230, 220, 245) },
			Iron = { material = M.Foil, color = rgb(240, 220, 255) },
			Glow = { material = M.Neon, color = rgb(255, 220, 255) },
		},
	},
} :: { BoothTheme }

BoothConfig.Effects = {
	{ id = "sparkles", name = "Sparkles", price = 250, minRank = 1, icon = "✨", color = rgb(255, 245, 200), kind = "sparkles" },
	{ id = "confetti", name = "Confetti Drift", price = 600, minRank = 2, icon = "🎊", color = rgb(255, 140, 200), kind = "confetti" },
	{ id = "spotlight", name = "Spotlight", price = 1200, minRank = 3, icon = "🔦", color = rgb(255, 240, 210), kind = "spotlight" },
	{ id = "flames", name = "Torch Flames", price = 2500, minRank = 4, icon = "🔥", color = rgb(255, 150, 60), kind = "flames" },
	{ id = "gold_aura", name = "Golden Aura", price = 6000, minRank = 5, icon = "👑", color = rgb(255, 210, 90), kind = "aura" },
	{ id = "crystal_halo", name = "Crystal Halo", price = 12000, minRank = 6, icon = "💎", color = rgb(120, 230, 255), kind = "halo" },
	{ id = "nebula", name = "Nebula Veil", price = 24000, minRank = 7, icon = "🌌", color = rgb(200, 140, 255), kind = "nebula" },
} :: { BoothEffect }

function BoothConfig.getTheme(id: string): BoothTheme?
	for _, theme in BoothConfig.Themes do
		if theme.id == id then
			return theme
		end
	end
	return nil
end

function BoothConfig.getEffect(id: string): BoothEffect?
	for _, effect in BoothConfig.Effects do
		if effect.id == id then
			return effect
		end
	end
	return nil
end

return BoothConfig
