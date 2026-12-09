-- SPDX-License-Identifier: MIT
-- What keeps the player from talking to ULANA in Baldur's Gate 3: one of the game's own dialogues (not a bark)
-- with a party member, character creation, and loading. Several can hold at once; the oldest gives the reason.
-- The Escape menu and the inventory screens are not detected. Also keeps which actor speaks at which index in
-- each dialogue (for the vanilla lines).

local Util = Use("core/Util.lua")
local Osiris = Use("game/Osiris.lua")
local Guid = Use("game/Guid.lua")
local Characters = Use("game/Characters.lua")

local Blockers = {}

local active = {}        -- key -> reason ("dialogue", "character_creation", "loading")
local order = {}         -- keys in the order they were set
local subscribers = {}   -- fn(reasons)
local dialogs = {}       -- instance -> { real, automated, actors = { uuid -> guid }, speakers = { index -> guid } }

--- The reasons that hold now, oldest first.
function Blockers.list()
  local out = {}
  for _, k in ipairs(order) do
    if active[k] then out[#out + 1] = active[k] end
  end
  return out
end

--- fn(reasons) after every change.
function Blockers.subscribe(fn)
  subscribers[#subscribers + 1] = fn
end

local function changed()
  local list = Blockers.list()
  for _, fn in ipairs(subscribers) do Util.try("input blockers", fn, list) end
end

--- Turns one blocker on or off. key identifies it ("dialogue:<instance>", "loading", ...).
function Blockers.set(key, reason, on)
  if on then
    if active[key] then return end
    active[key] = reason
    order[#order + 1] = key
  else
    if not active[key] then return end
    active[key] = nil
    for i, k in ipairs(order) do
      if k == key then table.remove(order, i) break end
    end
  end
  changed()
end

--- Forgets the dialogues (a new game session). Loading and character creation follow the game's own events.
function Blockers.reset()
  dialogs = {}
  local any = false
  for k in pairs(active) do
    if k:sub(1, 9) == "dialogue:" then active[k] = nil; any = true end
  end
  if any then
    local keep = {}
    for _, k in ipairs(order) do if active[k] then keep[#keep + 1] = k end end
    order = keep
    changed()
  end
end

---------------------------------------------------------------------------------------------------------------
-- The game's own dialogues
---------------------------------------------------------------------------------------------------------------

local function dialog(instance)
  local d = dialogs[instance]
  if not d then
    d = { real = false, automated = false, actors = {}, speakers = {} }
    dialogs[instance] = d
  end
  return d
end

--- True while one of the game's real (not automated) dialogues runs.
function Blockers.real_dialog_running()
  for _, d in pairs(dialogs) do
    if d.real and not d.automated then return true end
  end
  return false
end

--- The actor at a speaker index of a dialogue instance (Osiris DialogActorJoined), or nil.
function Blockers.dialog_speaker(instance, index)
  local d = instance ~= nil and dialogs[instance] or nil
  return d and d.speakers[index] or nil
end

local function actor_in_real_dialog(instance, actor)
  -- SpeakerGetDialog(Speaker, AllowAutomatedDialogs = 0): only when the actor is in a real dialogue (not a bark).
  if Osiris.call("SpeakerGetDialog", actor, 0) == nil then return end
  if Characters.in_party(actor) then Blockers.set("dialogue:" .. tostring(instance), "dialogue", true) end
end

Osiris.listen("AutomatedDialogStarted", 2, function(_, instance)
  dialog(instance).automated = true
end)

Osiris.listen("DialogStarted", 2, function(_, instance)
  local d = dialog(instance)
  if d.automated then return end
  d.real = true
  for _, actor in pairs(d.actors) do actor_in_real_dialog(instance, actor) end
end)

Osiris.listen("DialogActorJoined", 4, function(_, instance, actor, index)
  local d = dialog(instance)
  local u = Guid.uuid(actor)
  if u then d.actors[u] = actor end
  if type(index) == "number" and Guid.valid(actor) then d.speakers[index] = Characters.canonical(actor) end
  if d.real and not d.automated then actor_in_real_dialog(instance, actor) end
end)

local function dialog_over(instance)
  dialogs[instance] = nil
  Blockers.set("dialogue:" .. tostring(instance), "dialogue", false)
end

Osiris.listen("DialogEnded", 2, function(_, instance) dialog_over(instance) end)
Osiris.listen("AutomatedDialogEnded", 2, function(_, instance) dialogs[instance] = nil end)
Osiris.listen("DialogRequestFailed", 2, function(_, instance) dialog_over(instance) end)

---------------------------------------------------------------------------------------------------------------
-- Character creation
---------------------------------------------------------------------------------------------------------------

Osiris.listen("CharacterCreationStarted", 0, function()
  Blockers.set("character_creation", "character_creation", true)
end)

Osiris.listen("CharacterCreationFinished", 0, function()
  Blockers.set("character_creation", "character_creation", false)
end)

return Blockers
