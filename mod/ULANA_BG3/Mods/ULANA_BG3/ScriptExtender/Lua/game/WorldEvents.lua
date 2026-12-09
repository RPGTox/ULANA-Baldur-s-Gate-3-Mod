-- SPDX-License-Identifier: MIT
-- Baldur's Gate 3's own event kinds, narrated through the Events feature:
--   location         the party arrives in a new region (a load is not an arrival)
--   dialogue_choice  a companion's approval changes during one of the game's dialogues
--   long_rest        the party rests at camp (start and end)
--   level_up         a party member levels up, in the world's own words (never "level")

local Osiris = Use("game/Osiris.lua")
local Characters = Use("game/Characters.lua")
local Blockers = Use("game/Blockers.lua")
local Approval = Use("game/Approval.lua")
local Regions = Use("game/Regions.lua")

local WorldEvents = { name = "world_events" }

local KINDS = { "location", "dialogue_choice", "long_rest", "level_up" }

local GROWTH = {
  "%s feels stronger and surer than before: the trials of the road have honed their skills.",
  "Hard-won experience settles into %s; their talents have grown.",
  "%s has learned from every battle and hardship, and it shows: they are more capable than ever.",
}

local ctx
local current_region = nil
local growth_i = 0

function WorldEvents.capability()
  return { events = ctx.manifest.event_declarations(KINDS) }
end

local function narrate(kind, text)
  return ctx.features.events.narrate(kind, text)
end

local function player_name()
  local h = Characters.host()
  return h and Characters.name(h) or "the party"
end

function WorldEvents.install(c)
  ctx = c

  -- LevelGameplayStarted(LevelName, IsEditorMode)
  Osiris.listen("LevelGameplayStarted", 2, function(level)
    Regions.started(level)
    if type(level) ~= "string" or level == current_region then return end
    local first = current_region == nil
    current_region = level
    local where = Regions.name(level)
    if first or not where then return end     -- other levels (camp, ...) are not told
    narrate("location", string.format("%s and the others arrive in %s.", player_name(), where))
  end)

  -- ApprovalRatingChangeAttempt(RatingOwner, RatedEntity, AttemptedChange, ClampedChange, NewApproval)
  Osiris.listen("ApprovalRatingChangeAttempt", 5, function(owner, rated, attempted)
    if Approval.is_own(owner, rated) then return end
    local delta = tonumber(attempted) or 0
    if delta == 0 or not Blockers.real_dialog_running() or not Characters.in_party(rated) then return end
    local verb = delta > 0 and "approves" or "disapproves"
    if math.abs(delta) >= 5 then verb = "strongly " .. verb end
    narrate("dialogue_choice", string.format("%s %s of %s's choice.", Characters.name(owner) or "A companion", verb,
      Characters.name(rated) or "the party"))
  end)

  Osiris.listen("LongRestStarted", 0, function()
    narrate("long_rest", "The party makes camp and settles in for a long rest.")
  end)
  Osiris.listen("LongRestFinished", 0, function()
    narrate("long_rest", "After a long rest at camp, the party wakes refreshed and ready to move on.")
  end)

  Osiris.listen("LeveledUp", 1, function(character)
    if not ctx.link.state.tracked("level_up") or not Characters.in_party(character) then return end
    growth_i = growth_i % #GROWTH + 1
    narrate("level_up", string.format(GROWTH[growth_i], Characters.name(character) or "A companion"))
  end)
end

return WorldEvents
