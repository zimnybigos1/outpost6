## Languages. Every language is a folder of PO files (gettext's
## text format, editable by hand or with Poedit / Weblate):
##
##   res://lang/<code>/game.po      the game's own text (menus, messages…) and
##                                  its own content's (Outpost 6's mods)
##
## and a mod can add to or override it with a lang/<code>/ folder of its own
## (several files are fine: all *.po and *.mo in the folder are read, the mods'
## after the game's, so a mod wins): that's how imported content (Cataclysm:
## Bright Nights) brings its translations. Only languages with a game.po are
## offered; a mod's translation is used along with the game's for the same
## language code. Entries are looked up by their English
## original (msgid, plus msgctxt where the data gives one, as Cataclysm's own
## translations do, so its .po files work as a content.po too). The "#."
## line above each entry says where the text is used.
##
## English is the default, and its files can be edited too: a msgstr that
## differs from its msgid replaces the English text everywhere (and is what
## other languages fall back to). An empty msgstr means "not translated".
##
## In code: tr("...") in instance code, Lang.t("...") in static functions,
## Lang.c(text, ctxt) for content strings and Lang.n(one, many, n, ctxt) for
## plurals. Controls translate plain text set on them by themselves. Lines
## marked "# tr" (or between "# tr-begin" and "# tr-end") hold text in
## constants that's translated where it's shown. scripts/core/lang_tool.gd
## writes the English files from the code and the data, and brings the other
## languages up to date (debug menu, or --update-lang on the command line).
extends Node   # autoloaded as "Lang" (everything here is static)

const DIR := "res://lang"
const DEFAULT := "en"
const USER_DIR := "user://lang"
const EN_PLURAL := "nplurals=2; plural=(n != 1);"
## Between a context and its text in the keys given to Godot's Translation.
## Not gettext's own EOT (\u0004): Godot warns about every message with one
## in it (as a context it would be a mistake), hundreds when loading Polish.
const CTX_SEP := "\u001f"

## The language in use, and whether anything differs from the English in the
## code (if not, lookups are skipped).
static var code := "en"
static var active := false
static var _translations: Array = []
static var _plural := {}       # msgctxt \u0004 msgid -> [forms] (the language in use)
static var _plural_en := {}    # (the English files' plurals, the fallback)
static var _rule = null        # the plural rule, parsed
static var loaded_files: Array = []


# ------------------------------------------------------------------ lookups

static func t(s: String) -> String:
	if not active or s == "":
		return s
	return String(TranslationServer.translate(s))


## A string from the game data, with its context (msgctxt) if it has one.
static func c(s: String, ctx: String = "") -> String:
	if not active or s == "":
		return s
	if ctx != "":
		var key := ctx + CTX_SEP + s
		var got := String(TranslationServer.translate(key))
		if got != key:
			return got
	return String(TranslationServer.translate(s))


## A plural: `one` for n == 1 in English, `many` otherwise.
static func n(one: String, many: String, count: int, ctx: String = "") -> String:
	if active:
		var key := ctx + "\u0004" + one
		if _plural.has(key):
			var forms: Array = _plural[key]
			var i: int = clampi(_plural_index(count), 0, forms.size() - 1)
			if str(forms[i]) != "":
				return str(forms[i])
		if _plural_en.has(key):
			var fe: Array = _plural_en[key]
			var j: int = 0 if count == 1 else 1
			if j < fe.size() and str(fe[j]) != "":
				return str(fe[j])
		if count == 1:
			return c(one, ctx)
	return one if count == 1 else many


# ------------------------------------------------------------------ languages

## Every language there are files for: {code: {"name": shown name, "dirs": [folders]}}.
## `mod_dirs`: the enabled mods' folders (their lang/ folders are looked in).
static func languages(mod_dirs: Array = [], with_game := true) -> Dictionary:
	var out := {}
	var roots: Array = [DIR] if with_game else []
	# (an exported game also reads a lang/ folder next to it, like data/)
	if with_game:
		var ext: String = OS.get_executable_path().get_base_dir().path_join("lang")
		if DirAccess.dir_exists_absolute(ext) and ext.simplify_path() != ProjectSettings.globalize_path(DIR).simplify_path():
			roots.append(ext)
	# the player's own folder (Mods > Translations opens it)
	if with_game and DirAccess.dir_exists_absolute(USER_DIR):
		roots.append(USER_DIR)
	for m in mod_dirs:
		roots.append(str(m).path_join("lang"))
	for r in roots:
		var d := DirAccess.open(r)
		if d == null:
			continue
		for sub in d.get_directories():
			var dir: String = r.path_join(sub)
			var files := _po_files(dir)
			if files.is_empty():
				continue
			if not out.has(sub):
				out[sub] = {"name": "", "dirs": []}
			out[sub].dirs.append(dir)
			if out[sub].name == "":
				out[sub].name = _language_name(files[0], sub)
	if with_game and not out.has(DEFAULT):
		out[DEFAULT] = {"name": "English", "dirs": []}
	return out


static func _po_files(dir: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		# compiled .mo files too (Cataclysm's lang/mo/<code>/LC_MESSAGES)
		if f.get_extension() in ["po", "mo"]:
			out.append(dir.path_join(f))
	out.sort()
	# (game.po first: its header names the language)
	out.sort_custom(func(a, b): return a.get_file() == "game.po" and b.get_file() != "game.po")
	return out


## The language's own name, from the PO header (X-Language-Name), else its code.
static func _language_name(path: String, fallback: String) -> String:
	if path.get_extension() == "mo":
		var h: Dictionary = read_file(path).header
		return str(h.get("X-Language-Name", fallback)) if str(h.get("X-Language-Name", "")) != "" else fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var head := ""
	for i in 40:
		if f.eof_reached():
			break
		head += f.get_line() + "\n"
	var m := RegEx.create_from_string("X-Language-Name: *([^\\\\\"]+)").search(head)
	return m.get_string(1).strip_edges() if m != null else fallback


## The languages the game itself is translated into (with a game.po), out
## of languages(): only these are offered. English is always there.
static func game_languages(mod_dirs: Array = []) -> Dictionary:
	var out := {}
	var all := languages(mod_dirs)
	for lc in all:
		if lc == DEFAULT or all[lc].dirs.any(func(d): return FileAccess.file_exists(str(d).path_join("game.po"))):
			out[lc] = all[lc]
	return out


## The folders a language's translation of the given mods comes from (their
## lang/<code>/), and the mods with translations that lack it:
## {"dirs": [...], "missing": [mod folder...]}.
static func content_translation(lang_code: String, mod_dirs: Array) -> Dictionary:
	var out := {"dirs": [], "missing": []}
	for m in mod_dirs:
		var ld: String = str(m).path_join("lang")
		if not DirAccess.dir_exists_absolute(ld) or DirAccess.get_directories_at(ld).is_empty():
			continue   # (no translations of its own: nothing to match)
		var dir := ld.path_join(lang_code)
		if not _po_files(dir).is_empty():
			out.dirs.append(dir)
		else:
			out.missing.append(m)
	return out


## Loads a language (and the English files, which it falls back to).
static func setup(lang_code: String, mod_dirs: Array = []) -> void:
	for x in _translations:
		TranslationServer.remove_translation(x)
	_translations.clear()
	_plural.clear()
	_plural_en.clear()
	loaded_files.clear()
	_rule = null
	active = false
	var langs := languages(mod_dirs)
	if not game_languages(mod_dirs).has(lang_code):
		lang_code = DEFAULT   # (a language only imported content has isn't offered)
	code = lang_code
	_load_language(DEFAULT, langs[DEFAULT].dirs, true)
	if lang_code != DEFAULT:
		_load_language(lang_code, langs[lang_code].dirs, false)
	TranslationServer.set_locale(lang_code)


static func _load_language(lc: String, dirs: Array, english: bool) -> void:
	var tl := Translation.new()
	tl.locale = lc
	var count := 0
	for dir in dirs:
		for path in _po_files(dir):
			var po := read_file(path)
			loaded_files.append(path)
			if not english and _rule == null and str(po.header.get("Plural-Forms", "")) != "":
				_rule = _parse_rule(str(po.header["Plural-Forms"]))
			for e in po.entries:
				var strs: Array = e.strs
				if strs.is_empty():
					continue
				var key := str(e.ctx) + "\u0004" + str(e.id)
				if str(e.get("id_pl", "")) != "":
					if english:
						if (strs.size() > 0 and strs[0] != e.id and strs[0] != "") or (strs.size() > 1 and strs[1] != e.id_pl and strs[1] != ""):
							_plural_en[key] = strs
					elif strs.any(func(x): return str(x) != ""):
						_plural[key] = strs
				var s0 := str(strs[0])
				if s0 == "" or (english and s0 == e.id):
					continue
				# (Godot's Translation ignores msgctxt: entries with a context
				# are keyed "context CTX_SEP text", which c() asks for)
				tl.add_message(e.id if str(e.ctx) == "" else str(e.ctx) + CTX_SEP + e.id, s0)
				count += 1
	if count > 0 or not _plural.is_empty() or not _plural_en.is_empty():
		active = true
	if count > 0:
		TranslationServer.add_translation(tl)
		_translations.append(tl)


# ------------------------------------------------------------------ PO files

## {"header": {key: value}, "entries": [{ctx, id, id_pl, strs: [msgstr…],
## comment: "#." lines, flags}]}
## A .po or .mo file: {header, entries}.
static func read_file(path: String) -> Dictionary:
	if path.get_extension() == "mo":
		return parse_mo(FileAccess.get_file_as_bytes(path))
	return parse_po(FileAccess.get_file_as_string(path))


## A compiled gettext catalogue (.mo), as parse_po gives it, so a
## Cataclysm translation can be used without converting it.
static func parse_mo(b: PackedByteArray) -> Dictionary:
	var out: Array = []
	var header := {}
	if b.size() < 28:
		return {"header": header, "entries": out}
	var big := false
	var magic := b.decode_u32(0)
	if magic == 0xde120495:
		big = true
	elif magic != 0x950412de:
		return {"header": header, "entries": out}
	var u32 := func(at: int) -> int:
		if not big:
			return b.decode_u32(at)
		return (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3]
	var n_: int = u32.call(8)
	var o_tab: int = u32.call(12)
	var t_tab: int = u32.call(16)
	for i in n_:
		var ol: int = u32.call(o_tab + i * 8)
		var oo: int = u32.call(o_tab + i * 8 + 4)
		var tl: int = u32.call(t_tab + i * 8)
		var to: int = u32.call(t_tab + i * 8 + 4)
		if oo + ol > b.size() or to + tl > b.size():
			break
		# (plural forms are split by NUL bytes: split the bytes, not the text)
		var ids := _split_nul(b.slice(oo, oo + ol))
		var forms := _split_nul(b.slice(to, to + tl))
		var e := _blank()
		var orig: String = ids[0]
		var k := orig.find("\u0004")
		if k >= 0:
			e.ctx = orig.substr(0, k)
			orig = orig.substr(k + 1)
		e.id = orig
		e.id_pl = ids[1] if ids.size() > 1 else ""
		e.has_id = true
		e.strs = forms
		if e.id == "" and e.ctx == "":
			for hl in str(forms[0]).split("\n"):
				var c_ := hl.find(":")
				if c_ > 0:
					header[hl.substr(0, c_).strip_edges()] = hl.substr(c_ + 1).strip_edges()
			continue
		out.append(e)
	return {"header": header, "entries": out}


static func _split_nul(bytes: PackedByteArray) -> Array:
	var out: Array = []
	var start := 0
	for j in bytes.size() + 1:
		if j == bytes.size() or bytes[j] == 0:
			out.append(bytes.slice(start, j).get_string_from_utf8())
			start = j + 1
	return out


static func parse_po(text: String) -> Dictionary:
	var entries: Array = []
	var cur := _blank()
	var field := ""
	var idx := 0
	var lines := text.split("\n")
	for raw in lines:
		var ln: String = raw.strip_edges()
		if ln == "":
			if cur.has_id:
				entries.append(cur)
			cur = _blank()
			field = ""
			continue
		if ln.begins_with("#"):
			if cur.has_id and field != "":
				entries.append(cur)
				cur = _blank()
				field = ""
			if ln.begins_with("#."):
				cur.comment += ("\n" if cur.comment != "" else "") + ln.substr(2).strip_edges()
			elif ln.begins_with("#,"):
				cur.flags = ln.substr(2).strip_edges()
			elif ln.begins_with("#~"):
				cur.obsolete = true
			continue
		if ln.begins_with("msgctxt "):
			if cur.has_id:
				entries.append(cur)
				cur = _blank()
			field = "ctx"
			cur.ctx = _unq(ln.substr(8))
		elif ln.begins_with("msgid_plural "):
			field = "id_pl"
			cur.id_pl = _unq(ln.substr(13))
		elif ln.begins_with("msgid "):
			if cur.has_id:
				var keep_ctx: String = "" if field != "ctx" else cur.ctx
				entries.append(cur)
				cur = _blank()
				cur.ctx = keep_ctx
			field = "id"
			cur.id = _unq(ln.substr(6))
			cur.has_id = true
		elif ln.begins_with("msgstr["):
			var close := ln.find("]")
			idx = int(ln.substr(7, close - 7))
			while cur.strs.size() <= idx:
				cur.strs.append("")
			cur.strs[idx] = _unq(ln.substr(close + 1).strip_edges())
			field = "str"
		elif ln.begins_with("msgstr "):
			idx = 0
			cur.strs = [_unq(ln.substr(7))]
			field = "str"
		elif ln.begins_with("\""):
			var more := _unq(ln)
			match field:
				"ctx":
					cur.ctx += more
				"id":
					cur.id += more
				"id_pl":
					cur.id_pl += more
				"str":
					cur.strs[idx] += more
	if cur.has_id:
		entries.append(cur)
	var header := {}
	var out: Array = []
	for e in entries:
		if e.obsolete:
			continue
		if e.id == "" and e.ctx == "":
			for hl in (str(e.strs[0]) if not e.strs.is_empty() else "").split("\n"):
				var k := hl.find(":")
				if k > 0:
					header[hl.substr(0, k).strip_edges()] = hl.substr(k + 1).strip_edges()
			continue
		out.append(e)
	return {"header": header, "entries": out}


static func _blank() -> Dictionary:
	return {"ctx": "", "id": "", "id_pl": "", "strs": [], "comment": "", "flags": "", "has_id": false, "obsolete": false}


static func _unq(s: String) -> String:
	s = s.strip_edges()
	if s.length() >= 2 and s.begins_with("\"") and s.ends_with("\""):
		s = s.substr(1, s.length() - 2)
	if not s.contains("\\"):
		return s
	var out := ""
	var i := 0
	while i < s.length():
		var ch := s[i]
		if ch == "\\" and i + 1 < s.length():
			var nx := s[i + 1]
			match nx:
				"n":
					out += "\n"
				"t":
					out += "\t"
				"r":
					out += "\r"
				"\"":
					out += "\""
				"\\":
					out += "\\"
				_:
					out += nx
			i += 2
			continue
		out += ch
		i += 1
	return out


static func quote(s: String) -> String:
	var e := s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\t", "\\t").replace("\r", "")
	if not e.contains("\n") or e == "\n":
		return "\"" + e.replace("\n", "\\n") + "\""
	# multi-line: one line of the file per line of the text
	var parts := e.split("\n")
	var out := "\"\""
	for i in parts.size():
		var p: String = parts[i] + ("\\n" if i < parts.size() - 1 else "")
		if p != "":
			out += "\n\"" + p + "\""
	return out


## Writes a PO file. `entries`: [{ctx, id, id_pl, strs, comment}].
static func write_po(path: String, header: Dictionary, entries: Array) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var hs := ""
	for k in header:
		hs += "%s: %s\n" % [k, header[k]]
	f.store_string("msgid \"\"\nmsgstr %s\n" % quote(hs))
	for e in entries:
		var s := "\n"
		for cl in str(e.get("comment", "")).split("\n"):
			if cl != "":
				s += "#. " + cl + "\n"
		if str(e.get("flags", "")) != "":
			s += "#, " + str(e.flags) + "\n"
		if str(e.get("ctx", "")) != "":
			s += "msgctxt " + quote(str(e.ctx)) + "\n"
		s += "msgid " + quote(str(e.id)) + "\n"
		var strs: Array = e.get("strs", [])
		if str(e.get("id_pl", "")) != "":
			s += "msgid_plural " + quote(str(e.id_pl)) + "\n"
			for i in max(2, strs.size()):
				s += "msgstr[%d] %s\n" % [i, quote(str(strs[i]) if i < strs.size() else "")]
		else:
			s += "msgstr " + quote(str(strs[0]) if not strs.is_empty() else "") + "\n"
		f.store_string(s)
	f.close()
	return true


# ------------------------------------------------------------------ plural rules

## Which plural form a number takes in the language in use (from its
## Plural-Forms header: a C expression of n, as gettext has it).
static func _plural_index(count: int) -> int:
	if _rule == null:
		return 0 if count == 1 else 1
	return int(_eval(_rule, count))


static func _parse_rule(header: String):
	var i := header.find("plural=")
	if i < 0:
		return null
	var expr := header.substr(i + 7).strip_edges().trim_suffix(";")
	var toks: Array = []
	var re := RegEx.create_from_string("\\s*(\\d+|n|==|!=|<=|>=|&&|\\|\\||[-+*/%<>!?:()])")
	var pos := 0
	while pos < expr.length():
		var m := re.search(expr, pos)
		if m == null or m.get_start() != pos:
			if expr.substr(pos).strip_edges() == "":
				break
			return null
		toks.append(m.get_string(1))
		pos = m.get_end()
	var st := {"t": toks, "i": 0}
	var tree = _p_ternary(st)
	return tree


static func _peek(st: Dictionary) -> String:
	return st.t[st.i] if st.i < st.t.size() else ""


static func _p_ternary(st: Dictionary):
	var c_ = _p_bin(st, 0)
	if _peek(st) == "?":
		st.i += 1
		var a = _p_ternary(st)
		if _peek(st) == ":":
			st.i += 1
		var b = _p_ternary(st)
		return ["?", c_, a, b]
	return c_


const _PREC := [["||"], ["&&"], ["==", "!="], ["<", ">", "<=", ">="], ["+", "-"], ["*", "/", "%"]]


static func _p_bin(st: Dictionary, lvl: int):
	if lvl >= _PREC.size():
		return _p_unary(st)
	var left = _p_bin(st, lvl + 1)
	while _peek(st) in _PREC[lvl]:
		var op := _peek(st)
		st.i += 1
		left = [op, left, _p_bin(st, lvl + 1)]
	return left


static func _p_unary(st: Dictionary):
	var tk := _peek(st)
	st.i += 1
	if tk == "!":
		return ["!", _p_unary(st)]
	if tk == "(":
		var e = _p_ternary(st)
		st.i += 1   # )
		return e
	if tk == "n":
		return "n"
	return int(tk)


static func _eval(e, n_: int) -> int:
	if typeof(e) == TYPE_INT:
		return e
	if typeof(e) == TYPE_STRING:
		return n_
	var op: String = e[0]
	match op:
		"?":
			return _eval(e[2], n_) if _eval(e[1], n_) != 0 else _eval(e[3], n_)
		"!":
			return 1 if _eval(e[1], n_) == 0 else 0
		"||":
			return 1 if _eval(e[1], n_) != 0 or _eval(e[2], n_) != 0 else 0
		"&&":
			return 1 if _eval(e[1], n_) != 0 and _eval(e[2], n_) != 0 else 0
	var a := _eval(e[1], n_)
	var b := _eval(e[2], n_)
	match op:
		"==":
			return 1 if a == b else 0
		"!=":
			return 1 if a != b else 0
		"<":
			return 1 if a < b else 0
		">":
			return 1 if a > b else 0
		"<=":
			return 1 if a <= b else 0
		">=":
			return 1 if a >= b else 0
		"+":
			return a + b
		"-":
			return a - b
		"*":
			return a * b
		"/":
			return a / b if b != 0 else 0
		"%":
			return a % b if b != 0 else 0
	return 0
