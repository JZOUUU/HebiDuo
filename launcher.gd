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
## GitHub "owner/repo" that publishes the releases. The ONLY place it is set.
const REPO := "JZOUUU/HebiDuo"

var _status: Label
var _keep_open: CheckBox
var _cards := {}
var _update_btn: Button
var _http: HTTPRequest   # release check
var _dl: HTTPRequest     # checksum + package download
var _latest := {}        # {version, zip_url, sum_url} of the newer release, when there is one
var _checking := false
var _manual := false
var _busy := false       # downloading / installing
var _step := ""
var _want_sum := ""
var _pin_until := 0


func _ready() -> void:
	get_window().title = "Hebi Duo v" + current_version()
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
	_update_btn = _button("Check for updates", GREY, 34)
	_update_btn.add_theme_font_size_override("font_size", 14)
	_update_btn.tooltip_text = "Hebi Duo v" + current_version()
	_update_btn.pressed.connect(_on_update_pressed)
	foot.add_child(_update_btn)
	_style_update_btn(false)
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
	_check_for_updates.call_deferred(false)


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


# --- updates ---------------------------------------------------------------------------------
# Releases live on GitHub (REPO). The check on launch only informs; downloading and installing
# happen only when the user clicks the button. Package = HebiDuo-vX.Y.Z.zip plus HebiDuo-vX.Y.Z.zip.sha256.

## Swaps the package's programs after this launcher quits; backs up the old ones and rolls back on failure.
## Only the listed files are touched, never HebiBuild\assets or HebiBuild\data.
const HELPER := """param([string]$Zip,[string]$Duo,[int]$LauncherPid,[string]$Version,[string]$Old)
$ErrorActionPreference = 'Stop'
$sh = New-Object -ComObject WScript.Shell
$files = @('Hebi Duo.exe','HebiBuild/HebiBuild.exe','HebiCAD/HebiCAD.exe','hebi_duo.cfg','README.txt')
$stage = Join-Path ([IO.Path]::GetTempPath()) ('hebiduo_update_' + [guid]::NewGuid().ToString('N'))
$backup = Join-Path $Duo ('_backup/v' + $Old)
$installing = $false
try {
  try { Wait-Process -Id $LauncherPid -Timeout 30 -ErrorAction SilentlyContinue } catch {}
  Expand-Archive -LiteralPath $Zip -DestinationPath $stage -Force
  foreach ($f in $files[0..2]) { if (-not (Test-Path -LiteralPath (Join-Path $stage $f))) { throw "The update package is missing $f" } }
  if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force }
  foreach ($f in $files) {
    $src = Join-Path $Duo $f
    if (Test-Path -LiteralPath $src) {
      $dst = Join-Path $backup $f
      New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
      Copy-Item -LiteralPath $src -Destination $dst -Force
    }
  }
  $installing = $true
  foreach ($f in $files) {
    $src = Join-Path $stage $f
    if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $Duo $f) -Force }
  }
  $r = $sh.Popup("Hebi Duo was updated to v$Version. The old version is kept in _backup/v$Old.`n`nStart Hebi Duo now?", 0, 'Hebi Duo update', 36)
  if ($r -eq 6) { Start-Process -FilePath (Join-Path $Duo 'Hebi Duo.exe') -WorkingDirectory $Duo }
} catch {
  $msg = $_.Exception.Message
  if ($installing) {
    foreach ($f in $files) {
      $b = Join-Path $backup $f
      if (Test-Path -LiteralPath $b) { try { Copy-Item -LiteralPath $b -Destination (Join-Path $Duo $f) -Force } catch {} }
    }
    $msg += "`nYour previous version was restored."
  } else { $msg += "`nNothing was changed." }
  $sh.Popup("Hebi Duo update failed.`n$msg", 0, 'Hebi Duo update', 16) | Out-Null
} finally {
  Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $Zip -Force -ErrorAction SilentlyContinue
}
"""


static func current_version() -> String:
	var f := FileAccess.open("res://VERSION", FileAccess.READ)
	return f.get_as_text().strip_edges().trim_prefix("v") if f != null else "0.0.0"


## "1.2.3" or "v1.2.3" -> [1, 2, 3]; [] if it isn't plain semver.
static func parse_semver(v: String) -> Array:
	var m := RegEx.create_from_string("^v?(\\d+)\\.(\\d+)\\.(\\d+)$").search(v.strip_edges())
	if m == null:
		return []
	return [m.get_string(1).to_int(), m.get_string(2).to_int(), m.get_string(3).to_int()]


static func is_newer(latest: String, current: String) -> bool:
	var a := parse_semver(latest)
	var b := parse_semver(current)
	if a.is_empty() or b.is_empty():
		return false
	for i in 3:
		if a[i] != b[i]:
			return a[i] > b[i]
	return false


func _say(text: String, secs := 6.0) -> void:
	_status.text = text
	_pin_until = Time.get_ticks_msec() + int(secs * 1000.0)


func _style_update_btn(available: bool) -> void:
	var col := GREEN if available else GREY
	var fc := BLACK if available else TEXT
	_update_btn.add_theme_stylebox_override("normal", _bubble(col, 14))
	_update_btn.add_theme_stylebox_override("hover", _bubble(col.lightened(0.15), 14))
	_update_btn.add_theme_stylebox_override("pressed", _bubble(col.darkened(0.15), 14))
	_update_btn.add_theme_stylebox_override("disabled", _bubble(GREY_DARK, 14))
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		_update_btn.add_theme_color_override(k, fc)


func _on_update_pressed() -> void:
	if not _latest.is_empty():
		_begin_install()
	else:
		_check_for_updates(true)


## Asks GitHub for the latest release. Asynchronous; on launch (manual == false) every failure is silent.
func _check_for_updates(manual: bool) -> void:
	if _checking or _busy or REPO.begins_with("OWNER/"):
		return
	_checking = true
	if manual:
		_update_btn.text = "Checking..."
	if _http == null:
		_http = HTTPRequest.new()
		_http.timeout = 10.0
		add_child(_http)
		_http.request_completed.connect(_on_check_done)
	_manual = manual
	var err := _http.request("https://api.github.com/repos/%s/releases/latest" % REPO,
		PackedStringArray(["User-Agent: HebiDuo-Updater", "Accept: application/vnd.github+json"]))
	if err != OK:
		_check_done(manual, "Couldn't check for updates.")


func _on_check_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var manual := _manual
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_check_done(manual, "Couldn't check for updates (offline?)." if code != 404 else "No release published yet.")
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not data is Dictionary:
		_check_done(manual, "Couldn't read the update info.")
		return
	var tag := str(data.get("tag_name", ""))
	if parse_semver(tag).is_empty():
		_check_done(manual, "Couldn't read the update info.")
		return
	var ver := tag.trim_prefix("v")
	if not is_newer(ver, current_version()):
		_check_done(manual, "You're up to date (v%s)." % current_version())
		return
	var zip_name := "HebiDuo-v%s.zip" % ver
	var zip_url := ""
	var sum_url := ""
	for a: Variant in data.get("assets", []):
		if not a is Dictionary:
			continue
		var url := str(a.get("browser_download_url", ""))
		if not url.begins_with("https://"):
			continue
		if a.get("name", "") == zip_name:
			zip_url = url
		elif a.get("name", "") == zip_name + ".sha256":
			sum_url = url
	if zip_url == "" or sum_url == "":
		_check_done(manual, "Release v%s has no verified package yet." % ver)
		return
	_latest = {"version": ver, "zip_url": zip_url, "sum_url": sum_url}
	_checking = false
	_update_btn.text = "Update to v" + ver
	_style_update_btn(true)
	_say("A new version is available: v%s (you have v%s)." % [ver, current_version()], 10.0)


func _check_done(manual: bool, msg: String) -> void:
	_checking = false
	_update_btn.text = "Check for updates"
	if manual:
		_say(msg)


## The user clicked "Update to vX": checks, downloads and verifies, then hands over to the helper script.
func _begin_install() -> void:
	if OS.get_name() != "Windows" or not OS.has_feature("template") or duo_root() == "":
		_say("Updating works from the installed Hebi Duo.exe, not from the editor.")
		return
	for app: String in PORTS:
		if is_running(app):
			_say("Close HebiBuild and HebiCAD first, then update.")
			return
	_busy = true
	_update_btn.disabled = true
	_update_btn.text = "Updating..."
	DirAccess.make_dir_recursive_absolute(_update_dir())
	if _dl == null:
		_dl = HTTPRequest.new()
		_dl.use_threads = true
		_dl.body_size_limit = 1_500_000_000
		_dl.timeout = 0.0
		_dl.request_completed.connect(_on_download_done)
		add_child(_dl)
	_step = "sum"
	_say("Downloading update...", 600.0)
	_fetch(_latest["sum_url"], "")


func _update_dir() -> String:
	return OS.get_user_data_dir().path_join("update")


func _fetch(url: String, file: String) -> void:
	_dl.download_file = file
	if _dl.request(url) != OK:
		_install_failed("Couldn't start the download.")


func _on_download_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_install_failed("Download failed. Nothing was changed.")
		return
	var zip := _update_dir().path_join("update.zip")
	if _step == "sum":
		var m := RegEx.create_from_string("(?i)\\b[0-9a-f]{64}\\b").search(body.get_string_from_utf8())
		if m == null:
			_install_failed("Checksum file unreadable. Nothing was changed.")
			return
		_want_sum = m.get_string().to_lower()
		_step = "zip"
		_fetch(_latest["zip_url"], zip)
		return
	if FileAccess.get_sha256(zip).to_lower() != _want_sum:
		DirAccess.remove_absolute(zip)
		_install_failed("The download failed its SHA-256 check, so it was NOT installed.")
		return
	_apply(zip)


func _apply(zip: String) -> void:
	var script := _update_dir().path_join("apply_update.ps1")
	var f := FileAccess.open(script, FileAccess.WRITE)
	if f == null:
		_install_failed("Couldn't prepare the installer. Nothing was changed.")
		return
	f.store_string(HELPER)
	f.close()
	var pid := OS.create_process("powershell.exe", PackedStringArray([
		"-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", script,
		"-Zip", zip, "-Duo", duo_root(), "-LauncherPid", str(OS.get_process_id()),
		"-Version", _latest["version"], "-Old", current_version()]))
	if pid <= 0:
		_install_failed("Couldn't start the installer. Nothing was changed.")
		return
	_say("Installing - Hebi Duo closes now and asks before it starts again.", 600.0)
	await get_tree().create_timer(0.6).timeout
	get_tree().quit()


func _install_failed(msg: String) -> void:
	_busy = false
	_step = ""
	_update_btn.disabled = false
	_update_btn.text = "Update to v" + str(_latest.get("version", ""))
	_say(msg, 12.0)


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
	# In development: the app's project inside this repo (HebiBuild/, HebiCAD/), else a folder next to the repo.
	var here := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var parent := here.get_base_dir()
	for base in [here, parent]:
		for n in (["HebiBuild", "SceneBuilder"] if app == "HebiBuild" else ["HebiCAD", "meshcraft"]):
			if FileAccess.file_exists(base.path_join(n).path_join("project.godot")):
				return base.path_join(n)
	return ""


func _refresh_status() -> void:
	if _busy:
		if _step == "zip" and _dl != null and _dl.get_body_size() > 0:
			_status.text = "Downloading update... %d%%" % int(100.0 * _dl.get_downloaded_bytes() / _dl.get_body_size())
		return
	if Time.get_ticks_msec() < _pin_until:
		return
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
