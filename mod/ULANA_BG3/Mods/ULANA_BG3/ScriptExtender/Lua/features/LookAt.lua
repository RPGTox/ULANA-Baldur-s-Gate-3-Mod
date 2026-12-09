-- SPDX-License-Identifier: MIT
-- look_at: the speaker turns to face the character it talks to (setting look_at).

local Messages = Use("core/Messages.lua")

local LookAt = { name = "look_at" }

local ctx

function LookAt.capability()
  return { look_at = true }
end

function LookAt.install(c)
  ctx = c
  ctx.link:on("look_at", function(d)
    if not ctx.settings:get("look_at") then return end
    local r = Messages.read_look_at(d)
    if not r then return end
    local game = ctx.game
    local pool = {}
    for _, who in ipairs(ctx.roster:list()) do pool[#pool + 1] = game.find(who) end
    game.face(game.find(r.actor, pool), game.find(r.target, pool))
  end)
end

return LookAt
