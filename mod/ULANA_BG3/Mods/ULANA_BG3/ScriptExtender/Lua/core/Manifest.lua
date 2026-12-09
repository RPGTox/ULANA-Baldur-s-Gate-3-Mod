-- SPDX-License-Identifier: MIT
-- The mod's one declaration of what it offers: its settings (shown in ULANA's Game Mod tab; the profile's
-- game.json "mod_settings" must say exactly the same, which the unit tests check), its event kinds, its actions
-- and its constants. Features read their declarations from here; nothing else lists them.

local Manifest = {}

Manifest.MOD_NAME = "ULANA_BG3"
Manifest.MOD_VERSION = "1.0.0"
Manifest.GAME_ID = "bg3"

-- The transport: the file bridge, in a folder relative to the Script Extender folder (the profile's transport folder).
Manifest.TRANSPORT = "file"
Manifest.BRIDGE_FOLDER = "ulana"
-- The mod's own logs (no settings are ever stored there), relative to the Script Extender folder.
Manifest.LOG_FOLDER = "ULANA_BG3"
-- Game session ids are "<prefix><hex>".
Manifest.SESSION_PREFIX = "bg"

-- The game's own word for the characters who travel with the player.
Manifest.COMPANION_TERM = "companion"

-- Player commands and the setting that holds each command's key.
Manifest.KEY_COMMANDS = {
  add = "add_key",
  remove = "remove_key",
  ["end"] = "end_key",
  add_companions = "add_companions_key",
}

---------------------------------------------------------------------------------------------------------------
-- Settings. Every entry: id, type, label, description, default; min / max / step for numbers; options for
-- choice. The key settings use the shared entry-point ids, labels and descriptions word for word, and are not
-- assigned until the player chooses them in ULANA.
---------------------------------------------------------------------------------------------------------------

Manifest.settings = {
  { id = "add_key", type = "key", label = "Add to Conversation",
    description = "Start a conversation with the target, or bring them into the current one.",
    default = "" },
  { id = "remove_key", type = "key", label = "Remove from Conversation",
    description = "Remove the target from the current conversation. If the target is the last participant, ends the conversation.",
    default = "" },
  { id = "end_key", type = "key", label = "End Conversation",
    description = "End the conversation.",
    default = "" },
  { id = "add_companions_key", type = "key", label = "Add Companions to Conversation",
    description = "Start a conversation with every companion close by, or bring them into the current one.",
    default = "" },
  { id = "give_spells", type = "bool", label = "Give ULANA spells",
    description = "Gives the party the ULANA spells (Add to conversation, Remove from conversation, End conversation, Add Companions to Conversation). Off: the spells are taken away and only the keys work.",
    default = true },
  { id = "autostart_companions", type = "bool", label = "Automatically start a conversation with Companions on load",
    description = "After a save is loaded, a conversation starts by itself with every companion in the party who is within earshot (once per load, when ULANA is running).",
    default = false },
  { id = "add_companions_radius_m", type = "float", label = "Add companions radius (m)",
    description = "Companions within this distance of your character join with Add Companions to Conversation.",
    default = 50.0, min = 1.0, max = 100.0, step = 1.0 },
  { id = "earshot_m", type = "float", label = "Earshot (m)",
    description = "A participant farther than this from your character leaves the conversation. 0 turns distance-based removal off.",
    default = 100.0, min = 0.0, max = 200.0, step = 1.0 },
  { id = "positions_hz", type = "int", label = "Position updates per second",
    description = "How often the participants' positions are sent while a conversation runs (spatial voices).",
    default = 5, min = 5, max = 10, step = 1 },
  { id = "look_at", type = "bool", label = "Speakers face their listener",
    description = "A character who speaks turns to face the one it talks to (not in combat).",
    default = true },
  { id = "forgiven_approval", type = "int", label = "Approval gained when forgiven",
    description = "Approval a companion gains for you with the Forgiven action (only characters with approval).",
    default = 2, min = 1, max = 10, step = 1 },
  { id = "offended_approval", type = "int", label = "Approval lost when offended",
    description = "Approval a companion loses for you with the Offended action (only characters with approval).",
    default = 3, min = 1, max = 10, step = 1 },
  { id = "vanilla_dialogue_blacklist", type = "text", label = "Vanilla dialogue blacklist",
    description = "Lines of the game's own dialogues that are never sent to ULANA (game event vanilla_dialogue): texts separated by semicolons (;). A line containing one of them is left out (case ignored). Empty: every line is sent.",
    default = "Leave." },
  { id = "debug_log", type = "bool", label = "Debug log",
    description = "Writes extra diagnostic lines to the mod's own log.",
    default = false },
}

---------------------------------------------------------------------------------------------------------------
-- Event kinds: { kind, description (one sentence, shown in ULANA's Game Mod tab), react (the suggestion) }.
-- Each kind is declared by the feature that sends it.
---------------------------------------------------------------------------------------------------------------

Manifest.events = {
  { kind = "combat", react = true,
    description = "A fight starts or ends around your character or a participant." },
  { kind = "participant_hit", react = false,
    description = "Your character or a participant is hit, with who struck (at most once every few seconds each)." },
  { kind = "participant_death", react = true,
    description = "A participant dies and leaves the conversation, with the killer's name when known." },
  { kind = "participant_downed", react = true,
    description = "A participant is knocked unconscious and leaves the conversation, with the attacker's name when known." },
  { kind = "participant_kill", react = false,
    description = "Your character or a participant (or their summon) kills someone who is not a participant." },
  { kind = "spell", react = false,
    description = "Your character or a participant casts a spell (not weapon attacks or simple actions)." },
  { kind = "item", react = false,
    description = "Your character gives an item to a participant, or a participant gives one to your character." },
  { kind = "location", react = false,
    description = "The party arrives in a new region of the world (after a loading screen)." },
  { kind = "vanilla_dialogue", react = false,
    description = "Experimental: lines said in one of the game's own dialogues by your character or a participant are added to the conversation, and the participants stay in it." },
  { kind = "dialogue_choice", react = false,
    description = "A companion approves or disapproves of a choice made in one of the game's own dialogues." },
  { kind = "long_rest", react = false,
    description = "The party makes camp for a long rest, and wakes up." },
  { kind = "level_up", react = false,
    description = "A party member grows stronger (levels up), told in the world's own words." },
}

-- Actions the mod performs (profile/bg3/actions/<id>.json each).
Manifest.actions = { "forgiven", "offended" }

---------------------------------------------------------------------------------------------------------------

--- The declaration of one setting, or nil.
function Manifest.setting(id)
  for _, s in ipairs(Manifest.settings) do
    if s.id == id then return s end
  end
  return nil
end

--- The capability entries ({kind, description, react}) of the given kinds, in the manifest's order.
function Manifest.event_declarations(kinds)
  local want = {}
  for _, k in ipairs(kinds) do want[k] = true end
  local out = {}
  for _, e in ipairs(Manifest.events) do
    if want[e.kind] then out[#out + 1] = { kind = e.kind, description = e.description, react = e.react == true } end
  end
  return out
end

return Manifest
