-- SPDX-License-Identifier: MIT
-- Key settings: W3C KeyboardEvent.code names with modifiers, as ULANA writes them ("KeyG", "Digit5", "F7",
-- "Ctrl+Shift+KeyG", "AltGr+KeyG"). AltGr is the right Alt key, a modifier of its own: AltGr+KeyG is neither
-- Alt+KeyG nor Ctrl+Alt+KeyG. parse() reads the text; bind() maps the main key through a game key-code table (a function
-- code -> list of the game's names for that key) so a pressed game key can be matched.

local Keys = {}

local W3C = {}   -- codes other than KeyA-Z, Digit0-9, F1-F24, Numpad0-9
for _, c in ipairs({ "Minus", "Equal", "Backspace", "Tab", "BracketLeft", "BracketRight", "Enter", "Semicolon",
                     "Quote", "Backquote", "Backslash", "Comma", "Period", "Slash", "Space", "CapsLock",
                     "IntlBackslash", "Escape", "Insert", "Delete", "Home", "End", "PageUp", "PageDown", "ArrowUp",
                     "ArrowDown", "ArrowLeft", "ArrowRight", "NumpadAdd", "NumpadSubtract", "NumpadMultiply",
                     "NumpadDivide", "NumpadDecimal", "NumpadEnter", "NumLock", "ScrollLock", "Pause",
                     "PrintScreen", "ContextMenu" }) do
  W3C[c] = true
end

--- True for a W3C KeyboardEvent.code the mod knows (not a lone modifier).
function Keys.is_code(code)
  if type(code) ~= "string" then return false end
  if code:match("^Key%u$") or code:match("^Digit%d$") or code:match("^Numpad%d$") then return true end
  local f = code:match("^F(%d%d?)$")
  if f then return tonumber(f) >= 1 and tonumber(f) <= 24 end
  return W3C[code] == true
end

--- Parses "Ctrl+Shift+KeyG" -> { code = "KeyG", ctrl = true, shift = true, alt = false, altgr = false,
--- text = ... }. nil for an empty text, a lone modifier, an unknown modifier or an unknown code.
function Keys.parse(text)
  if type(text) ~= "string" then return nil end
  local k = { ctrl = false, shift = false, alt = false, altgr = false, text = text }
  for part in text:gmatch("[^+]+") do
    local p = part:gsub("^%s+", ""):gsub("%s+$", "")
    local low = p:lower()
    if low == "ctrl" or low == "control" then k.ctrl = true
    elseif low == "shift" then k.shift = true
    elseif low == "alt" then k.alt = true
    elseif low == "altgr" then k.altgr = true
    elseif k.code then return nil   -- two main keys, or a modifier the mod does not know
    elseif p ~= "" then k.code = p end
  end
  if not Keys.is_code(k.code) then return nil end
  return k
end

--- A binding the game can match: the parsed key with names = set of the game's names for its main key.
--- codemap(code) -> list of names, or nil when the game has no such key. nil for an unusable text.
function Keys.bind(text, codemap)
  local k = Keys.parse(text)
  if not k then return nil end
  local list = codemap(k.code)
  if type(list) ~= "table" or #list == 0 then return nil end
  k.names = {}
  for _, n in ipairs(list) do k.names[n] = true end
  return k
end

--- True when the pressed key (a game name) with the modifiers held ({ctrl, shift, alt, altgr}) matches exactly.
function Keys.matches(binding, name, mods)
  if not binding or not binding.names or not binding.names[name] then return false end
  return (mods.ctrl or false) == binding.ctrl and (mods.shift or false) == binding.shift
     and (mods.alt or false) == binding.alt and (mods.altgr or false) == binding.altgr
end

return Keys
