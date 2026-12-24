extends RefCounted
## The editor and combat share logical HUD coordinates inside the device safe area.
const PADS := ["move","aim","evade","reload","tackle","lock","auto_lock","guard","secondary","fire"]
const SKILLS := ["System","Transform"]
const TOOLS := ["Minus","Zoom","Plus","Return","Pilot"]
const LABELS := {
	"move":"移动摇杆","aim":"瞄准摇杆","fire":"主武器射击","secondary":"副武器射击",
	"guard":"防御","evade":"紧急回避","tackle":"冲撞","reload":"装填","lock":"锁定","auto_lock":"自动锁定",
	"System":"系统","Transform":"变形 / 飞行",
	"Return":"紧急归投","Pilot":"登机 / 下机","ChatToggle":"聊天","PauseButton":"设置","ScoreButton":"积分榜",
	"Minus":"缩小","Zoom":"缩放滑条","Plus":"放大",
}
const MIN_SCALE := 0.6
const MAX_SCALE := 1.8
const MIN_ALPHA := 0.15
var hud: Control
var nodes := {}
var defaults := {}
var bounds := {}
var options := {}

func _init(root: Control) -> void:
	hud = root
	for key in LABELS:
		var path: String = key
		if key in PADS: path = "MobileControls/" + key
		elif key in SKILLS: path = "MobileControls/Skills/" + key
		elif key in TOOLS: path = "MobileMapTools/Column/" + key
		var node: Control = root.get_node(path)
		nodes[key] = node
		defaults[key] = Vector2(node.offset_left,node.offset_top)
	# PauseButton also serves as a desktop button and starts in desktop mode.
	defaults.PauseButton = Vector2(-88,12)

func load_options(saved: Variant) -> void:
	options.clear()
	if not saved is Dictionary: return
	for key in LABELS:
		var item = saved.get(key)
		if item == null and key in SKILLS:
			item = saved.get("Flight" if key == "Transform" else "BoostSystem")
		if not item is Dictionary: continue
		var spec := {}
		for field in ["x","y","scale","alpha"]:
			var value = item.get(field)
			if (value is float or value is int) and is_finite(value):
				spec[field] = clampf(value, MIN_SCALE, MAX_SCALE) if field == "scale" else clampf(value, MIN_ALPHA if field == "alpha" else 0.0, 1.0)
		if spec.is_empty(): continue
		options[key] = spec

func apply(mobile: bool = true) -> void:
	for key in nodes:
		if key == "PauseButton" and not mobile:
			nodes[key].scale = Vector2.ONE
			nodes[key].modulate.a = 1.0
			continue
		place(key)

func place(key: String) -> void:
	var node: Control = nodes[key]
	var spec: Dictionary = options.get(key,{})
	var factor: float = spec.get("scale",1.0)
	var parent := node.get_parent() as Control
	var origin := Vector2.ZERO
	var ancestor := parent
	while ancestor != hud:
		origin += ancestor.position
		ancestor = ancestor.get_parent() as Control
	var center: Vector2 = origin + parent.size * Vector2(node.anchor_left,node.anchor_top) + defaults[key] + node.size/2
	if spec.has("x") and spec.has("y"): center = hud.size * Vector2(spec.x,spec.y)
	elif key == "auto_lock" and bounds.has("lock"):
		# Follow existing custom lock placements until moved independently.
		var lock_rect: Rect2 = bounds.lock
		var gap := 9.0 + node.size.x * factor / 2
		center = Vector2(lock_rect.position.x - gap,lock_rect.get_center().y)
		if center.x < gap: center.x = lock_rect.end.x + gap
	var half := node.size * factor / 2
	center = center.clamp(half,hud.size-half)
	node.pivot_offset = node.size/2
	node.scale = Vector2.ONE * factor
	node.modulate.a = spec.get("alpha",1.0)
	node.position = center - origin - node.size/2
	bounds[key] = Rect2(center-half,half*2)
	if key == "lock" and not options.get("auto_lock",{}).has("x"): place("auto_lock")

func stick_at(point: Vector2) -> String:
	return "move" if point.x < hud.size.x*0.5 else "aim"
