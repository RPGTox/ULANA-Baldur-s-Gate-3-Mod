-- SPDX-License-Identifier: MIT
-- The client context: reads the command keys, the character under the mouse cursor and the game camera's
-- position, and sends them to the server context, where the ULANA connection runs. The key bindings come from the
-- server (ULANA's Game Mod tab); until then the defaults apply.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Keys = Use("core/Keys.lua")
local Manifest = Use("core/Manifest.lua")
local Platform = Use("game/Platform.lua")
local KeyCodes = Use("game/KeyCodes.lua")

local Client = {}

local HOVER_MS = 150          -- how often the character under the cursor is read
local READY_RETRY_MS = 5000   -- asks the server for the key bindings until they come
local CAMERA_MS = 100         -- how often the camera is read
local CAMERA_MOVE_M = 0.05    -- sent when it moved this much,
local CAMERA_KEEP_MS = 1000   -- or at least this often (the server drops a camera report older than 2 s)

local bindings = {}           -- command -> binding
local mods_down = {}          -- the modifier keys down: SDL name -> true
local last_hover = nil
local last_hover_check = 0
local keys_received = false
local last_ready = nil
local last_camera_check = 0
local last_camera = nil       -- { x, y, z, t } last sent
local camera_source = nil     -- the component the camera was found with (logged when it changes)

local function set_bindings(keys)
  local b = {}
  for cmd, text in pairs(keys) do
    local binding = Keys.bind(text, KeyCodes.names)
    if binding then b[cmd] = binding end
  end
  bindings = b
end

local function defaults()
  local d = {}
  for cmd, id in pairs(Manifest.KEY_COMMANDS) do d[cmd] = Manifest.setting(id).default end
  return d
end

-- The character this client controls (only to know the game runs), or nil.
local function controlled()
  local list = Util.quiet(Ext.Entity.GetAllEntitiesWithComponent, "ClientControl")
  if type(list) == "table" then
    for _, e in ipairs(list) do
      local u = Util.quiet(function() return e.Uuid.EntityUuid end)
      if u then return u end
    end
  end
  return nil
end

-- The UUID of the object under the mouse cursor, or nil.
local function hovered()
  local picker = Util.quiet(Ext.UI.GetPickingHelper, 1)
  if not picker then return nil end
  local e = Util.quiet(function() return picker.Inner.Inner[1].GameObject end)
  if not e then return nil end
  return Util.quiet(function() return e.Uuid.EntityUuid end)
end

local function translate_of(e)
  local t = Util.quiet(function() return e.Transform.Transform.Translate end)
  if t == nil then return nil end
  local x, y, z = Util.quiet(function() return t[1], t[2], t[3] end)
  if type(x) == "number" and type(z) == "number" then return x, tonumber(y) or 0, z end
  return nil
end

-- The game camera's world position, or nil: the entity with the game camera behaviour, else an active camera.
local function camera_position()
  for _, comp in ipairs({ "GameCameraBehavior", "Camera" }) do
    local list = Util.quiet(Ext.Entity.GetAllEntitiesWithComponent, comp)
    if type(list) == "table" then
      for _, e in ipairs(list) do
        local active = comp ~= "Camera" or Util.quiet(function() return e.Camera.Active end) ~= false
        local x, y, z
        if active then x, y, z = translate_of(e) end
        if x then
          if camera_source ~= comp then
            camera_source = comp
            Log.info("camera found (" .. comp .. ")")
          end
          return x, y, z
        end
      end
    end
  end
  if camera_source ~= "none" then
    camera_source = "none"
    Log.info("camera not found: voices follow the character's facing")
  end
  return nil
end

local function on_key(e)
  local key = string.upper(tostring(e.Key))
  local down = tostring(e.Event) == "KeyDown"
  if KeyCodes.is_modifier(key) then
    mods_down[key] = down or nil
    return
  end
  if not down or e.Repeat then return end
  local mods = KeyCodes.held(mods_down)
  for cmd, b in pairs(bindings) do
    if Keys.matches(b, key, mods) then
      Platform.post_to_server(Platform.NET.COMMAND, { cmd = cmd, target = hovered() or "" })
      Log.info("key " .. b.text .. " -> " .. cmd)
      return
    end
  end
end

local function tick()
  local now = Platform.now()
  if now - last_hover_check >= HOVER_MS then
    last_hover_check = now
    local h = hovered()
    if h ~= last_hover then
      last_hover = h
      Platform.post_to_server(Platform.NET.HOVER, { target = h or "" })
    end
  end
  if now - last_camera_check >= CAMERA_MS then
    last_camera_check = now
    local x, y, z = camera_position()
    local c = last_camera
    if x and (not c or now - c.t >= CAMERA_KEEP_MS
              or (x - c.x) ^ 2 + (y - c.y) ^ 2 + (z - c.z) ^ 2 >= CAMERA_MOVE_M ^ 2) then
      last_camera = { x = x, y = y, z = z, t = now }
      Platform.post_to_server(Platform.NET.CAMERA, { x = x, y = y, z = z })
    end
  end
  if not keys_received and (last_ready == nil or now - last_ready >= READY_RETRY_MS) then
    last_ready = now
    if controlled() then Platform.post_to_server(Platform.NET.READY, {}) end
  end
  Log.flush(false)
end

--- Subscribes to the client context's events.
function Client.start()
  set_bindings(defaults())
  Ext.Events.KeyInput:Subscribe(function(e) Util.try("key input", on_key, e) end)
  Platform.on_net(function(channel, keys)
    if channel ~= Platform.NET.KEYS or type(keys) ~= "table" then return end
    set_bindings(keys)
    keys_received = true
    Log.info("key bindings received")
  end)
  Ext.Events.Tick:Subscribe(function() Util.try("client tick", tick) end)
  Ext.Events.SessionLoaded:Subscribe(function()
    keys_received, last_ready, last_hover, last_camera = false, nil, nil, nil
  end)
end

return Client
