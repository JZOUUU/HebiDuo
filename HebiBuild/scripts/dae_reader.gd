extends RefCounted
## Collada (.dae) reader: meshes (triangles / polylist / polygons), node hierarchy and transforms,
## materials with diffuse colour / texture, Z-up files and units. Skinning and animation are ignored
## (skinned meshes come in in their bind pose).


static func load_dae(path: String) -> Node3D:
	var xml := _parse(path)
	if xml.is_empty():
		return null
	var ids := {}
	_index(xml, ids)
	var dir := path.get_base_dir()
	var collada := _child(xml, "COLLADA")
	if collada.is_empty():
		return null
	# --- images, effects, materials
	var images := {}
	for lib in _children(collada, "library_images"):
		for img in _children(lib, "image"):
			var init := _child(img, "init_from")
			var file := _text(init)
			if file == "":
				file = _text(_child(init, "ref"))
			images[String(img.attrs.get("id", ""))] = _resolve_file(dir, file)
	var effects := {}
	for lib in _children(collada, "library_effects"):
		for fx in _children(lib, "effect"):
			effects[String(fx.attrs.get("id", ""))] = _effect(fx, images)
	var materials := {}
	for lib in _children(collada, "library_materials"):
		for m in _children(lib, "material"):
			var url := String(_child(m, "instance_effect").get("attrs", {}).get("url", "")).trim_prefix("#")
			var e: Dictionary = effects.get(url, {})
			materials[String(m.attrs.get("id", ""))] = _make_material(String(m.attrs.get("name", m.attrs.get("id", ""))), e)
	# --- geometries
	var geoms := {}
	for lib in _children(collada, "library_geometries"):
		for g in _children(lib, "geometry"):
			var mesh_node := _child(g, "mesh")
			if not mesh_node.is_empty():
				geoms[String(g.attrs.get("id", ""))] = _mesh(mesh_node)
	# skinned meshes: controller -> its source geometry
	var controllers := {}
	for lib in _children(collada, "library_controllers"):
		for c in _children(lib, "controller"):
			var skin := _child(c, "skin")
			if not skin.is_empty():
				controllers[String(c.attrs.get("id", ""))] = String(skin.attrs.get("source", "")).trim_prefix("#")
	# --- scene
	var root := Node3D.new()
	root.name = path.get_file().get_basename().validate_node_name()
	var asset := _child(collada, "asset")
	var unit := float(_child(asset, "unit").get("attrs", {}).get("meter", "1"))
	var up := _text(_child(asset, "up_axis")).strip_edges().to_upper()
	var fix := Basis.IDENTITY
	if up == "Z_UP":
		fix = Basis(Vector3.RIGHT, -PI * 0.5)
	elif up == "X_UP":
		fix = Basis(Vector3.BACK, PI * 0.5)
	root.transform = Transform3D(fix.scaled(Vector3.ONE * (unit if unit > 0.0 else 1.0)), Vector3.ZERO)
	var scene_url := ""
	var sc := _child(collada, "scene")
	if not sc.is_empty():
		scene_url = String(_child(sc, "instance_visual_scene").get("attrs", {}).get("url", "")).trim_prefix("#")
	var vs: Dictionary = ids.get(scene_url, {})
	if vs.is_empty():
		for lib in _children(collada, "library_visual_scenes"):
			for v in _children(lib, "visual_scene"):
				vs = v
				break
	var ctx := {"geoms": geoms, "materials": materials, "controllers": controllers, "ids": ids}
	if not vs.is_empty():
		for n in _children(vs, "node"):
			_build_node(n, root, ctx)
	else:
		for gid: String in geoms:
			_add_geometry(root, gid, {}, ctx)
	return root if not root.find_children("*", "MeshInstance3D", true, false).is_empty() else null


static func _build_node(n: Dictionary, parent: Node3D, ctx: Dictionary) -> void:
	var node := Node3D.new()
	node.name = String(n.attrs.get("name", n.attrs.get("id", "node"))).validate_node_name()
	var xf := Transform3D.IDENTITY
	for c: Dictionary in n.children:
		var nums := _floats(_text(c))
		match String(c.name):
			"matrix":
				if nums.size() >= 16:
					xf = xf * Transform3D(Basis(Vector3(nums[0], nums[4], nums[8]), Vector3(nums[1], nums[5], nums[9]),
						Vector3(nums[2], nums[6], nums[10])), Vector3(nums[3], nums[7], nums[11]))
			"translate":
				if nums.size() >= 3:
					xf = xf * Transform3D(Basis.IDENTITY, Vector3(nums[0], nums[1], nums[2]))
			"rotate":
				if nums.size() >= 4 and Vector3(nums[0], nums[1], nums[2]).length() > 0.0:
					xf = xf * Transform3D(Basis(Vector3(nums[0], nums[1], nums[2]).normalized(), deg_to_rad(nums[3])), Vector3.ZERO)
			"scale":
				if nums.size() >= 3:
					xf = xf * Transform3D(Basis.from_scale(Vector3(nums[0], nums[1], nums[2])), Vector3.ZERO)
	node.transform = xf
	parent.add_child(node, true)
	for c: Dictionary in n.children:
		match String(c.name):
			"instance_geometry":
				_add_geometry(node, String(c.attrs.get("url", "")).trim_prefix("#"), _bindings(c), ctx)
			"instance_controller":
				var cid := String(c.attrs.get("url", "")).trim_prefix("#")
				_add_geometry(node, String(ctx.controllers.get(cid, "")), _bindings(c), ctx)
			"instance_node":
				var target: Dictionary = (ctx.ids as Dictionary).get(String(c.attrs.get("url", "")).trim_prefix("#"), {})
				if not target.is_empty():
					_build_node(target, node, ctx)
			"node":
				_build_node(c, node, ctx)


static func _bindings(inst: Dictionary) -> Dictionary:
	var out := {}
	var bm := _child(inst, "bind_material")
	var tc := _child(bm, "technique_common")
	for im in _children(tc, "instance_material"):
		out[String(im.attrs.get("symbol", ""))] = String(im.attrs.get("target", "")).trim_prefix("#")
	return out


static func _add_geometry(parent: Node3D, gid: String, binds: Dictionary, ctx: Dictionary) -> void:
	var g: Dictionary = (ctx.geoms as Dictionary).get(gid, {})
	if g.is_empty():
		return
	var mesh: ArrayMesh = g.mesh
	var mi := MeshInstance3D.new()
	mi.name = gid.validate_node_name()
	mi.mesh = mesh
	var syms: Array = g.symbols
	for s in mini(syms.size(), mesh.get_surface_count()):
		var mid := String(binds.get(syms[s], syms[s]))
		var m: Material = (ctx.materials as Dictionary).get(mid)
		if m != null:
			mi.set_surface_override_material(s, m)
	parent.add_child(mi, true)


## Builds an ArrayMesh with one surface per <triangles> / <polylist> / <polygons> block.
static func _mesh(m: Dictionary) -> Dictionary:
	var sources := {}
	for s in _children(m, "source"):
		var fa := _child(s, "float_array")
		var accessor := _child(_child(s, "technique_common"), "accessor")
		sources[String(s.attrs.get("id", ""))] = {"data": _floats(_text(fa)), "stride": int(accessor.get("attrs", {}).get("stride", "3"))}
	var vertices := {}
	var vnode := _child(m, "vertices")
	for inp in _children(vnode, "input"):
		vertices[String(inp.attrs.get("semantic", ""))] = String(inp.attrs.get("source", "")).trim_prefix("#")
	var mesh := ArrayMesh.new()
	var symbols: Array = []
	for prim in m.children:
		var kind := String(prim.name)
		if not kind in ["triangles", "polylist", "polygons", "trifans", "tristrips"]:
			continue
		var inputs: Array = []
		var stride := 0
		for inp in _children(prim, "input"):
			var off := int(inp.attrs.get("offset", "0"))
			stride = maxi(stride, off + 1)
			inputs.append({"sem": String(inp.attrs.get("semantic", "")), "src": String(inp.attrs.get("source", "")).trim_prefix("#"),
				"off": off, "set": int(inp.attrs.get("set", "0"))})
		var polys: Array = []  # each: PackedInt32Array of the flat <p> indices for one polygon
		var ps := _children(prim, "p")
		if kind == "polygons" or kind == "trifans" or kind == "tristrips":
			for p in ps:
				polys.append(_ints(_text(p)))
		else:
			var flat := _ints(_text(ps[0])) if not ps.is_empty() else PackedInt32Array()
			var counts := _ints(_text(_child(prim, "vcount"))) if kind == "polylist" else PackedInt32Array()
			var cursor := 0
			var n_poly := int(prim.attrs.get("count", "0"))
			for i in n_poly:
				var vc := counts[i] if i < counts.size() else 3
				polys.append(flat.slice(cursor, cursor + vc * stride))
				cursor += vc * stride
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var has_normals := false
		for inp: Dictionary in inputs:
			if inp.sem == "NORMAL" or (inp.sem == "VERTEX" and vertices.has("NORMAL")):
				has_normals = true
		var tri_count := 0
		for poly: PackedInt32Array in polys:
			var corners := poly.size() / maxi(stride, 1)
			var order: Array = []
			if kind == "tristrips":
				for k in range(corners - 2):
					order.append_array([k, k + 2, k + 1] if k % 2 == 0 else [k, k + 1, k + 2])
			else:
				for k in range(1, corners - 1):
					order.append_array([0, k + 1, k])  # counter-clockwise -> Godot clockwise
			for c: int in order:
				var base := c * stride
				var pos := Vector3.ZERO
				for inp: Dictionary in inputs:
					var idx := poly[base + int(inp.off)]
					match String(inp.sem):
						"VERTEX":
							if vertices.has("NORMAL"):
								st.set_normal(_vec3(sources, vertices.NORMAL, idx))
							if vertices.has("TEXCOORD"):
								st.set_uv(_uv(sources, vertices.TEXCOORD, idx))
							pos = _vec3(sources, String(vertices.get("POSITION", inp.src)), idx)
						"NORMAL":
							st.set_normal(_vec3(sources, inp.src, idx))
						"TEXCOORD":
							if int(inp.set) == 0 or not _has_set0(inputs):
								st.set_uv(_uv(sources, inp.src, idx))
						"COLOR":
							var cv := _vec3(sources, inp.src, idx)
							st.set_color(Color(cv.x, cv.y, cv.z))
				st.add_vertex(pos)
				tri_count += 1
		if tri_count == 0:
			continue
		if not has_normals:
			st.generate_normals()
		st.index()
		st.commit(mesh)
		symbols.append(String(prim.attrs.get("material", "")))
	return {"mesh": mesh, "symbols": symbols}


static func _has_set0(inputs: Array) -> bool:
	for inp: Dictionary in inputs:
		if inp.sem == "TEXCOORD" and int(inp.set) == 0:
			return true
	return false


static func _vec3(sources: Dictionary, sid: String, i: int) -> Vector3:
	var s: Dictionary = sources.get(sid, {})
	if s.is_empty():
		return Vector3.ZERO
	var d: PackedFloat32Array = s.data
	var st: int = maxi(1, int(s.stride))
	var o := i * st
	if i < 0 or o + mini(st, 3) - 1 >= d.size():
		return Vector3.ZERO
	return Vector3(d[o], d[o + 1] if st > 1 else 0.0, d[o + 2] if st > 2 else 0.0)


static func _uv(sources: Dictionary, sid: String, i: int) -> Vector2:
	var s: Dictionary = sources.get(sid, {})
	if s.is_empty():
		return Vector2.ZERO
	var d: PackedFloat32Array = s.data
	var o := i * int(s.stride)
	if o + 1 >= d.size():
		return Vector2.ZERO
	return Vector2(d[o], 1.0 - d[o + 1])


## Diffuse colour / texture (and transparency) from a COMMON-profile effect.
static func _effect(fx: Dictionary, images: Dictionary) -> Dictionary:
	var out := {}
	var prof := _child(fx, "profile_COMMON")
	if prof.is_empty():
		return out
	var surfaces := {}   # sid -> image id
	var samplers := {}   # sid -> surface sid (1.4) or image id (1.5)
	for np in _children(prof, "newparam"):
		var sid := String(np.attrs.get("sid", ""))
		var surf := _child(np, "surface")
		if not surf.is_empty():
			surfaces[sid] = _text(_child(surf, "init_from")).strip_edges()
		var samp := _child(np, "sampler2D")
		if not samp.is_empty():
			var src := _text(_child(samp, "source")).strip_edges()
			if src == "":
				src = String(_child(samp, "instance_image").get("attrs", {}).get("url", "")).trim_prefix("#")
			samplers[sid] = src
	var tech := _child(prof, "technique")
	var shading: Dictionary = {}
	for k in ["phong", "lambert", "blinn", "constant"]:
		shading = _child(tech, k)
		if not shading.is_empty():
			break
	var diffuse := _child(shading, "diffuse")
	var tex := _child(diffuse, "texture")
	if not tex.is_empty():
		var ref := String(tex.attrs.get("texture", ""))
		var img_id: String = samplers.get(ref, ref)
		img_id = surfaces.get(img_id, img_id)
		if images.has(img_id):
			out["texture"] = images[img_id]
	var col := _floats(_text(_child(diffuse, "color")))
	if col.size() >= 3:
		out["color"] = Color(col[0], col[1], col[2], col[3] if col.size() > 3 else 1.0)
	var tr := _floats(_text(_child(_child(shading, "transparency"), "float")))
	if tr.size() > 0 and tr[0] < 0.999 and tr[0] > 0.0:
		out["alpha"] = tr[0]
	return out


static func _make_material(name_: String, e: Dictionary) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = name_
	m.roughness = 0.9
	if e.has("texture"):
		var t := Util.load_texture(String(e.texture))
		if t != null:
			m.albedo_texture = t
	elif e.has("color"):
		m.albedo_color = e.color
	if e.has("alpha"):
		m.albedo_color.a = float(e.alpha)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	Util.apply_filter(m)
	return m


static func _resolve_file(dir: String, f: String) -> String:
	f = f.strip_edges().uri_decode().replace("\\", "/")
	if f.begins_with("file:///"):
		f = f.substr(8)
	elif f.begins_with("file://"):
		f = f.substr(7)
	if f.is_absolute_path() and FileAccess.file_exists(f):
		return f
	var rel := dir.path_join(f.trim_prefix("./"))
	if FileAccess.file_exists(rel):
		return rel
	var found := ModelIO.find_texture(dir.path_join("x.dae"), f)  # nearby Textures folders, then the pack
	return found if found != "" else rel


# --- tiny XML tree -------------------------------------------------------------------------

static func _parse(path: String) -> Dictionary:
	var p := XMLParser.new()
	if p.open(path) != OK:
		return {}
	var root := {"name": "#root", "attrs": {}, "children": [], "text": ""}
	var stack: Array = [root]
	while p.read() == OK:
		match p.get_node_type():
			XMLParser.NODE_ELEMENT:
				var n := {"name": p.get_node_name(), "attrs": {}, "children": [], "text": ""}
				for i in p.get_attribute_count():
					n.attrs[p.get_attribute_name(i)] = p.get_attribute_value(i)
				(stack[stack.size() - 1].children as Array).append(n)
				if not p.is_empty():
					stack.append(n)
			XMLParser.NODE_ELEMENT_END:
				if stack.size() > 1:
					stack.pop_back()
			XMLParser.NODE_TEXT:
				stack[stack.size() - 1].text += p.get_node_data()
	return root


static func _index(n: Dictionary, ids: Dictionary) -> void:
	if n.attrs.has("id"):
		ids[String(n.attrs.id)] = n
	for c: Dictionary in n.children:
		_index(c, ids)


static func _child(n: Dictionary, name_: String) -> Dictionary:
	if n.is_empty():
		return {}
	for c: Dictionary in n.get("children", []):
		if name_ == "" or c.name == name_:
			return c
	return {}


static func _children(n: Dictionary, name_: String) -> Array:
	var out: Array = []
	if n.is_empty():
		return out
	for c: Dictionary in n.get("children", []):
		if c.name == name_:
			out.append(c)
	return out


static func _text(n: Dictionary) -> String:
	return String(n.get("text", "")) if not n.is_empty() else ""


static func _ws(s: String) -> String:
	return s.replace("\r", " ").replace("\n", " ").replace("\t", " ")


static func _floats(s: String) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for t in _ws(s).split(" ", false):
		var tt := t.strip_edges()
		if tt != "":
			out.append(float(tt))
	return out


static func _ints(s: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in _ws(s).split(" ", false):
		var tt := t.strip_edges()
		if tt != "":
			out.append(int(tt))
	return out
