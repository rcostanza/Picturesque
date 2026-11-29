class_name PSounds
extends Node
## Navigation sounds from the theme (Canvas: <theme_dir>/_inc/sounds/*.wav).
## Loaded on a worker thread so they never slow down startup.
##
## ES-DE / Canvas sound names:
##   systembrowse   moving in the system grid
##   scroll         moving in game lists and menus
##   select         opening a system / confirming
##   back           going back
##   favorite       toggling a favorite
##   launch         launching a game
##   quicksysselect quick system switch (not used yet)

const NAMES := ["systembrowse", "quicksysselect", "select", "back", "scroll", "favorite", "launch"]

var enabled := true
var _players := {}  # name -> AudioStreamPlayer
var _volume_db := 0.0


func setup() -> void:
	enabled = bool(P.config.get_value("general", "sounds"))
	var vol := float(P.config.get_value("general", "sound_volume"))
	_volume_db = linear_to_db(clampf(vol / 100.0, 0.0, 1.0))
	if not enabled or vol <= 0.0:
		enabled = false
		return
	var dir := _sounds_dir()
	if dir == "":
		enabled = false
		return
	WorkerThreadPool.add_task(_load_all.bind(dir), false, "sounds")


func _sounds_dir() -> String:
	var v := str(P.config.get_value("theme", "sounds"))
	var theme_dir := P.style.theme_dir
	if v != "":
		if v.is_absolute_path() or v.begins_with("~") or v.begins_with("./"):
			return PConfig.expand(v)
		return theme_dir.path_join(v)
	if theme_dir != "" and DirAccess.dir_exists_absolute(theme_dir.path_join("_inc/sounds")):
		return theme_dir.path_join("_inc/sounds")
	return ""


func _load_all(dir: String) -> void:
	var streams := {}
	for n: String in NAMES:
		var p := dir.path_join(n + ".wav")
		if FileAccess.file_exists(p):
			var s := AudioStreamWAV.load_from_file(p)
			if s != null:
				streams[n] = s
	_install.call_deferred(streams)


func _install(streams: Dictionary) -> void:
	print("Picturesque: %d navigation sounds loaded" % streams.size())
	for n: String in streams:
		var pl := AudioStreamPlayer.new()
		pl.stream = streams[n]
		pl.volume_db = _volume_db
		pl.max_polyphony = 3  # fast scrolling overlaps instead of cutting off
		add_child(pl)
		_players[n] = pl


func play(name: String) -> void:
	if not enabled:
		return
	var pl: AudioStreamPlayer = _players.get(name)
	if pl != null:
		pl.play()
