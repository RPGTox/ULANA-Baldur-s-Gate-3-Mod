-- SPDX-License-Identifier: MIT
-- Character context: the kinds the game can tell (GameAdapter.CHARACTER_CONTEXT, declared under
-- capabilities.context.characters), each gathered only while ULANA wants it for that character's role (player or
-- NPC). The blocks ride on the characters' facts (characters_update, the Characters feature). request_context is
-- answered with a fresh characters_update, then a context_update as the reply, carrying the world context that
-- is on (the WorldContext feature): ULANA's wait ends at the reply, after the blocks are in.

local Messages = Use("core/Messages.lua")

local Context = { name = "context" }

local ctx

function Context.capability()
  local keys = {}
  for _, k in ipairs(ctx.game.CHARACTER_CONTEXT) do
    keys[#keys + 1] = { key = k.key, description = k.description }
  end
  return { context = { characters = keys } }
end

--- The context blocks about a game character that ULANA wants for its role now (for_player: the player
--- character). A kind with nothing to tell is sent with an empty text, which removes ULANA's earlier block.
function Context.blocks(actor, for_player)
  local out = {}
  for _, k in ipairs(ctx.game.CHARACTER_CONTEXT) do
    if ctx.link.state.context_enabled(k.key, for_player) then
      local text = ctx.game.character_context(actor, k.key)
      if text then out[#out + 1] = Messages.context_block(k.key, text) end
    end
  end
  return out
end

function Context.install(c)
  ctx = c
  ctx.link:on("request_context", function(_, env)
    if ctx.features.characters then ctx.features.characters.send_now() end
    local world = ctx.features.world_context
    local blocks = world and world.blocks(true) or {}
    if ctx.link:reply("context_update", Messages.context_update(nil, blocks), env.id) and world then
      world.sent(blocks)
    end
  end)
  -- A kind switched on again: send it now (the Characters feature's signature would catch it within a second).
  ctx.link:on("settings_changed", function(d)
    if d.character_context ~= nil and ctx.features.characters then ctx.features.characters.request() end
  end)
end

return Context
