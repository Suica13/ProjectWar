extends RefCounted
## Immutable, individually compressed float64 tracks. Keep this format in sync
## with PoseSampler and BattleRig. Bump VERSION when evaluation semantics change.
const PATH := "res://data/presentation/battle_motion.bin"
const VERSION := "PWM1"
const MAX_TRACK_BYTES := 16 * 1024 * 1024
static var disabled := "--live-motion" in OS.get_cmdline_user_args()
static var _opened := false
static var _data := PackedByteArray()
static var _index := {}
static var loaded_tracks := 0
static var misses := 0

static func digest(value: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(value))
	return context.finish().hex_encode()

static func _open() -> void:
	_opened = true
	if not FileAccess.file_exists(PATH): return
	var file := FileAccess.open(PATH,FileAccess.READ)
	if file == null or file.get_length() < 12 or file.get_buffer(4).get_string_from_ascii() != VERSION: return
	var offset := file.get_64()
	if offset < 12 or offset >= file.get_length(): return
	file.seek(offset)
	var index = file.get_var(false)
	if index is Dictionary:
		_index = index
		file.seek(0)
		_data = file.get_buffer(offset)

static func read_track(key: String, width: int) -> PackedFloat64Array:
	if disabled or width <= 0: return PackedFloat64Array()
	if not _opened: _open()
	var info = _index.get(key)
	if not info is PackedInt64Array or info.size() != 4 or info[0] < 12 or info[1] <= 0 or info[2] <= 0 or info[2] > MAX_TRACK_BYTES or info[2] % (width * 8) != 0 or info[0] + info[1] > _data.size():
		misses += 1
		return PackedFloat64Array()
	var block := _data.slice(info[0], info[0]+info[1])
	if hash(block) != info[3]:
		misses += 1
		return PackedFloat64Array()
	var raw := block.decompress(info[2], FileAccess.COMPRESSION_ZSTD)
	if raw.size() != info[2]: return PackedFloat64Array()
	loaded_tracks += 1
	return raw.to_float64_array()
