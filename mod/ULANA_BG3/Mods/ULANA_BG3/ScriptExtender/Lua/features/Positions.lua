-- SPDX-License-Identifier: MIT
-- positions: where each participant is, relative to the controlled character, in meters, `positions_hz` times a
-- second while a conversation runs. +X right, +Y up, +Z forward; the controlled character is the origin of both
-- frames:
--   player  the controlled character's own frame (world axes when its facing cannot be read)
--   camera  the camera's horizontal facing, while the game reports the camera
-- The frame in use goes in each report's `reference`, and set_spatial_reference announces each change.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Messages = Use("core/Messages.lua")
local Geometry = Use("core/Geometry.lua")

local Positions = { name = "positions" }

local DECLARED_REFERENCE = "camera"

local ctx
local last_send = 0
local reference = DECLARED_REFERENCE   -- the frame ULANA uses now

function Positions.capability()
  return { positions = { camera = true, reference = DECLARED_REFERENCE } }
end

function Positions.install(c) ctx = c end

function Positions.on_connected()
  reference = DECLARED_REFERENCE
end

local function vec(x, y, z)
  return { x = Util.round(x), y = Util.round(y), z = Util.round(z) }
end

--- The report for the current participants, or nil when the controlled character has no position.
function Positions.report(host)
  local game = ctx.game
  local hp = game.position(host)
  if not hp then return nil end
  local q = game.facing(host)
  local cam = game.camera()
  local entries = {}
  for _, who in ipairs(ctx.roster:list()) do
    local g = game.find(who)
    local p = g and game.position(g)
    if p then
      local wx, wy, wz = p.x - hp.x, p.y - hp.y, p.z - hp.z
      local px, py, pz = wx, wy, wz
      if q then px, py, pz = Geometry.rotate_inverse(q, wx, wy, wz) end
      local e = { who = who, player = vec(px, py, pz), distance_m = Util.round(Geometry.length(wx, wy, wz)) }
      if cam then e.camera = vec(Geometry.rotate_inverse(cam.frame, wx, wy, wz)) end
      entries[#entries + 1] = e
    end
  end
  -- Every entry carries the camera position while the reference is "camera".
  return entries, cam and "camera" or "player"
end

local function send(host)
  local entries, ref = Positions.report(host)
  if not entries or #entries == 0 then return end
  if ref ~= reference then
    if ctx.link:request("set_spatial_reference", Messages.set_spatial_reference(ref)) then
      Log.info("spatial reference " .. ref)
      reference = ref
    end
  end
  ctx.link:positions(Messages.positions(entries, ref))
end

function Positions.tick(now)
  if not ctx.link:is_connected() or not ctx.roster:active() then return end
  local hz = tonumber(ctx.settings:get("positions_hz")) or 5
  if now - last_send < 1000 / hz then return end
  last_send = now
  local host = ctx.game.host()
  if host then send(host) end
end

return Positions
