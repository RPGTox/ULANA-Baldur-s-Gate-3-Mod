-- SPDX-License-Identifier: MIT
-- game_event narration: what happens to the player character and the participants, each event with its kind,
-- sent only while a conversation runs and ULANA tracks the kind. ULANA decides whether the participants react
-- (never npc_reaction). Other features and game-only modules narrate their own kinds through narrate().
--   combat              a fight starts / ends around the player or a participant (the state is polled, so a
--                       conversation started during a fight hears that it goes on)
--   participant_hit     the player or a participant is hit (throttled); who struck is told, never with what
--   participant_death   a participant died (Membership removed them first)
--   participant_downed  a participant (or the player) was knocked unconscious
--   participant_kill    the player or a participant killed someone who is not a participant
--   spell               the player or a participant cast a spell
--   item                an item passed between the player and a participant

local Log = Use("core/Log.lua")
local Messages = Use("core/Messages.lua")

local Events = { name = "events" }

local KINDS = { "combat", "participant_hit", "participant_death", "participant_downed", "participant_kill", "spell",
                "item" }

local HIT_EACH_MS = 8000        -- at most one hit event per character in this time
local HIT_ANY_MS = 3000         -- and at most one hit event in this time overall
local SPELL_EACH_MS = 3000      -- at most one spell event per caster in this time
local COMBAT_POLL_MS = 500      -- the player's and the participants' combat state is checked this often
local COMBAT_END_MS = 1500      -- out of combat this long before "The fight is over." (no flicker between turns)

local ctx
local fight = nil               -- the fight state the conversation knows: nil (none yet), true, false
local calm_since = nil
local last_combat_check = 0
local last_hit, last_any_hit = {}, nil
local last_spell = {}

function Events.capability()
  return { events = ctx.manifest.event_declarations(KINDS) }
end

--- Sends a game_event of a declared kind, when ULANA tracks the kind and a conversation runs.
function Events.narrate(kind, text)
  if not ctx.link.state.tracked(kind) or not ctx.roster:active() then return nil end
  Log.info("event " .. kind .. ": " .. text)
  return ctx.link:request("game_event", Messages.game_event(text, kind))
end

-- The player character or a participant: the characters whose doings the conversation hears about.
local function involved(g)
  local game = ctx.game
  return g ~= nil and (game.same(g, game.host()) or ctx.roster:has(game.ref(g)))
end

local function key(g)
  return ctx.game.address(g) or tostring(g)
end

---------------------------------------------------------------------------------------------------------------
-- Death, downed, kills
---------------------------------------------------------------------------------------------------------------

local function on_death(ev)
  local game, texts = ctx.game, ctx.texts
  local name = game.label(ev.victim, "Someone")
  if ev.was_participant then
    Events.narrate("participant_death", ev.killer and texts.reason("killed_by", name, game.label(ev.killer, "someone"))
                                        or texts.reason("died", name))
  elseif not ev.player and ev.killer and involved(ev.killer) then
    Events.narrate("participant_kill", string.format("%s killed %s.", game.label(ev.killer, "Someone"), name))
  end
end

local function on_downed(ev)
  if not ev.was_participant and not ev.player then return end
  local game, texts = ctx.game, ctx.texts
  local name = game.label(ev.victim, "Someone")
  Events.narrate("participant_downed", ev.attacker and texts.reason("downed_by", name, game.label(ev.attacker, "someone"))
                                       or texts.reason("downed", name))
end

---------------------------------------------------------------------------------------------------------------
-- Combat and hits
---------------------------------------------------------------------------------------------------------------

-- The first character of the conversation in combat (the player first), or nil.
local function fighter()
  local game = ctx.game
  local host = game.host()
  if host and game.in_combat(host) then return host end
  for _, who in ipairs(ctx.roster:list()) do
    local g = game.find(who)
    if g and game.in_combat(g) then return g end
  end
  return nil
end

local function check_combat(now)
  last_combat_check = now
  if not ctx.roster:active() then
    fight, calm_since = nil, nil
    return
  end
  local game = ctx.game
  local who = fighter()
  local player = game.name(game.host()) or "the party"
  if who then
    calm_since = nil
    if fight then return end
    local text
    if fight == nil then
      text = "A fight is going on around " .. player .. "!"
    elseif game.same(who, game.host()) then
      text = "A fight breaks out around " .. player .. "!"
    else
      text = "A fight breaks out: " .. (game.name(who) or "someone") .. " is drawn into combat!"
    end
    fight = true
    Events.narrate("combat", text)
  elseif fight then
    calm_since = calm_since or now
    if now - calm_since >= COMBAT_END_MS then
      fight, calm_since = false, nil
      Events.narrate("combat", "The fight is over.")
    end
  else
    fight = false
  end
end

local function on_hit(ev)
  if not ctx.roster:active() or not ctx.link.state.tracked("participant_hit") or not involved(ev.target) then return end
  local game = ctx.game
  local now = ctx.clock.now()
  local k = key(ev.target)
  if (last_hit[k] and now - last_hit[k] < HIT_EACH_MS) or (last_any_hit and now - last_any_hit < HIT_ANY_MS) then
    return
  end
  local name = game.label(ev.target, "Someone")
  local text
  if ev.by and game.same(ev.by, ev.target) then
    text = name .. " is hurt by their own attack."
  elseif ev.by or ev.by_name then
    text = string.format("%s hits %s.", ev.by and game.label(ev.by) or ev.by_name, name)
  elseif ev.weapon then
    text = name .. " is struck."
  else
    text = name .. " is hit by something unseen."
  end
  last_hit[k], last_any_hit = now, now
  Events.narrate("participant_hit", text)
end

---------------------------------------------------------------------------------------------------------------
-- Spells and items
---------------------------------------------------------------------------------------------------------------

local function on_spell(ev)
  if not ctx.roster:active() or not ctx.link.state.tracked("spell") or not involved(ev.caster) then return end
  local game = ctx.game
  local now = ctx.clock.now()
  local k = key(ev.caster)
  if last_spell[k] and now - last_spell[k] < SPELL_EACH_MS then return end
  last_spell[k] = now
  local who = game.label(ev.caster, "Someone")
  if ev.target then
    Events.narrate("spell", string.format("%s cast %s on %s.", who, ev.name, game.label(ev.target, "someone")))
  else
    Events.narrate("spell", string.format("%s cast %s.", who, ev.name))
  end
end

local function on_item(ev)
  if not ctx.roster:active() or not ctx.link.state.tracked("item") then return end
  local game, roster = ctx.game, ctx.roster
  local host = game.host()
  if not host then return end
  local gives = game.same(ev.from, host) and roster:has(game.ref(ev.to))
  local gets = game.same(ev.to, host) and roster:has(game.ref(ev.from))
  if not gives and not gets then return end
  Events.narrate("item", string.format("%s gives %s %s.", game.name(ev.from) or "Someone", game.name(ev.to) or "someone",
    ev.name))
end

---------------------------------------------------------------------------------------------------------------

function Events.install(c)
  ctx = c
  ctx.game.on("death", on_death)
  ctx.game.on("downed", on_downed)
  ctx.game.on("hit", on_hit)
  ctx.game.on("spell", on_spell)
  ctx.game.on("item", on_item)
  ctx.game.on("combat", function() check_combat(ctx.clock.now()) end)
end

function Events.on_session_start()
  fight, calm_since, last_combat_check = nil, nil, 0
  last_hit, last_any_hit, last_spell = {}, nil, {}
end

function Events.tick(now)
  if now - last_combat_check >= COMBAT_POLL_MS then check_combat(now) end
end

return Events
