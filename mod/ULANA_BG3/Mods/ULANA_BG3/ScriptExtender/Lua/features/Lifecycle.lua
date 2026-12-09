-- SPDX-License-Identifier: MIT
-- The game session as ULANA sees it: the mod's settings from welcome and settings_changed, refusals, and save
-- marks (game_saved). The session itself (hello_ULANA with a new game_session after a load, goodbye_ULANA at the
-- main menu or when the game closes) is started and stopped by the entry layer through the link.

local Log = Use("core/Log.lua")
local Messages = Use("core/Messages.lua")

local Lifecycle = { name = "lifecycle" }

local ctx
local saves = 0

function Lifecycle.capability()
  return { reports_saves = true }
end

function Lifecycle.install(c)
  ctx = c
  ctx.link:on("settings_changed", function(d)
    if type(d.mod_settings) == "table" then ctx.settings:apply(d.mod_settings) end
  end)
  ctx.link:on("refused", function(d)
    Log.warn("ULANA refused the mod: " .. tostring(d.reason) .. " " .. tostring(d.detail or ""))
  end)
  ctx.settings:on_change(function(changed)
    if changed.debug_log then Log.set_debug(ctx.settings:get("debug_log")) end
  end)
  Log.set_debug(ctx.settings:get("debug_log"))
end

function Lifecycle.on_connected()
  ctx.settings:apply(ctx.link.state.mod_settings())
end

function Lifecycle.on_session_start()
  saves = 0
end

--- The game was saved: a save mark.
function Lifecycle.saved()
  local session = ctx.link:session()
  if not session then return end
  saves = saves + 1
  ctx.link:fact("game_saved", Messages.game_saved(session .. "-save" .. saves, ctx.clock.now()))
  Log.info("game saved")
end

return Lifecycle
