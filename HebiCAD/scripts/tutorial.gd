extends Control
## Interactive tutorial: the Godot plush mascot (a real rigged 3D model in its own little
## viewport) guides you through building a chunky WebFishing-style cat. Each step watches the
## real model to see when you've done it, and "SHOW ME" builds that step for you.

const Ops = preload("res://scripts/ops.gd")
const PLUSH_GLB := "res://assets/godot_plush.glb"
const PLUSH_TEX := "res://assets/godot_plush_face.png"

const ORANGE := Color("d9774a")
const CREAM := Color("fff1c1")
const PINK := Color("f0b3d6")
const EYE := Color("1b1f2b")

var editor
var active := false
var step := 0
var steps := []

var panel: PanelContainer
var vp: SubViewport
var anim: AnimationPlayer
var plush: Node3D
var title_label: Label
var text_label: Label
var count_label: Label
var done_label: Label
var show_btn: Button
var next_btn: Button
var back_btn: Button
var _typed := 0.0
var _celebrated := {}
var _timer: Timer


func setup(ed) -> void:
	editor = ed
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_define_steps()
	_build_ui()
	_build_mascot()
	_timer = Timer.new()
	_timer.wait_time = 0.35
	_timer.timeout.connect(_poll)
	add_child(_timer)
	visible = false


func start() -> void:
	# Clear the untouched starter cube so it does not hide the cat.
	var os: Array = editor.doc.objects
	if os.size() == 1 and os[0].name == "Cube" and os[0].faces.size() == 6 and not editor.doc.dirty and os[0].xform.origin.is_equal_approx(Vector3(0, 0.5, 0)):
		os.clear()
		editor.set_selection([])
		editor.refresh(true)
	active = true
	visible = true
	step = 0
	_celebrated.clear()
	_timer.start()
	_show_step()


func stop() -> void:
	active = false
	visible = false
	_timer.stop()


func toggle() -> void:
	if active:
		stop()
	else:
		start()


# ---------------------------------------------------------------- the lesson

func _define_steps() -> void:
	steps = [
		{"title": "HELLO!", "anim": "wave",
		 "text": "HI! I'M THE GODOT PLUSH. TOGETHER WE'LL BUILD A CHUNKY LOW-POLY CAT LIKE THE ONES IN WEBFISHING: A BIG BLOCKY HEAD, STUBBY LEGS, POINTY EARS AND A SIMPLE FACE DRAWN IN PIXELS.\n\nEVERY STEP HAS A 'SHOW ME' BUTTON IF YOU GET STUCK. READY?"},
		{"title": "1. THE BODY", "do": "_do_body", "check": "_chk_body",
		 "text": "A LOAF-SHAPED BODY FIRST! ADD A CUBE WITH THE YELLOW + BUTTON (OR RIGHT-CLICK > ADD SHAPE).\n\nPRESS 4 FOR OBJECT MODE, THEN T (SCALE), Z (LOCK TO LENGTH) AND DRAG TO STRETCH IT. WEBFISHING CATS ARE CHUNKY: LONGER THAN THEY ARE WIDE."},
		{"title": "2. THE HEAD", "do": "_do_head", "check": "_chk_head",
		 "text": "NOW A BIG HEAD! ADD ANOTHER CUBE AND MOVE IT IN FRONT OF AND ABOVE THE BODY.\n\nDRAG IT, OR TAP W A S D / THE ARROW KEYS (ONE GRID STEP EACH) AND PAGEUP / PAGEDOWN FOR DEPTH. BIG HEADS MAKE CATS CUTE!"},
		{"title": "3. POINTY EARS", "do": "_do_ears", "check": "_chk_ears",
		 "text": "ADD A PYRAMID FOR AN EAR, SHRINK IT WITH T AND SIT IT ON TOP OF THE HEAD.\n\nTHEN PRESS CTRL+D TO COPY IT FOR THE OTHER EAR AND NUDGE THE COPY ACROSS WITH A / D."},
		{"title": "4. STUBBY LEGS", "do": "_do_legs", "check": "_chk_legs",
		 "text": "FOUR SHORT LEGS. ADD A CUBE, SCALE IT SMALL, PUT IT UNDER A CORNER OF THE BODY, THEN CTRL+D AND NUDGE THREE COPIES INTO THE OTHER CORNERS.\n\nTIP: HOLD CTRL WHILE DRAGGING TO FLIP GRID SNAP."},
		{"title": "5. A TAIL", "do": "_do_tail", "check": "_chk_tail",
		 "text": "ADD A SMALL CUBE AT THE BACK. PRESS 3 (FACE MODE), CLICK ITS TOP FACE AND PRESS CTRL+E TO EXTRUDE: MOVE THE MOUSE UP AND CLICK.\n\nEXTRUDE A SECOND TIME FOR A LONG, SWISHY TAIL."},
		{"title": "6. FLAT COLOURS", "do": "_do_colour", "check": "_chk_colour",
		 "text": "WEBFISHING CATS USE FEW, FLAT COLOURS. IN PAINT MODE (TAB) PICK A COLOUR IN THE PALETTE, THEN BACK IN MODEL MODE SELECT A PART IN OBJECT MODE (4) AND PRESS C.\n\nTRY ORANGE FOR BODY AND HEAD, CREAM FOR PAWS AND PINK FOR EARS."},
		{"title": "7. ONE CAT", "do": "_do_combine", "check": "_chk_combine",
		 "text": "TEN BLOCKS ARE NOT A CAT YET! PRESS 4, THEN CTRL+A TO SELECT EVERYTHING AND CTRL+J TO COMBINE IT ALL INTO A SINGLE MESH.\n\nOPTIONAL: CTRL+B BEVELS (SOFTENS) EDGES."},
		{"title": "8. THE FACE", "do": "_do_face", "check": "_chk_face",
		 "text": "THE BEST PART! GO TO PAINT MODE, PRESS 3 AND CLICK THE FRONT OF THE HEAD, THEN PRESS U TO UNWRAP IT ONTO THE TEXTURE.\n\nGRAB THE PENCIL (B), PICK BLACK AND DRAW TWO EYES. ADD A PINK NOSE AND A LITTLE W MOUTH. SINGLE PIXELS ARE PERFECT!"},
		{"title": "9. SAVE IT", "do": "_do_save", "check": "_chk_save",
		 "text": "PRESS CTRL+S AND SAVE AS .GLB. BLENDER AND GODOT BOTH OPEN IT STRAIGHT AWAY.\n\n(USING 'SHOW ME' SAVES IT TO THE SAMPLES FOLDER AS MY_CAT.GLB.)"},
		{"title": "MEOW! YOU DID IT", "anim": "wave",
		 "text": "YOU MADE A CAT! WANT TO GO FURTHER? TRY SURFACE MODE FOR A SHINY NOSE, NODES MODE FOR TABBY STRIPES (BAKE THEM ONTO THE BODY) OR BRIDGE A SECOND TAIL.\n\nTHANKS FOR PLAYING WITH ME!"},
	]


# ---------------------------------------------------------------- checks

func _objs() -> Array:
	return editor.doc.objects


## Once everything is combined into one mesh the earlier "parts" steps count as done.
func _combined() -> bool:
	return _objs().size() == 1 and _objs()[0].faces.size() >= 40


func _chk_body() -> bool:
	if _combined():
		return true
	for o in _objs():
		var s: Vector3 = o.aabb_world().size
		if s.z >= s.x * 1.25 and s.z > 0.8:
			return true
	return false


func _chk_head() -> bool:
	if _combined():
		return true
	if _objs().size() < 2:
		return false
	for o in _objs():
		if o.center_world().y > 1.0:
			return true
	return false


func _chk_ears() -> bool:
	return _combined() or _objs().size() >= 4


func _chk_legs() -> bool:
	return _combined() or _objs().size() >= 8


func _chk_tail() -> bool:
	if _combined():
		return true
	if _objs().size() < 9:
		return false
	for o in _objs():
		if o.faces.size() >= 10 and o.faces.size() < 60:
			return true
	return _objs().size() == 1 and _objs()[0].faces.size() > 40


func _chk_colour() -> bool:
	var cols := {}
	for o in _objs():
		for f in o.faces:
			cols[f.c.to_html(false)] = true
	return cols.size() >= 2


func _chk_combine() -> bool:
	return _combined()


func _chk_face() -> bool:
	for o in _objs():
		for f in o.faces:
			if f.t:
				return true
	return false


func _chk_save() -> bool:
	return editor.doc.file_path != "" and editor.doc.file_path.get_extension().to_lower() in editor.doc.SAVE_FORMATS


# ---------------------------------------------------------------- "show me" actions

func _part(kind: String, pname: String, pos: Vector3, scale: Vector3, color: Color):
	var o = Ops.make_primitive(kind, color)
	o.name = pname
	for i in o.verts.size():
		o.verts[i] = o.verts[i] * scale
	o.xform = Transform3D(Basis.IDENTITY, pos)
	editor._add_object(o)
	return o


func _do_body() -> void:
	_part("Cube", "Body", Vector3(0, 0.7, 0), Vector3(0.9, 0.8, 1.4), ORANGE)


func _do_head() -> void:
	_part("Cube", "Head", Vector3(0, 1.25, 0.85), Vector3(1.0, 0.85, 0.85), ORANGE)


func _do_ears() -> void:
	_part("Pyramid", "Ear L", Vector3(-0.3, 1.85, 0.85), Vector3(0.3, 0.35, 0.3), ORANGE)
	_part("Pyramid", "Ear R", Vector3(0.3, 1.85, 0.85), Vector3(0.3, 0.35, 0.3), ORANGE)


func _do_legs() -> void:
	var i := 1
	for x in [-0.3, 0.3]:
		for z in [0.5, -0.5]:
			_part("Cube", "Leg %d" % i, Vector3(x, 0.2, z), Vector3(0.28, 0.4, 0.28), ORANGE)
			i += 1


func _do_tail() -> void:
	var o = _part("Cube", "Tail", Vector3(0, 0.95, -0.75), Vector3(0.2, 0.2, 0.2), ORANGE)
	var up := Vector3.UP
	for rise in [Vector3(0, 0.45, 0), Vector3(0, 0.4, -0.12)]:
		var top := -1
		for fi in o.faces.size():
			if o.face_normal_local(fi).dot(up) > 0.99 and (top < 0 or o.face_center_local(fi).y > o.face_center_local(top).y):
				top = fi
		var nv: Array = Ops.extrude_faces(o, [top])
		for vi in nv:
			o.verts[vi] += rise


func _do_colour() -> void:
	for o in _objs():
		var c: Vector3 = o.center_world()
		var size: Vector3 = o.aabb_world().size
		var col: Color = ORANGE
		if c.y < 0.45 and size.y < 0.6:
			col = CREAM                      # paws
		elif c.y > 1.7 and size.y < 0.5:
			col = PINK                       # ears
		for f in o.faces:
			f.c = col
		if c.z < -0.5 and size.y > 0.5:      # tail tip
			for fi in o.faces.size():
				if o.face_normal_local(fi).dot(Vector3.UP) > 0.99 and o.face_center_world(fi).y > 1.3:
					o.faces[fi].c = CREAM


func _do_combine() -> void:
	editor.set_sel_mode(editor.M_OBJ)
	editor.select_all()
	editor.combine_objects()


func _do_face() -> void:
	var best_o := -1
	var best_f := -1
	var best_z := -INF
	for oi in _objs().size():
		var o = _objs()[oi]
		for fi in o.faces.size():
			if o.face_normal_world(fi).z > 0.99:
				var c: Vector3 = o.face_center_world(fi)
				if c.y > 1.0 and c.y < 1.7 and c.z > best_z:
					best_z = c.z
					best_o = oi
					best_f = fi
	if best_o < 0:
		return
	editor.set_sel_mode(editor.M_FACE)
	editor.set_selection([Vector3i(best_o, best_f, -1)])
	editor.unwrap_selected()
	var f = _objs()[best_o].faces[best_f]
	var img: Image = editor.doc.texture
	var sz := Vector2(img.get_size())
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for uv in f.uv:
		mn = mn.min(uv * sz)
		mx = mx.max(uv * sz)
	var x0 := int(round(mn.x))
	var y0 := int(round(mn.y))
	var w := int(round(mx.x - mn.x))
	var h := int(round(mx.y - mn.y))
	var px := func(x: int, y: int, c: Color) -> void:
		if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
			img.set_pixel(x, y, c)
	# Eyes: 2 x 3 black with a white highlight.
	var ey: int = y0 + int(round(h * 0.3))
	for ex in [x0 + int(round(w * 0.2)), x0 + int(round(w * 0.7))]:
		for dy in 3:
			for dx in 2:
				px.call(ex + dx, ey + dy, EYE)
		px.call(ex, ey, Color.WHITE)
	# Nose and a little "w" mouth.
	var nx: int = x0 + w / 2 - 1
	var ny: int = y0 + int(round(h * 0.58))
	for p in [Vector2i(0, 0), Vector2i(1, 0)]:
		px.call(nx + p.x, ny + p.y, PINK)
	for p in [Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 2), Vector2i(-2, 2), Vector2i(-3, 1), Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 1)]:
		px.call(nx + p.x, ny + p.y, Color("5c2a1e"))
	editor._sync_texture()
	editor.refresh(true)


func _do_save() -> void:
	editor.save_file(ProjectSettings.globalize_path("res://samples/my_cat.glb"))


## Runs this step's action, first building any earlier step that isn't done yet.
func show_me() -> void:
	var cur: Dictionary = steps[step]
	if not cur.has("do"):
		return
	editor.doc.push_undo()
	for j in range(1, step):
		if steps[j].has("check") and not call(steps[j].check):
			call(steps[j].do)
	call(cur.do)
	editor.set_selection([])
	editor.refresh(true)
	editor.frame_all()
	_poll()


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	panel = PanelContainer.new()
	var psb := UiTheme.bubble(UiTheme.GREY_DARK, 18, UiTheme.GREEN, 2, 12.0)
	panel.position = Vector2(56, 0)
	add_child(panel)
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 4)
	root.add_child(left)
	var cont := SubViewportContainer.new()
	cont.custom_minimum_size = Vector2(150, 150)
	cont.stretch = true
	left.add_child(cont)
	vp = SubViewport.new()
	vp.size = Vector2i(150, 150)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	cont.add_child(vp)
	count_label = Label.new()
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count_label.add_theme_color_override("font_color", UiTheme.PURPLE.lightened(0.3))
	left.add_child(count_label)

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	root.add_child(right)
	var head := HBoxContainer.new()
	right.add_child(head)
	title_label = Label.new()
	title_label.add_theme_color_override("font_color", UiTheme.GREEN)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_label)
	var close := Button.new()
	close.icon = UiIcons.texture("close", 16, UiTheme.TEXT)
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = "Close the tutorial (F2 reopens it)"
	close.pressed.connect(stop)
	head.add_child(close)
	var bubble := PanelContainer.new()
	bubble.add_theme_stylebox_override("panel", UiTheme.bubble(UiTheme.BLACK, 14, Color(0, 0, 0, 0), 0, 10.0))
	right.add_child(bubble)
	text_label = Label.new()
	text_label.custom_minimum_size = Vector2(340, 150)
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bubble.add_child(text_label)
	done_label = Label.new()
	done_label.add_theme_color_override("font_color", UiTheme.GREEN)
	right.add_child(done_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	right.add_child(row)
	back_btn = Button.new()
	back_btn.text = "Back"
	back_btn.tooltip_text = "The previous step"
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.pressed.connect(func(): _go(-1))
	row.add_child(back_btn)
	show_btn = Button.new()
	show_btn.text = "Show me"
	show_btn.focus_mode = Control.FOCUS_NONE
	show_btn.tooltip_text = "Builds this step for you (one undo step)"
	show_btn.pressed.connect(show_me)
	row.add_child(show_btn)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	next_btn = Button.new()
	next_btn.text = "Next"
	next_btn.tooltip_text = "The next step"
	next_btn.focus_mode = Control.FOCUS_NONE
	next_btn.pressed.connect(func(): _go(1))
	row.add_child(next_btn)
	panel.resized.connect(_place)
	_place.call_deferred()
	get_viewport().size_changed.connect(_place)
	if editor.view_area != null:
		editor.view_area.resized.connect(_place)


func _place() -> void:
	if panel == null:
		return
	# Bottom-left corner of the views, above the bottom panel.
	var r: Rect2 = editor.view_area.get_global_rect() if editor.view_area != null else get_viewport_rect()
	panel.position = Vector2(r.position.x + 14.0, maxf(r.position.y + 10.0, r.end.y - panel.size.y - 14.0))


func _build_mascot() -> void:
	# Loaded as the project's own imported resources, so it also works in the published .exe
	# (where the raw .glb / .png aren't loose files on disk).
	var packed := load(PLUSH_GLB) as PackedScene
	if packed == null:
		return
	plush = packed.instantiate()
	vp.add_child(plush)
	var tex := load(PLUSH_TEX) as Texture2D
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.9
	if tex != null:
		mat.albedo_texture = tex
	var mi = plush.find_child("GodotPlushMesh", true, false)
	if mi is MeshInstance3D:
		mi.material_override = mat
	anim = plush.find_child("AnimationPlayer", true, false)
	if anim:
		for a in anim.get_animation_list():
			anim.get_animation(a).loop_mode = Animation.LOOP_NONE
		anim.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
		anim.animation_finished.connect(_on_anim_done)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.position = Vector3(0, 0.85, 4.4)
	vp.add_child(cam)
	cam.look_at(Vector3(0, 0.78, 0))
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-35), deg_to_rad(25), 0)
	vp.add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	_play("idle")


func _play(name: String) -> void:
	if anim and anim.has_animation(name):
		anim.play(name)


func _on_anim_done(_n: StringName) -> void:
	_play("idle")


# ---------------------------------------------------------------- flow

func _go(d: int) -> void:
	if step + d >= steps.size():
		stop()
		return
	step = clampi(step + d, 0, steps.size() - 1)
	_show_step()


func _show_step() -> void:
	var s: Dictionary = steps[step]
	title_label.text = s.title
	text_label.text = s.text
	text_label.visible_characters = 0
	_typed = 0.0
	count_label.text = "Step %d / %d" % [step, steps.size() - 2] if step > 0 and step < steps.size() - 1 else "Godot"
	back_btn.disabled = step == 0
	show_btn.visible = s.has("do")
	next_btn.text = "Finish" if step == steps.size() - 1 else ("Let's go" if step == 0 else "Next")
	_play(s.get("anim", "idle") if s.has("anim") else "tilt_r")
	_poll()
	_place.call_deferred()


func _poll() -> void:
	var s: Dictionary = steps[step]
	var ok: bool = s.has("check") and call(s.check)
	done_label.text = "Step done - nice one!" if ok else ""
	if ok and not _celebrated.has(step):
		_celebrated[step] = true
		_play("wave" if step % 3 == 0 else "up")


func _process(delta: float) -> void:
	if not active or text_label == null:
		return
	if text_label.visible_characters >= 0 and text_label.visible_characters < text_label.text.length():
		_typed += delta * 110.0
		text_label.visible_characters = int(_typed)
