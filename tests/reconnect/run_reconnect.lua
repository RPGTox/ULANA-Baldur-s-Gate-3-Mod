-- SPDX-License-Identifier: MIT
-- ULANA goes away in the middle of a conversation and comes back (tools/test_reconnect.ps1 runs the fakes):
--   phase 1: a fake ULANA that stops after a few seconds, without a word (as if it was killed)
--   phase 2: nobody answers for a while (ULANA not running): the game keeps going, quietly
--   phase 3: a new fake ULANA starts: the mod finds it again with the same session
--
--   lua53 tests/reconnect/run_reconnect.lua <bridge root> <phase-3 signal file>
-- The last check covers a known issue on ULANA's side (a restarted ULANA and the files left from before).

local Game = dofile("tests/support/stub_game.lua")
local root = assert(arg[1], "bridge root folder expected")
local signal = assert(arg[2], "signal file expected")
Game.setup{ bridge_root = root }
Game.load_mod()

local Use = Game.server.Use
local Server = Use("entry/Server.lua")
local link, roster = Server.link, Server.roster

local failures = 0
local function check(cond, what)
  if cond then print("  ok   " .. what) else print("  FAIL " .. what); failures = failures + 1 end
end
local function wait_until(fn, ms)
  local stop = Game.now_ms() + ms
  while Game.now_ms() < stop do
    Game.run(50)
    if fn() then return true end
  end
  return false
end
local function count_files(dir)
  local n = 0
  local p = io.popen('dir /b "' .. (root .. "/" .. dir):gsub("/", "\\") .. '" 2>nul')
  for _ in p:lines() do n = n + 1 end
  p:close()
  return n
end

print("== phase 1: connect and talk")
Game.session_loaded()
Game.state("LoadSession", "Running")
check(wait_until(function() return link:is_connected() end, 8000), "connected")
Server.settings:apply({ add_key = "Ctrl+KeyG" })   -- a key the player chose in ULANA
local session = link:session()
Game.hover = Game.find("Astarion").guid
Game.run(300)
Game.press("G", { "LCTRL" })
check(wait_until(function() return roster:active() end, 5000), "conversation running")

print("== the fake ULANA stops without a goodbye")
check(wait_until(function() return not link:is_connected() end, 20000), "connection lost detected (timeout)")
print("  bridge: " .. link:describe())
check(not roster:active(), "conversation state cleared")

print("== phase 2: ULANA not running for 15 s")
local warn_before = 0
for _, l in ipairs(Game.log_lines) do if l:find("WARN") then warn_before = warn_before + 1 end end
local files_before = count_files("ulana/to_ulana")
local t0 = Game.now_ms()
local ticks = 0
local slowest = 0
while Game.now_ms() - t0 < 15000 do
  local a = Game.now_ms()
  Game.tick()
  ticks = ticks + 1
  local dt = Game.now_ms() - a
  if dt > slowest then slowest = dt end
  local next_t = a + 16
  while Game.now_ms() < next_t do end
end
local warn_after = 0
for _, l in ipairs(Game.log_lines) do if l:find("WARN") then warn_after = warn_after + 1 end end
local files = count_files("ulana/to_ulana") - files_before
print(string.format("  %d ticks, slowest %d ms, %d files written, %d warnings", ticks, slowest, files, warn_after - warn_before))
check(slowest < 20, "no tick takes long while ULANA is away")
check(warn_after == warn_before, "no warnings while ULANA is away")
check(files <= 4, "only the reconnection hellos are written (1, 2, 4, 8, 10 s back-off)")

Game.hover = Game.find("Shadowheart").guid
Game.run(200)
local notices = #Game.notices
Game.press("G", { "LCTRL" })
Game.run(200)
check(#Game.notices > notices and Game.notices[#Game.notices]:find("not running"), "Add says ULANA is not running")

print("== phase 3: a new ULANA starts")
local f = io.open(signal, "w"); f:write("go"); f:close()
check(wait_until(function() return link:is_connected() end, 25000), "found again")
print("  bridge: " .. link:describe())
check(link:session() == session, "same game session after reconnection")
Game.hover = Game.find("Astarion").guid
Game.run(300)
Game.press("G", { "LCTRL" })
check(wait_until(function() return roster:active() end, 5000), "conversation works again (known issue on ULANA's side)")
print("  bridge: " .. link:describe())
Game.run(1000)
Game.state("Running", "Exit")
Game.run(300)

print(failures == 0 and "RECONNECT SCENARIO OK" or ("RECONNECT SCENARIO FAILED: " .. failures))
os.exit(failures == 0 and 0 or 1)
