--!strict
-- Central registry of remote names. Add new remotes here so both server and client
-- reference the same string constants instead of hand-typed strings.

export type RemoteName =
	"XpChanged"
	| "RankUp"
	| "OpenDonationMenu"
	| "ReportGamepassDonation"
	| "DonationReceived"
	| "RequestSetDonationGamepass"
	| "SetDonationGamepassResult"
	| "RequestBuyXp"
	| "RequestWorldTravel"
	| "WorldTravelDenied"
	| "QuestsUpdated"
	| "RequestClaimQuest"
	| "LeaderboardUpdated"
	| "CosmeticsUpdated"
	| "RequestEquipTitle"
	| "RequestToggleChatTag"
	| "PlayerJoinedAnnouncement"
	| "WorldPopulationUpdated"
	| "BigDonationAnnouncement"
	| "RequestBuyServerBoost"
	| "ServerBoostActivated"
	| "RequestDiscoverGamepasses"
	| "DiscoverGamepassesResult"
	| "Notify"
	| "RankPromotionAnnouncement"
	| "DailyStreakUpdated"
	| "DiscoveryFound"
	| "DiscoveriesUpdated"
	| "SessionRewardTick"
	| "AdminCommand"
	| "AdminResult"
	| "ItemsUpdated"
	| "RequestEquipSkin"
	| "SkinsUpdated"
	| "CaptainDialog"
	| "RequestBoardShip"
	| "ShipCutscene"
	| "ObbyEvent"
	| "DuelRequest"
	| "DuelState"
	| "CombatAction"
	| "CombatFx"
	| "TrainerAction"
	| "TrainerState"
	| "RequestBuyItem"
	| "RequestEquipTrail"
	| "RequestBoothStyle"
	| "BoothStyleUpdated"
	| "HypeUpdated"
	| "DonationFeed"
	| "OrbCollected"
	| "GiftsUpdated"
	| "RequestClaimGift"
	| "SpinUpdated"
	| "RequestSpin"
	| "SpinResult"
	| "EventAnnouncement"
	| "RequestSetBoothMessage"

local RemoteNames = {
	Events = {
		XpChanged = "XpChanged", -- server -> client, fires whenever a player's XP changes
		RankUp = "RankUp", -- server -> client, fires on rank promotion (for celebration UI)
		OpenDonationMenu = "OpenDonationMenu", -- server -> client, tells the donor's client to open the gamepass picker for a given stand owner
		ReportGamepassDonation = "ReportGamepassDonation", -- client -> server, "I just bought this gamepass from this receiver" (server re-verifies via UserOwnsGamePassAsync before granting anything)
		DonationReceived = "DonationReceived", -- server -> client, notifies receiver of an incoming donation
		RequestSetDonationGamepass = "RequestSetDonationGamepass", -- client -> server, player links one of their own Gamepasses to their stand
		SetDonationGamepassResult = "SetDonationGamepassResult", -- server -> client, success/failure feedback for the above
		RequestBuyXp = "RequestBuyXp", -- client -> server, player wants to prompt purchase of a game-owned XP shop Developer Product
		RequestWorldTravel = "RequestWorldTravel", -- client -> server, player requests to teleport to a world
		WorldTravelDenied = "WorldTravelDenied", -- server -> client, travel request rejected (rank too low)
		QuestsUpdated = "QuestsUpdated", -- server -> client, quest list/progress changed
		RequestClaimQuest = "RequestClaimQuest", -- client -> server, player claims a completed quest
		LeaderboardUpdated = "LeaderboardUpdated", -- server -> client, top-N leaderboard snapshot
		CosmeticsUpdated = "CosmeticsUpdated", -- server -> client, owned/equipped titles + chat tag setting changed
		RequestEquipTitle = "RequestEquipTitle", -- client -> server, player wants to equip one of their owned titles
		RequestToggleChatTag = "RequestToggleChatTag", -- client -> server, player toggles showing their rank tag in chat
		PlayerJoinedAnnouncement = "PlayerJoinedAnnouncement", -- server -> client, a high-rank player just joined the server
		WorldPopulationUpdated = "WorldPopulationUpdated", -- server -> client, per-world live player count snapshot (see WorldPopulationService.luau)
		BigDonationAnnouncement = "BigDonationAnnouncement", -- server -> client, a donation at/above DonationService.BIG_DONATION_THRESHOLD_ROBUX just happened
		RequestBuyServerBoost = "RequestBuyServerBoost", -- client -> server, player wants to prompt purchase of the server-wide XP boost Developer Product
		ServerBoostActivated = "ServerBoostActivated", -- server -> client, someone just bought the server-wide XP boost
		RequestDiscoverGamepasses = "RequestDiscoverGamepasses", -- client -> server, player wants to auto-list Gamepasses from their own public games instead of pasting IDs
		Notify = "Notify", -- server -> client, generic toast { text, color }
		RankPromotionAnnouncement = "RankPromotionAnnouncement", -- server -> all clients, someone reached a new rank
		DailyStreakUpdated = "DailyStreakUpdated", -- server -> client, login streak state (+ reward when just claimed)
		DiscoveryFound = "DiscoveryFound", -- server -> client, player found a landmark for the first time
		DiscoveriesUpdated = "DiscoveriesUpdated", -- server -> client, full set of found landmark ids (on join)
		AdminCommand = "AdminCommand", -- client -> server, an admin panel action (server re-checks group rank every time)
		AdminResult = "AdminResult",
		ItemsUpdated = "ItemsUpdated", -- server -> client, { tokens, owned, equippedTrail, worldOrder }
		RequestEquipSkin = "RequestEquipSkin", -- client -> server, wear a class skin ("" = your own avatar)
		SkinsUpdated = "SkinsUpdated", -- server -> client, { equipped, rank }
		CaptainDialog = "CaptainDialog", -- server -> client, Captain Colloway's lines { lines, canBoard, nextColor }
		RequestBoardShip = "RequestBoardShip", -- client -> server, "take me" - server re-checks the level gate
		ObbyEvent = "ObbyEvent", -- client -> server, "reset" (hit a hazard / fell): back to checkpoint
		DuelRequest = "DuelRequest", -- client -> server, ("challenge", userId) | ("respond", userId, accept) | ("forfeit")
		DuelState = "DuelState", -- server -> client(s), invites, match start/updates/end, arena status
		CombatAction = "CombatAction", -- client -> server, ("light", step) | ("heavy") | ("shoot", aim, charged) | ("block", on) | ("move", kind)
		CombatFx = "CombatFx", -- server -> clients, animations, hits, shots, knockback
		TrainerAction = "TrainerAction", -- client -> server, ("upgrade", statId)
		TrainerState = "TrainerState", -- server -> client, { stats, caps, tokens, open }
		ShipCutscene = "ShipCutscene", -- server -> client, { phase = "depart"|"arrive", ... } plays the Torch Ship cutscene
		RequestBuyItem = "RequestBuyItem", -- client -> server, buy a shop item (Tokens) or prompt its Game Pass
		RequestBoothStyle = "RequestBoothStyle", -- client -> server, (action "buy"|"equip"|"unequip", kind "theme"|"effect", id)
		BoothStyleUpdated = "BoothStyleUpdated", -- server -> client, owned/equipped booth themes and effects
		HypeUpdated = "HypeUpdated",
		DonationFeed = "DonationFeed", -- server -> all, every verified donation { donorName, receiverName, robux }
		OrbCollected = "OrbCollected", -- server -> client, a Token orb was collected { position, tokens, rare }
		GiftsUpdated = "GiftsUpdated", -- server -> client, timed gift state { elapsed, claimed }
		RequestClaimGift = "RequestClaimGift", -- client -> server, claim timed gift by index
		SpinUpdated = "SpinUpdated", -- server -> client, spin wheel state { extra, freeIn }
		RequestSpin = "RequestSpin", -- client -> server, spin the free wheel
		SpinResult = "SpinResult", -- server -> client, winning segment index (client animates, server pays after)
		EventAnnouncement = "EventAnnouncement", -- server -> all, big event banner { title, subtitle, color, seconds }
		RequestSetBoothMessage = "RequestSetBoothMessage", -- client -> server, custom booth sign text (filtered server-side) -- server -> all clients, Server Hype meter { points, goal, activeUntil, multiplier }
		RequestEquipTrail = "RequestEquipTrail", -- client -> server, equip an owned trail ("" = none) -- server -> client, success/failure text for the admin panel
		SessionRewardTick = "SessionRewardTick", -- server -> client, next playtime payout timing + whether the player is on booth duty
		DiscoverGamepassesResult = "DiscoverGamepassesResult", -- server -> client, the discovered list (or an error reason)
	} :: { [string]: string },
}

return RemoteNames
