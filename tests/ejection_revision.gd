extends SceneTree

const EXITS := {
	"RX_78_1":"FF_X7","RX_78_2":"FF_X7","RX_78_2_ACE":"FF_X7","RX_78_3":"FF_X7",
	"RX_77_2":"FF_X7","RX_75":"FF_X7","FA_78_1_NA":"FF_X7","FF_X7Bst":"FF_X7",
	"MTank":"MTank_Top","MSN_02":"MSN_02_Head","RX_78GP03D":"RX_78GP03S",
	"RX_78GP00":"FF_X_II_GP00","RX_78GP01":"FF_X_II","RX_78GP01_FB":"FF_X_II_FB"
}
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
	checks += 1
	if not ok:
		print("FAIL ",label)
		failures += 1

func hold(a, seconds: float):
	a.order_transform = true
	a.abilities.step(seconds)
	a.order_transform = false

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
		if event=="systemStart" and detail.get("type")=="ejection":sounds.append(detail))
	var count := 0
	# The dummy renderer stores counts but does not retain per-instance GPU data.
	var renderer := DisplayServer.get_name() != "headless"
	for id in EXITS:
		for variant in catalog.definition(id).data.variants:
			var label = id+"/"+variant.id
			var cfg = session.default_config(id,variant.id)
			a.configure(cfg)
			a.set_deployment_pending(false)
			a.entry_remaining=0
			world.part_debris.clear()
			sounds.clear()
			a.visible=true
			a.presentation_active=true
			a.set_fog(false,1.0,true)
			a.invulnerable=0
			var price = a.model.cost
			var pos = a.position
			var direction = a.facing
			check(a.abilities.ejection_spec.get("targetUnit")==EXITS[id],label+" spec")
			var resources = preload("res://scripts/core/unit_resources.gd")
			var packed = resources.write_resource("abilities","ejection",a.abilities.ejection_spec)
			check(packed["$resource"]=="res://data/library/abilities/ejection.json" and resources.resolve(packed).targetUnit==EXITS[id],label+" editor round trip")
			a.order_system=true
			a.abilities.step(1.0)
			a.order_system=false
			a.abilities.step(0.05)
			if id == "RX_78GP01_FB":check(a.abilities.active.get("type")=="fullboost",label+" F boost")
			check(a.model.unit.id==id,label+" F preserves hull")
			hold(a,0.56)
			check(a.abilities.charging_id=="ejection" and a.model.unit.id==id,label+" hold")
			a.abilities.step(0.02)
			check(a.abilities.charge==0,label+" cancel")
			a.hp=1
			a.shield_hp=0
			a.dp=850
			a.boost_heat=50
			a.boost_exhausted=true
			a.burn_remaining=4
			a.broken_parts.leftArm=true
			a.broken_parts.rightLeg=true
			a.broken_parts.head=true
			a.parts.refresh(a)
			a.ammo.fill(0)
			a.arsenal.reserves.fill(0)
			if id=="MTank":
				a.arsenal.reserves[a.model.main_slots[0]]=2
			else:
				a.arsenal.heats.fill(84.0)
				a.arsenal.locked.fill(true)
			hold(a,0.99)
			check(a.model.unit.id==id,label+" require full hold")
			hold(a,0.01)
			check(a.model.unit.id==EXITS[id],label+" target "+str(a.model.unit.id))
			if a.model.unit.id!=EXITS[id]:continue
			count+=1
			check(a.config.get("authored_form")=="ejection" and a.config.unit==id and a.model.cost==price,label+" sortie retained")
			check(session.model(a.config).unit.id==EXITS[id],label+" snapshot lookup")
			check(a.position==pos and a.facing==direction and a.invulnerable==0,label+" no spawn")
			check(a.hp==a.attributes.hp and a.shield_hp==a.attributes.shield and a.broken_parts.is_empty(),label+" fresh hull")
			check(a.health.field==null and a.dp==0 and a.burn_remaining==0 and not a.boost_exhausted and a.boost_heat==0,label+" clear damage")
			check(a.parts.attack_factor==1 and a.parts.dp_factor==1 and not a.abilities.ejection_spec,label+" no penalties or second exit")
			check(a.model.main_slots.has(a.slot) and a.ammo.size()==a.weapon_ids.size(),label+" weapons")
			check(sounds.size()==1 and ResourceLoader.exists(sounds[0].sound.file),label+" sound")
			check(world.part_debris.releases!=null and world.part_debris.releases.bursts.size()==1,label+" release")
			var release = world.part_debris.releases
			check(world.part_debris.pieces.is_empty(),label+" no discarded parts")
			var centers = release.bursts[0].centers
			if id=="RX_78_2":check(centers.size()==2,label+" destroyed shoulder excluded")
			var center = centers[0]
			a.position+=Vector2(25,10)
			world.part_debris._process(0.12)
			check(release.bursts[0].centers[0]==center,label+" detonation does not follow craft")
			a.position=pos
			check(release.blasts.visible_instance_count==centers.size(),label+" hull blast")
			if renderer:check(release.blasts.get_instance_transform_2d(0).origin.is_equal_approx(center),label+" blast remains at separation")
			world.part_debris._process(0.6)
			check(release.blasts.visible_instance_count==0 and release.bursts.is_empty(),label+" blast expires")
			if id=="MTank":
				check(a.hp==14500 and a.motor.airborne_vehicle and not a.motor.tank and a.secondary_slot==-1 and a.weapon_ids==["ZN_MTank_Cannon"],label+" top")
				check(a.ammo==[0] and a.arsenal.reserves==[2],label+" shells")
				check(centers.size()==1,label+" chassis only")
			else:
				check(a.ammo==a.arsenal.full_magazines,label+" magazine")
				for i in a.model.main_slots+a.model.secondary_slots:
					check(a.arsenal.reserves[i]==a.arsenal.reserve_capacity(i) and not a.arsenal.locked[i] and a.arsenal.heats[i]==0,label+" reserve and heat")
			a.abilities.step(0.3)
			a.visual.update_pose(0)
			a.hp-=10
			hold(a,1.2)
			check(a.abilities.active.is_empty() and a.hp==a.attributes.hp-10 and sounds.size()==1,label+" irreversible")
			var saved=world.pilots.save_state(a)
			world.pilots.restore_state(a,a.config,saved)
			check(a.model.unit.id==EXITS[id] and a.hp==a.attributes.hp-10,label+" reboard")
			a.restore()
			check(a.config==cfg and a.model.unit.id==id and not a.abilities.ejection_spec.is_empty(),label+" new sortie")
	check(count==22,"all kits "+str(count))
	a.configure(session.default_config("FA_78_1"))
	a.set_deployment_pending(false)
	a.entry_remaining=0
	a.order_system=true
	a.abilities.step(1)
	a.order_system=false
	hold(a,1)
	check(a.model.unit.id=="FA_78_1" and a.abilities.ejection_spec.is_empty(),"fixed armor has no core fighter route")
	for stage in ["armor_purge","ejection"]:
		var cfg=session.default_config("FA_78_1")
		cfg.authored_form=stage
		check(session.model(cfg).unit.id=="FA_78_1","FA-78-1 does not reconstruct "+stage)
	for id in ["RX_75R","RGM_79"]:
		a.configure(session.default_config(id))
		hold(a,1)
		check(a.model.unit.id==id and a.abilities.ejection_spec.is_empty(),id+" no unsupported exit")
	for medium in [0,1,2]:
		world.part_debris.clear()
		a.configure(session.default_config("RX_78_2"))
		a.set_deployment_pending(false)
		a.in_space=medium==2
		a.submerged=medium==1
		a.entry_remaining=0
		a.visible=true
		a.presentation_active=true
		a.set_fog(false,1.0,true)
		hold(a,1)
		var fx=world.part_debris.releases
		check(fx.bursts.size()==1 and fx.bursts[0].medium==medium,"medium "+str(medium))
		world.part_debris._process(0.13)
		check(fx.blasts.visible_instance_count==3 and world.part_debris.pieces.is_empty(),"both shoulders + body")
		if renderer:check(int(fx.blasts.get_instance_custom_data(0).g)==(3 if medium==2 else medium),"sheet "+str(medium))
	var linked=catalog.index["FF_X7"]
	catalog.index.erase("FF_X7")
	a.configure(session.default_config("RX_78_2"))
	hold(a,1)
	check(a.model.unit.id=="FF_X7" and not catalog.index.has("FF_X7"),"private core fighter")
	catalog.index["FF_X7"]=linked
	print("EJECTION ",count," kits, ",checks," checks, ",failures," failures")
	world.queue_free()
	await process_frame
	quit(int(failures>0))
