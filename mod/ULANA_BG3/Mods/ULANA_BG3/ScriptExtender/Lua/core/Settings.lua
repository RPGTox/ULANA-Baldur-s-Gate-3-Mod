-- SPDX-License-Identifier: MIT
-- A typed settings store built from the manifest's settings. ULANA owns the values: they arrive in
-- welcome.mod_settings and settings_changed.mod_settings and are kept in memory only; until then the declared
-- defaults apply. Values are coerced to the declared type and clamped to its bounds.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Keys = Use("core/Keys.lua")

local Settings = {}
Settings.__index = Settings

--- defs: the manifest's settings. opts.valid_key(text) (optional): true when the game can use that key.
function Settings.new(defs, opts)
  local self = setmetatable({}, Settings)
  self.defs, self.values, self.listeners = {}, {}, {}
  self.valid_key = (opts and opts.valid_key) or function(text) return Keys.parse(text) ~= nil end
  for _, d in ipairs(defs) do
    self.defs[d.id] = d
    self.values[d.id] = d.default
  end
  return self
end

function Settings:get(id)
  return self.values[id]
end

--- fn(changed) is called with the set of ids whose value changed.
function Settings:on_change(fn)
  self.listeners[#self.listeners + 1] = fn
end

local function clamp(d, v)
  if d.min ~= nil and v < d.min then v = d.min end
  if d.max ~= nil and v > d.max then v = d.max end
  return v
end

--- A value of the declared type, or nil when it does not fit.
function Settings:coerce(d, v)
  if d.type == "bool" then
    if type(v) == "boolean" then return v end
    if v == "true" or v == 1 then return true end
    if v == "false" or v == 0 then return false end
    return nil
  elseif d.type == "int" then
    local n = tonumber(v)
    if not n then return nil end
    n = clamp(d, math.floor(n + 0.5))
    return math.tointeger(n) or n
  elseif d.type == "float" then
    local n = tonumber(v)
    if not n then return nil end
    return clamp(d, n + 0.0)
  elseif d.type == "key" then
    if type(v) ~= "string" then return nil end
    if v ~= "" and not self.valid_key(v) then return nil end   -- "" = no key
    return v
  elseif d.type == "choice" then
    if type(v) == "string" and Util.contains(d.options, v) then return v end
    return nil
  elseif d.type == "text" or d.type == "folder" or d.type == "file" then
    if type(v) == "string" then return v end
    return nil
  end
  return nil
end

--- Applies a mod_settings object (all values, or only the changed ones). Unknown ids are ignored.
--- Returns the set of changed ids.
function Settings:apply(tbl)
  local changed = {}
  if type(tbl) ~= "table" then return changed end
  local any = false
  for id, raw in pairs(tbl) do
    local d = self.defs[id]
    if d then
      local v = self:coerce(d, raw)
      if v == nil then
        Log.warn("setting " .. id .. ": unusable value " .. tostring(raw) .. ", kept " .. tostring(self.values[id]))
      elseif v ~= self.values[id] then
        self.values[id] = v
        changed[id] = true
        any = true
        Log.info("setting " .. id .. " = " .. tostring(v))
      end
    end
  end
  if any then
    for _, fn in ipairs(self.listeners) do Util.try("settings listener", fn, changed) end
  end
  return changed
end

return Settings
