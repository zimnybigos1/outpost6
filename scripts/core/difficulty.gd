## Difficulty settings: everything about the game's balance a
## player may want to change, in tabs, with Easy / Normal / Hard presets and
## profiles of their own.
##
## Normal is the game as it is: every option's default is what
## data/mods/outpost6/json/own/scenario.json says (o6_balance, o6_scenario), so
## changing the data changes Normal too. An option either sets a value
## ("set") or multiplies one or more ("mult"); Content.balance() and
## Content.scenario() return the data with the current game's options
## applied (Game.difficulty: only what differs from Normal is stored, in the
## save). "Rules" aren't balance numbers: permadeath, locking the settings,
## a custom outpost and the size of the woods round it.
##
## Profiles are JSON files in user://difficulty (the built-in three can't
## be overwritten).
extends RefCounted

const TABS := ["Monsters", "Events", "World", "Survival", "Raids", "Vehicles", "Rules"]   # tr
const PROFILE_DIR := "user://difficulty"
const PRESETS := ["Easy", "Normal", "Hard"]   # tr

## {key, tab, label, tip, kind: set|mult|bool|outpost|int, path(s), min, max,
## step, easy, hard}. Paths: "a.b.c" into o6_balance, "scenario:a" into
## o6_scenario; a path ending in ".*" is every number in that dictionary;
## "pair": the second number of each [x, y] (the loot curve).
# tr-begin
const OPTIONS := [
	# ------------------------------------------------------------ monsters
	{"key": "horde_size", "tab": "Monsters", "label": "Horde size", "kind": "mult",
		"paths": ["horde.budget_base", "horde.budget_per_sqrt_attention", "horde.budget_per_day", "horde.budget_max"], "min": 0.2, "max": 4.0, "step": 0.05, "easy": 0.7, "hard": 1.4,
		"tip": "Multiplies the number of monsters in each horde."},
	{"key": "horde_freq", "tab": "Monsters", "label": "Event frequency", "kind": "mult",
		"paths": ["horde.base_chance_per_day", "horde.chance_per_attention", "horde.max_chance_per_day"], "min": 0.1, "max": 3.0, "step": 0.05, "easy": 0.7, "hard": 1.3,
		"tip": "Multiplies the daily chance of an event (hordes, raids, visitors)."},
	{"key": "grace_days", "tab": "Monsters", "label": "Grace period (days)", "kind": "set", "path": "horde.grace_days", "min": 0.0, "max": 20.0, "step": 0.5, "easy": 4.0, "hard": 1.0,
		"tip": "Days at the start of the game with no hordes."},
	{"key": "lull_days", "tab": "Monsters", "label": "Calm after attack (days)", "kind": "set", "path": "horde.lull_days", "min": 0.0, "max": 10.0, "step": 0.25, "easy": 4.0, "hard": 2.0,
		"tip": "Days without a new horde after an attack ends."},
	{"key": "warning_hours", "tab": "Monsters", "label": "Horde warning (hours)", "kind": "set", "path": "horde.warning_hours", "min": 0.0, "max": 6.0, "step": 0.25, "easy": 1.5, "hard": 0.5,
		"tip": "How long before a horde arrives the colony is warned."},
	{"key": "attention_decay", "tab": "Monsters", "label": "Noise decay (days)", "kind": "set", "path": "horde.decay_half_life_days", "min": 0.25, "max": 15.0, "step": 0.25, "easy": 2.0, "hard": 4.5,
		"tip": "Half-life of the noise your colony makes. Higher values keep hordes coming for longer."},
	{"key": "noise", "tab": "Monsters", "label": "Noise", "kind": "mult", "paths": ["horde.noise.*", "horde.trip_attention", "horde.trip_attention_per_member"], "min": 0.0, "max": 3.0, "step": 0.05, "easy": 0.75, "hard": 1.3,
		"tip": "Multiplies the noise made by work, fighting and trips. Noise attracts hordes."},
	{"key": "evo_base", "tab": "Monsters", "label": "Starting monster toughness", "kind": "set", "path": "horde.max_difficulty_base", "min": 1.0, "max": 40.0, "step": 0.5, "easy": 5.0, "hard": 9.0,
		"tip": "The difficulty of the toughest monster that can appear on day 1."},
	{"key": "evo_day", "tab": "Monsters", "label": "Monster toughness increase", "kind": "set", "path": "horde.max_difficulty_per_day", "min": 0.0, "max": 10.0, "step": 0.25, "easy": 1.5, "hard": 3.5,
		"tip": "How much the toughest possible monster improves each day."},
	{"key": "upgrade_factor", "tab": "Monsters", "label": "Evolution time", "kind": "set", "path": "monster_upgrade_factor", "min": 0.5, "max": 20.0, "step": 0.5, "easy": 6.0, "hard": 2.5,
		"tip": "How long monsters take to evolve into stronger forms. Lower values mean faster evolution."},
	{"key": "monster_hp", "tab": "Monsters", "label": "Monster health", "kind": "mult", "paths": ["difficulty.monster_hp_mult"], "min": 0.25, "max": 4.0, "step": 0.05, "easy": 0.8, "hard": 1.25,
		"tip": "Multiplies the health of all monsters."},
	{"key": "monster_dmg", "tab": "Monsters", "label": "Monster damage", "kind": "mult", "paths": ["difficulty.monster_damage_mult"], "min": 0.25, "max": 4.0, "step": 0.05, "easy": 0.75, "hard": 1.25,
		"tip": "Multiplies the damage dealt by all monsters."},
	{"key": "monster_speed", "tab": "Monsters", "label": "Monster speed", "kind": "mult", "paths": ["difficulty.monster_speed_mult"], "min": 0.5, "max": 2.0, "step": 0.05, "easy": 0.9, "hard": 1.1,
		"tip": "Multiplies the movement speed of all monsters."},
	# ------------------------------------------------------------ events
	{"key": "ev_horde_small", "tab": "Events", "label": "Small hordes", "kind": "set", "path": "horde.events.horde_small", "min": 0.0, "max": 5.0, "step": 0.25, "easy": 1.25, "hard": 0.75,
		"tip": "How often this event occurs compared to the others. 0 disables it."},
	{"key": "ev_horde_medium", "tab": "Events", "label": "Hordes", "kind": "set", "path": "horde.events.horde_medium", "min": 0.0, "max": 5.0, "step": 0.25, "easy": 1.0, "hard": 1.0, "tip": "How often this event occurs compared to the others. 0 disables it."},
	{"key": "ev_horde_big", "tab": "Events", "label": "Large hordes", "kind": "set", "path": "horde.events.horde_big", "min": 0.0, "max": 5.0, "step": 0.25, "easy": 0.5, "hard": 1.5, "tip": "How often this event occurs compared to the others. 0 disables it."},
	{"key": "ev_bandits", "tab": "Events", "label": "Bandit raids", "kind": "set", "path": "horde.events.bandits", "min": 0.0, "max": 5.0, "step": 0.25, "easy": 0.5, "hard": 1.5, "tip": "How often this event occurs compared to the others. 0 disables it."},
	{"key": "ev_stranger", "tab": "Events", "label": "Strangers", "kind": "set", "path": "horde.events.stranger", "min": 0.0, "max": 5.0, "step": 0.25, "easy": 1.5, "hard": 0.75, "tip": "How often this event occurs compared to the others. 0 disables it."},
	{"key": "ev_animals", "tab": "Events", "label": "Wild animals", "kind": "set", "path": "horde.events.animals", "min": 0.0, "max": 5.0, "step": 0.25, "easy": 1.0, "hard": 1.0, "tip": "How often this event occurs compared to the others. 0 disables it."},
	{"key": "ev_location", "tab": "Events", "label": "Locations spotted", "kind": "set", "path": "horde.events.location_spotted", "min": 0.0, "max": 5.0, "step": 0.25, "easy": 1.5, "hard": 0.75, "tip": "How often this event occurs compared to the others. 0 disables it."},
	{"key": "bandits_day", "tab": "Events", "label": "First bandit raid (day)", "kind": "set", "path": "horde.event_min_days.bandits", "min": 0.0, "max": 100.0, "step": 1.0, "easy": 10.0, "hard": 5.0,
		"tip": "The earliest day bandits can attack."},
	{"key": "big_day", "tab": "Events", "label": "First large horde (day)", "kind": "set", "path": "horde.event_min_days.horde_big", "min": 0.0, "max": 100.0, "step": 1.0, "easy": 8.0, "hard": 3.0,
		"tip": "The earliest day a large horde can attack."},
	{"key": "bandit_count", "tab": "Events", "label": "Bandit raid size", "kind": "mult", "paths": ["npcs.bandits_base", "npcs.bandits_per_sqrt_attention", "npcs.bandits_per_day", "npcs.bandits_max"], "min": 0.25, "max": 3.0, "step": 0.05, "easy": 0.7, "hard": 1.4,
		"tip": "Multiplies the number of bandits in each raid."},
	{"key": "bandit_vehicle_day", "tab": "Events", "label": "Bandit vehicles (day)", "kind": "set", "path": "npcs.bandit_vehicles.min_day", "min": 0.0, "max": 200.0, "step": 1.0, "easy": 30.0, "hard": 14.0,
		"tip": "The earliest day bandits can arrive in vehicles."},
	{"key": "bandit_flee", "tab": "Events", "label": "Bandit retreat threshold", "kind": "set", "path": "npcs.bandit_flee_hp", "min": 0.0, "max": 1.0, "step": 0.05, "easy": 0.5, "hard": 0.2,
		"tip": "Bandits flee when their health drops below this fraction. At 0 they fight to the death."},
	{"key": "joiner_hostile", "tab": "Events", "label": "Hostile newcomers", "kind": "set", "path": "joiner.hostile_chance", "min": 0.0, "max": 1.0, "step": 0.01, "easy": 0.05, "hard": 0.2,
		"tip": "Chance that a newcomer turns on the colony."},
	{"key": "joiner_sick", "tab": "Events", "label": "Sick newcomers", "kind": "set", "path": "joiner.sick_chance", "min": 0.0, "max": 1.0, "step": 0.01, "easy": 0.08, "hard": 0.25,
		"tip": "Chance that a newcomer arrives sick."},
	{"key": "stranger_chance", "tab": "Events", "label": "Friendly strangers", "kind": "set", "path": "npcs.stranger_chance", "min": 0.0, "max": 1.0, "step": 0.01, "easy": 0.2, "hard": 0.08,
		"tip": "Chance that a stranger is willing to join."},
	{"key": "recruit", "tab": "Events", "label": "Recruitment chance", "kind": "mult", "paths": ["npcs.recruit_base"], "min": 0.25, "max": 3.0, "step": 0.05, "easy": 1.3, "hard": 0.8,
		"tip": "Multiplies the chance of recruiting someone."},
	# ------------------------------------------------------------ loot & world
	{"key": "loot", "tab": "World", "label": "Loot amount", "kind": "mult", "paths": ["exploration.item_spawn_rate"], "pair": true, "min": 0.1, "max": 5.0, "step": 0.05, "easy": 1.3, "hard": 0.7,
		"tip": "Multiplies the number of items found at locations."},
	{"key": "days_before", "tab": "World", "label": "Days since the Cataclysm", "kind": "set", "path": "exploration.cataclysm_days_before_start", "min": 0.0, "max": 365.0, "step": 1.0, "easy": 0.0, "hard": 0.0,
		"tip": "Days passed before the game starts. More days mean tougher monsters and more spoiled food."},
	{"key": "locked", "tab": "World", "label": "Locked vehicles", "kind": "set", "path": "vehicles.locked_chance", "min": 0.0, "max": 1.0, "step": 0.05, "easy": 0.4, "hard": 0.7,
		"tip": "Chance that a vehicle found is locked."},
	{"key": "road_vehicle", "tab": "World", "label": "Vehicles on roads", "kind": "set", "path": "vehicles.road_vehicle_chance", "min": 0.0, "max": 1.0, "step": 0.05, "easy": 0.6, "hard": 0.4,
		"tip": "Chance of finding a vehicle on a road."},
	{"key": "charged", "tab": "World", "label": "Charged tools", "kind": "set", "path": "power.found_tool_charged_chance", "min": 0.0, "max": 1.0, "step": 0.05, "easy": 0.65, "hard": 0.35,
		"tip": "Chance that a tool is found with charge left."},
	{"key": "crop_growth", "tab": "World", "label": "Crop growth speed", "kind": "set", "path": "farming.growth_speed", "min": 0.25, "max": 5.0, "step": 0.05, "easy": 1.25, "hard": 0.8,
		"tip": "How fast planted crops grow. At 2, crops are ready in half the time."},
	{"key": "regrow", "tab": "World", "label": "Plant regrowth time", "kind": "mult", "paths": ["farming.regrow_days.*"], "min": 0.25, "max": 5.0, "step": 0.05, "easy": 0.75, "hard": 1.5,
		"tip": "Multiplies the time plants take to grow back."},
	{"key": "rain", "tab": "World", "label": "Rainwater collection", "kind": "mult", "paths": ["supplies.rain_l_per_hour"], "min": 0.0, "max": 4.0, "step": 0.05, "easy": 1.3, "hard": 0.75,
		"tip": "Multiplies the water gathered by rain collectors."},
	{"key": "dirty_water", "tab": "World", "label": "Dirty water sickness", "kind": "set", "path": "supplies.dirty_water_sick_chance", "min": 0.0, "max": 1.0, "step": 0.01, "easy": 0.08, "hard": 0.25,
		"tip": "Chance of falling sick from drinking dirty water."},
	{"key": "fire_spread", "tab": "World", "label": "Fire spread", "kind": "set", "path": "fire.spread_chance", "min": 0.0, "max": 0.5, "step": 0.01, "easy": 0.04, "hard": 0.09,
		"tip": "Chance of fire spreading to a neighbouring tile."},
	{"key": "season_days", "tab": "World", "label": "Season length (days)", "kind": "set", "path": "weather.season_length_days", "min": 7.0, "max": 365.0, "step": 1.0, "easy": 91.0, "hard": 91.0,
		"tip": "The number of days in each season. Crops grow more slowly in longer seasons, as the year passes at the same pace for them."},
	{"key": "winter_c", "tab": "World", "label": "Winter temperature (°C)", "kind": "set", "path": "weather.season_temp.winter", "min": -30.0, "max": 15.0, "step": 1.0, "easy": 0.0, "hard": -12.0,
		"tip": "The average temperature in winter."},
	{"key": "summer_c", "tab": "World", "label": "Summer temperature (°C)", "kind": "set", "path": "weather.season_temp.summer", "min": 10.0, "max": 40.0, "step": 1.0, "easy": 22.0, "hard": 28.0,
		"tip": "The average temperature in summer."},
	{"key": "snow", "tab": "World", "label": "Snowfall", "kind": "mult", "paths": ["weather.snow_cm_per_hour.*"], "min": 0.0, "max": 4.0, "step": 0.05, "easy": 0.7, "hard": 1.3,
		"tip": "Multiplies the amount of snow that falls."},
	# ------------------------------------------------------------ survival
	{"key": "hunger", "tab": "Survival", "label": "Hunger", "kind": "mult", "paths": ["needs.kcal_per_day"], "min": 0.25, "max": 3.0, "step": 0.05, "easy": 0.8, "hard": 1.2,
		"tip": "Multiplies how quickly survivors get hungry."},
	{"key": "thirst", "tab": "Survival", "label": "Thirst", "kind": "mult", "paths": ["needs.quench_per_day"], "min": 0.25, "max": 3.0, "step": 0.05, "easy": 0.8, "hard": 1.2,
		"tip": "Multiplies how quickly survivors get thirsty."},
	{"key": "fatigue", "tab": "Survival", "label": "Fatigue", "kind": "mult", "paths": ["needs.fatigue_per_hour"], "min": 0.25, "max": 3.0, "step": 0.05, "easy": 0.85, "hard": 1.15,
		"tip": "Multiplies how quickly survivors get tired."},
	{"key": "healing", "tab": "Survival", "label": "Healing", "kind": "mult", "paths": ["needs.regen_awake_per_hour", "needs.regen_sleep_per_hour"], "min": 0.1, "max": 5.0, "step": 0.05, "easy": 1.5, "hard": 0.75,
		"tip": "Multiplies how quickly survivors heal."},
	{"key": "bleeding", "tab": "Survival", "label": "Bleeding", "kind": "mult", "paths": ["needs.bleed_hp_per_hour", "needs.bleed_chance_per_10_damage"], "min": 0.0, "max": 3.0, "step": 0.05, "easy": 0.7, "hard": 1.3,
		"tip": "Multiplies the chance and damage of bleeding."},
	{"key": "deep_bite", "tab": "Survival", "label": "Bite infection (1 in X)", "kind": "set", "path": "needs.deep_bite_one_in", "min": 1.0, "max": 100.0, "step": 1.0, "easy": 20.0, "hard": 10.0,
		"tip": "One in this many bites becomes a deep bite, which gets infected if left untreated."},
	{"key": "infection", "tab": "Survival", "label": "Infection damage", "kind": "mult", "paths": ["needs.infection_hp_per_hour"], "min": 0.0, "max": 4.0, "step": 0.05, "easy": 0.7, "hard": 1.3,
		"tip": "Multiplies the damage dealt by infections."},
	{"key": "flu", "tab": "Survival", "label": "Flu contagion", "kind": "mult", "paths": ["needs.flu_contagion_per_hour"], "min": 0.0, "max": 4.0, "step": 0.05, "easy": 0.6, "hard": 1.4,
		"tip": "Multiplies how easily the flu spreads between survivors."},
	{"key": "survivor_hp", "tab": "Survival", "label": "Survivor health", "kind": "set", "path": "survivor_base_hp", "min": 30.0, "max": 300.0, "step": 5.0, "easy": 120.0, "hard": 90.0,
		"tip": "The base health of every survivor."},
	{"key": "survivor_armor", "tab": "Survival", "label": "Survivor toughness", "kind": "set", "path": "survivor_armor", "min": 0.0, "max": 10.0, "step": 1.0, "easy": 3.0, "hard": 1.0,
		"tip": "Natural armour added on top of clothing."},
	{"key": "cover", "tab": "Survival", "label": "Cover effectiveness", "kind": "set", "path": "cover_chance", "min": 0.0, "max": 1.0, "step": 0.05, "easy": 0.5, "hard": 0.5,
		"tip": "Chance that cover such as a fence or a window frame stops a bullet. Cover right next to the shooter does not block their shots."},
	{"key": "carry", "tab": "Survival", "label": "Carrying capacity", "kind": "mult", "paths": ["carry_base_kg", "carry_per_str_kg"], "min": 0.25, "max": 3.0, "step": 0.05, "easy": 1.25, "hard": 0.9,
		"tip": "Multiplies how much weight survivors can carry."},
	{"key": "skill_rate", "tab": "Survival", "label": "Learning speed", "kind": "mult", "paths": ["skills.practice_rate"], "min": 0.1, "max": 5.0, "step": 0.05, "easy": 1.5, "hard": 0.75,
		"tip": "Multiplies how quickly survivors improve their skills."},
	# ------------------------------------------------------------ raids
	{"key": "raid_monsters", "tab": "Raids", "label": "Monster density", "kind": "mult", "paths": ["exploration.spawn_density"], "min": 0.0, "max": 4.0, "step": 0.05, "easy": 0.75, "hard": 1.3,
		"tip": "Multiplies the number of monsters at locations."},
	{"key": "raid_waves", "tab": "Raids", "label": "Raid noise", "kind": "mult", "paths": ["exploration.raid_noise.chance_per_attention_hour"], "min": 0.0, "max": 4.0, "step": 0.05, "easy": 0.7, "hard": 1.4,
		"tip": "Multiplies the chance that noise during a raid attracts more monsters."},
	{"key": "raid_wave_size", "tab": "Raids", "label": "Raid reinforcements", "kind": "mult", "paths": ["exploration.raid_noise.size_base", "exploration.raid_noise.size_per_sqrt_attention", "exploration.raid_noise.max_wave"], "min": 0.25, "max": 4.0, "step": 0.05, "easy": 0.7, "hard": 1.4,
		"tip": "Multiplies the size of monster groups drawn in by raid noise."},
	{"key": "danger_km", "tab": "Raids", "label": "Danger by distance", "kind": "mult", "paths": ["exploration.danger_per_km", "exploration.difficulty_per_km"], "min": 0.0, "max": 4.0, "step": 0.05, "easy": 0.75, "hard": 1.3,
		"tip": "Multiplies how much more dangerous locations get the further they are from the base."},
	{"key": "raid_max", "tab": "Raids", "label": "Maximum monsters per location", "kind": "set", "path": "exploration.max_monsters", "min": 10.0, "max": 400.0, "step": 5.0, "easy": 45.0, "hard": 90.0,
		"tip": "The largest number of monsters a location can have."},
	{"key": "scout_injury", "tab": "Raids", "label": "Scout injuries", "kind": "mult", "paths": ["exploration.scout_injury_chance", "exploration.scout_trip.injury_base", "exploration.scout_trip.injury_per_hour"], "min": 0.0, "max": 3.0, "step": 0.05, "easy": 0.6, "hard": 1.4,
		"tip": "Multiplies the chance of scouts getting injured."},
	{"key": "scout_finds", "tab": "Raids", "label": "Scouting discoveries", "kind": "mult", "paths": ["exploration.scout_trip.places_per_km2"], "min": 0.1, "max": 4.0, "step": 0.05, "easy": 1.3, "hard": 0.8,
		"tip": "Multiplies the number of locations found while scouting."},
	{"key": "walk_speed", "tab": "Raids", "label": "Walking speed", "kind": "mult", "paths": ["exploration.walk_kmh"], "min": 0.25, "max": 4.0, "step": 0.05, "easy": 1.2, "hard": 0.9,
		"tip": "Multiplies how fast survivors travel on foot."},
	# ------------------------------------------------------------ vehicles
	{"key": "fuel_use", "tab": "Vehicles", "label": "Fuel consumption", "kind": "mult", "paths": ["vehicles.fuel_mult", "vehicles.trip_fuel_mult"], "min": 0.1, "max": 4.0, "step": 0.05, "easy": 0.75, "hard": 1.25,
		"tip": "Multiplies the fuel used by vehicles."},
	{"key": "crash_damage", "tab": "Vehicles", "label": "Crash damage", "kind": "mult", "paths": ["vehicles.crash_part_per_kj", "vehicles.run_over_part_per_kj"], "min": 0.1, "max": 4.0, "step": 0.05, "easy": 0.7, "hard": 1.3,
		"tip": "Multiplies the damage vehicles take in collisions."},
	{"key": "run_over", "tab": "Vehicles", "label": "Run-over damage", "kind": "mult", "paths": ["vehicles.run_over_dmg_per_kj"], "min": 0.1, "max": 4.0, "step": 0.05, "easy": 1.3, "hard": 0.8,
		"tip": "Multiplies the damage dealt to anything hit by a vehicle."},
	{"key": "ride_hurt", "tab": "Vehicles", "label": "Crash injury speed (m/s)", "kind": "set", "path": "vehicles.hurt_dv_mps", "min": 1.0, "max": 30.0, "step": 0.5, "easy": 9.0, "hard": 5.0,
		"tip": "The impact speed at which passengers start getting hurt."},
	{"key": "drag_kg", "tab": "Vehicles", "label": "Drag weight limit (kg)", "kind": "set", "path": "vehicles.drag_max_kg", "min": 50.0, "max": 1500.0, "step": 10.0, "easy": 300.0, "hard": 250.0,
		"tip": "The heaviest vehicle a survivor can pull."},
	# ------------------------------------------------------------ rules
	{"key": "permadeath", "tab": "Rules", "label": "Permadeath", "kind": "bool", "easy": false, "hard": false,
		"tip": "Only one save file is kept, and it is updated automatically. A lost colony cannot be continued."},
	{"key": "lock", "tab": "Rules", "label": "Lock difficulty", "kind": "bool", "easy": false, "hard": false,
		"tip": "The difficulty cannot be changed after the game starts."},
	{"key": "skip_intro", "tab": "Rules", "label": "Skip the intro", "kind": "bool", "easy": false, "hard": false,
		"tip": "Starts the game straight away, without the intro scene."},
	{"key": "outpost", "tab": "Rules", "label": "Starting base", "kind": "outpost",
		"tip": "The building the colony starts in, including all its floors."},
	{"key": "outpost_radius", "tab": "Rules", "label": "Map size", "kind": "int", "min": 12.0, "max": 120.0, "step": 1.0, "easy": 36.0, "hard": 36.0, "default": 36.0,
		"tip": "The size of the area around the base, in tiles."},
	{"key": "start_day", "tab": "Rules", "label": "Starting day", "kind": "set", "path": "scenario:start_day", "min": 1.0, "max": 364.0, "step": 1.0, "easy": 31.0, "hard": 31.0,
		"tip": "The day of the year the game starts on. Day 1 is the first day of spring."},
	{"key": "start_hour", "tab": "Rules", "label": "Starting hour", "kind": "set", "path": "scenario:start_hour", "min": 0.0, "max": 23.0, "step": 1.0, "easy": 8.0, "hard": 8.0,
		"tip": "The hour of the day the game starts at."},
]
# tr-end

## Rules that only make sense before the game starts (a new map, the save).
const START_ONLY := ["permadeath", "lock", "outpost", "outpost_radius", "start_day", "start_hour"]


static func option(key: String) -> Dictionary:
	for o in OPTIONS:
		if o.key == key:
			return o
	return {}


# ------------------------------------------------------------- defaults

static func _raw(path: String):
	var root: Dictionary
	if path.begins_with("scenario:"):
		root = Content.o6.get("o6_scenario", {}).get("default", {})
		path = path.substr(9)
	else:
		root = Content.o6.get("o6_balance", {}).get("default", {})
	var cur = root
	for k in path.split("."):
		if typeof(cur) != TYPE_DICTIONARY or not cur.has(k):
			return null
		cur = cur[k]
	return cur


## Normal: the option's value with nothing changed.
static func default_of(o: Dictionary):
	match str(o.kind):
		"mult":
			return 1.0
		"bool":
			return false
		"outpost":
			return ""
		"int":
			return float(o.get("default", 0.0))
		_:
			var v = _raw(str(o.path))
			return float(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else float(o.get("min", 0.0))


static func value(vals: Dictionary, key: String):
	var o := option(key)
	if o.is_empty():
		return null
	return vals.get(key, default_of(o))


## A preset's values (only what differs from Normal).
static func preset(name: String) -> Dictionary:
	var out := {}
	if name == "Normal":
		return out
	var k := "easy" if name == "Easy" else "hard"
	for o in OPTIONS:
		if not o.has(k):
			continue
		var v = o[k]
		if not _same(v, default_of(o)):
			out[o.key] = v
	return out


static func _same(a, b) -> bool:
	if typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT]:
		return absf(float(a) - float(b)) < 0.0001
	return str(a) == str(b)


## Drops values equal to Normal, and unknown keys.
static func clean(vals: Dictionary) -> Dictionary:
	var out := {}
	for k in vals:
		var o := option(str(k))
		if o.is_empty():
			continue
		var v = vals[k]
		if o.kind in ["set", "mult", "int"]:
			v = clampf(float(v), float(o.get("min", -1e9)), float(o.get("max", 1e9)))
		elif o.kind == "bool":
			v = bool(v)
		else:
			v = str(v)
		if not _same(v, default_of(o)):
			out[str(k)] = v
	return out


## The preset these values are, or "Custom".
static func name_of(vals: Dictionary) -> String:
	var c := clean(vals)
	for p in PRESETS:
		var pv := preset(p)
		if pv.size() == c.size() and pv.keys().all(func(k): return c.has(k) and _same(c[k], pv[k])):
			return p
	return "Custom"


# ------------------------------------------------------------- applying

## A deep copy of o6_balance (scenario = false) or o6_scenario with these
## values applied.
static func applied(base: Dictionary, vals: Dictionary, scenario: bool) -> Dictionary:
	var out: Dictionary = base.duplicate(true)
	if not scenario and not out.has("difficulty"):
		out["difficulty"] = {}
	for o in OPTIONS:
		if not vals.has(o.key) or not o.kind in ["set", "mult"]:
			continue
		var v: float = float(vals[o.key])
		var paths: Array = o.get("paths", [o.get("path", "")])
		for p in paths:
			var ps := str(p)
			if ps.begins_with("scenario:") != scenario:
				continue
			if scenario:
				ps = ps.substr(9)
			_apply_path(out, ps, v, str(o.kind), bool(o.get("pair", false)))
	return out


static func _apply_path(root: Dictionary, path: String, v: float, kind: String, pair: bool) -> void:
	var keys := path.split(".")
	var cur: Dictionary = root
	for i in keys.size() - 1:
		var k := keys[i]
		if k == "*":
			break
		if not cur.has(k) or typeof(cur[k]) != TYPE_DICTIONARY:
			if kind == "mult" and keys[keys.size() - 1] != "*" and keys[0] == "difficulty":
				cur[k] = {}
			else:
				return
		cur = cur[k]
	var last := keys[keys.size() - 1]
	if last == "*":
		for k in cur.keys():
			if typeof(cur[k]) in [TYPE_INT, TYPE_FLOAT]:
				cur[k] = _num(cur[k], v, kind)
		return
	if not cur.has(last):
		if path.begins_with("difficulty."):
			cur[last] = 1.0   # (the multipliers that only exist here)
		else:
			return
	var x = cur[last]
	if typeof(x) == TYPE_ARRAY:
		var arr: Array = x.duplicate(true)
		for i in arr.size():
			if pair and typeof(arr[i]) == TYPE_ARRAY and arr[i].size() > 1:
				arr[i][1] = _num(arr[i][1], v, kind)
			elif typeof(arr[i]) in [TYPE_INT, TYPE_FLOAT]:
				arr[i] = _num(arr[i], v, kind)
		cur[last] = arr
	elif typeof(x) in [TYPE_INT, TYPE_FLOAT]:
		cur[last] = _num(x, v, kind)


static func _num(x, v: float, kind: String):
	var r: float = float(x) * v if kind == "mult" else v
	if typeof(x) == TYPE_INT:
		return int(round(r))
	return r


## A rule of the running game (permadeath, lock, outpost, outpost_radius).
static func rule(key: String):
	return value(Game.difficulty, key)


static func locked() -> bool:
	return bool(rule("lock")) and Game.world != null


static func permadeath() -> bool:
	return bool(rule("permadeath"))


# ------------------------------------------------------------- profiles

static func profiles() -> Array:
	var out: Array = []
	var da := DirAccess.open(PROFILE_DIR)
	if da == null:
		return out
	for f in da.get_files():
		if f.ends_with(".json") and not f.begins_with("_"):
			out.append(f.get_basename())
	out.sort()
	return out


static func _profile_path(name: String) -> String:
	var safe := ""
	for ch in name.strip_edges():
		safe += ch if (ch.is_valid_identifier() or ch in "0123456789 -_()") else "_"
	return PROFILE_DIR.path_join(safe + ".json")


static func save_profile(name: String, vals: Dictionary) -> String:
	if name.strip_edges() == "":
		return Lang.t("Enter a profile name.")
	if name.strip_edges() in PRESETS:
		return Lang.t("\"%s\" is a built-in profile. Choose another name.") % name
	DirAccess.make_dir_recursive_absolute(PROFILE_DIR)
	var f := FileAccess.open(_profile_path(name), FileAccess.WRITE)
	if f == null:
		return Lang.t("Could not save the profile.")
	f.store_string(JSON.stringify({"name": name.strip_edges(), "difficulty": clean(vals)}, "\t"))
	Game.dlog("difficulty", "Saved profile \"%s\": %s" % [name, str(clean(vals))])
	return ""


static func load_profile(name: String) -> Dictionary:
	if name in PRESETS:
		return preset(name)
	var p := _profile_path(name)
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(d) != TYPE_DICTIONARY:
		return {}
	return clean(d.get("difficulty", {}))


static func delete_profile(name: String) -> void:
	if name in PRESETS:
		return
	DirAccess.remove_absolute(_profile_path(name))


## What new games start with (the last chosen, kept between runs).
static func new_game_default() -> Dictionary:
	var p := PROFILE_DIR.path_join("_new_game.json")
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	return clean(d) if typeof(d) == TYPE_DICTIONARY else {}


static func set_new_game_default(vals: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(PROFILE_DIR)
	var f := FileAccess.open(PROFILE_DIR.path_join("_new_game.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(clean(vals), "\t"))


## A line for the log: the preset or what's custom.
static func describe(vals: Dictionary) -> String:
	var c := clean(vals)
	var n := name_of(c)
	if n != "Custom":
		return n
	return Lang.t("Custom: ") + ", ".join(c.keys().map(func(k): return "%s=%s" % [k, str(c[k])]))


# ------------------------------------------------------------- custom outposts

static var _oter_cache: Array = []


## Every overmap terrain that has a mapgen: [{id, name}], by name.
static func outpost_choices() -> Array:
	if not _oter_cache.is_empty():
		return _oter_cache
	var ids := {}
	for k in Content.mapgen.keys():
		ids[k] = true
	for k in Content.mapgen_index.keys():
		ids[k] = true
	var out: Array = []
	for k in ids:
		if not Content.overmap_terrain.has(k) or str(k).begins_with("o6_"):
			continue
		var o: Dictionary = Content.overmap_terrain[k]
		var n := Content.tr_name(o.get("name", ""))
		out.append({"id": str(k), "name": n if n != "" else str(k).replace("_", " ")})
	out.sort_custom(func(a, b): return a.name.naturalnocasecmp_to(b.name) < 0 if a.name != b.name else a.id < b.id)
	_oter_cache = out
	return out


## A location for a custom outpost: the building or special the terrain
## belongs to (every floor of it), else the tile by itself.
static func outpost_loc(oter: String) -> Dictionary:
	var Locations = load("res://scripts/game/locations.gd")
	for c in Locations.candidates():
		for t in c.tiles:
			if String(t[1]) == oter:
				return {"name": c.name, "tiles": c.tiles, "shaft": c.get("shaft", false)}
	return {"name": Locations.oter_name(oter), "tiles": [[Vector2i.ZERO, oter, 0]]}
