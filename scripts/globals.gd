extends Node
## Autoload "P": shared services.

var config := PConfig.new()
var platforms := PPlatforms.new()
var style := PStyle.new()
var library: PLibrary
var launcher: PLauncher
var media: PMedia
var sounds: PSounds
var state := ConfigFile.new()

var _state_path := "user://state.cfg"


func _enter_tree() -> void:
	config.load_config()
	platforms.load_registry(config)
	style.load_from(config)
	state.load(_state_path)
	launcher = PLauncher.new()
	launcher.name = "Launcher"
	add_child(launcher)
	media = PMedia.new()
	media.name = "Media"
	add_child(media)
	library = PLibrary.new()
	library.name = "Library"
	add_child(library)
	library.setup()
	sounds = PSounds.new()
	sounds.name = "Sounds"
	add_child(sounds)
	sounds.setup()
	_setup_input()


func _exit_tree() -> void:
	# Break PGame <-> PSystem reference cycles so nothing leaks at exit.
	if library != null:
		for s in library.systems + library.collections:
			s.games.clear()


func save_state() -> void:
	state.save(_state_path)


# ------------------------------------------------------------------ input

const DEADZONE := 0.5


func _setup_input() -> void:
	var nintendo: bool = str(config.get_value("general", "button_layout")) == "nintendo"
	var south := JOY_BUTTON_A
	var east := JOY_BUTTON_B
	if nintendo:
		south = JOY_BUTTON_B
		east = JOY_BUTTON_A
	# Godot's built-in GUI actions (used by the metadata editor's focus
	# navigation, buttons, check boxes and text fields) only know the keyboard
	# by default: give them the controller face buttons too.
	_add_joy("ui_accept", south)
	_add_joy("ui_select", south)
	_add_joy("ui_cancel", east)
	_action("p_up", [KEY_UP, KEY_W], [JOY_BUTTON_DPAD_UP], [[JOY_AXIS_LEFT_Y, -1.0]])
	_action("p_down", [KEY_DOWN, KEY_S], [JOY_BUTTON_DPAD_DOWN], [[JOY_AXIS_LEFT_Y, 1.0]])
	_action("p_left", [KEY_LEFT, KEY_A], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]])
	_action("p_right", [KEY_RIGHT, KEY_D], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]])
	_action("p_accept", [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE], [south], [])
	_action("p_back", [KEY_BACKSPACE, KEY_ESCAPE], [east], [])
	_action("p_favorite", [KEY_F], [JOY_BUTTON_Y], [])
	_action("p_random", [KEY_R], [JOY_BUTTON_X], [])
	_action("p_page_up", [KEY_PAGEUP, KEY_Q], [JOY_BUTTON_LEFT_SHOULDER], [])
	_action("p_page_down", [KEY_PAGEDOWN, KEY_E], [JOY_BUTTON_RIGHT_SHOULDER], [])
	_action("p_prev_system", [KEY_Z], [], [[JOY_AXIS_TRIGGER_LEFT, 1.0]])
	_action("p_next_system", [KEY_C], [], [[JOY_AXIS_TRIGGER_RIGHT, 1.0]])
	_action("p_home", [KEY_HOME], [], [])
	_action("p_end", [KEY_END], [], [])
	_action("p_menu", [KEY_F1, KEY_TAB], [JOY_BUTTON_START], [])
	_action("p_quit", [KEY_F4], [], [])
	_action("p_fullscreen", [KEY_F11], [], [])
	_action("p_rescan", [KEY_F9], [], [])


func _add_joy(action: String, button: JoyButton) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and e.button_index == button:
			return
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.device = -1
	InputMap.action_add_event(action, ev)


func _action(name: String, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(name):
		InputMap.erase_action(name)
	InputMap.add_action(name, DEADZONE)
	for k: Key in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(name, e)
	for b: JoyButton in buttons:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.device = -1
		InputMap.action_add_event(name, e)
	for a: Array in axes:
		var e := InputEventJoypadMotion.new()
		e.axis = a[0]
		e.axis_value = a[1]
		e.device = -1
		InputMap.action_add_event(name, e)
