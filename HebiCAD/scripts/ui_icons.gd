class_name UiIcons
extends RefCounted
## Simple tool icons made only of lines and circles in code (no image files). Shapes use a 24 x 24 grid
## and are turned into a crisp texture at the size you ask for (cached). Adapted from Hebiko's ui_icons.gd.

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
	var segs: Array = _shapes.get(id, _shapes["shapes"])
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


## A small filled dot (a tight spiral of circles reads as solid at icon sizes).
static func _dot(c: Vector2, r: float) -> void:
	var rr := r
	while rr > 0.3:
		_circle(c, rr)
		rr -= 0.9
	_line(c, c)


static func _add(id: String) -> void:
	_shapes[id] = _cur
	_cur = []


static func _v(x: float, y: float) -> Vector2:
	return Vector2(x, y)


static func _cube() -> void:
	_poly([_v(12, 3), _v(20, 7.5), _v(20, 16.5), _v(12, 21), _v(4, 16.5), _v(4, 7.5)], true)
	_poly([_v(4, 7.5), _v(12, 12), _v(20, 7.5)])
	_line(_v(12, 12), _v(12, 21))


static func _build() -> void:
	# Modes
	_cube(); _add("model")
	_poly([_v(18, 3), _v(21, 6), _v(12, 15), _v(9, 12)], true)
	_poly([_v(9, 12), _v(5, 14), _v(4, 18), _v(2, 21), _v(7, 20), _v(10, 18), _v(12, 15)]); _add("paint")
	_rect(2, 4, 7, 6); _rect(15, 14, 7, 6)
	var npts := []
	for i in 9:
		var t := i / 8.0
		npts.append(_v(9, 7).lerp(_v(15, 7), t).lerp(_v(9, 17).lerp(_v(15, 17), t), t))
	_poly(npts); _add("nodes")
	_poly([_v(12, 3), _v(15, 7.5), _v(18, 12), _v(18, 15)]); _arc(_v(12, 15), 6, 0, 180)
	_poly([_v(6, 15), _v(6, 12), _v(9, 7.5), _v(12, 3)]); _arc(_v(12, 15), 3, 90, 180); _add("surface")
	# Selection modes
	_rect(6, 6, 12, 12)
	for c in [_v(6, 6), _v(18, 6), _v(6, 18), _v(18, 18)]:
		_dot(c, 2.4)
	_add("vert")
	_rect(6, 6, 12, 12); _line(_v(5, 18), _v(19, 18)); _line(_v(5, 16.8), _v(19, 16.8)); _line(_v(5, 19.2), _v(19, 19.2)); _add("edge")
	_rect(6, 6, 12, 12); _line(_v(6, 10), _v(10, 6)); _line(_v(6, 14), _v(14, 6)); _line(_v(6, 18), _v(18, 6))
	_line(_v(10, 18), _v(18, 10)); _line(_v(14, 18), _v(18, 14)); _add("face")
	_cube(); _add("obj")
	# Transform + edit tools
	_line(_v(12, 3), _v(12, 21)); _line(_v(3, 12), _v(21, 12))
	_poly([_v(9, 6), _v(12, 3), _v(15, 6)]); _poly([_v(9, 18), _v(12, 21), _v(15, 18)])
	_poly([_v(6, 9), _v(3, 12), _v(6, 15)]); _poly([_v(18, 9), _v(21, 12), _v(18, 15)]); _add("move")
	_arc(_v(12, 12), 8, -40, 250); _poly([_v(19, 3.5), _v(18.6, 8), _v(14.2, 7.4)]); _add("rotate")
	_rect(3, 11, 10, 10); _line(_v(13, 11), _v(21, 3)); _poly([_v(15, 3), _v(21, 3), _v(21, 9)]); _add("scale")
	_rect(4, 14, 12, 6); _line(_v(10, 14), _v(10, 4)); _poly([_v(7, 7), _v(10, 4), _v(13, 7)]); _add("extrude")
	_poly([_v(4, 20), _v(4, 11), _v(11, 4), _v(20, 4)]); _poly([_v(4, 11), _v(11, 11), _v(11, 4)]); _add("bevel")
	_line(_v(3, 7), _v(8, 7)); _line(_v(16, 7), _v(21, 7)); _line(_v(3, 17), _v(8, 17)); _line(_v(16, 17), _v(21, 17))
	_arc(_v(12, 4), 4.5, 40, 140); _arc(_v(12, 20), 4.5, 220, 320); _add("bridge")
	_rect(3, 3, 10, 10); _rect(11, 11, 10, 10); _add("combine")
	_poly([_v(4, 4), _v(12, 12), _v(20, 4)]); _line(_v(12, 12), _v(12, 20)); _add("merge")
	_line(_v(12, 3), _v(12, 21)); _poly([_v(9, 7), _v(4, 12), _v(9, 17)], true); _poly([_v(15, 7), _v(20, 12), _v(15, 17)], true); _add("flip")
	_circle(_v(8, 12), 2.5); _circle(_v(16, 12), 2.5); _line(_v(3, 12), _v(5.5, 12)); _line(_v(18.5, 12), _v(21, 12))
	_line(_v(10.5, 12), _v(13.5, 12)); _add("weld")
	_rect(8, 8, 12, 12); _poly([_v(4, 16), _v(4, 4), _v(16, 4)]); _add("dup")
	_line(_v(4, 7), _v(20, 7)); _poly([_v(9, 7), _v(9, 4), _v(15, 4), _v(15, 7)]); _poly([_v(6, 7), _v(7, 20), _v(17, 20), _v(18, 7)]); _add("del")
	_poly([_v(9, 14), _v(4, 9), _v(9, 4)]); _line(_v(4, 9), _v(14, 9)); _arc(_v(14, 15), 6, -90, 90); _line(_v(14, 21), _v(11, 21)); _add("undo")
	_poly([_v(15, 14), _v(20, 9), _v(15, 4)]); _line(_v(20, 9), _v(10, 9)); _arc(_v(10, 15), 6, 270, 90); _line(_v(10, 21), _v(13, 21)); _add("redo")
	_line(_v(12, 4), _v(12, 20)); _line(_v(4, 12), _v(20, 12)); _add("plus")
	# Paint tools
	_poly([_v(4, 20), _v(5, 15), _v(16, 4), _v(20, 8), _v(9, 19)], true); _line(_v(14, 6), _v(18, 10)); _add("pencil")
	_poly([_v(5, 11), _v(12, 4), _v(19, 11), _v(12, 18)], true); _line(_v(5, 11), _v(19, 11))
	_poly([_v(20.5, 13.5), _v(22, 16), _v(21, 18), _v(20, 18), _v(19, 16)], true); _add("bucket")
	_rect(5, 5, 14, 14); _line(_v(5, 12), _v(12, 5)); _line(_v(5, 19), _v(19, 5)); _line(_v(12, 19), _v(19, 12)); _add("facefill")
	_poly([_v(15, 3.5), _v(20.5, 9), _v(18, 10), _v(10, 18), _v(6, 18), _v(6, 14), _v(14, 6)], true); _line(_v(4, 20), _v(6, 18)); _add("picker")
	_rect(4, 4, 16, 16); _line(_v(4, 12), _v(20, 12)); _line(_v(12, 4), _v(12, 20)); _dot(_v(12, 12), 1.8); _add("uv")
	_poly([_v(8, 3), _v(16, 3), _v(16, 9), _v(21, 9), _v(21, 15), _v(16, 15), _v(16, 21), _v(8, 21), _v(8, 15), _v(3, 15), _v(3, 9), _v(8, 9)], true); _add("unwrap")
	# Categories
	_circle(_v(8, 15), 5); _rect(13, 3, 8, 8); _add("shapes")
	_rect(3, 3, 18, 18); _line(_v(12, 3), _v(12, 21)); _line(_v(3, 12), _v(21, 12)); _add("quad")
	_rect(3, 3, 18, 18); _circle(_v(12, 12), 2); _add("single")
	for c in [_v(7, 7), _v(17, 7), _v(7, 17)]:
		_circle(c, 2.5)
	_dot(_v(17, 17), 2.5); _add("palette")
	_rect(3, 3, 18, 18); _line(_v(3, 9), _v(21, 9)); _line(_v(3, 15), _v(21, 15)); _line(_v(9, 3), _v(9, 21)); _line(_v(15, 3), _v(15, 21)); _add("texture")
	_circle(_v(12, 12), 4); _line(_v(12, 3), _v(12, 7)); _line(_v(12, 17), _v(12, 21)); _line(_v(3, 12), _v(7, 12)); _line(_v(17, 12), _v(21, 12)); _add("gen")
	_line(_v(4, 6), _v(14, 6)); _line(_v(18, 6), _v(20, 6)); _line(_v(4, 12), _v(8, 12)); _line(_v(12, 12), _v(20, 12)); _line(_v(4, 18), _v(16, 18))
	_circle(_v(16, 6), 2); _circle(_v(10, 12), 2); _circle(_v(18, 18), 2); _add("mod")
	_poly([_v(6, 3), _v(18, 3), _v(18, 21), _v(12, 17), _v(6, 21)], true); _add("preset")
	_rect(3, 3, 12, 12)
	for i in 6:
		_line(_v(9 + i * 2.2, 9), _v(10 + i * 2.2, 9)); _line(_v(9 + i * 2.2, 21), _v(10 + i * 2.2, 21))
		_line(_v(9, 9 + i * 2.2), _v(9, 10 + i * 2.2)); _line(_v(21, 9 + i * 2.2), _v(21, 10 + i * 2.2))
	_add("transp")
	_circle(_v(12, 12), 8); _arc(_v(12, 12), 5, 200, 260); _add("reflect")
	_dot(_v(12, 12), 2); _circle(_v(12, 12), 5.5); _circle(_v(12, 12), 9); _add("falloff")
	_arc(_v(12, 12), 7, 0, 360, 10); _circle(_v(12, 12), 3); _add("eye")
	_circle(_v(12, 12), 4)
	for i in 8:
		var a := deg_to_rad(i * 45.0)
		_line(_v(12, 12) + Vector2(cos(a), sin(a)) * 6.5, _v(12, 12) + Vector2(cos(a), sin(a)) * 9.5)
	_add("light")
	_poly([_v(12, 3), _v(12, 14)]); _poly([_v(7, 9), _v(12, 14), _v(17, 9)]); _rect(3, 17, 18, 4); _add("bake")
	# Bars, panels and window controls
	_line(_v(3, 9), _v(21, 9)); _line(_v(3, 15), _v(21, 15)); _line(_v(9, 3), _v(9, 21)); _line(_v(15, 3), _v(15, 21)); _add("grid")
	_circle(_v(12, 12), 3); _poly([_v(3, 8), _v(3, 3), _v(8, 3)]); _poly([_v(16, 3), _v(21, 3), _v(21, 8)])
	_poly([_v(21, 16), _v(21, 21), _v(16, 21)]); _poly([_v(8, 21), _v(3, 21), _v(3, 16)]); _add("focus")
	_rect(3, 4, 18, 16); _line(_v(15, 4), _v(15, 20)); _add("panel")
	_line(_v(4, 7), _v(20, 7)); _line(_v(4, 12), _v(20, 12)); _line(_v(4, 17), _v(20, 17)); _add("menu")
	_rect(4, 4, 6, 6); _rect(14, 4, 6, 6); _rect(4, 14, 6, 6); _rect(14, 14, 6, 6); _add("tools")
	_poly([_v(4, 5), _v(20, 5), _v(20, 16), _v(9, 16), _v(4, 20)], true); _add("chat")
	# Duo (HebiCAD <-> HebiBuild)
	_line(_v(4, 8), _v(19, 8)); _poly([_v(15, 4), _v(19, 8), _v(15, 12)]); _line(_v(20, 16), _v(5, 16)); _poly([_v(9, 12), _v(5, 16), _v(9, 20)]); _add("swap")
	_rect(3, 5, 18, 14); _line(_v(12, 5), _v(12, 19)); _add("sidebyside")
	_line(_v(4, 12), _v(15, 12)); _poly([_v(11, 7), _v(16, 12), _v(11, 17)]); _line(_v(20, 5), _v(20, 19)); _add("send")
	_poly([_v(6, 15), _v(12, 9), _v(18, 15)]); _add("up")
	_poly([_v(6, 9), _v(12, 15), _v(18, 9)]); _add("down")
	_poly([_v(15, 6), _v(9, 12), _v(15, 18)]); _add("left")
	_poly([_v(9, 6), _v(15, 12), _v(9, 18)]); _add("right")
	_line(_v(6, 12), _v(18, 12)); _add("wmin")
	_rect(6, 6, 12, 12); _add("wmax")
	_rect(5, 9, 10, 10); _poly([_v(9, 9), _v(9, 5), _v(19, 5), _v(19, 15), _v(15, 15)]); _add("wrestore")
	_line(_v(6, 6), _v(18, 18)); _line(_v(18, 6), _v(6, 18)); _add("close")
