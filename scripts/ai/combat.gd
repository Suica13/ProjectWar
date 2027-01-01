extends RefCounted
const Launcher=preload("res://scripts/core/launcher_rules.gd")
# Weapon capabilities, not unit IDs, select the combat policy.
const SNIPER_DISTANCE_RATIO := 0.82
const ARTILLERY_DISTANCE_RATIO := 0.78
# Scale only the AI sniper advantage over ordinary fire. Player dispersion
# and authored weapon stats remain unchanged.
const SNIPER_PRECISION := 0.75
const ORDINARY_AIM_ERROR_DEGREES := 3.5
const SNIPER_AIM_ERROR_DEGREES := ORDINARY_AIM_ERROR_DEGREES - (ORDINARY_AIM_ERROR_DEGREES - 0.35) * SNIPER_PRECISION
const SNIPER_LEAD := 0.65 + (0.9 - 0.65) * SNIPER_PRECISION
static func sniper(w:Dictionary)->bool:
	return w.get("category","")=="sniper" or str(w.get("template","")).begins_with("sniper_")
static func reach(w:Dictionary)->float:
	return float(w.get("mortar",w.get("tuning",{})).get("range",150))
static func minimum_range(w:Dictionary)->float:
	return Launcher.mortar_min(w.mortar) if w.has("mortar") else 0.0
static func operable(actor: WarCombatActor, index: int) -> bool:
	var w := actor.arsenal.active_weapons[index]
	return not (actor.arsenal.damage_blocked(index) or w.get("disabled",false) or w.get("placeholder",false) or w.id=="none")

# Bits returned by WarAiDrive.read_stock. A blocked slot is zeroed by
# BattleAI.inventory before scoring, using the active weapon's part rules.
const ROUND := 1
const STOCK := 2

static func ready(actor: WarCombatActor, index: int, stock := PackedByteArray()) -> bool:
	if not stock.is_empty(): return (stock[index] & ROUND) != 0
	return operable(actor, index) and actor.arsenal.native_kernel.has_round(index)

static func aligned(actor:WarCombatActor,w:Dictionary,direction:Vector2,threshold:float)->bool:
	var mount:Dictionary=w.get("muzzle",{})
	if mount.has("mounts") and not mount.mounts.is_empty():mount=mount.mounts[0]
	var angle:float=actor.facing+float(actor.turret_angles.get(mount.get("bone",""),0))
	return Vector2.from_angle(angle).dot(direction.normalized())>threshold
static func select(ai, actor: WarCombatActor, state: Dictionary, target: WarCombatActor, distance: float, personality: int) -> int:
	capture(ai, actor, state, target, target.position, false, personality, distance)
	ai.world.spatial.native_grid.resolve_plans()
	return int(actor.arsenal.native_kernel.planned_order(state).slot)

static func wants_fire(actor: WarCombatActor, index: int, clear: bool, distance: float, secondary := false, stock := PackedByteArray()) -> bool:
	return clear and actor.arsenal.native_kernel.ai_trigger(index, distance, secondary, ready(actor,index,stock), actor.arsenal.lock_progress[index])

static func artillery_safe(ai,actor:WarCombatActor,w:Dictionary,point:Vector2)->bool:
	if point.x<0 or point.y<0 or point.x>Session.city.width or point.y>Session.city.height:return false
	if not w.has("airBomb") and actor.position.distance_squared_to(point)>reach(w)*reach(w):return false
	var radius:=float(w.get("explosionRadius",w.get("mortar",{}).get("blastRadius",156)))+float(w.get("mortar",{}).get("radius",0))+WarCombatActor.RADIUS
	return not ai.world.spatial.native_grid.ally_in_blast(point,radius,actor.team)
# Only the scene knows about custom collision shapes, height maps and turrets.
# Capture all rays before submitting the ordered round to C#.
static func capture(ai, actor: WarCombatActor, state: Dictionary, target, destination: Vector2, retreat: bool, personality: int, distance := -1.0) -> Dictionary:
	if target == null: return {}
	var visible: bool = ai.in_sight(actor,target)
	var open: bool = visible and ai.StructureCombat.clear_corridor(ai, actor.position, target.position)
	var hit: Dictionary = ai.StructureCombat.obstacle(ai, actor, target.position, false) if visible and not open else {}
	var direct := visible and hit.is_empty()
	var blocked: bool = direct and not open and not ai.world.line_clear(actor.position,target.position)
	actor.arsenal.native_kernel.request_plan(ai.world.spatial.native_grid, target.state_kernel, ai.inventory(actor),
		actor.turret_angles, actor.arsenal.lock_progress, destination, personality, ai.world.elapsed,
		float(state.get("weapon_until",0)), retreat, visible, ai.world.elapsed >= float(state.get("fire_after",0)),
		direct, blocked, actor.UnitEnvironment.airborne(target), actor.UnitEnvironment.melee_contact(actor,target),
		actor.motor.speeds[6], actor.motor.speeds[0], ai.Navigation.space_drag(actor) if actor.in_space else 0.0,
		Vector2(Session.city.width,Session.city.height), actor.position.distance_to(target.position) if distance < 0 else distance)
	return hit

static func plan(ai, actor: WarCombatActor, state: Dictionary, target, destination: Vector2, retreat: bool, personality: int) -> Dictionary:
	var hit := capture(ai, actor, state, target, destination, retreat, personality)
	ai.world.spatial.native_grid.resolve_plans()
	return actor.arsenal.native_kernel.route_plan(ai, state, target, destination, hit)
