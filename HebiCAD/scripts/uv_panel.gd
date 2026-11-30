extends Control
## Texture view: paint pixels / flood-fill / pick colours and edit the UVs of the selected faces.
## Behaviour follows the editor's current Paint tool.

const INK := Color("ece8f4")   # line colour (light on the dark UI)
const ACCENT := Color("ffcf4a") # the selection yellow, as in the 3D views

var editor
var mode := "paint"        # kept for compatibility: "paint" | "uv" (mirrors editor.tool)
var zoom := 1.0            # screen pixels per texel
var offset := Vector2.ZERO # screen position of texel (0,0)
var user_view := false
var mouse_pos := Vector2.ZERO
var hovered := false

var _drag := ""            # "", "paint", "uv", "pan"
var _drag_items := []      # [[obj, face_index, corner], ...]
var _last_uv = null
var _moved := false
var _uv_accum := Vector2.ZERO


func setup(ed) -> void:
	editor = ed
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	resized.connect(_on_resized)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))


func _on_resized() -> void:
	if not user_view:
		fit()


func _on_hover(h: bool) -> void:
	hovered = h
	queue_redraw()


func tex_size() -> Vector2:
	return Vector2(editor.doc.texture.get_size())


func fit() -> void:
	var ts := tex_size()
	var avail := size - Vector2(16, 16)
	zoom = max(0.05, min(avail.x / ts.x, avail.y / ts.y))
	if editor.doc.tex_pixel and zoom >= 1.0:
		zoom = floor(zoom)          # whole screen pixels per texel keeps pixel art crisp
	offset = ((size - ts * zoom) * 0.5).floor()
	user_view = false
	queue_redraw()


func uv_to_screen(uv: Vector2) -> Vector2:
	return offset + uv * tex_size() * zoom


func screen_to_uv(p: Vector2) -> Vector2:
	return (p - offset) / (tex_size() * zoom)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var e: InputEventMouseButton = event
		mouse_pos = e.position
		if e.pressed:
			get_viewport().gui_release_focus()
		if e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and e.pressed:
			var before := screen_to_uv(e.position)
			if editor.doc.tex_pixel and zoom >= 1.0:
				if e.button_index == MOUSE_BUTTON_WHEEL_UP:
					zoom = min(64.0, max(zoom + 1.0, round(zoom * 1.3)))
				else:
					zoom = max(1.0, min(zoom - 1.0, round(zoom / 1.3)))
			else:
				zoom = clamp(zoom * (1.15 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15), 0.05, 64.0)
			offset = (e.position - before * tex_size() * zoom).floor()
			user_view = true
			queue_redraw()
		elif e.button_index in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
			_drag = "pan" if e.pressed else ""
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_press(e)
			else:
				_release()
		accept_event()
	elif event is InputEventMouseMotion:
		var e: InputEventMouseMotion = event
		mouse_pos = e.position
		match _drag:
			"pan":
				offset += e.relative
				user_view = true
			"paint":
				_last_uv = editor.paint_uv(screen_to_uv(e.position), _last_uv)
			"uv":
				_drag_uvs(e)
		queue_redraw()


func _drag_uvs(e: InputEventMouseMotion) -> void:
	var ts := tex_size()
	var duv: Vector2
	if editor.doc.tex_pixel:
		# Move in whole texels.
		_uv_accum += e.relative / zoom
		var step := _uv_accum.round()
		_uv_accum -= step
		duv = step / ts
	else:
		duv = e.relative / (ts * zoom)
	if duv == Vector2.ZERO:
		return
	for it in _drag_items:
		var f = it[0].faces[it[1]]
		var arr: PackedVector2Array = f.uv
		arr[it[2]] = arr[it[2]] + duv
		f.uv = arr
	_moved = true
	editor.refresh(true)


func _press(e: InputEventMouseButton) -> void:
	var uv := screen_to_uv(e.position)
	if e.alt_pressed or editor.tool == "pick":
		editor.pick_uv(uv)
		return
	match editor.tool:
		"bucket":
			editor.begin_stroke()
			editor.flood_fill(uv)
			editor.end_stroke()
			return
		"uv":
			_press_uv(e)
			return
	_drag = "paint"
	editor.begin_stroke()
	_last_uv = editor.paint_uv(uv, null)


func _press_uv(e: InputEventMouseButton) -> void:
	# Grab a corner (and every corner sharing its position) or whole selected faces.
	var items := []
	var best := 10.0
	var best_pos = null
	for pr in editor.uv_faces(true):
		var f = pr[0].faces[pr[1]]
		for k in f.uv.size():
			var d := uv_to_screen(f.uv[k]).distance_to(e.position)
			if d < best:
				best = d
				best_pos = f.uv[k]
	if best_pos != null:
		for pr in editor.uv_faces(true):
			var f = pr[0].faces[pr[1]]
			for k in f.uv.size():
				if f.uv[k].distance_to(best_pos) < 1e-5:
					items.append([pr[0], pr[1], k])
	else:
		var hit := false
		for pr in editor.uv_faces(true):
			var poly := PackedVector2Array()
			for uv in pr[0].faces[pr[1]].uv:
				poly.append(uv_to_screen(uv))
			if Geometry2D.is_point_in_polygon(e.position, poly):
				hit = true
				break
		if hit:
			for pr in editor.uv_faces(true):
				for k in pr[0].faces[pr[1]].uv.size():
					items.append([pr[0], pr[1], k])
	if items.size() > 0:
		editor.doc.push_undo()
		_drag_items = items
		_drag = "uv"
		_moved = false
		_uv_accum = Vector2.ZERO
	else:
		_drag = "pan"


func _release() -> void:
	if _drag == "paint":
		editor.end_stroke()
	elif _drag == "uv":
		if not _moved:
			editor.doc.cancel_last()
		editor.refresh(true)
	_drag = ""
	_drag_items = []
	_last_uv = null
	queue_redraw()


func _draw() -> void:
	draw_style_box(UiTheme.bubble(UiTheme.BLACK, 14, Color(0, 0, 0, 0), 0, 0.0), Rect2(Vector2.ZERO, size))
	var ts := tex_size()
	var rect := Rect2(offset, ts * zoom)
	# Checkerboard so transparent pixels read.
	draw_rect(rect, Color(0.85, 0.85, 0.85))
	if editor.tex:
		draw_texture_rect(editor.tex, rect, false)
	# Pixel grid once texels are big enough to see.
	if editor.doc.tex_pixel and zoom >= 6.0:
		var gc := Color(INK, 0.12)
		var x0 := int(max(0, floor(-offset.x / zoom)))
		var x1 := int(min(ts.x, ceil((size.x - offset.x) / zoom)))
		var y0 := int(max(0, floor(-offset.y / zoom)))
		var y1 := int(min(ts.y, ceil((size.y - offset.y) / zoom)))
		for x in range(x0, x1 + 1):
			draw_line(Vector2(offset.x + x * zoom, offset.y + y0 * zoom), Vector2(offset.x + x * zoom, offset.y + y1 * zoom), gc, 1.0)
		for y in range(y0, y1 + 1):
			draw_line(Vector2(offset.x + x0 * zoom, offset.y + y * zoom), Vector2(offset.x + x1 * zoom, offset.y + y * zoom), gc, 1.0)
	draw_rect(rect.grow(2), INK, false, 2.0)
	# UV outlines: faint for other textured faces of involved objects, bright for the selection.
	for pr in editor.uv_faces(false):
		var f = pr[0].faces[pr[1]]
		var poly := PackedVector2Array()
		for uv in f.uv:
			poly.append(uv_to_screen(uv).round())
		if poly.size() < 3:
			continue
		var closed := poly.duplicate()
		closed.append(poly[0])
		if pr[2]:
			draw_polyline(closed, INK, 3.0)
			draw_polyline(closed, ACCENT, 1.0)
			if editor.tool == "uv":
				for p in poly:
					draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), INK)
					draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), ACCENT)
		else:
			# Every other face's own area: a dotted outline, as in picoCAD.
			for i in poly.size():
				draw_dashed_line(poly[i], poly[(i + 1) % poly.size()], Color(INK, 0.55), 1.5, 4.0)
	# Brush cursor: the exact texels the pencil will cover.
	if hovered and editor.tool in ["texture", "bucket", "pick"]:
		if editor.doc.tex_pixel:
			var n: float = 1.0 if editor.tool != "texture" else float(int(editor.brush_size))
			var t := (screen_to_uv(mouse_pos) * ts).floor() - Vector2(floor((n - 1.0) / 2.0), floor((n - 1.0) / 2.0))
			var r := Rect2(offset + t * zoom, Vector2(n, n) * zoom)
			draw_rect(r.grow(1), INK, false, 2.0)
			draw_rect(r.grow(-1), Color(editor.cur_color, 0.6))
		else:
			var rr: float = max(1.5, editor.brush_size * 0.5 * zoom)
			draw_arc(mouse_pos, rr, 0, TAU, 32, INK, 2.0)
	var font := get_theme_default_font()
	draw_string(font, Vector2(8, size.y - 8), "%d×%d  %d×" % [int(ts.x), int(ts.y), int(round(zoom))] if zoom >= 1.0 else "%d×%d" % [int(ts.x), int(ts.y)], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(INK, 0.55))
