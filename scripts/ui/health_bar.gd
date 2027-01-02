extends ProgressBar

const WARNING_START := 0.66
const FULL_WARNING := 0.33
const PERIOD := 1.6
var phase := 0.0
@onready var frame: Panel = get_parent()

@onready var thruster: ProgressBar = frame.get_node("Thruster")

func _ready() -> void:
	thruster.draw.connect(_draw_thruster_track)
	frame.draw.connect(_draw_warning)
	changed.connect(_refresh_warning)
	value_changed.connect(_refresh_warning)
	_refresh_warning()

func _refresh_warning(_value := 0.0) -> void:
	var warning := ratio <= WARNING_START
	if warning != is_processing():
		set_process(warning)
		phase = 0.0
		frame.queue_redraw()

func _process(delta: float) -> void:
	phase = fmod(phase + delta, PERIOD)
	frame.queue_redraw()

func _draw_warning() -> void:
	var top := get_rect().end.y
	frame.draw_rect(Rect2(position.x, top, size.x, thruster.position.y - top), Color.BLACK)
	if not is_processing():
		return
	var pulse := 0.5 - 0.5 * cos(TAU * phase / PERIOD)
	var severity := clampf(inverse_lerp(WARNING_START, FULL_WARNING, ratio), 0.0, 1.0)
	var intensity := lerpf(0.2, 1.0, severity)
	var tint := Color(1.0, 0.0, 0.0, intensity * lerpf(0.25, 0.75, pulse))
	# Only tint the perimeter.
	var bottom: float = thruster.get_rect().end.y
	var bounds := frame.size
	frame.draw_rect(Rect2(0, 0, bounds.x, position.y), tint)
	frame.draw_rect(Rect2(0, bottom, bounds.x, bounds.y - bottom), tint)
	frame.draw_rect(Rect2(0, position.y, position.x, bottom - position.y), tint)
	var right := position.x + size.x
	frame.draw_rect(Rect2(right, position.y, bounds.x - right, bottom - position.y), tint)

func _draw() -> void:
	var edge := floorf(size.x * ratio)
	if edge < size.x:
		draw_rect(Rect2(edge, 0, size.x - edge, size.y), Color(0.025, 0.042, 0.058, 0.5))

func _draw_thruster_track() -> void:
	# The overheat style already paints the entire track red.
	if (thruster.get_theme_stylebox("background") as StyleBoxFlat).draw_center:
		return
	var edge := floorf(thruster.size.x * thruster.ratio)
	if edge < thruster.size.x:
		thruster.draw_rect(Rect2(edge, 0, thruster.size.x - edge, thruster.size.y), Color(0.025, 0.042, 0.058, 0.48))
