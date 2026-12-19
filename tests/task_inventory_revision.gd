extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
 else:print("PASS: ",label)
func copies(items:Array)->int:
 return items.filter(func(item):return item.unit=="RGM_79_G").size()
func run():
 var session=root.get_node("Session")
 session.save_path="user://task_inventory_revision.json"
 session.task_states.clear();session.task_progress.clear()
 session.hangar_units=[session.default_config("RGM_79_G")]
 session.hangar_capacity=50
 session.technology=load("res://scripts/core/technology.gd").normalize({})
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate()
 root.add_child(menu)
 await process_frame
 menu.show_section("base");menu.show_page("customize")
 await process_frame
 var page=menu.pages.active_nodes[0]
 page.get_node("Roster/Search").text="RGM_79_G";page.refresh_roster()
 check(page.roster_buttons.size()==1,"one copy before accepting the first mission")
 menu.show_section("contact");menu.show_page("tasks")
 await process_frame
 var tasks=menu.pages.active_nodes[0]
 var id="EFSF_Main_01"
 tasks.task_detail.get_child(-1).pressed.emit()
 for i in range(5):
  session.record_task_event({"mode":"large_battle","faction":"EFSF","era":"0079T1","kind":"kill","metric":"kills","player_unit":"RGM_79_G","target_unit":"MS_06F","amount":1})
 tasks._refresh_tasks()
 await process_frame
 check(session.task_ready(id),"five kills enable claim")
 tasks.task_detail.get_child(-1).pressed.emit()
 await process_frame
 check(session.task_state(id)=="completed" and copies(session.hangar_units)==2,"duplicate model added as independent inventory")
 check(menu.find_child("Resource_credits",true,false).text=="1000" and menu.find_child("Resource_materials",true,false).text=="1000","balances refresh immediately")
 check(not session.complete_task(id) and copies(session.hangar_units)==2,"claim cannot repeat")
 menu.show_section("base");menu.show_page("customize")
 await process_frame
 page=menu.pages.active_nodes[0]
 check(page.roster_buttons.size()==2 and page.get_node("Roster/Capacity").value==2,"retained page refreshes inventory and count")
 check(page.get_node("Roster/Search").text=="RGM_79_G","retained page preserves search")
 if page.roster_buttons.has(1):
  page.roster_buttons[1].pressed.emit()
  check(page.hangar_index==1,"reward has its own selectable row")
 session.load_profile()
 check(copies(session.hangar_units)==2 and not session.complete_task(id),"reloading preserves both copies and claim state")
 var catalog=load("res://scripts/core/task_catalog.gd")
 catalog.cached.append({"id":"reward_fixture","objectives":[],"accept_rewards":[{"kind":"unit_stock","id":"RGM_79_G","amount":2}]})
 session.hangar_units.clear();session.hangar_capacity=1;session.hangar_emptied_by_sale=true
 var path=session.save_path
 session.save_path="user://invalid_missing_directory/claims.json"
 check(not session.accept_task("reward_fixture") and session.hangar_units.is_empty() and session.hangar_emptied_by_sale and session.hangar_capacity==1,"failed save rolls back grant and capacity")
 session.save_path=path
 check(session.accept_task("reward_fixture") and copies(session.hangar_units)==2 and session.hangar_capacity==2 and not session.hangar_emptied_by_sale,"accept reward fills previously sold-out hangar")
 catalog.cached.append({"id":"invalid_fixture","objectives":[],"rewards":[{"kind":"credits","amount":500},{"kind":"unit_stock","id":"NO_SUCH_UNIT"}]})
 check(session.accept_task("invalid_fixture") and not session.complete_task("invalid_fixture") and session.task_state("invalid_fixture")=="accepted" and int(session.technology.resources.credits)==1000,"invalid reward cannot silently complete or grant partially")
 menu.queue_free()
 await process_frame
 print("TASK INVENTORY failures=",failures)
 quit(1 if failures else 0)
