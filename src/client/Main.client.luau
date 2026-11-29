--!strict

local Controllers = script.Parent.Controllers

-- Menus wear the island's Color: accents and a faint tint of the class colour on every
-- panel (Gray keeps the default gold accent so the start island isn't drab).
do
	local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
	local Theme = require(Shared.Util.Theme)
	local WorldConfig = require(Shared.Config.WorldConfig)
	local RankConfig = require(Shared.Config.RankConfig)
	local world = WorldConfig.getCurrentWorld()
	local rank = RankConfig.getRankByName(world.requiredRank)
	if rank and rank.order > 1 then
		local c = rank.chatTagColor
		Theme.Accent = c
		Theme.Background = Theme.Background:Lerp(c, 0.06)
		Theme.Panel = Theme.Panel:Lerp(c, 0.08)
		Theme.PanelLight = Theme.PanelLight:Lerp(c, 0.1)
	end
end

require(Controllers.HUDController).start()
require(Controllers.XPPopupController).start()
require(Controllers.DailyStreakController).start()
require(Controllers.DiscoveryController).start()
require(Controllers.BoothGuideController).start()
require(Controllers.RankUpController).start()
require(Controllers.DonationController).start()
require(Controllers.StandManagerController).start()
require(Controllers.XPShopController).start()
require(Controllers.WorldSelectController).start()
require(Controllers.TeleporterController).start()
require(Controllers.QuestController).start()
require(Controllers.LeaderboardController).start()
require(Controllers.TitlesController).start()
require(Controllers.ChatTagController).start()
require(Controllers.ChatStyleController).start()
require(Controllers.JoinAnnouncementController).start()
require(Controllers.BigDonationController).start()
require(Controllers.ServerBoostController).start()
require(Controllers.AdminController).start()
require(Controllers.ItemsController).start()
require(Controllers.RewardsController).start()
require(Controllers.LiveFeedController).start()
require(Controllers.ObbyFxController).start()
require(Controllers.CombatController).start()
require(Controllers.DuelController).start()
require(Controllers.ShipCutsceneController).start()
