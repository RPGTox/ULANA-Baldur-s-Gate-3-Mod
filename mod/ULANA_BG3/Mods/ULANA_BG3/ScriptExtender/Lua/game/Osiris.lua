-- SPDX-License-Identifier: MIT
-- Osiris, the game's story scripting: queries and calls by name, and event listeners. Osi.* are callable
-- objects (not Lua functions) in the Script Extender, so nothing here tests their type.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")

local Osiris = {}

--- Calls an Osiris query or call by name; nil when it is missing or fails.
function Osiris.call(name, ...)
  local f = Util.quiet(function() return Osi[name] end)
  if f == nil then return nil end
  return Util.quiet(f, ...)
end

--- Calls an Osiris call by name and logs a failure.
function Osiris.run(name, ...)
  local f = Util.quiet(function() return Osi[name] end)
  if f == nil then
    Log.warn("Osiris " .. name .. " is missing")
    return nil
  end
  return Util.try(name, f, ...)
end

--- The rows of an Osiris database (Osi.DB_Players:Get(nil)), or {}.
function Osiris.rows(db, ...)
  local args = table.pack(...)
  local rows = Util.quiet(function() return Osi[db]:Get(table.unpack(args, 1, args.n)) end)
  return type(rows) == "table" and rows or {}
end

--- fn(...) after every Osiris event `name` with `arity` parameters; an error in fn is logged, never raised.
function Osiris.listen(name, arity, fn)
  local ok, err = pcall(Ext.Osiris.RegisterListener, name, arity, "after", function(...)
    Util.try("osiris " .. name, fn, ...)
  end)
  if not ok then Log.warn("cannot listen to " .. name .. ": " .. tostring(err)) end
end

return Osiris
