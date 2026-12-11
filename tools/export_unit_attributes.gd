extends SceneTree
## godot --headless --path . --script tools/export_unit_attributes.gd -- output.xlsx
func _initialize():call_deferred("run")
func run():
 var book=load("res://scripts/developer/unit_attribute_workbook.gd")
 var args=OS.get_cmdline_user_args()
 var path=args[0] if not args.is_empty() else "res://artifacts/exports/非WIP单位基础属性.xlsx"
 DirAccess.make_dir_recursive_absolute(path.get_base_dir())
 var result=book.export_file(path,root.get_node("Catalog"))
 if not result.error.is_empty():push_error(result.error);quit(1);return
 print("EXPORTED ",result.count," NON-WIP UNITS: ",ProjectSettings.globalize_path(path));quit()
