extends SceneTree

const Masks = preload("res://scripts/rendering/led_masks.gd")
const Detector = preload("res://scripts/developer/led_detector.gd")
const Paints = preload("res://scripts/network/unit_paints.gd")
const Rifle := "res://assets/shared/equipment/EF_LongRangeBeamSniperRifle.png"
const MG := "res://assets/shared/equipment/EF_90mmMG.png"
const Editor = preload("res://scripts/developer/led_editor.gd")
var checks := 0
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, what: String):
	checks += 1
	if not ok:
		failures += 1
		push_error(what)

func run():
	var s = root.get_node("Session")
	s.reset_formation()
	s.create_room()
	s.select_map("TRAINING")
	s.room.team_size = 1
	s.room.enemies = 1
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	var a = w.player
	a.configure(s.default_config("RGM_79_G_SP","kit_2"))
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.visible = true
	a.presentation_active = true
	var v = a.visual
	v.update_pose(0)
	var img := Paints.original(Rifle)
	check(img.get_size() == Vector2i(20,100) and img.get_pixel(9,49).g > 0.8,"scope glint in original canvas")
	check(Masks.points(Rifle,img.get_size()).size()==3,"manual lens override")
	check(Masks.points(Rifle,Vector2i(19,100)).is_empty(),"mismatched dimensions rejected")
	check(Detector.detect(MG,Paints.original(MG)).size()==3,"green MG scope")
	check(Detector.detect("body",Image.create(6,6,false,Image.FORMAT_RGBA8)).is_empty(),"transparent regions skipped")
	var idle = v.sensor_leds.EF_LongRangeBeamSniperRifle_Idle
	var attack = v.sensor_leds.EF_LongRangeBeamSniperRifle_Attack
	var stowed = v.sensor_leds.EF_LongRangeBeamSniperRifle_NotUsing
	check(idle.is_visible_in_tree() and not attack.is_visible_in_tree() and not stowed.is_visible_in_tree(),"idle lens only")
	check(idle.texture == attack.texture and idle.texture == stowed.texture,"same source shares mask")
	a.order_scoped = true
	v.apply_pose()
	check(attack.is_visible_in_tree() and not idle.is_visible_in_tree(),"scope follows firing art")
	a.order_scoped = false
	var original = idle.texture
	v.paint_overrides[Rifle] = Paints.battle_texture(Rifle,Paints.render(Rifle,{img.get_pixel(8,49).to_html(false):"10ff30"}))
	v.refresh_layer_textures()
	check(original != idle.texture and idle.texture.get_image().get_pixel(13,54).g>idle.texture.get_image().get_pixel(13,54).r,"paint changes only painted emission")
	v.paint_overrides.clear()
	v.refresh_layer_textures()
	check(original == idle.texture,"unpainted cache unaffected")
	a.slot = a.model.main_slots[0]
	v.weapon_slot = a.slot
	v.apply_pose()
	check(not idle.is_visible_in_tree() and not attack.is_visible_in_tree() and stowed.is_visible_in_tree(),"holster lens only")
	a.parked_by = 0
	v.clock = 2
	v.apply_pose()
	check(not stowed.is_visible_in_tree(),"abandoned weapon off")
	a.parked_by = -1
	v.dead = true
	check(not stowed.is_visible_in_tree(),"destroyed unit off")
	a.configure(s.default_config("MS_06E"))
	a.set_deployment_pending(false)
	a.visible = true
	v.update_pose(0)
	check(v.sensor_leds.ShoulderL.is_visible_in_tree() and v.sensor_leds.ShoulderR.is_visible_in_tree(),"recon shoulder lamps")
	a.broken_parts["leftArm"] = true
	v.apply_pose()
	check(not v.sensor_leds.ShoulderL.is_visible_in_tree() and v.sensor_leds.ShoulderR.is_visible_in_tree(),"broken limb off independently")
	w.queue_free()
	await process_frame
	var ui = load("res://scenes/developer/developer.tscn").instantiate()
	root.add_child(ui)
	while not ui.session.ready_catalog: await process_frame
	ui.session.load_unit("RGM_79")
	ui.get_node("Margin/Layout/Footer/EditLED").pressed.emit()
	var panel: Editor = ui.get_child(-1)
	panel.output = "user://equipment-led-test.json"
	check(panel.paths.has(MG),"optional kit appears in editor")
	check(not panel.paths.has(ui.session.preview_model().unit.materials.icon),"catalog portrait is not a lamp layer")
	panel.select_path(MG)
	await process_frame
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = panel._origin()+Vector2(6.5,12.5)*panel.zoom
	panel._input_pixel(click)
	check(panel.indices.size()==2 and panel.pending.has(MG),"pixel toggle")
	panel._input_pixel(click)
	check(panel.indices.size()==3 and panel.pending.is_empty(),"pixel restore")
	panel.preview.button_pressed = true
	check(panel.glow.visible and panel.glow.texture != null,"preview")
	click.button_index = MOUSE_BUTTON_RIGHT
	panel._input_pixel(click)
	check(panel.indices.size()==2,"right button removes a baked lamp")
	panel._restore()
	check(panel.indices.size()==3 and panel.pending.is_empty(),"restore mask")
	panel._change([])
	panel.select_path(panel.paths.back())
	panel.select_path(MG)
	check(panel.indices.is_empty(),"explicit empty mask survives selection")
	var output := panel.output
	panel._save()
	var saved = Masks.read(output)
	check(saved.has(MG) and saved[MG][2].is_empty(),"disabled mask persists separately")
	ui.queue_free()
	await process_frame
	print("EQUIPMENT LED ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
