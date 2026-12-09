-- SPDX-License-Identifier: MIT
-- Module loader: every module file runs once and is shared by its users, whatever Ext.Require caches.

local loaded = {}

function Use(path)
  local m = loaded[path]
  if m == nil then
    m = Ext.Require(path)
    if m == nil then m = true end
    loaded[path] = m
  end
  return m
end
