extends SceneTree
## Builds the slim asset set for the Android version of HebiBuild (personal use only, never shared).
## Copies .glb models with their embedded textures scaled down (meshes, node names and materials stay
## exactly the same, so saved scenes, parts and doors still match), plus the paintable texture packs.
##
##   godot --headless --path <project> -s res://tools/make_mobile_assets.gd -- --src "<packs>" --dst "<out>" [--max 256] [--report]

const TEXTURE_PACKS := ["PSX Textures", "Experimental Textures - A Bonus Mini Pack"]
## Skyboxes for Decorate > Environment: 4096 px wide originals, 2048 is plenty on a phone.
const SKY_PACK := "Brutal Skyboxes"
const SKY_MAX := 2048
const SKIP_PACKS := ["ROT - Horror Audio Bundle", "Rust & Blood - SFX Library", "Crocotile Tilesheets"]

var max_px := 256
var report := false
var skies_only := false  # --skies-only: just (re)make the skyboxes
var bytes_in := 0
var bytes_out := 0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var src := ""
	var dst := ""
	for i in args.size():
		match args[i]:
			"--src": src = args[i + 1]
			"--dst": dst = args[i + 1]
			"--max": max_px = int(args[i + 1])
			"--report": report = true
			"--skies-only": skies_only = true
	src = src.replace("\\", "/").trim_suffix("/")
	dst = dst.replace("\\", "/").trim_suffix("/")
	if src == "" or (dst == "" and not report):
		printerr("usage: -- --src <packs> --dst <out> [--max 256] [--report]")
		quit(1)
		return
	var n := 0
	for f in ([] as PackedStringArray) if skies_only else _find(src, ["glb"]):
		var rel := f.substr(src.length() + 1)
		if rel.get_slice("/", 0) in SKIP_PACKS:
			continue
		var data := FileAccess.get_file_as_bytes(f)
		bytes_in += data.size()
		var out := _shrink_glb(data)
		if out.is_empty():
			printerr("could not read ", f, " - copied as is")
			out = data
		bytes_out += out.size()
		if not report:
			_write(dst.path_join(rel), out)
		n += 1
		if n % 100 == 0:
			print("  %d models, %d MB -> %d MB" % [n, bytes_in >> 20, bytes_out >> 20])
	print("MODELS %d: %d MB -> %d MB" % [n, bytes_in >> 20, bytes_out >> 20])
	var tin := 0
	var tout := 0
	for pack in [SKY_PACK] + ([] if skies_only else TEXTURE_PACKS):
		for f in _find(src.path_join(pack), ["png", "jpg", "jpeg"]):
			if pack == SKY_PACK and not f.get_file().to_lower().contains("skybox"):
				continue  # previews etc.
			var data := FileAccess.get_file_as_bytes(f)
			tin += data.size()
			var res := _shrink_image(data, f.get_extension().to_lower(), SKY_MAX if pack == SKY_PACK else max_px)
			var out: PackedByteArray = res[0]
			var rel := f.substr(src.length() + 1)
			if res[1] != f.get_extension().to_lower():
				rel = rel.get_basename() + "." + res[1]
			tout += out.size()
			if not report:
				_write(dst.path_join(rel), out)
	print("TEXTURES: %d MB -> %d MB" % [tin >> 20, tout >> 20])
	if not report:
		var mf := FileAccess.open(dst.path_join("scene_builder_portable.txt"), FileAccess.WRITE)
		mf.store_string("Bundled asset packs for HebiBuild (personal use).")
		mf.close()
	quit(0)


func _write(path: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var fa := FileAccess.open(path, FileAccess.WRITE)
	fa.store_buffer(data)
	fa.close()


func _find(root: String, exts: Array) -> PackedStringArray:
	var out: PackedStringArray = []
	var dirs: Array[String] = [root]
	while not dirs.is_empty():
		var d_path: String = dirs.pop_front()
		var d := DirAccess.open(d_path)
		if d == null:
			continue
		for f in d.get_files():
			if f.get_extension().to_lower() in exts:
				out.append(d_path.path_join(f))
		for s in d.get_directories():
			dirs.append(d_path.path_join(s))
	out.sort()
	return out


## Returns [bytes, extension]. Images larger than max_px are scaled down (kept as PNG).
func _shrink_image(data: PackedByteArray, ext: String, limit := -1) -> Array:
	var lim := max_px if limit < 0 else limit
	var img := Image.new()
	var err := img.load_png_from_buffer(data) if ext == "png" else img.load_jpg_from_buffer(data)
	if err != OK:
		return [data, ext]
	var big := maxi(img.get_width(), img.get_height())
	if big <= lim:
		return [data, ext]
	var k := float(lim) / big
	img.resize(maxi(1, roundi(img.get_width() * k)), maxi(1, roundi(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	var png := img.save_png_to_buffer()
	if ext == "png" or png.size() < data.size():
		return [png, "png"]
	return [img.save_jpg_to_buffer(0.9), ext]


## Rewrites a .glb with its embedded images scaled down; everything else is byte-for-byte the same.
func _shrink_glb(data: PackedByteArray) -> PackedByteArray:
	if data.size() < 20 or data.decode_u32(0) != 0x46546C67:
		return PackedByteArray()
	var pos := 12
	var json_text := ""
	var bin := PackedByteArray()
	while pos + 8 <= data.size():
		var clen := data.decode_u32(pos)
		var ctype := data.decode_u32(pos + 4)
		var chunk := data.slice(pos + 8, pos + 8 + clen)
		if ctype == 0x4E4F534A:
			json_text = chunk.get_string_from_utf8()
		elif ctype == 0x004E4942:
			bin = chunk
		pos += 8 + clen
	var j: Variant = JSON.parse_string(json_text)
	if not (j is Dictionary):
		return PackedByteArray()
	var gl: Dictionary = j
	var views: Array = gl.get("bufferViews", [])
	if views.is_empty() or bin.is_empty():
		return data
	var replace := {}  # view index -> new bytes
	for im in gl.get("images", []):
		if not (im is Dictionary) or not im.has("bufferView"):
			continue
		var vi := int(im.bufferView)
		var v: Dictionary = views[vi]
		var off := int(v.get("byteOffset", 0))
		var raw := bin.slice(off, off + int(v.byteLength))
		var mime := String(im.get("mimeType", "image/png"))
		var res := _shrink_image(raw, "png" if mime.ends_with("png") else "jpg")
		if (res[0] as PackedByteArray).size() < raw.size():
			replace[vi] = res[0]
			im["mimeType"] = "image/png" if res[1] == "png" else "image/jpeg"
	if replace.is_empty():
		return data
	var nb := PackedByteArray()
	for vi in views.size():
		var v: Dictionary = views[vi]
		if int(v.get("buffer", 0)) != 0:
			continue
		var bytes: PackedByteArray
		if replace.has(vi):
			bytes = replace[vi]
		else:
			var off := int(v.get("byteOffset", 0))
			bytes = bin.slice(off, off + int(v.byteLength))
		while nb.size() % 8 != 0:
			nb.append(0)
		v["byteOffset"] = nb.size()
		v["byteLength"] = bytes.size()
		nb.append_array(bytes)
	while nb.size() % 4 != 0:
		nb.append(0)
	gl.buffers[0]["byteLength"] = nb.size()
	var jb := _json(gl).to_utf8_buffer()
	while jb.size() % 4 != 0:
		jb.append(0x20)
	var out := PackedByteArray()
	out.resize(12)
	out.encode_u32(0, 0x46546C67)
	out.encode_u32(4, 2)
	out.encode_u32(8, 12 + 8 + jb.size() + 8 + nb.size())
	var h := PackedByteArray()
	h.resize(8)
	h.encode_u32(0, jb.size())
	h.encode_u32(4, 0x4E4F534A)
	out.append_array(h)
	out.append_array(jb)
	h.encode_u32(0, nb.size())
	h.encode_u32(4, 0x004E4942)
	out.append_array(h)
	out.append_array(nb)
	return out


## JSON text with whole numbers written as integers (glTF indices must be ints).
func _json(v: Variant) -> String:
	match typeof(v):
		TYPE_DICTIONARY:
			var parts: PackedStringArray = []
			for k in v:
				parts.append(JSON.stringify(String(k)) + ":" + _json(v[k]))
			return "{" + ",".join(parts) + "}"
		TYPE_ARRAY:
			var parts: PackedStringArray = []
			for e in v:
				parts.append(_json(e))
			return "[" + ",".join(parts) + "]"
		TYPE_FLOAT:
			if is_finite(v) and v == floorf(v) and absf(v) < 9.0e15:
				return str(int(v))
			return JSON.stringify(v, "", false, true)
	return JSON.stringify(v)