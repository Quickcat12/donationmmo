--!strict
-- Studio-only dev tool. After importing art/blender/out/items.glb with File > Import 3D:
--
--     require(game.ServerScriptService.Server.Dev.ItemAssetImporter:Clone())()
--
-- Splits the scene into templates in ServerStorage.ItemAssets (one Model per item,
-- MeshParts named by role). ItemService clones these and re-skins them per item (the
-- same Scooter mesh is the Razor, the Neon Scooter and the Gold Scooter). Items never
-- collide - they ride on characters - so collision is off for every part.
-- ASSET_ORDER and GRID must match art/blender/items.py.

local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GRID = 20
local ASSET_ORDER = { "Scooter", "Hoverboard", "Hoverbike", "Jetpack", "MoneyGun", "ConfettiPopper", "Balloon" }

local ROLE: { [string]: { material: Enum.Material, color: Color3, transparency: number? } } = {
	Deck = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(225, 225, 232) },
	Frame = { material = Enum.Material.Metal, color = Color3.fromRGB(150, 155, 165) },
	Rubber = { material = Enum.Material.Rubber, color = Color3.fromRGB(25, 25, 28) },
	Wheel = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(240, 240, 245) },
	Body = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(240, 110, 50) },
	Seat = { material = Enum.Material.Leather, color = Color3.fromRGB(30, 30, 34) },
	Thruster = { material = Enum.Material.Metal, color = Color3.fromRGB(60, 62, 70) },
	Glow = { material = Enum.Material.Neon, color = Color3.fromRGB(255, 160, 80) },
	Tank = { material = Enum.Material.Metal, color = Color3.fromRGB(205, 205, 215) },
	Bill = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(110, 200, 120) },
	Paper = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(255, 120, 200) },
	Latex = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(240, 60, 80) },
	String = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(245, 245, 245) },
}

local function toRoblox(blender: Vector3): Vector3
	return Vector3.new(-blender.X, blender.Z, blender.Y)
end

local function clean(name: string): string
	return (string.gsub(string.gsub(name, "_Node$", ""), "%.%d+$", ""))
end

local function findScene(): Model?
	for _, child in Workspace:GetChildren() do
		if child:IsA("Model") then
			for _, node in child:GetChildren() do
				if table.find(ASSET_ORDER, clean(node.Name)) then
					return child
				end
			end
		end
	end
	return nil
end

return function(): string
	local scene = findScene()
	if not scene then
		return "ItemAssetImporter: no imported items scene found in Workspace"
	end
	local origin = scene.WorldPivot.Position
	local folder = ServerStorage:FindFirstChild("ItemAssets")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "ItemAssets"
		folder.Parent = ServerStorage
	end

	local assets, parts = 0, 0
	for _, node in scene:GetChildren() do
		local assetName = clean(node.Name)
		local index = table.find(ASSET_ORDER, assetName)
		if not index then
			continue
		end
		local model = Instance.new("Model")
		model.Name = assetName
		local meshParts: { MeshPart } = {}
		if node:IsA("MeshPart") then
			table.insert(meshParts, node)
		end
		for _, d in node:GetDescendants() do
			if d:IsA("MeshPart") then
				table.insert(meshParts, d)
			end
		end
		for _, part in meshParts do
			local holder = part.Parent
			local raw = if holder and holder ~= node and holder ~= scene and holder:IsA("Model") then holder.Name else part.Name
			local role = string.gsub(clean(raw), "^" .. assetName .. "_", "")
			part.Name = role
			part.Anchored = false
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Massless = true
			local look = ROLE[role]
			if look then
				part.Material = look.material
				part.Color = look.color
				part.Transparency = look.transparency or 0
				part.TextureID = ""
			end
			part.CastShadow = role ~= "Glow"
			part.Parent = model
			parts += 1
		end
		local previous = folder:FindFirstChild(assetName)
		if previous then
			previous:Destroy()
		end
		model.WorldPivot = CFrame.new(origin + toRoblox(Vector3.new((index - 1) * GRID, 0, 0)))
		model:PivotTo(CFrame.new((index - 1) * 30, -600, 0))
		model.Parent = folder
		assets += 1
	end

	scene:Destroy()
	local message = `ItemAssetImporter: {assets} items, {parts} mesh parts -> ServerStorage.ItemAssets`
	print(message)
	return message
end
