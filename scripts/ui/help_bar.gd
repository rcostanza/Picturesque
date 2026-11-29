class_name PHelpBar
extends Control
## Bottom help prompts, Canvas style.

## Each entry: [glyph, label] where glyph is "south"/"east"/"west"/"north"/"dpad"/"lr"
var entries: Array = []


func set_entries(list: Array) -> void:
	entries = list
	queue_redraw()


func _draw() -> void:
	if entries.is_empty():
		return
	var H := get_viewport_rect().size.y
	var fsz := P.style.fs(0.024, H)
	var icon := fsz * 0.95
	var gap := fsz * 0.25
	var spacing := fsz * 0.9
	var col := P.style.text_dim
	var font := P.style.bold
	var total := 0.0
	for e in entries:
		total += icon + gap + font.get_string_size(str(e[1]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + spacing
	total -= spacing
	var x := (size.x - total) / 2.0
	var cy := size.y / 2.0
	for e in entries:
		var c := Vector2(x + icon / 2.0, cy)
		match e[0]:
			"south": PDraw.face_buttons(self, c, icon, 0, col)
			"east": PDraw.face_buttons(self, c, icon, 1, col)
			"west": PDraw.face_buttons(self, c, icon, 2, col)
			"north": PDraw.face_buttons(self, c, icon, 3, col)
			"dpad": PDraw.dpad(self, c, icon, col)
			"lr": PDraw.shoulder(self, c, icon, col, "LR", font)
			"start": PDraw.shoulder(self, c, icon, col, "≡", font)
		x += icon + gap
		var label := str(e[1]).to_upper()
		draw_string(font, Vector2(x, cy + fsz * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, col)
		x += font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + spacing
