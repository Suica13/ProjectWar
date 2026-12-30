@tool
extends Container

const GAP := 8.0
const MIN_PANEL := 124.0
const EDGE := Color("284a6e")
const TICK := Color("2a587a")
const ACCENT := Color("4cc3e0")

@export var stacked := false
var previous_status := []

func update_status(world) -> void:
	var team: int = world.player.team
	var id: int = world.player.actor_id
	var ledger = world.economy
	var account: Dictionary = ledger.accounts.get(id, {})
	var status := [world.gauge[team], world.gauge[1 - team], ledger.tactical_points[team],
		int(world.remaining), account.get("income", 0), account.get("spent", 0), ledger.rates.opening, account.is_empty()]
	var front = world.breakthrough
	if front != null:
		var captured := 0
		var total := 0
		for point in world.control_points:
			if int(point.sector) != front.stage: continue
			total += 1
			if int(point.owner) == front.attacker: captured += 1
		status[0] = world.gauge[front.attacker]
		status[1] = captured
		status.append(total)
		status.append(ceili(maxf(0.0,front.retreat_until-world.elapsed)) if front.retreat_until > 0 else -1)
	if status == previous_status: return
	previous_status = status
	if front != null:
		$LeftFrame.set_front(front.attacker,team,status[1],status[8],status[9])
	else:
		$LeftFrame.set_amount(1, status[1])
	$LeftFrame.set_amount(0, status[0])
	$LeftFrame.set_amount(2, status[2])
	$LeftFrame.set_clock(status[3])
	if not account.is_empty():
		$RightFrame.set_amount(0, ledger.rates.opening)
		$RightFrame.set_amount(1, account.income)
		$RightFrame.set_amount(2, account.spent)
		$RightFrame.set_amount(3, ledger.balance(id))

func _ready() -> void:
	for panel in [$LeftFrame, $RightFrame]:
		panel.draw.connect(_draw_panel.bind(panel))
	queue_sort()

func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN or not is_node_ready(): return
	if stacked:
		var half := floorf((size.y - GAP) * 0.5)
		fit_child_in_rect($LeftFrame, Rect2(0, 0, size.x, half))
		fit_child_in_rect($RightFrame, Rect2(0, half + GAP, size.x, size.y - half - GAP))
		return
	var data: Dictionary = $Map.map
	if data.is_empty(): return
	# Keep the viewport fixed while zooming. Allow room for the HQ selection
	# corners and planned player counts that extend past the map texture.
	var top: float = $Map.BRIEFING_INSET.y
	var height := maxf(0.0, size.y - top * 2.0)
	var map_width := ceilf(height * float(data.width) / data.height)
	var wing := maxf(MIN_PANEL, floorf((size.x - map_width) * 0.5) - GAP - 8.0)
	var show_wings := size.x >= 2 * (MIN_PANEL + GAP) + 160
	$LeftFrame.visible = show_wings
	$RightFrame.visible = show_wings
	if show_wings:
		fit_child_in_rect($LeftFrame, Rect2(0, top, wing, height))
		fit_child_in_rect($RightFrame, Rect2(size.x - wing, top, wing, height))
	var inset := wing + GAP if show_wings else 0.0
	fit_child_in_rect($Map, Rect2(inset, 0, size.x - inset * 2, size.y))

func _draw_panel(panel: Control) -> void:
	var bounds := Rect2(Vector2.ZERO, panel.size)
	var w := bounds.size.x
	var h := bounds.size.y
	if w < MIN_PANEL or h < 24: return
	panel.draw_rect(bounds, Color(Color("0b1626"), 0.65))
	# Clip each diagonal to the inset rectangle; no per-frame overlay or shader.
	for offset in range(0, int(w + h), 14):
		var start := Vector2(maxf(4, offset - h + 4), minf(h - 4, offset - 4))
		var end := Vector2(minf(w - 4, offset - 4), maxf(4, offset - w + 4))
		if start.x < end.x:
			panel.draw_line(start, end, Color(ACCENT, 0.08), 1.0, true)
	panel.draw_rect(bounds.grow(-0.5), EDGE, false, 1.0)
	var left := panel == $LeftFrame
	var direction := 1.0 if left else -1.0
	var edge := 4.0 if left else w - 4.0
	for y in range(16, int(h) - 12, 16):
		var length := 8.0 if y % 64 == 0 else 4.0
		panel.draw_line(Vector2(edge, y), Vector2(edge + length * direction, y), TICK)
	panel.draw_rect(Rect2(w - 4 if left else 2, 11, 2, h - 22), Color(ACCENT, 0.25))
	for x in [-1, 1]:
		for y in [-1, 1]:
			var corner := Vector2(1 if x == 1 else w - 1, 1 if y == 1 else h - 1)
			panel.draw_polyline(PackedVector2Array([corner + Vector2(8*x, 0), corner, corner + Vector2(0, 8*y)]), Color(ACCENT, 0.5), 2.0)
