# Example mod

Example content for modders: something from every category the game reads, each showing a few
properties. It isn't balanced and doesn't fit the game's progression: it's here to copy from. Turn it on
in the mod manager to see it in play (it depends on Outpost 6's base content, and everything in it is
named "example …").

Every object has a `"//"` note saying what it shows. The format is Cataclysm: Bright Nights' JSON
(see `docs/CONTENT.md` for what Outpost 6 reads, and how).

| File | What's in it |
|---|---|
| `modinfo.json` | the mod itself: id, name, description, what it needs loaded first |
| `items.json` | a plain item, a tool with tool qualities, food, clothing, a gun, ammunition for an existing calibre, a skill book; and a change to one of the base game's items (copy-from itself, `relative`) |
| `monsters.json` | a monster made from another (copy-from, `proportional`), an animal, a monster group, and monsters added to one of the base game's groups |
| `recipes.json` | a recipe learned from a book or from skill, one anyone knows, and taking an item apart (`uncraft`) |
| `furniture_terrain.json` | furniture that holds things and can be smashed and taken apart, a floor, and a construction (with its group) to build the furniture |
| `vehicles.json` | a vehicle part (armour) and a small vehicle that uses it |
| `people.json` | a profession and a trait |
| `places.json` | a place to raid: its overmap terrain, a map, a `city_building` so it turns up among the towns' buildings, the item group its crates hold, and items added to one of the base game's groups |
| `lang/pl/example_mod.po` | a translation of some of its text into Polish |

Changing a group of the base game: a mod's `monstergroup` with the same name adds its monsters to it
(`"override": true` replaces it); an `item_group` (or anything else) with an `"extend"` adds to what's
there. Defining anything else with an id the base game uses replaces it, unless it copies from itself
(`"copy-from"` the same id), which changes it instead.

Things a mod can also carry, not shown here: tileset changes (`mod_tileset`, with its own images),
sounds (`sound_effect`, with its own sound files), changes to Outpost 6's own settings (`o6_balance`,
`o6_recreation`...: an object with `"extend"` adds to them, one without replaces them whole), and
recreation furniture for survivors' breaks (a `crafting_pseudo_item` with Cataclysm's `train_skill` or
`PLAY_GAME` use action, or an entry in `o6_recreation`). The Blackjack and hookers mod
(`data/mods/blackjack_and_hookers/`) shows recreation furniture, a mod's own sprites and moods.
