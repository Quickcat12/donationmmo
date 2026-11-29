--!strict
-- Assigns donation stands to players and wires up their ProximityPrompts.
--
-- Stands are currently generated procedurally by WorldBuilderService.luau. Each tagged
-- Model ("DonationStand" tag) is expected to contain: a "Podium" BasePart (recolored per
-- rank tier), a ProximityPrompt named "DonatePrompt" (on the Podium), and a "SignPost"
-- part with a BillboardGui named "Sign" containing a TextLabel named "OwnerLabel". If
-- this gets replaced with real 3D art in Studio, keep those same child names so this
-- script's visual updates keep working - or update findPrompt/updateStandVisual below to
-- match whatever new structure is used.

local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RankConfig = require(Shared.Config.RankConfig)
local Net = require(Shared.Net.Net)
local RemoteNames = require(Shared.Net.RemoteNames)

local PlayerDataService = require(script.Parent.PlayerDataService)
local XPService = require(script.Parent.XPService)

local STAND_TAG = "DonationStand"

local Signal = require(Shared.Util.Signal)

local StandService = {}

-- (player) after a booth is assigned; (stand) after one is freed. BoothStyleService
-- uses these to dress and undress booths.
StandService.StandAssigned = Signal.new()
StandService.StandReleased = Signal.new()

local standByOwner: { [Player]: Model } = {}

local function findPrompt(stand: Model): ProximityPrompt?
	return stand:FindFirstChildWhichIsA("ProximityPrompt", true)
end

-- Stand materials get more premium as tier climbs, so a stand is a real "visual
-- representation of accomplishments" (design doc) and not just a re-tinted box.
local function materialForTier(tierOrder: number): Enum.Material
	if tierOrder >= 6 then
		return Enum.Material.Neon
	elseif tierOrder >= 4 then
		return Enum.Material.Marble
	elseif tierOrder >= 2 then
		return Enum.Material.Metal
	end
	return Enum.Material.SmoothPlastic
end

local function updateStandVisual(stand: Model, ownerName: string?, tierOrder: number, ownerTitle: string?)
	local prompt = findPrompt(stand)
	if prompt then
		prompt.ObjectText = ownerName or "Empty Stand"
		-- Nothing to donate to until someone owns the booth.
		prompt.Enabled = ownerName ~= nil
	end

	local clampedTier = math.clamp(tierOrder, 1, #RankConfig.Ranks)
	local rank = RankConfig.Ranks[clampedTier]

	local podium = stand:FindFirstChild("Podium") :: BasePart?
	if podium then
		podium.Color = rank.color
		podium.Material = materialForTier(clampedTier)
		-- The counter keeps its built shape; rank shows through color, material, the
		-- glow ring and the Gold+ canopy. (Resizing it used to turn island counters
		-- into 6x6 blocks.)
	end

	local tierRing = stand:FindFirstChild("TierRing") :: BasePart?
	if tierRing then
		tierRing.Color = rank.chatTagColor
		-- Invisible for the base tier, glows in brighter as rank climbs.
		tierRing.Transparency = clampedTier <= 1 and 1 or math.clamp(0.85 - clampedTier * 0.1, 0.1, 0.7)
	end

	local canopy = stand:FindFirstChild("Canopy") :: BasePart?
	if canopy then
		-- Canopies "unlock" starting at Gold (order 5).
		if clampedTier >= 5 then
			canopy.Transparency = 0
			canopy.Material = clampedTier >= 6 and Enum.Material.Neon or Enum.Material.Marble
			canopy.Color = rank.color
		else
			canopy.Transparency = 1
		end
	end

	local signPost = stand:FindFirstChild("SignPost")
	local billboard = signPost and signPost:FindFirstChild("Sign")
	local ownerLabel = billboard and billboard:FindFirstChild("OwnerLabel") :: TextLabel?
	if ownerLabel then
		ownerLabel.Text = ownerName or "Empty Stand"
	end

	local titleLabel = billboard and billboard:FindFirstChild("TitleLabel") :: TextLabel?
	if titleLabel then
		titleLabel.Text = ownerName and (ownerTitle or rank.title) or ""
		titleLabel.TextColor3 = rank.color
	end
end

local function updateRaisedLabel(stand: Model, totalReceived: number?)
	local signPost = stand:FindFirstChild("SignPost")
	local billboard = signPost and signPost:FindFirstChild("Sign")
	local raisedLabel = billboard and billboard:FindFirstChild("RaisedLabel") :: TextLabel?
	if raisedLabel then
		raisedLabel.Text = totalReceived and `{totalReceived} R$ raised` or ""
	end
end

-- Lowest StandIndex wins. World builders number booths from the entrance outward, so
-- the first players fill the booths new arrivals see first; GetTagged order alone is
-- arbitrary and would scatter a half-empty server around the ring.
local function getUnclaimedStand(): Model?
	local best: Model? = nil
	local bestIndex = math.huge
	for _, instance in CollectionService:GetTagged(STAND_TAG) do
		if instance:IsA("Model") and (instance:GetAttribute("OwnerUserId") or 0) == 0 then
			local index = instance:GetAttribute("StandIndex")
			local order = if type(index) == "number" then index else 1e6
			if order < bestIndex then
				best = instance
				bestIndex = order
			end
		end
	end
	return best
end

local function assignStand(player: Player)
	local stand = getUnclaimedStand()
	if not stand then
		warn(`[StandService] No unclaimed stand available for {player.Name}`)
		return
	end

	stand:SetAttribute("OwnerUserId", player.UserId)
	stand:SetAttribute("OwnerName", player.Name)

	local rank = XPService.getRank(player)
	local tierOrder = rank and rank.order or 1
	local profile = PlayerDataService.get(player)
	stand:SetAttribute("Tier", tierOrder)
	updateStandVisual(stand, player.Name, tierOrder, profile and profile.cosmetics.equippedTitle)
	updateRaisedLabel(stand, profile and profile.stand.totalReceived or 0)

	standByOwner[player] = stand
	StandService.applyMessage(player)
	StandService.StandAssigned:Fire(player)
end

local function releaseStand(player: Player)
	local stand = standByOwner[player]
	if stand then
		stand:SetAttribute("OwnerUserId", 0)
		stand:SetAttribute("OwnerName", "")
		stand:SetAttribute("Tier", 1)
		updateStandVisual(stand, nil, 1)
		updateRaisedLabel(stand, nil)
		local sign = stand:FindFirstChild("SignPost") and (stand :: any).SignPost:FindFirstChild("Sign")
		local message = sign and sign:FindFirstChild("MessageLabel") :: TextLabel?
		if message then
			message.Text = ""
		end
		standByOwner[player] = nil
		StandService.StandReleased:Fire(stand)
	end
end

function StandService.getStand(player: Player): Model?
	return standByOwner[player]
end

------------------------------------------------------------------------------------
-- Booth sign message (filtered)
------------------------------------------------------------------------------------

local TextService = game:GetService("TextService")
local lastMessageAt: { [Player]: number } = {}

local function setMessageLabel(stand: Model, text: string)
	local signPost = stand:FindFirstChild("SignPost")
	local billboard = signPost and signPost:FindFirstChild("Sign")
	local label = billboard and billboard:FindFirstChild("MessageLabel") :: TextLabel?
	if label then
		label.Text = text
	end
end

-- Custom sign text must go through Roblox's filter before anyone else sees it.
local function filtered(player: Player, text: string): string?
	local ok, result = pcall(function()
		return TextService:FilterStringAsync(text, player.UserId):GetNonChatStringForBroadcastAsync()
	end)
	return if ok then result else nil
end

local function onSetMessage(player: Player, text: unknown)
	if type(text) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastMessageAt[player] or 0) < 3 then
		return
	end
	lastMessageAt[player] = now
	local profile = PlayerDataService.get(player)
	if not profile then
		return
	end
	local clean = filtered(player, string.sub(text, 1, 60))
	if not clean then
		return
	end
	profile.boothMessage = clean
	local stand = standByOwner[player]
	if stand then
		setMessageLabel(stand, clean)
	end
end

function StandService.applyMessage(player: Player)
	local profile = PlayerDataService.get(player)
	local stand = standByOwner[player]
	if not profile or not stand or profile.boothMessage == "" then
		return
	end
	-- Re-filter on every join: filter rules change, and stored text must stay safe.
	task.spawn(function()
		local clean = filtered(player, profile.boothMessage)
		if clean and standByOwner[player] == stand then
			setMessageLabel(stand, clean)
		end
	end)
end

-- Called by DonationService after a successful donation so the sign's "X R$ raised"
-- updates live instead of only refreshing on next rank-up/rejoin.
function StandService.refreshRaisedDisplay(player: Player)
	local stand = standByOwner[player]
	local profile = PlayerDataService.get(player)
	if stand and profile then
		updateRaisedLabel(stand, profile.stand.totalReceived)
	end
end

-- Donation-scaled particle burst on the receiver's stand. Called server-side, so the
-- resulting Emit() replicates to every client automatically - no remote needed.
function StandService.playPurchaseEffect(player: Player, robuxPrice: number)
	local stand = standByOwner[player]
	if not stand then
		return
	end

	local podium = stand:FindFirstChild("Podium")
	local attachment = podium and podium:FindFirstChild("EffectAttachment")
	local burst = attachment and attachment:FindFirstChild("DonationBurst") :: ParticleEmitter?
	if burst then
		local count = math.clamp(math.floor(10 + robuxPrice / 5), 10, 150)
		burst:Emit(count)
	end
end

local function onPromptTriggered(prompt: ProximityPrompt, donorPlayer: Player)
	local stand = prompt:FindFirstAncestorOfClass("Model")
	if not stand or not CollectionService:HasTag(stand, STAND_TAG) then
		return
	end

	local ownerUserId = stand:GetAttribute("OwnerUserId")
	if type(ownerUserId) ~= "number" or ownerUserId == 0 then
		return
	end

	if ownerUserId == donorPlayer.UserId then
		return -- can't donate to your own stand
	end

	local owner = Players:GetPlayerByUserId(ownerUserId)
	local ownerProfile = owner and PlayerDataService.get(owner)
	if not owner or not ownerProfile then
		return
	end

	-- Fetch live name/price/icon for each of the owner's linked Gamepasses so the donor's
	-- client can render an up-to-date picker without trusting stale cached data.
	local gamepasses = {}
	for _, entry in ownerProfile.stand.donationGamepasses do
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(entry.gamepassId, Enum.InfoType.GamePass)
		end)
		if ok and info and info.IsForSale then
			table.insert(gamepasses, {
				gamepassId = entry.gamepassId,
				slot = entry.slot,
				name = info.Name,
				price = info.PriceInRobux,
			})
		end
	end

	table.sort(gamepasses, function(a, b)
		return a.slot < b.slot
	end)

	-- Hands off to the client to open the gamepass picker UI; the client prompts the
	-- purchase directly and then fires ReportGamepassDonation once it completes.
	Net.get(RemoteNames.Events.OpenDonationMenu):FireClient(donorPlayer, ownerUserId, stand:GetAttribute("OwnerName"), gamepasses)
end

local function hookStand(stand: Instance)
	if not stand:IsA("Model") then
		return
	end
	local prompt = findPrompt(stand)
	if not prompt then
		warn(`[StandService] Stand "{stand:GetFullName()}" is missing a ProximityPrompt named "DonatePrompt"`)
		return
	end
	prompt.Triggered:Connect(function(playerWhoTriggered)
		onPromptTriggered(prompt, playerWhoTriggered)
	end)
	if stand:GetAttribute("OwnerUserId") == nil then
		stand:SetAttribute("OwnerUserId", 0)
		stand:SetAttribute("Tier", 1)
		prompt.Enabled = false
	end
end

function StandService.start()
	for _, stand in CollectionService:GetTagged(STAND_TAG) do
		hookStand(stand)
	end
	CollectionService:GetInstanceAddedSignal(STAND_TAG):Connect(hookStand)

	PlayerDataService.DataLoaded:Connect(assignStand)
	Net.get(RemoteNames.Events.RequestSetBoothMessage).OnServerEvent:Connect(onSetMessage)
	Players.PlayerRemoving:Connect(releaseStand)

	XPService.RankChanged:Connect(function(player: Player, _oldRank: RankConfig.RankInfo, newRank: RankConfig.RankInfo)
		local stand = standByOwner[player]
		if stand then
			stand:SetAttribute("Tier", newRank.order)
			-- CosmeticService re-equips newRank.title on every rank-up, so use it directly
			-- here rather than racing profile.cosmetics.equippedTitle against listener order.
			updateStandVisual(stand, player.Name, newRank.order, newRank.title)
		end
	end)
end

return StandService
