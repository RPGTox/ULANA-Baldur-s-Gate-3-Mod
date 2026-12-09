-- SPDX-License-Identifier: MIT
-- Vector and quaternion helpers for positions (quaternions are { x, y, z, w }).

local Geometry = {}

--- v rotated by the inverse of the unit quaternion q: a world offset expressed in q's frame.
function Geometry.rotate_inverse(q, vx, vy, vz)
  local x, y, z, w = -q[1], -q[2], -q[3], q[4]
  -- t = 2 * cross(q.xyz, v); v' = v + w * t + cross(q.xyz, t)
  local tx = 2 * (y * vz - z * vy)
  local ty = 2 * (z * vx - x * vz)
  local tz = 2 * (x * vy - y * vx)
  return vx + w * tx + (y * tz - z * ty),
         vy + w * ty + (z * tx - x * tz),
         vz + w * tz + (x * ty - y * tx)
end

--- The yaw-only frame that looks along the horizontal direction (dx, dz) (+Z forward, Y up), or nil when the
--- direction is too short to tell.
function Geometry.yaw_towards(dx, dz)
  if dx * dx + dz * dz < 0.01 then return nil end
  local half = math.atan(dx, dz) / 2
  return { 0, math.sin(half), 0, math.cos(half) }
end

function Geometry.length(x, y, z)
  return math.sqrt(x * x + y * y + z * z)
end

return Geometry
