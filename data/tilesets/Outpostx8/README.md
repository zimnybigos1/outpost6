# Outpostx8 tileset

Outpost 6's second tileset: simple 8×8 symbols shown at 4× on a dark ground, in the spirit of the classic
symbolic Cataclysm tilesets. Walls, doors and windows are solid blocks. The ground is dark with a few marks
(grass tufts, dirt specks, planks). People are plain white figures. Monsters are silhouettes coloured by
kind, and items are small symbols in their own colours.

It draws everything in the base game and everything in Cataclysm: Bright Nights (release 0.13.0, the one the
mod manager downloads): terrain, furniture, monsters, items, traps, vehicle parts and fields, plus people.
Where the two share an id (most of the base game's things), the base game's hand-picked symbol is the one drawn; Cataclysm's other
things are matched to a symbol by what they are and drawn in their own colour.
Without Cataclysm installed its sprites simply aren't used. A mod's own content that isn't in either
is drawn as what it `looks_like`, or as ASCII; `"o6_partial"` in `tile_config.json` keeps the game from
noting each of those as missing.

Plants change with the seasons (Cataclysm's `_season_summer`, `_season_autumn` and `_season_winter`
sprites): grass and leaves darken in summer, turn yellow and orange in autumn, and trees and bushes
stand bare in winter.

Walls and the windows set in them join up with their neighbours, so a run of wall reads as one block.
Gravel is its own speckled grey ground, and railway tracks lie on it, ties and rails turned with the track.
Vehicle parts inside a vehicle sit on its dark floor, so the ground never shows through a seat; parts on
the outside (rams, mirrors, a bare frame, a bicycle's bits) show the ground round them. A steel body's
panels, windscreen and doors are drawn by shape, with an edge only on the vehicle's outside, and rams
as a bar joined to the body (a row along the front with its ends, the back or a side).

Mutations drawn: horns and antlers, tails and wings, and glowing eyes (night vision).

People wear what they have on, each piece in one colour on its part of the figure (a hat on the
head, a shirt on the body, sleeves, gloves, trousers, boots, glasses, a scarf). Hair and skin aren't drawn:
at this size a figure reads better plain.

Its tiles are the same size on screen as the default tileset's (32 px), so the two can be switched at any time.

Water ripples and fire flickers (animated tiles). It also draws what isn't content: bullets in flight,
hits and explosions, falling rain and snow, the cursor, highlights and aim line, footsteps for what's
heard but not seen, a darker look for remembered tiles out of sight, effects on people (stunned,
bleeding, asleep, soaked...) and broken vehicle parts.

MIT, like the rest of Outpost 6 (see `LICENSE` in the game's folder).
