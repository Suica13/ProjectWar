extends SceneTree

const PAIRS := {
	"FA_78_1":"FA_78_1_NA", "FA_78_3":"RX_78_7",
	"RX_78NT_1_FA":"RX_78NT_1", "FA_78NT_1":"RX_78NT_1", "RGM_79FP":"RGM_79C",
	"RX_79_G_WithBackpack":"RX_79_G", "RGM_79_G_WithBackpack":"RGM_79_G",
	"RX_79_G_Ez8_WithBackpack":"RX_79_G_Ez8"
}
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
	checks += 1
	if not ok:
		print("FAIL ",label)
		failures += 1

func deploy(actor,session,id,kit):
	actor.configure(session.default_config(id,kit))
	actor.entry_remaining = 0
	actor.set_deployment_pending(false)
	actor.order_system = false
	actor.order_boost_system = false
	actor.order_fire = false
	actor.invulnerable = 0
	actor.hp = actor.attributes.hp * 0.40

func activate(actor):
	actor.order_system = true
	actor.abilities.step(0.51)
	actor.abilities.step(0.49)
	actor.order_system = false

func run():
	preload("res://scripts/training/training_session.gd").prepare()
	var session = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	var a = world.player
	var sounds := []
	world.combat_event.connect(func(_unit,event,detail):
		if event=="systemStart" and detail.get("type")=="armor_purge":sounds.append(detail))
	var before_slots = {"main_slots":[0,1],"secondary_slots":[2],"weapons":[
		{"id":"A","name":"共用"},{"id":"B","name":"共用"},{"id":"C","name":"旧版"}]}
	var after_slots = {"main_slots":[0,1,2],"secondary_slots":[3],"weapons":[
		{"id":"D","name":"共用"},{"id":"A","name":"共用"},{"id":"E","name":"新版"},{"id":"F","name":"共用"}]}
	var matched = preload("res://scripts/core/armor_purge.gd").match_slots(before_slots,after_slots,{"E":"C"})
	check(matched=={0:1,1:0,2:2},"same-name fallback respects exact matches and consumes each slot once")
	var count := 0
	for id in PAIRS:
		for variant in catalog.definition(id).data.variants:
			var label = id+"/"+variant.id
			deploy(a,session,id,variant.id)
			world.part_debris.clear()
			a.visible=true
			a.presentation_active=true
			a.set_fog(false,1.0,true)
			sounds.clear()
			check(a.abilities.system_spec().get("id")=="armor_purge",label+" missing skill")
			var old = a.model
			var before = a.config.duplicate(true)
			var price = old.cost
			a.broken_parts.leftArm = true
			a.parts.refresh(a)
			for i in old.main_slots+old.secondary_slots:
				a.ammo[i]=mini(a.capacity(i),1)
				a.arsenal.reserves[i]=0
				a.arsenal.heats[i]=84.0
				a.arsenal.locked[i]=true
				a.arsenal.reloads[i]=0.34
				a.arsenal.weapon_ready[i]=0.16
			activate(a)
			check(a.model.unit.id==PAIRS[id],label+" target "+str(a.model.unit.id))
			if not a.model.has("purge_source"):continue
			count += 1
			check(sounds.size()==1 and sounds[0].sound.file=="res://assets/sounds/Transform_4.ogg" and ResourceLoader.exists(sounds[0].releaseSound.file),label+" sound pair")
			var fx=world.part_debris.releases
			check(fx!=null and fx.bursts.size()==1,label+" release burst")
			if fx!=null and fx.bursts.size()==1:
				check(fx.bursts[0].centers.is_empty(),label+" purge without hull blast")
				var cargo:bool=id.ends_with("_WithBackpack")
				check(fx.multimesh.visible_instance_count==(3 if cargo else 2),label+" simultaneous latches")
				world.part_debris._process(0.05)
				check(fx.multimesh.visible_instance_count==(3 if cargo else 4),label+" rear vents")
				world.part_debris._process(0.65)
				check(fx.multimesh.visible_instance_count==0 and fx.bursts.is_empty(),label+" release expired")
			check(a.config.unit==id and a.model.cost==price and session.loadout_cost(a.config)==price,label+" cost")
			check(is_equal_approx(a.hp,a.attributes.hp*0.65),label+" hp ratio")
			check(a.model.main_slots.has(a.slot) and a.ammo.size()==a.weapon_ids.size(),label+" slot")
			for i in a.model.main_slots+a.model.secondary_slots:
				if not (old.main_slots+old.secondary_slots).any(func(k):return old.weapons[k].id==a.weapon_ids[i]):continue
				var reload_time := 0.0 if a.arsenal.damage_blocked(i) else 0.34
				check(a.ammo[i]<=1 and a.arsenal.reserves[i]==0 and a.arsenal.locked[i] and a.arsenal.heats[i]==84.0 and a.arsenal.reloads[i]==reload_time and a.arsenal.weapon_ready[i]==0.16,label+" weapon "+a.weapon_ids[i])
			a.abilities.step(0.30)
			a.visual.update_pose(0)
			check(a.visual.current_pose==a.visual.pose_for("Common_System_A",0.30,false),label+" animation")
			check(a.broken_parts.has("leftArm"),label+" arm")
			a.broken_parts.rightLeg=true
			a.parts.refresh(a)
			check(a.model.unit.id==PAIRS[id] and a.broken_parts.size()==2,label+" damage cannot undo")
			var hp = a.hp
			a.abilities.step(3)
			activate(a)
			check(a.hp==hp and a.abilities.active.is_empty() and a.model.unit.id==PAIRS[id],label+" one use")
			check(sounds.size()==1 and fx!=null and fx.bursts.is_empty(),label+" no repeat sound or flash")
			var saved = world.pilots.save_state(a)
			world.pilots.restore_state(a,a.config,saved)
			check(a.model.unit.id==PAIRS[id] and a.hp==hp and a.abilities.system_spec().is_empty(),label+" reboard")
			a.restore()
			check(a.config==before and a.model.unit.id==id and a.broken_parts.is_empty(),label+" next life")
	check(count>=20,"all kits")
	deploy(a,session,"RX_78NT_1_FA","")
	var spec=a.abilities.system_spec().duplicate(true)
	spec.heal=0.08
	check(a.abilities.purge_armor(spec) and is_equal_approx(a.hp,0.48*a.attributes.hp),"per-unit recovery override")
	deploy(a,session,"RX_78NT_1_FA","")
	a.hp=a.attributes.hp*0.94
	activate(a)
	check(a.hp==a.attributes.hp,"recovery capped by target hull")
	# The Striker is playable in release while the unarmored chassis is still WIP.
	var linked=catalog.index["RGM_79C"]
	catalog.index.erase("RGM_79C")
	deploy(a,session,"RGM_79FP","kit_1")
	var original=a.weapon_ids.find("EF_HypeBazooka")
	a.ammo[original]=1
	activate(a)
	var replacement=a.weapon_ids.find("EF_HypeBazookaKai")
	check(a.model.unit.id=="RGM_79C" and replacement>=0 and a.ammo[replacement]==1 and not catalog.index.has("RGM_79C"),"private WIP chassis preserves ammunition")
	catalog.index["RGM_79C"]=linked
	for id in ["RX_79_BD_1","RX_79_BD_2","RX_79_BD_2_NMBS","RX_79_BD_3","MS_08TX_Kai"]:
		for variant in catalog.definition(id).data.variants:
			deploy(a,session,id,variant.id)
			a.order_system=true
			a.abilities.step(0.40)
			a.parts.break_part(a,"head")
			a.abilities.step(0.75)
			check(a.abilities.active.is_empty() and a.abilities.charge==0,id+" interruption during startup")
			deploy(a,session,id,variant.id)
			activate(a)
			check(a.abilities.active.get("id")=="EXAM" and a.abilities.speed_multiplier()==1 and a.abilities.attack_bonus("melee")==0 and a.abilities.attack_bonus("shooting")==0,id+" EXAM")
			a.parts.break_part(a,"rightLeg")
			check(a.abilities.active.get("id")=="EXAM",id+" leg does not shut down")
			a.parts.break_part(a,"head")
			check(a.abilities.active.is_empty() and a.stun_remaining>0 and a.broken_parts.has("head"),id+" head shutdown")
			a.stun_remaining=0
			a.abilities.cooldown=0
			activate(a)
			check(a.abilities.active.is_empty() and a.abilities.charge==0,id+" restart forbidden")
	print("ARMOR PURGE ",count," kits, ",checks," checks, ",failures," failures")
	world.queue_free()
	await process_frame
	quit(int(failures>0))
