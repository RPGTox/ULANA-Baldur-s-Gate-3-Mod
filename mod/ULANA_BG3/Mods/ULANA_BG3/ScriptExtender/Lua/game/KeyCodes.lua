-- SPDX-License-Identifier: MIT
-- The game's key-code table: W3C KeyboardEvent.code names -> the Script Extender's SDL scancode names
-- (Ext.Events.KeyInput e.Key: "G", "NUM_5", "F7"), and the modifier keys.

local KeyCodes = {}

local SPECIAL = {
  Minus = { "MINUS" }, Equal = { "EQUALS" }, Backspace = { "BACKSPACE" }, Tab = { "TAB" },
  BracketLeft = { "LEFTBRACKET" }, BracketRight = { "RIGHTBRACKET" }, Enter = { "RETURN" },
  Semicolon = { "SEMICOLON" }, Quote = { "APOSTROPHE" }, Backquote = { "GRAVE" }, Backslash = { "BACKSLASH" },
  Comma = { "COMMA" }, Period = { "PERIOD" }, Slash = { "SLASH" }, Space = { "SPACE" }, CapsLock = { "CAPSLOCK" },
  IntlBackslash = { "NONUSBACKSLASH" }, Escape = { "ESCAPE" },
  Insert = { "INSERT" }, Delete = { "DELETE" }, Home = { "HOME" }, End = { "END" },
  PageUp = { "PAGEUP" }, PageDown = { "PAGEDOWN" },
  ArrowUp = { "UP" }, ArrowDown = { "DOWN" }, ArrowLeft = { "LEFT" }, ArrowRight = { "RIGHT" },
  NumpadAdd = { "KP_PLUS" }, NumpadSubtract = { "KP_MINUS" }, NumpadMultiply = { "KP_MULTIPLY" },
  NumpadDivide = { "KP_DIVIDE" }, NumpadDecimal = { "KP_PERIOD" }, NumpadEnter = { "KP_ENTER" },
  NumLock = { "NUMLOCKCLEAR" }, ScrollLock = { "SCROLLLOCK" }, Pause = { "PAUSE" },
  PrintScreen = { "PRINTSCREEN" }, ContextMenu = { "APPLICATION" },
}

local MODIFIERS = { LCTRL = true, RCTRL = true, LSHIFT = true, RSHIFT = true, LALT = true, RALT = true }

--- The SDL names that may come for one W3C code (the usual one first), or nil.
function KeyCodes.names(code)
  if type(code) ~= "string" then return nil end
  local letter = code:match("^Key(%u)$")
  if letter then return { letter } end
  local digit = code:match("^Digit(%d)$")
  if digit then return { "NUM_" .. digit, digit, "_" .. digit } end
  local f = code:match("^F(%d%d?)$")
  if f then return { "F" .. f } end
  local kp = code:match("^Numpad(%d)$")
  if kp then return { "KP_" .. kp } end
  return SPECIAL[code]
end

--- True for the SDL name of a modifier key.
function KeyCodes.is_modifier(sdl_name)
  return MODIFIERS[sdl_name] == true
end

--- The modifiers held ({ctrl, shift, alt, altgr}), from the modifier keys down (SDL name -> true).
--- The right Alt key is Alt Gr. On layouts that have one, Windows adds a fake left Ctrl to it: while right Alt is
--- held, left Ctrl is not counted (Ctrl + Alt Gr is right Ctrl + right Alt), as in ULANA.
function KeyCodes.held(down)
  local altgr = down.RALT or false
  return {
    ctrl = down.RCTRL or (down.LCTRL and not altgr) or false,
    shift = down.LSHIFT or down.RSHIFT or false,
    alt = down.LALT or false,
    altgr = altgr,
  }
end

return KeyCodes
