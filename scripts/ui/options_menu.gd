class_name POptionsMenu
extends Control
## Options menu (Start / Tab / F1). In a gamelist: sort field, sort
## order, edit metadata. Everywhere: a few picturesque.cfg settings.
## Changes apply immediately; sort and settings are saved when the menu closes.

signal closed
signal edit_requested(game: PGame)
## A setting changed (preview); key is "button_guide", "opacity",
## "ui_scale", "grid_columns" or "taco_mode".
signal setting_changed(key: String)
signal message(text: String)

const SORT_LABELS := {
	"name": "Name",
	"releasedate": "Release date",
	"playtime": "Play time",
	"lastplayed": "Last played",
	"genre": "Genre",
}
const ORDER_LABELS := {"ascending": "Ascending", "descending": "Descending"}
const SETTING_ROWS := ["button_guide", "opacity", "ui_scale", "grid_columns", "taco_mode"]
const UI_SCALE_MIN := 50
const UI_SCALE_MAX := 200
const UI_SCALE_STEP := 5
const OPACITY_STEP := 10
const TACO_STEP := 1
const GRID_COLUMNS_MAX := 10  # same upper bound as PStyle.columns() in auto mode

var system: PSystem
var game: PGame
var _cursor := 0
var _sort := "name"
var _order := "ascending"
var _rows: Array = []  # [kind, label]
var _changed := false
var _settings := {}  # "section/key" -> value changed while the menu was open


func open(s: PSystem, g: PGame) -> void:
	system = s
	game = g
	_changed = false
	_settings.clear()
	_rows = []
	if s != null:
		_sort = s.effective_sort()
		_order = s.effective_order()
		_rows.append_array([["sort", "Sort games by"], ["order", "Order"]])
		if g != null:
			_rows.append(["edit", "Edit this game's metadata"])
		_rows.append(["header", "Settings"])
	_rows.append_array([
		["button_guide", "Show button guide"],
		["opacity", "Background opacity"],
		["ui_scale", "UI scale"],
		["grid_columns", "Grid columns"],
		["taco_mode", "Taco mode (portrait)"],
		["close", "Close"],
	])
	_cursor = 0
	visible = true
	queue_redraw()


func handle(action: String) -> void:
	match action:
		"p_up":
			_move(-1)
			P.sounds.play("scroll")
		"p_down":
			_move(1)
			P.sounds.play("scroll")
		"p_left", "p_right":
			if _cycle(-1 if action == "p_left" else 1):
				P.sounds.play("scroll")
		"p_accept":
			match _rows[_cursor][0]:
				"edit":
					P.sounds.play("select")
					_close()
					edit_requested.emit(game)
					return
				"close":
					P.sounds.play("back")
					_close()
				"opacity", "ui_scale", "grid_columns", "taco_mode":
					pass  # left / right only; accept would wrap around unexpectedly
				_:
					if _cycle(1):
						P.sounds.play("scroll")
		"p_back", "p_menu":
			P.sounds.play("back")
			_close()
	queue_redraw()


func _move(dir: int) -> void:
	for _i in _rows.size():
		_cursor = wrapi(_cursor + dir, 0, _rows.size())
		if _rows[_cursor][0] != "header":
			return


## Changes the value of the selected row; false when the row has no value
## (or it is already at its limit).
func _cycle(dir: int) -> bool:
	match _rows[_cursor][0]:
		"sort":
			var keys := SORT_LABELS.keys()
			_sort = keys[wrapi(keys.find(_sort) + dir, 0, keys.size())]
		"order":
			_order = "descending" if _order == "ascending" else "ascending"
		"button_guide":
			P.style.show_button_guide = not P.style.show_button_guide
			_settings["theme/show_button_guide"] = P.style.show_button_guide
			setting_changed.emit("button_guide")
			return true
		"taco_mode":
			# Off, 1%, 2%, ... of the screen bottom left black in portrait.
			var next := clampi(_step(P.style.taco_mode, dir, TACO_STEP), 0, PStyle.TACO_MAX)
			if next == P.style.taco_mode:
				return false
			P.style.taco_mode = next
			_settings["theme/taco_mode"] = next
			setting_changed.emit("taco_mode")
			return true
		"opacity":
			var pct := roundi(P.style.wallpaper_opacity * 100.0)
			var next := clampi(_step(pct, dir, OPACITY_STEP), 0, 100)
			if next == pct:
				return false
			P.style.wallpaper_opacity = next / 100.0
			_settings["theme/wallpaper_opacity"] = P.style.wallpaper_opacity
			setting_changed.emit("opacity")
			return true
		"ui_scale":
			var pct := _scale_pct()
			var next := clampi(_step(pct, dir, UI_SCALE_STEP), UI_SCALE_MIN, UI_SCALE_MAX)
			if next == pct:
				return false
			P.style.ui_scale = next / 100.0
			_settings["theme/ui_scale"] = next
			setting_changed.emit("ui_scale")
			return true
		"grid_columns":
			# Auto (-1), then 2..GRID_COLUMNS_MAX; stepping left from 2 goes back to Auto.
			var cur := P.style.grid_columns
			var next := -1
			if cur <= 0:
				next = 2 if dir > 0 else -1
			else:
				next = clampi(cur + dir, 1, GRID_COLUMNS_MAX)
				if next < 2:
					next = -1
			if next == cur:
				return false
			P.style.grid_columns = next
			_settings["theme/grid_columns"] = next
			setting_changed.emit("grid_columns")
			return true
		_:
			return false
	_changed = true
	# Preview right away; persisted on close.
	system.sort = _sort
	system.sort_order = _order
	if system.is_collection:
		P.library.rebuild_collections()
	else:
		P.library.sort_games(system.games, _sort, _order)
	return true


## Next multiple of `step` in direction `dir` (an odd value from the cfg
## snaps to the nearest multiple on that side first).
static func _step(v: int, dir: int, step: int) -> int:
	if v % step != 0:
		return (floori(v / float(step)) + (1 if dir > 0 else 0)) * step
	return v + dir * step


func _scale_pct() -> int:
	return roundi(P.style.ui_scale * 100.0)


func _close() -> void:
	visible = false
	if _changed:
		P.library.set_sort(system, _sort, _order)
	if not _settings.is_empty():
		if not P.config.save_keys(_settings):
			message.emit("Could not save settings to %s" % P.config.path)
		_settings.clear()
	closed.emit()


func _value_text(kind: String) -> String:
	match kind:
		"sort": return SORT_LABELS.get(_sort, _sort)
		"order": return ORDER_LABELS.get(_order, _order)
		"button_guide": return "On" if P.style.show_button_guide else "Off"
		"taco_mode": return "%d%%" % P.style.taco_mode if P.style.taco_mode > 0 else "Off"
		"opacity": return "%d%%" % roundi(P.style.wallpaper_opacity * 100.0)
		"ui_scale": return "%d%%" % _scale_pct()
		"grid_columns":
			if P.style.grid_columns > 0:
				return str(P.style.grid_columns)
			return "Auto (%d)" % P.style.columns()
	return ""


func _draw() -> void:
	var W := size.x
	var H := P.style.ref_h(size)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	var fsz := P.style.fs(0.028, H)
	var row_h := fsz * 2.1
	var pw := minf(W * 0.95, P.style.u(0.48, P.style.ref_w(size)))
	var ph := row_h * (_rows.size() + 1.6)
	var panel := Rect2((W - pw) / 2.0, (size.y - ph) / 2.0, pw, ph)
	PDraw.rounded_box(self, panel, Color(P.style.panel, 0.98), P.style.u(0.02, H), P.style.u(0.02, H))
	var font := P.style.bold
	var title := "OPTIONS" if system == null else system.display_name().to_upper() + " OPTIONS"
	draw_string(font, Vector2(panel.position.x, panel.position.y + row_h * 0.75), title, HORIZONTAL_ALIGNMENT_CENTER, pw, fsz, P.style.text)
	var pad := pw * 0.05
	for i in _rows.size():
		var y := panel.position.y + row_h * (1.3 + i)
		var r := Rect2(panel.position.x + pad, y, pw - pad * 2.0, row_h * 0.85)
		var kind: String = _rows[i][0]
		var base := y + r.size.y / 2.0 + fsz * 0.36
		if kind == "header":
			var hfs := int(fsz * 0.8)
			draw_string(font, Vector2(r.position.x + pad * 0.6, base), _rows[i][1].to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, P.style.text_dim)
			var ly := y + r.size.y / 2.0
			var tw := font.get_string_size(_rows[i][1].to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x
			draw_line(Vector2(r.position.x + pad * 0.6 + tw + pad * 0.4, ly), Vector2(r.end.x - pad * 0.6, ly), Color(P.style.text_dim, 0.4), maxf(1.0, H * 0.0015))
			continue
		var sel := i == _cursor
		if sel:
			PDraw.rounded_box(self, r, P.style.list_selector, r.size.y / 2.0)
		var col := P.style.list_selected_text if sel else P.style.list_text
		draw_string(font, Vector2(r.position.x + pad * 0.6, base), _rows[i][1].to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, col)
		var value := _value_text(kind)
		if value != "":
			var txt := "‹  " + value.to_upper() + "  ›"
			draw_string(font, Vector2(r.position.x, base), txt, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - pad * 0.6, fsz, col)
