-- SPDX-License-Identifier: MIT
-- A stand-in for the Baldur's Gate 3 Script Extender (Ext.*) and Osiris (Osi.*), enough to run the mod's
-- server and client scripts outside the game with Lua 5.3. The file bridge goes to a real folder, so
-- fake_game --as-ulana can play ULANA's side.
--
-- Usage (from the repository root):
--   local Game = dofile("tests/support/stub_game.lua")
--   Game.setup{ bridge_root = "<folder>" }   -- the folder that holds ulana/to_ulana and ulana/from_ulana
--   Game.load_mod()                         -- runs BootstrapServer.lua and BootstrapClient.lua

local json = dofile("third_party/ulana_sdk/tests/json.lua")

local Game = {}

local LUA_DIR = "mod/ULANA_BG3/Mods/ULANA_BG3/ScriptExtender/Lua/"
local SDK = "third_party/ulana_sdk/ulana.lua"

Game.notices = {}        -- texts shown with ShowNotification
Game.broadcasts = {}     -- server -> client net messages
Game.calls = {}          -- Osiris calls the mod made: { name, args... }
Game.log_lines = {}
Game.items = {
  potion = "POT_Potion_Healing_A_000_9a1b2c3d-0000-4000-8000-00000000a001",
  longsword = "WPN_Longsword_9a1b2c3d-0000-4000-8000-00000000a002",
  shield = "ARM_Shield_9a1b2c3d-0000-4000-8000-00000000a003",
  longbow = "WPN_Longbow_9a1b2c3d-0000-4000-8000-00000000a004",
  armour = "ARM_StuddedLeather_9a1b2c3d-0000-4000-8000-00000000a005",
  dagger = "WPN_Dagger_9a1b2c3d-0000-4000-8000-00000000a006",
  barrel = "BarrelExplosive_9a1b2c3d-0000-4000-8000-00000000a007",
}
Game.item_names = {
  [Game.items.potion] = "h_Potion of Healing", [Game.items.longsword] = "h_Longsword",
  [Game.items.shield] = "h_Wooden Shield", [Game.items.longbow] = "h_Longbow",
  [Game.items.armour] = "h_Studded Leather Armour", [Game.items.dagger] = "h_Dagger",
  [Game.items.barrel] = "h_Explosive Barrel",
}
-- Items one can equip carry these entity components (an explosive barrel has none).
Game.item_components = {
  [Game.items.longsword] = { "Weapon", "Equipable" }, [Game.items.longbow] = { "Weapon", "Equipable" },
  [Game.items.dagger] = { "Weapon", "Equipable" }, [Game.items.shield] = { "Equipable" },
  [Game.items.armour] = { "Equipable" },
}

---------------------------------------------------------------------------------------------------------------
-- The world
---------------------------------------------------------------------------------------------------------------

local function char(guid, name, gender, race, x, z, extra)
  local c = { guid = guid, name = name, gender = gender, race = race, x = x, y = 0, z = z, dead = false,
              downed = false, party = false, combat = false, spells = {}, approval = nil }
  for k, v in pairs(extra or {}) do c[k] = v end
  return c
end

Game.world = {
  host = "Tav_a0000000-0000-4000-8000-000000000001",
  chars = {},
  region = nil,         -- what GetRegion answers (nil: the last LevelGameplayStarted level counts)
}

local function add(c) Game.world.chars[c.guid] = c; return c end

add(char("Tav_a0000000-0000-4000-8000-000000000001", "Tav", "Female", "HalfElf", 0, 0, { party = true, custom = "Tav",
  equipment = { MeleeMainHand = Game.items.longsword, MeleeOffHand = Game.items.shield,
                RangedMainHand = Game.items.longbow, Breast = Game.items.armour } }))
add(char("S_Player_Astarion_c7c13742-bacd-460a-8f65-f864fe41f255", "Astarion", "Male", "HighElf", 3, 1,
  { party = true, approval = 0 }))
add(char("S_Player_ShadowHeart_3ed74f06-3c60-42dc-83f6-f034cb47c679", "Shadowheart", "Female", "HalfElf", -2, 2,
  { party = true, approval = 0 }))
add(char("S_Player_Laezel_58a69333-40bf-8358-1d17-fff240d7fb12", "Lae'zel", "Female", "Githyanki", 40, 40,
  { party = true, approval = 0 }))
add(char("S_GLO_Volo_2af25a85-5b9a-4794-85d3-0bd4c4d262fa", "Volo", "Male", "Human", 5, -3))
add(char("S_GOB_Goblin_11111111-2222-4333-8444-555555555555", "Goblin", "Male", "Goblin", 8, 8, { hostile = true }))

function Game.find(name)
  for _, c in pairs(Game.world.chars) do
    if c.name == name then return c end
  end
  error("no character " .. name)
end

local function by_guid(g)
  if type(g) ~= "string" then return nil end
  local u = g:match("(%x+%-%x+%-%x+%-%x+%-%x+)$")
  for guid, c in pairs(Game.world.chars) do
    if guid == g or (u and guid:sub(-36) == u) then return c end
  end
  return nil
end

---------------------------------------------------------------------------------------------------------------
-- Clock
---------------------------------------------------------------------------------------------------------------

local clock0 = os.clock()
function Game.now_ms()
  return math.floor((os.clock() - clock0) * 1000)
end

---------------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------------

local function event()
  local e = { subs = {} }
  function e:Subscribe(fn) self.subs[#self.subs + 1] = fn end
  function e:fire(arg)
    for _, fn in ipairs(self.subs) do fn(arg or {}) end
  end
  return e
end

-- Two contexts: each bootstrap gets its own Ext.Events table.
local contexts = {
  server = { SessionLoaded = event(), GameStateChanged = event(), Tick = event(), NetMessage = event(),
             Shutdown = event() },
  client = { SessionLoaded = event(), GameStateChanged = event(), Tick = event(), NetMessage = event(),
             KeyInput = event() },
}
Game.contexts = contexts

local osiris = {}          -- name -> { fn, ... }

function Game.osiris(name, ...)
  for _, fn in ipairs(osiris[name] or {}) do fn(...) end
end

---------------------------------------------------------------------------------------------------------------
-- Osi
---------------------------------------------------------------------------------------------------------------

local function record(name, ...)
  Game.calls[#Game.calls + 1] = { name, ... }
end

local Osi = {}

Osi.DB_Players = { Get = function()
  local rows = {}
  for g, c in pairs(Game.world.chars) do if c.party then rows[#rows + 1] = { g } end end
  table.sort(rows, function(a, b) return a[1] < b[1] end)
  return rows
end }
Osi.DB_Origins = { Get = function(_, g)
  local c = by_guid(g)
  if c and c.approval ~= nil then return { { c.guid } } end
  return {}
end }

function Osi.GetHostCharacter() return Game.world.host end
function Osi.IsCharacter(g) return by_guid(g) and 1 or 0 end
function Osi.IsDead(g) local c = by_guid(g); return (c and c.dead) and 1 or 0 end
function Osi.HasActiveStatus(g, s) local c = by_guid(g); return (c and s == "DOWNED" and c.downed) and 1 or 0 end
function Osi.GetPosition(g) local c = by_guid(g); if c and not c.unloaded then return c.x, c.y, c.z end end
function Osi.GetDistanceTo(a, b)
  local p, q = by_guid(a), by_guid(b)
  if not p or not q then return nil end
  return math.sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 + (p.z - q.z) ^ 2)
end
function Osi.GetDisplayName(g)
  local c = by_guid(g)
  if c then return "h_" .. c.name end
  return Game.item_names[g]
end
function Osi.GetEquippedItem(g, slot)
  local c = by_guid(g)
  return c and c.equipment and c.equipment[slot] or nil
end
function Osi.GetGender(g) local c = by_guid(g); return c and c.gender end
function Osi.GetRace(g) local c = by_guid(g); return c and c.race end
function Osi.IsPartyFollower() return 0 end
function Osi.IsSummon() return 0 end
function Osi.IsInCombat(g) local c = by_guid(g); return (c and c.combat) and 1 or 0 end
function Osi.ShowNotification(_, text) Game.notices[#Game.notices + 1] = text; print("  [notice] " .. text) end
function Osi.HasSpell(g, s) local c = by_guid(g); return (c and c.spells[s]) and 1 or 0 end
function Osi.AddSpell(g, s) record("AddSpell", g, s); local c = by_guid(g); if c then c.spells[s] = true end end
function Osi.RemoveSpell(g, s) record("RemoveSpell", g, s); local c = by_guid(g); if c then c.spells[s] = nil end end
-- Game.approval_mode: nil = applied at once and returns 1; "late" = applied by Game.apply_late() and returns nil
-- (as the out value may come through the Script Extender); "never" = nothing changes.
Game.late_approval = {}
function Osi.ChangeApprovalRating(owner, _, _, delta)
  record("ChangeApprovalRating", owner, delta)
  local c = by_guid(owner)
  if not c or c.approval == nil or Game.approval_mode == "never" then return nil end
  if Game.approval_mode == "late" then Game.late_approval[#Game.late_approval + 1] = { c, delta }; return nil end
  c.approval = c.approval + delta
  return 1
end
function Game.apply_late()
  for _, a in ipairs(Game.late_approval) do a[1].approval = a[1].approval + a[2] end
  Game.late_approval = {}
end
function Osi.IsEnemy(a) local c = by_guid(a); return (c and c.hostile) and 1 or 0 end
function Osi.GetApprovalRating(owner) local c = by_guid(owner); return c and c.approval end
Osi.DB_Avatars = { Get = function() return { { Game.world.host } } end }
function Osi.SteerTo(a, t) record("SteerTo", a, t) end
function Osi.LookAtEntity(a, t) record("LookAtEntity", a, t) end
Game.dialog_of = {}   -- guid -> dialog resource while in a real dialogue
function Osi.GetRegion(g) return by_guid(g) and Game.world.region or nil end
function Osi.SpeakerGetDialog(g) return Game.dialog_of[g], Game.dialog_of[g] and 1 or nil end

-- In the Script Extender, Osi.* are callable userdata, not Lua functions (type() is not "function").
-- Wrap them the same way so code that assumes functions fails here too.
for k, v in pairs(Osi) do
  if type(v) == "function" then
    Osi[k] = setmetatable({}, { __call = function(_, ...) return v(...) end })
  end
end

---------------------------------------------------------------------------------------------------------------
-- Ext
---------------------------------------------------------------------------------------------------------------

local function lua_file(path)
  if path == "link/ulana.lua" then return SDK end   -- the build copies the SDK there
  return LUA_DIR .. path
end
Game.lua_file = lua_file

local function make_ext(ctx)
  local Ext = {}
  Ext.Events = contexts[ctx]
  Ext.IO = {
    LoadFile = function(path)
      local f = io.open(Game.bridge_root .. "/" .. path, "rb")
      if not f then return nil end
      local s = f:read("a")
      f:close()
      return s
    end,
    SaveFile = function(path, text)
      local full = Game.bridge_root .. "/" .. path
      local f = io.open(full, "wb")
      if not f then
        -- Create the folder (the Script Extender's own behaviour is checked in game by the self-test).
        local dir = full:match("^(.*)/[^/]*$")
        os.execute('mkdir "' .. dir:gsub("/", "\\") .. '" 2>nul')
        f = io.open(full, "wb")
        if not f then return false end
      end
      f:write(text)
      f:close()
      return true
    end,
  }
  Ext.Json = {
    Stringify = function(v) return json.encode(v) end,
    Parse = function(s) return json.decode(s) end,
  }
  Ext.Utils = {
    MonotonicTime = Game.now_ms,
    GetDialogManager = function() return Game.dialog_manager end,
    Print = function(s) Game.log_lines[#Game.log_lines + 1] = ctx .. " " .. s; if Game.verbose then print("  " .. ctx .. " " .. s) end end,
    PrintWarning = function(s) Game.log_lines[#Game.log_lines + 1] = ctx .. " WARN " .. s; print("  " .. ctx .. " WARN " .. s) end,
  }
  Ext.Math = { Random = function(a, b) return math.random(a, b) end }
  Ext.Stats = {
    Get = function(name)
      local spells = {
        Target_Bless = { SpellFlags = { "HasVerbalComponent", "IsSpell" }, DisplayName = "h_Bless" },
        Target_MainHandAttack = { SpellFlags = { "IsMelee" }, DisplayName = "h_Main Hand Attack" },
      }
      return spells[name]
    end,
  }
  Ext.Loca = { GetTranslatedString = function(h) return (h:gsub("^h_", "")) end }
  Ext.Entity = {
    Get = function(u)
      for item, comps in pairs(Game.item_components) do
        if item:sub(-36) == u then
          local e = { Uuid = { EntityUuid = u } }
          for _, name in ipairs(comps) do e[name] = {} end
          return e
        end
      end
      local c = by_guid(u)
      if not c or c.unloaded then return nil end
      local e = { Uuid = { EntityUuid = u }, Transform = { Transform = { RotationQuat = { 0, 0, 0, 1 } } } }
      if c.custom then e.CustomName = { Name = c.custom } end
      local prefix = c.guid and c.guid:sub(1, -38)
      if prefix and prefix ~= "" then e.ServerCharacter = { Template = { Name = prefix } } end
      if c.approval ~= nil then e.ApprovalRatings = {} end
      return e
    end,
    GetAllEntitiesWithComponent = function(name)
      if name == "ClientControl" then return { { Uuid = { EntityUuid = Game.world.host:sub(-36) } } } end
      if name == "GameCameraBehavior" then   -- the game camera, behind and above the host
        return { { Transform = { Transform = { Translate = { 0, 10, -8 } } } } }
      end
      return {}
    end,
  }
  Ext.UI = {
    GetPickingHelper = function()
      local h = Game.hover
      if not h then return { Inner = { Inner = {} } } end
      return { Inner = { Inner = { { GameObject = { Uuid = { EntityUuid = h:sub(-36) } } } } } }
    end,
  }
  Ext.Osiris = {
    RegisterListener = function(name, _, _, fn)
      osiris[name] = osiris[name] or {}
      table.insert(osiris[name], fn)
    end,
  }
  Ext.Net = {
    BroadcastMessage = function(channel, payload)
      Game.broadcasts[#Game.broadcasts + 1] = { channel, payload }
      contexts.client.NetMessage:fire({ Channel = channel, Payload = payload })
    end,
    PostMessageToServer = function(channel, payload)
      contexts.server.NetMessage:fire({ Channel = channel, Payload = payload, UserID = 1 })
    end,
  }
  return Ext
end

---------------------------------------------------------------------------------------------------------------

function Game.setup(opts)
  Game.bridge_root = assert(opts.bridge_root):gsub("\\", "/")
  Game.verbose = opts.verbose
end

-- Each context runs in its own environment (as in the game), sharing the Lua standard library.
local function run_bootstrap(ctx, file)
  local env = setmetatable({ Ext = make_ext(ctx), Osi = Osi }, { __index = _G })
  env._G = env
  local chunk = assert(loadfile(LUA_DIR .. file, "t", env))
  -- Modules loaded with Ext.Require see the same environment.
  env.Ext.Require = function(path)
    local c = assert(loadfile(lua_file(path), "t", env))
    return c()
  end
  chunk()
  return env
end

function Game.load_mod()
  Game.server = run_bootstrap("server", "BootstrapServer.lua")
  Game.client = run_bootstrap("client", "BootstrapClient.lua")
end

function Game.tick()
  contexts.server.Tick:fire({})
  contexts.client.Tick:fire({})
end

--- Runs the game for ms milliseconds of real time (ticks every ~16 ms).
function Game.run(ms)
  local stop = Game.now_ms() + ms
  local next_tick = Game.now_ms()
  while Game.now_ms() < stop do
    if Game.now_ms() >= next_tick then
      Game.tick()
      next_tick = next_tick + 16
    end
  end
end

function Game.state(from, to)
  contexts.server.GameStateChanged:fire({ FromState = from, ToState = to })
  contexts.client.GameStateChanged:fire({ FromState = from, ToState = to })
end

function Game.session_loaded()
  contexts.server.SessionLoaded:fire({})
  contexts.client.SessionLoaded:fire({})
end

--- Presses a key in the client context. key = SDL name ("G"); mods = { "LCTRL", ... }
function Game.press(key, mods)
  local ev = contexts.client.KeyInput
  for _, m in ipairs(mods or {}) do ev:fire({ Event = "KeyDown", Key = m, Repeat = false }) end
  ev:fire({ Event = "KeyDown", Key = key, Repeat = false })
  ev:fire({ Event = "KeyUp", Key = key, Repeat = false })
  for _, m in ipairs(mods or {}) do ev:fire({ Event = "KeyUp", Key = m, Repeat = false }) end
end

return Game
