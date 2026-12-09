-- SPDX-License-Identifier: MIT
-- The connection to ULANA, and the only code that uses the ULANA SDK (Lua, file bridge). One SDK client per game
-- session, polled from the game tick. The SDK does the envelope, ids, handshake, heartbeat, reconnection,
-- batching and the pause / key-block safety; Link adds what features need on top:
--   request(type, data, on_result)  commands; sent only while connected; the result goes to on_result
--   fact(type, data)                facts; while disconnected the latest characters_update / game_paused is kept
--                                   and sent at the next connection
--   reply(type, data, request_id)   answers to ULANA's requests
--   positions(data)                 coalesced: only the latest report of a batch goes out
--   state.*                         the merged welcome / settings_changed state, through typed accessors
--                                   (tracked event kinds, actions, character and world context kinds, the
--                                   switch delay, mod settings...)
-- Every message, in both directions, goes to the protocol log as one line.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Messages = Use("core/Messages.lua")

local Link = {}
Link.__index = Link

local KEPT_FACTS = { "characters_update", "game_paused" }   -- the latest of each is sent at the next connection
local CALLBACK_MS = 30000                                   -- a result later than this is not waited for
local MAX_CALLBACKS = 128
local LOG_DATA_CHARS = 400
local DEFAULT_SWITCH_DEBOUNCE_S = 1.0                       -- ULANA's default switch delay

--- deps: sdk (the SDK module), io (load, save, now_ms, encode, decode: the game's file and JSON functions),
--- new_session_id() (a fresh game session id).
function Link.new(deps)
  local self = setmetatable({}, Link)
  self.sdk = assert(deps.sdk, "Link.new: sdk expected")
  self.game_io = assert(deps.io, "Link.new: io expected")
  self.new_session_id = assert(deps.new_session_id, "Link.new: new_session_id expected")
  self.handlers = {}          -- message type -> { fn(data, envelope), ... }
  self.connected_fns, self.disconnected_fns = {}, {}
  self.callbacks = {}         -- request id -> { fn, t }
  self.callback_n = 0
  self.kept = {}              -- fact type -> data
  self.client = nil
  self.cfg = nil
  self.session_id = nil
  self.connected = false
  self.read_logged = {}       -- from_ulana file names already logged
  self.state = Link.make_state(self)
  return self
end

---------------------------------------------------------------------------------------------------------------
-- Protocol log: the files the SDK reads and writes, one line per envelope
---------------------------------------------------------------------------------------------------------------

function Link:log_batch(arrow, text)
  local io_ = self.game_io
  local ok, v = pcall(io_.decode, text)
  if not ok or type(v) ~= "table" then
    Log.protocol(arrow .. " (unreadable, " .. #tostring(text) .. " bytes)")
    return
  end
  if v.type ~= nil then v = { v } end
  for _, e in ipairs(v) do
    if type(e) == "table" then
      local okd, data = pcall(io_.encode, e.data or {})
      data = okd and tostring(data) or "?"
      if #data > LOG_DATA_CHARS then data = data:sub(1, LOG_DATA_CHARS) .. "..." end
      Log.protocol(string.format("%s %s id=%s reply_to=%s %s", arrow, tostring(e.type), tostring(e.id),
        tostring(e.reply_to), data))
    end
  end
end

-- The io table given to the SDK: the game's own, with every file read and written logged.
function Link:sdk_io()
  local gio = self.game_io
  return {
    load = function(path)
      local text = gio.load(path)
      if type(text) == "string" and text:find("%S") and not self.read_logged[path] then
        self.read_logged[path] = true
        self:log_batch("<-", text)
      end
      return text
    end,
    save = function(path, text)
      local r = gio.save(path, text)
      if r ~= false then self:log_batch("->", text) end
      return r
    end,
    now_ms = gio.now_ms,
    encode = gio.encode,
    decode = gio.decode,
  }
end

---------------------------------------------------------------------------------------------------------------
-- Life cycle
---------------------------------------------------------------------------------------------------------------

--- Sets up the connection. The SDK client is created by new_session(). capabilities: hello_ULANA.capabilities;
--- transport: "file" (the Lua SDK's transport); folder: the bridge folder, relative to the game's file root.
function Link:start(game_id, mod_version, capabilities, transport, folder)
  assert(transport == "file", "the Lua SDK speaks the file bridge only")
  self.cfg = { game_id = game_id, mod_version = mod_version, capabilities = capabilities or {}, folder = folder }
end

--- A new game session (after a load): the old client says goodbye, a new one says hello with a new session id.
function Link:new_session()
  assert(self.cfg, "Link:start first")
  if self.client then self:stop("new_session") end
  self.session_id = self.new_session_id()
  self.read_logged = {}
  self.client = self.sdk.new{
    game_id = self.cfg.game_id,
    mod_version = self.cfg.mod_version,
    game_session = self.session_id,
    io = self:sdk_io(),
    folder = self.cfg.folder,
    capabilities = self.cfg.capabilities,
    on_message = function(t, d, env) self:dispatch(t, d, env) end,
    on_state = function(connected, detail) self:on_state(connected, detail) end,
  }
  Log.info("game session " .. self.session_id)
  return self.session_id
end

--- goodbye_ULANA, then no client until the next new_session(). The SDK undoes any pause or key block.
function Link:stop(reason)
  local c = self.client
  if not c then return end
  Util.try("stop", c.stop, c, reason)
  self.client = nil
  if self.connected then self:on_state(false, "stopped") end
  self.kept = {}
end

--- Polls the SDK; its hooks run here, on the game thread.
function Link:tick()
  local c = self.client
  if c then Util.try("poll", c.poll, c) end
end

---------------------------------------------------------------------------------------------------------------
-- Incoming
---------------------------------------------------------------------------------------------------------------

--- fn(data, envelope) for every message of a type (several handlers per type).
function Link:on(msg_type, fn)
  local list = self.handlers[msg_type]
  if not list then list = {}; self.handlers[msg_type] = list end
  list[#list + 1] = fn
end

function Link:on_connected(fn) self.connected_fns[#self.connected_fns + 1] = fn end
function Link:on_disconnected(fn) self.disconnected_fns[#self.disconnected_fns + 1] = fn end

function Link:dispatch(msg_type, data, env)
  data = type(data) == "table" and data or {}
  env = type(env) == "table" and env or {}
  if msg_type == "result" then
    local cb = env.reply_to and self.callbacks[env.reply_to]
    if cb then
      self.callbacks[env.reply_to] = nil
      self.callback_n = self.callback_n - 1
      Util.try("result of " .. tostring(env.reply_to), cb.fn, Messages.read_result(data), env)
    end
    return
  end
  local list = self.handlers[msg_type]
  if not list then
    Log.debug("ignored message " .. tostring(msg_type))
    return
  end
  for _, fn in ipairs(list) do Util.try("handler " .. msg_type, fn, data, env) end
end

function Link:on_state(connected, detail)
  connected = connected and true or false
  local was = self.connected
  self.connected = connected
  if connected == was then return end
  Log.info((connected and "connected to ULANA " or "not connected: ") .. tostring(detail or ""))
  if connected then
    for _, t in ipairs(KEPT_FACTS) do
      local d = self.kept[t]
      self.kept[t] = nil
      if d and self.client then Util.try("send " .. t, self.client.send, self.client, t, d) end
    end
    for _, fn in ipairs(self.connected_fns) do Util.try("connected listener", fn) end
  else
    self.callbacks, self.callback_n = {}, 0
    for _, fn in ipairs(self.disconnected_fns) do Util.try("disconnected listener", fn, detail) end
  end
end

---------------------------------------------------------------------------------------------------------------
-- Outgoing
---------------------------------------------------------------------------------------------------------------

function Link:is_connected()
  return self.client ~= nil and self.connected and self.client:is_connected()
end

function Link:expire_callbacks()
  local now = tonumber(Util.quiet(self.game_io.now_ms)) or 0
  for id, cb in pairs(self.callbacks) do
    if now - cb.t > CALLBACK_MS then
      self.callbacks[id] = nil
      self.callback_n = self.callback_n - 1
    end
  end
end

--- A command or request. Returns its id, or nil when ULANA is not connected (nothing is sent then).
--- on_result(result, envelope) gets ULANA's result (Messages.read_result).
function Link:request(msg_type, data, on_result)
  if not self:is_connected() then return nil end
  local id = Util.try("send " .. msg_type, self.client.send, self.client, msg_type, data or {})
  if id and on_result then
    if self.callback_n >= MAX_CALLBACKS then self:expire_callbacks() end
    if self.callback_n < MAX_CALLBACKS then
      self.callbacks[id] = { fn = on_result, t = tonumber(Util.quiet(self.game_io.now_ms)) or 0 }
      self.callback_n = self.callback_n + 1
    end
  end
  return id
end

--- A fact. While disconnected, the latest characters_update / game_paused is kept for the next connection.
function Link:fact(msg_type, data)
  if msg_type == "positions" then return self:positions(data) end
  if not self:is_connected() then
    for _, t in ipairs(KEPT_FACTS) do
      if t == msg_type then self.kept[t] = data end
    end
    return nil
  end
  return Util.try("send " .. msg_type, self.client.send, self.client, msg_type, data or {})
end

--- The answer to one of ULANA's requests (sent at once).
function Link:reply(msg_type, data, request_id)
  if not self:is_connected() then return nil end
  return Util.try("reply " .. msg_type, self.client.send, self.client, msg_type, data or {}, request_id)
end

--- Positions: replaced, never queued; the latest report of a batch goes out.
function Link:positions(data)
  if not self:is_connected() then return nil end
  Util.try("positions", self.client.positions, self.client, data)
  return true
end

---------------------------------------------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------------------------------------------

function Link:session()
  return self.session_id
end

--- True while ULANA says a conversation runs.
function Link:in_conversation()
  return self.client ~= nil and self.client.in_conversation == true
end

--- The SDK client's state, for the log and the tests.
function Link:describe()
  local c = self.client
  if not c then return "no client" end
  return string.format("state=%s read_seq=%d file_seq=%d msg_seq=%d", tostring(c.state), c.read_seq or -1,
    c.file_seq or -1, c.msg_seq or -1)
end

-- The welcome as merged with every settings_changed since (the SDK merges it), or an empty table.
function Link:welcome()
  local c = self.client
  return (c and type(c.welcome) == "table") and c.welcome or {}
end

function Link.make_state(link)
  local state = {}
  --- True when ULANA tracks this event kind. A missing kind is off.
  function state.tracked(kind)
    local t = link:welcome().tracked_events
    return type(t) == "table" and t[kind] == true
  end
  --- True when ULANA has enabled this action.
  function state.action_enabled(id)
    return Util.contains(link:welcome().enabled_actions, id)
  end
  --- True when ULANA accepts events from other mods.
  function state.external_events()
    return link:welcome().external_events == true
  end
  --- Where subtitles show: game_only (the default), overlay_only or both.
  function state.game_subtitles()
    local v = link:welcome().game_subtitles
    if v == "overlay_only" or v == "both" then return v end
    return "game_only"
  end
  --- The nearby NPC reports ULANA asked for ({npcs, interval_s, radius_m}), or nil.
  function state.nearby_npcs()
    return Messages.read_nearby_npcs(link:welcome().nearby_npcs)
  end
  --- True when ULANA wants the character context kind `key` for the player character (for_player) or for NPCs:
  --- on until a welcome / settings_changed says otherwise. Off: the mod neither gathers nor sends it.
  function state.context_enabled(key, for_player)
    -- The SDK's rule, read from the merged welcome.
    return link.sdk.context_enabled({ welcome = link:welcome() }, key, for_player == true)
  end
  --- True when ULANA wants the world context kind `key` (location, time, weather): on until a welcome /
  --- settings_changed world_context says otherwise. Off: the mod neither gathers nor sends it.
  function state.world_context_enabled(key)
    -- The SDK's rule, read from the merged welcome.
    return link.sdk.world_context_enabled({ welcome = link:welcome() }, key)
  end
  --- ULANA's switch delay in seconds: a player-character switch applies once it has stayed the same this long
  --- (0: at once). 1 until a welcome says otherwise.
  function state.switch_debounce_s()
    local v = tonumber(link:welcome().switch_debounce_s)
    if v == nil or v ~= v or v < 0 then return DEFAULT_SWITCH_DEBOUNCE_S end
    return v
  end
  --- The mod's settings ULANA holds (all of them after welcome).
  function state.mod_settings()
    local v = link:welcome().mod_settings
    return type(v) == "table" and v or {}
  end
  return state
end

return Link
