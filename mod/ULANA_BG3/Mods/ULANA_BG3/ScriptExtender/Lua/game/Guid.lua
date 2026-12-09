-- SPDX-License-Identifier: MIT
-- Osiris GUID strings ("S_Player_Astarion_c7c13742-bacd-460a-8f65-f864fe41f255") and the UUID at their end.

local Guid = {}

local UUID_PATTERN = "(%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x)$"
local NULL_UUID = "00000000-0000-0000-0000-000000000000"

--- The UUID at the end of a GUID string, lower case; nil for anything else and for the NULL object.
function Guid.uuid(guid)
  if type(guid) ~= "string" then return nil end
  local u = guid:match(UUID_PATTERN)
  if not u then return nil end
  u = u:lower()
  if u == NULL_UUID then return nil end
  return u
end

--- True when two GUID strings name the same object (compares their UUIDs).
function Guid.same(a, b)
  if a == nil or b == nil then return false end
  local ua, ub = Guid.uuid(a), Guid.uuid(b)
  if ua and ub then return ua == ub end
  return a == b
end

--- A usable GUID string, or nil for nil, "" and the NULL object.
function Guid.valid(g)
  if type(g) ~= "string" or g == "" then return nil end
  if Guid.uuid(g) == nil then return nil end
  return g
end

--- "S_Player_Astarion_c7c1..." -> "Astarion"; the last part of the name before the UUID, or nil.
function Guid.name_part(guid)
  if type(guid) ~= "string" then return nil end
  local prefix = guid:gsub("_?%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$", "")
  return prefix:match("([^_]+)$")
end

return Guid
