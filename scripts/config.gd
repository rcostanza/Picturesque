class_name PConfig
extends RefCounted
## Loads picturesque.cfg (INI-style, Godot ConfigFile syntax) with defaults.
##
## Lookup order for the config file:
##   1. --config=<path> command line argument
##   2. PICTURESQUE_CONFIG environment variable
##   3. picturesque.cfg next to the executable / AppImage (portable mode) / project folder in the editor
##   4. Android: /sdcard/Picturesque/picturesque.cfg
##   5. Linux: $XDG_DATA_HOME/picturesque/picturesque.cfg (default ~/.local/share/picturesque/)
##   6. user://picturesque.cfg
##
## Value precedence: picturesque.cfg > ES-DE's es_settings.xml (inherited) > DEFAULTS.

static var DEFAULTS := {
	"paths": {
		# ES-DE data folder (the one with gamelists/, custom_systems/, settings/).
		# When set, roms/media/gamelists default to what ES-DE itself uses.
		"esde_home": "",
		# ES-DE application folder (the one with resources/). Used to read the
		# stock es_systems.xml / es_find_rules.xml for launching games.
		"esde_app": "",
		"roms": "",
		"gamelists": "",
		"media": "",
		# Theme folder used for fonts, wallpaper, system icons and logos.
		# Inherited from ES-DE (its selected theme); relative [theme] paths start here.
		"theme_dir": "",
	},
	"general": {
		"fullscreen": true,
		"startup_view": "last",  # last | systems | gamelist
		"startup_system": "",  # system id opened when startup_view = gamelist
		# manufacturer_year | manufacturer_hwtype_year | hwtype_year | year (ES-DE sorting
		# files, when esde_app is set) | name | none
		"system_sort": "manufacturer_year",
		"favorites_first": true,
		"favorites_star": true,
		"show_hidden": false,
		"scan_roms": false,  # also list ROM files that have no gamelist entry
		"sort": "name",  # default game sort: name | releasedate | playtime | lastplayed | genre
		"sort_order": "ascending",  # ascending | descending
		"collections": PackedStringArray(["allgames", "favorites", "lastplayed"]),
		"lastplayed_limit": 50,
		"poll_seconds": 2.0,
		"button_layout": "xbox",  # xbox | nintendo (swaps accept/back)
		"sounds": true,  # inherited from ES-DE NavigationSounds
		"sound_volume": 100,  # percent; inherited from ES-DE SoundVolumeNavigation
	},
	"theme": {
		"aspect": "auto",  # auto | 16:9 | 16:10 | 4:3 | 3:2 | 21:9 | 1:1
		# Canvas color scheme (inherited from ES-DE): picks wallpaper + icon style
		"color_scheme": "dark-capsule",
		# Empty = auto-detect inside theme_dir. Relative paths are relative to theme_dir.
		"font_regular": "",
		"font_bold": "",
		"ui_scale": 100,  # percent: text and the components around it
		"show_button_guide": true,  # the button prompts along the bottom
		"taco_mode": 0,  # portrait: percent of the screen bottom kept black (GameSir Taco-style controllers); 0 = off
		"overscan": 0,  # percent of the screen kept empty on each edge (CRT TVs); 0 = off
		#"background": Color("121212"),
		"background": Color("000000"),
		"wallpaper": "",
		"wallpaper_opacity": 1.0,
		"system_icons": "",  # folder with <id>.webp/png/jpg capsule images
		"system_logos": "",  # folder with <id>.svg/png logos for the gamelist view
		"grid_columns": -1,  # -1 = automatic, from the physical screen size
		"tile_radius": 0.035,
		"text": Color("cccccc"),
		"text_dim": Color("999999"),
		"selector": Color("ffffff"),
		"list_text": Color("777777"),
		"list_selected_text": Color("ffffff"),
		"list_selector": Color("777777"),
		"panel": Color(0.11, 0.11, 0.11, 0.92),
		"pill": Color(0.16, 0.16, 0.16, 0.85),
		"metadata": Color("bbbbbb"),
		"logo_tint": Color("cccccc"),
		"gamelist_media": PackedStringArray(["miximage", "cover", "screenshot"]),
		"flipped": false,  # list on the left, details on the right
		"show_description": false,
		"show_rating": false,
		# Folder with the navigation .wav files; empty = <theme_dir>/_inc/sounds
		"sounds": "",
	},
	# Sub-folder names tried (in order) for each media type inside media/<system>/
	"media_types": {
		"miximage": PackedStringArray(["miximages", "mixrbv2", "mix"]),
		"cover": PackedStringArray(["covers", "box2dfront", "boxart", "box-front"]),
		"screenshot": PackedStringArray(["screenshots", "snap", "snaps", "screenshot"]),
		"titlescreen": PackedStringArray(["titlescreens", "title"]),
		"marquee": PackedStringArray(["marquees", "wheel", "logos"]),
		"fanart": PackedStringArray(["fanart", "background"]),
		"physicalmedia": PackedStringArray(["physicalmedia", "support"]),
		"video": PackedStringArray(["videos", "video"]),
	},
}

var file := ConfigFile.new()
var path := ""
var loaded := false
var _inherited := {}  # "section/key" -> value taken from ES-DE


func load_config() -> void:
	path = _find_config_path()
	if path != "" and FileAccess.file_exists(path):
		var err := file.load(path)
		loaded = err == OK
		if not loaded:
			push_error("Picturesque: failed to parse %s (error %d)" % [path, err])
	if loaded:
		print("Picturesque: config %s" % path)
	else:
		print("Picturesque: no config file found (would use %s); using defaults" % path)
	_apply_esde_defaults()


func get_value(section: String, key: String) -> Variant:
	var def: Variant = DEFAULTS.get(section, {}).get(key)
	var v: Variant = file.get_value(section, key, _inherited.get(section + "/" + key, def))
	# Be forgiving: allow colors as "#rrggbb" strings and lists as arrays.
	if def is Color and v is String:
		return Color.from_string(v, def)
	if def is PackedStringArray and v is Array:
		return PackedStringArray(v)
	if def is PackedStringArray and v is String:
		return PackedStringArray(v.split(",", false))
	return v


func is_inherited(section: String, key: String) -> bool:
	return not file.has_section_key(section, key) and _inherited.has(section + "/" + key)


func section_dict(section: String) -> Dictionary:
	var out := {}
	if file.has_section(section):
		for k in file.get_section_keys(section):
			out[k] = file.get_value(section, k)
	return out


func set_value(section: String, key: String, value: Variant) -> void:
	file.set_value(section, key, value)


func save() -> void:
	if path != "":
		file.save(path)


## Write some values into picturesque.cfg without disturbing the rest of the
## file: comments, ordering and other keys are kept. An existing `key=` line in
## the section is replaced; a commented-out `;key=` line is replaced in place;
## otherwise the key is added at the end of the section (created if missing).
## values: {"section/key": value}. Returns false when the file can't be written.
func save_keys(values: Dictionary) -> bool:
	if path == "":
		return false
	var lines := PackedStringArray()
	if FileAccess.file_exists(path):
		var text := FileAccess.get_file_as_string(path)
		if text == "" and FileAccess.get_open_error() != OK:
			return false
		lines = text.replace("\r\n", "\n").split("\n")
		if lines.size() > 0 and lines[lines.size() - 1] == "":
			lines.remove_at(lines.size() - 1)
	for sk: String in values:
		var section := sk.get_slice("/", 0)
		var key := sk.get_slice("/", 1)
		var value: Variant = values[sk]
		file.set_value(section, key, value)
		_set_line(lines, section, key, "%s=%s" % [key, var_to_str(value)])
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("\n".join(lines) + "\n")
	f.close()
	loaded = true
	return true


static func _set_line(lines: PackedStringArray, section: String, key: String, entry: String) -> void:
	var start := -1  # index of the [section] header
	var end := lines.size()  # first line after the section
	for i in lines.size():
		var t := lines[i].strip_edges()
		if t.begins_with("[") and t.ends_with("]"):
			if start != -1:
				end = i
				break
			if t == "[" + section + "]":
				start = i
	if start == -1:
		if lines.size() > 0 and lines[lines.size() - 1].strip_edges() != "":
			lines.append("")
		lines.append("[" + section + "]")
		lines.append(entry)
		return
	var commented := -1
	for i in range(start + 1, end):
		var t := lines[i].strip_edges()
		if t.begins_with(key + "=") or t.begins_with(key + " ="):
			lines[i] = entry
			return
		var u := t.trim_prefix(";").trim_prefix("#").strip_edges()
		if commented == -1 and u != t and (u.begins_with(key + "=") or u.begins_with(key + " =")):
			commented = i
	if commented != -1:
		lines[commented] = entry
		return
	# After the section's last non-blank line, so it stays above the blank
	# line / comments that lead into the next section.
	var at := end
	while at > start + 1 and lines[at - 1].strip_edges() == "":
		at -= 1
	lines.insert(at, entry)


static func app_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://")
	# Inside an AppImage the binary lives in a read-only /tmp mount; "next to the
	# executable" means next to the .AppImage file itself.
	var appimage := OS.get_environment("APPIMAGE")
	if appimage != "":
		return appimage.get_base_dir()
	return OS.get_executable_path().get_base_dir()


## What "~" means in paths: $HOME (%USERPROFILE% on Windows); on Android, which
## has no HOME for apps, the shared storage root (where ES-DE/ and ROMs/ live).
static func home_dir() -> String:
	if OS.get_name() == "Android":
		return "/storage/emulated/0"
	var h := OS.get_environment("HOME")
	if h == "":
		h = OS.get_environment("USERPROFILE")
	return h.replace("\\", "/").trim_suffix("/")


static func expand(p: String) -> String:
	if p == "":
		return p
	p = p.replace("\\", "/")
	if p == "~" or p.begins_with("~/"):
		p = home_dir() + p.substr(1)
	if p.begins_with("./") or p.begins_with("../"):
		p = app_dir().path_join(p).simplify_path()
	return p


func _find_config_path() -> String:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--config="):
			return arg.substr(9)
	var env := OS.get_environment("PICTURESQUE_CONFIG")
	if env != "":
		return env
	var candidates: Array[String] = []
	if OS.get_name() == "Android":
		candidates.append("/sdcard/Picturesque/picturesque.cfg")
	else:
		candidates.append(app_dir().path_join("picturesque.cfg"))
	if OS.get_name() == "Linux":
		var data_home := OS.get_environment("XDG_DATA_HOME")
		if data_home == "":
			data_home = home_dir().path_join(".local/share")
		candidates.append(data_home.path_join("picturesque/picturesque.cfg"))
	candidates.append(ProjectSettings.globalize_path("user://picturesque.cfg"))
	for c in candidates:
		if FileAccess.file_exists(c):
			return c
	return candidates[0]


## Inherit paths and behaviour from ES-DE's own settings (picturesque.cfg wins).
func _apply_esde_defaults() -> void:
	var home := expand(get_value("paths", "esde_home"))
	if home == "":
		# ES-DE's default data folders.
		var cands := ["/storage/emulated/0/ES-DE"] if OS.get_name() == "Android" else [expand("~/ES-DE")]
		for c: String in cands:
			if FileAccess.file_exists(c.path_join("settings/es_settings.xml")):
				home = c
				_inherit("paths", "esde_home", c)
				break
	if home == "":
		return
	var es := _read_esde_settings(home.path_join("settings/es_settings.xml"))
	_inherit("paths", "gamelists", home.path_join("gamelists"))
	if es.has("ROMDirectory") and es["ROMDirectory"] != "":
		_inherit("paths", "roms", es["ROMDirectory"])
	else:
		_inherit("paths", "roms", _guess_rom_dir(home, str(es.get("MediaDirectory", ""))))
	var m: String = es.get("MediaDirectory", "")
	_inherit("paths", "media", m if m != "" else home.path_join("downloaded_media"))
	_inherit_theme_dir(home, es)
	if es.has("ThemeColorScheme") and es["ThemeColorScheme"] != "":
		_inherit("theme", "color_scheme", es["ThemeColorScheme"])
	if es.has("NavigationSounds"):
		_inherit("general", "sounds", es["NavigationSounds"] == "true")
	if es.has("SoundVolumeNavigation"):
		_inherit("general", "sound_volume", int(es["SoundVolumeNavigation"]))
	if es.has("FavoritesFirst"):
		_inherit("general", "favorites_first", es["FavoritesFirst"] == "true")
	if es.has("FavoritesStar"):
		_inherit("general", "favorites_star", es["FavoritesStar"] == "true")
	if es.has("ShowHiddenGames"):
		_inherit("general", "show_hidden", es["ShowHiddenGames"] == "true")
	if es.has("ParseGamelistOnly"):
		_inherit("general", "scan_roms", es["ParseGamelistOnly"] != "true")
	if es.has("SystemsSorting"):
		_inherit("general", "system_sort", es["SystemsSorting"])
	if es.has("CollectionSystemsAuto"):
		var map := {"all": "allgames", "favorites": "favorites", "recent": "lastplayed"}
		var cols := PackedStringArray()
		for c in es["CollectionSystemsAuto"].split(",", false):
			if map.has(c.strip_edges()):
				cols.append(map[c.strip_edges()])
		_inherit("general", "collections", cols)
	if es.has("DefaultSortOrder"):
		# e.g. "name, ascending", "release date, descending"
		var parts: PackedStringArray = es["DefaultSortOrder"].split(",")
		var field := parts[0].strip_edges().to_lower()
		var fmap := {"name": "name", "release date": "releasedate", "genre": "genre",
				"play time": "playtime", "last played": "lastplayed"}
		if fmap.has(field):
			_inherit("general", "sort", fmap[field])
			if parts.size() > 1:
				var order := parts[1].strip_edges().to_lower()
				# ES-DE's "last played, ascending" puts the most recent game first;
				# here descending means most recent first, so flip it.
				if field == "last played":
					order = "descending" if order == "ascending" else "ascending"
				_inherit("general", "sort_order", order)
	if es.has("StartupView") and es.has("StartupSystem") and es["StartupSystem"] != "":
		var sys: String = es["StartupSystem"]
		var smap := {"all": "auto-allgames", "favorites": "auto-favorites", "recent": "auto-lastplayed"}
		_inherit("general", "startup_system", smap.get(sys, sys))
		_inherit("general", "startup_view", "gamelist" if es["StartupView"] == "gamelist" else "systems")


## ES-DE's selected theme folder: UserThemeDirectory or <esde_home>/themes, then
## the copy inside ES-DE's Android app folder (often unreadable for other apps
## on Android 11+), then themes bundled with the ES-DE program folder.
func _inherit_theme_dir(home: String, es: Dictionary) -> void:
	var name: String = es.get("Theme", "canvas-es-de")
	var dirs: Array[String] = []
	var user_dir := expand(str(es.get("UserThemeDirectory", "")))
	if user_dir != "":
		dirs.append(user_dir)
	dirs.append(home.path_join("themes"))
	if OS.get_name() == "Android":
		dirs.append("/storage/emulated/0/Android/data/org.es_de.frontend/files/themes")
	var app := expand(get_value("paths", "esde_app"))
	if app != "":
		dirs.append(app.path_join("themes"))
	for d in dirs:
		if DirAccess.dir_exists_absolute(d.path_join(name)):
			_inherit("paths", "theme_dir", d.path_join(name))
			return


## ES-DE's Android app keeps ROMDirectory in its private storage, so it is often
## missing from es_settings.xml. Probe where it is likely to be instead of
## assuming ES-DE's default.
func _guess_rom_dir(home: String, media_dir: String) -> String:
	var android := OS.get_name() == "Android"
	var root := "/storage/emulated/0" if android else home_dir()
	var cands: Array[String] = []
	# An explicitly moved media folder usually sits next to the ROMs,
	# e.g. Emulation/Media + Emulation/Roms.
	media_dir = expand(media_dir)
	if media_dir != "" and not media_dir.begins_with(home):
		var parent := media_dir.get_base_dir()
		for n in ["Roms", "ROMs", "roms"]:
			cands.append(parent.path_join(n))
	cands.append(root.path_join("ROMs"))  # ES-DE's default
	for n in ["Emulation/Roms", "Emulation/ROMs", "Emulation/roms", "roms"]:
		cands.append(root.path_join(n))
	for c in cands:
		if DirAccess.dir_exists_absolute(c):
			return c
	return root.path_join("ROMs")


func _inherit(section: String, key: String, value: Variant) -> void:
	_inherited[section + "/" + key] = value


static func _read_esde_settings(p: String) -> Dictionary:
	var out := {}
	var xml := XMLParser.new()
	if xml.open(p) != OK:
		return out
	while xml.read() == OK:
		if xml.get_node_type() == XMLParser.NODE_ELEMENT and xml.has_attribute("name") and xml.has_attribute("value"):
			out[xml.get_named_attribute_value("name")] = xml.get_named_attribute_value("value")
	return out
