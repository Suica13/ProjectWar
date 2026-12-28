extends SceneTree

const ID := "EF_BeamSaber_AF_Charge"
const DT := 1.0/60.0
var failures := 0
var a
var target
var world
var events := []
var capture := false
var frame := 0

func _initialize():
	call_deferred("run")

func check(ok, label):
	if not ok:
		failures += 1
		print("FAIL ",label)

func tick(down: bool):
	a.order_fire = down
	a.motor.step(DT)
	a.arsenal.step(DT)
	a.visual.update_pose(DT)
	world.blade_trails.step(DT)
	world.advance_lifetimes(world.effects,DT,world.effect_pool)

func advance(count: int, down: bool):
	for n in count:
		await physics_frame
		tick(down)
		if capture and frame%2==0:
			world.combat_fx.queue_redraw()
			world.blade_trails.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://Tester/EditorCheck/saberframes/%04d.png"%floori(frame/2.0))
		frame += 1

func reset_target():
	target.configure(root.get_node("Session").default_config("RGM_79"))
	target.set_deployment_pending(false)
	target.position = a.position+Vector2.RIGHT*158
	target.facing = PI
	target.visual.rotation = PI
	target.hp = 100000
	target.shield_hp = 0
	target.visual.shield_visible = false
	target.invulnerable = 0
	target.entry_remaining = 0
	target.presentation_active = true
	target.visible = true
	target.set_fog(false,1,true)
	target.visual.visible = true
	target.visual.update_pose(0.1)
	world.spatial.rebuild(world.actors)

func check_bazooka_kit(session):
	a.configure(session.default_config("RX_78_3","kit_0"))
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.presentation_active = true
	var slots = a.model.main_slots
	var c = a.arsenal
	check(a.weapon_ids[slots[2]]=="EF_BeamJavelin_BF_B" and ID not in a.weapon_ids,"bazooka slot 3 is the BF javelin")
	check(a.slot==slots[1] and a.weapon_ids[a.slot]=="EF_HypeBazooka_Double","bazooka kit spawns with dual launchers")
	check(a.weapon_ids[slots[0]]=="EF_BeamSaber_Double_AALDF" and a.weapon_ids[a.secondary_slot]=="Common_DoubleVulcan_MS","dual sabers first and vulcans preserved")
	c.switch_to(slots[2])
	for i in 30: tick(false)
	check(a.visual.energy_sabers.size()==1 and a.visual.energy_sabers.values()[0].javelin,"only javelin drawn in slot 3")
	check(not a.visual.sprites.EF_HypeBazooka_Double.visible and not a.visual.sprites.EF_HypeBazooka_Double_L.visible,"both launchers stowed")
	var clips := []
	for i in 160:
		tick(i==0 or i==12)
		if c.melee_active() and c.current_stage().clip not in clips:
			clips.append(c.current_stage().clip)
			check(a.visual.energy_sabers.size()==1 and a.visual.energy_sabers.values()[0].javelin,"javelin stays drawn during "+str(clips.back()))
	check(clips==["Common_Melee_B","Common_Melee_F"],"javelin performs BF combo")
	c.switch_to(slots[1])
	for i in 45: tick(false)
	check(a.visual.sprites.EF_HypeBazooka_Double.visible and a.visual.sprites.EF_HypeBazooka_Double_L.visible and a.visual.energy_sabers.is_empty(),"return to both launchers clears javelin")

func check_modes(session, unit_id: String, kit: String):
	var label := unit_id + "/" + kit
	var c = a.arsenal
	var axe := unit_id == "MS_06FZ"
	a.configure(session.default_config(unit_id,kit))
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.presentation_active = true
	a.slot = a.model.main_slots[0 if axe else 2]
	a.visual.weapon_slot = a.slot
	a.order_fire = false
	var w = a.weapon_data(a.slot)
	check(w.id == ("ZN_HeatHawk_AF_Charge" if axe else ID),label+" dedicated weapon")
	if not w.has("meleeCharge"): return
	var raw_damage := 11250.0 if axe else 12500.0
	var reach := (float(w.tuning.range)*1.35 + 32.0)*0.81
	check(w.combos.size()==1 and w.clip==w.combos[0].clip and w.clashFinish.clip==w.clip,label+" single independent spin")
	for mode in [1,2]:
		c.reset()
		a.position = Vector2(1830,1500)
		a.facing = 0.0
		a.velocity = Vector2.ZERO
		a.boosting = false
		a.boost_heat = 0.0
		a.boost_exhausted = false
		a.visual.attack_clip = ""
		world.blade_trails.records.clear()
		reset_target()
		target.position = a.position + Vector2.RIGHT*(reach*1.10+38)
		world.spatial.rebuild(world.actors)
		check(not c.cycle_mode(a.slot) and c.plans[a.slot].charge==2,label+" dedicated high output")
		a.order_fire = true
		for i in (120 if mode==2 else 18): c.step(DT)
		a.visual.update_pose(DT)
		if axe: check(a.visual.heat_charge != null and a.visual.heat_charge.visible,label+" heat edge lit")
		a.boosting = true
		a.order_fire = false
		c.step(DT)
		var stage = c.current_stage()
		var hit = c.melee_payload
		check(c.boost_lunge_multiplier()==1.75,label+" boost "+str(mode))
		check(a.boost_heat==w.boostLungeHeat,label+" heat charged once")
		check(stage.dpDamage==(1500 if mode==2 else 1125),label+" DP "+str(mode))
		var damage := 0.0
		for amount in hit.damageComponents.values(): damage += amount
		check(damage==raw_damage*(3.0 if mode==2 else 1.5),label+" damage "+str(mode))
		check(stage.clip==("Common_Dash_Hawk_Spin" if axe else "Common_Dash_Saber_Spin"),label+" release clip")
		check(stage.sweepScale==1.2,label+" larger ribbon and contact radius")
		for i in 23:
			c.step(DT)
			a.visual.update_pose(DT)
			world.blade_trails.step(DT)
		check(target.hp<100000,label+" edge target "+str(mode))
		if mode==2:
			check(world.blade_trails.records.values().any(func(r):return r.life>0.30 and r.samples.size()>1),label+" charged trail")
		var recovered := {}
		while c.melee_active() and c.combo_age < 2.0:
			c.step(DT)
			a.visual.update_pose(DT)
			if c.melee_active(): recovered[a.visual.current_pose.RightWeapon.dir] = true
		print(label," unique late return frames ",recovered.size())
		check(recovered.size()>=25 and not c.melee_active(),label+" smooth late recovery")
		print("TRIAL ",label," mode ",mode," damage ",damage," DP ",stage.dpDamage," edge hit ",target.hp<100000)
	a.boosting = false
	a.order_fire = false

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	session.settings.particles = true
	capture = "--capture" in OS.get_cmdline_user_args()
	if capture: DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://Tester/EditorCheck/saberframes"))
	a = world.player
	var c = a.arsenal
	a.configure(session.default_config("RX_78_3","kit_2"))
	a.set_deployment_pending(false)
	a.position = Vector2(1830,1500)
	a.entry_remaining = 0
	a.visible = true
	a.presentation_active = true
	if capture:
		# The raised tip crosses the training nameplate at this zoom.
		a.plate.modulate.a = 0.0
	a.facing = 0
	a.visual.rotation = 0
	a.order_target = a.position+Vector2.RIGHT*158
	a.order_move = Vector2.ZERO
	a.order_aim = Vector2.RIGHT
	var slot: int = a.weapon_ids.find(ID)
	check(slot>=0 and a.model.main_slots[2]==slot and a.weapon_ids[a.model.main_slots[0]]=="EF_BeamSaber_Double_AALDF" and a.weapon_ids[a.secondary_slot]=="Common_DoubleVulcan_MS","G3 dual sabers first, high output third and head vulcans")
	if slot<0:
		quit(1)
		return
	var rifle = a.model.main_slots[1]
	check(a.slot==rifle and a.weapon_ids[rifle]=="EF_RX_78_3_BR","spawn with restored beam rifle")
	var gun = a.weapon_data(rifle)
	check(gun.name=="G3专用光束步枪" and gun.template=="beam_rifle_single" and gun.muzzle.mounts[0].layer==gun.id,"G3 rifle name, template and dedicated muzzle")
	a.visual.update_pose(0.1)
	check(a.visual.sprites.EF_RX_78_3_BR.visible and a.visual.energy_sabers.is_empty(),"rifle visible without drawn saber")
	a.slot = slot
	a.visual.weapon_slot = slot
	c.reset()
	var source = a.weapon_data(slot)
	var cue = world.weapon_event_sound(a,"chargeReady",{"slot":slot})
	check(cue==root.get_node("Catalog").audio.chargeReady and ResourceLoader.exists(cue.file),"shared charged beam ready cue")
	var original = hash(source)
	check(source.combos.size()==1 and source.combos[0].clip=="Common_Dash_Saber_Spin","no AF chain")
	check(not c.cycle_mode(slot) and c.plans[slot].charge>0,"high output only")
	var regular = c.plans[slot].charge_stage
	a.feedback.connect(func(_actor,event,_data):
		if event in ["chargeStart","chargeReady","meleeSwing"]: events.append(event))
	target = world.actors[1]
	reset_target()
	world.camera.position = a.position+Vector2(62,-18)
	world.camera.zoom = Vector2.ONE*1.75
	world.camera.force_update_scroll()
	world.render_rect = Rect2(a.position-Vector2(500,300),Vector2(1000,600))
	await advance(26,false)
	check(a.visual.energy_sabers.size()==1 and not a.visual.sprites.EF_RX_78_3_BR.visible,"single drawn pink saber without rifle")
	var start_x = a.position.x
	var rest = a.visual.current_pose
	var raised = a.visual.pose_for("Common_Dash_Saber_Spin",9.0/60.0,false)
	check(not raised.is_empty() and regular.clip=="Common_Dash_Saber_Spin","G3 windup uses the spin clip")
	await advance(6,true)
	check(a.visual.current_pose!=rest and a.visual.current_pose!=raised,"arm rises smoothly")
	await advance(20,true)
	check(not c.cycle_mode(slot),"cannot change mode mid-charge")
	check(a.visual.current_pose==raised and not c.melee_active(),"held spin pose before release")
	await advance(1,false)
	check(c.current_stage()==regular and is_equal_approx(c.combo_age,regular.chargeReleaseTime),"partial release continues the held spin")
	check(c.melee_payload.damage == 1.5 * source.damage and regular.dpDamage == 1.5 * source.combos[0].dpDamage,"partial spin has 1.5x A damage and DP")
	check(a.visual.current_pose==raised,"no jump on release")
	await advance(17,false)
	var base_damage = 100000-target.hp
	check(base_damage>0,"unpowered strike hits")
	await advance(3,true)
	await advance(18,false)
	check(c.current_stage()==regular and not c.combo_buffered,"spin does not chain into another strike")
	await advance(44,false)
	var normal_lunge = a.position.x-start_x
	c.reset()
	a.position.x = start_x
	a.velocity = Vector2.ZERO
	reset_target()
	events.clear()
	await advance(119,true)
	check(not c.melee_active() and target.hp==100000 and events==["chargeStart"],"no auto attack while charging")
	await advance(1,true)
	check(events==["chargeStart","chargeReady"],"ready cue at 2 seconds")
	var blade = a.visual.energy_sabers.values().front()
	check(blade.charge_aura.ready_age>=0 and blade.charge_aura.visible,"full charge energy")
	var tip = blade.centers[-1]
	await advance(38,true)
	check(events.size()==2 and tip==blade.centers[-1] and blade.shape.y==0.0,"steady blade without repeated cue")
	check(a.position.x==start_x and a.visual.current_pose==raised,"no travel or idle during hold")
	await advance(1,false)
	var loaded = c.current_stage()
	check(loaded.get("chargedMelee",false) and loaded.clip==regular.clip and a.visual.current_pose==raised,"charged spin release")
	check(is_equal_approx(c.combo_age,loaded.chargeReleaseTime) and c.lunge_velocity().x>0,"attack and lunge start on release")
	check(is_equal_approx(loaded.animationDuration-regular.animationDuration,0.25) and loaded.hitEnd==regular.hitEnd,"extra backswing only")
	check(is_equal_approx(loaded.returnRate*(loaded.animationDuration-loaded.hitEnd),regular.returnRate*(regular.animationDuration-regular.hitEnd)),"complete return pose")
	var multiplier: float = source.meleeCharge.damageMultiplier
	check(multiplier==2.0 and is_equal_approx(c.melee_payload.damage,3.0*source.damage) and loaded.dpDamage==2.0*source.combos[0].dpDamage,"full spin has 3x A damage and 2x A DP")
	await advance(2,false)
	check(target.hp==100000 and a.visual.current_pose!=raised,"edge leaves the held pose before contact")
	await advance(16,false)
	var full_damage = 100000-target.hp
	print("G3 damage ",base_damage," / ",full_damage," duration ",regular.animationDuration," / ",loaded.animationDuration)
	# One flat reduction per hit, applied after the configured charge multiplier.
	var armor = target.model.unit.defenses
	var fixed = armor.melee.flat+armor.beam.flat
	# Both hits round independently to whole HP. Scaling the first rounded
	# value also scales its possible half-point rounding error.
	check(absf(full_damage-(multiplier*(base_damage+fixed)-fixed))<=0.5*(multiplier+1.0),"charged damage before flat armor")
	check(world.blade_trails.records.values().any(func(r):return r.life>0.30),"charged blade ribbon")
	await advance(8,true)
	await advance(31,false)
	check(c.melee_active() and events==["chargeStart","chargeReady","meleeSwing"],"single spin without early recovery")
	await advance(25,false)
	var full_lunge = a.position.x-start_x
	print("G3 travel ",normal_lunge," / ",full_lunge)
	check(normal_lunge>0 and absf(full_lunge/normal_lunge-1.5)<0.03,"full lunge travels 50 percent further")
	await advance(10,false)
	check(not c.melee_active() and c.weapon_ready[slot]>0 and not blade.charge_aura.visible,"charge cleared and normal cooldown")
	print("G3 captured ticks ",frame)
	capture = false
	c.reset()
	await advance(3,true)
	var midway = a.visual.current_pose
	await advance(1,false)
	check(c.current_stage()==regular and a.visual.current_pose==midway,"a very short tap continues the same lift")
	await advance(72,false)
	c.reset()
	await advance(124,true)
	a.visual.rotation += 0.22
	await advance(1,true)
	check(blade.shape.y==0.0 and blade.charge_aura.visible,"fully raised blade stays straight while turning")
	a.visual.rotation -= 0.22
	a.stun_remaining = 0.5
	tick(true)
	a.stun_remaining = 0
	tick(false)
	check(c.charge_slot==-1 and not c.melee_active() and not blade.charge_aura.visible,"stun cancels charge")
	await advance(24,true)
	c.switch_to(rifle)
	tick(false)
	check(c.charge_slot==-1 and not c.melee_active() and a.visual.energy_sabers.is_empty() and a.visual.sprites.EF_RX_78_3_BR.visible,"changing to rifle clears energy")
	check(hash(source)==original,"catalog base stage unchanged")
	check_bazooka_kit(session)
	check_modes(session,"RX_78_3","kit_2")
	for kit in ["machine_gun","bazooka","anti_air"]:
		check_modes(session,"MS_06FZ",kit)
	print("G3 melee failures=",failures)
	world.queue_free()
	await process_frame
	quit(int(failures>0))
