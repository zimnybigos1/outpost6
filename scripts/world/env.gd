## Weather, seasons and snow. Weather is a small Markov chain over CBN
## weather_type ids; temperature follows the year (each season's own
## temperature in its middle, blending into the next), the time of day and
## the weather. Seasons are CBN's: spring, summer, autumn, winter, each
## weather.season_length_days long (CBN default 14). Below freezing, rain
## falls as snow (CBN's flurries / snowing / snowstorm), which piles up out
## in the open and melts again above freezing.
extends RefCounted

const RAIN := ["light_drizzle", "drizzle", "rain", "heavy_rain", "thunder", "lightning"]
const SNOW := ["light_flurries", "flurries", "snowing", "snowstorm"]
const RAIN_TO_SNOW := {"light_drizzle": "light_flurries", "drizzle": "flurries", "rain": "snowing", "heavy_rain": "snowstorm", "thunder": "snowstorm", "lightning": "snowstorm"}
const SNOW_TO_RAIN := {"light_flurries": "light_drizzle", "flurries": "drizzle", "snowing": "rain", "snowstorm": "heavy_rain"}
const SEASONS := ["spring", "summer", "autumn", "winter"]

var weather := "sunny"
var temperature := 15.0
var next_change := 0.0
var day_offset := 0.0
var _day := -1
var rng := RandomNumberGenerator.new()
var snow := 0.0          # cm of snow lying out in the open
var cal_offset := 0.0    # days added to the calendar (debug: skip to a season)
var _last_t := -1.0


func cfg() -> Dictionary:
	return Content.balance().get("weather", {})


func _init() -> void:
	rng.randomize()


func season_length() -> float:
	return max(1.0, float(cfg().get("season_length_days", 14)))


## Days since the year began (spring 1), with the time of day.
func year_day() -> float:
	return fposmod(Game.time / 86400.0 + cal_offset, season_length() * 4.0)


## Debug: turn the calendar to the first day of `which` (time itself doesn't move).
func skip_to_season(which: String) -> void:
	var i := SEASONS.find(which)
	if i < 0:
		return
	var day_in_year: float = year_day()
	var target: float = i * season_length() + fmod(day_in_year, 1.0)   # same time of day
	cal_offset += target - day_in_year
	_last_t = Game.time
	update()


func season() -> String:
	return SEASONS[int(year_day() / season_length()) % 4]


## 1-based day within the season.
func season_day() -> int:
	return int(fmod(year_day(), season_length())) + 1


## "Late spring", "Early winter"... (whole phrases, so a translation can
## put them in its own grammar)
# tr-begin
const SEASON_NAMES := {
	"spring": ["Early spring", "Spring", "Late spring"],
	"summer": ["Early summer", "Summer", "Late summer"],
	"autumn": ["Early autumn", "Autumn", "Late autumn"],
	"winter": ["Early winter", "Winter", "Late winter"],
}
# tr-end


func season_name() -> String:
	var f: float = fmod(year_day(), season_length()) / season_length()
	var part := 0 if f < 1.0 / 3.0 else (2 if f >= 2.0 / 3.0 else 1)
	return tr(str(SEASON_NAMES.get(season(), ["", season().capitalize(), ""])[part]))


## Season temperature for this time of year: each season's own value at
## its middle, blending smoothly into the next.
func season_temp() -> float:
	var st: Dictionary = cfg().get("season_temp", {})
	var x: float = year_day() / season_length() - 0.5   # 0 = middle of spring
	var i := int(floor(x))
	var f: float = x - floor(x)
	var a := float(st.get(SEASONS[posmod(i, 4)], 12))
	var b := float(st.get(SEASONS[posmod(i + 1, 4)], 12))
	return lerp(a, b, (1.0 - cos(f * PI)) * 0.5)


func snowing() -> bool:
	return weather in SNOW


func weather_name() -> String:
	var w: Dictionary = Content.weather_types.get(weather, {})
	var n := Content.tr_name(w.get("name", weather))
	return n if n != "" else weather.capitalize()


func raining() -> bool:
	return weather in RAIN


func night() -> bool:
	var h := Game.hour_of_day()
	return h < 6.0 or h >= 21.0


## CBN soundpack "environment" variant for the current weather.
func sound_variant() -> String:
	match weather:
		"clear": return "WEATHER_CLEAR"
		"sunny": return "WEATHER_SUNNY"
		"cloudy": return "WEATHER_CLOUDY"
		"light_drizzle", "drizzle": return "WEATHER_DRIZZLE"
		"rain": return "WEATHER_RAINY"
		"heavy_rain": return "WEATHER_RAINSTORM"
		"thunder", "lightning": return "WEATHER_THUNDER"
		"light_flurries", "flurries": return "WEATHER_FLURRIES"
		"snowing": return "WEATHER_SNOW"
		"snowstorm": return "WEATHER_SNOWSTORM"
	return "WEATHER_" + weather.to_upper()


func update() -> void:
	var c := cfg()
	if Game.day() != _day:
		_day = Game.day()
		day_offset = rng.randf_range(-3.0, 3.0)
	if Game.time >= next_change:
		var trn: Dictionary = c.get("transitions", {}).get(SNOW_TO_RAIN.get(weather, weather), {"sunny": 1})
		var old := weather
		weather = Content.weighted_pick(trn, rng)
		var ch: Array = c.get("change_hours", [2, 6])
		next_change = Game.time + rng.randf_range(float(ch[0]), float(ch[1])) * 3600.0
		# (the chain is over rain; it comes down as snow when it's cold enough)
		if SNOW_TO_RAIN.has(weather):
			weather = SNOW_TO_RAIN[weather]
		if weather != old and (_wet(weather) != _wet(old)):
			_announce = true
	var base := season_temp()
	var swing := float(c.get("day_swing", 5))
	var h := Game.hour_of_day()
	var daily := -cos((h - 3.0) / 24.0 * TAU) * swing   # coldest ~03:00, warmest ~15:00
	temperature = base + daily + day_offset + float(c.get("weather_temp", {}).get(SNOW_TO_RAIN.get(weather, weather), 0))
	# rain or snow by the cold
	var freeze := float(c.get("snow_below_c", 0.5))
	if temperature < freeze and RAIN_TO_SNOW.has(weather):
		weather = RAIN_TO_SNOW[weather]
	elif temperature > freeze + 1.5 and SNOW_TO_RAIN.has(weather):
		weather = SNOW_TO_RAIN[weather]
	if _announce:
		_announce = false
		Game.note("events", tr("The weather turns: %s.") % weather_name().to_lower(), Color(0.7, 0.8, 0.9))
	# snow piles up, and melts
	var dh: float = 0.0 if _last_t < 0.0 else clamp((Game.time - _last_t) / 3600.0, 0.0, 24.0)
	_last_t = Game.time
	if dh > 0.0:
		var rates: Dictionary = c.get("snow_cm_per_hour", {"light_flurries": 0.2, "flurries": 0.5, "snowing": 1.2, "snowstorm": 3.0})
		snow += float(rates.get(weather, 0.0)) * dh
		if temperature > 0.0:
			var melt: float = float(c.get("snow_melt_cm_per_degree_hour", 0.25)) * temperature * dh
			if raining():
				melt *= 2.0
			snow -= melt
		snow = clamp(snow, 0.0, float(c.get("snow_max_cm", 60.0)))


var _announce := false


static func _wet(w: String) -> bool:
	return w in RAIN or w in SNOW
