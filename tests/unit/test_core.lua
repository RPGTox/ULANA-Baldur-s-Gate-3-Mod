-- SPDX-License-Identifier: MIT
-- The game-free modules (core/ and link/) without the game: keys, settings, roster, ids, geometry, capabilities,
-- texts, and the link to ULANA over an in-memory bridge.
--   lua53 tests/unit/test_core.lua        (from the repository root)

local Off = dofile("tests/support/offline.lua")
local Use = Off.Use

local failures, count = 0, 0
local function check(cond, what)
  count = count + 1
  if not cond then print("FAIL " .. what); failures = failures + 1 end
end

-- Keys -------------------------------------------------------------------------------------------------------
local Keys = Use("core/Keys.lua")
local codes = function(code) if code == "KeyG" then return { "G" } elseif code == "Digit5" then return { "NUM_5" } end end
local b = Keys.bind("Ctrl+KeyG", codes)
check(b and b.ctrl and not b.shift and b.names.G, "Ctrl+KeyG binds")
check(Keys.matches(b, "G", { ctrl = true }), "Ctrl+G matches")
check(not Keys.matches(b, "G", {}), "G alone does not match")
check(not Keys.matches(b, "G", { ctrl = true, shift = true }), "Ctrl+Shift+G does not match")
check(Keys.parse("Ctrl") == nil and Keys.parse("") == nil and Keys.parse("Nope") == nil, "unusable key texts")
local g = Keys.bind("AltGr+KeyG", codes)
check(g and g.altgr and not g.alt and not g.ctrl and g.names.G, "AltGr+KeyG binds")
check(Keys.matches(g, "G", { altgr = true }), "Alt Gr+G matches")
check(not Keys.matches(g, "G", {}) and not Keys.matches(g, "G", { alt = true })
  and not Keys.matches(g, "G", { ctrl = true, alt = true }), "G, Alt+G and Ctrl+Alt+G are not Alt Gr+G")
check(not Keys.matches(Keys.bind("Alt+KeyG", codes), "G", { altgr = true }), "Alt Gr+G is not Alt+G")
check(Keys.parse("Hyper+KeyG") == nil and Keys.parse("AltGr") == nil, "an unknown or lone modifier is refused")
check(Keys.parse("F24") and not Keys.parse("F25"), "F keys up to 24")
check(Keys.bind("KeyQ", codes) == nil, "a key the game cannot name does not bind")

-- Manifest ---------------------------------------------------------------------------------------------------
local Manifest = Use("core/Manifest.lua")
local ids = {}
for _, d in ipairs(Manifest.settings) do
  check(not ids[d.id], d.id .. " declared once")
  ids[d.id] = true
  check(d.id:match("^[a-z0-9_]+$") and #d.id <= 40, d.id .. ": id format")
  check(type(d.label) == "string" and d.label ~= "" and type(d.description) == "string"
    and d.description:match("^%u.*%.$"), d.id .. ": label and a one-sentence description")
end
for cmd, id in pairs(Manifest.KEY_COMMANDS) do
  check(ids[id] and Manifest.setting(id).type == "key", cmd .. " has its key setting " .. id)
end
local shared = {
  add_key = "Add to Conversation", remove_key = "Remove from Conversation",
  end_key = "End Conversation", add_companions_key = "Add Companions to Conversation",
}
for id, want in pairs(shared) do
  local d = Manifest.setting(id)
  check(d and d.label == want and d.default == "", id .. ": shared label, not assigned by default")
end
check(Manifest.setting("add_companions_radius_m").default == 50.0, "add_companions_radius_m default 50")
check(Manifest.setting("earshot_m").default == 100.0 and Manifest.setting("earshot_m").min == 0, "earshot_m 100, 0 = off")
check(Manifest.setting("positions_hz").min == 5 and Manifest.setting("positions_hz").max == 10, "positions_hz 5-10")
local react = {}
for _, e in ipairs(Manifest.events) do react[e.kind] = e.react end
check(react.combat == true and react.participant_death == true and react.participant_downed == true
  and react.participant_kill == false and react.participant_hit == false, "react suggestions")
check(react.out_of_earshot == nil and react.hit == nil, "no out_of_earshot or hit kind")

-- Settings ---------------------------------------------------------------------------------------------------
local Settings = Use("core/Settings.lua")
local S = Settings.new(Manifest.settings, { valid_key = function(t) return Keys.bind(t, codes) ~= nil end })
local changed
S:on_change(function(c) changed = c end)
S:apply({ add_key = "Ctrl+KeyG" })
check(S:get("add_key") == "Ctrl+KeyG", "a key the player chose is applied")
S:apply({ add_companions_radius_m = 500, positions_hz = 7.6, give_spells = false, add_key = "Nope", unknown = 1 })
check(S:get("add_companions_radius_m") == 100.0 and math.type(S:get("add_companions_radius_m")) == "float",
  "float clamped to max")
check(S:get("positions_hz") == 8 and math.type(S:get("positions_hz")) == "integer", "int rounded")
check(S:get("give_spells") == false, "bool applied")
check(S:get("add_key") == "Ctrl+KeyG", "an unusable key is ignored")
check(changed and changed.give_spells and not changed.add_key and not changed.unknown, "listeners get the changed ids")
changed = nil
S:apply({ give_spells = false })
check(changed == nil or next(changed) == nil, "nothing changed: no change reported")

-- Roster -----------------------------------------------------------------------------------------------------
local Roster = Use("core/Roster.lua")
local R = Roster.new{ exclude = function(w) return w == "Tav" end }
check(not R:active() and R:count() == 0, "roster starts empty")
R:apply("conversation_started", { participants = { "S_Ast_1", "Tav", "Shadowheart" } })
check(R:active() and R:count() == 2, "the player is not a tracked participant")
check(R:has({ unique_id = "s_ast_1", name = "Astarion" }) and R:has({ name = "Shadowheart" }), "found by id or name")
check(R:who_of({ unique_id = "S_AST_1" }) == "S_Ast_1", "who_of gives ULANA's address")
R:apply("character_removed", { who = "Shadowheart" })
check(R:count() == 1 and not R:has("shadowheart"), "character_removed")
R:apply("character_added", { who = "Gale" })
check(R:list()[2] == "Gale", "joined order kept")
R:apply("conversation_ended", {})
local ids = { ["S_Ast_1"] = "S_Ast_1", Astarion = "S_Ast_1" }
local R2 = Roster.new{ identify = function(w) return ids[w] end }
R2:apply("conversation_started", { participants = { "Astarion" } })
R2:apply("character_added", { who = "S_Ast_1" })
check(R2:count() == 1, "a participant named by name, then by id, is one participant")
check(R2:list()[1] == "S_Ast_1" and R2:who_of("Astarion") == "S_Ast_1", "participants are named by their unique id")
check(R2:remove("S_Ast_1") and R2:count() == 0, "removed by either address")
check(not R:active() and R:count() == 0, "conversation_ended clears")

-- Ids, addresses, geometry, capabilities, texts -------------------------------------------------------------
local Session = Use("core/Session.lua")
local a, b2 = Session.new_id("bg", 1000, 77, 1), Session.new_id("bg", 1000, 77, 2)
check(Session.valid(a) and a ~= b2 and a:sub(1, 2) == "bg", "session ids")
local Address = Use("core/Address.lua")
check(Address.of({ unique_id = "X_1", name = "X" }) == "X_1" and Address.of({ name = "X" }) == "X", "address of")
check(Address.matches(" astarion ", { name = "Astarion" }), "addresses match trimmed, case ignored")
local Geometry = Use("core/Geometry.lua")
local q = Geometry.yaw_towards(1, 0)           -- facing +X
local x, _, z = Geometry.rotate_inverse(q, 1, 0, 0)
check(math.abs(x) < 1e-6 and math.abs(z - 1) < 1e-6, "a point ahead is +Z in the frame")
check(Geometry.yaw_towards(0.01, 0.01) == nil, "no facing for a tiny vector")
local Capabilities = Use("core/Capabilities.lua")
local caps = Capabilities.merge({ { events = { { kind = "a" } } }, { events = { { kind = "b" } }, input_state = true },
                                  { positions = { camera = true } }, { positions = { reference = "camera" } } })
check(#caps.events == 2 and caps.input_state and caps.positions.camera and caps.positions.reference == "camera",
  "capabilities merged")
local Texts = Use("core/Texts.lua")
check(Texts.reason("killed_by", "Gale", "a goblin") == "Gale was killed by a goblin.", "reason text")
check(Texts.say("none_close", "companion"):find("companion", 1, true), "local text")

-- Link: handshake, requests and results, kept facts, stop ----------------------------------------------------
local Link = Use("link/Link.lua")
local br = Off.bridge()
local n = 0
local link = Link.new{ sdk = Use("link/ulana.lua"), io = br.io,
                       new_session_id = function() n = n + 1; return "bgt" .. n end }
link:start("bg3", Manifest.MOD_VERSION, { input_state = true }, "file", "ulana")
local connected = 0
link:on_connected(function() connected = connected + 1 end)
local sess = link:new_session()
check(link:request("end_conversation", {}) == nil, "no request while not connected")
link:fact("game_paused", { paused = true })                 -- kept for the connection
link:fact("game_paused", { paused = false })                -- the latest one wins
link:tick()
local out = br.sent()
check(#out == 1 and out[1].type == "hello_ULANA" and out[1].session == sess, "hello_ULANA first")
local hello_id = out[1].id
br.ulana(sess, "welcome", { server = "ULANA", protocol = 1, tracked_events = { combat = true }, mod_settings = { give_spells = false },
                            enabled_actions = { "forgiven" } }, hello_id)
Off.clock = Off.clock + 600
link:tick()
check(link:is_connected() and connected == 1, "connected after welcome")
check(link.state.tracked("combat") and not link.state.tracked("spell"), "tracked events")
check(link.state.action_enabled("forgiven") and not link.state.action_enabled("offended"), "enabled actions")
check(link.state.mod_settings().give_spells == false and link.state.game_subtitles() == "game_only", "welcome state")
local got
local id = link:request("end_conversation", {}, function(r) got = r end)
Off.clock = Off.clock + 200
link:tick()
out = br.sent()
local paused, ended = nil, nil
for _, e in ipairs(out) do
  if e.type == "game_paused" then paused = e end
  if e.type == "end_conversation" then ended = e end
end
check(paused and paused.data.paused == false, "the latest kept fact is sent on connecting")
check(ended and ended.id == id, "request written")
br.ulana(sess, "result", { code = "ignored:no_conversation" }, id)
Off.clock = Off.clock + 100
link:tick()
check(got and got.code == "ignored:no_conversation", "the result reaches its request's callback")
local seen
link:on("settings_changed", function(d) seen = d end)
br.ulana(sess, "settings_changed", { mod_settings = { look_at = false } })
Off.clock = Off.clock + 600
link:tick()
check(seen and seen.mod_settings.look_at == false, "handlers get their messages")
local protocol = Use("core/Log.lua").lines("protocol")
check(#protocol >= 5, "every message is in the protocol log")
local disconnected = 0
link:on_disconnected(function() disconnected = disconnected + 1 end)
link:stop("main_menu")
out = br.sent()
check(out[#out] and out[#out].type == "goodbye_ULANA" and out[#out].data.reason == "main_menu", "goodbye_ULANA")
check(not link:is_connected() and disconnected == 1, "stopped")
local s2 = link:new_session()
check(s2 ~= sess, "a new session id per game session")

print(string.format("%d checks, %d failed", count, failures))
print(failures == 0 and "CORE TESTS OK" or "CORE TESTS FAILED")
os.exit(failures == 0 and 0 or 1)
