class_name UiTheme
extends RefCounted
## The app's look: simple, round and bubbly, in green, purple, grey and black.
## Everything is drawn with flat style boxes - no image assets.

const BLACK := Color(0.055, 0.055, 0.065)
const GREY_DARK := Color(0.12, 0.12, 0.14)
const GREY := Color(0.22, 0.22, 0.25)
const GREY_MID := Color(0.32, 0.32, 0.36)
const GREY_LIGHT := Color(0.66, 0.66, 0.71)
const TEXT := Color(0.94, 0.94, 0.96)
const GREEN := Color(0.46, 0.86, 0.42)
const PURPLE := Color(0.63, 0.44, 0.96)
const RADIUS := 14


## Current UI scale (1 = designed for a 1600 x 900 window). Set by the app when the window size changes.
static var ui_scale := 1.0
## Touch screens: extra space above and below the text of buttons, fields and menu items (at 1x), so
## every control is at least ~44 px (dp) tall for a finger.
static var touch_pad := 0.0


static func bubble(bg: Color, radius := RADIUS, border := Color(0, 0, 0, 0), border_w := 2, pad := 8.0) -> StyleBoxFlat:
	var k := ui_scale
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(int(round(radius * k)))
	s.corner_detail = 10
	if border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(maxi(1, int(round(border_w * k))))
	s.set_content_margin_all(pad * k)
	s.anti_aliasing = true
	return s


## Builds the theme at the current ui_scale.
static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = int(round(15 * ui_scale))
	# Panels: dark bubbles with a soft shadow.
	var panel := bubble(GREY_DARK, 18, Color(1, 1, 1, 0.05), 1, 10.0)
	panel.shadow_color = Color(0, 0, 0, 0.35)
	panel.shadow_size = 8
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", bubble(GREY_DARK, 16))
	# Buttons (and everything built on them).
	for cls: String in ["Button", "OptionButton", "MenuButton", "CheckButton", "CheckBox"]:
		var flat: bool = cls == "CheckButton" or cls == "CheckBox"
		t.set_stylebox("normal", cls, bubble(Color(0, 0, 0, 0) if flat else GREY, 14, Color(0, 0, 0, 0), 0, 8.0))
		t.set_stylebox("hover", cls, bubble(GREY_MID if not flat else Color(1, 1, 1, 0.05), 14, GREEN, 2, 8.0))
		t.set_stylebox("pressed", cls, bubble(PURPLE.darkened(0.25), 14, PURPLE, 2, 8.0))
		t.set_stylebox("hover_pressed", cls, bubble(PURPLE.darkened(0.15), 14, GREEN, 2, 8.0))
		t.set_stylebox("disabled", cls, bubble(GREY_DARK if not flat else Color(0, 0, 0, 0), 14, Color(0, 0, 0, 0), 0, 8.0))
		t.set_stylebox("focus", cls, StyleBoxEmpty.new())
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, GREY_LIGHT.darkened(0.3))
		if touch_pad > 0.0:
			for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
				_pad_v(t.get_stylebox(st, cls))
	# Text fields.
	for cls in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", cls, bubble(BLACK, 12, GREY, 2, 7.0))
		t.set_stylebox("focus", cls, bubble(BLACK, 12, GREEN, 2, 7.0))
		t.set_stylebox("read_only", cls, bubble(GREY_DARK, 12, GREY, 1, 7.0))
		t.set_color("font_color", cls, TEXT)
		t.set_color("caret_color", cls, GREEN)
		t.set_color("selection_color", cls, Color(PURPLE, 0.45))
		if touch_pad > 0.0:
			for st in ["normal", "focus", "read_only"]:
				_pad_v(t.get_stylebox(st, cls))
	# Lists and trees.
	t.set_stylebox("panel", "ItemList", bubble(BLACK, 16, Color(0, 0, 0, 0), 0, 8.0))
	t.set_stylebox("selected", "ItemList", bubble(Color(PURPLE, 0.35), 12, PURPLE, 2, 4.0))
	t.set_stylebox("selected_focus", "ItemList", bubble(Color(PURPLE, 0.35), 12, PURPLE, 2, 4.0))
	t.set_stylebox("hovered", "ItemList", bubble(Color(GREEN, 0.14), 12, Color(GREEN, 0.6), 2, 4.0))
	t.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", GREY_LIGHT)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_color("font_hovered_color", "ItemList", Color.WHITE)
	t.set_stylebox("panel", "Tree", bubble(BLACK, 16, Color(0, 0, 0, 0), 0, 6.0))
	t.set_stylebox("selected", "Tree", bubble(Color(PURPLE, 0.35), 10, Color(0, 0, 0, 0), 0, 2.0))
	t.set_stylebox("selected_focus", "Tree", bubble(Color(PURPLE, 0.35), 10, Color(0, 0, 0, 0), 0, 2.0))
	t.set_stylebox("hovered", "Tree", bubble(Color(GREEN, 0.12), 10, Color(0, 0, 0, 0), 0, 2.0))
	t.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	t.set_color("font_color", "Tree", GREY_LIGHT)
	t.set_color("font_selected_color", "Tree", Color.WHITE)
	t.set_color("guide_color", "Tree", Color(0, 0, 0, 0))
	# Popups, menus, tooltips, windows.
	var popup := bubble(GREY_DARK, 16, PURPLE, 2, 8.0)
	popup.shadow_color = Color(0, 0, 0, 0.45)
	popup.shadow_size = 10
	t.set_stylebox("panel", "PopupMenu", popup)
	t.set_stylebox("hover", "PopupMenu", bubble(Color(GREEN, 0.22), 10, Color(0, 0, 0, 0), 0, 4.0))
	t.set_stylebox("separator", "PopupMenu", _line(GREY))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_separator_color", "PopupMenu", GREY_LIGHT)
	if touch_pad > 0.0:
		t.set_constant("v_separation", "PopupMenu", int(round((4.0 + touch_pad * 3.0) * ui_scale)))
		t.set_constant("separation", "ItemList", int(round((2.0 + touch_pad) * ui_scale)))
	t.set_stylebox("panel", "TooltipPanel", bubble(BLACK, 12, GREEN, 1, 8.0))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("embedded_border", "Window", bubble(GREY_DARK, 18, PURPLE, 2, 8.0))
	t.set_stylebox("embedded_unfocused_border", "Window", bubble(GREY_DARK, 18, GREY, 2, 8.0))
	t.set_stylebox("panel", "AcceptDialog", bubble(GREY_DARK, 0, Color(0, 0, 0, 0), 0, 12.0))
	t.set_color("title_color", "Window", GREEN)
	# Sliders, scroll bars, progress, separators.
	t.set_stylebox("slider", "HSlider", bubble(GREY, 6, Color(0, 0, 0, 0), 0, 3.0))
	t.set_stylebox("grabber_area", "HSlider", bubble(PURPLE, 6, Color(0, 0, 0, 0), 0, 3.0))
	t.set_stylebox("grabber_area_highlight", "HSlider", bubble(GREEN, 6, Color(0, 0, 0, 0), 0, 3.0))
	t.set_icon("grabber", "HSlider", _dot(int(round(16 * ui_scale)), Color.WHITE))
	t.set_icon("grabber_highlight", "HSlider", _dot(int(round(18 * ui_scale)), GREEN.lightened(0.3)))
	t.set_constant("separation", "HBoxContainer", int(round(4 * ui_scale)))
	t.set_constant("separation", "VBoxContainer", int(round(4 * ui_scale)))
	t.set_constant("h_separation", "GridContainer", int(round(4 * ui_scale)))
	t.set_constant("v_separation", "GridContainer", int(round(4 * ui_scale)))
	t.set_constant("h_separation", "HFlowContainer", int(round(6 * ui_scale)))
	t.set_constant("v_separation", "HFlowContainer", int(round(4 * ui_scale)))
	for cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", cls, bubble(Color(0, 0, 0, 0.25), 8, Color(0, 0, 0, 0), 0, 2.0))
		t.set_stylebox("grabber", cls, bubble(GREY_MID, 8, Color(0, 0, 0, 0), 0, 4.0))
		t.set_stylebox("grabber_highlight", cls, bubble(GREEN, 8, Color(0, 0, 0, 0), 0, 4.0))
		t.set_stylebox("grabber_pressed", cls, bubble(PURPLE, 8, Color(0, 0, 0, 0), 0, 4.0))
	t.set_stylebox("background", "ProgressBar", bubble(GREY, 8, Color(0, 0, 0, 0), 0, 2.0))
	t.set_stylebox("fill", "ProgressBar", bubble(PURPLE, 8, Color(0, 0, 0, 0), 0, 2.0))
	t.set_stylebox("separator", "HSeparator", _line(Color(1, 1, 1, 0.08)))
	t.set_constant("separation", "HSeparator", 14)
	t.set_stylebox("separator", "VSeparator", _line(Color(1, 1, 1, 0.08)))
	t.set_color("font_color", "Label", TEXT)
	return t


## Scales hand-set font sizes and minimum sizes under `root` to ui_scale.
## The designed (1x) values are remembered on first visit, so rescaling never compounds.
static func rescale_tree(root: Node) -> void:
	if root is Control:
		rescale_control(root as Control)
	for n in root.find_children("*", "Control", true, false):
		rescale_control(n as Control)


static func rescale_control(c: Control) -> void:
	if c.has_meta("no_scale"):
		return
	if not c.has_meta("base_min"):
		c.set_meta("base_min", c.custom_minimum_size)
		c.set_meta("base_font", c.get_theme_font_size("font_size") if c.has_theme_font_size_override("font_size") else -1)
	var bm: Vector2 = c.get_meta("base_min")
	c.custom_minimum_size = (bm * ui_scale).round()
	var bf: int = c.get_meta("base_font")
	if bf > 0:
		c.add_theme_font_size_override("font_size", int(round(bf * ui_scale)))


## Colours a button with a solid bubble of `col` (hover lightens, press darkens).
static func tint_button(b: BaseButton, col: Color) -> void:
	var dark := col.darkened(0.55)
	b.add_theme_stylebox_override("normal", bubble(dark, 16, Color(col, 0.55), 2, 10.0))
	b.add_theme_stylebox_override("hover", bubble(col.darkened(0.35), 16, col, 2, 10.0))
	b.add_theme_stylebox_override("pressed", bubble(col.darkened(0.15), 16, col.lightened(0.3), 2, 10.0))
	b.add_theme_color_override("font_color", Color.WHITE)


static func placeholder_texture() -> Texture2D:
	var img := Image.create(64, 36, false, Image.FORMAT_RGB8)
	for y in 36:
		for x in 64:
			var f := (x + y) / 100.0
			img.set_pixel(x, y, PURPLE.darkened(0.6).lerp(GREEN.darkened(0.6), f))
	return ImageTexture.create_from_image(img)


static func _line(col: Color) -> StyleBoxLine:
	var l := StyleBoxLine.new()
	l.color = col
	l.thickness = 2
	return l


static func _dot(d: int, col: Color) -> Texture2D:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r := d * 0.5
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			img.set_pixel(x, y, Color(col, clampf(r - dist, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

static func _pad_v(sb: StyleBox) -> void:
	if sb == null:
		return
	sb.content_margin_top += touch_pad * ui_scale
	sb.content_margin_bottom += touch_pad * ui_scale
