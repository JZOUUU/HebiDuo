extends RefCounted
## Writes binary FBX 7.4 (the format Unity, Unreal, Blender, Maya, 3ds Max and Roblox all import).
## One Model per object (named, placed with its own position / rotation / scale), shared Geometry for
## identical objects, Phong materials with diffuse colour + texture (PNG files saved next to the .fbx).
## Y-up, metres (UnitScaleFactor 100 = 1 unit is 100 cm), like Blender's own FBX export.

const FOOTER_ID := [0xfa, 0xbc, 0xab, 0x09, 0xd0, 0xc8, 0xd4, 0x66, 0xb1, 0x76, 0xfb, 0x83, 0x1c, 0xf7, 0x26, 0x7e]
const FOOTER_MAGIC := [0xf8, 0x5a, 0x8c, 0x6a, 0xde, 0xf5, 0xd9, 0x7e, 0xec, 0xe9, 0x0c, 0xe3, 0x75, 0x8f, 0x29, 0x0b]
const VERSION := 7400

var _next_id := 1000000


## items: [{name, xf (world Transform3D), mesh (ArrayMesh in the object's space, surface materials set), key (String: same key = same geometry)}]
func save(path: String, items: Array) -> Error:
	var tex_dir := path.get_basename() + "_textures"
	var objects: Array = []
	var conns: Array = []
	var geom_ids := {}    # key -> geometry id
	var mat_ids := {}     # Material -> id
	var tex_done := {}    # Texture -> relative png path
	var tex_ids := {}     # relative path -> texture id
	var names := {}       # objects (the engine-side scripts find them by these exact names)
	var mat_names := {}   # materials get their own names, so they never push an object to "_2"
	var counts := {"Model": 0, "Geometry": 0, "Material": 0, "Texture": 0, "Video": 0}
	for it: Dictionary in items:
		var mesh: Mesh = it.mesh
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var nm := _unique(String(it.name), names)
		var key := String(it.get("key", ""))
		# the object's material list (each material once); surfaces point into it by index
		var uniq: Array = []
		var surf_mat := PackedInt32Array()
		for s in mesh.get_surface_count():
			var m0 := mesh.surface_get_material(s)
			var k0: Variant = m0 if m0 != null else "default"
			if not k0 in uniq:
				uniq.append(k0)
			surf_mat.append(uniq.find(k0))
		var gid: int
		if key != "" and geom_ids.has(key):
			gid = geom_ids[key]
		else:
			gid = _id()
			objects.append(_geometry(gid, nm, mesh, surf_mat))
			counts.Geometry += 1
			if key != "":
				geom_ids[key] = gid
		var mid := _id()
		objects.append(_model(mid, nm, it.xf))
		counts.Model += 1
		conns.append(_c("OO", mid, 0))
		conns.append(_c("OO", gid, mid))
		# materials: connection order = material index used by the geometry
		for key_m: Variant in uniq:
			var m: Material = key_m if key_m is Material else null
			if not mat_ids.has(key_m):
				var matid := _id()
				mat_ids[key_m] = matid
				var col := Color.WHITE
				var tex: Texture2D = null
				if m is BaseMaterial3D:
					col = (m as BaseMaterial3D).albedo_color
					tex = (m as BaseMaterial3D).albedo_texture
				var mname := _unique(m.resource_name if m != null and m.resource_name != "" else "material", mat_names)
				objects.append(_material(matid, mname, col))
				counts.Material += 1
				if tex != null:
					var rel := ModelIO.save_texture(tex, tex_dir, tex_done)
					if rel != "":
						if not tex_ids.has(rel):
							var tid := _id()
							var vid := _id()
							tex_ids[rel] = tid
							var abs := path.get_base_dir().path_join(rel)
							var tname := rel.get_file().get_basename()
							objects.append(_texture(tid, tname, abs, rel))
							objects.append(_video(vid, tname, abs, rel))
							counts.Texture += 1
							counts.Video += 1
							conns.append(_c("OO", vid, tid))
						conns.append(["C", [_s("OP"), _l(tex_ids[rel]), _l(matid), _s("DiffuseColor")], []])
			conns.append(_c("OO", mat_ids[key_m], mid))
	var top: Array = []
	top.append(_header_ext())
	top.append(["FileId", [["R", PackedByteArray([0x28, 0xb3, 0x2a, 0xeb, 0xb6, 0x24, 0xcc, 0xc2, 0xbf, 0xc8, 0xb0, 0x2a, 0xa9, 0x2b, 0xfc, 0xf1])]], []])
	top.append(["CreationTime", [_s("1970-01-01 10:00:00:000")], []])
	top.append(["Creator", [_s("HebiBuild FBX writer")], []])
	top.append(_global_settings())
	top.append(["Documents", [], [["Count", [_i(1)], []],
		["Document", [_l(_id()), _s("Scene"), _s("Scene")], [
			["Properties70", [], [_p("SourceObject", "object", "", ""), _p("ActiveAnimStackName", "KString", "", "", _s(""))]],
			["RootNode", [_l(0)], []]]]]])
	top.append(["References", [], []])
	var defs: Array = [["Version", [_i(100)], []], ["Count", [_i(1 + counts.Model + counts.Geometry + counts.Material + counts.Texture + counts.Video)], []],
		["ObjectType", [_s("GlobalSettings")], [["Count", [_i(1)], []]]]]
	for t in ["Model", "Geometry", "Material", "Texture", "Video"]:
		if int(counts[t]) > 0:
			defs.append(["ObjectType", [_s(t)], [["Count", [_i(counts[t])], []]]])
	top.append(["Definitions", [], defs])
	top.append(["Objects", [], objects])
	top.append(["Connections", [], conns])
	top.append(["Takes", [], [["Current", [_s("")], []]]])
	# --- encode
	var sp := StreamPeerBuffer.new()
	var magic := "Kaydara FBX Binary  ".to_ascii_buffer()
	magic.append(0)
	sp.put_data(magic)
	sp.put_u8(0x1A)
	sp.put_u8(0x00)
	sp.put_u32(VERSION)
	for n: Array in top:
		_write_node(sp, n)
	sp.put_data(_zeros(13))  # end of the top-level list
	sp.put_data(PackedByteArray(FOOTER_ID))
	sp.put_data(_zeros(4))
	var ofs := sp.get_position()
	var pad := ((ofs + 15) & ~15) - ofs
	if pad == 0:
		pad = 16
	sp.put_data(_zeros(pad))
	sp.put_u32(VERSION)
	sp.put_data(_zeros(120))
	sp.put_data(PackedByteArray(FOOTER_MAGIC))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(sp.data_array)
	f.close()
	return OK


# --- objects --------------------------------------------------------------------------------

func _geometry(gid: int, nm: String, mesh: Mesh, surf_mat: PackedInt32Array) -> Array:
	var verts := PackedFloat64Array()
	var poly := PackedInt32Array()
	var normals := PackedFloat64Array()
	var uvs := PackedFloat64Array()
	var uv_idx := PackedInt32Array()
	var mats := PackedInt32Array()
	var vbase := 0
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
			verts.append_array([p.x, p.y, p.z])
		var uvbase := uvs.size() / 2
		for t in uv:
			uvs.append_array([t.x, 1.0 - t.y])  # FBX UVs: V up
		for i in range(0, idx.size() - 2, 3):
			var tri := [idx[i], idx[i + 2], idx[i + 1]]  # Godot clockwise -> FBX counter-clockwise
			for k in 3:
				var vi: int = tri[k] + vbase
				poly.append(vi if k < 2 else -vi - 1)  # last index of a polygon is stored as -(i+1)
				var nn: Vector3 = n[tri[k]] if tri[k] < n.size() else Vector3.UP
				normals.append_array([nn.x, nn.y, nn.z])
				uv_idx.append(uvbase + tri[k] if not uv.is_empty() else 0)
			mats.append(surf_mat[s] if s < surf_mat.size() else 0)
		vbase += v.size()
	if uvs.is_empty():
		uvs.append_array([0.0, 0.0])
	return ["Geometry", [_l(gid), _cls(nm, "Geometry"), _s("Mesh")], [
		["Properties70", [], []],
		["GeometryVersion", [_i(124)], []],
		["Vertices", [["d", verts]], []],
		["PolygonVertexIndex", [["i", poly]], []],
		["LayerElementNormal", [_i(0)], [["Version", [_i(101)], []], ["Name", [_s("")], []],
			["MappingInformationType", [_s("ByPolygonVertex")], []], ["ReferenceInformationType", [_s("Direct")], []],
			["Normals", [["d", normals]], []]]],
		["LayerElementUV", [_i(0)], [["Version", [_i(101)], []], ["Name", [_s("UVMap")], []],
			["MappingInformationType", [_s("ByPolygonVertex")], []], ["ReferenceInformationType", [_s("IndexToDirect")], []],
			["UV", [["d", uvs]], []], ["UVIndex", [["i", uv_idx]], []]]],
		["LayerElementMaterial", [_i(0)], [["Version", [_i(101)], []], ["Name", [_s("")], []],
			["MappingInformationType", [_s("ByPolygon")], []], ["ReferenceInformationType", [_s("IndexToDirect")], []],
			["Materials", [["i", mats]], []]]],
		["Layer", [_i(0)], [["Version", [_i(100)], []],
			["LayerElement", [], [["Type", [_s("LayerElementNormal")], []], ["TypedIndex", [_i(0)], []]]],
			["LayerElement", [], [["Type", [_s("LayerElementMaterial")], []], ["TypedIndex", [_i(0)], []]]],
			["LayerElement", [], [["Type", [_s("LayerElementUV")], []], ["TypedIndex", [_i(0)], []]]]]],
	]]


func _model(mid: int, nm: String, xf: Transform3D) -> Array:
	var sc := xf.basis.get_scale()
	var rot := xf.basis.orthonormalized().get_euler(EULER_ORDER_XYZ)  # FBX default rotation order XYZ
	var t := xf.origin
	return ["Model", [_l(mid), _cls(nm, "Model"), _s("Mesh")], [
		["Version", [_i(232)], []],
		["Properties70", [], [
			_p("Lcl Translation", "Lcl Translation", "", "A", _d(t.x), _d(t.y), _d(t.z)),
			_p("Lcl Rotation", "Lcl Rotation", "", "A", _d(rad_to_deg(rot.x)), _d(rad_to_deg(rot.y)), _d(rad_to_deg(rot.z))),
			_p("Lcl Scaling", "Lcl Scaling", "", "A", _d(sc.x), _d(sc.y), _d(sc.z)),
			_p("DefaultAttributeIndex", "int", "Integer", "", _i(0)),
			_p("InheritType", "enum", "", "", _i(1))]],
		["MultiLayer", [_i(0)], []],
		["MultiTake", [_i(0)], []],
		["Shading", [["C", true]], []],
		["Culling", [_s("CullingOff")], []],
	]]


func _material(id: int, nm: String, col: Color) -> Array:
	var props: Array = [
		_p("DiffuseColor", "Color", "", "A", _d(col.r), _d(col.g), _d(col.b)),
		_p("DiffuseFactor", "Number", "", "A", _d(1.0)),
		_p("SpecularColor", "Color", "", "A", _d(0.1), _d(0.1), _d(0.1)),
		_p("Shininess", "Number", "", "A", _d(10.0)),
		_p("Diffuse", "Vector3D", "Vector", "", _d(col.r), _d(col.g), _d(col.b))]
	if col.a < 0.999:
		props.append(_p("TransparencyFactor", "Number", "", "A", _d(1.0 - col.a)))
		props.append(_p("Opacity", "double", "Number", "", _d(col.a)))
	return ["Material", [_l(id), _cls(nm, "Material"), _s("")], [
		["Version", [_i(102)], []], ["ShadingModel", [_s("Phong")], []], ["MultiLayer", [_i(0)], []],
		["Properties70", [], props]]]


func _texture(id: int, nm: String, abs: String, rel: String) -> Array:
	return ["Texture", [_l(id), _cls(nm, "Texture"), _s("")], [
		["Type", [_s("TextureVideoClip")], []], ["Version", [_i(202)], []],
		["TextureName", [_cls(nm, "Texture")], []],
		["Properties70", [], [_p("UseMaterial", "bool", "", "", _i(1))]],
		["Media", [_cls(nm, "Video")], []],
		["FileName", [_s(abs)], []], ["RelativeFilename", [_s(rel)], []],
		["ModelUVTranslation", [_d(0.0), _d(0.0)], []], ["ModelUVScaling", [_d(1.0), _d(1.0)], []],
		["Texture_Alpha_Source", [_s("None")], []], ["Cropping", [_i(0), _i(0), _i(0), _i(0)], []]]]


func _video(id: int, nm: String, abs: String, rel: String) -> Array:
	return ["Video", [_l(id), _cls(nm, "Video"), _s("Clip")], [
		["Type", [_s("Clip")], []],
		["Properties70", [], [_p("Path", "KString", "XRefUrl", "", _s(abs))]],
		["UseMipMap", [_i(0)], []], ["Filename", [_s(abs)], []], ["RelativeFilename", [_s(rel)], []]]]


func _header_ext() -> Array:
	var now := Time.get_datetime_dict_from_system()
	return ["FBXHeaderExtension", [], [
		["FBXHeaderVersion", [_i(1003)], []], ["FBXVersion", [_i(VERSION)], []], ["EncryptionType", [_i(0)], []],
		["CreationTimeStamp", [], [["Version", [_i(1000)], []], ["Year", [_i(now.year)], []], ["Month", [_i(now.month)], []],
			["Day", [_i(now.day)], []], ["Hour", [_i(now.hour)], []], ["Minute", [_i(now.minute)], []],
			["Second", [_i(now.second)], []], ["Millisecond", [_i(0)], []]]],
		["Creator", [_s("HebiBuild FBX writer")], []]]]


func _global_settings() -> Array:
	return ["GlobalSettings", [], [["Version", [_i(1000)], []], ["Properties70", [], [
		_p("UpAxis", "int", "Integer", "", _i(1)), _p("UpAxisSign", "int", "Integer", "", _i(1)),
		_p("FrontAxis", "int", "Integer", "", _i(2)), _p("FrontAxisSign", "int", "Integer", "", _i(1)),
		_p("CoordAxis", "int", "Integer", "", _i(0)), _p("CoordAxisSign", "int", "Integer", "", _i(1)),
		_p("OriginalUpAxis", "int", "Integer", "", _i(1)), _p("OriginalUpAxisSign", "int", "Integer", "", _i(1)),
		_p("UnitScaleFactor", "double", "Number", "", _d(100.0)), _p("OriginalUnitScaleFactor", "double", "Number", "", _d(100.0)),
		_p("AmbientColor", "ColorRGB", "Color", "", _d(0.0), _d(0.0), _d(0.0)),
		_p("DefaultCamera", "KString", "", "", _s("Producer Perspective")),
		_p("TimeMode", "enum", "", "", _i(11)), _p("TimeSpanStart", "KTime", "Time", "", _l(0)),
		_p("TimeSpanStop", "KTime", "Time", "", _l(46186158000)), _p("CustomFrameRate", "double", "Number", "", _d(24.0))]]]]


# --- helpers ----------------------------------------------------------------------------------

func _id() -> int:
	_next_id += 1
	return _next_id


func _unique(nm: String, names: Dictionary) -> String:
	nm = nm.strip_edges()
	if nm == "":
		nm = "object"
	var out := nm
	var k := 1
	while names.has(out):
		k += 1
		out = "%s_%d" % [nm, k]
	names[out] = true
	return out


static func _c(kind: String, child: int, parent: int) -> Array:
	return ["C", [_s(kind), _l(child), _l(parent)], []]


static func _p(name_: String, type_: String, label: String, flags: String, a: Variant = null, b: Variant = null, c: Variant = null) -> Array:
	var props: Array = [_s(name_), _s(type_), _s(label), _s(flags)]
	for v in [a, b, c]:
		if v != null:
			props.append(v)
	return ["P", props, []]


static func _s(v: String) -> Array:
	return ["S", v.to_utf8_buffer()]


## "Name\x00\x01Class": how FBX stores an object's name together with its class.
static func _cls(nm: String, cls: String) -> Array:
	var b := nm.to_utf8_buffer()
	b.append(0)
	b.append(1)
	b.append_array(cls.to_utf8_buffer())
	return ["S", b]


static func _i(v: int) -> Array:
	return ["I", v]


static func _l(v: int) -> Array:
	return ["L", v]


static func _d(v: float) -> Array:
	return ["D", v]


static func _zeros(n: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(n)
	b.fill(0)
	return b


## Node record: EndOffset, NumProperties, PropertyListLen (uint32 each, FBX < 7.5), name, properties, children, null record.
func _write_node(sp: StreamPeerBuffer, node: Array) -> void:
	var name_: String = node[0]
	var props: Array = node[1]
	var children: Array = node[2]
	var start := sp.get_position()
	sp.put_u32(0)
	sp.put_u32(props.size())
	sp.put_u32(0)
	var nb := name_.to_ascii_buffer()
	sp.put_u8(nb.size())
	sp.put_data(nb)
	var pstart := sp.get_position()
	for p: Array in props:
		_write_prop(sp, p)
	var plen := sp.get_position() - pstart
	for c: Array in children:
		_write_node(sp, c)
	if not children.is_empty() or props.is_empty():
		sp.put_data(_zeros(13))
	var end := sp.get_position()
	sp.seek(start)
	sp.put_u32(end)
	sp.put_u32(props.size())
	sp.put_u32(plen)
	sp.seek(end)


func _write_prop(sp: StreamPeerBuffer, p: Array) -> void:
	var t: String = p[0]
	sp.put_u8(t.unicode_at(0))
	match t:
		"S", "R":
			var b: PackedByteArray = p[1]
			sp.put_u32(b.size())
			sp.put_data(b)
		"I":
			sp.put_32(p[1])
		"L":
			sp.put_64(p[1])
		"D":
			sp.put_double(p[1])
		"F":
			sp.put_float(p[1])
		"C":
			sp.put_u8(1 if p[1] else 0)
		"Y":
			sp.put_16(p[1])
		"d":
			var a: PackedFloat64Array = p[1]
			var bytes := a.to_byte_array()
			sp.put_u32(a.size())
			sp.put_u32(0)
			sp.put_u32(bytes.size())
			sp.put_data(bytes)
		"i":
			var a: PackedInt32Array = p[1]
			var bytes := a.to_byte_array()
			sp.put_u32(a.size())
			sp.put_u32(0)
			sp.put_u32(bytes.size())
			sp.put_data(bytes)
