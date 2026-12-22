extends ColorRect

const Widgets = preload("res://scripts/ui/menu_widgets.gd")
const ACCENTS := [Color("6ce4ff"), Color("ff9589")]
const ROW_HEIGHT := 34
var scrolls: Array[ScrollContainer] = []
var tables: Array[Control] = []
var frames: Array[StyleBoxTexture] = []
var titles: Array[Label] = []
var gauges: Array[Label] = []
var hint := Label.new()
var selected := 0
var elapsed := 0.0
var source := ""
var world
var scroll_fraction := 0.0
var drag_teams := {}

# The table and its fixed header share column coordinates, including scrollbar space.
class Table extends Control:
	var rows: Array = []
	var header := false
	var local_id := -1
	var accent: Color
	var body: Control

	func _draw() -> void:
		var width := body.size.x if header else size.x
		var font := get_theme_default_font()
		var font_size := 15 if header else 17
		var base := roundf((ROW_HEIGHT + font.get_ascent(font_size) - font.get_descent(font_size)) / 2)
		var edges := [0.0, 0.09, 0.48, 0.60, 0.72, 0.84, 1.0]
		for i in (1 if header else rows.size()):
			var y := i * ROW_HEIGHT
			var values: Array
			var tint := Color("adc5d0")
			var bg := Color("182e46")
			if header:
				values = [tr("排名"), tr("驾驶员"), tr("击破"), tr("助攻"), tr("阵亡"), tr("积分")]
			else:
				var row: Dictionary = rows[i]
				var own: bool = row.id == local_id
				values = [str(i+1), row.name, str(row.kills), str(row.assists), str(row.deaths), str(row.points)]
				tint = Color.WHITE if own else Color("deebf1")
				bg = Color("11526b") if own else (Color("102037") if i % 2 == 0 else Color("0c192b"))
			draw_rect(Rect2(0, y, size.x, ROW_HEIGHT - 1), bg)
			if not header and rows[i].id == local_id:
				draw_rect(Rect2(0, y, 4, ROW_HEIGHT - 1), accent)
			for col in values.size():
				var start := roundf(edges[col] * width) + 6
				var span := roundf(edges[col+1] * width) - start - 6
				var alignment := HORIZONTAL_ALIGNMENT_LEFT if col == 1 else HORIZONTAL_ALIGNMENT_CENTER
				var ink := accent if col == 5 or (col == 0 and not header and i < 3) else tint
				draw_string(font, Vector2(start, y + base), values[col], alignment, span, font_size, ink)

func _ready() -> void:
	name = "Scoreboard"
	color = Color("02090eb8")
	z_index = 180
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var content := VBoxContainer.new()
	add_child(content)
	content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	content.anchor_left = 0.13
	content.anchor_right = 0.87
	content.offset_top = 14
	content.offset_bottom = -18
	content.add_theme_constant_override("separation", 9)
	var top := PanelContainer.new()
	var skin_top := Widgets.frame(&"StripPanel")
	skin_top.content_margin_top = 2
	skin_top.content_margin_bottom = 2
	top.add_theme_stylebox_override("panel",skin_top)
	content.add_child(top)
	var bar := HBoxContainer.new()
	top.add_child(bar)
	var heading := Label.new()
	heading.text = "积分榜"
	heading.add_theme_font_size_override("font_size", 25)
	bar.add_child(heading)
	hint.size_flags_horizontal = SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color("bcd5e2")
	bar.add_child(hint)
	var close := Button.new()
	close.text = "关闭"
	close.theme_type_variation = &"DangerButton"
	close.custom_minimum_size = Vector2(100,46)
	close.focus_mode = FOCUS_NONE
	close.pressed.connect(hide)
	bar.add_child(close)
	for side in 2:
		var frame := PanelContainer.new()
		frame.size_flags_vertical = SIZE_EXPAND_FILL
		var skin := Widgets.frame(&"RoomTeamA" if side == 0 else &"RoomTeamB")
		frames.append(skin)
		frame.add_theme_stylebox_override("panel", skin)
		content.add_child(frame)
		var stack := VBoxContainer.new()
		stack.add_theme_constant_override("separation", 2)
		frame.add_child(stack)
		var strip := HBoxContainer.new()
		stack.add_child(strip)
		var title := Label.new()
		title.size_flags_horizontal = SIZE_EXPAND_FILL
		title.add_theme_font_size_override("font_size", 19)
		title.modulate = ACCENTS[side]
		titles.append(title)
		strip.add_child(title)
		var gauge := Label.new()
		gauge.add_theme_font_size_override("font_size", 18)
		gauges.append(gauge)
		strip.add_child(gauge)
		var table := Table.new()
		var header := Table.new()
		header.header = true
		header.body = table
		header.accent = ACCENTS[side]
		header.custom_minimum_size.y = ROW_HEIGHT
		stack.add_child(header)
		table.resized.connect(header.queue_redraw)
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.get_v_scroll_bar().custom_minimum_size.x = 16
		scroll.scroll_deadzone = 6
		stack.add_child(scroll)
		scrolls.append(scroll)
		table.accent = ACCENTS[side]
		table.mouse_filter = MOUSE_FILTER_IGNORE
		table.size_flags_horizontal = SIZE_EXPAND_FILL
		scroll.add_child(table)
		tables.append(table)
	hide()

func open(battle, device: String) -> void:
	world = battle
	source = device
	drag_teams.clear()
	hint.text = "LB / RB 选择队伍    ↑ ↓ 滚动    B 返回" if device == "pad" else ("松开按键返回战斗" if device == "key" else "")
	select_side(0)
	elapsed = 0
	show()
	refresh()
	for scroll in scrolls: scroll.scroll_vertical = 0
	_center_player.call_deferred()

func _center_player() -> void:
	if not visible: return
	for i in tables[0].rows.size():
		if tables[0].rows[i].id == world.player.actor_id:
			scrolls[0].scroll_vertical = maxi(0, (i+1) * ROW_HEIGHT - int(scrolls[0].size.y/2))
			break

func select_side(side: int) -> void:
	selected = side
	scroll_fraction = 0
	for i in 2:
		frames[i].modulate_color = Color("97a8bb") if source == "pad" and i != selected else Color.WHITE

static func _higher(a: Dictionary, b: Dictionary) -> bool:
	if a.points != b.points: return a.points > b.points
	if a.kills != b.kills: return a.kills > b.kills
	if a.assists != b.assists: return a.assists > b.assists
	if a.deaths != b.deaths: return a.deaths < b.deaths
	return a.id < b.id

func refresh() -> void:
	var teams := [[], []]
	for actor in world.actors:
		if actor.parked_by >= 0: continue
		var stats: Dictionary = world.match_stats.get(actor.actor_id, {})
		var side := 0 if actor.team == world.player.team else 1
		teams[side].append({"id":actor.actor_id, "name":actor.pilot_label(), "points":stats.get("points",0),
			"kills":stats.get("kills",0), "assists":stats.get("assists",0), "deaths":stats.get("deaths",0)})
	for side in 2:
		var team: int = world.player.team if side == 0 else 1 - world.player.team
		teams[side].sort_custom(_higher)
		titles[side].text = "  %s    /    %s    ·    %d" % [tr("我方") if side == 0 else tr("敌方"), tr("队伍 A") if team == 0 else tr("队伍 B"), teams[side].size()]
		gauges[side].text = "%s   %d   " % [tr("战力"), world.gauge[team]]
		var table = tables[side]
		if table.rows != teams[side] or table.local_id != world.player.actor_id:
			table.rows = teams[side]
			table.local_id = world.player.actor_id
			table.custom_minimum_size.y = table.rows.size() * ROW_HEIGHT
			table.queue_redraw()

func _process(delta: float) -> void:
	if not visible: return
	elapsed += delta
	if elapsed >= 0.35:
		elapsed = 0
		refresh()
	if source == "pad":
		scroll_fraction += Gamepad.stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y).y * 480 * delta
		scrolls[selected].scroll_vertical += int(scroll_fraction)
		scroll_fraction -= int(scroll_fraction)

func drag_list(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			return drag_teams.erase(event.index)
		for side in 2:
			var scroll := scrolls[side]
			var bar := scroll.get_v_scroll_bar()
			if scroll.get_global_rect().has_point(event.position) and not (bar.visible and bar.get_global_rect().has_point(event.position)):
				drag_teams[event.index] = side
				return true
	elif event is InputEventScreenDrag and drag_teams.has(event.index):
		scrolls[drag_teams[event.index]].scroll_vertical -= roundi(event.relative.y)
		return true
	return false

func pad_button(button: int) -> void:
	match button:
		JOY_BUTTON_B, JOY_BUTTON_START: hide()
		JOY_BUTTON_LEFT_SHOULDER: select_side(0)
		JOY_BUTTON_RIGHT_SHOULDER: select_side(1)
		JOY_BUTTON_DPAD_UP: scrolls[selected].scroll_vertical -= ROW_HEIGHT * 2
		JOY_BUTTON_DPAD_DOWN: scrolls[selected].scroll_vertical += ROW_HEIGHT * 2
