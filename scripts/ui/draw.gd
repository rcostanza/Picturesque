class_name PDraw
extends RefCounted
## Small vector drawing helpers (icons, stars, rounded boxes).

static var _box_cache := {}


static func rounded_box(ci: CanvasItem, rect: Rect2, color: Color, radius: float, shadow := 0.0) -> void:
	var key := "%s|%d|%d" % [color.to_html(), int(radius), int(shadow)]
	var sb: StyleBoxFlat = _box_cache.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(int(radius))
		sb.corner_detail = 8
		sb.anti_aliasing = true
		if shadow > 0.0:
			sb.shadow_color = Color(0, 0, 0, 0.45)
			sb.shadow_size = int(shadow)
		_box_cache[key] = sb
	ci.draw_style_box(sb, rect)


static func outline_box(ci: CanvasItem, rect: Rect2, color: Color, radius: float, width: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = color
	sb.set_border_width_all(int(width))
	sb.set_corner_radius_all(int(radius))
	sb.corner_detail = 8
	sb.anti_aliasing = true
	ci.draw_style_box(sb, rect)


static func star_points(center: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var ang := -PI / 2 + i * PI / 5
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(center + Vector2(cos(ang), sin(ang)) * rr)
	return pts


static func star(ci: CanvasItem, center: Vector2, r: float, color: Color, filled := true) -> void:
	var pts := star_points(center, r)
	if filled:
		ci.draw_colored_polygon(pts, color)
	else:
		pts.append(pts[0])
		ci.draw_polyline(pts, color, maxf(1.0, r * 0.12), true)


## Five-star rating, `value` in 0..1. Half stars supported.
static func rating(ci: CanvasItem, center: Vector2, height: float, value: float, color: Color) -> void:
	var r := height * 0.5
	var step := height * 1.05
	var x0 := center.x - step * 2.0
	var stars := value * 5.0
	for i in 5:
		var c := Vector2(x0 + i * step, center.y)
		var fill := clampf(stars - i, 0.0, 1.0)
		if fill >= 0.75:
			star(ci, c, r, color, true)
		elif fill >= 0.25:
			star(ci, c, r, color, false)
			# left half filled
			var pts := star_points(c, r)
			var half := PackedVector2Array()
			for p in pts:
				half.append(Vector2(minf(p.x, c.x), p.y))
			ci.draw_colored_polygon(half, color)
		else:
			star(ci, c, r, color, false)


## Simple line icons used in the metadata pills. `s` is the icon size in px.
static func icon(ci: CanvasItem, kind: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(1.5, s * 0.1)
	match kind:
		"gamepad":
			var r := Rect2(c - Vector2(s * 0.5, s * 0.3), Vector2(s, s * 0.6))
			rounded_box(ci, r, col, s * 0.28)
			var bg := Color(0, 0, 0, 0.75)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.32, -s * 0.04), Vector2(s * 0.2, s * 0.08)), bg)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.26, -s * 0.1), Vector2(s * 0.08, s * 0.2)), bg)
			ci.draw_circle(c + Vector2(s * 0.2, -s * 0.05), s * 0.05, bg)
			ci.draw_circle(c + Vector2(s * 0.3, s * 0.05), s * 0.05, bg)
		"genre":
			var pts := PackedVector2Array([
				c + Vector2(0, -s * 0.45), c + Vector2(s * 0.38, -s * 0.3), c + Vector2(s * 0.32, s * 0.15),
				c + Vector2(0, s * 0.45), c + Vector2(-s * 0.32, s * 0.15), c + Vector2(-s * 0.38, -s * 0.3), c + Vector2(0, -s * 0.45)])
			ci.draw_polyline(pts, col, w, true)
			ci.draw_circle(c, s * 0.12, col)
		"calendar":
			var r := Rect2(c - Vector2(s * 0.4, s * 0.35), Vector2(s * 0.8, s * 0.75))
			ci.draw_rect(r, col, false, w)
			ci.draw_line(Vector2(r.position.x, r.position.y + s * 0.2), Vector2(r.end.x, r.position.y + s * 0.2), col, w)
			for i in 3:
				for j in 2:
					ci.draw_rect(Rect2(r.position + Vector2(s * (0.13 + i * 0.2), s * (0.33 + j * 0.18)), Vector2(s * 0.1, s * 0.1)), col)
		"chip":
			var r := Rect2(c - Vector2(s * 0.28, s * 0.28), Vector2(s * 0.56, s * 0.56))
			ci.draw_rect(r, col, false, w)
			ci.draw_rect(r.grow(-s * 0.12), col)
			for i in 3:
				var o := -s * 0.15 + i * s * 0.15
				ci.draw_line(c + Vector2(o, -s * 0.28), c + Vector2(o, -s * 0.42), col, w)
				ci.draw_line(c + Vector2(o, s * 0.28), c + Vector2(o, s * 0.42), col, w)
				ci.draw_line(c + Vector2(-s * 0.28, o), c + Vector2(-s * 0.42, o), col, w)
				ci.draw_line(c + Vector2(s * 0.28, o), c + Vector2(s * 0.42, o), col, w)
		"news":
			var r := Rect2(c - Vector2(s * 0.42, s * 0.35), Vector2(s * 0.84, s * 0.7))
			ci.draw_rect(r, col, false, w)
			ci.draw_rect(Rect2(r.position + Vector2(s * 0.12, s * 0.12), Vector2(s * 0.25, s * 0.2)), col)
			for i in 3:
				var y := r.position.y + s * (0.17 + i * 0.17)
				ci.draw_line(Vector2(c.x + s * 0.02, y), Vector2(r.end.x - s * 0.1, y), col, w * 0.8)
		"players":
			ci.draw_circle(c + Vector2(-s * 0.15, -s * 0.18), s * 0.15, col)
			ci.draw_arc(c + Vector2(-s * 0.15, s * 0.38), s * 0.3, PI, TAU, 16, col, w * 1.6)
			ci.draw_circle(c + Vector2(s * 0.25, -s * 0.12), s * 0.12, col, false, w)
			ci.draw_arc(c + Vector2(s * 0.25, s * 0.38), s * 0.22, PI * 1.1, TAU, 12, col, w)
		"lastplayed":
			ci.draw_circle(c + Vector2(-s * 0.12, -s * 0.15), s * 0.16, col)
			ci.draw_arc(c + Vector2(-s * 0.12, s * 0.4), s * 0.32, PI, TAU, 16, col, w * 1.6)
			ci.draw_circle(c + Vector2(s * 0.28, s * 0.18), s * 0.17, col, false, w)
			ci.draw_line(c + Vector2(s * 0.28, s * 0.18), c + Vector2(s * 0.28, s * 0.08), col, w * 0.8)
		"clock":
			ci.draw_circle(c, s * 0.42, col)
			var bg := Color(0, 0, 0, 0.8)
			ci.draw_line(c, c + Vector2(0, -s * 0.28), bg, w)
			ci.draw_line(c, c + Vector2(s * 0.2, 0), bg, w)
		"check":
			ci.draw_circle(c, s * 0.45, col, false, w)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-s * 0.2, 0), c + Vector2(-s * 0.05, s * 0.15), c + Vector2(s * 0.22, -s * 0.15)]), col, w * 1.2, true)
		"heart", "favorite":
			ci.draw_circle(c, s * 0.45, col, false, w)
			star(ci, c, s * 0.26, col, true)
		"broken":
			ci.draw_circle(c, s * 0.45, col, false, w)
			ci.draw_line(c + Vector2(-s * 0.18, -s * 0.18), c + Vector2(s * 0.18, s * 0.18), col, w * 1.2)
			ci.draw_line(c + Vector2(s * 0.18, -s * 0.18), c + Vector2(-s * 0.18, s * 0.18), col, w * 1.2)
		"games":
			var r := Rect2(c - Vector2(s * 0.55, s * 0.32), Vector2(s * 1.1, s * 0.64))
			rounded_box(ci, r, col, s * 0.3)
			var bg := Color(0, 0, 0, 0.8)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.36, -s * 0.04), Vector2(s * 0.22, s * 0.08)), bg)
			ci.draw_rect(Rect2(c + Vector2(-s * 0.29, -s * 0.11), Vector2(s * 0.08, s * 0.22)), bg)
			ci.draw_circle(c + Vector2(s * 0.22, -s * 0.06), s * 0.06, bg)
			ci.draw_circle(c + Vector2(s * 0.34, s * 0.06), s * 0.06, bg)


## The Canvas-style face-button glyph: four dots in a diamond, one highlighted.
## which: 0 = south, 1 = east, 2 = west, 3 = north
static func face_buttons(ci: CanvasItem, c: Vector2, s: float, which: int, col: Color) -> void:
	var offs := [Vector2(0, 0.3), Vector2(0.3, 0), Vector2(-0.3, 0), Vector2(0, -0.3)]
	for i in 4:
		var p: Vector2 = c + offs[i] * s
		if i == which:
			ci.draw_circle(p, s * 0.2, col)
		else:
			ci.draw_circle(p, s * 0.14, col, false, maxf(1.0, s * 0.06))


static func dpad(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	ci.draw_rect(Rect2(c - Vector2(s * 0.45, s * 0.15), Vector2(s * 0.9, s * 0.3)), col)
	ci.draw_rect(Rect2(c - Vector2(s * 0.15, s * 0.45), Vector2(s * 0.3, s * 0.9)), col)


static func shoulder(ci: CanvasItem, c: Vector2, s: float, col: Color, label: String, font: Font) -> void:
	var r := Rect2(c - Vector2(s * 0.6, s * 0.38), Vector2(s * 1.2, s * 0.76))
	rounded_box(ci, r, col, s * 0.25)
	var fsz := int(s * 0.55)
	var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
	if tw > r.size.x * 0.88:
		# Longer labels ("L2R2") shrink to fit the pill.
		fsz = maxi(6, int(fsz * r.size.x * 0.88 / tw))
		tw = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
	ci.draw_string(font, Vector2(c.x - tw / 2, c.y + fsz * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(0, 0, 0, 0.85))
