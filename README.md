# ULANA for Baldur's Gate 3

Talk with the characters of *Baldur's Gate 3* through **ULANA**, the desktop app for AI conversations
(speech-to-text, a language model, text-to-speech, memories and an overlay).

This mod is the game's side. It tells ULANA who is there, who you play and what happens, and it carries out ULANA's
commands in the game. ULANA keeps the dialogue, the voices, the memories and every setting.

## Requirements

| | |
|---|---|
| Game | Baldur's Gate 3 on PC, Patch 8 |
| Script extender | [BG3 Script Extender](https://github.com/Norbyte/bg3se) v20 or later (v32 or later for the `vanilla_dialogue` event) |
| ULANA | running on the same computer |
| Mod manager | BG3ModManager, or another one, to turn the mod on |
| Display | windowed or borderless (see *Display mode*) |

## Install

1. Install the Script Extender.
2. Unzip `ULANA-BG3-<version>.zip`.
3. Put `ULANA_BG3.pak` in `%LOCALAPPDATA%\Larian Studios\Baldur's Gate 3\Mods`. In BG3ModManager, turn **ULANA** on
   and click **Save Order**.
4. In ULANA, open **Settings > Game > Import game** and choose `bg3-profile-<version>.zip`. It replaces ULANA's
   built-in profile for this game with the one made for this mod (characters, lore, actions and the mod's settings).
5. Start ULANA, then the game, and load a save.

### Display mode

ULANA's overlay (subtitles, text box, participants) cannot show over a game in exclusive fullscreen. In the game, set
*Options > Video > Display Mode* to **Borderless** or **Windowed**.

### Connection

There is nothing to configure. The mod and ULANA talk through files in
`%LOCALAPPDATA%\Larian Studios\Baldur's Gate 3\Script Extender` (the file bridge); the import summary in ULANA names
this folder. The mod connects once a save is loaded. Without ULANA the game plays normally, and the mod keeps looking
for it in the background.

## Use

### Commands

Point at a character and use **Add to Conversation**. Each command has a key and a spell:

| Command | Default key | Spell | What it does |
|---|---|---|---|
| Add to Conversation | not assigned | *ULANA: Add to conversation* | Starts a conversation with the character under the mouse cursor, or brings them into the running one. |
| Remove from Conversation | not assigned | *ULANA: Remove from conversation* | The participant under the cursor leaves. The last one leaving ends the conversation. Nothing happens on anyone else. |
| End Conversation | not assigned | *ULANA: End conversation* | Ends the conversation. |
| Add Companions to Conversation | not assigned | *ULANA: Add Companions to Conversation* | Brings every companion close by into the conversation at once. |

The spells are in the **ULANA** spell on your hotbar (a spell container) and cost no action. Choose the keys in
ULANA, under **Settings > Game Mod**.

### Speaking

You speak with ULANA's own keys. This game's profile sets them to:

| Key | |
|---|---|
| **Alt Gr+U** | type a line |
| **Alt Gr+I** | microphone |
| **Alt Gr+O** | the character speaks again |
| **Alt Gr+G** | describe an event |
| **Alt Gr+H** | history |
| **Alt Gr+P** | participants panel |

### During a conversation

- **Who leaves.** A participant who dies, is knocked unconscious, goes out of earshot or leaves the area leaves the
  conversation, and the others are told why. Your character's death, loading a save or going back to the main menu
  ends it.
- **Who you play.** When you switch to another party member, ULANA knows, and whether the new character is within
  earshot. The character you left stays in the conversation once ULANA's switch delay has passed.
- **How they regard you.** Characters hostile to you are told as enemies. A companion's approval of your main
  character sets how they regard you: -40 or lower an enemy, up to 9 an acquaintance, 10 to 39 a friend, 40 and more a
  close friend. For everyone else, ULANA judges from your past conversations.
- **Voices.** ULANA plays them. Each voice comes from the side of the screen the character is on, and speakers turn to
  face the character they talk to.
- **Pauses.** ULANA holds while the pause menu is open. During the game's own dialogues and cutscenes, character
  creation and loading, it does not take your voice or text.
- **Notifications.** The game shows ULANA's messages (for example that a character with that name is already there).
  ULANA's *Notifications display* setting chooses where they appear.

### Actions

Characters can act on what is said. Each action can be switched off in ULANA's **Actions** tab.

| Action | In the game |
|---|---|
| Offended | the companion's approval of you drops |
| Forgiven | the companion's approval of you rises |

Both work only on characters with approval (the companions).

## Settings

Every setting is in ULANA, under **Settings > Game Mod**, with Baldur's Gate 3 selected. Changes reach the game at
once. The mod has no settings file and no in-game menu.

### Mod settings

| Setting | Default | |
|---|---|---|
| Add to Conversation / Remove from Conversation / End Conversation / Add Companions to Conversation | not assigned | the command keys |
| Give ULANA spells | on | off: the spells are taken away and only the keys work |
| Automatically start a conversation with Companions on load | off | after a save is loaded, a conversation starts with every companion within earshot (once per load, when ULANA is running) |
| Add companions radius (m) | 50 | companions farther away are not added (1 to 100) |
| Earshot (m) | 100 | a participant farther away leaves the conversation (0 to 200); 0 turns this off |
| Position updates per second | 5 | speakers' positions, for spatial voices (5 to 10) |
| Speakers face their listener | on | not in combat |
| Approval gained when forgiven / Approval lost when offended | 2 / 3 | 1 to 10 |
| Vanilla dialogue blacklist | `Leave.` | game lines never sent to ULANA: texts separated by `;`. A line containing one is left out (case ignored) |
| Debug log | off | more detail in the mod's log |

### Game events

Each kind has two switches: whether the characters are told, and **Participants react** (they answer at once instead
of with your next message). Events are told only during a conversation.

| Event | Told by default | React by default | |
|---|---|---|---|
| `participant_death` | yes | yes | a participant dies and leaves the conversation, with the killer's name when known |
| `participant_downed` | yes | yes | a participant (who leaves) or your character (who stays) is knocked unconscious, with the attacker's name when known |
| `participant_kill` | yes | no | your character or a participant (or their summon) kills someone who is not a participant |
| `participant_hit` | no | no | your character or a participant is hit, with who struck, never with what; at most once every few seconds |
| `combat` | no | yes | a fight starts or ends around your character or a participant |
| `item` | yes | no | your character gives an item to a participant, or a participant gives one to your character |
| `spell` | yes | no | your character or a participant casts a spell (not weapon attacks or simple actions) |
| `location` | yes | no | the party arrives in a new region, after a loading screen |
| `long_rest` | yes | no | the party makes camp, and wakes up |
| `level_up` | yes | no | a party member grows stronger, told in the world's own words |
| `dialogue_choice` | no | no | a companion approves or disapproves of a choice in one of the game's own dialogues |
| `vanilla_dialogue` | no | no | experimental: what you or a participant says in the game's own dialogues is added to the conversation |

### Character and world context

What ULANA is told about the characters and the world. Equipment has one switch for your character and one for the
others.

| Context | Default | |
|---|---|---|
| equipment | off | what each character wields and wears, e.g. "Wields Longsword (main hand), Longbow (ranged). Wears Studded Leather Armour." |
| location | on | the region the party is in, e.g. "the Shadow-Cursed Lands"; without it, ULANA uses the profile's default location |

The game has no clock or weather the mod can read, so it tells neither.

## For mod authors

This mod does not take events from other mods.

## Limitations

- The mod cannot pause the game while you talk.
- The Escape menu and the inventory screens are not detected as "cannot talk now".
- Voices play through ULANA, without lip sync. Stereo cannot tell front from back: a companion right behind you sounds
  centered.
- If ULANA crashes and is started again while the game runs, it may not find the game until you load a save. This is
  a known issue on ULANA's side.

## Troubleshooting

| Problem | What to check |
|---|---|
| Logs | `%LOCALAPPDATA%\Larian Studios\Baldur's Gate 3\Script Extender\ULANA_BG3\`: `server_log.txt` and `client_log.txt` (the mod), `server_protocol.txt` (every message). Turn on *Debug log* for more. ULANA logs the same messages in its `user\logs\protocol.log`. |
| The game is not connected in ULANA | The Script Extender's console must show `[ULANA] ULANA for BG3 ... server script loaded`. Check that the mod is on in BG3ModManager and that the profile was imported. |
| Nothing happens on a key | The command keys are not assigned until you choose them in the Game Mod tab. If you did, another binding may use the same key. |
| No spells | *Give ULANA spells* is off. |
| Overlay missing | The game is in exclusive fullscreen: use borderless or windowed. |

## For developers

### Build and test

`tools\build.ps1` is the single entry point. It needs Python 3 and [LSLib](https://github.com/Norbyte/lslib)'s
`Divine.exe`. The tests also need ULANA's `bench` build (`lua53.exe`, `fake_game.exe`).

| Command | Does |
|---|---|
| `powershell -ExecutionPolicy Bypass -File tools\build.ps1` | builds `dist\ULANA_BG3.pak`, `dist\bg3-profile-<version>.zip` and `dist\ULANA-BG3-<version>.zip` |
| `tools\build.ps1 -Test` | runs every test first: unit, scenario and reconnect |
| `tools\build.ps1 -Install` | + copies the `.pak` into the game's `Mods` folder |

No machine path is stored in the repository. Each one comes from its parameter, else its environment variable:

| Parameter | Variable | |
|---|---|---|
| `-Divine` | `DIVINE` | LSLib's `Divine.exe` (default: the one on the PATH) |
| `-Ulana` | `ULANA_DIR` | the ULANA repository (default: `Documents\ULANA`) |

- The unit tests run the mod in a stand-in game. They check every message against ULANA's protocol schemas, and the
  profile's `mod_settings` against `core/Manifest.lua`. With `BG3_STORY_HEADER` set to the game's `story_header.div`,
  they also check every Osiris call.
- `tools\test_fake_ulana.ps1` (scenario) plays a whole session against ULANA's fake (`fake_game.exe --as-ulana`).
- `tools\test_reconnect.ps1` (reconnect) kills and restarts the fake. Its last check fails because of the known issue
  under *Limitations*; `build.ps1` only warns about it.

### Layout

The first five folders are in `mod/ULANA_BG3/Mods/ULANA_BG3/ScriptExtender/Lua/` (Lua 5.3).

| Path | |
|---|---|
| `core/` | no game API: manifest, settings, roster, messages, facts, keys, texts, logging |
| `link/` | the only user of the ULANA SDK, which the build copies in as `link/ulana.lua` |
| `features/` | one module per contract item, each declaring its own capability |
| `game/` | Baldur's Gate 3: `GameAdapter.lua` (the port the features use), Osiris and entity access, keys, cursor, camera, spells |
| `entry/` | composition: `Server.lua`, `Client.lua` |
| `game_data/icons/` | the spell icons; `python tools/make_icons.py` (Pillow 11.2+) turns them into the committed DDS files |
| `profile/bg3/` | the game profile imported in ULANA |
| `tests/` | the unit, scenario and reconnect tests, and the stand-in game (`support/`) |
| `third_party/ulana_sdk/` | the SDK, unmodified (`VERSION.txt`) |

### Lifecycle mapping

| Game | Mod |
|---|---|
| the mod loads | nothing is sent |
| a save is loaded, a new game starts | `hello_ULANA`: a new session, then the characters, the input state and the pause state |
| the game is saved | `game_saved` |
| the pause menu opens / closes | `game_paused` |
| back to the main menu, or before a load | `goodbye_ULANA` (`main_menu`) |
| the game closes | `goodbye_ULANA` (`game_closing`) |

## Licence

- **The mod's code:** MIT (`LICENSE`). It contains no code from Mantella or any Mantella mod.
- **The ULANA SDK** (`third_party/ulana_sdk`): MIT.
- **The prompts** (`profile/bg3`): from ULANA, AGPL-3.0, partly derived from
  [Mantella](https://github.com/art-from-the-machine/Mantella) (AGPL-3.0).
- **The character bios** (`profile/bg3/characters.csv`): adapted from bg3.wiki, CC BY-NC-SA 4.0 (non-commercial, share
  alike). See `profile/bg3/characters_csv_attribution.txt`, which must stay with them.
