-- SPDX-License-Identifier: MIT
-- The client context: logging, then the key, cursor and camera reader.

local Manifest = Use("core/Manifest.lua")
local Log = Use("core/Log.lua")
local Platform = Use("game/Platform.lua")

Platform.install_log("client")
Use("game/Client.lua").start()
Log.info("ULANA for BG3 " .. Manifest.MOD_VERSION .. ": client script loaded")
