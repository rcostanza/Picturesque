class_name PSystem
extends RefCounted
## A platform with its folders and games, or an automatic collection.

var id := ""  # platform id (ES-DE name), also used for icon/logo lookups
var info: Dictionary = {}
var gamelist_folder := ""
var rom_dir := ""
var media_dir := ""
var gamelist_path := ""
var gamelist_mtime := 0
var alt_emulator := ""  # system-wide <alternativeEmulator><label>
var games: Array[PGame] = []
var loaded := false
var is_collection := false

var sort := ""  # "" = default from config
var sort_order := ""
var sort_name := ""  # ES-DE systemsortname, used for system ordering

# Remembered cursor in the gamelist view
var cursor := 0


func display_name() -> String:
	return info.get("name", id)


func visible_games() -> Array[PGame]:
	return games


func effective_sort() -> String:
	return sort if sort != "" else str(P.config.get_value("general", "sort"))


func effective_order() -> String:
	return sort_order if sort_order != "" else str(P.config.get_value("general", "sort_order"))


## Number shown on the system tile (ES-DE's <nogamecount> entries excluded).
func game_count() -> int:
	var n := 0
	for g in games:
		if not g.nogamecount:
			n += 1
	return n
