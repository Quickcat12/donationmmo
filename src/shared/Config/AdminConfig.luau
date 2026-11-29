--!strict
-- Who can use the admin panel. Access comes from rank in the group that owns the
-- experience (Fire Ablaze), so promoting/demoting staff on the group page is all it
-- takes - no code change, no redeploy. The server re-checks this on every command.

local AdminConfig = {}

-- Minimum role rank (1-255) in the owning group. 255 is the owner; set this to the
-- rank number of your lowest staff role on the group's Roles page.
AdminConfig.MinGroupRank = 200

-- Optional: extra admins by UserId (e.g. a developer outside the group). Empty by
-- default - the owner adds entries here deliberately.
AdminConfig.ExtraAdminUserIds = {} :: { number }

-- In Studio play-tests everyone is an admin, so the panel can be tested solo. This
-- never applies on live servers.
AdminConfig.EveryoneIsAdminInStudio = true

return AdminConfig
