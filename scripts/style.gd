class_name PStyle
extends RefCounted
## Fonts, colors and sizes resolved from the [theme] config section.

var bold: Font
var regular: Font
var ui_scale := 1.0  # scales text and the components sized around it

var background: Color
var text: Color
var text_dim: Color
var selector: Color
var list_text: Color
var list_selected_text: Color
var list_selector: Color
var panel: Color
var pill: Color
var metadata: Color
var logo_tint: Color

var theme_dir := ""  # the ES-DE theme folder (Canvas); relative theme paths start here
var color_scheme := ""
var wallpaper := ""
var wallpaper_opacity := 1.0
var system_icons := ""
var system_logos := ""
var grid_columns := -1  # use columns()
var show_description := false
var show_rating := false
var tile_radius := 0.035
var gamelist_media := PackedStringArray()
var flipped := false
var show_button_guide := true
var taco_mode := 0  # portrait: percent of the screen bottom that stays black (0 = off)
var overscan := 0.0  # percent of the screen size kept empty on each edge, for CRT TVs (0 = off)
var aspect := 0.0  # 0 = auto, otherwise width / height


func load_from(c: PConfig) -> void:
	var fallback := SystemFont.new()
	fallback.font_names = PackedStringArray(["Noto Sans CJK JP", "Noto Sans", "Segoe UI", "Microsoft YaHei", "Droid Sans Fallback", "sans-serif"])
	theme_dir = PConfig.expand(c.get_value("paths", "theme_dir"))
	color_scheme = str(c.get_value("theme", "color_scheme"))
	# Canvas color schemes are "<palette>-<icon style>", e.g. dark-capsule, pocket-dark-logo.
	var palette := color_scheme
	var icon_style := "capsule"
	for st in ["capsule", "screenshot", "logo", "controller", "art"]:
		if color_scheme.ends_with("-" + st):
			icon_style = st
			palette = color_scheme.trim_suffix("-" + st)
	bold = _load_font(_asset(c, "font_bold", ["_inc/fonts/Gilroy-Bold.ttf"]), fallback, 700)
	regular = _load_font(_asset(c, "font_regular", ["_inc/fonts/Oxygen-Regular.ttf"]), fallback, 400)
	# Percent (100 = normal). Values <= 5 are read as a plain multiplier.
	var usv := float(c.get_value("theme", "ui_scale"))
	ui_scale = clampf(usv / 100.0 if usv > 5.0 else usv, 0.25, 4.0)
	background = c.get_value("theme", "background")
	text = c.get_value("theme", "text")
	text_dim = c.get_value("theme", "text_dim")
	selector = c.get_value("theme", "selector")
	list_text = c.get_value("theme", "list_text")
	list_selected_text = c.get_value("theme", "list_selected_text")
	list_selector = c.get_value("theme", "list_selector")
	panel = c.get_value("theme", "panel")
	pill = c.get_value("theme", "pill")
	metadata = c.get_value("theme", "metadata")
	logo_tint = c.get_value("theme", "logo_tint")
	wallpaper = _asset(c, "wallpaper", ["wallpapers/%s.webp" % palette, "wallpapers/dark.webp"])
	wallpaper_opacity = float(c.get_value("theme", "wallpaper_opacity"))
	var icon_dirs: Array[String] = []
	if icon_style == "logo":
		icon_dirs.append("_inc/carousel-icons-logo/" + palette)
	# The -512 variants come from the startup-speed patch (in _inc on desktop,
	# in the theme root on Android where _inc was not writable).
	icon_dirs.append_array(["_inc/carousel-icons-%s-512" % icon_style, "carousel-icons-%s-512" % icon_style,
		"_inc/carousel-icons-" + icon_style, "_inc/carousel-icons-capsule"])
	system_icons = _asset(c, "system_icons", icon_dirs)
	system_logos = _asset(c, "system_logos", ["_inc/system-logo"])
	print("Picturesque: theme %s (%s) icons=%s" % [theme_dir, color_scheme, system_icons])
	grid_columns = int(c.get_value("theme", "grid_columns"))
	tile_radius = float(c.get_value("theme", "tile_radius"))
	gamelist_media = c.get_value("theme", "gamelist_media")
	flipped = bool(c.get_value("theme", "flipped"))
	show_description = bool(c.get_value("theme", "show_description"))
	show_rating = bool(c.get_value("theme", "show_rating"))
	show_button_guide = bool(c.get_value("theme", "show_button_guide"))
	taco_mode = clampi(int(c.get_value("theme", "taco_mode")), 0, TACO_MAX)
	overscan = clampf(float(c.get_value("theme", "overscan")), 0.0, OVERSCAN_MAX)
	var a := str(c.get_value("theme", "aspect"))
	if a.find(":") != -1:
		var w := a.get_slice(":", 0).to_float()
		var h := a.get_slice(":", 1).to_float()
		aspect = w / h if h > 0 else 0.0


## Resolve a theme asset setting:
##   set to an absolute / ~ / ./ path -> used as is
##   set to a relative path           -> relative to theme_dir
##   not set                          -> first of `candidates` (relative to theme_dir) that exists
func _asset(c: PConfig, key: String, candidates: Array) -> String:
	var v := str(c.get_value("theme", key))
	if v != "":
		if v.is_absolute_path() or v.begins_with("~") or v.begins_with("./") or v.begins_with("../"):
			return PConfig.expand(v)
		return theme_dir.path_join(v) if theme_dir != "" else PConfig.expand(v)
	if theme_dir == "":
		return ""
	for cand: String in candidates:
		var p := theme_dir.path_join(cand)
		if FileAccess.file_exists(p) or DirAccess.dir_exists_absolute(p):
			return p
	return ""


func _load_font(path: String, fallback: SystemFont, weight: int) -> Font:
	if path != "" and FileAccess.file_exists(path):
		var f := FontFile.new()
		if f.load_dynamic_font(path) == OK:
			f.fallbacks = [fallback]
			f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
			return f
		push_warning("Picturesque: could not load font " + path)
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Segoe UI", "Roboto", "Noto Sans", "DejaVu Sans", "sans-serif"])
	sf.font_weight = weight
	sf.fallbacks = [fallback]
	return sf


## Columns of the system grid. With grid_columns = -1 it follows the physical
## width of the window: fullscreen ~27" monitor -> 7, ~4" handheld -> 3, and a
## smaller window on the monitor gets proportionally fewer columns.
func columns() -> int:
	if grid_columns > 0:
		return grid_columns
	var screen := DisplayServer.window_get_current_screen()
	var dpi := DisplayServer.screen_get_dpi(screen)
	var px := DisplayServer.window_get_size().x  # physical pixels
	if px <= 0:
		px = DisplayServer.screen_get_size(screen).x
	if dpi <= 0:
		# No DPI info: assume a desktop monitor where full width = 7 columns.
		var full := maxf(1.0, DisplayServer.screen_get_size(screen).x)
		return clampi(roundi(7.0 * px / full / ui_scale), 2, 10)
	var inches := float(px) / dpi / ui_scale  # a bigger UI gets fewer, larger tiles
	return clampi(roundi(2.0 + inches / 5.0), 2, 10)


## Largest taco_mode percent (the UI needs some room left).
const TACO_MAX := 60
## Largest overscan percent per edge.
const OVERSCAN_MAX := 20.0


## True when the area is taller than wide (a phone held upright).
func is_portrait(sz: Vector2) -> bool:
	return sz.y > sz.x


## Reference "screen height" that text and UI parts are sized from. Landscape:
## the real height. Portrait: what a 16:9-ish landscape column of that width
## would have (capped so it never takes more than about half the screen), so
## text doesn't balloon to the full portrait height.
func ref_h(sz: Vector2) -> float:
	if not is_portrait(sz):
		return sz.y
	return minf(sz.x * 1.125, sz.y * 0.55)


## Reference "screen width" matching ref_h (the real width in landscape).
func ref_w(sz: Vector2) -> float:
	if not is_portrait(sz):
		return sz.x
	return ref_h(sz) * 16.0 / 9.0


## Font pixel size for a size given as a fraction of screen height.
func fs(fraction: float, screen_h: float) -> int:
	return maxi(8, int(round(fraction * screen_h * ui_scale)))


## Size of a UI component (pill, row, padding, ...) given as a fraction of a
## reference length; grows with ui_scale so it keeps fitting the text.
func u(fraction: float, ref: float) -> float:
	return fraction * ref * ui_scale
