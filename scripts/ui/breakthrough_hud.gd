extends Control
## Breakthrough only. The reserve belongs to the attackers in both perspectives.
const Notice = preload("res://scripts/ui/sector_notice.gd")
const TEAM := [Color("56e2ff"), Color("ff7775")]
const INK := Color("051323f2")
const WHITE := Color("f0f9ff")
const GOLD := Color("ffce71")
const WIDTH := 588.0

var attacker := 0
var attacking := false
var strength := 0
var maximum := 1
var clock := ""
var stage := -1
var cost := 0
var targets := PackedStringArray()
var owners := PackedInt32Array()
var fills := PackedInt32Array()
var flags := PackedInt32Array()
var pressure: Array[Vector2i] = []
var focus := -1
var display_scale := 1.0
var orders := Notice.new()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	orders.name = "SectorNotice"
	add_child(orders)
	orders.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func sync(world, time: String, show_orders: bool, mobile: bool) -> void:
	var mode = world.breakthrough
	var own_attack: bool = world.player.team == mode.attacker
	var remaining := maxi(0, world.gauge[mode.attacker])
	var safe_size: Vector2 = get_parent().get_parent().size
	var space := safe_size.x - (804.0 if mobile else 438.0)
	var factor := clampf(space / WIDTH, 0.76, 1.0)
	var changed: bool = stage != mode.stage or clock != time or attacking != own_attack or strength != remaining or display_scale != factor
	stage = mode.stage
	clock = time
	attacker = mode.attacker
	attacking = own_attack
	strength = remaining
	maximum = mode.budget()
	cost = mode.cost_limit()
	display_scale = factor
	var i := 0
	var inside := -1
	var actor = world.player
	var on_field: bool = show_orders and not world.ended and actor.hp > 0 and not actor.awaiting_deployment and actor.parked_by < 0
	for point in world.control_points:
		if int(point.sector) != stage: continue
		var owner := int(point.owner)
		var fill := roundi(clampf(point.progress, 0, 1) * 100)
		var flag := owner if owner >= 0 else int(point.get("capturing",-1))
		var forces := Vector2i(point.get("units_a",0),point.get("units_b",0))
		if on_field and not point.locked and forces != Vector2i.ZERO and actor.position.distance_squared_to(Vector2(point.x,point.y)) <= point.radius * point.radius:
			inside = i
		if i == targets.size():
			targets.append(point.name)
			owners.append(owner)
			fills.append(fill)
			flags.append(flag)
			pressure.append(forces)
			changed = true
		elif owners[i] != owner or targets[i] != point.name or fills[i] != fill or pressure[i] != forces or flags[i] != flag:
			flags[i] = flag
			pressure[i] = forces
			targets[i] = point.name
			owners[i] = owner
			fills[i] = fill
			changed = true
		i += 1
	orders.sync(world, targets, show_orders, safe_size, factor)
	if orders.visible: inside = -1
	if focus != inside:
		focus = inside
		changed = true
	if changed: queue_redraw()

func _text(value: String, x: float, y: float, width: float, px: int, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var font := get_theme_default_font()
	while px > 10 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	var baseline := roundf(y + (font.get_ascent(px) - font.get_descent(px)) * 0.5)
	draw_string(font, Vector2(x, baseline), value, align, width, px, color)

func _draw() -> void:
	if stage < 0: return
	draw_set_transform(Vector2(size.x / 2.0, 0), 0, Vector2.ONE * display_scale)
	var accent: Color = TEAM[attacker]
	var panel := PackedVector2Array([Vector2(-294,9), Vector2(-285,0), Vector2(285,0), Vector2(294,9),
		Vector2(294,43), Vector2(282,55), Vector2(-282,55), Vector2(-294,43), Vector2(-294,9)])
	draw_colored_polygon(panel, INK)
	draw_polyline(panel, Color("60839a"), 1, true)
	draw_line(Vector2(-283,1), Vector2(-54,1), accent, 2)
	draw_line(Vector2(54,1), Vector2(283,1), GOLD, 2)
	# Attacker identifier and one graduated strength gauge.
	draw_colored_polygon(PackedVector2Array([Vector2(-286,13), Vector2(-281,8), Vector2(-251,8),
		Vector2(-251,47), Vector2(-280,47), Vector2(-286,41)]), accent)
	_text("A" if attacker == 0 else "B", -286,27,35,23,INK)
	_text(tr("进攻方战力"),-241,20,95,15,accent,HORIZONTAL_ALIGNMENT_LEFT)
	_text(str(strength),-145,19,74,23,WHITE,HORIZONTAL_ALIGNMENT_RIGHT)
	var amount := roundf(170.0 * clampf(float(strength) / maximum,0,1))
	draw_rect(Rect2(-241,36,170,10),Color("314453"))
	if amount > 0:
		draw_rect(Rect2(-241,36,amount,10),accent)
		draw_rect(Rect2(-241,36,amount,2),Color(1,1,1,0.43))
	for tick in range(1,10):
		draw_rect(Rect2(-241+17*tick,36,1,5 if tick!=5 else 10),Color("041522bf"))
	# Clock and local assignment share the center notch.
	var notch := PackedVector2Array([Vector2(-60,0),Vector2(-60,46),Vector2(-47,59),
		Vector2(47,59),Vector2(60,46),Vector2(60,0)])
	draw_colored_polygon(notch, Color("020e19"))
	draw_polyline(notch, Color("6993af"),1.3,true)
	_text(clock,-58,17,116,26,WHITE)
	var local_color: Color = TEAM[attacker if attacking else 1-attacker]
	_text(tr("进攻") if attacking else tr("防守"),-47,43,94,15,local_color)
	draw_line(Vector2(-32,58),Vector2(32,58),local_color,2)
	# Right wing shows both objectives, including neutralization and recapture.
	_text(tr("阶段 %d/3") % (stage+1),72,16,93,16,GOLD,HORIZONTAL_ALIGNMENT_LEFT)
	_text("COST ≤ %d" % cost,72,38,94,14,WHITE,HORIZONTAL_ALIGNMENT_LEFT)
	for i in mini(2,targets.size()):
		_draw_point(i, 173 + i * 58)
	if focus >= 0: _draw_capture(focus)
	draw_set_transform(Vector2.ZERO)

func _draw_point(i: int, x: float) -> void:
	var owner := owners[i]
	var color: Color = TEAM[owner] if owner >= 0 else GOLD
	var threatened := owner < 0 or pressure[i][1-owner] > 0
	var captured := owner == attacker and not threatened
	var outline := PackedVector2Array([Vector2(x,8), Vector2(x+44,8), Vector2(x+50,14), Vector2(x+50,46), Vector2(x,46),Vector2(x,8)])
	draw_colored_polygon(outline, Color(color,0.23 if captured else 0.09))
	draw_polyline(outline, GOLD if threatened else Color(color,0.78),2 if i==focus else 1,true)
	_text(targets[i],x,24,38 if captured or threatened else 50,18,WHITE)
	if threatened:
		_text("!",x+35,24,13,20,GOLD)
	elif captured:
		draw_polyline(PackedVector2Array([Vector2(x+34,24),Vector2(x+38,28),Vector2(x+46,19)]),color,2.3,true)
	draw_rect(Rect2(x+1,40,48,5),Color("263948"))
	if fills[i] > 0:
		draw_rect(Rect2(x+1,40,roundf(fills[i]*0.48),5),TEAM[flags[i]] if flags[i]>=0 else GOLD)

# Show local numbers only inside a flag circle. Outside, only warn the
# squad that a flag is threatened, without exposing enemy numbers in fog.
func _draw_capture(i: int) -> void:
	var local := attacker if attacking else 1-attacker
	var units := pressure[i]
	var ours := units[local]
	var theirs := units[1-local]
	var flag := flags[i]
	var status: String
	var accent: Color = TEAM[local]
	if ours == theirs:
		status = tr("争夺僵持")
		accent = GOLD
	elif ours < theirs:
		status = tr("正在失守")
		accent = TEAM[1-local]
	elif owners[i] == local:
		status = tr("已控制据点") if fills[i] == 100 else tr("稳固防线")
	else:
		status = tr("正在夺取") if flag == local else tr("解除敌方控制")
	var path := PackedVector2Array([Vector2(-158,66),Vector2(158,66),Vector2(158,96),
		Vector2(149,105),Vector2(-149,105),Vector2(-158,96),Vector2(-158,66)])
	draw_colored_polygon(path,INK)
	draw_polyline(path,Color("658395"),1,true)
	for team in 2:
		var start := -153 if team == 0 else 108
		draw_rect(Rect2(start,70,45,24),Color(TEAM[team],0.19))
		# A silhouette avoids confusing the unit count with a sector ID (A1/B1).
		draw_circle(Vector2(start+11,78),3.5,TEAM[team],true,-1,true)
		draw_polyline(PackedVector2Array([Vector2(start+5,89),Vector2(start+5,86),Vector2(start+9,84),
			Vector2(start+13,84),Vector2(start+17,86),Vector2(start+17,89)]),TEAM[team],1.8,true)
		_text(str(units[team]),start+19,82,25,17,TEAM[team])
	_text(targets[i],-102,82,37,17,WHITE)
	_text(status,-64,82,122,16,accent)
	_text("%d%%" % fills[i],59,82,46,15,WHITE)
	draw_rect(Rect2(-148,98,296,4),Color("314453"))
	if flag >= 0 and fills[i] > 0:
		draw_rect(Rect2(-148,98,roundf(2.96*fills[i]),4),TEAM[flag])
