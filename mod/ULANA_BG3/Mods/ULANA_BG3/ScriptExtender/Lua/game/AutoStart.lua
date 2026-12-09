-- SPDX-License-Identifier: MIT
-- Setting autostart_companions (off by default): after a save is loaded, a conversation starts by itself with
-- every companion within earshot, once per load. It waits until the game runs (and a few seconds more, so the
-- party is in place), ULANA is connected (its welcome carries the setting) and the player can talk. If ULANA
-- connects long after the load, or a conversation already runs, nothing happens. Like the player's own Add
-- Companions, it carries no reason.

local Log = Use("core/Log.lua")

local AutoStart = { name = "auto_start" }

AutoStart.SETTLE_MS = 3000        -- after the game runs
AutoStart.WAIT_ULANA_MS = 60000   -- ULANA not connected by then: no automatic conversation for this load

local ctx
local armed = false
local running_at = nil

function AutoStart.install(c) ctx = c end

--- A save was loaded: one automatic start may happen.
function AutoStart.arm()
  armed = true
  running_at = nil
end

AutoStart.on_session_start = AutoStart.arm

--- The game runs (the first time after arm() counts).
function AutoStart.running(now)
  if armed and not running_at then running_at = now end
end

function AutoStart.armed()
  return armed
end

local function drop(why)
  armed = false
  if why then Log.info("auto start: " .. why) end
end

local function loading()
  for _, r in ipairs(ctx.game.input_blockers()) do
    if r == "loading" then return true end
  end
  return false
end

function AutoStart.tick(now)
  if not armed then return end
  if not running_at then
    if not loading() and ctx.game.host() then AutoStart.running(now) end
    return
  end
  if now - running_at < AutoStart.SETTLE_MS then return end
  if not ctx.link:is_connected() then
    if now - running_at > AutoStart.WAIT_ULANA_MS then drop("ULANA was not connected after the load") end
    return
  end
  if not ctx.settings:get("autostart_companions") then return drop(nil) end
  if ctx.roster:active() or ctx.link:in_conversation() then return drop("a conversation already runs") end
  local input = ctx.features.input_state
  if input and not input.allowed() then return end
  drop(nil)
  if ctx.features.commands.add_companions({ all = true, quiet = true }) then
    Log.info("auto start: conversation with the companions")
  end
end

return AutoStart
