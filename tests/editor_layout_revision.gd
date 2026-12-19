extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok: failures+=1
func run():
 var registry=load("res://scripts/ui/menu_page_registry.gd")
 for id in registry.SCENES:
  var page=registry.create(id)
  check(page.size.x>=1000 and page.size.y>=500, "standalone page has design rectangle: "+id)
  check(page.theme!=null,"standalone page has authored theme: "+id)
  page.free()
 var settings=load("res://scenes/shared/settings.tscn").instantiate()
 check(settings.has_node("Panel/Column/Tabs/Visual/QualityRow/Quality"),"settings aligned rows exist before ready")
 check(settings.has_node("Panel/Column/Tabs/Sound/masterRow/master/Step10"),"volume cells exist before ready")
 check(settings.has_node("Panel/Column/Footer/MainMenu"),"settings footer exists before ready")
 settings.free()
 var hud=load("res://scenes/battle/pages/battle_hud.tscn").instantiate()
 check(hud.has_node("WeaponBar/Primary/Icon") and hud.has_node("WeaponBar/Secondary/Ammo"),"weapon card contents exist before ready")
 check(hud.get_node("WeaponBar/Primary").scene_file_path.ends_with("weapon_card.tscn"),"weapon slots use reusable scene")
 check(hud.get_node("Vitals").anchor_top==1 and hud.get_node("Vitals").anchor_left==0.5,"bottom HUD uses saved anchors")
 hud.free()
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu);menu._launch_battle()
 var screen=menu.battle_screen;screen.world.set_physics_process(false)
 var bar=screen.weapon_bar
 bar.offset_left+=12;bar.offset_right+=12
 var saved_left:float=bar.offset_left;var saved_right:float=bar.offset_right
 screen._layout()
 check(is_equal_approx(bar.offset_left,saved_left) and is_equal_approx(bar.offset_right,saved_right),"runtime layout preserves authored weapon offsets")
 menu.queue_free();await process_frame;await process_frame
 print("EDITOR LAYOUT failures=",failures);quit(failures)
