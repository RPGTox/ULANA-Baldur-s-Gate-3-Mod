-- SPDX-License-Identifier: MIT
-- Characters in Baldur's Gate 3: the controlled character, the party, names, gender, race, approval, hostility,
-- equipment, positions, and turning ULANA's addresses (unique ids or names) back into game characters. A
-- character is a GUID string; its unique id is the canonical Osiris form "<template name>_<uuid>".

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Facts = Use("core/Facts.lua")
local Osiris = Use("game/Osiris.lua")
local Guid = Use("game/Guid.lua")

local Characters = {}

local cache = {}       -- uuid -> { name, gender, race }
local known = {}       -- address / name (lower case) / uuid -> guid, for every character the mod has described
local canon = {}       -- uuid -> the fullest GUID string seen ("S_Player_Astarion_<uuid>" beats "<uuid>")

function Characters.reset()
  cache, known, canon = {}, {}, {}
end

--- One GUID string per character: the Osiris form with its name prefix, so the same character always gets the
--- same unique id. nil for nil, "" and the NULL object.
function Characters.canonical(g)
  g = Guid.valid(g)
  if not g then return nil end
  local u = Guid.uuid(g)
  local c = canon[u]
  if c == nil and #g == #u then
    -- A bare UUID (the cursor, entities) before any Osiris call named it: Osiris writes "<template name>_<uuid>",
    -- so build that form now, or the same character gets two unique ids.
    local name = Util.quiet(function()
      local e = Ext.Entity.Get(u)
      return e and e.ServerCharacter and e.ServerCharacter.Template and e.ServerCharacter.Template.Name
    end)
    if type(name) == "string" and name ~= "" then
      c = name .. "_" .. u
      canon[u] = c
      Log.info("unique id of " .. u .. ": " .. c .. " (from its template)")
      return c
    end
  end
  if c == nil or #g > #c then
    canon[u] = g
    return g
  end
  return c
end

--- The character the player controls now, or nil while there is none (menus, loading).
function Characters.host()
  return Characters.canonical(Osiris.call("GetHostCharacter"))
end

--- Player-controlled party members (DB_Players).
function Characters.party()
  local out = {}
  for _, row in ipairs(Osiris.rows("DB_Players", nil)) do
    local g = Characters.canonical(type(row) == "table" and row[1] or row)
    if g then out[#out + 1] = g end
  end
  return out
end

function Characters.in_party(guid)
  for _, g in ipairs(Characters.party()) do
    if Guid.same(g, guid) then return true end
  end
  return false
end

function Characters.is_character(guid)
  return guid ~= nil and Osiris.call("IsCharacter", guid) == 1
end

function Characters.is_dead(guid)
  return Osiris.call("IsDead", guid) == 1
end

function Characters.is_downed(guid)
  -- Osiris has no "is downed" query; the DOWNED status is what the game applies.
  return Osiris.call("HasActiveStatus", guid, "DOWNED") == 1
end

function Characters.in_combat(guid)
  return Osiris.call("IsInCombat", guid) == 1
end

function Characters.entity(guid)
  local u = Guid.uuid(guid)
  if not u then return nil end
  return Util.quiet(Ext.Entity.Get, u)
end

--- World position (meters, Y up) as x, y, z, or nil.
function Characters.position(guid)
  local x, y, z = Osiris.call("GetPosition", guid)
  if type(x) == "number" and type(y) == "number" and type(z) == "number" then return x, y, z end
  return nil
end

function Characters.distance(a, b)
  local d = Osiris.call("GetDistanceTo", a, b)
  if type(d) == "number" and d >= 0 then return d end
  local ax, ay, az = Characters.position(a)
  local bx, by, bz = Characters.position(b)
  if ax and bx then return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end
  return nil
end

--- The rotation of a character as a quaternion { x, y, z, w } (local +Z forward), or nil.
function Characters.rotation(guid)
  local e = Characters.entity(guid)
  if not e then return nil end
  local q = Util.quiet(function() return e.Transform.Transform.RotationQuat end)
  if q == nil then return nil end
  local qx, qy, qz, qw = Util.quiet(function() return q[1], q[2], q[3], q[4] end)
  if type(qx) ~= "number" or type(qw) ~= "number" then return nil end
  return { qx, qy, qz, qw }
end

local function translated(handle)
  if type(handle) ~= "string" or handle == "" then return nil end
  local s = Util.quiet(Ext.Loca.GetTranslatedString, handle)
  if type(s) == "string" and s ~= "" then return s end
  return nil
end

--- The translated display name of any object (an item, a character), or nil: never a name made from the GUID.
function Characters.display_name(guid)
  if not Guid.valid(guid) then return nil end
  return Facts.clean_name(translated(Osiris.call("GetDisplayName", guid)))
end

local function read_name(guid)
  local e = Characters.entity(guid)
  -- A name the player typed (the custom character).
  local name = Facts.clean_name(e and Util.quiet(function() return e.CustomName.Name end))
  if name then return name end
  -- The display name the player sees.
  name = Characters.display_name(guid)
  if name then return name end
  name = Facts.clean_name(e and Util.quiet(function() return e.DisplayName.NameKey:Get() end))
  if name then return name end
  return Facts.clean_name(Guid.name_part(guid)) or "Stranger"
end

local function read_gender(guid)
  local g = Osiris.call("GetGender", guid, 1)
  if type(g) == "string" then
    g = g:lower()
    if g == "male" or g == "female" then return g end
  end
  return "other"
end

-- "HalfElf" -> "Half-Elf", "WoodElf" -> "Wood Elf"
local function pretty_race(r)
  if type(r) ~= "string" or r == "" then return nil end
  r = r:gsub("_", " ")
  r = r:gsub("^Half(%u)", "Half-%1")
  r = r:gsub("(%l)(%u)", "%1 %2")
  return Facts.clean_name(r)
end

local function base(guid)
  local u = Guid.uuid(guid)
  local c = cache[u]
  if not c then
    c = { name = read_name(guid), gender = read_gender(guid), race = pretty_race(Osiris.call("GetRace", guid, 1)) }
    cache[u] = c
  end
  return c
end

function Characters.name(guid)
  if not Guid.valid(guid) then return nil end
  return base(guid).name
end

--- The address ULANA uses for a character: its unique id.
function Characters.address(guid)
  return Characters.canonical(guid) or guid
end

--- True when the character keeps an approval rating (the origin companions and a few others).
function Characters.has_approval(guid)
  local e = Characters.entity(guid)
  if e and Util.quiet(function() return e.ApprovalRatings end) ~= nil then return true end
  return #Osiris.rows("DB_Origins", guid) > 0
end

local function avatars()
  local out = {}
  for _, r in ipairs(Osiris.rows("DB_Avatars", nil)) do
    local g = type(r) == "table" and r[1] or nil
    if g then out[#out + 1] = g end
  end
  return out
end

--- True when the character is one of the players' avatars (DB_Avatars): approval is always about an avatar.
function Characters.is_avatar(guid)
  for _, g in ipairs(avatars()) do
    if Guid.same(g, guid) then return true end
  end
  return false
end

--- The character approval is about: the player's avatar, as the game's own scripts rate it, even while the
--- player controls another party member (the controlled character when it is an avatar, else the first one).
function Characters.avatar_of(player)
  local list = avatars()
  for _, g in ipairs(list) do
    if player and Guid.same(g, player) then return player end
  end
  return list[1] or player
end

function Characters.approval(owner, rated)
  local v = Osiris.call("GetApprovalRating", owner, rated)
  return type(v) == "number" and v or nil
end

--- True when the game counts the character as an enemy of `player` (the controlled character by default).
function Characters.is_enemy(guid, player)
  player = player or Characters.host()
  if not player or Guid.same(guid, player) then return false end
  return Osiris.call("IsEnemy", guid, player) == 1
end

--- The character's name, marked when it is an enemy of the controlled character: "Goblin (an enemy)".
function Characters.label(guid, fallback)
  local n = Characters.name(guid) or fallback
  if n and Characters.is_character(guid) and Characters.is_enemy(guid) then return n .. " (an enemy)" end
  return n
end

-- Approval (-100 .. 100) of the player's avatar -> trust.
Characters.TRUST_APPROVAL = { { max = -40, trust = "enemy" }, { max = 9, trust = "acquaintance" },
                              { max = 39, trust = "friend" }, { max = math.huge, trust = "close_friend" } }

--- How the character regards `player`, from the game's own relationship: "enemy" when hostile; for characters
--- with approval, their approval of the player's avatar; nil otherwise (ULANA keeps the trust it counts).
function Characters.trust(guid, player)
  if not player or Guid.same(guid, player) then return nil end
  if Characters.is_enemy(guid, player) then return "enemy" end
  if not Characters.is_avatar(player) or not Characters.has_approval(guid) then return nil end
  local a = Characters.approval(guid, player)
  if not a then return nil end
  for _, t in ipairs(Characters.TRUST_APPROVAL) do
    if a <= t.max then return t.trust end
  end
  return nil
end

-- Equipment slots worth telling (Osiris slot names), in the order they are told. Underwear, vanity slots,
-- wings, horns and instruments are left out.
Characters.WEAPON_SLOTS = { { "MeleeMainHand", "main hand" }, { "MeleeOffHand", "off hand" },
                            { "RangedMainHand", "ranged" }, { "RangedOffHand", "ranged off hand" } }
Characters.WORN_SLOTS = { "Breast", "Helmet", "Cloak", "Gloves", "Boots", "Amulet", "Ring", "Ring2" }

local function equipped(guid, slot)
  local item = Guid.valid(Osiris.call("GetEquippedItem", guid, slot))
  return item and Characters.display_name(item)
end

--- What the character has equipped, as one sentence for its context ("Wields Longsword (main hand), Longbow
--- (ranged). Wears Studded Leather Armour, Leather Boots."), or "" when nothing worth telling is equipped.
function Characters.equipment(guid)
  if not Guid.valid(guid) then return "" end
  local wields, wears = {}, {}
  for _, s in ipairs(Characters.WEAPON_SLOTS) do
    local n = equipped(guid, s[1])
    if n then wields[#wields + 1] = n .. " (" .. s[2] .. ")" end
  end
  for _, slot in ipairs(Characters.WORN_SLOTS) do
    local n = equipped(guid, slot)
    if n then wears[#wears + 1] = n end
  end
  local parts = {}
  if #wields > 0 then parts[#parts + 1] = "Wields " .. table.concat(wields, ", ") .. "." end
  if #wears > 0 then parts[#parts + 1] = "Wears " .. table.concat(wears, ", ") .. "." end
  return table.concat(parts, " ")
end

--- True when the object is a weapon or another item one can equip (never a character).
function Characters.is_equipable(guid)
  local e = Characters.entity(guid)
  if not e then return false end
  return Util.quiet(function() return e.Weapon ~= nil or e.Equipable ~= nil end) == true
end

--- The facts of one character. `player` (optional): the controlled character, for is_player, distance and trust.
function Characters.facts_of(guid, player)
  guid = Characters.canonical(guid) or guid
  local b = base(guid)
  local t = { name = b.name, gender = b.gender, unique_id = guid, race = b.race }
  if player and Guid.same(guid, player) then
    t.is_player = true
  else
    t.is_player = false
    if player then
      t.distance_m = Characters.distance(guid, player)
      t.trust = Characters.trust(guid, player)
    end
  end
  local f = Facts.new(t)
  known[guid:lower()] = guid
  known[f.name:lower()] = known[f.name:lower()] or guid
  local u = Guid.uuid(guid)
  if u then known[u] = guid end
  return f
end

--- A game character from ULANA's address (a unique id the mod sent, its UUID, or a name); nil when unknown.
--- extra: more characters to look among by name.
function Characters.resolve(who, extra)
  if type(who) ~= "string" or who == "" then return nil end
  local low = who:lower()
  local g = known[low]
  if g then return g end
  local u = Guid.uuid(who)
  if u and known[u] then return known[u] end
  if u then return Characters.canonical(who) end      -- a GUID string the mod did not describe yet
  -- A name: the controlled character, the party, then `extra`.
  local pool = {}
  local host = Characters.host()
  if host then pool[#pool + 1] = host end
  for _, p in ipairs(Characters.party()) do pool[#pool + 1] = p end
  for _, p in ipairs(extra or {}) do pool[#pool + 1] = p end
  for _, p in ipairs(pool) do
    local n = Characters.name(p)
    if n and n:lower() == low then return p end
  end
  return nil
end

return Characters
