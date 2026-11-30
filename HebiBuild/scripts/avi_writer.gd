class_name AviWriter
extends RefCounted
## Writes a Motion-JPEG .avi from JPEG frames - plays in VLC, Windows Media Player, browsers' video editors, etc.
## No external tools needed.


static func write(path: String, jpeg_frames: Array[PackedByteArray], width: int, height: int, fps: int) -> Error:
	if jpeg_frames.is_empty():
		return ERR_INVALID_DATA
	var n := jpeg_frames.size()
	var biggest := 0
	# movi list body + index
	var movi := StreamPeerBuffer.new()
	var idx := StreamPeerBuffer.new()
	movi.put_data("movi".to_ascii_buffer())
	for frame in jpeg_frames:
		var offset := movi.get_position()  # relative to the 'movi' fourcc
		movi.put_data("00dc".to_ascii_buffer())
		movi.put_u32(frame.size())
		movi.put_data(frame)
		if frame.size() % 2 == 1:
			movi.put_u8(0)
		biggest = maxi(biggest, frame.size())
		idx.put_data("00dc".to_ascii_buffer())
		idx.put_u32(0x10)  # AVIIF_KEYFRAME
		idx.put_u32(offset)
		idx.put_u32(frame.size())

	# Header list
	var strh := StreamPeerBuffer.new()
	strh.put_data("vids".to_ascii_buffer())
	strh.put_data("MJPG".to_ascii_buffer())
	strh.put_u32(0)          # flags
	strh.put_u16(0)          # priority
	strh.put_u16(0)          # language
	strh.put_u32(0)          # initial frames
	strh.put_u32(1)          # scale
	strh.put_u32(fps)        # rate
	strh.put_u32(0)          # start
	strh.put_u32(n)          # length
	strh.put_u32(biggest)    # suggested buffer size
	strh.put_u32(0xFFFFFFFF) # quality
	strh.put_u32(0)          # sample size
	strh.put_16(0)
	strh.put_16(0)
	strh.put_16(width)
	strh.put_16(height)

	var strf := StreamPeerBuffer.new()  # BITMAPINFOHEADER
	strf.put_u32(40)
	strf.put_32(width)
	strf.put_32(height)
	strf.put_u16(1)
	strf.put_u16(24)
	strf.put_data("MJPG".to_ascii_buffer())
	strf.put_u32(width * height * 3)
	strf.put_32(0)
	strf.put_32(0)
	strf.put_u32(0)
	strf.put_u32(0)

	var strl := StreamPeerBuffer.new()
	strl.put_data("strl".to_ascii_buffer())
	_chunk(strl, "strh", strh.data_array)
	_chunk(strl, "strf", strf.data_array)

	var avih := StreamPeerBuffer.new()
	avih.put_u32(int(1000000.0 / maxf(fps, 1)))  # microseconds per frame
	avih.put_u32(biggest * fps)                   # max bytes per second
	avih.put_u32(0)                               # padding granularity
	avih.put_u32(0x10)                            # AVIF_HASINDEX
	avih.put_u32(n)                               # total frames
	avih.put_u32(0)                               # initial frames
	avih.put_u32(1)                               # streams
	avih.put_u32(biggest)                         # suggested buffer size
	avih.put_u32(width)
	avih.put_u32(height)
	for i in 4:
		avih.put_u32(0)

	var hdrl := StreamPeerBuffer.new()
	hdrl.put_data("hdrl".to_ascii_buffer())
	_chunk(hdrl, "avih", avih.data_array)
	_chunk(hdrl, "LIST", strl.data_array)

	var body := StreamPeerBuffer.new()
	body.put_data("AVI ".to_ascii_buffer())
	_chunk(body, "LIST", hdrl.data_array)
	_chunk(body, "LIST", movi.data_array)
	_chunk(body, "idx1", idx.data_array)

	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_buffer("RIFF".to_ascii_buffer())
	f.store_32(body.data_array.size())
	f.store_buffer(body.data_array)
	f.close()
	return OK


static func _chunk(into: StreamPeerBuffer, fourcc: String, data: PackedByteArray) -> void:
	into.put_data(fourcc.to_ascii_buffer())
	into.put_u32(data.size())
	into.put_data(data)
	if data.size() % 2 == 1:
		into.put_u8(0)
