-- SPDX-License-Identifier: MIT
-- notification: ULANA's messages for the player, shown in game as they arrive. ULANA decides which ones come here
-- (its "Notifications display" setting).

local Messages = Use("core/Messages.lua")

local Notifications = { name = "notifications" }

local ctx

function Notifications.capability()
  return { notifications = true }
end

function Notifications.install(c)
  ctx = c
  ctx.link:on("notification", function(d)
    local n = Messages.read_notification(d)
    if n then ctx.game.notify(n.text) end
  end)
end

return Notifications
