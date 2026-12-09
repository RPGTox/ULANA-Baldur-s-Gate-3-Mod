-- SPDX-License-Identifier: MIT
-- player_changed when control moves to another character (after a short debounce), with `near`: the new
-- character is within earshot of the conversation. A switch is never a game_event.
-- ULANA applies a switch to its conversation only once it has stayed the same for its switch delay
-- (welcome.switch_debounce_s); of several switches within the delay only the last one applies. The roster
-- follows it the same way: once the delay has passed since the last player_changed, the character played before
-- the first of them becomes a participant and the one played now stops being one. Nothing changes when the
-- player is back on the character they started from, and a conversation that starts or ends meanwhile drops the
-- pending switch, as ULANA does.

local Log = Use("core/Log.lua")
local Messages = Use("core/Messages.lua")

local PlayerSwitch = { name = "player_switch" }

local DEBOUNCE_MS = 400

local ctx
local reported = nil          -- the controlled character ULANA was last told about
local switch_to, switch_since = nil, nil
local last_switch_ms = nil    -- when control last moved
local base = nil              -- the player character of ULANA's conversation while a switch is pending, else nil
local pending_since = nil     -- when the last player_changed of a pending switch was sent

function PlayerSwitch.capability()
  return { player_changed = true }
end

local function drop_pending()
  base, pending_since = nil, nil
end

function PlayerSwitch.install(c)
  ctx = c
  ctx.link:on("conversation_started", drop_pending)
  ctx.link:on("conversation_ended", drop_pending)
end

function PlayerSwitch.on_session_start()
  reported, switch_to, switch_since, last_switch_ms = nil, nil, nil, nil
  drop_pending()
end

function PlayerSwitch.on_connected()
  reported = ctx.game.host()     -- ULANA knows nothing yet: the controlled character is the reported one
  switch_to = nil
  drop_pending()
end

function PlayerSwitch.on_disconnected()
  drop_pending()
end

--- True while control is switching, while ULANA has not applied a switch yet, and for `ms` after either: ULANA
--- applies its own near / far rules then, so no participant is removed for distance meanwhile.
function PlayerSwitch.recent(now, ms)
  if switch_to or base then return true end
  return last_switch_ms ~= nil and now - last_switch_ms < ms
end

--- True when `host` is within earshot of a participant (or, with none found, of the old character). Earshot 0:
--- always near. nil when no distance is known.
function PlayerSwitch.near(host, old)
  local game = ctx.game
  local earshot = tonumber(ctx.settings:get("earshot_m")) or 0
  if earshot <= 0 then return true end
  local best
  for _, who in ipairs(ctx.roster:list()) do
    local g = game.find(who)
    if g and not game.same(g, host) then
      local d = game.distance_m(g, host)
      if d and (best == nil or d < best) then best = d end
    end
  end
  if best == nil and old then best = game.distance_m(old, host) end
  if best == nil then return nil end
  return best <= earshot
end

--- ULANA's switch delay in ms (the latest welcome / settings_changed switch_debounce_s).
local function delay_ms()
  return math.floor(ctx.link.state.switch_debounce_s() * 1000 + 0.5)
end

--- The participant list follows a switch ULANA applied: the new player character stops being a participant; the
--- old one becomes one (and leaves again at once, with the usual reason, when it is dead or knocked out).
--- No add_character / remove_character for the switch itself: ULANA has made it.
function PlayerSwitch.switched(old, new)
  local game, roster = ctx.game, ctx.roster
  if not roster:active() then return end
  roster:remove(game.ref(new))
  local added = old and not game.same(old, new) and game.is_character(old) and roster:add(game.address(old))
  roster:changed()
  if added and ctx.features.membership then ctx.features.membership.check_gone(old) end
end

-- The pending switch has stayed the same for ULANA's delay: the roster takes it.
local function apply_pending(now)
  if not base or now - pending_since < delay_ms() then return end
  local old, new = base, reported
  drop_pending()
  if ctx.game.same(old, new) then return end     -- back on the character the conversation started with
  Log.info("switch applied: " .. tostring(ctx.game.name(old)) .. " -> " .. tostring(ctx.game.name(new)))
  PlayerSwitch.switched(old, new)
end

function PlayerSwitch.tick(now)
  if not ctx.link:is_connected() then return end
  apply_pending(now)
  local game = ctx.game
  local host = game.host()
  if not host then return end
  if reported == nil then reported = host return end
  if game.same(host, reported) then switch_to = nil return end
  if not switch_to or not game.same(switch_to, host) then
    switch_to, switch_since, last_switch_ms = host, now, now
    return
  end
  if now - switch_since < DEBOUNCE_MS then return end
  local old = reported
  local data = Messages.player_changed(game.address(old), game.facts_of(host, host), PlayerSwitch.near(host, old))
  if ctx.link:request("player_changed", data) then
    Log.info("player changed to " .. data.new.name)
    -- Outside a conversation ULANA only notes the player of the next one: nothing is pending.
    if ctx.roster:active() then
      base = base or old
      pending_since = now
    end
    reported, switch_to, last_switch_ms = host, nil, now
    apply_pending(now)                           -- a delay of 0 applies at once
    if ctx.features.characters then ctx.features.characters.request() end
  end
end

return PlayerSwitch
