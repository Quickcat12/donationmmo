--!strict
-- Class skins. Every Color wears its colour: Golds carry gold sigils on the backs of
-- their hands and forearms, and pick between ivory-and-gold or solid gold bodies;
-- every other class has its own set. You can wear the skins of your current class
-- (your rank), so earning a new Color is a visible transformation - the Sculptor
-- dresses you in it when you arrive on the new island (ArrivalService).
--
-- style:
--   "sigil" - keeps your avatar's clothes, adds glowing sigils on both forearms/hands
--   "ivory" - clothes off, pale body, coloured hands + sigils + belt/collar accents
--   "solid" - clothes off, the whole body in one material (gold leaf, crystal...)

local RankConfig = require(script.Parent.RankConfig)
type RankName = RankConfig.RankName

export type Skin = {
	id: string,
	name: string,
	rank: RankName,
	style: "sigil" | "ivory" | "solid",
	description: string,
	body: Color3?, -- body colour for ivory/solid
	bodyMaterial: Enum.Material?,
	sigil: Color3, -- sigils, hands (ivory) and accents
	sigilMaterial: Enum.Material?,
}

local SkinConfig = {}

local function c(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

SkinConfig.Skins = {
	-- Gray
	{ id = "gray_sigil", name = "Gray Sigil", rank = "Gray", style = "sigil", description = "The plain iron mark of a Gray.", sigil = c(170, 170, 178), sigilMaterial = Enum.Material.Metal },
	{ id = "gray_ash", name = "Ashen Gray", rank = "Gray", style = "solid", description = "Stone-gray skin, iron sigils.", body = c(128, 128, 134), bodyMaterial = Enum.Material.SmoothPlastic, sigil = c(200, 200, 210) },
	-- Green
	{ id = "green_sigil", name = "Green Sigil", rank = "Green", style = "sigil", description = "Glowing green circuitry on both arms.", sigil = c(90, 230, 120), sigilMaterial = Enum.Material.Neon },
	{ id = "green_jade", name = "Jade", rank = "Green", style = "ivory", description = "Pale skin, jade hands and marks.", body = c(225, 235, 225), sigil = c(70, 190, 110) },
	-- Blue
	{ id = "blue_sigil", name = "Blue Sigil", rank = "Blue", style = "sigil", description = "Navigator's blue stars on the wrists.", sigil = c(90, 170, 255), sigilMaterial = Enum.Material.Neon },
	{ id = "blue_tide", name = "Tidewalker", rank = "Blue", style = "solid", description = "Deep ocean blue from head to toe.", body = c(40, 90, 170), bodyMaterial = Enum.Material.SmoothPlastic, sigil = c(150, 220, 255) },
	-- Purple
	{ id = "purple_sigil", name = "Violet Sigil", rank = "Purple", style = "sigil", description = "Artisan's violet marks.", sigil = c(190, 120, 250), sigilMaterial = Enum.Material.Neon },
	{ id = "purple_velvet", name = "Velvet", rank = "Purple", style = "ivory", description = "Moon-pale skin, amethyst hands.", body = c(238, 232, 245), sigil = c(150, 80, 220) },
	-- Gold
	{ id = "gold_ivory", name = "Sovereign Ivory", rank = "Gold", style = "ivory", description = "Mostly white, gold sigils and gold accents.", body = c(246, 242, 232), sigil = c(240, 190, 60), sigilMaterial = Enum.Material.Foil },
	{ id = "gold_solid", name = "Solid Gold", rank = "Gold", style = "solid", description = "Every inch in polished gold.", body = c(236, 186, 64), bodyMaterial = Enum.Material.Foil, sigil = c(255, 230, 140), sigilMaterial = Enum.Material.Neon },
	{ id = "gold_rose", name = "Rose Gold", rank = "Gold", style = "solid", description = "Warm rose-gold shades.", body = c(222, 150, 120), bodyMaterial = Enum.Material.Foil, sigil = c(255, 215, 170), sigilMaterial = Enum.Material.Neon },
	{ id = "gold_antique", name = "Antique Gold", rank = "Gold", style = "solid", description = "Old, deep gold - the oldest families.", body = c(170, 125, 40), bodyMaterial = Enum.Material.Metal, sigil = c(250, 205, 90), sigilMaterial = Enum.Material.Foil },
	{ id = "gold_pale", name = "Pale Gold", rank = "Gold", style = "solid", description = "Champagne gold, bright sigils.", body = c(240, 215, 150), bodyMaterial = Enum.Material.Foil, sigil = c(255, 200, 60), sigilMaterial = Enum.Material.Neon },
	-- Diamond
	{ id = "diamond_sigil", name = "Diamond Sigil", rank = "Diamond", style = "ivory", description = "White skin, crystal hands and marks.", body = c(240, 248, 255), sigil = c(130, 225, 255), sigilMaterial = Enum.Material.Neon },
	{ id = "diamond_crystal", name = "Living Crystal", rank = "Diamond", style = "solid", description = "A body of cut ice-blue crystal.", body = c(160, 220, 250), bodyMaterial = Enum.Material.Glass, sigil = c(220, 250, 255), sigilMaterial = Enum.Material.Neon },
	-- Celestial
	{ id = "celestial_halo", name = "Halo", rank = "Celestial", style = "ivory", description = "Starlight-white with glowing lilac sigils.", body = c(252, 250, 255), sigil = c(230, 190, 255), sigilMaterial = Enum.Material.Neon },
	{ id = "celestial_star", name = "Starborn", rank = "Celestial", style = "solid", description = "Pearl body that catches every light.", body = c(235, 225, 250), bodyMaterial = Enum.Material.Foil, sigil = c(255, 240, 255), sigilMaterial = Enum.Material.Neon },
} :: { Skin }

function SkinConfig.get(id: string): Skin?
	for _, skin in SkinConfig.Skins do
		if skin.id == id then
			return skin
		end
	end
	return nil
end

-- The skin the Sculptor gives you on arrival in a new class.
function SkinConfig.defaultFor(rank: RankName): Skin?
	for _, skin in SkinConfig.Skins do
		if skin.rank == rank then
			return skin
		end
	end
	return nil
end

return SkinConfig
