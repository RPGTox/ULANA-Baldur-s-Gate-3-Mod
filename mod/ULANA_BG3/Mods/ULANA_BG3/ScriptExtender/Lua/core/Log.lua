-- SPDX-License-Identifier: MIT
-- The mod's logs: the main log, and the protocol log (one line per message, in both directions). Each keeps its
-- last lines in memory. The game layer installs the sink (clock, console, file writer); this module calls no game
-- API, so the core and its tests run anywhere.

local Log = {}

local MAX_LINES = 400
local SAVE_EVERY_MS = 3000

local sink = {
  clock = function() return 0 end,          -- milliseconds
  print = function(_level, _text) end,      -- console
  save = function(_file, _text) end,        -- writes a whole log file
}
local context = "mod"
local debug_on = false
local channels = {}                         -- name -> { lines = {}, dirty = bool }
local last_save = 0

local function channel(name)
  local c = channels[name]
  if not c then
    c = { lines = {}, dirty = false }
    channels[name] = c
  end
  return c
end

--- opts: context (log file prefix), clock, print, save. Missing entries keep their current value.
function Log.configure(opts)
  context = opts.context or context
  for _, k in ipairs({ "clock", "print", "save" }) do
    if type(opts[k]) == "function" then sink[k] = opts[k] end
  end
end

function Log.set_debug(on)
  debug_on = on and true or false
end

function Log.debug_enabled()
  return debug_on
end

local function now()
  local ok, t = pcall(sink.clock)
  if ok and tonumber(t) then return tonumber(t) end
  return 0
end

local function push(name, level, msg, echo)
  local c = channel(name)
  local text = string.format("%9.1f %-5s %s", now() / 1000, level, tostring(msg))
  c.lines[#c.lines + 1] = text
  if #c.lines > MAX_LINES then table.remove(c.lines, 1) end
  c.dirty = true
  if echo then pcall(sink.print, level, "[ULANA] " .. tostring(msg)) end
end

function Log.info(msg) push("log", "INFO", msg, true) end
function Log.warn(msg) push("log", "WARN", msg, true) end
function Log.error(msg) push("log", "ERROR", msg, true) end
function Log.debug(msg) if debug_on then push("log", "DEBUG", msg, true) end end

--- One protocol message, as a one-line envelope summary. Kept in the protocol log only (no console).
function Log.protocol(line)
  push("protocol", "MSG", line, false)
end

--- The lines a channel holds ("log" or "protocol"), for diagnostics and tests.
function Log.lines(name)
  return channel(name or "log").lines
end

local FILE = { log = "_log.txt", protocol = "_protocol.txt" }

--- Writes the changed logs when enough time has passed (or at once with force).
function Log.flush(force)
  local t = now()
  if not force and t - last_save < SAVE_EVERY_MS then return end
  last_save = t
  for name, c in pairs(channels) do
    if c.dirty then
      c.dirty = false
      pcall(sink.save, context .. (FILE[name] or ("_" .. name .. ".txt")), table.concat(c.lines, "\n") .. "\n")
    end
  end
end

return Log
