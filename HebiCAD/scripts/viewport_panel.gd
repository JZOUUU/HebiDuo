extends Control
## One 3D view (perspective or orthographic) with its own camera, a 2D overlay for
## vertices/edges/selection, and mouse handling for camera + editing tools.

const KIND_NAMES := {"persp": "Perspective", "top": "Top", "front": "Front", "right": "Right"}
## Names when a flat view is flipped to look from the opposite side (click the view's name).
const FLIP_NAMES := {"top": "Bottom", "front": "Back", "right": "Left"}

var editor
var kind := "persp"
var flipped := false
var _label_rect := Rect2()
var _over_label := false
var sub: SubViewport
var cam: Camera3D
var container: SubViewportContainer
var overlay: Control

var target := Vector3(0, 0.5, 0)
var yaw := deg_to_rad(35.0)
var pitch := deg_to_rad(-28.0)
var dist := 5.5
var ortho_size := 5.0

var _cam_drag := ""        # "", "orbit", "pan"
var _lmb := ""             # "", "pending", "move", "marquee", "color", "texture"
var _press_pos := Vector2.ZERO
var _press_key = null
var _last_uv = null
var _rmb_press := Vector2.ZERO
var _rmb_moved := 0.0
var mouse_pos := Vector2.ZERO
var hovered := false


func setup(ed, k: String, env: Environment, grid_mask: int) -> void:
	editor = ed
	kind = k
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	container = SubViewportContainer.new()
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(container)
	sub = SubViewport.new()
	sub.msaa_3d = Viewport.MSAA_4X
	sub.handle_input_locally = false
	sub.gui_disable_input = true
	container.add_child(sub)
	cam = Camera3D.new()
	cam.environment = env
	cam.cull_mask = 1 | grid_mask
	cam.near = 0.05
	cam.far = 400.0
	if kind != "persp":
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	sub.add_child(cam)
	overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	mouse_entered.connect(_on_enter)
	mouse_exited.connect(_on_exit)
	update_camera()


func _on_enter() -> void:
	hovered = true
	editor.hover_panel = self
	overlay.queue_redraw()


func _on_exit() -> void:
	hovered = false
	overlay.queue_redraw()


func reset_view() -> void:
	target = Vector3(0, 0.5, 0)
	yaw = deg_to_rad(35.0)
	pitch = deg_to_rad(-28.0)
	dist = 5.5
	ortho_size = 5.0
	flipped = false
	update_camera()


func update_camera() -> void:
	if cam == null:
		return
	match kind:
		"persp":
			var b := Basis.from_euler(Vector3(pitch, yaw, 0))
			cam.transform = Transform3D(b, target + b.z * dist)
		"top":
			cam.size = ortho_size
			if flipped:  # bottom: looking up, front (+Z) at the top of the view
				cam.transform = Transform3D(Basis.from_euler(Vector3(PI / 2, 0, 0)), Vector3(target.x, -100, target.z))
			else:
				cam.transform = Transform3D(Basis.from_euler(Vector3(-PI / 2, 0, 0)), Vector3(target.x, 100, target.z))
		"front":
			cam.size = ortho_size
			if flipped:  # back
				cam.transform = Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(target.x, target.y, -100))
			else:
				cam.transform = Transform3D(Basis.IDENTITY, Vector3(target.x, target.y, 100))
		"right":
			cam.size = ortho_size
			if flipped:  # left
				cam.transform = Transform3D(Basis.from_euler(Vector3(0, -PI / 2, 0)), Vector3(-100, target.y, target.z))
			else:
				cam.transform = Transform3D(Basis.from_euler(Vector3(0, PI / 2, 0)), Vector3(100, target.y, target.z))
	if overlay:
		overlay.queue_redraw()


func view_name() -> String:
	if flipped and FLIP_NAMES.has(kind):
		return FLIP_NAMES[kind]
	return KIND_NAMES[kind]


## Top ⇄ bottom, front ⇄ back, right ⇄ left (perspective has no opposite).
func toggle_flip() -> void:
	if kind == "persp":
		return
	flipped = not flipped
	update_camera()
	editor.message("%s view" % view_name())


func forward() -> Vector3:
	return -cam.global_transform.basis.z


func project(p: Vector3):
	## World -> panel pixel, or null if behind the camera.
	if cam.is_position_behind(p):
		return null
	return cam.unproject_position(p)


func ray_origin(pos: Vector2) -> Vector3:
	return cam.project_ray_origin(pos)


func ray_dir(pos: Vector2) -> Vector3:
	return cam.project_ray_normal(pos)


## Point on the plane through `pivot` facing the camera, under the mouse.
func plane_point(pos: Vector2, pivot: Vector3) -> Vector3:
	var o := ray_origin(pos)
	var d := ray_dir(pos)
	var n := forward()
	var denom := d.dot(n)
	if abs(denom) < 1e-6:
		return pivot
	var t := (pivot - o).dot(n) / denom
	return o + d * t


func units_per_pixel() -> float:
	var h: float = max(1.0, size.y)
	if kind == "persp":
		return 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5) / h
	return ortho_size / h


func frame(box: AABB) -> void:
	target = box.get_center()
	var r: float = max(0.5, box.size.length())
	dist = r * 1.6 + 1.0
	ortho_size = r * 1.5 + 0.5
	update_camera()


# ---------------------------------------------------------------- input

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_mouse_button(event)
	elif event is InputEventMouseMotion:
		_mouse_motion(event)


func _mouse_button(e: InputEventMouseButton) -> void:
	mouse_pos = e.position
	editor.hover_panel = self
	if e.pressed:
		get_viewport().gui_release_focus()
	match e.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if e.pressed and editor.xf.get("kind", "") in ["bevel", "bridge"]:
				editor.modal_segments(1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
				accept_event()
				return
			if e.pressed:
				var f := 0.88 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.88
				if kind == "persp":
					dist = clamp(dist * f, 0.3, 200.0)
				else:
					# Zoom toward the mouse in ortho views.
					var before := plane_point(e.position, target)
					ortho_size = clamp(ortho_size * f, 0.2, 400.0)
					update_camera()
					var after := plane_point(e.position, target)
					target += before - after
				update_camera()
			accept_event()
			return
		MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT:
			if e.pressed:
				if editor.xf.size() > 0 and e.button_index == MOUSE_BUTTON_RIGHT:
					editor.cancel_transform()
					accept_event()
					return
				if kind == "persp" and not e.shift_pressed:
					_cam_drag = "orbit"
				else:
					_cam_drag = "pan"
				_rmb_press = e.position
				_rmb_moved = 0.0
			else:
				# A right-click without dragging opens the view menu (Model mode).
				if e.button_index == MOUSE_BUTTON_RIGHT and _cam_drag != "" and _rmb_moved < 4.0 and editor.ui_mode == "model":
					editor.show_context_menu(get_screen_position() + e.position)
				_cam_drag = ""
			accept_event()
			return
		MOUSE_BUTTON_LEFT:
			_left_button(e)
			accept_event()


func _left_button(e: InputEventMouseButton) -> void:
	if e.pressed and kind != "persp" and editor.xf.is_empty() and _label_rect.has_point(e.position):
		toggle_flip()
		_lmb = ""
		return
	if e.pressed:
		if editor.xf.size() > 0:
			editor.confirm_transform()
			_lmb = ""
			return
		if e.alt_pressed:
			_cam_drag = "orbit" if kind == "persp" else "pan"
			_lmb = "altcam"
			return
		_press_pos = e.position
		# Paint › "Paint on the model" off: a click on the model only picks the face (paint goes on the sheet).
		var t: String = editor.tool
		if editor.ui_mode == "paint" and not editor.paint_on_model and t in ["texture", "bucket", "color"]:
			t = "select"
		match t:
			"color":
				_lmb = "color"
				editor.begin_stroke()
				editor.paint_face_color(self, e.position)
			"texture":
				_lmb = "texture"
				editor.begin_stroke()
				_last_uv = editor.paint_texture_3d(self, e.position, null)
			"bucket":
				editor.begin_stroke()
				editor.bucket_3d(self, e.position)
				editor.end_stroke()
			"pick":
				editor.pick_3d(self, e.position)
			"surface":
				# Click = pick the face (Shift adds), drag = move the falloff origin.
				_lmb = "origin_pending"
				_press_key = editor.pick(self, e.position)
			_:
				var key = editor.pick(self, e.position)
				_press_key = key
				if key == null:
					_lmb = "marquee"
				else:
					if e.shift_pressed:
						editor.toggle_select(key)
						_lmb = "pending" if editor.sel.has(key) else ""
					else:
						if not editor.sel.has(key):
							editor.set_selection([key])
						_lmb = "pending"
	else:
		match _lmb:
			"altcam":
				_cam_drag = ""
			"origin_pending":
				if _press_key != null:
					if e.shift_pressed:
						editor.toggle_select(_press_key)
					else:
						editor.set_selection([_press_key])
				elif not e.shift_pressed:
					editor.set_selection([])
			"pending":
				if not e.shift_pressed and _press_key != null:
					editor.set_selection([_press_key])
			"move":
				editor.confirm_transform()
			"marquee":
				var r := Rect2(_press_pos, e.position - _press_pos).abs()
				if r.size.length() < 3.0:
					if not e.shift_pressed:
						editor.set_selection([])
				else:
					editor.box_select(self, r, e.shift_pressed)
			"color", "texture":
				editor.end_stroke()
		_lmb = ""
		_press_key = null
		_last_uv = null
		overlay.queue_redraw()


func _mouse_motion(e: InputEventMouseMotion) -> void:
	mouse_pos = e.position
	editor.hover_panel = self
	var over := kind != "persp" and _label_rect.has_point(e.position)
	if over != _over_label:
		_over_label = over
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if over else Control.CURSOR_ARROW
		var tip := ""
		if over:
			tip = ("Click to flip back to the %s" % KIND_NAMES[kind].to_lower()) if flipped else ("Click to see the %s" % FLIP_NAMES[kind].to_lower())
		tooltip_text = tip
		overlay.queue_redraw()
	if _cam_drag != "":
		_rmb_moved += e.relative.length()
		if _rmb_moved < 4.0 and _lmb != "altcam":
			return
	if _cam_drag == "orbit":
		yaw -= e.relative.x * 0.008
		pitch = clamp(pitch - e.relative.y * 0.008, -1.55, 1.55)
		update_camera()
		return
	if _cam_drag == "pan":
		var upp := units_per_pixel()
		var b := cam.global_transform.basis
		target += (-b.x * e.relative.x + b.y * e.relative.y) * upp
		update_camera()
		return
	if editor.xf.size() > 0:
		editor.update_transform(self, e.position)
		return
	match _lmb:
		"origin_pending":
			if e.position.distance_to(_press_pos) > 4.0:
				_lmb = "origin"
				editor.origin_drag_begin()
				editor.move_origin(self, e.position)
		"origin":
			editor.move_origin(self, e.position)
		"pending":
			if e.position.distance_to(_press_pos) > 4.0 and editor.ui_mode == "model":
				_lmb = "move"
				editor.begin_transform(self, "move", _press_pos)
				editor.update_transform(self, e.position)
		"color":
			editor.paint_face_color(self, e.position)
		"texture":
			_last_uv = editor.paint_texture_3d(self, e.position, _last_uv)
		"marquee":
			overlay.queue_redraw()
		_:
			if editor.tool == "surface":
				editor.surface_hover(self, e.position)
				overlay.queue_redraw()
			elif editor.tool in ["texture", "bucket", "pick", "color"]:
				overlay.queue_redraw()


# ---------------------------------------------------------------- overlay

func _draw_overlay() -> void:
	var o := overlay
	var ed = editor
	var dark := Color(0.93, 0.91, 0.96, 0.55) if kind != "persp" else Color(0.93, 0.91, 0.96, 0.22)
	var accent := Color("ff9f1c")
	var hi := Color("ffd23f")        # selection colour: bright yellow with a dark casing
	var ink := Color(0.08, 0.06, 0.1)
	var mode: int = ed.sel_mode
	for oi in ed.doc.objects.size():
		var ob = ed.doc.objects[oi]
		var pts := []
		for i in ob.verts.size():
			pts.append(project(ob.world_vert(i)))
		var obj_sel: bool = mode == ed.M_OBJ and ed.sel.has(Vector3i(oi, -1, -1))
		# Selected faces: translucent fill.
		if mode == ed.M_FACE:
			for fi in ob.faces.size():
				if not ed.sel.has(Vector3i(oi, fi, -1)):
					continue
				var poly := PackedVector2Array()
				var ok := true
				for vi in ob.faces[fi].v:
					if pts[vi] == null:
						ok = false
						break
					poly.append(pts[vi])
				if ok and Geometry2D.triangulate_polygon(poly).size() > 0:
					o.draw_colored_polygon(poly, Color(hi, 0.55))
				elif ok:
					poly.reverse()
					if Geometry2D.triangulate_polygon(poly).size() > 0:
						o.draw_colored_polygon(poly, Color(hi, 0.55))
				if ok:
					var cen := Vector2.ZERO
					for q in poly:
						cen += q
					cen = (cen / poly.size()).round()
					o.draw_rect(Rect2(cen - Vector2(4, 4), Vector2(8, 8)), ink)
					o.draw_rect(Rect2(cen - Vector2(2, 2), Vector2(4, 4)), hi)
		# Edges.
		var ecol := accent if obj_sel else dark
		var ew := 2.0 if obj_sel else 1.0
		var sel_edges := {}
		if mode == ed.M_FACE:
			for fi in ob.faces.size():
				if ed.sel.has(Vector3i(oi, fi, -1)):
					var f = ob.faces[fi]
					var c: int = f.v.size()
					for k in c:
						var a: int = f.v[k]
						var b: int = f.v[(k + 1) % c]
						sel_edges[Vector2i(min(a, b), max(a, b))] = true
		for e in ob.edges():
			var pa = pts[e.x]
			var pb = pts[e.y]
			if pa == null or pb == null:
				continue
			if (mode == ed.M_EDGE and ed.sel.has(Vector3i(oi, e.x, e.y))) or sel_edges.has(e):
				o.draw_line(pa, pb, ink, 7.0, false)
				o.draw_line(pa, pb, hi, 4.0, false)
			elif mode == ed.M_EDGE:
				o.draw_line(pa, pb, Color(dark, 0.8), 2.0, false)
			else:
				o.draw_line(pa, pb, ecol, ew, false)
		# Vertices.
		if mode == ed.M_VERT:
			for i in pts.size():
				if pts[i] == null:
					continue
				var vp: Vector2 = pts[i].round()
				if ed.sel.has(Vector3i(oi, i, -1)):
					o.draw_rect(Rect2(vp - Vector2(8, 8), Vector2(16, 16)), ink)
					o.draw_rect(Rect2(vp - Vector2(6, 6), Vector2(12, 12)), hi)
					o.draw_rect(Rect2(vp - Vector2(2, 2), Vector2(4, 4)), ink)
				else:
					o.draw_rect(Rect2(vp - Vector2(3, 3), Vector2(6, 6)), ink)
					o.draw_rect(Rect2(vp - Vector2(2, 2), Vector2(4, 4)), Color(0.93, 0.91, 0.96, 0.95))
		elif mode == ed.M_EDGE:
			for i in pts.size():
				if pts[i] != null:
					o.draw_rect(Rect2(pts[i].round() - Vector2(2, 2), Vector2(4, 4)), dark)
	if ed.ui_mode == "surface":
		_draw_origin(o)
	# Marquee.
	if _lmb == "marquee":
		var r := Rect2(_press_pos, mouse_pos - _press_pos).abs()
		o.draw_rect(r, Color(1.0, 0.81, 0.29, 0.15))
		o.draw_rect(r, Color(0.93, 0.91, 0.96), false, 2.0)
	# Brush preview.
	if hovered and ed.tool in ["texture", "bucket", "pick", "color"] and (ed.paint_on_model or ed.tool == "pick"):
		var mp := mouse_pos.round()
		o.draw_rect(Rect2(mp - Vector2(5, 5), Vector2(10, 10)), Color(0.17, 0.13, 0.2), false, 2.0)
		o.draw_rect(Rect2(mp - Vector2(3, 3), Vector2(6, 6)), ed.cur_color)
	# Label: a small pill. On the flat views it is a button that flips to the opposite side.
	var font := get_theme_default_font()
	var k := UiTheme.ui_scale
	var fs := int(round(12 * k))
	var txt := view_name().to_upper() + ("  ⇄" if kind != "persp" else "")
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_label_rect = Rect2(Vector2(8, 8) * k, Vector2(tw + 20 * k, fs + 10 * k))
	var over := kind != "persp" and _label_rect.has_point(mouse_pos) and hovered
	var pill_col := Color(UiTheme.PURPLE, 0.45) if flipped else Color(UiTheme.BLACK, 0.7)
	if over:
		pill_col = UiTheme.GREY_MID
	o.draw_style_box(UiTheme.bubble(pill_col, 999, UiTheme.GREEN if over else Color(0, 0, 0, 0), 2, 0.0), _label_rect)
	var label_col := UiTheme.TEXT if (hovered or flipped or over) else UiTheme.GREY_LIGHT
	o.draw_string(font, _label_rect.position + Vector2(10 * k, 5 * k + fs * 0.82), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)
	if kind == "persp":
		_draw_axis_gizmo(o)
	if hovered and ed.maximized != self:
		var frame := UiTheme.bubble(Color(0, 0, 0, 0), 4, UiTheme.GREEN if ed.ui_mode == "model" else UiTheme.PURPLE, 2, 0.0)
		o.draw_style_box(frame, Rect2(Vector2(1, 1), size - Vector2(2, 2)))


func _draw_origin(o: Control) -> void:
	var ed = editor
	var p = project(ed.surf_origin)
	if p == null:
		return
	var ink := Color(0.17, 0.13, 0.2)
	var hi := Color("ffcf4a")
	# Radius ring: project a point one radius away along the camera's right axis.
	var q = project(ed.surf_origin + cam.global_transform.basis.x * ed.falloff_radius)
	if q != null:
		var r: float = p.distance_to(q)
		o.draw_arc(p, r, 0, TAU, 64, ink, 3.0)
		o.draw_arc(p, r, 0, TAU, 64, hi, 1.0)
	p = p.round()
	o.draw_line(p - Vector2(14, 0), p + Vector2(14, 0), ink, 4.0)
	o.draw_line(p - Vector2(0, 14), p + Vector2(0, 14), ink, 4.0)
	o.draw_line(p - Vector2(12, 0), p + Vector2(12, 0), hi, 2.0)
	o.draw_line(p - Vector2(0, 12), p + Vector2(0, 12), hi, 2.0)
	o.draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), ink)
	o.draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), hi)
	if hovered and ed.surf_hover >= 0:
		var font := get_theme_default_font()
		var txt := str(ed.surf_hover)
		var at := (mouse_pos + Vector2(14, -10)).round()
		o.draw_rect(Rect2(at - Vector2(4, 18), Vector2(txt.length() * 12 + 8, 24)), ink)
		o.draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, hi)


func _draw_axis_gizmo(o: Control) -> void:
	var c := Vector2(size.x - 40, size.y - 40)
	var b := cam.global_transform.basis
	var axes := [[Vector3.RIGHT, Color(0.9, 0.3, 0.3), "X"], [Vector3.UP, Color(0.35, 0.8, 0.35), "Y"], [Vector3.BACK, Color(0.35, 0.55, 0.95), "Z"]]
	var font := get_theme_default_font()
	for a in axes:
		var v: Vector3 = a[0]
		var d := Vector2(v.dot(b.x), -v.dot(b.y)) * 26.0
		o.draw_line(c, c + d, a[1], 2.0, false)
		o.draw_string(font, (c + d * 1.3 - Vector2(5, -7)).round(), a[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, a[1])
