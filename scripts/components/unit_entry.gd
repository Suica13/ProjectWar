extends RefCounted
const DROP := 2.0 / 1.5
const SETTLE := 0.0
const LAND_WAIT := 1.0
const FADE_IN := 0.5
const FADE_OUT := 0.5
# Only the opening deployment shares this extra cinematic time. Ordinary
# respawns, reinforcements and recalls use DROP directly.
const LAUNCH := 2.85
const INTRO := LAUNCH + DROP + LAND_WAIT + FADE_IN + FADE_OUT

# Resolve direction once at spawn. Replicas and the cinematic use the
# same facing as the descent, even when the two armies swap map sides.
static func initial_facing(city: Dictionary, team: int, base_id: String, landing: Vector2) -> float:
	var source := landing.x
	var nearest := INF
	for base in city.bases:
		if int(base.owner) != team: continue
		if str(base.id) == base_id:
			source = base.x
			break
		var distance := landing.distance_squared_to(Vector2(base.x, base.y))
		if distance < nearest:
			source = base.x
			nearest = distance
	var center := float(city.width) * 0.5
	if is_equal_approx(source, center): return 0.0 if team == 0 else PI
	return 0.0 if source < center else PI

static func drop_age(intro_age: float) -> float:
	return maxf(0.0, intro_age - LAUNCH)

static func cutin_alpha(elapsed: float) -> float:
	var age := elapsed - DROP - LAND_WAIT
	return clampf(age / FADE_IN, 0, 1) if age < FADE_IN else clampf(1 - (age - FADE_IN) / FADE_OUT, 0, 1)
static func present(actor, elapsed: float, height: float, delta: float = 1.0 / 60.0) -> void:
	actor.visual.shield_visible = actor.shield_hp > 0
	var t := clampf(elapsed / DROP, 0, 1)
	var elevation := 1 + (height - 1) * (1 - t) * (1 - 0.25 * t)
	var offset := -Vector2.from_angle(actor.facing) * 240 * pow(1 - t, 2)
	actor.visual.position = offset - Vector2(0, elevation)
	actor.visual.scale = Vector2.ONE * actor.visual.scale_at_height(elevation)
	actor.visual.boosting = elapsed >= 0 and t < 1; actor.visual.moving = actor.visual.boosting
	actor.visual.rotation = actor.facing
	actor.visual.advance_animation(delta)
	# Visible actors submit their pose once in GMVisual._process, including during entry.
static func reset(actor) -> void:
	actor.visual.position = Vector2(0, -actor.elevation)
	actor.visual.scale = Vector2.ONE * actor.visual.scale_at_height(actor.elevation)
	actor.visual.boosting = false; actor.visual.moving = false