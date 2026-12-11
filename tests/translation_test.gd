## Player-facing wording rules, a tooltip on every setting, and translations
## (lang/<code>/*.po, the Language setting, mods' lang folders, the English
## files up to date with the code).
extends "res://tests/lib/test_case.gd"
const LangTool = preload("res://scripts/core/lang_tool.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const Difficulty = preload("res://scripts/core/difficulty.gd")




func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func run(main) -> void:
	var w = main.world
	var _hud = main.hud
	w.horde.next_time = Game.time + 1e9

	# ------------------------------------------------------------ wording
	var game_po := FileAccess.get_file_as_string("res://lang/en/game.po")
	check("the English game text is in lang/en/game.po", game_po.length() > 50000 and game_po.contains("msgid \"Pack everything\""))
	for s in ["Starting monster toughness", "Monster toughness increase", "Manually pick supplies for the trip", "Pick a vehicle for the trip"]:
		check("…\"%s\"" % s, game_po.contains("msgid \"%s\"" % s))
	# (the wording rules are for the game's own text: its content, item and
	# trait descriptions, is written more freely)
	var ui_po := ""
	for e in LangTool.game_strings():
		ui_po += "#. %s\nmsgid %s\n" % [str(e.get("comment", "")), Lang.quote(str(e.id))]
	var dev: Array = []
	for m in RegEx.create_from_string("(?:#\\. ([^\n]*)\n)?msgid \"([^\"]*(CBN|Bright Nights|In Outpost 6|whoever|Nobody|nobody)[^\"]*)\"").search_all(ui_po):
		if m.get_string(1).begins_with("Credits") or m.get_string(1).begins_with("Intro") or m.get_string(1).begins_with("Mods"):
			continue   # (the credits and the mod manager name what the game is built on; the intro is people talking)
		dev.append(m.get_string(2))
	check("no mentions of CBN or development, no casual 'nobody/whoever'", dev.is_empty(), dev)
	var contr := RegEx.create_from_string("(?:#\\. ([^\n]*)\n)?msgid \"[^\"]*\\b(can't|won't|doesn't|isn't|it's|there's)\\b").search_all(ui_po).filter(func(m): return not m.get_string(1).begins_with("Intro"))
	check("formal: no contractions in the game's text (the intro's dialogue aside)", contr.is_empty(), contr.map(func(m): return m.get_string()))
	var blank := Difficulty.OPTIONS.filter(func(o): return str(o.get("tip", "")) == "")
	check("every difficulty option has a tooltip", blank.is_empty(), blank.map(func(o): return o.key))
	var sp = SettingsPanel.new(main)
	main.root.add_child(sp)
	await get_tree().process_frame
	var untipped: Array = []
	for c in sp.find_children("*", "Control", true, false):
		if (c is CheckBox or c is OptionButton or c is HSlider or c is SpinBox) and c.tooltip_text == "" and c.get_parent().tooltip_text == "":
			var lbl := ""
			if c is CheckBox:
				lbl = c.text
			elif c.get_parent().get_child_count() > 0 and c.get_parent().get_child(0) is Label:
				lbl = c.get_parent().get_child(0).text
			untipped.append(lbl)
	check("every setting has a tooltip", untipped.is_empty(), untipped)
	var lang_row := sp.find_children("*", "OptionButton", true, false).filter(func(o): return o.item_count > 0 and o.get_item_text(0) == "English")
	check("Settings → Game has a Language option (English first)", not lang_row.is_empty())
	sp.queue_free()

	# ------------------------------------------------------------ a language from a mod
	# (a made-up code, "zz", with Polish plural rules: apart from the game's own Polish)
	var mod := "user://r44_mod"
	_write(mod + "/lang/zz/game.po", "msgid \"\"\nmsgstr \"\"\n\"Language: zz\\n\"\n\"X-Language-Name: Polski\\n\"\n" +
		"\"Plural-Forms: nplurals=3; plural=(n==1 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2);\\n\"\n\n" +
		"#. HUD button\nmsgid \"Pause\"\nmsgstr \"Pauza\"\n\n" +
		"#. HUD text\nmsgid \"Following %s.\"\nmsgstr \"Podąża za: %s.\"\n\n" +
		"#. multi-line\nmsgid \"\"\n\"Line one\\n\"\n\"line two\"\nmsgstr \"\"\n\"Linia jeden\\n\"\n\"linia dwa\"\n\n" +
		"#. not translated yet\nmsgid \"Stay\"\nmsgstr \"\"\n")
	_write(mod + "/lang/zz/content.po", "msgid \"\"\nmsgstr \"\"\n\"Language: zz\\n\"\n\n" +
		"#. Item name\nmsgid \"rock\"\nmsgid_plural \"rocks\"\nmsgstr[0] \"kamień\"\nmsgstr[1] \"kamienie\"\nmsgstr[2] \"kamieni\"\n")
	var langs := Lang.languages([mod])
	check("a mod's lang/ folder adds a language (named from its header)", langs.has("zz") and langs.zz.name == "Polski" and langs.has("en"), langs.keys())
	check("…and the mod panel lists it for that mod", Lang.languages([mod], false).keys() == ["zz"])
	Lang.setup("zz", [mod])
	check("tr() and Lang.t() translate", tr("Pause") == "Pauza" and Lang.t("Following %s.") % "Ann" == "Podąża za: Ann.", [tr("Pause")])
	check("…multi-line entries too", Lang.t("Line one\nline two") == "Linia jeden\nlinia dwa", Lang.t("Line one\nline two"))
	check("an empty msgstr falls back to English", tr("Stay") == "Stay")
	var b := Button.new()
	b.text = "Pause"
	add_child(b)
	await get_tree().process_frame
	var b2 := Button.new()
	b2.text = "Pauza"
	b2.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_child(b2)
	await get_tree().process_frame
	check("controls translate their text by themselves", absf(b.get_combined_minimum_size().x - b2.get_combined_minimum_size().x) < 0.5, [b.get_combined_minimum_size(), b2.get_combined_minimum_size()])
	b.queue_free()
	b2.queue_free()
	var rn = Content.items["rock"].name
	var forms: Array = [1, 3, 5, 22].map(func(k): return Content.tr_name(rn, k != 1, k))
	check("content names: Polish plural forms (1 / 2-4 / 5+)", forms == ["kamień", "kamienie", "kamieni", "kamienie"] and Content.item_name("rock") == "kamień", forms)
	check("…untranslated content stays English", Content.item_name("log", 1) == "log", Content.item_name("log", 1))
	# a language only imported content has a translation for isn't offered
	var mod2 := "user://r84_content_only"
	_write(mod2 + "/lang/yy/cataclysm.po", "msgid \"\"\nmsgstr \"\"\n\"Language: yy\\n\"\n\n#. Item name\nmsgid \"log\"\nmsgstr \"Klotz\"\n")
	check("only languages the game itself is translated into are offered (not one only imported content has)", Lang.languages([mod2]).has("yy")
		and not Lang.game_languages([mod2]).has("yy") and Lang.game_languages([mod]).has("zz"), Lang.game_languages([mod2]).keys())
	var ctl := Lang.content_translation("zz", [mod, mod2])
	check("…a language's content translation is matched from the mods, and a mod without one is named", ctl.dirs == [mod + "/lang/zz"] and ctl.missing == [mod2], ctl)
	Lang.setup("yy", [mod2])
	check("…and picking it anyway gives English", Lang.code == "en")
	_rm(mod2)
	Lang.setup("en", [])
	check("back to English: nothing translated, lookups skipped", not Lang.active and tr("Pause") == "Pause" and Content.tr_name(Content.items["rock"].name, true, 2) == "rocks", [Lang.active, tr("Pause"), Content.tr_name(Content.items["rock"].name, true, 2)])

	# ------------------------------------------------------------ editing the English text
	var en_mod := "user://r44_en"
	_write(en_mod + "/lang/en/game.po", "msgid \"\"\nmsgstr \"\"\n\"Language: en\\n\"\n\n#. HUD button\nmsgid \"Pause\"\nmsgstr \"Hold on\"\n\n#. HUD button\nmsgid \"Stay\"\nmsgstr \"Stay\"\n")
	Lang.setup("en", [en_mod])
	check("an edited English msgstr replaces the text (and the unchanged one costs nothing)", Lang.active and tr("Pause") == "Hold on" and tr("Stay") == "Stay")
	Lang.setup("zz", [mod, en_mod])
	check("…and other languages fall back to the edited English", tr("Pause") == "Pauza" and tr("Stay") == "Stay")
	Lang.setup("en", [])

	# ------------------------------------------------------------ PO round trip
	var entries := [{"ctx": "", "id": "A \"quoted\"\ttab", "id_pl": "", "strs": ["B"], "comment": "Test text"},
		{"ctx": "weapon", "id": "pike", "id_pl": "pikes", "strs": ["pika", "piki", "pik"], "comment": "Item name"},
		{"ctx": "", "id": "two\nlines", "id_pl": "", "strs": ["dwie\nlinie"], "comment": ""}]
	Lang.write_po("user://r44_rt.po", {"Language": "xx"}, entries)
	var back := Lang.parse_po(FileAccess.get_file_as_string("user://r44_rt.po"))
	var ok: bool = back.entries.size() == 3 and back.header.get("Language") == "xx"
	for i in mini(3, back.entries.size()):
		ok = ok and back.entries[i].id == entries[i].id and back.entries[i].ctx == entries[i].ctx and back.entries[i].strs == entries[i].strs and back.entries[i].comment == entries[i].comment
	check("PO files read back what was written (quotes, tabs, context, plurals, new lines)", ok, back.entries)

	# ------------------------------------------------------------ the update tool
	var gs := LangTool.game_strings()
	check("the tool finds the game's text in the code (with a short context)", gs.size() > 1500 and gs.all(func(e): return str(e.comment).split(" ").size() <= 3), gs.size())
	check("…including constants marked # tr (difficulty options, guide, settings)",
		gs.any(func(e): return e.id == "Starting monster toughness") and gs.any(func(e): return e.id == "Pauses the game when a horde attacks.") and gs.any(func(e): return e.id == "Camera"))
	check("…and no ids or debug-only text", not gs.any(func(e): return e.id in ["mutation_ALBINO", "Update language files", "See everything", "veh_unstow:%d:*", "Ambient", "Master"] and e.comment != "Settings text"))
	var tmp := "user://r44_lang"
	_write(tmp + "/en/game.po", "msgid \"\"\nmsgstr \"\"\n\n#. HUD button\nmsgid \"Pause\"\nmsgstr \"Hold on\"\n\n#. gone\nmsgid \"A string nobody uses\"\nmsgstr \"x\"\n")
	_write(tmp + "/pl/game.po", "msgid \"\"\nmsgstr \"\"\n\"Language: pl\\n\"\n\"X-Language-Name: Polski\\n\"\n\n#. HUD button\nmsgid \"Pause\"\nmsgstr \"Pauza\"\n\n#. old\nmsgid \"An old string\"\nmsgstr \"Stary tekst\"\n")
	var r: Dictionary = LangTool.update(tmp)
	var en := Lang.parse_po(FileAccess.get_file_as_string(tmp + "/en/game.po"))
	var pl_txt := FileAccess.get_file_as_string(tmp + "/pl/game.po")
	var pl := Lang.parse_po(pl_txt)
	var en_pause: Array = en.entries.filter(func(e): return e.id == "Pause")
	var pl_pause: Array = pl.entries.filter(func(e): return e.id == "Pause")
	var pl_new: Array = pl.entries.filter(func(e): return e.id == "Pack everything")
	check("update: English keeps an edited msgstr, drops what's gone, adds the rest", en_pause.size() == 1 and en_pause[0].strs[0] == "Hold on" and not en.entries.any(func(e): return e.id == "A string nobody uses") and en.entries.size() == r.game, r)
	check("update: other languages keep their translations and get new strings untranslated", pl_pause.size() == 1 and pl_pause[0].strs[0] == "Pauza" and pl_new.size() == 1 and pl_new[0].strs[0] == "" and pl.header.get("X-Language-Name") == "Polski")
	check("…and unused translations are kept as obsolete (#~)", pl_txt.contains("#~ msgid \"An old string\"") and not pl.entries.any(func(e): return e.id == "An old string"))
	check("game.po has Outpost 6's own content too: names (with plurals and context) and descriptions", FileAccess.get_file_as_string(tmp + "/en/game.po").contains("msgid_plural \"rocks\"") and r.content > 1000
		and not FileAccess.file_exists(tmp + "/en/content.po"), r.content)

	# ------------------------------------------------------------ the game's own files are current
	var cur: Array = LangTool.game_strings().map(func(e): return e.id)
	var have: Array = Lang.parse_po(game_po).entries.map(func(e): return e.id)
	var missing: Array = cur.filter(func(s): return not s in have)
	check("lang/en/game.po is up to date with the code", missing.is_empty(), missing.slice(0, 10))

	# ------------------------------------------------------------ the shipped translations
	# every translation's placeholders (%s, %d, %.1f...) match its English, in the
	# same order: the game fills them in, and a mismatch breaks the message
	# (no space flag: Godot's format strings have none, and "50% faster" is no placeholder)
	var spec := RegEx.create_from_string("%(?:%|[-+0#]*\\d*(?:\\.\\d+)?[sdif])")
	var specs := func(t: String) -> Array: return spec.search_all(t).map(func(m): return m.get_string())
	var wrong: Array = []
	for code in Lang.languages([]).keys():
		if code == Lang.DEFAULT:
			continue
		for path in ["res://lang/%s/game.po" % code]:
			if not FileAccess.file_exists(path):
				continue
			for e in Lang.parse_po(FileAccess.get_file_as_string(path)).entries:
				for i in e.strs.size():
					var tl := str(e.strs[i])
					var src: String = e.id if i == 0 or str(e.get("id_pl", "")) == "" else str(e.id_pl)
					if tl != "" and specs.call(tl) != specs.call(src) and specs.call(tl) != specs.call(str(e.id)):
						wrong.append("%s: %s -> %s" % [code, src, tl])
	check("every shipped translation keeps the English placeholders, in order", wrong.is_empty(), wrong.slice(0, 8))
	Lang.setup("pl", [])
	# (Godot, run from the editor, warns about every message with gettext's
	# EOT in it: the keys given to it use another separator for msgctxt)
	var eot := 0
	for t in Lang._translations:
		for m in t.get_message_list():
			if str(m).contains("\u0004"):
				eot += 1
	check("Polish loads without EOT characters in Godot's messages (no editor warnings)", eot == 0, eot)
	check("…entries with a context are found by it", Lang.c("Survivor", "profession_female") == "Ocalała" and Lang.c("Survivor", "profession_male") == "Ocalały", [Lang.c("Survivor", "profession_female"), Lang.c("Survivor", "profession_male")])
	var days: Array = [1, 3, 5, 22].map(func(k): return Lang.n("%d day ago", "%d days ago", k) % k)
	check("Polish: the game's text, with Polish plurals (1 / 2-4 / 5+)", tr("Pause") == "Pauza" and days == ["1 dzień temu", "3 dni temu", "5 dni temu", "22 dni temu"], [tr("Pause"), days])
	check("…and Outpost 6's own content names, from the same file", Content.item_name("crowbar") == "łom" and Lang.c("water") == "woda", [Content.item_name("crowbar"), Lang.c("water")])
	Lang.setup("en", [])

	for d in [mod, en_mod, tmp]:
		_rm(d)
	finish()


func _rm(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm(path.path_join(sub))
	DirAccess.remove_absolute(path)
