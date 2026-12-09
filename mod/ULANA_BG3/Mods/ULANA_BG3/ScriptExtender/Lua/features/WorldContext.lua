-- SPDX-License-Identifier: MIT
-- World context: the location, time and weather the game can tell (GameAdapter.WORLD_CONTEXT, declared under
-- capabilities.context.world). Each kind is gathered and sent only while the player has it switched on in
-- ULANA (welcome / settings_changed world_context). They go as a context_update without a character, with
-- ttl "conversation":
--   at each conversation start (ULANA clears every block when a conversation ends);
--   in the answer to request_context (the Context feature puts them in its reply);
--   during a conversation, whenever one changes, and when a kind is switched on again.
-- Sending a key again replaces ULANA's block; an empty text removes it.

local Messages = Use("core/Messages.lua")

local WorldContext = { name = "world_context" }

local CHECK_MS = 1000
local PRIORITY = { location = 90, time = 80, weather = 60 }

local ctx
local sent = {}           -- key -> the text ULANA holds (in this conversation)
local last_check = 0

function WorldContext.capability()
  local keys = {}
  for _, k in ipairs(ctx.game.WORLD_CONTEXT) do
    keys[#keys + 1] = { key = k.key, description = k.description }
  end
  if #keys == 0 then return {} end
  return { context = { world = keys } }
end

--- The world blocks to send: every kind that is on and differs from what ULANA holds (all: also the ones that
--- did not change and have something to tell). A kind that is off is not gathered.
function WorldContext.blocks(all)
  local out = {}
  for _, k in ipairs(ctx.game.WORLD_CONTEXT) do
    if ctx.link.state.world_context_enabled(k.key) then
      local text = ctx.game.world_context(k.key) or ""
      if text ~= (sent[k.key] or "") or (all and text ~= "") then
        out[#out + 1] = Messages.context_block(k.key, text, PRIORITY[k.key] or 50, "conversation")
      end
    else
      sent[k.key] = nil      -- switched off: sent in full when it is on again
    end
  end
  return out
end

--- Notes blocks as held by ULANA (they were sent).
function WorldContext.sent(blocks)
  for _, b in ipairs(blocks) do sent[b.key] = b.text end
end

-- Sends the blocks that are due, during a conversation only.
local function send(all)
  if not ctx.link:is_connected() or not ctx.link:in_conversation() then return end
  local blocks = WorldContext.blocks(all)
  if #blocks == 0 then return end
  if ctx.link:fact("context_update", Messages.context_update(nil, blocks)) then WorldContext.sent(blocks) end
end

local function forget()
  sent = {}
end

function WorldContext.install(c)
  ctx = c
  ctx.link:on("conversation_started", function()
    forget()
    send(true)
  end)
  ctx.link:on("conversation_ended", forget)
  -- A kind switched on: sent at once.
  ctx.link:on("settings_changed", function(d)
    if d.world_context ~= nil then send(false) end
  end)
end

function WorldContext.on_session_start() forget() end
function WorldContext.on_connected() forget() end
function WorldContext.on_disconnected() forget() end

function WorldContext.tick(now)
  if now - last_check < CHECK_MS then return end
  last_check = now
  send(false)
end

return WorldContext
