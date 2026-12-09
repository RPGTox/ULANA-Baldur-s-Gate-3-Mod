-- SPDX-License-Identifier: MIT
-- Every message the mod builds, checked against ULANA's protocol schemas (the folder named by ULANA_DIR, else
-- Documents/ULANA). Runs without the game.
--   lua53 tests/unit/test_messages.lua        (from the repository root)

local json = dofile("third_party/ulana_sdk/tests/json.lua")
local Schema = dofile("tests/support/schema.lua")

local LUA_DIR = "mod/ULANA_BG3/Mods/ULANA_BG3/ScriptExtender/Lua/"
local loaded = {}
function Use(path)
  if loaded[path] == nil then loaded[path] = dofile(LUA_DIR .. path) or true end
  return loaded[path]
end

local ulana = os.getenv("ULANA_DIR") or ((os.getenv("USERPROFILE") or "") .. "/Documents/ULANA")
local SCHEMAS = ulana:gsub("\\", "/") .. "/protocol/schemas"
if not io.open(SCHEMAS .. "/envelope.schema.json", "rb") then
  print("ULANA's protocol schemas not found at " .. SCHEMAS .. " (set ULANA_DIR)")
  os.exit(1)
end

local Messages = Use("core/Messages.lua")
local Facts = Use("core/Facts.lua")
local Manifest = Use("core/Manifest.lua")
local Texts = Use("core/Texts.lua")

local failures, count = 0, 0
local function check(cond, what)
  count = count + 1
  if not cond then print("FAIL " .. what); failures = failures + 1 end
end

-- The JSON the game would write, decoded again: what ULANA reads. The game's encoder writes Messages.NULL as
-- null (checked in game by the self-test and in test_game); here it stands for null in the validator.
local NULL = Messages.NULL
local function on_wire(v)
  return json.decode(json.encode(v))
end

local schemas = {}
local function valid(name, data, what)
  schemas[name] = schemas[name] or Schema.load(SCHEMAS, name, json.decode)
  local ok, err = Schema.validate(schemas[name], on_wire(data), NULL)
  check(ok, (what or name) .. " matches its schema" .. (ok and "" or (": " .. tostring(err))))
end
local function invalid(name, data, what)
  schemas[name] = schemas[name] or Schema.load(SCHEMAS, name, json.decode)
  check(not Schema.validate(schemas[name], on_wire(data), NULL), what .. " is rejected by the schema")
end

local tav = Facts.new{ name = "Tav", gender = "female", unique_id = "Tav_a0000000-0000-4000-8000-000000000001",
                       race = "Half-Elf", is_player = true,
                       context = { Messages.context_block("equipment", "Wields Longsword (main hand). Wears Studded Leather Armour.") } }
local ast = Facts.new{ name = "Astarion", gender = "male", unique_id = "S_Player_Astarion_c7c13742",
                       race = "High Elf", is_player = false, distance_m = 3.16, trust = "friend",
                       context = { Messages.context_block("equipment", "") } }
local gob = Facts.new{ name = 'Bad "Goblin" <b>x</b>', gender = "it", trust = "nemesis", unique_id = "S_GOB_1" }

-- Facts ------------------------------------------------------------------------------------------------------
check(gob.name == "Bad Goblin x" and gob.gender == "other" and gob.trust == nil, "facts are cleaned")
check(Facts.new{ name = "" }.name == "Stranger" or Facts.new{ name = "" }.name ~= nil, "a nameless character is named")
local long = Facts.clean_name(string.rep("é", 150))
check(utf8.len(long) == Facts.NAME_MAX, "names are cut to " .. Facts.NAME_MAX .. " code points")
check(Facts.clean_name("\1\2  ") == nil, "a name of control characters is no name")

-- Game -> ULANA ----------------------------------------------------------------------------------------------
valid("add_character", Messages.add_character({ ast }), "add_character (player command, no reason)")
valid("add_character", Messages.add_character({ ast, gob }, "Astarion and the goblin wander over."),
  "add_character with a reason")
valid("remove_character", Messages.remove_character({ ast.unique_id }), "remove_character")
valid("remove_character", Messages.remove_character({ ast.unique_id }, Texts.reason("out_of_earshot", "Astarion")),
  "remove_character with a reason")
valid("end_conversation", Messages.end_conversation(), "end_conversation (player command)")
valid("end_conversation", Messages.end_conversation(Texts.reason("killed_by", "Tav", "a goblin")),
  "end_conversation with a reason")
valid("characters_update", Messages.characters_update({ tav, ast, gob }), "characters_update with equipment context")
check(Facts.wire(Facts.new{ name = "X", flags = { "party" } }).flags == nil, "no character flags on the wire")
check(Facts.signature({ tav }) ~= Facts.signature({ Facts.new{ name = "Tav", gender = "female",
  unique_id = tav.unique_id, race = "Half-Elf", is_player = true } }), "a change of context changes the signature")
valid("context_update", Messages.context_update(nil, {}), "context_update (empty world reply)")
valid("context_update", Messages.context_update(ast.unique_id, { Messages.context_block("equipment", "Wields Dagger (main hand).", 40, "conversation") }),
  "context_update about a character")
valid("player_changed", Messages.player_changed(tav.unique_id, ast, true))
valid("player_changed", Messages.player_changed(nil, ast, nil), "player_changed without old / near")
local entry = { who = ast.unique_id, player = { x = 3, y = 0, z = 1 }, camera = { x = 1, y = 0, z = -3 }, distance_m = 3.2 }
valid("positions", Messages.positions({ entry }, "camera"))
valid("positions", Messages.positions({ { who = ast.unique_id, player = { x = 0.5, y = 0, z = 2 } } }, "player"),
  "positions in the player frame")
valid("set_spatial_reference", Messages.set_spatial_reference("camera"))
valid("set_spatial_reference", Messages.set_spatial_reference("player"), "set_spatial_reference player")
valid("input_state", Messages.input_state(true), "input_state allowed")
valid("input_state", Messages.input_state(false, "dialogue"), "input_state not allowed")
valid("game_paused", Messages.game_paused(true))
valid("game_saved", Messages.game_saved("bg1-save1", 123456))
valid("game_event", Messages.game_event("A fight breaks out around Tav!", "combat"))
valid("target", Messages.target(ast.unique_id), "target")
valid("target", Messages.target(nil), "target null")
valid("action_result", Messages.action_result("forgiven", "Astarion", true), "action_result success")
valid("action_result", Messages.action_result("offended", "Astarion", false, Texts.reason("cannot", "Astarion")),
  "action_result failure with a roleplay reason")
valid("vanilla_line", Messages.vanilla_line(ast.unique_id, "Darling, really?"))
valid("vanilla_line", Messages.vanilla_line(ast.unique_id, "Darling, really?", tav.unique_id), "vanilla_line to someone")
invalid("target", {}, "a target without who")
for _, e in ipairs(Manifest.events) do
  check(e.kind:match("^[a-z0-9_]+$") ~= nil, "event kind " .. e.kind .. " is lower case")
end

-- Every roleplay reason is a full sentence.
for id in pairs(Texts.REASON) do
  local s = Texts.reason(id, "Astarion", "a goblin")
  check(s:match("^%u") and s:match("[%.!]$"), "reason " .. id .. " is a sentence: " .. s)
end

-- ULANA -> game readers --------------------------------------------------------------------------------------
local r = Messages.read_result({ code = "done", items = { { who = "a", code = "ignored:already_in" } } })
check(r.code == "done" and r.done and r.items[1].code == "ignored:already_in", "read_result")
check(Messages.read_result({}).code ~= nil, "read_result tolerates an empty result")
check(Messages.read_action({ action = "forgiven", actor = "Astarion" }).action == "forgiven", "read_action")
check(Messages.read_action({ action = "forgiven" }) == nil, "read_action needs an actor")
check(Messages.read_look_at({ actor = "a", target = "b" }).target == "b", "read_look_at")
check(Messages.read_notification({ text = "Hello" }).text == "Hello", "read_notification")
check(Messages.read_notification({ text = "" }) == nil, "an empty notification is nothing")
local n = Messages.read_nearby_npcs({})
check(n and n.npcs == 6 and n.interval_s == 30 and n.radius_m == 20, "nearby_npcs defaults")

-- Event declarations (hello_ULANA.capabilities.events) ------------------------------------------------------
local kinds = {}
for _, e in ipairs(Manifest.events) do kinds[#kinds + 1] = e.kind end
local decl = Manifest.event_declarations(kinds)
local hello = Schema.load(SCHEMAS, "hello_ULANA", json.decode)
local ok, err = Schema.validate(hello, on_wire({ game_id = "bg3", mod_version = Manifest.MOD_VERSION, protocol = 1,
  game_session = "bg1", capabilities = { events = decl, actions = Manifest.actions, input_state = true,
  game_paused = true, target_query = true, notifications = true, positions = { camera = true, reference = "camera" },
  look_at = true, vanilla_lines = true, player_changed = true, reports_saves = true,
  context = { characters = { { key = "equipment", description = "What the character wields and wears." } } } } }), NULL)
check(ok, "hello_ULANA with every capability matches its schema" .. (ok and "" or (": " .. tostring(err))))
for _, e in ipairs(decl) do
  check(e.description:match("^%u.*%.$") ~= nil, e.kind .. ": the description is one sentence")
end

print(string.format("%d checks, %d failed", count, failures))
print(failures == 0 and "MESSAGE TESTS OK" or "MESSAGE TESTS FAILED")
os.exit(failures == 0 and 0 or 1)
