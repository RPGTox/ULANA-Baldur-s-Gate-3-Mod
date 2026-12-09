-- SPDX-License-Identifier: MIT
-- Character facts as the protocol carries them, built from what the game reports: names made safe, gender and
-- trust kept to their allowed values, empty fields left out.

local Facts = {}

Facts.GENDERS = { male = true, female = true, other = true }
Facts.TRUST = { stranger = true, acquaintance = true, friend = true, close_friend = true, lover = true, enemy = true }
Facts.NAME_MAX = 100   -- characters (code points)

-- UTF-8 by hand: the Script Extender's Lua has no utf8 library.
local CHAR = "[\0-\127\194-\244][\128-\191]*"

--- True when `ch` (one match of CHAR) is a whole, well-formed UTF-8 character.
local function whole_char(ch)
  local b, n = ch:byte(1), #ch
  if b < 0x80 then return n == 1 end
  if b < 0xE0 then return n == 2 end
  if b < 0xF0 then return n == 3 end
  return n == 4
end

--- The number of characters in a UTF-8 string, or nil when it is not valid UTF-8.
local function utf8_len(s)
  local n, bytes = 0, 0
  for ch in s:gmatch(CHAR) do
    if not whole_char(ch) then return nil end
    n, bytes = n + 1, bytes + #ch
  end
  if bytes ~= #s then return nil end      -- stray continuation or invalid lead bytes
  return n
end

-- The first `max` characters of a UTF-8 string, cut between characters; bytes that are not UTF-8 are dropped.
local function utf8_prefix(s, max)
  local out, n = {}, 0
  for ch in s:gmatch(CHAR) do
    if whole_char(ch) then
      n = n + 1
      if n > max then break end
      out[#out + 1] = ch
    end
  end
  return table.concat(out)
end

--- A protocol-safe display name, or nil: no markup, no \ / : * ? " < > | nor control characters, single spaces,
--- at most 100 characters.
function Facts.clean_name(s)
  if type(s) ~= "string" then return nil end
  s = s:gsub("<[^>]*>", "")                 -- markup some translated strings carry
  s = s:gsub("%c", " ")                     -- control characters (line breaks, tabs) part words
  s = s:gsub('[\\/:*?"<>|]', "")
  s = s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  s = utf8_prefix(s, Facts.NAME_MAX)
  s = s:gsub(" $", "")
  if s == "" then return nil end
  return s
end

--- True when the protocol accepts this name.
function Facts.valid_name(s)
  if type(s) ~= "string" or s == "" or s:find('[\\/:*?"<>|%c]') then return false end
  local n = utf8_len(s)
  return n ~= nil and n <= Facts.NAME_MAX
end

local function str(v)
  if type(v) == "string" and v ~= "" then return v end
  return nil
end

--- Character facts from a table of game values. name falls back to `fallback_name` ("Stranger" by default).
--- Fields: name, gender, unique_id, template_id, race, voice_hint, is_player, distance_m, trust,
--- context (a list of context blocks { key, text, priority?, ttl? }).
function Facts.new(t, fallback_name)
  local f = {}
  f.name = Facts.clean_name(t.name) or Facts.clean_name(fallback_name) or "Stranger"
  local g = type(t.gender) == "string" and t.gender:lower() or nil
  f.gender = Facts.GENDERS[g] and g or "other"
  f.unique_id = str(t.unique_id)
  f.template_id = str(t.template_id)
  f.race = Facts.clean_name(t.race)
  f.voice_hint = str(t.voice_hint)
  if t.is_player ~= nil then f.is_player = t.is_player == true end
  if type(t.distance_m) == "number" and t.distance_m >= 0 then f.distance_m = math.floor(t.distance_m * 10 + 0.5) / 10 end
  if Facts.TRUST[t.trust] then f.trust = t.trust end
  if type(t.context) == "table" and #t.context > 0 then f.context = t.context end
  return f
end

--- A copy holding only the protocol's fields (for a message).
function Facts.wire(f)
  local out = {}
  for _, k in ipairs({ "name", "gender", "unique_id", "template_id", "race", "voice_hint",
                       "is_player", "distance_m", "trust", "context" }) do
    if f[k] ~= nil then out[k] = f[k] end
  end
  return out
end

--- What makes an update worth sending again (distances change all the time and are left out): the facts and
--- the context blocks (keys and texts).
function Facts.signature(list)
  local parts = {}
  for _, c in ipairs(list) do
    local blocks = {}
    for _, b in ipairs(c.context or {}) do blocks[#blocks + 1] = tostring(b.key) .. "=" .. tostring(b.text) end
    parts[#parts + 1] = table.concat({ c.unique_id or "", c.name, c.gender, c.race or "", tostring(c.is_player),
      c.trust or "", table.concat(blocks, ";") }, "|")
  end
  table.sort(parts)
  return table.concat(parts, "\n")
end

return Facts
