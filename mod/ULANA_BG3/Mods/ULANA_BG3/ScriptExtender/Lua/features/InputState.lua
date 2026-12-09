-- SPDX-License-Identifier: MIT
-- input_state: not allowed as soon as something in the game keeps the player from talking (the adapter's input
-- blockers: a game dialogue, character creation, loading), allowed again once that has stayed clear for 150 ms.

local Log = Use("core/Log.lua")
local Messages = Use("core/Messages.lua")

local InputState = { name = "input_state" }

local STABLE_MS = 150

local ctx
local reason = nil           -- the blocker that holds now, or nil
local clear_since = nil      -- when the last blocker went away
local sent = nil             -- what ULANA was last told: "allowed" or a reason

function InputState.capability()
  return { input_state = true }
end

local function send(state)
  local data = state == "allowed" and Messages.input_state(true) or Messages.input_state(false, state)
  if ctx.link:request("input_state", data) then
    sent = state
    Log.info("input_state " .. state)
  end
end

local function update(list)
  reason = list[1]
  if reason then
    clear_since = nil
    if sent ~= reason then send(reason) end
  else
    clear_since = clear_since or ctx.clock.now()
  end
end

function InputState.install(c)
  ctx = c
  ctx.game.subscribe_input_blockers(update)
  update(ctx.game.input_blockers())
end

--- True when nothing keeps the player from talking.
function InputState.allowed()
  return reason == nil
end

function InputState.on_session_start()
  sent = nil
end

function InputState.on_connected()
  sent = nil
  send(reason or "allowed")
end

function InputState.on_disconnected()
  sent = nil
end

function InputState.tick(now)
  if reason or sent == "allowed" or not ctx.link:is_connected() then return end
  if clear_since == nil or now - clear_since >= STABLE_MS then send("allowed") end
end

return InputState
