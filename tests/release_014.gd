extends SceneTree
var checks:=0
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,message:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",message)
 if not ok:failures+=1
func run():
 create_timer(40).timeout.connect(func():quit(1))
 root.size=Vector2i(1600,900)
 var session=root.get_node("Session");var catalog=root.get_node("Catalog")
 session.save_path="user://release014-test.json";session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu);menu.show_section("base")
 session.formation[1]=session.default_config("RX_75R");menu.show_page("formation")
 for i in range(5):await process_frame
 var formation=menu.page_content.get_child(0)
 var preview_a=formation.get_node("Body/Cards/Slot0").preview;var preview_b=formation.get_node("Body/Cards/Slot1").preview
 check(preview_a.viewport.world_2d!=preview_b.viewport.world_2d,"formation viewports isolate unit transforms and canvas rendering")
 check(menu.find_child("PilotAvatar",true,false).icon!=null,"pilot portrait is adjacent to identity")
 check(not catalog.index.MS_09R.wip,"standard Rick Dom is available outside WIP")
 var first_card=formation.get_node("Body/Cards/Slot0")
 check(first_card.cost.get_parent().get_parent()==first_card.cooldown.get_parent().get_parent() and first_card.kit.is_visible_in_tree(),"formation shows a compact cost and cooldown row alongside the kit")
 var avatar=load("res://scripts/ui/avatar_picker.gd").new();menu.add_child(avatar)
 check(avatar.NAMES.all(func(n):return ResourceLoader.exists("res://assets/pilots/"+n)),"all five original pilot avatars are imported")
 avatar.choose("res://assets/pilots/Pilot_ZEON_0079_Common_1.png");session.load_profile()
 check(session.pilot_avatar.ends_with("Pilot_ZEON_0079_Common_1.png"),"avatar choice persists with profile")
 var backup:PackedByteArray=FileAccess.get_file_as_bytes("user://pilot_avatar.jpg") if FileAccess.file_exists("user://pilot_avatar.jpg") else PackedByteArray()
 var source:=Image.create(180,100,false,Image.FORMAT_RGB8);source.fill(Color.RED);source.save_png("user://avatar014-source.png")
 var upload=load("res://scripts/ui/avatar_picker.gd").new();menu.add_child(upload)
 check(upload.import_image("user://avatar014-source.png"),"avatar upload accepts image and writes local portrait")
 var cropped:=Image.load_from_file("user://pilot_avatar.jpg")
 check(cropped.get_size()==Vector2i(96,96),"uploaded avatar is center-cropped and resized to original 96 pixels")
 if backup.is_empty():DirAccess.remove_absolute("user://pilot_avatar.jpg")
 else:
  var restore:=FileAccess.open("user://pilot_avatar.jpg",FileAccess.WRITE);restore.store_buffer(backup);restore.close()
 menu.queue_free();await process_frame
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen);screen.set_process(false);screen.set_physics_process(false)
 var world=screen.world;world.set_physics_process(false);var actor=world.player
 actor.invulnerable=0;actor.entry_remaining=0
 for id in ["RX_75","RX_75R","RMV_1"]:
  actor.configure(session.default_config(id));actor.visual.clock=0.18;actor.visual.moving=false;actor.visual.update_pose(0)
  for layer in actor.visual.layers:
   if not layer.get("frameWhileMoving",false):continue
   actor.visual.moving=false;actor.visual.update_pose(0)
   check(actor.visual.sprites[layer.name].frame==0,id+" stationary track frame is zero")
   actor.visual.moving=true;actor.visual.update_pose(0);check(actor.visual.sprites[layer.name].frame==2,id+" moving track advances")
   actor.visual.moving=false
 actor.configure(session.default_config("RX_75R"));actor.invulnerable=0;actor.entry_remaining=0
 actor.position=Vector2(4000,3000);actor.set_deployment_pending(false)
 var slot:int=actor.model.main_slots[2];actor.slot=slot
 actor.facing=0
 check(actor.arsenal.request_artillery(slot,actor.position+Vector2(1200,0)),"mortar request starts original channel")
 actor.arsenal.artillery_age=2.4;actor.visual.update_pose(0)
 check(actor.visual.visibility_state().artilleryActive and actor.visual.sprites.Mortar_Body.visible and not actor.visual.sprites.Body.visible,"mortar swaps to deployed chassis and body layers")
 var expected:Dictionary=actor.visual.pose_for("RX75R_Mortar_Recoil",0.3,false)
 check(actor.visual.current_pose==expected,"mortar pose follows source animation schedule and recoil time")
 actor.arsenal.step(9);actor.visual.update_pose(0)
 check(not actor.visual.visibility_state().artilleryActive,"mortar recovery restores normal render state")
 actor.configure(session.default_config("RGM_79"));actor.slot=1;actor.visual.play_attack("Common_Shoot_A");actor.switch_weapon(0)
 check(actor.visual.attack_clip.is_empty() and actor.visual.attack_rate==1,"weapon switch clears prior shooting pose")
 session.settings.particles=false;actor.boosting=true;actor.visual.boosting=true;actor.presentation_active=true;actor.hp=actor.attributes.hp
 world.propulsion_fx.step(0.1);world.propulsion_fx._process(0.01)
 check(world.propulsion_fx.jet_batch.visible_instance_count>0 and world.propulsion_fx.trails.is_empty(),"particles off preserves engine flames but removes optional trails")
 var count:int=world.effects.size();world.camera.position=actor.position;world.asset_effect("Explosion_Hit_1",actor.position,0)
 check(world.effects.size()>count,"particles off preserves impact and explosion effects")
 check(screen.hud.get_node("Vitals/HP").get_theme_stylebox("fill").bg_color.g==1.0,"compact durability bar has green fill")
 world.gauge=[1234,0];world.finish_match()
 var ending=screen.hud.get_node("BattleResult");ending.set_process(false)
 check(not screen.message_panel.visible and not ending.panel.visible,"match ends in CUTIN instead of instant results")
 ending.advance(ending.FADE_IN+1.9);check(not ending.panel.visible and ending.shade.color.a<0.5,"victory holds for two seconds before darkening")
 ending.advance(ending.DARKEN+0.2);check(ending.panel.visible and ending.shade.color.a==1,"results open only after full fade to dark")
 check(ending.result.rows.size()==2,"results contain each participant")
 screen.queue_free();await process_frame
 print("RELEASE 014 ",checks," checks, ",failures," failures");quit(failures)
