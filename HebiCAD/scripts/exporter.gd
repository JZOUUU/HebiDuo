extends RefCounted
## Exports a document to Wavefront OBJ (+MTL +PNG) and glTF 2.0 (.glb / .gltf).
## Materials are grouped per colour (or the texture) plus per-face transparency/reflectivity:
## glTF uses alpha + metallic/roughness, MTL uses d / Pm / Pr (what Blender reads).

const MeshObj = preload("res://scripts/mesh_obj.gd")


## Material name for a face, e.g. "col_d9774a", "textured", "col_d9774a_t40_r75". Per-face directions are
## added as "_od-30x50" (light "ld", transparency "od", reflectivity "rd"; -100..100), so HebiCAD gets them
## back when it opens the file. Other tools just see a material name.
static func mat_name(f: Dictionary) -> String:
	var n: String = "textured" if f.t else "col_" + f.c.to_html(false)
	var tr: int = f.get("o", 0)
	var rf: int = f.get("r", 0)
	if tr > 0:
		n += "_t%d" % tr
	if rf > 0:
		n += "_r%d" % rf
	for k in MeshObj.DIR_KEYS:
		if f.get(k) != null:
			var d: Vector2 = f[k]
			n += "_%s%dx%d" % [k, int(round(d.x * 100.0)), int(round(d.y * 100.0))]
	return n


## 0 = matte, 100 = a full polished mirror (tiles, polished metal).
static func roughness_for(rf: int) -> float:
	if rf >= 100:
		return 0.0
	return lerp(0.9, 0.08, rf / 100.0)


## Writes `path` (.obj), a sibling .mtl and, if any face is textured, a sibling _tex.png.
static func export_obj(doc, path: String) -> Error:
	var base := path.get_basename()
	var mtl_path := base + ".mtl"
	var png_path := base + "_tex.png"
	var uses_tex := false
	var mats := {}            # name -> sample face
	for o in doc.objects:
		for f in o.faces:
			mats[mat_name(f)] = f
			if f.t:
				uses_tex = true
	var s := PackedStringArray()
	s.append("# Exported by HebiCAD")
	s.append("mtllib " + mtl_path.get_file())
	var vbase := 1
	var vtbase := 1
	var vnbase := 1
	for o in doc.objects:
		s.append("o " + o.name.replace(" ", "_"))
		for i in o.verts.size():
			var p: Vector3 = o.world_vert(i)
			s.append("v %.6f %.6f %.6f" % [p.x, p.y, p.z])
		var lines := {}  # material -> PackedStringArray of face lines
		var vt_count := 0
		for fi in o.faces.size():
			var f = o.faces[fi]
			var n: Vector3 = o.face_normal_world(fi)
			s.append("vn %.6f %.6f %.6f" % [n.x, n.y, n.z])
			var parts := PackedStringArray()
			for k in f.v.size():
				var uv: Vector2 = f.uv[k]
				s.append("vt %.6f %.6f" % [uv.x, 1.0 - uv.y])
				parts.append("%d/%d/%d" % [vbase + f.v[k], vtbase + vt_count, vnbase + fi])
				vt_count += 1
			var mat := mat_name(f)
			if not lines.has(mat):
				lines[mat] = PackedStringArray()
			lines[mat].append("f " + " ".join(parts))
		for mat in lines.keys():
			s.append("usemtl " + mat)
			s.append_array(lines[mat])
		vbase += o.verts.size()
		vtbase += vt_count
		vnbase += o.faces.size()
	var fh := FileAccess.open(path, FileAccess.WRITE)
	if fh == null:
		return FileAccess.get_open_error()
	fh.store_string("\n".join(s) + "\n")
	fh.close()

	var m := PackedStringArray(["# HebiCAD materials"])
	for name in mats.keys():
		var f: Dictionary = mats[name]
		var c: Color = Color.WHITE if f.t else f.c.srgb_to_linear()   # Blender reads Kd as linear
		var tr: int = f.get("o", 0)
		var rf: int = f.get("r", 0)
		m.append("newmtl " + name)
		m.append("Kd %.4f %.4f %.4f" % [c.r, c.g, c.b])
		m.append("Ka 0 0 0")
		m.append("Ks %.4f %.4f %.4f" % [rf / 100.0, rf / 100.0, rf / 100.0])
		m.append("d %.4f" % (1.0 - tr / 100.0))
		m.append("Pm %.4f" % (rf / 100.0))
		m.append("Pr %.4f" % roughness_for(rf))
		m.append("illum %d" % (3 if rf > 0 else (4 if tr > 0 else 1)))
		if f.t:
			m.append("map_Kd " + png_path.get_file())
		m.append("")
	if uses_tex:
		var err: Error = doc.texture.save_png(png_path)
		if err != OK:
			return err
	var mf := FileAccess.open(mtl_path, FileAccess.WRITE)
	if mf == null:
		return FileAccess.get_open_error()
	mf.store_string("\n".join(m) + "\n")
	mf.close()
	return OK


## Builds a plain Godot scene (one MeshInstance3D per object, one surface per material) and
## writes it with Godot's GLTFDocument. Extension picks .glb or .gltf.
static func export_gltf(doc, path: String) -> Error:
	var root := Node3D.new()
	root.name = "HebiCAD"
	var tex := ImageTexture.create_from_image(doc.texture)
	var mats := {}
	for o in doc.objects:
		var mesh := ArrayMesh.new()
		var groups := {}
		for f in o.faces:
			groups[mat_name(f)] = f
		for key in groups.keys():
			var sample: Dictionary = groups[key]
			var arr: Array = o.build_arrays(func(f): return mat_name(f) == key)
			if not mats.has(key):
				var cm := StandardMaterial3D.new()
				cm.resource_name = key
				var tr: int = sample.get("o", 0)
				var rf: int = sample.get("r", 0)
				if sample.t:
					cm.albedo_texture = tex
					if doc.tex_pixel:
						cm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				else:
					cm.albedo_color = sample.c
				if tr > 0:
					cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					cm.albedo_color.a = 1.0 - tr / 100.0
				cm.metallic = rf / 100.0
				cm.roughness = roughness_for(rf)
				mats[key] = cm
			arr[Mesh.ARRAY_COLOR] = null
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.surface_set_material(mesh.get_surface_count() - 1, mats[key])
		var mi := MeshInstance3D.new()
		mi.name = o.name.replace(" ", "_")
		mi.mesh = mesh
		mi.transform = o.xform
		root.add_child(mi)
		mi.owner = root
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_scene(root, state)
	if err == OK:
		err = gltf.write_to_filesystem(state, path)
	root.free()
	return err
