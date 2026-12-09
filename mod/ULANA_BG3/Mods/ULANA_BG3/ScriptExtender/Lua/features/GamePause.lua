-- SPDX-License-Identifier: MIT
-- game_paused: the game's time stopped or goes on (not the same as input_state: a game dialogue stops input
-- without pausing). Sent at each change, and again after each welcome while the game is paused. Also keeps the
-- game-aware clock: milliseconds of game time, standing still while the game is paused.

local Log = Use("core/Log.lua")
local Messages = Use("core/Messages.lua")

local GamePause = { name = "game_pause" }

local ctx
local game_ms = 0
local last_real = nil

function GamePause.capability()
  return { game_paused = true }
end

function GamePause.install(c)
  ctx = c
  ctx.game.subscribe_pause(function(paused)
    Log.info(paused and "game paused" or "game resumed")
    ctx.link:fact("game_paused", Messages.game_paused(paused))
  end)
end

function GamePause.on_connected()
  if ctx.game.is_paused() then ctx.link:fact("game_paused", Messages.game_paused(true)) end
end

--- Advances the game-aware clock (first thing in every tick).
function GamePause.update(now)
  if last_real and not ctx.game.is_paused() then game_ms = game_ms + (now - last_real) end
  last_real = now
end

--- Game time in milliseconds (stops while the game is paused).
function GamePause.now()
  return game_ms
end

return GamePause
