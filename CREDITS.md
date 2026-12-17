# Credits and licences

**Outpost 6**, a game by **Somewhat Decent Software** (https://somewhatdecentsoftware.itch.io/).
An unofficial Cataclysm fan game: it is not made or endorsed by the teams behind Cataclysm: Bright Nights
or Cataclysm: Dark Days Ahead.

With help from **Claude**, an AI assistant by Anthropic (programming and writing).

The same credits are in the game (main menu → Credits), with every sound's author and Godot's licence and
third-party notices, which an exported build must carry (`scripts/ui/credits_panel.gd` reads them from
the engine and from the soundpacks' credits files).

All of the game is Outpost 6's own work under the MIT licence: its code, art, content
(`data/mods/outpost6/`, written for the game in Cataclysm's JSON format, reusing Cataclysm's ids so the two
fit together), tileset, sounds and translations. Nothing from Cataclysm comes with it. A player can import
Cataclysm: Bright Nights' content from the mod manager, which downloads it (with the CC-Sounds soundpack)
from their own repositories; they are credited below, and in the game once they are installed.

## Licences at a glance

| What | Where | Licence |
|---|---|---|
| Outpost 6's code | `scripts/`, `tests/`, `main.tscn`, `project.godot`, `.github/` | MIT (`LICENSE`) |
| Outpost 6's art | `art/`, `icon.svg`, `icon.png` | MIT (`LICENSE`), except the two logos below |
| itch.io, GitHub and X logos | `art/logo_itchio.png`, `art/logo_github.png`, `art/logo_x.png` | trademarks of their owners; shapes from Simple Icons (CC0) |
| Outpost 6's content | `data/mods/outpost6/`, `data/mods/o6_bn_rules/`, `data/mods/example_mod/` | MIT (`LICENSE`) |
| Outpost 6's tilesets | `data/tilesets/Outpostx16/`, `data/tilesets/Outpostx8/` | MIT (`LICENSE`) |
| Outpost 6's sounds | `data/soundpacks/OutpostBasic/` | MIT (`LICENSE`) |
| Translations | `lang/` | MIT (`LICENSE`) |
| Godot Engine | (the engine) | MIT, with its third-party parts' licences (shown in the game's Credits) |
| Cataclysm: Bright Nights data (optional download) | the user folder's `mods/bn/` | CC BY-SA 3.0 (`cataclysm/LICENSE.txt` there) |
| CC-Sounds (optional, with the Cataclysm import) | the user folder's `soundpacks/CC-Sounds/` | CC BY-SA 4.0 (`LICENSE.txt` there); each sound its own, see below |

The full texts of the two Creative Commons licences are in `LICENSES/`.

## Cataclysm: Bright Nights

Outpost 6 is a fan game based on **Cataclysm: Bright Nights** (https://github.com/cataclysmbn/Cataclysm-BN)
and uses its data format. Its own content reuses CBN's ids, so that CBN's content and tilesets fit the game,
but none of CBN's text, numbers or art.

- The mod manager's **Import Cataclysm Content** window can download CBN's game data (`data/json/` and
  `data/names/`) from GitHub, at the stable release the game is tested with (v0.13.0), or copy it from a
  player's own copy of Bright Nights. It is installed unmodified as the mod `bn` in the player's mods folder,
  with CBN's licence file and the version it came from. CBN's tilesets (`gfx/`, not the isometric one) and
  soundpacks (`data/sound/`) are imported with it, unmodified, into the player's tilesets and soundpacks
  folders, each with CBN's licence and a note saying where it came from; removing CBN removes them too.
- The credits always thank Cataclysm: Dark Days Ahead and Bright Nights and their contributors, with links
  and licences; the **Imported Content** tab (shown once something was imported) has the imported
  content's credits, what was changed and the full licence texts.
- With it, `data/mods/o6_bn_rules/` applies Outpost 6's own rules to it (which tools mine rock, bushes,
  door peepholes, bites, no mutagen recipes): Outpost 6's values, set on CBN's objects by id. MIT.
- Bright Nights continues Cataclysm: Dark Days Ahead (https://github.com/CleverRaven/Cataclysm-DDA), which
  continues the original Cataclysm by Whales.

CBN's game content is licensed under **Creative Commons Attribution-ShareAlike 3.0 Unported**
(https://creativecommons.org/licenses/by-sa/3.0/).

## Translations

**Polish** (`lang/pl/`): the game's text (`game.po`) and its content (`content.po`), translated by Somewhat
Decent Software, with Claude (Anthropic). MIT, like the rest of the game.

## Tilesets

- **Outpostx16** (`data/tilesets/Outpostx16/`): the game's own 16×16 pixel art, lit from the top left,
  with walls that join up and plants that change with the seasons. It draws Cataclysm: Bright Nights'
  content too (its own pictures of it, by Outpost 6, used only when a player has added Cataclysm). MIT.
- **Outpostx8** (`data/tilesets/Outpostx8/`): the game's second tileset, 8×8 symbols on a
  dark ground, after mock-ups by Somewhat Decent Software, with clothes drawn on people. It covers the same
  content as the one above. MIT.
- Tilesets a player adds or imports (Cataclysm's own, say) keep their own authors and licences.

## Sound

- **Outpost Basic** (`data/soundpacks/OutpostBasic/`): the game's own basic sounds, generated for it. MIT.
- **CC-Sounds** (optional: downloaded with the mod manager's Cataclysm import) by Fris0uman and contributors
  (https://github.com/Fris0uman/CDDA-Soundpacks), continuing the CO.AG soundpack begun by SkyBreach. It is
  licensed **CC BY-SA 4.0**. The download is its `sound/CC-Sounds` folder at a fixed commit, with the
  pack's `LICENSE.txt` and a note of what was changed (`CHANGES_OUTPOST6.txt`).
  - Its sound effects come from freesound.org. Every folder has a `credits.md` (or `credits.txt`) naming
	each sound's author, licence and source; the in-game Credits list them all.
  - Three sounds are left out when it's downloaded: the two curtain sounds, whose licence the pack's
	credits disagree on (CC BY in one file, CC BY-NC in another), and the metal door's closing sound
	(Sampling Plus 1.0). What used them plays the window sounds and the metal door's opening sound (CC0,
    Fabrizio84) instead. All the sounds kept are CC0 or CC BY.

## Logos

The main menu's corner buttons link to the game's pages on itch.io and GitHub and to its news on X. Their
logos are trademarks of itch.io, GitHub and X Corp., used only to point to those pages; the shapes are from **Simple Icons**
(https://simpleicons.org), released under CC0.

## Godot Engine

Made with Godot Engine (https://godotengine.org), MIT licence. Godot includes third-party components under
their own licences (FreeType, the Open Sans font and others); the in-game Credits → Licences tab shows all
of them, read from the engine itself.
