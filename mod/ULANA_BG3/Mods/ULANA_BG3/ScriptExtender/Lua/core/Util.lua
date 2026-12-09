-- SPDX-License-Identifier: MIT
-- Small helpers without any game API.

local Log = Use("core/Log.lua")

local Util = {}

function Util.trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Calls fn(...) safely; logs and returns nil when it raises. fn may be a function or a callable object.
function Util.try(label, fn, ...)
  if fn == nil then return nil end
  local r = table.pack(pcall(fn, ...))
  if not r[1] then
    Log.warn(label .. ": " .. tostring(r[2]))
    return nil
  end
  return table.unpack(r, 2, r.n)
end

--- Calls fn(...) safely and silently (for probes that may fail by design).
function Util.quiet(fn, ...)
  if fn == nil then return nil end
  local r = table.pack(pcall(fn, ...))
  if not r[1] then return nil end
  return table.unpack(r, 2, r.n)
end

function Util.contains(list, v)
  if type(list) ~= "table" then return false end
  for _, x in ipairs(list) do if x == v then return true end end
  return false
end

function Util.copy(t)
  local r = {}
  for k, v in pairs(t or {}) do r[k] = v end
  return r
end

--- Rounds to `places` decimals (2 by default).
function Util.round(v, places)
  local m = 10 ^ (places or 2)
  return math.floor(v * m + 0.5) / m
end

return Util
