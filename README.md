# Outpost 6

A real-time colony survival game set in the world of Cataclysm, made with Godot 4 and GDScript.
You lead a handful of survivors who answered a radio call to Outpost 6 and found it empty.
Build up the outpost, keep everyone fed, warm and sane, and send raids into the ruins around it.
Every survivor runs on their own, by the tasks you give them, and you can take direct twin-stick
control of any of them at any time.

The game comes with its own base content (items, monsters, buildings, recipes, professions, map pieces),
written in the JSON format of [Cataclysm: Bright Nights](https://github.com/cataclysmbn/Cataclysm-BN) (CBN).
It can also use CBN's own, much larger content, loaded as it is: the mod manager's **Import Cataclysm
Content** button downloads it from GitHub (CBN 0.13.0, the stable release the game is tested with) or imports
your own copy of Bright Nights, newer if you like, together with CBN's tilesets and soundpacks, its
translations (from a copy of the game) and the fuller CC-Sounds soundpack. Nothing from Cataclysm comes with
the game.
Outpost 6 is an unofficial fan game, not made or endorsed by the Bright Nights or Dark Days Ahead teams.

By [Somewhat Decent Software](https://somewhatdecentsoftware.itch.io/). The game is MIT-licensed; what a
player downloads into it keeps its own licences (see [Licences](#licences)).

## Running it

1. Install **Godot 4.5** (the standard build; .NET isn't needed).
2. Open `project.godot` in Godot. The first import takes a minute.
3. Press **Play** (F5).

There's nothing to build. The game opens on the title screen; *How to Play* in the menu explains the
controls and the basics, using the player's own key bindings.

## Where things are

```
project.godot, main.tscn   the project and its one scene (scripts/main.gd builds everything else)
scripts/
  core/       content loading (CBN data, mods, tilesets, soundpacks, translations), settings, keys
  game/       game rules: combat, jobs, needs, hordes, events, exploration, saving, crafting, power...
  world/      the map and what happens on it: map data and pathfinding, mapgen, drawing, light, fog
  actors/     survivors and monsters
  vehicles/   vehicles: data, physics, systems, raids
  ui/         every screen and panel
data/         all content, as mods and packs; Godot doesn't import it (data/.gdignore)
  mods/outpost6/  Outpost 6's own content: the base content (json/base/; Cataclysm's, when imported, loads
                  after it and replaces what they share) and the scenario and rules (json/own/)
  mods/o6_bn_rules/  the CBN compatibility patch: Outpost 6's rules for Bright Nights' content, loaded with it
  mods/example_mod/    example content for modders, something of every kind
  tilesets/Outpostx16/    Outpost 6's own tileset, "Outpostx16" (16x16)
  tilesets/Outpostx8/  its second tileset, "Outpostx8": 8x8 symbols
  soundpacks/OutpostBasic/  Outpost 6's own basic sounds, "Outpost Basic"
(Cataclysm: Bright Nights' data and CC-Sounds, when a player imports them from the mod manager, go into
the user folder: mods/bn/ (with CBN's translations in mods/bn/lang/) and soundpacks/CC-Sounds/; CBN's tilesets and soundpacks into tilesets/ and
soundpacks/ there.)
lang/         translations (PO files); see lang/README.txt
art/          Outpost 6's own artwork
tests/        automated tests, benchmarks and content reports (tests/README.md)
docs/         how the code is put together, and how the content works
```

The two documents to read before changing anything:

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the code is organised, the main loop, the big
  systems, and the conventions the code follows.
- [docs/CONTENT.md](docs/CONTENT.md): how the game uses CBN's data, how mods work, and where the game's
  own rules and numbers live.
- [docs/intro_text_rewrite.md](docs/intro_text_rewrite.md): a rewrite of the intro and the radio
  broadcast, not in use, kept in case it's wanted.

## Tests

```
tests/run_tests.sh                     # the core suite, on Outpost 6's own content (Godot on the PATH, or GODOT=/path/to/godot)
tests/run_tests.sh --cbn               # the optional CBN suite, with Cataclysm's content imported
tests/run_tests.sh haul_test fog_test  # some of them
```

Each test starts a new game, checks one area of the game, and prints a `PASS` or `FAIL` line for each
check. See [tests/README.md](tests/README.md) for how they work and how to write one.

## Translations

The game's text and its own content can be translated with PO files: one per language,
`lang/<code>/game.po`. Imported content brings its own translations (every language Bright Nights has),
which are used along with the game's for the same language, and a translation can also come in a mod.
`lang/README.txt` explains how. The game ships with Polish (`lang/pl/`).

In code, use `tr("...")` (or `Lang.t("...")` in static functions) for text, and
`Lang.n("one ...", "many ...", count)` for anything that changes with a number, rather than adding an "s":
languages differ in how many plural forms they have (Polish has three). Keep a message's placeholders in
one string, in an order a translation can follow. After changing any player-facing text in the code,
regenerate the English file (this also brings every other language's files up to date):

```
godot --headless --path . -- --update-lang
```

(A test checks that `lang/en/game.po` is up to date.)

## Exporting

- `export_presets.cfg` has Linux and Windows presets (Project → Export; install Godot's export templates
  first). Their filters pack `lang/`, `LICENSE`, `LICENSES/` and `CREDITS.md`, and leave `tests/`,
  `docs/` and `.github/` out.
- `data/` isn't packed into the export (it has a `.gdignore`). Copy the whole `data/` folder next to the
  executable; the game looks for it there, and says where it should be if it's missing.
  `data/README.txt` says what the folder is and its licence, for when it travels on its own.
- The Credits screen shows Godot's licence and its third-party notices, which an exported build must
  carry.

## Forking

Outpost 6 is meant to be easy to take and change. Please give a fork its own name and look, so players
can tell it apart from Outpost 6:

- the game's name: `config/name` in `project.godot` (it also names the save folder);
- the studio's name and page, and the game's pages behind the main menu's corner buttons: `STUDIO`,
  `STUDIO_URL`, `ITCH_URL` and `GITHUB_URL` in `scripts/ui/credits_panel.gd`;
- the icon (`icon.png`, drawn from `icon.svg`) and the title-screen art (`art/`).

Keep the game's copyright notice (`LICENSE`), and anything a fork bundles credited and under its licence:
the Credits screen does that for what a player downloads, as long as the licence and credits files stay
in place.

Bug reports: `.github/ISSUE_TEMPLATE/bug_report.yml` is a GitHub issue form. In the game, *Settings →
Game → Bug report* copies a report (system, settings, recent log lines) to paste into it.

## Licences

All of Outpost 6 is under MIT, © 2026 Somewhat Decent Software (see `LICENSE`): the code (`scripts/`,
`tests/`, `main.tscn`, `project.godot`), the art (`art/`, `icon.svg`, `icon.png`), its own tileset and
sounds (`data/tilesets/Outpostx16/`, `data/tilesets/Outpostx8/`, `data/soundpacks/OutpostBasic/`), its content (`data/mods/outpost6/`, written
for the game in Cataclysm's JSON format, `data/mods/o6_bn_rules/` and the example mod) and its translations
(`lang/`). Not the itch.io and GitHub logos in `art/`, which are their owners' trademarks.

Nothing from Cataclysm comes with the game. What a player adds from the mod manager keeps its own licence,
and its licence file is installed with it:

- **Cataclysm: Bright Nights data** (downloaded into the user folder's `mods/bn/`, its tilesets and
  soundpacks into `tilesets/` and `soundpacks/`): CC BY-SA 3.0, by the CBN contributors. The credits'
  Imported Content tab has its full licence text.
- **CC-Sounds** (downloaded with the import, into the user folder's `soundpacks/CC-Sounds/`): CC BY-SA 4.0; each sound has
  its own licence and author, listed in the pack's credits files. Three sounds whose licences were unclear
  are left out when it's downloaded.

The full texts of those two Creative Commons licences are in `LICENSES/`. [CREDITS.md](CREDITS.md) lists
every source and its authors, and the in-game Credits screen shows the same.
