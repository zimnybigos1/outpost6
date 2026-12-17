# Outpostx16 tileset

Outpost 6's own tileset, and the game's default: 16×16 pixel art shown at 2×, lit from the top left
(a lit edge at the top and left of things, a shaded one at the bottom and right, and a soft shadow on the
ground under what stands on it), with textured ground and walls: blades of grass, planks with joints
and nails, bricks and blocks of varying tone. Walls and the windows set in them join up with their
neighbours (Cataclysm's multitile connections: a run of wall is one piece, with edges only where it
ends or turns), and so do fences, palisades, counters and tables; doors and gates turn to stand across
the wall or fence they're in. For a plainer look there's `../Outpostx8/`.

People are one figure with clothes, hair, skin, beards and held items drawn over it, and their mutations and
bionics between their look and their clothes: ears, horns, tails, wings, fur, scales and chitin, muzzles and
beaks, claws and tentacles, glowing eyes and skin, alloy plating, eye lamps, and bionic weapons in hand.

Appliances and workshop gear are drawn as what they are: solar panels with their cells, batteries with
terminals and a charge gauge, a welding rig with its gas bottle, forges and kilns with glowing coals,
fridges, washers, lamps (lit when on), server racks, lab kits and more. Vehicle bodies are drawn by
shape (Cataclysm's `_nw`, `_horizontal_front`, `_vertical_left`... part variants): body panels, boards,
windscreens and doors have their outline and highlight only on the vehicle's outside, with rounded corners,
so a car reads as one body rather than a grid of plates; doors show their window, the gaps at their ends and
a handle, and an open door the floor inside. Rams (steel, heavy steel, superalloy, military, spiked, wood,
chitin, bone and mattress) are a bar with struts back to the body, in every shape: a row along the front,
the back or a side, its ends bending back to the vehicle. Vehicle parts inside a vehicle sit
on its floor plate, so the ground never shows through a seat or a box; parts on the outside (rams, plows,
mirrors, a bare frame, a bicycle's bits) show the ground round them.

It draws everything in the base game and everything in Cataclysm: Bright Nights (release 0.13.0, the one the
mod manager downloads): terrain, furniture, monsters, items, traps, vehicle parts and fields, plus people.
Where the two share an id (most of the base game's things), the base game's look is the one drawn.
Without Cataclysm installed its sprites simply aren't used. A mod's own content that isn't in either
is drawn as what it `looks_like`, or as ASCII; `"o6_partial"` in `tile_config.json` keeps the game from
noting each of those as missing.

Plants change with the seasons (Cataclysm's `_season_summer`, `_season_autumn` and `_season_winter`
sprites): grass and leaves darken in summer, turn yellow and orange in autumn, and trees and bushes
stand bare in winter.

Water ripples and fire flickers (animated tiles). It also draws what isn't content: bullets in flight,
hits and explosions, falling rain and snow, the cursor, highlights and aim line, footsteps for what's
heard but not seen, a darker look for remembered tiles out of sight, effects on people (stunned,
bleeding, asleep, soaked...) and broken vehicle parts.

MIT, like the rest of Outpost 6 (see `LICENSE` in the game's folder).
