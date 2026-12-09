-- SPDX-License-Identifier: MIT
-- characters_update: the controlled character, the party, the participants and the character under the cursor,
-- when ULANA connects, after a load, and whenever that set (or what ULANA knows of them) changes. Each carries
-- its character context (the Context feature): a change of equipment is a change worth sending.

local Messages = Use("core/Messages.lua")
local Facts = Use("core/Facts.lua")

local Characters = { name = "characters" }

local SCAN_MS = 1000

local ctx
local last_scan = 0
local last_signature = nil
local force = true

function Characters.install(c) ctx = c end

--- Sends a full update at the next tick.
function Characters.request()
  force = true
end

function Characters.on_session_start()
  last_signature, force = nil, true
end

function Characters.on_connected()
  last_signature, force = nil, true
end

local function list(host)
  local game = ctx.game
  local seen, out = {}, {}
  local function add(g)
    if not g then return end
    local f = game.facts_of(g, host)
    local key = f.unique_id or f.name
    if seen[key] then return end
    seen[key] = true
    if ctx.features.context then
      local blocks = ctx.features.context.blocks(g, f.is_player == true)
      if #blocks > 0 then f.context = blocks end
    end
    out[#out + 1] = f
  end
  add(host)
  for _, g in ipairs(game.party()) do add(g) end
  for _, who in ipairs(ctx.roster:list()) do add(game.find(who)) end
  add(game.target())
  return out
end

-- Reads the characters and sends them when forced or changed. True when an update was sent.
local function scan(now, always)
  local host = ctx.game.host()
  if not host then return false end
  last_scan = now
  local chars = list(host)
  if #chars == 0 then return false end
  local sig = Facts.signature(chars)
  if not always and not force and sig == last_signature then return false end
  if ctx.link:fact("characters_update", Messages.characters_update(chars)) then
    last_signature, force = sig, false
    return true
  end
  return false
end

--- Sends a full update now, fresh from the game (ULANA asked for context). True when it was sent.
function Characters.send_now()
  if not ctx.link:is_connected() then return false end
  return scan(ctx.clock.now(), true)
end

function Characters.tick(now)
  if not ctx.link:is_connected() then return end
  if not force and now - last_scan < SCAN_MS then return end
  scan(now, false)
end

return Characters
