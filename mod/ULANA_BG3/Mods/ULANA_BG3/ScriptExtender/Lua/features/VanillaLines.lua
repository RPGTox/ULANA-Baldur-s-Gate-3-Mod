-- SPDX-License-Identifier: MIT
-- Experimental: lines said in the game's own dialogues, sent as vanilla_line { speaker, text, listener? } so ULANA
-- adds them to the conversation without voicing them. Only the player character's and the participants' lines,
-- only while ULANA tracks the kind vanilla_dialogue. A line containing an entry of the setting
-- vanilla_dialogue_blacklist (";"-separated, case ignored) is never sent.

local Log = Use("core/Log.lua")
local Messages = Use("core/Messages.lua")

local VanillaLines = { name = "vanilla_lines" }

local POLL_MS = 100

local ctx
local last_poll = 0
local polling = false

function VanillaLines.capability()
  return { vanilla_lines = true, events = ctx.manifest.event_declarations({ "vanilla_dialogue" }) }
end

function VanillaLines.install(c) ctx = c end

--- True when the line contains one of the blacklist's entries (separated by ';', trimmed, case ignored).
function VanillaLines.blacklisted(text)
  local list = ctx.settings:get("vanilla_dialogue_blacklist")
  if type(list) ~= "string" or type(text) ~= "string" then return false end
  local low = text:lower()
  for entry in (list .. ";"):gmatch("([^;]*);") do
    entry = entry:gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if entry ~= "" and low:find(entry, 1, true) then return true end
  end
  return false
end

-- The address of the player character or a participant, or nil for anyone else.
local function address_in_talk(g)
  local game = ctx.game
  if not g then return nil end
  if game.same(g, game.host()) then return game.address(g) end
  return ctx.roster:who_of(game.ref(g))
end

local function on_line(line)
  local speaker = address_in_talk(line.speaker)
  if not speaker then return end
  if VanillaLines.blacklisted(line.text) then
    Log.info("vanilla line not sent (blacklist): " .. line.text)
    return
  end
  local listener = line.listener and (address_in_talk(line.listener) or ctx.game.address(line.listener)) or nil
  Log.info("vanilla line " .. (ctx.game.name(line.speaker) or "?") .. ": " .. line.text)
  ctx.link:request("vanilla_line", Messages.vanilla_line(speaker, line.text, listener))
end

function VanillaLines.tick(now)
  if now - last_poll < POLL_MS then return end
  last_poll = now
  if not ctx.link:is_connected() or not ctx.roster:active() or not ctx.link.state.tracked("vanilla_dialogue") then
    if polling then ctx.game.forget_dialogue_lines() end
    polling = false
    return
  end
  polling = true
  ctx.game.dialogue_lines(on_line)
end

return VanillaLines
