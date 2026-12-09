-- SPDX-License-Identifier: MIT
-- Unit tests of the mod in a stand-in game (tests/support/stub_game.lua), without ULANA: the profile against
-- the manifest, the spells and their assets, characters, the features' rules, and static checks of the source.
--   lua53 tests/unit/test_game.lua        (from the repository root)

local json = dofile("third_party/ulana_sdk/tests/json.lua")
local Game = dofile("tests/support/stub_game.lua")
Game.setup{ bridge_root = os.getenv("TEMP") .. "/ulana_bg3_unit" }
os.execute('mkdir "' .. os.getenv("TEMP") .. '\\ulana_bg3_unit\\ulana\\to_ulana" 2>nul')
Game.load_mod()
local Use = Game.server.Use
Game.session_loaded()
Game.state("LoadSession", "Running")

local failures, count = 0, 0
local function check(cond, what)
  count = count + 1
  if not cond then print("FAIL " .. what); failures = failures + 1 end
end
local function read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("a")
  f:close()
  return s
end

local Server = Use("entry/Server.lua")
local ctx = Server.ctx
local S = ctx.settings
local link, roster = ctx.link, ctx.roster
local Manifest = Use("core/Manifest.lua")
local Keys = Use("core/Keys.lua")
local KeyCodes = Use("game/KeyCodes.lua")
local Characters = Use("game/Characters.lua")
local Spells = Use("game/Spells.lua")

local HOST = Game.world.host
local AST = "S_Player_Astarion_c7c13742-bacd-460a-8f65-f864fe41f255"
local SH = "S_Player_ShadowHeart_3ed74f06-3c60-42dc-83f6-f034cb47c679"
local GOB = "S_GOB_Goblin_11111111-2222-4333-8444-555555555555"

-- A link that records instead of sending: connected, with a welcome the test sets.
local sent = {}
local welcome = { tracked_events = {}, enabled_actions = { "forgiven", "offended" }, mod_settings = {} }
local real_link = {}
for _, k in ipairs({ "is_connected", "request", "fact", "reply", "positions", "welcome", "in_conversation" }) do
  real_link[k] = link[k]
end
local function record(t, d, extra) sent[#sent + 1] = { type = t, data = d, extra = extra }; return "m" .. #sent end
link.is_connected = function() return true end
link.request = function(_, t, d) return record(t, d) end
link.fact = function(_, t, d) return record(t, d) end
link.reply = function(_, t, d, reply_to) return record(t, d, reply_to) end
link.positions = function(_, d) return record("positions", d) end
link.welcome = function() return welcome end
link.in_conversation = function() return roster:active() end
local function take(t)
  local out = {}
  for _, m in ipairs(sent) do if not t or m.type == t then out[#out + 1] = m end end
  sent = {}
  return out
end
local function start_talk(...)
  roster:apply("conversation_started", { participants = { ... } })
end

-- Key names --------------------------------------------------------------------------------------------------
local function bind(t) return Keys.bind(t, KeyCodes.names) end
check(bind("Ctrl+KeyG") and bind("Ctrl+KeyG").names.G, "KeyG -> G")
check(bind("Digit5").names.NUM_5 and bind("F7").names.F7 and bind("Numpad3").names.KP_3, "digits, F keys, numpad")
check(bind("Shift+Backquote").names.GRAVE, "Backquote -> GRAVE")
check(KeyCodes.is_modifier("LCTRL") and KeyCodes.is_modifier("RALT") and not KeyCodes.is_modifier("G"), "modifier keys")
check(KeyCodes.held({ LCTRL = true }).ctrl and KeyCodes.held({ RSHIFT = true }).shift, "Ctrl and Shift, either side")
check(KeyCodes.held({ LALT = true }).alt and not KeyCodes.held({ LALT = true }).altgr, "left Alt is Alt")
for _, d in ipairs(Manifest.settings) do
  if d.type == "key" then check(d.default == "", d.id .. ": not assigned by default") end
end

-- The profile: game.json mod_settings is the manifest, field for field ---------------------------------------
local game = json.decode(read("profile/bg3/game.json"))
check(game.id == Manifest.GAME_ID and game.format == 1 and game.game_mod == true, "game.json id / format / game_mod")
check(type(game.transport_folders) == "table" and game.transport_folders.windows[1]:find("Script Extender", 1, true),
  "transport folder")
check(#game.mod_settings == #Manifest.settings, "game.json and the manifest declare as many settings")
for i, d in ipairs(Manifest.settings) do
  local m = game.mod_settings[i] or {}
  check(m.id == d.id, "setting " .. i .. " is " .. d.id .. " in both")
  for _, k in ipairs({ "type", "label", "description", "default", "min", "max", "step" }) do
    check(m[k] == d[k], d.id .. ": same " .. k)
  end
  if d.options then
    check(type(m.options) == "table" and #m.options == #d.options, d.id .. ": same options")
  end
end

-- Actions: one file per declared action, with every field.
for _, a in ipairs(Manifest.actions) do
  local ok, text = pcall(read, "profile/bg3/actions/" .. a .. ".json")
  check(ok, "actions/" .. a .. ".json exists")
  if ok then
    local j = json.decode(text)
    for _, f in ipairs({ "identifier", "name", "key", "description", "prompt", "info_text", "is_interrupting",
                         "one_on_one", "multi_npc", "radiant", "builtin" }) do
      check(j[f] ~= nil, a .. ".json has " .. f)
    end
    check(j.identifier == a and j.builtin == false, a .. ".json identifier / builtin")
  end
end
local p = io.popen('dir /b "profile\\bg3\\actions"')
for name in p:lines() do
  check(name:match("%.json$") and Manifest.actions and (function()
    for _, a in ipairs(Manifest.actions) do if a .. ".json" == name then return true end end
    return false end)(), "actions/" .. name .. " is an action the mod performs")
end
p:close()
do
  local header = "name,unique_id,template_id,race,gender,voice,bio"
  check(read("profile/bg3/characters.csv"):sub(1, #header) == header, "characters.csv header")
end
check(#read("profile/bg3/lore.txt") > 200, "lore.txt written")

-- Spells: the stats file defines every spell the code uses.
local stats = read("mod/ULANA_BG3/Public/ULANA_BG3/Stats/Generated/Data/ULANA_Spells.txt")
for _, s in ipairs({ Spells.CONTAINER, Spells.ADD, Spells.REMOVE, Spells.END, Spells.ADD_COMPANIONS }) do
  check(stats:find('new entry "' .. s .. '"', 1, true), s .. " defined in the stats file")
end
-- One container on the hotbar: like the game's own containers (Command, Enhance Ability), the container and
-- its spells carry IsLinkedSpellContainer, and each spell names the container.
local function entry(name)
  local body = stats:match('new entry "' .. name .. '"(.-)\nnew entry') or stats:match('new entry "' .. name .. '"(.*)$')
  return body or ""
end
check(entry(Spells.CONTAINER):find("IsLinkedSpellContainer", 1, true), "container is a linked spell container")
for _, s in ipairs({ Spells.ADD, Spells.REMOVE, Spells.END, Spells.ADD_COMPANIONS }) do
  check(entry(s):find('data "SpellContainerID" "' .. Spells.CONTAINER .. '"', 1, true), s .. " is in the container")
  local own = entry(s):find("IsLinkedSpellContainer", 1, true)
  local parent = entry(s):match('using "([^"]+)"')
  check(own or (parent and entry(parent):find("IsLinkedSpellContainer", 1, true)), s .. " has IsLinkedSpellContainer")
end
local loca = read("mod/ULANA_BG3/Localization/English/ULANA_BG3.xml")
for h in stats:gmatch('"(h%x+g%x+g%x+g%x+g%x+);%d+"') do
  check(loca:find('contentuid="' .. h .. '"', 1, true), "loca has " .. h)
end


-- Characters -------------------------------------------------------------------------------------------------
local Facts = Use("core/Facts.lua")
check(Facts.clean_name('Bad "name" <b>x</b>: a/b') == "Bad name x ab", "names lose forbidden characters and markup")
local Guid = Use("game/Guid.lua")
check(Guid.uuid("S_Player_Astarion_C7C13742-BACD-460A-8F65-F864FE41F255") == "c7c13742-bacd-460a-8f65-f864fe41f255",
  "uuid of a GUID string")
check(Guid.uuid("NULL_00000000-0000-0000-0000-000000000000") == nil, "the NULL object")
local Platform = Use("game/Platform.lua")
check(Platform.encode({ who = Use("core/Messages.lua").NULL }) == '{"who":null}', "the null token is written as null")
local f = Characters.facts_of(AST, HOST)
check(f.name == "Astarion" and f.gender == "male" and f.race == "High Elf" and f.is_player == false, "facts")
check(f.distance_m and f.distance_m > 3 and f.distance_m < 3.3, "distance in meters")
local tav = Characters.facts_of(HOST, HOST)
check(tav.is_player == true and tav.name == "Tav" and tav.race == "Half-Elf" and tav.distance_m == nil, "the player")
check(Characters.canonical("c7c13742-bacd-460a-8f65-f864fe41f255") == AST, "a bare UUID becomes the known GUID string")
check(Characters.resolve("Astarion") ~= nil and Characters.resolve("c7c13742-bacd-460a-8f65-f864fe41f255") ~= nil,
  "resolve by name and by UUID")
do
  local g = Characters.facts_of(GOB, HOST)
  check(g.trust == "enemy", "hostile goblin: trust enemy")
  check(g.flags == nil, "no character flags (not in the protocol)")
  check(Characters.label(GOB) == "Goblin (an enemy)" and Characters.label(SH) == "Shadowheart", "labels mark enemies")
  local sh = Game.find("Shadowheart")
  local saved = sh.approval
  for _, case in ipairs({ { -60, "enemy" }, { -40, "enemy" }, { 0, "acquaintance" }, { 25, "friend" }, { 80, "close_friend" } }) do
    sh.approval = case[1]
    check(Characters.facts_of(SH, HOST).trust == case[2], "approval " .. case[1] .. " -> " .. case[2])
  end
  sh.approval = saved
  check(Characters.facts_of(Game.find("Volo").guid, HOST).trust == nil, "no approval, not hostile: no trust")
  check(Characters.facts_of(SH, AST).trust == nil, "not the avatar: no approval-based trust")
  Characters.reset()
  check(Characters.canonical(GOB:sub(-36)) == GOB, "bare uuid -> the Osiris form from its template")
end

-- Equipment: weapons with their hand, then what is worn; nothing worth telling is "" --------------------------
check(Characters.equipment(HOST) == "Wields Longsword (main hand), Wooden Shield (off hand), Longbow (ranged). "
  .. "Wears Studded Leather Armour.", "the player's equipment: " .. Characters.equipment(HOST))
check(Characters.equipment(AST) == "", "nothing equipped: empty text")
check(Characters.is_equipable(Game.items.longsword) and Characters.is_equipable(Game.items.shield)
  and not Characters.is_equipable(Game.items.barrel) and not Characters.is_equipable(AST), "equipable items")

-- Capabilities: merged from the installed features ------------------------------------------------------------
do
  local caps = link.cfg.capabilities
  local cc = type(caps.context) == "table" and caps.context.characters
  check(cc and #cc == 1 and cc[1].key == "equipment" and cc[1].description ~= "", "context declares the equipment key")
  check(caps.world_id == nil and caps.mod_api == nil, "no world_id / mod_api")
  check(caps.input_state and caps.game_paused and caps.target_query and caps.notifications and caps.look_at
    and caps.player_changed and caps.reports_saves and caps.vanilla_lines, "every feature declares itself")
  check(caps.positions and caps.positions.camera and caps.positions.reference == "camera", "positions capability")
  local kinds = {}
  for _, e in ipairs(caps.events) do kinds[e.kind] = (kinds[e.kind] or 0) + 1 end
  for _, e in ipairs(Manifest.events) do check(kinds[e.kind] == 1, "event kind " .. e.kind .. " declared once") end
  check(#caps.actions == 2, "actions declared")
  check(caps.pause == nil and caps.block_keys == nil, "no pause / block_keys (not implemented)")
end

-- Settings from ULANA ------------------------------------------------------------------------------------------
do
  welcome.mod_settings = { give_spells = false, add_key = "Ctrl+KeyH" }
  ctx.features.lifecycle.on_connected()
  check(S:get("give_spells") == false and S:get("add_key") == "Ctrl+KeyH", "welcome mod_settings applied")
  local keys
  for _, b in ipairs(Game.broadcasts) do if b[1] == Platform.NET.KEYS then keys = b[2] end end
  check(keys and keys:find("Ctrl+KeyH", 1, true), "new key bindings pushed to the client")
  -- Alt Gr from ULANA to a key press in the game, with and without the fake left Ctrl Windows adds to it.
  link:dispatch("settings_changed", { mod_settings = { add_key = "AltGr+KeyY" } }, {})
  check(S:get("add_key") == "AltGr+KeyY", "an Alt Gr key is accepted")
  local commands = ctx.features.commands
  local real_add, adds = commands.add, 0
  commands.add = function() adds = adds + 1 end
  local function runs(mods)
    adds = 0
    Game.press("Y", mods)
    Game.run(100)
    return adds
  end
  check(runs({ "RALT" }) == 1, "Alt Gr+Y runs the command")
  check(runs({ "LCTRL", "RALT" }) == 1, "Alt Gr+Y with the fake left Ctrl runs the command")
  check(runs({}) == 0 and runs({ "LALT" }) == 0 and runs({ "LCTRL", "LALT" }) == 0 and runs({ "RCTRL", "RALT" }) == 0,
    "Y, Alt+Y, Ctrl+Alt+Y and Ctrl+Alt Gr+Y do not")
  commands.add = real_add
  link:dispatch("settings_changed", { mod_settings = { give_spells = true, add_key = "Ctrl+KeyG" } }, {})
  check(S:get("give_spells") == true and S:get("add_key") == "Ctrl+KeyG", "settings_changed applied")
  welcome.mod_settings = {}
end

-- Character context: equipment rides on characters_update, only for the roles ULANA wants it for -------------
do
  local Context = ctx.features.context
  local function equipment_of(list, guid)
    for _, f in ipairs(list) do
      if f.unique_id == guid then
        for _, b in ipairs(f.context or {}) do if b.key == "equipment" then return b.text end end
        return nil
      end
    end
    return nil
  end
  welcome.character_context = nil
  local blocks = Context.blocks(HOST, true)
  check(#blocks == 1 and blocks[1].key == "equipment" and blocks[1].text:find("Longsword", 1, true),
    "no choice from ULANA yet: equipment on")
  check(Context.blocks(AST, false)[1].text == "", "nothing equipped: an empty text removes the old block")
  take()
  check(ctx.features.characters.send_now(), "characters_update sent now")
  local u = take("characters_update")[1]
  check(u and equipment_of(u.data.characters, HOST):find("Wooden Shield", 1, true), "the player's equipment in the update")

  welcome.character_context = { player = { equipment = false }, npcs = { equipment = true } }
  check(#Context.blocks(HOST, true) == 0 and #Context.blocks(AST, false) == 1, "off for the player, on for NPCs")
  ctx.features.characters.send_now()
  u = take("characters_update")[1]
  check(u and equipment_of(u.data.characters, HOST) == nil and equipment_of(u.data.characters, AST) == "",
    "the player's equipment is not gathered while off")

  -- request_context: fresh facts first, then the reply that ends ULANA's wait.
  welcome.character_context = nil
  link:dispatch("request_context", { characters = { "Astarion" } }, { id = "rc1", type = "request_context" })
  local msgs = take()
  check(#msgs == 2 and msgs[1].type == "characters_update" and msgs[2].type == "context_update"
    and msgs[2].extra == "rc1" and #msgs[2].data.blocks == 0, "request_context: characters_update, then the reply")

  -- A kind switched back on is sent at the next tick.
  take()
  link:dispatch("settings_changed", { character_context = { player = { equipment = true }, npcs = { equipment = true } } }, {})
  ctx.features.characters.tick(ctx.clock.now())
  check(#take("characters_update") == 1, "settings_changed character_context: a full update follows")
  welcome.character_context = nil
end

-- Hits never say what struck the blow: a thrown weapon is not named, an explosive barrel is -------------------
do
  local seen = {}
  local Signals = Use("game/Signals.lua")
  Signals.on("hit", function(ev) seen[#seen + 1] = ev end)
  Game.osiris("AttackedBy", AST, "NULL_00000000-0000-0000-0000-000000000000", Game.items.dagger, "Piercing", 3, "Attack", 1)
  Game.osiris("AttackedBy", AST, "NULL_00000000-0000-0000-0000-000000000000", Game.items.barrel, "Fire", 6, "Attack", 2)
  Game.osiris("AttackedBy", AST, HOST, HOST, "Slashing", 5, "Attack", 3)
  check(#seen == 3, "three hits")
  check(seen[1].by == nil and seen[1].by_name == nil and seen[1].weapon == true, "a weapon is never named")
  check(seen[2].by_name == "Explosive Barrel", "a barrel is named")
  check(seen[3].by ~= nil, "a character's blow names the character")
  check(seen[3].by_name == nil, "a character's blow names no weapon")
end

-- Commands: Remove on a non-participant sends nothing; player commands carry no reason -------------------------
do
  local C = ctx.features.commands
  take()
  roster:clear()
  C.remove(AST)
  check(#take() == 0, "Remove with no conversation: nothing sent")
  start_talk(SH)
  C.remove(AST)
  check(#take() == 0, "Remove on a non-participant: nothing sent")
  C.remove(SH)
  local r = take("remove_character")
  check(#r == 1 and r[1].data.who[1] == SH and r[1].data.reason == nil, "Remove a participant: no reason")
  C.add(AST)
  local a = take("add_character")
  check(#a == 1 and a[1].data.characters[1].name == "Astarion" and a[1].data.reason == nil, "Add: no reason")
  C.finish()
  local e = take("end_conversation")
  check(#e == 1 and e[1].data.reason == nil, "End: no reason")
  roster:clear()
  S:apply({ add_companions_radius_m = 50.0 })
  C.add_companions()
  a = take("add_character")
  local names = {}
  for _, c in ipairs(a[1] and a[1].data.characters or {}) do names[c.name] = true end
  check(names.Astarion and names.Shadowheart and not names["Lae'zel"] and not names.Tav,
    "Add Companions: companions within the radius, not the player")
  check(a[1] and a[1].data.reason == nil, "Add Companions: no reason")
end

-- Membership: death, downed and distance are mechanics, never gated by tracked events --------------------------
do
  welcome.tracked_events = {}
  take()
  start_talk(AST, SH)
  Game.osiris("KilledBy", AST, GOB, GOB, 0)
  Game.osiris("Died", AST)
  local msgs = take()
  check(#msgs == 1 and msgs[1].type == "remove_character" and msgs[1].data.reason == "Astarion was killed by Goblin (an enemy).",
    "death removes with a roleplay reason, no game_event when the kind is not tracked")
  check(not roster:has(AST), "the dead participant left the roster")
  welcome.tracked_events = { participant_death = true, participant_downed = true }
  Game.osiris("KilledBy", SH, GOB, GOB, 0)
  Game.osiris("Died", SH)
  msgs = take()
  check(#msgs == 2 and msgs[1].type == "remove_character" and msgs[2].type == "game_event"
    and msgs[2].data.kind == "participant_death", "remove_character, then the participant_death event")
  -- earshot: a participant leaves after being away on several checks in a row
  local M = ctx.features.membership
  local t = Game.now_ms() + 100000
  local function checks(n)
    for _ = 1, n do t = t + 1500; M.tick(t) end
  end
  start_talk(AST, "Lae'zel")
  Characters.facts_of(Game.find("Lae'zel").guid, HOST)
  S:apply({ earshot_m = 25.0 })
  checks(2)
  check(#take("remove_character") == 0, "out of earshot: not removed on the first checks")
  checks(1)
  msgs = take("remove_character")
  check(#msgs == 1 and msgs[1].data.reason == "Lae'zel is out of earshot.", "out of earshot: removed with a reason")
  S:apply({ earshot_m = 0.0 })
  start_talk(AST, "Lae'zel")
  checks(5)
  check(#take("remove_character") == 0, "earshot 0: never removed for distance")
  S:apply({ earshot_m = 25.0 })

  -- fast travel: the player character jumps far; the companions land a moment later
  roster:clear()
  start_talk(AST, SH)
  checks(1)
  local tav, ast, sh = Game.find("Tav"), Game.find("Astarion"), Game.find("Shadowheart")
  tav.x, tav.z = 500, 500
  ast.unloaded = true
  checks(4)
  check(#take("remove_character") == 0, "fast travel: no companion removed while the party lands")
  ast.unloaded = false
  ast.x, ast.z, sh.x, sh.z = 503, 501, 498, 502
  checks(10)
  check(#take("remove_character") == 0 and roster:has(AST) and roster:has(SH),
    "fast travel: the companions stay in the conversation")

  -- a party member outside the loaded world is travelling with the party, not gone
  ast.unloaded = true
  checks(10)
  check(#take("remove_character") == 0, "a party member not loaded is never removed as gone")
  ast.unloaded = false

  -- a loading screen holds the checks too
  local volo = Game.find("Volo")
  start_talk(AST, SH, volo.guid)
  checks(1)
  Game.state("Running", "LoadLevel")
  volo.unloaded = true
  checks(5)
  check(#take("remove_character") == 0, "loading screen: nobody removed")
  Game.state("Sync", "Running")
  checks(10)
  msgs = take("remove_character")
  check(#msgs == 1 and msgs[1].data.reason == "Volo has left." and roster:has(AST) and roster:has(SH),
    "after a fast travel, an NPC left behind leaves; the companions stay")
  volo.unloaded = false

  tav.x, tav.z, ast.x, ast.z, sh.x, sh.z = 0, 0, 3, 1, -2, 2
  checks(10)
  take()
  S:apply({ earshot_m = 100.0 })
  Game.find("Astarion").dead, Game.find("Shadowheart").dead = false, false
  welcome.tracked_events = {}
  roster:clear()
end

-- player_changed.near: within earshot of the conversation, or of the old character without one ----------------
do
  local PS = ctx.features.player_switch
  local LAE = Characters.resolve("Lae'zel")
  S:apply({ earshot_m = 25.0 })
  check(PS.near(AST, HOST) == true, "near: a switch to a character 3 m away")
  check(LAE and PS.near(LAE, HOST) == false, "far: a switch to a character beyond earshot")
  S:apply({ earshot_m = 0.0 })
  check(LAE and PS.near(LAE, HOST) == true, "earshot 0: always near")
  S:apply({ earshot_m = 100.0 })
end

-- Player-character switch: the roster follows ULANA's switch delay (switch_debounce_s) --------------------------
do
  local PS = ctx.features.player_switch
  local LAE = Characters.resolve("Lae'zel")
  local VOLO = "S_GLO_Volo_2af25a85-5b9a-4794-85d3-0bd4c4d262fa"
  local t = 1000000
  -- Control moves to `guid`; the mod's own 400 ms debounce passes and player_changed goes out.
  local function switch(guid)
    Game.world.host = guid
    PS.tick(t); t = t + 400; PS.tick(t); t = t + 10
  end
  local function wait(ms) t = t + ms; PS.tick(t) end
  local function members()
    local out = {}
    for _, who in ipairs(roster:list()) do out[#out + 1] = Characters.name(ctx.game.find(who)) end
    return table.concat(out, ",")
  end
  local function begin(...)
    Game.world.host = HOST
    PS.on_connected()
    link:dispatch("conversation_started", { participants = { ... } }, {})
    take()
  end
  S:apply({ earshot_m = 0.0 })

  check(link.state.switch_debounce_s() == 1.0, "switch delay: 1 s until a welcome says otherwise")
  welcome.switch_debounce_s = 0
  check(link.state.switch_debounce_s() == 0, "switch delay from the welcome")

  -- Delay 0: each switch applies at once (the guide's Kenneth / Talvir / Eleana / Hilde walk-through).
  begin(AST, SH)
  switch(AST)
  local pc = take("player_changed")
  check(#pc == 1 and pc[1].data.new.name == "Astarion", "player_changed sent")
  check(members() == "Shadowheart,Tav", "Tav -> Astarion: Shadowheart, Tav (" .. members() .. ")")
  switch(SH)
  check(members() == "Tav,Astarion", "then Astarion -> Shadowheart: Tav, Astarion (" .. members() .. ")")
  switch(LAE)
  check(members() == "Tav,Astarion,Shadowheart", "then Shadowheart -> Lae'zel, not a participant: Shadowheart added ("
    .. members() .. ")")
  check(#take("add_character") == 0 and #take("remove_character") == 0, "no add / remove_character for a switch")
  link:dispatch("conversation_ended", {}, {})
  Game.world.host = HOST
  PS.on_connected()
  switch(AST)
  check(roster:count() == 0 and not roster:active(), "a switch outside a conversation changes nothing")

  -- Delay 1 s: only the switch that stayed applies, from the character played before the first one.
  welcome.switch_debounce_s = 1.0
  begin(AST, SH)
  switch(LAE)
  check(members() == "Astarion,Shadowheart", "within the delay the old roles hold")
  check(PS.recent(t, 0), "a pending switch counts as recent (no distance removal)")
  switch(AST)
  wait(500)
  check(members() == "Astarion,Shadowheart", "still within the delay after the last switch")
  wait(600)
  check(members() == "Shadowheart,Tav", "Tav -> Lae'zel -> Astarion: Shadowheart, Tav; Lae'zel never added ("
    .. members() .. ")")
  take()

  begin(AST, SH)
  switch(LAE)
  switch(HOST)
  wait(1100)
  check(members() == "Astarion,Shadowheart", "Tav -> Lae'zel -> Tav changes nothing (" .. members() .. ")")

  -- The delay restarts with each player_changed; settings_changed brings a new one.
  begin(AST, SH)
  welcome.switch_debounce_s = 3.0      -- the SDK merges settings_changed into the welcome before the handlers
  link:dispatch("settings_changed", { switch_debounce_s = 3.0 }, {})
  check(link.state.switch_debounce_s() == 3.0, "settings_changed switch_debounce_s applied")
  switch(AST)
  wait(2000)
  check(members() == "Astarion,Shadowheart", "a 3 s delay: nothing yet after 2 s")
  wait(1100)
  check(members() == "Shadowheart,Tav", "a 3 s delay: applied after 3 s")
  welcome.switch_debounce_s = 1.0

  -- A conversation that ends meanwhile drops the pending switch.
  begin(AST, SH)
  switch(LAE)
  link:dispatch("conversation_ended", {}, {})
  wait(1100)
  check(roster:count() == 0, "conversation ended during the delay: nothing applied")

  -- The character the player left is dead when the switch applies: it joins and leaves at once, with a reason.
  begin(AST, SH)
  switch(VOLO)
  Game.find("Tav").dead = true
  wait(1100)
  local rm = take("remove_character")
  check(#rm == 1 and rm[1].data.who[1] == HOST and rm[1].data.reason:find("Tav", 1, true),
    "the dead character left behind is removed with the usual reason")
  check(not roster:has(ctx.game.ref(HOST)), "and is not a participant")
  Game.find("Tav").dead = false

  link:dispatch("conversation_ended", {}, {})
  Game.world.host = HOST
  PS.on_connected()
  welcome.switch_debounce_s = nil
  S:apply({ earshot_m = 100.0 })
  take()
end

-- World context: location only, gathered and sent only while on ----------------------------------------------
do
  local WC = ctx.features.world_context
  local caps = link.cfg.capabilities
  local w = caps.context and caps.context.world
  check(w and #w == 1 and w[1].key == "location" and w[1].description ~= "", "context.world declares location only")
  check(caps.context.characters and #caps.context.characters == 1, "context.characters still declared")

  local real_in_conversation = link.in_conversation
  local talking = false
  link.in_conversation = function() return talking end
  local function start(...) talking = true; link:dispatch("conversation_started", { participants = { ... } }, {}) end
  local function stop() talking = false; link:dispatch("conversation_ended", {}, {}) end
  local reads = 0
  local real_read = ctx.game.world_context
  ctx.game.world_context = function(key) reads = reads + 1; return real_read(key) end
  local function world_updates()
    local out = {}
    for _, m in ipairs(take("context_update")) do
      if m.data.character == nil then out[#out + 1] = m end
    end
    return out
  end

  welcome.world_context = nil
  check(link.state.world_context_enabled("location"), "on before any welcome")
  Game.world.region = "SCL_Main_A"
  take()
  start(AST)
  local u = world_updates()
  local b = u[1] and u[1].data.blocks[1]
  check(#u == 1 and #u[1].data.blocks == 1 and b.key == "location" and b.text == "the Shadow-Cursed Lands"
    and b.priority == 90 and b.ttl == "conversation", "conversation start: the location block")

  WC.tick(10000000)
  check(#world_updates() == 0, "unchanged: nothing sent again")
  Game.world.region = "CTY_Main_A"
  WC.tick(10002000)
  u = world_updates()
  check(#u == 1 and u[1].data.blocks[1].text == "the Lower City of Baldur's Gate", "a new region: sent")
  Game.world.region = "SomeCampLevel"
  WC.tick(10004000)
  u = world_updates()
  check(#u == 1 and u[1].data.blocks[1].text == "", "an unknown region: an empty text removes the block")
  Game.world.region = nil
  local Regions = Use("game/Regions.lua")
  Regions.started("WLD_Main_A")
  WC.tick(10006000)
  u = world_updates()
  check(#u == 1 and u[1].data.blocks[1].text == "the wilds near the Emerald Grove",
    "no GetRegion answer: the last level started")

  -- request_context: the reply carries the location.
  link:dispatch("request_context", {}, { id = "rcw", type = "request_context" })
  local replies = {}
  for _, m in ipairs(take("context_update")) do if m.extra == "rcw" then replies[#replies + 1] = m end end
  check(#replies == 1 and replies[1].data.blocks[1] and replies[1].data.blocks[1].key == "location",
    "request_context: the reply has the location, with reply_to")

  -- Switched off: not gathered, not sent; switched on again: sent at once.
  welcome.world_context = { location = false }
  link:dispatch("settings_changed", { world_context = { location = false } }, {})
  reads = 0
  Game.world.region = "INT_Main_A"
  WC.tick(10008000)
  link:dispatch("request_context", {}, { id = "rcx", type = "request_context" })
  local off = take("context_update")
  check(reads == 0, "location off: not gathered")
  check(#off == 1 and #off[1].data.blocks == 0, "location off: not sent (the reply is empty)")
  welcome.world_context = { location = true }
  link:dispatch("settings_changed", { world_context = { location = true } }, {})
  u = world_updates()
  check(#u == 1 and u[1].data.blocks[1].text == "the Astral Plane", "switched on again: sent at once")

  -- No conversation: nothing is sent; the next conversation gets it all again.
  stop()
  Game.world.region = "BGO_Main_A"
  WC.tick(10010000)
  check(#world_updates() == 0, "no conversation: nothing sent")
  start(AST)
  u = world_updates()
  check(#u == 1 and u[1].data.blocks[1].text == "Rivington, outside Baldur's Gate", "next conversation: sent again")
  stop()

  link.in_conversation = real_in_conversation
  ctx.game.world_context = real_read
  welcome.world_context = nil
  Game.world.region = nil
  take()
end

-- InputState: not allowed at once, allowed after 150 ms stable ------------------------------------------------
do
  local IS = ctx.features.input_state
  local Blockers = Use("game/Blockers.lua")
  take()
  IS.on_connected()
  take()
  Blockers.set("dialog", "dialogue", true)
  local m = take("input_state")
  check(#m == 1 and m[1].data.allowed == false and m[1].data.reason == "dialogue", "not allowed sent at once")
  Blockers.set("dialog", "dialogue", false)
  local t0 = Game.now_ms()
  IS.tick(t0 + 50)
  check(#take("input_state") == 0, "allowed is not sent before 150 ms")
  IS.tick(t0 + 200)
  m = take("input_state")
  check(#m == 1 and m[1].data.allowed == true, "allowed after 150 ms stable")
end

-- GamePause: game_paused at each change, and a clock that stands still ----------------------------------------
do
  local GP = ctx.features.game_pause
  take()
  GP.update(1000)
  Game.state("Running", "Paused")
  local m = take("game_paused")
  check(#m == 1 and m[1].data.paused == true, "game_paused true")
  local before = GP.now()
  GP.update(5000)
  check(GP.now() == before, "the game clock stands still while paused")
  Game.state("Paused", "Running")
  m = take("game_paused")
  check(#m == 1 and m[1].data.paused == false, "game_paused false")
  GP.update(6000)
  check(GP.now() == before + 1000, "the game clock runs again")
end

-- Target: get_target is answered with the character under the cursor, or null ----------------------------------
do
  take()
  Game.hover = nil
  Game.run(200)
  take()
  link:dispatch("get_target", {}, { id = "u_9" })
  local m = take("target")
  check(#m == 1 and m[1].data.who == Use("core/Messages.lua").NULL and m[1].extra == "u_9", "no target: null")
  Game.hover = AST
  Game.run(200)
  take()
  link:dispatch("get_target", {}, { id = "u_10" })
  m = take("target")
  check(#m == 1 and m[1].data.who == AST, "the hovered character")
  Game.hover = nil
  Game.run(200)
end

-- Notifications: ULANA's messages are shown; the mod has none of its own for results ---------------------------
do
  Game.notices = {}
  link:dispatch("notification", { text = "Astarion joined the conversation." }, {})
  check(Game.notices[#Game.notices] == "Astarion joined the conversation.", "notification shown")
  local n = #Game.notices
  local C = ctx.features.commands
  start_talk(SH)
  local id
  link.request = function(_, t, d, cb) id = cb; return record(t, d) end
  C.add(AST)
  if id then id(Use("core/Messages.lua").read_result({ code = "refused:name_present" }), {}) end
  check(#Game.notices == n, "a result shows nothing in game")
  link.request = function(_, t, d) return record(t, d) end
  roster:clear()
  take()
end

-- Auto start (setting autostart_companions): once per load, only when on, connected, allowed and idle ----------
do
  local AutoStart = ctx.features.auto_start
  local C = ctx.features.commands
  local real = { conn = link.is_connected, add = C.add_companions }
  local connected, gathers, last_opts = false, 0, nil
  link.is_connected = function() return connected end
  C.add_companions = function(o) gathers = gathers + 1; last_opts = o; return true end
  roster:clear()

  S:apply({ autostart_companions = false })
  AutoStart.arm(); AutoStart.running(0); connected = true
  AutoStart.tick(5000)
  check(gathers == 0 and not AutoStart.armed(), "auto start off: nothing, disarmed")

  S:apply({ autostart_companions = true })
  AutoStart.arm(); AutoStart.running(1000)
  AutoStart.tick(2000)
  check(gathers == 0 and AutoStart.armed(), "auto start waits for the party to settle")
  AutoStart.tick(5000)
  check(gathers == 1 and last_opts and last_opts.all and last_opts.quiet and last_opts.reason == nil,
    "auto start: every companion, quietly, no reason")
  AutoStart.running(9000); AutoStart.tick(20000)
  check(gathers == 1, "auto start fires once per load")

  connected = false
  AutoStart.arm(); AutoStart.running(0)
  AutoStart.tick(30000)
  check(AutoStart.armed(), "auto start waits for ULANA")
  AutoStart.tick(70000)
  connected = true
  AutoStart.tick(71000)
  check(gathers == 1 and not AutoStart.armed(), "ULANA connected long after the load: no auto start")

  start_talk(SH)
  AutoStart.arm(); AutoStart.running(0); AutoStart.tick(5000)
  check(gathers == 1, "auto start: not when a conversation already runs")
  roster:clear()

  link.is_connected, C.add_companions = real.conn, real.add
  S:apply({ autostart_companions = false })
end

-- Positions in the camera frame: the camera's facing is the line camera -> controlled character.
-- Stub world: Tav (the host) at (0, 0, 0) facing +Z (identity rotation), Astarion at (3, 0, 1).
do
  local P = ctx.features.positions
  local Net = Use("game/Net.lua")
  local function near(a, b) return math.abs(a - b) < 0.02 end
  local function camera(x, y, z)
    Net.reset()
    if x then Game.contexts.server.NetMessage:fire({ Channel = Platform.NET.CAMERA,
      Payload = Platform.encode({ x = x, y = y, z = z }) }) end
  end
  start_talk(AST)
  camera(nil)
  local entries, ref = P.report(HOST)
  local e = entries[1]
  check(ref == "player" and e.camera == nil, "no camera: player reference only")
  check(e and near(e.player.x, 3) and near(e.player.z, 1), "player frame: Astarion right and ahead")
  camera(0, 10, -8)                 -- behind the character
  entries, ref = P.report(HOST)
  e = entries[1]
  check(ref == "camera" and e.camera and near(e.camera.x, 3) and near(e.camera.z, 1),
    "camera behind the character: same sides as the character's frame")
  camera(8, 10, 0)                  -- on the character's right, looking towards -X
  e = P.report(HOST)[1]
  check(e.camera and near(e.camera.x, 1) and near(e.camera.z, -3) and near(e.player.x, 3),
    "camera on the right: Astarion is on the screen's right, near the camera")
  camera(-8, 10, 0)
  e = P.report(HOST)[1]
  check(e.camera and near(e.camera.x, -1) and near(e.camera.z, 3), "camera on the left: Astarion far side, left")
  -- set_spatial_reference when the frame in use changes
  take()
  P.on_connected()
  camera(nil)
  P.tick(Game.now_ms() + 300000)
  local m = take()
  check(m[1] and m[1].type == "set_spatial_reference" and m[1].data.reference == "player"
    and m[2] and m[2].type == "positions" and m[2].data.reference == "player", "set_spatial_reference on a change")
  roster:clear()
  Net.reset()
end

-- Actions: success read from the approval, at once or a moment later; a failure has a roleplay reason ----------
do
  local A = ctx.features.actions
  local sh = Game.find("Shadowheart")
  start_talk(SH)
  local function act(name)
    take()
    A.handle({ action = name, actor = "Shadowheart" }, { id = "u_1" })
  end
  local start = sh.approval
  Game.approval_mode = nil
  act("offended")
  local r = take("action_result")
  check(#r == 1 and r[1].data.success == true and r[1].extra == "u_1" and sh.approval == start - 3,
    "offended at once: success, -3")
  Game.approval_mode = "late"
  act("forgiven")
  check(#take("action_result") == 0, "late change: no answer yet")
  Game.apply_late()
  A.tick(Game.now_ms() + 1000)
  r = take("action_result")
  check(#r == 1 and r[1].data.success == true and sh.approval == start - 1, "late change: success after the check")
  Game.approval_mode = "never"
  act("offended")
  A.tick(Game.now_ms() + 1000)
  r = take("action_result")
  check(#r == 1 and r[1].data.success == false and r[1].data.reason == "Shadowheart cannot do that now.",
    "no change: failure with a roleplay reason")
  Game.approval_mode = nil
  welcome.enabled_actions = {}
  act("forgiven")
  r = take("action_result")
  check(#r == 1 and r[1].data.success == false, "an action ULANA did not enable fails")
  welcome.enabled_actions = { "forgiven", "offended" }
  roster:clear()
end

-- Vanilla dialogue blacklist (entries separated by ';', a line containing one, case ignored) -------------------
do
  local VL = ctx.features.vanilla_lines
  check(S:get("vanilla_dialogue_blacklist") == "Leave.", "blacklist default: Leave.")
  check(VL.blacklisted("Leave.") and VL.blacklisted("LEAVE.") and not VL.blacklisted("Hello there."), "Leave. blacklisted")
  S:apply({ vanilla_dialogue_blacklist = "" })
  check(not VL.blacklisted("Leave."), "empty blacklist: every line is sent")
  S:apply({ vanilla_dialogue_blacklist = " the Absolute ;; ;Hmm." })
  check(VL.blacklisted("Praise the absolute!") and VL.blacklisted("HMM.") and not VL.blacklisted("Leave."),
    "entries trimmed, empty ones dropped")
  S:apply({ vanilla_dialogue_blacklist = "Leave." })
end

-- Lifecycle: the main menu and closing say goodbye without an end_conversation; a save is a fact ----------------
do
  for k, v in pairs(real_link) do link[k] = v end
  take()
  local stops = {}
  local real_stop = link.stop
  link.stop = function(self, reason) stops[#stops + 1] = reason; return real_stop(self, reason) end
  local before = link:session()
  Game.state("Running", "LoadLevel")
  Game.session_loaded()
  Game.state("Sync", "Running")
  check(#stops == 0 and link:session() == before, "a change of region keeps the game session (no goodbye)")
  Game.state("Running", "UnloadSession")
  check(stops[1] == "main_menu", "main menu: goodbye_ULANA main_menu")
  Game.session_loaded()
  Game.state("LoadSession", "Running")
  check(link:session() ~= nil, "a new game session after the load")
  Game.contexts.server.Shutdown:fire({})
  check(stops[2] == "game_closing", "closing: goodbye_ULANA game_closing")
  link.stop = real_stop
end

-- Every Osiris function the mod uses exists in the game's story header with the arity the mod assumes.
-- BG3_STORY_HEADER: the path to story_header.div (extracted from the game's data: Mods/GustavX/Story/RawFiles).
local header_path = os.getenv("BG3_STORY_HEADER")
local hf = header_path and io.open(header_path, "rb")
if hf then
  local header = hf:read("a")
  hf:close()
  local function arity(name)
    local args = header:match("\n[a-z]+ " .. name .. "(%b())")
    if not args then return nil end
    local n = 0
    for _ in args:gmatch("%(%u+%)") do n = n + 1 end
    return n, header:match("\n([a-z]+) " .. name .. "%(")
  end
  local uses = {
    -- events (listener arity = all parameters)
    KilledBy = 4, Died = 1, DownedChanged = 2, EnteredCombat = 2, LeftCombat = 2, CombatEnded = 1, LongRestStarted = 0,
    LongRestFinished = 0, LeveledUp = 1, AutomatedDialogStarted = 2, DialogStarted = 2, DialogActorJoined = 4,
    DialogEnded = 2, AutomatedDialogEnded = 2, DialogRequestFailed = 2, CharacterCreationStarted = 0,
    CharacterCreationFinished = 0, CharacterJoinedParty = 1, UsingSpellOnTarget = 6, CastedSpell = 5,
    -- queries / calls (all parameters, [out] included)
    GetHostCharacter = 1, IsCharacter = 2, IsDead = 2, HasActiveStatus = 3, GetPosition = 4, GetDistanceTo = 3,
    GetDisplayName = 2, GetEquippedItem = 3, GetGender = 3, GetRace = 3, IsInCombat = 2,
    ShowNotification = 2, HasSpell = 3, AddSpell = 4, RemoveSpell = 3, ChangeApprovalRating = 5, GetApprovalRating = 3, IsEnemy = 3, SteerTo = 3,
    LookAtEntity = 3, SpeakerGetDialog = 4, GetRegion = 2,
    AttackedBy = 7, RemovedFrom = 2, AddedTo = 3, ApprovalRatingChangeAttempt = 5, LevelGameplayStarted = 2,
  }
  for name, n in pairs(uses) do
    local got = arity(name)
    check(got == n, "Osiris " .. name .. " has " .. n .. " parameters (header: " .. tostring(got) .. ")")
  end
else
  print("note: BG3 story header not found (set BG3_STORY_HEADER), Osiris signatures not checked")
end

-- Spell icons (tools/make_icons.py): each spell's icon is in the atlas, with its tooltip and controller DDS.
do
  local atlas = read("mod/ULANA_BG3/Public/ULANA_BG3/GUI/ULANA_BG3_Icons.lsx")
  local uuid = atlas:match('id="UUID" type="FixedString" value="([^"]+)"')
  local bank = read("mod/ULANA_BG3/Public/ULANA_BG3/Content/UI/[PAK]_UI/_merged.lsx")
  check(uuid and bank:find(uuid, 1, true), "atlas texture resource matches the atlas UUID")
  local path = atlas:match('id="Path" type="string" value="([^"]+)"')
  check(path and io.open("mod/ULANA_BG3/Public/ULANA_BG3/" .. path, "rb") ~= nil, "atlas DDS exists")
  check(bank:find('"Public/ULANA_BG3/' .. path .. '"', 1, true), "texture resource points at the atlas DDS")
  for icon in stats:gmatch('data "Icon" "([^"]+)"') do
    check(icon:match("^ULANA_"), "spell icon " .. icon .. " is one of the mod's own")
    check(atlas:find('value="' .. icon .. '"', 1, true), icon .. " in the atlas")
    for _, dir in ipairs({ "Tooltips/Icons", "ControllerUIIcons/skills_png" }) do
      local f = io.open("mod/ULANA_BG3/Public/Game/GUI/Assets/" .. dir .. "/" .. icon .. ".DDS", "rb")
      check(f and f:read(4) == "DDS ", icon .. " " .. dir .. " DDS")
      if f then f:close() end
    end
  end
end


-- Static checks of the source ----------------------------------------------------------------------------------
local LUA = "mod/ULANA_BG3/Mods/ULANA_BG3/ScriptExtender/Lua/"
local files = {}
local d = io.popen('dir /b /s "mod\\ULANA_BG3\\Mods\\ULANA_BG3\\ScriptExtender\\Lua\\*.lua"')
for line in d:lines() do files[#files + 1] = line end
d:close()
check(#files >= 40, "mod Lua files found")
local function rel(path) return (path:gsub("\\", "/"):match("ScriptExtender/Lua/(.*)$")) end
for _, path in ipairs(files) do
  local src = read(path)
  local name = rel(path)
  local code = src:gsub("%-%-[^\n]*", "")
  check(not code:find("[^%w_.]os%.") and not code:find("[^%w_.]io%."), name .. ": no os.* / io.*")
  check(not code:find("math%.random"), name .. ": no math.random")
  check(not code:find("[^%w_.]utf8%."), name .. ": no utf8.* (the Script Extender's Lua has no utf8 library)")
  check(src:find("SPDX%-License%-Identifier: MIT"), name .. ": MIT notice")
  check(load(src, name) ~= nil, name .. ": compiles")
  -- Layering: core/ knows no game; features/ reach the game only through ctx.game; only link/ uses the SDK.
  local top = name:match("^([^/]+)/")
  if top == "core" then
    check(not code:find("Ext%.") and not code:find("Osi[%.%[]") and not code:find('Use%("game/')
      and not code:find('Use%("link/') and not code:find('Use%("features/'), name .. ": core uses no game API")
  elseif top == "features" then
    check(not code:find("Ext%.") and not code:find("Osi[%.%[]") and not code:find('Use%("game/')
      and not code:find('Use%("link/'), name .. ": features use the game through the adapter only")
  end
  if top ~= "link" then check(not code:find('link/ulana%.lua') or name == "entry/Server.lua",
    name .. ": the SDK is used by link/ only") end
end

-- Clean source: no owners, dates, spec ids or document paths in code, comments, build scripts and tests.
do
  local sources = {}
  for _, p in ipairs(files) do sources[#sources + 1] = p end
  for _, pat in ipairs({ "tests\\*.lua", "tools\\*.ps1", "tools\\*.py" }) do
    local h = io.popen('dir /b /s "' .. pat .. '" 2>nul')
    for line in h:lines() do sources[#sources + 1] = line end
    h:close()
  end
  local bad = {
    { "%s%(owner%)", "an owner reference" }, { "[Oo]wner decision", "an owner reference" },
    { "[Oo]wner'?s? %a+ed%f[%W]", "an owner reference" },
    { "%f[%d]20%d%d%-%d%d%-%d%d%f[%D]", "a date" },
    { "%f[%w]FR%-%d", "a spec id" }, { "%f[%w]C%-%d%d?%f[%D]", "a spec id" }, { "%f[%w]R%-%d", "a spec id" },
    { "%f[%w]S%-%d%f[%D]", "a spec id" }, { "%f[%w]Q%d+%f[%W]", "a question id" },
    { "[%w_%-]+%.md%f[%W]", "a document path" }, { "specs/", "a document path" }, { "docs/", "a document path" },
  }
  for _, path in ipairs(sources) do
    local src = read(path)
    local name = path:gsub("\\", "/"):match("ULANA%-BG3%-Mod/(.*)$") or path
    if not name:find("third_party/", 1, true) then
      for _, b in ipairs(bad) do
        for hit in src:gmatch(b[1]) do
          -- The test's own patterns are not hits; the build names the files it ships.
          local shipped = hit == "README.md"
          if not shipped and name ~= "tests/unit/test_game.lua" then
            check(false, name .. ": " .. b[2] .. " (" .. hit .. ")")
            break
          end
        end
      end
    end
  end
end

print(string.format("%d checks, %d failed", count, failures))
print(failures == 0 and "UNIT TESTS OK" or "UNIT TESTS FAILED")
os.exit(failures == 0 and 0 or 1)
