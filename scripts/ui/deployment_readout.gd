@tool
extends Control

const STATUS := ["己方剩余战力", "敌方剩余战力", "己方战术点数", "剩余作战时间"]
const BUDGET := ["初始预算", "累计收入", "累计支出", "目前收入"]
const COLORS := ["4cc3e0", "f06464", "5ce1b8", "e8f1f8", "f5b942", "5ce1b8", "9bb2c9", "e8f1f8"]

@export var budget := false
var values: Array[Label] = []
var last_time := -1
var front_team := -1

func _ready() -> void:
	$Rows/Title.text = "作战预算" if budget else "战况信息"
	var header := StyleBoxFlat.new()
	header.bg_color = Color.TRANSPARENT
	header.content_margin_left = 7
	header.border_width_left = 2
	header.border_color = Color("4cc3e0")
	$Rows/Title.add_theme_stylebox_override("normal", header)
	for i in 4:
		var row = $Rows.get_node("Metric%d" % i)
		row.get_node("Key").text = BUDGET[i] if budget else STATUS[i]
		var kind := i + (4 if budget else 0)
		var value: Label = row.get_node("Value")
		value.add_theme_color_override("font_color", Color(COLORS[kind]))
		values.append(value)
		row.draw.connect(_draw_metric.bind(row, kind))

func set_front(attacker: int, team: int, captured: int, total: int, remaining: int) -> void:
	if front_team != attacker:
		front_team = attacker
		$Rows/Metric0/Key.text = tr("进攻方战力")
		values[0].add_theme_color_override("font_color", Color(COLORS[attacker]))
		values[1].add_theme_color_override("font_color", Color("ffd069"))
		$Rows/Metric0.queue_redraw()
		$Rows/Metric1.queue_redraw()
	if remaining >= 0:
		$Rows/Metric1/Key.text = tr("等待推进") if team == attacker else tr("撤退倒计时")
		values[1].text = "%02ds" % maxi(1,remaining)
	else:
		$Rows/Metric1/Key.text = tr("进攻方占点")
		values[1].text = "%d / %d" % [captured,total]

func set_amount(index: int, amount: float) -> void:
	var label := values[index]
	var digits := str(int(amount))
	for pos in range(digits.length() - 3, 0, -3):
		digits = digits.insert(pos, ",")
	if amount != int(amount): digits += ".5"
	if label.text != digits: label.text = digits

func set_clock(seconds: int) -> void:
	if seconds == last_time: return
	last_time = seconds
	values[3].text = "%02d:%02d" % [seconds / 60, seconds % 60]
	values[3].add_theme_color_override("font_color", Color("f5a623") if seconds <= 60 else Color(COLORS[3]))

func _draw_metric(row: Control, kind: int) -> void:
	row.draw_line(Vector2(0,-1), Vector2(row.size.x,-1), Color("284a6e" if kind % 4 == 0 else "1e3a56"))
	var ink := Color(COLORS[kind])
	if front_team >= 0 and kind < 2: ink = Color(COLORS[front_team]) if kind == 0 else Color("ffd069")
	var center := Vector2(6, 8)
	match kind:
		0:
			row.draw_polyline(PackedVector2Array([Vector2(1,4),Vector2(6,2),Vector2(11,4),Vector2(10,10),Vector2(6,14),Vector2(2,10),Vector2(1,4)]),ink,1.2,true)
		1:
			row.draw_arc(center,4,0,TAU,20,ink,1.2,true)
			for dir in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
				row.draw_line(center+dir*3,center+dir*6,ink)
		2:
			row.draw_polyline(PackedVector2Array([Vector2(6,2),Vector2(11,8),Vector2(6,14),Vector2(1,8),Vector2(6,2)]), ink,1.2,true)
			row.draw_circle(center,1.6,ink)
		3:
			row.draw_arc(center,5,0,TAU,24,ink,1.2,true)
			row.draw_polyline(PackedVector2Array([Vector2(6,4),center,Vector2(9,9)]),ink,1.2,true)
		4:
			row.draw_rect(Rect2(1,4,10,8),ink,false,1.2)
			row.draw_rect(Rect2(7,7,5,2),ink)
		5,6:
			var dir := Vector2.UP if kind == 5 else Vector2.DOWN
			row.draw_line(center-dir*5,center+dir*5,ink,1.5)
			row.draw_polyline(PackedVector2Array([center+Vector2.LEFT*4,center+dir*5,center+Vector2.RIGHT*4]),ink,1.5,true)
		7:
			row.draw_polyline(PackedVector2Array([Vector2(1,8),Vector2(5,12),Vector2(11,4)]),ink,1.8,true)
