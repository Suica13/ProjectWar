extends SceneTree

const CASES := {
	"RX_78_3": "EF_HypeBazooka_Double",
	"MS_18E": "ZN_360mmBazookaKai_Double",
	"YMS_18": "ZN_360mmBazookaKai_Double",
	"RX_78GP03S": "EF_HypeBazooka_GP03S_Double",
	"RX_78GP03D": "EF_HypeBazooka_GP03S_Double",
}
var failures := 0
var checks := 0
var shots := []

func _initialize(): call_deferred("run")

func check(ok:bool, label:String):
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ",label)

func fired(a, origin, _dir, _w):
	var right = a.visual.muzzle_position(a.slot,0)
	var left = a.visual.muzzle_position(a.slot,1)
	shots.append("R" if origin.is_equal_approx(right) else ("L" if origin.is_equal_approx(left) else "?"))

func tick(a,n):
	for i in n:
		a.arsenal.step(1.0/60)
		a.visual.update_pose(1.0/60)

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var a = world.player
	a.fired.connect(fired)
	for id in CASES:
		var config = session.default_config(id,"kit_0" if id=="RX_78_3" else "standard")
		for scenario in ["intact","leftArm","rightArm","between"]:
			var label = id+" "+scenario
			a.configure(config)
			a.set_deployment_pending(false)
			a.entry_remaining = 0
			a.presentation_active = true
			a.visible = true
			var slot = a.weapon_ids.find(CASES[id])
			check(slot in a.model.main_slots, label+" launcher equipped")
			if slot < 0: continue
			a.slot = slot
			a.visual.weapon_slot = slot
			a.visual.update_pose(0.2)
			var rounds := 4 if id.begins_with("RX_78GP03") else 2
			var before = a.ammo[slot]
			if scenario in ["leftArm","rightArm"]:
				check(a.parts.break_part(a,scenario),label+" break")
				a.visual.update_pose(0)
				check(a.visual.sprites[CASES[id]].visible == (scenario=="leftArm") and a.visual.sprites[CASES[id]+"_L"].visible == (scenario=="rightArm"),label+" surviving launcher art")
			shots.clear()
			check(a.arsenal.trigger(slot),label+" trigger")
			if scenario=="between":
				for i in 60:
					tick(a,1)
					if not shots.is_empty(): break
				check(shots==["R"] and a.parts.break_part(a,"leftArm"),label+" loss after first shot")
			tick(a,90)
			var expected := []
			for i in rounds:
				if scenario=="intact" or (i%2==0) == (scenario!="rightArm"):
					expected.append("R" if i%2==0 else "L")
			check(shots==expected,label+" muzzle sequence "+str(shots)+" expected "+str(expected))
			check(before-a.ammo[slot]==expected.size(),label+" ammunition")
			if scenario not in ["leftArm","rightArm"]: continue
			tick(a,90)
			shots.clear()
			check(a.arsenal.trigger(slot),label+" repeat trigger")
			tick(a,90)
			check(shots==expected,label+" second volley")
			a.parts.break_part(a,"rightArm" if scenario=="leftArm" else "leftArm")
			tick(a,90)
			check(a.arsenal.damage_blocked(slot) and not a.arsenal.trigger(slot),label+" both arms lost")
	print("DUAL BAZOOKA ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
