extends Button

const FLASH_SECONDS := 0.18
# Icons include variable transparent margins. Cache their horizontal ink bounds once.
static var spans := {}

@onready var picture: TextureRect = $Icon
@onready var ammo_label: Label = $Ammo
@onready var fill_material: ShaderMaterial = picture.material
var current_actor := 0
var current_slot := -1
var weapon_id := ""
var fill := -1.0
var recovering := false
var unavailable := false
var flash_left := 0.0
var last_rounds := -1
var last_reserve := -1

@onready var badge := preload("res://scripts/ui/weapon_mode_badge.gd").new()

func _ready():
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(badge)
	badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	badge.hide()

func _set_icon(path: String) -> void:
	picture.texture = load(path) if not path.is_empty() else null
	if picture.texture == null: return
	if not spans.has(path):
		var image := picture.texture.get_image()
		var rect := image.get_used_rect()
		spans[path] = Vector2(rect.position.x, rect.end.x) / float(image.get_width())
	fill_material.set_shader_parameter("span", spans[path])

# Both the radial selector and the fixed cards read the live slot, including
# reserve replenishment and shared ammunition on multi-barrel weapons.
static func ammo_counts(actor, slot:int) -> Vector2i:
	var arsenal = actor.arsenal
	var rounds := int(actor.ammo[slot])
	var reserve := int(arsenal.reserves[slot])
	if slot == arsenal.resource_slot:
		return Vector2i(rounds,maxi(1,actor.capacity(slot)))
	if arsenal.plans[slot].reserve_feed:
		return Vector2i(rounds+reserve,maxi(1,arsenal.plans[slot].reserve_limit))
	return Vector2i(rounds,reserve)

static func ammo_text(actor, slot:int, counts:Vector2i) -> String:
	var plan = actor.arsenal.plans[slot]
	if slot != actor.arsenal.resource_slot and (not plan.ranged or actor.weapon_data(slot).get("type","") in ["melee","welder"]):
		return "∞"
	return "%d/%d" % [counts.x,counts.y]

func update_weapon(actor, slot: int, delta: float) -> void:
	var arsenal = actor.arsenal
	if slot < 0 or slot >= arsenal.plans.size() or slot >= actor.ammo.size():
		_clear()
		return
	var data: Dictionary = actor.weapon_data(slot)
	var id := str(data.get("id", "none"))
	if id == "none":
		_clear()
		return
	var changed: bool = current_actor != actor.get_instance_id() or current_slot != slot or weapon_id != id
	if changed:
		current_actor = actor.get_instance_id()
		current_slot = slot
		weapon_id = id
		disabled = false
		$Empty.hide()
		tooltip_text = str(data.get("name", ""))
		_set_icon(str(data.get("icon", "")))

	var mode := preload("res://scripts/core/cannon_modes.gd").current(data)
	if changed or mode!=badge.mode:
		badge.set_mode(mode)
		picture.offset_left = 24 if mode>=0 else 8
		if mode>=0:
			tooltip_text = tr(str(data.name))+" · "+tr(["平射","曲射","AF","蓄力"][mode])
	var plan = arsenal.plans[slot]
	var tool: bool = data.get("type") == "welder"
	var melee: bool = not plan.ranged or data.get("type", "") == "melee"
	var counts := ammo_counts(actor,slot)
	var rounds := counts.x
	var reserve := counts.y
	var capacity := maxi(1, actor.capacity(slot))
	var progress := 1.0
	var busy := false
	if slot == arsenal.resource_slot:
		progress = float(rounds)/capacity
	elif tool:
		progress = 1.0
	elif melee:
		var remaining := float(arsenal.weapon_ready[slot])
		# Equipping a weapon also writes its switch delay into weapon_ready.
		busy = remaining > 0.0 and (slot != actor.slot or remaining > arsenal.switch_remaining)
		if busy:
			var duration := float(data.get("recovery", data.get("tuning", {}).get("interval", 0.75)))
			progress = 1.0 - remaining / maxf(0.01, duration)
	elif plan.reserve_feed or arsenal.locked[slot]:
		busy = arsenal.locked[slot]
		# The icon tracks available heat capacity. The label tracks the finite supply.
		progress = 1.0 - float(arsenal.heats[slot]) / 100.0 if rounds > 0 or busy else 0.0
	elif arsenal.reloads[slot] > 0:
		busy = true
		progress = 1.0 - float(arsenal.reloads[slot]) / plan.reload_time
	else:
		progress = float(rounds) / capacity

	var fired := rounds < last_rounds
	if changed or rounds != last_rounds or reserve != last_reserve:
		ammo_label.text = ammo_text(actor,slot,counts)
		if slot == arsenal.resource_slot:
			tooltip_text = tr("资源量")+" "+ammo_label.text
		last_rounds = rounds
		last_reserve = reserve

	var was_unavailable := unavailable
	unavailable = arsenal.damage_blocked(slot)
	if unavailable:
		progress = 0.0
		busy = true
	var flashing := flash_left > 0.0
	if changed or busy or was_unavailable or (not melee and fired):
		flash_left = 0.0
	elif recovering and progress >= 1.0:
		flash_left = FLASH_SECONDS
	else:
		flash_left = maxf(0.0, flash_left - delta)
	progress = clampf(progress, 0.0, 1.0)
	if progress != fill:
		fill = progress
		fill_material.set_shader_parameter("fill", fill)
	if recovering != busy:
		recovering = busy
		fill_material.set_shader_parameter("recovering", busy)
	if flashing != (flash_left > 0.0):
		fill_material.set_shader_parameter("flash", flash_left > 0.0)

func _clear() -> void:
	badge.set_mode(-1)
	if disabled: return
	disabled = true
	$Empty.text = "未装备副武器" if name == "Secondary" else "未装备主武器"
	$Empty.show()
	current_slot = -1
	tooltip_text = ""
	picture.texture = null
	ammo_label.text = "—"
