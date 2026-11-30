class_name Timelapse
extends Node
## Automated timelapse: a hidden camera frames the whole level from a slowly turning 3/4 view and saves a
## JPEG frame every `interval` seconds while you are building (only when something changed).
## Editor-only visuals (gizmo, selection boxes, light bulbs) live on render layer 2 and are not captured.

const SIZE := Vector2i(1280, 720)
const EDITOR_LAYER := 2

var enabled := true
var interval := 10.0
var _vp: SubViewport
var _cam: Camera3D
var _busy := false


func setup(world: World3D) -> void:
	_vp = SubViewport.new()
	_vp.size = SIZE
	_vp.world_3d = world
	_vp.msaa_3d = Viewport.MSAA_2X
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.fov = 50.0
	_cam.far = 4000.0
	_cam.cull_mask = 1  # level only - no editor helpers
	_vp.add_child(_cam)


static func can_render() -> bool:
	return DisplayServer.get_name() != "headless"


## Renders the level framed by `bounds`, viewed from compass angle `angle_deg`. Returns null if nothing could render.
func render(bounds: AABB, angle_deg: float) -> Image:
	if _busy or not can_render():
		return null
	_busy = true
	var center := bounds.get_center()
	var radius := maxf(bounds.size.length() * 0.5, 4.0)
	var a := deg_to_rad(angle_deg)
	var dir := Vector3(sin(a), 0.75, cos(a)).normalized()
	var dist := radius / sin(deg_to_rad(_cam.fov * 0.5)) * 0.95
	_cam.position = center + dir * dist
	_cam.look_at(center, Vector3.UP)
	_cam.near = maxf(dist * 0.01, 0.05)
	_cam.current = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	_busy = false
	return img if img != null and not img.is_empty() else null


static func frame_files(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.get_extension() == "jpg":
			out.append(dir.path_join(f))
	out.sort()
	return out


## Saves the next numbered frame into `dir`.
static func save_frame(dir: String, img: Image) -> String:
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("%06d.jpg" % (frame_files(dir).size() + 1))
	if img.get_size() != SIZE:
		img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_BILINEAR)
	img.convert(Image.FORMAT_RGB8)
	img.save_jpg(path, 0.88)
	return path


## Builds a playable .avi from all frames in `dir`. Each frame is shown for 1/fps seconds.
static func export_video(dir: String, out_path: String, fps := 8) -> Error:
	var files := frame_files(dir)
	if files.is_empty():
		return ERR_FILE_NOT_FOUND
	var frames: Array[PackedByteArray] = []
	for f in files:
		frames.append(FileAccess.get_file_as_bytes(f))
	# Hold the final frame for a second so the finished level is visible.
	for i in fps:
		frames.append(frames[frames.size() - 1])
	return AviWriter.write(out_path, frames, SIZE.x, SIZE.y, fps)
