-- SPDX-License-Identifier: MIT
-- The game port: the only way the generic features reach Baldur's Gate 3. Characters are Osiris GUID strings.
-- Game lifecycle (Script Extender events -> generic events):
--   plugin ready      the server script loads
--   session start     Ext.Events.SessionLoaded (a save loaded, a new game)
--   before load       GameStateChanged -> UnloadSession (the same callback as the main menu)
--   save              GameStateChanged from Save
--   main menu         GameStateChanged -> UnloadSession
--   game closing      GameStateChanged -> Exit / Disconnect, Ext.Events.Shutdown
--   paused / resumed  GameStateChanged -> Paused / -> Running

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Geometry = Use("core/Geometry.lua")
local Platform = Use("game/Platform.lua")
local Osiris = Use("game/Osiris.lua")
local Guid = Use("game/Guid.lua")
local Characters = Use("game/Characters.lua")
local Signals = Use("game/Signals.lua")
local Blockers = Use("game/Blockers.lua")
local Dialogues = Use("game/Dialogues.lua")
local Net = Use("game/Net.lua")
local Regions = Use("game/Regions.lua")

local Game = {}

local NOTICE_REPEAT_MS = 4000
local SPELL_CONTAINER = "ULANA_Menu"

local paused = false
local pause_fns = {}
local last_notice = {}     -- text -> time shown

Game.now = Platform.now

---------------------------------------------------------------------------------------------------------------
-- Characters
---------------------------------------------------------------------------------------------------------------

Game.host = Characters.host
Game.party = Characters.party
Game.facts_of = Characters.facts_of
Game.address = Characters.address
Game.name = Characters.name
Game.label = Characters.label
Game.is_character = Characters.is_character
Game.is_dead = Characters.is_dead
Game.is_downed = Characters.is_downed
Game.in_combat = Characters.in_combat
Game.in_party = Characters.in_party
Game.same = Guid.same

-- The kinds of character context the game can tell (capabilities.context.characters), with what reads them.
Game.CHARACTER_CONTEXT = {
  { key = "equipment", description = "The weapons the character wields and the armour and jewellery they wear.",
    read = Characters.equipment },
}

--- The text of one kind of context about a character ("" when there is nothing to tell), or nil for an unknown
--- kind.
function Game.character_context(actor, key)
  for _, k in ipairs(Game.CHARACTER_CONTEXT) do
    if k.key == key then return k.read(actor) or "" end
  end
  return nil
end

-- The kinds of world context the game can tell (capabilities.context.world: location, time, weather), with what
-- reads them. Baldur's Gate 3 has no game clock and no weather to read: only the location is told.
Game.WORLD_CONTEXT = {
  { key = "location", description = "The region of Faerûn the party is in, as players know it.",
    read = Regions.location },
}

--- The text of one kind of world context ("" when there is nothing to tell), or nil for an unknown kind.
function Game.world_context(key)
  for _, k in ipairs(Game.WORLD_CONTEXT) do
    if k.key == key then return k.read() or "" end
  end
  return nil
end

--- The party members other than the controlled character.
function Game.followers()
  local host = Characters.host()
  local out = {}
  for _, g in ipairs(Characters.party()) do
    if not Guid.same(g, host) then out[#out + 1] = g end
  end
  return out
end

--- What identifies a character for the roster: { unique_id, name } (cheaper than its full facts).
function Game.ref(actor)
  if not actor then return nil end
  return { unique_id = Characters.address(actor), name = Characters.name(actor) }
end

--- A character from an address (unique id or name), or nil. extra: more characters to look among by name.
function Game.find(who, extra)
  return Characters.resolve(who, extra)
end

--- True when the character is still in the loaded world.
function Game.is_loaded(actor)
  return Characters.position(actor) ~= nil or Characters.entity(actor) ~= nil
end

--- True when the character can take part in a conversation.
function Game.can_talk(actor)
  return Characters.is_character(actor) and not Characters.is_dead(actor) and not Characters.is_downed(actor)
end

function Game.distance_m(a, b)
  return Characters.distance(a, b)
end

--- World position { x, y, z } (meters, Y up), or nil.
function Game.position(actor)
  local x, y, z = Characters.position(actor)
  if not x then return nil end
  return { x = x, y = y, z = z }
end

--- The character's frame (a quaternion, local +Z forward), or nil.
function Game.facing(actor)
  return Characters.rotation(actor)
end

--- The game camera: { pos = {x,y,z}, frame } while the client reports it, else nil. The frame is the camera's
--- horizontal facing: the line from the camera to the controlled character (the camera looks at it).
function Game.camera()
  local c = Net.camera(Platform.now())
  if not c then return nil end
  local host = Characters.host()
  if not host then return nil end
  local hx, _, hz = Characters.position(host)
  if not hx then return nil end
  local frame = Geometry.yaw_towards(hx - c.x, hz - c.z)
  if not frame then return nil end
  return { pos = c, frame = frame }
end

---------------------------------------------------------------------------------------------------------------
-- Player input and UI
---------------------------------------------------------------------------------------------------------------

--- The character under the mouse cursor (not the controlled one), or nil.
function Game.target()
  local h = Net.hovered()
  if h and Characters.is_character(h) and not Guid.same(h, Characters.host()) then return h end
  return nil
end

--- The character under the mouse cursor, whoever it is (the player's command target), or nil.
function Game.hovered()
  return Net.hovered()
end

Game.input_blockers = Blockers.list
Game.subscribe_input_blockers = Blockers.subscribe

function Game.is_paused()
  return paused
end

--- fn(paused) when the game's time stops or goes on.
function Game.subscribe_pause(fn)
  pause_fns[#pause_fns + 1] = fn
end

local function set_paused(on)
  if on == paused then return end
  paused = on
  for _, fn in ipairs(pause_fns) do Util.try("pause listener", fn, paused) end
end

--- A short message to the player (the game's own notification). The same text is not repeated within seconds.
function Game.notify(text)
  if type(text) ~= "string" or text == "" then return end
  local now = Platform.now()
  if last_notice[text] and now - last_notice[text] < NOTICE_REPEAT_MS then return end
  last_notice[text] = now
  Log.info("notice: " .. text)
  local host = Guid.valid(Osiris.call("GetHostCharacter"))
  if host then Osiris.run("ShowNotification", host, text) end
end

--- Gives (on) or takes away the ULANA spell container for every party member. False while there is no party.
function Game.give_entry_points(on)
  local party = Characters.party()
  if #party == 0 then return false end
  for _, g in ipairs(party) do
    local has = Osiris.call("HasSpell", g, SPELL_CONTAINER) == 1
    -- AddSpell(Character, Spell, ShowNotification, AddContainerSpells); RemoveSpell(Character, Spell, RemoveContainerSpells)
    if on and not has then Osiris.run("AddSpell", g, SPELL_CONTAINER, 0, 1)
    elseif not on and has then Osiris.run("RemoveSpell", g, SPELL_CONTAINER, 1) end
  end
  return true
end

--- Turns `actor` to face `target` (not in combat, never the controlled character). True when it was turned.
function Game.face(actor, target)
  if not actor or not target or Guid.same(actor, target) then return false end
  if not Characters.is_character(actor) or Characters.is_dead(actor) then return false end
  if Characters.in_combat(actor) or Guid.same(actor, Characters.host()) then return false end
  Osiris.run("SteerTo", actor, target, 0)
  Osiris.run("LookAtEntity", actor, target, 4.0)
  return true
end

---------------------------------------------------------------------------------------------------------------
-- What happens in the game
---------------------------------------------------------------------------------------------------------------

--- fn(event) for a game signal: death, downed, hit, spell, item, combat.
Game.on = Signals.on

--- Calls fn({speaker, listener?, text}) for every line said in the game's own dialogues since the last call.
Game.dialogue_lines = Dialogues.poll

--- Forgets which dialogue lines were already seen (reading starts afresh at the next call).
Game.forget_dialogue_lines = Dialogues.reset

---------------------------------------------------------------------------------------------------------------
-- Lifecycle and tick
---------------------------------------------------------------------------------------------------------------

--- Forgets everything of the last game session.
function Game.reset()
  Characters.reset()
  Signals.reset()
  Blockers.reset()
  Dialogues.reset()
  Net.reset()
  set_paused(false)
end

--- handlers: session_start(), unload(), saved(), closing(), running(). Each is guarded.
function Game.subscribe_lifecycle(h)
  local function call(name, ...)
    if h[name] then Util.try("lifecycle " .. name, h[name], ...) end
  end
  Ext.Events.SessionLoaded:Subscribe(function() call("session_start") end)
  Ext.Events.GameStateChanged:Subscribe(function(e)
    local from, to = tostring(e.FromState), tostring(e.ToState)
    Log.info("server state " .. from .. " -> " .. to)
    if to == "UnloadSession" then
      set_paused(false)
      call("unload")
    elseif to == "Exit" or to == "Disconnect" then
      call("closing")
    elseif from == "Save" then
      call("saved")
    end
    if to == "Running" then
      set_paused(false)
      Blockers.set("loading", "loading", false)
      call("running")
    elseif to == "Paused" then
      set_paused(true)
    elseif to == "LoadLevel" or to == "LoadSession" or to == "Sync" then
      Blockers.set("loading", "loading", true)
    end
  end)
  if Ext.Events.Shutdown then
    Ext.Events.Shutdown:Subscribe(function() call("closing") end)
  end
end

--- fn() on every server tick.
function Game.subscribe_tick(fn)
  Ext.Events.Tick:Subscribe(function() Util.try("tick", fn) end)
end

--- The game's own periodic work (signals waiting for their other half).
function Game.tick(now)
  Signals.tick(now)
end

return Game
