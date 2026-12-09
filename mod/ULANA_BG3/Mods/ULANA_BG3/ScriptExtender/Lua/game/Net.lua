-- SPDX-License-Identifier: MIT
-- The server side of the channel to the client context, which reads the keys, the character under the cursor and
-- the game camera. Commands go to the subscriber (the key bindings feature); the rest is kept for the adapter.

local Platform = Use("game/Platform.lua")
local Guid = Use("game/Guid.lua")
local Characters = Use("game/Characters.lua")

local Net = {}

local CAMERA_FRESH_MS = 2000   -- a camera report older than this is not used

local hovered = nil            -- the character under the cursor, or nil
local camera = nil             -- { x, y, z, t } the camera's world position, from the client
local command_fns, ready_fns = {}, {}

--- fn(cmd, target) for every command key the player presses (target: the GUID under the cursor, or nil).
function Net.on_command(fn) command_fns[#command_fns + 1] = fn end
--- fn() when a client asks for the key bindings.
function Net.on_ready(fn) ready_fns[#ready_fns + 1] = fn end

--- Sends the key bindings ({ command = "Ctrl+KeyG", ... }) to the client contexts.
function Net.push_keys(keys)
  Platform.broadcast(Platform.NET.KEYS, keys)
end

function Net.hovered()
  return hovered
end

--- The camera's world position { x, y, z } while the client's report is fresh, or nil.
function Net.camera(now)
  if not camera or now - camera.t > CAMERA_FRESH_MS then return nil end
  return { x = camera.x, y = camera.y, z = camera.z }
end

function Net.reset()
  hovered = nil
  camera = nil
end

Platform.on_net(function(channel, d)
  if channel == Platform.NET.HOVER then
    hovered = type(d) == "table" and Characters.canonical(Guid.valid(d.target)) or nil
  elseif channel == Platform.NET.COMMAND then
    if type(d) ~= "table" or type(d.cmd) ~= "string" then return end
    local target = Characters.canonical(Guid.valid(d.target))
    if target then hovered = target end
    for _, fn in ipairs(command_fns) do fn(d.cmd, target) end
  elseif channel == Platform.NET.READY then
    for _, fn in ipairs(ready_fns) do fn() end
  elseif channel == Platform.NET.CAMERA then
    if type(d) == "table" and type(d.x) == "number" and type(d.z) == "number" then
      camera = { x = d.x, y = tonumber(d.y) or 0, z = d.z, t = Platform.now() }
    end
  end
end)

return Net
