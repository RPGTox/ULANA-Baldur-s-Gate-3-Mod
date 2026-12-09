-- SPDX-License-Identifier: MIT
-- The command keys: the client context reads them (game/Client.lua) with the bindings this module pushes to it
-- whenever the key settings change, and sends each press here, where it runs the command.

local Log = Use("core/Log.lua")
local Net = Use("game/Net.lua")

local KeyBindings = { name = "key_bindings" }

local ctx

--- { command = key text } from the settings.
function KeyBindings.keys()
  local k = {}
  for cmd, id in pairs(ctx.manifest.KEY_COMMANDS) do k[cmd] = ctx.settings:get(id) or "" end
  return k
end

local function push()
  Net.push_keys(KeyBindings.keys())
end

function KeyBindings.install(c)
  ctx = c
  ctx.settings:on_change(function(changed)
    for _, id in pairs(ctx.manifest.KEY_COMMANDS) do
      if changed[id] then return push() end
    end
  end)
  Net.on_ready(push)
  Net.on_command(function(cmd, target)
    local commands = ctx.features.commands
    Log.info("command " .. tostring(cmd))
    if cmd == "add" then commands.add(target)
    elseif cmd == "remove" then commands.remove(target)
    elseif cmd == "end" then commands.finish()
    elseif cmd == "add_companions" then commands.add_companions()
    end
  end)
end

KeyBindings.on_session_start = push

return KeyBindings
