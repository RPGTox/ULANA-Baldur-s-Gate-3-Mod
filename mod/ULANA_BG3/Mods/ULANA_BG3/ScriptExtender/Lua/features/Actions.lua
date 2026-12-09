-- SPDX-License-Identifier: MIT
-- Actions ULANA asks for, each answered with action_result. The game supplies the performers (id ->
-- perform(actor, player, settings) returning ok, why, verify); only the actions it can perform are declared.
-- A failure tells the characters "<Name> cannot do that now."; the technical reason goes to the log only.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Messages = Use("core/Messages.lua")

local Actions = { name = "actions" }

local VERIFY_MS = 500

local ctx
local performers = {}
local pending = {}   -- { at, verify, a, name, reply_to }: results that wait for the game to apply a change

--- The actions this mod can perform: the manifest's actions that have a performer.
local function installed()
  local out = {}
  for _, id in ipairs(ctx.manifest.actions) do
    if performers[id] then out[#out + 1] = id end
  end
  return out
end

function Actions.capability()
  return { actions = installed() }
end

local function answer(a, name, ok, why, reply_to)
  local reason = nil
  if not ok then
    reason = ctx.texts.reason("cannot", name)
    Log.info("action " .. a.action .. " by " .. name .. " failed: " .. tostring(why))
  end
  ctx.link:reply("action_result", Messages.action_result(a.action, a.actor, ok, reason), reply_to)
end

local function participants()
  local out = {}
  for _, who in ipairs(ctx.roster:list()) do
    local g = ctx.game.find(who)
    if g then out[#out + 1] = g end
  end
  return out
end

function Actions.handle(d, env)
  local a = Messages.read_action(d)
  if not a then
    ctx.link:reply("action_result", Messages.action_result(d.action, d.actor, false), env.id)
    Log.warn("action without action or actor")
    return
  end
  local game = ctx.game
  local actor = game.find(a.actor, participants())
  local player = game.host()
  local name = actor and game.name(actor) or a.actor
  local perform = performers[a.action]
  local ok, why, verify
  if not perform then
    ok, why = false, "unknown action"
  elseif not ctx.link.state.action_enabled(a.action) then
    ok, why = false, "action not enabled"
  elseif not actor or not player then
    ok, why = false, "character not found"
  else
    ok, why, verify = Util.try("action " .. a.action, perform, actor, player, ctx.settings)
    if ok == nil and not verify then why = why or "the action failed" end
  end
  if verify then
    pending[#pending + 1] = { at = ctx.clock.now() + VERIFY_MS, verify = verify, a = a, name = name, reply_to = env.id }
    return
  end
  answer(a, name, ok == true, why, env.id)
end

--- perf: id -> perform(actor, player, settings).
function Actions.install(c, perf)
  ctx = c
  performers = perf or ctx.performers or {}
  ctx.link:on("action", Actions.handle)
end

function Actions.on_session_start()
  pending = {}
end

function Actions.tick(now)
  if #pending == 0 then return end
  local keep = {}
  for _, p in ipairs(pending) do
    if now >= p.at then
      local ok, why = Util.try("verify " .. p.a.action, p.verify)
      answer(p.a, p.name, ok == true, why, p.reply_to)
    else
      keep[#keep + 1] = p
    end
  end
  pending = keep
end

return Actions
