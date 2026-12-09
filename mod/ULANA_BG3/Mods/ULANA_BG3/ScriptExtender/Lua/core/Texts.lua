-- SPDX-License-Identifier: MIT
-- Every text the mod writes for people: the few messages the player sees when ULANA cannot say it (no request
-- was sent), the protocol's result texts (logged; ULANA shows the outcome of the player's commands itself), and
-- the roleplay sentences the characters are told (reasons and failed actions). Game terms are parameters.

local Texts = {}

-- Shown in game only when no request goes to ULANA, so ULANA cannot report it.
Texts.LOCAL = {
  not_running = "ULANA is not running.",
  no_target = "Point at a character first.",
  not_character = "That is not a character.",
  is_player = "You are already part of every conversation.",
  dead = "%s is dead.",
  none_close = "No %s close enough to join.",
}

-- The protocol's result codes, in words (for the log).
Texts.RESULT = {
  ["done"] = "Done.",
  ["ignored:already_in"] = "%s is already in the conversation.",
  ["ignored:not_in"] = "%s is not in the conversation.",
  ["ignored:no_conversation"] = "No conversation is running.",
  ["ignored:speaker_not_in"] = "%s is not in the conversation.",
  ["ignored:unknown_type"] = "ULANA does not know this message.",
  ["ignored:old_session"] = "The message belongs to an older game session.",
  ["ignored:external_off"] = "Events from other mods are turned off.",
  ["refused:name_present"] = "A character named %s is already here.",
  ["refused:invalid_name"] = "%s has a name ULANA cannot use.",
  ["refused:one_player"] = "ULANA needs exactly one player character.",
  ["refused:invalid"] = "ULANA could not understand the request.",
  ["refused:not_allowed"] = "%s cannot join this conversation.",
}

--- A local message, formatted with its parameters.
function Texts.say(id, ...)
  local fmt = Texts.LOCAL[id]
  assert(fmt, "unknown text " .. tostring(id))
  return string.format(fmt, ...)
end

--- A result code in words; `name` fills the character's place ("That character" without one).
function Texts.result(code, name, detail)
  local fmt = Texts.RESULT[code]
  if fmt then return (fmt:gsub("%%s", (tostring(name or "That character"):gsub("%%", "%%%%")))) end
  if type(detail) == "string" and detail ~= "" then return detail end
  return tostring(code)
end

-- Roleplay sentences: full sentences ending with a period, never technical words.
Texts.REASON = {
  killed_by = "%s was killed by %s.",
  died = "%s died.",
  downed_by = "%s was knocked unconscious by %s.",
  downed = "%s was knocked unconscious.",
  out_of_earshot = "%s is out of earshot.",
  left = "%s has left.",
  cannot = "%s cannot do that now.",
}

function Texts.reason(id, ...)
  local fmt = Texts.REASON[id]
  assert(fmt, "unknown reason " .. tostring(id))
  return string.format(fmt, ...)
end

return Texts
