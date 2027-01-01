extends "res://tests/t2_special_weapons.gd"

const DT := 1.0/60.0

func ticks(count: int, slot: int, down: bool):
	for i in count:
		a.order_fire = down and slot == a.slot
		a.order_secondary = down and slot == a.secondary_slot
		a.arsenal.step(DT)
		a.visual.update_pose(DT)
		world.blade_trails.step(DT)
		world.advance_lifetimes(world.effects,DT,world.effect_pool)

func mount(id, key, kit_index=0):
	var slot = equip(id,key,kit_index)
	check(slot>=0 and slot in [a.slot,a.secondary_slot],id+" equipped "+key+" "+str([slot,a.slot,a.secondary_slot,a.model.main_slots]))
	a.order_secondary = false
	a.order_fire = false
	a.arsenal.reset()
	a.arsenal.switch_remaining = 0
	a.plate.modulate.a = 0.0
	hits.clear()
	a.set_fog(false,1,true)
	a.visual.update_pose(0.2)
	return slot

func place_target(point):
	var target = world.actors[1]
	target.configure(root.get_node("Session").default_config("RGM_79"))
	target.set_deployment_pending(false)
	target.entry_remaining = 0
	target.position = point
	target.hp = 200000
	target.shield_hp = 0
	target.invulnerable = 0
	target.set_fog(false,1,true)
	target.presentation_active = true
	target.visible = true
	target.visual.visible = true
	target.visual.shield_visible = false
	target.visual.update_pose(0.1)
	world.spatial.rebuild(world.actors)
	return target

func verify_magnum_hit(label: String):
	var impact = world.effects.filter(func(event):return event.get("attachment",{}).get("arc_impact",false))
	check(impact.size()==1,label+" one energy strike")
	if impact.size()!=1: return
	var fx = impact[0].attachment
	var layer = world.combat_fx.flashes
	var point = impact[0].position
	check(fx.contact and fx.stop and not fx.has("fireball"),label+" direct strike without splash")
	check(impact[0].duration>=0.5,label+" allow particle decay")
	for detail in [false,true]:
		layer.begin(2)
		layer.impact(point,0.65,0.08,fx,detail)
		check(layer.count==2,label+" tail and shock wave")
		# The dummy headless renderer does not retain per-instance GPU data.
		if DisplayServer.get_name()!="headless":
			var state = layer.batch.get_instance_custom_data(1)
			check(state.a==25 and state.b==float(detail),label+" contact particle setting")
		layer.begin(2)
		layer.impact(point,0.65,impact[0].duration,fx,detail)
		check(layer.count==0,label+" effect finished")
		layer.finish()
	var miss = fx.duplicate()
	miss.contact = false
	layer.begin(2)
	layer.impact(point,0.65,0.08,miss,true)
	check(layer.count==1,label+" no shock wave at range limit")
	layer.finish()

func verify_pass_through(label: String, projectile):
	var impacts = world.effects.filter(func(event):return event.get("attachment",{}).get("arc_impact",false))
	check(impacts.size()==1,label+" one passing contact")
	if impacts.size()!=1: return
	var impact = impacts[0]
	var fx = impact.attachment
	check(fx.contact and not fx.stop and not fx.has("fireball"),label+" piercing strike continues")
	var layer = world.combat_fx.flashes
	layer.begin(2)
	layer.impact(impact.position,0.65,0.08,fx,true)
	check(layer.count==1,label+" penetrating contact emits the shock wave without a second tail")
	layer.finish()
	check(projectile.hit_ordinal==1 and projectile in world.projectile_system.active,label+" first hit keeps bolt live")

func run():
	preload("res://scripts/training/training_session.gd").prepare()
	world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	root.get_node("Session").settings.particles = true
	beams = world.projectile_system.irradiation
	a = world.player
	source = Vector2(1830,1500)
	world.camera.position = source
	world.render_rect = Rect2(source-Vector2(1800,1200),Vector2(3600,2400))
	a.fired.connect(func(_actor,origin,dir,weapon): hits.append(weapon))
	var slot = mount("MA_08","ZN_MA_08_AA_BeamCannon")
	ticks(20,slot,true)
	ticks(3,slot,false)
	check(hits.size()==1 and beams.streams.size()==14,"one trigger, 14 rays "+str([hits.size(),beams.streams.size()]))
	if beams.streams.size()==14:
		var origins = {}
		for ray in beams.streams:
			origins[ray.muzzle] = true
			check(is_equal_approx(ray.angle,a.facing+deg_to_rad(ray.weapon.irradiation.angles[ray.barrel])),"radial angle")
		check(origins.size()==14,"independent emitters "+str(origins.size()))
		var rear = beams.streams[13]
		var target = place_target(rear.muzzle+Vector2.from_angle(rear.angle)*800)
		var impacts = []
		var record = func(_actor,event,info):
			if event=="hit": impacts.append(info)
		target.feedback.connect(record)
		advance(0.413)
		await capture("t2-waist-launch",source,1.05)
		advance(0.127)
		var damage_sum = 0
		var dp_sum = 0
		for pulse in rear.pulses:
			if pulse.damaging:
				var payload = beams._short_pulse(rear,pulse)
				damage_sum+=payload.damageComponents.beam
				dp_sum+=payload.damageProfile.direct.dp
		check(damage_sum==3000 and dp_sum==150,"per-emitter total "+str([damage_sum,dp_sum]))
		check(target.hp==200000,"rear target safe before pulse arrival")
		await capture("t2-waist",source,0.65)
		advance(0.15)
		await capture("t2-waist-late",source,0.48)
		advance(1.65)
		target.feedback.disconnect(record)
		check(target.hp<200000 and impacts.size()==3,"rear emitter pulses "+str(impacts))
		check(beams.streams.is_empty(),"all rays retired")
	# Change only the live fixture's gun. The template must also work without
	# a turret array, a full-charge payload or an authored damageProfile.
	var gm = root.get_node("Catalog").entries.filter(func(entry):return entry.id=="RGM_79")[0]
	slot = mount("RGM_79","EF_BeamSprayGun",gm.kits.find_custom(func(kit):return kit.id=="beam_spray"))
	var gun = a.weapon_data(slot).duplicate(true)
	gun.shortBeam = {"enabled":true,"width":13,"ticks":3,"duration":0.12,"warningSeconds":0.1}
	gun.erase("damageProfile")
	gun.nativePayload = {"DpDamage":100}
	gun = preload("res://scripts/core/launcher_rules.gd").normalize(gun)
	a.arsenal.active_weapons[slot] = gun
	a.arsenal.plans[slot] = load("res://scripts/components/weapon_controller.gd").SlotPlan.new(gun,0)
	check(a.arsenal.trigger(slot),"short beam gun fired")
	ticks(22,slot,false)
	check(beams.streams.size()==1 and hits.size()==1 and world.projectile_system.active.is_empty(),"one short ray on a normal beam gun")
	if beams.streams.size()==1:
		advance(0.215)
		var ray = beams.streams[0]
		var damage = 0
		var dp = 0
		for p in ray.pulses:
			if not p.damaging: continue
			var packet = beams._short_pulse(ray,p)
			damage += packet.damageComponents.beam
			dp += packet.damageProfile.direct.dp
		check(ray.width==13 and damage==gun.damageComponents.beam and dp==100,"template preserves gun damage and DP "+str([damage,dp]))
	advance(2.5)
	check(beams.streams.is_empty() and not is_finite(a.arsenal.stream_heading),"short shot releases the actor")
	for item in [["RX_78GP03D","EF_RX_78GP03D_BeamCannon"],["AMX_002","ZN_AMX_002_BeamCannon"],["MA_08","ZN_MA_08_BeamCannon"]]:
		slot = mount(item[0],item[1])
		check(a.arsenal.trigger(slot),item[0]+" fired")
		ticks(22,slot,false)
		var shots = world.projectile_system.active
		check(beams.streams.is_empty() and hits.size()==1 and shots.size()==1,item[0]+" single bolt "+str([hits.size(),shots.size()]))
		if shots.size()==1:
			var p = shots[0]
			check(p.bolt_magnum and p.bolt_heavy and p.bolt_scale.y>2.4 and p.weapon.damageComponents.beamAP==4500,item[0]+" large pulse")
			var flashes = world.effects.filter(func(event):return event.get("attachment",{}).get("magnum",false))
			check(flashes.size()==1,item[0]+" one pressure flash")
			if flashes.size()==1:
				var ring = flashes[0].pulse
				check(ring.kind==24 and ring.transform.origin.distance_to(p.bolt_origin)<0.1,item[0]+" rings anchored to muzzle")
				check(ring.tint.is_equal_approx(p.bolt_tint),item[0]+" flash inherits bolt colour")
			var target = place_target(p.position+p.direction*880)
			for i in 13:
				world.projectile_system.step(DT)
				world.advance_lifetimes(world.effects,DT,world.effect_pool)
				if i==2 and item[0]=="RX_78GP03D":
					await capture("t2-magnum-launch",source+Vector2(280,0),1.12)
			if item[0]=="RX_78GP03D":
				await capture("t2-magnum",source+Vector2(380,0),0.89)
				for i in 6:
					world.projectile_system.step(DT)
					world.advance_lifetimes(world.effects,DT,world.effect_pool)
				await capture("t2-free-bolt",source+Vector2(690,0),0.79)
			var contacts := 0
			var limit := int(p.weapon.get("penetrationCount",1))
			for i in 32:
				var hp = target.hp
				world.projectile_system.step(DT)
				if target.hp<hp:
					contacts+=1
					if limit>1:
						verify_pass_through(item[0],p)
					else:
						verify_magnum_hit(item[0])
				world.advance_lifetimes(world.effects,DT,world.effect_pool)
				if contacts>0 and i==8 and item[0]=="RX_78GP03D":
					await capture("t2-magnum-impact",target.position-Vector2.RIGHT*170,1.3)
				if contacts>0 and i==12 and item[0]=="RX_78GP03D":
					await capture("t2-magnum-wave",target.position-Vector2.RIGHT*124,1.45)
			check(contacts==1,item[0]+" single impact per target "+str(contacts))
			if limit>1 and shots.size()==1:
				# Reuse the target fixture for the final penetration, with the
				# intermediate contacts skipped. Keep the real weapon configuration.
				world.effects.clear()
				p.hit_ordinal=limit-1
				p.hit_actors.clear()
				target.position=p.position+p.direction*minf(100.0,p.remaining*0.75)
				world.spatial.rebuild(world.actors)
				# asset_effect culls beyond 2000 from the camera. Follow the
				# last contact even when running without screenshot captures.
				var camera_before = world.camera.position
				var hp_before = target.hp
				world.camera.position = target.position
				for i in 8:
					world.projectile_system.step(DT)
					if shots.is_empty(): break
				world.camera.position = camera_before
				check(target.hp<hp_before,item[0]+" final penetration damages target")
				verify_magnum_hit(item[0])
			check(shots.is_empty(),item[0]+" final impact stops bolt")
			target.position = source+Vector2(-1200,800)
			world.spatial.rebuild(world.actors)
	mount("MS_09","ZN_380mmBazooka")
	world.effects.clear()
	a.velocity = Vector2(0,215)
	var env = world.environment_fx
	for i in 6:
		a.position = source+Vector2(0,i*22-55)
		env.step(0.11)
	check(not env.wakes.is_empty() and is_equal_approx(env.wakes.back().angle,PI/2),"lateral skirt")
	if not env.wakes.is_empty():
		var skirt = env.wakes.back()
		check(skirt.p.y>a.position.y and is_equal_approx(skirt.p.x,a.position.x),"dust starts ahead along movement")
		check(skirt.footprint>=1.75*a.motor.hover_skirt,"enlarged hover skirt")
	await capture("t2-skirt",source,1.8)
	a.facing=0.0
	a.velocity=Vector2.RIGHT*190
	env.step(0.11)
	env._process(0)
	var front = env.skirt_fronts[a]
	var index = front.gpu_slot*env.WAKE_PARTS+2
	a.velocity=Vector2.LEFT*185
	env.step(0.016)
	env._process(0)
	if DisplayServer.get_name()!="headless":
		var reverse=env.wake_batch.get_instance_transform_2d(index)
		check(reverse.x.x<0 and reverse.origin.is_equal_approx(a.position),"front follows reverse motion before next dust emission")
		check(env.wake_batch.get_instance_custom_data(index).a>2.9,"reverse arc pressure")
	env.step(0.11)
	env._process(0)
	if DisplayServer.get_name()!="headless":
		check(env.wake_batch.get_instance_custom_data(index).r<0,"superseded front removed")
	a.velocity = Vector2.ZERO
	env.step(0.89)
	check(env.wakes.is_empty() and env.skirt_fronts.is_empty(),"standing still clears skirt")
	a.velocity = Vector2.RIGHT*120
	a.in_space = true
	env.step(0.89)
	check(env.wakes.is_empty(),"no skirt in space")
	print("T2 fx failures=",failures)
	quit(int(failures!=0))
