## Downloads Bright Nights' content (or with --what=cc_sounds the CC-Sounds
## soundpack) as the mod manager does and installs it into a scratch folder
## (user://download_check, removed afterwards), printing the progress: to
## check the download works (from GitHub, or --url=… for another copy).
## With --install it installs for real (user://mods/bn and the imported
## tilesets and soundpacks), as the mod manager would.
##   godot --headless --path . -- --autostart --test=bench/download_check [--what=cc_sounds] [--url=…] [--keep] [--install]
extends Node
const Downloads = preload("res://scripts/core/downloads.gd")


func run(_main) -> void:
	var url := ""
	var what := "cbn"
	var sounds := "-"   # (CC-Sounds after the content: --sounds-url=…; none by default here)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--url="):
			url = a.substr(6)
		elif a.begins_with("--what="):
			what = a.substr(7)
		elif a.begins_with("--sounds-url="):
			sounds = a.substr(13)
	var install := OS.get_cmdline_user_args().has("--install")
	var to := "user://download_check" if not install else (Downloads.TARGET if what == "cbn" else Downloads.SOUNDS_TARGET)
	var inst = Downloads.new()
	inst.target = to if not install else ""
	inst.sounds_from = sounds
	add_child(inst)
	var res := ["pending"]
	var last := [""]
	inst.progress.connect(func(t, _s):
		if t != last[0]:
			last[0] = t
			print("  ", t))
	inst.finished.connect(func(e): res[0] = e)
	var t0 := Time.get_ticks_msec()
	inst.download(url, what)
	while res[0] == "pending":
		await get_tree().process_frame
	var n := 0
	var d := DirAccess.open(to.path_join("cataclysm/data/json") if what == "cbn" else to)
	if d != null:
		n = d.get_files().size() + d.get_directories().size()
	print("DOWNLOAD %s in %.1f s; %d entries; %s %s" % ["ok" if res[0] == "" else "FAILED: " + res[0], (Time.get_ticks_msec() - t0) / 1000.0,
		n, "modinfo.json" if what == "cbn" else "soundpack.txt", FileAccess.file_exists(to.path_join("modinfo.json" if what == "cbn" else "soundpack.txt"))])
	if what == "cbn":
		print("imported: ", Downloads.imported(to), " warning: ", inst.warning)
	if not OS.get_cmdline_user_args().has("--keep") and not install:
		Downloads.remove(to)
	get_tree().quit(0)
