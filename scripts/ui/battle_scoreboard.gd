extends ColorRect

const Widgets = preload("res://scripts/ui/menu_widgets.gd")
const ACCENTS := [Color("4cc3e0"), Color("f06464")]
const GOLD := Color("f5b942")
const Budget = preload("res://scripts/core/battle_budget.gd")
@export var embedded := false
var personal_rank: Label
var personal_score: Label
var strengths: Array[ProgressBar] = []
const ROW_HEIGHT := 34
var scrolls: Array[ScrollContainer] = []
var tables: Array[Control] = []
var frames: Array[StyleBoxTexture] = []
var titles: Array[Label] = []
var gauges: Array[Label] = []
var hint: Label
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
	var row_height := ROW_HEIGHT

	func _draw() -> void:
		var width := body.size.x if header else size.x
		var font := get_theme_default_font()
		var font_size := 13 if header else (15 if row_height < ROW_HEIGHT else 17)
		var base := roundf((row_height + font.get_ascent(font_size) - font.get_descent(font_size)) / 2)
		var edges := [0.0, 0.08, 0.42, 0.54, 0.66, 0.78, 1.0]
		var start_row := 0 if header else maxi(0, floori(-position.y / row_height))
		var last := 1 if header else mini(rows.size(), start_row + ceili(get_parent().size.y / row_height) + 1)
		for i in range(start_row, last):
			var y := i * row_height
			var own: bool = not header and rows[i].id == local_id
			var values: Array
			if header:
				values = [tr("排名"), tr("驾驶员"), tr("击破"), tr("助攻"), tr("阵亡"), tr("积分")]
			else:
				var row: Dictionary = rows[i]
				values = [str(i+1), row.name, str(row.kills), str(row.assists), str(row.deaths), Budget.amount_text(row.points)]
			var bg := Color("102037") if i % 2 == 0 else Color("0b1626")
			if header: bg = Color("132841")
			elif own: bg = Color("163b54")
			draw_rect(Rect2(0, y, size.x, row_height - 1), bg)
			draw_rect(Rect2(roundf(width * edges[5]), y, width * 0.22, row_height - 1), Color("4cc3e010"))
			if own: draw_rect(Rect2(0, y, 3, row_height - 1), GOLD)
			for col in values.size():
				var start := roundf(edges[col] * width) + 10
				var span := roundf(edges[col+1] * width) - start - 10
				var alignment := HORIZONTAL_ALIGNMENT_LEFT if col == 1 else HORIZONTAL_ALIGNMENT_RIGHT
				if col == 0: alignment = HORIZONTAL_ALIGNMENT_CENTER
				var ink := Color("92acc6") if header else Color("deebf1")
				if col == 5: ink = ACCENTS[0] if not own else Color("86edff")
				elif own: ink = GOLD if col == 0 else Color.WHITE
				elif not header and col == 0 and i < 3: ink = accent
				var at := Vector2(start, y + base)
				if own and col in [1,5]: draw_string_outline(font, at, values[col], alignment, span, font_size, 1, ink)
				draw_string(font, at, values[col], alignment, span, font_size, ink)

func _ready() -> void:
	var content := VBoxContainer.new()
	add_child(content)
	content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 10)
	if embedded:
		color = Color.TRANSPARENT
	else:
		name = "Scoreboard"
		color = Color("02090eb8")
		z_index = 180
		set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		content.anchor_left = 0.10
		content.anchor_right = 0.90
		content.offset_top = 16
		content.offset_bottom = -16
		_build_title(content)
		hide()
	for side in 2: _build_team(content, side)

func _build_title(content: VBoxContainer) -> void:
	personal_rank = Label.new()
	personal_score = Label.new()
	hint = Label.new()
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
	heading.add_theme_font_size_override("font_size", 23)
	bar.add_child(heading)
	bar.add_theme_constant_override("separation", 18)
	for value in [personal_rank, personal_score]:
		var divider := ColorRect.new()
		divider.color = Color("33506b")
		divider.custom_minimum_size = Vector2(1, 26)
		divider.size_flags_vertical = SIZE_SHRINK_CENTER
		bar.add_child(divider)
		value.add_theme_color_override("font_color", GOLD if value == personal_rank else ACCENTS[0])
		value.add_theme_font_size_override("font_size", 19)
		bar.add_child(value)
	hint.clip_text = true
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hint.add_theme_font_size_override("font_size", 13)
	hint.size_flags_horizontal = SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.modulate = Color("bcd5e2")
	bar.add_child(hint)
	var close := Button.new()
	close.text = "关闭"
	close.theme_type_variation = &"ResultReturn"
	close.custom_minimum_size = Vector2(100,46)
	close.focus_mode = FOCUS_NONE
	close.pressed.connect(hide)
	bar.add_child(close)

func _build_team(content: VBoxContainer, side: int) -> void:
	var frame := PanelContainer.new()
	frame.size_flags_vertical = SIZE_EXPAND_FILL
	var skin := Widgets.frame(&"ListPanel")
	frames.append(skin)
	frame.add_theme_stylebox_override("panel", skin)
	content.add_child(frame)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 2)
	frame.add_child(stack)
	var strip := HBoxContainer.new()
	stack.add_child(strip)
	var marker := ColorRect.new()
	marker.custom_minimum_size.x = 4
	marker.color = ACCENTS[side]
	strip.add_child(marker)
	var title := Label.new()
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	title.modulate = ACCENTS[side]
	titles.append(title)
	strip.add_child(title)
	var strength := ProgressBar.new()
	strength.show_percentage = false
	strength.size_flags_vertical = SIZE_SHRINK_CENTER
	strength.custom_minimum_size = Vector2(166 if embedded else 220, 7)
	var track := StyleBoxFlat.new()
	track.bg_color = Color("233c55")
	var fill := StyleBoxFlat.new()
	fill.bg_color = ACCENTS[side]
	strength.add_theme_stylebox_override("background", track)
	strength.add_theme_stylebox_override("fill", fill)
	strip.add_child(strength)
	strengths.append(strength)
	var gauge := Label.new()
	gauge.add_theme_font_size_override("font_size", 16)
	gauges.append(gauge)
	strip.add_child(gauge)
	var table := Table.new()
	var header := Table.new()
	header.header = true
	header.body = table
	header.accent = ACCENTS[side]
	header.row_height = 24
	header.custom_minimum_size.y = header.row_height
	table.row_height = 27 if embedded else ROW_HEIGHT
	stack.add_child(header)
	table.resized.connect(header.queue_redraw)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.get_v_scroll_bar().custom_minimum_size.x = 16
	scroll.scroll_deadzone = 6
	scroll.focus_mode = FOCUS_ALL if embedded else FOCUS_NONE
	scroll.get_v_scroll_bar().value_changed.connect(func(_v): table.queue_redraw())
	scroll.resized.connect(table.queue_redraw)
	stack.add_child(scroll)
	scrolls.append(scroll)
	table.accent = ACCENTS[side]
	table.mouse_filter = MOUSE_FILTER_IGNORE
	table.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(table)
	tables.append(table)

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
		if tables[0].rows[i].id == tables[0].local_id:
			scrolls[0].scroll_vertical = maxi(0, (i+1) * tables[0].row_height - int(scrolls[0].size.y/2))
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
	_populate(teams, world.player.team, world.player.actor_id, world.gauge, world.breakthrough.budget() if world.breakthrough!=null else Session.initial_strength(), world.breakthrough.attacker if world.breakthrough!=null else -1)

func show_result(result: Dictionary, team: int, id: int) -> void:
	var teams := [[], []]
	for row in result.get("rows", []):
		teams[0 if int(row.team) == team else 1].append(row)
	_populate(teams, team, id, result.gauge, int(result.get("initial_gauge", 1)), int(result.get("attacker",-1)))

func _populate(teams: Array, local_team: int, id: int, gauge: Array, initial: int, attacker:=-1) -> void:
	for side in 2:
		var team := local_team if side == 0 else 1 - local_team
		teams[side].sort_custom(_higher)
		var name_text := tr("队伍 A") if team == 0 else tr("队伍 B")
		titles[side].text = "  %s   /   %s    ·    %d" % [tr("我方") if side == 0 else tr("敌方"), name_text, teams[side].size()]
		strengths[side].max_value = maxi(initial, 1)
		strengths[side].value = gauge[team]
		gauges[side].text = "  %s   %d   " % [tr("战力"), gauge[team]]
		if embedded: gauges[side].text = "  %s   %d / %d  " % [tr("战力"), gauge[team], initial]
		if attacker >= 0:
			gauges[side].text = "  " + (tr("进攻")+"  "+str(gauge[team]) if team == attacker else tr("防守")+"  ∞") + "  "
		var table = tables[side]
		if table.rows != teams[side] or table.local_id != id:
			table.rows = teams[side]
			table.local_id = id
			table.custom_minimum_size.y = table.rows.size() * table.row_height
			table.queue_redraw()
			if side == 0 and not embedded:
				var rank: int = table.rows.find_custom(func(row): return row.id == id)
				personal_rank.text = tr("排名") + "  #" + str(rank + 1) if rank >= 0 else ""
				personal_score.text = tr("战斗积分") + "  " + Budget.amount_text(table.rows[rank].points) if rank >= 0 else ""

func _process(delta: float) -> void:
	if embedded or not visible: return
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
