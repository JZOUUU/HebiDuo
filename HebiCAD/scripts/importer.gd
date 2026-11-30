extends RefCounted
## Opens glTF (.glb/.gltf), FBX and OBJ files as editable HebiCAD objects.
## glTF/FBX are read with Godot's importers (triangles), then welded and flat
## triangles are merged back into polygons. OBJ keeps its polygons exactly.
## Returns {"objects": [...], "texture": Image or null, "pixel": bool} or {"error": Error}.

const MeshObj = preload("res://scripts/mesh_obj.gd")
const Ops = preload("res://scripts/ops.gd")

const FORMATS := ["glb", "gltf", "obj", "fbx"]


static func import_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": ERR_FILE_NOT_FOUND}
	match path.get_extension().to_lower():
		"obj":
			return _import_obj(path)
		"glb", "gltf":
			var d := GLTFDocument.new()
			var s := GLTFState.new()
			s.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
			var err := d.append_from_file(path, s)
			if err != OK:
				return {"error": err}
			return _from_scene(d.generate_scene(s))
		"fbx":
			var d := FBXDocument.new()
			var s := FBXState.new()
			var err := d.append_from_file(path, s)
			if err != OK:
				return {"error": err}
			return _from_scene(d.generate_scene(s))
	return {"error": ERR_FILE_UNRECOGNIZED}


# ---------------------------------------------------------------- scenes (glTF / FBX)

static func _from_scene(root: Node) -> Dictionary:
	if root == null:
		return {"error": ERR_PARSE_ERROR}
	var objects := []
	var tex_img: Image = null
	var tex_ref = null
	var pixel := false
	for node in _mesh_nodes(root):
		var mesh: Mesh = node.mesh
		if node is ImporterMeshInstance3D:
			mesh = node.mesh.get_mesh() if node.mesh else null
		if mesh == null:
			continue
		var o = MeshObj.new()
		o.name = str(node.name)
		o.xform = _xform_to_root(node, root)
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var mat: Material = null
			if node is MeshInstance3D:
				mat = node.material_override if node.material_override else node.get_surface_override_material(si)
			if mat == null:
				mat = mesh.surface_get_material(si)
			var col := Color.WHITE
			var textured := false
			var tr := 0
			var rf := 0
			if mat is BaseMaterial3D:
				col = mat.albedo_color
				if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					tr = int(round((1.0 - mat.albedo_color.a) * 100.0))
				rf = int(round(mat.metallic * 100.0))
				# HebiCAD names materials like "col_d9774a_t40_r75"; use that when the
				# importer did not map the values (Godot's FBX importer ignores them).
				var parsed := _props_from_name(str(mat.resource_name))
				if tr == 0 and parsed.x >= 0:
					tr = parsed.x
				if rf == 0 and parsed.y >= 0:
					rf = parsed.y
				var t: Texture2D = mat.albedo_texture
				if t != null:
					if tex_ref == null:
						var img := t.get_image()
						if img != null and not img.is_empty():
							if img.is_compressed():
								img.decompress()
							img.convert(Image.FORMAT_RGBA8)
							tex_img = img
							tex_ref = t
							pixel = mat.texture_filter in [BaseMaterial3D.TEXTURE_FILTER_NEAREST, BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS]
					textured = t == tex_ref
			_add_triangles(o, arr, Color(col, 1.0), textured, clampi(tr, 0, 100), clampi(rf, 0, 100), dirs_from_name(str(mat.resource_name) if mat != null else ""))
		if o.faces.is_empty():
			continue
		_weld(o)
		Ops.rebuild_polygons(o)
		objects.append(o)
	root.free()
	if tex_img != null and not pixel:
		pixel = max(tex_img.get_width(), tex_img.get_height()) <= 256
	return {"objects": objects, "texture": tex_img, "pixel": pixel}


## Per-face directions written by HebiCAD into material names ("_od-30x50"); {} if there are none.
static func dirs_from_name(n: String) -> Dictionary:
	var out := {}
	var re := RegEx.create_from_string("_(ld|od|rd)(-?\\d+)x(-?\\d+)")
	for m in re.search_all(n):
		out[m.get_string(1)] = Vector2(m.get_string(2).to_int(), m.get_string(3).to_int()) / 100.0
	return out


static func _props_from_name(n: String) -> Vector2i:
	var out := Vector2i(-1, -1)
	var re := RegEx.create_from_string("_t(\\d+)")
	var m := re.search(n)
	if m:
		out.x = m.get_string(1).to_int()
	re = RegEx.create_from_string("_r(\\d+)")
	m = re.search(n)
	if m:
		out.y = m.get_string(1).to_int()
	return out


static func _mesh_nodes(n: Node) -> Array:
	var out := []
	if n is MeshInstance3D or n is ImporterMeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_mesh_nodes(c))
	return out


static func _xform_to_root(n: Node, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur := n
	while cur != null and cur != root:
		if cur is Node3D:
			t = cur.transform * t
		cur = cur.get_parent()
	return t


static func _add_triangles(o, arr: Array, col: Color, textured: bool, tr := 0, rf := 0, dirs := {}) -> void:
	var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uvs = arr[Mesh.ARRAY_TEX_UV]
	var cols = arr[Mesh.ARRAY_COLOR]
	var idx = arr[Mesh.ARRAY_INDEX]
	var base: int = o.verts.size()
	for p in pos:
		o.verts.append(p)
	var tri := PackedInt32Array()
	if idx == null or idx.is_empty():
		for i in pos.size():
			tri.append(i)
	else:
		tri = idx
	for t in range(0, tri.size() - 2, 3):
		# Godot triangles are clockwise from the front; HebiCAD faces are counter-clockwise.
		var a: int = tri[t]
		var b: int = tri[t + 2]
		var c: int = tri[t + 1]
		var fuv := []
		for i in [a, b, c]:
			fuv.append(uvs[i] if uvs != null and i < uvs.size() else Vector2.ZERO)
		var fc := col
		if cols != null and not cols.is_empty() and not textured:
			fc = Color(col * cols[a], 1.0)
		var face := MeshObj.make_face([base + a, base + b, base + c], fc, fuv, textured)
		face.o = tr
		face.r = rf
		for k in dirs:
			face[k] = dirs[k]
		o.faces.append(face)


## Merge vertices that share a position (imported meshes split them per normal/UV).
static func _weld(o) -> void:
	var key_to_new := {}
	var remap := PackedInt32Array()
	remap.resize(o.verts.size())
	var nverts := []
	for i in o.verts.size():
		var v: Vector3 = o.verts[i]
		var key := Vector3i((v * 10000.0).round())
		if not key_to_new.has(key):
			key_to_new[key] = nverts.size()
			nverts.append(v)
		remap[i] = key_to_new[key]
	o.verts = nverts
	for f in o.faces:
		var nv := PackedInt32Array()
		for vi in f.v:
			nv.append(remap[vi])
		f.v = nv
	o.cleanup()


# ---------------------------------------------------------------- OBJ

static func _import_obj(path: String) -> Dictionary:
	var txt := FileAccess.get_file_as_string(path)
	var base_dir := path.get_base_dir()
	var positions := []
	var texcoords := []
	var materials := {}       # name -> {"c": Color, "map": String}
	var objects := []
	var cur = null
	var cur_mat := ""
	var used := {}            # global index -> local index (per object)
	var tex_img: Image = null
	var tex_map := ""
	for raw in txt.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var parts := line.split(" ", false)
		match parts[0]:
			"mtllib":
				materials.merge(_read_mtl(base_dir.path_join(line.substr(7).strip_edges())))
			"v":
				positions.append(Vector3(parts[1].to_float(), parts[2].to_float(), parts[3].to_float()))
			"vt":
				texcoords.append(Vector2(parts[1].to_float(), 1.0 - (parts[2].to_float() if parts.size() > 2 else 0.0)))
			"o", "g":
				if cur != null and cur.faces.size() > 0:
					objects.append(cur)
				if cur == null or cur.faces.size() > 0:
					cur = MeshObj.new()
					used = {}
				cur.name = line.substr(2).strip_edges() if line.length() > 2 else "Mesh"
			"usemtl":
				cur_mat = line.substr(7).strip_edges()
			"f":
				if cur == null:
					cur = MeshObj.new()
					cur.name = path.get_file().get_basename()
					used = {}
				var m: Dictionary = materials.get(cur_mat, {"c": Color.WHITE, "map": "", "o": 0, "r": 0})
				var textured: bool = m.map != ""
				if textured and tex_img == null:
					var ipath: String = base_dir.path_join(m.map)
					var img := Image.load_from_file(ipath) if FileAccess.file_exists(ipath) else null
					if img != null and not img.is_empty():
						img.convert(Image.FORMAT_RGBA8)
						tex_img = img
						tex_map = m.map
				textured = textured and m.map == tex_map and tex_img != null
				var idx := []
				var fuv := []
				for k in range(1, parts.size()):
					var refs := parts[k].split("/")
					var vi := refs[0].to_int()
					vi = vi - 1 if vi > 0 else positions.size() + vi
					if not used.has(vi):
						used[vi] = cur.verts.size()
						cur.verts.append(positions[vi])
					idx.append(used[vi])
					var uv := Vector2.ZERO
					if refs.size() > 1 and refs[1] != "":
						var ti := refs[1].to_int()
						ti = ti - 1 if ti > 0 else texcoords.size() + ti
						if ti >= 0 and ti < texcoords.size():
							uv = texcoords[ti]
					fuv.append(uv)
				if idx.size() >= 3:
					var face := MeshObj.make_face(idx, m.c, fuv, textured)
					face.o = m.get("o", 0)
					face.r = m.get("r", 0)
					var dd := dirs_from_name(cur_mat)
					for k in dd:
						face[k] = dd[k]
					cur.faces.append(face)
	if cur != null and cur.faces.size() > 0:
		objects.append(cur)
	for o in objects:
		_weld(o)
		# OBJ positions are absolute: put each object's origin at the centre of its base.
		var box: AABB = o.aabb_world()
		var pivot := Vector3(box.get_center().x, box.position.y, box.get_center().z)
		for i in o.verts.size():
			o.verts[i] -= pivot
		o.xform.origin = pivot
	var pixel: bool = tex_img != null and max(tex_img.get_width(), tex_img.get_height()) <= 256
	return {"objects": objects, "texture": tex_img, "pixel": pixel}


static func _read_mtl(path: String) -> Dictionary:
	var out := {}
	if not FileAccess.file_exists(path):
		return out
	var cur := ""
	for raw in FileAccess.get_file_as_string(path).split("\n"):
		var line := raw.strip_edges()
		var parts := line.split(" ", false)
		if parts.is_empty():
			continue
		match parts[0]:
			"newmtl":
				cur = line.substr(7).strip_edges()
				out[cur] = {"c": Color.WHITE, "map": "", "o": 0, "r": 0}
			"Kd":
				if cur != "" and parts.size() >= 4:
					out[cur].c = Color(parts[1].to_float(), parts[2].to_float(), parts[3].to_float()).linear_to_srgb()
			"d":
				if cur != "" and parts.size() >= 2:
					out[cur].o = clampi(int(round((1.0 - parts[1].to_float()) * 100.0)), 0, 100)
			"Tr":
				if cur != "" and parts.size() >= 2:
					out[cur].o = clampi(int(round(parts[1].to_float() * 100.0)), 0, 100)
			"Pm":
				if cur != "" and parts.size() >= 2:
					out[cur].r = clampi(int(round(parts[1].to_float() * 100.0)), 0, 100)
			"map_Kd":
				if cur != "":
					out[cur].map = parts[parts.size() - 1]
	return out
