## Save and load screens: a list of saves with name, day and date.
## mode "save": type a name (or pick a save to overwrite). mode "load": load or delete.
extends VBoxContainer

const UI = preload("res://scripts/ui/ui.gd")
const SaveGame = preload("res://scripts/game/save_game.gd")

var main
var mode := "load"
var on_done: Callable
var list: ItemList
var name_edit: LineEdit
var status: Label
var action_btn: Button
var delete_btn: Button
var saves: Array = []
var _confirm := ""   # path waiting for a second click (overwrite / delete)


func _init(m, md: String, done: Callable = Callable()) -> void:
	main = m
	mode = md
	on_done = done


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	custom_minimum_size = Vector2(520, 360)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size = Vector2(500, 260)
	list.item_selected.connect(_on_pick)
	list.item_activated.connect(func(_i): _act())
	add_child(list)
	if mode == "save":
		name_edit = LineEdit.new()
		name_edit.placeholder_text = tr("Save name")
		name_edit.text = _default_name()
		name_edit.text_changed.connect(func(_t):
			_confirm = ""
			_refresh_buttons())
		name_edit.text_submitted.connect(func(_t): _act())
		add_child(name_edit)
	var h := UI.hbox(8)
	action_btn = UI.button(tr("Save") if mode == "save" else tr("Load"), _act)
	h.add_child(action_btn)
	delete_btn = UI.button(tr("Delete"), _delete)
	h.add_child(delete_btn)
	var folder := UI.button(tr("Open save folder"), func():
		DirAccess.make_dir_recursive_absolute(SaveGame.DIR)
		OS.shell_open(ProjectSettings.globalize_path(SaveGame.DIR)))
	folder.tooltip_text = ProjectSettings.globalize_path(SaveGame.DIR)
	h.add_child(folder)
	status = UI.label("", 12, UI.DIM)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.clip_text = true
	h.add_child(status)
	add_child(h)
	_fill()


func _default_name() -> String:
	if main != null and main.world != null:
		return tr("Day %d") % Game.display_day()
	return tr("Save")


func _fill() -> void:
	saves = SaveGame.list_saves()
	list.clear()
	for h in saves:
		var when := Time.get_datetime_string_from_unix_time(int(h.get("saved", 0)) + int(Time.get_time_zone_from_system().get("bias", 0)) * 60, true)
		var tags := (tr(" · raid") if h.get("raid", false) else "") + (" · %s" % tr(str(h.difficulty)) if str(h.get("difficulty", "Normal")) not in ["Normal", ""] else "") \
			+ (tr(" · permadeath") if h.get("permadeath", false) else "") + (tr(" · FALLEN") if h.get("permadeath", false) and h.get("fallen", false) else "")
		list.add_item(tr("%s    %s · %d survivors%s    %s") % [h.get("name", "?"), h.get("day", ""), int(h.get("people", 0)), tags, when.substr(0, 16)])
	if saves.is_empty():
		list.add_item(tr("No saves"))
		list.set_item_disabled(0, true)
	_confirm = ""
	_refresh_buttons()


func _selected() -> Dictionary:
	var sel := list.get_selected_items()
	if sel.is_empty() or saves.is_empty() or sel[0] >= saves.size():
		return {}
	return saves[sel[0]]


func _on_pick(_i: int) -> void:
	_confirm = ""
	var h := _selected()
	if mode == "save" and not h.is_empty():
		name_edit.text = str(h.get("name", ""))
	_refresh_buttons()


func _refresh_buttons() -> void:
	var h := _selected()
	delete_btn.disabled = h.is_empty()
	delete_btn.text = tr("Delete")
	if mode == "load":
		action_btn.disabled = h.is_empty()
		action_btn.text = tr("Load")
	else:
		var nm := name_edit.text.strip_edges()
		action_btn.disabled = nm == ""
		action_btn.text = tr("Overwrite") if nm != "" and SaveGame.exists(nm) else tr("Save")
	status.text = ""


func _act() -> void:
	if mode == "load":
		var h := _selected()
		if h.is_empty():
			return
		var err: String = main.load_game(h.path)
		if err == main.MODS_DIFFER:
			_finish()   # (a window asks what to do)
			return
		if err != "":
			status.text = err
			return
		_finish()
		return
	var nm := name_edit.text.strip_edges()
	if nm == "":
		return
	var path := SaveGame.file_for(nm)
	if FileAccess.file_exists(path) and _confirm != path:
		_confirm = path
		status.text = tr("Click again to overwrite.")
		return
	var err: String = main.save_game(nm)
	if err != "":
		status.text = err
		return
	_finish()


func _delete() -> void:
	var h := _selected()
	if h.is_empty():
		return
	if _confirm != "del:" + h.path:
		_confirm = "del:" + h.path
		delete_btn.text = tr("Confirm?")
		return
	SaveGame.delete(h.path)
	_fill()


func _finish() -> void:
	if on_done.is_valid():
		on_done.call()
