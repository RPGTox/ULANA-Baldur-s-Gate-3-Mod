-- SPDX-License-Identifier: MIT
-- The server context: composes the features, maps the game's lifecycle onto the link, and runs the tick.
--   plugin ready    this script loads: features installed, capabilities merged from them
--   session start   a new game session (link.new_session), every feature's on_session_start
--   main menu       (also before a load) every feature's on_session_end, then goodbye_ULANA "main_menu"
--   game closing    every feature's on_session_end, then goodbye_ULANA "game_closing"
--   save            game_saved
-- Tick: the game-aware clock, then the link (the SDK delivers its messages here), then the features; slow work
-- once a second. Nothing here blocks or waits for ULANA, and every call is guarded.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Manifest = Use("core/Manifest.lua")
local Settings = Use("core/Settings.lua")
local Roster = Use("core/Roster.lua")
local Session = Use("core/Session.lua")
local Texts = Use("core/Texts.lua")
local Keys = Use("core/Keys.lua")
local Capabilities = Use("core/Capabilities.lua")
local Link = Use("link/Link.lua")
local Platform = Use("game/Platform.lua")

Platform.install_log("server")

local Game = Use("game/GameAdapter.lua")
local KeyCodes = Use("game/KeyCodes.lua")
local SelfTest = Use("game/SelfTest.lua")
local Approval = Use("game/Approval.lua")

local SLOW_TICK_MS = 1000

-- The features, in install and tick order. Membership comes before Events: it marks the death and downed
-- signals that Events then narrates.
local FEATURES = {
  "features/Lifecycle.lua",
  "features/GamePause.lua",
  "features/Context.lua",
  "features/WorldContext.lua",
  "features/Characters.lua",
  "features/PlayerSwitch.lua",
  "features/Commands.lua",
  "features/InputState.lua",
  "features/Positions.lua",
  "features/Membership.lua",
  "features/Events.lua",
  "features/Actions.lua",
  "features/LookAt.lua",
  "features/Target.lua",
  "features/Notifications.lua",
  "features/VanillaLines.lua",
  -- Baldur's Gate 3 only
  "game/KeyBindings.lua",
  "game/Spells.lua",
  "game/AutoStart.lua",
  "game/WorldEvents.lua",
}

local session_n = 0
local link = Link.new{
  sdk = Use("link/ulana.lua"),
  io = Platform.sdk_io(),
  new_session_id = function()
    session_n = session_n + 1
    return Session.new_id(Manifest.SESSION_PREFIX, Platform.now(), Platform.random(), session_n)
  end,
}

local settings = Settings.new(Manifest.settings, {
  valid_key = function(text) return Keys.bind(text, KeyCodes.names) ~= nil end,
})

local roster = Roster.new{
  -- The player character is part of every conversation; it is not a tracked participant.
  exclude = function(who) return Game.same(Game.find(who), Game.host()) end,
  identify = function(who)
    local g = Game.find(who)
    return g and Game.address(g) or nil
  end,
}

local ctx = {
  link = link, game = Game, settings = settings, roster = roster, texts = Texts, manifest = Manifest,
  clock = { now = Platform.now }, performers = Approval.performers, features = {},
}

local features = {}
for _, path in ipairs(FEATURES) do
  local f = Use(path)
  features[#features + 1] = f
  ctx.features[f.name] = f
end
for _, f in ipairs(features) do Util.try("install " .. f.name, f.install, ctx) end
ctx.clock.game_now = ctx.features.game_pause.now

local function each(hook, ...)
  for _, f in ipairs(features) do
    if f[hook] then Util.try(f.name .. " " .. hook, f[hook], ...) end
  end
end

local parts = {}
for _, f in ipairs(features) do
  if f.capability then parts[#parts + 1] = Util.try(f.name .. " capability", f.capability) end
end
link:start(Manifest.GAME_ID, Manifest.MOD_VERSION, Capabilities.merge(parts), Manifest.TRANSPORT,
  Manifest.BRIDGE_FOLDER)

for _, t in ipairs({ "conversation_started", "character_added", "character_removed", "conversation_ended" }) do
  link:on(t, function(d)
    roster:apply(t, d)
    Log.info(t .. " (" .. roster:count() .. " participants)")
  end)
end
link:on_connected(function() each("on_connected") end)
link:on_disconnected(function()
  roster:clear()        -- ULANA is gone: the conversation it ran is gone with it
  roster:changed()
  each("on_disconnected")
end)

---------------------------------------------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------------------------------------------

local session_live = false

local function end_session(reason)
  if not session_live then return end
  session_live = false
  each("on_session_end")
  link:stop(reason)
  roster:clear()
  Log.flush(true)
end

Game.subscribe_lifecycle{
  session_start = function()
    -- A load and the main menu pass through unload first. A SessionLoaded without one is a change of region
    -- (a fast travel): the game session, and its conversation, go on.
    if session_live then
      Log.info("session loaded again without an unload (change of region): the session goes on")
      return
    end
    SelfTest.run()
    Game.reset()
    roster:clear()
    link:new_session()
    session_live = true
    each("on_session_start")
  end,
  -- A load also passes here first; its new game session invalidates the old one, so the same goodbye fits both.
  unload = function() end_session("main_menu") end,
  closing = function() end_session("game_closing") end,
  saved = function() if session_live then ctx.features.lifecycle.saved() end end,
}

---------------------------------------------------------------------------------------------------------------
-- Tick
---------------------------------------------------------------------------------------------------------------

local last_slow = 0

Game.subscribe_tick(function()
  if not session_live then return end
  local now = Platform.now()
  ctx.features.game_pause.update(now)
  link:tick()
  Util.try("game tick", Game.tick, now)
  each("tick", now)
  if now - last_slow >= SLOW_TICK_MS then
    last_slow = now
    each("slow_tick", now)
    Log.flush(false)
  end
end)

Log.info("ULANA for BG3 " .. Manifest.MOD_VERSION .. ": server script loaded")

return { link = link, settings = settings, roster = roster, ctx = ctx, features = features }
