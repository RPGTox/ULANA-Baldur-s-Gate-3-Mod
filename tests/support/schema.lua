-- SPDX-License-Identifier: MIT
-- A small JSON Schema (draft-07) validator for the keywords ULANA's protocol schemas use: type, const, enum,
-- required, properties, additionalProperties, items, minItems, maxItems, minLength, maxLength, pattern,
-- minimum, maximum, oneOf, not, $ref (local). Lua values as the JSON decoder makes them; `null_token` stands
-- for JSON null. An unsupported keyword or pattern is an error, never a silent pass.
--
--   local Schema = dofile("tests/support/schema.lua")
--   local s = Schema.load(dir, "positions", decode)   -- dir/positions.schema.json
--   local ok, err = Schema.validate(s, value, null_token)

local Schema = {}

local KNOWN = {
  ["$schema"] = true, ["$id"] = true, title = true, description = true, definitions = true, type = true,
  const = true, enum = true, required = true, properties = true, additionalProperties = true, items = true,
  minItems = true, maxItems = true, minLength = true, maxLength = true, pattern = true, minimum = true,
  maximum = true, oneOf = true, ["not"] = true, ["$ref"] = true,
}

-- The regular expressions the schemas use, as Lua checks.
local PATTERNS = {
  ['^[^\\\\/:*?"<>|\\u0000-\\u001f]+$'] = function(s) return s ~= "" and not s:find('[\\/:*?"<>|%z\1-\31]') end,
  ["^[A-Za-z_]+$"] = function(s) return s:match("^[A-Za-z_]+$") ~= nil end,
}
local CODES = { "done", "ignored:already_in", "ignored:not_in", "ignored:no_conversation", "ignored:speaker_not_in",
                "ignored:unknown_type", "ignored:old_session", "ignored:external_off", "refused:name_present",
                "refused:invalid_name", "refused:one_player", "refused:invalid", "refused:not_allowed" }
PATTERNS["^(done|ignored:(already_in|not_in|no_conversation|speaker_not_in|unknown_type|old_session|external_off)|refused:(name_present|invalid_name|one_player|invalid|not_allowed))$"] =
  function(s) for _, c in ipairs(CODES) do if s == c then return true end end return false end

function Schema.load(dir, name, decode)
  local f = assert(io.open(dir .. "/" .. name .. ".schema.json", "rb"), "no schema " .. name)
  local text = f:read("a")
  f:close()
  local s = decode(text)
  s.__root = s
  return s
end

local function is_array(v)
  if type(v) ~= "table" then return false end
  local n = 0
  for k in pairs(v) do
    if type(k) ~= "number" then return false end
    n = n + 1
  end
  return n == #v
end

local function json_type(v, null_token)
  if v == nil or v == null_token then return "null" end
  local t = type(v)
  if t == "boolean" then return "boolean" end
  if t == "string" then return "string" end
  if t == "number" then return math.type(v) == "integer" and "integer" or (v == math.floor(v) and "integer" or "number") end
  if t == "table" then
    if next(v) == nil then return "empty" end
    return is_array(v) and "array" or "object"
  end
  return t
end

local function type_ok(want, got)
  if got == "empty" then return want == "object" or want == "array" end
  if want == "number" then return got == "number" or got == "integer" end
  return want == got
end

local validate

local function resolve(root, ref)
  local path = ref:match("^#/(.*)$")
  assert(path, "only local $ref: " .. ref)
  local node = root
  for part in path:gmatch("[^/]+") do node = node[part] end
  assert(node, "unresolved $ref " .. ref)
  return node
end

validate = function(s, v, at, root, null_token)
  for k in pairs(s) do
    if k ~= "__root" and not KNOWN[k] then error("unsupported schema keyword " .. k .. " at " .. at) end
  end
  if s["$ref"] then return validate(resolve(root, s["$ref"]), v, at, root, null_token) end
  local jt = json_type(v, null_token)
  if s.type then
    local types = type(s.type) == "table" and s.type or { s.type }
    local ok = false
    for _, t in ipairs(types) do if type_ok(t, jt) then ok = true end end
    if not ok then return false, at .. ": " .. jt .. " is not " .. table.concat(types, "/") end
  end
  if s.const ~= nil and v ~= s.const then return false, at .. ": not " .. tostring(s.const) end
  if s.enum then
    local ok = false
    for _, e in ipairs(s.enum) do if e == v then ok = true end end
    if not ok then return false, at .. ": " .. tostring(v) .. " not in enum" end
  end
  if type(v) == "string" then
    local n = utf8.len(v) or #v
    if s.minLength and n < s.minLength then return false, at .. ": shorter than " .. s.minLength end
    if s.maxLength and n > s.maxLength then return false, at .. ": longer than " .. s.maxLength end
    if s.pattern then
      local check = PATTERNS[s.pattern]
      if not check then error("unsupported pattern " .. s.pattern) end
      if not check(v) then return false, at .. ": '" .. v .. "' does not match its pattern" end
    end
  end
  if type(v) == "number" then
    if s.minimum and v < s.minimum then return false, at .. ": below " .. s.minimum end
    if s.maximum and v > s.maximum then return false, at .. ": above " .. s.maximum end
  end
  if type(v) == "table" and (jt == "object" or jt == "empty") and (s.properties or s.required) then
    for _, r in ipairs(s.required or {}) do
      if v[r] == nil then return false, at .. ": " .. r .. " is required" end
    end
    for k, sub in pairs(s.properties or {}) do
      if v[k] ~= nil then
        local ok, err = validate(sub, v[k], at .. "." .. k, root, null_token)
        if not ok then return false, err end
      end
    end
    if s.additionalProperties ~= nil then
      for k, x in pairs(v) do
        if not (s.properties and s.properties[k]) then
          if s.additionalProperties == false then return false, at .. ": unexpected " .. tostring(k) end
          if type(s.additionalProperties) == "table" then
            local ok, err = validate(s.additionalProperties, x, at .. "." .. tostring(k), root, null_token)
            if not ok then return false, err end
          end
        end
      end
    end
  end
  if type(v) == "table" and (jt == "array" or jt == "empty") and (s.items or s.minItems or s.maxItems) then
    if s.minItems and #v < s.minItems then return false, at .. ": fewer than " .. s.minItems .. " items" end
    if s.maxItems and #v > s.maxItems then return false, at .. ": more than " .. s.maxItems .. " items" end
    if s.items then
      for i, x in ipairs(v) do
        local ok, err = validate(s.items, x, at .. "[" .. i .. "]", root, null_token)
        if not ok then return false, err end
      end
    end
  end
  if s.oneOf then
    local n = 0
    for _, sub in ipairs(s.oneOf) do
      if validate(sub, v, at, root, null_token) then n = n + 1 end
    end
    if n ~= 1 then return false, at .. ": matches " .. n .. " of oneOf" end
  end
  if s["not"] and validate(s["not"], v, at, root, null_token) then return false, at .. ": matches not" end
  return true
end

--- ok, error message.
function Schema.validate(s, v, null_token)
  return validate(s, v, "data", s.__root or s, null_token)
end

return Schema
