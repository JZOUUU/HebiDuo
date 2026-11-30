extends RefCounted
## Node-based procedural texture generator (geometric patterns + operators).
## Every socket carries a Color; "value" sockets use the red channel (grey = value).
## Graph: nodes {id: {"type", "params", "pos"}}, links [{"from", "to", "port"}].
## One output node ("out") feeds the bake.

const P_FLOAT := "float"
const P_INT := "int"
const P_COLOR := "color"
const P_BOOL := "bool"
const P_ENUM := "enum"

## type -> {title, inputs, params: [[name, kind, default, min, max, step|options]]}
const TYPES := {
	"output": {"title": "OUTPUT", "inputs": ["Color"], "params": []},
	"color": {"title": "COLOUR", "inputs": [], "params": [["color", P_COLOR, Color("d9774a")]]},
	"checker": {"title": "CHECKER", "inputs": [], "params": [["scale", P_INT, 4, 1, 64, 1]]},
	"stripes": {"title": "STRIPES", "inputs": [], "params": [["count", P_INT, 4, 1, 64, 1], ["width", P_FLOAT, 0.5, 0.0, 1.0, 0.05], ["angle", P_FLOAT, 0.0, -180.0, 180.0, 15.0]]},
	"bricks": {"title": "BRICKS", "inputs": [], "params": [["rows", P_INT, 4, 1, 32, 1], ["cols", P_INT, 2, 1, 32, 1], ["mortar", P_FLOAT, 0.08, 0.0, 0.4, 0.01], ["offset", P_FLOAT, 0.5, 0.0, 1.0, 0.05], ["variation", P_FLOAT, 0.25, 0.0, 1.0, 0.05], ["seed", P_INT, 1, 0, 999, 1]]},
	"tiles": {"title": "HEX TILES", "inputs": [], "params": [["scale", P_INT, 4, 1, 32, 1], ["gap", P_FLOAT, 0.1, 0.0, 0.5, 0.02]]},
	"shape": {"title": "SHAPE", "inputs": [], "params": [["sides", P_INT, 0, 0, 12, 1], ["size", P_FLOAT, 0.35, 0.0, 1.0, 0.05], ["rotate", P_FLOAT, 0.0, -180.0, 180.0, 15.0], ["star", P_FLOAT, 0.0, 0.0, 0.9, 0.05]]},
	"dots": {"title": "DOTS", "inputs": [], "params": [["count", P_INT, 4, 1, 64, 1], ["radius", P_FLOAT, 0.3, 0.0, 0.7, 0.05]]},
	"gradient": {"title": "GRADIENT", "inputs": [], "params": [["mode", P_ENUM, 0, ["Linear", "Radial", "Diamond"]], ["angle", P_FLOAT, 90.0, -180.0, 180.0, 15.0]]},
	"noise": {"title": "NOISE", "inputs": [], "params": [["scale", P_INT, 8, 1, 64, 1], ["octaves", P_INT, 3, 1, 6, 1], ["seed", P_INT, 1, 0, 999, 1]]},
	"voronoi": {"title": "VORONOI", "inputs": [], "params": [["scale", P_INT, 5, 1, 32, 1], ["mode", P_ENUM, 0, ["Distance", "Cells", "Edges"]], ["seed", P_INT, 1, 0, 999, 1]]},
	"repeat": {"title": "REPEAT", "inputs": ["Input"], "params": [["x", P_INT, 2, 1, 32, 1], ["y", P_INT, 2, 1, 32, 1]]},
	"transform": {"title": "TRANSFORM", "inputs": ["Input"], "params": [["scale", P_FLOAT, 1.0, 0.1, 10.0, 0.1], ["rotate", P_FLOAT, 0.0, -180.0, 180.0, 15.0], ["move_x", P_FLOAT, 0.0, -1.0, 1.0, 0.05], ["move_y", P_FLOAT, 0.0, -1.0, 1.0, 0.05]]},
	"mix": {"title": "MIX", "inputs": ["A", "B", "Factor"], "params": [["factor", P_FLOAT, 0.5, 0.0, 1.0, 0.05]]},
	"math": {"title": "MATH", "inputs": ["A", "B"], "params": [["op", P_ENUM, 2, ["Add", "Subtract", "Multiply", "Max", "Min", "Difference"]]]},
	"ramp": {"title": "COLOUR RAMP", "inputs": ["Value"], "params": [["low", P_COLOR, Color("3a4157")], ["high", P_COLOR, Color("f2a65a")], ["steps", P_INT, 0, 0, 16, 1]]},
	"threshold": {"title": "THRESHOLD", "inputs": ["Value"], "params": [["level", P_FLOAT, 0.5, 0.0, 1.0, 0.05]]},
	"invert": {"title": "INVERT", "inputs": ["Value"], "params": []},
	"posterize": {"title": "POSTERIZE", "inputs": ["Color"], "params": [["levels", P_INT, 4, 2, 16, 1]]},
}
const ADD_ORDER := ["color", "checker", "stripes", "bricks", "tiles", "shape", "dots", "gradient", "noise", "voronoi", "repeat", "transform", "mix", "math", "ramp", "threshold", "invert", "posterize"]

var nodes := {}
var links := []
## Size of one output pixel in pattern (0..1) units, set while rendering/baking so thin
## features (mortar, gaps, stripes) never fall between pixels at low pixel-art resolutions.
var texel := Vector2(1.0 / 64.0, 1.0 / 64.0)
var _next := 1


func _init() -> void:
	reset()


func reset() -> void:
	nodes = {}
	links = []
	_next = 1
	nodes["out"] = {"type": "output", "params": {}, "pos": Vector2(520, 120)}


func add_node(type: String, pos := Vector2.ZERO, params := {}) -> String:
	var id := "n%d" % _next
	_next += 1
	var p := {}
	for spec in TYPES[type].params:
		p[spec[0]] = spec[2]
	p.merge(params, true)
	nodes[id] = {"type": type, "params": p, "pos": pos}
	return id


func remove_node(id: String) -> void:
	if id == "out":
		return
	nodes.erase(id)
	var keep := []
	for l in links:
		if l.from != id and l.to != id:
			keep.append(l)
	links = keep


## Connect `from`'s output to input `port` of `to` (replaces what was there). Refuses cycles.
func connect_nodes(from: String, to: String, port: int) -> bool:
	if from == to or not nodes.has(from) or not nodes.has(to) or _reaches(to, from):
		return false
	disconnect_input(to, port)
	links.append({"from": from, "to": to, "port": port})
	return true


func disconnect_input(to: String, port: int) -> void:
	var keep := []
	for l in links:
		if not (l.to == to and l.port == port):
			keep.append(l)
	links = keep


func _reaches(a: String, b: String) -> bool:
	# True if b depends (directly or indirectly) on... i.e. a path a -> ... -> b exists downstream.
	var stack := [a]
	var seen := {}
	while stack.size() > 0:
		var n: String = stack.pop_back()
		if n == b:
			return true
		if seen.has(n):
			continue
		seen[n] = true
		for l in links:
			if l.from == n:
				stack.append(l.to)
	return false


func set_param(id: String, name: String, value) -> void:
	nodes[id].params[name] = value


func _input_of(id: String, port: int):
	for l in links:
		if l.to == id and l.port == port:
			return l.from
	return null


# ---------------------------------------------------------------- evaluation

func evaluate(uv: Vector2) -> Color:
	return _eval("out", uv)


func _in(id: String, port: int, uv: Vector2, fallback: Color) -> Color:
	var src = _input_of(id, port)
	if src == null:
		return fallback
	return _eval(src, uv)


func _eval(id: String, uv: Vector2) -> Color:
	var n: Dictionary = nodes[id]
	var p: Dictionary = n.params
	match n.type:
		"output":
			return _in(id, 0, uv, Color(0.5, 0.5, 0.5))
		"color":
			return p.color
		"checker":
			var s: int = p.scale
			return _g(float((int(floor(uv.x * s)) + int(floor(uv.y * s))) % 2 == 0))
		"stripes":
			var r: float = deg_to_rad(p.angle)
			var t: float = uv.rotated(r).x * float(p.count)
			return _g(float(fposmod(t, 1.0) < float(p.width)))
		"bricks":
			var rows: int = p.rows
			var cols: int = p.cols
			var y: float = uv.y * rows
			var row := int(floor(y))
			var x: float = uv.x * cols + (float(p.offset) if row % 2 == 1 else 0.0)
			var col := int(floor(x))
			var fx := fposmod(x, 1.0)
			var fy := fposmod(y, 1.0)
			var my: float = float(p.mortar) * 0.5
			var mx: float = my * float(cols) / float(rows)
			if p.mortar > 0.0:
				my = max(my, texel.y * rows * 0.5 + 1e-4)
				mx = max(mx, texel.x * cols * 0.5 + 1e-4)
			if fx < mx or fx > 1.0 - mx or fy < my or fy > 1.0 - my:
				return _g(0.0)
			var shade: float = 1.0 - p.variation * _hash(posmod(col, cols), row, p.seed)
			return _g(shade)
		"tiles":
			var gap: float = p.gap
			if gap > 0.0:
				gap = max(gap, texel.x * float(p.scale) * 1.2)
			return _g(_hex_tiles(uv * float(p.scale), gap))
		"shape":
			return _g(_shape(uv, p.sides, p.size, deg_to_rad(p.rotate), p.star))
		"dots":
			var c: int = p.count
			var cell := Vector2(fposmod(uv.x * c, 1.0), fposmod(uv.y * c, 1.0)) - Vector2(0.5, 0.5)
			return _g(float(cell.length() < p.radius))
		"gradient":
			var d := uv - Vector2(0.5, 0.5)
			match int(p.mode):
				1:
					return _g(clamp(1.0 - d.length() * 2.0, 0.0, 1.0))
				2:
					return _g(clamp(1.0 - (abs(d.x) + abs(d.y)) * 2.0, 0.0, 1.0))
			var dir := Vector2.RIGHT.rotated(deg_to_rad(p.angle))
			return _g(clamp(d.dot(dir) + 0.5, 0.0, 1.0))
		"noise":
			return _g(_fbm(uv * float(p.scale), p.octaves, p.seed))
		"voronoi":
			return _g(_voronoi(uv * float(p.scale), int(p.mode), p.seed))
		"repeat":
			return _in(id, 0, Vector2(fposmod(uv.x * p.x, 1.0), fposmod(uv.y * p.y, 1.0)), Color.BLACK)
		"transform":
			var sc: float = max(0.001, float(p.scale))
			var q: Vector2 = (uv - Vector2(0.5, 0.5) - Vector2(p.move_x, p.move_y)).rotated(-deg_to_rad(p.rotate)) / sc + Vector2(0.5, 0.5)
			return _in(id, 0, q, Color.BLACK)
		"mix":
			var a := _in(id, 0, uv, Color.BLACK)
			var b := _in(id, 1, uv, Color.WHITE)
			var f: float = _in(id, 2, uv, _g(p.factor)).r
			return a.lerp(b, clamp(f, 0.0, 1.0))
		"math":
			var a := _in(id, 0, uv, Color.BLACK)
			var b := _in(id, 1, uv, Color.BLACK)
			match int(p.op):
				0: return _clamp_c(Color(a.r + b.r, a.g + b.g, a.b + b.b))
				1: return _clamp_c(Color(a.r - b.r, a.g - b.g, a.b - b.b))
				2: return Color(a.r * b.r, a.g * b.g, a.b * b.b)
				3: return Color(max(a.r, b.r), max(a.g, b.g), max(a.b, b.b))
				4: return Color(min(a.r, b.r), min(a.g, b.g), min(a.b, b.b))
				_: return Color(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b))
		"ramp":
			var v: float = clamp(_in(id, 0, uv, _g(uv.x)).r, 0.0, 1.0)
			var steps: int = int(p.steps)
			if steps > 1:
				v = clamp(floor(v * steps) / float(steps - 1), 0.0, 1.0) if v < 1.0 else 1.0
			return (p.low as Color).lerp(p.high, v)
		"threshold":
			return _g(float(_in(id, 0, uv, Color.BLACK).r >= p.level))
		"invert":
			var c := _in(id, 0, uv, Color.BLACK)
			return Color(1.0 - c.r, 1.0 - c.g, 1.0 - c.b)
		"posterize":
			var c := _in(id, 0, uv, Color.BLACK)
			var l: float = max(2, p.levels) - 1
			return Color(round(c.r * l) / l, round(c.g * l) / l, round(c.b * l) / l)
	return Color.MAGENTA


static func _g(v: float) -> Color:
	return Color(v, v, v)


static func _clamp_c(c: Color) -> Color:
	return Color(clamp(c.r, 0.0, 1.0), clamp(c.g, 0.0, 1.0), clamp(c.b, 0.0, 1.0))


static func _hash(x: int, y: int, seed: int) -> float:
	var h := (x * 374761393 + y * 668265263 + seed * 2147483647) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = h ^ (h >> 16)
	return float(h & 0xffff) / 65535.0


static func _vnoise(p: Vector2, seed: int) -> float:
	var i := Vector2i(int(floor(p.x)), int(floor(p.y)))
	var f := p - Vector2(i)
	var u := f * f * (Vector2(3, 3) - 2.0 * f)
	var a := _hash(i.x, i.y, seed)
	var b := _hash(i.x + 1, i.y, seed)
	var c := _hash(i.x, i.y + 1, seed)
	var d := _hash(i.x + 1, i.y + 1, seed)
	return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y)


static func _fbm(p: Vector2, octaves: int, seed: int) -> float:
	var v := 0.0
	var amp := 0.5
	var total := 0.0
	for o in octaves:
		v += amp * _vnoise(p, seed + o * 17)
		total += amp
		p *= 2.0
		amp *= 0.5
	return v / total


static func _voronoi(p: Vector2, mode: int, seed: int) -> float:
	var i := Vector2i(int(floor(p.x)), int(floor(p.y)))
	var best := 9.0
	var second := 9.0
	var best_cell := Vector2i.ZERO
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := i + Vector2i(dx, dy)
			var pt := Vector2(c) + Vector2(_hash(c.x, c.y, seed), _hash(c.x, c.y, seed + 7))
			var d := p.distance_to(pt)
			if d < best:
				second = best
				best = d
				best_cell = c
			elif d < second:
				second = d
	match mode:
		1: return _hash(best_cell.x, best_cell.y, seed + 3)
		2: return clamp((second - best) * 3.0, 0.0, 1.0)
	return clamp(best, 0.0, 1.0)


static func _hex_tiles(p: Vector2, gap: float) -> float:
	# Distance to the nearest hexagon centre on a pointy-top hex grid.
	var s := Vector2(1.0, 1.7320508)
	var a := Vector2(fposmod(p.x, s.x), fposmod(p.y, s.y)) - s * 0.5
	var b := Vector2(fposmod(p.x - 0.5, s.x), fposmod(p.y - 0.8660254, s.y)) - s * 0.5
	var g := a if a.length_squared() < b.length_squared() else b
	var q := g.abs()
	var edge: float = max(q.x, q.x * 0.5 + q.y * 0.8660254)
	return float(edge < 0.5 - gap * 0.5)


static func _shape(uv: Vector2, sides: int, size: float, rot: float, star: float) -> float:
	var d := (uv - Vector2(0.5, 0.5)).rotated(-rot)
	if sides < 3:
		return float(d.length() <= size)
	var ang := atan2(d.y, d.x)
	var seg := TAU / sides
	var a := fposmod(ang, seg) - seg * 0.5
	var r := d.length() * cos(a) / cos(seg * 0.5)
	if star > 0.0:
		var t: float = absf(a) / (seg * 0.5)
		r /= lerp(1.0 - star, 1.0, t)
	return float(r <= size)


# ---------------------------------------------------------------- baking

## Renders the graph into a small image for the preview.
func render(w: int, h: int, palette := [], snap := false) -> Image:
	texel = Vector2(1.0 / w, 1.0 / h)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, _finish(evaluate(Vector2((x + 0.5) / w, (y + 0.5) / h)), palette, snap))
	return img


## Bakes into `img`. `polys`: Array of PackedVector2Array in pixel space (one per face).
## Empty polys = whole texture. `per_face`: each face gets the full 0..1 pattern.
func bake(img: Image, polys: Array, per_face: bool, palette := [], snap := false) -> int:
	var w := img.get_width()
	var h := img.get_height()
	var count := 0
	if polys.is_empty():
		texel = Vector2(1.0 / w, 1.0 / h)
		for y in h:
			for x in w:
				img.set_pixel(x, y, _finish(evaluate(Vector2((x + 0.5) / w, (y + 0.5) / h)), palette, snap))
				count += 1
		return count
	for poly in polys:
		if poly.size() < 3:
			continue
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for q in poly:
			mn = mn.min(q)
			mx = mx.max(q)
		var span := (mx - mn).max(Vector2(1, 1))
		texel = Vector2(1.0, 1.0) / span if per_face else Vector2(1.0 / w, 1.0 / h)
		for y in range(max(0, int(floor(mn.y))), min(h, int(ceil(mx.y)))):
			for x in range(max(0, int(floor(mn.x))), min(w, int(ceil(mx.x)))):
				var c := Vector2(x + 0.5, y + 0.5)
				if not Geometry2D.is_point_in_polygon(c, poly):
					continue
				var uv := (c - mn) / span if per_face else c / Vector2(w, h)
				img.set_pixel(x, y, _finish(evaluate(uv), palette, snap))
				count += 1
	return count


static func _finish(c: Color, palette: Array, snap: bool) -> Color:
	c = Color(clamp(c.r, 0.0, 1.0), clamp(c.g, 0.0, 1.0), clamp(c.b, 0.0, 1.0), 1.0)
	if not snap or palette.is_empty():
		return c
	var best: Color = palette[0]
	var bd := INF
	for p in palette:
		var d := Vector3(p.r - c.r, p.g - c.g, p.b - c.b).length_squared()
		if d < bd:
			bd = d
			best = p
	return best


# ---------------------------------------------------------------- presets

const PRESETS := ["Bricks", "Checker Floor", "Stone", "Wood", "Hex Tiles", "Star Badge", "Clear"]


func load_preset(name: String) -> void:
	reset()
	match name:
		"Bricks":
			var b := add_node("bricks", Vector2(20, 40))
			var r := add_node("ramp", Vector2(270, 40), {"low": Color("5c2a1e"), "high": Color("d9774a"), "steps": 4})
			connect_nodes(b, r, 0)
			connect_nodes(r, "out", 0)
		"Checker Floor":
			var c := add_node("checker", Vector2(20, 40), {"scale": 8})
			var r := add_node("ramp", Vector2(270, 40), {"low": Color("3a4157"), "high": Color("e9ecf2")})
			connect_nodes(c, r, 0)
			connect_nodes(r, "out", 0)
		"Stone":
			var v := add_node("voronoi", Vector2(20, 20), {"mode": 1, "scale": 5})
			var e := add_node("voronoi", Vector2(20, 220), {"mode": 2, "scale": 5})
			var m := add_node("math", Vector2(250, 100), {"op": 2})
			var r := add_node("ramp", Vector2(450, 100), {"low": Color("3d3a36"), "high": Color("a9b1c6"), "steps": 4})
			connect_nodes(v, m, 0)
			connect_nodes(e, m, 1)
			connect_nodes(m, r, 0)
			connect_nodes(r, "out", 0)
			nodes["out"].pos = Vector2(700, 100)
		"Wood":
			var s := add_node("stripes", Vector2(20, 20), {"count": 6, "width": 0.6})
			var n := add_node("noise", Vector2(20, 230), {"scale": 6})
			var m := add_node("mix", Vector2(250, 100), {"factor": 0.3})
			var r := add_node("ramp", Vector2(450, 100), {"low": Color("6e5a4a"), "high": Color("d8c3a5"), "steps": 3})
			connect_nodes(s, m, 0)
			connect_nodes(n, m, 1)
			connect_nodes(m, r, 0)
			connect_nodes(r, "out", 0)
			nodes["out"].pos = Vector2(700, 100)
		"Hex Tiles":
			var t := add_node("tiles", Vector2(20, 40), {"scale": 4})
			var r := add_node("ramp", Vector2(270, 40), {"low": Color("1f3b5c"), "high": Color("58a6e6")})
			connect_nodes(t, r, 0)
			connect_nodes(r, "out", 0)
		"Star Badge":
			var bg := add_node("color", Vector2(20, 20), {"color": Color("2f6fb0")})
			var fg := add_node("color", Vector2(20, 160), {"color": Color("f7d488")})
			var sh := add_node("shape", Vector2(20, 300), {"sides": 5, "size": 0.42, "star": 0.55, "rotate": -90.0})
			var m := add_node("mix", Vector2(300, 120))
			connect_nodes(bg, m, 0)
			connect_nodes(fg, m, 1)
			connect_nodes(sh, m, 2)
			connect_nodes(m, "out", 0)
			nodes["out"].pos = Vector2(560, 120)
