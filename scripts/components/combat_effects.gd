extends Node2D
const BeamBatch = preload("res://scripts/components/beam_batch.gd")
var flashes: BeamBatch
const Burning = preload("res://scripts/rendering/burning_fx.gd")
var flames: Burning
var ground_pass := false
var systems: Array[WarCombatActor] = []
var bodies: Array[WarCombatActor] = []
# Same bit order as WarUnitState.BodyChannels. Read only the animation
# parameters of effects the managed presentation pass found on this body.
enum Body {
	RECALL = 1, DYING = 2, TACKLE = 4, CLASH = 8, PROTECTION = 16,
	FIRE = 32, OVERBOOST = 64, BACKPACK = 128, STUN = 256, EXHAUSTED = 512,
	LOW_HP = 1024, GATHERING = 2048, CHARGING = 4096,
}
var body_channels := PackedInt32Array()
var drew_effects := true
var last_draw_clock := -INF
var last_particles_enabled := true
var world: WarBattleWorld
var textures: Dictionary = {}
var effect_specs:Dictionary={}
var durations:Dictionary={}
var ignitions: Dictionary = {}
func ignite(actor) -> void:
	if world.headless_worker:return
	if actor.on_foot() or actor.motor.tank or actor.motor.vehicle_type in ["aircraft", "ship"] or actor.hp <= 0: return
	ignitions[actor.actor_id] = {"actor":actor,"birth":world.elapsed}
	invalidate()
func _ready() -> void:
	material = preload("res://shaders/unlit_canvas.tres")
	z_index = 0 if ground_pass else 400
	# The top pass schedules both halves of the same overdrive effect.
	if ground_pass: set_process(false)
	elif not world.headless_worker:
		flashes = BeamBatch.new()
		add_child(flashes)
		flames = Burning.new()
		add_child(flames)
func duration(id: String) -> float:
	if not durations.has(id):
		var data:Dictionary=Catalog.effects.get(id,{})
		durations[id]=maxf(0.001,float(data.get("duration",(float(data.get("endFrame",0))-float(data.get("startFrame",0))+1)/maxf(1,float(data.get("fps",1))))))
	return durations[id]
# Each effect instance only varies in position, age and opacity. Compile the
# sheet layout and authored parameters once per effect type in this battle.
class EffectSpec:
	var texture: Texture2D
	var cell: Vector2
	var first: int
	var last: int
	var fps: float
	var duration: float
	var scale_from: float
	var scale_to: float
	var forward: float
	var lateral: float
	var drift: float
	var rotation: float
	var mirror: Vector2
	var tint := Color.WHITE
	var cross_fade: bool
	var light_tint := Color.TRANSPARENT

	func _init(id: String, data: Dictionary, sheet: Texture2D, lifetime: float):
		# Authored cels still used by buildings, shields and legacy weapons.
		if id.begins_with("Explosion_") or id.contains("_Fire_") or id.contains("_Hit_") or id.contains("_Exp_"):
			light_tint = BeamBatch.FIRE
			if id.contains("Water"): light_tint = Color("96dfff")
			elif id.contains("Space"): light_tint = Color("ff85bd")
			for key in BeamBatch.COLORS:
				if id.contains(key): light_tint = BeamBatch.COLORS[key]; break
		texture = sheet
		cell = Vector2(sheet.get_width()/maxi(1,int(data.get("frames",1))),sheet.get_height())
		first = int(data.get("startFrame",0))
		last = int(data.get("endFrame",0))
		fps = float(data.get("fps",1))
		duration = lifetime
		scale_from = float(data.get("scaleFrom",1))
		scale_to = float(data.get("scaleTo",1))
		var offset: Dictionary = data.get("offset",{})
		forward = float(offset.get("y",0))
		lateral = float(offset.get("x",0))
		drift = float(data.get("drift",0))
		rotation = deg_to_rad(float(data.get("rotation",0))+90)
		mirror = Vector2(-1,1) if data.get("mirrorX",false) else Vector2.ONE
		if data.has("hueRotate"):
			tint = Color.from_hsv(fmod(float(data.hueRotate)/360.0+1,1),0.35,1)
		tint.a = float(data.get("alpha",1))
		cross_fade = data.get("crossFade",false)

func prepare_sheet(id: String, sheet: Texture2D) -> EffectSpec:
	var data: Dictionary = Catalog.effects[id]
	textures[data.texture] = sheet
	var spec := EffectSpec.new(id, data, sheet, duration(id))
	effect_specs[id] = spec
	return spec

func render(id: String, point: Vector2, angle: float, age: float, opacity: float = 1.0, size_factor: float = 1.0) -> void:
	var spec: EffectSpec = effect_specs.get(id)
	if spec == null:
		if not Catalog.effects.has(id): return
		var data: Dictionary = Catalog.effects[id]
		var path := str(data.get("texture",""))
		if path.is_empty(): return
		spec = prepare_sheet(id, textures[path] if textures.has(path) else load(path))
	if age < 0 or age >= spec.duration: return
	var dimensions := spec.cell * size_factor * lerpf(spec.scale_from,spec.scale_to,age/maxf(0.01,spec.duration)) * 2.6
	var center := point + Vector2(spec.forward + spec.drift*age,spec.lateral).rotated(angle)*2.6
	if not world.presentation_contains(center, dimensions.length()/2): return
	if flashes and flashes.darkness > 0 and spec.light_tint.a > 0:
		flashes.cast_glow(center,spec.light_tint,clampf(dimensions.length()*0.65,76,300),1.35*opacity*(1.0-smoothstep(0,0.65,age/spec.duration)))
	draw_set_transform(center,angle+spec.rotation,spec.mirror)
	var frame := mini(spec.last,spec.first+int(age*spec.fps))
	var rect := Rect2(-dimensions/2,dimensions)
	var color := Color(spec.tint,spec.tint.a*opacity)
	if spec.cross_fade:
		var blend := fmod(age*spec.fps,1)
		var next := spec.first if frame>=spec.last else frame+1
		draw_texture_rect_region(spec.texture,rect,Rect2(Vector2(next*spec.cell.x,0),spec.cell),Color(color,color.a*blend))
		color.a *= 1-blend
	draw_texture_rect_region(spec.texture,rect,Rect2(Vector2(frame*spec.cell.x,0),spec.cell),color)

func effect_pose(effect: Dictionary) -> Transform2D:
	var attached:Dictionary=effect.get("attachment",{})
	if not attached.is_empty():
		var id:=int(attached.get("actor",-1))
		if id>=0 and id<world.actors.size():
			var actor=world.actors[id]
			return Transform2D(actor.facing,actor.position+actor.visual.position+Vector2(attached.get("offset",Vector2.ZERO)).rotated(actor.facing))
	return Transform2D(float(effect.angle),effect.position)

# Read the currently drawn gun without re-evaluating the rig from _draw.
# A remote launch can arrive before the corresponding weapon swap.
func rotary_pose(effect: Dictionary) -> Transform2D:
	var fallback := Transform2D(effect.angle, effect.position)
	var id := int(effect.attachment.get("actor",-1))
	if id < 0 or id >= world.actors.size(): return fallback
	var actor = world.actors[id]
	var slot := int(effect.attachment.get("slot",-1))
	if actor.hp <= 0 or not actor.presentation_active or slot < 0 or slot >= actor.model.weapons.size(): return fallback
	var rotor = actor.visual.rotor
	if rotor != null and rotor.slot == slot and rotor.visible and rotor.get_parent().visible:
		var front: Vector2 = rotor.to_global(rotor.tip)
		if front.distance_squared_to(effect.position) < 10000.0:
			return Transform2D(rotor.global_rotation - PI * 0.5, front)
	var weapon: Dictionary = actor.model.weapons[slot]
	var muzzle: Dictionary = weapon.get("muzzle", {})
	if not muzzle.get("mounts", []).is_empty(): muzzle = muzzle.mounts[0]
	var sprite: Sprite2D = actor.visual.sprites.get(actor.visual.muzzle_layer(weapon,muzzle))
	if sprite == null or not sprite.visible or not muzzle.has("point"): return fallback
	var tip := sprite.to_global(Vector2(muzzle.point.x, muzzle.point.y))
	if tip.distance_squared_to(effect.position) > 10000.0: return fallback
	return Transform2D(sprite.global_rotation - PI * 0.5, tip)

func _draw() -> void:
	if flashes != null:
		# Impact layers belong above the struck armour, including the near
		# edge of a broad irradiation beam. Reuse the existing effect batch.
		var beams = world.projectile_system.irradiation
		# One destruction per world event at most. Regular flash capacity grows
		# from the emitted prefix and burning only sees filtered body emitters.
		flashes.begin(world.effects.size())
		flames.begin(bodies.size() * (1 + Burning.HULL_EMBERS))
		if not beams.streams.is_empty(): beams.submit_impacts(flashes)
	for actor in systems:
		var id := "System_Red_Bot" if ground_pass else "System_Red_Top"
		render(id,actor.position+actor.visual.position,actor.facing,fmod(actor.abilities.age,duration(id)),0.64 if actor.submerged else 1.0)
	if ground_pass:
		draw_set_transform(Vector2.ZERO); return
	var particles := bool(Session.settings.particles)
	var view := world.render_rect
	for ignition in ignitions.values():
		var actor = ignition.actor
		if is_instance_valid(actor) and actor.hp > 0 and actor.presentation_active and not actor.silhouette:
			var age: float = world.elapsed - ignition.birth
			var strength := (0.46 if actor.submerged else 0.78) * (1.0 - smoothstep(0.09, 0.48, age))
			if strength > 0.0:
				var nozzle: Transform2D = world.propulsion_fx.ignition_frame(actor)
				render("Boost_Start", nozzle.origin, nozzle.get_rotation(), age, strength)
	for effect: Dictionary in world.effects:
		if effect.has("asset"):
			var pulse: BeamBatch.Pulse = effect.get("pulse")
			if pulse != null and pulse.kind != 0 and flashes != null:
				if not view.has_area() or view.intersects(pulse.bounds):
					flashes.submit_pulse(pulse, effect.duration - effect.life, particles)
				continue
			# Preserve the authored railgun and special launch animations.
			if flashes != null and effect.asset in ["Railgun_Fire_1", "Railgun_Fire_1_Yellow"]:
				flashes.spill(effect.position, effect.duration - effect.life)
			if effect.has("attachment") and not effect.attachment.is_empty():
				if effect.attachment.has("ship_burst"):
					# Original LargeUnitDie_1 scale 3 -> 2, on the shared 4 -> 3 sheet.
					var t: float = 1.0 - effect.life/effect.duration
					if flashes != null and effect.asset == "Explosion_Space_1":
						flashes.destruction(effect.position,t,2,particles,true,effect.angle)
					else:
						render(effect.asset,effect.position,effect.angle,effect.duration-effect.life,1.0,(3.0-t)/(4.0-t))
					continue
				if flashes != null and effect.attachment.has("destruction"):
					flashes.destruction(effect.position, 1.0 - effect.life / effect.duration, effect.attachment.destruction, particles)
					continue
				if flashes != null and effect.attachment.has("reaction"):
					flashes.reaction(effect_pose(effect).origin, 1.0 - effect.life / effect.duration, effect.attachment.reaction, particles)
					continue
				if flashes != null and effect.attachment.has("shield_block"):
					flashes.block(effect.position - Vector2(0, effect.attachment.get("elevation", 0)), effect.angle, effect.duration - effect.life, particles)
					if effect.attachment.get("block_only", false): continue
				if flashes != null and (effect.attachment.has("shell_flash") or effect.attachment.has("shell_hit")):
					if effect.attachment.get("shell_flash",0) == BeamBatch.ROTARY_FLASH:
						var gun := rotary_pose(effect)
						flashes.shell(gun.origin, gun.get_rotation(), effect.duration - effect.life, effect.attachment, particles)
						continue
					flashes.shell(effect.position - Vector2(0, effect.attachment.get("elevation", 0)), effect.angle, effect.duration - effect.life, effect.attachment, particles)
					continue
				if flashes != null and effect.attachment.has("beam_end"):
					flashes.impact(effect.position, effect.angle, effect.duration - effect.life, effect.attachment, particles)
					continue
				if flashes != null and effect.attachment.has("bolt_tint"):
					flashes.flash(effect.position, effect.angle, effect.duration - effect.life,
						effect.attachment.bolt_tint, effect.asset.ends_with("_S"), particles, effect.attachment.get("heavy", false))
					continue
				var pose := effect_pose(effect)
				render(effect.asset,pose.origin,pose.get_rotation(),effect.duration-effect.life,effect.attachment.get("opacity",1.0))
			else:
				render(effect.asset,effect.position,effect.angle,effect.duration-effect.life)
	var time: float = world.elapsed
	for index in bodies.size():
		var actor := bodies[index]
		if not is_instance_valid(actor) or not actor.presentation_active: continue
		var channels := body_channels[index]
		var point: Vector2 = actor.position + actor.visual.position
		if flashes != null and channels & (Body.TACKLE | Body.CLASH):
			if channels & Body.TACKLE:
				flashes.tackle(point, actor.tackle_direction, actor.tackle_remaining, particles)
			if channels & Body.CLASH and not actor.clash.is_empty() and actor.clash.side == 1:
				var pair: Dictionary = actor.clash.record
				var other: Vector2 = pair.b.position + pair.b.visual.position
				flashes.clash(point.lerp(other, 0.5), point.angle_to_point(other), pair.elapsed, particles)
		if channels & Body.RECALL:
			draw_set_transform(Vector2.ZERO)
			var phase := actor.sim_time * 2.1
			var alpha := 0.55 + 0.25 * sin(actor.sim_time * TAU * 1.6)
			draw_circle(point, 67, Color(1.0, 0.37, 0.04, 0.055))
			draw_arc(point, 68, 0, TAU, 64, Color(1.0, 0.48, 0.12, alpha * 0.55), 2.0, true)
			for segment in range(3):
				var start := phase + float(segment) * TAU / 3.0
				draw_arc(point, 68, start, start + 0.55, 12, Color(1.0, 0.58, 0.16, alpha), 5.0, true)
		if channels & Body.DYING:
			if flashes != null: flashes.electrical(point,time + actor.actor_id,true,particles)
		else:
			if channels & Body.PROTECTION: render("Protect_1", point, 0, fmod(time, duration("Protect_1")))
			if channels & Body.FIRE and not actor.fog_hidden and actor.visible and flames != null:
				flames.attached(actor,point,time,particles)
			elif channels & Body.OVERBOOST: render("Burned_1", point, 0, fmod(time * 0.5, duration("Burned_1")))
			if flashes != null and channels & Body.BACKPACK:
				var rear := point - Vector2.from_angle(actor.facing) * 19.0
				flashes.electrical(rear, time + actor.actor_id, false, particles, true)
			elif flashes != null and channels & Body.STUN:
				flashes.electrical(point, time + actor.actor_id, false, particles)
			if channels & Body.EXHAUSTED: render("Smoke_1", point, 0, fmod(time, duration("Smoke_1")), 0.64 if actor.submerged else 1.0)
			if channels & Body.LOW_HP:
				var low: Dictionary = actor.model.presentation.get("lowHp", {})
				var id := str(low.get("effect", "Smoke_1")); render(id, point, 0, fmod(time, duration(id)))
			if flashes != null and channels & Body.GATHERING:
				flashes.gather(actor)
			if (channels & Body.CHARGING) == 0: continue
			for slot in [actor.arsenal.charge_slot, actor.arsenal.secondary_charge_slot]:
				if slot < 0: continue
				var weapon: Dictionary = actor.weapon_data(slot)
				if weapon.has("meleeCharge"): continue # Blade-local energy follows the live saber.
				var elapsed: float = actor.arsenal.charge if slot == actor.arsenal.charge_slot else actor.arsenal.secondary_charge
				if flashes != null and flashes.charge(actor, slot, elapsed, weapon): continue
				var full: bool = elapsed >= float(weapon.get("chargeSeconds", 0)) and weapon.has("chargeFullEffect")
				var id := str(weapon.get("chargeFullEffect" if full else "chargeEffect", ""))
				var age := fmod(maxf(0, elapsed - float(weapon.get("chargeSeconds", 0))), duration(id)) if full else minf(2.999, elapsed / maxf(0.01, float(weapon.get("chargeSeconds", 1))) * 3)
				for barrel in BeamBatch.charge_ports(weapon):
					render(id, actor.visual.displayed_muzzle(actor.visual.muzzle_position(slot, barrel)) - Vector2(0, actor.elevation), actor.facing, age)
	for flame in world.projectile_system.flames:
		var id := str(flame.weapon.flame.effect)
		render(id, flame.position - Vector2(0, flame.owner.elevation), flame.direction.angle(), fmod(float(flame.age), duration(id)))
	if flashes != null: flashes.finish()
	if flames != null: flames.finish()
	draw_set_transform(Vector2.ZERO)
# Physics can flush CanvasItem updates before idle processing. Invalidate
# here and submit once, after the last catch-up tick and network presentation.
func invalidate() -> void:
	last_draw_clock = -INF

func _process(_delta: float) -> void:
	if world.defer_transients: return
	var particles := bool(Session.settings.particles)
	if last_draw_clock == world.elapsed and last_particles_enabled == particles: return
	last_draw_clock = world.elapsed
	last_particles_enabled = particles
	if not ignitions.is_empty():
		for id in ignitions.keys():
			if world.elapsed - ignitions[id].birth >= duration("Boost_Start") or not is_instance_valid(ignitions[id].actor): ignitions.erase(id)
	var erase_previous := not systems.is_empty()
	body_channels = world.spatial.native_grid.body_emitters(bodies, systems)
	if erase_previous or not systems.is_empty():
		world.system_ground_fx.systems = systems
		world.system_ground_fx.queue_redraw()
	# Keep the final empty submission to retire the previous flash batch.
	var active: bool = not bodies.is_empty() or not systems.is_empty() or not ignitions.is_empty() or not world.effects.is_empty() \
		or not world.projectile_system.flames.is_empty() or not world.projectile_system.irradiation.streams.is_empty()
	if drew_effects or active: queue_redraw()
	drew_effects = active
