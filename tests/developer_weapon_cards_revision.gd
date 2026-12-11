extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 if not ok:failures+=1;push_error(label)
func run():
 create_timer(60).timeout.connect(func():quit(99))
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 ui.page=1;ui.render()
 for i in range(4):await process_frame
 var sc=ui.middle.get_node("WeaponList")
 check(ui.radar.is_visible_in_tree() and not ui.slots.visible,"radar replaces old grid")
 check(sc.get_v_scroll_bar().visible,"vertical scrollbar visible")
 check(sc.get_node("Cards").get_child_count()==10,"all slots accessible in list")
 var cost_before=int(ui.session.variant().cost)
 var other_cost=int(ui.session.documents[ui.session.current_unit].variants[1].cost)
 ui.middle.get_node("KitCost/Value").value=cost_before+123
 check(int(ui.session.variant().cost)==cost_before,"cost draft waits for confirmation")
 ui.middle.get_node("KitCost/Confirm").pressed.emit()
 check(int(ui.session.preview_model().cost)==int(ui.session.variant().unit.stats.cost)+cost_before+123,"confirmed kit cost reaches runtime")
 check(int(ui.session.documents[ui.session.current_unit].variants[1].cost)==other_cost,"cost change affects only selected kit")
 var base_before=int(ui.session.variant().unit.stats.cost)
 ui.session.variant().unit.stats.cost=base_before+50
 check(int(ui.session.preview_model().cost)==base_before+50+cost_before+123,"base cost independently contributes to total")
 ui.session.variant().unit.stats.cost=base_before
 sc=ui.middle.get_node("WeaponList")
 var row=sc.get_node("Cards").get_child(1)
 row.get_node("Card").pressed.emit()
 check(ui.slot_kind=="default_main" and ui.slot_index==1,"card selects correct detail")
 sc=ui.middle.get_node("WeaponList")
 sc.get_node("Cards").get_child(1).get_node("Change").pressed.emit()
 check(ui.picker.visible,"row change opens weapon picker")
 var id=str(ui.session.variant().weapons[ui.candidates()[0]].id)
 ui.picker_callback.call(id);ui.picker.hide()
 check(str(ui.session.variant().weapons[ui.candidates()[0]].id)==id,"change updates selected slot")
 for i in range(4):await process_frame
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/developer-weapon-cards.png")
 sc=ui.middle.get_node("WeaponList");sc.scroll_vertical=200
 ui.render()
 for i in range(4):await process_frame
 check(ui.middle.get_node("WeaponList").scroll_vertical==200,"selection preserves list scroll")
 ui.session.reset();ui.queue_free();await process_frame
 print("WEAPON CARDS failures=",failures)
 quit(1 if failures else 0)
