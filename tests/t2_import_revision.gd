extends SceneTree

# Exercise editor data resolution, training loadout changes, actual barrel
# origins and per-actor timers without writing a player profile.
const Store = preload("res://scripts/core/authored_catalog.gd")
var failures := 0
var shots := []
var elapsed := 0.0

const G_LINE = {
	"RX_81":[["EF_GLine_SBR","EF_HypeBazooka"],"Common_DoubleVulcan_MS"],
	"RX_81ST":[["EF_GLine_SBR","EF_HypeBazookaKai"],"EF_RX_81_GG"],
	"RX_81LA":[["EF_GLine_SBR","EF_GLine_HBR"],"EF_RX_81_MS"],
	"RX_81FC":[["EF_GLine_SBR"],"EF_RGC_83_DoubleBeamCannon"],
	"RX_81AS":[["EF_RX_81AS_Shotgun"],"Common_Cannon"]
}

func _initialize():
	call_deferred("run")

func check(condition, message):
	if not condition:
		failures += 1
		push_error("T2 " + message)

func run():
	var s = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	s.hangar_units.clear()
	s.hangar_emptied_by_sale = false
	s.ensure_hangar()
	s._initial_presets()
	check(s.formation.map(func(c):return c.unit) == ["RGM_79T","RGM_79","RGM_79","RGC_80"],"federal slots")
	check(s.formation[1].hangar_index != s.formation[2].hangar_index,"distinct GMs")
	check(s.select_formation("zeon") and s.formation.map(func(c):return c.unit) == ["MS_06T","MS_06F2","MS_06F","MS_07B"],"zeon slots")
	check(s.model(s.formation[3]).cost == 400,"Gouf B cost")
	s.select_formation("default")
	check(s.model(s.formation[3]).cost == 450,"GM Cannon cost")
	load("res://scripts/training/training_session.gd").prepare()
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_physics_process(false)
	screen.set_process(false)
	var world = screen.world
	world.set_physics_process(false)
	world.ai_enabled = false
	world.suspended = false
	var actor = world.player
	# Observe the live shot signals without accumulating projectiles on the range.
	for connection in actor.fired.get_connections():
		actor.fired.disconnect(connection.callable)
	var emitted := []
	actor.fired.connect(func(_a,o,_dir,w): emitted.append([w.id,o]))
	var editor = load("res://scripts/developer/developer_session.gd").new()
	var units := 0
	var kits := 0
	var turrets := 0
	var ships := 0
	var lit := {}
	var equipment := {}
	var tested := 0
	var beam_loadouts := 0
	for e in catalog.entries:
		if not e.has("tags"): continue
		var imported = ("0079T2" in e.tags or "0083" in e.tags) and e.id not in ["RX_78NT_1","RX_80PR_2","MS_06FZ"]
		if not imported and e.get("vehicle") != "ship": continue
		if imported:
			editor.load_unit(e.id)
			# Release status follows the current unit data, including editor overrides.
			for variant in editor.documents[e.id].variants:
				check(variant.unit.get("wip", false) == e.wip, e.id+"/"+variant.id+" release gate")
			var errors = Store.validate(editor.documents[e.id])
			check(errors.is_empty(), e.id + " " + str(errors))
			units += 1
		if e.get("vehicle") == "ship": ships += 1
		if G_LINE.has(e.id):
			check(e.kits.size()==G_LINE[e.id][0].size(),e.id+" G-Line kit count")
		for kit in e.kits:
			var label = e.id + "/" + kit.id
			screen.training_panel.switch_player(s.default_config(e.id,kit.id))
			actor.visual.update_pose(0.016)
			check(actor.model.unit.id == e.id and actor.model.kit == kit.id,label+" wrong kit")
			check(ResourceLoader.exists(actor.model.unit.materials.icon),label+" icon")
			for name in actor.visual.sensor_leds:
				var led = actor.visual.sensor_leds[name]
				if led.texture != null:
					if name in ["Head","Eye"]: lit[e.id] = true
					else: equipment[led.sheet_path] = true
			if imported and "MS" in actor.model.unit.unitTags:
				check(lit.has(e.id),label+" sensor")
			check(not actor.model.main_slots.is_empty(),label+" empty armament")
			var choices: Array = actor.model.secondary_slots
			if G_LINE.has(e.id):
				var gun = G_LINE[e.id][0][e.kits.find(kit)]
				check(actor.weapon_ids[actor.model.main_slots[1]]==gun,label+" main "+gun)
				check(actor.weapon_ids[choices[0]]==G_LINE[e.id][1],label+" fixed secondary")
				for other in ["EF_GLine_HBR","EF_GLine_SBR","EF_HypeBazooka","EF_HypeBazookaKai"]:
					if other!=gun: check(not actor.weapon_ids.has(other),label+" redundant weapon "+other)
			if choices.size()>1:
				var first_slot = actor.secondary_slot
				var seen_slots := {}
				for step in choices.size():
					seen_slots[actor.secondary_slot] = true
					actor.arsenal.cycle_secondary()
				check(seen_slots.size()==choices.size() and first_slot==actor.secondary_slot,label+" secondary cycle")
			if imported: kits += 1
			for slot in actor.model.main_slots + actor.model.secondary_slots:
				var gun = actor.arsenal.weapon(slot)
				if gun.type=="beam" and not "ArmBR" in gun.id:
					check("ArmGun" not in str(gun.get("icon","")),label+" wrist icon "+gun.id)
				if gun.category=="machine_gun":
					check("Grenade_2" not in str(gun.get("icon","")),label+" grenade icon "+gun.id)
				if imported: check(not gun.get("disabled",false),label+" disabled "+gun.id)
				var plan = actor.arsenal.plans[slot]
				check(actor.visual.muzzle_position(slot).is_finite(),label+" muzzle "+gun.id)
				if gun.has("turretTiming"):
					turrets += 1
					var b = plan.battery
					check(actor.capacity(slot)==0,label+" shared magazine "+gun.id)
					var count = b.stations.size()
					var period = float(gun.turretTiming.cooldown) + gun.turretTiming.offsets.back()
					check(is_equal_approx(period,count*plan.cooldown),label+" rate "+gun.id)
					for tick in count*2:
						var now = tick*plan.cooldown
						check(b.reserve(now) == tick%count, label+" station "+gun.id)
						check(actor.visual.muzzle_position(slot,b.barrel(tick%count,0)).is_finite(),label+" mount")
				elif e.get("vehicle") == "ship" and gun.id!="none":
					check(false,label+" missing battery "+gun.id)
				if imported and not gun.get("disabled",false):
					tested += 1
					actor.arsenal.reset()
					actor.entry_remaining = 0
					actor.facing = 0
					actor.order_aim = Vector2.RIGHT
					actor.order_target = actor.position + Vector2.RIGHT*1200
					if slot in actor.model.main_slots:
						actor.slot = int(slot)
						actor.visual.weapon_slot = int(slot)
					else:
						actor.secondary_slot = int(slot)
					actor.visual.pose_valid = false
					actor.visual.update_pose(0.02)
					emitted.clear()
					var mode=gun.get("delivery",{}).get("kind","")
					if mode=="bits":
						var target=world.actors[1]
						target.team=1-actor.team
						target.position=actor.position+Vector2.RIGHT*100
						target.set_deployment_pending(false)
						actor.arsenal.lock_targets[slot]=target
						actor.arsenal.lock_progress[slot]=1.0
					if mode=="sonar":
						actor.over_water=false
						actor.submerged=false
						check(not actor.arsenal.trigger(slot),label+" dry sonar")
						actor.over_water=true
					check(actor.arsenal.trigger(slot),label+" trigger "+gun.id)
					if gun.has("combos"):
						check(actor.arsenal.melee_active(),label+" missing swing "+gun.id)
						var damage = gun.get("damageComponents",{})
						if damage.get("meleeBeam",0)>0 or damage.get("beam",0)>0:
							beam_loadouts += 1
							for stage in gun.combos.size():
								if stage > 0: actor.arsenal._begin_melee(slot,stage)
								actor.arsenal.combo_age = float(actor.arsenal.current_stage().hitStart)
								actor.visual.advance_animation(1.0/60)
								actor.visual.update_pose(0.18)
								var paired = "_Double" in gun.id or gun.id=="EF_BeamSaber_F_FA_78_1B"
								var live = actor.visual.energy_sabers
								check(live.size()==(2 if paired else 1),label+" "+gun.id+" edges "+str(live.keys()))
								if paired:
									for name in actor.visual.sprites:
										if name.begins_with("Body_BeamSaber"):
											check(not actor.visual.sprites[name].visible,label+" "+gun.id+" stowed "+name)
					else:
						actor.arsenal.step(float(gun.tuning.get("windup",0)) + 0.025)
						check(not emitted.is_empty() and emitted[0][0]==gun.id and emitted[0][1].is_finite(),label+" no shot "+gun.id)
					actor.arsenal.reset()
			if e.id == "RGC_80":
				print("T2 GM ",kit.id," ",actor.visual.sensor_leds.keys()," ",actor.weapon_ids)
				check(actor.visual.sensor_leds.has("Head"),label+" head camera")
				if kit.id=="machine_gun": check(actor.visual.sensor_leds.has("EF_90mmMG"),label+" scope")
			if kits % 16 == 0: await process_frame
	print("T2 units=",units," kits=",kits," ships=",ships," batteries=",turrets," sensors=",lit.size()," other LED masks=",equipment.size()," weapon tests=",tested)
	print("T2 beam melee loadouts=",beam_loadouts)
	check(units>=150 and kits>=235 and ships>=42 and turrets>100,"incomplete catalog")
	screen.training_panel.switch_player(s.default_config("SalamisClass"))
	actor.entry_remaining = 0
	actor.order_fire = true
	actor.order_secondary = false
	actor.order_aim = Vector2.RIGHT
	actor.order_target = actor.position + Vector2(1800,0)
	actor.slot = actor.weapon_ids.find("SalamisClass_Turret_BeamCannon")
	actor.fired.connect(func(_a,o,_dir,w):
		if w.id=="SalamisClass_Turret_BeamCannon": shots.append([elapsed,o]))
	for tick in 60*15:
		elapsed = tick/60.0
		actor.arsenal.step(1.0/60.0)
	print("T2 main gun ",shots.map(func(x):return snapped(x[0],0.01)))
	check(shots.size()==13,"15s Salamis main gun shot count")
	for i in shots.size():
		if i>0: check(shots[i][0]-shots[i-1][0]>1.1,"collapsed salvo")
		if i>=6:
			check(abs(shots[i][0]-shots[i-6][0]-7.0)<0.05,"per-gun reload")
			check(shots[i][1].is_equal_approx(shots[i-6][1]),"per-gun origin")
	actor.arsenal.reset()
	actor.order_fire = false
	actor.order_secondary = true
	actor.secondary_slot = actor.weapon_ids.find("SalamisClass_Turret_AA")
	var aa := []
	actor.fired.connect(func(_a,o,_dir,w):
		if w.id=="SalamisClass_Turret_AA": aa.append([elapsed,o]))
	for tick in 60*5:
		elapsed = tick/60.0
		actor.arsenal.step(1.0/60.0)
	print("T2 AA ",aa.size()," emissions in 5s")
	check(aa.size()>=47 and aa.size()<=50,"AA volleys interrupted")
	if aa.size()>4:
		check(abs(aa[1][0]-0.2)<0.02 and aa[0][1]!=aa[1][1] and aa[0][1].is_equal_approx(aa[2][1]),"AA independent barrels")
	editor.free()
	screen.queue_free()
	await process_frame
	print("T2 failures=",failures)
	quit(int(failures>0))
