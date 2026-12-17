# How the code is put together

This is a map of the code for potential future maintainers. Every script also starts with a comment
saying what it is for; read that first when you open one.

## The shape of it

Outpost 6 has one scene, `main.tscn`, whose script (`scripts/main.gd`) builds everything else in
code. There are no other scenes and almost no resources: screens and panels are built from code
(`scripts/ui/ui.gd` has the small helpers they share), and the game's content is read from the CBN
JSON files at start-up.

### Autoloads

Five scripts are autoloaded (see `project.godot`) and can be used from anywhere:

| Name | Script | What it holds |
|---|---|---|
| `Lang` | `core/lang.gd` | Translations: loads the PO/MO files of the chosen language. `Lang.t()` translates in static code (instances use Godot's `tr()`), `Lang.c()` translates CBN content with its context. |
| `Settings` | `core/settings.gd` | The player's settings (`user://settings.cfg`): display, sound, language, mods, key bindings. |
| `Content` | `core/content.gd` | Every piece of content, loaded from the mods: items, monsters, terrain, furniture, recipes, constructions, professions, vehicle parts and more, plus the active tileset. Also `Content.balance()`: the game's own numbers (see [CONTENT.md](CONTENT.md)). |
| `Game` | `game/game_state.gd` | The game in progress: the clock, speed and pause, the difficulty, the survivor under direct control, and the message log (`Game.note()`). |
| `Sound` | `core/sound.gd` | The active soundpack and sound playback. `core/sfx.gd` decides which sound each thing makes. |

### Start-up and the flow of a game

`main.gd` loads the content (showing a loading screen), then the title screen (`ui/main_menu.gd`).
*New Game* opens character creation (`ui/new_game.gd`), which hands a config dictionary to
`main.start_game()`. That builds the base: a `World` (`world/world.gd`) with its map, survivors and
everything else, and the HUD (`ui/hud.gd`). The intro (`ui/intro.gd`) may then play over it.

A raid is a second `World` (`main.site_world`), built by `World.build_expedition()` from the place's
CBN mapgen. While a party is on a raid the base waits (its simulation doesn't run); when they leave,
the raid world is freed and the party goes home. `world.mode` is `"base"` or `"expedition"`, and some
systems only run in one of them.

Saving (`game/save_game.gd`) writes the base world, a raid in progress, and the clock and log to one
compressed file. Loading rebuilds the worlds from it. Jobs in progress aren't saved: survivors pick up
their work again.

## The world and the simulation

`World` owns a map (`world/map_data.gd`), the actors on it, the vehicles, the colony's orders
(blueprints, designations, zones) and the systems that act on them. It also takes the map's mouse and
keyboard input.

**Time.** `World._physics_process()` runs the simulation in fixed steps (`_tick(dt)`), several per frame
at higher game speeds. `dt` is real seconds at normal speed. Two scales from the balance data matter
everywhere:

- `clock_scale` (86.4): the game clock runs this much faster than real time, so a game hour passes in
  about 42 seconds. `Game.time` counts game seconds since arrival. Work times (building, crafting)
  come from CBN in game minutes and are measured on that clock.
- `move_scale` (4): movement is this much faster than CBN's speeds (CBN's one tile a second at speed 100
  would feel very slow in real time). Speeds keep their ratios.

**One tick** (`World._tick`) runs, in order: fields (fire, smoke, acid), light, the fog of war (raids),
then every survivor, hostile and neutral NPC, vehicle, monster and ally; then doors, weather and
seasons, thrown objects, hourly processes (food spoiling, rain, crops, brewing), the power grid, zones,
item timers, the raid site's own timers, and finally hordes and events. `ui/profiler_panel.gd` (debug mode, F3) shows how long
each part takes; `core/prof.gd` is the store behind it.

**Cells and pixels.** Positions on the map are cells (`Vector2i`). Actors move freely in pixels; a tile
is `map.T` pixels wide (it depends on the tileset), and `actor.cell()` / `map.center(c)` convert.

**Floors.** A map with several floors keeps them side by side in one big grid, each floor a
`map.lw × map.lh` block, with solid "void" between them. A cell therefore also says which floor it is on
(`map.level_of(c)`, `map.shifted(c, dz)`), and everything that works on cells works on every floor.
Stairs (and ladders, lifts, downspouts) link a cell on one floor to one on the next; pathfinding between
floors goes through those links. Ground level is always the block at (0, 0).

**Pathfinding.** `MapData` keeps walkability grids (`astar_s` for survivors, who go through doors; `astar_z` and `astar_zb` for zombies, the second
letting them path through walls they can bash),
labels each floor's walkable areas (`map.region(c)`) so "can I get there at all" is cheap
(`map.reachable()`), and a graph of the stairs between floors. These are updated as tiles change rather
than rebuilt, because the biggest raid maps have hundreds of thousands of tiles.

**Drawing.** `world/map_renderer.gd` draws the map in 16×16-tile chunks (`world/map_chunk.gd`) with the
active CBN tileset (`core/tileset.gd`), redrawing a chunk only when something in it changes.
`world/overlay.gd` draws orders, zones and markers; `world/lighting.gd` and `world/fog.gd` draw light and
the fog of war; `world/effects.gd` draws short-lived effects (tracers, muzzle flashes, blood).

## Survivors and work

`actors/actor.gd` is the base of everything that moves: per-pixel movement along a path, HP, and the
simple procedural animation. `actors/survivor.gd` adds needs, skills, inventory and clothing, combat,
and the AI; `actors/monster.gd` adds CBN monster behaviour (chasing, bashing through walls, special
attacks).

**The AI.** A survivor is either under direct control (the player drives them: `Game.controlled`) or
runs on their own. On their own, every tick they first see to danger (fighting back, fleeing, manning a
defensive post when a horde comes), then urgent needs, and otherwise do their job. When they need a new
one, they ask the job manager.

**Jobs** (`game/jobs.gd`). A job is a small state machine (`Job.step()`, called every tick, returns
`RUNNING`, `DONE` or `FAILED`). `Jobs.Manager.find_job(survivor)` goes through the survivor's tasks in
the order of their priorities (the Tasks menu: combat, building, mechanics, farming, crafting and
hauling) and returns the first job it finds: build this blueprint, haul those planks, craft that
batch. `NeedsManager` does the same for needs (eat, drink, sleep, rest). Orders the player gives
directly (the right-click menu) are `OrderJob`s that come before the schedule.

**Building and crafting** come straight from CBN data: `game/construction.gd` applies CBN construction
rules, `core/requirements.gd` turns CBN requirement data (components, tools, qualities) into something
the jobs can check and fetch, and `game/disassembly.gd` takes items apart.

## The big systems

| Area | Where | Notes |
|---|---|---|
| Combat | `game/combat.gd`, `survivor.gd` (aim, dispersion, recoil) | Ranged fire uses CBN's dispersion sources added up (gun, ammo, skill, stats, encumbrance, aim), in arcminutes. Melee uses CBN's to-hit and damage. |
| Needs and health | `game/needs.gd`, `game/medicine.gd` | Calories, thirst, fatigue, temperature, wounds, infections, morale. |
| Hordes and events | `game/horde.gd`, `game/events.gd`, `game/npc_ai.gd` | Noise raises "attention"; attention raises the chance of an event each hour (a horde, bandits, a stranger, animals...). |
| Exploration | `game/exploration.gd`, `game/locations.gd`, `world/expedition_map.gd`, `world/mapgen.gd`, `world/lab_gen.gd` | Scouting finds places from CBN's overmap data; a raid builds the place from its CBN JSON mapgen. CBN's classic underground labs are laid out by CBN's overmap generator and built by Lua there: `lab_gen.gd` lays out a smaller one from CBN's JSON lab rooms. Other "mutable" specials (anthills, the slime pit) and Lua/C++ mapgen aren't supported. |
| Vehicles | `vehicles/` | Vehicles are CBN parts on a grid of mounts with real-time physics. `vehicles.gd` is the data, `vehicle.gd` the vehicle itself, `vehicle_systems.gd` everything electrical and mechanical, `vehicle_trips.gd` vehicles on raids. |
| Power | `game/power.gd`, `game/grid.gd` | Battery tools, cells, and the base's power grid. |
| Traits, mutations and bionics | `game/traits.gd`, `game/mutations.gd`, `game/bionics.gd`, `game/enchant.gd`, `game/surgery.gd` | CBN starting traits, and mutations gained from mutagen, live in a survivor's `traits`. Bionics are installed on an Autodoc (`surgery.gd`, CBN's odds) and run on bionic power. What CBN keeps as data (stat bonuses, armour, enchantments) is read from it (`enchant.gd` adds the enchantments up); what CBN does in C++ is coded by id. The patch mod lists those that do nothing here. |
| Recreation | `game/recreation.gd` | Break-time furniture (training, games, music) and portable games, from CBN's pseudo items and the game's own settings. |
| Farming | `game/farming.gd` | Planting, growth by season, wild plants growing back. |
| Saving | `game/save_game.gd` | See above. |
| Difficulty | `core/difficulty.gd` | Every difficulty option is a path into the balance data and a way to change it (set, scale...). The difficulty window is generated from that list. |

## The interface

`ui/hud.gd` is the in-game interface: the top bar, the survivor list and details, the menus along
the bottom (Building, Crafting, Orders, Tasks, Storage, Vehicles, Exploration, each its own script),
the log, the right-click menu and popups. Panels can be dragged and resized; their positions are remembered in the settings.
Lists that can be rearranged by drag and drop (the survivor list, the crafting queue, a survivor's bionics and
mutations) use `ui/reorder.gd`: the dragged row stays in the list, darker, where it would land.

Keys are actions in Godot's InputMap, defined and bound in `core/keybinds.gd` and rebindable in
Settings. Any text that names a key asks `Keybinds` for it, so it always shows the player's binding.

## Conventions

- **Data first.** If CBN has data for something, the game reads it rather than hard-coding it. The game's
  own rules and numbers are data too, in `data/mods/outpost6/json/own/scenario.json` (`Content.balance()`), so
  they can be tuned and changed by difficulty settings and mods.
- **CBN names.** CBN means Cataclysm: Bright Nights, BN its game, CDDA its parent game Dark Days Ahead.
  Comments say "as CBN does it" where the code follows CBN's own C++ behaviour, and name the CBN
  function when that helps.
- **Static helpers.** Many game systems are scripts of static functions (`Combat`, `Needs`, `Supplies`,
  `Farming`...) preloaded as constants where they are used, rather than nodes. They take the world as
  their first argument.
- **Text.** Everything a player reads goes through `tr()` (instances) or `Lang.t()` (static code). Strings
  in constant tables are marked with a `# tr` comment, or a `# tr-begin` / `# tr-end` block, so the
  language tool finds them. Messages for the log go through `Game.note(category, text, colour, cell)`.
- **Debug mode** (Settings, or F12) adds the Debug menu, the profiler and the Debug tab in the log, where
  data warnings and engine errors appear.

## Command-line options

`main.gd` reads options after `--` on the command line. For automated runs:

- `--autostart` starts a new game straight away (the default survivors), `--seed=N` fixes the random
  seed, `--survivors=N` sets how many, `--difficulty=NAME` picks a difficulty profile.
- `--test=PATH` runs `tests/PATH.gd` once the game is up (see [tests/README.md](../tests/README.md));
  `--menu-test=PATH` does the same on the title screen.
- `--update-lang` writes the English language files and updates the others, then quits.
- `--intro` plays the intro in an automated run (it is skipped there otherwise).
- `--lang=CODE` and `--tileset=NAME` override the settings; `--new-game` opens character creation
  instead of the title screen.

For trying things out by hand:

- `--speed=N` starts at game speed N; `--debug-combat` prints every attack roll.
- `--horde-at=FRAMES` sends a horde after that many frames; `--stress=N` adds N zombies to it and prints
  frame times every 300 frames.
- `--raid-at=FRAMES` sends three survivors on a raid to a nearby location after that many frames
  (`--wild=KIND` to a wilderness spot instead, `forest` for example).
- `--shot=PATH --shot-frames=N` saves a screenshot after N frames and quits (on the title screen too,
  without `--autostart`). It needs a display, not `--headless`.
