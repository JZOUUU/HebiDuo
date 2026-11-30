extends RefCounted
## Minimal binary FBX 7.4 writer (Blender only imports binary FBX).
## Writes one Model + Geometry per object (n-gons kept), one Material per colour and an
## optional textured material whose image is embedded and also saved next to the file.
## Axes: Y-up / Z-front / X-right, UnitScaleFactor 100 (1 unit = 1 m in Blender).

const Exporter = preload("res://scripts/exporter.gd")
const VERSION := 7400
const HEADER := "Kaydara FBX Binary  "

var _next_id := 100000


func _id() -> int:
	_next_id += 1
	return _next_id


# ---------------------------------------------------------------- node helpers
# A node is [name: String, props: Array of [type, value], children: Array of nodes].

static func _name_cls(name: String, cls: String) -> PackedByteArray:
	var b := name.to_utf8_buffer()
	b.append(0)
	b.append(1)
	b.append_array(cls.to_utf8_buffer())
	return b


static func N(name: String, props := [], children := []) -> Array:
	return [name, props, children]


static func P(name: String, type: String, label: String, flags: String, values: Array) -> Array:
	var props := [["S", name], ["S", type], ["S", label], ["S", flags]]
	props.append_array(values)
	return N("P", props)


# ---------------------------------------------------------------- encoding

static func _encode_props(props: Array) -> PackedByteArray:
	var s := StreamPeerBuffer.new()
	for p in props:
		var t: String = p[0]
		var v = p[1]
		s.put_u8(t.unicode_at(0))
		match t:
			"C": s.put_u8(1 if v else 0)
			"Y": s.put_16(int(v))
			"I": s.put_32(int(v))
			"L": s.put_64(int(v))
			"F": s.put_float(float(v))
			"D": s.put_double(float(v))
			"S", "R":
				var b: PackedByteArray = v if v is PackedByteArray else str(v).to_utf8_buffer()
				s.put_u32(b.size())
				s.put_data(b)
			"d":
				s.put_u32(v.size())
				s.put_u32(0)
				s.put_u32(v.size() * 8)
				for x in v:
					s.put_double(float(x))
			"f":
				s.put_u32(v.size())
				s.put_u32(0)
				s.put_u32(v.size() * 4)
				for x in v:
					s.put_float(float(x))
			"i":
				s.put_u32(v.size())
				s.put_u32(0)
				s.put_u32(v.size() * 4)
				for x in v:
					s.put_32(int(x))
			"l":
				s.put_u32(v.size())
				s.put_u32(0)
				s.put_u32(v.size() * 8)
				for x in v:
					s.put_64(int(x))
	return s.data_array


static func _encode_node(node: Array, offset: int) -> PackedByteArray:
	var name: PackedByteArray = node[0].to_utf8_buffer()
	var props := _encode_props(node[1])
	var header_len := 13 + name.size()
	var cur := offset + header_len + props.size()
	var body := PackedByteArray()
	for child in node[2]:
		var cb := _encode_node(child, cur)
		body.append_array(cb)
		cur += cb.size()
	if node[2].size() > 0:
		var sentinel := PackedByteArray()
		sentinel.resize(13)
		body.append_array(sentinel)
		cur += 13
	var s := StreamPeerBuffer.new()
	s.put_u32(cur)                 # absolute end offset
	s.put_u32(node[1].size())      # property count
	s.put_u32(props.size())        # property bytes
	s.put_u8(name.size())
	s.put_data(name)
	s.put_data(props)
	s.put_data(body)
	return s.data_array


static func encode(nodes: Array) -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_data(HEADER.to_utf8_buffer())
	out.put_data(PackedByteArray([0, 0x1A, 0]))
	out.put_u32(VERSION)
	for n in nodes:
		out.put_data(_encode_node(n, out.get_position()))
	var sentinel := PackedByteArray()
	sentinel.resize(13)
	out.put_data(sentinel)
	# Footer as written by common exporters (ignored by Blender, expected by some tools).
	out.put_data(PackedByteArray([0xfa, 0xbc, 0xab, 0x09, 0xd0, 0xc8, 0xd4, 0x66, 0xb1, 0x76, 0xfb, 0x83, 0x1c, 0xf7, 0x26, 0x7e]))
	out.put_data(PackedByteArray([0, 0, 0, 0]))
	var pad := (16 - (out.get_position() % 16)) % 16
	if pad == 0:
		pad = 16
	var zeros := PackedByteArray()
	zeros.resize(pad)
	out.put_data(zeros)
	out.put_u32(VERSION)
	zeros.resize(120)
	zeros.fill(0)
	out.put_data(zeros)
	out.put_data(PackedByteArray([0xf8, 0x5a, 0x8c, 0x6a, 0xde, 0xf5, 0xd9, 0x7e, 0xec, 0xe9, 0x0c, 0xe3, 0x75, 0x8f, 0x29, 0x0b]))
	return out.data_array


# ---------------------------------------------------------------- document -> FBX

static func export_fbx(doc, path: String) -> Error:
	var w = load("res://scripts/fbx_writer.gd").new()
	return w._export(doc, path)


func _export(doc, path: String) -> Error:
	var base := path.get_basename()
	var png_path := base + "_tex.png"
	var uses_tex := false
	for o in doc.objects:
		for f in o.faces:
			if f.t:
				uses_tex = true
	var objects := []
	var connections := []

	# Materials (shared between models): one per colour, plus "textured".
	var mat_ids := {}
	var tex_mat_ids := []
	for o in doc.objects:
		for f in o.faces:
			var key: String = Exporter.mat_name(f)
			if mat_ids.has(key):
				continue
			var mid := _id()
			mat_ids[key] = mid
			if f.t:
				tex_mat_ids.append(mid)
			# FBX material colours are linear (as Blender writes and reads them).
			var col: Color = Color.WHITE if f.t else f.c.srgb_to_linear()
			var tr: float = f.get("o", 0) / 100.0
			var rf: float = f.get("r", 0) / 100.0
			objects.append(N("Material", [["L", mid], ["S", _name_cls(key, "Material")], ["S", ""]], [
				N("Version", [["I", 102]]),
				N("ShadingModel", [["S", "phong"]]),
				N("MultiLayer", [["I", 0]]),
				N("Properties70", [], [
					P("DiffuseColor", "Color", "", "A", [["D", col.r], ["D", col.g], ["D", col.b]]),
					P("DiffuseFactor", "Number", "", "A", [["D", 1.0]]),
					P("TransparentColor", "Color", "", "A", [["D", 1.0], ["D", 1.0], ["D", 1.0]]),
					P("TransparencyFactor", "Number", "", "A", [["D", tr]]),
					P("Opacity", "double", "Number", "", [["D", 1.0 - tr]]),
					P("ReflectionFactor", "Number", "", "A", [["D", rf]]),
					P("SpecularColor", "Color", "", "A", [["D", rf], ["D", rf], ["D", rf]]),
					P("Shininess", "double", "Number", "", [["D", lerp(2.0, 100.0, rf)]]),
				]),
			]))
	if uses_tex:
		var err: Error = doc.texture.save_png(png_path)
		if err != OK:
			return err
		var tex_id := _id()
		var vid_id := _id()
		var png_bytes: PackedByteArray = doc.texture.save_png_to_buffer()
		var abs_png := ProjectSettings.globalize_path(png_path).replace("\\", "/")
		objects.append(N("Video", [["L", vid_id], ["S", _name_cls("texture", "Video")], ["S", "Clip"]], [
			N("Type", [["S", "Clip"]]),
			N("Properties70", [], [P("Path", "KString", "XRefUrl", "", [["S", abs_png]])]),
			N("UseMipMap", [["I", 0]]),
			N("Filename", [["S", abs_png]]),
			N("RelativeFilename", [["S", png_path.get_file()]]),
			N("Content", [["R", png_bytes]]),
		]))
		objects.append(N("Texture", [["L", tex_id], ["S", _name_cls("texture", "Texture")], ["S", ""]], [
			N("Type", [["S", "TextureVideoClip"]]),
			N("Version", [["I", 202]]),
			N("TextureName", [["S", _name_cls("texture", "Texture")]]),
			N("Properties70", [], [P("UVSet", "KString", "", "", [["S", "UVMap"]])]),
			N("Media", [["S", _name_cls("texture", "Video")]]),
			N("FileName", [["S", abs_png]]),
			N("RelativeFilename", [["S", png_path.get_file()]]),
		]))
		connections.append(N("C", [["S", "OO"], ["L", vid_id], ["L", tex_id]]))
		for tmid in tex_mat_ids:
			connections.append(N("C", [["S", "OP"], ["L", tex_id], ["L", tmid], ["S", "DiffuseColor"]]))

	for o in doc.objects:
		var model_id := _id()
		var geom_id := _id()
		var origin: Vector3 = o.xform.origin
		var basis: Basis = o.xform.basis
		# Rotation/scale are baked into the vertices; the model keeps the object's position.
		var verts := PackedFloat64Array()
		for v in o.verts:
			var p: Vector3 = basis * v
			verts.append_array([p.x, p.y, p.z])
		var pvi := PackedInt32Array()
		var normals := PackedFloat64Array()
		var uvs := PackedFloat64Array()
		var uv_index := PackedInt32Array()
		var mats := PackedInt32Array()
		var local_mats := []          # material keys in connection order
		for fi in o.faces.size():
			var f = o.faces[fi]
			var n: Vector3 = o.face_normal_world(fi)
			var c: int = f.v.size()
			for k in c:
				var idx: int = f.v[k]
				pvi.append(idx if k < c - 1 else -idx - 1)
				normals.append_array([n.x, n.y, n.z])
				var uv: Vector2 = f.uv[k] if k < f.uv.size() else Vector2.ZERO
				uv_index.append(uvs.size() / 2)
				uvs.append_array([uv.x, 1.0 - uv.y])
			var key: String = Exporter.mat_name(f)
			var li := local_mats.find(key)
			if li < 0:
				li = local_mats.size()
				local_mats.append(key)
			mats.append(li)
		objects.append(N("Geometry", [["L", geom_id], ["S", _name_cls(o.name, "Geometry")], ["S", "Mesh"]], [
			N("Properties70"),
			N("GeometryVersion", [["I", 124]]),
			N("Vertices", [["d", verts]]),
			N("PolygonVertexIndex", [["i", pvi]]),
			N("LayerElementNormal", [["I", 0]], [
				N("Version", [["I", 101]]),
				N("Name", [["S", ""]]),
				N("MappingInformationType", [["S", "ByPolygonVertex"]]),
				N("ReferenceInformationType", [["S", "Direct"]]),
				N("Normals", [["d", normals]]),
			]),
			N("LayerElementUV", [["I", 0]], [
				N("Version", [["I", 101]]),
				N("Name", [["S", "UVMap"]]),
				N("MappingInformationType", [["S", "ByPolygonVertex"]]),
				N("ReferenceInformationType", [["S", "IndexToDirect"]]),
				N("UV", [["d", uvs]]),
				N("UVIndex", [["i", uv_index]]),
			]),
			N("LayerElementMaterial", [["I", 0]], [
				N("Version", [["I", 101]]),
				N("Name", [["S", ""]]),
				N("MappingInformationType", [["S", "ByPolygon"]]),
				N("ReferenceInformationType", [["S", "IndexToDirect"]]),
				N("Materials", [["i", mats]]),
			]),
			N("Layer", [["I", 0]], [
				N("Version", [["I", 100]]),
				N("LayerElement", [], [N("Type", [["S", "LayerElementNormal"]]), N("TypedIndex", [["I", 0]])]),
				N("LayerElement", [], [N("Type", [["S", "LayerElementUV"]]), N("TypedIndex", [["I", 0]])]),
				N("LayerElement", [], [N("Type", [["S", "LayerElementMaterial"]]), N("TypedIndex", [["I", 0]])]),
			]),
		]))
		objects.append(N("Model", [["L", model_id], ["S", _name_cls(o.name, "Model")], ["S", "Mesh"]], [
			N("Version", [["I", 232]]),
			N("Properties70", [], [
				P("Lcl Translation", "Lcl Translation", "", "A", [["D", origin.x], ["D", origin.y], ["D", origin.z]]),
				P("Lcl Rotation", "Lcl Rotation", "", "A", [["D", 0.0], ["D", 0.0], ["D", 0.0]]),
				P("Lcl Scaling", "Lcl Scaling", "", "A", [["D", 1.0], ["D", 1.0], ["D", 1.0]]),
			]),
			N("Shading", [["C", true]]),
			N("Culling", [["S", "CullingOff"]]),
		]))
		connections.append(N("C", [["S", "OO"], ["L", model_id], ["L", 0]]))
		connections.append(N("C", [["S", "OO"], ["L", geom_id], ["L", model_id]]))
		for key in local_mats:
			connections.append(N("C", [["S", "OO"], ["L", mat_ids[key]], ["L", model_id]]))

	var nodes := [
		N("FBXHeaderExtension", [], [
			N("FBXHeaderVersion", [["I", 1003]]),
			N("FBXVersion", [["I", VERSION]]),
			N("Creator", [["S", "HebiCAD"]]),
		]),
		N("GlobalSettings", [], [
			N("Version", [["I", 1000]]),
			N("Properties70", [], [
				P("UpAxis", "int", "Integer", "", [["I", 1]]),
				P("UpAxisSign", "int", "Integer", "", [["I", 1]]),
				P("FrontAxis", "int", "Integer", "", [["I", 2]]),
				P("FrontAxisSign", "int", "Integer", "", [["I", 1]]),
				P("CoordAxis", "int", "Integer", "", [["I", 0]]),
				P("CoordAxisSign", "int", "Integer", "", [["I", 1]]),
				P("OriginalUpAxis", "int", "Integer", "", [["I", 1]]),
				P("OriginalUpAxisSign", "int", "Integer", "", [["I", 1]]),
				P("UnitScaleFactor", "double", "Number", "", [["D", 100.0]]),
				P("OriginalUnitScaleFactor", "double", "Number", "", [["D", 100.0]]),
			]),
		]),
		N("Documents", [], [N("Count", [["I", 1]]), N("Document", [["L", _id()], ["S", "Scene"], ["S", "Scene"]], [N("RootNode", [["L", 0]])])]),
		N("References"),
		N("Objects", [], objects),
		N("Connections", [], connections),
	]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer(encode(nodes))
	f.close()
	return OK
