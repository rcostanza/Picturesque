class_name PMedia
extends Node
## Media file lookup (ES-DE layout: <media>/<system>/<type>/<rom stem>.<ext>)
## and asynchronous, cached texture loading on worker threads.

const IMAGE_EXTS := ["png", "jpg", "jpeg", "webp"]
const CACHE_LIMIT := 160

var _found := {}  # "type|system|stem" -> path or ""
var _cache := {}  # key -> Texture2D
var _order: Array[String] = []  # LRU
var _waiting := {}  # key -> Array[Callable]


## Path of the first existing image among `types` for this game, or "".
func find_image(g: PGame, types: PackedStringArray) -> String:
	var stem := g.media_stem()
	for t in types:
		var key := t + "|" + g.system.media_dir + "|" + stem
		if _found.has(key):
			if _found[key] != "":
				return _found[key]
			continue
		var hit := ""
		for sub: String in P.config.get_value("media_types", t):
			var base := g.system.media_dir.path_join(sub).path_join(stem)
			for ext in IMAGE_EXTS:
				if FileAccess.file_exists(base + "." + ext):
					hit = base + "." + ext
					break
			if hit != "":
				break
		_found[key] = hit
		if hit != "":
			return hit
	return ""


## First existing file named <name>.<ext> in `dir` (ext tried in order).
static func find_named(dir: String, name: String, exts: Array) -> String:
	if dir == "":
		return ""
	for ext in exts:
		var p := dir.path_join(name + "." + ext)
		if FileAccess.file_exists(p):
			return p
	return ""


func forget_lookups() -> void:
	_found.clear()


## Load `path` scaled to fit within `max_size` (0 = original) and call
## `cb(texture)` on the main thread. Cached by path + size.
func request(path: String, max_size: Vector2i, cb: Callable) -> void:
	if path == "":
		return
	var key := "%s@%dx%d" % [path, max_size.x, max_size.y]
	if _cache.has(key):
		_touch(key)
		cb.call(_cache[key])
		return
	if _waiting.has(key):
		_waiting[key].append(cb)
		return
	_waiting[key] = [cb]
	WorkerThreadPool.add_task(_load_task.bind(path, max_size, key), false, "img")


func get_cached(path: String, max_size: Vector2i) -> Texture2D:
	return _cache.get("%s@%dx%d" % [path, max_size.x, max_size.y])


func _load_task(path: String, max_size: Vector2i, key: String) -> void:
	var img := load_image(path, max_size)
	_deliver.call_deferred(key, img)


static func load_image(path: String, max_size: Vector2i) -> Image:
	var img := Image.new()
	var err := OK
	if path.get_extension().to_lower() == "svg":
		var svg := FileAccess.get_file_as_string(path)
		# Rasterize the SVG directly at the size we need.
		var probe := Image.new()
		probe.load_svg_from_string(svg, 1.0)
		var scale := 1.0
		if max_size.x > 0 and probe.get_width() > 0:
			scale = minf(float(max_size.x) / probe.get_width(), float(max_size.y) / maxf(1.0, probe.get_height()))
		err = img.load_svg_from_string(svg, scale)
	else:
		err = img.load(path)
	if err != OK or img.is_empty():
		return null
	if max_size.x > 0 and max_size.y > 0 and (img.get_width() > max_size.x or img.get_height() > max_size.y):
		var s := minf(float(max_size.x) / img.get_width(), float(max_size.y) / img.get_height())
		img.resize(maxi(1, int(img.get_width() * s)), maxi(1, int(img.get_height() * s)), Image.INTERPOLATE_LANCZOS)
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return img


func _deliver(key: String, img: Image) -> void:
	var cbs: Array = _waiting.get(key, [])
	_waiting.erase(key)
	var tex: Texture2D = null
	if img != null:
		tex = ImageTexture.create_from_image(img)
		_cache[key] = tex
		_order.append(key)
		while _order.size() > CACHE_LIMIT:
			_cache.erase(_order.pop_front())
	for cb: Callable in cbs:
		if cb.is_valid():
			cb.call(tex)


func _touch(key: String) -> void:
	var i := _order.find(key)
	if i != -1:
		_order.remove_at(i)
		_order.append(key)
