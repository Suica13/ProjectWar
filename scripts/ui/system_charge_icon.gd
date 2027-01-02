extends Control
## A square in the vitals skill row. Timers are owned by the actor, including on clients.
const FLASH_SECONDS := 0.32
const CAPTION_SIZE := 18
var icon: Texture2D
var actor_id := 0
var skill_id := ""
var caption := ""
var fraction := 0.0
var flash := 0.0
var cooling := false
var active := false

func refresh(actor, delta: float) -> void:
	var skills = actor.abilities
	var running: bool = not skills.active.is_empty()
	var spec: Dictionary = skills.active if running else skills.system_spec()
	if spec.is_empty(): spec = skills.ejection_spec
	visible = actor.hp > 0 and not spec.is_empty()
	if not visible:
		actor_id = 0
		return
	var changed: bool = actor_id != actor.get_instance_id() or skill_id != spec.id
	if changed:
		actor_id = actor.get_instance_id()
		skill_id = spec.id
		var file := str(spec.get("icon", ""))
		icon = load(file) if not file.is_empty() and ResourceLoader.exists(file) else null
		flash = 0.0
		cooling = false
	var waiting: bool = not running and skills.cooldown != 0.0
	# Show timer readiness even during a burst or hit stun. Neither restarts the timer.
	var number := "OK"
	var cover := 0.0
	if running:
		number = str(ceili(skills.remaining))
	elif skills.cooldown < 0.0:
		number = tr("维修")
		cover = 1.0
	elif waiting:
		number = str(ceili(skills.cooldown))
		cover = clampf(skills.cooldown / maxf(0.01, float(spec.get("cooldown", 30))), 0, 1)
	if cooling and not waiting and not running:
		flash = FLASH_SECONDS
	if flash > 0:
		flash = maxf(0.0, flash - delta)
		changed = true
	if changed or caption != number or active != running or fraction != cover:
		caption = number
		fraction = cover
		active = running
		queue_redraw()
	cooling = waiting

func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO, size)
	draw_rect(bounds, Color("071821df"))
	if icon:
		draw_texture_rect(icon, bounds.grow(-2), false)
	if fraction > 0.0:
		var height := size.y * fraction
		draw_rect(Rect2(0, size.y - height, size.x, height), Color("64686ea4"))
	var tint := Color("ffe688") if active else (Color("86ffca") if caption == "OK" else Color.WHITE)
	draw_rect(bounds.grow(-0.5), Color("7bbaca") if cooling else tint, false, 1.0)
	if flash > 0:
		draw_rect(bounds, Color(1, 0.95, 0.62, 0.85 * flash / FLASH_SECONDS))
	var font := get_theme_default_font()
	var baseline := (size.y + font.get_ascent(CAPTION_SIZE) - font.get_descent(CAPTION_SIZE)) * 0.5
	var text_at := Vector2(0, roundf(baseline))
	draw_string_outline(font, text_at, caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, CAPTION_SIZE, 4, Color("00101b"))
	draw_string(font, text_at, caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, CAPTION_SIZE, tint)
