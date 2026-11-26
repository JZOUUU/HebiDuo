extends Control
## Hebi Duo launcher: open HebiBuild, HebiCAD, or both side by side. Small, round and bubbly
## (green / purple / grey / black), everything drawn in code, no image assets.
##
## Layout of the duo package (this launcher lives in "<duo>/launcher/app"):
##   <duo>/runtime/HebiDuo.exe      one Godot runtime for all three
##   <duo>/HebiBuild/app            level design
##   <duo>/HebiCAD/app              modelling
##   <duo>/hebi_duo.cfg             marks the package (the apps find each other through it)
## In development it also finds the projects next to its own folder (SceneBuilder / meshcraft).

const GREEN := Color(0.45, 0.88, 0.52)
const PURPLE := Color(0.66, 0.46, 0.97)
const GREY := Color(0.24, 0.25, 0.28)
const GREY_DARK := Color(0.14, 0.145, 0.165)
const BLACK := Color(0.07, 0.07, 0.085)
const TEXT := Color(0.92, 0.94, 0.92)
const PORTS := {"HebiBuild": 47811, "HebiCAD": 47812}

var _status: Label
var _keep_open: CheckBox
var _cards := {}


func _ready() -> void:
	get_window().title = "Hebi Duo"
	var bg := ColorRect.new()
	bg.color = BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var blobs := _Blobs.new()
	blobs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	blobs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(blobs)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 26)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)
	var title := Label.new()
	title.text = "Hebi Duo"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", GREEN)
	v.add_child(title)
	var sub := Label.new()
	sub.text = "Build levels and make the models for them - side by side, one click apart."
	sub.add_theme_color_override("font_color", Color(TEXT, 0.65))
	v.add_child(sub)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(row)
	row.add_child(_card("HebiBuild", "🐍", "Level design", "Place models, build rooms,\npaint terrain, animate, export to any engine.", GREEN))
	row.add_child(_card("HebiCAD", "📐", "Modelling", "Make and edit the models,\nthen send them straight into HebiBuild.", PURPLE))
	var both := _button("◫   Open both, side by side", PURPLE, 54)
	both.pressed.connect(_open_both)
	v.add_child(both)
	var foot := HBoxContainer.new()
	v.add_child(foot)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.add_theme_color_override("font_color", Color(TEXT, 0.55))
	_status.add_theme_font_size_override("font_size", 13)
	foot.add_child(_status)
	_keep_open = CheckBox.new()
	_keep_open.text = "Keep this window open"
	_keep_open.add_theme_color_override("font_color", Color(TEXT, 0.7))
	_keep_open.focus_mode = Control.FOCUS_NONE
	foot.add_child(_keep_open)
	_refresh_status()
	var tm := Timer.new()
	tm.wait_time = 1.0
	tm.autostart = true
	tm.timeout.connect(_refresh_status)
	add_child(tm)
	# little entrance
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.25)
	_ensure_desktop_shortcut.call_deferred()


## Published build: the first time Hebi Duo runs on a PC it puts a shortcut on the Desktop (like an installer would).
func _ensure_desktop_shortcut() -> void:
	if not OS.has_feature("template") or OS.get_name() != "Windows":
		return
	var desk := OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP)
	var lnk := desk.path_join("Hebi Duo.lnk")
	if desk == "" or FileAccess.file_exists(lnk):
		return
	var exe := OS.get_executable_path().replace("/", "\\")
	var ps := "$s=(New-Object -ComObject WScript.Shell).CreateShortcut('%s'); $s.TargetPath='%s'; $s.WorkingDirectory='%s'; $s.IconLocation='%s,0'; $s.Description='Hebi Duo - HebiBuild + HebiCAD'; $s.Save()" % [
		lnk.replace("/", "\\"), exe, exe.get_base_dir(), exe]
	OS.execute("powershell.exe", PackedStringArray(["-NoProfile", "-WindowStyle", "Hidden", "-Command", ps]))
	if FileAccess.file_exists(lnk):
		_status.text = "Added Hebi Duo to your Desktop."


func _card(app: String, glyph: String, kind: String, blurb: String, col: Color) -> Control:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", _bubble(GREY_DARK, 22, col.darkened(0.35), 2))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var g := Label.new()
	g.text = glyph
	g.add_theme_font_size_override("font_size", 34)
	top.add_child(g)
	var names := VBoxContainer.new()
	top.add_child(names)
	var n := Label.new()
	n.text = app
	n.add_theme_font_size_override("font_size", 24)
	n.add_theme_color_override("font_color", col)
	names.add_child(n)
	var k := Label.new()
	k.text = kind
	k.add_theme_color_override("font_color", Color(TEXT, 0.6))
	names.add_child(k)
	var b := Label.new()
	b.text = blurb
	b.add_theme_color_override("font_color", Color(TEXT, 0.8))
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(b)
	var open := _button("Open " + app, col, 44)
	open.pressed.connect(_open.bind(app, []))
	v.add_child(open)
	var dot := Label.new()
	dot.add_theme_font_size_override("font_size", 12)
	v.add_child(dot)
	_cards[app] = dot
	# bubbly hover
	p.mouse_entered.connect(func() -> void: create_tween().tween_property(p, "scale", Vector2(1.02, 1.02), 0.12))
	p.mouse_exited.connect(func() -> void: create_tween().tween_property(p, "scale", Vector2.ONE, 0.12))
	p.resized.connect(func() -> void: p.pivot_offset = p.size * 0.5)
	return p


func _button(text: String, col: Color, h: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = h
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_color_override("font_color", BLACK)
	b.add_theme_color_override("font_hover_color", BLACK)
	b.add_theme_color_override("font_pressed_color", BLACK)
	b.add_theme_stylebox_override("normal", _bubble(col, 18))
	b.add_theme_stylebox_override("hover", _bubble(col.lightened(0.15), 18))
	b.add_theme_stylebox_override("pressed", _bubble(col.darkened(0.15), 18))
	b.button_down.connect(func() -> void:
		b.pivot_offset = b.size * 0.5
		create_tween().tween_property(b, "scale", Vector2(0.96, 0.96), 0.06))
	b.button_up.connect(func() -> void: create_tween().tween_property(b, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))
	return b


func _bubble(col: Color, r: int, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.set_corner_radius_all(r)
	s.set_content_margin_all(14)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	return s


# --- opening the apps ------------------------------------------------------------------------

func _open(app: String, extra: Array) -> void:
	if is_running(app):
		_tell(app, {"cmd": "focus"})
	else:
		var exe := exe_of(app)
		if exe != "":
			# published build: start the app's own .exe
			var a := PackedStringArray(["--"])
			a.append_array(PackedStringArray(extra))
			OS.create_process(exe, a)
		else:
			var proj := project_of(app)
			if proj == "":
				_status.text = "Can't find %s next to Hebi Duo." % app
				return
			var args := PackedStringArray(["--path", proj, "--"])
			args.append_array(PackedStringArray(extra))
			OS.create_process(OS.get_executable_path(), args)
	_done()


## Published build: "<duo>/<App>/<App>.exe".
static func exe_of(app: String) -> String:
	if not OS.has_feature("template"):
		return ""
	var duo := duo_root()
	var p := duo.path_join(app).path_join(app + ".exe")
	return p if duo != "" and FileAccess.file_exists(p) else ""


func _open_both() -> void:
	for pair in [["HebiBuild", "left"], ["HebiCAD", "right"]]:
		if is_running(pair[0]):
			_tell(pair[0], {"cmd": "dock", "side": pair[1]})
		else:
			_open(pair[0], ["--dock", pair[1]])
	_done()


func _done() -> void:
	_status.text = "Opening..."
	if not _keep_open.button_pressed:
		await get_tree().create_timer(0.6).timeout
		get_tree().quit()


## An app is running when its link port is taken.
static func is_running(app: String) -> bool:
	var probe := PacketPeerUDP.new()
	var free := probe.bind(PORTS[app], "127.0.0.1") == OK
	probe.close()
	return not free


## Sends a link message to a running app (as if from its partner, which it listens to).
static func _tell(app: String, msg: Dictionary) -> void:
	var u := PacketPeerUDP.new()
	u.set_dest_address("127.0.0.1", PORTS[app])
	msg["from"] = "HebiCAD" if app == "HebiBuild" else "HebiBuild"
	u.put_packet(JSON.stringify(msg).to_utf8_buffer())
	u.close()


static func duo_root() -> String:
	var d := OS.get_executable_path().get_base_dir() if OS.has_feature("template") else ProjectSettings.globalize_path("res://").trim_suffix("/")
	for up in 4:
		if FileAccess.file_exists(d.path_join("hebi_duo.cfg")):
			return d
		d = d.get_base_dir()
	return ""


static func project_of(app: String) -> String:
	var duo := duo_root()
	if duo != "":
		var p := duo.path_join(app).path_join("app")
		if FileAccess.file_exists(p.path_join("project.godot")):
			return p
	var parent := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	for n in (["HebiBuild", "SceneBuilder"] if app == "HebiBuild" else ["HebiCAD", "meshcraft"]):
		if FileAccess.file_exists(parent.path_join(n).path_join("project.godot")):
			return parent.path_join(n)
	return ""


func _refresh_status() -> void:
	var parts: PackedStringArray = []
	for app: String in _cards:
		var on := is_running(app)
		(_cards[app] as Label).text = "● running" if on else ""
		(_cards[app] as Label).add_theme_color_override("font_color", GREEN if on else Color(TEXT, 0.4))
		if on:
			parts.append(app)
	if _status.text != "Opening...":
		_status.text = ("Running: " + ", ".join(parts)) if not parts.is_empty() else "Tip: inside either app, ⇄ swaps to the other and ◫ puts them side by side."


## Soft drifting circles in the theme colours (drawn, no images).
class _Blobs extends Control:
	var _t := 0.0

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var s := size
		for i in 3:
			var c: Color = [Color(0.45, 0.88, 0.52), Color(0.66, 0.46, 0.97), Color(0.66, 0.46, 0.97)][i]
			c.a = 0.06
			var p := Vector2(s.x * [0.15, 0.85, 0.5][i] + sin(_t * 0.3 + i) * 20.0, s.y * [0.2, 0.3, 1.0][i] + cos(_t * 0.25 + i) * 16.0)
			for k in 4:
				draw_circle(p, minf(s.x, s.y) * 0.4 * (1.0 - k * 0.18), c)
