-- SPDX-License-Identifier: MIT
-- The ULANA spells: a container on the hotbar with Add to conversation, Remove from conversation, End
-- conversation and Add Companions to Conversation, given to the party while the setting give_spells is on and
-- taken away when it is off. Casting one runs the same command as its key.

local Log = Use("core/Log.lua")
local Osiris = Use("game/Osiris.lua")

local Spells = { name = "spells" }

-- The spells' ids (Public/ULANA_BG3/Stats/Generated/Data/ULANA_Spells.txt).
Spells.CONTAINER = "ULANA_Menu"
Spells.ADD = "ULANA_Talk"
Spells.REMOVE = "ULANA_Remove"
Spells.END = "ULANA_End"
Spells.ADD_COMPANIONS = "ULANA_Gather"

local ctx
local dirty = true

function Spells.install(c)
  ctx = c
  ctx.settings:on_change(function(changed)
    if changed.give_spells then
      dirty = true
      Log.info("spells " .. (ctx.settings:get("give_spells") and "given" or "taken away"))
    end
  end)
  Osiris.listen("CharacterJoinedParty", 1, function() dirty = true end)
  -- UsingSpellOnTarget(Caster, Target, Spell, SpellType, SpellElement, StoryActionID)
  Osiris.listen("UsingSpellOnTarget", 6, function(_, target, spell)
    local commands = ctx.features.commands
    if spell == Spells.ADD then commands.add(ctx.game.find(target) or target)
    elseif spell == Spells.REMOVE then commands.remove(ctx.game.find(target) or target) end
  end)
  -- CastedSpell(Caster, Spell, SpellType, SpellElement, StoryActionID)
  Osiris.listen("CastedSpell", 5, function(_, spell)
    local commands = ctx.features.commands
    if spell == Spells.END then commands.finish()
    elseif spell == Spells.ADD_COMPANIONS then commands.add_companions() end
  end)
end

function Spells.on_session_start() dirty = true end
function Spells.on_connected() dirty = true end

--- Gives or takes the spells as the setting says (once a second at most).
function Spells.slow_tick()
  if not dirty then return end
  if ctx.game.give_entry_points(ctx.settings:get("give_spells") == true) then dirty = false end
end

return Spells
