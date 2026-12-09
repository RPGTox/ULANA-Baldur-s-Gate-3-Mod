-- SPDX-License-Identifier: MIT
-- The actions forgiven and offended: the actor's approval of the player's avatar goes up or down (characters
-- with approval only, as the game's own scripts rate the avatar). Success is read from the approval itself
-- (before / after), since the call's out value is not reliable through the Script Extender; when nothing changed
-- yet, the answer waits for a second look (verify). The changes the mod makes are marked, so they are not told
-- as dialogue choices.

local Log = Use("core/Log.lua")
local Util = Use("core/Util.lua")
local Platform = Use("game/Platform.lua")
local Guid = Use("game/Guid.lua")
local Characters = Use("game/Characters.lua")

local Approval = {}

local OWN_MS = 2000
local own = {}   -- "owner|rated" -> time: approval changes the mod made itself

local function mark(owner, rated)
  local a, b = Guid.uuid(owner), Guid.uuid(rated)
  if a and b then own[a .. "|" .. b] = Platform.now() end
end

--- True (once) when this approval change was made by the mod itself.
function Approval.is_own(owner, rated)
  local key = (Guid.uuid(owner) or "") .. "|" .. (Guid.uuid(rated) or "")
  local t = own[key]
  own[key] = nil
  return t ~= nil and Platform.now() - t < OWN_MS
end

-- Returns ok, why, verify.
local function change(actor, rated, delta)
  local before = Characters.approval(actor, rated)
  mark(actor, rated)
  -- ChangeApprovalRating(RatingOwner, RatedCharacter, Type, Delta, [out] Bool)
  local f = Util.quiet(function() return Osi.ChangeApprovalRating end)
  if f == nil then return false, "ChangeApprovalRating is missing" end
  local okcall, ret = pcall(f, actor, rated, 0, delta)
  local after = Characters.approval(actor, rated)
  Log.info(string.format("ChangeApprovalRating(%s, %s, 0, %d): %s %s, approval %s -> %s", tostring(actor),
    tostring(rated), delta, okcall and "returned" or "failed:", tostring(ret), tostring(before), tostring(after)))
  if not okcall then return false, "the game refused the approval change" end
  if before and after and after ~= before then return true end
  if not before or not after then
    if ret == 1 or ret == true then return true end
    return false, "the game did not change the approval"
  end
  -- Unchanged so far: the game may apply it on a later tick.
  return nil, nil, function()
    local later = Characters.approval(actor, rated)
    Log.info("approval of " .. tostring(actor) .. " later: " .. tostring(later))
    if later and later ~= before then return true end
    if ret == 1 or ret == true then return true end
    return false, delta < 0 and "the approval did not drop (already at its lowest?)"
                            or "the approval did not rise (already at its highest?)"
  end
end

local function performer(action, sign)
  return function(actor, player, settings)
    if not Characters.has_approval(actor) then return false, "this character has no approval" end
    local amount = tonumber(settings:get(action .. "_approval")) or 2
    local delta = math.tointeger(sign * amount) or math.floor(sign * amount + 0.5)
    local ok, why, verify = change(actor, Characters.avatar_of(player), delta)
    local function done(o, r)
      if o then Log.info(string.format("%s: approval of %s %+d", action, tostring(Characters.name(actor)), delta)) end
      return o, r
    end
    if verify then return nil, nil, function() return done(verify()) end end
    return done(ok, why)
  end
end

--- The performers: action id -> perform(actor, player, settings).
Approval.performers = {
  forgiven = performer("forgiven", 1),
  offended = performer("offended", -1),
}

return Approval
