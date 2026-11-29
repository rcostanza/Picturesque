class_name PGamelistView
extends Control
## Canvas "textlist" gamelist: media + metadata pills + description on one
## side, game list on the other. In portrait the detail column sits on top
## (laid out as if it were the left half of a landscape screen) and the game
## list fills the space below it.

signal closed
signal launch_requested(game: PGame)
signal options_requested(game: PGame)

const ROUNDED := preload("res://shaders/rounded.gdshader")

var system: PSystem

var _list: PTextList
var _media: TextureRect
var _media_mat: ShaderMaterial
var _logo: TextureRect
var _desc_clip: Control
var _desc: Label
var _meta: Control
var _media_timer: Timer
var _desc_tween: Tween
var _shown_game: PGame
var _media_box := Rect2()
var _logo_box := Rect2()
# Detail column geometry, set in _layout. Its x fractions (0 .. 0.5 of a
# landscape screen) map to _x(f) = _dx + _dsx * f; y fractions are of _R.
var _portrait := false
var _dx := 0.0
var _dsx := 0.0
var _R := 0.0  # reference height of the detail column
var _wref := 0.0  # reference width for sizes given as a fraction of width


func _ready() -> void:
	_meta = Control.new()
	_meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meta.draw.connect(_draw_meta)
	add_child(_meta)

	_media = TextureRect.new()
	_media.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_media.stretch_mode = TextureRect.STRETCH_SCALE
	_media.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_media_mat = ShaderMaterial.new()
	_media_mat.shader = ROUNDED
	_media.material = _media_mat
	add_child(_media)

	_logo = TextureRect.new()
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_logo)

	_desc_clip = Control.new()
	_desc_clip.visible = P.style.show_description
	_desc_clip.clip_contents = true
	_desc_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Also fires when the whole game list is hidden/shown (Godot propagates
	# visibility_changed to visible descendants), so the scroll stops off-screen.
	_desc_clip.visibility_changed.connect(_restart_desc_scroll)
	add_child(_desc_clip)
	_desc = Label.new()
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.add_theme_font_override("font", P.style.regular)
	_desc.add_theme_color_override("font_color", P.style.metadata)
	_desc_clip.add_child(_desc)

	_list = PTextList.new()
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_list)

	_media_timer = Timer.new()
	_media_timer.one_shot = true
	_media_timer.wait_time = 0.06
	_media_timer.timeout.connect(_load_media)
	add_child(_media_timer)
	resized.connect(_layout)


func open(s: PSystem) -> void:
	system = s
	_layout()  # the metadata block height depends on the kind of gamelist
	_list.set_games(s.games, null, s.cursor)
	_logo.texture = null
	var logo_path := PMedia.find_named(P.style.system_logos, s.id, ["svg", "png", "webp"])
	if logo_path != "":
		var want := Vector2i(int(_logo_box.size.x * _px_scale()), int(_logo_box.size.y * _px_scale()))
		P.media.request(logo_path, want, func(tex: Texture2D) -> void:
			if system == s:
				_logo.texture = tex)
	_on_selection_changed(true)


## Called when the open system was reloaded from disk (another device changed it).
func refresh_games() -> void:
	if system == null:
		return
	var keep := _list.current()
	var keep_path := keep.path if keep != null else ""
	var match_game: PGame = null
	for g in system.games:
		if g.path == keep_path and (keep == null or g.system.id == keep.system.id):
			match_game = g
			break
	_list.set_games(system.games, match_game, _list.cursor)
	_on_selection_changed(true)


func _px_scale() -> float:
	return get_viewport().get_final_transform().get_scale().y if is_inside_tree() else 1.0


## Vertical extent of the metadata block (pills + description) as (top, height).
## It keeps its bottom edge and grows upwards with ui_scale; the media box above
## it shrinks to make room. The description box keeps its height (a bigger font
## just shows fewer lines and scrolls).
func _meta_block(H: float) -> Vector2:
	var s := P.style.ui_scale
	var show_desc := _shows_desc()
	var h := (0.2615 * s + 0.133) if show_desc else 0.2595 * s
	h -= _row_shift() * s
	# Sit just above the system logo (0.829 at ui_scale 100), so the media box
	# gets all the height the left column has to spare.
	var bottom := minf(0.829, _logo_bottom() - 0.12 - 0.011)
	return Vector2(H * (bottom - h), H * h)


## Pill row pitch of the metadata block.
const ROW_PITCH := 0.0515


## The first pill row names the platform, so it is only shown in gamelists that
## mix platforms (collections). A single-platform gamelist drops it: the list
## already shows the game name, and the rows below move up.
func _shows_platform_row() -> bool:
	return system != null and system.is_collection


## How far (unscaled, fraction of screen height) the pill rows move up.
func _row_shift() -> float:
	return 0.0 if _shows_platform_row() else ROW_PITCH


## Bottom of the system logo box as a fraction of screen height, kept above the help bar.
func _logo_bottom() -> float:
	if _portrait:
		return 0.985  # the game list, not the help bar, is below it
	return minf(0.96, 1.005 - 0.045 * P.style.ui_scale)


## The description box; left out in portrait so the game list can move up.
func _shows_desc() -> bool:
	return P.style.show_description and not _portrait


func _x(f: float) -> float:
	return _dx + _dsx * f


## Game list background panel.
func _list_panel() -> Rect2:
	var W := size.x
	var H := size.y
	if _portrait:
		var help_h := P.style.u(0.045, _R) if P.style.show_button_guide else 0.0
		var m := W * 0.022
		# Right below the metadata pills (portrait drops the logo, badges and description)
		var block := _meta_block(_R)
		var top := block.x + block.y + P.style.u(0.016, _R)
		return Rect2(m, top, W - m * 2.0, maxf(_R * 0.1, H - help_h - _R * 0.012 - top))
	# centre 0.735 0.4965, size 0.444 x 0.8417
	var list_cx := 0.265 if P.style.flipped else 0.735
	return Rect2(W * (list_cx - 0.222), H * (0.4965 - 0.42085), W * 0.444, H * 0.8417 - _help_extra(H))


## How much taller than normal the help bar is; the list panel gives way to it.
func _help_extra(H: float) -> float:
	if not P.style.show_button_guide:
		return 0.0
	return maxf(0.0, P.style.u(0.045, H) - H * 0.045)


func _layout() -> void:
	var W := size.x
	_portrait = P.style.is_portrait(size)
	_R = P.style.ref_h(size)
	_wref = P.style.ref_w(size)
	if _portrait:
		_dx = 0.0
		_dsx = W * 2.0
	else:
		_dx = W * 0.5 if P.style.flipped else 0.0
		_dsx = W
	var H := _R
	# Game list (Canvas 16:9 small: pos 0.5413 0.1057, size 0.3958 0.785,
	# i.e. inset 0.0283 / 0.0199 x 0.0296 / 0.0271 in its panel)
	var panel := _list_panel()
	_list.position = panel.position + Vector2(_wref * 0.0283, H * 0.0296)
	_list.size = Vector2(panel.size.x - _wref * 0.0482, panel.size.y - H * 0.0567)
	_list.configure(Vector2(_wref, H))
	var block := _meta_block(H)
	# Media box: from 0.07 down to just above the metadata block, max 0.449 wide
	# (0.07 .. 0.553 at ui_scale 100 without the description)
	var media_bottom := block.x - P.style.u(0.016, H)
	_media_box = Rect2(_x(0.25 - 0.2245), H * 0.07, _dsx * 0.449, maxf(H * 0.05, media_bottom - H * 0.07))
	# System logo centred at (0.25, 0.9), max 0.1875 x 0.12, kept above the help bar
	var logo_bottom := H * _logo_bottom()
	_logo_box = Rect2(_x(0.25 - 0.09375), logo_bottom - H * 0.12, _dsx * 0.1875, H * 0.12)
	_logo.position = _logo_box.position
	_logo.size = _logo_box.size
	_logo.modulate = P.style.logo_tint
	_logo.visible = not _portrait
	_desc_clip.visible = _shows_desc() and _list.current() != null and _list.current().shows_metadata()
	# Description: inside its pill, below the five pill rows
	_desc_clip.position = Vector2(_x(0.25 - 0.215), block.x + P.style.u(0.2615 - _row_shift(), H))
	_desc_clip.size = Vector2(_dsx * 0.43, H * 0.122)
	var dfs := P.style.fs(0.024, H)
	_desc.add_theme_font_size_override("font_size", dfs)
	_desc.add_theme_constant_override("line_spacing", int(dfs * 0.25))
	_desc.size = Vector2(_desc_clip.size.x, 0)
	_desc.position = Vector2.ZERO
	_meta.size = size
	_meta.queue_redraw()
	_fit_media()
	queue_redraw()


func _draw() -> void:
	PDraw.rounded_box(self, _list_panel(), P.style.panel, _R * 0.022, _R * 0.02)


# ------------------------------------------------------------- metadata

func _draw_meta() -> void:
	var g := _list.current()
	if g == null or not g.shows_metadata():
		return
	var H := _R
	var fsz := P.style.fs(0.024, H)
	var show_desc := _shows_desc()
	var pill_h := P.style.u(0.04, H)
	var rad := P.style.u(0.0065, H)
	var col := P.style.metadata
	var pill := P.style.pill
	var font := P.style.bold
	var icon_s := fsz * 1.0
	var text_pad := P.style.u(0.0223, _wref)  # pill edge -> text, room for the icon

	# Outer backdrop behind all pills + description (Canvas metadata background)
	var block := _meta_block(H)
	var top := block.x
	PDraw.rounded_box(_meta, Rect2(_x(0.02), top, _dsx * 0.46, block.y), Color(0, 0, 0, 0.22), P.style.u(0.016, H))

	# Row centres below the block top, one pill row every ~0.0515
	var shift := _row_shift()
	var rows := [0.026, 0.077 - shift, 0.129 - shift, 0.18 - shift, 0.2315 - shift]
	var show_rating := P.style.show_rating
	# Rating pill: 0.026 .. 0.1365, wider when the bigger stars no longer fit
	var stars_w := fsz * 0.95 * 1.05 * 5.0
	var rating_x1 := maxf(0.1365, 0.026 + (stars_w + P.style.u(0.02, _wref)) / _dsx)
	# [x0, x1, row, icon, value]
	var cells := [
		[rating_x1 + 0.0135 if show_rating else 0.026, 0.474, 1, "genre", _or(g.genre, "Unknown")],
		[0.026, 0.474, 2, "calendar", _or(g.release_year_month(), "Unknown")],
		[0.026, 0.2445, 3, "chip", _or(g.developer, "Unknown")],
		[0.2555, 0.474, 3, "news", _or(g.publisher, "Unknown")],
		[0.026, 0.2445, 4, "clock", _playtime(g.playtime)],
		[0.2555, 0.474, 4, "lastplayed", _relative_time(g.lastplayed)],
	]
	if _shows_platform_row():
		cells.push_front([0.026, 0.474, 0, "gamepad", g.system.display_name()])
	for c in cells:
		var cy: float = top + P.style.u(rows[c[2]], H)
		var x0: float = _x(c[0])
		var x1: float = _x(c[1])
		PDraw.rounded_box(_meta, Rect2(x0, cy - pill_h / 2.0, x1 - x0, pill_h), pill, rad)
		var tx: float = x0 + text_pad
		PDraw.icon(_meta, c[3], Vector2(tx - P.style.u(0.0145, _wref), cy), icon_s, col)
		var div_x: float = tx - P.style.u(0.0045, _wref)
		_meta.draw_line(Vector2(div_x, cy - pill_h * 0.3), Vector2(div_x, cy + pill_h * 0.3), Color(col, 0.5), 1.5)
		var tl := TextLine.new()
		tl.add_string(c[4], font, fsz)
		tl.width = maxf(0.0, x1 - tx - P.style.u(0.004, _wref))
		tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tl.draw(_meta.get_canvas_item(), Vector2(tx, cy - tl.get_size().y / 2.0), col)
	# Rating stars in their own pill on the second row
	if show_rating:
		var ry := top + P.style.u(rows[1], H)
		PDraw.rounded_box(_meta, Rect2(_x(0.026), ry - pill_h / 2.0, _dsx * (rating_x1 - 0.026), pill_h), pill, rad)
		PDraw.rating(_meta, Vector2(_x((0.026 + rating_x1) / 2.0), ry), fsz * 0.95, g.rating, col)
	# Description box (its text clip is placed in _layout)
	if show_desc:
		PDraw.rounded_box(_meta, Rect2(_x(0.026), top + P.style.u(0.2545 - shift, H), _dsx * 0.448, H * 0.133), pill, rad)
	# Badges (left side, below the block: 0.891 / 0.875 at ui_scale 100)
	var bx := _x(0.028) + fsz
	var by := top + block.y + P.style.u(0.062 if show_desc else 0.046, H)
	var badges := []
	if _portrait:
		return  # no room below the pills: the game list starts there
	if g.favorite: badges.append("favorite")
	if g.completed: badges.append("check")
	if g.broken: badges.append("broken")
	for b in badges:
		PDraw.icon(_meta, b, Vector2(bx, by), fsz * 1.7, P.style.text)
		bx += fsz * 2.2


static func _or(s: String, d: String) -> String:
	return s if s.strip_edges() != "" else d


## 1h23m / 23m; anything under a minute counts as 1m; "Never" when unplayed.
static func _playtime(secs: int) -> String:
	if secs <= 0:
		return "Never"
	var minutes := ceili(secs / 60.0)
	if minutes < 60:
		return "%dm" % minutes
	return "%dh%02dm" % [minutes / 60, minutes % 60]


static func _relative_time(es: String) -> String:
	if es.length() < 15:
		return "Never"
	var d := {
		"year": es.substr(0, 4).to_int(), "month": es.substr(4, 2).to_int(), "day": es.substr(6, 2).to_int(),
		"hour": es.substr(9, 2).to_int(), "minute": es.substr(11, 2).to_int(), "second": es.substr(13, 2).to_int(),
	}
	var then := Time.get_unix_time_from_datetime_dict(d)
	var now := Time.get_unix_time_from_datetime_dict(Time.get_datetime_dict_from_system())
	var diff := int(now - then)
	if diff < 60:
		return "Just now"
	if diff < 3600:
		var m := diff / 60
		return "1 minute ago" if m == 1 else "%d minutes ago" % m
	if diff < 86400:
		var h := diff / 3600
		return "1 hour ago" if h == 1 else "%d hours ago" % h
	var days := diff / 86400
	if days < 2:
		return "1 day ago"
	if days < 60:
		return "%d days ago" % days
	return "%04d-%02d-%02d" % [d["year"], d["month"], d["day"]]


# ------------------------------------------------------------- selection

func _on_selection_changed(immediate := false) -> void:
	var g := _list.current()
	if system != null:
		system.cursor = _list.cursor
	_meta.queue_redraw()
	_desc_clip.visible = _shows_desc() and g != null and g.shows_metadata()
	_desc.text = g.desc if g != null else ""
	_desc.position.y = 0
	_restart_desc_scroll()
	if g != _shown_game:
		_shown_game = g
		_media.texture = null
		if immediate:
			_load_media()
		else:
			_media_timer.start()


func _load_media() -> void:
	var g := _list.current()
	if g == null:
		return
	var path := P.media.find_image(g, P.style.gamelist_media)
	if path == "":
		_media.texture = null
		return
	var sc := _px_scale()
	var want := Vector2i(int(_media_box.size.x * sc), int(_media_box.size.y * sc))
	P.media.request(path, want, func(tex: Texture2D) -> void:
		if _list.current() == g:
			_media.texture = tex
			_fit_media())


func _fit_media() -> void:
	var tex := _media.texture
	if tex == null:
		return
	var ts := Vector2(tex.get_size())
	var s := minf(_media_box.size.x / ts.x, _media_box.size.y / ts.y)
	var fitted := ts * s
	_media.size = fitted
	_media.position = _media_box.position + (_media_box.size - fitted) / 2.0
	_media_mat.set_shader_parameter("rect_size", fitted)
	_media_mat.set_shader_parameter("radius", _R * 0.0055)


func _restart_desc_scroll() -> void:
	if _desc_tween != null:
		_desc_tween.kill()
		_desc_tween = null
	_desc.position.y = 0
	_desc.modulate.a = 1.0
	_desc.reset_size.call_deferred()
	_start_desc_scroll.call_deferred()


func _start_desc_scroll() -> void:
	# A looping tween on a hidden label still forces a full redraw every frame
	# (low-processor mode), so only animate what is actually on screen.
	# Can be queued twice (selection change + visibility_changed): never stack tweens.
	if _desc_tween != null:
		_desc_tween.kill()
		_desc_tween = null
	if not _desc_clip.is_visible_in_tree():
		return
	_desc.size.x = _desc_clip.size.x
	var overflow := _desc.get_combined_minimum_size().y - _desc_clip.size.y
	if overflow <= 2.0:
		return
	var line_h := float(_desc.get_line_height())
	_desc_tween = create_tween().set_loops()
	_desc_tween.tween_interval(8.0)
	_desc_tween.tween_property(_desc, "position:y", -overflow, overflow / line_h * 1.6)
	_desc_tween.tween_interval(4.0)
	_desc_tween.tween_property(_desc, "modulate:a", 0.0, 0.4)
	_desc_tween.tween_property(_desc, "position:y", 0.0, 0.0)
	_desc_tween.tween_property(_desc, "modulate:a", 1.0, 0.4)


# ------------------------------------------------------------- input

func handle(action: String) -> bool:
	var moved := false
	match action:
		"p_up": moved = _list.move(-1)
		"p_down": moved = _list.move(1)
		"p_left", "p_page_up": moved = _list.move(-_list.visible_rows(), false)
		"p_right", "p_page_down": moved = _list.move(_list.visible_rows(), false)
		"p_home": moved = _list.move(-_list.cursor, false)
		"p_end": moved = _list.move(_list.games.size(), false)
		"p_random":
			if _list.games.size() > 1:
				_list.cursor = randi() % _list.games.size()
				_list.queue_redraw()
				moved = true
		"p_back":
			P.sounds.play("back")
			closed.emit()
			return true
		"p_menu":
			P.sounds.play("select")
			options_requested.emit(_list.current())
			return true
		"p_accept":
			var g := _list.current()
			if g != null:
				P.sounds.play("launch")
				launch_requested.emit(g)
			return true
		"p_favorite":
			var g := _list.current()
			if g != null:
				P.sounds.play("favorite")
				P.library.toggle_favorite(g)
				var list: Array[PGame] = system.games
				_list.set_games(list, g, _list.cursor)
				moved = true
		_:
			return false
	if moved:
		if action != "p_favorite":
			P.sounds.play("scroll")
		_on_selection_changed()
	return true


func current_game() -> PGame:
	return _list.current()
