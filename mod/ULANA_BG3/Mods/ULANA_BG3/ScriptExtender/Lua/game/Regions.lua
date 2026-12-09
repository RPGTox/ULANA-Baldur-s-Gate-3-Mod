-- SPDX-License-Identifier: MIT
-- Baldur's Gate 3's regions (its levels) and the names players know them by. The region the party is in comes
-- from Osiris GetRegion on the controlled character, else from the last level whose gameplay started
-- (LevelGameplayStarted, reported by WorldEvents). Used by the location event and the location world context.

local Osiris = Use("game/Osiris.lua")
local Characters = Use("game/Characters.lua")

local Regions = {}

local NAMES = {
  TUT_Avernus_C = "the mind flayer ship above Avernus",
  WLD_Main_A = "the wilds near the Emerald Grove",
  CRE_Main_A = "Rosymorn Monastery, high in the mountains",
  SCL_Main_A = "the Shadow-Cursed Lands",
  INT_Main_A = "the Astral Plane",
  BGO_Main_A = "Rivington, outside Baldur's Gate",
  CTY_Main_A = "the Lower City of Baldur's Gate",
  IRN_Main_A = "the Iron Throne",
  END_Main = "the Upper City of Baldur's Gate",
}

local started = nil     -- the last level whose gameplay started

--- The name players know a region by, or nil for a region that is not told (camp, menus...).
function Regions.name(region)
  return NAMES[region]
end

function Regions.started(level)
  if type(level) == "string" and level ~= "" then started = level end
end

--- The region the controlled character is in, or nil.
function Regions.current()
  local host = Characters.host()
  local r = host and Osiris.call("GetRegion", host)
  if type(r) == "string" and r ~= "" then return r end
  return started
end

--- The name of the region the controlled character is in ("" when it is not one players know by name).
function Regions.location()
  local r = Regions.current()
  return r and NAMES[r] or ""
end

return Regions
