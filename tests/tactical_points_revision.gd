extends SceneTree

var failures := 0
var checks := 0

func _initialize(): call_deferred("run")

func check(ok:bool, label:String):
	checks += 1
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures += 1

func gun_visible(visual, name:String) -> bool:
	return visual.sprites.has(name) and visual.sprites[name].visible and visual.sprites[name].texture != null

func check_weapons(session, a):
	for kit in ["kit_2","kit_4","kit_0"]:
		a.configure(session.default_config("RGM_79SP2",kit))
		check(a.abilities.by_id.has("emergency_evasion"), "GM Sniper II emergency evasion "+kit)
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.presentation_active = true
		a.visible = true
		var gun := "EF_90mmMG" if kit=="kit_0" else "EF_BeamGun"
		var other := "EF_BeamGun" if kit=="kit_0" else "EF_90mmMG"
		var visual = a.visual
		a.slot = int(a.model.main_slots[2])
		visual.weapon_slot = a.slot
		visual.update_pose(0)
		visual.update_pose(0.2)
		check(a.weapon_ids[a.slot] == gun,kit+" actual weapon")
		check(gun_visible(visual,gun) and visual.last_texture_paths[gun].ends_with("/"+gun+".png") and not gun_visible(visual,gun+"_NotUsing"),kit+" correct handheld texture")
		check(not gun_visible(visual,other) and not gun_visible(visual,other+"_NotUsing"),kit+" no stale gun art")
		a.slot = int(a.model.main_slots[1])
		visual.weapon_slot = a.slot
		visual.update_pose(0.2)
		check(not gun_visible(visual,gun) and gun_visible(visual,gun+"_NotUsing") and not gun_visible(visual,other+"_NotUsing"),kit+" correct stowed texture")

func tap(ui, pos:Vector2):
	var event := InputEventScreenTouch.new()
	event.position = pos
	event.pressed = true
	ui.map_input(event)

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("NEWCITY_01")
	session.room.merge({"team_size":2,"enemies":2,"player_team":0,"faction":false},true)
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var w = screen.world
	w.set_physics_process(false)
	w.ai_enabled = false
	screen.selection_remaining = 0
	screen._deploy()
	screen.intro_remaining = 0
	w.suspended = false
	w.player.entry_remaining = 0
	var s = w.strategic
	var ui = screen.support_ui
	var team = w.player.team
	var mate = w.actors[1]
	var points = w.economy.tactical_points
	var balance = w.economy.balance(w.player.actor_id)
	mate.set_deployment_pending(false)
	check(not s.training and mate.team == team and team==0 and points==[0,0],"normal match begins at zero")
	w.gauge=[1000,1000]
	for i in 60: w._physics_process(1.0/60)
	check(points==[10.0,10.0],"one full battle second at parity")
	w.suspended=true
	w._physics_process(1)
	check(points==[10.0,10.0],"pause freezes team balances")
	w.suspended=false
	w.gauge=[900,1000]
	w.elapsed=2.0
	s.step(1)
	check(points==[22.5,20.0],"2.5 deficit bonus")
	w.gauge=[900,850]
	w.elapsed=3.0
	s.step(1)
	check(points==[32.5,32.5],"deficit changes sides")
	var pos := Vector2(1000,1200)
	check(not s.deploy("bombing",pos) and points[team]==32.5 and s.cooldown(team,"bombing")==0,"insufficient TP no cooldown")
	points[team]=5000.0
	check(s.deploy("bombing",pos) and not s.deploy("bombing",pos,mate) and points[team]==4500 and s.cooldown(team,"bombing")==30,"shared raid cost and cooldown")
	check(s.deploy("field",pos,mate) and points[team]==3500 and s.remaining==60 and s.cooldown(team,"field")==180,"field is separately available for teammate")
	screen._toggle_map()
	for i in 3: await process_frame
	ui._refresh_cards()
	check(ui.buttons.bombing.get_node("CallSupport").disabled and not ui.buttons.device.get_node("CallSupport").disabled,"support controls follow team deadlines")
	var hq = w.recall_bases(team)[0]
	var center := Vector2(hq.x,hq.y)
	var building = w.city.buildings["hq-"+str(hq.id)]
	var saved = building.hp
	building.hp=0
	check(not s.deploy("device",center) and points[team]==3500,"destroyed HQ rejected before debit")
	building.hp=saved
	ui.select("device")
	var rect:Rect2 = ui.map.map_rect()
	tap(ui,rect.get_center())
	check(ui.mode=="device" and points[team]==3500 and s.devices.is_empty(),"missed touch keeps base targeting")
	tap(ui,rect.position+center*rect.size/Vector2(session.city.width,session.city.height))
	check(s.devices.size()==1 and not screen.tactical_map.visible and points[team]==2000 and s.cooldown(team,"device")==180,"touch live HQ summons device once")
	if not s.devices.is_empty():
		var drop = s.devices[0].position
		check(drop.distance_to(center)>=219 and drop.distance_to(center)<=621 and not w.city.grid.is_point_solid(w.city.cell_for(drop)),"spawn beside HQ on walkable cell")
	check(w.economy.balance(w.player.actor_id)==balance,"no personal budget spent")
	w.elapsed+=30
	s.step(30)
	check(s.cooldown(team,"bombing")==0 and s.cooldown(team,"field")==150 and s.jammed(pos),"raid ready during interference")
	var other := Vector2(session.city.width-500,session.city.height-500)
	points[1]=1000.0
	var enemy = w.actors[2]
	enemy.set_deployment_pending(false)
	check(s.deploy("field",other,enemy) and s.jammed(pos) and s.jammed(other),"both teams have independent interference")
	check(s.crosses_field(pos-Vector2(3200,0),pos+Vector2(3200,0)) and s.crosses_field(other-Vector2(3200,0),other+Vector2(3200,0)),"missiles crossing either zone lose tracking")
	ui._refresh_cards()
	check(ui.buttons.field.get_node("Row/Slot").text=="30s","opposing field does not restart allied timer")
	w.elapsed+=30
	s.step(30)
	check(not s.jammed(pos) and s.jammed(other) and s.cooldown(team,"field")==120,"60 second field expires independently")
	w.elapsed+=120
	s.step(120)
	check(s.cooldown(team,"field")==0 and s.cooldown(team,"device")==0,"both long cooldowns expire")
	check_weapons(session,w.player)
	screen.queue_free()
	await process_frame
	print("TACTICAL ",checks," checks, ", failures," failures")
	quit(1 if failures else 0)
