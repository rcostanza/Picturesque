class_name PTextList
extends Control
## Canvas-style game list: pill selector, divider lines, favorite stars.

var games: Array[PGame] = []
var cursor := 0
var show_system_suffix := false

var font_size := 27
var row_h := 50.0
var selector_h := 43.0
var selector_extra := 0.0  # selector is a bit wider than the list
var margin := 16.0

var _lines := {}  # row text cache: key -> TextLine


func set_games(list: Array[PGame], keep: PGame = null, fallback_cursor := 0) -> void:
	games = list
	cursor = clampi(fallback_cursor, 0, maxi(0, games.size() - 1))
	if keep != null:
		var i := games.find(keep)
		if i != -1:
			cursor = i
	_lines.clear()
	queue_redraw()


func configure(screen: Vector2) -> void:
	font_size = P.style.fs(0.025, screen.y)
	row_h = font_size * 1.852
	selector_h = P.style.u(0.0398, screen.y)
	selector_extra = P.style.u(0.004, screen.x)
	margin = P.style.u(0.00833, screen.x)
	_lines.clear()
	queue_redraw()


func visible_rows() -> int:
	return maxi(1, int(size.y / row_h))


func first_visible() -> int:
	var vis := visible_rows()
	if games.size() <= vis:
		return 0
	return clampi(cursor - vis / 2, 0, games.size() - vis)


func current() -> PGame:
	return games[cursor] if cursor < games.size() else null


func move(delta: int, wrap := true) -> bool:
	if games.is_empty():
		return false
	var n := games.size()
	var next := cursor + delta
	if wrap and absi(delta) == 1:
		next = wrapi(next, 0, n)
	else:
		next = clampi(next, 0, n - 1)
	if next == cursor:
		return false
	cursor = next
	queue_redraw()
	return true


func _line(text: String, width: float) -> TextLine:
	var key := "%s|%d" % [text, int(width)]
	var tl: TextLine = _lines.get(key)
	if tl == null:
		tl = TextLine.new()
		tl.add_string(text, P.style.bold, font_size)
		tl.width = width
		tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if _lines.size() > 400:
			_lines.clear()
		_lines[key] = tl
	return tl


func _draw() -> void:
	if games.is_empty():
		var msg := "No games"
		draw_string(P.style.bold, Vector2(margin, row_h * 0.6), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, P.style.list_text)
		return
	var first := first_visible()
	var vis := mini(visible_rows(), games.size() - first)
	var divider := Color(1, 1, 1, 0.06)
	for i in vis:
		var idx := first + i
		var g := games[idx]
		var y := i * row_h
		var cy := y + row_h / 2.0
		if i > 0:
			draw_line(Vector2(margin, y), Vector2(size.x - margin, y), divider, 1.0)
		var selected := idx == cursor
		if selected:
			var r := Rect2(-selector_extra, cy - selector_h / 2.0, size.x + selector_extra * 2.0, selector_h)
			PDraw.rounded_box(self, r, P.style.list_selector, selector_h / 2.0)
		var col := P.style.list_selected_text if selected else P.style.list_text
		var x := margin
		if g.favorite:
			PDraw.star(self, Vector2(x + font_size * 0.42, cy), font_size * 0.45, col)
			x += font_size * 1.5
		var label := g.display_name()
		if show_system_suffix:
			label += "  [" + g.system.id.to_upper() + "]"
		var tl := _line(label, size.x - x - margin)
		tl.draw(get_canvas_item(), Vector2(x, cy - tl.get_size().y / 2.0), col)
