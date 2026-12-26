extends SceneTree

const Card = preload("res://scripts/ui/weapon_card.gd")
var failures := 0

func check(ok:bool, label:String):
	if not ok:
		failures += 1
		push_error(label)

func _initialize(): call_deferred("run")

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_physics_process(false)
	screen.set_process(false)
	var w = screen.world
	w.set_physics_process(false)
	w.suspended = false
	w.ai_enabled = false
	screen.deploying = false
	screen.deployment.hide()
	screen.intro_remaining = 0
	screen.touch_mode = false
	screen.training_panel.hide()
	screen.training_panel.switch_player(session.default_config("RGM_79T"))
	var a = w.player
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.switch_weapon(2)
	a.arsenal.switch_remaining = 0
	a.arsenal.weapon_ready[2] = 0
	a.ammo[1] = 7
	a.arsenal.reserves[1] = 38
	check(Card.ammo_text(a,1,Card.ammo_counts(a,1))=="7/38","magazine and reserve")
	check(Card.ammo_text(a,2,Card.ammo_counts(a,2))=="1000/1000","construction resources")
	check(Card.ammo_text(a,0,Card.ammo_counts(a,0))=="∞","saber")
	screen.builder.open()
	screen._update_player_marker()
	check(screen.builder.wheel and not screen.player_marker.visible,"marker hidden under build wheel")
	screen.builder.cancel()
	screen.training_panel.switch_player(session.default_config("RX_78_2"))
	a = w.player
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.position = Vector2(2100,1500)
	w.camera.position = a.position
	w.spatial.rebuild(w.actors)
	var slot:int = a.weapon_ids.find("EF_RX_78_2_BR")
	check(slot>=0 and a.arsenal.plans[slot].has_heat,"beam rifle")
	a.arsenal.locked[slot] = true
	a.arsenal.heats[slot] = 79.0
	a.arsenal.reserves[slot] = 5
	var counts := Card.ammo_counts(a,slot)
	check(counts.x==a.ammo[slot]+5 and counts.y==a.arsenal.plans[slot].reserve_limit,"heat reserve pool")
	await process_frame
	var wheel = screen.weapon_wheel
	wheel.open_touch(false)
	check(wheel.visible and slot in wheel.slots,"rifle in primary wheel")
	if wheel.visible:
		var index:int = wheel.slots.find(slot)
		wheel.point(Vector2.from_angle(index*TAU/wheel.slots.size()-PI/2),0.1)
		screen._update_player_marker()
		wheel.advance(0.15)
		await process_frame
		check(wheel.visible and wheel.selected==index and not screen.player_marker.visible,"overheated slot stays selectable")
		if "--wheel-shot" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://Tester/EditorCheck/weapon_heat52.png")
		a.arsenal.locked[slot] = false
		a.arsenal.heats[slot] = 0.0
		wheel.advance(0.1)
		await process_frame
		check(wheel.visible and wheel.selected==index,"cooldown preserves selection")
		wheel.cancel()
		wheel.open_touch(true)
		check(wheel.visible and wheel.secondary,"secondary wheel")
		await process_frame
		wheel.cancel()
	print("WHEEL READOUT failures=",failures)
	quit(1 if failures else 0)
