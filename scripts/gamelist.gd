class_name PGamelist
extends RefCounted
## gamelist.xml reading and surgical writing.
##
## Writing never re-serializes the whole file from memory: it re-reads the file
## from disk, patches only the tags of the one game being changed, and replaces
## the file atomically. That way a device that has been running for a while
## cannot overwrite edits another device synced in the meantime.

const _BOOL_TAGS := ["favorite", "hidden", "completed", "broken", "kidgame"]


## Picturesque keeps its own per-system settings in a root-level element next to
## <gameList>, the same way ES-DE stores <alternativeEmulator>:
##   <picturesque>
##       <sort>releasedate</sort>
##       <order>descending</order>
##   </picturesque>
## ES-DE ignores it when reading and keeps it when it rewrites the file.
const SETTINGS_TAG := "picturesque"

## Parse a gamelist file.
## Returns {"games": Array[PGame], "alt_emulator": String, "settings": Dictionary}.
## Safe to call from a worker thread.
static func parse(file_path: String, system: PSystem) -> Dictionary:
	var games: Array[PGame] = []
	var alt := ""
	var settings := {}
	var xml := XMLParser.new()
	if xml.open(file_path) != OK:
		return {"games": games, "alt_emulator": alt, "settings": settings}
	var game: PGame = null
	var tag := ""
	var text := ""
	var in_alt := false
	var in_settings := false
	while xml.read() == OK:
		match xml.get_node_type():
			XMLParser.NODE_ELEMENT:
				var n := xml.get_node_name()
				if n == "game" or n == "folder":
					game = PGame.new()
					game.system = system
					game.is_folder = n == "folder"
					tag = ""
				elif n == "alternativeEmulator":
					in_alt = true
				elif n == SETTINGS_TAG:
					in_settings = true
				elif game != null or in_alt or in_settings:
					tag = n
					text = ""
					if xml.is_empty():
						tag = ""
			XMLParser.NODE_TEXT, XMLParser.NODE_CDATA:
				if tag != "":
					text += xml.get_node_data()
			XMLParser.NODE_ELEMENT_END:
				var n := xml.get_node_name()
				if (n == "game" or n == "folder") and game != null:
					if game.path != "":
						games.append(game)
					game = null
				elif n == "alternativeEmulator":
					in_alt = false
				elif n == SETTINGS_TAG:
					in_settings = false
				elif n == tag:
					var v := unescape(text.strip_edges())
					if in_settings and game == null:
						settings[tag] = v
					elif in_alt and game == null:
						if tag == "label":
							alt = v
					elif game != null:
						_assign(game, tag, v)
					tag = ""
	return {"games": games, "alt_emulator": alt, "settings": settings}


static func _assign(g: PGame, tag: String, v: String) -> void:
	match tag:
		"path": g.path = v
		"name": g.name = v
		"sortname": g.sortname = v
		"desc": g.desc = v
		"rating": g.rating = v.to_float()
		"releasedate": g.releasedate = v
		"developer": g.developer = v
		"publisher": g.publisher = v
		"genre": g.genre = v
		"players": g.players = v
		"favorite": g.favorite = v == "true"
		"hidden": g.hidden = v == "true"
		"completed": g.completed = v == "true"
		"broken": g.broken = v == "true"
		"kidgame": g.kidgame = v == "true"
		"lastplayed": g.lastplayed = v
		"playcount": g.playcount = v.to_int()
		"playtime": g.playtime = v.to_int()
		"altemulator": g.altemulator = v
		"hidemetadata": g.hidemetadata = v == "true"
		"nogamecount": g.nogamecount = v == "true"


static func unescape(s: String) -> String:
	if s.find("&") == -1:
		return s
	return s.xml_unescape()


static func escape(s: String) -> String:
	return s.xml_escape(false)


## Update (or add) tags for one game. `fields` maps tag -> value; a value of
## null or false removes the tag. Returns OK or an error code.
static func update_game(file_path: String, rel_path: String, fields: Dictionary) -> Error:
	return patch_game(file_path, rel_path, fields)["error"]


## Patch one game against the file as it is on disk right now:
##   fields : tag -> value written as-is (null / false removes the tag)
##   add    : tag -> number added to the value currently in the file
##   latest : tag -> value written only if it is later than the file's value
## Returns {"error": Error, "values": {tag: final value as String}} so callers
## can update their in-memory copy with what was actually written.
static func patch_game(file_path: String, rel_path: String, fields: Dictionary, add := {}, latest := {}) -> Dictionary:
	var text := _read_or_new(file_path)
	var nl := _newline(text)
	var block := _find_game_block(text, rel_path)
	if block.is_empty():
		var close := text.rfind("</gameList>")
		if close == -1:
			return {"error": ERR_PARSE_ERROR, "values": {}}
		var entry := "\t<game>" + nl + "\t\t<path>./" + escape(rel_path) + "</path>" + nl + "\t</game>" + nl
		text = text.substr(0, close) + entry + text.substr(close)
		block = _find_game_block(text, rel_path)
		if block.is_empty():
			return {"error": ERR_BUG, "values": {}}

	var start: int = block["start"]
	var end: int = block["end"]  # index just after </game>
	var body := text.substr(start, end - start)
	var values := {}
	for tag: String in fields:
		body = _set_tag(body, tag, fields[tag], nl)
		values[tag] = "" if fields[tag] == null else str(fields[tag])
	for tag: String in add:
		var cur := _get_tag(body, tag)
		var total: Variant = (cur.to_float() + float(add[tag])) if (add[tag] is float) else (cur.to_int() + int(add[tag]))
		body = _set_tag(body, tag, total, nl)
		values[tag] = str(total)
	for tag: String in latest:
		var cur := _get_tag(body, tag)
		var want := str(latest[tag])
		if want > cur:
			body = _set_tag(body, tag, want, nl)
			cur = want
		values[tag] = cur
	text = text.substr(0, start) + body + text.substr(end)
	return {"error": _atomic_write(file_path, text), "values": values}


## Replace (or add) the root-level <picturesque> settings block.
static func write_settings(file_path: String, settings: Dictionary) -> Error:
	var text := _read_or_new(file_path)
	var nl := _newline(text)
	var open := "<" + SETTINGS_TAG + ">"
	var close := "</" + SETTINGS_TAG + ">"
	var i := text.find(open)
	if i != -1:
		var j := text.find(close, i)
		if j == -1:
			return ERR_PARSE_ERROR
		text = text.substr(0, i) + text.substr(_skip_newline(text, j + close.length()))
	var block := open + nl
	for k: String in settings:
		block += "\t<%s>%s</%s>%s" % [k, escape(str(settings[k])), k, nl]
	block += close + nl
	var root := text.find("<gameList")
	if root == -1:
		return ERR_PARSE_ERROR
	# Right before <gameList> (so after <alternativeEmulator> when that exists).
	text = text.substr(0, root) + block + text.substr(root)
	return _atomic_write(file_path, text)


static func _read_or_new(file_path: String) -> String:
	var text := ""
	if FileAccess.file_exists(file_path):
		text = FileAccess.get_file_as_string(file_path)
	if text == "":
		text = "<?xml version=\"1.0\"?>\n<gameList>\n</gameList>\n"
	return text


static func _newline(text: String) -> String:
	return "\r\n" if text.find("\r\n") != -1 else "\n"


## Current text of <tag> inside a game block ("" when missing or empty).
static func _get_tag(body: String, tag: String) -> String:
	var open := "<" + tag + ">"
	var i := body.find(open)
	if i == -1:
		return ""
	var j := body.find("</" + tag + ">", i)
	if j == -1:
		return ""
	return unescape(body.substr(i + open.length(), j - i - open.length()).strip_edges())


static func _find_game_block(text: String, rel_path: String) -> Dictionary:
	# Accept "./x", "x" and escaped forms.
	var wanted := [rel_path, "./" + rel_path]
	var from := 0
	while true:
		var p := text.find("<path>", from)
		if p == -1:
			return {}
		var q := text.find("</path>", p)
		if q == -1:
			return {}
		var val := unescape(text.substr(p + 6, q - p - 6).strip_edges()).replace("\\", "/")
		if val in wanted:
			var s1 := text.rfind("<game", p)
			var s2 := text.rfind("<folder", p)
			var start := maxi(s1, s2)
			var close_tag := "</game>" if start == s1 else "</folder>"
			var e := text.find(close_tag, q)
			if start == -1 or e == -1:
				return {}
			return {"start": start, "end": e + close_tag.length()}
		from = q
	return {}


static func _set_tag(body: String, tag: String, value: Variant, nl: String) -> String:
	var remove: bool = value == null or (value is bool and value == false)
	var v := ""
	if not remove:
		v = "true" if value is bool else escape(str(value))
	var open := "<" + tag + ">"
	var close := "</" + tag + ">"
	var i := body.find(open)
	var self_closing := "<" + tag + " />"
	if i == -1 and body.find(self_closing) != -1:
		i = body.find(self_closing)
		var line_start := body.rfind("\n", i) + 1
		var line_end := i + self_closing.length()
		if remove:
			return body.substr(0, line_start) + body.substr(_skip_newline(body, line_end))
		return body.substr(0, i) + open + v + close + body.substr(line_end)
	if i != -1:
		var j := body.find(close, i)
		if j == -1:
			return body
		if remove:
			var line_start := body.rfind("\n", i) + 1
			return body.substr(0, line_start) + body.substr(_skip_newline(body, j + close.length()))
		return body.substr(0, i + open.length()) + v + body.substr(j)
	if remove:
		return body
	# Insert before the closing tag, using the indentation of the <path> line.
	var end_tag := body.rfind("</")
	var indent := "\t\t"
	var pl := body.find("<path>")
	if pl != -1:
		var ls := body.rfind("\n", pl) + 1
		indent = body.substr(ls, pl - ls)
	var line_start := body.rfind("\n", end_tag) + 1
	return body.substr(0, line_start) + indent + open + v + close + nl + body.substr(line_start)


static func _skip_newline(s: String, i: int) -> int:
	if i < s.length() and s[i] == "\r":
		i += 1
	if i < s.length() and s[i] == "\n":
		i += 1
	return i


static func _atomic_write(file_path: String, text: String) -> Error:
	var tmp := file_path + ".picturesque.tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	var err := DirAccess.rename_absolute(tmp, file_path)
	if err != OK:
		# Some filesystems refuse rename-over; fall back to a direct write.
		DirAccess.remove_absolute(tmp)
		f = FileAccess.open(file_path, FileAccess.WRITE)
		if f == null:
			return FileAccess.get_open_error()
		f.store_string(text)
		f.close()
	return OK
