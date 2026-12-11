extends SceneTree
var failures=0
var checks=0
func check(ok,label):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
 create_timer(90).timeout.connect(func():quit(99))
 var book=load("res://scripts/developer/unit_attribute_workbook.gd")
 var catalog=root.get_node("Catalog")
 DirAccess.make_dir_recursive_absolute("res://artifacts/exports")
 var path="res://artifacts/exports/非WIP单位基础属性.xlsx"
 var result=book.export_file(path,catalog)
 check(result.error.is_empty() and result.count==catalog.entries.filter(func(e):return not e.get("wip",false) and not book.document(catalog,{},str(e.id)).variants[0].unit.get("wip",false)).size(),"exports all non WIP units")
 var original=book.read_table(path)
 check(original.error.is_empty(),"xlsx opens using native reader")
 var roundtrip=book.import_file(path,catalog,{})
 check(roundtrip.error.is_empty() and roundtrip.count==0,"unchanged workbook imports without changes")
 if FileAccess.file_exists("res://artifacts/unit-attributes-shared-strings.xlsx"):
  var shared=book.read_table("res://artifacts/unit-attributes-shared-strings.xlsx")
  check(shared.error.is_empty() and not shared.rows.is_empty(),"Excel shared strings and worksheet relationship resolve")
  check(not book.import_file("res://artifacts/unit-attributes-formula.xlsx",catalog,{}).error.is_empty(),"formulas rejected instead of using cached values")
 var specs=book.columns();var rows=[]
 for raw in original.rows:
  var row=[]
  for i in range(specs.size()):row.append(raw.get(i,null))
  rows.append(row)
 var idx=rows.find(rows.filter(func(row):return row[0]=="RGM_79")[0])
 check(rows[idx][2]=="EFSF" and rows[idx][3]=="0079T1","faction and era exported separately")
 check(specs.size()==36,"fixed parameters excluded from spreadsheet")
 var legacy=rows.duplicate(true)
 legacy[0].append("EN")
 legacy[idx].append(999)
 var legacy_path="res://artifacts/unit-attribute-fixed-fields.xlsx"
 book.write_workbook(legacy_path,legacy,[["测试","说明"]])
 var ignored=book.import_file(legacy_path,catalog,{})
 check(ignored.error.is_empty() and ignored.count==0,"old workbook cannot modify fixed parameters")
 check(not specs.any(func(c):return c[1]=="stats.en"),"EN absent from exported schema")
 var role_index=specs.find(["单位属性","combatRole"])
 check(role_index>=0,"role exported as editable column")
 var role_rows=rows.duplicate(true)
 var new_role="支援" if rows[idx][role_index]!="支援" else "突击"
 role_rows[idx][role_index]=new_role
 var role_path="res://artifacts/unit-role-edit.xlsx"
 book.write_workbook(role_path,role_rows,[["测试","说明"]])
 var role_import=book.import_file(role_path,catalog,{})
 check(role_import.error.is_empty() and role_import.count==1,"Chinese role imports")
 if role_import.error.is_empty():
  check(role_import.documents.RGM_79.variants.all(func(v):return book.Roles.label(v.unit)==new_role),"role applies to every kit")
 role_rows[idx][role_index]="不存在"
 book.write_workbook(role_path,role_rows,[["测试","说明"]])
 check(not book.import_file(role_path,catalog,{}).error.is_empty(),"invalid role rejects entire workbook")
 var hp=specs.find(["耐久","stats.hp"])
 rows[idx][hp]=43210
 var fixture="res://artifacts/unit-attribute-edit.xlsx"
 check(book.write_workbook(fixture,rows,[["测试","说明"]])==OK,"edited workbook writes")
 var imported=book.import_file(fixture,catalog,{})
 check(imported.error.is_empty() and imported.count==1 and imported.cells==1,"import matches ID and only changed field")
 var old=book.document(catalog,{},"RGM_79")
 for i in range(old.variants.size()):
  var v=imported.documents.RGM_79.variants[i]
  check(v.unit.stats.hp==43210,"base HP applies to every kit")
  check(v.weapons==old.variants[i].weapons and v.cost==old.variants[i].cost and v.main_slots==old.variants[i].main_slots,"weapons and kit remain unchanged")
 check(old.variants[0].unit.stats.hp!=43210,"import does not modify disk or catalog")
 rows[idx][hp]=-1;book.write_workbook(fixture,rows,[["测试","说明"]])
 var invalid=book.import_file(fixture,catalog,{})
 check(not invalid.error.is_empty() and not invalid.has("documents"),"invalid workbook rejected as a whole")
 rows[idx][hp]=43210;rows.append(rows[idx].duplicate());book.write_workbook(fixture,rows,[["测试","说明"]])
 check(not book.import_file(fixture,catalog,{}).error.is_empty(),"duplicate IDs rejected")
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 check(ui.has_node("Margin/Layout/Footer/ImportExcel") and ui.has_node("Margin/Layout/Footer/ExportExcel"),"bottom right exchange buttons exist")
 ui.page=0;ui.render()
 var role_picker=ui.find_child("CombatRole",true,false)
 var wip=ui.find_child("WIP",true,false)
 check(role_picker!=null and role_picker.item_count==4 and role_picker.get_index()<wip.get_index(),"four role choices left of WIP")
 role_picker.item_selected.emit(2)
 check(ui.session.documents[ui.session.current_unit].variants.all(func(v):return v.unit.combatRole=="support"),"dropdown changes all kit roles")
 ui.session.reset()
 ui.excel_picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE
 rows.pop_back();book.write_workbook(fixture,rows,[["测试","说明"]]);ui.process_workbook(fixture)
 check(ui.session.dirty_units.has("RGM_79") and ui.session.variant().unit.stats.hp==43210,"UI imports into editable drafts")
 ui.session.reset();check(ui.session.variant().unit.stats.hp==old.variants[0].unit.stats.hp,"reset discards imported changes")
 if DisplayServer.get_name()!="headless":
  for i in range(3):await process_frame
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/unit-attribute-buttons.png")
 ui.queue_free();await process_frame
 print("UNIT WORKBOOK checks=",checks," failures=",failures);quit(1 if failures else 0)
