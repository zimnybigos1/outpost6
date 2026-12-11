## In-game profiler (debug mode: F3, a click on the FPS line, or
## Debug → Profiler). Shows where each frame's time goes: the simulation's
## parts (survivors, monsters, vehicles, lighting, fog…), their own parts
## (job searches, fights, paths…), drawing and the interface, with a graph
## of the last few hundred frames and the engine's own counters. It turns
## the game's timing on while it's open (prof.gd; off, it costs nothing).
extends PanelContainer

const UI = preload("res://scripts/ui/ui.gd")
const Prof = preload("res://scripts/core/prof.gd")

var hud
var _summary: Label
var _graph: Control
var _rows: VBoxContainer
var _filter: OptionButton
var _sort: OptionButton
var _window: OptionButton
var _pause_btn: Button
var _paused := false
var _t := 0.0
const FILTERS := ["All", "Simulation", "AI", "Drawing", "Interface"]
const WINDOWS := [[60, "1 s"], [180, "3 s"], [300, "5 s"]]


class Graph extends Control:
	var frames: Array = []
	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0, 0, 0, 0.45))
		if frames.is_empty():
			return
		var top := 50.0   # ms at the top of the graph
		for f in frames:
			top = maxf(top, float(f.frame) / 1000.0 * 1.1)
		top = minf(top, 250.0)
		var n := frames.size()
		var bw: float = size.x / float(Prof.HISTORY)
		var x0: float = size.x - n * bw
		for i in n:
			var f: Dictionary = frames[i]
			var fh: float = clampf(float(f.frame) / 1000.0 / top, 0.0, 1.0) * size.y
			var th: float = clampf(float(f.tick) / 1000.0 / top, 0.0, 1.0) * size.y
			var x: float = x0 + i * bw
			var col := Color(0.45, 0.75, 0.45) if f.frame < 17000 else (Color(0.9, 0.8, 0.35) if f.frame < 34000 else Color(0.95, 0.4, 0.35))
			draw_rect(Rect2(x, size.y - fh, maxf(1.0, bw), fh), col.darkened(0.35))
			draw_rect(Rect2(x, size.y - th, maxf(1.0, bw), th), Color(0.45, 0.65, 1.0, 0.85))
		for ms in [16.7, 33.3, 100.0]:
			if ms < top:
				var y: float = size.y - ms / top * size.y
				draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.25), 1.0)
				draw_string(ThemeDB.fallback_font, Vector2(2, y - 2), "%d ms" % int(ms), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.6))
		draw_string(ThemeDB.fallback_font, Vector2(size.x - 160, 12), "frame   simulation", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.7))
		draw_rect(Rect2(size.x - 172, 4, 9, 9), Color(0.45, 0.75, 0.45).darkened(0.35))
		draw_rect(Rect2(size.x - 120, 4, 9, 9), Color(0.45, 0.65, 1.0, 0.85))


func _init(h) -> void:
	hud = h


func _ready() -> void:
	custom_minimum_size = Vector2(540, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.06, 0.92)
	sb.border_color = Color(1, 0.55, 0.4, 0.6)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(8)
	add_theme_stylebox_override("panel", sb)
	var v := UI.vbox(5)
	add_child(v)
	var top := UI.hbox(6)
	top.add_child(UI.label("Profiler", 15, Color(1, 0.55, 0.4)))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	_pause_btn = UI.button("Pause", func():
		_paused = not _paused
		_pause_btn.text = "Resume" if _paused else "Pause")
	top.add_child(_pause_btn)
	var rs := UI.button("Reset", func(): Prof.clear())
	top.add_child(rs)
	var cp := UI.button("Copy", func():
		DisplayServer.clipboard_set(Prof.report(_win()))
		Game.note("other", "Profile copied to the clipboard.", Color(0.7, 0.85, 1.0)))
	top.add_child(cp)
	var lg := UI.button("To log", func():
		Game.dlog("profile", Prof.report(_win()))
		Game.note("other", "Profile written to the debug log (and its file).", Color(0.7, 0.85, 1.0)))
	lg.tooltip_text = "Write it to the debug log"
	top.add_child(lg)
	top.add_child(UI.button("×", func(): hud.toggle_profiler()))
	v.add_child(top)
	_summary = UI.label("", 12, UI.TEXT)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_summary)
	_graph = Graph.new()
	_graph.custom_minimum_size = Vector2(520, 90)
	_graph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_graph)
	var opts := UI.hbox(6)
	opts.add_child(UI.label("Show", 12, UI.DIM))
	_filter = OptionButton.new()
	for f in FILTERS:
		_filter.add_item(f)
	_filter.item_selected.connect(func(_i): _refresh())
	opts.add_child(_filter)
	opts.add_child(UI.label("sort by", 12, UI.DIM))
	_sort = OptionButton.new()
	for s in ["time per frame", "slowest frame", "calls", "name"]:
		_sort.add_item(s)
	_sort.item_selected.connect(func(_i): _refresh())
	opts.add_child(_sort)
	opts.add_child(UI.label("over", 12, UI.DIM))
	_window = OptionButton.new()
	for w in WINDOWS:
		_window.add_item(w[1])
	_window.select(1)
	_window.item_selected.connect(func(_i): _refresh())
	opts.add_child(_window)
	var det := CheckBox.new()
	det.text = "Detailed"
	det.button_pressed = Prof.detail
	det.tooltip_text = "Times each AI step too. Slows the game a little and inflates those rows."
	det.toggled.connect(func(b):
		Prof.detail = b
		Prof.clear())
	opts.add_child(det)
	v.add_child(opts)
	var head := UI.hbox(4)
	for c in [["Section", 230], ["ms/frame", 70], ["%", 50], ["calls", 60], ["worst ms", 70]]:
		var l := UI.label(c[0], 11, UI.DIM)
		l.custom_minimum_size.x = c[1]
		head.add_child(l)
	v.add_child(head)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(520, 300)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows = UI.vbox(1)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_rows)
	v.add_child(sc)
	var tip := UI.label("↳ rows are part of the row above. Calls are per frame.", 10, UI.DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tip)
	Prof.on = true


func _exit_tree() -> void:
	Prof.on = false
	Prof.detail = false


func _win() -> int:
	return int(WINDOWS[_window.selected][0]) if _window != null else 180


func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or _paused:
		return
	_t = 0.5
	# (its own cost is measured and shown, so it can be told apart)
	var t0 := Prof.t()
	_refresh()
	Prof.add("profiler (itself)", t0)


func _refresh() -> void:
	var n := _win()
	var fs: Array = Prof.frames.slice(maxi(0, Prof.frames.size() - n))
	_graph.frames = Prof.frames.duplicate()
	_graph.queue_redraw()
	var fr := 0.0
	var tk := 0.0
	var worst := 0
	for f in fs:
		fr += f.frame
		tk += f.tick
		worst = maxi(worst, int(f.frame))
	var cnt: int = maxi(1, fs.size())
	var w = Game.world
	var mons: int = w.monsters.filter(func(m): return m.alive).size() if w != null else 0
	_summary.text = "Frame %.2f ms avg, worst %.1f ms · FPS %d · simulation %.2f ms/frame (%d%%) · speed %dx\n" % [fr / cnt / 1000.0, worst / 1000.0, Engine.get_frames_per_second(),
		tk / cnt / 1000.0, int(100.0 * tk / maxf(1.0, fr)), Game.effective_speed()] \
		+ "Draw calls %d · drawn items %d · nodes %d · memory %.0f MB · video %.0f MB\n" % [int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0] \
		+ ("%d monsters · %d survivors · %d vehicles · map %dx%d%s" % [mons, w.survivors.size(), w.vehicles.size(), w.map.lw, w.map.lh,
			(" · %d floors" % (w.map.zmax - w.map.zmin + 1)) if w.map.has_levels() else ""] if w != null and w.map != null else "")
	var r: Dictionary = Prof.recent(n)
	var wr: Dictionary = Prof.worst(n)
	var keys: Array = r.keys().filter(func(k): return not str(k).ends_with("#"))
	var flt: String = FILTERS[_filter.selected]
	if flt != "All":
		keys = keys.filter(func(k): return Prof.category(k) == flt)
	var sk := _sort.selected
	var val := func(k):
		match sk:
			1: return float(wr.get(k, 0))
			2: return float(r.get(k + "#", 0.0))
			_: return float(r[k])
	# top sections, each followed by its own parts
	var tops: Array = keys.filter(func(k): return Prof.parent_of(k) == "" or not keys.has(Prof.parent_of(k)))
	if sk == 3:
		tops.sort()
	else:
		tops.sort_custom(func(a, b): return val.call(a) > val.call(b))
	# (rows are kept and only their text changes: building them anew each
	# time takes over 100 ms)
	_used = 0
	for k in tops:
		if _used >= MAX_ROWS:
			break
		_row(k, r, wr, fr / cnt, false)
		var kids: Array = keys.filter(func(x): return Prof.parent_of(x) == k)
		if sk == 3:
			kids.sort()
		else:
			kids.sort_custom(func(a, b): return val.call(a) > val.call(b))
		for c in kids:
			if _used >= MAX_ROWS:
				break
			_row(c, r, wr, fr / cnt, true)
	if keys.is_empty():
		_row("(nothing measured yet: the game may be paused)", {}, {}, 1.0, false)
	for i in range(_used, _pool.size()):
		_pool[i][0].visible = false


const MAX_ROWS := 40
var _pool: Array = []   # [row, [labels]]
var _used := 0


func _row(k: String, r: Dictionary, wr: Dictionary, frame_us: float, sub: bool) -> void:
	if _used >= _pool.size():
		var h0 := UI.hbox(4)
		h0.mouse_filter = Control.MOUSE_FILTER_PASS
		var ls: Array = []
		for wdt in [230, 70, 50, 60, 70]:
			var l := UI.label("", 11)
			l.custom_minimum_size.x = wdt
			l.clip_text = true
			h0.add_child(l)
			ls.append(l)
		_rows.add_child(h0)
		_pool.append([h0, ls])
	var slot: Array = _pool[_used]
	_used += 1
	var h: HBoxContainer = slot[0]
	h.visible = true
	var us: float = float(r.get(k, 0.0))
	var col := UI.TEXT
	if us > 4000.0:
		col = Color(1, 0.5, 0.4)
	elif us > 1000.0:
		col = Color(1, 0.85, 0.45)
	elif sub:
		col = UI.DIM
	var cells := [("    ↳ " if sub else "") + k, "%.3f" % (us / 1000.0) if r.has(k) else "", "%d" % int(round(100.0 * us / maxf(1.0, frame_us))) if r.has(k) else "",
		("%.1f" % float(r.get(k + "#", 0.0))) if r.has(k + "#") else "", "%.2f" % (float(wr.get(k, 0)) / 1000.0) if r.has(k) else ""]
	var ls: Array = slot[1]
	for i in cells.size():
		var l: Label = ls[i]
		if l.text != cells[i]:
			l.text = cells[i]
		l.add_theme_color_override("font_color", col)
	h.tooltip_text = "%s: %s%s" % [Prof.category(k), k, (" (part of %s)" % Prof.parent_of(k)) if Prof.parent_of(k) != "" else ""]
