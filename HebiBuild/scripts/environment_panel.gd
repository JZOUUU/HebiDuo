class_name EnvironmentPanel
extends ScrollContainer
## Decorate > Environment: sky, sun, ambient light, fog and overall look for the whole scene.
## Saved with each scene (layout "environment") and included in the Godot scene export.

const DEFAULTS := {
	"sky": "procedural", "skybox": "", "sky_color": "5b6b80", "sky_energy": 1.0,
	"sun_height": 55.0, "sun_dir": 35.0, "sun_energy": 1.0, "sun_color": "ffffff",
	"ambient": "sky", "ambient_color": "8a8f99", "ambient_energy": 1.0,
	"fog": false, "fog_density": 0.01, "fog_color": "9aa3ad", "fog_height": 0.0, "fog_volumetric": false,
	"tonemap": 0, "exposure": 1.0, "ssao": true, "glow": false,
}
const TONEMAPS := ["Filmic", "ACES", "Linear"]
const SKY_SHADER := """shader_type sky;
uniform sampler2D panorama : source_color, filter_linear, repeat_enable;
uniform float vertical_span = 1.5707963;
void sky() {
	// 360 degree strip panoramas (no top / bottom): wrap around, stretch the top and bottom rows past the edges.
	float u = atan(EYEDIR.x, -EYEDIR.z) / 6.2831853 + 0.5;
	float e = asin(clamp(EYEDIR.y, -1.0, 1.0));
	float v = clamp(0.5 - e / vertical_span, 0.002, 0.998);
	COLOR = textureLod(panorama, vec2(u, v), 0.0).rgb;
}
"""

var main: Node
var s := DEFAULTS.duplicate()
var _proc_mat: Material
var _sky_mat: ShaderMaterial
var _sky_tex := {}
var _ui := {}
var _skies: ItemList
var _sky_paths: Array[String] = []
var _sky_queue: Array[int] = []
var _sky_scanned := false
var _syncing := false


func build(p_main: Node) -> void:
	main = p_main
	_proc_mat = (main.env_res as Environment).sky.sky_material
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	add_child(row)

	var g := _group(row, "Sky", 300)
	_ui.sky = _option(g, "Type", ["Procedural", "Skybox", "Colour"], func(i: int) -> void:
		s.sky = ["procedural", "skybox", "color"][i]
		if s.sky == "skybox" and s.skybox == "" and not _sky_paths.is_empty():
			s.skybox = _sky_paths[0]
		apply())
	_skies = ItemList.new()
	_skies.max_columns = 0
	_skies.same_column_width = true
	_skies.icon_mode = ItemList.ICON_MODE_TOP
	_skies.fixed_icon_size = Vector2i(96, 24)
	_skies.custom_minimum_size = Vector2(290, 62)
	_skies.focus_mode = Control.FOCUS_NONE
	_skies.tooltip_text = "Skyboxes found in your asset folders (Brutal Skyboxes)"
	_skies.item_clicked.connect(func(i: int, _at: Vector2, _b: int) -> void:
		s.sky = "skybox"
		s.skybox = _sky_paths[i]
		apply())
	g.add_child(_skies)
	_ui.sky_color = _color(g, "Colour", "sky_color")
	_ui.sky_energy = _slider(g, "Brightness", 0.0, 3.0, 0.05, "sky_energy", "%d%%", 100.0)

	g = _group(row, "Sun", 230)
	_ui.shadows = _check(g, "Sun shadows", func(_on: bool) -> void: main._toggle_view("shadows"))
	_ui.night = _check(g, "Night preview (only your lights)", func(_on: bool) -> void: main._toggle_view("night"))
	_ui.sun_height = _slider(g, "Height", 0.0, 90.0, 1.0, "sun_height", "%d°")
	_ui.sun_dir = _slider(g, "Direction", 0.0, 360.0, 1.0, "sun_dir", "%d°")
	_ui.sun_energy = _slider(g, "Strength", 0.0, 4.0, 0.05, "sun_energy", "%d%%", 100.0)
	_ui.sun_color = _color(g, "Colour", "sun_color")

	g = _group(row, "Ambient light", 220)
	_ui.ambient = _option(g, "From", ["Sky", "Colour"], func(i: int) -> void:
		s.ambient = ["sky", "color"][i]
		apply())
	_ui.ambient_color = _color(g, "Colour", "ambient_color")
	_ui.ambient_energy = _slider(g, "Strength", 0.0, 3.0, 0.05, "ambient_energy", "%d%%", 100.0)

	g = _group(row, "Fog", 230)
	_ui.fog = _check(g, "Fog", func(on: bool) -> void:
		s.fog = on
		apply())
	_ui.fog_density = _slider(g, "Density", 0.0, 0.2, 0.001, "fog_density", "%.3f")
	_ui.fog_height = _slider(g, "Height fog", 0.0, 2.0, 0.05, "fog_height", "%d%%", 100.0)
	_ui.fog_color = _color(g, "Colour", "fog_color")
	_ui.fog_volumetric = _check(g, "Volumetric (PC only)", func(on: bool) -> void:
		s.fog_volumetric = on
		apply())

	g = _group(row, "Look", 230)
	_ui.tonemap = _option(g, "Tonemap", TONEMAPS, func(i: int) -> void:
		s.tonemap = i
		apply())
	_ui.exposure = _slider(g, "Exposure", 0.2, 3.0, 0.05, "exposure", "%d%%", 100.0)
	_ui.ssao = _check(g, "Ambient occlusion (SSAO)", func(on: bool) -> void:
		s.ssao = on
		apply())
	_ui.glow = _check(g, "Glow", func(on: bool) -> void:
		s.glow = on
		apply())
	_ui.pixel = _check(g, "Pixelated textures", func(_on: bool) -> void: main._toggle_view("pixel"))
	var reset := Button.new()
	reset.text = "Reset Environment"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func() -> void:
		set_data({})
		main.flash("Environment reset to the defaults"))
	g.add_child(reset)
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_scan_skies()
			_sync_ui())
	_sync_ui()


# --- small UI helpers ------------------------------------------------------------

func _group(parent: Control, title: String, w: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = w
	v.add_theme_constant_override("separation", 4)
	parent.add_child(v)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 14)
	l.modulate = Color(1, 1, 1, 0.7)
	v.add_child(l)
	return v


func _row(parent: Control, label: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 74
	h.add_child(l)
	return h


func _slider(parent: Control, label: String, lo: float, hi: float, step: float, key: String, fmt: String, mul := 1.0) -> HSlider:
	var h := _row(parent, label)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.focus_mode = Control.FOCUS_NONE
	h.add_child(sl)
	var val := Label.new()
	val.custom_minimum_size.x = 48
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.modulate = Color(1, 1, 1, 0.6)
	h.add_child(val)
	sl.set_meta("val", val)
	sl.set_meta("fmt", fmt)
	sl.set_meta("mul", mul)
	sl.value_changed.connect(func(v: float) -> void:
		val.text = fmt % (v * mul)
		if not _syncing:
			s[key] = v
			if key == "fog_density" and v > 0.0:
				s.fog = true
			apply())
	return sl


func _check(parent: Control, label: String, cb: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = label
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(func(on: bool) -> void:
		if not _syncing:
			cb.call(on))
	parent.add_child(c)
	return c


func _option(parent: Control, label: String, items: Array, cb: Callable) -> OptionButton:
	var h := _row(parent, label)
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for it: String in items:
		o.add_item(it)
	o.item_selected.connect(func(i: int) -> void:
		if not _syncing:
			cb.call(i))
	h.add_child(o)
	return o


func _color(parent: Control, label: String, key: String) -> ColorPickerButton:
	var h := _row(parent, label)
	var c := ColorPickerButton.new()
	c.custom_minimum_size = Vector2(44, 24)
	c.edit_alpha = false
	c.focus_mode = Control.FOCUS_NONE
	c.color_changed.connect(func(col: Color) -> void:
		if not _syncing:
			s[key] = col.to_html(false)
			apply())
	h.add_child(c)
	return c


# --- skyboxes ----------------------------------------------------------------------

func _scan_skies() -> void:
	if _sky_scanned:
		return
	_sky_scanned = true
	var exts: Array[String] = ["png", "jpg", "jpeg", "webp", "hdr", "exr"]
	for r: String in main.library.roots:
		for f in Util.find_files(r, exts):
			if f.to_lower().contains("skybox"):
				_sky_paths.append(f)
	_sky_paths.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	for i in _sky_paths.size():
		_skies.add_item("")
		_skies.set_item_tooltip(i, _sky_paths[i].get_file().get_basename())
		_sky_queue.append(i)
	if _sky_paths.is_empty():
		_skies.add_item("No skyboxes found in your asset folders")
		_skies.set_item_selectable(0, false)
	_sync_ui()


## Small previews, made one per frame and cached next to the model thumbnails.
func _process(_delta: float) -> void:
	if _sky_queue.is_empty() or not is_visible_in_tree():
		return
	var i: int = _sky_queue.pop_front()
	var p := _sky_paths[i]
	var cache := Thumbnailer.cache_dir().path_join("sky_" + (p.get_file() + str(FileAccess.get_modified_time(p))).md5_text() + ".png")
	var img := Image.load_from_file(cache) if FileAccess.file_exists(cache) else null
	if img == null or img.is_empty():
		img = Image.load_from_file(p)
		if img == null or img.is_empty():
			return
		img.resize(192, 48, Image.INTERPOLATE_BILINEAR)
		img.save_png(cache)
	_skies.set_item_icon(i, ImageTexture.create_from_image(img))


func _sky_texture(path: String) -> Texture2D:
	path = main.library.resolve(path)
	if _sky_tex.has(path):
		return _sky_tex[path]
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_sky_tex[path] = t
	return t


# --- data + applying -----------------------------------------------------------------

func get_data() -> Dictionary:
	return s.duplicate()


func set_data(d: Dictionary) -> void:
	s = DEFAULTS.duplicate()
	for k in d:
		if s.has(k):
			s[k] = d[k]
	apply()
	_sync_ui()


func is_default() -> bool:
	for k in DEFAULTS:
		if str(s[k]) != str(DEFAULTS[k]):
			return false
	return true


## Puts the settings on the world (also called by View > Night Preview so both work together).
func apply() -> void:
	var env: Environment = main.env_res
	var sun: DirectionalLight3D = main.sun
	var night: bool = main.night_preview
	var mobile := TouchControls.active
	match String(s.sky):
		"skybox":
			var tex := _sky_texture(String(s.skybox)) if String(s.skybox) != "" else null
			if tex != null:
				if _sky_mat == null:
					var sh := Shader.new()
					sh.code = SKY_SHADER
					_sky_mat = ShaderMaterial.new()
					_sky_mat.shader = sh
				_sky_mat.set_shader_parameter("panorama", tex)
				# Strip panoramas (e.g. 4:1) cover less than the full sphere: span = 360° * height / width.
				_sky_mat.set_shader_parameter("vertical_span", TAU * float(tex.get_height()) / maxf(tex.get_width(), 1.0))
				env.sky.sky_material = _sky_mat
			else:
				env.sky.sky_material = _proc_mat
			env.background_mode = Environment.BG_SKY
		"color":
			env.background_mode = Environment.BG_COLOR
			env.background_color = Color.html(String(s.sky_color))
		_:
			env.sky.sky_material = _proc_mat
			env.background_mode = Environment.BG_SKY
	env.background_energy_multiplier = float(s.sky_energy) * (0.05 if night else 1.0)
	if String(s.ambient) == "color":
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color.html(String(s.ambient_color))
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_BG if String(s.sky) == "color" else Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = float(s.ambient_energy) * (0.08 if night else 1.0)
	sun.rotation_degrees = Vector3(-float(s.sun_height), float(s.sun_dir), 0.0)
	sun.light_energy = float(s.sun_energy)
	sun.light_color = Color.html(String(s.sun_color))
	sun.visible = not night
	env.fog_enabled = bool(s.fog)
	env.fog_light_color = Color.html(String(s.fog_color))
	env.fog_density = float(s.fog_density)
	env.fog_height_density = float(s.fog_height)
	env.fog_height = 0.0
	env.volumetric_fog_enabled = bool(s.fog) and bool(s.fog_volumetric) and not mobile
	if env.volumetric_fog_enabled:
		env.volumetric_fog_density = float(s.fog_density) * 2.0
		env.volumetric_fog_albedo = Color.html(String(s.fog_color))
	env.tonemap_mode = [Environment.TONE_MAPPER_FILMIC, Environment.TONE_MAPPER_ACES, Environment.TONE_MAPPER_LINEAR][clampi(int(s.tonemap), 0, 2)]
	env.tonemap_exposure = float(s.exposure)
	env.ssao_enabled = bool(s.ssao) and not mobile
	env.glow_enabled = bool(s.glow)


func _sync_ui() -> void:
	if _ui.is_empty():
		return
	_syncing = true
	(_ui.sky as OptionButton).select(["procedural", "skybox", "color"].find(String(s.sky)))
	(_ui.ambient as OptionButton).select(0 if String(s.ambient) == "sky" else 1)
	(_ui.tonemap as OptionButton).select(clampi(int(s.tonemap), 0, 2))
	for k in ["sky_energy", "sun_height", "sun_dir", "sun_energy", "ambient_energy", "fog_density", "fog_height", "exposure"]:
		var sl: HSlider = _ui[k]
		sl.value = float(s[k])
		(sl.get_meta("val") as Label).text = String(sl.get_meta("fmt")) % (float(s[k]) * float(sl.get_meta("mul")))
	for k in ["sky_color", "sun_color", "ambient_color", "fog_color"]:
		(_ui[k] as ColorPickerButton).color = Color.html(String(s[k]))
	for k in ["fog", "fog_volumetric", "ssao", "glow"]:
		(_ui[k] as CheckButton).button_pressed = bool(s[k])
	(_ui.shadows as CheckButton).button_pressed = bool(main.shadows)
	(_ui.night as CheckButton).button_pressed = bool(main.night_preview)
	(_ui.pixel as CheckButton).button_pressed = Util.pixel_filter
	(_ui.fog_volumetric as CheckButton).disabled = TouchControls.active
	var i := _sky_paths.find(String(s.skybox))
	if i >= 0 and String(s.sky) == "skybox":
		_skies.select(i)
	else:
		_skies.deselect_all()
	_syncing = false
