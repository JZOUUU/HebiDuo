class_name UiIcons
extends RefCounted
## Simple tool icons made only of lines and circles in code (no image files). Shapes use a 24 x 24 grid
## and are turned into a crisp texture at the size you ask for (cached).

static var _shapes := {}
static var _cache := {}


## Texture of icon `id` (see _build), `px` pixels square, drawn in `col`.
static func texture(id: String, px: int, col := Color(1, 1, 1)) -> Texture2D:
	px = clampi(px, 8, 256)
	var key := "%s|%d|%s" % [id, px, col.to_html()]
	if _cache.has(key):
		return _cache[key]
	if _shapes.is_empty():
		_build()
	var segs: Array = _shapes.get(id, _shapes["props"])
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var k := 24.0 / px
	var half := 1.05  # stroke half-width (in grid units)
	var aa := k * 0.75
	for y in px:
		for x in px:
			var p := Vector2((x + 0.5) * k, (y + 0.5) * k)
			var d := 99.0
			for s: Array in segs:
				d = minf(d, _seg_dist(p, s[0], s[1]))
			var a := clampf((half + aa - d) / (2.0 * aa), 0.0, 1.0)
			if a > 0.0:
				img.set_pixel(x, y, Color(col, col.a * a))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func has(id: String) -> bool:
	if _shapes.is_empty():
		_build()
	return _shapes.has(id)


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


# --- shape helpers: everything becomes a list of line segments ---------------------------------

static var _cur: Array = []


static func _poly(pts: Array, closed := false) -> void:
	for i in pts.size() - 1:
		_cur.append([pts[i], pts[i + 1]])
	if closed and pts.size() > 2:
		_cur.append([pts[-1], pts[0]])


static func _line(a: Vector2, b: Vector2) -> void:
	_cur.append([a, b])


static func _rect(x: float, y: float, w: float, h: float) -> void:
	_poly([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)], true)


## Arc around c with radius r from angle a0 to a1 (degrees, 0 = right, 90 = down).
static func _arc(c: Vector2, r: float, a0: float, a1: float, rx := -1.0) -> void:
	var pts := []
	var n := maxi(6, int(absf(a1 - a0) / 12.0))
	for i in n + 1:
		var a := deg_to_rad(lerpf(a0, a1, float(i) / n))
		pts.append(c + Vector2(cos(a) * (r if rx < 0.0 else rx), sin(a) * r))
	_poly(pts)


static func _circle(c: Vector2, r: float) -> void:
	_arc(c, r, 0.0, 360.0)


static func _add(id: String) -> void:
	_shapes[id] = _cur
	_cur = []


static func _v(x: float, y: float) -> Vector2:
	return Vector2(x, y)


static func _build() -> void:
	# Modes
	_poly([_v(4, 20), _v(4, 4), _v(20, 20)], true); _poly([_v(8, 16), _v(8, 12), _v(12, 16)], true)
	_line(_v(4, 8), _v(6, 8)); _line(_v(4, 12), _v(6, 12)); _add("build")
	_poly([_v(12, 3), _v(20, 7.5), _v(20, 16.5), _v(12, 21), _v(4, 16.5), _v(4, 7.5)], true)
	_poly([_v(4, 7.5), _v(12, 12), _v(20, 7.5)]); _line(_v(12, 12), _v(12, 21)); _add("decorate")
	# Build tabs
	_rect(3, 5, 18, 14); _line(_v(3, 10), _v(21, 10)); _line(_v(3, 15), _v(21, 15))
	_line(_v(9, 5), _v(9, 10)); _line(_v(15, 10), _v(15, 15)); _line(_v(9, 15), _v(9, 19)); _add("walls")
	_rect(6, 3, 12, 18); _circle(_v(14.5, 12), 0.6); _add("doors")
	_poly([_v(12, 5), _v(21, 12), _v(12, 19), _v(3, 12)], true); _line(_v(7.5, 8.5), _v(16.5, 15.5)); _line(_v(16.5, 8.5), _v(7.5, 15.5)); _add("floors")
	_poly([_v(3, 20), _v(8, 20), _v(8, 15), _v(13, 15), _v(13, 10), _v(18, 10), _v(18, 5), _v(21, 5)]); _add("stairs")
	_line(_v(3, 5), _v(21, 5)); _line(_v(3, 20), _v(21, 20)); _rect(6.5, 5, 3, 15); _rect(14.5, 5, 3, 15); _add("columns")
	_poly([_v(5, 20), _v(5, 6), _v(6.5, 4), _v(8, 6), _v(8, 20)]); _poly([_v(16, 20), _v(16, 6), _v(17.5, 4), _v(19, 6), _v(19, 20)])
	_line(_v(3, 10), _v(21, 10)); _line(_v(3, 15), _v(21, 15)); _add("fences")
	_line(_v(3, 20), _v(3, 12)); _arc(_v(12, 12), 9, 180, 360); _line(_v(21, 12), _v(21, 20))
	_line(_v(8, 20), _v(8, 14)); _arc(_v(12, 14), 4, 180, 360); _line(_v(16, 14), _v(16, 20)); _add("structures")
	_poly([_v(2, 19), _v(9, 8), _v(13, 14), _v(16, 10), _v(22, 19)], true); _add("terrain")
	for wy in [8.0, 13.0, 18.0]:
		var pts := []
		for i in 13:
			pts.append(_v(3 + i * 1.5, wy + sin(i * 0.9) * 1.4))
		_poly(pts)
	_add("water")
	# Decorate tabs
	_line(_v(3, 18), _v(21, 18)); _line(_v(6, 21), _v(18, 21)); _arc(_v(12, 18), 5, 180, 360)
	_line(_v(12, 7), _v(12, 9.5)); _line(_v(5, 10.5), _v(6.8, 12.3)); _line(_v(19, 10.5), _v(17.2, 12.3)); _add("env")
	_poly([_v(7, 3), _v(7, 13)]); _poly([_v(17, 3), _v(17, 13)]); _line(_v(7, 3), _v(17, 3)); _line(_v(5, 13), _v(19, 13))
	_line(_v(7, 13), _v(7, 21)); _line(_v(17, 13), _v(17, 21)); _add("furniture")
	_arc(_v(12, 9.5), 6, 135, 405); _line(_v(7.8, 13.7), _v(9.5, 17)); _line(_v(16.2, 13.7), _v(14.5, 17))
	_line(_v(9.5, 17), _v(14.5, 17)); _line(_v(10, 20.5), _v(14, 20.5)); _add("lighting")
	_poly([_v(12, 3), _v(5, 15), _v(19, 15)], true); _line(_v(12, 15), _v(12, 21)); _add("plants")
	_rect(3, 4, 18, 12); _line(_v(9, 20), _v(15, 20)); _line(_v(12, 16), _v(12, 20)); _add("electronics")
	_rect(3, 12, 8, 8); _rect(13, 12, 8, 8); _rect(8, 4, 8, 8); _add("props")
	_rect(12, 3, 8, 5); _line(_v(15, 8), _v(6, 21)); _add("items")
	_rect(4, 4, 16, 9); _line(_v(12, 13), _v(12, 21)); _line(_v(9, 21), _v(15, 21)); _add("signs")
	_poly([_v(4, 9), _v(8, 9), _v(13, 5), _v(13, 19), _v(8, 15), _v(4, 15)], true)
	_arc(_v(13, 12), 3.5, -50, 50); _arc(_v(13, 12), 7, -50, 50); _add("sound")
	# Script items: "</>" brackets; spawner = person, trigger = box with a plus, timer = clock
	_line(_v(8, 7), _v(3, 12)); _line(_v(3, 12), _v(8, 17)); _line(_v(16, 7), _v(21, 12)); _line(_v(21, 12), _v(16, 17))
	_line(_v(13.5, 5), _v(10.5, 19)); _add("script")
	_circle(_v(12, 7), 3); _line(_v(12, 10), _v(12, 17)); _line(_v(8, 13), _v(16, 13)); _line(_v(12, 17), _v(8.5, 21))
	_line(_v(12, 17), _v(15.5, 21)); _add("script_spawn")
	_rect(4, 4, 16, 16); _line(_v(9, 12), _v(15, 12)); _line(_v(12, 9), _v(12, 15)); _add("script_trigger")
	_circle(_v(12, 13), 8); _line(_v(12, 13), _v(12, 8)); _line(_v(12, 13), _v(16, 15)); _line(_v(10, 3), _v(14, 3)); _add("script_timer")
	_circle(_v(12, 12), 4)
	for i in 8:
		var a := deg_to_rad(i * 45.0)
		_line(_v(12, 12) + Vector2(cos(a), sin(a)) * 6.5, _v(12, 12) + Vector2(cos(a), sin(a)) * 9.5)
	_add("sun")
	_poly([_v(8, 3), _v(16, 3), _v(14, 10), _v(10, 10)], true); _poly([_v(10, 10), _v(5, 21), _v(19, 21), _v(14, 10)]); _add("spot")
	# Tools
	_line(_v(12, 3), _v(12, 21)); _line(_v(3, 12), _v(21, 12))
	_poly([_v(9, 6), _v(12, 3), _v(15, 6)]); _poly([_v(9, 18), _v(12, 21), _v(15, 18)])
	_poly([_v(6, 9), _v(3, 12), _v(6, 15)]); _poly([_v(18, 9), _v(21, 12), _v(18, 15)]); _add("move")
	_arc(_v(12, 12), 8, -40, 250); _poly([_v(19, 3.5), _v(18.6, 8), _v(14.2, 7.4)]); _add("rotate")
	_rect(3, 11, 10, 10); _line(_v(13, 11), _v(21, 3)); _poly([_v(15, 3), _v(21, 3), _v(21, 9)]); _add("scale")
	var cpts := []
	for i in 17:
		var t := i / 16.0
		cpts.append(_v(3, 18).lerp(_v(12, 2), t).lerp(_v(12, 2).lerp(_v(21, 18), t), t))
	_poly(cpts); _circle(_v(12, 10), 2); _add("curve")
	_line(_v(5, 3), _v(5, 21)); _poly([_v(5, 5), _v(17, 8), _v(17, 20), _v(5, 19)]); _circle(_v(5, 12), 1.5); _add("hinge")
	for c in [_v(6, 7), _v(14, 5), _v(18, 12), _v(9, 14), _v(15, 19), _v(5, 19)]:
		_circle(c, 1.4)
	_add("scatter")
	_rect(4, 4, 12, 6); _poly([_v(16, 7), _v(19, 7), _v(19, 13), _v(10, 13), _v(10, 16)]); _rect(8.5, 16, 3, 5); _add("paint")
	_poly([_v(5, 21), _v(6, 14), _v(12, 9)]); _poly([_v(12, 21), _v(13, 14), _v(18, 10)]); _poly([_v(8, 21), _v(7, 16), _v(4, 12)]); _add("foliage")
	_rect(8, 8, 12, 12); _poly([_v(4, 16), _v(4, 4), _v(16, 4)]); _add("dup")
	_line(_v(4, 7), _v(20, 7)); _poly([_v(9, 7), _v(9, 4), _v(15, 4), _v(15, 7)]); _poly([_v(6, 7), _v(7, 20), _v(17, 20), _v(18, 7)]); _add("del")
	_poly([_v(9, 14), _v(4, 9), _v(9, 4)]); _line(_v(4, 9), _v(14, 9)); _arc(_v(14, 15), 6, -90, 90); _line(_v(14, 21), _v(11, 21)); _add("undo")
	_poly([_v(15, 14), _v(20, 9), _v(15, 4)]); _line(_v(20, 9), _v(10, 9)); _arc(_v(10, 15), 6, 270, 90); _line(_v(10, 21), _v(13, 21)); _add("redo")
	_poly([_v(6, 15), _v(12, 9), _v(18, 15)]); _add("up")
	_poly([_v(6, 9), _v(12, 15), _v(18, 9)]); _add("down")
	_poly([_v(15, 6), _v(9, 12), _v(15, 18)]); _add("left")
	_poly([_v(9, 6), _v(15, 12), _v(9, 18)]); _add("right")
	_arc(_v(12, 12), 7, 0, 360, 10); _circle(_v(12, 12), 3); _add("eye")
	_rect(3, 5, 18, 14); _line(_v(3, 10), _v(21, 10)); _line(_v(8, 5), _v(8, 10)); _line(_v(13, 5), _v(13, 10)); _line(_v(18, 5), _v(18, 10)); _add("film")
	_rect(3, 4, 18, 16); _line(_v(15, 4), _v(15, 20)); _add("panel")
	_rect(3, 4, 18, 16); _line(_v(3, 14), _v(21, 14)); _add("dock")
	_line(_v(3, 9), _v(21, 9)); _line(_v(3, 15), _v(21, 15)); _line(_v(9, 3), _v(9, 21)); _line(_v(15, 3), _v(15, 21)); _add("grid")
	_circle(_v(12, 12), 3); _poly([_v(3, 8), _v(3, 3), _v(8, 3)]); _poly([_v(16, 3), _v(21, 3), _v(21, 8)])
	_poly([_v(21, 16), _v(21, 21), _v(16, 21)]); _poly([_v(8, 21), _v(3, 21), _v(3, 16)]); _add("focus")
	_poly([_v(6, 8), _v(12, 14), _v(18, 8)]); _line(_v(4, 19), _v(20, 19)); _add("hide")
	_circle(_v(11, 11), 6); _line(_v(15.5, 15.5), _v(20, 20)); _add("search")
	for c in [_v(7, 7), _v(17, 7), _v(7, 17), _v(17, 17)]:
		_circle(c, 2)
	_add("tools")
	# Window frame controls
	_line(_v(6, 12), _v(18, 12)); _add("wmin")
	_rect(6, 6, 12, 12); _add("wmax")
	_rect(5, 9, 10, 10); _poly([_v(9, 9), _v(9, 5), _v(19, 5), _v(19, 15), _v(15, 15)]); _add("wrestore")
	_line(_v(6, 6), _v(18, 18)); _line(_v(18, 6), _v(6, 18)); _add("close")
	# Hebi Duo: swap to the other app, and the two apps side by side
	_line(_v(4, 8), _v(19, 8)); _poly([_v(15, 4), _v(19, 8), _v(15, 12)])
	_line(_v(20, 16), _v(5, 16)); _poly([_v(9, 12), _v(5, 16), _v(9, 20)]); _add("duo_swap")
	_rect(3, 5, 18, 14); _line(_v(12, 5), _v(12, 19)); _add("duo_split")
