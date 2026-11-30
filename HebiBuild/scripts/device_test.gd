class_name DeviceTest
extends Node
## Layout check on every kind of screen (run headless):
##   PCs:            godot --headless --path . --quit-after 90000 -- --devicetest
##   phones/tablets: godot --headless --path . --quit-after 90000 -- --touch --devicetest
## Each size is checked in landscape AND portrait, in every state (build view, timeline, side panel, Snap
## pop-over, main menu, first person, inventory, help). Asserts: everything on screen (inside the safe area),
## panels don't overlap, finger-sized buttons (>= MIN_DP dp) and readable text on touch screens,
## and a usable 3D view.

const MIN_DP := 40.0        # touch target (Material asks 48 dp, Apple 44 pt; our buttons are ~44-48)
const MIN_FONT_DP := 12.0   # readable text
const MIN_FONT_PX := 12.0   # desktop

## name, size (landscape), density (Android "scale": 1 dp = density px), notch (fraction of the short side)
const PHONES := [
	["Small phone 16:9", Vector2i(1280, 720), 2.0, 0.0],
	["Phone 16:9", Vector2i(1920, 1080), 3.0, 0.03],
	["Tall phone 19.5:9", Vector2i(2400, 1080), 2.625, 0.04],
	["Tall phone 20:9 QHD", Vector2i(3200, 1440), 3.5, 0.04],
	["Tablet 4:3", Vector2i(2048, 1536), 2.0, 0.0],
	["Tablet 16:10", Vector2i(2560, 1600), 2.0, 0.0],
	["Foldable (inner, ~square)", Vector2i(2208, 1768), 2.4, 0.02],
]
const DESKTOPS := [
	["Tiny window", Vector2i(640, 480)],
	["Small window 4:3", Vector2i(800, 600)],
	["Laptop 4:3", Vector2i(1024, 768)],
	["HD 16:9", Vector2i(1280, 720)],
	["Laptop 1366", Vector2i(1366, 768)],
	["Design size", Vector2i(1600, 900)],
	["Full HD", Vector2i(1920, 1080)],
	["16:10", Vector2i(1920, 1200)],
	["QHD", Vector2i(2560, 1440)],
	["Ultrawide 21:9", Vector2i(2560, 1080)],
	["4K", Vector2i(3840, 2160)],
	["Super ultrawide 32:9", Vector2i(5120, 1440)],
]

var main: Node
var results: Array = []   # [label, ok, problems]


func run(app: Node) -> void:
	main = app
	SceneStore.root_path = "user://scenes_devicetest"
	for i in 5:
		await get_tree().process_frame
	main.menu_new_scene()
	var touch: bool = main.touch != null
	var list: Array = []
	if touch:
		for d in PHONES:
			list.append([d[0], d[1], d[2], d[3]])
			list.append([d[0], Vector2i(d[1].y, d[1].x), d[2], d[3]])
	else:
		for d in DESKTOPS:
			list.append([d[0], d[1], 1.0, 0.0])
			list.append([d[0], Vector2i(d[1].y, d[1].x), 1.0, 0.0])  # rotated monitor / tall window
	for d in list:
		await _check_device(d[0], d[1], d[2], d[3], touch)
	var all_ok := true
	print("\nDEVICETEST summary (%s)" % ("touch" if touch else "desktop"))
	print("DEVICETEST | %-38s | %-11s | %-5s | %s" % ["device", "size", "scale", "result"])
	for r in results:
		all_ok = all_ok and r[1]
		print("DEVICETEST | %-38s | %-11s | %-5s | %s" % [r[0], r[3], r[4], r[5] if r.size() > 5 else ("OK" if r[1] else "PROBLEMS")])
	print("DEVICETEST all OK=", all_ok)
	TouchControls.test_density = 0.0
	TouchControls.test_safe = Rect2()
	SceneStore._remove_dir(SceneStore.root_abs())
	print("DEVICETEST done")
	main.get_tree().quit()


func _check_device(dname: String, sz: Vector2i, density: float, notch: float, touch: bool) -> void:
	var portrait := sz.y > sz.x
	var label := "%s %s" % [dname, "portrait" if portrait else "landscape"]
	TouchControls.test_density = density if touch else 0.0
	if touch and portrait and TouchControls.is_phone(Vector2(sz)):
		# Phones are held sideways for HebiBuild: the app turns to landscape by itself.
		results.append([label, true, [], "%dx%d" % [sz.x, sz.y], "-", "turns to landscape"])
		print("DEVICETEST %-38s %5dx%-5d phone: app stays in landscape (checked above)" % [label, sz.x, sz.y])
		return
	# Camera cut-out: top edge in portrait, left edge in landscape (+ a home-bar strip at the bottom).
	var cut := roundf(minf(sz.x, sz.y) * notch)
	if touch and notch > 0.0:
		TouchControls.test_safe = Rect2(Vector2(0 if portrait else cut, cut if portrait else 0),
			Vector2(sz.x - (0 if portrait else cut), sz.y - (cut if portrait else 0) - roundf(cut * 0.5)))
	else:
		TouchControls.test_safe = Rect2()
	main.get_window().size = sz
	await _settle()
	var vs: Vector2 = main.get_viewport().get_visible_rect().size
	var safe: Rect2 = TouchControls.safe_rect(main.get_viewport()) if touch else Rect2(Vector2.ZERO, vs)
	var px_per_dp := density if touch else 1.0
	var probs := PackedStringArray()

	# --- 1) build view (default panels) ---
	await _close_menu()
	_common(probs, "build", safe, px_per_dp, touch)
	var view: Rect2 = main._view_area.get_global_rect()
	if view.size.x < vs.x * 0.45 or view.size.y < vs.y * (0.3 if portrait else 0.35):
		probs.append("build: 3D view too small %s of %s" % [view.size, vs])

	# --- 2) Build / Decorate panel open (it may start folded on small screens) ---
	if not main.catalog.visible:
		main.catalog_button.button_pressed = true
		await _settle()
		_common(probs, "catalog", safe, px_per_dp, touch)
		view = main._view_area.get_global_rect()
		if view.size.y < vs.y * 0.18:
			probs.append("catalog: 3D view squashed to %d px" % view.size.y)
		main.catalog_button.button_pressed = false
		await _settle()

	# --- 3) timeline ---
	main.toggle_timeline()
	await _settle()
	_common(probs, "timeline", safe, px_per_dp, touch)
	main.toggle_timeline()
	await _settle()

	# --- 4) side panel forced open (drawer on small screens) ---
	var was: int = main._panel_user_choice
	main.panel_button.button_pressed = true
	await _settle()
	_common(probs, "side panel", safe, px_per_dp, touch)
	main._panel_user_choice = was
	main._apply_responsive(true)
	await _settle()

	# --- 5) Snap pop-over ---
	main.snap_button.pressed.emit()
	await _settle()
	var pop: Window = main._snap_popup
	if pop.visible:
		var pr := Rect2(Vector2(pop.position), Vector2(pop.size))
		if not safe.grow(1).encloses(pr):
			probs.append("snap pop-over off-screen %s" % pr)
		if touch:
			_touch_sizes(probs, "snap pop-over", pop, px_per_dp)
	pop.hide()

	# --- 6) main menu ---
	main.main_menu.open()
	await _settle()
	for c in main.main_menu.find_children("*", "BaseButton", true, false):
		var b := c as Control
		if b.is_visible_in_tree() and not _in_scroll(b) and not safe.grow(1).encloses(b.get_global_rect()):
			probs.append("main menu: button '%s' off-screen" % _nm(b))
			break
	var cards: Array = main.main_menu._grid.get_children()
	if not cards.is_empty() and not safe.grow(1).encloses((cards[0] as Control).get_global_rect()) and not _in_scroll(cards[0]):
		probs.append("main menu: card off-screen")
	if touch:
		_touch_sizes(probs, "main menu", main.main_menu, px_per_dp)
	await _close_menu()

	# --- 7) first person + 8) inventory ---
	main.toggle_first_person()
	await _settle()
	var fp_rects := {}
	for i in [0, 8]:
		fp_rects["hotbar %d" % (i + 1)] = (main.hotbar_slots[i] as Control).get_global_rect()
	if touch:
		fp_rects["stick"] = main.touch._stick.get_global_rect()
		fp_rects["fp buttons"] = main.touch._fp_bar.get_global_rect()
		_touch_sizes(probs, "first person", main.touch._fp_bar, px_per_dp)
	for k in fp_rects:
		if not safe.grow(1).encloses(fp_rects[k]):
			probs.append("first person: %s off-screen %s" % [k, fp_rects[k]])
	if touch:
		var hb: Rect2 = (main.hotbar_slots[0] as Control).get_global_rect().merge((main.hotbar_slots[8] as Control).get_global_rect())
		for k in ["stick", "fp buttons"]:
			if (fp_rects[k] as Rect2).grow(-2).intersects(hb):
				probs.append("first person: %s covers the hotbar" % k)
		if (fp_rects["stick"] as Rect2).intersects(fp_rects["fp buttons"]):
			probs.append("first person: stick and buttons overlap")
	main._set_captured(false)
	await _settle()
	var inv: Rect2 = main.inventory.get_global_rect()
	if not safe.grow(1).encloses(inv):
		probs.append("inventory off-screen %s" % inv)
	if not safe.grow(1).encloses(main.inventory._slots[8].get_global_rect()):
		probs.append("inventory hotbar slot 9 off-screen")
	if touch:
		var fb: Rect2 = main.touch._fp_bar.get_global_rect()
		if not safe.grow(1).encloses(fb):
			probs.append("inventory: Back/Exit off-screen")
		for s in main.inventory._slots:
			if fb.grow(-2).intersects((s as Control).get_global_rect()):
				probs.append("inventory: Back/Exit covers a hotbar slot")
				break
		_touch_sizes(probs, "inventory", main.inventory, px_per_dp)
	main._set_captured(true)
	main.toggle_first_person()
	await _settle()

	# --- 9) help ---
	main._show_help()
	await _settle()
	var hd: Window = main.help_dialog
	var hr := Rect2(Vector2(hd.position), Vector2(hd.size))
	if not Rect2(Vector2.ZERO, vs).grow(1).encloses(hr):
		probs.append("help dialog off-screen %s" % hr)
	hd.hide()
	await _settle()

	var ok := probs.is_empty()
	results.append([label, ok, probs, "%dx%d" % [sz.x, sz.y], "%.2f" % UiTheme.ui_scale])
	print("DEVICETEST %-38s %5dx%-5d scale=%.2f font=%dpx view=%s  %s" % [label, sz.x, sz.y, UiTheme.ui_scale,
		main.get_window().theme.default_font_size, main._view_area.get_global_rect().size,
		"OK" if ok else "PROBLEMS:\n    - " + "\n    - ".join(probs)])


## The main menu fades out: wait until it has really gone.
func _close_menu() -> void:
	if main.main_menu.visible:
		main.menu_resume()
	var t := Time.get_ticks_msec()
	while main.main_menu.visible and Time.get_ticks_msec() - t < 2000:
		await get_tree().process_frame
	await _settle()


func _settle() -> void:
	for i in 5:
		await get_tree().process_frame


## On screen, no overlapping panels, finger-sized buttons, readable text.
func _common(probs: PackedStringArray, state: String, safe: Rect2, px_per_dp: float, touch: bool) -> void:
	var area := safe.grow(1)
	var panels := {"top bar": main._top_bar, "status bar": main._status_bar, "Build/Decorate panel": main.catalog,
		"side panel": main.inspector, "timeline": main.timeline}
	if touch:
		panels["touch tools"] = main.touch._tools
	var shown := {}
	for k in panels:
		var c: Control = panels[k]
		if c != null and c.is_visible_in_tree():
			shown[k] = c.get_global_rect()
			if not area.encloses(shown[k]):
				probs.append("%s: %s off-screen %s" % [state, k, shown[k]])
	var keys := shown.keys()
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			if (shown[keys[i]] as Rect2).grow(-1).intersects(shown[keys[j]]):
				probs.append("%s: %s overlaps %s" % [state, keys[i], keys[j]])
	for root in [main._ui_root] + ([main.touch] if touch else []):
		for c in (root as Node).find_children("*", "Control", true, false):
			var ctl := c as Control
			if not ctl.is_visible_in_tree() or _in_scroll(ctl) or ctl.get_global_rect().size == Vector2.ZERO:
				continue
			if (ctl is BaseButton or ctl is LineEdit or ctl is SpinBox) and not area.encloses(ctl.get_global_rect()):
				probs.append("%s: '%s' off-screen %s" % [state, _nm(ctl), ctl.get_global_rect()])
	if touch:
		_touch_sizes(probs, state, main._ui_root, px_per_dp)
		_touch_sizes(probs, state, main.touch, px_per_dp)
	var font_px: float = main.get_window().theme.default_font_size
	if font_px / px_per_dp < (MIN_FONT_DP if touch else MIN_FONT_PX):
		probs.append("%s: text too small (%d px = %.1f dp)" % [state, font_px, font_px / px_per_dp])


func _touch_sizes(probs: PackedStringArray, state: String, root: Node, px_per_dp: float) -> void:
	var small := PackedStringArray()
	for c in root.find_children("*", "BaseButton", true, false):
		var b := c as Control
		if not b.is_visible_in_tree() or b.get_global_rect().size == Vector2.ZERO:
			continue
		var r := b.get_global_rect()
		if minf(r.size.x, r.size.y) / px_per_dp < MIN_DP:
			small.append("'%s' %.0fx%.0f dp" % [_nm(b), r.size.x / px_per_dp, r.size.y / px_per_dp])
	if not small.is_empty():
		probs.append("%s: %d small touch targets, e.g. %s" % [state, small.size(), ", ".join(small.slice(0, 4))])


func _in_scroll(c: Node) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false


func _nm(c: Control) -> String:
	if c is Button and (c as Button).text != "":
		return (c as Button).text
	if c.tooltip_text != "":
		return c.tooltip_text.get_slice("\n", 0).left(30)
	return String(c.name)
