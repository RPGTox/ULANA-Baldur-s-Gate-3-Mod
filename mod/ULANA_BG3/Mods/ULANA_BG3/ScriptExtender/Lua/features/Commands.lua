-- SPDX-License-Identifier: MIT
-- The player's own commands (keys and spells): Add, Remove, End and Add Companions. They carry no reason: ULANA
-- reports their outcome to the player itself, so the mod shows nothing for a result (it logs it). The mod only
-- speaks when no request can go out (ULANA not running, nobody targeted).
--   Remove: the target is a participant -> remove_character; otherwise nothing is sent (End ends a conversation).

local Log = Use("core/Log.lua")
local Messages = Use("core/Messages.lua")

local Commands = { name = "commands" }

local ctx

function Commands.install(c) ctx = c end

local function ready()
  if ctx.link:is_connected() then return true end
  ctx.game.notify(ctx.texts.say("not_running"))
  return false
end

-- Logs ULANA's result of a request; names: address -> display name.
local function log_result(kind, names)
  return function(r)
    Log.info("result " .. kind .. ": " .. r.code)
    for _, it in ipairs(r.items) do
      if it.code ~= "done" then
        Log.info("  " .. ctx.texts.result(it.code, names[it.who] or it.who, it.detail))
      end
    end
    if #r.items == 0 and not r.done then Log.info("  " .. ctx.texts.result(r.code, nil, r.detail)) end
  end
end

local function usable_target(target)
  local game, texts = ctx.game, ctx.texts
  if not target then game.notify(texts.say("no_target")) return nil end
  if not game.is_character(target) then game.notify(texts.say("not_character")) return nil end
  if game.same(target, game.host()) then game.notify(texts.say("is_player")) return nil end
  if game.is_dead(target) then game.notify(texts.say("dead", game.name(target) or "That character")) return nil end
  return target
end

--- Add: the target joins (it starts the conversation, or joins the running one).
function Commands.add(target)
  if not ready() then return end
  target = usable_target(target or ctx.game.hovered())
  if not target then return end
  local f = ctx.game.facts_of(target, ctx.game.host())
  ctx.link:request("add_character", Messages.add_character({ f }),
    log_result("add", { [f.unique_id or f.name] = f.name, [f.name] = f.name }))
  Log.info("add " .. f.name)
end

--- Remove: the targeted participant leaves. Not a participant, nobody targeted, or no conversation: nothing.
function Commands.remove(target)
  if not ready() then return end
  local game = ctx.game
  target = target or game.hovered()
  local who = target and ctx.roster:who_of(game.ref(target))
  if not who then
    Log.info("remove: " .. (target and tostring(game.name(target)) or "nobody") .. " is not a participant, nothing sent")
    return
  end
  local name = game.name(target) or who
  ctx.link:request("remove_character", Messages.remove_character({ who }), log_result("remove", { [who] = name }))
  Log.info("remove " .. name)
end

--- End: the conversation ends.
function Commands.finish()
  if not ready() then return end
  ctx.link:request("end_conversation", Messages.end_conversation(), log_result("end", {}))
  Log.info("end conversation")
end

--- Add Companions: every companion close by (party members other than the controlled character) in one add.
--- opts (optional): all = every companion within earshot instead of the radius (no limit when earshot is 0);
--- reason = a roleplay reason; quiet = no message in game when nobody can join. Returns true when sent.
function Commands.add_companions(opts)
  opts = opts or {}
  if not ready() then return false end
  local game, roster, settings = ctx.game, ctx.roster, ctx.settings
  local host = game.host()
  if not host then return false end
  local radius = tonumber(settings:get("add_companions_radius_m")) or 50
  if opts.all then
    radius = tonumber(settings:get("earshot_m")) or 0
    if radius <= 0 then radius = math.huge end
  end
  local list, names = {}, {}
  for _, g in ipairs(game.followers()) do
    if game.can_talk(g) and not roster:has(game.ref(g)) then
      local d = game.distance_m(g, host)
      if d and d <= radius then
        local f = game.facts_of(g, host)
        list[#list + 1] = f
        names[f.unique_id or f.name] = f.name
        names[f.name] = f.name
      end
    end
  end
  if #list == 0 then
    if opts.quiet then
      Log.info("add companions: none close enough")
    else
      game.notify(ctx.texts.say("none_close", ctx.manifest.COMPANION_TERM))
    end
    return false
  end
  table.sort(list, function(a, b) return (a.distance_m or 0) < (b.distance_m or 0) end)
  local id = ctx.link:request("add_character", Messages.add_character(list, opts.reason), log_result("add", names))
  Log.info("add companions: " .. #list)
  return id ~= nil
end

return Commands
