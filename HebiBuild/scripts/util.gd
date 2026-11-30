class_name Util
extends RefCounted
## Shared helpers: mesh walking, bounds, texture loading, file scanning, debug drawing.

const IMAGE_EXTS: Array[String] = ["png", "jpg", "jpeg", "webp", "tga", "bmp"]
## Model formats picked up when scanning asset folders (see ModelIO for the readers).
const MODEL_EXTS: Array[String] = ["glb", "gltf", "fbx", "obj", "dae", "stl", "ply"]
const BOX_EDGES := [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]

## When true, materials use nearest-neighbour filtering (crisp PSX look).
static var pixel_filter := true
static var _texture_cache := {}


static func mesh_instances(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if root is MeshInstance3D and not root.has_meta("editor_only"):
		out.append(root as MeshInstance3D)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		if not n.has_meta("editor_only"):
			out.append(n as MeshInstance3D)
	return out


## Removes editor helpers (light bulbs, pick bodies) from a duplicated tree before export.
static func strip_editor_nodes(root: Node) -> void:
	for n in root.find_children("*", "", true, false):
		# editor helpers, pick bodies and parts you hid in the parts tree
		if is_instance_valid(n) and (n.has_meta("editor_only") or n is StaticBody3D and n.has_meta("placed_object")
				or n is Node3D and not (n as Node3D).visible):
			n.get_parent().remove_child(n)
			n.free()


## AABB of all meshes under `root`, expressed in root's local space (root's own transform excluded).
static func local_aabb(root: Node) -> AABB:
	var result := AABB()
	var first := true
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var a: AABB = xf * (n as MeshInstance3D).mesh.get_aabb()
			result = a if first else result.merge(a)
			first = false
		for c in n.get_children():
			if c is Node3D:
				stack.append([c, xf * (c as Node3D).transform])
	return result


## Relative node path from `root` to `node`, built without needing the scene tree.
static func rel_path(root: Node, node: Node) -> String:
	var parts: PackedStringArray = []
	var n := node
	while n != null and n != root:
		parts.insert(0, String(n.name))
		n = n.get_parent()
	return "." if parts.is_empty() else "/".join(parts)


## Transform of `node` relative to `root` (root's own transform excluded).
static func transform_between(root: Node, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


static func apply_filter(mat: Material) -> void:
	if mat is BaseMaterial3D:
		(mat as BaseMaterial3D).texture_filter = (
			BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if pixel_filter
			else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)


## Set by the app: finds files whose saved path is from another PC (see AssetLibrary.resolve).
static var path_resolver: Callable


const AUDIO_EXTS: Array[String] = ["ogg", "wav", "mp3"]
static var _audio_cache := {}


## Loads an .ogg / .wav / .mp3 file from disk (any folder) as an AudioStream.
static func load_audio(path: String, loop := true) -> AudioStream:
	if path_resolver.is_valid():
		path = path_resolver.call(path)
	var key := "%s|%s" % [path, loop]
	if _audio_cache.has(key):
		return _audio_cache[key]
	if not FileAccess.file_exists(path):
		return null
	var s: AudioStream = null
	match path.get_extension().to_lower():
		"ogg":
			var o := AudioStreamOggVorbis.load_from_file(path)
			if o != null:
				o.loop = loop
			s = o
		"mp3":
			var m := AudioStreamMP3.new()
			m.data = FileAccess.get_file_as_bytes(path)
			m.loop = loop
			s = m
		"wav":
			var w := AudioStreamWAV.load_from_file(path)
			if w != null and loop:
				var bytes_per := (2 if w.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if w.stereo else 1)
				w.loop_mode = AudioStreamWAV.LOOP_FORWARD
				w.loop_begin = 0
				w.loop_end = w.data.size() / maxi(1, bytes_per)
			s = w
	if s != null:
		s.resource_name = path.get_file().get_basename()
		_audio_cache[key] = s
	return s


static func load_texture(path: String) -> Texture2D:
	if path_resolver.is_valid():
		path = path_resolver.call(path)
	if _texture_cache.has(path):
		return _texture_cache[path]
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	tex.resource_name = path.get_file().get_basename()
	_texture_cache[path] = tex
	return tex


## Recursively collects files with one of `exts` under `root`.
static func find_files(root: String, exts: Array[String], limit := 100000) -> PackedStringArray:
	var out: PackedStringArray = []
	var dirs: Array[String] = [root]
	while not dirs.is_empty() and out.size() < limit:
		var dir_path: String = dirs.pop_front()
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		for f in d.get_files():
			if f.get_extension().to_lower() in exts:
				out.append(dir_path.path_join(f))
		for sub in d.get_directories():
			dirs.append(dir_path.path_join(sub))
	return out


## Bakes every mesh under `root` (with its transform) into one ArrayMesh, keeping one surface per material.
## Used for foliage, which is drawn with MultiMesh (one mesh per plant type).
static func merge_meshes(root: Node3D) -> ArrayMesh:
	var out := ArrayMesh.new()
	for mi in mesh_instances(root):
		if mi.mesh == null:
			continue
		var xf := transform_between(root, mi)
		var nb := xf.basis.inverse().transposed()
		for s in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for i in v.size():
				v[i] = xf * v[i]
			arr[Mesh.ARRAY_VERTEX] = v
			if arr[Mesh.ARRAY_NORMAL] != null:
				var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
				for i in n.size():
					n[i] = (nb * n[i]).normalized()
				arr[Mesh.ARRAY_NORMAL] = n
			arr[Mesh.ARRAY_TANGENT] = null
			arr[Mesh.ARRAY_BONES] = null
			arr[Mesh.ARRAY_WEIGHTS] = null
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			out.surface_set_material(out.get_surface_count() - 1, mi.get_active_material(s))
	return out if out.get_surface_count() > 0 else null


static func draw_box(im: ImmediateMesh, xf: Transform3D, b: AABB, col: Color) -> void:
	var c: Array[Vector3] = []
	for i in 8:
		c.append(xf * b.get_endpoint(i))
	for e in BOX_EDGES:
		im.surface_set_color(col)
		im.surface_add_vertex(c[e[0]])
		im.surface_set_color(col)
		im.surface_add_vertex(c[e[1]])
