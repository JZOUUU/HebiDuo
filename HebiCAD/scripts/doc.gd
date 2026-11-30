extends RefCounted
## The document: objects + one shared texture atlas, with snapshot undo/redo and file I/O.

const MeshObj = preload("res://scripts/mesh_obj.gd")
const Exporter = preload("res://scripts/exporter.gd")
const FbxWriter = preload("res://scripts/fbx_writer.gd")
const Importer = preload("res://scripts/importer.gd")
const MAX_UNDO := 60

## The 32-colour quick palette. Customisable per document (right-click a swatch in Paint ›
## Palette); this is the default new documents start with. It is a convenience / optional paint
## constraint only — the texture itself stays full 32-bit colour, so it is never lossy.
const DEFAULT_PALETTE := [
	"1b1f2b", "3a4157", "6b7591", "a9b1c6", "e9ecf2", "ffffff", "3d3a36", "7a756c",
	"5c2a1e", "9c4a2f", "d9774a", "f2a65a", "f7d488", "fff1c1", "6e5a4a", "a8896c",
	"2f4a2a", "467a3c", "79b55b", "b8dd8a", "1f3b5c", "2f6fb0", "58a6e6", "a7d8f5",
	"4a2a5c", "7d4fa3", "b98ad9", "f0b3d6", "8c2335", "d1424f", "f28079", "d8c3a5",
]

var objects: Array = []
var texture: Image
var tex_pixel := true      # true = pixel art (nearest filtering, hard brush); false = smooth
var palette: Array = []    # 32 hex strings; the quick-pick / optional paint-snap colours
var file_path := ""
var dirty := false
var undo_stack: Array = []
var redo_stack: Array = []


func _init() -> void:
	new_document()


func new_document(tex_size := 128) -> void:
	objects = []
	texture = Image.create(tex_size, tex_size, false, Image.FORMAT_RGBA8)
	texture.fill(Color("f4ecd8"))
	tex_pixel = true
	palette = DEFAULT_PALETTE.duplicate()
	file_path = ""
	dirty = false
	undo_stack.clear()
	redo_stack.clear()


# ---------------------------------------------------------------- undo

func snapshot() -> Dictionary:
	var objs := []
	for o in objects:
		var c = MeshObj.new()
		c.copy_from(o)
		objs.append(c)
	return {"objs": objs, "tex": texture.duplicate(), "pixel": tex_pixel, "palette": palette.duplicate()}


func restore(s: Dictionary) -> void:
	objects = []
	for o in s.objs:
		var c = MeshObj.new()
		c.copy_from(o)
		objects.append(c)
	texture = s.tex.duplicate()
	tex_pixel = s.get("pixel", true)
	palette = s.get("palette", DEFAULT_PALETTE).duplicate()


## Call BEFORE modifying the document.
func push_undo() -> void:
	undo_stack.push_back(snapshot())
	if undo_stack.size() > MAX_UNDO:
		undo_stack.pop_front()
	redo_stack.clear()
	dirty = true


## Drop the last pushed snapshot (e.g. a cancelled drag) and restore it.
func cancel_last() -> void:
	if undo_stack.is_empty():
		return
	restore(undo_stack.pop_back())


func undo() -> bool:
	if undo_stack.is_empty():
		return false
	redo_stack.push_back(snapshot())
	restore(undo_stack.pop_back())
	dirty = true
	return true


func redo() -> bool:
	if redo_stack.is_empty():
		return false
	undo_stack.push_back(snapshot())
	restore(redo_stack.pop_back())
	dirty = true
	return true


# ---------------------------------------------------------------- file I/O
# Models are saved straight to standard formats Blender opens: .glb/.gltf, .obj (+.mtl, png), .fbx.

const SAVE_FORMATS := ["glb", "gltf", "obj", "fbx"]


func save_file(path: String) -> Error:
	var ext := path.get_extension().to_lower()
	var err: Error
	match ext:
		"obj": err = Exporter.export_obj(self, path)
		"glb", "gltf": err = Exporter.export_gltf(self, path)
		"fbx": err = FbxWriter.export_fbx(self, path)
		_: return ERR_FILE_UNRECOGNIZED
	if err == OK:
		file_path = path
		dirty = false
	return err


func load_file(path: String) -> Error:
	var res: Dictionary = Importer.import_file(path)
	if res.has("error"):
		return res.error
	if res.objects.is_empty():
		return ERR_FILE_CORRUPT
	objects = res.objects
	if res.texture != null:
		texture = res.texture
		tex_pixel = res.pixel
	else:
		texture = Image.create(128, 128, false, Image.FORMAT_RGBA8)
		texture.fill(Color("f4ecd8"))
		tex_pixel = true
	# Model file formats (glb/obj/fbx) don't carry a custom palette, so loaded files always
	# start from the default 32 colours. Palette customisation is a session/undo-stack thing.
	palette = DEFAULT_PALETTE.duplicate()
	undo_stack.clear()
	redo_stack.clear()
	dirty = false
	file_path = path
	return OK


func import_texture(path: String) -> Error:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return ERR_FILE_CORRUPT
	img.convert(Image.FORMAT_RGBA8)
	push_undo()
	texture = img
	# Small images are treated as pixel art, larger ones (photos, painted textures) as smooth.
	tex_pixel = max(img.get_width(), img.get_height()) <= 256
	return OK
