extends RefCounted
## Compile a clip once. Identical curves are interpolated once per sample, and
## constant channels keep their original keys (including explicitly keyed zeros).
class Channels:
	var bones: Array[String] = []
	var fields: Array[String] = []
	var indices: Array[int] = []
	var defaults := {}

const Archive = preload("res://scripts/core/battle_motion_archive.gd")
var clip_key := ""
var baked_channels := PackedFloat64Array()
var id: int
var duration: float
var template := {}
var dynamic_tracks: Array[Channels] = []
var curves: Array[Array] = []
var values := PackedFloat64Array()

func _init(clip: Dictionary, clip_id: int) -> void:
	id = clip_id
	duration = float(clip.duration)
	if clip.has("space"): template["$space"] = clip.space
	var by_track := {}
	var by_curve := {}
	var tracks: Dictionary = clip.get("curves", {})
	for bone in tracks:
		var fields: Dictionary = tracks[bone]
		var track: Channels = by_track.get(fields)
		if track == null:
			track = Channels.new()
			by_track[fields] = track
			for field in fields:
				var points: Array = fields[field]
				track.defaults[field] = 0.0 if points.is_empty() else float(points[0][1])
				if constant_curve(points): continue
				if not by_curve.has(points):
					by_curve[points] = curves.size()
					curves.append(points)
				track.fields.append(field)
				track.indices.append(by_curve[points])
			if not track.fields.is_empty(): dynamic_tracks.append(track)
		track.bones.append(bone)
		template[bone] = track.defaults
	values.resize(curves.size())
	if not Archive.disabled:
		clip_key = Archive.digest(clip)
		if not curves.is_empty():
			baked_channels = Archive.read_track(clip_key, curves.size())

static func constant_curve(points: Array) -> bool:
	for i in range(1, points.size()):
		var a: Array = points[i-1]
		var b: Array = points[i]
		if float(a[1]) != float(b[1]): return false
		# Cubic tangents can move a channel even between equal endpoints.
		if a.size() >= 4 and b.size() >= 4 and a[3] != null and b[2] != null:
			return false
	return true

# Only the battle player uses quantized frames. Editor curves remain continuous.
func at_frame(frame: int) -> Dictionary:
	var start := frame * curves.size()
	if frame < 0 or baked_channels.is_empty() or start + curves.size() > baked_channels.size():
		return sample(frame / 60.0)
	return _channels(baked_channels, start)

# Samples are immutable. Blenders copy the pose before replacing any bone.
func sample(time: float) -> Dictionary:
	if curves.is_empty(): return template
	for i in curves.size():
		values[i] = sample_curve(curves[i], time)
	return _channels(values, 0)

func _channels(source: PackedFloat64Array, start: int) -> Dictionary:
	var result := template.duplicate()
	for track in dynamic_tracks:
		var data := track.defaults.duplicate()
		for i in track.fields.size():
			data[track.fields[i]] = source[start + track.indices[i]]
		for bone in track.bones: result[bone] = data
	return result

static func sample_curve(points: Array, time: float) -> float:
	if points.is_empty():
		return 0.0
	if time <= float(points[0][0]):
		return float(points[0][1])
	# Long attack tracks can contain a key per animation frame. Locate the
	# first endpoint at or after time, including exact and repeated keys.
	var lo := 1
	var hi := points.size() - 1
	if hi == 0 or time > float(points[hi][0]): return float(points[hi][1])
	while lo < hi:
		var mid := (lo + hi) >> 1
		if time <= float(points[mid][0]): hi = mid
		else: lo = mid + 1
	var a: Array = points[lo-1]
	var b: Array = points[lo]
	var duration := float(b[0]) - float(a[0])
	var t := (time - float(a[0])) / maxf(duration, 0.00001)
	if a.size() >= 4 and b.size() >= 4:
		if a[3] == null or b[2] == null:
			return float(a[1])
		var m := duration * float(a[3])
		var n := duration * float(b[2])
		return (2*t*t*t-3*t*t+1)*float(a[1]) + (t*t*t-2*t*t+t)*m + (-2*t*t*t+3*t*t)*float(b[1]) + (t*t*t-t*t)*n
	return lerpf(float(a[1]), float(b[1]), t)
