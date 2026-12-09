-- SPDX-License-Identifier: MIT
-- Checks, once per game start, the three Script Extender points the Lua SDK depends on, and logs the answers:
--   1. does Ext.IO.SaveFile create missing folders?
--   2. how does Ext.Json.Stringify write empty tables (the SDK writes empty `data` / `capabilities` as {})?
--   3. what does Ext.Utils.MonotonicTime return (an integer of milliseconds)?

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Manifest = Use("core/Manifest.lua")
local Messages = Use("core/Messages.lua")
local Platform = Use("game/Platform.lua")

local SelfTest = {}
local done = false

function SelfTest.run()
  if done then return end
  done = true

  -- 1. A folder that does not exist before the first run (the answer of the first run is the one that counts).
  local path = Manifest.LOG_FOLDER .. "/probe/new_folder/folder_test.txt"
  local existed = Util.quiet(Ext.IO.LoadFile, path) ~= nil
  local saved = Util.quiet(Ext.IO.SaveFile, path, "ok")
  local back = Util.quiet(Ext.IO.LoadFile, path)
  Log.info("selftest 1 SaveFile into a missing folder (existed before: " .. tostring(existed) .. "): returned "
    .. tostring(saved) .. ", read back " .. tostring(back == "ok"))

  -- 2. Empty tables and nulls.
  Log.info("selftest 2 Stringify({}) = " .. tostring(Util.quiet(Ext.Json.Stringify, {})))
  Log.info("selftest 2 Stringify({a = {}, b = {1, 2}}) = " .. tostring(Util.quiet(Platform.encode, { a = {}, b = { 1, 2 } })))
  Log.info("selftest 2 null field: " .. tostring(Util.quiet(Platform.encode, { who = Messages.NULL })))
  Log.info("selftest 2 integer 1732451234567 -> " .. tostring(Util.quiet(Platform.encode, { t = 1732451234567 })))

  -- 3. The clock.
  local t1 = Util.quiet(Ext.Utils.MonotonicTime)
  Log.info("selftest 3 MonotonicTime = " .. tostring(t1) .. " (" .. math.type(tonumber(t1) or 0.5) .. ")")
  Log.flush(true)
end

return SelfTest
