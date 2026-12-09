-- SPDX-License-Identifier: MIT
-- Game session ids: "<prefix><hex>", letters and digits only (safe in file names), different for every load.
-- The caller passes the numbers that make the id unique (a clock, a random number, a counter).

local Session = {}

local function hex(n)
  return string.format("%x", math.floor(math.abs(tonumber(n) or 0)) % 0x100000000)
end

function Session.new_id(prefix, ...)
  assert(type(prefix) == "string" and prefix:match("^[%w]+$"), "session prefix: letters and digits")
  local parts = { prefix }
  for i = 1, select("#", ...) do parts[#parts + 1] = hex((select(i, ...))) end
  return table.concat(parts)
end

--- True when an id can be used as a game session (and so in a file name).
function Session.valid(id)
  return type(id) == "string" and id:match("^[%w]+$") ~= nil
end

return Session
