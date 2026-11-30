class_name Thumbnailer
extends Node
## Renders catalog thumbnails one at a time in an off-screen viewport and caches them to user://thumbs.

signal thumbnail_ready(path: String, texture: Texture2D)

const SIZE := 256
## Thumbnails live in the data folder (portable-aware).
static func cache_dir() -> String:
	return AppPaths.path("thumbs")

var library: AssetLibrary
var _vp: SubViewport
var _cam: Camera3D
var _holder: Node3D
var _queue: Array[String] = []
var _queued := {}
var _cache := {}
var _failed := {}
var _busy := false


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(cache_dir())
	_vp = SubViewport.new()
	_vp.size = Vector2i(SIZE, SIZE)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.85, 0.9)
	env.ambient_light_energy = 0.75
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.light_energy = 1.1
	_vp.add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 30.0
	_vp.add_child(_cam)
	_holder = Node3D.new()
	_vp.add_child(_holder)


## Returns the thumbnail only if it is already in memory (never touches disk).
func get_loaded(path: String) -> Texture2D:
	return _cache.get(path)


func get_cached(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var f := ProjectSettings.globalize_path(_cache_file(path))
	if FileAccess.file_exists(f):
		var img := Image.load_from_file(f)
		if img != null and not img.is_empty():
			var tex := ImageTexture.create_from_image(img)
			_cache[path] = tex
			return tex
	return null


func request(path: String) -> void:
	if _queued.has(path) or _failed.has(path) or _cache.has(path):
		return
	_queued[path] = true
	_queue.append(path)


func clear_queue() -> void:
	_queue.clear()
	_queued.clear()


func _cache_file(path: String) -> String:
	# Keyed by folder + file name + timestamp (not the full path), so the cache still matches on another PC.
	var key := path.get_base_dir().get_file() + "/" + path.get_file() + str(FileAccess.get_modified_time(path)) + "@" + str(SIZE)
	return cache_dir().path_join(key.md5_text() + ".png")


## Model sizes (metres) for the catalog's hover card, cached next to the thumbnails.
var _sizes: ConfigFile
var _sizes_dirty := false


func _size_key(path: String) -> String:
	return _cache_file(path).get_file().get_basename()


func _sizes_file() -> ConfigFile:
	if _sizes == null:
		_sizes = ConfigFile.new()
		_sizes.load(cache_dir().path_join("sizes.cfg"))
	return _sizes


func _store_size(path: String, s: Vector3) -> void:
	_sizes_file().set_value("size", _size_key(path), s)
	if not _sizes_dirty:
		_sizes_dirty = true
		_save_sizes.call_deferred()


func _save_sizes() -> void:
	_sizes_dirty = false
	_sizes_file().save(cache_dir().path_join("sizes.cfg"))


## Size of a model's bounding box in metres (measured once, then cached). ZERO when it can't be loaded.
func get_size(path: String) -> Vector3:
	if path.contains(":") and not path.contains("/"):
		return Vector3.ZERO  # built-in lights / speaker
	var k := _size_key(path)
	var cf := _sizes_file()
	if cf.has_section_key("size", k):
		return cf.get_value("size", k)
	var model := library.instantiate(path, "", false)
	if model == null:
		return Vector3.ZERO
	var s := Util.local_aabb(model).size
	model.free()
	_store_size(path, s)
	return s


func _process(_delta: float) -> void:
	# Load thumbnails already cached on disk (cheap) a batch at a time, render at most one new one.
	var budget := 24
	while not _busy and not _queue.is_empty() and budget > 0:
		var path: String = _queue.pop_front()
		budget -= 1
		var tex := get_cached(path)
		if tex != null:
			_queued.erase(path)
			thumbnail_ready.emit(path, tex)
		else:
			_render(path)


func _render(path: String) -> void:
	_busy = true
	_queued.erase(path)
	var model := library.instantiate(path, "", false)
	if model == null:
		_failed[path] = true
		_busy = false
		return
	_holder.add_child(model)
	var box := model.transform * Util.local_aabb(model)
	_store_size(path, box.size)
	var center := box.get_center()
	var radius := maxf(box.size.length() * 0.5, 0.01)
	var dist := radius / sin(deg_to_rad(_cam.fov * 0.5)) * 1.02
	_cam.near = maxf(dist * 0.01, 0.005)
	_cam.far = dist * 4.0
	_cam.position = center + Vector3(1.0, 0.75, 1.25).normalized() * dist
	_cam.look_at(center, Vector3.UP)
	await get_tree().process_frame
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	model.queue_free()
	if img != null and not img.is_empty():
		img.save_png(ProjectSettings.globalize_path(_cache_file(path)))
		var tex := ImageTexture.create_from_image(img)
		_cache[path] = tex
		thumbnail_ready.emit(path, tex)
	else:
		_failed[path] = true
	_busy = false
