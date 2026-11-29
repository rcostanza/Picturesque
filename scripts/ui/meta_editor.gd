class_name PMetaEditor
extends Control
## ES-DE-style metadata editor for one game. Uses Godot's own focus navigation
## (ui_up/ui_down/ui_accept/ui_cancel), so keyboard and gamepad both work.
## Text fields: press Accept to start typing (on Android this opens the
## on-screen keyboard), Enter/Accept to finish.

signal closed(saved: bool)

var game: PGame

var _fields := {}  # tag -> Control
var _rating_label: Label
var _first: Control
var _save_btn: Button
var _initial_rating := 0.0


func open(g: PGame) -> void:
	game = g
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_fields.clear()
	_first = null  # must point at this dialog's field, not the previous one's
	_build()
	visible = true
	_focus_first()


func _on_focus_changed(c: Control) -> void:
	if visible and is_ancestor_of(c):
		P.sounds.play("scroll")


func _focus_first() -> void:
	# Wait until the new controls are laid out, then focus the first field.
	await get_tree().process_frame
	if visible and is_instance_valid(_first):
		_first.grab_focus()
	# Connected after the initial focus so opening the dialog doesn't "scroll".
	if not get_viewport().gui_focus_changed.is_connected(_on_focus_changed):
		get_viewport().gui_focus_changed.connect(_on_focus_changed)


func _build() -> void:
	var H := P.style.ref_h(get_parent_area_size())
	var fsz := P.style.fs(0.026, H)
	theme = _make_theme(fsz)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(minf(size.x * 0.95, P.style.u(0.62, P.style.ref_w(size))), 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(P.style.panel, 0.98)
	sb.set_corner_radius_all(int(P.style.u(0.02, H)))
	sb.set_content_margin_all(P.style.u(0.03, H))
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = int(P.style.u(0.02, H))
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(P.style.u(0.012, H)))
	panel.add_child(box)

	var title := Label.new()
	title.text = "EDIT METADATA"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", P.style.text)
	box.add_child(title)
	var sub := Label.new()
	sub.text = game.rel_path().get_file()
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", int(fsz * 0.8))
	sub.add_theme_color_override("font_color", P.style.text_dim)
	sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(sub)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", int(P.style.u(0.02, H)))
	grid.add_theme_constant_override("v_separation", int(P.style.u(0.01, H)))
	box.add_child(grid)

	_add_line(grid, "name", "Name", game.name)
	_add_desc(grid, game.desc)
	_add_rating(grid, game.rating)
	_add_line(grid, "releasedate", "Release date", _date_to_display(game.releasedate), "YYYY-MM-DD")
	_add_line(grid, "developer", "Developer", game.developer)
	_add_line(grid, "publisher", "Publisher", game.publisher)
	_add_line(grid, "genre", "Genre", game.genre)
	_add_line(grid, "players", "Players", game.players, "e.g. 1-2")
	var chk := CheckButton.new()
	chk.button_pressed = game.completed
	chk.text = ""
	_label(grid, "Completed")
	grid.add_child(chk)
	_fields["completed"] = chk

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", int(P.style.u(0.03, H)))
	box.add_child(buttons)
	_save_btn = Button.new()
	_save_btn.text = "SAVE"
	_save_btn.custom_minimum_size.x = P.style.u(0.12, P.style.ref_w(size))
	_save_btn.pressed.connect(_save)
	buttons.add_child(_save_btn)
	var cancel := Button.new()
	cancel.text = "CANCEL"
	cancel.custom_minimum_size.x = P.style.u(0.12, P.style.ref_w(size))
	cancel.pressed.connect(_cancel)
	buttons.add_child(cancel)
	_save_btn.focus_neighbor_right = cancel.get_path()
	cancel.focus_neighbor_left = _save_btn.get_path()
	# Wrap around: up from the first field goes to the buttons, down from the
	# buttons goes back to the first field.
	_first.focus_neighbor_top = _save_btn.get_path()
	_save_btn.focus_neighbor_bottom = _first.get_path()
	cancel.focus_neighbor_bottom = _first.get_path()
	_save_btn.focus_neighbor_top = chk.get_path()
	cancel.focus_neighbor_top = chk.get_path()

	# Centre once the container has its final size.
	panel.resized.connect(func() -> void: panel.position = (size - panel.size) / 2.0)


func _label(grid: GridContainer, text: String) -> void:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_color_override("font_color", P.style.text_dim)
	grid.add_child(l)


func _add_line(grid: GridContainer, tag: String, label: String, value: String, placeholder := "") -> void:
	_label(grid, label)
	var le := LineEdit.new()
	le.text = value
	le.placeholder_text = placeholder
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.select_all_on_focus = false
	grid.add_child(le)
	_fields[tag] = le
	if _first == null:
		_first = le


func _add_desc(grid: GridContainer, value: String) -> void:
	_label(grid, "Description")
	var te := TextEdit.new()
	te.text = value
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	te.custom_minimum_size.y = P.style.u(0.14, P.style.ref_h(get_parent_area_size()))
	# Let up/down leave the box at its first/last line, like the other fields.
	te.gui_input.connect(func(e: InputEvent) -> void:
		if e.is_action_pressed("ui_down") and te.get_caret_line() >= te.get_line_count() - 1:
			var n := te.find_valid_focus_neighbor(SIDE_BOTTOM)
			if n != null: n.grab_focus()
			te.accept_event()
		elif e.is_action_pressed("ui_up") and te.get_caret_line() == 0:
			var n := te.find_valid_focus_neighbor(SIDE_TOP)
			if n != null: n.grab_focus()
			te.accept_event())
	grid.add_child(te)
	_fields["desc"] = te


func _add_rating(grid: GridContainer, value: float) -> void:
	_label(grid, "Rating")
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 5.0
	slider.step = 0.5
	slider.value = roundf(value * 10.0) / 2.0
	_initial_rating = slider.value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	_rating_label = Label.new()
	_rating_label.custom_minimum_size.x = P.style.u(0.05, P.style.ref_w(get_parent_area_size()))
	_rating_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_rating_label)
	slider.value_changed.connect(func(v: float) -> void: _rating_label.text = "%.1f / 5" % v)
	_rating_label.text = "%.1f / 5" % slider.value
	grid.add_child(row)
	_fields["rating"] = slider


func _make_theme(fsz: int) -> Theme:
	var t := Theme.new()
	t.default_font = P.style.bold
	t.default_font_size = fsz
	var H := P.style.ref_h(get_parent_area_size())
	var normal := StyleBoxFlat.new()
	normal.bg_color = P.style.pill
	normal.set_corner_radius_all(int(P.style.u(0.008, H)))
	normal.set_content_margin_all(P.style.u(0.008, H))
	normal.content_margin_left = P.style.u(0.012, H)
	normal.content_margin_right = P.style.u(0.012, H)
	var focus := normal.duplicate() as StyleBoxFlat
	focus.draw_center = false
	focus.border_color = P.style.selector
	focus.set_border_width_all(maxi(2, int(P.style.u(0.003, H))))
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = P.style.pill.lightened(0.1)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = P.style.list_selector
	for type in ["LineEdit", "TextEdit", "Button", "CheckButton"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("focus", type, focus)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("read_only", type, normal)
		t.set_color("font_color", type, P.style.metadata)
		t.set_color("font_focus_color", type, P.style.list_selected_text)
		t.set_color("font_hover_color", type, P.style.list_selected_text)
		t.set_color("font_pressed_color", type, P.style.list_selected_text)
	t.set_color("font_placeholder_color", "LineEdit", Color(P.style.metadata, 0.35))
	t.set_color("caret_color", "LineEdit", P.style.selector)
	t.set_color("caret_color", "TextEdit", P.style.selector)
	t.set_color("font_color", "Label", P.style.metadata)
	var slider_focus := focus.duplicate() as StyleBoxFlat
	slider_focus.set_content_margin_all(0)
	t.set_stylebox("focus", "HSlider", slider_focus)
	var track := StyleBoxFlat.new()
	track.bg_color = P.style.pill.lightened(0.15)
	track.set_corner_radius_all(4)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = P.style.metadata
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	return t


func _unhandled_input(e: InputEvent) -> void:
	if not visible:
		return
	# Safety net: if focus was lost (e.g. clicked away), any direction or
	# button press brings it back to the first field instead of doing nothing.
	if get_viewport().gui_get_focus_owner() == null and is_instance_valid(_first):
		if e.is_action_pressed("ui_up") or e.is_action_pressed("ui_down") or e.is_action_pressed("ui_accept"):
			get_viewport().set_input_as_handled()
			_first.grab_focus()
			return
	if e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_cancel()
	elif e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_START:
		# Start = save, like confirming a dialog
		get_viewport().set_input_as_handled()
		_save()


func _save() -> void:
	var date := _date_from_display((_fields["releasedate"] as LineEdit).text.strip_edges())
	if date == "?":
		var le: LineEdit = _fields["releasedate"]
		le.grab_focus()
		le.modulate = Color(1, 0.5, 0.5)
		return
	var values := {
		"name": (_fields["name"] as LineEdit).text.strip_edges(),
		"desc": (_fields["desc"] as TextEdit).text.strip_edges(),
		"rating": (_fields["rating"] as HSlider).value / 5.0,
		"releasedate": date,
		"developer": (_fields["developer"] as LineEdit).text.strip_edges(),
		"publisher": (_fields["publisher"] as LineEdit).text.strip_edges(),
		"genre": (_fields["genre"] as LineEdit).text.strip_edges(),
		"players": (_fields["players"] as LineEdit).text.strip_edges(),
		"completed": (_fields["completed"] as CheckButton).button_pressed,
	}
	if values["name"] == "":
		values["name"] = game.media_stem().get_file()
	# Only write what actually changed.
	var current := {
		"name": game.name, "desc": game.desc, "rating": game.rating, "releasedate": game.releasedate,
		"developer": game.developer, "publisher": game.publisher, "genre": game.genre,
		"players": game.players, "completed": game.completed,
	}
	var changed := {}
	for k: String in values:
		var a: Variant = values[k]
		var b: Variant = current[k]
		if k == "rating":
			# Only when the slider was moved (it rounds to half stars).
			if absf((_fields["rating"] as HSlider).value - _initial_rating) > 0.001:
				changed[k] = a
		elif a != b:
			changed[k] = a
	visible = false
	P.sounds.play("select")
	if not changed.is_empty():
		P.library.save_metadata(game, changed)
	closed.emit(not changed.is_empty())


func _cancel() -> void:
	P.sounds.play("back")
	visible = false
	closed.emit(false)


## ES-DE stores 19940801T000000; show 1994-08-01.
static func _date_to_display(es: String) -> String:
	if es.length() < 8:
		return es.substr(0, 4) if es.length() >= 4 else ""
	var y := es.substr(0, 4)
	var m := es.substr(4, 2)
	var d := es.substr(6, 2)
	return "%s-%s-%s" % [y, m, d]


## "" -> "", "1994" / "1994-08" / "1994-08-01" -> ES-DE format, "?" when invalid.
static func _date_from_display(s: String) -> String:
	if s == "":
		return ""
	var parts := s.replace("/", "-").split("-", false)
	if parts.is_empty() or parts.size() > 3:
		return "?"
	var y := parts[0]
	var m := parts[1] if parts.size() > 1 else "01"
	var d := parts[2] if parts.size() > 2 else "01"
	if not (y.is_valid_int() and m.is_valid_int() and d.is_valid_int()):
		return "?"
	var yi := y.to_int()
	var mi := m.to_int()
	var di := d.to_int()
	if yi < 1950 or yi > 2100 or mi < 1 or mi > 12 or di < 1 or di > 31:
		return "?"
	return "%04d%02d%02dT000000" % [yi, mi, di]
