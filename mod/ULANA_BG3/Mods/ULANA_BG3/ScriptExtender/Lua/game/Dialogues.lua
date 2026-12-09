-- SPDX-License-Identifier: MIT
-- The lines said in the game's own dialogues. Osiris has no per-line event. The Script Extender's dialogue
-- manager (Ext.Utils.GetDialogManager, server side, Script Extender v32+) holds every running dialogue and its
-- current node; a new node is a new line:
--   manager.Dialogs[key]          DialogInstance: CurrentNode.UUID, ActiveDialog.Nodes, Speakers, DialogId,
--                                 AutomatedDialog
--   node.Speaker / AddressedSpeaker   speaker indexes (Osiris DialogActorJoined gives each actor's index)
--   node.TaggedTexts[i].Lines[j].TagText   the line (TranslatedFSString: :Get() or .Handle.Handle)
-- None of this is documented, so every read is guarded and the first findings are logged for diagnosis.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Guid = Use("game/Guid.lua")
local Characters = Use("game/Characters.lua")
local Blockers = Use("game/Blockers.lua")

local Dialogues = {}

local DIAG_LINES = 10            -- the first lines are logged in detail

local seen = {}                  -- dialogue key -> current node UUID
local warned = {}
local diag = 0

local function once(key, msg)
  if warned[key] then return end
  warned[key] = true
  Log.info("vanilla lines: " .. msg)
end

function Dialogues.reset()
  seen = {}
end

local function get(obj, field)
  local ok, v = pcall(function() return obj[field] end)
  if ok then return v end
  return nil
end

local function clean(text)
  if type(text) ~= "string" then return nil end
  text = text:gsub("<[^>]*>", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if text == "" then return nil end
  return text
end

-- The text of a TranslatedFSString.
local function text_of(t)
  if t == nil then return nil end
  local ok, s = pcall(function() return t:Get() end)
  if ok and clean(s) then return clean(s) end
  local h = get(get(t, "Handle"), "Handle")
  if type(h) == "string" and h ~= "" then
    return clean(Util.quiet(Ext.Loca.GetTranslatedString, h))
  end
  return nil
end

-- The first line of a node with text (the game picks among tagged texts by rules the mod cannot read).
local function line_of(node)
  local texts = get(node, "TaggedTexts")
  if texts == nil then return nil end
  for _, tt in ipairs(texts) do
    local lines = get(tt, "Lines")
    if lines ~= nil then
      for _, l in ipairs(lines) do
        local s = text_of(get(l, "TagText")) or text_of(get(l, "ActualText"))
        if s then return s end
      end
    end
  end
  return nil
end

-- The character at a speaker index: the Osiris actor with that index, else the dialogue's speaker list.
local function speaker_at(inst, key, index)
  if type(index) ~= "number" or index < 0 then return nil end
  local id = get(inst, "DialogId")
  local g = Blockers.dialog_speaker(id, index) or Blockers.dialog_speaker(key, index)
  if g then return g end
  local list = get(inst, "Speakers")
  local e = list and list[index + 1]
  local u = e and get(get(e, "Uuid"), "EntityUuid")
  return Guid.valid(u) and Characters.canonical(u) or nil
end

local function on_node(inst, key, node, uuid, fn)
  local text = line_of(node)
  local sp_index, to_index = get(node, "Speaker"), get(node, "AddressedSpeaker")
  local speaker = speaker_at(inst, key, sp_index)
  if diag < DIAG_LINES then
    diag = diag + 1
    Log.info(string.format("vanilla node %s (dialogue %s, id %s): speaker %s -> %s, to %s, text %s", tostring(uuid),
      tostring(key), tostring(get(inst, "DialogId")), tostring(sp_index), tostring(speaker), tostring(to_index),
      text and ("\"" .. text .. "\"") or "none"))
  end
  if not text or not speaker then return end
  local listener = speaker_at(inst, key, to_index)
  if listener and Guid.same(listener, speaker) then listener = nil end
  fn({ speaker = speaker, listener = listener, text = text })
end

--- Reads the running dialogues and calls fn({speaker, listener?, text}) for every new line since the last call.
function Dialogues.poll(fn)
  local f = Util.quiet(function() return Ext.Utils.GetDialogManager end)
  if f == nil then return once("no_api", "Ext.Utils.GetDialogManager is missing (Script Extender v32 or later needed)") end
  local ok, dm = pcall(f)
  if not ok or dm == nil then return once("no_dm", "no dialogue manager: " .. tostring(dm)) end
  local dialogs = get(dm, "Dialogs")
  if dialogs == nil then return once("no_dialogs", "the dialogue manager has no Dialogs") end
  local alive = {}
  local okloop, err = pcall(function()
    for key, inst in pairs(dialogs) do
      if not get(inst, "AutomatedDialog") then   -- barks are not dialogue
        alive[key] = true
        local uuid = get(get(inst, "CurrentNode"), "UUID")
        if uuid ~= nil and uuid ~= seen[key] then
          seen[key] = uuid
          local nodes = get(get(inst, "ActiveDialog"), "Nodes")
          local node = nodes and get(nodes, uuid)
          if node ~= nil then on_node(inst, key, node, uuid, fn) end
        end
      end
    end
  end)
  if not okloop then once("loop", "reading the dialogues failed: " .. tostring(err)) end
  for key in pairs(seen) do if not alive[key] then seen[key] = nil end end
end

return Dialogues
