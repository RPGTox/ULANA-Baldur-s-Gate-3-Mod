-- SPDX-License-Identifier: MIT
-- The participants of the running conversation, as ULANA reports them (conversation_started, character_added,
-- character_removed, conversation_ended). Each participant is kept by the address ULANA gave; membership can be
-- checked by unique id or by name.

local Util = Use("core/Util.lua")
local Address = Use("core/Address.lua")

local Roster = {}
Roster.__index = Roster

--- opts.exclude(who) (optional): true for an address that is never a tracked participant (the player).
--- opts.identify(who) (optional): the one address of the character behind an address (ULANA may name a
--- participant by its name in one message and by its unique id in the next); unknown: nil.
function Roster.new(opts)
  local self = setmetatable({}, Roster)
  self.exclude = opts and opts.exclude or function() return false end
  self.identify = opts and opts.identify or function() return nil end
  self.running = false
  self.members = {}     -- key -> who
  self.order = {}       -- keys in the order they joined
  self.listeners = {}
  return self
end

--- fn() is called after the participants change.
function Roster:on_change(fn)
  self.listeners[#self.listeners + 1] = fn
end

function Roster:changed()
  for _, fn in ipairs(self.listeners) do Util.try("roster listener", fn) end
end

function Roster:active()
  return self.running
end

-- The address a participant is kept and named by: its identity (unique id) when the game knows it, else the
-- address ULANA gave.
function Roster:address(who)
  if type(who) ~= "string" then return nil end
  local ok, id = pcall(self.identify, who)
  if ok and type(id) == "string" and id ~= "" then return id end
  return who
end

function Roster:key(who)
  return Address.key(self:address(who))
end

--- Adds a participant by address. Returns true when it was not one yet.
function Roster:add(who)
  local k = self:key(who)
  if not k or self.members[k] or self.exclude(who) then return false end
  self.members[k] = self:address(who)
  self.order[#self.order + 1] = k
  return true
end

-- The key of a reference: an address, or facts ({unique_id?, name}) matched by id first, then name.
function Roster:key_of(ref)
  if type(ref) == "string" then
    local k = self:key(ref)
    return (k and self.members[k]) and k or nil
  end
  if type(ref) == "table" then
    for _, v in ipairs({ ref.unique_id or false, ref.name or false }) do
      local k = v and self:key(v)
      if k and self.members[k] then return k end
    end
  end
  return nil
end

--- Removes a participant (address or facts). Returns true when it was one.
function Roster:remove(ref)
  local k = self:key_of(ref)
  if not k then return false end
  self.members[k] = nil
  for i, x in ipairs(self.order) do
    if x == k then table.remove(self.order, i) break end
  end
  return true
end

function Roster:clear()
  self.running = false
  self.members, self.order = {}, {}
end

function Roster:has(ref)
  return self:key_of(ref) ~= nil
end

--- The address to name a participant by (its unique id when known), or nil.
function Roster:who_of(ref)
  local k = self:key_of(ref)
  return k and self.members[k] or nil
end

--- The participants' addresses (unique ids when known), in the order they joined.
function Roster:list()
  local out = {}
  for _, k in ipairs(self.order) do out[#out + 1] = self.members[k] end
  return out
end

function Roster:count()
  return #self.order
end

--- Applies one of ULANA's conversation messages. Returns true when it was one of them.
function Roster:apply(msg_type, data)
  data = type(data) == "table" and data or {}
  if msg_type == "conversation_started" then
    self.members, self.order = {}, {}
    self.running = true
    for _, who in ipairs(type(data.participants) == "table" and data.participants or {}) do
      if type(who) == "string" then self:add(who) end
    end
  elseif msg_type == "character_added" then
    self.running = true
    self:add(data.who)
  elseif msg_type == "character_removed" then
    self:remove(data.who)
  elseif msg_type == "conversation_ended" then
    self:clear()
  else
    return false
  end
  self:changed()
  return true
end

return Roster
