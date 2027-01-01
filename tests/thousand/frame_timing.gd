extends Node
## Per-render-frame boundaries. Idle frames, one physics tick and catch-up
## frames must be kept separate: averaging across them hides stalls.
const KEYS := ["start", "physics", "post_physics", "idle", "flush", "draw"]
var totals: Array[PackedInt64Array] = []
var counts := PackedInt32Array([0,0,0])
# The frame limiter can sleep before the first callback. Measure the interval
# from that callback through post-draw separately from presentation cadence.
var active_usec: Array[PackedInt64Array] = [PackedInt64Array(), PackedInt64Array(), PackedInt64Array()]
var missed := PackedInt32Array([0,0,0])
var first := 0
var physics_end := 0
var idle := 0
var flush := 0
var draw := 0
var sim := 0
var world_idle := 0
var roster := 0

func _ready() -> void:
	process_priority = 1000000
	process_physics_priority = 1000000
	get_tree().physics_frame.connect(_physics_begin)
	get_tree().process_frame.connect(_idle_begin)
	RenderingServer.frame_pre_draw.connect(_draw_begin)
	for i in 3:
		var row := PackedInt64Array()
		row.resize(KEYS.size()+3)
		totals.append(row)

func _physics_begin() -> void:
	if first == 0: first = Time.get_ticks_usec()

func _physics_process(_delta: float) -> void:
	physics_end = Time.get_ticks_usec()

func _idle_begin() -> void:
	idle = Time.get_ticks_usec()

func _process(_delta: float) -> void:
	flush = Time.get_ticks_usec()

func _draw_begin() -> void:
	draw = Time.get_ticks_usec()

func reset(world) -> void:
	first = 0
	sim = world.tick_usec
	world_idle = world.timing.idle
	roster = world.timing.roster

func collect(previous: int, now: int, tier: int, world) -> void:
	var a := idle if tier == 0 else first
	var b := idle if tier == 0 else physics_end
	if previous <= a and a <= b and b <= idle and idle <= flush and flush <= draw and draw <= now:
		counts[tier] += 1
		active_usec[tier].append(now - a)
		if (now - a) * 120 > 1000000: missed[tier] += 1
		var data := totals[tier]
		data[0] += a - previous
		data[1] += b - a
		data[2] += idle - b
		data[3] += flush - idle
		data[4] += draw - flush
		data[5] += now - draw
		data[6] += world.tick_usec - sim
		data[7] += world.timing.idle - world_idle
		data[8] += world.timing.roster - roster
	reset(world)

func report() -> Array:
	var results := []
	for tier in 3:
		var data := totals[tier]
		var row := {"frames":counts[tier], "active_late_120":missed[tier]}
		var times := active_usec[tier]
		if not times.is_empty():
			times.sort()
			row["active_p95_ms"] = times[ceili(times.size() * 0.95) - 1] * 0.001
		var scale := 0.001 / maxi(1, counts[tier])
		for i in KEYS.size():
			row[KEYS[i]] = data[i] * scale
		row["world_step"] = data[6] * scale
		row["world_idle"] = data[7] * scale
		row["roster"] = data[8] * scale
		results.append(row)
	return results
