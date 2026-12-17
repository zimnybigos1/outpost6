# Tests

The tests run the real game, headless: each one starts a new game (the default survivors on a fixed
random seed), then drives it from a script and checks what happens.

There are two suites:

- **The core suite** (`tests/*_test.gd`): the game on Outpost 6's own content only, as a player has it before
  importing anything. This is the main one; run it after every change.
- **The CBN suite** (`tests/cbn/`, optional): the same game with Cataclysm: Bright Nights' content imported,
  checking things that only exist in Cataclysm's data (its guns, vehicles, labs, furniture, item actions)
  and that the game handles all of it. It also re-runs the core tests marked `## suites: core cbn`, whose
  checks on Cataclysm's own things (`if cbn():`) run only there. It needs Cataclysm imported (see below).

```
tests/run_tests.sh                       # the core suite
tests/run_tests.sh --cbn                 # the CBN suite
tests/run_tests.sh --all                 # both
tests/run_tests.sh fire_crafting_test cbn/big_maps_test   # some tests (cbn/ ones with Cataclysm's content)
tests/run_tests.sh --cbn horde_test      # a core test with Cataclysm's content
GODOT=/path/to/godot tests/run_tests.sh  # if Godot isn't on the PATH as "godot"
```

The runner prints one line per test (with how long it took) and a summary, and lists the failed checks. Each test's full output
is in `tests/logs/<name>.log` (`cbn_<name>.log` for the CBN suite's own, `<name>+cbn.log` for a core test
run with Cataclysm's content). It exits with 1 if anything failed, so it can run in CI. The core suite takes
about 7 minutes, the CBN suite about 8; most single tests take under 20 seconds.

To run one test by hand:

```
godot --headless --path . --fixed-fps 60 -- --autostart --seed=7 --no-cbn --test=fire_crafting_test
```

`--test=PATH` loads `tests/PATH.gd` once the game is up and calls its `run(main)`. `--no-cbn` leaves
Cataclysm's content out even when it's imported (the core suite runs everything with it).

## What's here

| Folder | What | Run by `run_tests.sh` |
|---|---|---|
| `tests/*_test.gd` | The core suite: each test checks one area of the game, on Outpost 6's own content. The comment at the top of each says what it covers. | yes |
| `tests/cbn/` | The CBN suite: tests on Cataclysm: Bright Nights' content. `cbn/vehicle_driving_test.gd` also has the driving helpers other tests use. | with `--cbn` |
| `tests/display/` | Tests that need a display (dragging panels, rearranging lists by drag and drop). The runner uses `xvfb-run` if it's installed. | when named |
| `tests/bench/` | Benchmarks and long runs: frame and tick times, horde and combat balance, multi-day soaks, a sweep over all the CBN data. They print measurements, not PASS/FAIL. | no |
| `tests/tools/` | Content reports: what items can be obtained and how, sprites missing from tilesets, mapgen problems, loot and spawn numbers by place. Useful after updating the CBN data. | no |
| `tests/lib/` | `test_case.gd`, the base every test extends. | — |

Benchmarks and tools run the same way (`--test=bench/perf_bench`, `--test=tools/item_sources`). Some take
options, described at the top of each file (for example `--days=3` for `bench/soak`; `bench/play_soak` plays a
colony for days like a simple player would: blueprints, crafting, raids, saving and loading). Benchmarks that
time drawing need a display (`xvfb-run godot --path . -- --autostart --seed=7 --test=bench/draw_bench`).
`bench/site_dump` builds every raid location once and lists what's in it; `bench/screenshot` saves a picture of
the base or of a raid site (`--site=house_01`), `--look=X,Y` aims it at a tile of the outpost.

The CBN suite needs Cataclysm: Bright Nights imported once in the game's user folder, as a player would
(main menu → Mods → Import CBN content → download, or
`godot --headless --path . -- --autostart --test=bench/download_check --keep` and move
`user://download_check` to `user://mods/bn`); the runner says so if it isn't. The tests that look at
Cataclysm's tilesets or CC-Sounds use copies in `user://tilesets` and `user://soundpacks` when they're there,
and skip those checks when not.

When a core test needs one of Cataclysm's own things for a check, put the check under `if cbn():` and add
`## suites: core cbn` to its header, so the CBN suite runs it too. A test that is mostly about Cataclysm's
content goes in `tests/cbn/`.

## Writing a test

```gdscript
## What this test covers, in a sentence or two.
extends "res://tests/lib/test_case.gd"


func run(main) -> void:
	var w = main.world                    # the base
	var s = w.survivors[0]
	w.horde.next_time = Game.time + 1e9   # no horde while the test runs
	s.inventory_add({"id": "rock", "n": 1})
	check("the rock is in the pack", s.has_item("rock"))
	for i in 30:                          # let the game run: a second of simulation
		w._tick(1.0 / 30.0)
	await get_tree().process_frame
	check("…and still there a second later", s.has_item("rock"))
	finish()
```

- `check(name, ok, info)` prints `PASS name` or `FAIL name  info`. Put whatever explains a failure in
  `info`.
- `finish()` prints the `RESULT` line the runner reads and quits. A test that ends without it shows up
  as "no result".
- Drive the simulation with `world._tick(dt)` for speed (no drawing), or wait for real frames with
  `await get_tree().process_frame` when the UI has to update.
- A line `## args: --seed=5` (or other options) in the header comment makes the runner pass them.
- Automated runs never read or write the player's settings file (`Settings.transient`), so tests start
  from the default settings and can't affect each other through it.
- `vehicle_driving_test.gd` has helpers for vehicle scenes (`clear_area`, `ready_car`, `kill_all`...);
  other vehicle tests preload it as `Drive`.

When a test fails after a deliberate change to the game, update the test to the new behaviour, and say
in its check what the game does now.
