-- SPDX-License-Identifier: MIT
-- Plays a whole session of the mod (stubbed game) against ULANA's fake (fake_game --as-ulana --file <root>).
-- Run from the repository root with tools/test_fake_ulana.ps1, which starts both and reads the verdict.
--
--   lua53 tests/scenario/run_fake_ulana.lua <bridge root>

local Game = dofile("tests/support/stub_game.lua")
local root = assert(arg[1], "bridge root folder expected")
Game.setup{ bridge_root = root, verbose = os.getenv("ULANA_VERBOSE") == "1" }
Game.load_mod()

local Use = Game.server.Use
local Server = Use("entry/Server.lua")
local link, roster, adapter = Server.link, Server.roster, Server.ctx.game
local Platform = Use("game/Platform.lua")

local function is_participant(guid) return roster:has(adapter.ref(guid)) end

-- The fake ULANA turns no event kind on (its welcome.tracked_events is empty). To check the event messages
-- against the schemas anyway, the test treats every declared kind as on (ULANA_TRACK_ALL=0 to keep the real rule).
if os.getenv("ULANA_TRACK_ALL") ~= "0" then
  local real = link.state.tracked
  link.state.tracked = function(kind) return link:is_connected() or real(kind) end
  print("note: every event kind treated as tracked (the fake ULANA turns none on)")
end

-- Every ULANA message the mod gets, printed for the test log.
local seen, result_codes = {}, {}
do
  local real = link.dispatch
  link.dispatch = function(self, t, d, env)
    seen[t] = (seen[t] or 0) + 1
    local extra = ""
    if t == "result" and type(d) == "table" then
      extra = " " .. tostring(d.code)
      result_codes[#result_codes + 1] = tostring(d.code)
      if type(d.items) == "table" then
        for _, it in ipairs(d.items) do
          extra = extra .. " [" .. tostring(it.who) .. "=" .. tostring(it.code) .. "]"
          result_codes[#result_codes + 1] = tostring(it.code)
        end
      end
    elseif t == "npc_line" and type(d) == "table" then extra = " " .. tostring(d.speaker) .. ": " .. tostring(d.text)
    elseif (t == "character_added" or t == "character_removed") and type(d) == "table" then
      extra = " " .. tostring(d.who) .. " " .. tostring(d.reason or "")
    end
    print("  <- " .. tostring(t) .. extra)
    return real(self, t, d, env)
  end
end

-- What the mod sends: remove_character reasons, game events, vanilla lines, any npc_reaction, every type.
local removes, events, reactions, vanilla, sent_types = {}, {}, 0, {}, {}
do
  local real = link.request
  link.request = function(self, t, data, cb)
    sent_types[#sent_types + 1] = t
    if t == "remove_character" then removes[#removes + 1] = data.reason or "" end
    if t == "game_event" then events[#events + 1] = data end
    if t == "vanilla_line" then vanilla[#vanilla + 1] = data end
    if t == "npc_reaction" then reactions = reactions + 1 end
    return real(self, t, data, cb)
  end
end
-- The characters_update facts the mod sends (with their context blocks).
local updates, locations = {}, {}
do
  local real = link.fact
  link.fact = function(self, t, data)
    if t == "characters_update" then updates[#updates + 1] = data end
    if t == "context_update" and data.character == nil then
      for _, b in ipairs(data.blocks or {}) do
        if b.key == "location" then locations[#locations + 1] = b.text end
      end
    end
    return real(self, t, data)
  end
end
local function equipment_sent(unique_id, text)
  for _, u in ipairs(updates) do
    for _, c in ipairs(u.characters or {}) do
      if c.unique_id == unique_id then
        for _, b in ipairs(c.context or {}) do
          if b.key == "equipment" and b.text:find(text, 1, true) then return true end
        end
      end
    end
  end
  return false
end

local function event_with(kind, text)
  for _, e in ipairs(events) do
    if e.kind == kind and e.text:find(text, 1, true) then return true end
  end
  return false
end

local function removed_with(text)
  for _, r in ipairs(removes) do if r:find(text, 1, true) then return true end end
  return false
end

local failures = 0
local function check(cond, what)
  if cond then print("  ok   " .. what) else print("  FAIL " .. what); failures = failures + 1 end
end

local function step(title) print("== " .. title) end

local function wait_until(fn, ms)
  local stop = Game.now_ms() + ms
  while Game.now_ms() < stop do
    Game.run(50)
    if fn() then return true end
  end
  return false
end

local CTRL = { "LCTRL" }
local astarion = Game.find("Astarion")
local shadowheart = Game.find("Shadowheart")
local laezel = Game.find("Lae'zel")
local volo = Game.find("Volo")
local goblin = Game.find("Goblin")
local tav = Game.find("Tav")

step("load a save: hello")
Game.state("Init", "LoadSession")
Game.session_loaded()
Game.state("LoadSession", "Running")
check(wait_until(function() return link:is_connected() end, 8000), "connected (welcome)")
-- The keys a player chose in ULANA (none is assigned by default).
Server.settings:apply({ add_key = "Ctrl+KeyG", remove_key = "Ctrl+KeyJ", end_key = "Ctrl+KeyK",
                        add_companions_key = "Ctrl+KeyU" })
local w = link:welcome()
print("  welcome tracked_events: " .. Platform.encode(w.tracked_events or {}))
print("  welcome enabled_actions: " .. Platform.encode(w.enabled_actions or {}))
Game.run(1500)
check(#Game.broadcasts > 0, "key bindings pushed to the client")
check(astarion.spells["ULANA_Menu"] == true, "spells given to the party")
check(equipment_sent(tav.guid, "Longsword (main hand)"), "characters_update carries the player's equipment")

step("Add (Ctrl+G) on Astarion")
Game.hover = astarion.guid
Game.run(300)
Game.press("G", CTRL)
check(wait_until(function() return is_participant(astarion.guid) end, 5000), "Astarion is a participant")
Game.run(1500)

step("Add again on Astarion: ignored:already_in, reported by ULANA only")
local before = #Game.notices
local n_results = #result_codes
Game.press("G", CTRL)
wait_until(function() return #result_codes > n_results end, 3000)
local already = false
for i = n_results + 1, #result_codes do
  if result_codes[i] == "ignored:already_in" or result_codes[i] == "refused:name_present" then already = true end
end
check(already, "ULANA's result: already in the conversation")
Game.run(500)
local own = false
for i = before + 1, #Game.notices do if Game.notices[i]:find("already", 1, true) then own = true end end
check(seen.notification or not own, "the mod shows no text of its own for a result")

step("Add Companions (Ctrl+U): one add with a list")
Game.press("U", CTRL)
check(wait_until(function() return is_participant(shadowheart.guid) end, 5000), "Shadowheart joined")
check(not is_participant(laezel.guid), "Lae'zel (40 m away) not gathered")
Game.run(1500)

step("events: level up, long rest, combat")
Game.osiris("LeveledUp", astarion.guid)
Game.osiris("LongRestStarted")
Game.osiris("LongRestFinished")
tav.combat = true
Game.osiris("EnteredCombat", tav.guid, "combat_1")
Game.run(500)
tav.combat = false
Game.osiris("CombatEnded", "combat_1")
Game.run(2200)
check(event_with("level_up", "Astarion") and not event_with("level_up", "level"), "level_up event, lore-friendly")
check(event_with("long_rest", "long rest"), "long_rest event")
check(event_with("combat", "A fight breaks out around Tav!"), "combat start is a game_event of kind combat")
check(event_with("combat", "The fight is over."), "combat end")

step("events: hit (with who struck), spell, item, location")
Game.osiris("AttackedBy", astarion.guid, goblin.guid, goblin.guid, "Slashing", 5, "Attack", 1)
Game.osiris("AttackedBy", astarion.guid, goblin.guid, goblin.guid, "Slashing", 5, "Attack", 2)
Game.osiris("UsingSpellOnTarget", shadowheart.guid, tav.guid, "Target_Bless", "Target", "", 3)
Game.osiris("CastedSpell", shadowheart.guid, "Target_Bless", "Target", "", 3)
Game.osiris("CastedSpell", astarion.guid, "Target_MainHandAttack", "Target", "", 4)
Game.osiris("RemovedFrom", Game.items.potion, tav.guid)
Game.osiris("AddedTo", Game.items.potion, astarion.guid, "Regular")
Game.osiris("LevelGameplayStarted", "WLD_Main_A", 0)
Game.osiris("LevelGameplayStarted", "CRE_Main_A", 0)
Game.run(500)
check(event_with("participant_hit", "Goblin (an enemy) hits Astarion."), "participant_hit names who struck, marked as an enemy")
do
  local named = nil
  for _, e in ipairs(events) do
    for _, w in ipairs({ "Longsword", "Dagger", "Longbow", "Shield", "weapon" }) do
      if e.text:find(w, 1, true) then named = e.text end
    end
  end
  check(named == nil, "no game_event names a weapon" .. (named and (": " .. named) or ""))
end
local hits = 0
for _, e in ipairs(events) do if e.kind == "participant_hit" then hits = hits + 1 end end
check(hits == 1, "hits are throttled")
check(event_with("spell", "Shadowheart cast Bless on Tav."), "spell with its target")
check(not event_with("spell", "Astarion"), "a weapon attack is not a spell")
check(event_with("item", "Tav gives Astarion Potion of Healing."), "item given")
check(event_with("location", "Rosymorn Monastery"), "a new region (the first one, a load, is not told)")

step("player switch to Lae'zel and back")
Game.world.host = laezel.guid
Game.run(1800)
check(is_participant(tav.guid), "after a switch, the old player (Tav) is a participant")
check(not is_participant(laezel.guid), "the new player (Lae'zel) is not")
Game.world.host = tav.guid
Game.run(1800)
check(not is_participant(tav.guid), "switched back: Tav is the player again")
check(is_participant(astarion.guid) and is_participant(shadowheart.guid),
  "no distance removal around a player change")

step("vanilla dialogue with Shadowheart: input_state, her lines forwarded, she stays")
Game.dialog_of[shadowheart.guid] = "SomeDialog"
Game.dialog_of[tav.guid] = "SomeDialog"
Game.osiris("DialogActorJoined", "SomeDialog", 7, tav.guid, 0)
Game.osiris("DialogActorJoined", "SomeDialog", 7, shadowheart.guid, 1)
Game.osiris("DialogStarted", "SomeDialog", 7)
Game.osiris("ApprovalRatingChangeAttempt", astarion.guid, tav.guid, 2, 2, 12)
Game.run(300)
check(event_with("dialogue_choice", "Astarion approves of Tav's choice."), "approval in a dialogue: dialogue_choice")
-- The Script Extender's dialogue manager: node 1 is Shadowheart's line (speaker index 1), then the player's answer.
local function tagged(text) return { TaggedTexts = { { Lines = { { TagText = { Get = function() return text end } } } } } } end
local n1, n2 = tagged("<i>Well,</i> this is a surprise."), tagged("Let's keep moving.")
n1.Speaker, n1.AddressedSpeaker, n2.Speaker, n2.AddressedSpeaker = 1, 0, 0, 1
local inst = { DialogId = 7, AutomatedDialog = false, CurrentNode = { UUID = "node-1" },
               ActiveDialog = { Nodes = { ["node-1"] = n1, ["node-2"] = n2 } }, Speakers = {} }
Game.dialog_manager = { Dialogs = { [7] = inst } }
Game.run(500)
inst.CurrentNode = { UUID = "node-2" }
Game.run(500)
Game.dialog_manager = nil
local v1, v2 = vanilla[1], vanilla[2]
check(#vanilla == 2, "two vanilla_line sent (" .. #vanilla .. ")")
check(v1 and v1.speaker == shadowheart.guid and v1.text == "Well, this is a surprise." and v1.listener == tav.guid,
  "Shadowheart's line, markup removed, to the player")
check(v2 and v2.speaker == tav.guid and v2.text == "Let's keep moving.", "the player's answer")
check(is_participant(shadowheart.guid), "Shadowheart stays in the conversation")
Game.run(800)
Game.dialog_of = {}
Game.osiris("DialogEnded", "SomeDialog", 7)
Game.run(800)

step("Astarion killed by the goblin: removed with the killer")
astarion.dead = true
Game.osiris("KilledBy", astarion.guid, goblin.guid, goblin.guid, 0)
Game.osiris("Died", astarion.guid)
check(wait_until(function() return not is_participant(astarion.guid) end, 3000), "Astarion removed")
check(removed_with("Astarion was killed by Goblin (an enemy)"), "reason: Astarion was killed by Goblin (an enemy)")
check(event_with("participant_death", "Astarion was killed by Goblin (an enemy)."), "participant_death with the killer")
Game.run(1500)

step("Add Volo, then he walks out of earshot")
Game.hover = volo.guid
Game.run(300)
Game.press("G", CTRL)
check(wait_until(function() return is_participant(volo.guid) end, 5000), "Volo is a participant")
Game.run(1500)
volo.x = 100
check(wait_until(function() return not is_participant(volo.guid) end, 6000), "Volo out of earshot")
check(removed_with("Volo is out of earshot"), "reason: Volo is out of earshot")
Game.run(1500)

step("save the game")
Game.state("Running", "Save")
Game.state("Save", "Running")
Game.run(500)

step("Add the goblin, knocked out")
Game.hover = goblin.guid
Game.run(300)
Game.press("G", CTRL)
check(wait_until(function() return is_participant(goblin.guid) end, 5000), "goblin is a participant")
Game.run(1200)
goblin.downed = true
Game.osiris("DownedChanged", goblin.guid, 1)                       -- before the blow's AttackedBy, as it may come
Game.osiris("AttackedBy", goblin.guid, shadowheart.guid, shadowheart.guid, "Slashing", 6, "Attack", 0)
check(wait_until(function() return not is_participant(goblin.guid) end, 3000), "goblin removed")
check(removed_with("Goblin (an enemy) was knocked unconscious by Shadowheart"), "reason: Goblin (an enemy) was knocked unconscious by Shadowheart")
check(event_with("participant_downed", "Goblin (an enemy) was knocked unconscious by Shadowheart."), "participant_downed with the attacker")
Game.run(1500)

step("Add Lae'zel; Remove key on Volo (not a participant): nothing sent; Remove on Lae'zel")
laezel.x, laezel.z = 4, 4
Game.hover = laezel.guid
Game.run(300)
Game.press("G", CTRL)
wait_until(function() return is_participant(laezel.guid) end, 5000)
Game.run(1200)
Game.hover = volo.guid
Game.run(300)
local n_sent = #sent_types
Game.press("J", CTRL)
Game.run(800)
local sent_any = false
for i = n_sent + 1, #sent_types do
  if sent_types[i] == "remove_character" or sent_types[i] == "end_conversation" then sent_any = true end
end
check(not sent_any and roster:active(), "Remove on a non-participant: nothing sent, the conversation goes on")
-- ULANA's fake keeps its participants by name only, so it does not match a unique id (it answers ignored:not_in);
-- what the mod sends is checked here.
Game.hover = laezel.guid
Game.run(300)
local n_removes = #removes
n_sent = #sent_types
Game.press("J", CTRL)
Game.run(500)
local removed_laezel = false
for i = n_sent + 1, #sent_types do if sent_types[i] == "remove_character" then removed_laezel = true end end
check(removed_laezel and removes[n_removes + 1] == "", "Remove on a participant: remove_character, no reason")
Game.press("K", CTRL)
check(wait_until(function() return not roster:active() end, 4000), "End key: conversation ended")
Game.run(800)

step("a fight already going on when the conversation starts; Remove key on a participant; End key")
local function count_event(kind, text)
  local n = 0
  for _, e in ipairs(events) do if e.kind == kind and e.text:find(text, 1, true) then n = n + 1 end end
  return n
end
tav.combat = true
Game.osiris("EnteredCombat", tav.guid, "combat_2")
Game.run(800)
check(not event_with("combat", "A fight is going on"), "no combat event without a conversation")
Game.hover = laezel.guid
Game.run(300)
Game.press("G", CTRL)
wait_until(function() return is_participant(laezel.guid) end, 5000)
check(wait_until(function() return event_with("combat", "A fight is going on around Tav!") end, 2000),
  "conversation started during a fight: the fight goes on")
local overs = count_event("combat", "The fight is over.")
tav.combat = false        -- no CombatEnded: the polled state alone ends it
check(wait_until(function() return count_event("combat", "The fight is over.") > overs end, 3000),
  "fight over (polled, no CombatEnded)")
volo.dead = true          -- not a participant, killed by the player: participant_kill
Game.osiris("KilledBy", volo.guid, tav.guid, tav.guid, 0)
Game.osiris("Died", volo.guid)
check(wait_until(function() return event_with("participant_kill", "Tav killed Volo.") end, 2000),
  "participant_kill: Tav killed Volo.")
Game.run(500)
Game.press("J", CTRL)
wait_until(function() return not is_participant(laezel.guid) end, 4000)
Game.run(800)
Game.press("G", CTRL)
wait_until(function() return is_participant(laezel.guid) end, 5000)
Game.run(1000)
Game.press("K", CTRL)
check(wait_until(function() return not roster:active() end, 4000), "End key ended the conversation")
Game.run(800)

step("load another save: goodbye (no end_conversation), then a hello with a new session")
-- The fake ULANA ends its run at the goodbye, so the new session's hello is checked in the bridge folder.
local old_session = link:session()
Game.run(1000)
local n_before_unload = #sent_types
Game.state("Running", "UnloadSession")
Game.run(300)
local ended_on_unload = false
for i = n_before_unload + 1, #sent_types do if sent_types[i] == "end_conversation" then ended_on_unload = true end end
check(not ended_on_unload, "no end_conversation on unloading")
Game.state("UnloadSession", "LoadSession")
Game.session_loaded()
Game.state("LoadSession", "Running")
Game.run(500)
check(link:session() ~= old_session, "new game_session id")
local f = io.open(root .. "/ulana/to_ulana/" .. link:session() .. "_000001.json", "rb")
local text = f and f:read("a") or ""
if f then f:close() end
check(text:find('"type":"hello_ULANA"', 1, true) and text:find(link:session(), 1, true),
  "hello_ULANA written for the new session")

step("quit")
Game.state("Running", "Exit")
Game.run(300)

for _, e in ipairs(events) do
  check(type(e.kind) == "string" and e.kind ~= "", "game_event has its kind: " .. e.text)
end
check(reactions == 0, "no npc_reaction for a declared kind")
local told = false
for _, l in ipairs(locations) do if l == "Rosymorn Monastery, high in the mountains" then told = true end end
check(told, "the location world context was sent during a conversation")

local list = {}
for t, n in pairs(seen) do list[#list + 1] = t .. "=" .. n end
table.sort(list)
print("received: " .. table.concat(list, " "))
print(failures == 0 and "MOD SCENARIO OK" or ("MOD SCENARIO FAILED: " .. failures))
os.exit(failures == 0 and 0 or 1)
