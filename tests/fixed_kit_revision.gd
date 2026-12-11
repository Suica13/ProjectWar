extends SceneTree
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
 checks+=1
 if not ok: failures+=1;print("FAIL: ",label)
func run():
 create_timer(120).timeout.connect(func():quit(99))
 var catalog=root.get_node("Catalog")
 var session=root.get_node("Session")
 var count:=0
 for entry in catalog.entries:
  for variant in catalog.definition(entry.id).data.variants:
   var normal=catalog.model({"unit":entry.id,"kit":variant.id})
   var legacy=catalog.model({"unit":entry.id,"kit":variant.id,"main_slots":[999],"secondary_slots":[],"shield":false,"shield_id":"invalid","ai_preset":true})
   check(normal.main_slots==legacy.main_slots and normal.secondary_slots==legacy.secondary_slots, str(entry.id)+" ignores old slot choices")
   check(normal.cost==legacy.cost and normal.unit.layers==legacy.unit.layers,str(entry.id)+" kit cost and visuals stable")
   check(int(normal.cost)==int(variant.unit.stats.cost)+int(variant.cost), "cost is base plus kit")
   check(str(normal.kit_name)==str(variant.get("name",variant.id)), "kit name")
   count+=1
 session.reset_formation();session.save_path="res://artifacts/fixed-kit-profile.json"
 var ui=load("res://scenes/main_menu/pages/base/customization.tscn").instantiate();root.add_child(ui)
 await process_frame
 check(not ui.has_node("Body/Equipment/Content/Details/Replacement"),"candidate panel removed")
 check(ui.kit_ids.size()==catalog.definition("RGM_79").data.variants.size(),"all kits selectable")
 session.formation[0].main_slots=[999]
 ui.select_kit(2)
 check(session.formation[0].kit==ui.kit_ids[2] and not session.formation[0].has("main_slots"),"kit selection clears legacy overrides")
 check(ui.model.kit==ui.kit_ids[2],"kit selection refreshes actual equipment")
 if DisplayServer.get_name()!="headless":
  await process_frame;await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/fixed-kit-customization.png")
 ui.queue_free();await process_frame
 print("FIXED KITS variants=",count," checks=",checks," failures=",failures)
 quit(1 if failures else 0)
