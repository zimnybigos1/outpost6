## Parses CBN unit strings: weight ("4 g"), volume ("250 ml"),
## price ("10 USD", "250 cent") and time ("30 m", "1 h", "5 t").
## All functions accept plain numbers too (legacy CBN values).
extends RefCounted

const WEIGHT := {"mg": 0.001, "g": 1.0, "kg": 1000.0}
const VOLUME := {"ml": 1.0, "l": 1000.0, "L": 1000.0}
const PRICE := {"cent": 1.0, "usd": 100.0, "USD": 100.0, "kusd": 100000.0, "kUSD": 100000.0}
const TIME := {"t": 1.0, "turn": 1.0, "turns": 1.0, "s": 1.0, "sec": 1.0, "seconds": 1.0, "second": 1.0,
	"m": 60.0, "min": 60.0, "minutes": 60.0, "minute": 60.0,
	"h": 3600.0, "hour": 3600.0, "hours": 3600.0, "d": 86400.0, "day": 86400.0, "days": 86400.0}
const ENERGY := {"mJ": 0.001, "J": 1.0, "kJ": 1000.0}
const LENGTH := {"mm": 1.0, "cm": 10.0, "meter": 1000.0, "km": 1000000.0}


## Splits "1 h 30 m" into [[1, "h"], [30, "m"]].
static func _pairs(s: String) -> Array:
	var out := []
	var i := 0
	var n := s.length()
	while i < n:
		while i < n and s[i] == " ":
			i += 1
		var start := i
		while i < n and (s[i].is_valid_float() or s[i] == "." or s[i] == "-" or s[i] == "+"):
			i += 1
		var num_str := s.substr(start, i - start)
		while i < n and s[i] == " ":
			i += 1
		var ustart := i
		while i < n and s[i] != " " and not s[i].is_valid_float():
			i += 1
		var unit := s.substr(ustart, i - ustart)
		if num_str == "" and unit == "":
			break
		out.append([num_str.to_float(), unit])
	return out


static func _parse(v, table: Dictionary, default_mult: float) -> float:
	if v == null:
		return 0.0
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return float(v) * default_mult
	if typeof(v) != TYPE_STRING:
		return 0.0
	var total := 0.0
	for p in _pairs(v):
		var u: String = p[1]
		if table.has(u):
			total += p[0] * table[u]
		elif table.has(u.to_lower()):
			total += p[0] * table[u.to_lower()]
		else:
			total += p[0] * default_mult
	return total


## Grams. Legacy numbers are grams.
static func weight_g(v) -> float:
	return _parse(v, WEIGHT, 1.0)


## Millilitres. Legacy integers are 250 ml units.
static func volume_ml(v) -> float:
	return _parse(v, VOLUME, 250.0)


## Cents. Legacy numbers are cents.
static func price_cent(v) -> float:
	return _parse(v, PRICE, 1.0)


## Seconds. legacy_mult says what a bare number means:
## recipes use moves (0.01 s), constructions use minutes (60 s).
static func time_s(v, legacy_mult: float = 1.0) -> float:
	return _parse(v, TIME, legacy_mult)


## True if v is a unit string ("100 g"), used when applying relative/proportional.
static func is_unit_string(v) -> bool:
	if typeof(v) != TYPE_STRING:
		return false
	var p := _pairs(v)
	return p.size() > 0 and String(p[0][1]) != ""


## Adds or scales a unit string, keeping its unit. "600 g" + "100 g" = "700 g".
static func combine_unit(base, delta, proportional: bool):
	var unit := ""
	var table := {}
	var s: String = str(base) if typeof(base) == TYPE_STRING else str(delta)
	var pairs := _pairs(s)
	if pairs.size() > 0:
		unit = pairs[0][1]
	for t in [WEIGHT, VOLUME, PRICE, TIME, ENERGY, LENGTH]:
		if t.has(unit):
			table = t
			break
	if table.is_empty():
		return base
	var mult: float = table[unit]
	var base_v := _parse(base, table, mult)
	var out: float
	if proportional:
		out = base_v * float(delta)
	else:
		out = base_v + _parse(delta, table, mult)
	var v := snappedf(out / mult, 0.001)
	var num := str(int(v)) if is_equal_approx(v, round(v)) else str(v)
	return "%s %s" % [num, unit]
