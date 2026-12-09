-- SPDX-License-Identifier: MIT
-- What happens to characters, from Osiris events, as plain signals for the features:
--   death   { victim, killer? }     the killer is the character behind the blow (the owner of a summon or trap)
--   downed  { victim, attacker? }   knocked unconscious, with the last character who struck them
--   hit     { target, by?, by_name?, weapon? } damage taken; by is a character, by_name an object's name (a
--                                   trap), never a weapon's: weapon is true for a weapon nobody is known to wield.
--                                   What a character struck with is never told (their equipment is context).
--   spell   { caster, name, target? } a real spell (not a weapon attack, an action or one of the mod's spells)
--   item    { from, to, name }      an item passed from one character's inventory to another's
--   combat  {}                      someone entered or left combat: the combat state is worth checking now
-- Osiris sends related events in no fixed order ("Died" before "KilledBy", "DownedChanged" before the blow's
-- "AttackedBy"); the signals wait briefly for the missing half.

local Util = Use("core/Util.lua")
local Facts = Use("core/Facts.lua")
local Platform = Use("game/Platform.lua")
local Osiris = Use("game/Osiris.lua")
local Guid = Use("game/Guid.lua")
local Characters = Use("game/Characters.lua")

local Signals = {}

local DEATH_WAIT_MS = 400       -- Died without KilledBy: wait this long for the killer
local DEATH_MEMORY_MS = 10000
local DOWNED_WAIT_MS = 400      -- DownedChanged without a recent attacker: wait this long for AttackedBy
local ATTACKER_MS = 5000        -- the last attacker of a character is remembered this long
local SPELL_TARGET_MS = 3000    -- UsingSpellOnTarget is remembered this long for CastedSpell
local GIVE_MS = 2000            -- RemovedFrom then AddedTo within this time: the item was given

local subscribers = {}          -- signal -> { fn, ... }
local killers = {}              -- uuid -> { killer, t }
local deaths_pending = {}       -- uuid -> { guid, t }
local deaths_done = {}          -- uuid -> time handled
local attackers = {}            -- uuid -> { by, t }
local downed_pending = {}       -- uuid -> { guid, t }
local spell_targets = {}        -- caster uuid -> { spell, target, t }
local removed_from = {}         -- item uuid -> { holder, t }

local now = Platform.now

--- fn(event) for every signal of this name, in the order subscribed.
function Signals.on(name, fn)
  local list = subscribers[name]
  if not list then list = {}; subscribers[name] = list end
  list[#list + 1] = fn
end

local function emit(name, event)
  for _, fn in ipairs(subscribers[name] or {}) do Util.try("signal " .. name, fn, event) end
end

function Signals.reset()
  killers, deaths_pending, deaths_done, attackers, downed_pending = {}, {}, {}, {}, {}
  spell_targets, removed_from = {}, {}
end

-- The character behind a blow: the owner (of a summon, a trap, a projectile) when it is a character.
local function doer(owner, attacker)
  local k = Guid.valid(owner)
  if k and Characters.is_character(k) then return k end
  return Guid.valid(attacker)
end

---------------------------------------------------------------------------------------------------------------
-- Death and downed
---------------------------------------------------------------------------------------------------------------

local function killer_of(u)
  local k = killers[u]
  if k and now() - k.t < DEATH_MEMORY_MS then return k.killer end
  return nil
end

local function handle_death(guid)
  local u = Guid.uuid(guid)
  if not u then return end
  local t = now()
  if deaths_done[u] and t - deaths_done[u] < DEATH_MEMORY_MS then return end
  deaths_done[u] = t
  deaths_pending[u] = nil
  downed_pending[u] = nil
  local killer = killer_of(u)
  if killer and Guid.same(killer, guid) then killer = nil end
  emit("death", { victim = Characters.canonical(guid) or guid, killer = killer and Characters.canonical(killer) })
end

-- KilledBy(Defender, AttackOwner, Attacker, StoryActionID)
Osiris.listen("KilledBy", 4, function(defender, owner, attacker)
  local u = Guid.uuid(defender)
  if not u then return end
  local k = doer(owner, attacker)
  if k then killers[u] = { killer = k, t = now() } end
  if deaths_pending[u] then handle_death(defender) end
end)

Osiris.listen("Died", 1, function(character)
  local u = Guid.uuid(character)
  if not u then return end
  if killer_of(u) then
    handle_death(character)
  else
    deaths_pending[u] = { guid = character, t = now() }
  end
end)

local function attacker_of(u)
  local a = attackers[u]
  if a and now() - a.t < ATTACKER_MS then return a.by end
  return nil
end

local function handle_downed(guid)
  local u = Guid.uuid(guid)
  if not u then return end
  downed_pending[u] = nil
  local by = attacker_of(u)
  if by and Guid.same(by, guid) then by = nil end
  emit("downed", { victim = Characters.canonical(guid) or guid, attacker = by and Characters.canonical(by) })
end

Osiris.listen("DownedChanged", 2, function(character, is_downed)
  if is_downed ~= 1 then return end
  local u = Guid.uuid(character)
  if not u then return end
  if attacker_of(u) then
    handle_downed(character)
  else
    downed_pending[u] = { guid = character, t = now() }
  end
end)

---------------------------------------------------------------------------------------------------------------
-- Hits and combat
---------------------------------------------------------------------------------------------------------------

-- AttackedBy(Defender, AttackerOwner, Attacker, DamageType, DamageAmount, DamageCause, StoryActionID)
Osiris.listen("AttackedBy", 7, function(defender, owner, attacker, _, amount)
  if not Characters.is_character(defender) then return end
  local u = Guid.uuid(defender)
  if not u then return end
  local by = doer(owner, attacker)
  local by_char = by and Characters.is_character(by) and by or nil
  if by_char then
    attackers[u] = { by = by_char, t = now() }
    if downed_pending[u] then handle_downed(downed_pending[u].guid) end
  end
  if (tonumber(amount) or 0) <= 0 then return end
  -- An object that is not a character is named (a trap, a barrel), unless it is a weapon or other equipment
  -- (a thrown weapon): the event never says what a character was struck with.
  local by_name, weapon = nil, nil
  if not by_char and by then
    if Characters.is_equipable(by) then weapon = true else by_name = Characters.display_name(by) end
  end
  emit("hit", { target = Characters.canonical(defender) or defender, by = by_char and Characters.canonical(by_char),
                by_name = by_name, weapon = weapon })
end)

Osiris.listen("EnteredCombat", 2, function() emit("combat", {}) end)
Osiris.listen("LeftCombat", 2, function() emit("combat", {}) end)
Osiris.listen("CombatEnded", 1, function() emit("combat", {}) end)

---------------------------------------------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------------------------------------------

-- A real spell's display name ("Bless"), or nil for weapon attacks, actions and the mod's own spells.
local function spell_name(spell)
  if type(spell) ~= "string" or spell:sub(1, 6) == "ULANA_" then return nil end
  local stat = Util.quiet(Ext.Stats.Get, spell)
  if not stat then return nil end
  local flags = Util.quiet(function() return stat.SpellFlags end)
  local is_spell = false
  if type(flags) == "string" then
    is_spell = flags:find("IsSpell", 1, true) ~= nil
  elseif flags ~= nil then
    Util.quiet(function()
      for _, f in pairs(flags) do if f == "IsSpell" then is_spell = true end end
    end)
  end
  if not is_spell then return nil end
  local handle = Util.quiet(function() return stat.DisplayName end)
  local name = type(handle) == "string" and Util.quiet(Ext.Loca.GetTranslatedString, handle) or nil
  return Facts.clean_name(name)
end

-- UsingSpellOnTarget(Caster, Target, Spell, SpellType, SpellElement, StoryActionID): remembered for CastedSpell.
Osiris.listen("UsingSpellOnTarget", 6, function(caster, target, spell)
  local u = Guid.uuid(caster)
  if u then spell_targets[u] = { spell = spell, target = target, t = now() } end
end)

-- CastedSpell(Caster, Spell, SpellType, SpellElement, StoryActionID)
Osiris.listen("CastedSpell", 5, function(caster, spell)
  if not subscribers.spell then return end
  local name = spell_name(spell)
  if not name then return end
  local u = Guid.uuid(caster)
  local t = u and spell_targets[u]
  local target = nil
  if t and t.spell == spell and now() - t.t < SPELL_TARGET_MS and Guid.valid(t.target)
     and not Guid.same(t.target, caster) and Characters.is_character(t.target) then
    target = Characters.canonical(t.target)
  end
  emit("spell", { caster = Characters.canonical(caster) or caster, name = name, target = target })
end)

---------------------------------------------------------------------------------------------------------------
-- Items given
---------------------------------------------------------------------------------------------------------------

-- RemovedFrom(Object, InventoryHolder)
Osiris.listen("RemovedFrom", 2, function(item, holder)
  local u = Guid.uuid(item)
  if u and Guid.valid(holder) then removed_from[u] = { holder = holder, t = now() } end
end)

-- AddedTo(Object, InventoryHolder, AddType)
Osiris.listen("AddedTo", 3, function(item, holder)
  local u = Guid.uuid(item)
  local r = u and removed_from[u]
  if not r then return end
  removed_from[u] = nil
  if now() - r.t > GIVE_MS or not subscribers.item then return end
  local from, to = r.holder, holder
  if Guid.same(from, to) or not Characters.is_character(from) or not Characters.is_character(to) then return end
  local name = Characters.display_name(item)
  if not name then return end
  emit("item", { from = Characters.canonical(from) or from, to = Characters.canonical(to) or to, name = name })
end)

---------------------------------------------------------------------------------------------------------------

--- Completes the signals that waited for their other half, and forgets old memories.
function Signals.tick(t)
  for _, p in pairs(deaths_pending) do
    if t - p.t >= DEATH_WAIT_MS then handle_death(p.guid) end
  end
  for u, d in pairs(deaths_done) do
    if t - d > DEATH_MEMORY_MS then deaths_done[u] = nil end
  end
  for u, k in pairs(killers) do
    if t - k.t > DEATH_MEMORY_MS then killers[u] = nil end
  end
  for _, p in pairs(downed_pending) do
    if t - p.t >= DOWNED_WAIT_MS then handle_downed(p.guid) end
  end
  for u, a in pairs(attackers) do
    if t - a.t > ATTACKER_MS then attackers[u] = nil end
  end
  for u, r in pairs(removed_from) do
    if t - r.t > GIVE_MS then removed_from[u] = nil end
  end
  for u, s in pairs(spell_targets) do
    if t - s.t > SPELL_TARGET_MS then spell_targets[u] = nil end
  end
end

return Signals
