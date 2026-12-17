# CBN compatibility patch (mod)

Loaded by itself whenever Cataclysm: Bright Nights' content is (a player adds it from the mod manager),
after it and Outpost 6 (`"o6_auto"` in `modinfo.json`), and not otherwise. It names Bright Nights objects
by id and sets Outpost 6's own values on them; Bright Nights' files are never edited. Outpost 6's own settings (`o6_*` objects) are added to with `"extend"` (lists added to, dictionaries merged) and taken from with `"delete"`. Outpost 6's own
base content (in `outpost6`) already follows these rules, so it needs none of this. MIT, like the game.

| File | Sets | Why |
|---|---|---|
| `bionics.json` | Bright Nights' bionics in Outpost 6: the ones that do nothing here yet (not installed, with why), what its faulty bionics do, which go on in a fight, its area bionics (flashbang, shockwave, resonator) and words for what its own code does. | Most bionics work from their own data; this covers the rest. |
| `balance.json` | Adds Bright Nights' items and vehicles to Outpost 6's balance lists: the long stick as firewood, four more bandit vehicles. | Outpost 6's own lists only name its base content. |
| `construction.json` | The peephole steps of Build Door and Build Metal Door move to `o6_add_peephole`. | A door is finished when it hangs; a peephole can be added on its own. |
| `construction_groups.json` | `o6_add_peephole` ("Add Peephole"). | The group the peephole steps above move to. |
| `effects.json` | `bite`: the name and description Outpost 6 uses. | Bites are treated (antiseptic) or turn into infections. |
| `items_mining.json` | The `MINE` quality on 11 tools: jackhammers 4, the pickaxe 3, sledgehammers and prospector's picks 2, the ice axe 1. | Mining rock goes by this quality. |
| `map_extras.json` | 12 of Bright Nights' map extras as places to go (how long they stay, what land they're in), and 47 never spotted, with why. | Outpost 6's own list only has its base content's 9. |
| `mutations.json` | Bright Nights' mutation lines are longer, so crossing a threshold takes 8 of a line's mutations (4 in Outpost 6's own); its stronger photophores glow; its active mutations that do nothing here yet; and the mutations mutagen never gives here, with why (what they do is hard-coded in Cataclysm and isn't in Outpost 6: swimming, scent, radiation, webs...). | The rest work, or only change how someone looks (shown as visual only). |
| `morale_types.json` | `o6_morale_won_gambling` and `o6_morale_lost_gambling`. | The moods the gambling below gives. |
| `recreation.json` | Recreation furniture: what survivors say they're doing at Bright Nights' (working out on the exercise machine...), four to a roulette table, pianos and organs played for everyone in earshot, and gambling at the roulette table and the slot machine. | Most of it works from Bright Nights' own data (its training items); this adds what it has no use for. |
| `terrain_shrubs.json` | 22 bush terrains: impassable on foot, flattened by vehicles. | People go round bushes; vehicles drive them flat. |
| `traits.json` | What 74 of Bright Nights' starting traits do in Outpost 6, 38 that can't be picked (with why), and what two start with (reading glasses, an inhaler). | Outpost 6's own list only has its base content's traits. |
| `vehicle_parts.json` | Shapes for Bright Nights' 10 rams: a row along the front, the back or a side, and its ends. | Outpost 6's tilesets draw rams in those shapes, joined to the body; Bright Nights' have only one. |
