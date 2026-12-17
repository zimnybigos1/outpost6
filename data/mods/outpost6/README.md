# Outpost 6 (mod)

All of Outpost 6's own content in one mod: the base content (items, monsters, buildings, recipes and
professions), the scenario, the game's balance numbers, the outpost's map and the rest below. It is always
loaded (first, unless the player changes the load order) and needs no other mod. It is Outpost 6's own work,
under the MIT licence like the rest of the game (see `LICENSE` at the top of the project).

The base content uses Cataclysm: Bright Nights' ids for the same things (a hammer is `hammer`, a zombie
`mon_zombie`). When CBN's content is imported it loads after this mod, so for every id they share CBN's
version replaces Outpost 6's; a place both have maps for gets CBN's maps only (`"o6_base_content"` in
`modinfo.json` marks `json/base/` as content to be replaced like that). Outpost 6's own things that CBN
lacks stay. Its rules for CBN's objects are a separate mod, `data/mods/o6_bn_rules/`, loaded by itself
whenever CBN is, after it.

## json/base/

Written for Outpost 6 (its own names, descriptions and numbers). Kept small on purpose: one kind of tree,
one bush and one berry bush, one grass; one of each everyday thing (one rope, one lighter, one screwdriver, one pistol, one field ration) rather than CBN's variants; a handful of guns; a short ladder of zombies that evolve as the
weeks go by (the evolved kinds only from their monster groups' `starts`: screechers and boomers after a
week, hunters after two, brutes after four); a dozen kinds of building in town.

| File | What's in it |
|---|---|
| `json/base/items_*.json` | items: materials, tools, food and seeds, medicine, weapons, guns and ammo, clothing |
| `json/base/terrain.json`, `furniture.json` | the map's tiles |
| `json/base/monsters.json`, `monstergroups.json` | zombies, animals, a turret; the horde, lab and wildlife groups |
| `json/base/recipes.json`, `constructions.json` | crafting and building; at the top end, forged at a forge with a lot of Fabrication: a sword, a pike, plate armour and a plate helmet. Cooking (soups, breads, hardtack and pemmican for the road, a fruit pie) and brewing (beer wort, poured into a fermenting vat); electronics (a flashlight, radios, a welder) and taking electrical junk apart for cable; traps (a nailboard, caltrops, a bear trap, a spiked pit); a suppressor; stairs up (a wooden staircase) and down (mined, with a pickaxe); a metal wall, the strongest you can build |
| `json/base/items_progression.json`, `recipes_progression.json` | makeshift tools for the first days: stone ones (hammer, knife, axe, adze, shovel, chisel, digging stick, spear), then scrap metal ones (hammer, crowbar, knife, machete, pot), flint and steel, cordage |
| `json/base/books.json`, `item_groups_books.json`, `mapgen_library.json` | skill books, from magazines (to level 1–2) and manuals (to 3) to textbooks (3 to 6); the harder recipes come from a book or from a couple of levels more skill (`book_learn`, `autolearn` in `recipes.json`); found in homes, offices, shops and a town library |
| `json/base/mapgen_town.json`, `mapgen_places.json`, `overmap.json` | places to raid: houses, shops, a library, a police and a fire station, a church, a park; a farm, an army bunker and a science lab (the game lays out its floors below from the three lab room maps); the wild (field, forest, swamp: animals on trips there); rivers and lakes are water sources (untreated water) |
| `json/base/vehicle_parts.json`, `vehicles.json` | vehicle parts and what they're made of, turrets (guns on swivel mounts, and a control unit that fires them by itself), plating, rams, spikes, solar panels and storage batteries, electric motors; a car, a pickup, an SUV, an electric car with solar panels, a golf cart, a shopping cart, a bicycle, an army Humvee with a machine gun on top |
| `json/base/furniture.json`, `constructions.json` (power) | a building's power grid: mounted solar panels charge mounted storage batteries, and floor lamps draw from them |
| `json/base/item_groups.json` | what's found where (buildings, the wild, the dead, map extras); rare finds in the harder places: ballistic armour (the army bunker, the lab), a gas mask (the lab, the bunker), which keeps out poison and tear gas, and power armour (a suit and a helmet: CBN's medium plating and basic helmet, with no power to find); gun sights and a suppressor with the guns |
| `json/base/professions.json`, `npc_classes.json`, `mutations.json` | people: jobs, strangers, Outpost 6's own short list of traits (under CBN's ids, so CBN's list replaces it when imported) and looks |
| `json/base/bionics.json`, `mutagens.json` | eighteen generic bionics under CBN's ids, each with "Bionic" in its name (power cell, metabolic converter, battery socket, solar skin, furnace, fuel cell, charging cable, subdermal plating, muscle fibres, reflex wiring, bone bracing, eye lamp, night eyes, climate control, blades, laser, repair nanites, toolkit, and two faulty remnants), their modules, the Autodoc and its couch, an anesthesia kit; thirty-four generic mutations (good, bad and a few looks; two to switch on, Adrenal Surge and Hardening Skin), the mutagen and a purifier. Found in the lab, where an Autodoc stands; scientists carry bionic modules |
| `json/base/region_settings.json` | the land: grass, trees, bushes, forests |
| the rest | skills, body parts, materials, effects, moods, fields, weather and other building blocks |
| `names/en.json` (outside json/) | names for survivors and strangers |


## json/own/

| File | What's in it |
|---|---|
| `scenario.json` | `o6_scenario`: the start of the game (date, survivors, points, the base map, starting professions). `o6_balance`: every number the game's own rules use, each group with a `"//"` note. The game reads it as `Content.balance()`; difficulty settings change it. |
| `mapgen_outpost6.json` | The outpost's map (`o6_outpost`: a fenced yard with a half-ruined bunkhouse and workshop shed, written for the game; `o6_outpost_alt`, Outpost ALT: the same place in ruins, a starting base you can pick in the difficulty settings, never raided) and its palette, in CBN's mapgen format. Includes the sign by the gate and the one working console (`signs` / `computers` in the palette), and the bunker over a classic lab's stairs. |
| `effects.json` | Outpost 6's own effects (`o6_flu`, a contagious flu) and moods (`o6_morale_*`). |
| `tool_qualities.json` | The `MINE` quality (breaking rock), used by the Mine order. |
| `map_extras.json` | Map extras (supply drops, crashed helicopters, roadblocks) as places to visit for a while. |
| `recreation.json` | `o6_recreation`: what survivors do on their breaks (furniture, games and how many can play, how often they just sit). |
| `bionics.json`, `mutations.json` | `o6_bionics`, `o6_mutations`: Outpost 6's numbers for bionics (surgery, power, when survivors switch them on, faulty bionics) and mutations (thresholds, glowing), and what doesn't work here yet. |
| `traits.json` | Which starting traits can be picked, why some can't, and what each does in Outpost 6. |

Changes to tilesets or soundpacks can go in a mod too, as separate files: CBN `mod_tileset` objects (sprite
sheets in the mod's folder, for the tilesets named in `compatibility`), and `sound_effect` / `playlist`
objects (sound files in the mod's folder, optionally limited to some soundpacks with
`"soundpacks": [NAME]`), which replace the pack's sounds for the same id and variant.

Not everything Outpost 6 does differently is data: its rules (how time and movement run, how fights work,
what the AI does) are in the game's code. See `docs/CONTENT.md` at the top of the project for how the
two fit together.
