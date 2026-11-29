class_name PPlatforms
extends RefCounted
## Platform registry + folder-name resolution.
##
## Every platform has a canonical id (ES-DE system name). Folders for ROMs,
## gamelists and media may use any alias, independently of each other, e.g.
## roms/Genesis, gamelists/megadrive, media/Sega - Mega Drive - Genesis.

const KINDS := ["roms", "gamelists", "media"]

var by_id: Dictionary = {}  # id -> info Dictionary
var _alias_index: Dictionary = {}  # normalized alias -> id
var _overrides: Dictionary = {}  # kind -> {id -> folder name}


func load_registry(config: PConfig) -> void:
	var f := FileAccess.open("res://data/platforms.json", FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	for p: Dictionary in data["platforms"]:
		_add(p)
	# User-defined platforms / extra aliases:
	#   [aliases]  megadrive = ["Genesis", "MD"]
	#   [platform.mycustom]  name="My System"  maker="Me"  year=2020
	for id in config.section_dict("aliases"):
		var extra: Variant = config.file.get_value("aliases", id)
		var list: Array = extra if extra is Array else str(extra).split(",", false)
		if not by_id.has(id):
			_add({"id": id, "name": id, "maker": "~Custom", "year": 0})
		for a in list:
			by_id[id]["aliases"].append(str(a).strip_edges())
			_alias_index[normalize(str(a))] = id
	for section in config.file.get_sections():
		if section.begins_with("platform."):
			var id := section.substr(9)
			var info := config.section_dict(section)
			info["id"] = id
			if by_id.has(id):
				by_id[id].merge(info, true)
			else:
				_add(info)
	# Explicit folder names per kind: [roms_folders] megadrive = "Genesis"
	for kind in KINDS:
		_overrides[kind] = config.section_dict(kind + "_folders")


func _add(p: Dictionary) -> void:
	var info := p.duplicate(true)
	info["aliases"] = Array(info.get("aliases", []))
	info["same_as"] = Array(info.get("same_as", []))
	info["name"] = str(info.get("name", info["id"]))
	info["maker"] = str(info.get("maker", "~Custom"))
	info["year"] = int(info.get("year", 0))
	info["metadata"] = bool(info.get("metadata", true))
	by_id[info["id"]] = info
	_alias_index[normalize(info["id"])] = info["id"]
	for a in info["aliases"]:
		var n := normalize(a)
		if not _alias_index.has(n):
			_alias_index[n] = info["id"]


static func normalize(s: String) -> String:
	var out := ""
	for c in s.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
	return out


## Map a folder name to a platform id. Exact ids win over aliases.
func resolve(folder_name: String) -> String:
	if by_id.has(folder_name):
		return folder_name
	return _alias_index.get(normalize(folder_name), "")


func info(id: String) -> Dictionary:
	if by_id.has(id):
		return by_id[id]
	return {"id": id, "name": id, "maker": "~Custom", "year": 0, "aliases": [], "same_as": [], "metadata": true}


## Find the folder for platform `id` among `dir_names` (the sub-folders of a root).
## Returns "" when none match.
func find_folder(kind: String, id: String, dir_names: PackedStringArray) -> String:
	var ov: Dictionary = _overrides.get(kind, {})
	if ov.has(id):
		var want := str(ov[id])
		for d in dir_names:
			if d == want or d.to_lower() == want.to_lower():
				return d
		return want  # explicit override: trust it even if not listed (e.g. Android SAF quirks)
	var norm := {}
	for d in dir_names:
		norm[normalize(d)] = d
	var inf := info(id)
	var candidates: Array = [id] + inf["aliases"]
	for sib in inf["same_as"]:
		candidates.append(sib)
		candidates.append_array(info(sib)["aliases"])
	for c in candidates:
		var n := normalize(c)
		if norm.has(n):
			return norm[n]
	return ""


static func list_dirs(root: String) -> PackedStringArray:
	if root == "" or not DirAccess.dir_exists_absolute(root):
		return PackedStringArray()
	return DirAccess.get_directories_at(root)
