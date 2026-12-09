-- SPDX-License-Identifier: MIT
-- hello_ULANA.capabilities, merged from the declarations of the installed features: lists are joined, tables
-- are merged, any other value is taken as given. Nothing else lists capabilities.

local Capabilities = {}

local function is_list(t)
  return type(t) == "table" and (#t > 0 or next(t) == nil)
end

function Capabilities.merge(parts)
  local out = {}
  for _, part in ipairs(parts) do
    for k, v in pairs(part or {}) do
      local cur = out[k]
      if type(v) == "table" and is_list(v) and (cur == nil or is_list(cur)) then
        cur = cur or {}
        for _, x in ipairs(v) do cur[#cur + 1] = x end
        out[k] = cur
      elseif type(v) == "table" and type(cur) == "table" then
        for kk, vv in pairs(v) do cur[kk] = vv end
      elseif type(v) == "table" then
        local copy = {}
        for kk, vv in pairs(v) do copy[kk] = vv end
        out[k] = copy
      else
        out[k] = v
      end
    end
  end
  return out
end

return Capabilities
