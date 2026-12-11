# Outpost 6

Outpost 6 is a Cataclysm-inspired base-building game. Take over an abandoned Old Guard outpost, set up defences, explore for loot, fend off attacks and find out what happened to the outpost's previous inhabitants.

The game is designed to work with Cataclysm: Bright Nights JSON definitions. You can use CBN mods, tilesets and soundpacks, and you can even use CBN itself as a mod. Dark Days Ahead compatibility is planned for the future.
Outpost 6 is an unofficial fan game, not made or endorsed by the Bright Nights or Dark Days Ahead teams.

By [Somewhat Decent Software](https://somewhatdecentsoftware.itch.io/)/[ZimnyBigos1](https://github.com/zimnybigos1). The game is MIT-licensed; what you download into it keeps its own licences (see [Licences](#licences)).


## Disclaimer

This is a personal project - feel free to submit any issues or feedback, fork the game or modify it in any way you want - but I'm currently NOT looking for contributors.


## Running it

###Godot

1. Install **Godot 4.5** or newer (the standard build; .NET isn't needed).
2. Open `project.godot` in Godot. The first import takes a minute.
3. Press **Play** (F5).

###Releases

1. Download a build from the "releases" page that matches your OS, unzip and play

## Forking

The two documents to read before changing anything:

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the code is organised, the main loop, the big
  systems, and the conventions the code follows.
- [docs/CONTENT.md](docs/CONTENT.md): how the game uses CBN's data, how mods work, and where the game's
  own rules and numbers live.


Outpost 6 is meant to be easy to take over and modify. Please give a fork its own name and look, so players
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
