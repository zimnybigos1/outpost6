# How the content works

Almost everything in the game is data, in the JSON format of Cataclysm: Bright Nights (CBN): the items,
monsters, terrain, furniture, recipes, constructions, professions, vehicles and maps of Outpost 6's own base
content (or of CBN, when a player adds it), and Outpost 6's own scenario and numbers. This document explains where it lives, how it is loaded, and how to change it.

## Where content lives

```
data/
  mods/
	outpost6/        Outpost 6's own content: the base content (json/base/: items, monsters, buildings,
                     recipes, maps...) and its scenario and rules (json/own/); needs no other mod
	o6_bn_rules/     the CBN compatibility patch: Outpost 6's rules for CBN's content, loaded by itself whenever CBN is
    example_mod/     example content for modders: something of every kind, with notes
  tilesets/Outpostx16/    the game's own tileset
  tilesets/Outpostx8/  its second tileset: 8x8 symbols
  soundpacks/OutpostBasic/  the game's own basic sounds
```

CBN's own content isn't part of the game. The mod manager's Import CBN content window downloads it
(release v0.13.0, pinned in `scripts/core/downloads.gd`, so a CBN update can't break the game) or copies it
from a player's copy of Bright Nights into the user folder as the mod `bn`: CBN's data folder, unmodified
(`cataclysm/`), with a `modinfo.json`. CBN's tilesets and soundpacks come along into `user://tilesets` and
`user://soundpacks`, each marked with `IMPORTED_FROM_BRIGHT_NIGHTS.txt` (a player's own folder of the same
name is left alone); removing CBN removes the marked ones. When it's there it loads after Outpost 6's own mod and replaces its
base content wherever they share an id (and its maps of a place replace Outpost 6's); the ids are the same,
so the rest of the game, the tilesets and saves work with either. Outpost 6's things that CBN lacks stay. The import then
downloads the CC-Sounds soundpack the same way (marked as imported too), and, from a copy of the game (or a zip
with `lang/po`), brings all of Bright Nights' translations, as the mod's own (`mods/bn/lang/<code>/cataclysm.mo`; one for a
language the game has goes under the game's code, `pl_PL` as `pl`). Only languages with the game's own
`game.po` are offered; picking one uses the imported content's translation for it too, and the mod manager
warns when there isn't one.

Saves keep the list of mods they were played with (`mod_list` in the header, with `core_off`). Loading a
save made with other mods asks first: it lists what differs, and when all the save's mods are installed it
can restart the game with them and load the save straight away (`Settings.load_on_start`).

`data/` has a `.gdignore`, so Godot doesn't import it: the game reads the files at run time, from the
project folder when run from the editor and from a `data/` folder next to the executable in an export.

The player has their own folders in Godot's user data folder (`user://mods`, `user://tilesets`,
`user://soundpacks`, `user://lang`). Things there come first: a mod there with the same id as a built-in
one is used instead of it. The mod manager (main menu → Mods) opens all of these folders.

## Loading

`core/content.gd` (the `Content` autoload) loads the mods in order: by default Outpost 6 (`outpost6`),
then CBN (`bn`) if the player imported it, then the player's chosen mods, then the ones loaded by
themselves (`o6_auto`: the CBN compatibility patch). The mod manager lists them in that order and can move any of
them up or down (`Settings.mod_order`); a mod always stays after the mods it depends on
(`Content.order_for`). The first two are the core content: on unless the player turns them off in the mod
manager (which warns first; `Settings.core_off`). A mod's `"o6_base_content"` folder holds content that a
later mod replaces rather than adds to: its objects give way to later ones with the same id (a monster
group's monsters aren't merged with them), and its maps of a place to a later mod's maps of it. A mod
is a folder with a `modinfo.json` (CBN's `MOD_INFO` format) and JSON files of CBN objects.

Loading follows CBN's own rules, so CBN-format mods work: objects override earlier objects of the same
type and id, and `copy-from`, `abstract`, `extend`, `delete`, `relative` and `proportional` work as in
CBN. Unit strings (`"250 ml"`, `"4 kg"`, `"30 m"`) are parsed by `core/units.gd`.

After loading, the game writes `load_report.txt` to the user folder: every CBN type it doesn't use, every
field it ignores and every flag it doesn't implement, with counts. It is the list to look at for what's
left to support.

What the game reads from CBN, roughly:

- **Items**: weight, volume, price, qualities (as tools), melee damage, guns (dispersion, sights, range,
  magazines, fire modes, mods), ammo, armour (coverage, encumbrance, materials), comestibles, use actions.
- **Constructions** → the Building menu; **recipes** → the Crafting menu; uncraft recipes → taking
  things apart.
- **Terrain and furniture**: movement cost, cover, bashing, deconstruction, workbenches, examine actions,
  connections (wall sprites), light, flags.
- **Monsters**: HP, speed, attacks, armour, vision, special attacks, death drops, evolution.
- **Item groups and monster groups**: loot, harvests, death drops, the monsters in hordes and on raids.
  `MONSTER_BLACKLIST` / `MONSTER_WHITELIST` (by id or monster category; `"mode": "EXCLUSIVE"`) take
  monsters out of every group, as in CBN ("No Fungal Monsters", "Dark Days of the Dead"); like CBN, the
  objects in a mod's `modinfo.json` besides its `MOD_INFO` are read as content too.
- **Gun mods** fit any slot a gun has, CBN's own or one a mod names (a custom gun's "receiver"); a gun
  whose only mode is `MELEE` fires once a mod gives it a mode.
- **Professions** and **starting traits** for survivors; **mapgen** and the **overmap data** for the
  outpost and every raid location; **vehicles** and vehicle parts; regional settings for the wilderness.

## Outpost 6's own content

`data/mods/outpost6/` (see its README for every file):

- `json/base/` is the base content, generated from scripts kept outside the project; edit its JSON like
  any mod's. It includes vehicle turrets (CBN's ids: `m249`, `mounted_huge_crossbow`, and rifle and
  shotgun mounts), a turret control unit, plating, rams and spikes, solar panels and storage batteries
  for vehicles and for a building's power grid, electric motors, an army Humvee with a machine gun on top,
  and an electric car with solar panels (CBN's `electric_car`) that runs on sunlight.
- `json/own/` holds what is new: the scenario and the balance numbers (`scenario.json`), the outpost's map,
  Outpost 6's own effects and moods, the mining quality, trait rules, map extras.
- Outpost 6's rules for CBN's objects are a mod of their own, `data/mods/o6_bn_rules/`: each sets
  Outpost 6's values on a CBN object by id, with a `"//"` note saying why. It's marked `"o6_auto"`: loaded
  by itself whenever everything it depends on (CBN, Outpost 6) is. CBN's own files are never edited, so
  the CBN data can be updated by downloading a newer copy.

### The balance numbers

`json/own/scenario.json` has two objects:

- `o6_scenario`: how a game starts (the date and hour, how many survivors, the points pool, stat and skill
  limits, the base map, the default professions).
- `o6_balance`: every number the game's own rules use, grouped by system (`horde`, `needs`, `fire`,
  `vehicles`, `farming`, `power`, `npcs`...), each with a `"//"` note explaining it. The code reads it
  through `Content.balance()`.

Two numbers shape the whole game:

- `clock_scale` (86.4): the clock runs this many times faster than real time, so a game hour takes about
  42 seconds at normal speed. CBN's work times (in game minutes) are measured on this clock.
- `move_scale` (4): people and monsters move this many times faster than CBN's speeds, which would feel
  very slow in real time. Speeds keep their ratios.

**Difficulty settings** (`core/difficulty.gd`) are changes to `o6_balance`: each option names a path in it
(like `horde.grace_days`) and how it changes it (set it, or multiply it). The New Game difficulty window
and the saved profiles come from that list. To make a number adjustable, add an option there.

### Recreation furniture

What survivors use on their breaks (`scripts/game/recreation.gd`): furniture (or terrain) whose
`crafting_pseudo_item` has Cataclysm's `train_skill` use action is practised on, from its
`training_skill_min_level` up to (not including) its `training_skill_max_level`, at its `training_skill_xp`
each `training_skill_interval` minutes, tiring them by `training_skill_fatigue`; one with `PLAY_GAME` is
played for morale. A `USES_GRID_POWER` item with `charges_per_use` needs the power grid. That's how
Bright Nights' exercise machines, punching bags, pool tables and server stacks work as they are.
`o6_recreation` (`json/own/recreation.json`) adds to that by furniture id: how many can play at once,
pianos heard by everyone near, gambles with outcomes (the Blackjack and hookers mod's table: won or lost,
even odds), what survivors are said to be doing there, and furniture Cataclysm has no use for. The base
content has a punching bag (Unarmed), a training dummy (Melee), a dartboard (Throwing) and a pool table.

On a break a survivor picks at random among everything in reach: a book, each kind of furniture, each
game in storage, a game someone else has started, or just sitting (`sit_weight`). Whatever gave them a
mood can't be used again until that mood has worn off; a gamble is blocked by either of its outcomes.
Games are items with Cataclysm's `PLAY_GAME` or `PORTABLE_GAME` use action (handhelds use their batteries);
`o6_recreation`'s `games` says how many can play each one and what they're said to be doing. Instruments
(`musical_instrument`) are never picked on breaks: they're played when you order it from the right-click
menu, and everyone in earshot gets the mood (and every zombie in earshot hears it).

### Bionics and mutations

Both use Cataclysm's own objects and rules, so CBN's are read as they are.

**Bionics** (`scripts/game/bionics.gd`, `surgery.gd`): a `bionic` object, plus its CBM item
(`BIONIC_ITEM`, with `difficulty`). CBMs are installed only on an Autodoc: furniture with the `AUTODOC` flag
with an `AUTODOC_COUCH` beside it, an item with the `ANESTHESIA` quality holding enough charges, and the
best survivor at the console. The chance and the anesthetic follow Cataclysm's formulas (Intelligence,
First Aid, Computers and Electronics against the CBM's difficulty); a failure ruins the CBM and can hurt
the patient or leave a faulty bionic. Bionics come out the same way (harder: the difficulty + 2), and the
module comes back, unless the bionic says it can't (`can_uninstall`, `no_uninstall_reason`) or came with
another one. Power sources burn what's put in them: a battery socket (`fuel_options` `battery`) is
charged from battery cells in storage. Read from a bionic: `capacity`, the `act_cost`/`react_cost`/
`trigger_cost` energies, `fuel_options` and `fuel_efficiency`, `PERPETUAL`/`METABOLIC` power sources,
`remote_fuel_draw` (from the base's power grid), `protec`/`bash_protec`/`cut_protec`/`bullet_protec`,
`stat_bonus`, `enchantments`, `fake_item` (a weapon, a gun or tools), `included_bionics`,
`canceled_mutations`, `mutation_conflicts`, `occupied_bodyparts`, and the flags `BIONIC_TOGGLED`,
`BIONIC_WEAPON`, `BIONIC_GUN`, `BIONIC_POWER_SOURCE`, `BIONIC_FAULTY` and `BIONIC_NPC_USABLE`.
`o6_bionics` (`json/own/bionics.json`) has Outpost 6's numbers and lists: when survivors switch bionics
on by themselves, area bursts, what faulty bionics do, and `not_working` (bionics that do nothing here,
with why: they can't be installed). A survivor with bionics has a Bionics window (from their panel):
power, each bionic with what it does in its tooltip, switches, fuel and removal. Bionics switched by hand
there stay as you set them. A profession's `CBMs` are installed at the start, with full power.

**Mutations** (`mutations.gd`): Cataclysm's `mutation` objects (traits are the same objects) and
`mutation_category`. Drinking a mutagen (`mutagen` use action) or injecting a serum (`mutagen_iv`) gives a
bad change (points 0 or less) one time in three and a good one otherwise, as CBN does (Stable Genes,
`ROBUST`, makes every one good); the generic mutagen often grows what they have further and otherwise
picks from everything, a line's mutagen picks from its category, prerequisites first (`prereqs`, `prereqs2`, `threshreq`, `types`, `cancels`,
`changes_to`, `valid`), and a serum can carry someone across the category's threshold; a purifier
(`PURIFIER`, `PURIFY_IV`) takes mutations away, never the ones they started with. Read from a mutation:
stat mods (`passive_mods`), `hp_modifier`, speed and movement costs, `dodge_modifier`, healing, `armor`,
`attacks` and unarmed `cut`/`bash`, `night_vision_range`, `hearing_modifier`, `restricts_gear`,
`metabolism_modifier`, `thirst_modifier`, `fatigue_modifier`, `enchantments`, and `active` mutations
(toggled with a cost, or `spawn_item`). `o6_mutations` (`json/own/mutations.json`) has what Outpost 6
adds: `bad_chance`, `threshold_mutations` (how many of a line's mutations a serum needs to cross),
mutations that glow, `never` (what mutagen never gives here, with why: what they do isn't in Outpost 6)
and `not_working`. A mutation whose data only says how it looks is shown as "visual only". A survivor
with mutations (gained, or from a mutant profession's `traits`) has a Mutations window.

**Enchantments** (`enchant.gd`) are Cataclysm's `enchantment` objects on bionics and mutations, with
`ALWAYS`/`ACTIVE` conditions and these values: the four stats, `SPEED`, `MOVE_COST`, `ARMOR_*`,
`NIGHT_VISION`, `LUMINATION`, `CARRY_STORAGE`, `READING_SPEED`, `PERSUADE`, `CLIMATE_CONTROL`.

The base content has its own, under CBN's ids (`json/base/bionics.json`, `mutagens.json`): fifteen
bionics, each with "Bionic" in its name (a power cell, a metabolic converter, a battery socket, solar skin,
subdermal plating over the whole body, muscle fibres, reflex wiring, bone bracing, an eye lamp, night
eyes, climate control, blades, a laser, repair nanites and a toolkit, and two faulty remnants a botched
operation leaves), the Autodoc and an anesthesia kit; thirty generic mutations, good and bad (and a few
that are only a look), one mutagen and a purifier. They're found in labs (where the Autodoc is), and
scientists carry bionic modules. Three professions start with some: the Bionic Soldier, the Bionic
Patient and the Lab Test Subject.

Mutations and bionics are drawn as tileset overlays, as Cataclysm does: `overlay_mutation_<id>` (and
`overlay_mutation_active_<id>` while one is on), over a survivor's look and under their clothes, in the order
of `overlay_order` objects. A bionic weapon or gun switched on is wielded (what they held stays in their
pack; wielding anything else switches it off), drawn as `overlay_wielded_<its fake item>`, and fired like
any gun, paid for in bionic power.

## Writing a mod

1. Make a folder in `user://mods` (main menu → Mods → open your mods folder) with a `modinfo.json`:

   ```json
   [ { "type": "MOD_INFO", "id": "my_mod", "name": "My Mod", "authors": ["Me"],
	   "description": "What it does.", "category": "content", "dependencies": ["bn"] } ]
   ```

2. Add JSON files of CBN objects. To change one, override it by id:

   ```json
   [ { "type": "MONSTER", "id": "mon_zombie", "copy-from": "mon_zombie", "proportional": { "hp": 1.5 } } ]
   ```

3. Turn it on in the mod manager and restart. `data/mods/example_mod/` has an example of every kind of
   content (items, monsters and groups, recipes, furniture, terrain and constructions, vehicles, a
   profession and a trait, a place to raid, a translation), each with a note; its README lists them.

Sounds use CBN's soundpack ids, so any CBN soundpack works. The game's own events, with nothing like them in
CBN, play the id `outpost6` with these variants, for a soundpack that wants to add them: `eat`, `drink`,
`plant`, `harvest` (everyday work), `built`, `crafted`, `stranger`, `survivor_joins`, `horde_warning`,
`horde_over` and the HUD's `alert_*` alerts. A pack without one of them plays its `outpost6` default, if any.

A mod can also carry tileset changes (`mod_tileset`), sounds (`sound_effect`), and translations (a `lang/`
folder, see `lang/README.txt`). It can change Outpost 6's own settings (`o6_balance`, `o6_traits`, `o6_map_extras`...; id `default`): an
object with the same type and id replaces the whole thing, while one with `"extend"` adds to it
(dictionaries merged key by key, lists added to, other values set) and one with `"delete"` takes from it
(`true` removes a key, a list removes those entries):

```json
[ { "type": "o6_balance", "id": "default", "extend": { "horde": { "grace_days": 5 } } } ]
```

That's how the CBN compatibility patch (`data/mods/o6_bn_rules/`) adds Cataclysm's traits and map extras
to Outpost 6's own lists.

## Tilesets and soundpacks

Tilesets are CBN tilesets (`tile_config.json` and PNG sheets), read by `core/tileset.gd`, which follows
CBN's rules for picking a sprite: `looks_like` fallbacks, rotations, random variants by weight,
multitile connections (walls, fences, doors turned to their wall, counters), the current season's
look (`<id>_season_spring/summer/autumn/winter`), animated tiles (`"animated": true`: the variants are
frames, each shown for its weight in tenths of a second), and `"broken"` / `"open"` additional tiles
(a broken vehicle part's look). It also uses a tileset's sprites for what isn't content, where it has
them: `animation_bullet_normal`, `animation_hit` and `explosion` (multitile) for shots and blasts,
`weather_rain_drop` / `weather_acid_drop` / `weather_snowflake` for falling weather, `cursor`,
`highlight`, `highlight_item`, `line_target` and `line_trail` on the map, `footstep` for a monster that's
heard but not seen, `lighting_lowlight_dark` and `lighting_hidden` for remembered and unseen tiles (tile
by tile line of sight), and `overlay_effect_<effect>` over whoever has the effect (bleeding, stunned,
asleep...). Without them it draws its own. Isometric tilesets aren't supported. Sheets drawn on solid black instead of transparency (RetroDays, and older tilesets) are
detected when loaded, and the black around each sprite is made transparent in memory, except on terrain
and background sprites (the files are never changed). Soundpacks are CBN soundpacks (`soundpack.txt` and JSON files of `sound_effect` objects), read
by `core/sound.gd`; `core/sfx.gd` decides which sound id everything plays (a gun always picks the same
one of its sound's files, so it doesn't change its voice from shot to shot). Both are picked in Settings
and switch straight away.

Put new ones in `user://tilesets` or `user://soundpacks`. Their licences must allow redistribution if you
ship them with the game, and they must be credited (the Credits screen lists the soundpacks' own credits
files automatically; tilesets are credited by hand in `ui/credits_panel.gd` and `CREDITS.md`).
