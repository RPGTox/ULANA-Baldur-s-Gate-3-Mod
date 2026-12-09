-- SPDX-License-Identifier: MIT
-- get_target, answered with target: the character the player points at (under the cursor), or null.

local Messages = Use("core/Messages.lua")

local Target = { name = "target" }

local ctx

function Target.capability()
  return { target_query = true }
end

function Target.install(c)
  ctx = c
  ctx.link:on("get_target", function(_, env)
    local t = ctx.game.target()
    ctx.link:reply("target", Messages.target(t and ctx.game.address(t)), env.id)
  end)
end

return Target
