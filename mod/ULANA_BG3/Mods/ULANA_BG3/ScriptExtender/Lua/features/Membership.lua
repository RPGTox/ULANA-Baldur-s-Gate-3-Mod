-- SPDX-License-Identifier: MIT
-- The game's own reasons for a participant to leave, sent with a roleplay reason (so ULANA shows no notification):
-- death, being knocked unconscious, walking out of earshot (earshot_m; 0 turns it off) and leaving the loaded
-- world. A fast travel (the player character jumps, or a loading screen) removes nobody: the party lands over a
-- few moments, so distance checks wait for it to settle, and a party member missing from the loaded world is
-- travelling, not gone. A distance removal also needs STRIKES checks in a row. The player character's death
-- ends the conversation. These are mechanics: they always apply, whatever event kinds ULANA tracks. Each death or downed signal is marked for the event narration that follows
-- (was_participant, player).

local Log = Use("core/Log.lua")
local Messages = Use("core/Messages.lua")

local Membership = { name = "membership" }

local CHECK_MS = 1000
local AFTER_SWITCH_MS = 5000      -- no distance removal this long after a player change
local TELEPORT_M = 30             -- the player character moved this far in one check: a fast travel
local SETTLE_MS = 10000           -- no distance removal this long after a fast travel or a loading screen
local STRIKES = 3                 -- checks in a row a participant must be away before leaving

local ctx
local last_check = 0
local last_host, last_host_pos = nil, nil
local settle_until = 0
local strikes = {}                -- address -> checks in a row found away

--- Removes participants (addresses) as one step, with a roleplay reason.
local function remove(who, reason)
  if #who == 0 then return nil end
  local id = ctx.link:request("remove_character", Messages.remove_character(who, reason))
  if id then
    for _, w in ipairs(who) do ctx.roster:remove(w) end
    ctx.roster:changed()
  end
  Log.info("removed: " .. reason)
  return id
end

local function on_death(ev)
  local game, roster, texts = ctx.game, ctx.roster, ctx.texts
  local victim = ev.victim
  local name = game.label(victim, "Someone")
  local reason = ev.killer and texts.reason("killed_by", name, game.label(ev.killer, "someone"))
                 or texts.reason("died", name)
  if game.same(victim, game.host()) then
    ev.player = true
    if roster:active() then ctx.link:request("end_conversation", Messages.end_conversation(reason)) end
    Log.info(reason)
    return
  end
  local who = roster:who_of(game.ref(victim))
  if who then
    ev.was_participant = true
    remove({ who }, reason)
  end
end

local function on_downed(ev)
  local game, roster, texts = ctx.game, ctx.roster, ctx.texts
  if game.same(ev.victim, game.host()) then
    ev.player = true             -- the player stays in the conversation
    return
  end
  local who = roster:who_of(game.ref(ev.victim))
  if not who then return end
  ev.was_participant = true
  local name = game.label(ev.victim, "Someone")
  remove({ who }, ev.attacker and texts.reason("downed_by", name, game.label(ev.attacker, "someone"))
                  or texts.reason("downed", name))
end

--- A character that just became a participant (the one the player left, after a switch) leaves again at once
--- when it is dead or knocked out, with the usual reason.
function Membership.check_gone(actor)
  local game, roster, texts = ctx.game, ctx.roster, ctx.texts
  local who = roster:who_of(game.ref(actor))
  if not who then return nil end
  local name = game.label(actor, "Someone")
  if game.is_dead(actor) then return remove({ who }, texts.reason("died", name)) end
  if game.is_downed(actor) then return remove({ who }, texts.reason("downed", name)) end
  return nil
end

function Membership.install(c)
  ctx = c
  ctx.game.on("death", on_death)
  ctx.game.on("downed", on_downed)
end

function Membership.on_session_start()
  last_host, last_host_pos, settle_until, strikes = nil, nil, 0, {}
end

local function loading()
  for _, r in ipairs(ctx.game.input_blockers()) do
    if r == "loading" then return true end
  end
  return false
end

--- True while the party may still be landing after a fast travel or a loading screen.
local function settling(host, now)
  local pos = ctx.game.position(host)
  local jumped = false
  -- Only the same character's jump counts: a switch to a far party member is not a fast travel.
  if pos and last_host_pos and ctx.game.same(host, last_host) then
    local dx, dy, dz = pos.x - last_host_pos.x, pos.y - last_host_pos.y, pos.z - last_host_pos.z
    jumped = dx * dx + dy * dy + dz * dz > TELEPORT_M * TELEPORT_M
  end
  last_host, last_host_pos = host, pos
  if not pos or jumped or loading() then
    settle_until = now + SETTLE_MS
    strikes = {}
    Log.debug("membership: fast travel or loading, distance checks wait")
  end
  return now < settle_until
end

--- The reason `who` (character g) should leave now, or nil.
local function away(g, who, host, limit)
  local game, texts = ctx.game, ctx.texts
  if not game.is_loaded(g) then
    if game.in_party(g) then return nil end      -- travelling with the party
    return texts.reason("left", game.name(g) or who)
  end
  if limit > 0 then
    local d = game.distance_m(g, host)
    if d and d > limit then return texts.reason("out_of_earshot", game.name(g) or who) end
  end
  return nil
end

local function check(host)
  local roster = ctx.roster
  local limit = tonumber(ctx.settings:get("earshot_m")) or 0
  local seen = {}
  for _, who in ipairs(roster:list()) do
    seen[who] = true
    local g = ctx.game.find(who)
    local reason = g and away(g, who, host, limit)
    if reason then
      strikes[who] = (strikes[who] or 0) + 1
      if strikes[who] >= STRIKES then
        strikes[who] = nil
        remove({ who }, reason)
      end
    else
      strikes[who] = nil
    end
  end
  for who in pairs(strikes) do
    if not seen[who] then strikes[who] = nil end
  end
end

function Membership.tick(now)
  if not ctx.link:is_connected() or not ctx.roster:active() then
    last_host, last_host_pos, strikes = nil, nil, {}
    return
  end
  if now - last_check < CHECK_MS then return end
  last_check = now
  local host = ctx.game.host()
  if not host then return end
  if settling(host, now) then return end
  local switch = ctx.features.player_switch
  if switch and switch.recent(now, AFTER_SWITCH_MS) then strikes = {} return end
  check(host)
end

return Membership
