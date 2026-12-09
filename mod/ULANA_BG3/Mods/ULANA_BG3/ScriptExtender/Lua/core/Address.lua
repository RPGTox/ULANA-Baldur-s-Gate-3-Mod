-- SPDX-License-Identifier: MIT
-- The `who` rule: a character is addressed by its unique id when it has one, otherwise by its name. Incoming
-- references may be either, compared without case.

local Address = {}

--- The address of a character's facts ({unique_id?, name}).
function Address.of(f)
  if type(f) ~= "table" then return nil end
  if type(f.unique_id) == "string" and f.unique_id ~= "" then return f.unique_id end
  return f.name
end

--- The form addresses are compared in.
function Address.key(who)
  if type(who) ~= "string" then return nil end
  local k = who:gsub("^%s+", ""):gsub("%s+$", ""):lower()
  if k == "" then return nil end
  return k
end

--- True when an incoming reference names these facts (by unique id or by name).
function Address.matches(who, f)
  local k = Address.key(who)
  if not k or type(f) ~= "table" then return false end
  return k == Address.key(f.unique_id) or k == Address.key(f.name)
end

return Address
