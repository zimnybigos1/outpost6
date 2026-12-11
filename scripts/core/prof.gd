## The profiler's store: microseconds and calls per section,
## filled by the instrumented parts of the game while `on`. Costs nothing
## (one bool test) while it's off.
##
##   var t0 := Prof.t()          # 0 while off
##   … work …
##   Prof.add("monsters", t0)    # adds the time since t0 (only while on)
##
## Sub-sections that run per monster or per survivor many times a tick (the
## parts of their AI, needs, vehicle physics) use td() instead: they're only
## timed with `detail` on, since timing ~150 small calls a tick itself added
## about a third to the tick. With detail off the top
## sections cost ~15 timings a tick.
##
## Per key: [total usec, calls, slowest call, this frame's usec, this
## frame's calls]; table() gives the old flat format (key, key+"#",
## key+"_max") the tests and benches read. The in-game profiler
## (profiler_panel.gd) reads `frames`, a short history of whole frames.
extends RefCounted

static var on := false
static var detail := false
static var _s := {}
## [{"t": msec, "frame": usec, "tick": usec, "parts": {key: usec, key#: calls}}] newest last
static var frames: Array = []
const HISTORY := 300


static func t() -> int:
	return Time.get_ticks_usec() if on else 0


## For the fine-grained sub-sections: timed only with `detail` on.
static func td() -> int:
	return Time.get_ticks_usec() if on and detail else 0


static func add(key: String, t0: int) -> int:
	if t0 == 0 or not on:
		return 0
	var t1 := Time.get_ticks_usec()
	var d := t1 - t0
	var e = _s.get(key)
	if e == null:
		e = PackedInt64Array([0, 0, 0, 0, 0])
		_s[key] = e
	e[0] += d
	e[1] += 1
	if d > e[2]:
		e[2] = d
	e[3] += d
	e[4] += 1
	_s[key] = e   # (packed arrays are values)
	return t1


## A count without a time (map tiles rebuilt…).
static func count(key: String, n: int = 1) -> void:
	if not on:
		return
	var e = _s.get(key)
	if e == null:
		e = PackedInt64Array([0, 0, 0, 0, 0])
	e[1] += n
	e[4] += n
	_s[key] = e


static func clear() -> void:
	_s.clear()
	frames.clear()


## The totals in the flat format: key -> usec, key+"#" -> calls,
## key+"_max" -> slowest call.
static func table() -> Dictionary:
	var out := {}
	for k in _s:
		var e: PackedInt64Array = _s[k]
		if e[0] > 0 or e[2] > 0:
			out[k] = e[0]
			out[k + "_max"] = e[2]
		out[k + "#"] = e[1]
	return out


## Closes a frame (called once per frame while on).
static func end_frame(frame_us: int, tick_us: int) -> void:
	if not on:
		return
	var parts := {}
	for k in _s:
		var e: PackedInt64Array = _s[k]
		if e[4] > 0:
			if e[3] > 0:
				parts[k] = e[3]
			parts[k + "#"] = e[4]
			e[3] = 0
			e[4] = 0
			_s[k] = e
	frames.append({"t": Time.get_ticks_msec(), "frame": frame_us, "tick": tick_us, "parts": parts})
	if frames.size() > HISTORY:
		frames.pop_front()


## Averages over the last `n` frames: {key: usec per frame}, plus counts.
static func recent(n: int = 60) -> Dictionary:
	var out := {}
	var fs: Array = frames.slice(maxi(0, frames.size() - n))
	if fs.is_empty():
		return out
	for f in fs:
		for k in f.parts:
			out[k] = float(out.get(k, 0.0)) + float(f.parts[k])
	for k in out:
		out[k] = out[k] / fs.size()
	return out


## The worst single frame per key over the last `n` frames.
static func worst(n: int = 60) -> Dictionary:
	var out := {}
	for f in frames.slice(maxi(0, frames.size() - n)):
		for k in f.parts:
			if f.parts[k] > out.get(k, 0):
				out[k] = f.parts[k]
	return out


## The section a sub-section belongs to ("" for a top one).
static func parent_of(k: String) -> String:
	if k.begins_with("s.") or k.begins_with("f.") or k.begins_with("n.") or k.begins_with("jobs: ") or k == "path(surv)" or k == "path(surv,lv)":
		return "survivors"
	if k.begins_with("m.") or k.begins_with("path(mon"):
		return "monsters"
	if k.begins_with("v."):
		return "vehicles"
	if k.begins_with("map."):
		return "(paths and areas)"
	return ""


## Which group a section is shown under.
static func category(k: String) -> String:
	if k.begins_with("draw:"):
		return "Drawing"
	if k.begins_with("ui:") or k == "profiler (itself)":
		return "Interface"
	if parent_of(k) != "" or k in ["survivors", "monsters", "npcs", "separate"]:
		return "AI"
	return "Simulation"


## A text report (for the log and the clipboard).
static func report(n: int = 120) -> String:
	var r := recent(n)
	var keys: Array = r.keys().filter(func(k): return not str(k).ends_with("#"))
	keys.sort_custom(func(a, b): return r[a] > r[b])
	var fs: Array = frames.slice(maxi(0, frames.size() - n))
	var fr := 0.0
	var tk := 0.0
	var worst_f := 0
	for f in fs:
		fr += f.frame
		tk += f.tick
		worst_f = maxi(worst_f, int(f.frame))
	var lines: PackedStringArray = []
	if not fs.is_empty():
		lines.append("Profile over %d frames%s: frame %.2f ms avg (worst %.1f), simulation %.2f ms, FPS %d, %d monsters" % [fs.size(), " (detailed)" if detail else "",
			fr / fs.size() / 1000.0, worst_f / 1000.0, tk / fs.size() / 1000.0, Engine.get_frames_per_second(), (Game.world.monsters.size() if Game.world != null else 0)])
	var tab := table()
	for k in keys:
		var calls: float = float(r.get(k + "#", 0.0))
		lines.append("  %-22s %8.3f ms/frame%s   slowest %.2f ms" % [k, r[k] / 1000.0, ("  (%d calls)" % int(round(calls))) if calls > 0.0 else "", tab.get(k + "_max", 0) / 1000.0])
	return "\n".join(lines)
