extends Control
## Root controller: builds the UI, routes input, handles launching.

const DIR_ACTIONS := ["p_up", "p_down", "p_left", "p_right", "p_page_up", "p_page_down"]
const BUTTON_ACTIONS := ["p_accept", "p_back", "p_favorite", "p_random", "p_menu", "p_quit", "p_fullscreen", "p_home", "p_end", "p_rescan", "p_prev_system", "p_next_system"]
const REPEAT_DELAY := 0.38
const REPEAT_RATE := 0.075
const REPEAT_RATE_FAST := 0.035

var _bg: ColorRect
var _wallpaper: TextureRect
var _content: Control
var _systems: PSystemView
var _gamelist: PGamelistView
var _help: PHelpBar
var _clock: Label
var _toast: Label
var _options: POptionsMenu
var _launch_overlay: ColorRect
var _launch_logo: TextureRect
var _launch_name: Label
var _launch_title: Label
var _launch_tween: Tween
var _editor: PMetaEditor

var _view := "systems"
var _hold := {}  # action -> [held_time, next_fire]
var _input_block_until := 0
var _quit_armed_until := 0
var _quit_chord_was := false
var _startup_reported := false


func _ready() -> void:
	DisplayServer.window_set_title("Picturesque")
	if not P.config.get_value("general", "fullscreen"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		_reassert_fullscreen()
	_build_ui()
	P.library.all_loaded.connect(_on_all_loaded)
	P.library.system_changed.connect(_on_system_changed)
	P.library.collections_changed.connect(_on_collections_changed)
	P.launcher.game_started.connect(_on_game_started)
	P.launcher.game_finished.connect(_on_game_finished)
	P.launcher.launch_failed.connect(_on_launch_failed)
	get_tree().root.size_changed.connect(_layout)
	_layout()
	P.library.start()
	# Parse the ES-DE launch configuration in the background so the first launch is instant.
	WorkerThreadPool.add_task(P.launcher.ensure_loaded, false, "launcher config")
	if OS.get_name() == "Android" and not "android.permission.MANAGE_EXTERNAL_STORAGE" in OS.get_granted_permissions():
		# Opens the "All files access" settings page; restart after granting it.
		OS.request_permissions()
		_show_toast("Grant \"All files access\", then restart Picturesque", 10.0)
	elif not P.config.loaded and str(P.config.get_value("paths", "esde_home")) == "":
		_show_toast("ES-DE not found and no picturesque.cfg (looked for %s)" % P.config.path, 8.0)


## Desktop Linux window managers (GNOME/Mutter, KWin...) often turn the fullscreen request
## made at window creation, before the window is mapped, into a plain maximize. Ask again once
## the window is actually up. Gamescope already handles this, so it's left alone.
func _reassert_fullscreen() -> void:
	if OS.get_name() != "Linux" or OS.has_environment("GAMESCOPE_WAYLAND_DISPLAY"):
		return
	await get_tree().create_timer(0.25).timeout
	var screen := DisplayServer.window_get_current_screen()
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN \
			and DisplayServer.window_get_size() == DisplayServer.screen_get_size(screen):
		return
	# Godot may believe it's already fullscreen while the WM only maximized it, which
	# would make a plain set_mode a no-op: drop to windowed first so the request is re-sent.
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _build_ui() -> void:
	_bg = ColorRect.new()
	_bg.color = P.style.background
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)

	_content = Control.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.clip_contents = true
	add_child(_content)

	_wallpaper = TextureRect.new()
	_wallpaper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_wallpaper.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_wallpaper.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wallpaper.modulate.a = P.style.wallpaper_opacity
	_wallpaper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_wallpaper)
	if P.style.wallpaper != "":
		P.media.request(P.style.wallpaper, Vector2i(0, 0), func(tex: Texture2D) -> void: _wallpaper.texture = tex)

	_systems = PSystemView.new()
	_systems.set_anchors_preset(Control.PRESET_FULL_RECT)
	_systems.opened.connect(_open_system)
	_content.add_child(_systems)

	_gamelist = PGamelistView.new()
	_gamelist.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gamelist.visible = false
	_gamelist.closed.connect(_close_system)
	_gamelist.launch_requested.connect(_launch)
	_gamelist.options_requested.connect(_open_options)
	_content.add_child(_gamelist)

	_help = PHelpBar.new()
	_help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help.visible = P.style.show_button_guide
	_content.add_child(_help)

	_clock = Label.new()
	_clock.add_theme_font_override("font", P.style.bold)
	_clock.add_theme_color_override("font_color", P.style.text_dim)
	_content.add_child(_clock)
	var t := Timer.new()
	t.wait_time = 1.0
	t.autostart = true
	t.timeout.connect(_update_clock)
	add_child(t)
	_update_clock()

	_toast = Label.new()
	_toast.add_theme_font_override("font", P.style.bold)
	_toast.add_theme_color_override("font_color", Color.WHITE)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	_toast.z_index = 11
	_content.add_child(_toast)

	_build_launch_overlay()

	_options = POptionsMenu.new()
	_options.set_anchors_preset(Control.PRESET_FULL_RECT)
	_options.visible = false
	# The system grid raises the selected tile with z_index; stay above it.
	_options.z_index = 10
	_options.closed.connect(_on_options_closed)
	_options.edit_requested.connect(_open_editor)
	_options.setting_changed.connect(_on_setting_changed)
	_options.message.connect(func(t: String) -> void: _show_toast(t, 4.0))
	_content.add_child(_options)

	_editor = PMetaEditor.new()
	_editor.set_anchors_preset(Control.PRESET_FULL_RECT)
	_editor.visible = false
	_editor.z_index = 10
	_editor.closed.connect(_on_editor_closed)
	_content.add_child(_editor)

	_update_help()


func _build_launch_overlay() -> void:
	_launch_overlay = ColorRect.new()
	_launch_overlay.color = Color(0, 0, 0, 0.8)
	_launch_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_launch_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_launch_overlay.visible = false
	_launch_overlay.z_index = 10
	_content.add_child(_launch_overlay)
	_launch_logo = TextureRect.new()
	_launch_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_launch_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_launch_logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_launch_overlay.add_child(_launch_logo)
	_launch_title = Label.new()
	_launch_title.text = "LAUNCHING"
	_launch_title.add_theme_font_override("font", P.style.bold)
	_launch_title.add_theme_color_override("font_color", P.style.text_dim)
	_launch_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_launch_overlay.add_child(_launch_title)
	_launch_name = Label.new()
	_launch_name.add_theme_font_override("font", P.style.bold)
	_launch_name.add_theme_color_override("font_color", P.style.text)
	_launch_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_launch_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_launch_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_launch_overlay.add_child(_launch_name)


func _show_launch_overlay(g: PGame) -> void:
	var W := _content.size.x
	var H := P.style.ref_h(_content.size)
	var top := (_content.size.y - H) / 2.0  # centred band in portrait
	# "LAUNCHING" above the game's logo; the name stands in when there is no logo.
	var title_fs := P.style.fs(0.035, H)
	_launch_title.add_theme_font_size_override("font_size", title_fs)
	_launch_title.position = Vector2(0, top + H * 0.26)
	_launch_title.size = Vector2(W, title_fs * 1.4)
	var lw := minf(W * 0.8, P.style.ref_w(_content.size) * 0.4)
	var logo_box := Rect2((W - lw) / 2.0, top + H * 0.34, lw, H * 0.32)
	_launch_logo.position = logo_box.position
	_launch_logo.size = logo_box.size
	_launch_logo.texture = null
	_launch_name.text = g.display_name()
	_launch_name.add_theme_font_size_override("font_size", P.style.fs(0.05, H))
	_launch_name.position = Vector2(W * 0.1, logo_box.position.y)
	_launch_name.size = Vector2(W * 0.8, logo_box.size.y)
	_launch_name.visible = true
	_launch_overlay.modulate.a = 1.0
	_launch_overlay.visible = true
	# Gone after 2 s, so it is not still there when you come back from the game.
	if _launch_tween != null:
		_launch_tween.kill()
	_launch_tween = create_tween()
	_launch_tween.tween_interval(1.7)
	_launch_tween.tween_property(_launch_overlay, "modulate:a", 0.0, 0.3)
	_launch_tween.tween_callback(func() -> void: _launch_overlay.visible = false)
	var path := P.media.find_image(g, PackedStringArray(["marquee"]))
	if path != "":
		var sc := get_viewport().get_final_transform().get_scale().y
		var want := Vector2i(int(logo_box.size.x * sc), int(logo_box.size.y * sc))
		# Shown as soon as it is decoded (instantly if it is already cached).
		P.media.request(path, want, func(tex: Texture2D) -> void:
			if _launch_overlay.visible and P.launcher.running_game == g and tex != null:
				_launch_logo.texture = tex
				_launch_name.visible = false)


func _layout() -> void:
	var vs := get_viewport_rect().size
	var r := Rect2(Vector2.ZERO, vs)
	var taco := P.style.taco_mode > 0 and P.style.is_portrait(vs)
	if taco:
		# The controller covers the lower part of the phone: draw nothing there.
		r = Rect2(0, 0, vs.x, vs.y * (1.0 - P.style.taco_mode / 100.0))
	if P.style.overscan > 0:
		# CRT TVs crop the picture edges: keep the UI inside the visible area.
		var inset := r.size * (P.style.overscan / 100.0)
		r = r.grow_individual(-inset.x, -inset.y, -inset.x, -inset.y)
	if P.style.aspect > 0.0:
		var want := P.style.aspect
		if r.size.x / r.size.y > want:
			var w := r.size.y * want
			r = Rect2(r.position.x + (r.size.x - w) / 2.0, r.position.y, w, r.size.y)
		else:
			var h := r.size.x / want
			r = Rect2(r.position.x, r.position.y + (r.size.y - h) / 2.0, r.size.x, h)
	_bg.color = Color.BLACK if taco else P.style.background
	_content.position = r.position
	_content.size = r.size
	var H := P.style.ref_h(r.size)
	var help_h := P.style.u(0.045, H)
	var help_space := help_h if P.style.show_button_guide else 0.0
	_help.position = Vector2(0, r.size.y - help_h)
	_help.size = Vector2(r.size.x, help_h)
	_help.queue_redraw()
	_clock.position = Vector2(r.size.x * 0.016, H * 0.008)
	_clock.add_theme_font_size_override("font_size", P.style.fs(0.03, H))
	var toast_h := P.style.u(0.05, H)
	_toast.position = Vector2(0, r.size.y - help_space - P.style.u(0.025, H) - toast_h)
	_toast.size = Vector2(r.size.x, toast_h)
	_toast.add_theme_font_size_override("font_size", P.style.fs(0.028, H))


func _update_clock() -> void:
	var t := Time.get_time_dict_from_system()
	_clock.text = "%02d:%02d" % [t["hour"], t["minute"]]


# ------------------------------------------------------------------ data

func _on_all_loaded() -> void:
	_systems.set_entries(P.library.all_entries(), str(P.state.get_value("ui", "last_system", "")))
	if not _startup_reported:
		_startup_reported = true
		print("Picturesque: library ready after %d ms (%d systems)" % [Time.get_ticks_msec(), P.library.systems.size()])
		_report_first_frame.call_deferred()
		match str(P.config.get_value("general", "startup_view")):
			"last":
				var last_view := str(P.state.get_value("ui", "last_view", "systems"))
				var s := _systems.current()
				if last_view == "gamelist" and s != null and s.id == str(P.state.get_value("ui", "last_system", "")):
					_open_system(s)
			"gamelist":
				var s := P.library.find_entry(str(P.config.get_value("general", "startup_system")))
				if s != null and not s.games.is_empty():
					_systems.select_id(s.id)
					_open_system(s)


func _report_first_frame() -> void:
	await RenderingServer.frame_post_draw
	print("Picturesque: first full frame at %d ms" % Time.get_ticks_msec())


func _on_system_changed(s: PSystem) -> void:
	if _view == "gamelist" and _gamelist.system == s:
		_gamelist.refresh_games()
	_systems.refresh()


func _on_collections_changed() -> void:
	if _view == "gamelist" and _gamelist.system != null and _gamelist.system.is_collection:
		_gamelist.refresh_games()
	# Collections can appear/disappear (e.g. first favorite). Skip during
	# startup: the grid is built once, in _on_all_loaded.
	if P.library.pending > 0 or _systems.entries.is_empty():
		return
	var entries := P.library.all_entries()
	if entries.size() != _systems.entries.size():
		var cur := _systems.current()
		_systems.set_entries(entries, cur.id if cur != null else "")
	_systems.refresh()


# ------------------------------------------------------------------ views

func _open_system(s: PSystem) -> void:
	_view = "gamelist"
	_systems.visible = false
	_gamelist.visible = true
	_gamelist.open(s)
	P.state.set_value("ui", "last_system", s.id)
	P.state.set_value("ui", "last_view", "gamelist")
	_update_help()


func _close_system() -> void:
	_view = "systems"
	_gamelist.visible = false
	_systems.visible = true
	if _gamelist.system != null:
		_systems.select_id(_gamelist.system.id)
	P.state.set_value("ui", "last_view", "systems")
	_update_help()


func _update_help() -> void:
	if _view == "systems":
		_help.set_entries([["start", "Options"], ["dpad", "Choose"], ["south", "Select"], ["west", "Random"]])
	else:
		_help.set_entries([["start", "Options"], ["south", "Launch"], ["east", "Back"], ["north", "Favorite"], ["west", "Random"], ["lr", "Page"], ["lr2", "System"]])


# ------------------------------------------------------------------ input

func _process(delta: float) -> void:
	# Start + Select held together quits, like F4. Track the chord even while
	# input is blocked, so a chord still held when a game exits doesn't fire.
	var chord := _quit_chord_held()
	var chord_new := chord and not _quit_chord_was
	_quit_chord_was = chord
	# The metadata editor drives itself through Godot's GUI focus system.
	if P.launcher.is_running() or _editor.visible or Time.get_ticks_msec() < _input_block_until:
		_hold.clear()
		return
	if chord_new:
		_quit()
		return
	for a in BUTTON_ACTIONS:
		if Input.is_action_just_pressed(a):
			_dispatch(a)
	for a in DIR_ACTIONS:
		if Input.is_action_pressed(a):
			if not _hold.has(a):
				_hold[a] = [0.0, REPEAT_DELAY]
				_dispatch(a)
			else:
				var h: Array = _hold[a]
				h[0] += delta
				if h[0] >= h[1]:
					h[1] += REPEAT_RATE_FAST if h[0] > 2.0 else REPEAT_RATE
					_dispatch(a)
		else:
			_hold.erase(a)


func _quit_chord_held() -> bool:
	for d in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(d, JOY_BUTTON_START) and Input.is_joy_button_pressed(d, JOY_BUTTON_BACK):
			return true
	return false


func _dispatch(action: String) -> void:
	match action:
		"p_quit":
			_quit()
			return
		"p_fullscreen":
			var fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fs else DisplayServer.WINDOW_MODE_FULLSCREEN)
			return
		"p_rescan":
			_show_toast("Scanning for new games…", 2.0)
			P.library.rescan()
			return
	if _options.visible:
		_options.handle(action)
		return
	if _view == "systems":
		if action == "p_back":
			P.sounds.play("back")
			if Time.get_ticks_msec() < _quit_armed_until:
				_quit()
			else:
				_quit_armed_until = Time.get_ticks_msec() + 2000
				_show_toast("Press back again to quit", 2.0)
			return
		if action == "p_menu":
			P.sounds.play("select")
			_options.open(null, null)
			return
		_systems.handle(action)
	elif action == "p_prev_system" or action == "p_next_system":
		_cycle_system(-1 if action == "p_prev_system" else 1)
	else:
		_gamelist.handle(action)


## L2/R2 in a gamelist: open the previous/next system or collection, skipping
## ones that are empty or still loading.
func _cycle_system(dir: int) -> void:
	var entries := _systems.entries
	var cur := _gamelist.system
	var n := entries.size()
	var i := entries.find(cur)
	if n < 2 or i < 0:
		return
	for step in range(1, n):
		var s := entries[wrapi(i + dir * step, 0, n)]
		if s.loaded and not s.games.is_empty():
			P.sounds.play("systembrowse")
			_systems.select_id(s.id)
			_open_system(s)
			return


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_dispatch("p_back")
		NOTIFICATION_WM_CLOSE_REQUEST:
			_quit()


func _quit() -> void:
	P.save_state()
	if Engine.has_singleton("AndroidRuntime"):
		# get_tree().quit() segfaults inside Godot's own cleanup on Android
		# (4.7.2), which makes the system show its "app keeps crashing" dialog.
		# The same crash happens when Android destroys the activity, so remove
		# the task and kill the process before the engine's cleanup can run.
		# State is already saved; SIGKILL doesn't count as a crash.
		Engine.get_singleton("AndroidRuntime").getActivity().finishAndRemoveTask()
		OS.kill(OS.get_process_id())
		return
	get_tree().quit()


func _show_toast(text: String, secs: float) -> void:
	_toast.text = text
	var tw := create_tween()
	tw.tween_property(_toast, "modulate:a", 1.0, 0.15)
	tw.tween_interval(secs)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.4)


# ------------------------------------------------------------------ dialogs

func _open_options(g: PGame) -> void:
	if _gamelist.system == null:
		return
	_options.open(_gamelist.system, g)


func _on_options_closed() -> void:
	if _view == "gamelist":
		_gamelist.refresh_games()


## Live preview of a setting changed in the options menu.
func _on_setting_changed(key: String) -> void:
	match key:
		"button_guide":
			_help.visible = P.style.show_button_guide
			_layout()
			_gamelist._layout()
		"opacity":
			_wallpaper.modulate.a = P.style.wallpaper_opacity
		"ui_scale", "grid_columns", "taco_mode":
			_layout()
			_systems._layout()
			_gamelist._layout()
			_systems.queue_redraw()
			_gamelist.queue_redraw()


func _open_editor(g: PGame) -> void:
	if g == null:
		return
	_hold.clear()
	_editor.open(g)


func _on_editor_closed(saved: bool) -> void:
	# Swallow the key/button that closed the dialog.
	_input_block_until = Time.get_ticks_msec() + 250
	if saved:
		_gamelist.refresh_games()
		_show_toast("Saved", 1.2)


# ------------------------------------------------------------------ launching

func _launch(g: PGame) -> void:
	P.save_state()
	# Start the emulator first; the overlay appears in the same frame.
	P.launcher.launch(g)


func _on_game_started(g: PGame) -> void:
	_show_launch_overlay(g)
	# Last Played moves this game to the top now, not when you come back.
	P.library.record_launch(g)
	# Get out of the way while the game runs (after the overlay has been drawn).
	await RenderingServer.frame_post_draw
	if P.launcher.is_running():
		Engine.max_fps = 10


func _on_game_finished(g: PGame, seconds: int) -> void:
	Engine.max_fps = 0
	if _launch_tween != null:
		_launch_tween.kill()
	_launch_overlay.visible = false
	_input_block_until = Time.get_ticks_msec() + 600
	DisplayServer.window_move_to_foreground()
	# ES-DE only counts sessions longer than a few seconds as play time.
	P.library.record_session(g, seconds if seconds >= 10 else 0)
	if _view == "gamelist":
		_gamelist.refresh_games()


func _on_launch_failed(g: PGame, message: String) -> void:
	push_warning("Picturesque: " + message)
	# May fire after game_started (Android intent that never came up).
	Engine.max_fps = 0
	if _launch_tween != null:
		_launch_tween.kill()
	_launch_overlay.visible = false
	_input_block_until = Time.get_ticks_msec() + 600
	_show_toast(message, 4.0)
