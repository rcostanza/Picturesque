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
	var H := P.style.ref_h(get_parent_area_size())
	var font := P.style.bold
	var fsz := P.style.fs(0.024, H)
	var total := _width(fsz)
	if total > size.x * 0.96:
		# Narrow (portrait) screen: shrink to fit rather than run off the edges.
		fsz = maxi(8, int(fsz * size.x * 0.96 / total))
		total = _width(fsz)
	var icon := fsz * 0.95
	var gap := fsz * 0.25
	var spacing := fsz * 0.9
	var col := P.style.text_dim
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
			"lr2": PDraw.shoulder(self, c, icon, col, "L2R2", font)
			"start": PDraw.shoulder(self, c, icon, col, "≡", font)
		x += icon + gap
		var label := str(e[1]).to_upper()
		draw_string(font, Vector2(x, cy + fsz * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, col)
		x += font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + spacing


## Width of the whole row of prompts at font size fsz.
func _width(fsz: int) -> float:
	var font := P.style.bold
	var total := 0.0
	for e in entries:
		total += fsz * 0.95 + fsz * 0.25 + font.get_string_size(str(e[1]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + fsz * 0.9
	return total - fsz * 0.9
