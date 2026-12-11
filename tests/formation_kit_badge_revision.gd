extends SceneTree
var failures=0
var checks=0
func check(ok,label):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
 var stats=load("res://scripts/ui/unit_statistics.gd")
 var units=load("res://scripts/core/mobility_units.gd")
 var unit={"mobility":{"units":"mod_panel","moveSpeed":100,"boostSpeed":155,"moveRotateSpeed":125,"boostRotateSpeed":125},"equipmentBoostSpeedPenalty":-15,"equipmentTurnSpeedPenalty":-5}
 var speed=stats.movement(unit)
 check(is_equal_approx(speed[1],140),"155 minus 15 displays 140 instead of 149")
 check(is_equal_approx(speed[2],120) and is_equal_approx(speed[3],120),"turn modifier uses panel points")
 check(is_equal_approx(units.panel_speed(units.equipment_speed_delta(unit)),-15),"runtime speed modifier converts back exactly")
 check(is_equal_approx(units.panel_turn(units.equipment_turn_delta(unit)),-5),"runtime turn modifier converts back exactly")
 var session=root.get_node("Session");session.save_path="user://kit_badge_revision_test.json";session.reset_formation();session.create_room()
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu)
 menu.show_section("base");menu.show_page("formation")
 for i in range(5):await process_frame
 var formation=menu.page_content.get_child(0)
 var badge=formation.get_node("Body/Cards/Slot0").kit
 check(badge is Button and not badge.read_only,"formation badge is actionable")
 var variants=root.get_node("Catalog").definition(session.formation[0].unit).data.variants
 badge.pressed.emit();await process_frame
 var popup=formation.get_children().filter(func(n):return n is PopupMenu)[0]
 check(popup.item_count==variants.size(),"popup lists unit kits")
 popup.id_pressed.emit(1);popup.hide()
 check(session.formation[0].kit==variants[1].id,"click changes formation kit")
 check(badge.text==str(variants[1].get("name",variants[1].id)),"card immediately displays selected kit")
 var deployment=load("res://scenes/battle/pages/deployment.tscn").instantiate();root.add_child(deployment)
 var read_only=deployment.find_child("Slot0",true,false).get_node("Margin/Row/Info/Equipment")
 check(read_only.read_only and read_only.mouse_filter==Control.MOUSE_FILTER_IGNORE and read_only.focus_mode==Control.FOCUS_NONE,"deployment badge does not intercept deployment clicks")
 check(read_only.get_script()==badge.get_script(),"both cards share kit badge styling")
 deployment.queue_free();menu.queue_free();await process_frame
 print("KIT BADGE checks=",checks," failures=",failures);quit(1 if failures else 0)
