extends Node2D
var ground_pass := false
var last_draw_clock := -INF
var last_particles_enabled := true
var world: WarBattleWorld
var textures: Dictionary = {}
var effect_specs:Dictionary={}
var durations:Dictionary={}
var ignitions: Dictionary = {}
func ignite(actor) -> void:
	if world.headless_worker:return
	if actor.motor.tank or actor.motor.vehicle_type in ["aircraft", "ship"] or actor.hp <= 0: return
	ignitions[actor.actor_id] = {"actor":actor,"birth":world.elapsed}
	queue_redraw()
func _ready() -> void: z_index = 0 if ground_pass else 400
func duration(id: String) -> float:
	if not durations.has(id):
		var data:Dictionary=Catalog.effects.get(id,{})
		durations[id]=maxf(0.001,float(data.get("duration",(float(data.get("endFrame",0))-float(data.get("startFrame",0))+1)/maxf(1,float(data.get("fps",1))))))
	return durations[id]
func render(id: String, point: Vector2, angle: float, age: float, opacity: float = 1.0) -> void:
	if not Catalog.effects.has(id): return
	var data: Dictionary = Catalog.effects[id]
	var path := str(data.get("texture", ""))
	if path.is_empty() or age < 0 or age >= duration(id): return
	if not textures.has(path): textures[path] = load(path)
	var tex: Texture2D = textures[path]
	var frame := mini(int(data.get("endFrame", 0)), int(data.get("startFrame", 0)) + int(age * float(data.get("fps", 1))))
	if not effect_specs.has(id):effect_specs[id]={"cell":Vector2(tex.get_width()/maxi(1,int(data.get("frames",1))),tex.get_height()),"duration":duration(id)}
	var cell:Vector2=effect_specs[id].cell
	var dimensions := cell * lerpf(float(data.get("scaleFrom", 1)), float(data.get("scaleTo", 1)), age / maxf(0.01, duration(id))) * 2.6
	var forward := float(data.get("offset", {}).get("y", 0)) + float(data.get("drift", 0)) * age
	var lateral := float(data.get("offset", {}).get("x", 0))
	var offset := Vector2(forward, lateral).rotated(angle) * 2.6
	if not world.presentation_contains(point + offset, dimensions.length() / 2): return
	draw_set_transform(point + offset, angle + deg_to_rad(float(data.get("rotation", 0)) + 90), Vector2(-1 if data.get("mirrorX", false) else 1, 1))
	var color := Color(1, 1, 1, float(data.get("alpha", 1))*opacity)
	if data.has("hueRotate"): color = Color.from_hsv(fmod(float(data.hueRotate) / 360.0 + 1, 1), 0.35, 1, color.a)
	if data.get("crossFade", false):
		var blend := fmod(age * float(data.get("fps", 1)), 1)
		var next := int(data.get("startFrame", 0)) if frame >= int(data.get("endFrame", 0)) else frame + 1
		draw_texture_rect_region(tex, Rect2(-dimensions / 2, dimensions), Rect2(Vector2(next * cell.x, 0), cell), Color(color, color.a * blend))
		color.a *= 1 - blend
	draw_texture_rect_region(tex, Rect2(-dimensions / 2, dimensions), Rect2(Vector2(frame * cell.x, 0), cell), color)
func effect_pose(effect: Dictionary) -> Transform2D:
	var attached:Dictionary=effect.get("attachment",{})
	if not attached.is_empty():
		var id:=int(attached.get("actor",-1))
		if id>=0 and id<world.actors.size():
			var actor=world.actors[id]
			return Transform2D(actor.facing,actor.position+actor.visual.position+Vector2(attached.get("offset",Vector2.ZERO)).rotated(actor.facing))
	return Transform2D(float(effect.angle),effect.position)

func _draw() -> void:
	for actor in world.actors:
		if not actor.presentation_active or actor.hp <= 0 or actor.silhouette or actor.abilities.active.get("type", "") != "overdrive": continue
		var id := "System_Red_Bot" if ground_pass else "System_Red_Top"
		render(id,actor.position+actor.visual.position,actor.facing,fmod(actor.abilities.age,duration(id)),0.64 if actor.submerged else 1.0)
	if ground_pass:
		draw_set_transform(Vector2.ZERO); return
	for ignition in ignitions.values():
		var actor = ignition.actor
		if is_instance_valid(actor) and actor.hp > 0 and actor.presentation_active and not actor.silhouette:
			render("Boost_Start", actor.position + actor.visual.position, actor.facing, world.elapsed - ignition.birth, 0.64 if actor.submerged else 1.0)
	for effect in world.effects:
		if effect.has("asset"):
			var pose:=effect_pose(effect)
			render(effect.asset, pose.origin, pose.get_rotation(), effect.duration - effect.life)
	for actor in world.actors:
		if not actor.presentation_active: continue
		var point: Vector2 = actor.position + actor.visual.position
		if not ground_pass and actor.emergency_return_remaining >= 0 and not actor.emergency_return_ready:
			draw_set_transform(Vector2.ZERO)
			var phase := actor.sim_time * 2.1
			var alpha := 0.55 + 0.25 * sin(actor.sim_time * TAU * 1.6)
			draw_circle(point, 67, Color(1.0, 0.37, 0.04, 0.055))
			draw_arc(point, 68, 0, TAU, 64, Color(1.0, 0.48, 0.12, alpha * 0.55), 2.0, true)
			for segment in range(3):
				var start := phase + float(segment) * TAU / 3.0
				draw_arc(point, 68, start, start + 0.55, 12, Color(1.0, 0.58, 0.16, alpha), 5.0, true)
		var time: float = world.elapsed
		if actor.hp > 0:
			if actor.invulnerable > 0: render("Protect_1", point, 0, fmod(time, duration("Protect_1")))
			if actor.burn_remaining > 0 or actor.abilities.active.get("type", "") == "overboost": render("Burned_1", point, 0, fmod(time * 0.5, duration("Burned_1")))
			if actor.stun_remaining > 0 and actor.visual.state_clip == "Common_Stun": render("Stun_1", point, 0, fmod(time, duration("Stun_1")))
			if actor.boost_exhausted: render("Smoke_1", point, 0, fmod(time, duration("Smoke_1")), 0.64 if actor.submerged else 1.0)
			var low: Dictionary = actor.model.presentation.get("lowHp", {})
			if actor.hp < actor.attributes.hp * float(low.get("threshold", 0.3)):
				var id := str(low.get("effect", "Smoke_1")); render(id, point, 0, fmod(time, duration(id)))
			for slot in [actor.arsenal.charge_slot, actor.arsenal.secondary_charge_slot]:
				if slot < 0: continue
				var weapon: Dictionary = actor.weapon_data(slot)
				var elapsed: float = actor.arsenal.charge if slot == actor.arsenal.charge_slot else actor.arsenal.secondary_charge
				var full: bool = elapsed >= float(weapon.get("chargeSeconds", 0)) and weapon.has("chargeFullEffect")
				var id := str(weapon.get("chargeFullEffect" if full else "chargeEffect", ""))
				var age := fmod(maxf(0, elapsed - float(weapon.get("chargeSeconds", 0))), duration(id)) if full else minf(2.999, elapsed / maxf(0.01, float(weapon.get("chargeSeconds", 1))) * 3)
				render(id, actor.visual.muzzle_position(slot) - Vector2(0, actor.elevation), actor.facing, age)
		elif not actor.exploded:
			var id := str(actor.model.presentation.get("deathElectricEffect", "Stun_1")); render(id, point, 0, fmod(time, duration(id)))
	for flame in world.projectile_system.flames:
		var id := str(flame.weapon.flame.effect)
		render(id, flame.position - Vector2(0, flame.owner.elevation), flame.owner.facing, fmod(float(flame.age), duration(id)))
	draw_set_transform(Vector2.ZERO)
func _process(_delta: float) -> void:
	for id in ignitions.keys():
		if world.elapsed - ignitions[id].birth >= duration("Boost_Start") or not is_instance_valid(ignitions[id].actor): ignitions.erase(id)
	if last_draw_clock != world.elapsed or last_particles_enabled != bool(Session.settings.particles) or world.actors.any(func(actor): return actor.emergency_return_remaining >= 0 and not actor.emergency_return_ready):
		last_draw_clock = world.elapsed
		last_particles_enabled = bool(Session.settings.particles)
		queue_redraw()
