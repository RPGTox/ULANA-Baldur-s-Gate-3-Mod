-- SPDX-License-Identifier: MIT
-- The Script Extender's services the rest of the mod uses through plain functions: the clock, JSON, files,
-- random numbers, the log sink and the network channel between the client and server contexts.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Messages = Use("core/Messages.lua")
local Manifest = Use("core/Manifest.lua")

local Platform = {}

--- Monotonic milliseconds.
function Platform.now()
  local ok, t = pcall(Ext.Utils.MonotonicTime)
  if ok and tonumber(t) then return tonumber(t) end
  return 0
end

function Platform.random()
  return Util.quiet(Ext.Math.Random, 0, 0x7fffffff) or 0
end

--- Compact JSON; Messages.NULL becomes null.
function Platform.encode(value)
  local ok, text = pcall(Ext.Json.Stringify, value, { Beautify = false })
  if not ok or type(text) ~= "string" then ok, text = pcall(Ext.Json.Stringify, value) end
  if not ok or type(text) ~= "string" then error("Ext.Json.Stringify failed: " .. tostring(text)) end
  return (text:gsub('"' .. Messages.NULL .. '"', "null"))
end

function Platform.decode(text)
  return Ext.Json.Parse(text)
end

--- A file relative to the Script Extender folder, or nil.
function Platform.load(path)
  local ok, text = pcall(Ext.IO.LoadFile, path)
  if ok then return text end
  return nil
end

function Platform.save(path, text)
  local ok, r = pcall(Ext.IO.SaveFile, path, text)
  if not ok then return false end
  return r ~= false
end

--- The io table the ULANA SDK needs.
function Platform.sdk_io()
  return { load = Platform.load, save = Platform.save, now_ms = Platform.now, encode = Platform.encode,
           decode = Platform.decode }
end

--- Routes the log to the Script Extender console and to Script Extender\<log folder>\<context>_*.txt.
function Platform.install_log(context)
  Log.configure{
    context = context,
    clock = Platform.now,
    print = function(level, text)
      if level == "WARN" or level == "ERROR" then Ext.Utils.PrintWarning(text) else Ext.Utils.Print(text) end
    end,
    save = function(file, text) Ext.IO.SaveFile(Manifest.LOG_FOLDER .. "/" .. file, text) end,
  }
end

--- Network messages between the contexts (JSON payloads).
function Platform.post_to_server(channel, data)
  Util.try("PostMessageToServer", Ext.Net.PostMessageToServer, channel, Platform.encode(data))
end

function Platform.broadcast(channel, data)
  Util.try("BroadcastMessage", Ext.Net.BroadcastMessage, channel, Platform.encode(data))
end

--- fn(channel, data) for every network message (data decoded, or nil).
function Platform.on_net(fn)
  Ext.Events.NetMessage:Subscribe(function(e)
    Util.try("net message", function()
      fn(e.Channel, Util.quiet(Platform.decode, e.Payload))
    end)
  end)
end

-- Channels between the client and server contexts.
Platform.NET = {
  COMMAND = "ULANA_BG3_Command",   -- client -> server: { cmd = "add"|"remove"|"end"|"add_companions", target = uuid }
  HOVER = "ULANA_BG3_Hover",       -- client -> server: { target = uuid or "" }
  READY = "ULANA_BG3_Ready",       -- client -> server: the client wants the key bindings
  KEYS = "ULANA_BG3_Keys",         -- server -> client: { add = "Ctrl+KeyG", ... }
  CAMERA = "ULANA_BG3_Camera",     -- client -> server: { x, y, z } the game camera's world position
}

return Platform
