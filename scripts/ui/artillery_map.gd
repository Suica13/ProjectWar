extends PanelContainer
## Targeting owns the local view and cursor. The battle screen validates firing.
signal selected(point: Vector2)
signal cancelled
@onready var map_view = $Column/MapFrame/Map
var cursor := Vector2.ZERO

func _ready() -> void:
	map_view.target_selected.connect(selected.emit)
	map_view.target_cancelled.connect(cancelled.emit)
	$Column/Close.pressed.connect(cancelled.emit)
	get_parent().resized.connect(_layout)
	_layout()

func _layout() -> void:
	var area: Vector2 = get_parent().size
	var diameter := clampf(minf(area.y * 0.76 - 90.0,area.x * 0.60),300.0,720.0)
	size = Vector2(diameter,diameter + 90)
	position = (area - size) * 0.5

func open(world, spec: Dictionary, touch: bool) -> void:
	map_view.world = world
	map_view.artillery_spec = spec
	cursor = world.player.position
	map_view.target_cursor = cursor
	var title := "选择炮击地点 · 左键确认 / 右键取消"
	if Gamepad.active: title = "选择炮击地点 · A 确认 / B 取消"
	elif touch: title = "选择炮击地点 · 点击地图确认"
	$Column/Title.text = title
	show()
	update_cursor(0.0)
	map_view.queue_redraw()

func update_cursor(delta: float) -> void:
	map_view.pad_aim = Gamepad.active
	if not Gamepad.active: return
	var radius: float = map_view.artillery_radius()
	var center: Vector2 = map_view.world.player.position
	var extent := Vector2(map_view.map.width,map_view.map.height)
	cursor += Gamepad.stick(JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y) * delta * radius
	cursor = (center + (cursor-center).limit_length(radius)).clamp(Vector2.ZERO,extent)
	map_view.target_cursor = cursor
