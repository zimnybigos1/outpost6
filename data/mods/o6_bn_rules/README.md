# CBN compatibility patch (mod)

Loaded by itself whenever Cataclysm: Bright Nights' content is (a player adds it from the mod manager),
after it and Outpost 6 (`"o6_auto"` in `modinfo.json`), and not otherwise. It names Bright Nights objects
by id and sets Outpost 6's own values on them; Bright Nights' files are never edited. Outpost 6's own
base content (in `outpost6`) already follows these rules, so it needs none of this. MIT, like the game.

| File | Sets | Why |
|---|---|---|
| `construction.json` | The peephole steps of Build Door and Build Metal Door move to `o6_add_peephole`. | A door is finished when it hangs; a peephole can be added on its own. |
| `construction_groups.json` | `o6_add_peephole` ("Add Peephole"). | The group the peephole steps above move to. |
| `effects.json` | `bite`: the name and description Outpost 6 uses. | Bites are treated (antiseptic) or turn into infections. |
| `items_mining.json` | The `MINE` quality on 11 tools: jackhammers 4, the pickaxe 3, sledgehammers and prospector's picks 2, the ice axe 1. | Mining rock goes by this quality. |
| `recipes_no_mutagens.json` | Mutagen, serum and purifier recipes are taken out. | Mutations aren't in the game, so these would do nothing. |
| `terrain_shrubs.json` | 22 bush terrains: impassable on foot, flattened by vehicles. | People go round bushes; vehicles drive them flat. |
