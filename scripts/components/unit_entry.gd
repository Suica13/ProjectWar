extends RefCounted
const DROP := 2.0 / 1.5
const SETTLE := 0.0
const LAND_WAIT := 1.0
const FADE_IN := 0.5
const FADE_OUT := 0.5
const INTRO := DROP + LAND_WAIT + FADE_IN + FADE_OUT
static func cutin_alpha(elapsed: float) -> float:
	var age := elapsed - DROP - LAND_WAIT
	return clampf(age / FADE_IN, 0, 1) if age < FADE_IN else clampf(1 - (age - FADE_IN) / FADE_OUT, 0, 1)
static func present(actor, elapsed: float, height: float, delta: float = 1.0 / 60.0) -> void:
	actor.visual.shield_visible = actor.shield_hp > 0
	var t := clampf(elapsed / DROP, 0, 1)
	var elevation := 1 + (height - 1) * (1 - t) * (1 - 0.25 * t)
	var offset := -Vector2.from_angle(actor.facing) * 240 * pow(1 - t, 2)
	actor.visual.position = offset - Vector2(0, elevation)
	actor.visual.scale = Vector2.ONE * 2.6 * clampf(1 + (elevation - 1) * 0.008, 0.85, 1.65)
	actor.visual.boosting = elapsed >= 0 and t < 1; actor.visual.moving = actor.visual.boosting
	actor.visual.rotation = actor.facing
	actor.visual.advance_animation(delta)
	# Visible actors submit their pose once in GMVisual._process, including during entry.
static func reset(actor) -> void:
	actor.visual.position = Vector2(0, -actor.elevation)
	actor.visual.scale = Vector2.ONE * 2.6 * clampf(1 + (actor.elevation - 1) * 0.008, 0.85, 1.65)
	actor.visual.boosting = false; actor.visual.moving = false