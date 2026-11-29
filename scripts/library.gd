class_name PLibrary
extends Node
## Discovers systems, parses gamelists on worker threads, builds collections
## and watches gamelist.xml files for changes made by other devices (Syncthing).

signal system_loaded(system: PSystem)
signal all_loaded
signal system_changed(system: PSystem)  ## re-parsed after an external change
signal collections_changed

var systems: Array[PSystem] = []  # real platforms, sorted
var collections: Array[PSystem] = []
var pending := 0

var _roms_root := ""
var _media_root := ""
var _gamelists_root := ""
var _rom_dirs := PackedStringArray()
var _media_dirs := PackedStringArray()
var _poll_timer: Timer
var _rescan_counter := 0
var _reloading := {}  # id -> true while a reload task runs
var _mutex := Mutex.new()
var _scan_unlisted := false  # list ROMs missing from gamelists (config or F9)


func setup() -> void:
	_roms_root = PConfig.expand(P.config.get_value("paths", "roms"))
	_media_root = PConfig.expand(P.config.get_value("paths", "media"))
	_gamelists_root = PConfig.expand(P.config.get_value("paths", "gamelists"))
	_scan_unlisted = bool(P.config.get_value("general", "scan_roms"))
	_poll_timer = Timer.new()
	_poll_timer.wait_time = maxf(0.5, float(P.config.get_value("general", "poll_seconds")))
	_poll_timer.timeout.connect(_poll)
	add_child(_poll_timer)


func start() -> void:
	_rom_dirs = PPlatforms.list_dirs(_roms_root)
	_media_dirs = PPlatforms.list_dirs(_media_root)
	var seen := {}
	for folder in PPlatforms.list_dirs(_gamelists_root):
		var gl := _gamelists_root.path_join(folder).path_join("gamelist.xml")
		if not FileAccess.file_exists(gl):
			continue
		var id := P.platforms.resolve(folder)
		if id == "" or seen.has(id):
			id = folder  # unknown name, or a second folder for the same platform
		seen[id] = true
		systems.append(_make_system(id, folder, gl))
	if _scan_unlisted:
		# Platforms that only exist as ROM folders (no gamelist yet).
		for folder in _rom_dirs:
			var id := P.platforms.resolve(folder)
			if id == "" or seen.has(id):
				continue
			seen[id] = true
			systems.append(_make_system(id, "", ""))
	_sort_systems()
	_build_empty_collections()
	pending = systems.size()
	if pending == 0:
		all_loaded.emit()
	for s in systems:
		WorkerThreadPool.add_task(_load_task.bind(s), false, "parse " + s.id)
	_poll_timer.start()


func _make_system(id: String, gl_folder: String, gl_path: String) -> PSystem:
	var s := PSystem.new()
	s.id = id
	s.info = P.platforms.info(id)
	s.gamelist_folder = gl_folder
	s.gamelist_path = gl_path
	var rf := P.platforms.find_folder("roms", id, _rom_dirs)
	if rf == "" and gl_folder != "":
		rf = gl_folder
	s.rom_dir = _roms_root.path_join(rf) if rf != "" else _roms_root.path_join(id)
	var mf := P.platforms.find_folder("media", id, _media_dirs)
	s.media_dir = _media_root.path_join(mf) if mf != "" else _media_root.path_join(gl_folder if gl_folder != "" else id)
	if gl_path == "":
		var gf := gl_folder if gl_folder != "" else id
		s.gamelist_path = _gamelists_root.path_join(gf).path_join("gamelist.xml")
	return s


# ---------------------------------------------------------------- loading

func _load_task(s: PSystem) -> void:
	var result := _parse_system(s)
	_finish_load.call_deferred(s, result)


## Runs on a worker thread.
func _parse_system(s: PSystem) -> Dictionary:
	var mtime := FileAccess.get_modified_time(s.gamelist_path) if FileAccess.file_exists(s.gamelist_path) else 0
	var games: Array[PGame] = []
	var parsed := {"games": games, "alt_emulator": "", "settings": {}}
	if mtime != 0:
		parsed = PGamelist.parse(s.gamelist_path, s)
		games = parsed["games"]
	if _scan_unlisted:
		_add_unlisted_roms(s, games)
	var settings: Dictionary = parsed["settings"]
	var show_hidden: bool = P.config.get_value("general", "show_hidden")
	var visible: Array[PGame] = []
	for g in games:
		if (show_hidden or not g.hidden) and not in_hidden_folder(g.rel_path()):
			visible.append(g)
	sort_games(visible, settings.get("sort", ""), settings.get("order", ""))
	return {"games": visible, "alt": parsed["alt_emulator"], "mtime": mtime,
		"sort": settings.get("sort", ""), "order": settings.get("order", "")}


const HIDDEN_FOLDERS := ["_hidden", ".hidden"]


## True when a ROM path (relative to the system folder) lies inside a folder
## named _hidden or .hidden at any depth. Such games are never listed, even
## with show_hidden on.
static func in_hidden_folder(rel: String) -> bool:
	var parts := rel.split("/", false)
	for i in parts.size() - 1:  # folders only, not the file itself
		if parts[i].to_lower() in HIDDEN_FOLDERS:
			return true
	return false


func _add_unlisted_roms(s: PSystem, games: Array[PGame]) -> void:
	var exts := P.launcher.extensions_for(s.id)
	if exts.is_empty() or not DirAccess.dir_exists_absolute(s.rom_dir):
		return
	var known := {}
	for g in games:
		known[g.rel_path()] = true
	var names := Array(DirAccess.get_files_at(s.rom_dir)) + Array(DirAccess.get_directories_at(s.rom_dir))
	for f: String in names:
		if known.has(f) or not exts.has("." + f.get_extension().to_lower()):
			continue
		var g := PGame.new()
		g.system = s
		g.path = "./" + f
		g.name = f.get_basename()
		games.append(g)


func _finish_load(s: PSystem, result: Dictionary) -> void:
	s.games = result["games"]
	s.alt_emulator = result["alt"]
	s.gamelist_mtime = result["mtime"]
	s.sort = result["sort"]
	s.sort_order = result["order"]
	var first := not s.loaded
	s.loaded = true
	_reloading.erase(s.id)
	if first:
		pending -= 1
		system_loaded.emit(s)
		if pending == 0:
			rebuild_collections()
			all_loaded.emit()
	else:
		s.cursor = mini(s.cursor, maxi(0, s.games.size() - 1))
		system_changed.emit(s)
		rebuild_collections()


const SORT_FIELDS := ["name", "releasedate", "playtime", "lastplayed", "genre"]


## Sort games in place. Empty field/order fall back to the configured default.
## Favorites stay on top when favorites_first is on (never when sorting by
## last played, or when allow_fav_first is false); ties fall back to name.
func sort_games(list: Array[PGame], field := "", order := "", allow_fav_first := true) -> void:
	if field == "":
		field = str(P.config.get_value("general", "sort"))
	if order == "":
		order = str(P.config.get_value("general", "sort_order"))
	var desc := order == "descending"
	var fav_first: bool = allow_fav_first and field != "lastplayed" \
			and P.config.get_value("general", "favorites_first")
	list.sort_custom(func(a: PGame, b: PGame) -> bool:
		if fav_first and a.favorite != b.favorite:
			return a.favorite
		var c := 0
		match field:
			"releasedate":
				# Unknown dates always go last.
				if (a.releasedate == "") != (b.releasedate == ""):
					return b.releasedate == ""
				c = _cmp(a.releasedate, b.releasedate)
			"playtime":
				c = signi(a.playtime - b.playtime)
			"lastplayed":
				# Never-played games always go last. ES-DE timestamps
				# (YYYYMMDDTHHMMSS) compare correctly as strings.
				if (a.lastplayed == "") != (b.lastplayed == ""):
					return b.lastplayed == ""
				c = _cmp(a.lastplayed, b.lastplayed)
			"genre":
				if (a.genre == "") != (b.genre == ""):
					return b.genre == ""
				c = a.genre.naturalnocasecmp_to(b.genre)
		if c == 0:
			c = a.sort_key().naturalnocasecmp_to(b.sort_key())
			if field != "name":
				return c < 0  # secondary order is always A-Z
		return c > 0 if desc else c < 0)


static func _cmp(a: String, b: String) -> int:
	return 0 if a == b else (-1 if a < b else 1)


## Change and persist a system's game sort. Real systems store it in their
## gamelist.xml (<picturesque> block); collections in state.cfg.
func set_sort(s: PSystem, field: String, order: String) -> void:
	s.sort = field
	s.sort_order = order
	if s.is_collection:
		P.state.set_value("sort", s.id, [field, order])
		P.save_state()
		rebuild_collections()
		return
	sort_games(s.games, field, order)
	if s.gamelist_path != "" and FileAccess.file_exists(s.gamelist_path):
		var err := PGamelist.write_settings(s.gamelist_path, {"sort": field, "order": order})
		if err != OK:
			push_warning("Picturesque: could not save sort to %s" % s.gamelist_path)
		s.gamelist_mtime = FileAccess.get_modified_time(s.gamelist_path)
	rebuild_collections()


func _sort_systems() -> void:
	var mode: String = P.config.get_value("general", "system_sort")
	if mode == "none":
		return
	# Prefer ES-DE's own sorting files so the order matches ES-DE exactly.
	var esde_app := PConfig.expand(P.config.get_value("paths", "esde_app"))
	var sort_file := esde_app.path_join("resources/sorting/%s/es_systems_sorting.xml" % mode)
	if esde_app == "" or not FileAccess.file_exists(sort_file):
		# Bundled copy (Android / Linux AppImage have no reachable resources folder).
		sort_file = "res://data/esde/sorting/%s/es_systems_sorting.xml" % mode
	if FileAccess.file_exists(sort_file):
		var names := _read_sort_names(sort_file)
		for s in systems:
			var key := s.id if names.has(s.id) else s.gamelist_folder
			s.sort_name = names.get(key, "~" + s.display_name())
		systems.sort_custom(func(a: PSystem, b: PSystem) -> bool:
			var c := a.sort_name.naturalnocasecmp_to(b.sort_name)
			if c != 0:
				return c < 0
			return a.display_name().naturalnocasecmp_to(b.display_name()) < 0)
		return
	systems.sort_custom(func(a: PSystem, b: PSystem) -> bool:
		var ai := a.info
		var bi := b.info
		match mode:
			"name":
				return a.display_name().naturalnocasecmp_to(b.display_name()) < 0
			"year":
				if ai["year"] != bi["year"]:
					return ai["year"] < bi["year"]
			_:
				if ai["maker"] != bi["maker"]:
					return str(ai["maker"]).naturalnocasecmp_to(bi["maker"]) < 0
				if ai["year"] != bi["year"]:
					return ai["year"] < bi["year"]
		return a.display_name().naturalnocasecmp_to(b.display_name()) < 0)


static func _read_sort_names(path: String) -> Dictionary:
	var out := {}
	var xml := XMLParser.new()
	if xml.open(path) != OK:
		return out
	var name := ""
	var tag := ""
	while xml.read() == OK:
		match xml.get_node_type():
			XMLParser.NODE_ELEMENT:
				tag = xml.get_node_name()
			XMLParser.NODE_TEXT:
				if tag == "name":
					name = xml.get_node_data().strip_edges()
				elif tag == "systemsortname" and name != "":
					out[name] = xml.get_node_data().strip_edges()
			XMLParser.NODE_ELEMENT_END:
				tag = ""
	return out


# ------------------------------------------------------------ collections

const _COLLECTION_NAMES := {
	"allgames": "All Games",
	"favorites": "Favorites",
	"lastplayed": "Last Played",
}


func _build_empty_collections() -> void:
	for key in P.config.get_value("general", "collections"):
		if not _COLLECTION_NAMES.has(key):
			continue
		var c := PSystem.new()
		c.id = "auto-" + key
		c.info = {"id": c.id, "name": _COLLECTION_NAMES[key], "maker": "", "year": 0}
		c.is_collection = true
		var saved: Variant = P.state.get_value("sort", c.id, []) if P.state.has_section_key("sort", c.id) else []
		if saved is Array and saved.size() == 2:
			c.sort = saved[0]
			c.sort_order = saved[1]
		elif key == "lastplayed":
			# Most recent first by default, and the Options menu shows it.
			c.sort = "lastplayed"
			c.sort_order = "descending"
		collections.append(c)


func rebuild_collections() -> void:
	var all: Array[PGame] = []  # everything (favorites may include emulators etc.)
	var games_only: Array[PGame] = []  # items that show metadata, i.e. real games
	for s in systems:
		all.append_array(s.games)
		for g in s.games:
			if g.shows_metadata():
				games_only.append(g)
	for c in collections:
		match c.id:
			"auto-allgames":
				var l: Array[PGame] = []
				l.assign(games_only)
				sort_games(l, c.sort, c.sort_order)
				c.games = l
			"auto-favorites":
				var l: Array[PGame] = []
				l.assign(all.filter(func(g: PGame) -> bool: return g.favorite))
				sort_games(l, c.sort, c.sort_order)
				c.games = l
			"auto-lastplayed":
				var l: Array[PGame] = []
				l.assign(games_only.filter(func(g: PGame) -> bool: return g.lastplayed != ""))
				l.sort_custom(func(a: PGame, b: PGame) -> bool: return a.lastplayed > b.lastplayed)
				var limit: int = P.config.get_value("general", "lastplayed_limit")
				if limit > 0 and l.size() > limit:
					l.resize(limit)
				# Favorites are never pulled to the top of Last Played.
				sort_games(l, c.sort, c.sort_order, false)
				c.games = l
		c.loaded = true
		c.cursor = mini(c.cursor, maxi(0, c.games.size() - 1))
	collections_changed.emit()


func all_entries() -> Array[PSystem]:
	var out: Array[PSystem] = []
	for s in systems:
		if not s.games.is_empty() or not s.loaded:
			out.append(s)
	for c in collections:
		if not c.games.is_empty() or c.id == "auto-favorites":
			out.append(c)
	return out


func find_entry(id: String) -> PSystem:
	for s in systems + collections:
		if s.id == id:
			return s
	return null


# ------------------------------------------------------------- live reload

func _poll() -> void:
	for s in systems:
		if not s.loaded or _reloading.has(s.id):
			continue
		var exists := FileAccess.file_exists(s.gamelist_path)
		var m := FileAccess.get_modified_time(s.gamelist_path) if exists else 0
		if m != s.gamelist_mtime:
			reload_system(s)
	# Every ~30 s look for gamelist folders that appeared on another device.
	_rescan_counter += 1
	if _rescan_counter * _poll_timer.wait_time >= 30.0:
		_rescan_counter = 0
		_check_new_systems()


## F9: pick up new ROM files and system folders everywhere, right now.
func rescan() -> void:
	_scan_unlisted = true
	_rom_dirs = PPlatforms.list_dirs(_roms_root)
	_media_dirs = PPlatforms.list_dirs(_media_root)
	P.media.forget_lookups()
	_check_new_systems()
	for s in systems:
		if s.loaded and not _reloading.has(s.id):
			reload_system(s)


func reload_system(s: PSystem) -> void:
	_reloading[s.id] = true
	WorkerThreadPool.add_task(_load_task.bind(s), false, "reload " + s.id)


func _check_new_systems() -> void:
	var known := {}
	for s in systems:
		known[s.gamelist_path] = true
	var added := false
	for folder in PPlatforms.list_dirs(_gamelists_root):
		var gl := _gamelists_root.path_join(folder).path_join("gamelist.xml")
		if known.has(gl) or not FileAccess.file_exists(gl):
			continue
		var id := P.platforms.resolve(folder)
		if id == "" or find_entry(id) != null:
			id = folder
		var s := _make_system(id, folder, gl)
		systems.append(s)
		added = true
		pending += 1
		WorkerThreadPool.add_task(_load_task.bind(s), false, "parse " + s.id)
	if added:
		_sort_systems()


# ----------------------------------------------------------------- writes

## Write changed fields of one game back to its gamelist (surgical patch
## against the file on disk). See PGamelist.patch_game for add / latest.
## Returns the values actually written, or {} on failure.
func write_game(g: PGame, fields: Dictionary, add := {}, latest := {}) -> Dictionary:
	var s := g.system
	if s.gamelist_path == "":
		return {}
	var dir := s.gamelist_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	# Did another device change the file since we last loaded it?
	var before := FileAccess.get_modified_time(s.gamelist_path) if FileAccess.file_exists(s.gamelist_path) else 0
	var external_change := before != s.gamelist_mtime
	var res := PGamelist.patch_game(s.gamelist_path, g.rel_path(), fields, add, latest)
	if res["error"] != OK:
		push_warning("Picturesque: could not update %s (%s)" % [s.gamelist_path, error_string(res["error"])])
		return {}
	if external_change:
		# Our write kept their changes (it patched the file on disk), but our
		# in-memory list is stale: reload it rather than hiding the change.
		reload_system(s)
	else:
		# Our own write: refresh the stored mtime so the poller does not reload.
		s.gamelist_mtime = FileAccess.get_modified_time(s.gamelist_path)
	return res["values"]


func toggle_favorite(g: PGame) -> void:
	g.favorite = not g.favorite
	write_game(g, {"favorite": g.favorite})
	sort_games(g.system.games, g.system.sort, g.system.sort_order)
	rebuild_collections()


## Called as soon as the emulator starts: play count and last played are
## written right away, so Last Played is already reordered while you play.
## Play count is added to whatever gamelist.xml holds *now* (another device may
## have played meanwhile), and last played only ever moves forward.
func record_launch(g: PGame) -> void:
	var now := Time.get_datetime_string_from_system(false, false).replace("-", "").replace(":", "")
	_apply_written(g, write_game(g, {}, {"playcount": 1}, {"lastplayed": now}))


## Called when the emulator exits: adds the session length to play time.
func record_session(g: PGame, seconds: int) -> void:
	if seconds <= 0:
		return
	_apply_written(g, write_game(g, {}, {"playtime": seconds}))


func _apply_written(g: PGame, v: Dictionary) -> void:
	if v.is_empty():
		return
	# The launcher may hold an object from before a reload; update both it and
	# the current entry for the same file.
	for target in _same_game(g):
		if v.has("playcount"):
			target.playcount = int(v["playcount"])
		if v.has("playtime"):
			target.playtime = int(v["playtime"])
		if v.has("lastplayed"):
			target.lastplayed = str(v["lastplayed"])
	var s := g.system
	if not s.is_collection and s.effective_sort() in ["lastplayed", "playtime"]:
		sort_games(s.games, s.sort, s.sort_order)
	rebuild_collections()


## `g` plus the object currently in its system's list for the same file, if different.
func _same_game(g: PGame) -> Array[PGame]:
	var out: Array[PGame] = [g]
	for other in g.system.games:
		if other != g and other.path == g.path:
			out.append(other)
			break
	return out


## Apply edits from the metadata editor and write them to the gamelist.
## `values` maps ES-DE tag names to new values ("" / 0 / false removes the tag).
func save_metadata(g: PGame, values: Dictionary) -> void:
	var fields := {}
	for tag: String in values:
		var v: Variant = values[tag]
		match tag:
			"name": g.name = v
			"desc": g.desc = v
			"rating": g.rating = v
			"releasedate": g.releasedate = v
			"developer": g.developer = v
			"publisher": g.publisher = v
			"genre": g.genre = v
			"players": g.players = v
			"completed": g.completed = v
		if v is String and v == "":
			fields[tag] = null
		elif v is float:
			fields[tag] = null if v <= 0.0 else String.num(snappedf(v, 0.05), 2)
		else:
			fields[tag] = v
	g.invalidate_sort_key()
	write_game(g, fields)
	if not g.system.is_collection:
		sort_games(g.system.games, g.system.sort, g.system.sort_order)
	rebuild_collections()
