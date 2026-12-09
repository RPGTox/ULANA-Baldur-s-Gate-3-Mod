-- SPDX-License-Identifier: MIT
-- The one builder for each message the mod sends (the message's `data`), and the readers of the structured
-- messages it receives. Builders leave out empty optional fields and never invent any. hello_ULANA, heartbeat
-- and goodbye_ULANA are built by the SDK.

local Facts = Use("core/Facts.lua")

local Messages = {}

-- JSON null: Lua has no value for it (a nil field disappears). The game's encoder writes this token as null.
Messages.NULL = "__ulana_bg3_null_5e1c__"

local function text(s)
  if type(s) == "string" and s ~= "" then return s end
  return nil
end

local function wire_list(chars)
  local out = {}
  for i, f in ipairs(chars) do out[i] = Facts.wire(f) end
  return out
end

local function address_list(who)
  local out = {}
  for _, w in ipairs(who) do
    if text(w) then out[#out + 1] = w end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------
-- Game -> ULANA
---------------------------------------------------------------------------------------------------------------

--- Characters join the conversation. reason: a roleplay sentence, or nil for the player's own command.
function Messages.add_character(chars, reason)
  assert(type(chars) == "table" and #chars > 0, "add_character: characters expected")
  return { characters = wire_list(chars), reason = text(reason) }
end

--- Participants leave (addresses). reason: a roleplay sentence, or nil for the player's own command.
function Messages.remove_character(who, reason)
  local list = address_list(who)
  assert(#list > 0, "remove_character: addresses expected")
  return { who = list, reason = text(reason) }
end

function Messages.end_conversation(reason)
  return { reason = text(reason) }
end

function Messages.characters_update(chars)
  assert(type(chars) == "table" and #chars > 0, "characters_update: characters expected")
  return { characters = wire_list(chars) }
end

--- old: the previous player character's address; new: the new player character's facts.
function Messages.player_changed(old, new, near)
  local d = { old = text(old), new = Facts.wire(new) }
  if type(near) == "boolean" then d.near = near end
  return d
end

--- entries: { who, player = {x,y,z}, camera = {x,y,z}?, distance_m? }; reference: "player" or "camera".
function Messages.positions(entries, reference)
  local list = {}
  for _, e in ipairs(entries) do
    local o = { who = e.who, player = e.player }
    if e.camera then o.camera = e.camera end
    if type(e.distance_m) == "number" then o.distance_m = e.distance_m end
    list[#list + 1] = o
  end
  return { entries = list, reference = reference }
end

function Messages.set_spatial_reference(reference)
  assert(reference == "player" or reference == "camera", "set_spatial_reference: player or camera")
  return { reference = reference }
end

function Messages.input_state(allowed, reason)
  if allowed then return { allowed = true } end
  return { allowed = false, reason = text(reason) }
end

function Messages.game_paused(paused)
  return { paused = paused == true }
end

function Messages.game_saved(save_id, time)
  return { save_id = tostring(save_id), time = tonumber(time) }
end

--- A game event. kind: a declared kind; source/react: for events from other mods only.
function Messages.game_event(event_text, kind, source, react)
  assert(text(event_text), "game_event: text expected")
  local d = { text = event_text, kind = text(kind), source = text(source) }
  if type(react) == "boolean" then d.react = react end
  return d
end

--- A context block: key, text ("" removes the block), optional priority and ttl ("line" or "conversation").
function Messages.context_block(key, block_text, priority, ttl)
  assert(text(key), "context_block: key expected")
  local b = { key = key, text = type(block_text) == "string" and block_text or "" }
  if math.type(priority) == "integer" then b.priority = priority end
  if ttl == "line" or ttl == "conversation" then b.ttl = ttl end
  return b
end

--- Context blocks about a character (an address), or about the world when `who` is nil.
function Messages.context_update(who, blocks)
  return { character = text(who), blocks = blocks or {} }
end

--- The answer to get_target: an address, or nil for "no target" (written as null).
function Messages.target(who)
  return { who = text(who) or Messages.NULL }
end

function Messages.action_result(action, actor, success, reason)
  return { action = text(action) or "unknown", actor = text(actor) or "unknown", success = success == true,
           reason = text(reason) }
end

function Messages.vanilla_line(speaker, line, listener)
  assert(text(speaker) and text(line), "vanilla_line: speaker and text expected")
  return { speaker = speaker, text = line, listener = text(listener) }
end

---------------------------------------------------------------------------------------------------------------
-- ULANA -> game
---------------------------------------------------------------------------------------------------------------

--- result: { code, detail?, items = { {who, code, detail?} } }; done is true when any item (or the whole) is done.
function Messages.read_result(d)
  d = type(d) == "table" and d or {}
  local r = { code = tostring(d.code or ""), detail = text(d.detail), items = {} }
  for _, it in ipairs(type(d.items) == "table" and d.items or {}) do
    if type(it) == "table" then
      r.items[#r.items + 1] = { who = tostring(it.who or ""), code = tostring(it.code or ""), detail = text(it.detail) }
    end
  end
  r.done = r.code == "done"
  return r
end

--- action: { action, actor, target?, line? }, or nil when a required field is missing.
function Messages.read_action(d)
  d = type(d) == "table" and d or {}
  if not text(d.action) or not text(d.actor) then return nil end
  return { action = d.action, actor = d.actor, target = text(d.target), line = text(d.line) }
end

--- look_at: { actor, target }, or nil.
function Messages.read_look_at(d)
  d = type(d) == "table" and d or {}
  if not text(d.actor) or not text(d.target) then return nil end
  return { actor = d.actor, target = d.target }
end

--- notification: { severity, text }, or nil without a text.
function Messages.read_notification(d)
  d = type(d) == "table" and d or {}
  if not text(d.text) then return nil end
  local sev = d.severity
  if sev ~= "info" and sev ~= "warning" and sev ~= "error" then sev = "info" end
  return { severity = sev, text = d.text }
end

--- nearby_npcs settings: { npcs, interval_s, radius_m } with the protocol's defaults, or nil (reports off).
function Messages.read_nearby_npcs(v)
  if type(v) ~= "table" then return nil end
  return { npcs = tonumber(v.npcs) or 6, interval_s = tonumber(v.interval_s) or 30, radius_m = tonumber(v.radius_m) or 20 }
end

return Messages
