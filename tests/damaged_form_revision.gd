extends SceneTree

var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,note:String):
	print("PASS " if ok else "FAIL ",note)
	if not ok:failures+=1

func run():
	var session=root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size=1
	session.room.enemies=1
	session.select_map("NEWCITY_01")
	var world=load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var a=world.player
	for id in ["MS_07H","MS_06V","RTX_440","YMT_05"]:
		var flight:bool=id=="MS_07H"
		a.configure(session.default_config(id))
		a.set_deployment_pending(false)
		a.entry_remaining=0
		a.in_space=false
		var original=a.weapon_ids.duplicate()
		if flight:
			check(a.begin_emergency_return("base-A"),"ground recall")
			a.order_flight=true
			a.abilities.step(0.1)
			check(not a.abilities.flying,"no launch during recall")
			a.cancel_emergency_return()
			a.order_flight=false
			a.abilities.step(0.1)
		a.order_flight=flight
		a.order_transform=not flight
		a.abilities.step(0.1)
		check(a.abilities.flying if flight else a.abilities.transformed,"enabled "+id)
		if flight:
			check(not a.can_emergency_return() and not a.begin_emergency_return("base-A"),"airborne recall blocked")
		var part:=""
		for key in a.parts.supported.keys():
			if a.parts.break_part(a,key):
				part=key
				break
		if part.is_empty():
			print(id," has no breakable part in this form")
			continue
		check(not a.abilities.flying and not a.abilities.transformed and not a.config.get("transformed",false) and original==a.weapon_ids and a.broken_parts.has(part),"immediate cancellation and loadout "+id+" "+part)
		a.order_flight=false
		a.order_transform=false
		a.abilities.step(15.0)
		a.order_flight=flight
		a.order_transform=not flight
		a.abilities.step(0.1)
		check(not a.abilities.flying and not a.abilities.transformed,"re-entry blocked "+id)
		a.restore()
		a.entry_remaining=0
		a.order_flight=flight
		a.order_transform=not flight
		a.abilities.step(0.1)
		check(a.abilities.flying if flight else a.abilities.transformed,"restored on respawn "+id)
	world.queue_free()
	await process_frame
	await process_frame
	print("FORM FAILURES ",failures)
	quit(failures)

