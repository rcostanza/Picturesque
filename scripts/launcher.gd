class_name PLauncher
extends Node
## Launches games using ES-DE's own es_systems.xml / es_find_rules.xml, so the
## emulator setup you already did for ES-DE on each device just works.
##
## Sources, in priority order:
##   [commands] / [emulators] sections of picturesque.cfg
##   <esde_home>/custom_systems/es_systems.xml and es_find_rules.xml
##   <esde_app>/resources/systems/<os>/...  (if present)
##   res://data/esde/<os>/...               (bundled copy of ES-DE's stock files)

signal game_started(game: PGame)
signal game_finished(game: PGame, seconds: int)
signal launch_failed(game: PGame, message: String)

var _loaded := false
var _mutex := Mutex.new()
var _systems := {}  # name -> {extensions: PackedStringArray, commands: Array[{label, command}]}
var _emulators := {}  # NAME -> Array[{type, entries}]
var _cores := {}  # NAME -> Array[entries]
var _os := "windows"

var running_game: PGame = null
var _pid := -1
var _started_ms := 0
var _android_wait := false
var _left_app := false  # we got paused after starting the emulator activity
const ANDROID_START_TIMEOUT_MS := 5000


func _ready() -> void:
	match OS.get_name():
		"Windows": _os = "windows"
		"Android": _os = "android"
		"macOS": _os = "macos"
		_: _os = "linux"


func ensure_loaded() -> void:
	_mutex.lock()
	if not _loaded:
		_load_all()
		_loaded = true
	_mutex.unlock()


func extensions_for(system_id: String) -> PackedStringArray:
	ensure_loaded()
	var s: Dictionary = _systems.get(system_id, {})
	var out := PackedStringArray()
	for e: String in s.get("extensions", PackedStringArray()):
		out.append(e.to_lower())
	return out


func command_labels(system_id: String) -> PackedStringArray:
	ensure_loaded()
	var out := PackedStringArray()
	for c in _systems.get(system_id, {}).get("commands", []):
		out.append(c["label"])
	return out


# ------------------------------------------------------------------ loading

func _load_all() -> void:
	var home := PConfig.expand(P.config.get_value("paths", "esde_home"))
	var app := PConfig.expand(P.config.get_value("paths", "esde_app"))
	# Stock definitions first, then custom ones override by system/emulator name.
	var stock_dir := "res://data/esde/" + _os
	if app != "" and FileAccess.file_exists(app.path_join("resources/systems/%s/es_systems.xml" % _os)):
		stock_dir = app.path_join("resources/systems/" + _os)
	_parse_find_rules(stock_dir.path_join("es_find_rules.xml"))
	_parse_systems(stock_dir.path_join("es_systems.xml"))
	if home != "":
		_parse_find_rules(home.path_join("custom_systems/es_find_rules.xml"), true)
		_parse_systems(home.path_join("custom_systems/es_systems.xml"))


func _parse_systems(file_path: String) -> void:
	var xml := XMLParser.new()
	if xml.open(file_path) != OK:
		return
	var cur := {}
	var tag := ""
	var text := ""
	var label := ""
	while xml.read() == OK:
		match xml.get_node_type():
			XMLParser.NODE_ELEMENT:
				var n := xml.get_node_name()
				if n == "system":
					cur = {"name": "", "extensions": PackedStringArray(), "commands": []}
				else:
					tag = n
					text = ""
					label = xml.get_named_attribute_value_safe("label") if n == "command" else ""
			XMLParser.NODE_TEXT:
				if tag != "":
					text += xml.get_node_data()
			XMLParser.NODE_ELEMENT_END:
				var n := xml.get_node_name()
				if n == "system" and cur.get("name", "") != "":
					_systems[cur["name"]] = cur
				elif n == tag:
					var v := PGamelist.unescape(text.strip_edges())
					match tag:
						"name": cur["name"] = v
						"extension": cur["extensions"] = PackedStringArray(v.split(" ", false))
						"command":
							# Collapse the line breaks ES-DE files sometimes contain.
							var parts := PackedStringArray()
							for line in v.split("\n", false):
								parts.append(line.strip_edges())
							var cmd := " ".join(parts)
							cur["commands"].append({"label": label, "command": cmd})
					tag = ""


func _parse_find_rules(file_path: String, prepend := false) -> void:
	var xml := XMLParser.new()
	if xml.open(file_path) != OK:
		return
	var kind := ""  # emulator | core
	var name := ""
	var rule_type := ""
	var rules: Array = []
	var in_entry := false
	var text := ""
	while xml.read() == OK:
		match xml.get_node_type():
			XMLParser.NODE_ELEMENT:
				match xml.get_node_name():
					"emulator", "core":
						kind = xml.get_node_name()
						name = xml.get_named_attribute_value_safe("name")
						rules = []
					"rule":
						rule_type = xml.get_named_attribute_value_safe("type")
						rules.append({"type": rule_type, "entries": PackedStringArray()})
					"entry":
						in_entry = true
						text = ""
			XMLParser.NODE_TEXT:
				if in_entry:
					text += xml.get_node_data()
			XMLParser.NODE_ELEMENT_END:
				match xml.get_node_name():
					"entry":
						in_entry = false
						if not rules.is_empty():
							rules[-1]["entries"].append(text.strip_edges())
					"emulator", "core":
						var target: Dictionary = _emulators if kind == "emulator" else _cores
						if prepend and target.has(name):
							# Custom rules are tried before the stock ones.
							target[name] = rules + target[name]
						else:
							target[name] = rules
						kind = ""


# ------------------------------------------------------------ resolving

func _resolve_emulator(name: String) -> Dictionary:
	# Explicit override:  [emulators]  RETROARCH = "D:/Emu/RetroArch/retroarch.exe"
	var ov: Variant = P.config.file.get_value("emulators", name) if P.config.file.has_section_key("emulators", name) else null
	if ov != null:
		return {"type": "path", "value": PConfig.expand(str(ov))}
	for rule: Dictionary in _emulators.get(name, []):
		for entry: String in rule["entries"]:
			match rule["type"]:
				"staticpath":
					var p := _find_static(_expand_env(entry))
					if p != "":
						return {"type": "path", "value": p}
				"systempath":
					var p := _find_in_path(entry)
					if p != "":
						return {"type": "path", "value": p}
				"androidpackage":
					if _android_package_installed(entry):
						return {"type": "android", "value": entry}
	return {}


func _resolve_core_dir(name: String, emulator_path: String) -> String:
	for rule: Dictionary in _cores.get(name, []):
		for entry: String in rule["entries"]:
			var p := _expand_env(entry.replace("%EMUPATH%", emulator_path.get_base_dir()))
			if DirAccess.dir_exists_absolute(p):
				return p
	return emulator_path.get_base_dir().path_join("cores")


func _expand_env(s: String) -> String:
	var esde_app := PConfig.expand(P.config.get_value("paths", "esde_app"))
	s = s.replace("%ESPATH%", esde_app if esde_app != "" else PConfig.app_dir())
	s = s.replace("%ROMPATH%", PConfig.expand(P.config.get_value("paths", "roms")))
	s = s.replace("%HOME%", PConfig.home_dir())
	# Windows-style %VAR% environment variables
	var re := RegEx.create_from_string("%([A-Za-z_][A-Za-z0-9_()]*)%")
	for m in re.search_all(s):
		var v := OS.get_environment(m.get_string(1))
		if v != "":
			s = s.replace(m.get_string(0), v)
	if s.begins_with("~/"):
		s = PConfig.home_dir() + s.substr(1)
	return s.replace("\\", "/")


func _find_static(p: String) -> String:
	if p.find("*") == -1:
		return p if FileAccess.file_exists(p) else ""
	# Simple glob on the file name part, e.g. ~/Applications/rpcs3*.AppImage
	var dir := p.get_base_dir()
	var pattern := p.get_file()
	if not DirAccess.dir_exists_absolute(dir):
		return ""
	for f in DirAccess.get_files_at(dir):
		if f.match(pattern):
			return dir.path_join(f)
	return ""


func _find_in_path(exe: String) -> String:
	var sep := ";" if _os == "windows" else ":"
	for dir in OS.get_environment("PATH").split(sep, false):
		var cand := dir.replace("\\", "/").path_join(exe)
		if FileAccess.file_exists(cand):
			return cand
		if _os == "windows" and FileAccess.file_exists(cand + ".exe"):
			return cand + ".exe"
	return ""


func _android_package_installed(entry: String) -> bool:
	# entry is "package/activity" or just "package". Needs QUERY_ALL_PACKAGES
	# (set in the export preset) to see other apps on Android 11+.
	if not Engine.has_singleton("AndroidRuntime"):
		return true
	var pkg := entry.get_slice("/", 0)
	var pm: Object = Engine.get_singleton("AndroidRuntime").getActivity().getPackageManager()
	if pm == null:
		return true
	return pm.getLaunchIntentForPackage(pkg) != null or pm.getLeanbackLaunchIntentForPackage(pkg) != null


## True if every %EMULATOR_X% in the command resolves to something installed.
func _command_available(template: String) -> bool:
	var re := RegEx.create_from_string("%EMULATOR_([A-Za-z0-9_\\-!]+)%")
	for m in re.search_all(template):
		if _resolve_emulator(m.get_string(1)).is_empty():
			return false
	return true


# ------------------------------------------------------------ launching

func is_running() -> bool:
	return running_game != null


func launch(g: PGame) -> void:
	if running_game != null:
		return
	ensure_loaded()
	var s := g.system
	var template := ""
	var cmd_ov: Variant = P.config.file.get_value("commands", s.id) if P.config.file.has_section_key("commands", s.id) else null
	if cmd_ov != null:
		template = str(cmd_ov)
	else:
		var sysdef: Dictionary = _systems.get(s.id, _systems.get(s.gamelist_folder, {}))
		var cmds: Array = sysdef.get("commands", [])
		if cmds.is_empty():
			launch_failed.emit(g, "No launch command for system '%s'" % s.id)
			return
		template = cmds[0]["command"]
		var want := g.altemulator if g.altemulator != "" else s.alt_emulator
		if want != "":
			for c in cmds:
				if c["label"] == want:
					template = c["command"]
					break
		# If that emulator isn't installed, fall back to the first one that is.
		if not _command_available(template):
			for c in cmds:
				if _command_available(c["command"]):
					print("Picturesque: emulator for '%s' not installed, using '%s'" % [want, c["label"]])
					template = c["command"]
					break
	if _os == "android":
		_launch_android(g, template)
	else:
		_launch_desktop(g, template)


func _launch_desktop(g: PGame, template: String) -> void:
	var win := _os == "windows"
	var rom := g.rom_abs_path()
	var rom_native := rom.replace("/", "\\") if win else rom
	var gamedir := rom.get_base_dir()
	var gamedir_native := gamedir.replace("/", "\\") if win else gamedir
	var cmd := template
	for flag in ["%HIDEWINDOW%", "%ESCAPESPECIALS%", "%RUNINBACKGROUND%", "%ENABLESHORTCUTS%"]:
		cmd = cmd.replace(flag, "")

	# Emulators
	var emu_path := ""
	var re := RegEx.create_from_string("%EMULATOR_([A-Za-z0-9_\\-!]+)%")
	for m in re.search_all(template):
		var r := _resolve_emulator(m.get_string(1))
		if r.is_empty():
			launch_failed.emit(g, "Emulator %s not found" % m.get_string(1))
			return
		var p: String = r["value"]
		if emu_path == "":
			emu_path = p
		cmd = cmd.replace(m.get_string(0), _q(p.replace("/", "\\") if win else p))
	var core_re := RegEx.create_from_string("%CORE_([A-Za-z0-9_\\-]+)%")
	for m in core_re.search_all(cmd):
		var core_dir := _resolve_core_dir(m.get_string(1), emu_path)
		cmd = cmd.replace(m.get_string(0), core_dir.replace("/", "\\") if win else core_dir)

	# Working directory
	var start_dir := ""
	var sd_re := RegEx.create_from_string("%STARTDIR%=(\"[^\"]*\"|\\S+)")
	var sd := sd_re.search(cmd)
	if sd != null:
		start_dir = sd.get_string(1).trim_prefix("\"").trim_suffix("\"")
		start_dir = start_dir.replace("%EMUDIR%", emu_path.get_base_dir()).replace("%GAMEDIR%", gamedir)
		start_dir = _expand_env(start_dir)
		cmd = cmd.replace(sd.get_string(0), "")

	# Injected file contents, e.g. %INJECT%=%BASENAME%.esprefix
	var inj_re := RegEx.create_from_string("%INJECT%=(\"[^\"]*\"|\\S+)")
	for m in inj_re.search_all(cmd):
		var fname := m.get_string(1).trim_prefix("\"").trim_suffix("\"")
		fname = fname.replace("%BASENAME%", g.media_stem().get_file())
		var fpath := fname if fname.is_absolute_path() else gamedir.path_join(fname)
		var content := ""
		if FileAccess.file_exists(fpath):
			content = FileAccess.get_file_as_string(fpath).strip_edges().replace("\n", " ")
		cmd = cmd.replace(m.get_string(0), content)

	cmd = cmd.replace("%ROMRAW%", rom_native)
	cmd = cmd.replace("%ROM%", _q(rom_native))
	cmd = cmd.replace("%BASENAME%", g.media_stem().get_file())
	cmd = cmd.replace("%FILENAME%", rom.get_file())
	cmd = cmd.replace("%GAMEDIRRAW%", gamedir_native)
	cmd = cmd.replace("%GAMEDIR%", _q(gamedir_native))
	cmd = cmd.replace("%EMUDIR%", _q(emu_path.get_base_dir().replace("/", "\\") if win else emu_path.get_base_dir()))
	var rompath := PConfig.expand(P.config.get_value("paths", "roms"))
	cmd = cmd.replace("%ROMPATH%", rompath.replace("/", "\\") if win else rompath)
	var esde_app := PConfig.expand(P.config.get_value("paths", "esde_app"))
	cmd = cmd.replace("%ESPATH%", esde_app.replace("/", "\\") if win else esde_app)
	cmd = cmd.strip_edges()
	while cmd.find("  ") != -1:
		cmd = cmd.replace("  ", " ")

	print("Picturesque: launching ", g.display_name(), "\n  ", cmd, ("\n  in " + start_dir) if start_dir != "" else "")
	var pid := -1
	if win:
		var bat := OS.get_user_data_dir().path_join("launch.bat")
		var f := FileAccess.open(bat, FileAccess.WRITE)
		var body := "@echo off\r\nchcp 65001 >nul\r\n"
		if start_dir != "":
			body += "cd /d \"%s\"\r\n" % start_dir.replace("/", "\\").replace("%", "%%")
		body += cmd.replace("%", "%%") + "\r\n"
		f.store_string(body)
		f.close()
		pid = OS.create_process("cmd.exe", ["/C", bat.replace("/", "\\")])
	else:
		var sh := "exec " + cmd
		if start_dir != "":
			sh = "cd %s && %s" % [_q(start_dir), sh]
		pid = OS.create_process("/bin/sh", ["-c", sh])
	if pid <= 0:
		launch_failed.emit(g, "Failed to start process")
		return
	_pid = pid
	_started_ms = Time.get_ticks_msec()
	running_game = g
	game_started.emit(g)


func _q(s: String) -> String:
	if _os == "windows":
		return "\"" + s + "\""
	return "'" + s.replace("'", "'\\''") + "'"


func _process(_delta: float) -> void:
	if running_game == null:
		return
	if _android_wait:
		# If the emulator never came to the front, the intent failed (bad
		# component, exception in startActivity...). Don't sit there forever.
		if not _left_app and Time.get_ticks_msec() - _started_ms > ANDROID_START_TIMEOUT_MS:
			var g := running_game
			running_game = null
			_android_wait = false
			launch_failed.emit(g, "The emulator didn't start")
		return
	if _pid > 0 and not OS.is_process_running(_pid):
		_finish()


func _finish() -> void:
	var g := running_game
	var secs := int((Time.get_ticks_msec() - _started_ms) / 1000)
	running_game = null
	_pid = -1
	_android_wait = false
	game_finished.emit(g, secs)


func _notification(what: int) -> void:
	# On Android the emulator is another app; we are paused while it runs.
	if what == NOTIFICATION_APPLICATION_PAUSED and _android_wait:
		_left_app = true
	if what == NOTIFICATION_APPLICATION_RESUMED and _android_wait and running_game != null and _left_app:
		if Time.get_ticks_msec() - _started_ms > 1500:
			_finish()


# ------------------------------------------------------------ Android

## Turn an ES-DE Android command into an intent and start it.
## Uses the AndroidRuntime singleton + JavaClassWrapper (Godot 4.4+).
func _launch_android(g: PGame, template: String) -> void:
	if template.find("%ANDROIDAPP%") != -1:
		_launch_android_app(g)
		return
	var rom := g.rom_abs_path()
	var spec := {"component": "", "action": "android.intent.action.MAIN", "data": "", "extras": {}, "flags": [], "category": ""}
	var re := RegEx.create_from_string("%EMULATOR_([A-Za-z0-9_\\-!]+)%")
	var m := re.search(template)
	if m == null:
		launch_failed.emit(g, "Unsupported Android command")
		return
	var r := _resolve_emulator(m.get_string(1))
	if r.is_empty():
		launch_failed.emit(g, "Emulator %s not found" % m.get_string(1))
		return
	spec["component"] = r["value"]
	var package: String = str(r["value"]).get_slice("/", 0)
	var cmd := template.replace(m.get_string(0), "")
	if cmd.find("%ACTIVITY_CLEAR_TASK%") != -1:
		spec["flags"].append(0x00008000)
	if cmd.find("%ACTIVITY_CLEAR_TOP%") != -1:
		spec["flags"].append(0x04000000)
	cmd = cmd.replace("%ACTIVITY_CLEAR_TASK%", "").replace("%ACTIVITY_CLEAR_TOP%", "")
	var tok_re := RegEx.create_from_string("%(ACTION|DATA|CATEGORY|MIMETYPE|EXTRA_[A-Za-z0-9_.]+|EXTRABOOL_[A-Za-z0-9_.]+|EXTRAINTEGER_[A-Za-z0-9_.]+)%=(\"[^\"]*\"|\\S+)")
	# Tokenise the template *before* substituting variables: ROM paths can
	# contain spaces, which would otherwise cut values off at \S+.
	var vars := {
		"%ANDROIDPACKAGE%": package,
		"%EXTERNALDATA%": "/storage/emulated/0",
		"%INTERNALDATA%": "/data/data",
		"%ROMRAW%": rom,
		"%ROMPATHRAW%": PConfig.expand(P.config.get_value("paths", "roms")),
		"%GAMEDIRRAW%": rom.get_base_dir(),
		"%BASENAME%": g.media_stem().get_file(),
		"%ROMSAF%": _content_uri(rom),
		"%ROMPROVIDER%": _content_uri(rom),
		"%ROM%": rom,
	}
	for t in tok_re.search_all(cmd):
		var key := t.get_string(1)
		var val := t.get_string(2).trim_prefix("\"").trim_suffix("\"")
		for v: String in vars:
			val = val.replace(v, vars[v])
		if key == "ACTION":
			spec["action"] = val
		elif key == "DATA":
			spec["data"] = val
		elif key == "CATEGORY":
			spec["category"] = val
		elif key == "MIMETYPE":
			spec["mimetype"] = val
		else:
			spec["extras"][key] = val
	print("Picturesque: android intent ", spec)
	if not Engine.has_singleton("AndroidRuntime"):
		launch_failed.emit(g, "Android runtime unavailable")
		return
	var rt: Object = Engine.get_singleton("AndroidRuntime")
	var activity: Object = rt.getActivity()
	var Intent: Object = JavaClassWrapper.wrap("android.content.Intent")
	var Uri: Object = JavaClassWrapper.wrap("android.net.Uri")
	var ComponentName: Object = JavaClassWrapper.wrap("android.content.ComponentName")
	var intent: Object = Intent.Intent(spec["action"])
	var comp: String = spec["component"]
	if comp.find("/") != -1:
		var pkg := comp.get_slice("/", 0)
		var cls := comp.get_slice("/", 1)
		# "pkg/.Activity" shorthand (as in `am start -n`); ComponentName
		# itself doesn't expand it and the start then fails silently.
		if cls.begins_with("."):
			cls = pkg + cls
		intent.setComponent(ComponentName.ComponentName(pkg, cls))
	else:
		intent.setPackage(comp)
	if spec["data"] != "":
		intent.setData(Uri.parse(spec["data"]))
	if spec["category"] != "":
		intent.addCategory(spec["category"])
	for k: String in spec["extras"]:
		var v: String = spec["extras"][k]
		if k.begins_with("EXTRABOOL_"):
			intent.putExtra(k.substr(10), v == "true")
		elif k.begins_with("EXTRAINTEGER_"):
			intent.putExtra(k.substr(13), v.to_int())
		else:
			intent.putExtra(k.substr(6), v)
	var flags := 0x10000000  # FLAG_ACTIVITY_NEW_TASK
	for fl: int in spec["flags"]:
		flags |= fl
	intent.addFlags(flags | 0x00000001)  # + FLAG_GRANT_READ_URI_PERMISSION
	_start_android_intent(g, activity, intent)


func _start_android_intent(g: PGame, activity: Object, intent: Object) -> void:
	_left_app = false
	activity.startActivity(intent)
	_started_ms = Time.get_ticks_msec()
	_android_wait = true
	running_game = g
	game_started.emit(g)


## ES-DE's "%ANDROIDAPP%=%FILEINJECT%" (Emulators, Android Apps/Games, Epic):
## the entry is "<App label>.app" and the file holds the package name
## (optionally "package/activity"). If the file is missing (gamelist synced
## from another device) or names a package that isn't installed, fall back to
## the installed app whose label matches the entry.
func _launch_android_app(g: PGame) -> void:
	if not Engine.has_singleton("AndroidRuntime"):
		launch_failed.emit(g, "Android runtime unavailable")
		return
	var activity: Object = Engine.get_singleton("AndroidRuntime").getActivity()
	var pm: Object = activity.getPackageManager()
	var rom := g.rom_abs_path()
	var from_file := ""
	if FileAccess.file_exists(rom):
		from_file = FileAccess.get_file_as_string(rom).strip_edges()
	var target := from_file
	var intent: Object = _app_intent(pm, target)
	for attempt in 2:
		if intent != null:
			break
		if attempt == 1:
			_app_labels.clear()  # maybe installed since we last looked
		var apps := _android_apps(pm)
		for label: String in [rom.get_file().get_basename(), g.name]:
			var pkg: String = apps.get(label.strip_edges().to_lower(), "")
			if pkg != "":
				target = pkg
				intent = _app_intent(pm, pkg)
				break
	if intent == null:
		var detail := (" (%s)" % from_file) if from_file != "" else ""
		launch_failed.emit(g, "%s is not installed%s" % [g.display_name(), detail])
		return
	print("Picturesque: starting app ", target)
	intent.addFlags(0x10000000)  # FLAG_ACTIVITY_NEW_TASK
	_start_android_intent(g, activity, intent)


## Launch intent for "package" or "package/activity", or null if not installed.
func _app_intent(pm: Object, target: String) -> Object:
	if target == "":
		return null
	if target.find("/") == -1:
		var it: Object = pm.getLaunchIntentForPackage(target)
		if it == null:
			it = pm.getLeanbackLaunchIntentForPackage(target)
		return it
	var pkg := target.get_slice("/", 0)
	var cls := target.get_slice("/", 1)
	if cls.begins_with("."):
		cls = pkg + cls
	if pm.getLaunchIntentForPackage(pkg) == null and pm.getLeanbackLaunchIntentForPackage(pkg) == null:
		return null
	var Intent: Object = JavaClassWrapper.wrap("android.content.Intent")
	var ComponentName: Object = JavaClassWrapper.wrap("android.content.ComponentName")
	var it: Object = Intent.Intent("android.intent.action.MAIN")
	it.setComponent(ComponentName.ComponentName(pkg, cls))
	return it


var _app_labels := {}  # lower-case label -> package; filled on first use

func _android_apps(pm: Object) -> Dictionary:
	if not _app_labels.is_empty():
		return _app_labels
	var Intent: Object = JavaClassWrapper.wrap("android.content.Intent")
	# ResolveInfo.toString() is "ResolveInfo{hash package/activity ...}"; there's
	# no getter for activityInfo.packageName that JavaClassWrapper can reach.
	var pkg_re := RegEx.create_from_string("\\{\\S+ ([^/\\s]+)/")
	for cat in ["android.intent.category.LAUNCHER", "android.intent.category.LEANBACK_LAUNCHER"]:
		var it: Object = Intent.Intent("android.intent.action.MAIN")
		it.addCategory(cat)
		var list: Object = pm.queryIntentActivities(it, 0)
		if list == null:
			continue
		# Not list.get(i): that name resolves to Godot's Object.get().
		var iter: Object = list.iterator()
		while iter.hasNext():
			var ri: Object = iter.next()
			var label: Variant = ri.loadLabel(pm)
			if label is Object:
				label = label.toString()
			var m := pkg_re.search(str(ri.toString()))
			if m != null and str(label) != "":
				var key := str(label).strip_edges().to_lower()
				if not _app_labels.has(key):
					_app_labels[key] = m.get_string(1)
	print("Picturesque: %d launchable apps" % _app_labels.size())
	return _app_labels


func _content_uri(abs_path: String) -> String:
	# ES-DE passes FileProvider content:// URIs here. We pass the plain path
	# instead: Dolphin and ARMSX2 accept it, but they don't decode
	# percent-escapes in file:// URIs, and Android throws
	# FileUriExposedException for file:// intent data anyway.
	return abs_path
