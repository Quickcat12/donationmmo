--!strict
-- Keeps the Server Board (the giant screen behind the portal, IslandBuilder) live:
-- total raised in this server, the top donor, and the last five donations. Text set on
-- the server's SurfaceGui replicates to everyone, so no remotes are needed.

local CollectionService = game:GetService("CollectionService")

local DonationService = require(script.Parent.DonationService)

local ServerBoardService = {}

local totalRaised = 0
local byDonor: { [string]: number } = {}
local feed: { string } = {}

local function formatNumber(n: number): string
	local s = tostring(math.floor(n))
	return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local function render()
	local topName, topAmount = nil, 0
	for name, amount in byDonor do
		if amount > topAmount then
			topName, topAmount = name, amount
		end
	end
	for _, screen in CollectionService:GetTagged("ServerBoard") do
		local gui = screen:FindFirstChild("BoardGui")
		if not gui then
			continue
		end
		local raised = gui:FindFirstChild("Raised") :: TextLabel?
		if raised then
			raised.Text = `💰 {formatNumber(totalRaised)} R$ raised in this server`
		end
		local top = gui:FindFirstChild("TopDonor") :: TextLabel?
		if top then
			top.Text = if topName then `👑 Top donor: {topName} ({formatNumber(topAmount)} R$)` else "👑 Top donor: be the first!"
		end
		for i = 1, 5 do
			local line = gui:FindFirstChild(`Feed{i}`) :: TextLabel?
			if line then
				line.Text = feed[i] or ""
			end
		end
	end
end

function ServerBoardService.start()
	DonationService.Donated:Connect(function(donor: Player, receiver: Player, robux: number)
		totalRaised += robux
		byDonor[donor.Name] = (byDonor[donor.Name] or 0) + robux
		table.insert(feed, 1, `💸 {donor.Name} → {receiver.Name}  ·  {formatNumber(robux)} R$`)
		while #feed > 5 do
			table.remove(feed)
		end
		render()
	end)
	render()
end

return ServerBoardService
