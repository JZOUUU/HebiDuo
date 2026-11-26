extends SceneTree
## Icons for the Hebi Duo package, made from Windows' own emoji font (nothing drawn or generated):
##   Hebi Duo  = 🐍 + 📐 together     -> res://icon.png, tools/hebiduo.ico
##   HebiCAD   = 📐 (triangular ruler) -> tools/hebicad.png, tools/hebicad.ico
## (HebiBuild keeps its 🐍 icon from its own project.)
## Run: godot --headless --path . --script tools/make_icons.gd

const FONT := "C:/Windows/Fonts/seguiemj.ttf"
const SNAKE := 0x1F40D
const RULER := 0x1F4D0
const SIZES := [16, 24, 32, 48, 64, 128, 256]
const BG := Color(0.07, 0.07, 0.085)
const PURPLE := Color(0.63, 0.44, 0.96)
const GREEN := Color(0.45, 0.88, 0.52)


func _initialize() -> void:
	var snake := _glyph(SNAKE, 220)
	var ruler := _glyph(RULER, 220)
	if snake == null or ruler == null:
		quit(1)
		return
	var duo := _tile(256, [[snake, Vector2(0.36, 0.42), 0.56], [ruler, Vector2(0.66, 0.64), 0.5]], PURPLE)
	duo.save_png(ProjectSettings.globalize_path("res://icon.png"))
	_ico(duo, ProjectSettings.globalize_path("res://tools/hebiduo.ico"))
	var cad := _tile(256, [[ruler, Vector2(0.5, 0.5), 0.72]], GREEN)
	cad.save_png(ProjectSettings.globalize_path("res://tools/hebicad.png"))
	_ico(cad, ProjectSettings.globalize_path("res://tools/hebicad.ico"))
	print("ICONS ok: icon.png, tools/hebiduo.ico, tools/hebicad.png, tools/hebicad.ico")
	quit()


func _glyph(cp: int, px: int) -> Image:
	if not FileAccess.file_exists(FONT):
		push_error("Segoe UI Emoji not found")
		return null
	var font := FontFile.new()
	font.load_dynamic_font(FONT)
	var ts := TextServerManager.get_primary_interface()
	var rid := font.get_rids()[0]
	var size := Vector2i(px, 0)
	var g := ts.font_get_glyph_index(rid, px, cp, 0)
	if g == 0:
		return null
	ts.font_render_glyph(rid, size, g)
	var atlas := ts.font_get_texture_image(rid, size, ts.font_get_glyph_texture_idx(rid, size, g))
	var uv := ts.font_get_glyph_uv_rect(rid, size, g)
	if atlas == null or uv.size.x < 1:
		return null
	atlas.convert(Image.FORMAT_RGBA8)
	return atlas.get_region(Rect2i(uv))


## Rounded app-black square with a coloured rim; each item = [image, centre (0-1), size (0-1 of the tile)].
func _tile(s: int, items: Array, rim: Color) -> Image:
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var r := s * 0.23
	var inset := s * 0.03
	for y in s:
		for x in s:
			var d := _rrect(Vector2(x + 0.5, y + 0.5), Vector2(inset, inset), Vector2(s - inset, s - inset), r)
			var a := clampf(0.5 - d, 0.0, 1.0)
			if a <= 0.0:
				continue
			var ring := clampf(1.0 - absf(d + s * 0.012) / (s * 0.012), 0.0, 1.0)
			img.set_pixel(x, y, Color(BG.lerp(rim, ring * 0.8), a))
	for it: Array in items:
		var e := (it[0] as Image).duplicate() as Image
		var target := int(s * float(it[2]))
		var k := float(target) / maxf(e.get_width(), e.get_height())
		e.resize(maxi(1, int(e.get_width() * k)), maxi(1, int(e.get_height() * k)), Image.INTERPOLATE_LANCZOS)
		var c: Vector2 = it[1] * s
		img.blend_rect(e, Rect2i(Vector2i.ZERO, e.get_size()), Vector2i(int(c.x - e.get_width() * 0.5), int(c.y - e.get_height() * 0.5)))
	return img


static func _rrect(p: Vector2, a: Vector2, b: Vector2, r: float) -> float:
	var c := (a + b) * 0.5
	var h := (b - a) * 0.5 - Vector2(r, r)
	var q := (p - c).abs() - h
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r


func _ico(big: Image, path: String) -> void:
	var pngs: Array[PackedByteArray] = []
	for s: int in SIZES:
		var img := big.duplicate() as Image
		if s != 256:
			img.resize(s, s, Image.INTERPOLATE_LANCZOS)
		pngs.append(img.save_png_to_buffer())
	var out := StreamPeerBuffer.new()
	out.put_u16(0)
	out.put_u16(1)
	out.put_u16(SIZES.size())
	var offset := 6 + 16 * SIZES.size()
	for i in SIZES.size():
		var s: int = SIZES[i]
		out.put_u8(0 if s >= 256 else s)
		out.put_u8(0 if s >= 256 else s)
		out.put_u8(0)
		out.put_u8(0)
		out.put_u16(1)
		out.put_u16(32)
		out.put_u32(pngs[i].size())
		out.put_u32(offset)
		offset += pngs[i].size()
	for p in pngs:
		out.put_data(p)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(out.data_array)
	f.close()
