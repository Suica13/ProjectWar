extends SceneTree
var failures=0
var checks=0
func check(ok,label):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while not ui.session.ready_catalog:await process_frame
 var s=ui.session
 var original=s.default_kit_id()
 s.kit_index=1;ui.render()
 ui.get_node("Margin/Layout/Body/Left/DefaultKit").pressed.emit()
 var selected=str(s.variant().id)
 check(s.default_kit_id()==selected and selected!=original,"checkbox selects current kit as default")
 check(s.pending(),"default kit is an unsaved draft")
 var store=load("res://scripts/core/authored_catalog.gd")
 var doc=s.documents[s.current_unit].duplicate(true)
 check(store.validate(doc).is_empty(),"default kit validates")
 var entry=store.entry(doc,"test")
 check(entry.defaultKit==selected and entry.cost==int(s.variant().unit.stats.cost)+int(s.variant().cost),"catalog exposes default kit and its cost")
 var definition=load("res://scripts/core/unit_definition.gd").new();definition.data=doc
 check(definition.variant().id==selected,"runtime empty kit uses authored default")
 check(definition.variant(original).id==original,"explicit player selection preserved")
 var catalog=root.get_node("Catalog");var old_entry=catalog.index[s.current_unit]
 catalog.index[s.current_unit]=entry
 var session=root.get_node("Session")
 check(session.default_config(s.current_unit).kit==selected,"new player config uses default")
 check(session.default_config(s.current_unit,original).kit==original,"existing player config unchanged")
 catalog.index[s.current_unit]=old_entry
 s.delete_kit()
 check(s.default_kit_id()==str(s.documents[s.current_unit].variants[0].id),"deleting default chooses valid remaining kit")
 s.reset();check(s.default_kit_id()==original,"reset restores persisted default")
 doc.defaultKit="missing"
 check(not store.validate(doc).is_empty(),"invalid default rejected")
 ui.queue_free();await process_frame
 print("DEFAULT KIT checks=",checks," failures=",failures);quit(1 if failures else 0)
