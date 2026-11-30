class_name ModelIO
extends RefCounted
## Loads 3D models from every common format at runtime (no Godot import step):
##   glTF / GLB (Blender, Unreal, Godot, most tools)  - Godot's GLTFDocument
##   FBX (Unity, Unreal, Maya, 3ds Max, Blender)       - Godot's FBXDocument (ufbx)
##   OBJ + MTL, STL, PLY                               - readers below
##   DAE / Collada (SketchUp, older tools)             - DaeReader
##   Godot scenes .tscn / .scn and mesh resources .tres / .res
## and writes OBJ + MTL and STL (FBX: FbxWriter, glTF / Godot: the app's other exporters).

const IMPORT_EXTS: Array[String] = ["glb", "gltf", "fbx", "obj", "dae", "stl", "ply", "tscn", "scn", "tres", "res"]
## Model packs often ship the same model in several formats; the catalogue shows one, in this order of preference.
const PRIORITY := {"glb": 0, "gltf": 1, "fbx": 2, "dae": 3, "obj": 4, "ply": 5, "stl": 6, "tscn": 7, "scn": 7, "tres": 8, "res": 8}
const FILE_FILTERS := ["*.glb, *.gltf, *.fbx, *.obj, *.dae, *.stl, *.ply, *.tscn, *.scn ; All 3D models",
	"*.glb, *.gltf ; glTF", "*.fbx ; FBX", "*.obj ; Wavefront OBJ", "*.dae ; Collada", "*.stl ; STL", "*.ply ; PLY",
	"*.tscn, *.scn ; Godot scene", "*.tres, *.res ; Godot mesh"]

const DaeReader := preload("res://scripts/dae_reader.gd")


static func is_model(path: String) -> bool:
	return path.get_extension().to_lower() in IMPORT_EXTS


## Loads any supported model file as a node tree (not in the scene tree). Returns null on failure.
static func load_model(path: String) -> Node3D:
	if not FileAccess.file_exists(path):
		return null
	var ext := path.get_extension().to_lower()
	var root: Node3D = null
	match ext:
		"glb", "gltf":
			root = _load_with(GLTFDocument.new(), GLTFState.new(), path)
		"fbx":
			if ClassDB.class_exists("FBXDocument"):
				root = _load_with(ClassDB.instantiate("FBXDocument"), ClassDB.instantiate("FBXState"), path)
		"obj":
			root = load_obj(path)
		"stl":
			root = load_stl(path)
		"ply":
			root = load_ply(path)
		"dae":
			root = DaeReader.load_dae(path)
		"tscn", "scn", "tres", "res":
			root = load_godot(path)
	if root != null and String(root.name) == "":
		root.name = path.get_file().get_basename().validate_node_name()
	return root


static func _load_with(doc: GLTFDocument, state: GLTFState, path: String) -> Node3D:
	if doc.append_from_file(path, state) != OK:
		return null
	var scn := doc.generate_scene(state)
	var root: Node3D = null
	if scn is Node3D:
		root = scn as Node3D
	elif scn != null:
		root = Node3D.new()
		root.add_child(scn)
	if root != null and path.get_extension().to_lower() == "fbx":
		_fix_missing_textures(root, path)
	return root


## FBX files often point at textures on the author's PC: find them by material / model name instead.
static func _fix_missing_textures(root: Node3D, path: String) -> void:
	for mi in Util.mesh_instances(root):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if not (m is BaseMaterial3D) or (m as BaseMaterial3D).albedo_texture != null:
				continue
			for guess in [m.resource_name, path.get_file().get_basename()]:
				if guess == "":
					continue
				var f := find_texture(path, guess + ".png")
				if f != "":
					var t := Util.load_texture(f)
					if t != null:
						var m2 := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
						m2.albedo_texture = t
						m2.albedo_color = Color(1, 1, 1, m2.albedo_color.a)
						Util.apply_filter(m2)
						mi.mesh.surface_set_material(s, m2)
						break


static var _tex_index := {}


## Finds a texture a model refers to, even when the stored path is from another PC ("C:/wood.png"):
## next to the model, in nearby Textures folders, then anywhere in the model's pack by file name.
static func find_texture(model_path: String, ref: String) -> String:
	ref = ref.strip_edges().replace("\\", "/")
	if ref == "":
		return ""
	var dir := model_path.get_base_dir()
	var name_ := ref.get_file()
	for cand in [ref, dir.path_join(ref), dir.path_join(name_)]:
		if FileAccess.file_exists(cand):
			return cand
	var d := dir
	for up in 4:
		for sub in ["", "Textures", "textures", "Texture", "Materials"]:
			var cand := d.path_join(sub).path_join(name_) if sub != "" else d.path_join(name_)
			if FileAccess.file_exists(cand):
				return cand
		if d.get_base_dir() == d:
			break
		d = d.get_base_dir()
	# last resort: every image in the pack, indexed once. The pack = the nearest folder (up to 5 up) that has a
	# Textures folder, else 3 folders up (so a model in Downloads doesn't scan the whole PC)
	var pack := dir
	var probe := dir
	var found_pack := false
	for up in 6:
		if DirAccess.dir_exists_absolute(probe.path_join("Textures")) or DirAccess.dir_exists_absolute(probe.path_join("textures")):
			pack = probe
			found_pack = true
			break
		if probe.get_base_dir() == probe:
			break
		probe = probe.get_base_dir()
	if not found_pack:
		for up in 3:
			if pack.get_base_dir() != pack:
				pack = pack.get_base_dir()
	if not _tex_index.has(pack):
		var idx := {}
		for f in Util.find_files(pack, Util.IMAGE_EXTS, 20000):
			var k := f.get_file().to_lower()
			if not idx.has(k):
				idx[k] = f
		_tex_index[pack] = idx
	var hit: String = (_tex_index[pack] as Dictionary).get(name_.to_lower(), "")
	if hit == "" and name_.get_extension() == "":
		for e in Util.IMAGE_EXTS:
			hit = (_tex_index[pack] as Dictionary).get((name_ + "." + e).to_lower(), "")
			if hit != "":
				break
	return hit


# --- Godot scenes / meshes ---------------------------------------------------------------

## A .tscn / .scn (e.g. one exported from HebiBuild or another self-contained Godot scene), or a mesh resource.
## Physics, cameras and environment nodes are made inert so they don't fight the editor.
static func load_godot(path: String) -> Node3D:
	var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if res is Mesh:
		var holder := Node3D.new()
		var mi := MeshInstance3D.new()
		mi.name = path.get_file().get_basename().validate_node_name()
		mi.mesh = res
		holder.add_child(mi)
		return holder
	if not (res is PackedScene):
		return null
	var inst := (res as PackedScene).instantiate()
	if inst == null:
		return null
	var root: Node3D
	if inst is Node3D:
		root = inst
	else:
		root = Node3D.new()
		root.add_child(inst)
	for n in root.find_children("*", "", true, false):
		if n is WorldEnvironment or n is Camera3D or n is DirectionalLight3D or n is AnimationPlayer:
			n.get_parent().remove_child(n)
			n.free()
		elif n is CollisionObject3D:
			(n as CollisionObject3D).collision_layer = 0
			(n as CollisionObject3D).collision_mask = 0
			if n is RigidBody3D:
				(n as RigidBody3D).freeze = true
		if is_instance_valid(n) and n.get_script() != null:
			n.set_script(null)  # no game code runs in the editor
	return root


# --- OBJ + MTL ---------------------------------------------------------------------------

static func load_obj(path: String) -> Node3D:
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return null
	var dir := path.get_base_dir()
	var pos := PackedVector3Array()
	var uvs := PackedVector2Array()
	var nrm := PackedVector3Array()
	var mats := {}
	var groups := {}           # object name -> {material name -> Array of corners [vi, ti, ni] (3 per triangle)}
	var order: Array[String] = []
	var cur_obj := path.get_file().get_basename()
	var cur_mat := ""
	for raw in text.split("\n"):
		var line := raw.strip_edges().replace("\t", " ")
		if line == "" or line.begins_with("#"):
			continue
		var p := line.split(" ", false)
		match p[0]:
			"v":
				if p.size() >= 4:
					pos.append(Vector3(float(p[1]), float(p[2]), float(p[3])))
			"vt":
				if p.size() >= 2:
					uvs.append(Vector2(float(p[1]), 1.0 - (float(p[2]) if p.size() > 2 else 0.0)))
			"vn":
				if p.size() >= 4:
					nrm.append(Vector3(float(p[1]), float(p[2]), float(p[3])))
			"o", "g":
				if p.size() > 1:
					cur_obj = " ".join(p.slice(1))
			"usemtl":
				cur_mat = " ".join(p.slice(1)) if p.size() > 1 else ""
			"mtllib":
				for f in p.slice(1):
					_load_mtl(dir.path_join(f), mats)
			"f":
				var corners: Array = []
				for tok in p.slice(1):
					var ids := tok.split("/")
					var vi := _obj_index(ids[0], pos.size())
					var ti := _obj_index(ids[1], uvs.size()) if ids.size() > 1 and ids[1] != "" else -1
					var ni := _obj_index(ids[2], nrm.size()) if ids.size() > 2 and ids[2] != "" else -1
					corners.append([vi, ti, ni])
				if not groups.has(cur_obj):
					groups[cur_obj] = {}
					order.append(cur_obj)
				var g: Dictionary = groups[cur_obj]
				if not g.has(cur_mat):
					g[cur_mat] = []
				var arr: Array = g[cur_mat]
				for k in range(1, corners.size() - 1):
					# OBJ is counter-clockwise; Godot's front faces are clockwise
					arr.append(corners[0])
					arr.append(corners[k + 1])
					arr.append(corners[k])
	var root := Node3D.new()
	root.name = path.get_file().get_basename().validate_node_name()
	for obj_name in order:
		var mesh := ArrayMesh.new()
		var g: Dictionary = groups[obj_name]
		for mat_name: String in g:
			var corners: Array = g[mat_name]
			if corners.is_empty():
				continue
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var has_n := true
			for c: Array in corners:
				if int(c[2]) < 0:
					has_n = false
					break
			for c: Array in corners:
				var vi: int = c[0]
				if vi < 0 or vi >= pos.size():
					continue
				if has_n and int(c[2]) < nrm.size():
					st.set_normal(nrm[c[2]])
				if int(c[1]) >= 0 and int(c[1]) < uvs.size():
					st.set_uv(uvs[c[1]])
				st.add_vertex(pos[vi])
			if not has_n:
				st.generate_normals()
			st.index()
			st.set_material(mats.get(mat_name, _default_material(mat_name)))
			st.commit(mesh)
			mesh.surface_set_name(mesh.get_surface_count() - 1, mat_name if mat_name != "" else "default")
		if mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = obj_name.validate_node_name()
		mi.mesh = mesh
		root.add_child(mi, true)
	return root if root.get_child_count() > 0 else null


static func _obj_index(s: String, count: int) -> int:
	if s == "":
		return -1
	var i := int(s)
	return count + i if i < 0 else i - 1


static func _load_mtl(path: String, mats: Dictionary) -> void:
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return
	var cur: StandardMaterial3D = null
	for raw in text.split("\n"):
		var line := raw.strip_edges().replace("\t", " ")
		if line == "" or line.begins_with("#"):
			continue
		var p := line.split(" ", false)
		var key := p[0].to_lower()
		if key == "newmtl":
			cur = _default_material(" ".join(p.slice(1)))
			mats[" ".join(p.slice(1))] = cur
		elif cur == null:
			continue
		elif key == "kd" and p.size() >= 4:
			cur.albedo_color = Color(float(p[1]), float(p[2]), float(p[3]), cur.albedo_color.a)
		elif key == "d" and p.size() >= 2:
			_set_alpha(cur, float(p[1]))
		elif key == "tr" and p.size() >= 2:
			_set_alpha(cur, 1.0 - float(p[1]))
		elif key == "ns" and p.size() >= 2:
			cur.roughness = clampf(1.0 - sqrt(clampf(float(p[1]) / 1000.0, 0.0, 1.0)), 0.05, 1.0)
		elif key == "map_kd" and p.size() >= 2:
			var f := find_texture(path, p[p.size() - 1])
			var tex := Util.load_texture(f) if f != "" else null
			if tex != null:
				cur.albedo_texture = tex
				cur.albedo_color = Color(1, 1, 1, cur.albedo_color.a)


static func _set_alpha(m: StandardMaterial3D, a: float) -> void:
	m.albedo_color.a = clampf(a, 0.0, 1.0)
	if a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA


static func _default_material(name_: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = name_ if name_ != "" else "default"
	m.roughness = 0.9
	Util.apply_filter(m)
	return m


# --- STL ---------------------------------------------------------------------------------

## STL (3D printing / CAD): binary or text. STL files are usually Z-up, so they are turned to Godot's Y-up.
static func load_stl(path: String) -> Node3D:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 15:
		return null
	var tris := PackedVector3Array()
	var n_bin := bytes.decode_u32(80) if bytes.size() >= 84 else 0
	if bytes.size() >= 84 and 84 + n_bin * 50 == bytes.size():
		for i in n_bin:
			var o := 84 + i * 50 + 12
			for k in 3:
				tris.append(Vector3(bytes.decode_float(o + k * 12), bytes.decode_float(o + k * 12 + 4), bytes.decode_float(o + k * 12 + 8)))
	else:
		for raw in bytes.get_string_from_utf8().split("\n"):
			var p := raw.strip_edges().split(" ", false)
			if p.size() >= 4 and p[0] == "vertex":
				tris.append(Vector3(float(p[1]), float(p[2]), float(p[3])))
	if tris.size() < 3:
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, tris.size() - 2, 3):
		for k in [0, 2, 1]:  # counter-clockwise -> Godot clockwise
			var v: Vector3 = tris[i + k]
			st.add_vertex(Vector3(v.x, v.z, -v.y))  # Z-up -> Y-up
	st.generate_normals()
	st.set_material(_default_material("stl"))
	return _single(path, st.commit())


static func _single(path: String, mesh: Mesh) -> Node3D:
	var root := Node3D.new()
	root.name = path.get_file().get_basename().validate_node_name()
	var mi := MeshInstance3D.new()
	mi.name = root.name
	mi.mesh = mesh
	root.add_child(mi)
	return root


# --- PLY ---------------------------------------------------------------------------------

## PLY (scans, photogrammetry, Blender): text or binary, with normals / UVs / vertex colours.
static func load_ply(path: String) -> Node3D:
	var bytes := FileAccess.get_file_as_bytes(path)
	var head_end := -1
	for i in range(0, mini(bytes.size() - 10, 65536)):
		if bytes[i] == 0x65 and bytes.slice(i, i + 10).get_string_from_ascii() == "end_header":
			head_end = i + 10
			while head_end < bytes.size() and bytes[head_end] != 0x0A:
				head_end += 1
			head_end += 1
			break
	if head_end < 0:
		return null
	var header := bytes.slice(0, head_end).get_string_from_ascii().split("\n")
	var fmt := "ascii"
	var elements: Array = []   # [name, count, props: [[name, type, list_count_type]]]
	for raw in header:
		var p := raw.strip_edges().split(" ", false)
		if p.is_empty():
			continue
		if p[0] == "format":
			fmt = p[1]
		elif p[0] == "element":
			elements.append([p[1], int(p[2]), []])
		elif p[0] == "property" and not elements.is_empty():
			if p[1] == "list":
				elements[-1][2].append([p[4], p[3], p[2]])
			else:
				elements[-1][2].append([p[2], p[1], ""])
	var verts: Array = []
	var faces: Array = []
	if fmt == "ascii":
		var lines := bytes.slice(head_end).get_string_from_utf8().split("\n", false)
		var li := 0
		for e: Array in elements:
			for r in int(e[1]):
				if li >= lines.size():
					break
				var vals := lines[li].strip_edges().split(" ", false)
				li += 1
				var rec := {}
				var vi := 0
				for prop: Array in e[2]:
					if prop[2] != "":
						var n := int(vals[vi])
						vi += 1
						var lst := []
						for k in n:
							lst.append(int(vals[vi]))
							vi += 1
						rec[prop[0]] = lst
					else:
						rec[prop[0]] = float(vals[vi])
						vi += 1
				if e[0] == "vertex":
					verts.append(rec)
				elif e[0] == "face":
					faces.append(rec)
	else:
		var sp := StreamPeerBuffer.new()
		sp.data_array = bytes.slice(head_end)
		sp.big_endian = fmt.begins_with("binary_big")
		for e: Array in elements:
			for r in int(e[1]):
				var rec := {}
				for prop: Array in e[2]:
					if prop[2] != "":
						var n := int(_ply_read(sp, prop[2]))
						var lst := []
						for k in n:
							lst.append(int(_ply_read(sp, prop[1])))
						rec[prop[0]] = lst
					else:
						rec[prop[0]] = _ply_read(sp, prop[1])
				if e[0] == "vertex":
					verts.append(rec)
				elif e[0] == "face":
					faces.append(rec)
	if verts.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES if not faces.is_empty() else Mesh.PRIMITIVE_POINTS)
	var has_n: bool = (verts[0] as Dictionary).has("nx")
	var has_c: bool = (verts[0] as Dictionary).has("red")
	var col_scale := 1.0 / 255.0
	if has_c and float(verts[0].red) <= 1.0 and float(verts[0].get("green", 0)) <= 1.0 and float(verts[0].get("blue", 0)) <= 1.0:
		col_scale = 1.0
	var add := func(v: Dictionary) -> void:
		if has_n:
			st.set_normal(Vector3(v.nx, v.ny, v.nz))
		if has_c:
			st.set_color(Color(float(v.red) * col_scale, float(v.get("green", 0)) * col_scale, float(v.get("blue", 0)) * col_scale))
		for uk in [["u", "v"], ["s", "t"], ["texture_u", "texture_v"]]:
			if v.has(uk[0]):
				st.set_uv(Vector2(float(v[uk[0]]), 1.0 - float(v.get(uk[1], 0.0))))
				break
		st.add_vertex(Vector3(v.x, v.y, v.z))
	if faces.is_empty():
		for v: Dictionary in verts:
			add.call(v)
	else:
		for f: Dictionary in faces:
			var idx: Array = f.get("vertex_indices", f.get("vertex_index", []))
			for k in range(1, idx.size() - 1):
				for c in [idx[0], idx[k + 1], idx[k]]:
					if int(c) < verts.size():
						add.call(verts[c])
	if not has_n and not faces.is_empty():
		st.generate_normals()
	var m := _default_material("ply")
	if has_c:
		m.vertex_color_use_as_albedo = true
	st.set_material(m)
	return _single(path, st.commit())


static func _ply_read(sp: StreamPeerBuffer, t: String) -> float:
	match t:
		"char", "int8": return sp.get_8()
		"uchar", "uint8": return sp.get_u8()
		"short", "int16": return sp.get_16()
		"ushort", "uint16": return sp.get_u16()
		"int", "int32": return sp.get_32()
		"uint", "uint32": return sp.get_u32()
		"float", "float32": return sp.get_float()
		"double", "float64": return sp.get_double()
	return 0.0


# --- Writers: OBJ + MTL, STL -------------------------------------------------------------

## items: [{name, xf (world Transform3D), mesh (ArrayMesh, local space; surface materials set)}]
## Textures are saved as PNGs next to the file in "<name>_textures".
static func save_obj(path: String, items: Array) -> Error:
	var base := path.get_basename()
	var mtl_path := base + ".mtl"
	var tex_dir := base + "_textures"
	var mats := {}      # Material -> name
	var tex_done := {}  # Texture -> relative path
	var o := PackedStringArray(["# Exported from HebiBuild", "mtllib " + mtl_path.get_file()])
	var vbase := 1
	var tbase := 1
	var nbase := 1
	var used := {}
	for it: Dictionary in items:
		var mesh: Mesh = it.mesh
		var xf: Transform3D = it.xf
		var nb := xf.basis.inverse().transposed()
		var oname := String(it.name).replace(" ", "_")
		var dup := 1
		while used.has(oname):
			dup += 1
			oname = "%s_%d" % [String(it.name).replace(" ", "_"), dup]
		used[oname] = true
		o.append("o " + oname)
		for s in mesh.get_surface_count():
			if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arr := mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if idx.is_empty():
				idx.resize(v.size())
				for i in v.size():
					idx[i] = i
			for p in v:
				var w := xf * p
				o.append("v %.6f %.6f %.6f" % [w.x, w.y, w.z])
			for t in uv:
				o.append("vt %.6f %.6f" % [t.x, 1.0 - t.y])
			for q in n:
				var wn := (nb * q).normalized()
				o.append("vn %.6f %.6f %.6f" % [wn.x, wn.y, wn.z])
			var mat := mesh.surface_get_material(s)
			if not mats.has(mat):
				mats[mat] = _mat_name(mat, mats.size())
			o.append("usemtl " + String(mats[mat]))
			var hu := not uv.is_empty()
			var hn := not n.is_empty()
			for i in range(0, idx.size() - 2, 3):
				var f := "f"
				for k in [0, 2, 1]:  # Godot clockwise -> OBJ counter-clockwise
					var j := idx[i + k]
					if hu and hn:
						f += " %d/%d/%d" % [j + vbase, j + tbase, j + nbase]
					elif hu:
						f += " %d/%d" % [j + vbase, j + tbase]
					elif hn:
						f += " %d//%d" % [j + vbase, j + nbase]
					else:
						f += " %d" % (j + vbase)
				o.append(f)
			vbase += v.size()
			tbase += uv.size()
			nbase += n.size()
	var mtl := PackedStringArray(["# Exported from HebiBuild"])
	for mat: Variant in mats:
		mtl.append("newmtl " + String(mats[mat]))
		var c := Color.WHITE
		var tex: Texture2D = null
		if mat is BaseMaterial3D:
			c = (mat as BaseMaterial3D).albedo_color
			tex = (mat as BaseMaterial3D).albedo_texture
		mtl.append("Kd %.4f %.4f %.4f" % [c.r, c.g, c.b])
		if c.a < 0.999:
			mtl.append("d %.4f" % c.a)
		if tex != null:
			var rel := save_texture(tex, tex_dir, tex_done)
			if rel != "":
				mtl.append("map_Kd " + rel)
	var f1 := FileAccess.open(path, FileAccess.WRITE)
	if f1 == null:
		return FileAccess.get_open_error()
	f1.store_string("\n".join(o) + "\n")
	f1.close()
	var f2 := FileAccess.open(mtl_path, FileAccess.WRITE)
	if f2 == null:
		return FileAccess.get_open_error()
	f2.store_string("\n".join(mtl) + "\n")
	f2.close()
	return OK


static func _mat_name(m: Variant, i: int) -> String:
	var nm := ""
	if m is Resource:
		nm = (m as Resource).resource_name
	if nm == "":
		nm = "material_%d" % i
	return nm.replace(" ", "_").validate_filename()


## Saves a texture as PNG into `dir` (once per texture). Returns its path relative to the model file.
static func save_texture(tex: Texture2D, dir: String, done: Dictionary) -> String:
	if done.has(tex):
		return done[tex]
	var img := tex.get_image()
	if img == null or img.is_empty():
		done[tex] = ""
		return ""
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	DirAccess.make_dir_recursive_absolute(dir)
	var nm := tex.resource_name if tex.resource_name != "" else "texture_%d" % done.size()
	nm = nm.validate_filename()
	var file := nm + ".png"
	var k := 1
	while done.values().has(dir.get_file() + "/" + file):
		file = "%s_%d.png" % [nm, k]
		k += 1
	img.save_png(dir.path_join(file))
	done[tex] = dir.get_file() + "/" + file
	return done[tex]


## Binary STL of everything (Z-up, like 3D printing / CAD tools expect).
static func save_stl(path: String, items: Array) -> Error:
	var tris := PackedVector3Array()
	for it: Dictionary in items:
		var mesh: Mesh = it.mesh
		var xf: Transform3D = it.xf
		for s in mesh.get_surface_count():
			if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arr := mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if idx.is_empty():
				idx.resize(v.size())
				for i in v.size():
					idx[i] = i
			for i in range(0, idx.size() - 2, 3):
				for k in [0, 2, 1]:
					var w := xf * v[idx[i + k]]
					tris.append(Vector3(w.x, -w.z, w.y))  # Y-up -> Z-up
	var sp := StreamPeerBuffer.new()
	var head := "Exported from HebiBuild".to_ascii_buffer()
	head.resize(80)
	sp.put_data(head)
	sp.put_u32(tris.size() / 3)
	for i in range(0, tris.size(), 3):
		var n := (tris[i + 1] - tris[i]).cross(tris[i + 2] - tris[i]).normalized()
		for q in [n, tris[i], tris[i + 1], tris[i + 2]]:
			sp.put_float(q.x)
			sp.put_float(q.y)
			sp.put_float(q.z)
		sp.put_u16(0)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(sp.data_array)
	f.close()
	return OK
