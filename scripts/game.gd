class_name PGame
extends RefCounted
## One entry from a gamelist.xml (or a ROM file found on disk).

var system: PSystem
var path := ""  # as written in gamelist.xml, e.g. "./Sonic (USA).zip"
var name := ""
var sortname := ""
var desc := ""
var rating := 0.0
var releasedate := ""  # ES-DE format 19950101T000000
var developer := ""
var publisher := ""
var genre := ""
var players := ""
var favorite := false
var hidden := false
var completed := false
var broken := false
var kidgame := false
var lastplayed := ""
var playcount := 0
var playtime := 0  # seconds
var altemulator := ""
var hidemetadata := false  # ES-DE tag
var nogamecount := false  # ES-DE tag
var is_folder := false

var _sort_key := ""


## Path relative to the system's ROM folder, without "./" and with forward slashes.
func rel_path() -> String:
	var p := path.replace("\\", "/")
	if p.begins_with("./"):
		p = p.substr(2)
	return p


## File name without extension, keeping sub-folders ("sub/Game") — the key ES-DE uses for media.
func media_stem() -> String:
	var r := rel_path()
	var ext := r.get_extension()
	return r.substr(0, r.length() - ext.length() - 1) if ext != "" else r


func rom_abs_path() -> String:
	return system.rom_dir.path_join(rel_path())


func sort_key() -> String:
	if _sort_key == "":
		_sort_key = (sortname if sortname != "" else name).to_lower()
	return _sort_key


## False for items like RetroArch in "Emulators": no metadata panel, and kept
## out of the All Games / Last Played collections.
func shows_metadata() -> bool:
	return not hidemetadata and bool(system.info.get("metadata", true))


func invalidate_sort_key() -> void:
	_sort_key = ""


func display_name() -> String:
	return name if name != "" else media_stem().get_file()


func release_year() -> String:
	return releasedate.substr(0, 4) if releasedate.length() >= 4 else ""


func release_year_month() -> String:
	if releasedate.length() >= 6:
		return releasedate.substr(0, 4) + "-" + releasedate.substr(4, 2)
	return release_year()
