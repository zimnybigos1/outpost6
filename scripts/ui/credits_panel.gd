## Credits (main menu), in tabs:
##  Credits: the game and its links, thanks to Cataclysm (the original, Dark
##    Days Ahead and Bright Nights: their GitHub pages and licences, always
##    shown), the mods in use, AI use, the engine.
##  Imported content (only when there is some): Bright Nights' content and
##    the tilesets, soundpacks and translations imported with it, and
##    CC-Sounds: who made them, every imported sound's author, their
##    licences in full, what was changed.
##  Licences: the game's (MIT), Godot's and its third-party parts'.
## Links open in the browser.
extends TabContainer

const UI = preload("res://scripts/ui/ui.gd")
const Downloads = preload("res://scripts/core/downloads.gd")

const STUDIO := "Somewhat Decent Software"
const STUDIO_URL := "https://somewhatdecentsoftware.itch.io/"   # (forks: put your own page here)
const ITCH_URL := "https://somewhatdecentsoftware.itch.io/outpost-6"   # the game's pages (the main menu's
const GITHUB_URL := "https://github.com/zimnybigos1/outpost6"           # corner buttons; forks: your own)
const X_URL := "https://x.com/decentupdates"
const CC_BY_SA_3 := "https://creativecommons.org/licenses/by-sa/3.0/"
const CC_BY_SA_4 := "https://creativecommons.org/licenses/by-sa/4.0/"
const AUTHOR := "ZimnyBigos1"
const AUTHOR_URL := "https://github.com/zimnybigos1"
const CATACLYSM_URL := "https://github.com/Whales/Cataclysm"
const CDDA_URL := "https://github.com/CleverRaven/Cataclysm-DDA"
const CBN_URL := "https://github.com/cataclysmbn/Cataclysm-BN"


func _ready() -> void:
	custom_minimum_size = Vector2(660, 460)
	_page(tr("Credits"), main_text())
	if has_imported():
		_page(tr("Imported content"), imported_text())
	_page(tr("Licences"), licences_text())


func _page(title: String, bb: String) -> void:
	var m := MarginContainer.new()
	m.name = title
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	add_child(m)
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_active = true
	r.selection_enabled = true
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.custom_minimum_size = Vector2(620, 400)
	r.add_theme_font_size_override("normal_font_size", UI.fs(13))
	r.add_theme_font_size_override("bold_font_size", UI.fs(13))
	r.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	r.meta_clicked.connect(func(meta): OS.shell_open(str(meta)))
	r.text = bb
	m.add_child(r)


static func _h(t: String) -> String:
	return "\n[font_size=%d][color=#%s]%s[/color][/font_size]\n" % [UI.fs(16), UI.ACCENT.to_html(false), t]


static func _url(u: String, label := "") -> String:
	return "[url=%s]%s[/url]" % [u, label if label != "" else u]


static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


## The first page: the game, its author, and where it comes from.
static func main_text() -> String:
	var t := "[center][font_size=%d][color=#%s]OUTPOST 6[/color][/font_size]\n" % [UI.fs(30), UI.ACCENT.to_html(false)]
	t += Lang.t("A game by %s") % ("[b]" + _url(AUTHOR_URL, AUTHOR) + "[/b]")
	var ver := str(ProjectSettings.get_setting("application/config/version", ""))
	if ver != "":
		t += "\n" + Lang.t("Version %s") % ver
	t += "\n" + _url(ITCH_URL, "itch.io") + "  ·  " + _url(GITHUB_URL, "GitHub") + "  ·  " + _url(X_URL, "X")
	t += "[/center]\n"

	t += _h(Lang.t("About the game"))
	t += Lang.t("Outpost 6 is a fan game inspired by and set in the world of Cataclysm. It is not made or endorsed by the people behind Cataclysm or any of its forks.") + "\n"

	t += _h(Lang.t("Thank you, Cataclysm"))
	t += Lang.t("Outpost 6 would not exist without Cataclysm, and I am grateful to everyone who has worked on these games: the programmers, writers, artists, testers and everyone else who has given their time to them.") + "\n\n"
	t += "[b]" + _url(CATACLYSM_URL, "Cataclysm") + "[/b] — " + Lang.t("a post-apocalyptic roguelike made by Whales. Licensed under %s.") % _url(CC_BY_SA_3, "CC BY-SA 3.0") + "\n"
	t += "[b]" + _url(CDDA_URL, "Cataclysm: Dark Days Ahead") + "[/b] — " + Lang.t("a continuation of the original Cataclysm, maintained by CleverRaven. Licensed under %s.") % _url(CC_BY_SA_3, "CC BY-SA 3.0") + "\n"
	t += "[b]" + _url(CBN_URL, "Cataclysm: Bright Nights") + "[/b] — " + Lang.t("a fork of Cataclysm: Dark Days Ahead, maintained by the Cataclysm: Bright Nights team. Licensed under %s.") % _url(CC_BY_SA_3, "CC BY-SA 3.0") + "\n\n"
	t += Lang.t("Disclaimer: the game is built for compatibility with Cataclysm mods, tilesets, soundpacks, etc. None of them are shipped by default, but you can download them easily with the built-in mod manager.") + "\n"
	if has_imported():
		t += Lang.t("The credits and licences of what you imported are under Imported content.") + "\n"

	t += _h(Lang.t("Licence"))
	t += Lang.t("Outpost 6's code is free software under the %s. You can use, change and share it, as long as you keep the copyright notice. The full text is under Licences.") % _url("https://opensource.org/license/mit", Lang.t("MIT licence")) + "\n"

	var mods: Array = []
	for m in Content.load_order():
		if str(m.get("id", "")) in ["bn", "outpost6", "o6_bn_rules"]:   # (the game itself, and Bright Nights above)
			continue
		mods.append(m)
	if not mods.is_empty():
		t += _h(Lang.t("Mods in use"))
		for m in mods:
			var by: Array = Content.as_array(m.get("authors", []))
			t += "[b]%s[/b]%s\n" % [_esc(str(m.name)), (" — " + _esc(", ".join(PackedStringArray(by.map(func(x): return str(x)))))) if not by.is_empty() else ""]

	t += _h(Lang.t("AI use"))
	t += Lang.t("%s, an AI assistant by %s, was used to code the game and create some of the assets.") % ["[b]Claude[/b]", _url("https://www.anthropic.com", "Anthropic")] + "\n"

	t += _h(Lang.t("Engine"))
	t += Lang.t("Made with %s (MIT licence). Godot's licence and the licences of its components, including the Open Sans font, are under Licences.") % _url("https://godotengine.org", "Godot Engine") + "\n"

	t += _h(Lang.t("Logos"))
	t += Lang.t("The itch.io and GitHub logos on the title screen are trademarks of their owners and are only used to link to the game's pages. The logo shapes come from %s (CC0).") % _url("https://simpleicons.org", "Simple Icons") + "\n"
	return t


## Whether there's imported content to credit (the Imported Content tab).
static func has_imported() -> bool:
	return Downloads.status().where != "" or Downloads.sounds_status().where != ""


## Imported content: what it is, who made it, its licence in full.
static func imported_text() -> String:
	var t := Lang.t("This content is not part of Outpost 6. You imported it yourself, and it keeps its own authors and licences, set out below.") + "\n"
	var st: Dictionary = Downloads.status()
	if st.where != "":
		t += _h("Cataclysm: Bright Nights")
		var c := str(st.commit)
		t += Lang.t("Version: %s") % (c if c != "" else Lang.t("unknown (your own copy)")) + "\n"
		t += Lang.t("Made by the Cataclysm: Bright Nights contributors (%s), building on Cataclysm: Dark Days Ahead (%s) and the original Cataclysm by Whales.") % [_url(CBN_URL, "GitHub"), _url(CDDA_URL, "GitHub")] + "\n"
		t += Lang.t("Licence: %s. The full text is below and in its folder.") % _url(CC_BY_SA_3, "Creative Commons Attribution-ShareAlike 3.0 Unported") + "\n"
		t += Lang.t("Where it is: %s") % _esc(ProjectSettings.globalize_path(str(st.path)) if str(st.path).begins_with("user://") or str(st.path).begins_with("res://") else str(st.path)) + "\n"
		var im: Dictionary = Downloads.imported()
		if not im.tilesets.is_empty():
			t += Lang.t("Tilesets imported with it: %s") % _esc(", ".join(PackedStringArray(im.tilesets))) + "\n"
		if not im.soundpacks.is_empty():
			t += Lang.t("Soundpacks imported with it: %s") % _esc(", ".join(PackedStringArray(im.soundpacks))) + "\n"
		t += Lang.t("Its tilesets and soundpacks are covered by the same licence unless a file in their folder says otherwise. Some of them credit their own artists in their folders.") + "\n"
		t += Lang.t("Changes: Outpost 6 does not modify these files. Its adjustments for Bright Nights' content live in a separate mod of its own (released under the MIT licence), which is loaded alongside it.") + "\n"
	var ss: Dictionary = Downloads.sounds_status()
	if ss.where != "":
		t += _h("CC-Sounds")
		t += Lang.t("Made by Fris0uman and contributors, continuing the CO.AG soundpack started by SkyBreach (%s).") % _url(Downloads.SOUNDS_REPO, "GitHub") + "\n"
		t += Lang.t("Licence: %s. Its sound effects are CC0 or CC BY; the author and licence of each are listed under Sounds.") % _url(CC_BY_SA_4, "Creative Commons Attribution-ShareAlike 4.0 International") + "\n"
		t += Lang.t("Changes: three sounds were left out because their licences were unclear, and the sounds that used them play similar ones instead (CHANGES_OUTPOST6.txt in its folder).") + "\n"
	var tl := translators(true)
	if not tl.is_empty():
		t += _h(Lang.t("Translations of the imported content"))
		for line in tl:
			t += _esc(line) + "\n"
	var snd := sounds_text(true)
	if snd != "":
		t += _h(Lang.t("Imported sounds"))
		t += Lang.t("Every sound effect and its author, as listed in each soundpack's credits.") + "\n" + snd
	# the full licence texts (also in LICENSES/ in the game's folder)
	for pair in [[st.where != "", "CC-BY-SA-3.0.txt"], [ss.where != "", "CC-BY-SA-4.0.txt"]]:
		if pair[0] and FileAccess.file_exists("res://LICENSES".path_join(pair[1])):
			t += _h(str(pair[1]).get_basename())
			t += _esc(FileAccess.get_file_as_string("res://LICENSES".path_join(pair[1]))) + "\n"
	return t


## "Language: translator" from each translation's headers: Last-Translator
## (who translated it), and X-Translation-Source where a file was taken from
## another project's translation (as the content's can be from Cataclysm's,
## whose licence asks for the credit).
## `imported`: the imported content's translations (its mod folder), else
## the rest (the game's own, the player's, other mods').
static func translators(imported: bool) -> Array:
	var out: Array = []
	var langs := Lang.languages(Content.load_order().map(func(m): return str(m.folder)))
	var bn_dir := str(Downloads.status().get("path", ""))
	for code in langs:
		if code == Lang.DEFAULT:
			continue
		var who: PackedStringArray = []
		for d in langs[code].dirs:
			if (bn_dir != "" and str(d).begins_with(bn_dir)) != imported:
				continue
			for f in Lang._po_files(d):
				var hd: Dictionary = Lang.read_file(f).header
				for key in ["Last-Translator", "X-Translation-Source"]:
					var v := str(hd.get(key, "")).strip_edges()
					if v != "" and not v.contains("FULL NAME") and not v in who:
						who.append(v)
		if not who.is_empty():
			out.append("%s: %s" % [langs[code].name, "; ".join(who)])
	return out


## Every sound's author and licence, from the soundpacks' credits files
## (`imported`: only the packs an import brought, CC-Sounds among them).
static func sounds_text(imported := false) -> String:
	var t := ""
	var names: Array = Sound.packs.keys()
	names.sort()
	var im: Array = Downloads.imported().get("soundpacks", [])
	for n in names:
		var p: Dictionary = Sound.packs[n]
		if not p.has("path"):
			continue
		if imported and not str(p.path).get_file() in im:
			continue
		var lines := sound_credits(str(p.path))
		if lines.is_empty():
			continue
		t += _h(str(p.get("view", n)))
		for l in lines:
			t += l + "\n"
	return t


## The credits of one soundpack folder: each credits.md table row and
## credits.txt line, grouped by folder, without repeats.
static func sound_credits(root: String) -> Array:
	var files: Array = []
	_find_credits(root, files)
	files.sort()
	var out: Array = []
	var seen := {}
	for f in files:
		var rel: String = str(f).get_base_dir().trim_prefix(root).trim_prefix("/")
		var rows: Array = []
		for raw in FileAccess.get_file_as_string(f).split("\n"):
			var ln: String = raw.strip_edges()
			if ln == "":
				continue
			if ln.begins_with("|"):
				var cells: Array = Array(ln.trim_prefix("|").trim_suffix("|").split("|")).map(func(c): return str(c).strip_edges())
				# (the packs' credits tables end in blank template rows: skipped)
				if cells.size() < 3 or cells[0] == "" or cells[0].to_lower() == "file name" or cells[0].begins_with("-"):
					continue
				var lic: String = str(cells[2]).replace("*", "")
				var link: String = str(cells[3]) if cells.size() > 3 else ""
				var row := "%s — %s (%s)" % [_esc(cells[0]), _esc(cells[1]), _esc(lic)]
				if link.begins_with("http"):
					row += " " + _url(link, Lang.t("source"))
				rows.append(row)
			elif not ln.begins_with("#"):
				rows.append(_linkify(_esc(ln)))
		var fresh: Array = rows.filter(func(r): return not seen.has(r))
		for r in fresh:
			seen[r] = true
		if not fresh.is_empty():
			out.append("[color=#%s]%s[/color]" % [UI.DIM.to_html(false), rel if rel != "" else "."])
			out.append_array(fresh)
	return out


static func _find_credits(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.get_basename().to_lower() == "credits" and f.get_extension() in ["md", "txt"]:
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		_find_credits(dir.path_join(sub), out)


## Bare links in a line become clickable.
static func _linkify(s: String) -> String:
	var re := RegEx.create_from_string("(https?://[^\\s)]+)")
	return re.sub(s, "[url=$1]$1[/url]", true)


## The code's licence (LICENSE at the top of the project).
static func code_licence() -> String:
	var txt := FileAccess.get_file_as_string("res://LICENSE")
	return txt if txt != "" else MIT


const MIT := """MIT License

Copyright (c) 2026 Somewhat Decent Software

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""


## The licences: the game's, then Godot's and its parts' (imported
## content's are under Imported Content).
static func licences_text() -> String:
	var t := _h("Outpost 6")
	t += _esc(code_licence()) + "\n"
	t += _h("Godot Engine")
	t += _esc(Engine.get_license_text()) + "\n"
	t += _h(Lang.t("Godot's third-party parts"))
	for c in Engine.get_copyright_info():
		t += "[b]%s[/b]\n" % _esc(str(c.get("name", "")))
		for part in c.get("parts", []):
			var cr: Array = Array(part.get("copyright", []))
			t += "    © %s — %s\n" % [_esc(", ".join(PackedStringArray(cr.map(func(x): return str(x))))), _esc(str(part.get("license", "")))]
	t += _h(Lang.t("Licence texts"))
	var li: Dictionary = Engine.get_license_info()
	var keys: Array = li.keys()
	keys.sort()
	for k in keys:
		t += "[b]%s[/b]\n%s\n\n" % [_esc(str(k)), _esc(str(li[k]))]
	return t
