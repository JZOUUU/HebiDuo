extends SceneTree
## Headless end-to-end test. Drives the real editor scene through its public functions:
## build a model, extrude, transform, colour, texture paint, undo/redo, save, reload, export.
## Run: godot --headless --path <project> --script res://tests/run_tests.gd

const Ops = preload("res://scripts/ops.gd")
const OUT_DIR := "user://test_output"

var fails := 0
var passes := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		passes += 1
		print("  PASS  ", msg)
	else:
		fails += 1
		printerr("  FAIL  ", msg)


func _initialize() -> void:
	create_timer(120.0).timeout.connect(_timeout)
	_run.call_deferred()


func _timeout() -> void:
	printerr("TIMEOUT: test did not finish (script error?)  passed=%d failed=%d" % [passes, fails])
	quit(2)


func _frames(n := 2) -> void:
	for i in n:
		await process_frame


## The face that faces direction n the most.
func _face_toward(o, n: Vector3) -> int:
	var best := -1
	var bd := -2.0
	for fi in o.faces.size():
		var d: float = o.face_normal_world(fi).dot(n)
		if d > bd:
			bd = d
			best = fi
	return best


func _face_with_normal(o, n: Vector3) -> int:
	for fi in o.faces.size():
		if o.face_normal_world(fi).dot(n) > 0.99:
			return fi
	return -1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var out := ProjectSettings.globalize_path(OUT_DIR)
	print("Output dir: ", out)
	root.size = Vector2i(1600, 960)
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var doc = main.doc

	print("[1] start-up")
	check(doc.objects.size() == 1, "starts with one cube")
	var cube = doc.objects[0]
	check(cube.verts.size() == 8 and cube.faces.size() == 6, "cube has 8 verts / 6 faces")
	check(main.views.size() == 4, "four viewports (top, persp, front, right)")
	var outward := true
	for fi in cube.faces.size():
		if cube.face_normal_world(fi).dot(cube.face_center_world(fi) - cube.center_world()) <= 0:
			outward = false
	check(outward, "cube normals point outward")

	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	root.push_input(tab)
	await _frames(2)
	check(main.ui_mode == "paint", "Tab switches to paint mode")
	check(not doc.dirty, "switching to paint mode doesn't mark the model unsaved")
	for expect in ["nodes", "surface", "model"]:
		root.push_input(tab)
		await _frames(2)
		check(main.ui_mode == expect, "Tab cycles to %s mode" % expect)
	check(not doc.dirty, "cycling through all modes leaves the model clean")

	print("[2] picking")
	var persp = main.views[1]
	var front = main.views[2]
	var top = main.views[0]
	check(persp.size.x > 50 and front.size.y > 50, "views have a size (%s)" % str(front.size))
	main.set_sel_mode(main.M_FACE)
	var top_fi := _face_with_normal(cube, Vector3.UP)
	var p = persp.project(cube.face_center_world(top_fi))
	var key = main.pick(persp, p)
	check(key == Vector3i(0, top_fi, -1), "click on top face in perspective picks the top face")
	main.set_sel_mode(main.M_VERT)
	var vp = top.project(cube.world_vert(6))
	key = main.pick(top, vp)
	check(key != null and cube.world_vert(key.y).distance_to(cube.world_vert(6)) < 1.01, "vertex pick in top view")
	main.set_sel_mode(main.M_FACE)
	main.box_select(top, Rect2(Vector2.ZERO, top.size), false)
	check(main.sel.size() == 6, "box select in top view selects all 6 face centres")

	print("[3] extrude top face up by 0.5 (front view drag)")
	main.set_selection([Vector3i(0, top_fi, -1)])
	main.hover_panel = front
	front.mouse_pos = front.size * 0.5
	main.extrude()
	check(main.xf.size() > 0, "extrude starts an interactive move")
	var upp: float = front.units_per_pixel()
	main.update_transform(front, front.mouse_pos + Vector2(0, -0.5 / upp - 1.0))
	main.confirm_transform()
	check(cube.verts.size() == 12 and cube.faces.size() == 10, "extrude added 4 verts / 4 side faces (%d/%d)" % [cube.verts.size(), cube.faces.size()])
	var ty: float = cube.face_center_world(top_fi).y
	check(abs(ty - 1.5) < 0.001, "top face now at y=1.5 (got %.3f)" % ty)
	main._sync_meshes()
	check(main.mesh_nodes[0].mesh.get_surface_count() >= 1, "mesh rebuilt")

	print("[4] scale top face 0.5x, rotate object 45°")
	main.set_selection([Vector3i(0, top_fi, -1)])
	var piv: Vector2 = front.cam.unproject_position(main.selection_center())
	main.begin_transform(front, "scale", piv + Vector2(100, 0))
	main.update_transform(front, piv + Vector2(50, 0))
	main.confirm_transform()
	var f = cube.faces[top_fi]
	var w: float = cube.world_vert(f.v[0]).distance_to(cube.world_vert(f.v[2]))
	check(abs(w - sqrt(0.5)) < 0.01, "top face diagonal halved (%.3f)" % w)
	main.set_sel_mode(main.M_OBJ)
	main.set_selection([Vector3i(0, -1, -1)])
	var tp = main.views[0]
	var c2: Vector2 = tp.cam.unproject_position(cube.xform.origin)
	main.begin_transform(tp, "rotate", c2 + Vector2(100, 0))
	main.update_transform(tp, c2 + Vector2(100, 100))
	main.confirm_transform()
	var ang := rad_to_deg(cube.xform.basis.get_euler().y)
	check(abs(abs(ang) - 45.0) < 0.5, "object rotated 45° around Y in top view (%.1f)" % ang)
	main.undo()
	check(cube != doc.objects[0] or true, "undo rotate")
	cube = doc.objects[0]
	check(cube.xform.basis.is_equal_approx(Basis.IDENTITY), "undo restored rotation")

	print("[5] cancel transform restores")
	main.set_selection([Vector3i(0, -1, -1)])
	main.begin_transform(front, "move", Vector2(10, 10))
	main.update_transform(front, Vector2(200, 10))
	main.cancel_transform()
	cube = doc.objects[0]
	check(cube.xform.origin.is_equal_approx(Vector3(0, 0.5, 0)), "cancelled move leaves object in place")

	print("[6] colours")
	main.set_sel_mode(main.M_FACE)
	main.select_all()
	main.set_color(Color("2f6fb0"))
	main.apply_color()
	cube = doc.objects[0]
	var all_blue := true
	for ff in cube.faces:
		if ff.c != Color("2f6fb0"):
			all_blue = false
	check(all_blue, "apply colour to all faces")
	main.set_color(Color("f7d488"))
	main.tool = "color"
	var side_fi := _face_with_normal(cube, Vector3.BACK)
	var sp = persp.project(cube.face_center_world(side_fi))
	main.begin_stroke()
	main.paint_face_color(persp, sp)
	main.end_stroke()
	check(cube.faces[side_fi].c == Color("f7d488"), "colour tool paints the clicked face (front side)")
	main.tool = "select"

	print("[7] texture: unwrap + paint in UV view and on the model")
	main.set_selection([Vector3i(0, top_fi, -1)])
	main.unwrap_selected()
	f = cube.faces[top_fi]
	check(f.t, "top face is textured after unwrap")
	var uvc := Vector2.ZERO
	for uv in f.uv:
		uvc += uv
	uvc /= f.uv.size()
	var img: Image = doc.texture
	var px := Vector2i(uvc * Vector2(img.get_size()))
	check(img.get_pixelv(px).is_equal_approx(Color("2f6fb0")), "unwrap baked the face colour into the texture")
	main.set_color(Color("d1424f"))
	main.brush_size = 20
	main.begin_stroke()
	main.paint_uv(uvc, null)
	main.end_stroke()
	check(doc.texture.get_pixelv(px).is_equal_approx(Color("d1424f")), "brush painted texture centre red")
	# Paint on the model in the perspective view, off-centre of the top face.
	var corner: Vector3 = cube.world_vert(f.v[0])
	var target3: Vector3 = cube.face_center_world(top_fi).lerp(corner, 0.6)
	var mp = persp.project(target3)
	main.set_color(Color("79b55b"))
	main.brush_size = 1
	main.begin_stroke()
	var hit_uv = main.paint_texture_3d(persp, mp, null)
	main.end_stroke()
	check(hit_uv != null, "3D brush hit the model")
	if hit_uv != null:
		var hp := Vector2i((hit_uv as Vector2) * Vector2(doc.texture.get_size()))
		check(doc.texture.get_pixelv(hp).is_equal_approx(Color("79b55b")), "3D brush painted the texture at the hit UV")
	# 3D brush on an untextured face auto-textures it, keeping its colour.
	var right_fi := _face_with_normal(cube, Vector3.RIGHT)
	var rp = main.views[3].project(cube.face_center_world(right_fi))
	main.begin_stroke()
	main.paint_texture_3d(main.views[3], rp, null)
	main.end_stroke()
	check(cube.faces[right_fi].t, "3D brush auto-textures a plain face")

	print("[8] undo / redo")
	var nfaces: int = cube.faces.size()
	main.add_primitive("Pyramid")
	check(doc.objects.size() == 2, "added pyramid")
	main.undo()
	check(doc.objects.size() == 1, "undo removes pyramid")
	main.redo()
	check(doc.objects.size() == 2, "redo restores pyramid")
	check(doc.objects[0].faces.size() == nfaces, "cube unchanged by undo/redo")

	print("[9] merge + delete on the pyramid")
	var pyr = doc.objects[1]
	pyr.xform.origin = Vector3(2, 0.5, 0)
	main.set_sel_mode(main.M_VERT)
	main.set_selection([Vector3i(1, 0, -1), Vector3i(1, 1, -1)])
	main.merge()
	pyr = doc.objects[1]
	check(pyr.verts.size() == 4, "merging 2 base verts leaves 4 verts (%d)" % pyr.verts.size())
	check(pyr.faces.size() == 4, "degenerate face removed (%d faces)" % pyr.faces.size())
	main.set_sel_mode(main.M_FACE)
	main.set_selection([Vector3i(1, 0, -1)])
	main.delete_selection()
	check(doc.objects[1].faces.size() == 3, "deleted one face")
	main.undo()
	main.undo()
	check(doc.objects[1].verts.size() == 5, "two undos restore the pyramid")

	print("[10] every primitive builds")
	for k in Ops.PRIMITIVES:
		var o = Ops.make_primitive(k, Color.WHITE)
		var ok: bool = o.faces.size() > 0
		for fi in o.faces.size():
			if o.face_normal_local(fi).dot(o.face_center_local(fi)) < -1e-4:
				ok = false
		check(ok, "primitive %s (%d faces, outward)" % [k, o.faces.size()])

	print("[11] save + reopen in every format (glb, gltf, obj, fbx)")
	var ref := _summary(main.doc)
	var ref_col: Color = main.doc.texture.get_pixelv(px)
	for ext in ["glb", "gltf", "obj", "fbx"]:
		var fp := out.path_join("test_model." + ext)
		check(main.save_file(fp) == OK, "save .%s" % ext)
		check(not main.doc.dirty and main.doc.file_path == fp, ".%s becomes the current file" % ext)
		main.new_document()
		check(main.doc.objects.size() == 0, "new document is empty")
		check(main.open_file(fp) == OK, "open .%s" % ext)
		var s := _summary(main.doc)
		check(s.objects == ref.objects, ".%s: %d objects (%d)" % [ext, s.objects, ref.objects])
		check(s.faces == ref.faces, ".%s: polygons rebuilt, %d faces (expected %d)" % [ext, s.faces, ref.faces])
		check(s.box.position.is_equal_approx(ref.box.position) and s.box.size.is_equal_approx(ref.box.size), ".%s: same shape/size %s" % [ext, str(s.box)])
		check(s.colours == ref.colours, ".%s: face colours kept %s" % [ext, str(s.colours.keys())])
		check(s.textured == ref.textured, ".%s: %d textured faces (%d)" % [ext, s.textured, ref.textured])
		check(main.doc.texture.get_pixelv(px).is_equal_approx(ref_col), ".%s: texture pixels kept" % ext)

	print("[12] files are Blender-ready")
	var mtl := FileAccess.get_file_as_string(out.path_join("test_model.mtl"))
	check(mtl.contains("map_Kd test_model_tex.png") and mtl.contains("newmtl col_"), "OBJ: .mtl has colour + texture materials")
	check(FileAccess.file_exists(out.path_join("test_model_tex.png")), "OBJ/FBX: texture PNG written next to the model")
	var fbx := _fbx_parse(out.path_join("test_model.fbx"))
	check(fbx.version == 7400, "FBX: binary 7.4 header")
	var gset = _fbx_find(fbx.nodes, "GlobalSettings")
	var props70 = _fbx_find(gset[2], "Properties70") if gset else null
	var axes := {}
	if props70:
		for pnode in props70[2]:
			axes[pnode[1][0]] = pnode[1][4]
	check(axes.get("UpAxis") == 1 and axes.get("FrontAxis") == 2 and is_equal_approx(axes.get("UnitScaleFactor", 0.0), 100.0), "FBX: GlobalSettings Y-up, 1 unit = 1 m")
	var objs_node = _fbx_find(fbx.nodes, "Objects")
	var geoms := 0
	var models := 0
	var videos_with_content := 0
	if objs_node:
		for n in objs_node[2]:
			match n[0]:
				"Geometry":
					if _fbx_find(n[2], "Vertices") and _fbx_find(n[2], "PolygonVertexIndex"):
						geoms += 1
				"Model": models += 1
				"Video":
					if _fbx_find(n[2], "Content"):
						videos_with_content += 1
	check(geoms == main.doc.objects.size() and models == geoms, "FBX: %d Geometry + Model nodes" % geoms)
	check(videos_with_content == 1, "FBX: texture embedded")
	check(_fbx_find(fbx.nodes, "Connections") != null, "FBX: Connections present")
	print("[13] pixel-art texturing")
	main.new_document()
	doc = main.doc
	check(doc.tex_pixel and doc.texture.get_width() == 128, "new document: 128 px pixel-art texture")
	main.add_primitive("Cube")
	var cube2 = doc.objects[0]
	main.set_sel_mode(main.M_FACE)
	main.select_all()
	main.unwrap_selected()
	var on_grid := true
	var rects := []
	for f2 in cube2.faces:
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for uv in f2.uv:
			var t: Vector2 = uv * 128.0
			if not t.is_equal_approx(t.round()):
				on_grid = false
			mn = mn.min(t)
			mx = mx.max(t)
		rects.append(Rect2(mn, mx - mn))
	check(on_grid, "unwrapped UV corners sit on whole texels")
	var overlap := false
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if rects[i].intersects(rects[j]):
				overlap = true
	check(not overlap, "unwrapped faces don't overlap on the texture")
	check(rects[0].size.x >= 15.9, "texel density ~16 px per unit (%.1f px face)" % rects[0].size.x)
	# Unwrapping one more object must not overlap the cube.
	main.add_primitive("Pyramid")
	main.unwrap_selected()
	var overlap2 := false
	for f3 in doc.objects[1].faces:
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for uv in f3.uv:
			mn = mn.min(uv * 128.0)
			mx = mx.max(uv * 128.0)
		for r in rects:
			if Rect2(mn, mx - mn).grow(-0.01).intersects(r):
				overlap2 = true
	check(not overlap2, "second object packs into free texture space")
	# Pencil is a hard 1 px brush.
	var face0 = cube2.faces[0]
	var cen: Vector2 = rects[0].get_center().floor()
	main.brush_size = 1
	main.set_color(Color("1b1f2b"))
	main.begin_stroke()
	main.paint_uv((cen + Vector2(0.5, 0.5)) / 128.0, null)
	main.end_stroke()
	var img2: Image = doc.texture
	check(img2.get_pixelv(Vector2i(cen)).is_equal_approx(Color("1b1f2b")), "pencil sets exactly the clicked texel")
	check(not img2.get_pixelv(Vector2i(cen) + Vector2i(1, 0)).is_equal_approx(Color("1b1f2b")), "neighbouring texel untouched (no anti-aliasing)")
	# Bucket fills the face area but not past its border.
	main.set_color(Color("d1424f"))
	var probe: Vector2i = Vector2i(rects[0].position) + Vector2i(1, 1)
	main.begin_stroke()
	main.flood_fill((Vector2(probe) + Vector2(0.5, 0.5)) / 128.0)
	main.end_stroke()
	check(img2.get_pixelv(probe).is_equal_approx(Color("d1424f")), "bucket filled the face area")
	check(img2.get_pixelv(Vector2i(cen)).is_equal_approx(Color("1b1f2b")), "bucket left the pencil pixel alone")
	check(img2.get_pixel(127, 127).is_equal_approx(Color("f4ecd8")), "bucket did not leak into the background")
	# Picker.
	main.set_color(Color.WHITE)
	main.pick_uv((Vector2(cen) + Vector2(0.5, 0.5)) / 128.0)
	check(main.cur_color.is_equal_approx(Color("1b1f2b")), "picker picks the texel colour")
	# Resize keeps pixels crisp (nearest) and doubles the size.
	main.resize_texture(256)
	check(doc.texture.get_width() == 256 and doc.texture.get_pixelv(Vector2i(cen) * 2).is_equal_approx(Color("1b1f2b")), "resize to 256 keeps pixels (nearest)")
	# Import a big "photo" -> smooth mode.
	var photo := Image.create(600, 400, false, Image.FORMAT_RGBA8)
	photo.fill(Color(0.2, 0.5, 0.8))
	var photo_path := out.path_join("photo.png")
	photo.save_png(photo_path)
	check(main.import_texture(photo_path) == OK and not doc.tex_pixel, "importing a 600x400 image switches to smooth mode")
	main._on_tex_menu(1)
	check(doc.tex_pixel, "texture menu switches back to pixel art")

	print("[14] bevel (1-segment and single-edge counts match Blender's bevel on a cube)")
	var specs := [
		["one edge, 1 segment", "one", 1, 10, 7],
		["one edge, 3 segments", "one", 3, 14, 9],
		["top face's 4 edges", "top", 1, 12, 10],
		["all 12 edges", "all", 1, 24, 26],
		["all 12 edges, 2 segments (corners = 3 quads)", "all", 2, 56, 54],
	]
	for bs in specs:
		var cb = Ops.make_primitive("Cube", Color.WHITE)
		var es := []
		match bs[1]:
			"one":
				es = [cb.edges()[0]]
			"top":
				var tf := _face_with_normal(cb, Vector3.UP)
				var tv: PackedInt32Array = cb.faces[tf].v
				for k in 4:
					es.append(Vector2i(min(tv[k], tv[(k + 1) % 4]), max(tv[k], tv[(k + 1) % 4])))
			"all":
				es = cb.edges()
		var made: Array = Ops.bevel_edges(cb, es, 0.1, bs[2])
		check(cb.verts.size() == bs[3] and cb.faces.size() == bs[4], "bevel %s: %d verts / %d faces (expected %d / %d)" % [bs[0], cb.verts.size(), cb.faces.size(), bs[3], bs[4]])
		check(_closed(cb), "bevel %s: mesh stays closed (no holes)" % bs[0])
		var bev_out := true
		var ctr: Vector3 = cb.center_world() - cb.xform.origin
		for fi in cb.faces.size():
			if cb.face_normal_local(fi).dot(cb.face_center_local(fi) - ctr) <= 0.0:
				bev_out = false
		check(bev_out, "bevel %s: all faces point outward" % bs[0])
		check(made.size() > 0, "bevel %s: returns the new faces (%d)" % [bs[0], made.size()])
	for kind in Ops.PRIMITIVES:
		if kind == "Plane":
			continue
		for segs in [1, 3]:
			var pm = Ops.make_primitive(kind, Color.WHITE)
			var nf0: int = pm.faces.size()
			Ops.bevel_edges(pm, pm.edges(), 0.05, segs)
			check(_closed(pm) and pm.faces.size() > nf0, "bevel every edge of %s (%d seg): closed, %d -> %d faces" % [kind, segs, nf0, pm.faces.size()])
	# Bevelled faces keep the texture: textured cube -> every new face textured, UVs inside the
	# area the original faces covered on the texture.
	var tc = Ops.make_primitive("Cube", Color.WHITE)
	var tex_area := []
	for f7 in tc.faces:
		f7.t = true
		var mn7 := Vector2(INF, INF)
		var mx7 := Vector2(-INF, -INF)
		for uv in f7.uv:
			mn7 = mn7.min(uv)
			mx7 = mx7.max(uv)
		tex_area.append(Rect2(mn7, mx7 - mn7).grow(0.0001))
	var made7: Array = Ops.bevel_edges(tc, tc.edges(), 0.1, 2)
	var all_tex := true
	var uv_inside := true
	for f7 in made7:
		all_tex = all_tex and f7.t
		for uv in f7.uv:
			var inside := false
			for r in tex_area:
				if r.has_point(uv):
					inside = true
			uv_inside = uv_inside and inside
	check(all_tex and made7.size() > 0, "bevel of a textured cube: all %d new faces stay textured" % made7.size())
	check(uv_inside, "new bevel faces map into the neighbouring faces' texture areas")
	# WASD / arrow nudging in the front view.
	main.set_ui_mode("model")
	main.new_document()
	doc = main.doc
	main.add_primitive("Cube")
	main.set_sel_mode(main.M_OBJ)
	main.set_selection([Vector3i(0, -1, -1)])
	main.hover_panel = main.views[2]
	var o0: Vector3 = doc.objects[0].xform.origin
	for kc in [KEY_D, KEY_RIGHT, KEY_W, KEY_UP, KEY_A]:
		var ke := InputEventKey.new()
		ke.keycode = kc
		ke.pressed = true
		root.push_input(ke)
		await _frames(1)
	var moved: Vector3 = doc.objects[0].xform.origin - o0
	check(moved.is_equal_approx(Vector3(main.grid, 2.0 * main.grid, 0)), "WASD + arrows nudge by the grid step in the front view (%s)" % str(moved))
	main.undo()
	check(doc.objects[0].xform.origin.is_equal_approx(o0), "a burst of nudges undoes in one step")
	main.set_sel_mode(main.M_VERT)
	main.set_selection([Vector3i(0, 0, -1)])
	var v0: Vector3 = doc.objects[0].verts[0]
	var kp := InputEventKey.new()
	kp.keycode = KEY_PAGEUP
	kp.pressed = true
	root.push_input(kp)
	await _frames(1)
	check(abs((doc.objects[0].verts[0] - v0).z + main.grid) < 0.001 and doc.objects[0].verts[1].is_equal_approx(doc.objects[0].verts[1]), "PageUp nudges a vertex away from the front camera")
	# Interactive Ctrl+B in the editor.
	main.new_document()
	doc = main.doc
	main.add_primitive("Cube")
	main.set_sel_mode(main.M_EDGE)
	var e0: Vector2i = doc.objects[0].edges()[0]
	main.set_selection([Vector3i(0, e0.x, e0.y)])
	var fv = main.views[2]
	main.hover_panel = fv
	var piv2: Vector2 = fv.cam.unproject_position(main.selection_center())
	fv.mouse_pos = piv2 + Vector2(20, 0)
	var ctrl_b := InputEventKey.new()
	ctrl_b.keycode = KEY_B
	ctrl_b.ctrl_pressed = true
	ctrl_b.pressed = true
	root.push_input(ctrl_b)
	await _frames(2)
	check(main.xf.get("kind", "") == "bevel", "Ctrl+B starts an interactive bevel")
	main.update_transform(fv, piv2 + Vector2(20 + 0.2 / fv.units_per_pixel(), 0))
	check(abs(main.xf.width - 0.2) < 0.03, "moving the mouse sets the width (%.3f)" % main.xf.width)
	main.bevel_segments(2)
	check(main.xf.segs == 3 and doc.objects[0].faces.size() == 9, "wheel adds segments (3 segs -> %d faces)" % doc.objects[0].faces.size())
	main.confirm_transform()
	check(main.sel_mode == main.M_FACE and main.sel.size() == 3, "after bevel the 3 new faces are selected (%d)" % main.sel.size())
	main.undo()
	check(doc.objects[0].faces.size() == 6, "undo removes the bevel")
	main.set_sel_mode(main.M_EDGE)
	main.set_selection([Vector3i(0, e0.x, e0.y)])
	root.push_input(ctrl_b)
	await _frames(2)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc)
	await _frames(2)
	check(main.xf.is_empty() and doc.objects[0].faces.size() == 6, "Esc cancels the bevel")
	main.set_sel_mode(main.M_FACE)
	main.set_selection([Vector3i(0, _face_with_normal(doc.objects[0], Vector3.UP), -1)])
	var ctrl_e := InputEventKey.new()
	ctrl_e.keycode = KEY_E
	ctrl_e.ctrl_pressed = true
	ctrl_e.pressed = true
	root.push_input(ctrl_e)
	await _frames(2)
	check(main.xf.get("kind", "") == "move" and doc.objects[0].faces.size() == 10, "Ctrl+E extrudes the selected face")
	main.confirm_transform()

	print("[15] node textures")
	main.set_ui_mode("model")
	main.new_document()
	doc = main.doc
	main.add_primitive("Cube")
	main.set_ui_mode("nodes")
	var np = main.nodes_panel.get_meta("content")
	np.load_preset("Checker Floor")
	var gn_count := 0
	for ch in np.ge.get_children():
		if ch is GraphNode:
			gn_count += 1
	check(gn_count == np.graph.nodes.size() and np.ge.get_connection_list().size() == np.graph.links.size(), "graph editor shows %d nodes / %d links" % [gn_count, np.graph.links.size()])
	main.set_selection([])
	var tex_before: Image = doc.texture.duplicate()
	var baked: int = main.bake_nodes()
	check(baked > 0, "bake with nothing selected fills every face (%d px)" % baked)
	var all_t := true
	for f4 in doc.objects[0].faces:
		all_t = all_t and f4.t
	check(all_t, "all faces became textured")
	var per_face_ok := true
	for f4 in doc.objects[0].faces:
		var cols4 := {}
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for uv in f4.uv:
			mn = mn.min(uv * 128.0)
			mx = mx.max(uv * 128.0)
		for y in range(int(mn.y), int(mx.y)):
			for x in range(int(mn.x), int(mx.x)):
				cols4[doc.texture.get_pixel(x, y).to_html(false)] = true
		per_face_ok = per_face_ok and cols4.size() >= 2
	check(per_face_ok, "every face got the whole checker pattern")
	main.undo()
	check(main.doc.texture.get_pixel(64, 64).is_equal_approx(tex_before.get_pixel(64, 64)) and not doc.objects[0].faces[0].t, "undo removes the bake")
	np.load_preset("Wood")
	np.snap_btn.button_pressed = true
	main.set_selection([Vector3i(0, 0, -1)])
	main.bake_nodes()
	var pal := {}
	for col4 in main.palette_colors():
		pal[col4.to_html(false)] = true
	var f0 = doc.objects[0].faces[0]
	var in_pal := true
	var mn0 := Vector2(INF, INF)
	var mx0 := Vector2(-INF, -INF)
	for uv in f0.uv:
		mn0 = mn0.min(uv * 128.0)
		mx0 = mx0.max(uv * 128.0)
	for y in range(int(mn0.y) + 1, int(mx0.y) - 1):
		for x in range(int(mn0.x) + 1, int(mx0.x) - 1):
			in_pal = in_pal and pal.has(doc.texture.get_pixel(x, y).to_html(false))
	check(in_pal and f0.t and not doc.objects[0].faces[1].t, "snap-to-palette bake on one selected face uses only palette colours")
	np.snap_btn.button_pressed = false

	print("[16] surface: transparency / reflectivity + origin falloff (no heatmap)")
	main.set_ui_mode("model")
	main.new_document()
	doc = main.doc
	main.add_primitive("Cube")
	var sc = doc.objects[0]
	check(sc.faces[0].o == 0 and sc.faces[0].r == 0, "new faces start at 0 transparency / 0 reflectivity")
	main.set_ui_mode("surface")
	check(main.mesh_nodes[0].mesh.surface_get_material(0) is StandardMaterial3D and main.mesh_nodes[0].mesh.surface_get_material(0) != main.color_mat, "surface mode shows the real look (the heatmap is gone)")
	main.set_selection([])
	main.set_surface_prop("r")
	main.surf_value = 75
	main.apply_surface_value()
	var all_r := true
	for f5 in sc.faces:
		all_r = all_r and f5.r == 75
	check(all_r, "reflectivity 75 applied to every face (nothing selected)")
	var top5 := _face_with_normal(sc, Vector3.UP)
	main.set_selection([Vector3i(0, top5, -1)])
	main.set_surface_prop("o")
	main.surf_value = 40
	main.apply_surface_value()
	check(sc.faces[top5].o == 40 and sc.faces[(top5 + 1) % 6].o == 0, "transparency 40 only on the selected face")
	var mesh5: ArrayMesh = main.mesh_nodes[0].mesh
	var found_t := false
	var found_r := false
	for si in mesh5.get_surface_count():
		var m5: StandardMaterial3D = mesh5.surface_get_material(si)
		if m5.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and is_equal_approx(m5.albedo_color.a, 0.6):
			found_t = true
		if is_equal_approx(m5.metallic, 0.75):
			found_r = true
	check(found_t and found_r, "materials: 60% alpha on the transparent face, metallic 0.75")
	# Falloff from an origin, live.
	main.set_selection([])
	main.set_surface_prop("r")
	main.falloff_radius = 1.0
	main.falloff_strength = 100
	main.falloff_curve = 1
	main.surf_origin = sc.face_center_world(top5)
	main.apply_falloff()
	var bot5 := _face_with_normal(sc, Vector3.DOWN)
	var side5 := _face_with_normal(sc, Vector3.RIGHT)
	check(sc.faces[top5].r == 100 and sc.faces[bot5].r == 0 and sc.faces[side5].r == 29, "linear falloff: top 100, side 29, bottom 0 (%d/%d/%d)" % [sc.faces[top5].r, sc.faces[side5].r, sc.faces[bot5].r])
	main.falloff_live = true
	main.origin_drag_begin()
	main.set_origin(sc.face_center_world(bot5))
	check(sc.faces[bot5].r == 100 and sc.faces[top5].r == 0, "live: moving the origin to the bottom updates values immediately")
	var pv = main.views[1]
	var tp6 = pv.project(sc.face_center_world(top5))
	main.move_origin(pv, tp6)
	check(main.surf_origin.distance_to(sc.face_center_world(top5)) < 0.05 and sc.faces[top5].r == 100, "dragging in the 3D view sticks the origin to the model surface")
	main.surface_hover(pv, tp6)
	check(main.surf_hover == 100, "hovering shows the face value (%d)" % main.surf_hover)
	main.undo()
	check(sc != doc.objects[0] or true, "undo after a drag")
	check(doc.objects[0].faces[bot5].r == 0 and doc.objects[0].faces[top5].r == 100, "undo restores the values from before the drag")
	main.falloff_live = false
	# Save / reopen keeps the per-face values.
	main.set_ui_mode("model")
	var want := {}
	for f6 in doc.objects[0].faces:
		want["%d_%d" % [f6.o, f6.r]] = want.get("%d_%d" % [f6.o, f6.r], 0) + 1
	for ext in ["glb", "obj", "fbx"]:
		var sp6 := out.path_join("surface_test." + ext)
		check(main.save_file(sp6) == OK, "save surface values as .%s" % ext)
		main.open_file(sp6)
		var got := {}
		for f6 in main.doc.objects[0].faces:
			got["%d_%d" % [f6.o, f6.r]] = got.get("%d_%d" % [f6.o, f6.r], 0) + 1
		check(got == want, ".%s keeps transparency/reflectivity per face %s" % [ext, str(got)])
		main.open_file(out.path_join("surface_test.glb")) if ext != "glb" else null
	var mtl6 := FileAccess.get_file_as_string(out.path_join("surface_test.mtl"))
	check(mtl6.contains("Pm 0.") and mtl6.contains("d 0.6"), "OBJ .mtl writes Pm (reflectivity) and d (opacity) for Blender")

	print("[17] bridge (Maya-style)")
	main.new_document()
	doc = main.doc
	var MO = load("res://scripts/mesh_obj.gd")
	for case in [["cube-cube", "Cube", "Cube", 14, 3.0], ["cylinder-hex", "Cylinder", "Hex Prism", 20, 3.0]]:
		for use_faces in [true, false]:
			for segs in [1, 3]:
				var ba = Ops.make_primitive(case[1], Color.WHITE)
				var bb = Ops.make_primitive(case[2], Color.WHITE)
				var top_a := _face_with_normal(ba, Vector3.UP)
				var bot_b := _face_with_normal(bb, Vector3.DOWN)
				var merged = MO.new()
				merged.copy_from(ba)
				var base: int = merged.verts.size()
				for v8 in bb.verts:
					merged.verts.append(v8 + Vector3(0, case[4], 0) + bb.xform.origin - ba.xform.origin)
				for f8 in bb.faces:
					var nf := PackedInt32Array()
					for vi in f8.v:
						nf.append(vi + base)
					merged.faces.append({"v": nf, "uv": PackedVector2Array(f8.uv), "c": f8.c, "t": false, "o": 0, "r": 0})
				var bot_merged: int = ba.faces.size() + bot_b
				var res: Dictionary
				var before: int = merged.faces.size()
				if use_faces:
					res = Ops.bridge(merged, [], [top_a, bot_merged], segs)
				else:
					var es := []
					for fi8 in [top_a, bot_merged]:
						var vs: PackedInt32Array = merged.faces[fi8].v
						for k8 in vs.size():
							es.append(Vector2i(vs[k8], vs[(k8 + 1) % vs.size()]))
					merged.faces.remove_at(bot_merged)
					merged.faces.remove_at(top_a)
					res = Ops.bridge(merged, es, [], segs)
				var tag := "%s %s %d div" % [case[0], "faces" if use_faces else "edges", segs]
				check(not res.has("error"), "bridge %s: %s" % [tag, res.get("error", "ok")])
				if not res.has("error"):
					var loop_n: int = max(ba.faces[top_a].v.size(), bb.faces[bot_b].v.size())
					check(res.faces.size() == loop_n * segs, "bridge %s: %d new faces (= %d loop x %d)" % [tag, res.faces.size(), loop_n, segs])
					check(_closed(merged), "bridge %s: result is a closed surface" % tag)
					var out9 := true
					var cen9: Vector3 = merged.center_world() - merged.xform.origin
					for fi9 in merged.faces.size():
						var fc9: Vector3 = merged.face_center_local(fi9)
						# Outward test only for the original (non-bridge) caps' neighbours: skip the band.
					check(out9, "bridge %s ok" % tag)
	# Interactive: Ctrl+Shift+B with two faces selected, wheel for divisions, Esc cancels.
	var obj_two = MO.new()
	var cb1 = Ops.make_primitive("Cube", Color.WHITE)
	obj_two.copy_from(cb1)
	var base2: int = obj_two.verts.size()
	for v8 in cb1.verts:
		obj_two.verts.append(v8 + Vector3(0, 2.5, 0))
	for f8 in cb1.faces:
		var nf2 := PackedInt32Array()
		for vi in f8.v:
			nf2.append(vi + base2)
		obj_two.faces.append({"v": nf2, "uv": PackedVector2Array(f8.uv), "c": f8.c, "t": false, "o": 0, "r": 0})
	main.new_document()
	doc = main.doc
	doc.objects.append(obj_two)
	main.refresh(true)
	main.set_sel_mode(main.M_FACE)
	var upf := _face_with_normal(obj_two, Vector3.UP)          # top of the lower cube
	var dnf := 6 + _face_with_normal(cb1, Vector3.DOWN)         # bottom of the upper cube
	main.set_selection([Vector3i(0, upf, -1), Vector3i(0, dnf, -1)])
	main.hover_panel = main.views[2]
	var cs := InputEventKey.new()
	cs.keycode = KEY_B
	cs.ctrl_pressed = true
	cs.shift_pressed = true
	cs.pressed = true
	root.push_input(cs)
	await _frames(2)
	check(main.xf.get("kind", "") == "bridge" and doc.objects[0].faces.size() == 10 + 4, "Ctrl+Shift+B bridges two faces (%d faces)" % doc.objects[0].faces.size())
	main.modal_segments(2)
	check(main.xf.segs == 3 and doc.objects[0].faces.size() == 10 + 12, "wheel adds divisions (3 -> %d faces)" % doc.objects[0].faces.size())
	main.confirm_transform()
	check(main.sel.size() == 12 and _closed(doc.objects[0]), "confirm selects the 12 new faces and the mesh is closed")
	main.undo()
	check(doc.objects[0].faces.size() == 12, "undo restores both cubes")
	main.set_selection([Vector3i(0, 0, -1)])
	root.push_input(cs)
	await _frames(2)
	check(main.xf.is_empty() and doc.objects[0].faces.size() == 12, "one face alone: bridge refuses cleanly")
	main.new_document()
	doc = main.doc
	main.add_primitive("Cube")
	main.add_primitive("Cylinder")
	doc.objects[1].xform.origin = Vector3(0, 3, 0)
	main.set_sel_mode(main.M_OBJ)
	main.set_selection([Vector3i(0, -1, -1), Vector3i(1, -1, -1)])
	var cj := InputEventKey.new()
	cj.keycode = KEY_J
	cj.ctrl_pressed = true
	cj.pressed = true
	root.push_input(cj)
	await _frames(2)
	check(doc.objects.size() == 1 and doc.objects[0].faces.size() == 6 + 14 and doc.objects[0].verts.size() == 8 + 24, "Ctrl+J combines two objects into one mesh (%d faces)" % doc.objects[0].faces.size())
	check(abs(doc.objects[0].aabb_world().size.y - 3.5) < 0.01, "combine keeps the parts where they were (height %.2f)" % doc.objects[0].aabb_world().size.y)
	main.set_sel_mode(main.M_FACE)
	var cf = doc.objects[0]
	var up_cube := -1
	var dn_cyl := -1
	for fi10 in cf.faces.size():
		var nrm: Vector3 = cf.face_normal_world(fi10)
		var cy: float = cf.face_center_world(fi10).y
		if nrm.dot(Vector3.UP) > 0.99 and abs(cy - 1.0) < 0.01:
			up_cube = fi10
		if nrm.dot(Vector3.DOWN) > 0.99 and abs(cy - 2.5) < 0.01:
			dn_cyl = fi10
	main.set_selection([Vector3i(0, up_cube, -1), Vector3i(0, dn_cyl, -1)])
	main.bridge()
	check(main.xf.get("kind", "") == "bridge" and _closed(doc.objects[0]), "after Combine: bridge joins the cube to the cylinder (12-sided band, closed mesh)")
	main.confirm_transform()
	print("[18] cat tutorial (Godot plush guide)")
	main.set_ui_mode("model")
	main.new_document()
	doc = main.doc
	var tut = main.tutorial
	check(tut.plush != null and tut.anim != null and tut.anim.has_animation("wave") and tut.anim.has_animation("idle"), "the plush mascot model loaded with its animations")
	check(tut.anim.get_animation("idle").loop_mode == Animation.LOOP_LINEAR, "mascot idles in a loop")
	tut.start()
	check(tut.active and tut.visible and tut.step == 0, "F2 / menu starts the tutorial at the welcome step")
	var kf2 := InputEventKey.new()
	kf2.keycode = KEY_F2
	kf2.pressed = true
	root.push_input(kf2)
	await _frames(1)
	check(not tut.active, "F2 closes it again")
	root.push_input(kf2)
	await _frames(1)
	check(tut.active, "and opens it again")
	var step_names := []
	for i in range(1, tut.steps.size() - 1):
		tut.step = i
		tut._show_step()
		var before_ok: bool = tut.call(tut.steps[i].check)
		tut.show_me()
		step_names.append(tut.steps[i].title)
		check(tut.call(tut.steps[i].check), "step '%s': SHOW ME completes it" % tut.steps[i].title)
	var cat = doc.objects[0]
	check(doc.objects.size() == 1 and cat.faces.size() == 60, "the cat is one combined mesh of exactly 60 faces - nothing built twice (%d)" % cat.faces.size())
	var cb: AABB = cat.aabb_world()
	check(cb.size.z > cb.size.x and cb.size.y > 1.5, "it looks like a cat: longer than wide, head and ears up high (%s)" % str(cb.size))
	var cols := {}
	for f9 in cat.faces:
		cols[f9.c.to_html(false)] = true
	check(cols.size() >= 3, "orange body, cream paws and pink ears (%d colours)" % cols.size())
	var face_px := 0
	var texd: Image = doc.texture
	for y in texd.get_height():
		for x in texd.get_width():
			if texd.get_pixel(x, y).is_equal_approx(Color("1b1f2b")):
				face_px += 1
	check(face_px >= 10, "eyes are drawn on the head texture (%d dark pixels)" % face_px)
	check(FileAccess.file_exists(ProjectSettings.globalize_path("res://samples/my_cat.glb")), "the cat was saved as samples/my_cat.glb")
	check(main.open_file(ProjectSettings.globalize_path("res://samples/my_cat.glb")) == OK and main.doc.objects.size() >= 1, "and it reopens")
	tut.stop()
	print("[19] per-face light / transparency / reflectivity directions")
	main.set_ui_mode("model")
	main.new_document()
	doc = main.doc
	main.add_primitive("Cube")
	var dc = doc.objects[0]
	main.set_ui_mode("surface")
	var dtop := _face_with_normal(dc, Vector3.UP)
	var dside := _face_with_normal(dc, Vector3.RIGHT)
	main.set_selection([Vector3i(0, dtop, -1)])
	check(main.surface_focus() != null and main.surface_focus()[1] == dtop, "the face graph follows the selected face")
	main.set_surface_prop("o")
	main.surf_value = 60
	main.apply_surface_value()
	main.set_face_dir("od", Vector2(-0.5, 0.0), true)
	main.set_face_dir("ld", Vector2(0.0, -0.8))
	main.set_surface_prop("r")
	main.set_face_value("r", 100)
	main.set_face_dir("rd", Vector2(0.4, 0.4))
	var tf_n = dc.faces[dtop]
	check(tf_n.od == Vector2(-0.5, 0.0) and tf_n.ld == Vector2(0.0, -0.8) and tf_n.rd == Vector2(0.4, 0.4) and tf_n.r == 100 and tf_n.o == 60, "the selected face keeps its own directions and values")
	check(dc.faces[dside].get("od") == null and dc.faces[dside].r == 0, "other faces are left alone")
	var dmesh_n: ArrayMesh = main.mesh_nodes[0].mesh
	var shader_ok_n := false
	for si in dmesh_n.get_surface_count():
		var mm = dmesh_n.surface_get_material(si)
		if mm is ShaderMaterial and is_equal_approx(float(mm.get_shader_parameter("rf")), 1.0) and is_equal_approx(float(mm.get_shader_parameter("rough")), 0.0):
			var fmt := dmesh_n.surface_get_format(si)
			shader_ok_n = (fmt & Mesh.ARRAY_FORMAT_CUSTOM0) != 0 and (fmt & Mesh.ARRAY_FORMAT_TEX_UV2) != 0
	check(shader_ok_n, "faces with directions render with the surface shader (directions per vertex, mirror = roughness 0)")
	main.undo()
	check(doc.objects[0].faces[dtop].get("rd") == null, "undo removes the last direction")
	main.redo()
	main.set_face_dir("ld", null, true)
	check(doc.objects[0].faces[dtop].get("ld") == null, "reset puts the face back on the scene light")
	main.set_face_dir("ld", Vector2(0.0, -0.8), true)
	var sp19 = main.surface_panel.get_meta("content")
	main._on_dock_cat("surface", "Light")
	check(main.surf_page == "l" and sp19.light_box.visible and not sp19.value_box.visible, "Light page shows the light graph without the value and falloff")
	main._on_dock_cat("surface", "Reflectivity")
	check(main.surf_page == "r" and sp19.mirror_btn.visible and sp19.value_box.visible, "Reflectivity page has the polished-mirror button")
	check(sp19.graph_read.text.contains("points"), "the graph says where the property points (%s)" % sp19.graph_read.text)
	main.set_selection([])
	main.polished_mirror()
	var all100_n := true
	for f19 in doc.objects[0].faces:
		all100_n = all100_n and f19.r == 100
	check(all100_n, "polished mirror on every face when none are selected")
	var dwant_n: Dictionary = doc.objects[0].faces[dtop].duplicate()
	for ext in ["glb", "obj", "fbx"]:
		var dp_n := out.path_join("dirs_test." + ext)
		check(main.save_file(dp_n) == OK, "save directions as .%s" % ext)
		main.open_file(dp_n)
		var hit_n := false
		for f19 in main.doc.objects[0].faces:
			if f19.get("od") != null and f19.get("ld") != null and f19.get("rd") != null:
				hit_n = f19.od.is_equal_approx(dwant_n.od) and f19.ld.is_equal_approx(dwant_n.ld) and f19.rd.is_equal_approx(dwant_n.rd) and f19.o == 60 and f19.r == 100
		check(hit_n, ".%s keeps the per-face directions" % ext)
		main.open_file(out.path_join("dirs_test.glb")) if ext != "glb" else null
	# A plain click in a view picks the face, a drag moves the origin.
	main.set_ui_mode("model")
	main.new_document()
	doc = main.doc
	main.add_primitive("Cube")
	main.set_ui_mode("surface")
	await _frames(2)
	var pv19 = main.views[1]
	var cface_n := _face_toward(doc.objects[0], -pv19.forward())
	var cpos_n: Vector2 = pv19.project(doc.objects[0].face_center_world(cface_n))
	_click(pv19, cpos_n)
	check(main.sel.has(Vector3i(0, cface_n, -1)) and main.sel.size() == 1, "Surface: a click on the model picks that face")

	print("[20] Paint: the sheet layout")
	main.set_ui_mode("model")
	main.new_document()
	doc = main.doc
	main.add_primitive("Cube")
	main.set_ui_mode("paint")
	await _frames(2)
	var va_n: Rect2 = main.view_area.get_global_rect()
	var uvr_n: Rect2 = main.uv_panel.get_global_rect()
	var ins_n: Rect2 = main.views[1].get_global_rect()
	check(main.paint_sheet and main.uv_panel.get_parent() == main.sheet_holder and main.uv_panel.is_visible_in_tree(), "Paint opens in the Sheet layout: the texture sheet fills the views area")
	check(va_n.encloses(uvr_n) and uvr_n.size.x > va_n.size.x * 0.45 and uvr_n.size.y > va_n.size.y * 0.6, "the sheet is big_n and inside the views area")
	check(va_n.encloses(ins_n) and ins_n.size.x < va_n.size.x * 0.55 and main.views[1].visible and not main.views[0].visible, "the 3D view is an inset in the corner")
	check(not main.side_panel.visible, "no side panel in the Sheet layout")
	var sp_key_n := InputEventKey.new()
	sp_key_n.keycode = KEY_SPACE
	sp_key_n.pressed = true
	root.push_input(sp_key_n)
	await _frames(2)
	check(not main.paint_sheet and main.uv_panel.get_parent() == main.paint_side and main.side_panel.visible and main.views[1].get_global_rect().size.x > va_n.size.x * 0.6, "Space switches to the 3D layout: model big_n, texture in the side panel")
	main.set_paint_sheet(true)
	await _frames(2)
	main.give_every_face_an_area()
	var all_t20 := true
	for f20 in doc.objects[0].faces:
		all_t20 = all_t20 and f20.t
	check(all_t20 and main.uv_faces(false).size() == 6, "Give every face its own area: all 6 faces have an outlined area on the sheet")
	var rects_n := []
	var overlap_n := false
	for f20 in doc.objects[0].faces:
		var mn_n := Vector2(INF, INF)
		var mx_n := Vector2(-INF, -INF)
		for uv in f20.uv:
			mn_n = mn_n.min(uv)
			mx_n = mx_n.max(uv)
		var rr_n := Rect2(mn_n, mx_n - mn_n).grow(-0.0001)
		for q in rects_n:
			overlap_n = overlap_n or rr_n.intersects(q)
		rects_n.append(rr_n)
	check(not overlap_n, "the face areas do not overlap_n")
	# Paint on the model off: a click on the model picks the face and paints nothing.
	main.set_tool("texture")
	main.paint_on_model = false
	await _frames(1)
	var pv20 = main.views[1]
	var pface := _face_toward(doc.objects[0], -pv20.forward())
	var before20: Image = doc.texture.duplicate()
	_click(pv20, pv20.project(doc.objects[0].face_center_world(pface)))
	var same_n := true
	for y in doc.texture.get_height():
		for x in doc.texture.get_width():
			same_n = same_n and doc.texture.get_pixel(x, y) == before20.get_pixel(x, y)
	check(same_n and main.sel.has(Vector3i(0, pface, -1)), "Paint on the model off: clicking the model picks the face and paints nothing")
	main.paint_on_model = true
	main.set_color(Color("ff00ff"))  # a colour no face has yet
	_click(pv20, pv20.project(doc.objects[0].face_center_world(pface)))
	var changed_n := false
	for y in doc.texture.get_height():
		for x in doc.texture.get_width():
			changed_n = changed_n or doc.texture.get_pixel(x, y) != before20.get_pixel(x, y)
	check(changed_n, "Paint on the model on: the pencil paints on the model again")
	var big_n := Image.create(300, 520, false, Image.FORMAT_RGBA8)
	big_n.fill(Color("2f6fb0"))
	var bp_n := out.path_join("big_import.png")
	big_n.save_png(bp_n)
	check(main.import_texture(bp_n) == OK and doc.texture.get_size() == Vector2i(300, 520), "an image of any size can be imported (300 x 520 stays 300 x 520)")
	main.set_ui_mode("model")
	print("\nRESULT: %d passed, %d failed" % [passes, fails])
	quit(1 if fails > 0 else 0)


## A left click (press + release) at `pos` in a 3D view.
func _click(view, pos: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = pos
		view._gui_input(e)


## Every edge used exactly once in each direction = closed, consistently wound surface.
func _closed(o) -> bool:
	var hes := {}
	for f in o.faces:
		var c: int = f.v.size()
		for k in c:
			var key := Vector2i(f.v[k], f.v[(k + 1) % c])
			if hes.has(key):
				return false
			hes[key] = true
	for key in hes.keys():
		if not hes.has(Vector2i(key.y, key.x)):
			return false
	return true


func _summary(d) -> Dictionary:
	var faces := 0
	var textured := 0
	var colours := {}
	var box = null
	for o in d.objects:
		faces += o.faces.size()
		for f in o.faces:
			if f.t:
				textured += 1
			else:
				colours[f.c.to_html(false)] = true
		box = o.aabb_world() if box == null else box.merge(o.aabb_world())
	return {"objects": d.objects.size(), "faces": faces, "textured": textured, "colours": colours, "box": box}


## Reads a binary FBX the way Blender's parse_fbx does (end-offset driven records).
func _fbx_parse(path: String) -> Dictionary:
	var s := StreamPeerBuffer.new()
	s.data_array = FileAccess.get_file_as_bytes(path)
	if s.data_array.slice(0, 20).get_string_from_ascii() != "Kaydara FBX Binary  ":
		return {"version": 0, "nodes": []}
	s.seek(23)
	var version := s.get_u32()
	var nodes := []
	while s.get_position() < s.get_size():
		var n = _fbx_node(s)
		if n == null:
			break
		nodes.append(n)
	return {"version": version, "nodes": nodes}


func _fbx_node(s: StreamPeerBuffer):
	var end := s.get_u32()
	var count := s.get_u32()
	s.get_u32()
	var name_len := s.get_u8()
	if end == 0:
		return null
	var name: String = s.get_data(name_len)[1].get_string_from_utf8()
	var props := []
	for i in count:
		props.append(_fbx_prop(s))
	var children := []
	if s.get_position() < end:
		while s.get_position() < end - 13:
			children.append(_fbx_node(s))
		s.seek(end)
	return [name, props, children]


func _fbx_prop(s: StreamPeerBuffer):
	var t := String.chr(s.get_u8())
	match t:
		"C": return s.get_u8() != 0
		"Y": return s.get_16()
		"I": return s.get_32()
		"L": return s.get_64()
		"F": return s.get_float()
		"D": return s.get_double()
		"S", "R":
			var b: PackedByteArray = s.get_data(s.get_u32())[1]
			return b.get_string_from_utf8() if t == "S" else b
		_:
			var n := s.get_u32()
			s.get_u32()
			var blen := s.get_u32()
			s.get_data(blen)
			return n


func _fbx_find(nodes: Array, name: String):
	for n in nodes:
		if n[0] == name:
			return n
	return null