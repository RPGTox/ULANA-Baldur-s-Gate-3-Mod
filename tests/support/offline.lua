-- SPDX-License-Identifier: MIT
-- Loads the mod's game-free modules (core/, link/) outside the game, and an in-memory file bridge with a fake
-- clock that plays ULANA's side.
--   local Off = dofile("tests/support/offline.lua")
--   local Bridge = Off.bridge()    -- io for the SDK; Bridge.ulana(type, data, reply_to) writes from_ulana

local json = dofile("third_party/ulana_sdk/tests/json.lua")

local LUA_DIR = "mod/ULANA_BG3/Mods/ULANA_BG3/ScriptExtender/Lua/"
local SDK = "third_party/ulana_sdk/ulana.lua"

local Off = { json = json }

local loaded = {}
function Use(path)
  if loaded[path] == nil then
    local file = path == "link/ulana.lua" and SDK or (LUA_DIR .. path)
    loaded[path] = dofile(file) or true
  end
  return loaded[path]
end
Off.Use = Use

-- Quiet logging into memory.
local Log = Use("core/Log.lua")
Off.clock = 0
Log.configure{ context = "test", clock = function() return Off.clock end, print = function() end,
               save = function() end }

--- An in-memory bridge: files, the clock, and ULANA's side.
function Off.bridge(session_of)
  local b = { files = {}, from_seq = 0, read_upto = 0 }
  b.io = {
    load = function(path) return b.files[path] end,
    save = function(path, text) b.files[path] = text; return true end,
    now_ms = function() return Off.clock end,
    encode = json.encode,
    decode = json.decode,
  }
  --- The envelopes the mod wrote since the last call, in order.
  function b.sent()
    local out = {}
    local names = {}
    for name in pairs(b.files) do
      if name:find("/to_ulana/", 1, true) and not (b.seen or {})[name] then names[#names + 1] = name end
    end
    table.sort(names)
    b.seen = b.seen or {}
    for _, name in ipairs(names) do
      b.seen[name] = true
      local v = json.decode(b.files[name])
      if v.type then v = { v } end
      for _, e in ipairs(v) do out[#out + 1] = e end
    end
    return out
  end
  --- ULANA writes one message to the session's next from_ulana file.
  function b.ulana(session, msg_type, data, reply_to)
    b.from_seq = b.from_seq + 1
    local id = "u_" .. b.from_seq
    local name = "ulana/from_ulana/" .. session .. "_" .. string.format("%06d", b.from_seq) .. ".json"
    b.files[name] = json.encode({ { type = msg_type, id = id, reply_to = reply_to, session = session,
                                    time = Off.clock, data = data or {} } })
    return id
  end
  return b
end

return Off
