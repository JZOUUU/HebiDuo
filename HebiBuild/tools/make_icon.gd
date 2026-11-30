extends SceneTree
## Builds the HebiBuild icon from the snake emoji (U+1F40D) in Windows' own Segoe UI Emoji font,
## placed on a plain rounded square in the app colours. Nothing is drawn or generated - it's the system emoji.
## Writes icon.png (256 px, app/window icon) and tools/hebibuild.ico (Windows shortcut icon, 16-256 px).
## Run: godot --headless --path . --script tools/make_icon.gd

const FONT := "C:/Windows/Fonts/seguiemj.ttf"
const SNAKE := 0x1F40D
const SIZES := [16, 24, 32, 48, 64, 128, 256]
const BG := Color(0.07, 0.07, 0.085)
const RING := Color(0.63, 0.44, 0.96)


func _initialize() -> void:
	var emoji := _emoji_image(220)
	if emoji == null:
		quit(1)
		return
	var colourful := _is_colour(emoji)
	print("ICON emoji %dx%d colour=%s" % [emoji.get_width(), emoji.get_height(), colourful])
	var big := _tile(256, emoji)
	big.save_png(ProjectSettings.globalize_path("res://icon.png"))
	var pngs: Array[PackedByteArray] = []
	for s: int in SIZES:
		var img := big.duplicate() as Image
		if s != 256:
			img.resize(s, s, Image.INTERPOLATE_LANCZOS)
		pngs.append(img.save_png_to_buffer())
	_write_ico(ProjectSettings.globalize_path("res://tools/hebibuild.ico"), pngs)
	print("ICON ok: icon.png + tools/hebibuild.ico")
	quit()


## Rasterises the emoji glyph from the system font (colour layers included when the font has them).
func _emoji_image(px: int) -> Image:
	if not FileAccess.file_exists(FONT):
		push_error("Segoe UI Emoji not found at " + FONT)
		return null
	var font := FontFile.new()
	font.load_dynamic_font(FONT)
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	var ts := TextServerManager.get_primary_interface()
	var rid := font.get_rids()[0]
	var size := Vector2i(px, 0)
	var glyph := ts.font_get_glyph_index(rid, px, SNAKE, 0)
	if glyph == 0:
		push_error("No snake glyph in the font")
		return null
	ts.font_render_glyph(rid, size, glyph)
	var tex_idx := ts.font_get_glyph_texture_idx(rid, size, glyph)
	var uv := ts.font_get_glyph_uv_rect(rid, size, glyph)
	var atlas := ts.font_get_texture_image(rid, size, tex_idx)
	if atlas == null or uv.size.x < 1:
		push_error("Glyph did not render")
		return null
	atlas.convert(Image.FORMAT_RGBA8)
	return atlas.get_region(Rect2i(uv))


func _is_colour(img: Image) -> bool:
	for y in range(0, img.get_height(), 4):
		for x in range(0, img.get_width(), 4):
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and (absf(c.r - c.g) > 0.12 or absf(c.g - c.b) > 0.12):
				return true
	return false


## Plain rounded square (app black with a purple rim) with the emoji centred on it.
func _tile(s: int, emoji: Image) -> Image:
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var r := s * 0.23
	var inset := s * 0.03
	for y in s:
		for x in s:
			var d := _round_rect_dist(Vector2(x + 0.5, y + 0.5), Vector2(inset, inset), Vector2(s - inset, s - inset), r)
			var a := clampf(0.5 - d, 0.0, 1.0)
			if a <= 0.0:
				continue
			var ring := clampf(1.0 - absf(d + s * 0.012) / (s * 0.012), 0.0, 1.0)
			img.set_pixel(x, y, Color(BG.lerp(RING, ring * 0.8), a))
	var e := emoji.duplicate() as Image
	var target := int(s * 0.74)
	var k := float(target) / maxf(e.get_width(), e.get_height())
	e.resize(maxi(1, int(e.get_width() * k)), maxi(1, int(e.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	img.blend_rect(e, Rect2i(Vector2i.ZERO, e.get_size()), Vector2i((s - e.get_width()) / 2, (s - e.get_height()) / 2))
	return img


static func _round_rect_dist(p: Vector2, a: Vector2, b: Vector2, r: float) -> float:
	var c := (a + b) * 0.5
	var h := (b - a) * 0.5 - Vector2(r, r)
	var q := (p - c).abs() - h
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r


## ICO file with PNG-compressed entries (Windows Vista and later).
static func _write_ico(path: String, pngs: Array[PackedByteArray]) -> void:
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
