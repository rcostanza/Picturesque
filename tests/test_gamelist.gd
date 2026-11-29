extends Node
## Run: godot --headless --path . res://tests/test_gamelist.tscn -- <gamelist.xml>
## Works on a temporary copy; the source file is never modified.

func _ready() -> void:
	var src := ""
	for a in OS.get_cmdline_user_args():
		src = a
	var tmp := OS.get_user_data_dir().path_join("test_gamelist.xml")
	DirAccess.copy_absolute(src, tmp)
	var original := FileAccess.get_file_as_string(tmp)
	var s := PSystem.new()
	s.id = "test"
	var before: Dictionary = PGamelist.parse(tmp, s)
	var games: Array = before["games"]
	print("parsed %d games, alt=%s" % [games.size(), before["alt_emulator"]])
	var g: PGame = games[0]

	_check(PGamelist.write_settings(tmp, {"sort": "releasedate", "order": "descending"}) == OK, "write settings")
	_check(PGamelist.write_settings(tmp, {"sort": "genre", "order": "ascending"}) == OK, "rewrite settings")
	_check(PGamelist.update_game(tmp, g.rel_path(), {"developer": "Test & Dev <x>", "completed": true, "rating": null}) == OK, "update game")

	var after: Dictionary = PGamelist.parse(tmp, s)
	var g2: PGame = after["games"][0]
	_check(after["games"].size() == games.size(), "same game count")
	_check(after["settings"].get("sort") == "genre" and after["settings"].get("order") == "ascending", "settings round-trip")
	_check(after["alt_emulator"] == before["alt_emulator"], "alternativeEmulator kept")
	_check(g2.developer == "Test & Dev <x>" and g2.completed and g2.rating == 0.0, "game fields updated")
	_check(g2.name == g.name and g2.desc == g.desc, "other fields untouched")
	var text := FileAccess.get_file_as_string(tmp)
	_check(text.count("<picturesque>") == 1, "single settings block")
	_check(text.find("<picturesque>") < text.find("<gameList>"), "settings block before <gameList>")
	var a := original.split("\n")
	var b := text.split("\n")
	print("lines before %d, after %d" % [a.size(), b.size()])

	# Two devices playing the same game: device 1 loaded the list earlier and
	# still holds the old values when it records its session.
	var target: PGame = null
	for x: PGame in after["games"]:
		if x.playcount > 0:
			target = x
			break
	if target == null:
		target = after["games"][1]
	var pc0 := target.playcount
	var pt0 := target.playtime
	print("game: %s  playcount=%d playtime=%d lastplayed=%s" % [target.name, pc0, pt0, target.lastplayed])
	# Device 2 plays 100 s and saves (file now pc0+1, pt0+100).
	PGamelist.patch_game(tmp, target.rel_path(), {}, {"playcount": 1, "playtime": 100}, {"lastplayed": "20261129T100000"})
	# Device 1 (stale in memory) plays 50 s and saves, slightly *earlier* timestamp.
	var res := PGamelist.patch_game(tmp, target.rel_path(), {}, {"playcount": 1, "playtime": 50}, {"lastplayed": "20261129T095900"})
	var v: Dictionary = res["values"]
	_check(int(v["playcount"]) == pc0 + 2, "playcount incremented by both devices (%s)" % v["playcount"])
	_check(int(v["playtime"]) == pt0 + 150, "playtime summed from both devices (%s)" % v["playtime"])
	_check(v["lastplayed"] == "20261129T100000", "lastplayed keeps the later session")
	var reparsed: Dictionary = PGamelist.parse(tmp, s)
	for x: PGame in reparsed["games"]:
		if x.path == target.path:
			_check(x.playcount == pc0 + 2 and x.playtime == pt0 + 150, "values on disk match")
	# A game that had no playtime tag yet
	var fresh: PGame = null
	for x: PGame in reparsed["games"]:
		if x.playtime == 0 and x.playcount == 0:
			fresh = x
			break
	if fresh != null:
		var r2: Dictionary = PGamelist.patch_game(tmp, fresh.rel_path(), {}, {"playcount": 1, "playtime": 42}, {"lastplayed": "20261129T110000"})
		_check(r2["values"]["playcount"] == "1" and r2["values"]["playtime"] == "42", "first session creates the tags")
	DirAccess.remove_absolute(tmp)
	# Games inside _hidden / .hidden folders are never listed
	_check(PLibrary.in_hidden_folder("_hidden/a.zip") and PLibrary.in_hidden_folder("sub/.hidden/b.iso")
		and PLibrary.in_hidden_folder("_Hidden/c.zip"), "hidden folders detected")
	_check(not PLibrary.in_hidden_folder("a.zip") and not PLibrary.in_hidden_folder("_hidden.zip")
		and not PLibrary.in_hidden_folder("not_hidden/a.zip"), "normal paths kept")
	get_tree().quit()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
