class_name PSystemView
extends Control
## Canvas-style grid of system "capsule" images.

signal opened(system: PSystem)

const ROUNDED := preload("res://shaders/rounded.gdshader")

var entries: Array[PSystem] = []
var cursor := 0

var _tiles: Array[Control] = []
var _grid: Control
var _frame: Control
var _scroll := 0.0
var _scroll_target := 0.0
var _material: ShaderMaterial
var _cell := 0.0
var _tile := 0.0
var _grid_x := 0.0
var _grid_top := 0.0


func _ready() -> void:
	clip_contents = true
	_grid = Control.new()
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_grid)
	_frame = Control.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.draw.connect(_draw_frame)
	_grid.add_child(_frame)
	_material = ShaderMaterial.new()
	_material.shader = ROUNDED
	resized.connect(_layout)


func set_entries(list: Array[PSystem], keep_id := "") -> void:
	var current_id := keep_id
	if current_id == "" and cursor < entries.size():
		current_id = entries[cursor].id
	entries = list
	for t in _tiles:
		t.queue_free()
	_tiles.clear()
	for s in entries:
		_tiles.append(_make_tile(s))
	cursor = 0
	for i in entries.size():
		if entries[i].id == current_id:
			cursor = i
	_layout()
	_scroll = _scroll_target
	_apply_scroll()
	queue_redraw()


func _make_tile(s: PSystem) -> Control:
	var tile := Control.new()
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.set_meta("system", s)
	var fallback := Label.new()
	fallback.name = "Fallback"
	fallback.text = s.display_name()
	fallback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback.add_theme_font_override("font", P.style.bold)
	fallback.add_theme_color_override("font_color", P.style.text)
	fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	tile.add_child(fallback)
	var img := TextureRect.new()
	img.name = "Image"
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.material = _material
	img.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	tile.add_child(img)
	tile.draw.connect(_draw_tile_bg.bind(tile))
	_grid.add_child(tile)
	_grid.move_child(_frame, -1)
	var path := PMedia.find_named(P.style.system_icons, s.id, ["webp", "png", "jpg", "jpeg", "svg"])
	if path != "":
		P.media.request(path, Vector2i(0, 0) if not path.ends_with(".svg") else Vector2i(512, 512), func(tex: Texture2D) -> void:
			if is_instance_valid(img) and tex != null:
				img.texture = tex
				fallback.visible = false)
	return tile


func _draw_tile_bg(tile: Control) -> void:
	var r := Rect2(Vector2.ZERO, tile.size)
	PDraw.rounded_box(tile, r, Color(0.16, 0.16, 0.16, 0.9), _tile * P.style.tile_radius * 2.0, _tile * 0.03)


func _layout() -> void:
	if size.x <= 0:
		return
	var cols := P.style.columns()
	var grid_w := size.x * 0.975
	_cell = grid_w / cols
	_tile = _cell * 0.9
	_grid_x = (size.x - grid_w) / 2.0
	_grid_top = P.style.ref_h(size) * 0.12
	var radius := _tile * P.style.tile_radius * 2.0
	_material.set_shader_parameter("rect_size", Vector2(_tile, _tile))
	_material.set_shader_parameter("radius", radius)
	for i in _tiles.size():
		var t := _tiles[i]
		var col := i % cols
		var row := i / cols
		t.size = Vector2(_tile, _tile)
		t.pivot_offset = t.size / 2.0
		t.position = Vector2(_grid_x + col * _cell + (_cell - _tile) / 2.0, _grid_top + row * _cell + (_cell - _tile) / 2.0)
		var fb: Label = t.get_node("Fallback")
		fb.add_theme_font_size_override("font_size", P.style.fs(0.03, P.style.ref_h(size)))
	_update_selection()
	_update_scroll_target()


func _update_selection() -> void:
	for i in _tiles.size():
		var t := _tiles[i]
		var sel := i == cursor
		t.scale = Vector2.ONE * (1.05 if sel else 1.0)
		t.modulate = Color(1, 1, 1, 1) if sel else Color(0.9, 0.9, 0.9, 0.95)
		t.z_index = 1 if sel else 0
	_frame.z_index = 2
	# Keep the frame Control over the selected tile: Godot culls a Control's
	# drawing to its own rect, so a fixed full-view frame would vanish for
	# tiles scrolled below the first screen (e.g. collections with 3 columns).
	if cursor < _tiles.size():
		var t := _tiles[cursor]
		var s := t.size * t.scale
		var bw := _frame_width()
		var r := Rect2(t.position + t.size / 2.0 - s / 2.0, s).grow(bw)
		_frame.position = r.position
		_frame.size = r.size
	_frame.queue_redraw()
	queue_redraw()


func _frame_width() -> float:
	return maxf(3.0, _tile * 0.018)


func _draw_frame() -> void:
	if cursor >= _tiles.size():
		return
	var bw := _frame_width()
	var r := Rect2(Vector2.ZERO, _frame.size).grow(-bw * 0.5)
	PDraw.outline_box(_frame, r, P.style.selector, _tile * P.style.tile_radius * 2.0 * 1.05 + bw * 0.5, bw)


func _update_scroll_target() -> void:
	var cols := P.style.columns()
	var rows := ceili(float(entries.size()) / cols)
	var row := cursor / cols
	var visible_h := size.y - P.style.ref_h(size) * 0.28  # 0.72 of the height in landscape
	var content_h := rows * _cell
	var max_scroll := maxf(0.0, content_h - visible_h)
	# Keep the selected row roughly in the middle of the grid area.
	var target := row * _cell + _cell / 2.0 - visible_h / 2.0
	_scroll_target = clampf(target, 0.0, max_scroll)


func _process(delta: float) -> void:
	if absf(_scroll - _scroll_target) > 0.5:
		_scroll = lerpf(_scroll, _scroll_target, minf(1.0, delta * 14.0))
		_apply_scroll()
	elif _scroll != _scroll_target:
		_scroll = _scroll_target
		_apply_scroll()


func _apply_scroll() -> void:
	_grid.position.y = -_scroll


func _draw() -> void:
	# Game count, bottom left (Canvas: gamepad icon + number)
	if cursor >= entries.size():
		return
	var s := entries[cursor]
	var R := P.style.ref_h(size)
	var fsz := P.style.fs(0.036, R)
	var y := size.y - P.style.u(0.048, R)
	var x := size.x * 0.03
	PDraw.icon(self, "games", Vector2(x + fsz * 0.55, y), fsz * 0.95, Color(P.style.text, 0.8))
	var count := str(s.game_count()) if s.loaded else "…"
	draw_string(P.style.bold, Vector2(x + fsz * 1.2, y + fsz * 0.36), count, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(P.style.text, 0.8))


func move(dir: Vector2i) -> bool:
	if entries.is_empty():
		return false
	var cols := P.style.columns()
	var n := entries.size()
	var next := cursor
	if dir.x != 0:
		next = wrapi(cursor + dir.x, 0, n)
	elif dir.y != 0:
		next = cursor + dir.y * cols
		if next < 0 or next >= n:
			# Wrap vertically within the column (or to the last item).
			if dir.y > 0:
				next = cursor % cols
			else:
				var last_row_start := ((n - 1) / cols) * cols
				next = mini(last_row_start + cursor % cols, n - 1)
	if next == cursor:
		return false
	cursor = next
	_update_selection()
	_update_scroll_target()
	return true


func select_id(id: String) -> void:
	for i in entries.size():
		if entries[i].id == id:
			cursor = i
			_update_selection()
			_update_scroll_target()
			_scroll = _scroll_target
			_apply_scroll()
			return


func current() -> PSystem:
	return entries[cursor] if cursor < entries.size() else null


func random_pick() -> void:
	if entries.size() > 1:
		cursor = randi() % entries.size()
		_update_selection()
		_update_scroll_target()


func handle(action: String) -> bool:
	var before := cursor
	match action:
		"p_up": move(Vector2i(0, -1))
		"p_down": move(Vector2i(0, 1))
		"p_left", "p_prev_system": move(Vector2i(-1, 0))
		"p_right", "p_next_system": move(Vector2i(1, 0))
		"p_page_up":
			cursor = 0
			_update_selection(); _update_scroll_target()
		"p_page_down":
			cursor = maxi(0, entries.size() - 1)
			_update_selection(); _update_scroll_target()
		"p_random":
			random_pick()
		"p_accept":
			var s := current()
			if s != null and s.loaded:
				P.sounds.play("select")
				opened.emit(s)
			return true
		_:
			return false
	if cursor != before:
		P.sounds.play("systembrowse")
		queue_redraw()
	return true


func refresh() -> void:
	queue_redraw()
